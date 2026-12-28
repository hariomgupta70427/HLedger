import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/core/theme/app_theme.dart';
import 'package:hledger/features/brief/brief_screen.dart';
import 'package:hledger/features/detection/inbox_screen.dart';
import 'package:hledger/features/entry/entry_sheet.dart';
import 'package:hledger/features/home/budget_sheet.dart';
import 'package:hledger/features/khaata/khaata_screen.dart';
import 'package:hledger/features/tasks/task_sheet.dart';
import 'package:hledger/models/task.dart';
import 'package:hledger/models/transaction.dart';
import 'package:hledger/providers/app_provider.dart';
import 'package:hledger/services/notification_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Transaction _entry(
  String id,
  double amount,
  String label, {
  double? confidence,
}) => Transaction(
  id: id,
  userId: 'preview',
  amount: amount,
  type: 'expense',
  category: 'Food',
  description: label,
  timestamp: DateTime(2026, 8, 21, 9),
  confidence: confidence,
);

/// Records what a screen asks for instead of sending it to Firestore.
class _Ledger extends AppProvider {
  _Ledger({super.transactions, super.tasks, super.pending})
    : super.preview(now: DateTime(2026, 8, 21, 18));

  final added = <Transaction>[];
  final updated = <Transaction>[];
  final removed = <String>[];
  final newTasks = <Task>[];
  final savedTasks = <Task>[];
  final saves = <Completer<void>>[];
  bool slow = false;

  @override
  Future<void> addTransaction(Transaction t) async {
    added.add(t);
    if (slow) {
      saves.add(Completer<void>());
      await saves.last.future;
    }
  }

  @override
  Future<void> updateTransaction(Transaction t) async => updated.add(t);
  @override
  Future<void> deleteTransaction(String id) async {
    removed.add(id);
    transactions.removeWhere((t) => t.id == id);
    notifyListeners();
  }

  @override
  Future<void> restoreTransaction(Transaction t) async => added.add(t);
  @override
  Future<ReminderPrecision?> updateTask(Task task) async {
    savedTasks.add(task);
    return null;
  }

  @override
  Future<ReminderPrecision?> addTask(Task task) async {
    newTasks.add(task);
    return null;
  }
}

Future<void> _pump(WidgetTester tester, AppProvider ledger, Widget home) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppProvider>.value(
      value: ledger,
      child: MaterialApp(
        theme: AppTheme.use(Palette.of(Rang.mor, Brightness.light)),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _button(Future<void> Function(BuildContext) open) => Scaffold(
  body: Builder(
    builder: (context) =>
        TextButton(onPressed: () => open(context), child: const Text('open')),
  ),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hledger/notification_capture'),
          (_) async => null,
        );
  });

  testWidgets('an amount typed on the keypad is saved as entered', (
    tester,
  ) async {
    final ledger = _Ledger();
    await _pump(tester, ledger, _button(EntrySheet.add));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final key in ['1', '2', '5', '0', '.', '5', '0', '9']) {
      await tester.tap(find.text(key).last);
    }
    await tester.tap(find.text('Transport'));
    await tester.pumpAndSettle();
    expect(find.text('₹1,250.50'), findsOneWidget);
    await tester.tap(find.text('Add to Khaata'));
    await tester.pumpAndSettle();
    expect(ledger.added.single.amount, 1250.50);
    expect(ledger.added.single.category, 'Transport');
    expect(find.text('Add to Khaata'), findsNothing);
  });

  testWidgets('an entry can be opened from the ledger and corrected', (
    tester,
  ) async {
    final ledger = _Ledger(transactions: [_entry('a', 40, 'Chai Point')]);
    await _pump(tester, ledger, const Scaffold(body: KhaataScreen()));
    await tester.tap(find.text('Chai Point'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5').last);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(ledger.updated.single.id, 'a');
    expect(ledger.updated.single.amount, 405);
    expect(ledger.updated.single.displayLabel, 'Chai Point');
  });

  testWidgets('a delete from the sheet can be undone', (tester) async {
    final ledger = _Ledger(transactions: [_entry('a', 40, 'Chai Point')]);
    await _pump(tester, ledger, const Scaffold(body: KhaataScreen()));
    await tester.tap(find.text('Chai Point'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete entry'));
    await tester.pumpAndSettle();
    expect(ledger.removed, ['a']);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(ledger.added.single.id, 'a');
  });

  testWidgets('swiping a detected payment right adds it, once', (tester) async {
    final ledger = _Ledger(
      pending: [
        _entry('sms_1', 250, 'Swiggy', confidence: 0.9),
        _entry('sms_2', 80, 'Uber', confidence: 0.4),
      ],
    );
    await _pump(tester, ledger, const InboxScreen());
    await tester.drag(find.text('Swiggy'), const Offset(220, 0));
    await tester.pumpAndSettle();
    expect(ledger.added, hasLength(1));
    expect(ledger.added.single.amount, 250);
    expect(ledger.pendingReviewCount, 1);
  });

  testWidgets('swiping left ignores it, and undo brings it back', (
    tester,
  ) async {
    final ledger = _Ledger(
      pending: [_entry('sms_1', 250, 'Swiggy', confidence: 0.9)],
    );
    await _pump(tester, ledger, const InboxScreen());
    await tester.drag(find.text('Swiggy'), const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(ledger.added, isEmpty);
    expect(ledger.pendingReviewCount, 0);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(ledger.pendingReviewCount, 1);
  });

  testWidgets('a task is saved from the sheet', (tester) async {
    final ledger = _Ledger();
    await _pump(tester, ledger, _button(TaskSheet.add));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Pay rent');
    await tester.pump();
    await tester.tap(find.text('Add task'));
    await tester.pumpAndSettle();
    expect(ledger.newTasks.single.title, 'Pay rent');
  });

  testWidgets('finishing the brief checks the day in', (tester) async {
    final ledger = _Ledger(transactions: [_entry('a', 40, 'Chai Point')]);
    await _pump(tester, ledger, const BriefScreen());
    while (find.text('Next').evaluate().isNotEmpty) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('That is today.'), findsOneWidget);
    expect(ledger.preferences.checkedIn(ledger.now), isTrue);
  });

  testWidgets('a second tap on save neither adds twice nor closes the screen', (
    tester,
  ) async {
    final ledger = _Ledger()..slow = true;
    await _pump(tester, ledger, _button(EntrySheet.add));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Khaata'));
    await tester.pump();
    await tester.tap(find.text('Add to Khaata'), warnIfMissed: false);
    await tester.pump();
    expect(ledger.added, hasLength(1));
    // Dismissed by hand while the save is still running.
    Navigator.of(tester.element(find.text('Add to Khaata'))).pop();
    // Finishes while the sheet is still sliding away.
    await tester.pump(const Duration(milliseconds: 50));
    ledger.saves.single.complete();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('editing a task title leaves its reminder where it was', (
    tester,
  ) async {
    final rings = DateTime.now().add(const Duration(days: 3, hours: 1));
    final task = Task(
      id: 't',
      userId: 'preview',
      title: 'Pay rent',
      dueDate: DateTime.now().add(const Duration(days: 9)),
      reminder: true,
      reminderTime: rings,
      createdAt: DateTime(2026, 8, 1),
    );
    final ledger = _Ledger(tasks: [task]);
    await _pump(
      tester,
      ledger,
      _button((context) => TaskSheet.edit(context, task)),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Pay the rent');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(ledger.savedTasks.single.title, 'Pay the rent');
    expect(ledger.savedTasks.single.reminderTime, rings);
  });

  testWidgets('a budget can be typed, and an empty one cannot be saved', (
    tester,
  ) async {
    final ledger = _Ledger();
    await _pump(tester, ledger, _button(BudgetSheet.open));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton).last).enabled,
      isFalse,
    );
    await tester.enterText(find.byType(TextField), '150000');
    await tester.pumpAndSettle();
    expect(find.text('1,50,000'), findsOneWidget);
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(ledger.preferences.monthlyBudget, 150000);
  });
}
