import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../services/detection_service.dart';
import '../../services/notification_capture.dart';
import '../../shared/widgets/ui.dart';
import '../compliance/prominent_disclosure_dialog.dart';
import 'history_screen.dart';

/// Turns detection on, shows whether anything on the phone will block it, and
/// lets the user prove that it works with the app closed.
class DetectionScreen extends StatefulWidget {
  const DetectionScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const DetectionScreen()));

  /// Bank SMS, start to finish: what is read, Android's own pop-up, then the
  /// past months. Google Play requires the disclosure to come first.
  static Future<void> turnOn(BuildContext context) async {
    if (!await ProminentDisclosure.showForSms(context)) return;
    final granted = await DetectionService.instance.requestSmsAccess();
    if (!context.mounted) return;
    if (granted) {
      await HistoryScreen.open(context);
    } else {
      showNote(
        context,
        'SMS access was not allowed.',
        action: 'Open settings',
        onAction: openAppSettings,
      );
    }
  }

  @override
  State<DetectionScreen> createState() => _DetectionScreenState();
}

class _DetectionScreenState extends State<DetectionScreen>
    with WidgetsBindingObserver {
  DetectionHealth? _health;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Most of these switches live on system screens, so coming back is when
  /// their state is worth reading again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final health = await DetectionService.instance.health();
    if (mounted) setState(() => _health = health);
  }

  Future<void> _enableSms() async {
    await DetectionScreen.turnOn(context);
    await _refresh();
  }

  Future<void> _enableAlerts() async {
    if (!await DetectionService.instance.requestAlerts()) {
      await openAppSettings();
    }
    await _refresh();
  }

  Future<void> _enableNotifications() async {
    if (!await ProminentDisclosure.showForNotifications(context)) return;
    await DetectionService.instance.requestNotificationAccess();
  }

  Future<void> _test() async {
    final scheduled = await NotificationCapture.scheduleSelfTest();
    if (!mounted) return;
    showNote(
      context,
      scheduled
          ? 'Close HLedger now. An alert should arrive within a minute.'
          : 'The test could not be scheduled on this phone.',
      isError: !scheduled,
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = _health;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: h == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  PageTitle(
                    h.anySource
                        ? 'Watching for payments'
                        : 'Let it fill itself',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    h.anySource
                        ? h.lastCaptureAt == null
                              ? 'Nothing caught yet. The next payment will be '
                                    'offered to you.'
                              : 'Last payment caught '
                                    '${DateFormat('d MMM, h:mm a').format(h.lastCaptureAt!)}.'
                        : 'Your bank already texts you when you pay. HLedger '
                              'can read that text and offer you the entry.',
                    style: AppType.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (h.smsAccess)
                    const _Step(
                      title: 'Bank SMS',
                      detail:
                          'Texts from people and OTPs are ignored, never saved.',
                      done: true,
                    )
                  else
                    _SmsOffer(onAllow: _enableSms),
                  if (h.anySource && !h.canPostAlerts)
                    _Step(
                      title: 'Show alerts',
                      detail: 'Lets HLedger tell you when it spots a payment.',
                      action: 'Allow',
                      onAction: _enableAlerts,
                    ),
                  const SizedBox(height: 30),
                  const SectionHeading(
                    'Without any permission',
                    note:
                        'Hold a payment message in any app, choose Share, then '
                        'Add to HLedger. Only that one text is read.',
                  ),
                  const SizedBox(height: 30),
                  const SectionHeading(
                    'For payments that send no SMS',
                    note:
                        'Some small UPI payments only show an alert from the '
                        'app. Reading those is optional, and Android keeps the '
                        'switch on its own settings page.',
                  ),
                  const SizedBox(height: 4),
                  _Step(
                    title: 'Payment app alerts',
                    detail: h.notificationAccess && !h.listenerConnected
                        ? 'Allowed, but Android has not connected it. Turn the '
                              'access off and on again.'
                        : 'GPay, PhonePe, Paytm, CRED, Amazon, Airtel and bank '
                              'apps. All others are skipped.',
                    done: h.notificationAccess && h.listenerConnected,
                    action: h.notificationAccess ? 'Fix' : 'Set up',
                    onAction: h.notificationAccess
                        ? DetectionService.instance.requestNotificationAccess
                        : _enableNotifications,
                  ),
                  if (h.anySource) ...[
                    const SizedBox(height: 30),
                    const SectionHeading(
                      'If alerts come late',
                      note:
                          'Some phones stop closed apps to save battery. Test '
                          'it first, and change these only if nothing arrives.',
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: _test,
                      child: const Text('Test with the app closed'),
                    ),
                    const SizedBox(height: 8),
                    _Step(
                      title: 'Unrestricted battery',
                      detail:
                          'Find HLedger in the list and choose '
                          '"Don\'t optimise".',
                      done: h.batteryUnrestricted,
                      action: 'Open',
                      onAction: NotificationCapture.openBatterySettings,
                    ),
                    if (h.hasAutostartSetting)
                      const _Step(
                        title: 'Autostart',
                        detail:
                            'Your phone maker adds its own switch. Android '
                            'cannot tell us if it is on, so please check.',
                        action: 'Check',
                        onAction: NotificationCapture.openAutostartSettings,
                      ),
                  ],
                  if (h.smsAccess) ...[
                    const SizedBox(height: 36),
                    const SectionHeading(
                      'Your past months',
                      note:
                          'Bank messages already on this phone can become '
                          'entries. You see the list before anything is added.',
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: () => HistoryScreen.open(context),
                      child: const Text('Look through past SMS'),
                    ),
                  ],
                  const SizedBox(height: 32),
                  Text(
                    'Cash never sends an alert, and some apps stay silent. Add '
                    'those yourself, or tell Munshi.',
                    style: AppType.note,
                  ),
                ],
              ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.title,
    required this.detail,
    this.action = '',
    this.onAction,
    this.done = false,
  });

  final String title;
  final String detail;
  final bool done;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppType.bodyStrong),
                const SizedBox(height: 2),
                Text(detail, style: AppType.note),
              ],
            ),
          ),
          const SizedBox(width: 12),
          done
              ? Semantics(
                  label: 'On',
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(AppIcons.done, color: AppColors.green),
                  ),
                )
              : OutlinedButton(
                  onPressed: onAction,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(80, 48),
                    foregroundColor: AppColors.accent,
                  ),
                  child: Text(action),
                ),
        ],
      ),
    );
  }
}

/// The one source that needs a single pop-up and no trip to settings.
class _SmsOffer extends StatelessWidget {
  const _SmsOffer({required this.onAllow});

  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
    decoration: BoxDecoration(
      color: AppColors.drained,
      borderRadius: AppShape.leaf(AppShape.sheet),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Bank SMS', style: AppType.title),
        const SizedBox(height: 10),
        for (final line in const [
          'No settings to change, just Allow',
          'Works with the app closed',
          'Texts from people and OTPs are ignored',
          'The text never leaves your phone',
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Icon(
                    AppIcons.check,
                    size: 16,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(line, style: AppType.body)),
              ],
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(onPressed: onAllow, child: const Text('Turn it on')),
      ],
    ),
  );
}
