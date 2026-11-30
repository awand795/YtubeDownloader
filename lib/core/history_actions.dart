import 'package:flutter/material.dart';

import '../models/download_item.dart';
import '../screens/player_screen.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import 'theme.dart';

/// Open a finished download with whatever app can play it.
Future<void> openHistory(BuildContext context, HistoryItem item) =>
    _guard(context, () => DownloadManager.instance.openHistory(item));

Future<void> shareHistory(BuildContext context, HistoryItem item) =>
    _guard(context, () => DownloadManager.instance.shareHistory(item));

/// Whether the in-app player can handle this file.
bool canPlay(HistoryItem item) =>
    item.mime.startsWith('video') || item.mime.startsWith('audio');

Future<void> playHistory(BuildContext context, HistoryItem item) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PlayerScreen(
        title: item.title,
        locator: item.locator,
        mime: item.mime,
      ),
    ),
  );
}

Future<void> openExtra(BuildContext context, DownloadExtra extra) =>
    _guard(context, () => YtEngine.instance.open(extra.locator, extra.mime));

/// Confirms, then deletes both the file and its history entry.
Future<void> deleteHistory(BuildContext context, HistoryItem item) async {
  final c = AppPalette.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        'Hapus unduhan?',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text),
      ),
      content: Text(
        'Berkas "${item.title}" akan dihapus dari penyimpanan.',
        style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text('Batal', style: TextStyle(color: c.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text('Hapus', style: TextStyle(color: c.danger)),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  await DownloadManager.instance.removeHistory(item);
}

Future<void> _guard(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(error.toString())));
  }
}
