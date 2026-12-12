import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zetzy/core/routing/app_router.dart';
import 'package:zetzy/core/services/dynamic_icon_service.dart';
import 'package:zetzy/core/services/feedback_notification_service.dart';
import 'package:zetzy/core/theme/zetzy_theme.dart';
import 'package:zetzy/l10n/app_localizations.dart';
import 'package:zetzy/providers/app_providers.dart';

class ZetzyApp extends ConsumerStatefulWidget {
  const ZetzyApp({super.key});

  @override
  ConsumerState<ZetzyApp> createState() => _ZetzyAppState();
}

class _ZetzyAppState extends ConsumerState<ZetzyApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    Future.microtask(_syncDynamicIcon);
    Future.microtask(_initNotificationsAndAdminSync);
  }

  Future<void> _initNotificationsAndAdminSync() async {
    await FeedbackNotificationService.instance.init(
      navigatorKey: _navigatorKey,
    );
    await _syncAdminFeedbackMonitoring();
  }

  Future<void> _syncAdminFeedbackMonitoring() async {
    if (!mounted) return;
    final user = ref.read(authProvider);
    final supa = ref.read(supabaseServiceProvider);
    await FeedbackNotificationService.instance.syncAdminMonitoring(
      isAdmin: user.isAdmin,
      userId: user.isGuest ? null : user.id,
      supa: supa,
      onPendingChanged: () {
        if (mounted) {
          ref.read(adminPendingFeedbackCountProvider.notifier).refresh();
        }
      },
    );
  }

  void _syncDynamicIcon() {
    if (!mounted) return;
    final settings = ref.read(settingsProvider);
    DynamicIconService.instance.syncLauncherIcon(
      themeMode: settings.themeMode,
      abyssalAlterEgo: settings.abyssalCyanAlterEgo,
    );
  }

  bool _handleHardwareKey(KeyEvent _) {
    ref.read(audioServiceProvider).notifyUserInteraction();
    return false;
  }

  /// Guards against Flutter Android virtual-keyboard bug (#98720 / #184744)
  /// where Shift remains latched in [HardwareKeyboard], causing double-taps or
  /// taps on a word to extend selection from the end of the sentence.
  void _releaseStuckAndroidShiftOnTouch(PointerDownEvent event) {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        event.kind != PointerDeviceKind.touch) {
      return;
    }
    final keyboard = HardwareKeyboard.instance;
    for (final physicalKey in keyboard.physicalKeysPressed) {
      final logicalKey = keyboard.lookUpLayout(physicalKey);
      if (logicalKey == LogicalKeyboardKey.shiftLeft ||
          logicalKey == LogicalKeyboardKey.shiftRight) {
        keyboard.handleKeyEvent(
          KeyUpEvent(
            physicalKey: physicalKey,
            logicalKey: logicalKey!,
            timeStamp: event.timeStamp,
            synthesized: true,
          ),
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = state == AppLifecycleState.resumed;
    if (isForeground ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      ref.read(audioServiceProvider).handleAppLifecycleState(isForeground);
      _syncDynamicIcon();
    }
    if (isForeground) {
      _syncAdminFeedbackMonitoring();
      if (ref.read(authProvider).isAdmin) {
        ref.read(adminPendingFeedbackCountProvider.notifier).refresh();
      }
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    ref.listen(
      settingsProvider.select((s) => (s.themeMode, s.abyssalCyanAlterEgo)),
      (_, next) => DynamicIconService.instance.syncLauncherIcon(
        themeMode: next.$1,
        abyssalAlterEgo: next.$2,
      ),
    );
    ref.listen(
      authProvider.select((u) => (u.isAdmin, u.id)),
      (_, _) => _syncAdminFeedbackMonitoring(),
    );
    // Keep offline score sync listener alive across app lifetime
    ref.watch(scoreSyncControllerProvider);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        ref.read(audioServiceProvider).notifyUserInteraction();
        _releaseStuckAndroidShiftOnTouch(event);
      },
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'Zetzy',
        debugShowCheckedModeBanner: false,
        theme: ZetzyThemes.buildTheme(
          settings.themeMode,
          abyssalAlterEgo: settings.abyssalCyanAlterEgo,
        ),
        locale: Locale(settings.localeCode),
        supportedLocales: const [Locale('en'), Locale('id')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        initialRoute: AppRouter.home,
        onGenerateRoute: AppRouter.onGenerateRoute,
      ),
    );
  }
}
