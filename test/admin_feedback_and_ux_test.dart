import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zetzy/app.dart';
import 'package:zetzy/core/constants/app_constants.dart';
import 'package:zetzy/core/services/audio_service.dart';
import 'package:zetzy/core/services/feedback_notification_service.dart';
import 'package:zetzy/core/theme/zetzy_theme.dart';
import 'package:zetzy/core/widgets/anti_cheat_pause_overlay.dart';
import 'package:zetzy/core/widgets/game_timer_badge.dart';
import 'package:zetzy/data/local/local_storage_service.dart';
import 'package:zetzy/data/local/settings_repository.dart';
import 'package:zetzy/data/models/feedback_entry.dart';
import 'package:zetzy/data/models/user_profile.dart';
import 'package:zetzy/data/remote/supabase_service.dart';
import 'package:zetzy/features/games/sudoku/sudoku_screen.dart';
import 'package:zetzy/features/shell/main_shell.dart';
import 'package:zetzy/l10n/app_localizations.dart';
import 'package:zetzy/providers/app_providers.dart';

class _StubAuthNotifier extends AuthNotifier {
  _StubAuthNotifier(this._profile);
  final UserProfile _profile;

  @override
  UserProfile build() => _profile;
}

class _StubPendingCountNotifier extends AdminPendingFeedbackCountNotifier {
  _StubPendingCountNotifier(this._count);
  final int _count;

  @override
  int build() => _count;

  @override
  Future<void> refresh() async {
    state = _count;
  }
}

class _FakeFeedbackSupabaseService extends SupabaseService {
  List<FeedbackEntry> pending = [];

  @override
  Future<List<FeedbackEntry>> fetchLatestPendingFeedbacks({
    int limit = 10,
  }) async {
    return pending.take(limit).toList();
  }
}

void main() {
  testWidgets(
    'Sudoku PRO+ conflict badge pauses timer with anti-cheat overlay until OK',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final localStorage = LocalStorageService.forTesting(prefs: prefs);
      final settingsRepo = SettingsRepository(prefs);
      final supa = SupabaseService();
      final audio = AudioService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(localStorage),
            settingsRepoProvider.overrideWithValue(settingsRepo),
            supabaseServiceProvider.overrideWithValue(supa),
            audioServiceProvider.overrideWithValue(audio),
          ],
          child: MaterialApp(
            theme: ZetzyThemes.buildTheme(ZetzyThemeMode.oledMidnight),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SudokuScreen(
              difficulty: DifficultyLevel.pro,
              isPractice: true,
            ),
          ),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        if (find.text('PRO+ mode: Conflict check only').evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
      }
      expect(find.text('PRO+ mode: Conflict check only'), findsOneWidget);

      // Not paused initially.
      var overlay = tester.widget<AntiCheatPauseOverlay>(
        find.byType(AntiCheatPauseOverlay),
      );
      expect(overlay.isPaused, isFalse);

      // Tap PRO+ conflict check badge -> dialog opens & game pauses.
      await tester.tap(find.text('PRO+ mode: Conflict check only'));
      await tester.pumpAndSettle();

      expect(find.text('PRO+ Conflict Check Mode'), findsOneWidget);
      overlay = tester.widget<AntiCheatPauseOverlay>(
        find.byType(AntiCheatPauseOverlay),
      );
      expect(overlay.isPaused, isTrue);

      final pausedElapsed = tester
          .widget<GameTimerBadge>(find.byType(GameTimerBadge))
          .elapsedMs;
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester.widget<GameTimerBadge>(find.byType(GameTimerBadge)).elapsedMs,
        pausedElapsed,
      );

      // Tap OK -> dialog closes & game resumes.
      await tester.tap(find.widgetWithText(FilledButton, 'OK'));
      await tester.pumpAndSettle();

      overlay = tester.widget<AntiCheatPauseOverlay>(
        find.byType(AntiCheatPauseOverlay),
      );
      expect(overlay.isPaused, isFalse);

      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.widget<GameTimerBadge>(find.byType(GameTimerBadge)).elapsedMs,
        greaterThan(pausedElapsed),
      );
    },
  );

  testWidgets(
    'Admin sees exclamation badge on Profile tab and Feedback button when pending > 0',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final localStorage = LocalStorageService.forTesting(prefs: prefs);
      final settingsRepo = SettingsRepository(prefs);
      final supa = SupabaseService();
      final audio = AudioService();

      final adminUser = UserProfile(
        id: 'admin-1',
        username: 'zenadmin',
        isGuest: false,
        role: UserRole.admin,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(localStorage),
            settingsRepoProvider.overrideWithValue(settingsRepo),
            supabaseServiceProvider.overrideWithValue(supa),
            audioServiceProvider.overrideWithValue(audio),
            authProvider.overrideWith(() => _StubAuthNotifier(adminUser)),
            adminPendingFeedbackCountProvider.overrideWith(
              () => _StubPendingCountNotifier(2),
            ),
          ],
          child: MaterialApp(
            theme: ZetzyThemes.buildTheme(ZetzyThemeMode.oledMidnight),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MainShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('nav_profile_feedback_alert')), findsOneWidget);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('admin_feedback_alert_icon')), findsOneWidget);
    },
  );

  testWidgets(
    'Regular player does not see admin feedback exclamation badge',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final localStorage = LocalStorageService.forTesting(prefs: prefs);
      final settingsRepo = SettingsRepository(prefs);
      final supa = SupabaseService();
      final audio = AudioService();

      final playerUser = UserProfile(
        id: 'player-1',
        username: 'zenplayer',
        isGuest: false,
        role: UserRole.player,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(localStorage),
            settingsRepoProvider.overrideWithValue(settingsRepo),
            supabaseServiceProvider.overrideWithValue(supa),
            audioServiceProvider.overrideWithValue(audio),
            authProvider.overrideWith(() => _StubAuthNotifier(playerUser)),
            adminPendingFeedbackCountProvider.overrideWith(
              () => _StubPendingCountNotifier(3),
            ),
          ],
          child: MaterialApp(
            theme: ZetzyThemes.buildTheme(ZetzyThemeMode.oledMidnight),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MainShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('nav_profile_feedback_alert')), findsNothing);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('admin_feedback_alert_icon')), findsNothing);
    },
  );

  testWidgets(
    'ZetzyApp releases stuck Shift on Android touch so double-tap selects only tapped word',
    (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final localStorage = LocalStorageService.forTesting(prefs: prefs);
      final settingsRepo = SettingsRepository(prefs);
      final supa = SupabaseService();
      final audio = AudioService();
      final ctrl = TextEditingController(text: 'satu dua tiga empat');
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(localStorage),
            settingsRepoProvider.overrideWithValue(settingsRepo),
            supabaseServiceProvider.overrideWithValue(supa),
            audioServiceProvider.overrideWithValue(audio),
          ],
          child: const ZetzyApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify theme provides explicit TextSelectionThemeData.
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.theme?.textSelectionTheme.selectionHandleColor, isNotNull);
      expect(app.theme?.textSelectionTheme.selectionColor, isNotNull);

      // Navigate to Feedback or host TextField inside ZetzyApp's root Listener.
      final navState = app.navigatorKey!.currentState!;
      navState.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Center(
              child: TextField(controller: ctrl, minLines: 2, maxLines: 4),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Focus field at end of text ("empat|") and simulate Android Gboard Shift stuck.
      await tester.tap(find.byType(TextField));
      await tester.pump();
      ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      expect(
        HardwareKeyboard.instance.isLogicalKeyPressed(
          LogicalKeyboardKey.shiftLeft,
        ),
        isTrue,
      );

      // Double tap on "satu" at start: Tap 1 releases stuck Shift, Tap 2 selects only "satu".
      final box = tester.getRect(find.byType(TextField));
      final firstWordOffset = Offset(box.left + 20, box.top + 20);
      await tester.tapAt(firstWordOffset);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(firstWordOffset);
      await tester.pumpAndSettle();

      expect(
        HardwareKeyboard.instance.isLogicalKeyPressed(
          LogicalKeyboardKey.shiftLeft,
        ),
        isFalse,
      );
      expect(ctrl.selection.textInside(ctrl.text), 'satu');
    },
  );

  test(
    'FeedbackNotificationService seeds baseline once and deduplicates new feedback alerts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeSupa = _FakeFeedbackSupabaseService();
      final service = FeedbackNotificationService.instance;

      final existing = FeedbackEntry(
        id: 'fb-1',
        userId: 'u-1',
        username: 'alpha',
        message: 'Old pending item',
        appVersion: '0.0.7',
        createdAt: DateTime.utc(2026, 12, 10),
        updatedAt: DateTime.utc(2026, 12, 10),
      );
      fakeSupa.pending = [existing];

      // First run seeds baseline without spamming historical notifications.
      final firstCount = await service.checkAndNotifyPendingFeedbacks(
        supa: fakeSupa,
        prefs: prefs,
      );
      expect(firstCount, 0);

      // Brand new item arrives -> notifies once.
      final incoming = FeedbackEntry(
        id: 'fb-2',
        userId: 'u-2',
        username: 'beta',
        message: 'New bug report from user',
        appVersion: '0.0.7',
        createdAt: DateTime.utc(2026, 12, 12),
        updatedAt: DateTime.utc(2026, 12, 12),
      );
      fakeSupa.pending = [incoming, existing];

      final secondCount = await service.checkAndNotifyPendingFeedbacks(
        supa: fakeSupa,
        prefs: prefs,
      );
      expect(secondCount, 1);

      // Re-checking does not notify for fb-2 again.
      final repeatCount = await service.checkAndNotifyPendingFeedbacks(
        supa: fakeSupa,
        prefs: prefs,
      );
      expect(repeatCount, 0);
    },
  );
}
