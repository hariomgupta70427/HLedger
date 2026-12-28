/**
 * Provider calls. Both keys live only in Worker Secrets and never leave here.
 *
 * Order is configurable because "best" changes: Groq is the verified-working
 * provider today, Gemini is the one whose model aliases cannot be retired out
 * from under us. Whichever runs first, the other is the safety net.
 */

const GROQ_CHAT = 'https://api.groq.com/openai/v1/chat/completions';
const GROQ_MODELS = 'https://api.groq.com/openai/v1/models';
const GEMINI_BASE = 'https://generativelanguage.googleapis.com/v1beta/models';

/**
 * In order of preference. Free quotas are counted per model, so each name here
 * is also more room: when one is used up the next still answers.
 */
const GROQ_PREFERRED = ['openai/gpt-oss-120b', 'qwen/qwen3.8-27b', 'openai/gpt-oss-20b'];

/** The `-latest` alias cannot be retired the way a pinned slug can. */
const GEMINI_PREFERRED = ['gemini-flash-latest', 'gemini-3.5-flash-lite'];

/** Runs on Cloudflare itself, so it needs no key and shares no quota. */
const WORKERS_AI_MODEL = '@cf/meta/llama-3.3-70b-instruct-fp8-fast';

/** One slow model must not use up the time the others need. */
const ATTEMPT_MS = 9000;

/** The app gives up at 40 s. Answering before that keeps the error ours. */
const DEADLINE_MS = 28000;

/**
 * Models that said "too many requests", and until when to leave them alone.
 * Kept per isolate: without it, every user after the first would wait for the
 * same refusal.
 */
const resting = new Map();

const isResting = (model) => (resting.get(model) || 0) > Date.now();

function rest(model, response) {
  const asked = Number(response?.headers?.get?.('retry-after'));
  const seconds = Number.isFinite(asked) && asked > 0 ? Math.min(asked, 600) : 30;
  resting.set(model, Date.now() + seconds * 1000);
}

export const forgetResting = () => resting.clear();

/** Failure kinds the client is allowed to know about. */
export const Failure = {
  modelMissing: 'model_unavailable',
  rateLimited: 'rate_limited',
  unauthorized: 'provider_auth_failed',
  timeout: 'timeout',
  server: 'provider_unavailable',
  malformed: 'malformed_response',
};

function supportsReasoningEffort(model) {
  return model.startsWith('openai/gpt-oss');
}

async function postJson(url, headers, body, deadline) {
  const controller = new AbortController();
  const left = Math.max(1, Math.min(ATTEMPT_MS, deadline - Date.now()));
  const timer = setTimeout(() => controller.abort(), left);
  try {
    const response = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...headers },
      body: JSON.stringify(body),
      signal: controller.signal,
    });
    // Read inside the time limit: a provider can stall after its headers.
    const text = await response.text();
    return { ok: response.ok, status: response.status, headers: response.headers, text };
  } finally {
    clearTimeout(timer);
  }
}

function readJson(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

/**
 * Pulls a JSON object out of a model reply.
 *
 * Both providers are asked for JSON mode, so this normally parses first try. The
 * unwrapping is for the case where a model decides to be helpful and adds a code
 * fence anyway.
 */
function parseModelJson(text) {
  let body = String(text || '').trim();
  if (!body) return null;

  if (body.startsWith('```json')) body = body.slice(7);
  else if (body.startsWith('```')) body = body.slice(3);
  if (body.endsWith('```')) body = body.slice(0, -3);
  body = body.trim();

  if (!body.startsWith('{')) {
    const start = body.indexOf('{');
    const end = body.lastIndexOf('}');
    if (start === -1 || end <= start) return null;
    body = body.slice(start, end + 1);
  }

  let parsed;
  try {
    parsed = JSON.parse(body);
  } catch {
    return null;
  }
  if (!parsed || typeof parsed !== 'object') return null;

  const reply = typeof parsed.reply === 'string' ? parsed.reply.trim() : '';
  if (!reply) return null;

  const object = (value) =>
    value && typeof value === 'object' && !Array.isArray(value) ? value : null;
  const items = (Array.isArray(parsed.items) ? parsed.items : [parsed.data])
    .filter(object)
    .slice(0, 5);
  const allowed = ['ADD_TRANSACTION', 'ADD_TASK', 'ASK_LEDGER', 'NONE'];
  let action = allowed.includes(parsed.action) ? parsed.action : 'NONE';
  if (action === 'ADD_TRANSACTION' && !items.length) action = 'NONE';
  if (action === 'ASK_LEDGER' && !object(parsed.ask)) action = 'NONE';

  return {
    action,
    reply,
    lang: ['en', 'hinglish', 'hi'].includes(parsed.lang) ? parsed.lang : 'hinglish',
    data: action === 'ADD_TRANSACTION' ? items[0] : object(parsed.data),
    items: action === 'ADD_TRANSACTION' ? items : [],
    ask: action === 'ASK_LEDGER' ? parsed.ask : null,
  };
}

function classify(status, bodyText) {
  if (status === 404) return Failure.modelMissing;
  if (status === 429) return Failure.rateLimited;
  if (status === 401 || status === 403) return Failure.unauthorized;
  if (status === 400) {
    // Gemini reports a bad key as 400 API_KEY_INVALID rather than 401.
    if (String(bodyText).includes('API_KEY_INVALID')) return Failure.unauthorized;
    return Failure.malformed;
  }
  if (status >= 500) return Failure.server;
  return Failure.malformed;
}

// ── Groq ──

async function groqModels(apiKey) {
  try {
    const response = await fetch(GROQ_MODELS, {
      headers: { Authorization: `Bearer ${apiKey}` },
      signal: AbortSignal.timeout(4000),
    });
    if (!response.ok) return [];
    const body = await response.json();
    const excluded = ['whisper', 'orpheus', 'tts', 'guard', 'embed', 'allam', 'safeguard'];
    const rank = (id) => {
      const lower = id.toLowerCase();
      if (lower.includes('120b')) return 0;
      if (lower.includes('70b')) return 1;
      if (lower.includes('compound-mini')) return 2;
      if (lower.includes('compound')) return 3;
      return 4;
    };
    return (body.data || [])
      .map((entry) => String(entry.id || ''))
      .filter((id) => id && !excluded.some((bad) => id.toLowerCase().includes(bad)))
      .sort((a, b) => rank(a) - rank(b));
  } catch {
    return [];
  }
}

async function callGroq(apiKey, messages, models, deadline) {
  let worst = null;

  for (const model of models) {
    if (Date.now() >= deadline) break;
    if (isResting(model)) {
      worst = worst || Failure.rateLimited;
      continue;
    }
    const body = {
      model,
      messages,
      temperature: 0.7,
      // Every model on the free tier is a reasoning model and its reasoning
      // tokens share this budget, so a small cap truncates the JSON mid-object.
      max_tokens: 1024,
      response_format: { type: 'json_object' },
    };
    // Small talk needs no long deliberation, and thinking spends the quota.
    if (supportsReasoningEffort(model)) body.reasoning_effort = 'low';

    let response;
    try {
      response = await postJson(GROQ_CHAT, { Authorization: `Bearer ${apiKey}` }, body, deadline);
    } catch (error) {
      if (error.name !== 'AbortError') {
        worst = worst || Failure.server;
        continue;
      }
      // Its other models are likely as slow, and the next provider needs time.
      rest(model);
      worst = worst || Failure.timeout;
      break;
    }

    if (!response.ok) {
      const failure = classify(response.status, response.text);
      if (failure === Failure.rateLimited) rest(model, response);
      worst = worst || failure;
      console.log(`groq ${model} -> ${response.status} (${failure})`);
      if (failure === Failure.unauthorized) break;
      continue;
    }

    const payload = readJson(response.text);
    const parsed = parseModelJson(payload?.choices?.[0]?.message?.content);
    if (parsed) return { ok: true, provider: 'groq', model, ...parsed };
    worst = worst || Failure.malformed;
  }

  return { ok: false, failure: worst || Failure.malformed };
}

// ── Gemini ──

async function callGemini(apiKey, messages, deadline) {
  const system = messages
    .filter((m) => m.role === 'system')
    .map((m) => m.content)
    .join('\n');
  const contents = messages
    .filter((m) => m.role !== 'system')
    .map((m) => ({
      role: m.role === 'assistant' ? 'model' : 'user',
      parts: [{ text: String(m.content ?? '') }],
    }));

  let worst = null;

  for (const model of GEMINI_PREFERRED) {
    if (Date.now() >= deadline) break;
    if (isResting(model)) {
      worst = worst || Failure.rateLimited;
      continue;
    }
    const body = {
      contents,
      generationConfig: {
        temperature: 0.7,
        maxOutputTokens: 1024,
        responseMimeType: 'application/json',
      },
    };
    if (system) body.systemInstruction = { parts: [{ text: system }] };

    let response;
    try {
      response = await postJson(
        `${GEMINI_BASE}/${model}:generateContent`,
        // Header rather than ?key=, so the secret cannot land in a logged URL.
        { 'x-goog-api-key': apiKey },
        body,
        deadline,
      );
    } catch (error) {
      if (error.name !== 'AbortError') {
        worst = worst || Failure.server;
        continue;
      }
      // Its other models are likely as slow, and the next provider needs time.
      rest(model);
      worst = worst || Failure.timeout;
      break;
    }

    if (!response.ok) {
      const failure = classify(response.status, response.text);
      if (failure === Failure.rateLimited) rest(model, response);
      worst = worst || failure;
      console.log(`gemini ${model} -> ${response.status} (${failure})`);
      if (failure === Failure.unauthorized) break;
      continue;
    }

    const payload = readJson(response.text);
    const text = (payload?.candidates?.[0]?.content?.parts || [])
      .map((part) => part?.text || '')
      .join('');
    const parsed = parseModelJson(text);
    if (parsed) return { ok: true, provider: 'gemini', model, ...parsed };
    worst = worst || Failure.malformed;
  }

  return { ok: false, failure: worst || Failure.malformed };
}

// ── Workers AI ──

async function callWorkersAi(ai, messages, deadline) {
  if (isResting(WORKERS_AI_MODEL)) return { ok: false, failure: Failure.rateLimited };
  let timer;
  try {
    const answer = await Promise.race([
      ai.run(WORKERS_AI_MODEL, {
        messages,
        temperature: 0.7,
        max_tokens: 700,
        response_format: { type: 'json_object' },
      }),
      new Promise((_, reject) => {
        const left = Math.max(1, deadline - Date.now());
        timer = setTimeout(() => reject(new Error('timeout')), left);
      }),
    ]);
    const raw = answer?.response;
    const parsed = parseModelJson(typeof raw === 'string' ? raw : JSON.stringify(raw ?? ''));
    if (parsed) {
      return { ok: true, provider: 'workers-ai', model: WORKERS_AI_MODEL, ...parsed };
    }
    return { ok: false, failure: Failure.malformed };
  } catch (error) {
    console.log(`workers-ai -> ${error?.message}`);
    if (error?.message === 'timeout') return { ok: false, failure: Failure.timeout };
    // Out of daily allowance, most likely. Asking again at once will not help.
    rest(WORKERS_AI_MODEL);
    return { ok: false, failure: Failure.server };
  } finally {
    clearTimeout(timer);
  }
}

/**
 * Tries each configured provider in order and returns the first usable reply.
 *
 * A provider that is not configured is skipped rather than failed, so the Worker
 * runs correctly with only one of them.
 */
export async function complete(env, messages) {
  const deadline = Date.now() + DEADLINE_MS;
  const order = String(env.PROVIDER_ORDER || 'groq,gemini,workers-ai')
    .split(',')
    .map((name) => name.trim().toLowerCase())
    .filter(Boolean);

  let worst = null;

  for (const provider of order) {
    let result = null;

    if (provider === 'groq' && env.GROQ_API_KEY) {
      result = await callGroq(env.GROQ_API_KEY, messages, GROQ_PREFERRED, deadline);
      // Every slug we knew about is gone: ask what the account actually serves
      // now, so a retirement does not take chat down until the next deploy.
      if (!result.ok && result.failure === Failure.modelMissing) {
        const live = await groqModels(env.GROQ_API_KEY);
        if (live.length) {
          console.log(`groq rediscovered: ${live.slice(0, 3).join(', ')}`);
          result = await callGroq(env.GROQ_API_KEY, messages, live.slice(0, 3), deadline);
        }
      }
    }
    if (provider === 'gemini' && env.GEMINI_API_KEY) {
      result = await callGemini(env.GEMINI_API_KEY, messages, deadline);
    }
    if (provider === 'workers-ai' && env.AI) {
      result = await callWorkersAi(env.AI, messages, deadline);
    }

    if (result?.ok) return result;
    if (result) worst = worst || result.failure;
  }

  return { ok: false, failure: worst || Failure.server };
}
