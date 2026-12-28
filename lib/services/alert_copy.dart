import '../core/format/money.dart';
import '../models/transaction.dart';

/// Wording of the detection alert, shared by the live and closed-app paths.
class AlertCopy {
  const AlertCopy(this.title, this.body);

  factory AlertCopy.forTransaction(Transaction t) {
    final amount = Money.exact(t.amount);
    final label = t.partyName;
    return t.isIncome
        ? AlertCopy('$amount received', 'From $label. Add it to your ledger?')
        : AlertCopy('$amount spent', '$label · ${t.category}. Add it?');
  }

  final String title;
  final String body;
}
