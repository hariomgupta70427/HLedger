import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/task.dart';
import '../models/transaction.dart';
import '../services/detection_matcher.dart';
import '../services/detection_service.dart';
import '../services/firebase/auth_service.dart';
import '../services/firebase/firestore_service.dart';
import '../services/home_widget_service.dart';
import '../services/insights_engine.dart';
import '../services/ledger_preferences.dart';
import '../services/merchant_memory.dart';
import '../services/notification_capture.dart';
import '../services/notification_service.dart';
import '../services/pending_transaction_store.dart';
import '../services/transaction_classifier.dart';

class AppProvider extends ChangeNotifier implements DetectionSink {
  AppProvider() {
    _authSub = AuthService.authStateChanges.listen((user) {
      if (user == null) {
        _unbind();
      } else if (user.uid != _boundUserId) {
        _bind(user.uid);
      }
    });
    _failureSub = FirestoreService.failures.listen((message) {
      _syncError = message;
      notifyListeners();
    });
  }

  /// A provider over fixed data, with no Firebase behind it.
  @visibleForTesting
  AppProvider.preview({
    List<Transaction> transactions = const [],
    List<Task> tasks = const [],
    List<Transaction> pending = const [],
    LedgerPreferences preferences = const LedgerPreferences(),
    DateTime? now,
  }) : _transactions = transactions,
       _tasks = tasks,
       _pending = [...pending],
       _preferences = preferences,
       _clock = now,
       _boundUserId = 'preview',
       _ready = true;

  DateTime? _clock;
  DateTime get now => _clock ?? DateTime.now();

  List<Transaction> _transactions = [];
  List<Task> _tasks = [];

  /// The whole on-device queue, including entries for other accounts.
  List<Transaction> _pending = [];
  LedgerPreferences _preferences = const LedgerPreferences();

  StreamSubscription<User?>? _authSub;
  StreamSubscription<List<Transaction>>? _transactionSub;
  StreamSubscription<List<Task>>? _taskSub;
  StreamSubscription<String>? _failureSub;

  String? _boundUserId;
  String? _syncError;
  bool _loadingTransactions = false;
  bool _loadingTasks = false;
  bool _remindersArmed = false;

  /// True once this account's ledger, inbox and settings are all in memory.
  bool _ready = false;
  Completer<void> _loaded = Completer<void>();

  /// Settings must not be written before they are read, or the defaults they
  /// start from would replace what is stored.
  Future<void>? _preferencesRead;
  bool _preferencesSynced = false;

  /// Captures folded into another pending entry, so that a button pressed on
  /// either alert finds it.
  final _mergedInto = <String, String>{};

  @override
  String? get filingUserId => _ready ? _boundUserId : null;

  String? get userId => _boundUserId;
  bool get isReady => _ready;

  List<Transaction> get transactions => _transactions;
  List<Task> get tasks => _tasks;
  LedgerPreferences get preferences => _preferences;
  bool get isLoadingTransactions => _loadingTransactions;
  bool get isLoadingTasks => _loadingTasks;

  List<Transaction> get pendingReview => [
    for (final t in _pending)
      if (t.userId == _boundUserId || _clock != null) t,
  ];
  int get pendingReviewCount => pendingReview.length;

  /// A read or write the server refused outright. Without surfacing it the
  /// local cache would go on showing a save that never happened.
  String? get syncError => _syncError;

  void clearSyncError() => _syncError = null;

  // ── Insights ──

  LedgerInsights? _insights;
  DateTime? _insightsDay;

  /// Recomputed only when the ledger, the budget or the date changes.
  LedgerInsights get insights {
    final today = LedgerInsights.dayOf(now);
    if (_insights == null || _insightsDay != today) {
      _insightsDay = today;
      _insights = LedgerInsights.from(
        _transactions,
        now: now,
        monthlyBudget: _preferences.monthlyBudget,
        dismissed: _preferences.dismissed,
      );
    }
    return _insights!;
  }

  double get totalIncome => _total(true);
  double get totalExpense => _total(false);
  double get balance => totalIncome - totalExpense;

  double _total(bool income) => _transactions
      .where((t) => t.isIncome == income)
      .fold(0.0, (sum, t) => sum + t.amount);

  /// [ledger] is false when nothing the insights are computed from has changed.
  void _changed({bool ledger = true}) {
    if (ledger) _insights = null;
    notifyListeners();
    if (_clock == null) {
      HomeWidgetService.updateAll(insights: insights, tasks: _tasks);
    }
  }

  /// Redraws the home screen widgets after their look was changed.
  Future<void> refreshWidgets() async {
    if (_clock != null) return;
    await HomeWidgetService.updateAll(insights: insights, tasks: _tasks);
  }

  // ── Session ──

  Future<void> _bind(String userId) async {
    _boundUserId = userId;
    _ready = false;
    if (_loaded.isCompleted) _loaded = Completer<void>();
    _remindersArmed = false;
    _loadingTransactions = true;
    _loadingTasks = true;
    _transactions = [];
    _tasks = [];
    _preferences = const LedgerPreferences();
    _insights = null;
    notifyListeners();
    _preferencesSynced = false;
    _preferencesRead = LedgerPreferences.load(userId).then((stored) {
      if (_boundUserId != userId) return;
      _preferences = stored;
      _changed();
    });
    await NotificationCapture.startSession();

    await _transactionSub?.cancel();
    await _taskSub?.cancel();
    if (_boundUserId != userId) return;

    // Resolves once the ledger is known. Detections are matched against it, so
    // filing any earlier would offer entries that were already saved.
    final ledgerReady = Completer<void>();

    _transactionSub = FirestoreService.transactionsStream().listen(
      (transactions) {
        _transactions = transactions;
        _loadingTransactions = false;
        _changed();
        if (!ledgerReady.isCompleted) ledgerReady.complete();
      },
      onError: (Object error) {
        debugPrint('Transaction stream error: $error');
        _syncError = 'Could not load your ledger from the server.';
        _loadingTransactions = false;
        notifyListeners();
        if (!ledgerReady.isCompleted) ledgerReady.complete();
      },
    );

    _taskSub = FirestoreService.tasksStream().listen(
      (tasks) {
        _tasks = tasks;
        _loadingTasks = false;
        _changed(ledger: false);
        if (!_remindersArmed) {
          _remindersArmed = true;
          rescheduleReminders();
        }
      },
      onError: (Object error) {
        debugPrint('Task stream error: $error');
        _syncError = 'Could not load your tasks from the server.';
        _loadingTasks = false;
        notifyListeners();
      },
    );

    await MerchantMemory.load(userId);
    await _preferencesRead;
    await ledgerReady.future;
    final pending = await PendingTransactionStore.load();
    if (_boundUserId != userId) return;
    _pending = pending;
    _ready = true;
    if (!_loaded.isCompleted) _loaded.complete();
    _changed();
    if (_preferences.eveningReminder) {
      await NotificationService().scheduleEveningReminder();
    }
    unawaited(_syncPreferences(userId));
    await DetectionService.instance.start(this);
  }

  /// Brings in settings from the account, and sends back what it lacked. Until
  /// this has succeeded nothing is sent, as it would replace a copy unseen.
  Future<void> _syncPreferences(String userId) async {
    final LedgerPreferences? remote;
    try {
      remote = await FirestoreService.loadPreferences();
    } catch (e) {
      debugPrint('Settings not synced: $e');
      return;
    }
    if (_boundUserId != userId) return;
    _preferencesSynced = true;

    final before = _preferences;
    final merged = remote == null ? before : before.mergedWith(remote);
    final held = json.encode((remote ?? const LedgerPreferences()).toJson());
    if (json.encode(merged.toJson()) != held) {
      FirestoreService.savePreferences(merged);
    }
    _preferences = merged;
    _changed();
    await merged.save(userId);
    if (_boundUserId == userId &&
        merged.eveningReminder != before.eveningReminder) {
      merged.eveningReminder
          ? await NotificationService().scheduleEveningReminder()
          : await NotificationService().cancelEveningReminder();
    }
  }

  void _unbind() {
    final hadUser = _boundUserId != null;
    _boundUserId = null;
    _ready = false;
    if (!_loaded.isCompleted) _loaded.complete();
    _preferencesRead = null;
    _preferencesSynced = false;
    _mergedInto.clear();
    MerchantMemory.unload();
    NotificationCapture.endSession(erase: hadUser);
    _remindersArmed = false;
    _transactionSub?.cancel();
    _taskSub?.cancel();
    _transactionSub = null;
    _taskSub = null;
    _transactions = [];
    _tasks = [];
    _pending = [];
    _preferences = const LedgerPreferences();
    _loadingTransactions = false;
    _loadingTasks = false;
    // Reminders and widgets outlive the session and would show the previous
    // person's tasks and spending to whoever uses the phone next.
    if (hadUser) NotificationService().cancelAllNotifications();
    _changed();
  }

  /// Snapshots already keep the lists current, so pulling to refresh re-reads
  /// what does not push: alerts captured natively.
  Future<void> refresh() => DetectionService.instance.sync();

  /// Everything that may have changed while the app was in the background.
  ///
  /// Vendor power managers force-stop apps freely, which makes Android drop
  /// every pending alarm without a word; re-arming here repairs that.
  Future<void> onResume() async {
    if (_boundUserId == null) return;
    if (_insightsDay != LedgerInsights.dayOf(now)) _changed();
    if (_ready && !_preferencesSynced) {
      unawaited(_syncPreferences(_boundUserId!));
    }
    await NotificationCapture.ensureListening();
    await DetectionService.instance.sync();
    await rescheduleReminders();
  }

  Future<void> rescheduleReminders() async {
    for (final task in _tasks) {
      final at = task.reminderTime;
      if (task.completed || !task.reminder || at == null) continue;
      if (at.isAfter(DateTime.now())) await _arm(task);
    }
  }

  Future<ReminderPrecision> _arm(Task task) =>
      NotificationService().scheduleTaskReminder(
        id: task.notificationId,
        title: 'Reminder',
        body: task.title,
        scheduledDate: task.reminderTime!,
      );

  // ── Ledger ──
  //
  // Snapshot listeners are the only writers of the lists. Patching them here as
  // well would double-count.

  Future<void> addTransaction(Transaction t) async {
    await FirestoreService.addTransaction(t);
    await MerchantMemory.learn(t);
  }

  Future<void> updateTransaction(Transaction t) async {
    await FirestoreService.updateTransaction(t);
    await MerchantMemory.learn(t);
  }

  Future<void> deleteTransaction(String id) =>
      FirestoreService.deleteTransaction(id);

  /// Puts a deleted entry back under its original id.
  Future<void> restoreTransaction(Transaction t) =>
      FirestoreService.updateTransaction(t);

  // ── Tasks ──

  /// Saves the task and arms its reminder. The precision is null when there is
  /// no reminder to arm.
  Future<ReminderPrecision?> addTask(Task task) async {
    final saved = await FirestoreService.addTask(task);
    return saved.reminder && saved.reminderTime != null ? _arm(saved) : null;
  }

  Future<ReminderPrecision?> updateTask(Task task) async {
    await FirestoreService.updateTask(task);
    // A finished task must not go on to ring.
    await NotificationService().cancelNotification(task.notificationId);
    final due = task.reminderTime;
    if (task.completed || !task.reminder || due == null) return null;
    return due.isAfter(DateTime.now()) ? _arm(task) : null;
  }

  Future<void> deleteTask(Task task) async {
    await NotificationService().cancelNotification(task.notificationId);
    await FirestoreService.deleteTask(task.id);
  }

  // ── Review inbox ──

  @override
  Future<FilingResult> file(Transaction detected) async {
    if (!_ready) return FilingResult.refused;
    if (_transactions.any((t) => _isRepeat(t, detected))) {
      return FilingResult.duplicate;
    }

    final waiting = _pending.indexWhere(
      (t) => t.userId == detected.userId && _isRepeat(t, detected),
    );
    if (waiting != -1) {
      // The second sighting often names what the first left out.
      _pending[waiting] = DetectionMatcher.merge(_pending[waiting], detected);
      _mergedInto[detected.id] = _pending[waiting].id;
    } else {
      _pending.insert(0, detected);
    }
    await PendingTransactionStore.save(_pending);
    notifyListeners();
    return waiting == -1 ? FilingResult.filed : FilingResult.duplicate;
  }

  bool _isRepeat(Transaction known, Transaction detected) =>
      known.isAutoDetected && DetectionMatcher.isSamePayment(known, detected);

  @override
  Future<bool> decide(String pendingId, {required bool add}) async {
    final id = _mergedInto[pendingId] ?? pendingId;
    if (!_pending.any((t) => t.id == id)) return false;
    add ? await confirmPending(id) : await rejectPending(id);
    return true;
  }

  /// Moves a pending entry into the ledger, with any changes the user made.
  Future<void> confirmPending(String id, {Transaction? edited}) async {
    final index = _pending.indexWhere((t) => t.id == id);
    if (index == -1) return;
    final entry = edited ?? _pending[index];
    // Removed first, so a second tap cannot add it twice.
    _pending.removeAt(index);
    notifyListeners();
    await PendingTransactionStore.save(_pending);
    await _dropAlerts([id]);
    await addTransaction(
      entry.copyWith(id: '', status: TransactionStatus.confirmed),
    );
  }

  Future<void> rejectPending(String id) => _rejectAll({id});

  Future<void> rejectAllPending() =>
      _rejectAll({for (final t in pendingReview) t.id});

  Future<void> _rejectAll(Set<String> ids) async {
    _pending.removeWhere((t) => ids.contains(t.id));
    notifyListeners();
    await PendingTransactionStore.save(_pending);
    await _dropAlerts(ids);
  }

  /// A decision made in the app settles the alert in the shade as well.
  Future<void> _dropAlerts(Iterable<String> pendingIds) =>
      NotificationCapture.cancelAlerts([
        for (final id in pendingIds)
          if (TransactionClassifier.captureId(id) case final capture?) capture,
      ]);

  Future<void> restorePending(Transaction t) async {
    if (_pending.any((p) => p.id == t.id)) return;
    _pending
      ..add(t)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    notifyListeners();
    await PendingTransactionStore.save(_pending);
  }

  /// Entries whose category was recognised, and so need no second look.
  List<Transaction> get clearPending => [
    for (final t in pendingReview)
      if (TransactionClassifier.isHighConfidence(t.confidence ?? 0)) t,
  ];

  Future<void> confirmAllClear() async {
    final sure = clearPending;
    final ids = {for (final t in sure) t.id};
    _pending.removeWhere((t) => ids.contains(t.id));
    notifyListeners();
    await PendingTransactionStore.save(_pending);
    await _dropAlerts(ids);
    await FirestoreService.addTransactions([
      for (final t in sure) t.copyWith(status: TransactionStatus.confirmed),
    ]);
  }

  // ── History from SMS ──

  /// Past transactions found in bank SMS that the ledger does not have yet.
  /// Nothing is saved; the caller shows them first.
  Future<List<Transaction>> readHistory(DateTime since) async {
    final userId = _boundUserId;
    if (userId == null) return const [];
    // Against a ledger still loading, everything would look new.
    if (!_ready) await _loaded.future;
    if (_boundUserId != userId) return const [];
    final alerts = await NotificationCapture.smsHistory(since)
      ..sort((a, b) => a.postedAt.compareTo(b.postedAt));

    final found = <Transaction>[];
    for (final alert in alerts) {
      final entry = DetectionService.toPending(alert, userId);
      if (entry == null) continue;
      if (_transactions.any((t) => _isRepeat(t, entry))) continue;
      // Already waiting in the inbox, often with a better name.
      if (pendingReview.any((t) => _isRepeat(t, entry))) continue;
      // Only neighbours can match, and the list is in time order.
      final repeat = found.reversed
          .takeWhile(
            (t) =>
                entry.timestamp.difference(t.timestamp).abs() <
                const Duration(hours: 2),
          )
          .any((t) => DetectionMatcher.isSamePayment(t, entry));
      if (!repeat) found.add(entry);
    }
    return found.reversed.toList();
  }

  Future<void> importHistory(List<Transaction> entries) async {
    if (!_ready) throw StateError('The ledger is still loading');
    await FirestoreService.addTransactions([
      for (final t in entries) t.copyWith(status: TransactionStatus.confirmed),
    ]);
    // Anything imported is no longer waiting.
    _pending.removeWhere(
      (p) =>
          p.userId == _boundUserId &&
          entries.any((t) => DetectionMatcher.isSamePayment(p, t)),
    );
    await PendingTransactionStore.save(_pending);
    notifyListeners();
  }

  // ── Preferences ──

  Future<void> _updatePreferences(
    LedgerPreferences Function(LedgerPreferences) change, {
    bool isSetting = true,
  }) async {
    final userId = _boundUserId;
    await _preferencesRead;
    if (userId == null || _boundUserId != userId) return;
    var next = change(_preferences);
    if (isSetting) {
      next = next.copyWith(changedAt: now.millisecondsSinceEpoch);
    }
    final affectsInsights =
        next.monthlyBudget != _preferences.monthlyBudget ||
        next.dismissed.length != _preferences.dismissed.length;
    _preferences = next;
    _changed(ledger: affectsInsights);
    if (_clock != null) return;
    await next.save(userId);
    if (_preferencesSynced && _boundUserId == userId) {
      FirestoreService.savePreferences(next);
    }
  }

  Future<void> setMonthlyBudget(double? amount) => _updatePreferences(
    (p) => amount == null
        ? p.copyWith(clearBudget: true)
        : p.copyWith(monthlyBudget: amount),
  );

  Future<void> setCategoryLimit(String category, double? limit) =>
      _updatePreferences((p) {
        final limits = {...p.categoryLimits};
        limit == null ? limits.remove(category) : limits[category] = limit;
        return p.copyWith(categoryLimits: limits);
      });

  Future<void> dismissAlert(String id) => _updatePreferences(
    (p) => p.copyWith(dismissed: {...p.dismissed, id}),
    isSetting: false,
  );

  Future<void> checkIn() => _updatePreferences(
    (p) => p.copyWith(checkIns: {...p.checkIns, LedgerPreferences.dayKey(now)}),
    isSetting: false,
  );

  Future<void> setEveningReminder(bool on) async {
    await _updatePreferences((p) => p.copyWith(eveningReminder: on));
    on
        ? await NotificationService().scheduleEveningReminder()
        : await NotificationService().cancelEveningReminder();
  }

  /// Erases what this account left on the device.
  Future<void> clearLocalData(String userId) async {
    // Read back from disk: signing out has already emptied the list in memory,
    // and saving that would erase other accounts' entries too.
    final stored = await PendingTransactionStore.load();
    await PendingTransactionStore.save([
      for (final t in stored)
        if (t.userId != userId) t,
    ]);
    await LedgerPreferences.clear(userId);
    await MerchantMemory.clear(userId);
    await NotificationCapture.endSession(erase: true);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _transactionSub?.cancel();
    _taskSub?.cancel();
    _failureSub?.cancel();
    super.dispose();
  }
}
