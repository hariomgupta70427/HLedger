import 'package:flutter/material.dart';

import '../../core/icons.dart';
import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../services/firebase/auth_service.dart';
import '../../shared/charts/day_tank.dart';
import '../../shared/widgets/ui.dart';
import '../home/app_shell.dart';

/// First screen for anyone signed out: what the app does, and the way in.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _busy = false;

  Future<void> _google() async {
    setState(() => _busy = true);
    try {
      final signedIn = await AuthService.signInWithGoogle();
      if (!mounted) return;
      signedIn ? openApp(context) : showNote(context, 'Sign-in was cancelled.');
    } catch (e) {
      if (mounted) showNote(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // With large text there is only room for the words and the buttons.
    final roomy =
        MediaQuery.textScalerOf(context).scale(1) <= 1.3 &&
        MediaQuery.sizeOf(context).height >= 640;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SoftEdge(
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: box.maxHeight - 24,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const _Wordmark(),
                            if (roomy)
                              const Padding(
                                padding: EdgeInsets.only(top: 24),
                                child: _SampleTank(),
                              ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 24),
                                Text(
                                  'Know what you can spend today.',
                                  style: AppType.display,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'HLedger reads your bank and UPI alerts on '
                                  'this phone and keeps the ledger for you. You '
                                  'approve every entry.',
                                  style: AppType.body.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : _google,
                child: Text(
                  _busy ? 'Signing in' : 'Continue with Google',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const EmailScreen(),
                        ),
                      ),
                child: const Text('Use email'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Image.asset(
          'assets/icons/hledger_icon.png',
          width: 40,
          height: 40,
          excludeFromSemantics: true,
        ),
      ),
      const SizedBox(width: 11),
      Text('HLedger', style: AppType.title.copyWith(fontSize: 23)),
    ],
  );
}

/// The real thing, with someone else's numbers. It can be slid like the one
/// inside, which explains the app faster than a sentence.
class _SampleTank extends StatelessWidget {
  const _SampleTank();

  @override
  Widget build(BuildContext context) => DayTank(
    amount: 1240,
    caption: 'Yours to spend today',
    level: 0.68,
    figureSize: 64,
    facts: const [('Spent today', '₹580'), ('Left this month', '₹18,600')],
    trialLimit: 1860,
    showHint: true,
    trial: (spend) => (
      left: 1240 - spend,
      caption: 'If you spend ${Money.rupees(spend)}',
      detail: spend <= 1240
          ? 'left today. Tomorrow stays on track.'
          : 'over for today. Tomorrow would shrink a little.',
    ),
  );
}

void openApp(BuildContext context) => Navigator.of(context).pushAndRemoveUntil(
  MaterialPageRoute<void>(builder: (_) => const AppShell()),
  (_) => false,
);

class EmailScreen extends StatefulWidget {
  const EmailScreen({super.key});

  @override
  State<EmailScreen> createState() => _EmailScreenState();
}

class _EmailScreenState extends State<EmailScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  bool _hidden = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showNote(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    if (email.isEmpty || _password.text.isEmpty) {
      showNote(context, 'Enter your email and password.', isError: true);
      return;
    }
    await _run(() async {
      _creating
          ? await AuthService.signUp(email, _password.text)
          : await AuthService.signIn(email, _password.text);
      if (mounted) openApp(context);
    });
  }

  Future<void> _reset() async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      showNote(context, 'Enter your email first.', isError: true);
      return;
    }
    await _run(() async {
      await AuthService.sendPasswordReset(email);
      if (mounted) showNote(context, 'Reset link sent to $email.');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: AutofillGroup(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Text(
                _creating ? 'Create your account' : 'Welcome back',
                style: AppType.headline,
              ),
              const SizedBox(height: 28),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: _hidden,
                onSubmitted: (_) => _busy ? null : _submit(),
                autofillHints: [
                  _creating
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'Password',
                  suffixIcon: IconButton(
                    tooltip: _hidden ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(
                      _hidden ? AppIcons.show : AppIcons.hide,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              if (!_creating)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : _reset,
                    child: const Text('Forgot password?'),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_creating ? 'Create account' : 'Sign in'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => setState(() => _creating = !_creating),
                child: Text(
                  _creating ? 'I already have an account' : 'Create an account',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
