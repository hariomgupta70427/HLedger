import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../services/notification_capture.dart';
import '../../services/notification_service.dart';
import '../../services/shared_payment.dart';
import '../../shared/widgets/ui.dart';
import '../brief/brief_screen.dart';
import '../chat/chat_screen.dart';
import '../detection/inbox_screen.dart';
import '../entry/entry_sheet.dart';
import '../insights/insights_screen.dart';
import '../khaata/khaata_screen.dart';
import '../tasks/task_sheet.dart';
import '../tasks/tasks_screen.dart';
import 'dock.dart';
import 'home_screen.dart';

enum AppTab { home, khaata, insights, munshi, tasks }

/// Lets any screen inside the shell switch tabs.
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required this.open, required super.child});

  final ValueChanged<AppTab> open;

  static void go(BuildContext context, AppTab tab) =>
      context.getInheritedWidgetOfExactType<ShellScope>()?.open(tab);

  @override
  bool updateShouldNotify(ShellScope old) => false;
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  AppTab _tab = AppTab.home;

  final _pages = PageController();

  /// Where the finger has the page, between two tabs. Null at rest.
  final _slide = ValueNotifier<double?>(null);
  Drag? _dockDrag;

  late final AppProvider _provider = context.read<AppProvider>();
  StreamSubscription<String>? _taps;
  StreamSubscription<Uri?>? _widgetTaps;

  /// Android keeps returning the launch intent for the life of the activity.
  static bool _launchHandled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _provider.addListener(_surfaceSyncError);
    _pages.addListener(_follow);
    _taps = NotificationService.taps.listen(_openPayload);
    _widgetTaps = HomeWidget.widgetClicked.listen(_openRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final launched = NotificationService.takeLaunchPayload();
      if (launched != null) _openPayload(launched);
      _openInboxIfAsked();
      _readShared();
      if (_launchHandled) return;
      _launchHandled = true;
      _openRoute(await HomeWidget.initiallyLaunchedFromHomeWidget());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _turn.dispose();
    _pages.dispose();
    _slide.dispose();
    _provider.removeListener(_surfaceSyncError);
    _taps?.cancel();
    _widgetTaps?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _provider.onResume();
    _openInboxIfAsked();
    _readShared();
  }

  /// A payment message shared from another app, which needs no permission.
  Future<void> _readShared() async {
    final text = await NotificationCapture.takeSharedText();
    if (text == null || !mounted) return;
    final found = await SharedPayment.file(text, _provider);
    if (!mounted) return;
    // The keyboard would cover the note.
    FocusManager.instance.primaryFocus?.unfocus();
    switch (found) {
      case SharedResult.filed:
        InboxScreen.open(context);
      case SharedResult.notReady:
        showNote(context, 'Your Khaata was still opening. Share it again.');
      case SharedResult.known:
        showNote(context, 'You already have that payment.');
      case SharedResult.notAPayment:
        showNote(
          context,
          'No payment found in that text.',
          action: 'Add it yourself',
          onAction: () => EntrySheet.add(context),
        );
    }
  }

  void _surfaceSyncError() {
    final message = _provider.syncError;
    if (message == null || !mounted) return;
    _provider.clearSyncError();
    showNote(context, message, isError: true);
  }

  void _openPayload(String payload) {
    if (!mounted) return;
    if (payload == kEveningPayload) BriefScreen.open(context);
    if (payload.startsWith('task_')) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      _open(AppTab.tasks);
    }
  }

  /// Routes set by the home screen widgets, see `WidgetKit.kt`.
  void _openRoute(Uri? uri) {
    if (!mounted || uri == null) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    switch (uri.host) {
      case 'add':
        EntrySheet.add(context);
      case 'task':
        TaskSheet.add(context);
      case 'tasks':
        _open(AppTab.tasks);
      case 'home':
        _open(AppTab.home);
    }
  }

  Future<void> _openInboxIfAsked() async {
    if (await NotificationCapture.takeInboxLaunch() && mounted) {
      InboxScreen.open(context);
    }
  }

  void _open(AppTab tab) {
    if (tab == _tab) return;
    _side = tab.index > _tab.index ? 1 : -1;
    _show(tab);
    _pages.jumpToPage(tab.index);
    Motion.still(context) ? _turn.value = 1 : _turn.forward(from: 0);
  }

  void _show(AppTab tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = tab);
  }

  void _follow() {
    final page = _pages.page!;
    _slide.value = (page - page.round()).abs() < 0.002 ? null : page;
  }

  /// Sliding along the dock moves the pages themselves, a tab for each slot.
  void _slideDock(double tabs) {
    final by = -tabs * _pages.position.viewportDimension;
    _dockDrag?.update(
      DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: Offset(by, 0),
        primaryDelta: by,
      ),
    );
  }

  /// Slides the new tab in from the side it lies on.
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    value: 1,
  );
  double _side = 1;

  Widget _screen(AppTab tab) => switch (tab) {
    AppTab.home => const HomeScreen(),
    AppTab.khaata => const KhaataScreen(),
    AppTab.insights => const InsightsScreen(),
    AppTab.munshi => const ChatScreen(),
    AppTab.tasks => const TasksScreen(),
  };

  @override
  Widget build(BuildContext context) {
    return ShellScope(
      open: _open,
      child: PopScope(
        // Back returns to Home before it leaves the app.
        canPop: _tab == AppTab.home,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _open(AppTab.home);
        },
        child: Scaffold(
          extendBody: true,
          // Munshi lifts its own composer; the dock stays behind the keyboard.
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            bottom: false,
            child: AnimatedBuilder(
              animation: _turn,
              builder: (_, child) {
                final t = Motion.out.transform(_turn.value);
                return Opacity(
                  opacity: 0.3 + 0.7 * t,
                  child: Transform.translate(
                    offset: Offset(_side * 30 * (1 - t), 0),
                    child: child,
                  ),
                );
              },
              child: PageView.builder(
                controller: _pages,
                itemCount: AppTab.values.length,
                onPageChanged: (index) {
                  if (index == _tab.index) return;
                  Feel.tick();
                  _show(AppTab.values[index]);
                },
                itemBuilder: (_, index) => TickerMode(
                  enabled: index == _tab.index,
                  child: _Kept(child: _screen(AppTab.values[index])),
                ),
              ),
            ),
          ),
          bottomNavigationBar: Selector<AppProvider, int>(
            selector: (_, p) => p.pendingReviewCount,
            builder: (_, waiting, __) => Dock(
              current: _tab,
              onSelect: _open,
              slide: _slide,
              onSlideStart: (at) =>
                  _dockDrag = _pages.position.drag(at, () => _dockDrag = null),
              onSlide: _slideDock,
              onSlideEnd: () =>
                  _dockDrag?.end(DragEndDetails(primaryVelocity: 0)),
              waiting: waiting,
              onAdd: () => _tab == AppTab.tasks
                  ? TaskSheet.add(context)
                  : EntrySheet.add(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps a tab once it has been built, so its scroll position survives.
class _Kept extends StatefulWidget {
  const _Kept({required this.child});

  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
