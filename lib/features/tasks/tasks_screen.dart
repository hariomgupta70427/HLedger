import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/task.dart';
import '../../providers/app_provider.dart';
import '../../shared/widgets/ui.dart';
import '../home/dock.dart';
import 'task_sheet.dart';

/// Tasks in the order they need attention, with finished ones folded away.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  static int _rank(Task t) =>
      const {'high': 0, 'medium': 1, 'low': 2}[t.priority] ?? 1;

  static int order(Task a, Task b) {
    final dueA = a.dueDate, dueB = b.dueDate;
    if (dueA != null && dueB != null) {
      final byDay = dueA.compareTo(dueB);
      if (byDay != 0) return byDay;
    } else if (dueA != null || dueB != null) {
      return dueA != null ? -1 : 1;
    }
    return _rank(a).compareTo(_rank(b));
  }

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  bool _showDone = false;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final now = provider.now;
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final open = provider.tasks.where((t) => !t.completed).toList()
      ..sort(TasksScreen.order);
    final done = provider.tasks.where((t) => t.completed).toList();
    final today = [
      for (final t in open)
        if (t.dueDate != null && t.dueDate!.isBefore(tomorrow)) t,
    ];
    final later = open.where((t) => !today.contains(t)).toList();

    return RefreshIndicator(
      onRefresh: provider.refresh,
      color: AppColors.accent,
      backgroundColor: AppColors.surface,
      child: ListView(
        padding: EdgeInsets.only(top: 14, bottom: Dock.clearance(context)),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: PageTitle(
              'Tasks',
              note: open.isEmpty ? null : '${open.length} to do',
            ),
          ),
          if (provider.tasks.isEmpty && !provider.isLoadingTasks)
            EmptyNote(
              title: 'Nothing to do',
              body:
                  'Keep bills, dues and errands here, with a reminder if '
                  'you want one.',
              action: 'Add a task',
              onAction: () => TaskSheet.add(context),
            ),
          if (today.isNotEmpty) ..._group('Today', today, provider),
          if (later.isNotEmpty)
            ..._group(today.isEmpty ? 'To do' : 'Later', later, provider),
          if (done.isNotEmpty) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _showDone = !_showDone),
                  child: Text(
                    _showDone
                        ? 'Hide finished'
                        : 'Show ${done.length} finished',
                  ),
                ),
              ),
            ),
            if (_showDone)
              for (final t in done) TaskRow(t, provider: provider),
          ],
        ],
      ),
    );
  }

  List<Widget> _group(String title, List<Task> tasks, AppProvider provider) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 6),
      child: Text(title, style: AppType.title),
    ),
    for (final t in tasks) TaskRow(t, provider: provider),
  ];
}

class TaskRow extends StatelessWidget {
  const TaskRow(
    this.task, {
    super.key,
    required this.provider,
    this.inset = 20,
  });

  final Task task;
  final AppProvider provider;

  /// Space at either side, less inside a panel that brings its own.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final facts = [
      if (t.isOverdue)
        'Late, was due ${DateFormat('d MMM').format(t.dueDate!)}'
      else if (t.dueDate != null)
        DateFormat('EEE d MMM').format(t.dueDate!),
      if (t.reminder && t.reminderTime != null && !t.completed)
        'reminder ${DateFormat('h:mm a').format(t.reminderTime!)}',
      if (t.priority == 'high' && !t.completed) 'high priority',
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Pressable(
          label: t.completed ? 'Mark as not done' : 'Mark as done',
          onTap: () {
            if (!t.completed) Feel.done();
            provider.updateTask(t.copyWith(completed: !t.completed));
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(inset, 11, 14, 11),
            child: AnimatedContainer(
              duration: Motion.quick,
              width: 27,
              height: 27,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.completed ? AppColors.accent : null,
                border: Border.all(
                  width: 1.6,
                  color: t.completed || t.priority == 'high'
                      ? AppColors.accent
                      : AppColors.textSecondary,
                ),
              ),
              child: t.completed
                  ? Icon(AppIcons.check, size: 15, color: AppColors.onAccent)
                  : null,
            ),
          ),
        ),
        Expanded(
          child: Pressable(
            onTap: () => TaskSheet.edit(context, t),
            child: Padding(
              padding: EdgeInsets.fromLTRB(0, 11, inset, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    style: AppType.bodyStrong.copyWith(
                      color: t.completed
                          ? AppColors.textSecondary
                          : AppColors.textPrimary,
                      decoration: t.completed
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  if (facts.isNotEmpty)
                    Text(
                      facts.join(', '),
                      style: AppType.note.copyWith(
                        color: t.isOverdue
                            ? AppColors.red
                            : AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
