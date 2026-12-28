import '../models/transaction.dart';
import 'merchant_memory.dart';
import 'upi_parser.dart';

/// Result of classifying a parsed transaction: a category plus a confidence
/// score that drives whether the entry is shown as high- or low-confidence
/// in the review inbox.
class ClassificationResult {
  final String category;
  final double confidence; // 0.0–1.0

  const ClassificationResult(this.category, this.confidence);
}

/// On-device transaction classifier.
///
/// Everything here runs locally — no network, no server. Given a parsed UPI
/// notification, it infers a spending category and a confidence score using
/// merchant/VPA keyword matching. This is the "brain" behind auto-entry and
/// is intentionally deterministic and explainable (no ML model to ship).
class TransactionClassifier {
  TransactionClassifier._();

  /// Canonical category list — must stay in sync with the Khaata categories.
  static const List<String> categories = [
    'Food',
    'Transport',
    'Shopping',
    'Bills',
    'Entertainment',
    'Health',
    'Education',
    'Work',
    'Friends & Family',
    'Other',
  ];

  /// Keyword → category map. Keys are matched (lowercased, substring) against
  /// the VPA and the raw notification text. Ordered roughly by specificity.
  static const Map<String, String> _keywordCategory = {
    // Food & dining
    'zomato': 'Food',
    'swiggy': 'Food',
    'dominos': 'Food',
    'mcdonald': 'Food',
    'kfc': 'Food',
    'starbucks': 'Food',
    'restaurant': 'Food',
    'cafe': 'Food',
    'food': 'Food',
    'eat': 'Food',
    'dhaba': 'Food',
    'bakery': 'Food',
    'tea': 'Food',
    'chai': 'Food',
    'coffee': 'Food',
    'sweets': 'Food',
    'kirana': 'Food',
    // Transport
    'uber': 'Transport',
    'ola': 'Transport',
    'rapido': 'Transport',
    'irctc': 'Transport',
    'redbus': 'Transport',
    'metro': 'Transport',
    'petrol': 'Transport',
    'fuel': 'Transport',
    'hpcl': 'Transport',
    'iocl': 'Transport',
    'bpcl': 'Transport',
    'fastag': 'Transport',
    'railway': 'Transport',
    // Shopping
    'amazon': 'Shopping',
    'flipkart': 'Shopping',
    'myntra': 'Shopping',
    'ajio': 'Shopping',
    'meesho': 'Shopping',
    'nykaa': 'Shopping',
    'store': 'Shopping',
    'mart': 'Shopping',
    'dmart': 'Shopping',
    'retail': 'Shopping',
    'shop': 'Shopping',
    // Bills & utilities
    'electricity': 'Bills',
    'recharge': 'Bills',
    'jio': 'Bills',
    'airtel': 'Bills',
    'vodafone': 'Bills',
    'vi ': 'Bills',
    'bsnl': 'Bills',
    'broadband': 'Bills',
    'gas': 'Bills',
    'water': 'Bills',
    'bill': 'Bills',
    'dth': 'Bills',
    'insurance': 'Bills',
    'rent': 'Bills',
    // Entertainment
    'netflix': 'Entertainment',
    'spotify': 'Entertainment',
    'hotstar': 'Entertainment',
    'prime video': 'Entertainment',
    'bookmyshow': 'Entertainment',
    'pvr': 'Entertainment',
    'inox': 'Entertainment',
    'youtube': 'Entertainment',
    'game': 'Entertainment',
    // Health
    'pharmacy': 'Health',
    'apollo': 'Health',
    'medplus': 'Health',
    'hospital': 'Health',
    'clinic': 'Health',
    'medical': 'Health',
    'pharmeasy': 'Health',
    '1mg': 'Health',
    'diagnostic': 'Health',
    // Education
    'school': 'Education',
    'college': 'Education',
    'university': 'Education',
    'course': 'Education',
    'udemy': 'Education',
    'coursera': 'Education',
    'byju': 'Education',
    'unacademy': 'Education',
    'tuition': 'Education',
  };

  /// Classify a parsed UPI result into a category with a confidence score.
  ///
  /// Matching is scoped to the counterparty — merchant and VPA — and never
  /// the whole message body. Scanning the body looks more thorough but is
  /// actively wrong: 'rent' sits inside "current balance" and 'eat' inside
  /// "created", so a routine balance line used to be filed under Bills.
  ///
  /// Confidence heuristic:
  ///   0.95 — a merchant/VPA keyword matched (strong signal)
  ///   0.55 — no keyword, but we have a VPA/merchant string to show the user
  ///   0.35 — nothing but an amount and direction (weak, needs review)
  ///
  /// An unrecognised sender caps the result below the high-confidence
  /// threshold: the message parsed, but nothing vouches for where it came from,
  /// so it belongs in front of the user rather than one tap from the ledger.
  static ClassificationResult classify(UpiParseResult parsed) {
    final result = _categorise(parsed);
    if (parsed.senderVerified) return result;
    return ClassificationResult(result.category, result.confidence * 0.7);
  }

  static final _salary = RegExp(
    r'\b(?:salary|payroll)\b',
    caseSensitive: false,
  );

  static ClassificationResult _categorise(UpiParseResult parsed) {
    // The parser's own suggestion is already scoped to the counterparty and
    // token-aware, so it is the strongest signal available.
    if (parsed.suggestedCategory != 'Other') {
      return ClassificationResult(parsed.suggestedCategory, 0.95);
    }

    final labels = [parsed.merchant, parsed.vpa]
        .whereType<String>()
        .where((label) => label.isNotEmpty)
        .map((label) => label.toLowerCase())
        .toList();

    for (final label in labels) {
      final tokens = label.split(RegExp(r'[^a-z0-9]+'))
        ..removeWhere((token) => token.isEmpty);

      for (final entry in _keywordCategory.entries) {
        final key = entry.key.trim();
        // Short keys are matched whole. 'ola' as a substring hits 'chocolate',
        // 'gas' hits 'gaspar' — a wrong category is worse than none.
        final matched = key.length > 4
            ? label.contains(key)
            : tokens.contains(key);
        if (matched) return ClassificationResult(entry.value, 0.9);
      }
    }

    // Only a stated salary is work. A refund, or money from a friend, is not.
    if (parsed.isCredit && _salary.hasMatch(parsed.rawText)) {
      return const ClassificationResult('Work', 0.9);
    }

    if (labels.isNotEmpty) {
      return const ClassificationResult('Other', 0.55);
    }

    return const ClassificationResult('Other', 0.35);
  }

  /// Whether a confidence score is high enough to surface as a "ready to add"
  /// suggestion vs. a "needs your attention" one in the inbox.
  /// Everyday words people type but banks never print.
  static const _spoken = {
    'Food':
        'khana|nashta|lunch|dinner|breakfast|samosa|doodh|milk|sabzi|sabji|'
        'subzi|fruits?|biryani|pizza|snacks?|ration|grocery|groceries|juice|'
        'paani|चाय|खाना|सब्ज़ी|सब्जी|दूध|राशन|नाश्ता',
    'Transport':
        'auto|rickshaw|cab|taxi|bus|train|diesel|toll|parking|kiraya|'
        'bike|ऑटो|बस|पेट्रोल|किराया',
    'Shopping': 'kapde|clothes|shoes|joote|shirt|कपड़े|जूते',
    'Bills':
        'bijli|electricity|rent|recharge|wifi|gas|emi|maid|बिजली|'
        'रिचार्ज',
    'Health': 'dawai|dawa|medicine|doctor|hospital|gym|दवाई|दवा|डॉक्टर',
    'Education': 'fees|books?|kitab|tuition|course|फीस|किताब',
    'Entertainment': 'movie|film|game|cinema|फिल्म|मूवी',
    'Work': 'salary|vetan|freelance|वेतन|सैलरी',
  };

  /// The likeliest category for a few words someone typed.
  static String categoryFor(String words) {
    final text = words.toLowerCase();
    for (final MapEntry(key: category, value: pattern) in _spoken.entries) {
      if (RegExp('(?:^|\\s)(?:$pattern)(?:\\s|\$)').hasMatch(text)) {
        return category;
      }
    }
    final tokens = text.split(RegExp(r'\s+'));
    for (final MapEntry(key: keyword, value: category)
        in _keywordCategory.entries) {
      // Short keywords such as "ola" or "tea" sit inside unrelated words.
      if (keyword.length <= 4
          ? tokens.contains(keyword)
          : text.contains(keyword)) {
        return category;
      }
    }
    return 'Other';
  }

  static bool isHighConfidence(double confidence) => confidence >= 0.9;

  /// Stable id for the pending entry made from a capture, so that a button on
  /// the alert can find the entry it refers to.
  static String pendingId(String captureId) => '$_pendingPrefix$captureId';

  /// The capture a pending entry came from, whose alert may still be showing.
  static String? captureId(String pendingId) =>
      pendingId.startsWith(_pendingPrefix)
      ? pendingId.substring(_pendingPrefix.length)
      : null;

  static const _pendingPrefix = 'capture_';

  /// Turns a parsed alert into an entry awaiting review.
  ///
  /// [vouchedFor] is set when the origin was already checked natively, as every
  /// notification is against the package allowlist.
  static Transaction toPendingTransaction(
    UpiParseResult parsed, {
    required String userId,
    String? captureId,
    String? origin,
    bool vouchedFor = false,
  }) {
    final trusted = vouchedFor ? parsed.copyWith(senderVerified: true) : parsed;
    final label = prettify(trusted.displayLabel);
    final learned = MerchantMemory.categoryFor(label);
    final result = learned == null
        ? classify(trusted)
        : ClassificationResult(learned, trusted.senderVerified ? 0.98 : 0.69);

    return Transaction(
      id: captureId == null
          ? 'local_${DateTime.now().microsecondsSinceEpoch}'
          : pendingId(captureId),
      userId: userId,
      amount: parsed.amount,
      type: parsed.transactionType,
      category: result.category,
      description: label,
      person: label,
      timestamp: parsed.date ?? DateTime.now(),
      source: TransactionSource.autoDetected,
      confidence: result.confidence,
      status: TransactionStatus.pending,
      detectionKey: parsed.dedupeKey,
      origin: origin,
    );
  }

  /// "RELIANCE FRESH" → "Reliance Fresh". Banks shout; a ledger should not.
  /// Short words stay as they are, since they are usually initials.
  static String prettify(String label) {
    if (label.contains('@') || label.contains('••')) return label;
    if (label != label.toUpperCase()) return label;
    return label
        .split(' ')
        .map((w) => w.length <= 3 ? w : w[0] + w.substring(1).toLowerCase())
        .join(' ');
  }
}
