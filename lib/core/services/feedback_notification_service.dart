import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';
import 'package:zetzy/core/routing/app_router.dart';
import 'package:zetzy/data/models/feedback_entry.dart';
import 'package:zetzy/data/remote/supabase_service.dart';

const String _bgTaskUniqueName = 'zetzy_admin_feedback_poll';
const String _bgTaskName = 'zetzy_admin_feedback_check';

const String _prefAdminMonitorEnabled = 'zetzy_bg_feedback_admin_enabled';
const String _prefFeedbackNotifiedIds = 'zetzy_feedback_notified_ids';
const String _prefFeedbackSeeded = 'zetzy_feedback_notif_seeded';

const String _androidChannelId = 'zetzy_feedback_admin';
const String _androidChannelName = 'Admin Feedback Alerts';
const String _androidChannelDesc =
    'Notifications when players submit new feedback to the admin inbox.';

/// Background WorkManager entry point that checks for new pending feedback
/// items even when the Android app has been closed.
@pragma('vm:entry-point')
void feedbackBackgroundDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    if (taskName != _bgTaskName && taskName != _bgTaskUniqueName) {
      return true;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_prefAdminMonitorEnabled) != true) {
        return true;
      }

      final supa = SupabaseService();
      await supa.initialize();
      if (!supa.isAvailable || supa.currentAuthUser == null) {
        return true;
      }

      final profile = await supa.fetchCurrentProfile();
      if (profile == null || !profile.isAdmin) {
        await prefs.setBool(_prefAdminMonitorEnabled, false);
        return true;
      }

      final service = FeedbackNotificationService.instance;
      await service.initPluginOnly();
      await service.checkAndNotifyPendingFeedbacks(supa: supa, prefs: prefs);
    } catch (e) {
      debugPrint('Background feedback poll skipped: $e');
    }

    return true;
  });
}

/// Manages local notifications, Android WorkManager background polling, and
/// foreground Supabase Realtime alerts for admin feedback moderation.
class FeedbackNotificationService {
  FeedbackNotificationService._();

  static final FeedbackNotificationService instance =
      FeedbackNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  GlobalKey<NavigatorState>? _navigatorKey;
  bool _pluginInitialized = false;
  bool _workmanagerInitialized = false;
  bool _permissionRequested = false;
  bool _launchRouteHandled = false;
  String? _activeAdminUserId;
  RealtimeChannel? _realtimeChannel;
  SupabaseService? _realtimeSupa;

  bool get _isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> init({GlobalKey<NavigatorState>? navigatorKey}) async {
    _navigatorKey = navigatorKey;
    await initPluginOnly();

    if (!_launchRouteHandled && _isAndroidNative) {
      _launchRouteHandled = true;
      try {
        final launchDetails = await _plugin.getNotificationAppLaunchDetails();
        final payload = launchDetails?.notificationResponse?.payload;
        if (launchDetails?.didNotificationLaunchApp == true &&
            payload != null &&
            payload.startsWith('feedback:')) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _openFeedbackRoute();
          });
        }
      } catch (e) {
        debugPrint('Notification launch details skipped: $e');
      }
    }
  }

  Future<void> initPluginOnly() async {
    if (_pluginInitialized || !_isAndroidNative) return;
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );
      _pluginInitialized = true;
    } catch (e) {
      debugPrint('Notification plugin init skipped: $e');
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null && payload.startsWith('feedback:')) {
      _openFeedbackRoute();
    }
  }

  void _openFeedbackRoute() {
    final nav = _navigatorKey?.currentState;
    if (nav == null) return;
    nav.pushNamed(AppRouter.feedback);
  }

  /// Synchronizes background polling and foreground Realtime listeners with
  /// the current authenticated admin status.
  Future<void> syncAdminMonitoring({
    required bool isAdmin,
    required String? userId,
    required SupabaseService supa,
    required VoidCallback onPendingChanged,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final shouldMonitor = isAdmin && supa.isAvailable && userId != null;
      await prefs.setBool(_prefAdminMonitorEnabled, shouldMonitor);

      if (!shouldMonitor) {
        _activeAdminUserId = null;
        await _teardownRealtime();
        await _cancelBackgroundWorker();
        await prefs.setBool(_prefFeedbackSeeded, false);
        await prefs.remove(_prefFeedbackNotifiedIds);
        return;
      }

      if (_isAndroidNative) {
        await initPluginOnly();
        await _requestAndroidPermissionOnce();
        await _ensureBackgroundWorkerScheduled();
      }

      if (_activeAdminUserId != userId || _realtimeChannel == null) {
        _activeAdminUserId = userId;
        await _teardownRealtime();
        _realtimeSupa = supa;
        _realtimeChannel = supa.subscribeAdminFeedbackChanges(
          onChange: (insertedPending) async {
            if (insertedPending != null) {
              await notifyIfUnseen(entry: insertedPending, prefs: prefs);
            }
            onPendingChanged();
          },
        );
      }

      await checkAndNotifyPendingFeedbacks(supa: supa, prefs: prefs);
    } catch (e) {
      debugPrint('Admin feedback monitoring sync skipped: $e');
    }
  }

  Future<void> _requestAndroidPermissionOnce() async {
    if (_permissionRequested || !_isAndroidNative) return;
    _permissionRequested = true;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('Notification permission request skipped: $e');
    }
  }

  Future<void> _ensureBackgroundWorkerScheduled() async {
    if (!_isAndroidNative) return;
    try {
      if (!_workmanagerInitialized) {
        await Workmanager().initialize(feedbackBackgroundDispatcher);
        _workmanagerInitialized = true;
      }
      await Workmanager().registerPeriodicTask(
        _bgTaskUniqueName,
        _bgTaskName,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      debugPrint('WorkManager schedule skipped: $e');
    }
  }

  Future<void> _cancelBackgroundWorker() async {
    if (!_isAndroidNative) return;
    try {
      if (_workmanagerInitialized) {
        await Workmanager().cancelByUniqueName(_bgTaskUniqueName);
      }
    } catch (e) {
      debugPrint('WorkManager cancel skipped: $e');
    }
  }

  Future<void> _teardownRealtime() async {
    final channel = _realtimeChannel;
    final supa = _realtimeSupa;
    _realtimeChannel = null;
    _realtimeSupa = null;
    if (channel != null && supa != null) {
      try {
        await supa.removeRealtimeChannel(channel);
      } catch (_) {}
    }
  }

  /// Checks recent pending feedbacks and raises local notifications for any
  /// unseen items after initial baseline seeding.
  Future<int> checkAndNotifyPendingFeedbacks({
    required SupabaseService supa,
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final pending = await supa.fetchLatestPendingFeedbacks(limit: 10);
    final seen = (store.getStringList(_prefFeedbackNotifiedIds) ?? <String>[])
        .toList();
    final seenSet = seen.toSet();

    final seeded = store.getBool(_prefFeedbackSeeded) ?? false;
    if (!seeded) {
      final baseline = pending.map((e) => e.id).take(100).toList();
      await store.setStringList(_prefFeedbackNotifiedIds, baseline);
      await store.setBool(_prefFeedbackSeeded, true);
      return 0;
    }

    var notifiedCount = 0;
    for (final entry in pending) {
      if (seenSet.contains(entry.id)) continue;
      seenSet.add(entry.id);
      seen.insert(0, entry.id);
      await _showFeedbackNotification(entry);
      notifiedCount++;
    }

    if (notifiedCount > 0) {
      await store.setStringList(
        _prefFeedbackNotifiedIds,
        seen.take(100).toList(),
      );
    }
    return notifiedCount;
  }

  /// Notifies the admin immediately for a single Realtime feedback insert if
  /// not already notified.
  Future<void> notifyIfUnseen({
    required FeedbackEntry entry,
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final seen = (store.getStringList(_prefFeedbackNotifiedIds) ?? <String>[])
        .toList();
    if (seen.contains(entry.id)) return;
    seen.insert(0, entry.id);
    await store.setBool(_prefFeedbackSeeded, true);
    await store.setStringList(
      _prefFeedbackNotifiedIds,
      seen.take(100).toList(),
    );
    await _showFeedbackNotification(entry);
  }

  Future<void> _showFeedbackNotification(FeedbackEntry entry) async {
    if (!_isAndroidNative) return;
    await initPluginOnly();
    try {
      final sender = entry.username.trim().isEmpty
          ? 'Player'
          : '@${entry.username.trim()}';
      final body = entry.message.trim();
      final preview = body.length > 120 ? '${body.substring(0, 117)}...' : body;

      const androidDetails = AndroidNotificationDetails(
        _androidChannelId,
        _androidChannelName,
        channelDescription: _androidChannelDesc,
        importance: Importance.max,
        priority: Priority.high,
      );
      const details = NotificationDetails(android: androidDetails);

      await _plugin.show(
        id: entry.id.hashCode & 0x7fffffff,
        title: 'Feedback baru dari $sender',
        body: preview,
        notificationDetails: details,
        payload: 'feedback:${entry.id}',
      );
    } catch (e) {
      debugPrint('Show feedback notification skipped: $e');
    }
  }
}
