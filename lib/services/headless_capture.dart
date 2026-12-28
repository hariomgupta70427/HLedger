import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/transaction.dart';
import 'alert_copy.dart';
import 'detection_matcher.dart';
import 'notification_capture.dart';
import 'transaction_classifier.dart';
import 'upi_parser.dart';

/// Reads new captures while the app is closed and tells the user about them.
///
/// Native code starts a bare engine for this, with no plugins registered, so
/// nothing here may touch storage, Firebase or the UI. It exists so there is
/// one parser: a second one in Kotlin would drift from the tested one.
Future<void> runHeadlessCapture() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hledger/headless');

  final raw = await channel.invokeListMethod<Object?>('pending') ?? const [];
  final alerts = [
    for (final entry in raw)
      if (entry is Map<Object?, Object?>)
        if (CapturedAlert.fromMap(entry) case final alert?) alert,
  ];
  await channel.invokeMethod<void>('finish', planAlerts(alerts));
}

/// Which captures to announce, which to discard, and which are repeats.
Map<String, Object> planAlerts(List<CapturedAlert> captures) {
  final announce = <Map<String, String>>[];
  final discard = <String>[];
  final repeats = <String>[];
  final seen = <Transaction>[];

  final ordered = [...captures]
    ..sort((a, b) => a.postedAt.compareTo(b.postedAt));

  for (final capture in ordered) {
    if (capture.source == CaptureSource.selfTest) {
      announce.add({
        'id': capture.id,
        'title': 'Detection is working',
        'body': 'HLedger caught this while it was closed.',
        'kind': 'test',
      });
      discard.add(capture.id);
      continue;
    }

    final parsed = UpiParser.parse(
      capture.text,
      sender: capture.sender,
      receivedAt: capture.postedAt,
    );
    if (parsed == null) {
      discard.add(capture.id);
      continue;
    }

    final entry = TransactionClassifier.toPendingTransaction(
      parsed,
      userId: '',
      captureId: capture.id,
      origin: capture.origin,
      vouchedFor: capture.source == CaptureSource.notification,
    );
    final repeat = seen.any((t) => DetectionMatcher.isSamePayment(t, entry));
    seen.add(entry);
    if (capture.alerted) continue;
    if (repeat) {
      repeats.add(capture.id);
      continue;
    }
    final copy = AlertCopy.forTransaction(entry);
    announce.add({'id': capture.id, 'title': copy.title, 'body': copy.body});
  }

  return {'announce': announce, 'discard': discard, 'repeats': repeats};
}
