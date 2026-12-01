import 'dart:async';

import 'package:flutter/material.dart';

import 'core/app_settings.dart';
import 'core/crash_log.dart';
import 'core/theme.dart';
import 'screens/app_shell.dart';
import 'services/download_manager.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  CrashLog.install();
  unawaited(AppSettings.instance.load());
  unawaited(DownloadManager.instance.load());
  runApp(const YtubeDownloaderApp());
}

class YtubeDownloaderApp extends StatelessWidget {
  const YtubeDownloaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) {
        return MaterialApp(
                     title: 'YtubeDownloader',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(brightness: Brightness.light),
          darkTheme: buildAppTheme(),
          themeMode: AppSettings.instance.themeMode,
          home: const AppShell(),
        );
      },
    );
  }
}
