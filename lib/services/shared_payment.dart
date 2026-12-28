import 'detection_service.dart';
import 'transaction_classifier.dart';
import 'upi_parser.dart';

enum SharedResult { filed, known, notAPayment, notReady }

/// Reads a payment message that the user shared into the app. It goes through
/// the same parser and the same review as one that was detected.
class SharedPayment {
  SharedPayment._();

  static Future<SharedResult> file(String text, DetectionSink sink) async {
    final parsed = UpiParser.parse(text, receivedAt: DateTime.now());
    if (parsed == null) return SharedResult.notAPayment;
    // Sharing can be what starts the app, before the ledger has loaded.
    for (var i = 0; sink.filingUserId == null && i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final result = await sink.file(
      TransactionClassifier.toPendingTransaction(
        parsed,
        userId: sink.filingUserId ?? '',
        captureId: 'shared${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    return switch (result) {
      FilingResult.filed => SharedResult.filed,
      FilingResult.duplicate => SharedResult.known,
      FilingResult.refused => SharedResult.notReady,
    };
  }
}
