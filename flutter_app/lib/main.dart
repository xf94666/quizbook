import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_scope.dart';
import 'core/logging/run_log.dart';
import 'core/theme/app_theme.dart';
import 'features/shell/app_shell.dart';
import 'state/draft_store.dart';
import 'state/session_controller.dart';
import 'state/settings_controller.dart';
import 'state/update_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.paper,
      systemNavigationBarDividerColor: AppColors.paper,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  try {
    await RunLog.instance.init();
    await RunLog.instance.info('启动');
    final preferences = await SharedPreferences.getInstance();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = await SessionController.create(preferences);
    const MethodChannel('shijian/share').setMethodCallHandler((call) async {
      if (call.method == 'incoming') {
        await session.inbox.load();
      }
    });
    final updates = UpdateController(preferences);
    await updates.init();
    runApp(
      ShijianApp(
        session: session,
        settings: settings,
        drafts: drafts,
        updates: updates,
      ),
    );
  } catch (error, stack) {
    await RunLog.instance.error('启动失败：$error');
    runApp(_StartupErrorApp(message: '$error', stack: '$stack'));
  }
}

class ShijianApp extends StatelessWidget {
  const ShijianApp({
    super.key,
    required this.session,
    required this.settings,
    required this.drafts,
    required this.updates,
  });

  final SessionController session;
  final SettingsController settings;
  final DraftStore drafts;
  final UpdateController updates;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      session: session,
      settings: settings,
      drafts: drafts,
      updates: updates,
      child: MaterialApp(
        title: '拾笺',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.light,
        home: const AppShell(),
      ),
    );
  }
}

class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp({required this.message, required this.stack});

  final String message;
  final String stack;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '拾笺启动失败',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  style: const TextStyle(fontSize: 13, color: AppColors.danger),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    child: Text(
                      stack,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
