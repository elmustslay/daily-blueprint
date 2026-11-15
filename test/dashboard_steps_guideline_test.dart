import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/features/dashboard/data/steps_provider.dart';
import 'package:my_app/features/dashboard/presentation/dashboard_screen.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('formatStepsK', () {
    test('formats thousands with optional .5 decimal and raw integers below 1000', () {
      expect(formatStepsK(7500), '7.5k');
      expect(formatStepsK(5500), '5.5k');
      expect(formatStepsK(4000), '4k');
      expect(formatStepsK(850), '850');
    });
  });

  group('stepsBannerSpec', () {
    test('enforces strict 4k cap messaging on Tue, Thu, and Fri', () {
      for (final weekday in [DateTime.tuesday, DateTime.thursday, DateTime.friday]) {
        final under = StepsData(
          targetWeeklySteps: kDefaultWeeklySteps,
          naturalSteps: 3200,
          danceWorkouts: const [],
          lissWorkouts: const [],
          currentDailySteps: 3200,
          weekdayOverride: weekday,
        );
        final underSpec = stepsBannerSpec(under);
        expect(underSpec.text, 'You only have 800 left for the day to walk');
        expect(underSpec.color, Colors.orangeAccent);

        final reached = StepsData(
          targetWeeklySteps: kDefaultWeeklySteps,
          naturalSteps: 4000,
          danceWorkouts: const [],
          lissWorkouts: const [],
          currentDailySteps: 4000,
          weekdayOverride: weekday,
        );
        final reachedSpec = stepsBannerSpec(reached);
        expect(reachedSpec.text, 'Daily step limit reached! Rest up.');
        expect(reachedSpec.color, Colors.redAccent);
      }
    });

    test('shows remaining today, cap hit, over cap, and preserves daily goal even when week is done', () {
      final monProgress = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 2000,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 2000,
        weekdayOverride: DateTime.monday,
      );
      final monProgressSpec = stepsBannerSpec(monProgress);
      expect(monProgressSpec.color, Colors.blueAccent);
      expect(monProgressSpec.text, contains('left today'));

      final wedCapHit = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 5500,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 5500,
        weekdayOverride: DateTime.wednesday,
      );
      final wedCapHitSpec = stepsBannerSpec(wedCapHit);
      expect(wedCapHitSpec.text, '5.5k cap hit! Stop here \u00b7 32.5k this wk');
      expect(wedCapHitSpec.color, Colors.orangeAccent);

      final sunOverCap = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 38200,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 8200,
        weekdayOverride: DateTime.sunday,
      );
      final sunOverCapSpec = stepsBannerSpec(sunOverCap);
      expect(sunOverCapSpec.text, 'Over 7.5k cap (8.2k)! Rest up \u00b7 week done!');
      expect(sunOverCapSpec.color, Colors.redAccent);

      final satAfterWeeklyGoalMet = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 38000,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 3000,
        weekdayOverride: DateTime.saturday,
      );
      final satSpec = stepsBannerSpec(satAfterWeeklyGoalMet);
      expect(satSpec.text, '2.5k left today \u00b7 week done!');
      expect(satSpec.color, Colors.blueAccent);

      final sunAfterWeeklyGoalMet = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 43500,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 0,
        weekdayOverride: DateTime.sunday,
      );
      final sunSpec = stepsBannerSpec(sunAfterWeeklyGoalMet);
      expect(sunSpec.text, '7.5k left today \u00b7 week done!');
      expect(sunSpec.color, Colors.blueAccent);
    });
  });

  group('DashboardScreen Daily Guidelines UI', () {
    testWidgets('shows Wed cap warning once 5.5k hit and renders 7-day guidelines in Balance Sheet', (tester) async {
      _setPhoneViewport(tester);
      final testData = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 5500,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 5500,
        weekdayOverride: DateTime.wednesday,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stepsProvider.overrideWith((ref) async => testData),
          ],
          child: const MaterialApp(
            home: DashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const expectedBanner = '5.5k cap hit! Stop here \u00b7 32.5k this wk';
      expect(find.text(expectedBanner), findsOneWidget);

      await tester.tap(find.text(expectedBanner));
      await tester.pumpAndSettle();

      expect(find.text('Aerobic Balance Sheet 📊'), findsOneWidget);
      expect(find.text('Daily Guidelines (38k/wk):'), findsOneWidget);
      expect(find.text('Today: 5500 / 5.5k cap'), findsOneWidget);

      for (final day in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
        expect(find.text(day), findsOneWidget);
      }
      expect(find.text('7.5k\nmax'), findsNWidgets(2));
      expect(find.text('5.5k\nmax'), findsNWidgets(2));
      expect(find.text('4k\ncap'), findsNWidgets(3));
    });

    testWidgets('shows Tue 4k step limit banner', (tester) async {
      _setPhoneViewport(tester);
      final tuesdayData = StepsData(
        targetWeeklySteps: kDefaultWeeklySteps,
        naturalSteps: 3200,
        danceWorkouts: const [],
        lissWorkouts: const [],
        currentDailySteps: 3200,
        weekdayOverride: DateTime.tuesday,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stepsProvider.overrideWith((ref) async => tuesdayData),
          ],
          child: const MaterialApp(
            home: DashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You only have 800 left for the day to walk'), findsOneWidget);
    });
  });
}
