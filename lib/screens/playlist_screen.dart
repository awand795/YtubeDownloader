import 'dart:async';

import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/download_item.dart';
import '../models/download_options.dart';
import '../models/search_hit.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import '../widgets/remote_thumb.dart';

enum _PlaylistMode { hd, audio }

/// Downloads a whole playlist (up to 25 entries) into the queue at once.
class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key, required this.url});

  final String url;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  List<SearchHit>? _hits;
  String? _error;
  final Set<String> _selected = {};
  _PlaylistMode _mode = _PlaylistMode.hd;
  DateTime? _startedAt;
  Timer? _ticker;
  bool _queued = false;

  AppPalette get c => AppPalette.of(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _hits = null;
      _error = null;
      _startedAt = DateTime.now();
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    try {
      final hits = await YtEngine.instance.playlist(widget.url);
      if (!mounted) return;
      setState(() {
        _hits = hits;
        _selected
          ..clear()
          ..addAll(hits.map((hit) => hit.id));
      });
    } on EngineException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Gagal membaca playlist: $error');
    } finally {
      _ticker?.cancel();
    }
  }

  static const _hd = DownloadOption(
    kind: DownloadKind.videoAudio,
    title: 'HD',
    subtitle: 'Hingga 1080p · audio digabung',
    badge: '',
    container: 'MP4',
    args: [
      '-f',
      'bv*[height<=1080][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=1080]+ba/b[height<=1080]',
      '--merge-output-format',
      'mp4',
    ],
    ext: 'mp4',
    mime: 'video/mp4',
    bytes: null,
    merge: true,
  );

  static const _audio = DownloadOption(
    kind: DownloadKind.audioOnly,
    title: 'Audio',
    subtitle: 'M4A kualitas asli',
    badge: '',
    container: 'M4A',
    args: ['-f', 'bestaudio[ext=m4a]/bestaudio', '-x', '--audio-format', 'm4a'],
    ext: 'm4a',
    mime: 'audio/mp4',
    bytes: null,
    merge: false,
  );

  Future<void> _queueSelected() async {
    final hits = _hits;
    if (hits == null || _selected.isEmpty) return;
    final option = _mode == _PlaylistMode.hd ? _hd : _audio;
    final jobs = hits
        .where((hit) => _selected.contains(hit.id))
        .map(
          (hit) => DownloadJob(
            url: hit.url,
            title: hit.title,
            uploader: hit.uploader,
            thumbnail: hit.thumbnail,
            duration: hit.duration,
            option: option,
          ),
        )
        .toList();
    setState(() => _queued = true);
    try {
      await DownloadManager.instance.enqueueAll(jobs);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text('${jobs.length} unduhan masuk antrean')),
        );
    } catch (error) {
      if (!mounted) return;
      setState(() => _queued = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('Gagal menambah antrean: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Unduh playlist',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text),
        ),
        actions: [
          IconButton(
            onPressed: _hits == null ? null : _load,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            color: c.muted,
            tooltip: 'Muat ulang',
          ),
        ],
      ),
      bottomNavigationBar: _hits == null || _hits!.isEmpty ? null : _buildBottomBar(),
      body: SafeArea(top: false, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.playlist_remove_rounded, size: 34, color: c.danger),
              const SizedBox(height: 12),
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Coba lagi')),
            ],
          ),
        ),
      );
    }
    final hits = _hits;
    if (hits == null) {
      final started = _startedAt;
      final seconds = started == null ? 0 : DateTime.now().difference(started).inSeconds;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.4, color: c.accent),
            ),
            const SizedBox(height: 14),
            Text(
              'Membaca playlist…',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
            ),
            const SizedBox(height: 4),
            Text(
              seconds < 1 ? 'Menghubungi YouTube…' : '${formatEta(seconds)} berjalan',
              style: TextStyle(fontSize: 11.5, color: c.faint),
            ),
          ],
        ),
      );
    }
    if (hits.isEmpty) {
      return Center(
        child: Text(
          'Playlist ini tidak punya video yang bisa diunduh.',
          style: TextStyle(fontSize: 12.5, color: c.muted),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      physics: const BouncingScrollPhysics(),
      itemCount: hits.length,
      itemBuilder: (context, index) {
        final hit = hits[index];
        final checked = _selected.contains(hit.id);
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() {
                if (checked) {
                  _selected.remove(hit.id);
                } else {
                  _selected.add(hit.id);
                }
              }),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: checked ? c.accent.withValues(alpha: 0.5) : c.stroke),
                ),
                child: Row(
                  children: [
                    RemoteThumb(url: hit.thumbnail, width: 72, height: 44, radius: 8),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            hit.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: c.text),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${hit.uploader} · ${formatDuration(hit.duration)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: c.faint),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      checked ? Icons.check_circle_rounded : Icons.circle_outlined,
                      size: 20,
                      color: checked ? c.accent : c.faint,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomBar() {
    final total = _selected.length;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.stroke)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    'Terpilih $total video',
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      if (_selected.length == _hits!.length) {
                        _selected.clear();
                      } else {
                        _selected
                          ..clear()
                          ..addAll(_hits!.map((hit) => hit.id));
                      }
                    }),
                    child: Text(_selected.length == _hits!.length ? 'Kosongkan' : 'Pilih semua'),
                  ),
                ],
              ),
              Row(
                children: [
                  _ModeChip(
                    label: 'HD',
                    icon: Icons.movie_rounded,
                    selected: _mode == _PlaylistMode.hd,
                    onTap: () => setState(() => _mode = _PlaylistMode.hd),
                  ),
                  const SizedBox(width: 8),
                  _ModeChip(
                    label: 'Audio',
                    icon: Icons.music_note_rounded,
                    selected: _mode == _PlaylistMode.audio,
                    onTap: () => setState(() => _mode = _PlaylistMode.audio),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: _queued || total == 0 ? null : _queueSelected,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: Text(_queued ? 'Menambahkan…' : 'Unduh $total'),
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

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Material(
      color: selected ? c.accent.withValues(alpha: 0.12) : c.surfaceAlt,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? c.accent.withValues(alpha: 0.6) : c.stroke),
          ),
          child: Row(
            children: [
              Icon(icon, size: 15, color: selected ? c.accent : c.muted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? c.accent : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
