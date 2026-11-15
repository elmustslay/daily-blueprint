import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/foundation.dart';
import '../storage/shared_prefs.dart';
import '../../features/daily_plan/data/daily_plan_data.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    tz.initializeTimeZones();

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
      macOS: initializationSettingsDarwin,
    );

    await flutterLocalNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        debugPrint('Notification clicked: ${response.payload}');
      },
    );

    _initialized = true;
  }

  Future<void> requestPermissions() async {
    if (!_initialized) return;
    
    // iOS/macOS
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );

    // Android 13+ requires POST_NOTIFICATIONS permission which is handled by default if requested,
    // but flutter_local_notifications handles basic notification permissions automatically on Android < 13
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> scheduleTimerEnd({required int id, required String title, required String body, required int delaySeconds}) async {
    if (!_initialized) return;

    await flutterLocalNotificationsPlugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.now(tz.local).add(Duration(seconds: delaySeconds)),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'gym_timer_channel',
          'Gym Timers',
          channelDescription: 'Notifications for gym rest timers',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          presentBanner: true,
          presentList: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  static const int waterNotificationBaseId = 20000;
  static const int maxWaterNotifications = 60;

  Future<void> cancelTimer(int id) async {
    if (!_initialized) return;
    await flutterLocalNotificationsPlugin.cancel(id: id);
  }

  static String formatMinutes(int totalMinutes) {
    int h = (totalMinutes ~/ 60) % 24;
    int m = totalMinutes % 60;
    final period = h >= 12 ? 'pm' : 'am';
    int displayH = h % 12;
    if (displayH == 0) displayH = 12;
    final mStr = m.toString().padLeft(2, '0');
    return '$displayH:$mStr$period';
  }

  static List<WaterScheduleBlock> calculateWaterBlocks({
    int wakeMinutes = 7 * 60, // 420
    int stopDrinkingMinutes = 20 * 60, // 1200
    int bottlesCount = 7,
  }) {
    if (bottlesCount <= 0) return const [];
    final windowLength = stopDrinkingMinutes - wakeMinutes; // 780
    final minutesPerBottle = windowLength / bottlesCount; // 111.42857

    return List.generate(bottlesCount, (i) {
      final startMin = wakeMinutes + (i * minutesPerBottle).floor();
      final endMin = (i == bottlesCount - 1)
          ? stopDrinkingMinutes
          : wakeMinutes + ((i + 1) * minutesPerBottle).floor();
      return WaterScheduleBlock(
        bottleIndex: i,
        startMinutes: startMin,
        endMinutes: endMin,
        endTimeFormatted: formatMinutes(endMin),
      );
    });
  }

  static List<WaterReminderPayload> generateWaterReminderPayloads({
    required DateTime now,
    required List<bool> waterState,
    int wakeMinutes = 7 * 60,
    int stopDrinkingMinutes = 20 * 60,
    int bottlesCount = 7,
    int intervalMinutes = 8,
    int leadNoticeMinutes = 30,
    int maxCount = maxWaterNotifications,
  }) {
    if (bottlesCount <= 0 || waterState.length < bottlesCount) return const [];

    final windowLength = stopDrinkingMinutes - wakeMinutes;
    final minutesPerBottle = windowLength / bottlesCount;

    final todayStart = DateTime(now.year, now.month, now.day);
    final wakeTime = todayStart.add(Duration(minutes: wakeMinutes));
    final stopTime = todayStart.add(Duration(minutes: stopDrinkingMinutes));

    if (!now.isBefore(stopTime)) return const [];

    final blocks = calculateWaterBlocks(
      wakeMinutes: wakeMinutes,
      stopDrinkingMinutes: stopDrinkingMinutes,
      bottlesCount: bottlesCount,
    );

    DateTime nextTrigger;
    if (now.isBefore(wakeTime)) {
      nextTrigger = wakeTime.add(Duration(minutes: intervalMinutes));
    } else {
      nextTrigger = now.add(Duration(minutes: intervalMinutes));
    }

    final payloads = <WaterReminderPayload>[];

    while (nextTrigger.isBefore(stopTime) && payloads.length < maxCount) {
      final elapsed = nextTrigger.difference(wakeTime).inMinutes;
      final blockIndex = (elapsed / minutesPerBottle).floor().clamp(0, bottlesCount - 1);

      bool isCaughtUp = true;
      int dueCount = 0;
      bool hasOverdueFromPast = false;

      for (int i = 0; i <= blockIndex; i++) {
        if (!waterState[i]) {
          isCaughtUp = false;
          dueCount++;
          if (i < blockIndex) {
            hasOverdueFromPast = true;
          }
        }
      }

      if (!isCaughtUp) {
        final blockEndMin = blocks[blockIndex].endMinutes;
        final triggerMin = nextTrigger.hour * 60 + nextTrigger.minute;
        final minsUntilDeadline = blockEndMin - triggerMin;

        final shouldNotify = hasOverdueFromPast || (minsUntilDeadline <= leadNoticeMinutes);

        if (shouldNotify) {
          final deadlineStr = blocks[blockIndex].endTimeFormatted;
          final bottleText = dueCount == 1 ? '1 bottle' : '$dueCount bottles';
          final bodyText = 'drink $bottleText by $deadlineStr';

          payloads.add(
            WaterReminderPayload(
              scheduledTime: nextTrigger,
              bottleNumber: dueCount,
              deadlineFormatted: deadlineStr,
              body: bodyText,
            ),
          );
        }
      }

      nextTrigger = nextTrigger.add(Duration(minutes: intervalMinutes));
    }

    return payloads;
  }

  Future<void> cancelWaterReminders() async {
    if (!_initialized) return;
    for (int id = waterNotificationBaseId; id < waterNotificationBaseId + maxWaterNotifications; id++) {
      await flutterLocalNotificationsPlugin.cancel(id: id);
    }
  }

  Future<void> syncWaterReminders({
    List<bool>? todayWaterState,
    bool? isEnabled,
  }) async {
    if (!_initialized) return;

    final prefs = SharedPrefsLogic.instance;
    final enabled = isEnabled ?? (prefs.getBool('water_reminders_enabled') ?? true);

    await cancelWaterReminders();

    if (!enabled) return;

    final now = DateTime.now();
    final adjustedNow = now.subtract(const Duration(hours: 2));
    final currentWeekday = adjustedNow.weekday;

    final List<String> dayKeys = [
      DailyPlanData.mon,
      DailyPlanData.tue,
      DailyPlanData.wed,
      DailyPlanData.thu,
      DailyPlanData.fri,
      DailyPlanData.sat,
      DailyPlanData.sun,
    ];
    final todayKey = dayKeys[currentWeekday - 1];

    List<bool> waterState;
    if (todayWaterState != null) {
      waterState = todayWaterState;
    } else {
      final saved = prefs.getStringList('water_$todayKey');
      final count = DailyPlanData.waterBottles[todayKey] ?? 7;
      if (saved != null && saved.length == count) {
        waterState = saved.map((e) => e == 'true').toList();
      } else {
        waterState = List.filled(count, false);
      }
    }

    final bottlesCount = DailyPlanData.waterBottles[todayKey] ?? 7;

    final payloads = generateWaterReminderPayloads(
      now: now,
      waterState: waterState,
      bottlesCount: bottlesCount,
      intervalMinutes: 8,
      maxCount: maxWaterNotifications,
    );

    for (int i = 0; i < payloads.length; i++) {
      final payload = payloads[i];
      final delay = payload.scheduledTime.difference(DateTime.now());
      if (delay.isNegative) continue;

      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: waterNotificationBaseId + i,
        title: 'Water Reminder 💧',
        body: payload.body,
        scheduledDate: tz.TZDateTime.now(tz.local).add(delay),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'water_reminder_channel',
            'Water Reminders',
            channelDescription: 'Notifications for daily water intake schedule',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            presentBanner: true,
            presentList: true,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    }
  }
}

class WaterScheduleBlock {
  final int bottleIndex;
  final int startMinutes;
  final int endMinutes;
  final String endTimeFormatted;

  const WaterScheduleBlock({
    required this.bottleIndex,
    required this.startMinutes,
    required this.endMinutes,
    required this.endTimeFormatted,
  });
}

class WaterReminderPayload {
  final DateTime scheduledTime;
  final int bottleNumber;
  final String deadlineFormatted;
  final String body;

  const WaterReminderPayload({
    required this.scheduledTime,
    required this.bottleNumber,
    required this.deadlineFormatted,
    required this.body,
  });
}
