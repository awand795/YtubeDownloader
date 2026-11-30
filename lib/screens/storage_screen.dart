import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/history_actions.dart';
import '../core/theme.dart';
import '../models/download_item.dart';
import '../models/download_options.dart';
import '../services/download_manager.dart';

/// Folder manager: what each download costs and bulk cleanup.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  final _manager = DownloadManager.instance;
  bool _busy = false;

  AppPalette get c => AppPalette.of(context);

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _deleteAll(List<HistoryItem> items) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Hapus semua unduhan?',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
        ),
        content: Text(
          '${items.length} berkas akan dihapus dari penyimpanan. Riwayatnya juga dikosongkan.',
          style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Batal', style: TextStyle(color: c.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Hapus semua', style: TextStyle(color: c.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    for (final item in items) {
      await _manager.removeHistory(item);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _toast('Semua unduhan dihapus');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Kelola penyimpanan',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text),
        ),
      ),
      body: ListenableBuilder(
        listenable: _manager,
        builder: (context, _) {
          final items = _manager.history;
          final total = items.fold<int>(0, (sum, item) => sum + item.bytes);
          final videoBytes = items
              .where((item) => item.kind != DownloadKind.audioOnly)
              .fold<int>(0, (sum, item) => sum + item.bytes);
          final audioBytes = total - videoBytes;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            physics: const BouncingScrollPhysics(),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [c.surface, c.surfaceAlt.withValues(alpha: c.isDark ? 0.6 : 0.9)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: c.stroke),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total terpakai',
                      style: TextStyle(fontSize: 10.5, letterSpacing: 1, color: c.faint),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatBytes(total),
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: c.text),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _Stat(label: 'Video', value: formatBytes(videoBytes)),
                        const SizedBox(width: 18),
                        _Stat(label: 'Audio', value: formatBytes(audioBytes)),
                        const SizedBox(width: 18),
                        _Stat(label: 'Berkas', value: '${items.length}'),
                      ],
                    ),
                  ],
                ),
              ),
              if (items.isNotEmpty) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _deleteAll(items),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: Text(_busy ? 'Menghapus…' : 'Hapus semua unduhan'),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Berkas tersimpan',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text),
                ),
                const SizedBox(height: 8),
                for (final item in items)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.stroke),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          item.kind == DownloadKind.audioOnly
                              ? Icons.music_note_rounded
                              : Icons.movie_rounded,
                          size: 16,
                          color: c.muted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.text),
                              ),
                              Text(
                                '${item.label} · ${formatBytes(item.bytes)}'
                                '${item.extras.isEmpty ? '' : ' · ${item.extras.length} berkas tambahan'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, color: c.faint),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => deleteHistory(context, item),
                          icon: Icon(Icons.delete_outline_rounded, size: 17, color: c.danger),
                          tooltip: 'Hapus',
                        ),
                      ],
                    ),
                  ),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 26),
                  child: Text(
                    'Belum ada berkas tersimpan. Unduhan yang selesai akan muncul di sini beserta ukurannya.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, height: 1.5, color: c.faint),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 9.5, color: c.faint)),
        Text(
          value,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.text),
        ),
      ],
    );
  }
}
