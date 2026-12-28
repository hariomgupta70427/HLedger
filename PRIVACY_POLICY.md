# HLedger Privacy Policy

**Last updated: December 28, 2026**

HLedger is built privacy-first. Your financial data is your own. This policy
explains what we access, why, and where it lives. In short: **nothing leaves
your device except what is needed to sign you in, sync entries to your own
account, and answer you when you use the AI chat.**

---

## 1. Data We Collect

HLedger stores the expense and income entries you create, your notes, tasks,
and categories. When you turn on the optional auto-detect feature, we read
transaction alerts from your bank and UPI apps — from their notifications, from
their SMS, or both, depending on which sources you enable — to detect the amount
and direction (money in or out). We do not collect your contacts, location,
photos, or browsing activity. If you share a message into HLedger from another
app, only that text is read, on your phone, and it is not kept.

## 2. Where Your Data Lives

Detected transactions waiting for your review stay on your device and are never
uploaded. Your chat history is kept on your device; recent messages are sent with
a new one so that the AI chat can follow the conversation (section 6). **Raw SMS text and raw notification text
never leave your device at any point.** Entries you save are stored on your
device and, with your budget and settings, synced to your own private account so
they survive a reinstall or a new phone — see section 7. This data is never sold
or shared with third parties. Uninstalling the app removes the local copy.

## 3. Notification Access (optional)

With your explicit consent, HLedger uses Android's Notification Listener to read
incoming transaction alerts from bank and UPI apps, **including while the app is
closed or not in use**. We use this **only** to suggest entries that you review
before saving.

We read notifications from a fixed allowlist only: banking, UPI and wallet
apps, and the Amazon and Airtel apps, which also take payments. Notifications from every other app on your device — messaging, email,
social, health, everything else — are not opened, and nothing about them is
stored.
Captured alerts are held in app-private storage on your device — readable only by
HLedger, not by other apps — and deleted shortly after they
have been turned into an entry for your review or found not to be a payment.

You can revoke this access anytime from your phone **Settings > Notification
access**, or from the Detection screen inside HLedger.

## 4. SMS Access (optional)

With your explicit consent — shown before Android's permission prompt — HLedger
requests `READ_SMS` and `RECEIVE_SMS` to detect transactions from the SMS your
bank sends you. This exists because many Indian banks announce a transaction
**only** by SMS, and those transactions are otherwise invisible to the app.

What we do with SMS:

- We read new messages as they arrive, **including while the app is closed or not
  in use**.
- If, and only if, you choose to add your past months, we also read SMS already
  stored on your phone for the period you pick (up to six months). You see
  everything that was found before anything is saved.
- We read the message **body and sender** only to extract an amount, a direction,
  a date, a counterparty, a reference number and the last 3 or 4 digits of the
  account or card. For an entry you approve, these are saved with it.
- Messages from an ordinary phone number are **discarded without being parsed** —
  only institutional senders are processed.
- One-time password messages are recognised, ignored and not saved.
- **We never send SMS.** `SEND_SMS` is not requested and never will be.
- **Raw SMS content is never transmitted off the device**, never sent to our
  server, and never sent to any third party — including the AI
  provider described in section 6.

You can revoke SMS access anytime from **Settings > Apps > HLedger >
Permissions > SMS**. Auto-detect then stops; everything else in the app keeps
working, and you can add transactions manually or by chat.

## 5. Auto-detect Is Not Complete, By Design

Auto-detect is a convenience, not a system of record. Cash transactions cannot
be detected at all, and some apps and banks announce transactions in ways the app
cannot read. **Every detected transaction is shown to you for confirmation before
it is saved**, and anything missed can be added manually. HLedger never books an
entry to your ledger without your explicit confirmation.

## 6. AI Chat Assistant

If you use the in-app AI chat, the messages you type are sent to the **Groq API**
(groq.com), and if Groq is unavailable to the **Google Gemini API**
(generativelanguage.googleapis.com) or **Cloudflare Workers AI**, so a model can
generate a reply. They pass through our own server on Cloudflare, which does not
store them; it keeps only a count of your messages, for up to two days, to limit
abuse. Only the
text you choose to send in chat leaves the device for this feature, along with
the recent chat turns needed for context.

When you ask about your own spending, the figures are looked up and written on
your phone. Your stored transactions, your SMS, and your notifications are
**not** sent to
any provider unless you personally type that information into a chat message.
Please review Groq's, Google's and Cloudflare's own privacy terms for how they handle requests.
Do not share sensitive information in chat.

## 7. Authentication & Sync

Account sign-in and sync are powered by **Google Firebase** — Firebase
Authentication for sign-in and Cloud Firestore for sync. When you create an
account we store your email and authentication details with Firebase to keep you
signed in, and the entries you save are written to your own area of the
database. Security rules restrict every record to the account that created it,
so no other user can read your data. Review Google's privacy terms for how they
handle this.

## 8. No Third-Party Sharing

We do not sell your data. We do not share your financial data with advertisers
or data brokers. The only external services involved are the ones described
above (Groq, Google Gemini and Cloudflare for AI chat, Google Firebase for authentication
and sync), used solely to provide those features.

## 9. Your Rights

You control your data. You can delete individual entries, ignore anything waiting
for review, and revoke notification and SMS access at any time.

**Deleting your account.** In the app: **settings icon → Account → Delete my
account**. This immediately and permanently deletes your account, every
transaction and task saved to the server, and all data held on this device. There
is no waiting period and no way to recover it afterwards.

If you no longer have the app installed, the same instructions are published at
<https://hledger-ai-worker.guptahariom049.workers.dev/delete-account>, or email us using the address
below. Requests are actioned within 30 days.

Uninstalling the app removes on-device data but does not delete your account —
use the option above for that.

## 10. Children's Privacy

HLedger is not directed at children under 13, and we do not knowingly collect
data from them.

## 11. Changes to This Policy

We may update this policy from time to time. Material changes will be reflected
here with a new "Last updated" date.

## 12. Contact

Questions about privacy? Reach out at **guptahariom049@gmail.com**.

---

*By using HLedger you agree to this Privacy Policy.*

*Hosted at: <https://hledger.guptahariom049.workers.dev/privacy/>*
