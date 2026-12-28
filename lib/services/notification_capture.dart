import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum CaptureSource { notification, sms, selfTest }

/// One alert as the native layer stored it.
class CapturedAlert {
  const CapturedAlert({
    required this.id,
    required this.source,
    required this.origin,
    required this.postedAt,
    required this.title,
    required this.body,
    this.alerted = false,
  });

  /// Assigned at capture. Android's own notification key is reused when an app
  /// re-posts, so acknowledging by it discarded alerts that arrived between the
  /// read and the acknowledgement.
  final String id;
  final CaptureSource source;

  /// Package name for a notification, sender header for an SMS.
  final String origin;
  final DateTime postedAt;
  final String title;
  final String body;

  /// Whether the user has already been told about this one.
  final bool alerted;

  String? get sender => source == CaptureSource.sms ? origin : null;

  /// Kept on separate lines: glued together, a title ending in a name runs on
  /// into the first word of the body.
  String get text => title.isEmpty ? body : '$title\n$body';

  static CapturedAlert? fromMap(Map<Object?, Object?> map) {
    final id = map['id'] as String?;
    if (id == null || id.isEmpty) return null;
    return CapturedAlert(
      id: id,
      source: switch (map['source']) {
        'sms' => CaptureSource.sms,
        'test' => CaptureSource.selfTest,
        _ => CaptureSource.notification,
      },
      origin: map['origin'] as String? ?? '',
      postedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['postedAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      title: map['title'] as String? ?? '',
      body: map['body'] as String? ?? '',
      alerted: map['alerted'] as bool? ?? false,
    );
  }
}

/// Everything that decides whether an alert can be caught while the app is shut.
class DetectionHealth {
  const DetectionHealth({
    this.notificationAccess = false,
    this.listenerConnected = false,
    this.smsAccess = false,
    this.canPostAlerts = false,
    this.batteryUnrestricted = false,
    this.hasAutostartSetting = false,
    this.lastCaptureAt,
  });

  final bool notificationAccess;
  final bool listenerConnected;
  final bool smsAccess;
  final bool canPostAlerts;
  final bool batteryUnrestricted;

  /// True on vendors whose own power manager must also allow the app to start.
  /// Android offers no way to read that switch, only to open it.
  final bool hasAutostartSetting;
  final DateTime? lastCaptureAt;

  bool get anySource => notificationAccess || smsAccess;

  static DetectionHealth fromMap(Map<Object?, Object?> map) {
    bool flag(String key) => map[key] as bool? ?? false;
    final last = (map['lastCaptureAt'] as num?)?.toInt() ?? 0;
    return DetectionHealth(
      notificationAccess: flag('notificationAccess'),
      listenerConnected: flag('listenerConnected'),
      smsAccess: flag('smsAccess'),
      canPostAlerts: flag('canPostAlerts'),
      batteryUnrestricted: flag('batteryUnrestricted'),
      hasAutostartSetting: flag('hasAutostartSetting'),
      lastCaptureAt: last > 0
          ? DateTime.fromMillisecondsSinceEpoch(last)
          : null,
    );
  }
}

/// Dart's view of the native capture layer.
///
/// Capture itself is Kotlin because it has to work with no Flutter engine
/// running. Dart reads the queue, and confirms what it stored.
class NotificationCapture {
  NotificationCapture._();

  static const _method = MethodChannel('hledger/notification_capture');
  static const _events = EventChannel('hledger/notification_capture/events');

  /// Fires when there is something new to read. Carries no payload: the queue
  /// is the only record, so there is one way to read a capture.
  static Stream<void> get onCaptured =>
      _events.receiveBroadcastStream().map((_) {});

  static Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _method.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      debugPrint('Capture bridge "$method" failed: $e');
    } on MissingPluginException {
      // Not Android, or an engine without the bridge attached.
    }
    return null;
  }

  static Future<bool> isPermissionGranted() async =>
      await _invoke<bool>('isPermissionGranted') ?? false;

  static Future<void> openPermissionSettings() =>
      _invoke<void>('openPermissionSettings');

  static Future<void> openBatterySettings() =>
      _invoke<void>('openBatterySettings');

  static Future<void> openAutostartSettings() =>
      _invoke<void>('openAutostartSettings');

  /// Asks Android to bind the listener again if it was dropped.
  static Future<void> ensureListening() => _invoke<void>('ensureListening');

  static Future<DetectionHealth> health() async {
    final raw = await _invoke<Map<Object?, Object?>>('health');
    return raw == null ? const DetectionHealth() : DetectionHealth.fromMap(raw);
  }

  /// Everything queued. Does not remove — call [acknowledge] once stored.
  static Future<List<CapturedAlert>> drain() async =>
      _alerts(await _invoke<List<Object?>>('drain'));

  static Future<void> acknowledge(List<String> ids) async {
    if (ids.isEmpty) return;
    await _invoke<void>('acknowledge', {'ids': ids});
  }

  /// Shows the "paid / received" alert with its Add and Ignore buttons.
  static Future<void> postAlert({
    required String id,
    required String title,
    required String body,
    bool actionable = true,
  }) => _invoke<void>('postAlert', {
    'id': id,
    'title': title,
    'body': body,
    'actionable': actionable,
  });

  static Future<void> cancelAlerts(List<String> ids) async {
    if (ids.isEmpty) return;
    await _invoke<void>('cancelAlerts', {'ids': ids});
  }

  /// Capture runs only while someone is signed in.
  static Future<void> startSession() => _invoke<void>('startSession');

  /// With [erase], also drops whatever is still waiting for the account that is
  /// leaving, so it cannot be filed under the next one.
  static Future<void> endSession({required bool erase}) =>
      _invoke<void>('endSession', {'erase': erase});

  /// Buttons pressed on alerts and not yet applied: capture id → `add`/`ignore`.
  static Future<Map<String, String>> decisions() async {
    final raw = await _invoke<Map<Object?, Object?>>('decisions');
    return raw == null ? const {} : Map<String, String>.from(raw);
  }

  static Future<void> clearDecisions(List<String> ids) async {
    if (ids.isEmpty) return;
    await _invoke<void>('clearDecisions', {'ids': ids});
  }

  /// Whether an alert tap opened the app, asked once per tap.
  static Future<bool> takeInboxLaunch() async =>
      await _invoke<bool>('takeInboxLaunch') ?? false;

  /// Text the user shared from another app, handed over once.
  static Future<String?> takeSharedText() => _invoke<String>('takeSharedText');

  /// Bank SMS already on the phone, filtered natively to institutional senders.
  static Future<List<CapturedAlert>> smsHistory(DateTime since) async =>
      _alerts(
        await _invoke<List<Object?>>('smsHistory', {
          'since': since.millisecondsSinceEpoch,
        }),
      );

  /// Queues a harmless alert to arrive shortly, so the user can close the app
  /// and see for themselves whether detection survives it.
  static Future<bool> scheduleSelfTest() async =>
      await _invoke<bool>('scheduleSelfTest') ?? false;

  static List<CapturedAlert> _alerts(List<Object?>? raw) => [
    for (final entry in raw ?? const <Object?>[])
      if (entry is Map<Object?, Object?>)
        if (CapturedAlert.fromMap(entry) case final alert?) alert,
  ];
}
