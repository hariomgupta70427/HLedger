# Publishing HLedger 1.1.0 on Google Play

For whoever has the Play Console login. Work from top to bottom. App package:
`com.hariverse.hledger`. This is an **update** of the live app, not a new app.

You need this folder and `HLedger-1.1.0.aab`.

## 1. App content

Policy and programs → App content. Do this before the release, because Play
checks the release against these answers.

| Section | Answer |
| --- | --- |
| Privacy policy | `https://hledger.guptahariom049.workers.dev/privacy/` (replaces the old link) |
| Ads | No ads |
| Data deletion URL | `https://hledger-ai-worker.guptahariom049.workers.dev/delete-account` |
| Target audience | 18 and over |
| News app, health app, government app | No |
| Financial features | Personal finance management / budgeting only. No loans, no payments, no investments |
| Content rating | Unchanged. If asked again: utility app, no violence, no gambling, no content shared between users |

### App access (reviewers must be able to sign in)

Choose "All or some functionality is restricted" and give a test account:
email and password, **not** Google sign-in. Hariom creates it in the app
(Welcome → Use email), adds a few entries, and sends the login to you privately.
Do not write it in this folder: the folder is on GitHub.

Instructions to paste:

```
Open the app, tap "Use email" and sign in with the account given here. Home shows what can be spent today. Payment detection is optional: Settings icon, Payment detection, Turn it on. It needs a real bank SMS, so to see it without one, open any text that says "Sent Rs.275.00 From HDFC Bank A/C *4821 To BLUE TOKAI On 28/12/26 Ref 636281920455", choose Share, then "Add to HLedger". The entry waits for review and is saved only when "Add" is pressed.
```

### Data safety

Collects data: **Yes**. Encrypted in transit: **Yes**. Users can request
deletion: **Yes**.

| Data type | Collected | Shared | Required or optional | Purpose |
| --- | --- | --- | --- | --- |
| Name | Yes | No | Optional | Account management |
| Email address | Yes | No | Required | Account management |
| User IDs | Yes | No | Required | Account management |
| Other financial info (saved entries, budget) | Yes | No | Required | App functionality |
| Other in-app messages (what is typed to Munshi) | Yes | Yes, to the AI provider that writes the reply | Optional | App functionality |
| Other user-generated content (tasks) | Yes | No | Optional | App functionality |

**This is a change.** The live listing says no data is shared and does not
mention chat messages. They go to Groq, Google Gemini or Cloudflare to be
answered, so the form should say so.

Do **not** tick SMS or MMS: message text is read on the phone and is never sent
off it. Play counts only data that leaves the device.

## 2. SMS permission declaration

App content → Sensitive permissions and APIs → SMS and Call Log.

- Core use: **SMS-based money management**
- Permissions: `READ_SMS`, `RECEIVE_SMS`

Text to paste:

```
HLedger is an expense tracker whose core feature is turning the user's own bank SMS into ledger entries. Indian banks announce UPI, card, ATM and account payments by SMS, and for most of them the SMS is the only complete record: it alone carries the amount, direction, payee, account and reference number.

RECEIVE_SMS: when a bank SMS arrives, the app reads the amount, direction, payee, reference and last account digits, and offers the entry for approval, also while the app is closed.
READ_SMS: only when the user chooses to add past months, the same is done for bank SMS already on the phone. The user sees the whole list before anything is saved.

Messages from ordinary phone numbers are discarded without being parsed. OTP messages are rejected. SMS text is processed on the device and never uploaded, shared or sent to the AI chat. A full-screen disclosure with an explicit choice is shown before Android's permission request. Nothing is saved without the user's approval.

Notifications are not an alternative: most banks send no notification, and payment app alerts leave out the account and the reference number that prevent the same payment being counted twice.
```

If the form asks for a video, record the phone's screen, upload it to YouTube as
**Unlisted**, and show, in this order: Settings icon → Payment detection → Turn
it on → the disclosure screen → Allow in Android's pop-up → a bank SMS arriving →
the alert → the entry in review → Add → the entry in Khaata. Hide real balances.

Google decides whether to grant this. The use is named in its
[SMS policy](https://support.google.com/googleplay/android-developer/answer/10208820),
but approval is not automatic. If it is refused, send Hariom the exact message.
Do not resubmit with a different reason.

## 3. Store listing

Everything is in `listing.md` and `graphics`. Save, then check the preview.

## 4. The release

1. Test and release → Production → Create new release. For a safer start, use
   Internal testing first, install it from the Play link on one phone, sign in
   with Google, then promote the same release.
2. Upload `HLedger-1.1.0.aab`. It is version 1.1.0, code 10.
3. If Play says the **version code is already used**, ask Hariom to raise the
   number after `+` in `pubspec.yaml` and rebuild.
4. If Play says the bundle is **signed with the wrong key**, stop. Compare the
   SHA-1 it expects with the upload key below.
5. Paste "What's new" from `listing.md`.
6. Next → read every warning → Save. Choose a **20 % staged rollout** at first.
7. Publishing overview → **Send changes for review**.

Google usually answers within a few days. An SMS declaration can take longer.

Upload key SHA-1: `18:C8:E2:A8:12:E5:CC:5A:77:06:F6:34:77:B2:13:4B:1D:96:0F:BD`

## 5. After it is live

- Install it from Play on a real phone. Check Google sign-in, one real payment
  with the app closed, and a widget.
- Watch Android vitals for crashes for two days, then raise the rollout to 100 %.
- In Search Console and Bing Webmaster Tools, add
  `https://hledger.guptahariom049.workers.dev/sitemap.xml`.
