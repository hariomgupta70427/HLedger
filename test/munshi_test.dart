import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/core/theme/app_theme.dart';
import 'package:hledger/models/transaction.dart';
import 'package:hledger/services/ai_chat_service.dart';
import 'package:hledger/services/appearance.dart';
import 'package:hledger/services/chat_history_service.dart';
import 'package:hledger/services/home_widget_service.dart';
import 'package:hledger/services/insights_engine.dart';
import 'package:hledger/services/munshi.dart';
import 'package:hledger/shared/charts/money_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 8, 21, 18);

Transaction _t(
  DateTime at,
  double amount,
  String label,
  String category, {
  bool income = false,
}) => Transaction(
  id: '$label$at$amount',
  userId: 'u',
  amount: amount,
  type: income ? 'income' : 'expense',
  category: category,
  description: label,
  timestamp: at,
);

final _entries = [
  _t(DateTime(2026, 8, 1), 50000, 'Salary', 'Work', income: true),
  _t(DateTime(2026, 8, 21, 9), 120, 'Zomato', 'Food'),
  _t(DateTime(2026, 8, 20, 9), 300, 'Zomato', 'Food'),
  _t(DateTime(2026, 8, 5, 9), 900, 'Uber', 'Transport'),
  _t(DateTime(2026, 7, 10, 9), 700, 'Swiggy', 'Food'),
  _t(DateTime(2026, 8, 25, 9), 5000, 'Planned', 'Food'),
];

LedgerInsights _insights({double? budget}) =>
    LedgerInsights.from(_entries, now: _now, monthlyBudget: budget);

LedgerAnswer _ask(Map<String, dynamic> ask, [Bhasha lang = Bhasha.en]) =>
    Munshi.answer(
      ask,
      insights: _insights(budget: 20000),
      transactions: _entries,
      lang: lang,
    );

void main() {
  group('answers from the ledger', () {
    test('adds up a category over a period, leaving out planned entries', () {
      final a = _ask({
        'metric': 'spent',
        'category': 'food',
        'period': 'month',
      });
      expect(a.figure, '₹420');
      expect(a.text, contains('2 entries'));
    });

    test('knows today, yesterday and last month apart', () {
      String? spent(String period) =>
          _ask({'metric': 'spent', 'period': period}).figure;
      expect(spent('today'), '₹120');
      expect(spent('yesterday'), '₹300');
      expect(spent('week'), '₹420');
      expect(spent('last_month'), '₹700');
      expect(spent('all'), '₹2,020');
    });

    test('finds a shop by name, the largest entry and the top category', () {
      expect(_ask({'metric': 'spent', 'party': 'zom'}).figure, '₹420');
      expect(_ask({'metric': 'biggest'}).text, contains('Uber'));
      expect(_ask({'metric': 'top'}).text, startsWith('Transport'));
      expect(_ask({'metric': 'received'}).figure, '₹50,000');
    });

    test('says when there is nothing, rather than showing zero', () {
      final a = _ask({'metric': 'spent', 'party': 'Blinkit'});
      expect(a.figure, isNull);
      expect(a.text, contains('Blinkit'));
    });

    test('survives a question that makes no sense', () {
      expect(_ask({}).figure, '₹1,320');
      expect(
        _ask({'metric': 7, 'category': [], 'period': null}).figure,
        isNotNull,
      );
    });

    test('answers in the language asked', () {
      final ask = {'metric': 'compare'};
      expect(_ask(ask).text, contains('last month'));
      expect(_ask(ask, Bhasha.hinglish).text, contains('Pichhle mahine'));
      expect(_ask(ask, Bhasha.hi).text, contains('पिछले महीने'));
    });
  });

  test('tells the three ways of writing apart', () {
    expect(Bhasha.of('How much did I spend on food?'), Bhasha.en);
    expect(Bhasha.of('kitna kharcha hua'), Bhasha.hinglish);
    expect(Bhasha.of('आज कितना खर्च हुआ'), Bhasha.hi);
  });

  group('without the AI', () {
    Map<String, dynamic>? read(String text) =>
        Munshi.readPlainly(text)?.items.single;

    test('writes down a plain payment', () {
      expect(read('Maine 200 ki chai pi'), {
        'amount': 200.0,
        'type': 'expense',
        'category': 'Food',
        'description': 'chai',
      });
      expect(read('500 petrol')?['category'], 'Transport');
      expect(read('paid 1.5k for shoes')?['amount'], 1500);
      expect(read('salary mila 45,000')?['type'], 'income');
      expect(read('₹80 doodh')?['category'], 'Food');
      expect(read('200 की चाय पी')?['category'], 'Food');
    });

    test('skips the AI only for what cannot mean anything else', () {
      bool sure(String text) =>
          Munshi.readPlainly(text, onlyIfSure: true) != null;
      expect(sure('120 auto'), isTrue);
      expect(sure('200 ki chai pi'), isTrue);
      expect(sure('salary mila 45000'), isTrue);
      expect(sure('age 25'), isFalse);
      expect(sure('90 kg'), isFalse);
      expect(sure('I paid 300 to the plumber today'), isFalse);
    });

    test('leaves alone what it could get wrong', () {
      for (final text in [
        'hello',
        '200 chai aur 500 petrol',
        'kitna kharcha hua 200 se zyada?',
        'kal 10 baje doctor',
        'remind me to pay 500',
        'my flight number is 6012 and it leaves in the evening',
        '2026',
      ]) {
        expect(Munshi.readPlainly(text), isNull, reason: text);
      }
    });
  });

  group('a reply from the server', () {
    test('of the older kind is still understood', () {
      final entry = AIChatResponse.fromJson({
        'action': 'ADD_TRANSACTION',
        'reply': 'ok',
        'data': {'amount': 200},
      }, Bhasha.en);
      expect(entry.items.single['amount'], 200);
      final asked = AIChatResponse.fromJson({
        'action': 'GET_BALANCE',
        'reply': 'ok',
        'data': null,
      }, Bhasha.en);
      expect(asked.action, 'ASK_LEDGER');
      expect(asked.ask, isNotNull);
      expect(asked.items, isEmpty);
    });

    test('of the wrong shape does no harm', () {
      final r = AIChatResponse.fromJson({
        'action': 3,
        'reply': ['x'],
        'items': [
          1,
          null,
          {'amount': 5},
        ],
        'data': 'no',
        'ask': [],
      }, Bhasha.en);
      expect(r.action, 'NONE');
      expect(r.reply, '');
      expect(r.items, [
        {'amount': 5},
      ]);
      expect(r.ask, isNull);
      expect(r.lang, Bhasha.en);
    });
  });

  group('chat history', () {
    ChatMessage message(String text) =>
        ChatMessage(text: text, isUser: true, timestamp: _now, figure: '₹5');

    test('is kept apart for each account on the phone', () async {
      SharedPreferences.setMockInitialValues({});
      await ChatHistoryService.saveChatHistory('a', [message('mine')]);
      expect(await ChatHistoryService.loadChatHistory('b'), isEmpty);
      final mine = await ChatHistoryService.loadChatHistory('a');
      expect(mine.single.text, 'mine');
      expect(mine.single.figure, '₹5');
      await ChatHistoryService.clearChatHistory();
      expect(await ChatHistoryService.loadChatHistory('a'), isEmpty);
    });

    test('from before the private flag never reaches the AI', () {
      ChatMessage old(bool isUser) => ChatMessage.fromJson({
        'text': 'Balance: ₹5,000',
        'isUser': isUser,
        'timestamp': '2026-08-01T10:00:00',
      });
      expect(old(false).isPrivate, isTrue);
      expect(old(true).isPrivate, isFalse);
    });

    test('from before accounts were kept apart is carried over once', () async {
      SharedPreferences.setMockInitialValues({
        'chat_history':
            '[{"text":"old","isUser":true,"timestamp":"2026-08-01T10:00:00"}]',
      });
      final carried = await ChatHistoryService.loadChatHistory('a');
      expect(carried.single.text, 'old');
      expect(await ChatHistoryService.loadChatHistory('b'), isEmpty);
    });
  });

  group('money flow', () {
    const food = CategorySpend('Food', 600, 0.6, 0);
    const bills = CategorySpend('Bills', 390, 0.39, 0);
    const tiny = CategorySpend('Other', 10, 0.01, 0);

    test('ends add up to what came in', () {
      final ends = flowEnds(2000, const [food, bills, tiny]);
      expect(ends.map((e) => e.label), [
        'Food',
        'Bills',
        'Everything else',
        'Still with you',
      ]);
      expect(ends.fold(0.0, (sum, e) => sum + e.amount), 2000);
    });

    test('add up to what went out when that is more', () {
      final ends = flowEnds(500, const [food, bills, tiny]);
      expect(ends.any((e) => e.isKept), isFalse);
      expect(ends.fold(0.0, (sum, e) => sum + e.amount), 1000);
      expect(flowEnds(0, const []), isEmpty);
    });
  });

  group('look and feel', () {
    test('survives a restart, and unreadable values', () async {
      SharedPreferences.setMockInitialValues({});
      final look = Appearance.instance;
      await look.load();
      final first = look.order.first;
      look.change(() {
        look.rang = Rang.jamun;
        look.mode = ThemeMode.dark;
        look.hidden = {first};
        look.widgetHidesAmounts = true;
      });
      await pumpEventQueue();
      look
        ..rang = Rang.mor
        ..mode = ThemeMode.light
        ..hidden = {};
      await look.load();
      expect(look.rang, Rang.jamun);
      expect(look.mode, ThemeMode.dark);
      expect(look.shown, isNot(contains(first)));
      expect(look.shown.length, HomePart.values.length - 1);
    });

    test('text stays readable in every colour, light and dark', () {
      double contrast(Color a, Color b) {
        final x = a.computeLuminance() + 0.05;
        final y = b.computeLuminance() + 0.05;
        return x > y ? x / y : y / x;
      }

      for (final rang in Rang.values) {
        for (final brightness in Brightness.values) {
          final c = Palette.of(rang, brightness);
          for (final (ink, paper) in [
            (c.ink, c.background),
            (c.ink, c.surface),
            (c.quiet, c.background),
            (c.quiet, c.surface),
            (c.accent, c.background),
            (c.accent, c.surface),
            (c.onAccent, c.accent),
            (const Color(0xFFFFFFFF), c.field),
            (c.red, c.surface),
            (c.green, c.surface),
          ]) {
            expect(contrast(c.faint, c.background), greaterThanOrEqualTo(3));
            expect(
              contrast(ink, paper),
              greaterThanOrEqualTo(4.5),
              reason: '$rang $brightness $ink on $paper',
            );
          }
        }
      }
    });
  });

  group('home screen widget', () {
    test('shows the figure that was chosen', () {
      final i = _insights(budget: 20000);
      final today = HomeWidgetService.widgetLead(i, WidgetFigure.today);
      expect(today.caption, 'Left for today');
      expect(today.level, inInclusiveRange(0, 1));
      final month = HomeWidgetService.widgetLead(i, WidgetFigure.month);
      expect(month.amount, 20000 - 1320);
      final spent = HomeWidgetService.widgetLead(i, WidgetFigure.spent);
      expect(spent.amount, 120);
    });
  });

  test('a spend tried today shrinks tomorrow by its share', () {
    final i = _insights(budget: 20000);
    final before = i.tomorrowAfter(0)!;
    expect(
      i.tomorrowAfter(1000),
      closeTo(before - 1000 / (i.daysLeft - 1), 1e-6),
    );
    expect(i.tomorrowAfter(1e9), 0);
  });
}
