import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/download_item.dart';
import 'remote_thumb.dart';

class HistoryTile extends StatelessWidget {
  const HistoryTile({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onShare,
    required this.onDelete,
    this.onPlay,
    this.onOpenExtra,
  });

  final HistoryItem item;
  final VoidCallback onOpen;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  /// Opens the in-app player; null hides the play affordance.
  final VoidCallback? onPlay;

  /// Opens a subtitle/thumbnail file saved next to the media.
  final void Function(DownloadExtra extra)? onOpenExtra;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.stroke),
          ),
          child: Row(
            children: [
              Stack(
                children: [
                  RemoteThumb(url: item.thumbnail, width: 76, height: 52, radius: 10),
                  if (onPlay != null)
                    Positioned.fill(
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          onTap: onPlay,
                          borderRadius: BorderRadius.circular(10),
                          child: const Center(
                            child: Icon(Icons.play_circle_fill_rounded, size: 26, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  if (item.duration != null)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          formatDuration(item.duration),
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: c.text),
                    ),
                    SizedBox(height: 5),
                    Row(
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: c.surfaceAlt,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            item.label,
                            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: c.muted),
                          ),
                        ),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${formatBytes(item.bytes)} · ${item.uploader}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: c.faint),
                          ),
                        ),
                      ],
                    ),
                    if (item.extras.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          for (final extra in item.extras)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                onTap: onOpenExtra == null ? null : () => onOpenExtra!(extra),
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: c.mint.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: c.mint.withValues(alpha: 0.35)),
                                  ),
                                  child: Text(
                                    extra.label,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: c.mint,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, size: 18, color: c.muted),
                tooltip: 'Opsi',
                padding: EdgeInsets.zero,
                onSelected: (value) {
                  switch (value) {
                    case 'open':
                      onOpen();
                    case 'share':
                      onShare();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'open',
                    child: Row(
                      children: [
                        Icon(Icons.play_circle_outline_rounded, size: 17, color: c.text),
                        SizedBox(width: 10),
                        Text('Buka'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'share',
                    child: Row(
                      children: [
                        Icon(Icons.ios_share_rounded, size: 17, color: c.text),
                        SizedBox(width: 10),
                        Text('Bagikan'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline_rounded, size: 17, color: c.danger),
                        SizedBox(width: 10),
                        Text('Hapus', style: TextStyle(color: c.danger)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
