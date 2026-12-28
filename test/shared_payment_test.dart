import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/models/transaction.dart';
import 'package:hledger/services/detection_service.dart';
import 'package:hledger/services/shared_payment.dart';

class _Sink implements DetectionSink {
  _Sink(this.answer);

  final FilingResult answer;
  final filed = <Transaction>[];

  @override
  String? get filingUserId => 'me';

  @override
  Future<FilingResult> file(Transaction detected) async {
    filed.add(detected);
    return answer;
  }

  @override
  Future<bool> decide(String pendingId, {required bool add}) async => false;
}

void main() {
  const paid =
      'Sent Rs.275.00 From HDFC Bank A/C *4821 To BLUE TOKAI On 28/12/26 '
      'Ref 636281920455';

  test('a shared payment message waits for review', () async {
    final sink = _Sink(FilingResult.filed);
    expect(await SharedPayment.file(paid, sink), SharedResult.filed);
    expect(sink.filed.single.amount, 275);
    expect(sink.filed.single.isIncome, isFalse);
  });

  test('one that is already known is not offered twice', () async {
    final sink = _Sink(FilingResult.duplicate);
    expect(await SharedPayment.file(paid, sink), SharedResult.known);
  });

  test('other text is refused, and nothing is filed', () async {
    final sink = _Sink(FilingResult.filed);
    for (final text in [
      'See you at 6, bring the tickets',
      '482910 is your OTP for a payment of Rs 500 at Amazon',
      'Get Rs 500 cashback on your next recharge',
    ]) {
      expect(await SharedPayment.file(text, sink), SharedResult.notAPayment);
    }
    expect(sink.filed, isEmpty);
  });
}
