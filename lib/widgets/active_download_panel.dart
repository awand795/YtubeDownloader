import 'package:flutter/material.dart';

import '../models/download_item.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import 'active_download_card.dart';

/// The running download card plus the open/share plumbing it needs.
class ActiveDownloadPanel extends StatelessWidget {
  const ActiveDownloadPanel({super.key, required this.task});

  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final manager = DownloadManager.instance;
    return ActiveDownloadCard(
      task: task,
      onCancel: () => manager.cancelTask(task),
      onDismiss: () => manager.dismissActive(task),
      onPause: () => manager.pauseTask(task),
      onOpen: () => _run(context, () => _openFile(task)),
      onShare: () => _run(context, () => _shareFile(task)),
    );
  }

  Future<void> _openFile(DownloadTask task) async {
    final locator = task.locator;
    if (locator == null) return;
    await YtEngine.instance.open(locator, task.mime);
  }

  Future<void> _shareFile(DownloadTask task) async {
    final locator = task.locator;
    if (locator == null) return;
    await YtEngine.instance.share(locator, task.mime);
  }

  Future<void> _run(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }
}
