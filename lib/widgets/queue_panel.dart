import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/download_item.dart';
import '../services/download_manager.dart';

/// Paused and waiting downloads, shown under the active card.
class QueuePanel extends StatelessWidget {
  const QueuePanel({super.key, required this.tasks, this.waitingWifi = false});

  final List<DownloadTask> tasks;
  final bool waitingWifi;

  @override
  Widget build(BuildContext context) {
    if (tasks.isEmpty) return const SizedBox.shrink();
    final c = AppPalette.of(context);
    final manager = DownloadManager.instance;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.queue_music_rounded, size: 15, color: c.muted),
              const SizedBox(width: 8),
              Text(
                'Antrean · ${tasks.length}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.text),
              ),
              const Spacer(),
              if (waitingWifi)
                TextButton(
                  onPressed: manager.retryWaiting,
                  child: const Text('Coba sekarang'),
                ),
            ],
          ),
          if (waitingWifi) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.wifi_off_rounded, size: 12, color: c.amber),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Mode hemat data aktif: unduhan dilanjutkan otomatis saat terhubung Wi-Fi.',
                    style: TextStyle(fontSize: 10.5, height: 1.4, color: c.amber),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          for (final task in tasks)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(
                    task.isPaused && task.error != null
                        ? Icons.error_outline_rounded
                        : task.isPaused
                            ? Icons.pause_circle_outline_rounded
                            : Icons.schedule_rounded,
                    size: 15,
                    color: task.isPaused && task.error != null
                        ? c.danger
                        : task.isPaused
                            ? c.amber
                            : c.faint,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          task.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.text),
                        ),
                        Text(
                          task.isPaused && task.error != null
                              ? task.error!
                              : '${task.label} · ${task.statusLabel}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            height: 1.35,
                            color: task.isPaused && task.error != null
                                ? c.danger
                                : c.faint,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (task.isPaused)
                    TextButton(
                      onPressed: () => manager.resume(task),
                      child: Text(task.error != null ? 'Coba lagi' : 'Lanjut'),
                    ),
                  if (task.isPaused && manager.isCapturedTask(task))
                    IconButton(
                      onPressed: () => manager.refreshCapturedInBrowser(task),
                      icon: Icon(Icons.refresh_rounded, size: 17, color: c.accent),
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Segarkan tautan dari browser',
                    ),
                  IconButton(
                    onPressed: () => manager.cancelTask(task),
                    icon: Icon(Icons.close_rounded, size: 16, color: c.muted),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Batalkan',
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
