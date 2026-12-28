/// Bank and UPI SMS parser.
///
/// Extraction is deliberately conservative. An SMS that does not state both an
/// amount and an unambiguous direction is rejected rather than guessed at: a
/// guessed direction books a phantom entry in the user's ledger, which is worse
/// than missing the transaction entirely.
///
/// Covers UPI, card, ATM, NEFT/IMPS/RTGS, mandate and EMI alerts from the major
/// Indian banks and PSPs.
class UpiParseResult {
  final double amount;
  final String direction; // 'debit' or 'credit'
  final String? vpa;
  final String? merchant;
  final String? accountLast4;
  final DateTime? date;
  final String? referenceNumber;
  final String? bankName;

  /// Payment rail, when the message names one: `upi`, `card`, `atm`, `neft`,
  /// `imps`, `rtgs`, `mandate`, `emi`, `wallet`.
  final String? instrument;

  /// Whether the SMS came from a recognised institutional sender. False means
  /// the message parsed but its origin could not be vouched for, so downstream
  /// confidence is reduced rather than the entry being dropped.
  final bool senderVerified;

  final String rawText;
  final String suggestedCategory;

  const UpiParseResult({
    required this.amount,
    required this.direction,
    this.vpa,
    this.merchant,
    this.accountLast4,
    this.date,
    this.referenceNumber,
    this.bankName,
    this.instrument,
    this.senderVerified = false,
    required this.rawText,
    this.suggestedCategory = 'Other',
  });

  bool get isDebit => direction == 'debit';
  bool get isCredit => direction == 'credit';

  /// Returns transaction type for Khaata: 'expense' for debit, 'income' for credit.
  String get transactionType => isDebit ? 'expense' : 'income';

  /// Best human-readable counterparty available, most specific first.
  String get displayLabel {
    if (merchant != null && merchant!.isNotEmpty) return merchant!;
    if (vpa != null && vpa!.isNotEmpty) return vpa!;
    if (accountLast4 != null) {
      return bankName != null ? '$bankName ••$accountLast4' : '••$accountLast4';
    }
    return bankName ?? 'Transaction';
  }

  /// Stable identity for a transaction across duplicate deliveries and across
  /// detection sources. The reference number is the bank's own idempotency key;
  /// when absent, fall back to the fields that together make a collision
  /// improbable within a single day.
  String get dedupeKey {
    if (referenceNumber != null && referenceNumber!.isNotEmpty) {
      return 'ref:$referenceNumber';
    }
    final day = date != null
        ? '${date!.year}-${date!.month}-${date!.day}'
        : 'nodate';
    return 'syn:${amount.toStringAsFixed(2)}|$direction|'
        '${accountLast4 ?? ''}|${vpa ?? merchant ?? ''}|$day';
  }

  UpiParseResult copyWith({
    double? amount,
    String? direction,
    String? vpa,
    String? merchant,
    String? accountLast4,
    DateTime? date,
    String? referenceNumber,
    String? bankName,
    String? instrument,
    bool? senderVerified,
    String? rawText,
    String? suggestedCategory,
  }) {
    return UpiParseResult(
      amount: amount ?? this.amount,
      direction: direction ?? this.direction,
      vpa: vpa ?? this.vpa,
      merchant: merchant ?? this.merchant,
      accountLast4: accountLast4 ?? this.accountLast4,
      date: date ?? this.date,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      bankName: bankName ?? this.bankName,
      instrument: instrument ?? this.instrument,
      senderVerified: senderVerified ?? this.senderVerified,
      rawText: rawText ?? this.rawText,
      suggestedCategory: suggestedCategory ?? this.suggestedCategory,
    );
  }

  @override
  String toString() =>
      'UpiParseResult($direction ₹$amount, label=$displayLabel, '
      'rail=$instrument, ref=$referenceNumber, verified=$senderVerified)';
}

/// Stateless parser for bank SMS and payment-app alerts.
///
/// Works in three passes. Whole classes of message that never describe settled
/// money are rejected outright. Phrases that merely *mention* a settled verb —
/// "will be debited", "Debit Card", "on every Rs 100 spent" — are blanked so
/// they cannot supply a direction. Only then is a direction looked for, and the
/// amount closest to it taken.
class UpiParser {
  UpiParser._();

  static RegExp _re(String source) =>
      RegExp(source, caseSensitive: false, dotAll: true);

  static const _number =
      r'(\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)';

  // ── Amount ──
  // The grouped form is tried before the plain one: a leading `\d{1,3}` would
  // otherwise match the first digits of an ungrouped figure and drop the rest.
  static final _amountPatterns = [
    _re(r'(?<![A-Za-z])(?:rs|inr|₹)[.:\s]?\s*' + _number),
    // SBI states the figure with no currency at all: "debited by 500.0".
    _re(
      r'\b(?:debited|credited)\s+(?:by|with|for)\s+' + _number + r'(?![\d/-])',
    ),
    _re(r'(?<![A-Za-z])(?:amount|amt)[.:\s]?\s*(?:of\s+)?' + _number),
    _re(_number + r'\s*(?:inr|rupees)\b'),
  ];

  static final _magnitude = _re(r'^\s*(?:lakhs?|lacs?|crores?)\b');

  /// Figures that state what is left or what is allowed, not what moved.
  static final _balanceContext = _re(
    r'(?:(?:avl|avail(?:able)?|clos(?:ing)?|cur(?:rent)?|outstanding|o/s)'
    r'\W*(?:is|of|are|now|:)?\W*'
    r'|\b(?:avl\s*)?(?:bal(?:ance)?|lmt|limit)\b(?:(?!debited|credited|spent|paid)[^.;\n₹]){0,45})$',
  );

  // ── Messages that never describe settled money ──
  static final _neverSettled = [
    // The OTP message itself. A bare "OTP" is not enough: genuine debit alerts
    // end with "never share your OTP", and rejecting on that lost real spends.
    _re(r'\b(?:otp|one[\s-]?time\s*pass(?:word|code))\s*(?:is|:)\b'),
    _re(
      r'(?<!\b(?:share|disclose|reveal|give|ask)\b[^.]{0,30})'
      r'\b(?:otp|one[\s-]?time\s*pass(?:word|code))\s*(?:for|to)\b',
    ),
    _re(
      r'\b(?:otp|one[\s-]?time\s*pass(?:word|code))\s*(?:no\.?|code|-)?\s*'
      r'\d{4,8}\b',
    ),
    _re(
      r'\b\d{4,8}\s+(?:is|as)\s+(?:the\s+|your\s+)?[^.]{0,30}'
      r'(?:otp|one[\s-]?time|password|passcode|code)\b',
    ),
    // "If not requested by you, call …" ends many real debits.
    _re(
      r'(?<!\bnot\s+)\brequest(?:ed|ing)\b|\b(?:collect|payment|money)\s*request\b'
      r'|\brequests?\s+(?:for\s+)?(?:rs|inr|₹)',
    ),
    _re(r'\bpending\b|\bin\s+progress\b|\b(?:being|under)\s+process'),
    _re(
      r'\b(?:e-?mandate|mandate|auto\s?pay|standing\s+instruction)\b.{0,70}'
      r'\b(?:created|registered|set\s*up|approved|activated|revoked|'
      r'cancelled|paused|modified)\b',
    ),
    // Units, shares and provident fund are holdings, not account movements, and
    // the bank announces the money itself separately.
    _re(
      r'\bnav\b|\bunits\b.{0,40}\b(?:allotted|credited|redeemed)\b'
      r'|\bdemat\b|\btraded\s+value\b|\bepfo?\b|\bpassbook\s+balance\b'
      r'|\bshares?\b.{0,24}\b(?:debited|credited|purchased|sold)\b',
    ),
    // The far side of a payment the user made. The bank's own debit already
    // covers it, so counting this would book the spend a second time as income.
    _re(
      r'\bwe\s+(?:have\s+)?(?:successfully\s+)?received\b'
      r'|\breceived\s+payment\b(?!.{0,50}\bfrom\s+(?!your?\b|a/?c\b))'
      r'|\bpayment\b(?:(?!\bfrom\b).){0,50}\breceived\b'
      r'(?:(?!\bfrom\b).){0,12}\b(?:for|towards?|against)\b'
      r'|\breceived\s+your\s+\w+',
    ),
    _re(
      r'\b(?:cheque|chq)\b.{0,90}\b(?:returned|bounced|unpaid)\b'
      r'|\bsubject\s+to\s+(?:clearing|reali[sz]ation)\b',
    ),
    _re(r'\bpre-?approved\b|\binstant\s+(?:personal\s+)?loan\b'),
  ];

  // ── Notices of a charge still to come ──
  // Booking the notice would count the charge twice. The same words also trail,
  // or describe, a charge that did happen: "Rs 649 debited … next debit is on".
  static final _notices = [
    _re(
      r'\b(?:total|min(?:imum)?)\s*(?:amt|amount)?\s*due\b'
      r'|\b(?:is|over)\s*due\b|\bdue\s*(?:on|by|date)\b'
      r'|\bbill\s+(?:is\s+|has\s+been\s+)?(?:generated|ready)\b'
      r'|\be-?statement\b|\bstatement\s+(?:for|is|has|dated|generated)\b'
      r'|\bemi\s*reminder\b|\bscheduled\s*(?:for|on)\b',
    ),
    _re(
      r'\bupcoming\b.{0,30}\b(?:debit|payment|charge|emi|auto\s?pay)\b'
      r'|\b(?:emi|debit|payment)\b.{0,70}\bis\s+on\s+\d',
    ),
  ];
  static final _settledVerb = _re(
    r'\b(?:debited|credited|deducted|withdrawn|spent)\b',
  );
  static final _hasBeenSettled = _re(
    r'\b(?:has|have)\s+been\s+(?:successfully\s+)?'
    r'(?:debited|credited|deducted|paid)\b',
  );

  static bool _isNotice(String text, String events) {
    if (_hasBeenSettled.hasMatch(events)) return false;
    final settled = _settledVerb.firstMatch(events)?.start ?? text.length;
    return _notices.any((pattern) {
      final notice = pattern.firstMatch(text);
      return notice != null && notice.start < settled;
    });
  }

  static final _atm = _re(r'\batm\b|\bcash\s+withdrawal\b');

  static final _failed = _re(
    r'\b(?:failed|failure|declined|unsuccessful|rejected|cancelled|expired|'
    r'dishonou?red|insufficient)\b|\b(?:could\s*not|couldn.t|cannot)\s+be\b'
    r'|\bnot\s+(?:been\s+)?(?:processed|completed|successful|debited|credited)\b',
  );

  static final _reversal = _re(
    r'\b(?:refunded|reversed)\b|\bcredited\s+back\b'
    r'|\brefund\b.{0,70}\b(?:processed|credited|received|issued|completed?|'
    r'success\w*)\b',
  );

  /// A reversal that has happened. It outranks the debit it undoes, which the
  /// same message always mentions first.
  static final _reversed = _re(
    r'\b(?:has\s+been|have\s+been|is|was|stands?)\s+(?:successfully\s+)?'
    r'(?:reversed|refunded|credited\s+back)\b',
  );

  /// Spending abroad. The rupee figure is then often the fee, not the spend.
  static final _foreign = _re(
    r'\b(?:usd|eur|gbp|aed|sgd|aud|cad|jpy|thb|chf|hkd|myr|qar|sar)\s*[\d,.]+',
  );
  static final _feeContext = _re(
    r'\b(?:charges?|fees?|mark-?up|tax|gst)\b[^.;\n]{0,24}$',
  );

  /// A credit-card bill payment landing on the card. It is the user's own money
  /// arriving, so booking it as income overstates earnings by the whole bill.
  static final _cardBillPayment = _re(
    r'\b(?:payment|received|credited)\b.{0,90}'
    r'\b(?:to|on|towards?|for)\s+(?:your\s+)?(?:\w+\s+){0,4}'
    r'(?:credit\s*card|card\s*(?:ending|no|a/c|x+))',
  );

  /// Verbs in these phrases describe something conditional, future or generic.
  static final _notAnEvent = [
    _re(
      r'\b(?:will|shall|would|to|must|should|can|may|can\s*not)\s+'
      r'(?:not\s+)?(?:be|get)\s+(?:auto[\s-]?)?'
      r'(?:debited|deducted|credited|charged|paid|refunded|reversed|sent|'
      r'spent)\b',
    ),
    _re(r'\b(?:debit|credit)\s*cards?\b'),
    _re(
      r'\b(?:if|when|once|unless|after|before)\s+(?:\w+\s+){0,4}'
      r'(?:debited|deducted|credited|paid|sent|spent|received|charged)\b',
    ),
    _re(
      r'\b(?:every|each|per|on|for)\s+(?:rs|inr|₹)\.?\s*[\d,.]+\s+'
      r'(?:spent|paid)\b',
    ),
    _re(
      r'\b(?:on|with|min(?:imum)?|every|next|first)\s+(?:a\s+|your\s+)?'
      r'purchases?\b(?:\s+of\s+(?:rs|inr|₹)?\.?\s*[\d,.]+)?',
    ),
    _re(
      r'\brefund\s+(?:policy|(?:has\s+been\s+|is\s+|was\s+)?'
      r'(?:initiated|requested))\b',
    ),
  ];

  // ── Direction ──
  static final _debitMarkers = _re(
    r'\b(?:debited|debit|withdrawn|withdrawal|spent|paid|sent|purchased|'
    r'purchase|deducted|charged)\b'
    r'|\btransferred\s+(?:to(?!\s+you)|from\s+your)\b'
    r'|(?<=\d)\s*dr\b|\bdr\b\.?\s*(?:from|to|a/?c|rs|inr|₹)',
  );

  static final _creditMarkers = _re(
    r'\b(?:credited|deposited|received|refunded|reversed)\b'
    r'|\brefund\b(?=.{0,70}\b(?:processed|credited|received|issued|completed?|'
    r'success\w*)\b)'
    // Wallet top-ups name no settled verb. Scoped to "your <thing>" so that
    // "added to cart" cannot match.
    r'|\b(?:added|transferred)\s+to\s+your\b|\bmoney\s+in\b'
    // "Rs 5 Cr cover" is a crore; "Rs 500 Cr" beside an account is a credit.
    r'|(?<=\d)\s*cr\b(?=.*\b(?:a/?c|acct|account)\b)'
    r'|\bcr\b\.?\s*(?:to|by|from|in|a/?c)\b',
  );

  /// Someone else is the one paying. These carry an outgoing verb — "Rahul paid
  /// you ₹500" is Google Pay's exact wording for money *received*.
  static final _paidToUser = _re(
    r'\b(?:paid|sent|transferred)\s+(?:to\s+)?you\b(?!r)'
    r'|\b(?:paid|sent|transferred)\s+(?:rs|inr|₹)\.?\s*[\d,.]+\s+to\s+your?\b',
  );

  /// Paying your own card or loan is money out, though worded like the above.
  static final _paidOwnCard = _re(
    r'\bpaid\s+(?:rs|inr|₹)\.?\s*[\d,.]+\s+to\s+your\s+'
    r'(?:[\w-]+\s+){0,4}(?:cards?|loan)\b',
  );
  static final _userPaid = _re(
    r'\byou(?:.ve|\s+have)?\s+(?:just\s+)?(?:paid|sent|transferred)\b',
  );

  /// Confirmation that the user's own transfer reached the other side.
  static final _reachedPayee = _re(
    r'\bcredited\s+to\s+(?:the\s+)?(?:beneficiary|payee|recipient|receiver)\b'
    r'|\breceived\s+by\s+(?!you\b)',
  );

  /// "Payment of ₹899 to Amazon successful" — no settled verb, but complete.
  static final _completedPayment = _re(
    r'\bpayment\s+of\b.{0,60}?\b(?:success\w*|completed|done)\b',
  );

  /// Marketing copy. Decisive when it leads, irrelevant when it trails a
  /// settled movement — banks append offers to genuine alerts.
  static final _promotional = _re(
    r'\bup\s?to\b|\bT&Cs?\b|\bterms\s*(?:and|&)\s*conditions\b'
    r'|\bnext\s+\d+\s|\bon\s+every\b|\bevery\s+(?:transaction|payment|txn)\b'
    r'|\bflat\s+(?:rs\.?\s*|₹\s*)?\d|\d+\s*%\s*(?:off|cashback)\b'
    r'|\blimited\s+(?:time|period|offer)|\bhurry\b|\bgrab\b|\boffers?\b'
    r'|\bcongratulations\b|\beligible\s+(?:for|to)\b|\bclaim\b|\bquote\b'
    r'|\bwill\s+(?:get|receive|earn|win)\b|\bcomes?\s+with\b|\bwin\b|\bwon\b'
    r'|\brefer\s*(?:and|&)\s*earn\b|\bstands?\s+to\s+(?:win|earn)\b'
    r'|\bno\s*cost\s*emi\b|\binterest[\s-]?free\b|\bcoupon\b|\bpromo\s*code\b'
    r'|\bapply\s*now\b|\bclick\s*here\b|\bkyc\b|\bscratch\s*card\b'
    r'|\bpersonal\s+loan\b|\bget\s+(?:rs|inr|₹)',
  );

  static final _personalSettlement = _re(
    r'\byou(?:.ve|\s+have)?\s+(?:paid|sent|received)\b'
    r'|\bpaid\s+(?:to|you)\b|\breceived\s+from\b',
  );

  // ── VPA / UPI ID ──
  // The negative lookahead keeps "care@hdfcbank.com" from reading as a VPA.
  static final _vpaPattern = _re(
    r'(?<![\w.@-])([a-z0-9][a-z0-9._-]{1,60}@[a-z][a-z0-9]{1,30})(?![\w@-]|\.[a-z])',
  );

  // ── Counterparty ──
  static const _name = r"([A-Za-z][A-Za-z0-9&'*_\- ]{1,40}?)";
  static const _nameEnd =
      r'(?=\s+(?:on|for|via|ref|refno|dated|using|from|upi|through|thru|at|avl|'
      r'is|has|was|with|and|success\w*|credited|debited|by|in|to)\b'
      r'|\s*[.,;:(!|/\n]|\s*$)';

  static final _debitNames = [
    _re(r'\bUPI/(?:P2[MA]|DR)?/?\d{6,}/([^/\n]{3,40})'),
    _re(r';\s*' + _name + r'\s+credited\b'),
    _re(r'\bto\s+(?:vpa\s+\S+\s*\(?\s*)?' + _name + _nameEnd),
    _re(r'\bat\s+' + _name + _nameEnd),
    _re(r'\btowards\s+' + _name + _nameEnd),
    _re(r'\bon\s+' + _name + _nameEnd),
    _re(r'\bfor\s+' + _name + _nameEnd),
    _re(r'\b(?:info|desc|remarks?)\s*[:\-]\s*([^\r\n.;]{2,40})'),
  ];

  static final _creditNames = [
    // "by NEFT Cr-ICIC0000104-ACME CORP-…": the rail and the branch come first.
    _re(
      r'\b(?:by|via|from)\s+(?:neft|imps|rtgs|ach)\W+(?:cr\W+)?'
              r'(?:[a-z]{4}0\w{6}\W+)?(?:salary\W+)?' +
          _name +
          r'(?=\s*[-.,;/\n]|\s+(?:on|ref|avl|is|has)\b|\s*$)',
    ),
    _re(r'\bUPI/(?:P2[MA]|CR)?/?\d{6,}/([^/\n]{3,40})'),
    RegExp(
      r"(?:^|\n|\. )([A-Z][A-Za-z0-9&' ]{1,40}?)\s+(?:has\s+)?"
      r'(?:paid|sent)\b',
    ),
    _re(r'\bfrom\s+' + _name + _nameEnd),
    _re(r'\bby\s+' + _name + _nameEnd),
    _re(r'\b(?:info|desc|remarks?)\s*[:\-]\s*([^\r\n.;]{2,40})'),
  ];

  /// Captures that are grammar, or the user's own account, rather than a party.
  static final _notAName = _re(
    r'^(?:you|your|my|our|us|me|the|a/?c|ac|acct|account|vpa|upi|card|sms|call|'
    r'block|rs|inr|date|dt|info|neft|imps|rtgs|ach|nach|atm|report|dispute|'
    r'mob|mobile|net|a|an|this|any|it|be|bank|wallet|cash|using|money)\b'
    r'|\bbank\s+(?:a/?c|ac|acct|account|card|credit|debit)\b'
    r'|\bbank\s+a$'
    r'|^(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b',
  );

  // ── Account ──
  static final _accountPatterns = [
    _re(
      r'\ba/?c\s*(?:no\.?\s*)?(?:ending\s*(?:with|in)?\s*)?[*x.]*\s?(\d{3,4})\b',
    ),
    _re(
      r'\b(?:acct?|account)\s*(?:no\.?\s*)?(?:ending\s*(?:with|in)?\s*)?'
      r'[*x.]*\s?(\d{3,4})\b',
    ),
    _re(
      r'\bcard\s*(?:no\.?\s*)?(?:ending\s*(?:with|in)?\s*)?[*x.]*\s?(\d{4})\b',
    ),
    _re(r'[x*]{2,}(\d{3,4})\b'),
    _re(r'\bending\s*(?:with|in)?\s*(\d{4})\b'),
  ];

  // ── Reference / UTR ──
  static final _refPatterns = [
    _re(
      r'\b(?:UTR|RRN|UPI\s*Ref(?:erence)?|Ref(?:erence)?|Txn|Transaction)\b\.?'
      r'\s*(?:No|ID|Number)?\.?\s*(?:is\s+)?[:#\-\s]?\s*([A-Z0-9]{6,25})\b',
    ),
    _re(r'\bRefno\s*[:#]?\s*(\d{6,25})\b'),
    _re(r'\bUPI[:/\s-]+(?:P2[MA]/|DR/|CR/)?(\d{9,12})\b'),
  ];

  // ── Payment rail ──
  static final _instrumentPatterns = {
    'upi': _re(r'\bUPI\b|@[a-z]{2,}'),
    'atm': _re(r'\bATM\b|cash\s*withdrawal'),
    'card': _re(r'\b(?:debit|credit)\s*card\b|\bPOS\b|card\s*(?:ending|no|x)'),
    'neft': _re(r'\bNEFT\b'),
    'imps': _re(r'\bIMPS\b'),
    'rtgs': _re(r'\bRTGS\b'),
    'mandate': _re(r'\b(?:mandate|auto\s*pay|standing\s*instruction|SI)\b'),
    'emi': _re(r'\bEMI\b'),
    'wallet': _re(r'\bwallet\b'),
  };

  // ── Date ──
  static const _monthNames = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static final _isoDate = RegExp(
    r'\b(20\d{2})[-/:](\d{1,2})[-/:](\d{1,2})\b:?',
  );

  // Separators are optional because SBI writes "12Aug26".
  static final _monthNameDate = _re(
    r'\b(\d{1,2})[-/\s]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*'
    r"[-/\s']?(\d{4}|\d{2})\b",
  );

  static final _numericDate = RegExp(
    r'\b(\d{1,2})[/\-](\d{1,2})[/\-](\d{4}|\d{2})\b',
  );

  static final _timePattern = _re(
    r'(?<![\d:])(\d{1,2}):(\d{2})(?::(\d{2}))?(?!\d)\s*(am|pm)?',
  );

  // ── Institutional senders ──
  static final _senderTokens = RegExp(
    r'HDFC|SBI|ICICI|AXIS|KOTAK|PNB|BOB|BARB|CANB|CANARA|CNRB|UNION|UBIN|IDBI|'
    r'INDUS|IDFC|YESB|RBL|FEDERAL|FEDBNK|FDRL|BOI|CBIN|CENTBK|IOB|UCO|MAHABK|'
    r'KVB|SIB|TMB|DCB|PAYTM|PHONPE|PHONEPE|GPAY|GOOGLE|BHIM|NPCI|AMZN|AMAZON|'
    r'AIRBNK|AIRTELB|SLICE|CRED|ONECRD|AUBANK|BANDHAN|DBS|HSBC|SCB|CITI|AMEX|'
    r'EQUITAS|JANA|ESAF|FINO|POSTBK|IPPB|JUPITR|MOBIKW|LAZYPY|BAJAJF|BNK|BANK|'
    r'UPI',
    caseSensitive: false,
  );

  static final _numericSender = RegExp(r'^\+?\d[\d\s\-]{2,}$');

  /// TRAI's header suffix for commercial messages. A sender that declares
  /// itself promotional is taken at its word.
  static final _promotionalSender = RegExp(r'-P$', caseSensitive: false);

  // ── VPA / merchant → Category ──
  static const _vpaCategoryMap = <String, String>{
    // Food
    'zomato': 'Food',
    'swiggy': 'Food',
    'foodpanda': 'Food',
    'dominos': 'Food',
    'pizzahut': 'Food',
    'mcdonalds': 'Food',
    'dunzo': 'Food',
    'blinkit': 'Food',
    'zepto': 'Food',
    'bigbasket': 'Food',
    'instamart': 'Food',
    'restaurant': 'Food',
    // Transport
    'uber': 'Transport',
    'ola': 'Transport',
    'rapido': 'Transport',
    'irctc': 'Transport',
    'metro': 'Transport',
    'petrol': 'Transport',
    'hp': 'Transport',
    'iocl': 'Transport',
    'bpcl': 'Transport',
    'fastag': 'Transport',
    'redbus': 'Transport',
    // Shopping
    'amazon': 'Shopping',
    'flipkart': 'Shopping',
    'myntra': 'Shopping',
    'ajio': 'Shopping',
    'meesho': 'Shopping',
    'nykaa': 'Shopping',
    'snapdeal': 'Shopping',
    'decathlon': 'Shopping',
    // Bills
    'airtel': 'Bills',
    'jio': 'Bills',
    'bsnl': 'Bills',
    'vi': 'Bills',
    'electricity': 'Bills',
    'bescom': 'Bills',
    'tatapower': 'Bills',
    'adani': 'Bills',
    'gas': 'Bills',
    'water': 'Bills',
    'broadband': 'Bills',
    'insurance': 'Bills',
    // Entertainment
    'netflix': 'Entertainment',
    'spotify': 'Entertainment',
    'bookmyshow': 'Entertainment',
    'hotstar': 'Entertainment',
    'prime': 'Entertainment',
    'youtube': 'Entertainment',
    'inox': 'Entertainment',
    'pvr': 'Entertainment',
    // Health
    'pharmacy': 'Health',
    'apollo': 'Health',
    'medplus': 'Health',
    'netmeds': 'Health',
    'pharmeasy': 'Health',
    'practo': 'Health',
    'hospital': 'Health',
    'tata1mg': 'Health',
    // Education
    'coursera': 'Education',
    'udemy': 'Education',
    'unacademy': 'Education',
    'byjus': 'Education',
    'school': 'Education',
    'college': 'Education',
    'university': 'Education',
  };

  /// Whether an SMS origin is a plausible institutional sender.
  ///
  /// A numeric origin is rejected outright — that is a person messaging the
  /// user, and parsing it would mine private conversations for figures.
  static bool isTrustedSender(String? address) {
    if (address == null) return false;
    final trimmed = address.trim();
    if (trimmed.isEmpty) return false;
    if (_numericSender.hasMatch(trimmed)) return false;
    if (_promotionalSender.hasMatch(trimmed)) return false;
    return _senderTokens.hasMatch(trimmed);
  }

  /// Parse a bank SMS or payment alert. Returns null when the message is not a
  /// completed transaction, or when its direction cannot be established.
  ///
  /// [sender] is the SMS originating address, absent for app notifications.
  /// [receivedAt] is when the message arrived; it settles the timestamp when
  /// the text carries only a date, or a date that belongs to something else.
  static UpiParseResult? parse(
    String sms, {
    String? sender,
    DateTime? receivedAt,
  }) {
    final text = sms.replaceAll('\u00A0', ' ').trim();
    if (text.isEmpty) return null;

    final origin = sender?.trim() ?? '';
    if (_numericSender.hasMatch(origin)) return null;
    if (_promotionalSender.hasMatch(origin)) return null;

    if (_neverSettled.any((pattern) => pattern.hasMatch(text))) return null;

    var events = text;
    for (final pattern in _notAnEvent) {
      events = events.replaceAllMapped(
        pattern,
        (match) => ' ' * (match.end - match.start),
      );
    }

    if (_isNotice(text, events)) return null;

    // Read after blanking: a failed payment that "will be refunded" has neither
    // gone through nor come back.
    final isReversal = _reversal.hasMatch(events);
    if (_failed.hasMatch(text) && !isReversal) return null;

    final movement = _findMovement(
      events,
      // Card names are blanked out of [events].
      toOwnCard: _paidOwnCard.hasMatch(text),
    );
    if (movement == null) return null;
    final direction = movement.direction;

    if (direction == 'credit' &&
        !isReversal &&
        !text.toLowerCase().contains('cashback') &&
        _cardBillPayment.hasMatch(text)) {
      return null;
    }

    final amount = _nearestAmount(text, movement);
    if (amount == null) return null;

    final accountLast4 = _extractAccount(text);
    final referenceNumber = _extractReference(text);

    final promo = _promotional.firstMatch(text);
    if (promo != null) {
      final vouched =
          accountLast4 != null ||
          referenceNumber != null ||
          _personalSettlement.hasMatch(text);
      final settledAt = movement.end > amount.end ? movement.end : amount.end;
      if (!vouched || promo.start < settledAt) return null;
    }

    // A shop's "payment received" text duplicates the bank's own alert, so an
    // origin that is not a bank has to at least name an account.
    final verified = isTrustedSender(origin);
    if (origin.isNotEmpty && !verified && accountLast4 == null) return null;

    final vpa = _vpaPattern.firstMatch(text)?.group(1);
    // An appended offer has its own "to" and "at", so it is not searched.
    final isCash =
        direction == 'debit' &&
        _atm.hasMatch(text) &&
        text.toLowerCase().contains('withdraw');
    final merchant = isCash
        ? 'Cash withdrawal'
        : _extractMerchant(
            promo == null ? text : text.substring(0, promo.start),
            direction,
          );

    return UpiParseResult(
      amount: amount.value,
      direction: direction,
      vpa: vpa,
      merchant: merchant,
      accountLast4: accountLast4,
      date: _settleTimestamp(_extractDateTime(text), receivedAt),
      referenceNumber: referenceNumber,
      bankName: _detectBank(text, sender),
      instrument: _detectInstrument(text),
      senderVerified: verified,
      rawText: text,
      suggestedCategory: _suggestCategory([merchant, vpa]),
    );
  }

  /// The direction, and where in the message it is stated.
  ///
  /// Never defaults: an unqualified amount booked as a debit turns every stray
  /// figure into a fabricated expense.
  static _Movement? _findMovement(String text, {required bool toOwnCard}) {
    final reversed = _reversed.firstMatch(text);
    if (reversed != null) return _Movement.of('credit', reversed);

    if (!_userPaid.hasMatch(text) && !toOwnCard) {
      final incoming = _paidToUser.firstMatch(text);
      if (incoming != null) return _Movement.of('credit', incoming);
    }
    final reached = _reachedPayee.firstMatch(text);
    if (reached != null) return _Movement.of('debit', reached);

    final debit = _debitMarkers.firstMatch(text);
    final credit = _creditMarkers.firstMatch(text);

    if (debit == null && credit == null) {
      final completed = _completedPayment.firstMatch(text);
      return completed == null ? null : _Movement.of('debit', completed);
    }
    if (credit == null) return _Movement.of('debit', debit!);
    if (debit == null) return _Movement.of('credit', credit);
    // Whichever is stated first describes the user's side: "Salary credited …
    // transferred by ACME", "Rs 500 debited; RAHUL credited".
    return debit.start <= credit.start
        ? _Movement.of('debit', debit)
        : _Movement.of('credit', credit);
  }

  /// The figure stated closest to the movement, ignoring balances and limits.
  ///
  /// Taking the first figure instead picked up fees and cashback that happened
  /// to be mentioned ahead of the payment.
  static _Amount? _nearestAmount(String text, _Movement movement) {
    final abroad = _foreign.hasMatch(text);
    for (final pattern in _amountPatterns) {
      _Amount? best;
      var bestGap = 1 << 30;
      for (final match in pattern.allMatches(text)) {
        final lead = text.substring(
          match.start > 64 ? match.start - 64 : 0,
          match.start,
        );
        if (_balanceContext.hasMatch(lead)) continue;
        if (abroad && _feeContext.hasMatch(lead)) continue;
        if (_magnitude.hasMatch(text.substring(match.end))) continue;

        final value = double.tryParse(match.group(1)!.replaceAll(',', ''));
        if (value == null || value <= 0) continue;

        final gap = match.start >= movement.end
            ? match.start - movement.end
            : match.end <= movement.start
            ? movement.start - match.end
            : 0;
        if (gap < bestGap) {
          bestGap = gap;
          best = _Amount(value, match.end);
        }
      }
      if (best != null) return best;
    }
    return null;
  }

  /// "From" names the payer on a credit but the user's own account on a debit,
  /// so the two directions read different prepositions.
  static String? _extractMerchant(String text, String direction) {
    final patterns = direction == 'debit' ? _debitNames : _creditNames;
    for (final pattern in patterns) {
      for (final match in pattern.allMatches(text)) {
        final name = _cleanName(match.group(1));
        if (name != null) return name;
      }
    }
    return null;
  }

  static String? _cleanName(String? raw) {
    if (raw == null) return null;
    final name = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s\-*_]+|[\s\-*_]+$'), '');
    if (name.length < 2 || name.contains('@')) return null;
    if (RegExp(r'[A-Za-z]').allMatches(name).length < 2) return null;
    if (_notAName.hasMatch(name)) return null;
    return name;
  }

  static String? _extractAccount(String text) {
    for (final pattern in _accountPatterns) {
      final match = pattern.firstMatch(text);
      if (match != null) return match.group(1);
    }
    return null;
  }

  static String? _extractReference(String text) {
    for (final pattern in _refPatterns) {
      for (final match in pattern.allMatches(text)) {
        final raw = match.group(1)!;
        // A purely alphabetic capture is the next word, not a reference.
        if (RegExp(r'\d{4}').hasMatch(raw)) return raw;
      }
    }
    return null;
  }

  static ({DateTime at, bool hasTime})? _extractDateTime(String text) {
    Match? found;
    DateTime? day;

    final iso = _isoDate.firstMatch(text);
    if (iso != null) {
      day = _buildDate(iso.group(1), int.parse(iso.group(2)!), iso.group(3));
      if (day != null) found = iso;
    }
    if (day == null) {
      final named = _monthNameDate.firstMatch(text);
      if (named != null) {
        day = _buildDate(
          named.group(3),
          _monthNames[named.group(2)!.toLowerCase()],
          named.group(1),
        );
        if (day != null) found = named;
      }
    }
    if (day == null) {
      final numeric = _numericDate.firstMatch(text);
      if (numeric != null) {
        day = _buildDate(
          numeric.group(3),
          int.parse(numeric.group(2)!),
          numeric.group(1),
        );
        if (day != null) found = numeric;
      }
    }
    if (day == null || found == null) return null;

    final rest = text.replaceRange(found.start, found.end, ' ');
    final time = _timePattern.firstMatch(rest);
    if (time == null) return (at: day, hasTime: false);

    var hour = int.parse(time.group(1)!);
    final minute = int.parse(time.group(2)!);
    final second = int.tryParse(time.group(3) ?? '') ?? 0;
    final meridiem = time.group(4)?.toLowerCase();
    if (meridiem == 'pm' && hour < 12) hour += 12;
    if (meridiem == 'am' && hour == 12) hour = 0;
    if (hour > 23 || minute > 59 || second > 59) {
      return (at: day, hasTime: false);
    }
    return (
      at: DateTime(day.year, day.month, day.day, hour, minute, second),
      hasTime: true,
    );
  }

  /// Prefers the stated time only when it agrees with when the alert arrived.
  ///
  /// A bare date files the entry at midnight, and a date that belongs to an
  /// offer or a due date files it in the wrong month altogether.
  static DateTime? _settleTimestamp(
    ({DateTime at, bool hasTime})? stated,
    DateTime? receivedAt,
  ) {
    if (receivedAt == null) return stated?.at;
    if (stated == null || !stated.hasTime) return receivedAt;
    final drift = stated.at.difference(receivedAt);
    final plausible =
        drift < const Duration(minutes: 10) &&
        drift > const Duration(hours: -36);
    return plausible ? stated.at : receivedAt;
  }

  static DateTime? _buildDate(String? yearText, int? month, String? dayText) {
    var year = int.tryParse(yearText ?? '');
    final day = int.tryParse(dayText ?? '');
    if (year == null || month == null || day == null) return null;
    if (year < 100) year += 2000;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final built = DateTime(year, month, day);
    // DateTime rolls 31-02 forward into March instead of rejecting it.
    if (built.month != month || built.day != day) return null;
    return built;
  }

  static String? _detectInstrument(String text) {
    for (final entry in _instrumentPatterns.entries) {
      if (entry.value.hasMatch(text)) return entry.key;
    }
    return null;
  }

  static final _bankPatterns = {
    'SBI': RegExp(r'\bSBI\b|State\s*Bank|SBIINB|SBIUPI', caseSensitive: false),
    'HDFC': RegExp(r'HDFC', caseSensitive: false),
    'ICICI': RegExp(r'ICICI', caseSensitive: false),
    'Axis': RegExp(r'\bAxis\b', caseSensitive: false),
    'Kotak': RegExp(r'Kotak', caseSensitive: false),
    'Paytm': RegExp(r'Paytm', caseSensitive: false),
    'GPay': RegExp(r'GPay|Google\s*Pay', caseSensitive: false),
    'PhonePe': RegExp(r'PhonePe|PHONPE', caseSensitive: false),
    'BOB': RegExp(r'Bank\s*of\s*Baroda|\bBOB\b|BARB', caseSensitive: false),
    'PNB': RegExp(r'\bPNB\b|Punjab\s*National', caseSensitive: false),
    'Canara': RegExp(r'Canara|CNRB', caseSensitive: false),
    'Union Bank': RegExp(r'Union\s*Bank|UBIN', caseSensitive: false),
    'IDFC': RegExp(r'IDFC', caseSensitive: false),
    'Yes Bank': RegExp(r'Yes\s*Bank|YESBNK', caseSensitive: false),
    'IndusInd': RegExp(r'IndusInd|INDUS', caseSensitive: false),
    'Federal': RegExp(r'Federal\s*Bank|FDRL', caseSensitive: false),
    'RBL': RegExp(r'\bRBL\b', caseSensitive: false),
    'IDBI': RegExp(r'\bIDBI\b', caseSensitive: false),
  };

  /// Bank identity, preferring the sender header over the body: the header is
  /// assigned by the operator and cannot be spoofed by message content.
  /// Whether [label] only names a bank or payment app, not a party.
  static bool isInstitution(String label) {
    final name = label.trim().toLowerCase();
    return _bankPatterns.keys.any((bank) => bank.toLowerCase() == name);
  }

  static String? _detectBank(String text, String? sender) {
    if (sender != null && sender.trim().isNotEmpty) {
      for (final entry in _bankPatterns.entries) {
        if (entry.value.hasMatch(sender)) return entry.key;
      }
    }
    for (final entry in _bankPatterns.entries) {
      if (entry.value.hasMatch(text)) return entry.key;
    }
    return null;
  }

  /// Category hint from the counterparty only.
  ///
  /// Matching is scoped to the merchant and VPA rather than the whole message
  /// body because several keys are short enough to appear inside ordinary words
  /// ('vi' inside 'received', 'hp' inside 'shp').
  static String _suggestCategory(List<String?> labels) {
    for (final label in labels) {
      if (label == null || label.isEmpty) continue;
      final lower = label.toLowerCase();
      final tokens = lower.split(RegExp(r'[^a-z0-9]+'))
        ..removeWhere((t) => t.isEmpty);

      for (final entry in _vpaCategoryMap.entries) {
        final key = entry.key;
        final matched = key.length >= 4
            ? lower.contains(key)
            : tokens.contains(key);
        if (matched) return entry.value;
      }
    }
    return 'Other';
  }
}

class _Movement {
  const _Movement(this.direction, this.start, this.end);

  _Movement.of(String direction, Match match)
    : this(direction, match.start, match.end);

  final String direction;
  final int start;
  final int end;
}

class _Amount {
  const _Amount(this.value, this.end);

  final double value;
  final int end;
}
