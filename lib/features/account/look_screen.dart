import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../services/appearance.dart';
import '../../shared/widgets/ui.dart';

/// Colour, light or dark, what Home shows and in what order, and the widgets.
/// Every change applies at once, so this screen is its own preview.
class LookScreen extends StatelessWidget {
  const LookScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const LookScreen()));

  @override
  Widget build(BuildContext context) {
    final look = Appearance.instance;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: look,
          builder: (context, _) => ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              MediaQuery.paddingOf(context).bottom + 32,
            ),
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: PageTitle('Look and feel'),
              ),
              const SizedBox(height: 22),
              _Colours(look),
              const SizedBox(height: 12),
              SegmentedChoice<ThemeMode>(
                options: const {
                  ThemeMode.system: 'Phone',
                  ThemeMode.light: 'Light',
                  ThemeMode.dark: 'Dark',
                },
                value: look.mode,
                onChanged: (v) => look.change(() => look.mode = v),
              ),
              const SizedBox(height: 12),
              Panel(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Touch feedback', style: AppType.bodyStrong),
                  subtitle: Text(
                    'A small tap from the phone when you press things.',
                    style: AppType.note,
                  ),
                  value: look.haptics,
                  onChanged: (v) {
                    look.change(() => look.haptics = v);
                    if (v) Feel.done();
                  },
                ),
              ),
              const SizedBox(height: 34),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: SectionHeading(
                  'Your Home',
                  note: 'Hold and drag to reorder. Turn off what you skip.',
                ),
              ),
              const SizedBox(height: 12),
              _HomeParts(look),
              const SizedBox(height: 34),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: SectionHeading(
                  'Home screen widgets',
                  note: 'Today\'s money without opening the app.',
                ),
              ),
              const SizedBox(height: 12),
              _Widgets(look),
            ],
          ),
        ),
      ),
    );
  }
}

class _Colours extends StatelessWidget {
  const _Colours(this.look);

  final Appearance look;

  static double _nameSize(BuildContext context) => math.min(
    MediaQuery.textScalerOf(context).scale(17),
    ((MediaQuery.sizeOf(context).width - 56) / 4 - 22) / 2.7,
  );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final rang in Rang.values)
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: rang == Rang.values.last ? 0 : 8),
            child: Pressable(
              selected: rang == look.rang,
              label: '${rang.label}, ${rang.meaning}',
              onTap: () {
                look.change(() => look.rang = rang);
                // Widgets may be wearing this colour too.
                context.read<AppProvider>().refreshWidgets();
              },
              child: AnimatedContainer(
                duration: Motion.settle,
                curve: Motion.out,
                height: 112,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: AppColors.now.isDark ? rang.night : rang.deep,
                  borderRadius: AppShape.leaf(rang == look.rang ? 34 : 20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedScale(
                      scale: rang == look.rang ? 1 : 0,
                      duration: Motion.settle,
                      curve: Motion.spring,
                      child: const Icon(
                        AppIcons.done,
                        color: AppColors.onField,
                        size: 24,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      rang.label,
                      maxLines: 1,
                      softWrap: false,
                      textScaler: TextScaler.noScaling,
                      style: AppType.bodyStrong.copyWith(
                        fontSize: _nameSize(context),
                        color: AppColors.onField,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _HomeParts extends StatelessWidget {
  const _HomeParts(this.look);

  final Appearance look;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderStart: (_) => Feel.press(),
      onReorder: (from, to) {
        Feel.tick();
        look.change(() {
          final next = [...look.order];
          final part = next.removeAt(from);
          next.insert(to > from ? to - 1 : to, part);
          look.order = next;
        });
      },
      children: [
        for (final (index, part) in look.order.indexed)
          Material(
            key: ValueKey(part),
            color: Colors.transparent,
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
                    child: Icon(
                      AppIcons.grip,
                      size: 22,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: ReorderableDelayedDragStartListener(
                    index: index,
                    child: Text(part.label, style: AppType.bodyStrong),
                  ),
                ),
                Semantics(
                  label: 'Show ${part.label}',
                  child: Switch(
                    value: !look.hidden.contains(part),
                    onChanged: (on) {
                      Feel.tick();
                      look.change(
                        () => look.hidden = on
                            ? ({...look.hidden}..remove(part))
                            : {...look.hidden, part},
                      );
                    },
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
          ),
      ],
    ),
  );
}

class _Widgets extends StatelessWidget {
  const _Widgets(this.look);

  final Appearance look;

  static const _pins = [
    ('Money for today', 'ExpenseWidgetReceiver'),
    ('Next tasks', 'TasksWidgetReceiver'),
    ('Quick add', 'QuickNoteWidgetReceiver'),
  ];

  void _set(BuildContext context, VoidCallback edit) {
    look.change(edit);
    context.read<AppProvider>().refreshWidgets();
  }

  Future<void> _pin(BuildContext context, String receiver) async {
    final can = await HomeWidget.isRequestPinWidgetSupported() ?? false;
    if (can) {
      await HomeWidget.requestPinWidget(
        qualifiedAndroidName: 'com.hariverse.hledger.widget.$receiver',
      );
    } else if (context.mounted) {
      showNote(
        context,
        'Hold an empty spot on your home screen, choose Widgets, then HLedger.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SegmentedChoice<WidgetFigure>(
        options: {for (final f in WidgetFigure.values) f: f.label},
        value: look.widgetFigure,
        onChanged: (v) => _set(context, () => look.widgetFigure = v),
      ),
      const SizedBox(height: 10),
      SegmentedChoice<WidgetLook>(
        options: {for (final l in WidgetLook.values) l: l.label},
        value: look.widgetLook,
        onChanged: (v) => _set(context, () => look.widgetLook = v),
      ),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Hide amounts', style: AppType.bodyStrong),
              subtitle: Text(
                'Shows dots, for when others can see your phone.',
                style: AppType.note,
              ),
              value: look.widgetHidesAmounts,
              onChanged: (v) {
                Feel.tick();
                _set(context, () => look.widgetHidesAmounts = v);
              },
            ),
            for (final (label, receiver) in _pins)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(label, style: AppType.bodyStrong),
                trailing: TextButton(
                  onPressed: () => _pin(context, receiver),
                  child: const Text('Add'),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
