import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/services/upi_parser.dart';

/// Alert wordings as banks and payment apps send them, with invented names and
/// numbers. Each settled case pins what must be booked; each rejected case is a
/// message that once produced, or plausibly would produce, a phantom entry.
class _Settled {
  const _Settled(
    this.name,
    this.text,
    this.amount,
    this.direction, {
    this.sender,
    this.merchant,
    this.ref,
    this.account,
  });

  final String name;
  final String text;
  final double amount;
  final String direction;
  final String? sender;
  final String? merchant;
  final String? ref;
  final String? account;
}

const _settled = <_Settled>[
  _Settled(
    'SBI states no currency',
    'Dear UPI user A/C X1234 debited by 500.0 on date 12Aug26 trf to RAHUL '
        'KUMAR Refno 623456789012. If not u? call 1800111109. -SBI',
    500,
    'debit',
    sender: 'JD-SBIUPI-S',
    merchant: 'RAHUL KUMAR',
    ref: '623456789012',
    account: '1234',
  ),
  _Settled(
    'HDFC multi-line UPI',
    'Sent Rs.240.00\nFrom HDFC Bank A/C *1234\nTo CHAI POINT\nOn 12/08/26\n'
        'Ref 623456789013\nNot You? Call 18002586161/SMS BLOCK UPI',
    240,
    'debit',
    sender: 'VM-HDFCBK-S',
    merchant: 'CHAI POINT',
    ref: '623456789013',
    account: '1234',
  ),
  _Settled(
    'ICICI names the payee as credited',
    'ICICI Bank Acct XX123 debited for Rs 1,250.00 on 12-Aug-26; BLINKIT '
        'credited. UPI:623456789014. Call 18002662 for dispute.',
    1250,
    'debit',
    sender: 'AX-ICICIT-S',
    merchant: 'BLINKIT',
    ref: '623456789014',
    account: '123',
  ),
  _Settled(
    'ICICI card names the shop after a second "on"',
    'INR 899.00 spent using ICICI Bank Card XX1234 on 12-Aug-26 on AMAZON. '
        'Avl Limit: INR 45,000.00.',
    899,
    'debit',
    merchant: 'AMAZON',
    account: '1234',
  ),
  _Settled(
    'Axis UPI path',
    'INR 320.00 debited\nA/c no. XX1234\n12-08-26, 14:30:00\n'
        'UPI/P2M/623456789015/SWIGGY\nNot you? SMS BLOCKUPI',
    320,
    'debit',
    merchant: 'SWIGGY',
    ref: '623456789015',
  ),
  _Settled(
    'Kotak',
    'Sent Rs.75.00 from Kotak Bank AC X1234 to metro@okaxis on 12-08-26.'
        'UPI Ref 623456789016. Not you, kotak.com/fraud',
    75,
    'debit',
    ref: '623456789016',
    account: '1234',
  ),
  _Settled(
    'Bank of Baroda abbreviates both sides',
    'Rs.500 Dr. from A/C XXXXXX1234 and Cr. to shop@upi. Ref:623456789017. '
        'AvlBal:Rs1234.56(2026:08:12 14:30:00)',
    500,
    'debit',
    ref: '623456789017',
  ),
  _Settled(
    'GPay money received uses an outgoing verb',
    'Rahul Sharma paid you ₹500.00',
    500,
    'credit',
    merchant: 'Rahul Sharma',
  ),
  _Settled(
    'PhonePe money received',
    'Rahul Sharma has sent ₹750 to your bank account',
    750,
    'credit',
    merchant: 'Rahul Sharma',
  ),
  _Settled(
    'a debit alert that warns about OTPs',
    'Rs.500.00 debited from A/c XX1234 to ZOMATO on 12-Aug-26. Never share '
        'your OTP or PIN with anyone.',
    500,
    'debit',
    merchant: 'ZOMATO',
  ),
  _Settled(
    'a card spend with an offer appended',
    'Rs.12,000 spent on your SBI Credit Card ending 1234 at CROMA on '
        '12/08/26. Convert to no cost EMI, T&C apply.',
    12000,
    'debit',
    merchant: 'CROMA',
  ),
  _Settled(
    'the payment, not the cashback mentioned first',
    'Cashback of ₹20 on the way. You paid ₹480 to Dominos',
    480,
    'debit',
    merchant: 'Dominos',
  ),
  _Settled(
    'a refund that mentions the failure it reverses',
    'Rs.650 for your failed transaction has been refunded to A/c XX1234',
    650,
    'credit',
  ),
  _Settled(
    'NEFT that reached the payee is still money out',
    'NEFT of Rs.5,000.00 from A/c XX1234 has been credited to the beneficiary '
        'account. UTR AXIS262240012345',
    5000,
    'debit',
  ),
  _Settled(
    'salary',
    'Your A/c XX1234 is credited with INR 85,000.00 on 01-Aug-26 by ACME '
        'TECHNOLOGIES. Avl Bal INR 91,200.00',
    85000,
    'credit',
    merchant: 'ACME TECHNOLOGIES',
  ),
  _Settled(
    'a refund to a debit card',
    'Debit Card XX1234: Rs 300 refunded by MYNTRA on 12-Aug-26',
    300,
    'credit',
    merchant: 'MYNTRA',
  ),
  _Settled(
    'a reversal is money back, though it opens with the debit',
    'Rs.500.00 debited from A/c XX1234 on 12-08-26 has been reversed. '
        'Ref 623456789099 -HDFC Bank',
    500,
    'credit',
    sender: 'VM-HDFCBK-S',
  ),
  _Settled(
    'paying your own credit card is money out',
    'Paid ₹12,000 to your HDFC Bank Credit Card',
    12000,
    'debit',
  ),
  _Settled(
    'an OTP warning at the end does not hide a real debit',
    'Rs.750.00 debited from A/c XX1234 to BIGBASKET. UPI Ref 623456789098. '
        'Never share your OTP with anyone. -HDFC Bank',
    750,
    'debit',
    sender: 'VM-HDFCBK-S',
  ),
  _Settled(
    'money received, worded as a payment',
    'Received payment of ₹500 from Rahul Sharma',
    500,
    'credit',
  ),
  _Settled(
    'a debit that also names the next one',
    'Rs 649 debited from A/c XX1234 for NETFLIX. Next debit is on 12-09-26',
    649,
    'debit',
  ),
  _Settled(
    'a debit for something upcoming',
    'Rs.1500 debited from A/c XX1234 for upcoming insurance payment',
    1500,
    'debit',
  ),
  _Settled(
    'an EMI that was due and has gone out',
    'EMI of Rs 5,400 due on 05-08-26 has been debited from A/c XX1234',
    5400,
    'debit',
  ),
  _Settled(
    'a debit ending in not requested by you',
    'A/c XX1234 debited for Rs.500 on 12-08-26. If not requested by you, call 18001234',
    500,
    'debit',
  ),
  _Settled(
    'a debit ending in do not share OTP to anyone',
    'Rs.500 debited from A/c XX1234. Do not share OTP to anyone',
    500,
    'debit',
  ),
];

const _rejected = <String, String>{
  'a failed payment to be refunded':
      'UPI txn of Rs.500 failed. Amount debited from A/c XX1234 will be refunded within 3 days',
  'a declined payment to be reversed':
      'Txn of Rs.500 at SWIGGY declined on card XX1234. Any amount debited will be reversed',
  'a failed payment with reversal promised':
      'Rs.500 debited from A/c XX1234 for a txn which failed. It will be reversed in 48 hrs',
  'an OTP named before its digits':
      'OTP for txn of Rs 500 on card XX1234 has been sent to your mobile',
  'a request the user sent': 'You sent a payment request for ₹500 to Rahul',
  'OTP with no verb before the digits':
      'OTP 482913 for txn of Rs 2,499.00 at AMAZON on card XX1234. Do not share.',
  'digits used as an OTP':
      'Use 482913 as your OTP to pay Rs 899 debited from A/c XX1234.',
  'notice of an upcoming debit':
      'Upcoming debit: Rs 649 for NETFLIX will reach your A/c XX1234 on 15-08-26',
  'EMI notice with its date':
      'EMI debit of Rs 5,400 for loan XX9876 is on 05-09-26. Keep funds in A/c XX1234.',
  'returned cheque':
      'Cheque no 001234 for Rs 15,000 debited to A/c XX1234 returned unpaid.',
  'foreign spend where only the fee is in rupees':
      'USD 20.00 spent on Card XX1234 at OPENAI. Forex charges Rs 60.00',
  'loan marketing':
      'Rs.5,00,000 credited to your account in 5 minutes! Personal loan, '
      'apply now.',
  'pre-approved loan':
      'Your pre-approved loan of Rs 2,00,000 is ready to be credited',
  'card bill payment is not income':
      'Payment of Rs.8,450.00 has been received towards your SBI Credit Card '
      'ending 1234 on 12-Aug-26.',
  'card bill payment credited':
      'Rs.8,450 credited to your HDFC Bank Credit Card XX1234. Thank you.',
  'a biller acknowledging the payment':
      'Payment of Rs 299 received for your Jio number. Plan active.',
  'a shop acknowledging the payment':
      'We have received your payment of Rs 1,499. Thank you for shopping.',
  'statement':
      'Your credit card statement is generated. Total due Rs 12,400, min due '
      'Rs 620.',
  'future debit': 'Rs.199 will be debited on 15-Aug-26 for Netflix autopay',
  'mandate set up':
      'UPI mandate for Rs.199 to NETFLIX successfully created from A/c XX1234',
  'collect request': 'Rahul has requested ₹500 from you on PhonePe',
  'reward programme':
      'Earn 4 points on every Rs 100 spent on your Credit Card XX1234',
  'minimum purchase': 'Get ₹150 off on minimum purchase of ₹999 at Myntra',
  'a debit card mention is not a debit':
      'Use your HDFC Debit Card for bills of Rs 500 and above',
  'a doctor is not a debit': 'Dr. Mehta consultation fee is Rs 500',
  'a crore is not a credit': 'Term insurance: ₹1 Cr cover at ₹490 per month',
  'mutual fund units':
      'Purchase of Rs 5,000 processed at NAV 45.21, 110.6 units allotted',
  'provident fund':
      'EPFO: Contribution of Rs 3,600 received. Passbook balance Rs 84,000',
  'declined': 'Txn of Rs 900 on card XX1234 declined due to insufficient funds',
  'pending': 'Your payment of ₹400 to Zepto is pending',
  'refund not yet made': 'Refund of ₹799 has been initiated for your order',
};

void main() {
  group('settled alerts', () {
    for (final c in _settled) {
      test(c.name, () {
        final r = UpiParser.parse(c.text, sender: c.sender);
        expect(r, isNotNull);
        expect(r!.amount, c.amount);
        expect(r.direction, c.direction);
        if (c.merchant != null) expect(r.merchant, c.merchant);
        if (c.ref != null) expect(r.referenceNumber, c.ref);
        if (c.account != null) expect(r.accountLast4, c.account);
      });
    }
  });

  group('never booked', () {
    _rejected.forEach((name, text) {
      test(name, () => expect(UpiParser.parse(text), isNull));
    });

    test('a sender registered as promotional', () {
      const text = 'Rs.500 debited from A/c XX1234 to ZOMATO';
      expect(UpiParser.parse(text, sender: 'VM-HDFCBK-S'), isNotNull);
      expect(UpiParser.parse(text, sender: 'VM-HDFCBK-P'), isNull);
    });

    test('a shop texting about its own order', () {
      expect(
        UpiParser.parse('Rs 640 paid for order 8812', sender: 'AX-SWIGGY-S'),
        isNull,
      );
    });
  });

  group('timestamp', () {
    final received = DateTime(2026, 8, 12, 14, 31);

    test('a bare date takes the arrival time instead of midnight', () {
      final r = UpiParser.parse(
        'Rs.500 debited from A/c XX1234 on 12-Aug-26',
        receivedAt: received,
      );
      expect(r!.date, received);
    });

    test('a stated time wins when it agrees with the arrival', () {
      final r = UpiParser.parse(
        'Rs.500 spent on HDFC Bank Card x1234 at SWIGGY on 2026-08-12:14:30:05',
        receivedAt: received,
      );
      expect(r!.date, DateTime(2026, 8, 12, 14, 30, 5));
      expect(r.merchant, 'SWIGGY');
    });

    test('a date that belongs to something else is ignored', () {
      final r = UpiParser.parse(
        'Rs.500 debited from A/c XX1234. Card valid till 31-12-2029 10:00',
        receivedAt: received,
      );
      expect(r!.date, received);
    });
  });
}
