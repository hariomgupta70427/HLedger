import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/welcome_screen.dart';
import 'features/home/app_shell.dart';
import 'providers/app_provider.dart';
import 'services/appearance.dart';
import 'services/firebase/auth_service.dart';
import 'services/headless_capture.dart';
import 'services/notification_capture.dart';
import 'services/notification_service.dart';

/// Started by native code, by name, when an alert arrives and the app is
/// closed. See `CaptureDispatcher.kt`.
@pragma('vm:entry-point')
Future<void> captureHeadlessMain() => runHeadlessCapture();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await Appearance.instance.load();

  try {
    await Firebase.initializeApp();
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (e) {
    debugPrint(
      'Firebase init failed: $e\n'
      'Check that android/app/google-services.json exists. '
      'See docs/FIREBASE_SETUP.md.',
    );
  }

  // Someone already signed out before this version never told the capture layer.
  if (Firebase.apps.isNotEmpty && !AuthService.isAuthenticated) {
    await NotificationCapture.endSession(erase: true);
  }

  try {
    await NotificationService().initialize();
  } catch (e) {
    debugPrint('Notification init failed: $e');
  }

  runApp(const HLedgerApp());
}

class HLedgerApp extends StatefulWidget {
  const HLedgerApp({super.key});

  @override
  State<HLedgerApp> createState() => _HLedgerAppState();
}

class _HLedgerAppState extends State<HLedgerApp> with WidgetsBindingObserver {
  late ThemeData _theme;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Appearance.instance.addListener(_restyle);
    _theme = AppTheme.use(_wanted());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Appearance.instance.removeListener(_restyle);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _restyle();

  Palette _wanted() => Palette.of(
    Appearance.instance.rang,
    Appearance.instance.brightnessFor(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    ),
  );

  void _restyle() {
    final palette = _wanted();
    if (palette == AppColors.now) return;
    setState(() => _theme = AppTheme.use(palette));
    // Colours are read directly rather than through the context, so nothing
    // below would know to rebuild. Replacing the tree would lose the screen the
    // user is on.
    void visit(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppProvider(),
      child: MaterialApp(
        title: 'HLedger',
        theme: _theme,
        themeAnimationDuration: Duration.zero,
        debugShowCheckedModeBanner: false,
        builder: (_, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.overlay,
          child: child!,
        ),
        home: AuthService.isAuthenticated
            ? const AppShell()
            : const WelcomeScreen(),
      ),
    );
  }
}
