import '../models/transaction.dart';
import 'merchant_memory.dart';
import 'upi_parser.dart';

/// Decides whether two detections describe the same money.
///
/// One payment is announced by the bank's SMS, the bank's app and the payment
/// app, each with different detail and up to minutes apart. Comparing arrival
/// against the wall clock cannot work here: alerts captured while the app was
/// closed are all read together, so two real ₹20 payments from this morning and
/// this evening would look simultaneous. Only the events' own times are used.
class DetectionMatcher {
  DetectionMatcher._();

  static const _acrossSources = Duration(minutes: 10);
  static const _sameSource = Duration(minutes: 2);

  static bool isSamePayment(Transaction a, Transaction b) {
    if (a.amount != b.amount || a.type != b.type) return false;

    final refA = _reference(a);
    final refB = _reference(b);
    if (refA != null && refB != null) return refA == refB;

    final gap = a.timestamp.difference(b.timestamp).abs();
    final sameSource = a.origin != null && a.origin == b.origin;
    if (!sameSource) {
      return gap <= _acrossSources && !_namesDiffer(a, b);
    }

    // One source repeating itself inside the window is a re-post. If it names a
    // different party it is a second payment, however close together.
    return gap <= _sameSource &&
        a.displayLabel.toLowerCase() == b.displayLabel.toLowerCase();
  }

  /// Whether both sides name a party, and they are plainly two parties. "SWIGGY
  /// LIMITED" and "Swiggy" are one; "Tea Stall" and "Auto" are not. When unsure
  /// this says no, since a bank and an app rarely word a name alike.
  static bool _namesDiffer(Transaction a, Transaction b) {
    final nameA = _nameOf(a), nameB = _nameOf(b);
    if (nameA == null || nameB == null) return false;
    final joinedA = nameA.replaceAll(' ', '');
    final joinedB = nameB.replaceAll(' ', '');
    if (joinedA.contains(joinedB) || joinedB.contains(joinedA)) return false;
    final wordsB = nameB.split(' ');
    return !nameA
        .split(' ')
        .any(
          (word) =>
              word.length >= 3 &&
              wordsB.any(
                (other) =>
                    other.length >= 3 &&
                    (word.startsWith(other) || other.startsWith(word)),
              ),
        );
  }

  static String? _nameOf(Transaction t) {
    final label = t.displayLabel;
    // A UPI handle rarely resembles the shop's name, and an alert that found no
    // payee is labelled with the bank or app.
    if (_isPlaceholder(label) ||
        label == t.category ||
        label.contains('@') ||
        UpiParser.isInstitution(label)) {
      return null;
    }
    final name = MerchantMemory.normalise(label);
    return RegExp(r'[a-z]{3}').hasMatch(name) ? name : null;
  }

  static String? _reference(Transaction t) {
    final key = t.detectionKey;
    return key != null && key.startsWith('ref:') ? key : null;
  }

  /// Combines two sightings, keeping whichever detail each one actually had.
  static Transaction merge(Transaction kept, Transaction other) {
    final hasReference = _reference(kept) != null;
    final informative =
        ((other.confidence ?? 0) > (kept.confidence ?? 0) &&
            (_nameOf(other) != null || _nameOf(kept) == null)) ||
        (_nameOf(kept) == null && _nameOf(other) != null);

    return kept.copyWith(
      detectionKey: hasReference ? kept.detectionKey : other.detectionKey,
      description: informative ? other.description : kept.description,
      person: informative ? other.person : kept.person,
      category: informative ? other.category : kept.category,
      confidence: informative ? other.confidence : kept.confidence,
    );
  }

  /// "HDFC ••1234" says which account moved, not who was paid.
  static bool _isPlaceholder(String label) =>
      label.contains('••') || label == 'Transaction';
}
