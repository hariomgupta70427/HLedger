# HLedger AI Worker

Server-side proxy for AI chat. **The app ships with no provider keys.**

**Deployed:** <https://hledger-ai-worker.guptahariom049.workers.dev>

## Deploying

```bash
cd backend/hledger-ai-worker
node --test test/worker.test.mjs

# Only once. Paste each key when asked; it is never written to a file.
npx wrangler secret put GROQ_API_KEY
npx wrangler secret put GEMINI_API_KEY

npx wrangler deploy
curl https://hledger-ai-worker.guptahariom049.workers.dev/health
```

Deploy this before releasing an app version that depends on it. Requests without
`"v": 2` come from older apps and get the older response shape, so the order is
safe for people who never update.

`/health` reports only whether each key is *present*, never its value.

## Why this exists

`--dart-define` values are compiled into the APK and are extractable by anyone
who decompiles it. A leaked Groq or Gemini key means someone else spends your
free-tier quota, and there is no way to rotate it out of an app that is already
installed. Both keys now live only in Cloudflare Worker Secrets.

## Rebuilding the app against it

```bash
flutter build appbundle --release \
  --dart-define=AI_PROXY_URL=https://hledger-ai-worker.guptahariom049.workers.dev
```

`AI_PROXY_URL` is a public endpoint address, not a secret — it is safe in the APK.

## Auth

`POST /chat` requires `Authorization: Bearer <Firebase ID token>`. The token is
verified against Google's JWKS — signature, expiry, audience and issuer — so only
a real signed-in HLedger user can spend quota, and each uid is rate-limited
separately.

A shared API secret was rejected for this: it would have to ship in the APK, which
is the exact problem this Worker removes.

## Many users at once

Each user has one Durable Object (`UserQuota`) that counts their messages: 10 a
minute and 80 a day, set in `[vars]`. It handles one request at a time, so a burst
cannot slip past, and nobody can use up someone else's share. If the counter is
unavailable the message goes through. Counts are deleted after two days.

The shared limit is the free quota of the AI providers, which is counted for the
whole account and not per user. The Worker spreads messages over several models,
and one that answers "too many requests" is left alone until its `retry-after`
has passed, so the next person does not wait for the same refusal. On Groq's free
plan each model allows about 100 requests a day; when chat becomes busy, moving
one provider to a paid plan is the fix, and needs no code change.

## Logging

Logs record the uid, the provider, the model and a failure code. They never
record message content, and never any part of a key.
