import 'dart:async';

import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/search_hit.dart';
import '../models/video_info.dart';
import '../services/engine.dart';
import '../widgets/remote_thumb.dart';
import 'result_screen.dart';

/// Results of a `ytsearch` lookup. Tapping a row analyses that video and opens
/// the usual quality picker.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.query});

  final String query;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  List<SearchHit>? _hits;
  String? _error;
  bool _busyHiddenWork = false;
  String? _openingId;
  DateTime? _startedAt;
  Timer? _ticker;

  AppPalette get c => AppPalette.of(context);

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static bool _isStaleEngine(String message) {
    final lower = message.toLowerCase();
    return lower.contains('page needs to be reloaded') ||
        lower.contains('unable to extract') ||
        lower.contains('unable to download webpage') ||
        lower.contains('403') ||
        lower.contains('forbidden') ||
        lower.contains('failed to parse json');
  }

  Future<void> _search({bool allowAutoUpdate = true}) async {
    if (!mounted) return;
    setState(() {
      _hits = null;
      _error = null;
      _openingId = null;
      _startedAt = DateTime.now();
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    try {
      final hits = await YtEngine.instance.search(widget.query);
      _ticker?.cancel();
      if (!mounted) return;
      setState(() => _hits = hits);
    } on EngineException catch (error) {
      _ticker?.cancel();
      if (!mounted) return;
      // A stale bundled yt-dlp is the usual cause of a failed ytsearch.
      // Update once automatically, then search again instead of leaving the
      // user stuck on the error screen.
      if (allowAutoUpdate && error.code != 'TIMEOUT' && _isStaleEngine(error.message)) {
        _toast('Memperbarui mesin yt-dlp lalu mencari ulang…');
        try {
          await YtEngine.instance.update();
          if (!mounted) return;
          await _search(allowAutoUpdate: false);
          return;
        } catch (_) {
          // Update failed: show the original search error below.
          if (!mounted) return;
        }
      }
      setState(() {
        _error = _isStaleEngine(error.message)
            ? 'YouTube menolak permintaan pencarian. Coba perbarui mesin yt-dlp, lalu ulangi.'
            : error.message;
      });
    } catch (error) {
      _ticker?.cancel();
      if (!mounted) return;
      setState(() => _error = 'Pencarian gagal: $error');
    } finally {
      _ticker?.cancel();
    }
  }

  Future<void> _updateEngine() async {
    setState(() => _busyHiddenWork = true);
    try {
      await YtEngine.instance.update();
      _toast('Mesin yt-dlp diperbarui');
      await _search(allowAutoUpdate: false);
    } catch (error) {
      _toast('Gagal memperbarui: $error');
    } finally {
      if (mounted) setState(() => _busyHiddenWork = false);
    }
  }

  Future<void> _open(SearchHit hit) async {
    setState(() => _openingId = hit.id);
    try {
      Map<String, dynamic> json;
      try {
        json = await YtEngine.instance.analyze(hit.url, playlist: false);
      } on EngineException catch (error) {
        final lower = error.message.toLowerCase();
        final retriable = !lower.contains('tepat waktu') &&
            (lower.contains('page needs to be reloaded') ||
                lower.contains('unable to extract') ||
                lower.contains('unable to download webpage') ||
                lower.contains('403') ||
                lower.contains('forbidden'));
        if (!retriable || error.code == 'TIMEOUT') rethrow;
        if (mounted) _toast('Memperbarui mesin yt-dlp…');
        try {
          await YtEngine.instance.update();
        } on EngineException catch (updateError) {
          throw EngineException(
            'Mesin yt-dlp gagal diperbarui. Periksa koneksi internet (sebaiknya Wi-Fi), '
            'lalu buka menu Pengaturan → Perbarui mesin sekarang.\n'
            '${updateError.message}',
            code: error.code,
          );
        }
        json = await YtEngine.instance.analyze(hit.url, playlist: false);
      }
      final info = VideoInfo.fromJson(json);
      if (info.formats.isEmpty) {
        throw EngineException('Video ini tidak punya format yang bisa diunduh.');
      }
      if (!mounted) return;
      // Clear the spinner before opening the quality picker so the search row
      // does not stay busy while ResultScreen is on top.
      setState(() => _openingId = null);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ResultScreen(info: info)),
      );
    } on EngineException catch (error) {
      final lower = error.message.toLowerCase();
      _toast(
        lower.contains('sign in to confirm') || lower.contains('not a bot')
            ? 'YouTube meminta verifikasi. Impor cookies di menu Pengaturan.'
            : lower.contains('timed out') || lower.contains('tepat waktu')
                ? 'Koneksi terlalu lama. Periksa internet lalu coba lagi.'
                : error.message,
      );
    } catch (error) {
      _toast('Gagal membaca video: $error');
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cari video', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text)),
            Text(
              widget.query,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: c.faint),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _hits == null ? null : _search,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            color: c.muted,
            tooltip: 'Ulangi pencarian',
          ),
        ],
      ),
      body: SafeArea(top: false, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    final error = _error;
    if (error != null) return _buildError(error);
    final hits = _hits;
    if (hits == null) return _buildLoading();
    if (hits.isEmpty) return _buildNoResults();
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      physics: const BouncingScrollPhysics(),
      itemCount: hits.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final hit = hits[index];
        return _ResultRow(
          hit: hit,
          busy: _openingId == hit.id,
          onTap: () => _open(hit),
        );
      },
    );
  }

  Widget _buildLoading() {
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
            'Mencari di YouTube…',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
          ),
          const SizedBox(height: 4),
          Text(
            seconds < 1
                ? 'Menghubungi YouTube…'
                : '${formatEta(seconds)} berjalan${seconds >= 12 ? ' · batas waktu 35 dtk' : ''}',
            style: TextStyle(fontSize: 11.5, color: c.faint),
          ),
        ],
      ),
    );
  }

  Widget _buildError(String message) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off_rounded, size: 34, color: c.danger),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.5, color: c.text),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _busyHiddenWork ? null : _search,
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const Text('Coba lagi'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _busyHiddenWork ? null : _updateEngine,
              icon: _busyHiddenWork
                  ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent))
                  : const Icon(Icons.system_update_alt_rounded, size: 16),
              label: Text(_busyHiddenWork ? 'Memperbarui…' : 'Perbarui mesin yt-dlp'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoResults() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, size: 34, color: c.faint),
            const SizedBox(height: 12),
            Text(
              'Tidak ada hasil untuk "${widget.query}"',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
            ),
            const SizedBox(height: 6),
            Text(
              'Coba kata kunci lain, atau tempel tautan video langsung di Beranda.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, height: 1.45, color: c.faint),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.hit, required this.busy, required this.onTap});

  final SearchHit hit;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.stroke),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  RemoteThumb(url: hit.thumbnail, width: 108, height: 62, radius: 9),
                  if (hit.duration != null)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          formatDuration(hit.duration),
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hit.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3, color: c.text),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      hit.uploader,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: c.faint),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              busy
                  ? Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Membaca…',
                            style: TextStyle(fontSize: 9, color: c.faint),
                          ),
                        ],
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: Icon(Icons.download_rounded, size: 18, color: c.accent),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
