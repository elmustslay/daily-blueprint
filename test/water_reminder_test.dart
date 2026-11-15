import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/core/services/notification_service.dart';

void main() {
  group('Water Reminder Schedule & Payloads Tests', () {
    test('calculateWaterBlocks returns 7 blocks with exact start, end times and compact am/pm format', () {
      final blocks = NotificationService.calculateWaterBlocks(
        wakeMinutes: 7 * 60,
        stopDrinkingMinutes: 20 * 60,
        bottlesCount: 7,
      );

      expect(blocks.length, 7);

      expect(blocks[0].startMinutes, 420);
      expect(blocks[0].endMinutes, 531);
      expect(blocks[0].endTimeFormatted, '8:51am');

      expect(blocks[1].startMinutes, 531);
      expect(blocks[1].endMinutes, 642);
      expect(blocks[1].endTimeFormatted, '10:42am');

      expect(blocks[2].startMinutes, 642);
      expect(blocks[2].endMinutes, 754);
      expect(blocks[2].endTimeFormatted, '12:34pm');

      expect(blocks[3].startMinutes, 754);
      expect(blocks[3].endMinutes, 865);
      expect(blocks[3].endTimeFormatted, '2:25pm');

      expect(blocks[4].startMinutes, 865);
      expect(blocks[4].endMinutes, 977);
      expect(blocks[4].endTimeFormatted, '4:17pm');

      expect(blocks[5].startMinutes, 977);
      expect(blocks[5].endMinutes, 1088);
      expect(blocks[5].endTimeFormatted, '6:08pm');

      expect(blocks[6].startMinutes, 1088);
      expect(blocks[6].endMinutes, 1200);
      expect(blocks[6].endTimeFormatted, '8:00pm');
    });

    test('on track with bottle 2 at 10:12am (within 30 min of 10:42am deadline): notifies "drink 1 bottle by 10:42am"', () {
      final now = DateTime(2026, 11, 9, 10, 12);
      // Bottle 1 is checked, Bottle 2 is yellow and unchecked
      final waterState = [true, false, false, false, false, false, false];

      final payloads = NotificationService.generateWaterReminderPayloads(
        now: now,
        waterState: waterState,
        bottlesCount: 7,
        intervalMinutes: 8,
        leadNoticeMinutes: 30,
      );

      expect(payloads.isNotEmpty, isTrue);
      expect(payloads.first.scheduledTime, DateTime(2026, 11, 9, 10, 20));
      expect(payloads.first.body, 'drink 1 bottle by 10:42am');
      expect(payloads.first.deadlineFormatted, '10:42am');
    });

    test('on track with bottle 2 at 9:00am (> 30 min from 10:42am deadline): does not notify during early block', () {
      final now = DateTime(2026, 11, 9, 9, 0);
      // Bottle 1 checked, Bottle 2 unchecked
      final waterState = [true, false, false, false, false, false, false];

      final payloads = NotificationService.generateWaterReminderPayloads(
        now: now,
        waterState: waterState,
        bottlesCount: 7,
        intervalMinutes: 8,
        leadNoticeMinutes: 30,
      );

      // Between 9:00am and 10:12am, no notifications
      final earlyReminders = payloads.where((p) => p.scheduledTime.isBefore(DateTime(2026, 11, 9, 10, 12))).toList();
      expect(earlyReminders.isEmpty, isTrue);

      // In the final 30 minutes (after 10:12am), notifications begin!
      final lateReminders = payloads.where((p) => p.scheduledTime.isAfter(DateTime(2026, 11, 9, 10, 12)) && p.scheduledTime.isBefore(DateTime(2026, 11, 9, 10, 43))).toList();
      expect(lateReminders.isNotEmpty, isTrue);
      expect(lateReminders.first.body, 'drink 1 bottle by 10:42am');
    });

    test('late on water: earlier bottle was missed, so notifies immediately throughout block with total bottles due', () {
      final now = DateTime(2026, 11, 9, 9, 0); // 9:00am (block 1, deadline 10:42am)
      // Bottle 1 was NEVER checked (missed!), and Bottle 2 is unchecked
      final waterState = [false, false, false, false, false, false, false];

      final payloads = NotificationService.generateWaterReminderPayloads(
        now: now,
        waterState: waterState,
        bottlesCount: 7,
        intervalMinutes: 8,
        leadNoticeMinutes: 30,
      );

      expect(payloads.isNotEmpty, isTrue);
      // Fires immediately at 9:08am without waiting for 30-min window because user is already late!
      expect(payloads.first.scheduledTime, DateTime(2026, 11, 9, 9, 8));
      expect(payloads.first.body, 'drink 2 bottles by 10:42am');
    });

    test('after 8:00pm, no water notifications are scheduled', () {
      final now = DateTime(2026, 11, 9, 20, 5); // 8:05pm
      final waterState = [false, false, false, false, false, false, false];

      final payloads = NotificationService.generateWaterReminderPayloads(
        now: now,
        waterState: waterState,
        bottlesCount: 7,
        intervalMinutes: 8,
      );

      expect(payloads.isEmpty, isTrue);
    });
  });
}
