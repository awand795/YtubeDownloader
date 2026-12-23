import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/history_actions.dart';
import '../core/theme.dart';
import '../models/download_item.dart';
import '../models/download_options.dart';
import '../services/download_manager.dart';
import '../widgets/active_download_panel.dart';
import '../widgets/history_tile.dart';
import '../widgets/queue_panel.dart';
import 'storage_screen.dart';

/// Downloads tab: what is running plus the full history, split by media type.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final _manager = DownloadManager.instance;

  /// null = every entry.
  DownloadKind? _filter;

  AppPalette get c => AppPalette.of(context);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: _manager,
          builder: (context, _) {
            final tasks = _manager.activeTasks;
            final history = _manager.history;
            final filtered = _filter == null
                ? history
                : history.where((item) => item.kind == _filter).toList();
            final totalBytes = history.fold<int>(0, (sum, item) => sum + item.bytes);

            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Unduhan', style: Theme.of(context).textTheme.headlineSmall),
                            const SizedBox(height: 4),
                            Text(
                              history.isEmpty
                                  ? 'Belum ada berkas tersimpan'
                                  : '${history.length} berkas · ${formatBytes(totalBytes)}',
                              style: TextStyle(fontSize: 11.5, color: c.faint),
                            ),
                          ],
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const StorageScreen()),
                          ),
                          icon: const Icon(Icons.folder_open_rounded, size: 19),
                          color: c.muted,
                          style: IconButton.styleFrom(
                            backgroundColor: c.surface,
                            side: BorderSide(color: c.stroke),
                          ),
                          tooltip: 'Kelola penyimpanan',
                        ),
                      ],
                    ),
                  ),
                ),
                if (tasks.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: Column(
                        children: [
                          for (final task in tasks)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: ActiveDownloadPanel(task: task),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (_manager.queue.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                      child: QueuePanel(
                        tasks: _manager.queue,
                        waitingWifi: _manager.isWaitingForWifi,
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: _buildFilters(history),
                  ),
                ),
                if (filtered.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: _buildEmpty(),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    sliver: SliverList.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: HistoryTile(
                            item: item,
                            onOpen: () => openHistory(context, item),
                            onShare: () => shareHistory(context, item),
                            onDelete: () => deleteHistory(context, item),
                            onPlay: canPlay(item) ? () => playHistory(context, item) : null,
                            onOpenExtra: (extra) => openExtra(context, extra),
                          ),
                        );
                      },
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilters(List<HistoryItem> history) {
    int countOf(DownloadKind kind) =>
        history.where((item) => item.kind == kind).length;

    final entries = <({String label, DownloadKind? kind, int count})>[
      (label: 'Semua', kind: null, count: history.length),
      (label: 'Video', kind: DownloadKind.videoAudio, count: countOf(DownloadKind.videoAudio)),
      (label: 'Audio', kind: DownloadKind.audioOnly, count: countOf(DownloadKind.audioOnly)),
      (
        label: 'Video saja',
        kind: DownloadKind.videoOnly,
        count: countOf(DownloadKind.videoOnly),
      ),
      (label: 'Berkas', kind: DownloadKind.file, count: countOf(DownloadKind.file)),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _FilterChip(
                label: entry.label,
                count: entry.count,
                selected: _filter == entry.kind,
                onTap: () => setState(() => _filter = entry.kind),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    final label = switch (_filter) {
      DownloadKind.videoAudio => 'video dengan suara',
      DownloadKind.videoOnly => 'video tanpa suara',
      DownloadKind.audioOnly => 'audio',
      DownloadKind.file => 'berkas',
      null => 'unduhan',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 22),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.stroke),
      ),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: c.surfaceAlt,
              shape: BoxShape.circle,
              border: Border.all(color: c.stroke),
            ),
            child: Icon(Icons.download_done_rounded, size: 21, color: c.faint),
          ),
          const SizedBox(height: 12),
          Text(
            'Belum ada unduhan',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
          ),
          const SizedBox(height: 5),
          Text(
            'Belum ada $label di perangkat ini. Unduhan yang selesai akan muncul di sini dan terpisah per jenis berkas.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, height: 1.45, color: c.faint),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Material(
      color: selected ? c.accent.withValues(alpha: 0.12) : c.surface,
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: selected ? c.accent.withValues(alpha: 0.6) : c.stroke),
          ),
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? c.accent : c.muted,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? c.accent : c.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
