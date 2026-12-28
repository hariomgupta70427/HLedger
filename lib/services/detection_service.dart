import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transaction.dart';
import 'alert_copy.dart';
import 'notification_capture.dart';
import 'transaction_classifier.dart';
import 'upi_parser.dart';

/// What the ledger did with a detection.
enum FilingResult {
  /// New, and now waiting for review.
  filed,

  /// Already known from another source.
  duplicate,

  /// Nobody is signed in, so it cannot be stored yet. Must be offered again.
  refused,
}

abstract interface class DetectionSink {
  /// Whose ledger to file into. Null while signed out, and until that ledger is
  /// loaded: filing against an empty one would offer known payments again.
  String? get filingUserId;

  Future<FilingResult> file(Transaction detected);

  /// Applies an Add or Ignore pressed on the alert. False if it is not known.
  Future<bool> decide(String pendingId, {required bool add});
}

/// Moves alerts from the native queue into the review inbox.
///
/// Bank SMS and payment-app notifications are both captured by Kotlin into one
/// on-disk queue, whether or not the app is running. This class only reads that
/// queue, so an alert that arrives with the app open and one that arrives with
/// it closed go through the same steps.
class DetectionService {
  DetectionService._();

  static final DetectionService instance = DetectionService._();

  /// Raw SMS stashed by versions before capture moved to native code.
  static const legacyStashKey = 'hledger_pending_sms_raw';

  DetectionSink? _sink;
  StreamSubscription<void>? _signals;
  bool _syncing = false;
  bool _syncAgain = false;

  /// Two ordinary pop-ups: reading bank SMS, then showing an alert for it.
  Future<bool> requestSmsAccess() async {
    if (!(await Permission.sms.request()).isGranted) return false;
    await requestAlerts();
    return true;
  }

  /// False when Android will no longer ask and only its settings can allow it.
  Future<bool> requestAlerts() async =>
      (await Permission.notification.request()).isGranted;

  /// Android grants this on a settings screen, so the answer is only known when
  /// the user comes back.
  Future<void> requestNotificationAccess() =>
      NotificationCapture.openPermissionSettings();

  Future<DetectionHealth> health() => NotificationCapture.health();

  /// Routes captures to [sink] and files whatever is already waiting. Safe to
  /// call again, which is how captures made before sign-in finally land.
  Future<void> start(DetectionSink sink) async {
    _sink = sink;
    _signals ??= NotificationCapture.onCaptured.listen(
      (_) => sync(),
      onError: (Object e) => debugPrint('Capture signal error: $e'),
    );
    await NotificationCapture.ensureListening();
    await _migrateLegacyStash(sink);
    await sync();
  }

  /// Files new captures, then applies alert buttons. In that order, because a
  /// button may refer to a capture that has not been filed yet.
  Future<void> sync() async {
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _syncAgain = false;
        await _fileCaptures();
        await _applyDecisions();
      } while (_syncAgain);
    } catch (e) {
      debugPrint('Detection sync failed: $e');
    } finally {
      _syncing = false;
    }
  }

  Future<void> _fileCaptures() async {
    final sink = _sink;
    final userId = sink?.filingUserId;
    if (sink == null || userId == null) return;

    final captures = await NotificationCapture.drain()
      ..sort((a, b) => a.postedAt.compareTo(b.postedAt));
    final settled = <String>[];
    final repeats = <String>[];

    for (final capture in captures) {
      if (capture.source == CaptureSource.selfTest) {
        if (!capture.alerted) {
          await NotificationCapture.postAlert(
            id: capture.id,
            title: 'Detection is working',
            body: 'Now try it again with HLedger closed.',
            actionable: false,
          );
        }
        settled.add(capture.id);
        continue;
      }

      final entry = toPending(capture, userId);
      if (entry == null) {
        // The package or header only, never the text. An unreadable wording is
        // the likeliest cause of a missed payment and is otherwise invisible.
        debugPrint('Nothing to book in an alert from ${capture.origin}');
        settled.add(capture.id);
        continue;
      }

      final result = await sink.file(entry);
      if (result == FilingResult.refused) continue;
      settled.add(capture.id);
      if (result == FilingResult.duplicate) repeats.add(capture.id);
      if (result == FilingResult.filed && !capture.alerted) {
        final copy = AlertCopy.forTransaction(entry);
        await NotificationCapture.postAlert(
          id: capture.id,
          title: copy.title,
          body: copy.body,
        );
      }
    }
    await NotificationCapture.acknowledge(settled);
    await NotificationCapture.cancelAlerts(repeats);
  }

  Future<void> _applyDecisions() async {
    final sink = _sink;
    if (sink == null || sink.filingUserId == null) return;
    final decisions = await NotificationCapture.decisions();
    if (decisions.isEmpty) return;
    for (final entry in decisions.entries) {
      await sink.decide(
        TransactionClassifier.pendingId(entry.key),
        add: entry.value == 'add',
      );
    }
    await NotificationCapture.clearDecisions(decisions.keys.toList());
  }

  static Transaction? toPending(CapturedAlert capture, String userId) {
    final parsed = UpiParser.parse(
      capture.text,
      sender: capture.sender,
      receivedAt: capture.postedAt,
    );
    if (parsed == null) return null;
    return TransactionClassifier.toPendingTransaction(
      parsed,
      userId: userId,
      captureId: capture.id,
      origin: capture.origin,
      vouchedFor: capture.source == CaptureSource.notification,
    );
  }

  Future<void> _migrateLegacyStash(DetectionSink sink) async {
    final userId = sink.filingUserId;
    if (userId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final stash = prefs.getStringList(legacyStashKey);
    if (stash == null) return;
    for (var i = 0; i < stash.length; i++) {
      String body = stash[i];
      String? sender;
      try {
        final decoded = json.decode(stash[i]);
        if (decoded is Map<String, dynamic>) {
          body = decoded['b'] as String? ?? '';
          sender = decoded['s'] as String?;
        }
      } on FormatException {
        // The oldest entries are bare message bodies.
      }
      final parsed = UpiParser.parse(body, sender: sender);
      if (parsed == null) continue;
      await sink.file(
        TransactionClassifier.toPendingTransaction(
          parsed,
          userId: userId,
          captureId: 'legacy$i',
          origin: sender,
        ),
      );
    }
    await prefs.remove(legacyStashKey);
  }
}
