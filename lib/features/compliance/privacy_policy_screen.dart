import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// In-app Privacy Policy screen.
///
/// Mirrors the hosted policy at `PRIVACY_POLICY.md`. Keep the two in sync
/// whenever the policy changes. This screen is safe to push onto the
/// navigation stack from Settings or from the prominent disclosure flow.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  /// Update this whenever the policy text below changes.
  static const String lastUpdated = 'December 28, 2026';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
          children: [
            Text('Privacy policy', style: AppType.headline),
            const SizedBox(height: 6),
            Text('Last updated: $lastUpdated', style: AppType.note),
            const SizedBox(height: 20),
            _intro(
              'HLedger is built privacy-first. Your financial data is your '
              'own. This policy explains what we access, why, and where it '
              'lives. In short: nothing leaves your device except what is '
              'needed to sign you in, sync entries to your own account, '
              'and answer you when you use the AI chat.',
            ),
            _section(
              '1. Data We Collect',
              'HLedger stores the expense and income entries you create, '
                  'your notes, tasks, and categories. When you turn on the '
                  'optional auto-detect feature, we read transaction alerts '
                  'from your bank and UPI apps — from their notifications, '
                  'from their SMS, or both, depending on which sources you '
                  'enable — to detect the amount and direction (money in or '
                  'out). We do not collect your contacts, location, photos, or '
                  'browsing activity. If you share a message into HLedger from '
                  'another app, only that text is read, on your phone, and it '
                  'is not kept.',
            ),
            _section(
              '2. Where Your Data Lives',
              'Detected transactions waiting for your review stay on your '
                  'device and are never uploaded. Your chat history is kept on '
                  'your device; recent messages are sent with a new one so '
                  'that the AI chat can follow the conversation (section 6). '
                  'Raw SMS text and raw notification text never leave your '
                  'device at any point. Entries you save are stored on your '
                  'device and, with your budget and settings, synced to your '
                  'own private account so they survive a reinstall or a new '
                  'phone — see section 7. This data is never sold or shared '
                  'with third parties. Uninstalling the app removes the local '
                  'copy.',
            ),
            _section(
              '3. Notification Access (optional)',
              'With your explicit consent, HLedger uses Android\'s '
                  'Notification Listener to read incoming transaction alerts '
                  'from bank and UPI apps, including while the app is closed, '
                  'only to suggest entries you review before saving. We read '
                  'notifications from a fixed allowlist only: banking, UPI and '
                  'wallet apps, and the Amazon and Airtel apps, which also '
                  'take payments — notifications from every other app on your '
                  'device, including messaging and email, are not opened and '
                  'not stored. Captured alerts are held in app-private storage '
                  'on your device and deleted shortly after they have been '
                  'turned into an entry for your review or found not to be a '
                  'payment. You can revoke this anytime from Settings > '
                  'Notification access, or from the Detection screen in '
                  'HLedger.',
            ),
            _section(
              '4. SMS Access (optional)',
              'With your explicit consent, HLedger reads incoming SMS to '
                  'detect transaction messages from banks and UPI apps, '
                  'including while the app is closed. If you choose to add '
                  'your past months, it also reads SMS already stored on your '
                  'phone for the period you pick, and shows you everything it '
                  'found before anything is saved. This exists because many '
                  'Indian banks announce a transaction only by SMS. We read '
                  'the message body and sender only to extract an amount, a '
                  'direction, a date, a counterparty, a reference number and '
                  'the last 3 or 4 digits of the account or card, which are '
                  'saved with an entry you approve. Messages from an ordinary '
                  'phone number are discarded without being parsed, and '
                  'one-time password messages are recognised, ignored and not '
                  'saved. HLedger never sends SMS. Raw SMS content is never '
                  'transmitted off the device, and never sent to the AI '
                  'provider in section 6. You can revoke this anytime from '
                  'Settings > Apps > HLedger > Permissions > SMS.',
            ),
            _section(
              '5. Auto-detect Is Not Complete, By Design',
              'Auto-detect is a convenience, not a system of record. Cash '
                  'transactions cannot be detected at all, and some apps and '
                  'banks announce transactions in ways the app cannot read. '
                  'Every detected transaction is shown to you for confirmation '
                  'before it is saved, and anything missed can be added '
                  'manually. HLedger never books an entry to your ledger '
                  'without your confirmation.',
            ),
            _section(
              '6. AI Chat Assistant',
              'If you use the in-app AI chat, the messages you type are '
                  'sent to the Groq API (groq.com), and if Groq is unavailable '
                  'to the Google Gemini API or Cloudflare Workers AI, so a '
                  'model can generate a reply. They pass through our own '
                  'server on Cloudflare, which does not store them; it keeps '
                  'only a count of your messages, for up to two days, to limit '
                  'abuse. Only the text you choose to send in chat leaves the '
                  'device for this feature, along with the recent chat turns '
                  'needed for context. Your stored transactions, your SMS and '
                  'your notifications are not sent to any provider unless you '
                  'personally type that information into a message. Please '
                  'review Groq\'s, Google\'s and Cloudflare\'s own privacy '
                  'terms. Do not share sensitive information in chat.',
            ),
            _section(
              '7. Authentication & Sync',
              'Account sign-in and sync are powered by Google Firebase — '
                  'Firebase Authentication for sign-in and Cloud Firestore for '
                  'sync. When you create an account we store your email and '
                  'authentication details with Firebase to keep you signed in, '
                  'and the entries you save are written to your own area of '
                  'the database. Security rules restrict every record to the '
                  'account that created it, so no other user can read your '
                  'data. Review Google\'s privacy terms for how they handle '
                  'this.',
            ),
            _section(
              '8. No Third-Party Sharing',
              'We do not sell your data. We do not share your financial '
                  'data with advertisers or data brokers. The only external '
                  'services involved are the ones described above (Groq, '
                  'Google Gemini and Cloudflare for AI chat, Google Firebase '
                  'for authentication and sync), used solely to provide those '
                  'features.',
            ),
            _section(
              '9. Your Rights',
              'You control your data. You can delete individual entries, '
                  'ignore anything waiting for review, and revoke notification '
                  'and SMS access anytime. To delete your account, tap the '
                  'settings icon on the Home tab, then Delete my account on '
                  'the Account screen. This permanently removes your account, '
                  'every saved transaction and task, and all data on this '
                  'device, with no way to recover it. The same instructions '
                  'are published at '
                  'https://hledger-ai-worker.guptahariom049.workers.dev/delete-account '
                  'if you no longer have the app installed. Uninstalling alone '
                  'does not delete your account.',
            ),
            _section(
              '10. Children\'s Privacy',
              'HLedger is not directed at children under 13, and we do not '
                  'knowingly collect data from them.',
            ),
            _section(
              '11. Changes to This Policy',
              'We may update this policy from time to time. Material '
                  'changes will be reflected here with a new "Last updated" '
                  'date.',
            ),
            _section(
              '12. Contact',
              'Questions about privacy? Reach out at guptahariom049@gmail.com.',
            ),
            Text(
              'By using HLedger you agree to this Privacy Policy.',
              style: AppType.note,
            ),
          ],
        ),
      ),
    );
  }

  Widget _intro(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 28),
    child: Text(text, style: AppType.body),
  );

  Widget _section(String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppType.bodyStrong),
        const SizedBox(height: 6),
        Text(
          body,
          style: AppType.body.copyWith(
            fontSize: 14,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    ),
  );
}
