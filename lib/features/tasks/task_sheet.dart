import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/task.dart';
import '../../providers/app_provider.dart';
import '../../services/notification_service.dart';
import '../../shared/widgets/ui.dart';

/// Adds or edits a task, its day, and an optional reminder.
class TaskSheet extends StatefulWidget {
  const TaskSheet._({this.task});

  final Task? task;

  static Future<void> add(BuildContext context) =>
      showAppSheet<void>(context, (_) => const TaskSheet._());

  static Future<void> edit(BuildContext context, Task task) =>
      showAppSheet<void>(context, (_) => TaskSheet._(task: task));

  @override
  State<TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends State<TaskSheet> {
  late final _title = TextEditingController(text: widget.task?.title);
  late final _notes = TextEditingController(text: widget.task?.description);
  late DateTime? _due = widget.task?.dueDate;

  /// The whole moment, not just a time of day: a reminder may sit on another
  /// day than the task, and editing the title must not move it.
  late DateTime? _reminder = widget.task?.reminder == true
      ? widget.task!.reminderTime
      : null;
  bool _saving = false;
  String? _problem;
  late String _priority = widget.task?.priority ?? 'medium';

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(
      context: context,
      initialDate: _due == null || _due!.isBefore(today) ? today : _due!,
      firstDate: today,
      lastDate: DateTime(now.year + 5),
    );
    if (day == null || !mounted) return;
    final reminder = _reminder;
    setState(() {
      _due = day;
      _problem = null;
      if (reminder != null) {
        _reminder = DateTime(
          day.year,
          day.month,
          day.day,
          reminder.hour,
          reminder.minute,
        );
      }
    });
  }

  /// The time falls on the due day. With none, it means today, or tomorrow when
  /// that time has already gone.
  Future<void> _pickTime() async {
    final current = _reminder;
    final time = await showTimePicker(
      context: context,
      initialTime: current == null
          ? const TimeOfDay(hour: 9, minute: 0)
          : TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    final now = DateTime.now();
    final day = _due ?? now;
    var at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (_due == null && !at.isAfter(now)) {
      at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    }
    setState(() {
      _reminder = at;
      _problem = null;
    });
  }

  Future<void> _delete() async {
    final provider = context.read<AppProvider>();
    final host = Navigator.of(context).context;
    Navigator.pop(context);
    await deleteTaskWithUndo(host, provider, widget.task!);
  }

  Future<void> _save() async {
    if (_saving) return;
    final provider = context.read<AppProvider>();
    final reminder = _reminder;
    // One that has already rung may stay; only a new choice has to be ahead.
    if (reminder != null &&
        reminder != widget.task?.reminderTime &&
        !reminder.isAfter(DateTime.now())) {
      setState(() => _problem = 'That reminder time has already passed.');
      return;
    }
    setState(() {
      _saving = true;
      _problem = null;
    });
    final notes = _notes.text.trim();
    // Built whole rather than copied, because a copy cannot clear a field.
    final task = Task(
      id: widget.task?.id ?? '',
      userId: provider.userId ?? '',
      title: _title.text.trim(),
      description: notes.isEmpty ? null : notes,
      dueDate: _due,
      priority: _priority,
      completed: widget.task?.completed ?? false,
      reminder: reminder != null,
      reminderTime: reminder,
      createdAt: widget.task?.createdAt ?? DateTime.now(),
    );
    final navigator = Navigator.of(context);
    try {
      final precision = widget.task == null
          ? await provider.addTask(task)
          : await provider.updateTask(task);
      final outer = navigator.context;
      // Swiped away while saving: popping now would close the screen beneath.
      if (mounted && ModalRoute.of(context)!.isCurrent) navigator.pop();
      if (precision != null && outer.mounted) {
        reportReminder(outer, precision, reminder!);
      }
    } catch (e) {
      debugPrint('Task not saved: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = 'Could not save. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reminder = _reminder;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _title,
            autofocus: widget.task == null,
            maxLength: 200,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            style: AppType.title.copyWith(fontSize: 19),
            decoration: const InputDecoration(
              hintText: 'What needs doing?',
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notes,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(hintText: 'Notes'),
          ),
          const SizedBox(height: 14),
          SegmentedChoice<String>(
            options: const {'low': 'Low', 'medium': 'Normal', 'high': 'High'},
            value: _priority,
            onChanged: (v) => setState(() => _priority = v),
          ),
          const SizedBox(height: 6),
          _option(
            icon: AppIcons.date,
            text: _due == null
                ? 'Add a due date'
                : DateFormat('EEEE, d MMMM').format(_due!),
            isSet: _due != null,
            onTap: _pickDay,
            onClear: () => setState(() => _due = null),
          ),
          _option(
            icon: AppIcons.bell,
            text: reminder == null
                ? 'Add a reminder'
                : 'Remind me ${DateFormat('EEE d MMM, h:mm a').format(reminder)}',
            isSet: reminder != null,
            onTap: _pickTime,
            onClear: () => setState(() => _reminder = null),
          ),
          const SizedBox(height: 14),
          if (_problem case final problem?) ProblemLine(problem),
          FilledButton(
            onPressed: _title.text.trim().isEmpty || _saving ? null : _save,
            child: Text(widget.task == null ? 'Add task' : 'Save changes'),
          ),
          if (widget.task != null)
            TextButton(
              onPressed: _saving ? null : _delete,
              style: TextButton.styleFrom(foregroundColor: AppColors.red),
              child: const Text('Delete task'),
            ),
        ],
      ),
    );
  }

  Widget _option({
    required IconData icon,
    required String text,
    required bool isSet,
    required VoidCallback onTap,
    required VoidCallback onClear,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: Icon(
        icon,
        color: isSet ? AppColors.accent : AppColors.textSecondary,
      ),
      title: Text(
        text,
        style: AppType.body.copyWith(
          color: isSet ? AppColors.textPrimary : AppColors.textSecondary,
        ),
      ),
      trailing: isSet
          ? IconButton(
              tooltip: 'Remove',
              onPressed: onClear,
              icon: const Icon(AppIcons.close, size: 19),
            )
          : null,
    );
  }
}

Future<void> deleteTaskWithUndo(
  BuildContext context,
  AppProvider provider,
  Task task,
) async {
  await provider.deleteTask(task);
  if (!context.mounted) return;
  showNote(
    context,
    'Task deleted.',
    action: 'Undo',
    onAction: () => provider.updateTask(task),
  );
}

/// Says what actually happened. Exact alarms are special access, so a reminder
/// can be approximate, and claiming otherwise hides why one came late.
void reportReminder(
  BuildContext context,
  ReminderPrecision precision,
  DateTime when,
) {
  final stamp = DateFormat('EEE d MMM, h:mm a').format(when);
  switch (precision) {
    case ReminderPrecision.exact:
      showNote(context, 'Reminder set for $stamp.');
    case ReminderPrecision.approximate:
      showNote(
        context,
        'Reminder set for around $stamp. Android may run a few minutes late.',
        action: 'Make exact',
        onAction: NotificationService().requestExactReminders,
      );
    case ReminderPrecision.failed:
      showNote(
        context,
        'The reminder could not be set. Check that notifications are allowed.',
        isError: true,
      );
  }
}
