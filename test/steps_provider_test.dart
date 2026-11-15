import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/features/dashboard/data/steps_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('StepsProvider Targets & Migration', () {
    test('kDailyStepTargets keeps Tue/Thu/Fri at 4k and sums to 38k default', () {
      expect(kDailyStepTargets, [7500, 4000, 5500, 4000, 4000, 5500, 7500]);
      expect(kDailyStepTargets.reduce((a, b) => a + b), kDefaultWeeklySteps);
      expect(kDefaultWeeklySteps, 38000);
      expect(kStepLimitDays, {DateTime.tuesday, DateTime.thursday, DateTime.friday});
      expect(kDailyStepTargets[DateTime.tuesday - 1], 4000);
      expect(kDailyStepTargets[DateTime.thursday - 1], 4000);
      expect(kDailyStepTargets[DateTime.friday - 1], 4000);
    });

    test('StepsData applies [7500, 4000, 5500, 4000, 4000, 5500, 7500] daily guidelines and cap flags', () {
      const expectedSchedule = [7500, 4000, 5500, 4000, 4000, 5500, 7500];
      for (var weekday = 1; weekday <= 7; weekday++) {
        final expectedCap = expectedSchedule[weekday - 1];
        final isLimitDay = kStepLimitDays.contains(weekday);

        final underCap = StepsData(
          targetWeeklySteps: kDefaultWeeklySteps,
          naturalSteps: expectedCap - 1,
          danceWorkouts: const [],
          lissWorkouts: const [],
          currentDailySteps: expectedCap - 1,
          weekdayOverride: weekday,
        );
        expect(underCap.dailyGuideline, expectedCap);
        expect(underCap.dailyTarget, expectedCap);
        expect(underCap.isDailyLimit, isLimitDay);
        expect(underCap.isDailyCapHit, isFalse);
        expect(underCap.isOverDailyCap, isFalse);

        final atCap = StepsData(
          targetWeeklySteps: kDefaultWeeklySteps,
          naturalSteps: expectedCap,
          danceWorkouts: const [],
          lissWorkouts: const [],
          currentDailySteps: expectedCap,
          weekdayOverride: weekday,
        );
        expect(atCap.isDailyCapHit, isTrue);
        expect(atCap.isOverDailyCap, isFalse);

        final overCap = StepsData(
          targetWeeklySteps: kDefaultWeeklySteps,
          naturalSteps: expectedCap + 1,
          danceWorkouts: const [],
          lissWorkouts: const [],
          currentDailySteps: expectedCap + 1,
          weekdayOverride: weekday,
        );
        expect(overCap.isDailyCapHit, isTrue);
        expect(overCap.isOverDailyCap, isTrue);
      }
    });

    test('extra steps earlier in the week do not reduce or zero out Sat/Sun targets', () {
      final saturdayAfterWeeklyGoalMet = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 40000,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 1500,
        weekdayOverride: DateTime.saturday,
      );
      expect(saturdayAfterWeeklyGoalMet.stepsRemainingWeekly, 0);
      expect(saturdayAfterWeeklyGoalMet.dailyTarget, 5500);
      expect(saturdayAfterWeeklyGoalMet.stepsRemainingToday, 4000);

      final sundayAfterWeeklyGoalMet = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 45000,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 0,
        weekdayOverride: DateTime.sunday,
      );
      expect(sundayAfterWeeklyGoalMet.stepsRemainingWeekly, 0);
      expect(sundayAfterWeeklyGoalMet.dailyTarget, 7500);
      expect(sundayAfterWeeklyGoalMet.stepsRemainingToday, 7500);
    });

    test('TargetWeeklyStepsNotifier migrates legacy 60k once to 38k', () async {
      SharedPreferences.setMockInitialValues({'target_weekly_steps': 60000});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(targetWeeklyStepsProvider), 38000);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(targetWeeklyStepsProvider), 38000);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('target_weekly_steps'), 38000);
      expect(prefs.getBool('target_weekly_steps_38k_migrated'), isTrue);
    });

    test('TargetWeeklyStepsNotifier preserves custom value after migration flag is set', () async {
      SharedPreferences.setMockInitialValues({
        'target_weekly_steps': 45000,
        'target_weekly_steps_38k_migrated': true,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(targetWeeklyStepsProvider);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(targetWeeklyStepsProvider), 45000);
    });
  });
}
