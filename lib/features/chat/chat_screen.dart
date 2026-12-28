import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/task.dart';
import '../../models/transaction.dart';
import '../../providers/app_provider.dart';
import '../../services/ai_chat_service.dart';
import '../../services/chat_history_service.dart';
import '../../services/firebase/auth_service.dart';
import '../../services/munshi.dart';
import '../../services/transaction_classifier.dart';
import '../../shared/widgets/ui.dart';
import '../tasks/task_sheet.dart';

/// Talking to Munshi. Payments and tasks he hears are held out to be saved, and
/// nothing is saved until the user says so.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.ai});

  final AiChatService? ai;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final _ai = widget.ai ?? AiChatService();
  final _messages = <ChatMessage>[];
  bool _waiting = false;

  /// [Transaction]s, or one [Task], waiting for a yes.
  List<Object> _proposal = const [];
  Bhasha _lang = Bhasha.hinglish;

  /// Messages after this one are new, so they may animate in.
  int _settled = 0;

  String get _userId => context.read<AppProvider>().userId ?? '';

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final history = await ChatHistoryService.loadChatHistory(_userId);
    if (!mounted || history.isEmpty) return;
    setState(() {
      _messages.insertAll(0, history);
      _settled = _messages.length;
    });
    _toEnd();
  }

  /// The list is built from its end, so the newest message is offset zero and
  /// stays in sight when the keyboard or a tall card changes the room.
  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients || _scroll.offset == 0) return;
    _scroll.animateTo(0, duration: Motion.settle, curve: Motion.out);
  });

  void _say(
    String text, {
    bool isUser = false,
    bool isPrivate = false,
    String? figure,
  }) {
    setState(
      () => _messages.add(
        ChatMessage(
          text: text,
          isUser: isUser,
          isPrivate: isPrivate,
          figure: figure,
          timestamp: DateTime.now(),
        ),
      ),
    );
    ChatHistoryService.saveChatHistory(_userId, _messages);
    _toEnd();
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _waiting) return;
    Feel.tick();
    final history = [
      for (final m in _messages)
        if (!m.isPrivate)
          {'role': m.isUser ? 'user' : 'assistant', 'content': m.text},
    ];
    _input.clear();
    _proposal = const [];
    _waiting = true;
    _say(text, isUser: true);

    var response =
        Munshi.readPlainly(text, onlyIfSure: true) ??
        await _ai.sendMessage(history, text);
    if (response.failed) response = Munshi.readPlainly(text) ?? response;
    if (!mounted) return;
    _waiting = false;
    _handle(response);
  }

  /// The model may use the person's name without ever being told it.
  String _named(String reply) {
    final name = AuthService.firstName;
    if (name != null) return reply.replaceAll('{name}', name);
    return reply
        .replaceAll(RegExp(r'\s*,?\s*\{name\}'), '')
        .replaceFirst(RegExp(r'^[\s,]+'), '');
  }

  void _handle(AIChatResponse response) {
    final provider = context.read<AppProvider>();
    final reply = _named(response.reply);
    _lang = response.lang;
    switch (response.action) {
      case 'ADD_TRANSACTION':
        final entries = [
          for (final item in response.items)
            ?_entryFrom(item, provider.userId ?? ''),
        ];
        if (entries.isEmpty) {
          _say(
            _lang.pick(
              'I missed the amount. How much was it?',
              'Amount pakad nahi paya. Kitne rupaye the?',
              'रक़म पकड़ नहीं पाया। कितने रुपये थे?',
            ),
          );
          return;
        }
        _proposal = entries;
        _say(reply);
      case 'ADD_TASK':
        _proposal = [_taskFrom(response.data ?? const {}, _userId)];
        _say(reply);
      case 'ASK_LEDGER':
        if (reply.isNotEmpty) _say(reply);
        final answer = Munshi.answer(
          response.ask ?? const {},
          insights: provider.insights,
          transactions: provider.transactions,
          lang: _lang,
        );
        _say(answer.text, figure: answer.figure, isPrivate: true);
      default:
        // An error is not part of the conversation the model should continue.
        _say(reply, isPrivate: response.failed);
    }
  }

  /// The model's output is untrusted: anything outside the app's own
  /// vocabulary falls back to a safe value.
  Transaction? _entryFrom(Map<String, dynamic> data, String userId) {
    final raw = data['amount'];
    final amount = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (amount == null || !amount.isFinite || amount <= 0 || amount > 1e7) {
      return null;
    }
    final category = '${data['category'] ?? ''}';
    final person = '${data['person'] ?? ''}'.trim();
    final note = '${data['description'] ?? ''}'.trim();
    return Transaction(
      id: '',
      userId: userId,
      amount: amount,
      type: data['type'] == 'income' ? 'income' : 'expense',
      category: TransactionClassifier.categories.contains(category)
          ? category
          : 'Other',
      description: note.isEmpty ? person : note,
      person: person,
      source: TransactionSource.chat,
      timestamp: _dayOf(data['date']),
    );
  }

  /// A past day within the year, or now.
  static DateTime _dayOf(Object? value) {
    final now = DateTime.now();
    final day = DateTime.tryParse('${value ?? ''}');
    if (day == null ||
        !day.isBefore(DateTime(now.year, now.month, now.day)) ||
        now.difference(day).inDays > 366) {
      return now;
    }
    return DateTime(day.year, day.month, day.day, 12);
  }

  Task _taskFrom(Map<String, dynamic> data, String userId) {
    final title = '${data['title'] ?? ''}'.trim();
    final priority = '${data['priority'] ?? ''}';
    final at = DateTime.tryParse('${data['reminder_time'] ?? ''}');
    final reminder = at != null && at.isAfter(DateTime.now()) ? at : null;
    final notes = '${data['description'] ?? ''}'.trim();
    return Task(
      id: '',
      userId: userId,
      title: title.isEmpty ? 'New task' : title,
      description: notes.isEmpty ? null : notes,
      dueDate: DateTime.tryParse('${data['due_date'] ?? ''}') ?? reminder,
      priority: const {'low', 'medium', 'high'}.contains(priority)
          ? priority
          : 'medium',
      reminder: reminder != null,
      reminderTime: reminder,
      createdAt: DateTime.now(),
    );
  }

  Future<void> _accept() async {
    final provider = context.read<AppProvider>();
    final proposal = _proposal;
    Feel.done();
    setState(() => _proposal = const []);
    final saved = <Object>[];
    try {
      for (final item in proposal) {
        if (item is Transaction) {
          await provider.addTransaction(item);
        } else if (item is Task) {
          final precision = await provider.addTask(item);
          if (precision != null && mounted) {
            reportReminder(context, precision, item.reminderTime!);
          }
        }
        saved.add(item);
      }
      if (mounted) _say(_savedLine(proposal), isPrivate: true);
    } catch (e) {
      debugPrint('Chat entry not saved: $e');
      if (!mounted) return;
      // What did go in must not be offered, and saved, a second time.
      setState(
        () => _proposal = [
          for (final item in proposal)
            if (!saved.contains(item)) item,
        ],
      );
      showNote(context, 'Could not save. Please try again.', isError: true);
    }
  }

  String _savedLine(List<Object> saved) {
    final first = saved.first;
    if (first is Task) {
      return _lang.pick(
        'Noted: ${first.title}.',
        'Note kar liya: ${first.title}.',
        'लिख लिया: ${first.title}।',
      );
    }
    final entries = saved.whereType<Transaction>().toList();
    if (entries.length > 1) {
      return _lang.pick(
        '${entries.length} entries are in the khaata.',
        '${entries.length} entries khaate mein chadh gayi.',
        '${entries.length} एंट्री खाते में चढ़ गईं।',
      );
    }
    final only = entries.single;
    return _lang.pick(
      '${only.formattedAmount} is in the khaata, under ${only.category}.',
      '${only.formattedAmount} khaate mein chadh gaye, ${only.category} mein.',
      '${only.formattedAmount} खाते में चढ़ गए, ${only.category} में।',
    );
  }

  Future<void> _clear() async {
    final sure = await confirmDialog(
      context,
      title: 'Clear this chat?',
      body: 'Your entries and tasks stay. Only the conversation goes.',
      confirm: 'Clear chat',
    );
    if (!sure) return;
    await ChatHistoryService.clearChatHistory(_userId);
    if (mounted) {
      setState(() {
        _messages.clear();
        _settled = 0;
        _proposal = const [];
      });
    }
  }

  /// Openers that fit the moment, so the empty chat is not the same every day.
  List<(String, String)> _starters(AppProvider provider) {
    final hour = provider.insights.now.hour;
    return [
      hour < 12
          ? ('Write it down', 'Subah 40 ki chai aur 120 ka auto')
          : hour < 18
          ? ('Write it down', 'Lunch 180, aur 500 ka petrol')
          : ('Write it down', 'Aaj 350 ki sabzi li'),
      if (provider.transactions.isEmpty)
        ('Ask anything', 'How do I start saving a little every month?')
      else ...[
        ('Ask your khaata', 'Aaj aur kitna kharch kar sakta hoon?'),
        ('Ask your khaata', 'Where did most of my money go this month?'),
      ],
      ('Hand over a task', 'Kal subah 10 baje doctor ke paas jana hai'),
      if (hour >= 18) ('Or just talk', 'Aaj ka din thoda lamba tha'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // With the keyboard up the dock is behind it, and needs no room.
    final below = keyboard > 0
        ? keyboard + 10
        : MediaQuery.paddingOf(context).bottom + 8;
    return Padding(
      padding: EdgeInsets.only(bottom: below),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
            child: PageTitle(
              'Munshi',
              note: 'Keeps your accounts, and good company',
              trailing: _messages.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear chat',
                      onPressed: _clear,
                      icon: const Icon(AppIcons.clear, size: 23),
                    ),
            ),
          ),
          Expanded(
            child: _messages.isEmpty
                ? _opening()
                : Align(
                    alignment: Alignment.topCenter,
                    child: ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: _messages.length + 1,
                      itemBuilder: (_, back) => back == 0
                          ? _tail()
                          : _bubble(_messages.length - back),
                    ),
                  ),
          ),
          _composer(),
        ],
      ),
    );
  }

  Widget _opening() {
    final name = AuthService.firstName;
    final starters = _starters(context.read<AppProvider>());
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      children: [
        Arrive(
          order: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            decoration: BoxDecoration(
              color: AppColors.field,
              borderRadius: AppShape.leaf(30),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name == null ? 'Namaste.' : 'Namaste, $name.',
                  style: AppType.headline.copyWith(color: AppColors.onField),
                ),
                const SizedBox(height: 6),
                Text(
                  'Tell me what you spent and I write it down. Ask me where it '
                  'went and I look it up. Hindi, English or both.',
                  style: AppType.body.copyWith(color: AppColors.onField),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        for (final (index, (kind, line)) in starters.indexed)
          Arrive(
            order: index + 1,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Pressable(
                onTap: () => _send(line),
                child: Panel(
                  padding: const EdgeInsets.fromLTRB(18, 12, 16, 13),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(kind, style: AppType.note),
                            Text(line, style: AppType.bodyStrong),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(AppIcons.open, size: 18, color: AppColors.accent),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Text(
            'Your messages go to an AI service. Your balances and entries are '
            'looked up on this phone and never sent.',
            style: AppType.note,
          ),
        ),
      ],
    );
  }

  Widget _bubble(int index) {
    final m = _messages[index];
    final before = index == 0 ? null : _messages[index - 1];
    final newDay =
        before == null || !DateUtils.isSameDay(before.timestamp, m.timestamp);
    final follows = !newDay && before.isUser == m.isUser;
    final figure = m.figure;
    final bubble = Container(
      margin: EdgeInsets.only(top: follows ? 4 : 12),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.82,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
      decoration: BoxDecoration(
        color: m.isUser ? AppColors.field : AppColors.surface,
        borderRadius: m.isUser ? AppShape.leafRight(22) : AppShape.leaf(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (figure != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(figure, style: AppType.figure(34)),
            ),
          SelectableText(
            m.text,
            style: m.isUser
                ? AppType.body.copyWith(color: AppColors.onField)
                : AppType.body,
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: m.isUser
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (newDay)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 2),
              child: Text(
                DateFormat('EEEE, d MMMM').format(m.timestamp),
                style: AppType.note,
              ),
            ),
          ),
        if (index < _settled)
          bubble
        else
          Semantics(
            liveRegion: !m.isUser,
            child: Arrive(key: ObjectKey(m), order: 0, child: bubble),
          ),
      ],
    );
  }

  Widget _tail() {
    if (_waiting) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppShape.leaf(22),
          ),
          child: const _Writing(),
        ),
      );
    }
    if (_proposal.isEmpty) return const SizedBox.shrink();
    final several = _proposal.length > 1;
    return Arrive(
      key: ObjectKey(_proposal.first),
      order: 1,
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppShape.surfaceRadius,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in _proposal) _held(item, several),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() => _proposal = const []),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _accept,
                    child: Text(
                      several ? 'Save all ${_proposal.length}' : 'Save',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One payment or task being held out, removable when there are several.
  Widget _held(Object item, bool several) {
    final (icon, title, detail) = switch (item) {
      final Transaction t => (
        categoryIcon(t.category),
        t.formattedAmount,
        [
          t.isIncome ? 'Received' : 'Spent',
          t.displayLabel,
          if (t.displayLabel != t.category) t.category,
          if (!DateUtils.isSameDay(t.timestamp, DateTime.now()))
            DateFormat('d MMM').format(t.timestamp),
        ].join(', '),
      ),
      final Task t => (
        AppIcons.tasks,
        t.title,
        t.reminderTime != null
            ? 'Reminder ${DateFormat('EEE d MMM, h:mm a').format(t.reminderTime!)}'
            : t.dueDate != null
            ? 'Due ${DateFormat('EEE d MMM').format(t.dueDate!)}'
            : 'No date',
      ),
      _ => (AppIcons.unknown, '', ''),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          LeafIcon(icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: item is Transaction
                      ? AppType.figure(several ? 20 : 28)
                      : AppType.title,
                ),
                Text(detail, style: AppType.note),
              ],
            ),
          ),
          if (several)
            IconButton(
              tooltip: 'Remove $title',
              onPressed: () => setState(
                () => _proposal = [
                  for (final other in _proposal)
                    if (!identical(other, item)) other,
                ],
              ),
              icon: const Icon(AppIcons.close, size: 19),
            ),
        ],
      ),
    );
  }

  Widget _composer() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 14, 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: _input,
            minLines: 1,
            maxLines: 4,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.send,
            onSubmitted: _send,
            decoration: const InputDecoration(
              hintText: 'Likho ya poochho',
              counterText: '',
            ),
          ),
        ),
        const SizedBox(width: 8),
        ListenableBuilder(
          listenable: _input,
          builder: (_, __) {
            final ready = !_waiting && _input.text.trim().isNotEmpty;
            return Semantics(
              enabled: ready,
              button: true,
              child: Pressable(
                label: 'Send',
                onTap: ready ? () => _send(_input.text) : null,
                child: AnimatedContainer(
                  duration: Motion.quick,
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: ready ? AppColors.field : AppColors.surface2,
                    borderRadius: AppShape.leafRight(29),
                  ),
                  child: Icon(
                    AppIcons.send,
                    color: ready ? AppColors.onField : AppColors.textSecondary,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    ),
  );
}

/// Two ledger lines being written, while an answer is on its way.
class _Writing extends StatefulWidget {
  const _Writing();

  @override
  State<_Writing> createState() => _WritingState();
}

class _WritingState extends State<_Writing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.still(context)) {
      _pen.value = 0.7;
    } else if (!_pen.isAnimating) {
      _pen.repeat();
    }
  }

  @override
  void dispose() {
    _pen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Munshi is writing',
    child: AnimatedBuilder(
      animation: _pen,
      builder: (_, __) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (line, width) in const [44.0, 32.0].indexed)
            Container(
              height: 4,
              margin: EdgeInsets.only(top: line == 0 ? 0 : 5),
              width:
                  4 +
                  width *
                      Curves.easeInOut.transform(
                        ((_pen.value * 1.8) - line * 0.6).clamp(0.0, 1.0),
                      ),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    ),
  );
}
