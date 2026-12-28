/**
 * HLedger AI proxy.
 *
 * Exists for one reason: a provider key compiled into an APK is extractable by
 * anyone who decompiles it, and a drained free-tier quota is the least of what
 * follows. Both keys now live in Worker Secrets, the app holds none, and the app
 * authenticates as a real signed-in user rather than with a shared token that
 * would have the same problem as the keys.
 *
 * POST /chat   Authorization: Bearer <firebase id token>
 *   { message: string, history?: [{role, content}], now?: ISO-8601 local, v?: 2 }
 *   -> 200 { action, reply, lang, data, items, ask, provider, model }
 *   -> 4xx/5xx { error, message }
 *
 * GET /health -> 200 { ok, providers: {...} }   (no secrets echoed)
 */

import { verifyFirebaseIdToken, AuthError } from './auth.js';
import { complete, Failure } from './providers.js';
import { SYSTEM_PROMPT, inTheirScript, languageHint } from './prompt.js';
import { UserQuota, takeTurn } from './quota.js';

export { UserQuota };

const MAX_MESSAGE_CHARS = 1000;
const MAX_HISTORY_TURNS = 8;
const MAX_BODY_BYTES = 32768;

/** Client-facing messages. Provider text is never forwarded verbatim. */
const MESSAGES = {
  [Failure.modelMissing]:
    'AI model badal gaya hai aur naya mila nahi. Thodi der baad try karo.',
  [Failure.rateLimited]: 'AI abhi busy hai. Ek minute baad dobara bolo.',
  [Failure.unauthorized]: 'AI service configured nahi hai. Support ko batao.',
  [Failure.timeout]: 'AI ne jawab dene mein bahut time laga. Dobara try karo.',
  [Failure.server]: 'AI service down hai abhi. Thodi der baad try karo.',
  [Failure.malformed]: 'AI ka jawab poora nahi aaya. Ek baar dobara bolo?',
};

const STATUS = {
  [Failure.modelMissing]: 503,
  [Failure.rateLimited]: 429,
  [Failure.unauthorized]: 500,
  [Failure.timeout]: 504,
  [Failure.server]: 502,
  [Failure.malformed]: 502,
};

/** Public account-deletion instructions. Required by Google Play. */
const DELETE_ACCOUNT_PAGE = `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Delete your HLedger account</title>
<style>
:root{color-scheme:light}
body{margin:0;padding:2.5rem 1.25rem;background:#F2F5F4;color:#0E1B19;
font:16px/1.65 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
main{max-width:38rem;margin:0 auto}
h1{font-size:1.6rem;margin:0 0 .35rem}
h2{font-size:1.1rem;margin:2rem 0 .5rem}
p,li{color:#3E4C49}
a{color:#006A5E}
ol{padding-left:1.25rem}
.card{background:#fff;border-radius:22px 22px 22px 4px;
padding:1.1rem 1.25rem;margin:1.25rem 0}
.muted{color:#566561;font-size:.9rem}
</style></head><body><main>
<h1>Delete your HLedger account</h1>
<p class="muted">HLedger — <code>com.hariverse.hledger</code></p>

<h2>Delete it yourself, in the app</h2>
<div class="card"><ol>
<li>Open HLedger and sign in.</li>
<li>Tap the <strong>settings icon</strong> at the top right of the Home tab.</li>
<li>On older versions, choose <strong>Account</strong>.</li>
<li>Tap <strong>Delete my account</strong> and confirm.</li>
</ol></div>
<p>Deletion is immediate and permanent. No waiting period, and no way to
recover the data afterwards.</p>

<h2>If you no longer have the app</h2>
<div class="card">
<p>Email <a href="mailto:guptahariom049@gmail.com?subject=HLedger%20account%20deletion%20request">guptahariom049@gmail.com</a>
from the address you signed up with, asking for your account to be deleted.
Requests are actioned within 30 days.</p>
</div>

<h2>What gets deleted</h2>
<ul>
<li>Your account and sign-in credentials.</li>
<li>Every transaction and task you saved, removed from the database entirely.</li>
<li>All data held on your device, including transactions awaiting review and
your chat history.</li>
</ul>
<p>Nothing is retained after deletion. HLedger keeps no backups of your entries
and no analytics profile. Raw SMS and notification text were never uploaded in
the first place — they are processed only on your device.</p>

<h2>Privacy policy</h2>
<p><a href="https://hledger.guptahariom049.workers.dev/privacy/">Read the
HLedger privacy policy</a>.</p>
</main></body></html>`;

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    },
  });
}

function fail(code, message, status) {
  return json({ error: code, message }, status);
}

/** Trims and bounds whatever the client sent. */
function buildMessages(body) {
  const message = String(body?.message ?? '').trim().slice(0, MAX_MESSAGE_CHARS);
  if (!message) return null;

  const history = Array.isArray(body?.history) ? body.history : [];
  const turns = history
    .filter((turn) => turn && (turn.role === 'user' || turn.role === 'assistant'))
    .slice(-MAX_HISTORY_TURNS)
    .map((turn) => ({
      role: turn.role,
      content: String(turn.content ?? '').slice(0, MAX_MESSAGE_CHARS),
    }))
    .filter((turn) => turn.content);

  // The device supplies its own local time: the Worker runs in UTC at an
  // arbitrary edge location, so resolving "kal" here would be wrong.
  const stamp = String(body?.now ?? '').slice(0, 32);
  const when = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(stamp)
    ? stamp
    : new Date().toISOString().slice(0, 16);
  const weekdays = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  const day = weekdays[new Date(`${when}:00Z`).getUTCDay()] || 'Monday';

  const dateContext =
    `TODAY is ${when.slice(0, 10)} (${day}). Current time is ${when.slice(11, 16)}. ` +
    'Resolve all relative dates/times against this.';

  return [
    { role: 'system', content: `${SYSTEM_PROMPT}\n${dateContext}\n${languageHint(message)}` },
    ...turns,
    { role: 'user', content: message },
  ];
}

/**
 * Apps from before version 2 know one action for questions and print the month's
 * totals for it. They stay installed for years, so they keep getting it.
 */
function shapeFor(body, result) {
  const { action, reply, data, provider, model } = result;
  if (Number(body.v) >= 2) {
    return { action, reply, lang: result.lang, data, items: result.items, ask: result.ask, provider, model };
  }
  // They can hold one payment. Promising the rest would lose them.
  const first = result.items?.length > 1 ? result.items[0] : null;
  const said = first
    ? `Ek baar mein ek: pehle ${first.amount} rupaye, ${first.description || first.category || 'Other'}. Save karke agla batao.`
    : reply;
  return {
    action: action === 'ASK_LEDGER' ? 'GET_BALANCE' : action,
    // They would show the placeholder as it is.
    reply: said.replace(/\s*,?\s*\{name\}/g, ''),
    data,
    provider,
    model,
  };
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    // Google Play requires a publicly reachable account-deletion page, reachable
    // without installing the app. Served here rather than as a separate service
    // so there is one deployment to keep alive.
    if (url.pathname === '/delete-account' || url.pathname === '/') {
      return new Response(DELETE_ACCOUNT_PAGE, {
        status: 200,
        headers: {
          'Content-Type': 'text/html; charset=utf-8',
          'Cache-Control': 'public, max-age=3600',
        },
      });
    }

    if (url.pathname === '/health') {
      return json({
        ok: true,
        // Presence only. Never the values.
        providers: {
          groq: Boolean(env.GROQ_API_KEY),
          gemini: Boolean(env.GEMINI_API_KEY),
          workersAi: Boolean(env.AI),
        },
        rateLimiting: Boolean(env.USER_QUOTA),
      });
    }

    if (url.pathname !== '/chat') return fail('not_found', 'Unknown endpoint.', 404);
    if (request.method !== 'POST') return fail('method_not_allowed', 'Use POST.', 405);

    const header = request.headers.get('Authorization') || '';
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';

    let uid;
    try {
      uid = await verifyFirebaseIdToken(token, env.FIREBASE_PROJECT_ID);
    } catch (error) {
      if (error instanceof AuthError) {
        console.log(`auth rejected: ${error.reason}`);
        const status = error.reason === 'server_misconfigured' ? 500 : 401;
        return fail('unauthenticated', 'Sign in again to use AI chat.', status);
      }
      console.log(`auth error: ${error?.name}`);
      return fail('unauthenticated', 'Could not verify your session.', 401);
    }

    let body;
    try {
      const text = await request.text();
      if (text.length > MAX_BODY_BYTES) return fail('too_large', 'Message too long.', 413);
      body = JSON.parse(text);
    } catch {
      return fail('bad_request', 'Body must be JSON.', 400);
    }

    const messages = buildMessages(body);
    if (!messages) return fail('bad_request', 'A non-empty message is required.', 400);

    const turn = await takeTurn(env, uid);
    if (turn !== 'ok') {
      return fail(
        turn === 'day' ? 'daily_limit' : 'slow_down',
        turn === 'day'
          ? 'Aaj ki baat-cheet poori ho gayi. Kal phir milte hain; entries abhi bhi add kar sakte ho.'
          : 'Ek saans le lete hain. Ek minute baad phir bolo.',
        429,
      );
    }

    const result = await complete(env, messages);
    if (!result.ok) {
      console.log(`chat failed: ${result.failure}`);
      return fail(
        result.failure,
        MESSAGES[result.failure] || MESSAGES[Failure.server],
        STATUS[result.failure] || 502,
      );
    }

    if (/^ADD_/.test(result.action) && !inTheirScript(messages.at(-1).content, result.reply)) {
      result.reply = result.lang === 'en'
        ? 'Noted. Take a look, then save it.'
        : 'Likh liya. Ek nazar dekh lo, phir save kar dena.';
    }
    return json(shapeFor(body, result));
  },
};
