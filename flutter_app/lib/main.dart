import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'app_scope.dart';
import 'core/logging/run_log.dart';
import 'core/theme/app_theme.dart';
import 'features/inbox/inbox_page.dart';
import 'features/shell/app_shell.dart';
import 'state/draft_store.dart';
import 'state/session_controller.dart';
import 'state/settings_controller.dart';
import 'state/update_controller.dart';

/// 从别的应用分享 / 选中文字进来时，需要在任意页面弹出提示并跳转。
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// 读取本机偏好设置；平台存储插件不可用时退回内存存储继续启动，
/// 避免单个插件异常把整个应用卡在启动失败页。
Future<SharedPreferences> loadAppPreferences() async {
  try {
    return await SharedPreferences.getInstance();
  } catch (error) {
    await RunLog.instance.error('偏好存储不可用，已降级为内存存储继续启动：$error');
    SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
    return SharedPreferences.getInstance();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await RunLog.instance.init();
    await RunLog.instance.info('启动');
    final preferences = await loadAppPreferences();
    final settings = SettingsController(preferences);
    final drafts = DraftStore(preferences);
    final session = await SessionController.create(preferences);

    Future<void> handleIncoming() async {
      await session.inbox.load();
      final messenger = rootScaffoldMessengerKey.currentState;
      if (messenger == null) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('已存入待导入（共 ${session.inbox.count} 项）'),
          action: SnackBarAction(
            label: '去看看',
            onPressed: () {
              rootNavigatorKey.currentState?.push(
                MaterialPageRoute<void>(builder: (_) => const InboxPage()),
              );
            },
          ),
        ),
      );
    }

    const shareChannel = MethodChannel('shijian/share');
    shareChannel.setMethodCallHandler((call) async {
      if (call.method == 'incoming') {
        await handleIncoming();
      }
    });
    // 冷启动：Dart 接线之前带来的内容由原生先攒着，这里主动取一次。
    try {
      final pending = await shareChannel.invokeMethod<List<Object?>>(
        'consumePending',
      );
      if (pending != null && pending.isNotEmpty) {
        await handleIncoming();
      }
    } catch (_) {}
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

/// 桌面端允许鼠标按住拖动滚动列表，触屏、触控板行为保持不变。
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };
}

class ShijianApp extends StatefulWidget {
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
  State<ShijianApp> createState() => _ShijianAppState();
}

class _ShijianAppState extends State<ShijianApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted && widget.settings.themeMode == ThemeMode.system) {
      setState(() {});
    }
  }

  Brightness get _brightness {
    return switch (widget.settings.themeMode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final brightness = _brightness;
        final isDark = brightness == Brightness.dark;
        // 页面里的 AppColors.xxx 直接读这里，必须在构建整棵树之前切换。
        AppColors.palette = isDark ? AppPalette.dark : AppPalette.light;
        return AppScope(
          session: widget.session,
          settings: widget.settings,
          drafts: widget.drafts,
          updates: widget.updates,
          child: MaterialApp(
            title: '拾笺',
            debugShowCheckedModeBanner: false,
            navigatorKey: rootNavigatorKey,
            scaffoldMessengerKey: rootScaffoldMessengerKey,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: widget.settings.themeMode,
            scrollBehavior: const _AppScrollBehavior(),
            builder: (context, child) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(
                  textScaler: TextScaler.linear(widget.settings.bodyFontScale),
                ),
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: const AppShell(),
          ),
        );
      },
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
                Text(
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
                  style: TextStyle(fontSize: 13, color: AppColors.danger),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    child: Text(
                      stack,
                      style: TextStyle(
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
