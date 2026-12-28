import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/core/theme/app_theme.dart';
import 'package:hledger/features/account/account_screen.dart';
import 'package:hledger/features/account/look_screen.dart';
import 'package:hledger/features/auth/welcome_screen.dart';
import 'package:hledger/features/brief/brief_screen.dart';
import 'package:hledger/features/chat/chat_screen.dart';
import 'package:hledger/features/compliance/prominent_disclosure_dialog.dart';
import 'package:hledger/features/detection/detection_screen.dart';
import 'package:hledger/features/detection/inbox_screen.dart';
import 'package:hledger/features/entry/entry_sheet.dart';
import 'package:hledger/features/home/app_shell.dart';
import 'package:hledger/features/home/budget_sheet.dart';
import 'package:hledger/features/home/dock.dart';
import 'package:hledger/features/insights/category_screen.dart';
import 'package:hledger/features/insights/insights_screen.dart';
import 'package:hledger/features/khaata/khaata_screen.dart';
import 'package:hledger/features/tasks/task_sheet.dart';
import 'package:hledger/features/tasks/tasks_screen.dart';
import 'package:hledger/models/task.dart';
import 'package:hledger/models/transaction.dart';
import 'package:hledger/providers/app_provider.dart';
import 'package:hledger/services/ai_chat_service.dart';
import 'package:hledger/services/ledger_preferences.dart';
import 'package:hledger/services/munshi.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pass --dart-define=SHOTS=folder to also save what each screen looks like.
const _shots = String.fromEnvironment('SHOTS');

final _now = DateTime(2026, 8, 21, 18, 20);
var _next = 0;

Transaction _t(
  DateTime at,
  double amount,
  String label,
  String category, {
  bool income = false,
  double? confidence,
  String? origin,
}) => Transaction(
  id: 't${_next++}',
  userId: 'preview',
  amount: amount,
  type: income ? 'income' : 'expense',
  category: category,
  description: label,
  timestamp: at,
  confidence: confidence,
  origin: origin,
);

List<Transaction> _ledger() {
  final list = <Transaction>[];
  for (var month = 5; month <= 8; month++) {
    final last = month == 8 ? 21 : 30;
    void add(
      int day,
      int hour,
      double amount,
      String label,
      String category, {
      bool income = false,
    }) {
      if (day <= last) {
        list.add(
          _t(
            DateTime(2026, month, day, hour),
            amount,
            label,
            category,
            income: income,
          ),
        );
      }
    }

    add(1, 10, 62000, 'Salary', 'Work', income: true);
    add(3, 9, 14000, 'Rent', 'Bills');
    add(12, 8, month < 8 ? 499 : 649, 'Netflix', 'Entertainment');
    add(25, 11, 1840, 'Tata Power', 'Bills');
    add(27, 11, 799, 'Airtel', 'Bills');
    for (var day = 1; day <= last; day++) {
      if (day % 2 == 0) add(day, 9, 40, 'Chai Point', 'Food');
      if (day % 3 == 0) add(day, 20, 260.0 + day * 7, 'Swiggy', 'Food');
      if (day % 4 == 0) add(day, 18, 120.0 + day * 3, 'Uber', 'Transport');
      if (day % 9 == 0) add(day, 16, 900.0 + day * 40, 'Amazon', 'Shopping');
    }
  }
  return list..sort((a, b) => b.timestamp.compareTo(a.timestamp));
}

AppProvider _full() => AppProvider.preview(
  now: _now,
  transactions: _ledger(),
  pending: [
    _t(
      _now,
      1249,
      'Reliance Smart Bazaar',
      'Shopping',
      confidence: 0.95,
      origin: 'VM-HDFCBK-S',
    ),
    _t(_now, 80, 'Ramesh Kumar', 'Other', confidence: 0.4),
    _t(_now, 3000, 'Priya', 'Friends & Family', income: true, confidence: 0.9),
  ],
  tasks: [
    Task(
      id: 'a',
      userId: 'preview',
      title: 'Pay credit card bill before the due date',
      priority: 'high',
      dueDate: DateTime(2026, 8, 21),
      createdAt: _now,
    ),
    Task(id: 'b', userId: 'preview', title: 'Call the bank', createdAt: _now),
    Task(
      id: 'c',
      userId: 'preview',
      title: 'Renew bike insurance',
      completed: true,
      createdAt: _now,
    ),
  ],
  preferences: LedgerPreferences(
    monthlyBudget: 34000,
    categoryLimits: const {'Food': 3000},
    checkIns: {'2026-08-18', '2026-08-19', '2026-08-20'},
  ),
);

AppProvider _empty() => AppProvider.preview(now: _now);

/// Answers as the server would, without one.
class _FakeAi extends AiChatService {
  _FakeAi(this.answers);

  final List<AIChatResponse> answers;
  final sent = <List<Map<String, dynamic>>>[];

  @override
  Future<AIChatResponse> sendMessage(
    List<Map<String, dynamic>> history,
    String userMessage,
  ) async {
    sent.add(history);
    return answers.removeAt(0);
  }
}

Widget _opens(Future<void> Function(BuildContext) open) => Builder(
  builder: (context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => open(context));
    return const Scaffold();
  },
);

Widget _page(Widget child) => Scaffold(body: SafeArea(child: child));

final Map<String, (Widget Function(), AppProvider Function())> _screens = {
  'welcome': (() => const WelcomeScreen(), _empty),
  'email': (() => const EmailScreen(), _empty),
  'home': (() => const AppShell(), _full),
  'home_empty': (() => const AppShell(), _empty),
  'khaata': (() => _page(const KhaataScreen()), _full),
  'khaata_empty': (() => _page(const KhaataScreen()), _empty),
  'insights': (() => _page(const InsightsScreen()), _full),
  'insights_empty': (() => _page(const InsightsScreen()), _empty),
  'category': (() => const CategoryScreen(category: 'Food'), _full),
  'chat': (() => _page(const ChatScreen()), _full),
  'tasks': (() => _page(const TasksScreen()), _full),
  'tasks_empty': (() => _page(const TasksScreen()), _empty),
  'inbox': (() => const InboxScreen(), _full),
  'inbox_empty': (() => const InboxScreen(), _empty),
  'brief': (() => const BriefScreen(), _full),
  'detection': (() => const DetectionScreen(), _full),
  'look': (() => const LookScreen(), _full),
  'account': (() => const AccountScreen(), _full),
  'entry_sheet': (() => _opens(EntrySheet.add), _full),
  'budget_sheet': (() => _opens(BudgetSheet.open), _full),
  'task_sheet': (() => _opens(TaskSheet.add), _full),
  'disclosure': (
    () => _opens((c) async => ProminentDisclosure.showForSms(c)),
    _full,
  ),
};

final _root = GlobalKey();

bool _detecting = true;

Future<void> _show(
  WidgetTester tester,
  String name, {
  required Size size,
  double textScale = 1,
  Palette? palette,
}) async {
  final (screen, provider) = _screens[name]!;
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: ChangeNotifierProvider(
        create: (_) => provider(),
        child: MaterialApp(
          theme: AppTheme.use(
            palette ?? Palette.of(Rang.mor, Brightness.light),
          ),
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: screen(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  if (_shots.isEmpty) return;
  await tester.runAsync(() async {
    final box =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (family, files) in const [
      ('Anek', ['Regular', 'Medium', 'SemiBold', 'Bold']),
      ('AnekWide', ['SemiBold', 'Bold']),
      ('AnekDevanagari', ['Regular', 'SemiBold']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$family-$file.ttf'));
      }
      await loader.load();
    }
    for (final style in const ['Bold', 'Fill', 'Regular']) {
      final name = 'packages/phosphor_flutter/Phosphor$style';
      final file = style == 'Regular' ? 'Phosphor' : 'Phosphor-$style';
      final loader = FontLoader(name)
        ..addFont(
          rootBundle.load('packages/phosphor_flutter/lib/fonts/$file.ttf'),
        );
      await loader.load();
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('hledger/notification_capture'),
      (call) async => call.method == 'health'
          ? {
              'notificationAccess': _detecting,
              'smsAccess': _detecting,
              'listenerConnected': _detecting,
              'hasAutostartSetting': true,
              'canPostAlerts': true,
            }
          : null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (_) async => null,
    );
    messenger.setMockStreamHandler(
      const EventChannel('home_widget/updates'),
      MockStreamHandler.inline(onListen: (_, __) {}),
    );
  });

  for (final name in _screens.keys) {
    testWidgets('$name fits a normal phone', (tester) async {
      await _show(tester, name, size: const Size(390, 844));
      expect(tester.takeException(), isNull);
      await _save(tester, name);
    });

    testWidgets('$name fits a small phone with large text', (tester) async {
      await _show(tester, name, size: const Size(320, 568), textScale: 1.6);
      expect(tester.takeException(), isNull);
      await _save(tester, 'large/$name');
    });
  }

  for (final (index, name) in ['home', 'insights', 'chat', 'look'].indexed) {
    testWidgets('$name in the dark', (tester) async {
      await _show(
        tester,
        name,
        size: const Size(390, 844),
        palette: Palette.of(Rang.values[index], Brightness.dark),
      );
      expect(tester.takeException(), isNull);
      await _save(tester, 'dark/$name');
    });
  }

  for (final name in ['home', 'insights', 'khaata']) {
    testWidgets('$name renders to its end', (tester) async {
      await _show(tester, name, size: const Size(390, 844));
      for (var page = 1; page <= 5; page++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -640));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(tester.takeException(), isNull);
        await _save(tester, '${name}_$page');
      }
    });
  }

  testWidgets('detection before it is turned on', (tester) async {
    _detecting = false;
    addTearDown(() => _detecting = true);
    await _show(tester, 'detection', size: const Size(390, 844));
    expect(find.text('Turn it on'), findsOneWidget);
    await _save(tester, 'detection_off');
    await _show(
      tester,
      'detection',
      size: const Size(320, 568),
      textScale: 1.6,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs slide under the finger, on the page and on the dock', (
    tester,
  ) async {
    await _show(tester, 'home', size: const Size(390, 844));
    Future<AppTab> settled() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      return tester.widget<Dock>(find.byType(Dock)).current;
    }

    await tester.fling(
      find.text('Friday, 21 August'),
      const Offset(-300, 0),
      1200,
    );
    expect(await settled(), AppTab.khaata);

    // A slide that starts on an entry changes the tab. It must not delete it.
    final entry = find.descendant(
      of: find.byType(KhaataScreen),
      matching: find.text('Uber'),
    );
    await tester.fling(entry.first, const Offset(-300, 0), 1200);
    expect(await settled(), AppTab.insights);
    expect(find.text('Undo'), findsNothing);

    // Two slots along the dock is two tabs. Halfway, the mark is in between.
    const slot = (390 - 28 - 76 - 16) / 5;
    final dock = tester.getCenter(find.byType(Dock)) - const Offset(40, -10);
    final finger = await tester.startGesture(dock);
    await finger.moveBy(const Offset(-20, 0));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(-slot / 4, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _save(tester, 'sliding');
    for (var i = 0; i < 2; i++) {
      await finger.moveBy(const Offset(-slot / 4, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    expect(await settled(), AppTab.home);

    await tester.tap(find.bySemanticsLabel('Tasks').last);
    expect(await settled(), AppTab.tasks);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chat: talk, a question, then two payments', (tester) async {
    final ai = _FakeAi([
      const AIChatResponse(
        action: 'NONE',
        reply:
            'Lag raha hai din ne poora nichod liya, {name}. Kaam zyada tha, '
            'ya bas dimaag thak gaya?',
      ),
      const AIChatResponse(
        action: 'ASK_LEDGER',
        reply: 'Khaata khol ke dekhta hoon.',
        ask: {'metric': 'safe'},
      ),
      const AIChatResponse(
        action: 'ADD_TRANSACTION',
        reply: 'Dono likh liye hain. Ek nazar daal lo.',
        items: [
          {
            'amount': 200,
            'type': 'expense',
            'category': 'Food',
            'description': 'Chai',
          },
          {
            'amount': 500,
            'type': 'expense',
            'category': 'Nonsense',
            'description': 'Petrol',
          },
          {'amount': 'lots'},
        ],
      ),
      const AIChatResponse(
        action: 'NONE',
        reply: 'offline',
        failed: true,
        lang: Bhasha.en,
      ),
    ]);
    _screens['munshi_talk'] = (() => _page(ChatScreen(ai: ai)), _full);
    await _show(tester, 'munshi_talk', size: const Size(390, 844));

    Future<void> say(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }

    await say('Aaj bahut thak gaya');
    expect(find.textContaining('nichod liya. Kaam'), findsOneWidget);
    await say('Aaj kitna kharch kar sakta hoon?');
    expect(find.text('₹561'), findsOneWidget);
    await say('200 chai aur 500 petrol');
    expect(find.text('Save all 2'), findsOneWidget);
    expect(
      tester.getRect(find.text('Save all 2')).bottom,
      lessThan(tester.getRect(find.byType(TextField)).top),
    );
    await _save(tester, 'munshi_talk');

    final everything = ai.sent.expand((h) => h).map((m) => m['content']);
    expect(everything.any((text) => '$text'.contains('561')), isFalse);
    expect(
      everything.any((text) => '$text'.contains('kharch kar sakte')),
      isFalse,
    );

    await tester.tap(find.byTooltip('Remove ₹500'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
    // With the keyboard up there is little room, and Save must still show.
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await say('60 chai');
    expect(find.text('₹60'), findsOneWidget);
    expect(
      tester.getRect(find.text('Save')).bottom,
      lessThan(tester.getRect(find.byType(TextField)).top),
    );
    tester.view.resetViewInsets();
    await say('Maine aaj subah 120 auto ka diya');
    expect(find.text('₹120'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
