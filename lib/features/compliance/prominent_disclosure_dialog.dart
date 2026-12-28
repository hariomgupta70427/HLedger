import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/widgets/ui.dart';
import 'privacy_policy_screen.dart';

/// What each detection source reads and why, shown before its permission is
/// requested. Google Play requires this, with an explicit yes from the user.
class ProminentDisclosure {
  const ProminentDisclosure._();

  static Future<bool> showForSms(BuildContext context) => _show(context, _sms);

  static Future<bool> showForNotifications(BuildContext context) =>
      _show(context, _notifications);

  static Future<bool> _show(BuildContext context, _Copy copy) async =>
      await Navigator.of(context).push(
        MaterialPageRoute<bool>(
          fullscreenDialog: true,
          builder: (_) => _DisclosureScreen(copy),
        ),
      ) ??
      false;

  static const _sms = _Copy(
    title: 'Read bank SMS',
    intro:
        'HLedger reads the transaction SMS that your bank and UPI apps send '
        'you, so your payments can be added without typing. This also works '
        'when the app is closed or not in use.',
    points: [
      (
        'What is read',
        'New SMS as they arrive, and, only when you ask for your past months, '
            'the SMS already on this phone. From bank and UPI senders it takes '
            'the amount, the direction, the other party, the reference '
            'number and the last digits of the account. Messages from ordinary phone numbers and OTP messages are '
            'discarded.',
      ),
      (
        'Where it goes',
        'SMS text stays on this phone. It is not uploaded, not shared, and not '
            'sent to the AI chat. An entry you approve is saved to your own '
            'account.',
      ),
      (
        'About the next pop-up',
        'Android says "send and view" for every app that reads SMS. HLedger '
            'cannot send: it does not ask for that permission.',
      ),
      (
        'Your control',
        'You approve every entry. Turn this off any time in Android Settings, '
            'under Apps, HLedger, Permissions, SMS.',
      ),
    ],
    allow: 'Allow SMS reading',
  );

  static const _notifications = _Copy(
    title: 'Read payment alerts',
    intro:
        'GPay, PhonePe and Paytm often announce a payment only with a '
        'notification. HLedger reads those so it can offer you the entry, '
        'including when the app is closed or not in use. Android calls this '
        'Notification access.',
    points: [
      (
        'What is read',
        'Notifications from a fixed list: payment, wallet and bank apps, and '
            'Amazon and Airtel, which also take payments. HLedger keeps '
            'the amount, the direction, the other party, the reference '
            'number and the last digits of the account.',
      ),
      (
        'What is not',
        'WhatsApp chats, Instagram, email and every other app are skipped. Their '
            'notifications are never opened or stored.',
      ),
      (
        'Where it goes',
        'Notification text stays on this phone. An entry you approve is saved '
            'to your own account.',
      ),
      (
        'Your control',
        'You approve every entry. Turn this off any time in Android Settings, '
            'under Notification access.',
      ),
    ],
    allow: 'Continue to Android settings',
  );
}

class _Copy {
  const _Copy({
    required this.title,
    required this.intro,
    required this.points,
    required this.allow,
  });

  final String title;
  final String intro;
  final List<(String, String)> points;
  final String allow;
}

class _DisclosureScreen extends StatelessWidget {
  const _DisclosureScreen(this.copy);

  final _Copy copy;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SoftEdge(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: [
                    Text(copy.title, style: AppType.headline),
                    const SizedBox(height: 12),
                    Text(copy.intro, style: AppType.body),
                    const SizedBox(height: 28),
                    for (final (title, body) in copy.points) ...[
                      Text(title, style: AppType.bodyStrong),
                      const SizedBox(height: 4),
                      Text(
                        body,
                        style: AppType.body.copyWith(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const PrivacyPolicyScreen(),
                          ),
                        ),
                        child: const Text('Read the privacy policy'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(copy.allow),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                    ),
                    child: const Text('Not now'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
