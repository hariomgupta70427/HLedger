# HLedger: UPI Expense Tracker for Android

> **Status:** live on Google Play: [HLedger](https://play.google.com/store/apps/details?id=com.hariverse.hledger). To run it from source, see [Getting started](#getting-started).

A free personal expense tracker for India that fills in your ledger for you.

![HLedger's Home, Insights and Munshi chat, and Home in the dark](docs/screens.webp)

> Not related to [hledger](https://hledger.org), the plain text accounting
> program. This is an Android app; only the name is alike.

HLedger reads the transaction alerts your bank and payment apps already send —
bank SMS and payment-app notifications — and turns them into ledger entries you
confirm with one tap. You can also just talk to it: *"aaj 450 ka petrol daala"*
becomes an expense, *"kal subah 8 baje gym"* becomes a reminder.

Built with Flutter, Firebase, and a Cloudflare Worker for AI.

---

## Features

- **Automatic transaction detection** from bank SMS and payment-app
  notifications (GPay, PhonePe, Paytm, Amazon Pay, BHIM, CRED, bank apps).
  Nothing is saved until you confirm it.
- **Works with the app closed** — a payment raises an alert with Add and Ignore
  buttons, and a built-in test proves it on the user's own phone.
- **Safe to spend today** — the month's budget, minus what is spent and the bills
  still to come, divided over the days left.
- **Daily brief** — a few cards on what changed, with a streak and an optional
  9 pm reminder.
- **Review inbox** — every detection lands here first, as a card to swipe.
- **Share to HLedger** — share or select any payment message in another app and
  it becomes an entry to review, with no permission at all.
- **Slide to move** — between tabs on the page, or along the bottom bar.
- **Past months** — builds a ledger from bank SMS already on the phone.
- **Munshi, the chat** — writes down several payments from one sentence, sets
  reminders, answers questions about your ledger, and makes ordinary
  conversation, in Hindi, English or Hinglish. A plain "200 chai" works offline.
- **Try a spend first** — slide across today's number to see what a purchase
  would leave for today and tomorrow.
- **Insights** — a money-flow diagram, month-end forecast, recurring charges and their yearly cost,
  price rises, possible double charges, unusual amounts, category limits.
  All computed on the device.
- **Tasks with reminders** — exact when Android permits it, approximate
  otherwise, and it tells you which.
- **Offline-first** — Firestore's local cache means entries save without a
  network and sync when one returns.
- **Your own look** — four colours, light and dark, which sections Home shows and
  in what order.
- **Home screen widgets** — today's number, tasks, and one-tap add, in your
  colour, with an option to hide amounts.
- **Account screen** — who you are signed in as, and one-tap permanent deletion
  of the account and everything under it.

## Architecture

| Layer | Choice |
| --- | --- |
| App | Flutter 3.35 / Dart 3.9, Provider for state |
| Auth | Firebase Auth (email/password + Google via Credential Manager) |
| Data | Cloud Firestore, per-user subcollections `users/{uid}/…` |
| Detection (notifications) | Native Kotlin `NotificationListenerService` |
| Detection (SMS) | Native Kotlin broadcast receiver |
| AI | Cloudflare Worker proxying Groq → Gemini → Workers AI |
| Parsing | Pure-Dart regex parser, no ML, no network |

Two design decisions worth knowing up front:

**Notification capture is native, not Dart.** Android keeps the listener service
bound long after the Flutter engine is gone. A capture path living in Dart misses
every alert that arrives while the app is closed — which is most of them. The
Kotlin service writes each allowlisted alert straight to disk, then starts a
headless Flutter engine to parse it with the same Dart code the app uses, and
posts the alert natively. The app reads the queue when it next runs and confirms
what it stored.

**The app ships no AI keys.** Anything passed through `--dart-define` is
compiled into the APK and extractable. Both provider keys live in Cloudflare
Worker Secrets; the app authenticates to the Worker with the Firebase ID token it
already holds.

## Getting started

```bash
flutter pub get
cp lib/core/constants/app_constants.dart.example lib/core/constants/app_constants.dart
cp dart_defines.example.json dart_defines.json
```

### 1. Firebase

See [docs/FIREBASE_SETUP.md](docs/FIREBASE_SETUP.md), and
[docs/ENV_SETUP.md](docs/ENV_SETUP.md) for every setting. In short: create a project, enable
Email/Password + Google sign-in, create a Firestore database, then drop
`google-services.json` into `android/app/`.

Two things that fail silently if skipped:

- **Register your SHA-1 fingerprints** (debug *and* release) in Firebase, then
  re-download `google-services.json`. Without them Google Sign-In fails with
  `ApiException: 10` while email/password keeps working.
- **Deploy the security rules**: `firebase deploy --only firestore:rules`.
  `firestore.rules` restricts every document to the account that created it.

### 2. AI backend (optional)

Chat needs the Worker. Everything else works without it.

```bash
cd backend/hledger-ai-worker
npx wrangler secret put GROQ_API_KEY
npx wrangler secret put GEMINI_API_KEY        # optional fallback
npx wrangler deploy
```

Full notes in [backend/hledger-ai-worker/README.md](backend/hledger-ai-worker/README.md).

### 3. Run

```bash
flutter run --dart-define-from-file=dart_defines.json
```

`dart_defines.json` holds one value, `AI_PROXY_URL` — your Worker's public
address. It is not a secret. **Never put an API key there.**

## Building a release

```bash
flutter clean
flutter build appbundle --release --dart-define-from-file=dart_defines.json
```

Clean first: an incremental release build can pack the previous Dart code
without any warning. Raise `version` in `pubspec.yaml` for every Play upload.
The store text, graphics and publishing steps are in [play-store](play-store/README.md).

Release signing reads `android/key.properties`, which points at your upload
keystore. Neither is in this repo, and neither should be.

## Permissions

Both detection sources are optional, each behind a separate in-app disclosure
shown before Android's own prompt. The app is fully usable with neither.

| Permission | Why |
| --- | --- |
| `READ_SMS`, `RECEIVE_SMS` | Read transactional bank SMS. Never sent. Requires a Play Permissions Declaration. |
| Notification access | Read alerts from an allowlist of payment/banking apps only. |
| `POST_NOTIFICATIONS` | Task reminders and detection alerts. |
| `SCHEDULE_EXACT_ALARM` | Reminders on the minute; degrades to approximate if denied. |

`SEND_SMS` is not requested and never will be.

## Privacy

Raw SMS and raw notification text **never leave the device**. Detections wait in
app-private storage until you confirm them. What syncs to Firestore is the
confirmed entry — amount, category, label, timestamp — under your own account.
The only text that leaves the device is what you type into AI chat.

Notification reading is an **allowlist**, not a blocklist: messaging, social and
mail apps are skipped without being opened. See
[PRIVACY_POLICY.md](PRIVACY_POLICY.md).

Deleting your account (**settings icon → Account → Delete my account**) removes
the auth record, every synced transaction and task, and all on-device data. It is
immediate and irreversible. The same instructions are published at
<https://hledger-ai-worker.guptahariom049.workers.dev/delete-account> for anyone
who no longer has the app installed.

## Repository

| Folder | What it holds |
| --- | --- |
| `lib/` | The app: `core` (theme, icons), `features` (one folder per screen), `services`, `providers`, `models`, `shared` |
| `android/` | Kotlin capture, home screen widgets, and Android resources |
| `backend/hledger-ai-worker/` | The Cloudflare Worker behind Munshi |
| `website/` | The public site, privacy policy included |
| `play-store/` | Listing text, graphics and publishing guide |
| `docs/` | Setup guides |
| `test/` | Logic, flows, and every screen at two sizes |

## Development

```bash
flutter analyze
flutter test
flutter test test/screens_test.dart --dart-define=SHOTS=build/shots  # saves every screen as an image
```

The parser and classifier carry the bulk of the tests, because that is where a
bug silently books wrong numbers into someone's ledger.
`test/upi_parser_test.dart`, `test/alert_corpus_test.dart` and
`test/notification_detection_test.dart` cover debits, credits, wallet top-ups,
cashback, promotional offers, card and RuPay-over-UPI flows, duplicates and
unsupported sources. `test/screens_test.dart` renders every screen at a
normal size and at a small size with large text.

Detection accuracy is a moving target — banks reword alerts. If you hit a missed
or misread transaction, a failing test case in those files is the most useful
possible contribution.

The Worker has its own tests, which need no network or keys:

```bash
node --test backend/hledger-ai-worker/test/worker.test.mjs
```

The public website is static and lives in [website/](website). Deploy it with
`npx wrangler deploy` from that folder.

## Contributing

Issues and pull requests are welcome. For detection bugs please include the
**alert wording** (with account numbers and amounts redacted) and the app it came
from — that is what makes a fix reproducible.

Do not include real API keys, keystores, or `google-services.json` in any issue
or PR.

## Notes

Auto-detection is a convenience, not a system of record. Cash is undetectable,
and some apps announce transactions in ways no parser can read. HLedger never
books an entry without your confirmation, and anything missed can be added by
hand.

## License

[MIT](LICENSE) © 2026 Hariom Gupta
