import '../core/format/money.dart';
import '../models/transaction.dart';
import 'ai_chat_service.dart';
import 'insights_engine.dart';
import 'transaction_classifier.dart';

/// The language of a reply, following the user's own message.
enum Bhasha {
  en,
  hinglish,
  hi;

  static Bhasha? named(Object? code) =>
      values.where((b) => b.name == code).firstOrNull;

  static final _devanagari = RegExp(r'[\u0900-\u097F]');
  static final _roman = RegExp(
    r'\b(hai|hain|ka|ki|ke|ko|mein|maine|mene|kitna|kitni|kitne|kharch\w*|'
    r'aaj|kal|diya|diye|liya|li|kya|kaise|kahan|kaha|nahi|haan|aur|mera|meri|'
    r'mujhe|tum|aap|bhai|yaar|gaya|gaye|gayi|hua|hue|raha|rahi|paisa|paise|'
    r'rupaye|rupay|mila|mile|aaya|aaye|namaste|chai|bacha|bache)\b',
    caseSensitive: false,
  );

  static Bhasha of(String text) => _devanagari.hasMatch(text)
      ? hi
      : _roman.hasMatch(text)
      ? hinglish
      : en;

  String pick(String en, String hinglish, String hi) => switch (this) {
    Bhasha.en => en,
    Bhasha.hinglish => hinglish,
    Bhasha.hi => hi,
  };
}

/// An answer from the ledger: the figure asked for, and a sentence around it.
class LedgerAnswer {
  const LedgerAnswer(this.text, {this.figure});

  final String text;
  final String? figure;
}

/// Answers questions about the user's money on the phone itself. The AI only
/// works out what is being asked; the figures never leave the device.
class Munshi {
  const Munshi._();

  static LedgerAnswer answer(
    Map<String, dynamic> ask, {
    required LedgerInsights insights,
    required List<Transaction> transactions,
    required Bhasha lang,
  }) {
    final i = insights;
    final metric = '${ask['metric'] ?? ''}';
    switch (metric) {
      case 'safe':
        return _safe(i, lang);
      case 'balance':
        return LedgerAnswer(
          lang.pick(
            'Everything received less everything spent, as recorded here. Your '
                'bank balance can differ.',
            'Jitna aaya usme se jitna gaya, khaate ke hisaab se. Bank balance '
                'alag ho sakta hai.',
            'जितना आया उसमें से जितना गया, खाते के हिसाब से। बैंक बैलेंस अलग '
                'हो सकता है।',
          ),
          figure: Money.rupees(i.balance),
        );
      case 'bills':
        return _bills(i, lang);
      case 'compare':
        return _compare(i, lang);
    }

    final party = _text(ask['party']);
    final wanted = _text(ask['category']);
    final category = TransactionClassifier.categories
        .where((c) => c.toLowerCase() == wanted?.toLowerCase())
        .firstOrNull;
    final (period, name) = _period('${ask['period'] ?? ''}', i.now, lang);
    final income = metric == 'received';
    final found = [
      for (final t in transactions)
        if (t.isIncome == income &&
            !t.timestamp.isAfter(i.now) &&
            period(t.timestamp) &&
            (category == null || t.category == category) &&
            (party == null || _mentions(t, party)))
          t,
    ];
    final about = party ?? category;

    if (found.isEmpty) {
      final what = about == null ? '' : ' ($about)';
      return LedgerAnswer(
        lang.pick(
          'Nothing recorded for $name$what.',
          '$name ka kuch likha nahi hai$what.',
          '$name का कुछ लिखा नहीं है$what।',
        ),
      );
    }

    if (metric == 'biggest') {
      final top = found.reduce((a, b) => a.amount >= b.amount ? a : b);
      final day = '${top.timestamp.day}/${top.timestamp.month}';
      return LedgerAnswer(
        lang.pick(
          '${top.displayLabel}, on $day. The biggest of $name.',
          '${top.displayLabel}, $day ko. $name ka sabse bada kharcha.',
          '${top.displayLabel}, $day को। $name का सबसे बड़ा ख़र्च।',
        ),
        figure: Money.rupees(top.amount),
      );
    }

    final total = found.fold(0.0, (sum, t) => sum + t.amount);
    if (metric == 'top') {
      final by = <String, double>{};
      for (final t in found) {
        by[t.category] = (by[t.category] ?? 0) + t.amount;
      }
      final ranked = by.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final first = ranked.first;
      final share = (first.value / total * 100).round();
      final others = [
        for (final e in ranked.skip(1).take(2))
          '${e.key} ${Money.rupees(e.value)}',
      ].join(', ');
      final then = others.isEmpty
          ? ''
          : lang.pick(
              ' Then $others.',
              ' Uske baad $others.',
              ' उसके बाद $others।',
            );
      return LedgerAnswer(
        lang.pick(
              '${first.key} took the most of $name, $share% of it.',
              '$name sabse zyada ${first.key} pe gaya, $share%.',
              '$name सबसे ज़्यादा ${first.key} पर गया, $share%।',
            ) +
            then,
        figure: Money.rupees(first.value),
      );
    }

    final count = found.length;
    final forWhat = about == null ? '' : '$about, ';
    final average = count >= 4 ? Money.rupees(total / count) : null;
    return LedgerAnswer(
      lang.pick(
        '$forWhat$name, in $count ${count == 1 ? 'entry' : 'entries'}.'
            '${average == null ? '' : ' About $average each time.'}',
        '$forWhat$name, $count baar mein.'
            '${average == null ? '' : ' Har baar lagbhag $average.'}',
        '$forWhat$name, $count बार में।'
            '${average == null ? '' : ' हर बार लगभग $average।'}',
      ),
      figure: Money.rupees(total),
    );
  }

  static LedgerAnswer _safe(LedgerInsights i, Bhasha lang) {
    final safe = i.safeToSpend;
    if (safe == null) {
      return LedgerAnswer(
        lang.pick(
          'Set a monthly budget and I can tell you what is safe each day.',
          'Mahine ka budget set kar do, phir main roz bata dunga kitna kharch '
              'karna theek hai.',
          'महीने का बजट तय कर दीजिए, फिर मैं रोज़ बता दूँगा कि कितना ख़र्च करना '
              'ठीक है।',
        ),
      );
    }
    if (safe < 0) {
      return LedgerAnswer(
        lang.pick(
          'over for today. Go easy tomorrow and the month still works out.',
          'zyada ho gaya aaj. Kal thoda sambhal lo, mahina phir bhi nikal '
              'jaayega.',
          'आज ज़्यादा हो गया। कल थोड़ा सँभाल लीजिए, महीना फिर भी निकल जाएगा।',
        ),
        figure: Money.rupees(-safe),
      );
    }
    final bills = i.upcomingTotal;
    return LedgerAnswer(
      lang.pick(
        'left for today.'
            '${bills > 0 ? ' Bills of ${Money.rupees(bills)} are already set aside.' : ''}',
        'aaj aur kharch kar sakte ho.'
            '${bills > 0 ? ' Aane wale bill ke ${Money.rupees(bills)} alag rakhe hain.' : ''}',
        'आज और ख़र्च कर सकते हैं।'
            '${bills > 0 ? ' आने वाले बिल के ${Money.rupees(bills)} अलग रखे हैं।' : ''}',
      ),
      figure: Money.rupees(safe),
    );
  }

  static LedgerAnswer _bills(LedgerInsights i, Bhasha lang) {
    if (i.upcoming.isEmpty) {
      return LedgerAnswer(
        lang.pick(
          'No regular bills left this month, as far as the ledger can tell.',
          'Is mahine ka koi regular bill baaki nahi dikh raha.',
          'इस महीने का कोई नियमित बिल बाक़ी नहीं दिख रहा।',
        ),
      );
    }
    final list = [
      for (final c in i.upcoming.take(3))
        '${c.label} ${Money.rupees(c.amount)} (${c.nextDate.day}/${c.nextDate.month})',
    ].join(', ');
    return LedgerAnswer(
      lang.pick(
        'still to come this month: $list.',
        'is mahine aur jaane hain: $list.',
        'इस महीने और जाने हैं: $list।',
      ),
      figure: Money.rupees(i.upcomingTotal),
    );
  }

  static LedgerAnswer _compare(LedgerInsights i, Bhasha lang) {
    final before = i.lastMonthByNow;
    if (before == null) {
      return LedgerAnswer(
        lang.pick(
          'spent this month. There is no last month to compare it with yet.',
          'is mahine kharch hue. Compare karne ko pichhla mahina abhi nahi hai.',
          'इस महीने ख़र्च हुए। तुलना के लिए पिछला महीना अभी नहीं है।',
        ),
        figure: Money.rupees(i.monthSpent),
      );
    }
    final gap = i.monthSpent - before;
    final by = Money.rupees(gap.abs());
    final then = Money.rupees(before);
    return LedgerAnswer(
      gap.abs() < 1
          ? lang.pick(
              'so far, level with last month.',
              'ab tak, bilkul pichhle mahine jitna.',
              'अब तक, बिल्कुल पिछले महीने जितना।',
            )
          : lang.pick(
              'so far, $by ${gap > 0 ? 'more' : 'less'} than the $then you had '
                  'spent by this day last month.',
              'ab tak. Pichhle mahine isi din tak $then the, yaani $by '
                  '${gap > 0 ? 'zyada' : 'kam'}.',
              'अब तक। पिछले महीने इसी दिन तक $then थे, यानी $by '
                  '${gap > 0 ? 'ज़्यादा' : 'कम'}।',
            ),
      figure: Money.rupees(i.monthSpent),
    );
  }

  static String? _text(Object? value) {
    final text = value is String ? value.trim() : '';
    return text.isEmpty || text.toLowerCase() == 'null' ? null : text;
  }

  static bool _mentions(Transaction t, String party) {
    final wanted = party.toLowerCase();
    return [
      t.description,
      t.person,
    ].any((name) => name != null && name.toLowerCase().contains(wanted));
  }

  static (bool Function(DateTime), String) _period(
    String code,
    DateTime now,
    Bhasha lang,
  ) {
    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    bool sameMonth(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month;
    switch (code) {
      case 'today':
        return ((t) => sameDay(t, now), lang.pick('today', 'aaj', 'आज'));
      case 'yesterday':
        final day = DateTime(now.year, now.month, now.day - 1);
        return ((t) => sameDay(t, day), lang.pick('yesterday', 'kal', 'कल'));
      case 'week':
        final from = DateTime(now.year, now.month, now.day - 6);
        return (
          (t) => !t.isBefore(from),
          lang.pick('the last 7 days', 'pichhle 7 din', 'पिछले 7 दिन'),
        );
      case 'last_month':
        final month = DateTime(now.year, now.month - 1);
        return (
          (t) => sameMonth(t, month),
          lang.pick('last month', 'pichhle mahine', 'पिछले महीने'),
        );
      case 'all':
        return ((_) => true, lang.pick('all time', 'ab tak', 'अब तक'));
      default:
        return (
          (t) => sameMonth(t, now),
          lang.pick('this month', 'is mahine', 'इस महीने'),
        );
    }
  }

  // ── Without the AI ──

  static final _money = RegExp(
    r'(?:₹|rs\.?|inr)?\s*(\d[\d,]*(?:\.\d+)?)\s*(k|hazaar|hazar|lakh|lac)?\b'
    r'\s*(?:rupees|rupaye|rupay|rs|₹)?',
    caseSensitive: false,
  );
  static final _spentWords = RegExp(
    r'\b(spent|paid|bought|kharch\w*|diya|diye|kharid\w*|li|liya|liye|pi|piya|'
    r'khaya|khayi|bhara|bharwaya|dala|dalwaya|bill|recharge)\b|'
    r'ख़?र्च|दिया|दिए|ली|लिया|लिए|पी|खाया',
    caseSensitive: false,
  );
  static final _receivedWords = RegExp(
    r'\b(received|got|salary|refund|mila|mile|mili|aaya|aaye|aayi|credited)\b|'
    r'मिला|मिले|मिली|आया|आए|वेतन',
    caseSensitive: false,
  );
  static final _notNow = RegExp(
    r'\?|\b(remind|yaad|kitna|kitni|kitne|how much|tomorrow|kal|parso|'
    r'yesterday|udhaar|budget|limit)\b|कितना|कितने|याद|कल|परसों',
    caseSensitive: false,
  );
  static final _filler = RegExp(
    r'\b(i|maine|mene|main|aaj|today|for|on|of|to|the|a|an|ka|ki|ke|ko|pe|par|'
    r'mein|me|se|from|hai|hain|tha|the|my|mera|meri|spent|paid|bought|'
    r'kharch\w*|diya|diye|liya|liye|li|pi|piya|khaya|khayi|bhara|dala|'
    r'received|got|mila|mile|mili|aaya|aaye|aayi|rs|rupees|rupaye)\b|'
    r'मैंने|आज|का|की|के|को|में|पर|से',
    caseSensitive: false,
  );

  /// Reads a plain "200 chai" when the AI cannot be reached, so the one thing
  /// people come here to do still works offline. Anything less certain than one
  /// amount and a word for what it was returns null.
  ///
  /// With [onlyIfSure] it is held to the few words nobody could mean otherwise,
  /// which are then written down at once instead of waiting for the AI.
  static AIChatResponse? readPlainly(String text, {bool onlyIfSure = false}) {
    if (_notNow.hasMatch(text)) return null;
    final amounts = _money.allMatches(text).toList();
    if (amounts.length != 1) return null;
    final match = amounts.single;
    final base = double.tryParse(match[1]!.replaceAll(',', ''));
    if (base == null) return null;
    final amount =
        base *
        switch (match[2]?.toLowerCase()) {
          null => 1,
          'lakh' || 'lac' => 100000,
          _ => 1000,
        };
    if (amount <= 0) return null;

    final income = _receivedWords.hasMatch(text);
    final words = text
        .replaceRange(match.start, match.end, ' ')
        .replaceAll(_filler, ' ')
        .replaceAll(RegExp(r'[.,!।]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final count = words.isEmpty ? 0 : words.split(' ').length;
    final sure = income || _spentWords.hasMatch(text);
    if (count == 0 ? !sure : count > (sure ? 5 : 3)) return null;

    final category = TransactionClassifier.categoryFor(words);
    if (onlyIfSure &&
        (text.trim().split(RegExp(r'\s+')).length > 4 ||
            (category == 'Other' && !sure))) {
      return null;
    }

    final lang = Bhasha.of(text);
    final replies = [
      lang.pick(
        'Here it is. Check it and save.',
        'Likh liya. Dekh lo, phir save kar do.',
        'लिख लिया। देख लीजिए, फिर सेव कर दीजिए।',
      ),
      lang.pick(
        'Got it. Does this look right?',
        'Theek hai, aise likhun?',
        'ठीक है, ऐसे लिखूँ?',
      ),
      lang.pick(
        'Noted down. Save it if it is right.',
        'Ho gaya. Sahi lage toh save kar do.',
        'हो गया। सही लगे तो सेव कर दीजिए।',
      ),
    ];
    return AIChatResponse(
      action: 'ADD_TRANSACTION',
      lang: lang,
      reply: replies[(amount + words.length).round() % replies.length],
      items: [
        {
          'amount': amount,
          'type': income ? 'income' : 'expense',
          'category': category,
          'description': words,
        },
      ],
    );
  }
}
