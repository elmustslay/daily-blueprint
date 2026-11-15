import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme.dart';
import 'core/app_restarter.dart';
import 'core/storage/shared_prefs.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/learn_tigrinya/data/mastery_provider.dart';
import 'core/services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: ".env");
  } catch (_) {
    // Ignore if .env is missing
  }
  await SharedPrefsLogic.init();
  MasteryStorage.loadSettings();
  await NotificationService().init();
  runApp(
    AppRestarter(
      onBeforeRestart: MasteryStorage.loadSettings,
      child: const ProviderScope(
        child: MyApp(),
      ),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'El App',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const DashboardScreen(),
    );
  }
}
