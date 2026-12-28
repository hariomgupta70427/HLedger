import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/format/money.dart';
import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../services/chat_history_service.dart';
import '../../services/firebase/auth_service.dart';
import '../../shared/widgets/ui.dart';
import '../auth/welcome_screen.dart';
import '../compliance/privacy_policy_screen.dart';
import '../detection/detection_screen.dart';
import '../home/budget_sheet.dart';
import 'look_screen.dart';

/// Settings, sign-out, and permanent account deletion, which Google Play
/// requires to be reachable inside the app.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  bool _busy = false;

  void _toWelcome() => Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()),
    (_) => false,
  );

  Future<void> _signOut() async {
    final sure = await confirmDialog(
      context,
      title: 'Sign out?',
      body:
          'Your ledger is safe in your account and comes back when you sign '
          'in again.',
      confirm: 'Sign out',
    );
    if (!sure || !mounted) return;
    setState(() => _busy = true);
    try {
      await AuthService.signOut();
      // The next person to sign in on this phone must not read this chat.
      await ChatHistoryService.clearChatHistory();
      if (mounted) _toWelcome();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showNote(context, '$e', isError: true);
    }
  }

  Future<void> _delete() async {
    final provider = context.read<AppProvider>();
    final userId = provider.userId;
    final sure = await confirmDialog(
      context,
      title: 'Delete your account?',
      body:
          'Every entry, every task and everything stored on this phone will '
          'be erased. This cannot be undone.',
      confirm: 'Delete forever',
    );
    if (!sure || !mounted) return;
    setState(() => _busy = true);
    try {
      await AuthService.deleteAccount();
      await ChatHistoryService.clearChatHistory();
      if (userId != null) await provider.clearLocalData(userId);
      if (mounted) _toWelcome();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showNote(context, '$e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final user = AuthService.currentUser;
    final created = AuthService.createdAt;
    final budget = provider.preferences.monthlyBudget;

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              const PageTitle('Account'),
              const SizedBox(height: 6),
              if (user != null)
                Text(AuthService.displayName, style: AppType.title),
              Text(
                [
                  if (user?.email != null) user!.email!,
                  if (user != null) AuthService.signInMethod,
                  if (created != null)
                    'since ${DateFormat('MMMM yyyy').format(created)}',
                ].join(', '),
                style: AppType.note,
              ),
              const SizedBox(height: 26),
              Panel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    _row(
                      AppIcons.look,
                      'Look and feel',
                      note: 'Colour, dark mode, Home and widgets',
                      onTap: () => LookScreen.open(context),
                    ),
                    _row(
                      AppIcons.wallet,
                      'Monthly budget',
                      note: budget == null ? 'Not set' : Money.rupees(budget),
                      onTap: () => BudgetSheet.open(context),
                    ),
                    _row(
                      AppIcons.sensing,
                      'Payment detection',
                      note: 'What fills the ledger for you',
                      onTap: () => DetectionScreen.open(context),
                    ),
                    Row(
                      children: [
                        const LeafIcon(AppIcons.bell, size: 42),
                        const SizedBox(width: 14),
                        Expanded(
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Daily reminder at 9 pm',
                              style: AppType.bodyStrong,
                            ),
                            value: provider.preferences.eveningReminder,
                            onChanged: (on) {
                              Feel.tick();
                              provider.setEveningReminder(on);
                            },
                          ),
                        ),
                      ],
                    ),
                    _row(
                      AppIcons.shield,
                      'Privacy policy',
                      note: 'What stays on this phone',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PrivacyPolicyScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: _signOut,
                child: Text(_busy ? 'Please wait' : 'Sign out'),
              ),
              const SizedBox(height: 40),
              Text('Delete account', style: AppType.title),
              const SizedBox(height: 6),
              Text(
                'Permanently erases your account, every entry and task, and '
                'all data on this phone.',
                style: AppType.note,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _delete,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.red,
                    padding: EdgeInsets.zero,
                  ),
                  child: const Text('Delete my account'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    IconData icon,
    String title, {
    required String note,
    required VoidCallback onTap,
  }) => Pressable(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          LeafIcon(icon, size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppType.bodyStrong),
                Text(note, style: AppType.note),
              ],
            ),
          ),
          Icon(AppIcons.next, size: 17, color: AppColors.textSecondary),
        ],
      ),
    ),
  );
}
