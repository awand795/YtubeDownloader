import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../models/download_item.dart';
import '../models/download_options.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import '../services/terabox_service.dart';
import '../widgets/remote_thumb.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

/// Reads a TeraBox share link, previews videos and queues selected files.
class TeraboxScreen extends StatefulWidget {
  const TeraboxScreen({super.key, required this.url});

  final String url;

  @override
  State<TeraboxScreen> createState() => _TeraboxScreenState();
}

class _TeraboxScreenState extends State<TeraboxScreen> {
  final Set<String> _selected = {};

  TeraboxShare? _share;
  String? _error;
  bool _loading = true;
  bool _starting = false;

  AppPalette get c => AppPalette.of(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final share = await YtEngine.instance.teraboxResolve(widget.url);
      if (!mounted) return;
      setState(() {
        _share = share;
        _loading = false;
        _selected
          ..clear()
          ..addAll(share.files.length == 1 ? [share.files.first.fsId] : const []);
      });
    } on EngineException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } on TeraboxException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Gagal membaca tautan TeraBox: $error';
        _loading = false;
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
    if (!mounted) return;
    // Cookies may have changed while Settings was open.
    await _load();
  }

  Future<void> _preview(TeraboxFile file) async {
    final url = file.hasDirectLink ? file.dlink : file.streamUrl;
    if (url.isEmpty) {
      _toast('Berkas ini tidak bisa dipratinjau.');
      return;
    }
    final headers = file.headers.isEmpty
        ? const {
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
            'Referer': 'https://www.terabox.com/',
          }
        : file.headers;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen.network(
          title: file.hasDirectLink ? file.name : '${file.name} · pratinjau',
          url: url,
          httpHeaders: headers,
        ),
      ),
    );
  }

  DownloadOption _optionFor(TeraboxFile file) {
    final kind = file.isVideo
        ? DownloadKind.videoAudio
        : file.isAudio
            ? DownloadKind.audioOnly
            : DownloadKind.file;
    final ext = file.extension.isEmpty ? 'bin' : file.extension;
    final args = <String>['--no-playlist'];
    file.headers.forEach((key, value) {
      args.addAll(['--add-header', '$key: $value']);
    });
    return DownloadOption(
      kind: kind,
      title: file.name,
      subtitle: '${ext.toUpperCase()} · file asli TeraBox',
      badge: '',
      container: ext.toUpperCase(),
      args: args,
      ext: ext,
      mime: file.mime,
      bytes: file.size > 0 ? file.size : null,
      merge: false,
    );
  }

  String _safeTemplate(TeraboxFile file) {
    final name = file.name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll('%', '%%')
        .trim();
    final base = name.isEmpty ? 'Berkas' : name;
    return '$base [${file.fsId}].${file.extension.isEmpty ? 'bin' : file.extension}';
  }

  Future<void> _startDownload() async {
    final share = _share;
    if (share == null || _selected.isEmpty || _starting) return;
    final files = share.files.where((file) => _selected.contains(file.fsId)).toList();
    final missingLink = files.where((file) => !file.hasDirectLink).toList();
    if (missingLink.isNotEmpty) {
      await _showCookieRequired(rejected: share.hasCookie);
      return;
    }
    setState(() => _starting = true);
    try {
      final jobs = files
          .map(
            (file) => DownloadJob(
              url: file.dlink,
              title: file.name,
              uploader: 'TeraBox',
              thumbnail: file.thumb,
              duration: file.duration == null ? null : Duration(seconds: file.duration!),
              option: _optionFor(file),
              outputTemplate: _safeTemplate(file),
              refreshUrl: widget.url,
              teraboxFileId: file.fsId,
            ),
          )
          .toList();
      await DownloadManager.instance.enqueueAll(jobs);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${jobs.length} file TeraBox masuk antrean unduhan',
            ),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      setState(() => _starting = false);
      _toast('Gagal menambah antrean: $error');
    }
  }

  Future<void> _showCookieRequired({bool rejected = false}) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          rejected ? 'Cookies TeraBox ditolak' : 'Perlu cookies TeraBox',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text),
        ),
        content: Text(
          rejected
              ? 'Cookies TeraBox sudah tersimpan, tetapi TeraBox tidak memberikan '
                  'tautan unduh untuk berbagi ini. Cookie kemungkinan sudah '
                  'kedaluwarsa atau sesi akun belum login.\n\n'
                  'Masuk ulang ke terabox.com di browser, salin ulang nilai cookie '
                  '"ndus", lalu tempel di Pengaturan → Cookies TeraBox.'
              : 'TeraBox hanya memberi tautan unduh file asli ke akun gratis. '
                  'Masuk ke terabox.com di browser, salin cookie "ndus", lalu tempel di '
                  'Pengaturan → Cookies TeraBox.\n\n'
                  'Tanpa cookies, video tetap bisa dipratinjau 30 detik.',
          style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('Nanti', style: TextStyle(color: c.muted)),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _openSettings();
            },
            child: Text(rejected ? 'Perbarui cookies' : 'Buka Pengaturan'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TeraBox',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text),
            ),
            Text(
              'Pilih file untuk diunduh',
              style: TextStyle(fontSize: 11, color: c.faint),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            color: c.muted,
            tooltip: 'Muat ulang',
          ),
        ],
      ),
      bottomNavigationBar: _share == null || _share!.isEmpty ? null : _buildBottomBar(),
      body: SafeArea(top: false, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading) {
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
              'Membaca tautan TeraBox…',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
            ),
            const SizedBox(height: 4),
            Text(
              'Mengambil daftar file dari berbagi',
              style: TextStyle(fontSize: 11.5, color: c.faint),
            ),
          ],
        ),
      );
    }
    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 34, color: c.danger),
              const SizedBox(height: 14),
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.5, color: c.text),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    final share = _share;
    if (share == null) return const SizedBox.shrink();
    if (share.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Tidak ada file yang bisa diunduh dari tautan TeraBox ini.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.5, color: c.muted),
          ),
        ),
      );
    }
    final totalBytes = share.files.fold<int>(0, (sum, file) => sum + file.size);
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: _buildSummary(share, totalBytes),
          ),
        ),
        if (!share.hasCookie || _cookieRejected(share))
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: _buildCookieNotice(share),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          sliver: SliverList.builder(
            itemCount: share.files.length,
            itemBuilder: (context, index) {
              final file = share.files[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildFileTile(file),
              );
            },
          ),
        ),
      ],
    );
  }

  bool _hasDirect(TeraboxShare share) =>
      share.files.any((file) => file.hasDirectLink);

  /// A cookie is configured, but TeraBox still withheld every download link.
  bool _cookieRejected(TeraboxShare share) =>
      share.hasCookie && share.files.isNotEmpty && !_hasDirect(share);

  Widget _buildSummary(TeraboxShare share, int totalBytes) {
    final countLabel = '${share.files.length} file';
    final sizeLabel = formatBytes(totalBytes);
    final ready = _hasDirect(share);
    final rejected = _cookieRejected(share);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            share.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              height: 1.3,
              letterSpacing: -0.2,
              color: c.text,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.folder_outlined, size: 13, color: c.faint),
              const SizedBox(width: 5),
              Text(
                sizeLabel == '—' ? countLabel : '$countLabel · $sizeLabel',
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontSize: 11.5,
                  color: c.muted,
                ),
              ),
              if (share.folderCount > 0) ...[
                const SizedBox(width: 10),
                Text(
                  '${share.folderCount} folder ditelusuri',
                  style: TextStyle(fontSize: 11, color: c.faint),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: ready ? c.mint : c.amber,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  ready
                      ? 'Siap mengunduh file asli'
                      : rejected
                          ? 'Cookies TeraBox ditolak · tempel ulang'
                          : 'Mode pratinjau · unduh file penuh butuh cookies',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: ready ? c.mint : c.amber,
                  ),
                ),
              ),
              if (!ready)
                TextButton(
                  onPressed: _openSettings,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(rejected ? 'Perbarui' : 'Atur'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCookieNotice(TeraboxShare share) {
    final rejected = _cookieRejected(share);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: c.amber.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.amber.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: c.amber),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              rejected
                  ? 'Cookies TeraBox tersimpan, tetapi TeraBox tidak memberikan '
                      'tautan unduh. Cookie mungkin kedaluwarsa atau akun belum '
                      'login — salin ulang cookie "ndus" dari terabox.com lalu '
                      'tempel di Pengaturan → Cookies TeraBox.'
                  : 'TeraBox hanya memberi tautan file asli ke akun gratis. '
                      'Untuk unduh penuh, tempel cookie ndus di Pengaturan. '
                      'Video tetap bisa dipratinjau 30 detik tanpa login.',
              style: TextStyle(fontSize: 11, height: 1.45, color: c.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileTile(TeraboxFile file) {
    final checked = _selected.contains(file.fsId);
    final meta = <String>[];
    if (file.size > 0) meta.add(formatBytes(file.size));
    if (file.duration != null && file.duration! > 0) {
      meta.add(formatDuration(Duration(seconds: file.duration!)));
    }
    if (file.height != null && file.height! > 0) meta.add('${file.height}p');
    final ext = file.extension.toUpperCase();
    if (ext.isNotEmpty) meta.add(ext);
    if (file.isVideo && !file.hasDirectLink) meta.add('pratinjau 30 dtk');

    return Material(
      color: checked ? c.accent.withValues(alpha: 0.07) : c.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => setState(() {
          if (checked) {
            _selected.remove(file.fsId);
          } else {
            _selected.add(file.fsId);
          }
        }),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: checked ? c.accent.withValues(alpha: 0.55) : c.stroke,
            ),
          ),
          child: Row(
            children: [
              _CheckBox(checked: checked),
              const SizedBox(width: 10),
              Stack(
                children: [
                  RemoteThumb(
                    url: file.thumb,
                    width: 74,
                    height: 50,
                    radius: 9,
                  ),
                  if (file.canPreview)
                    Positioned.fill(
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(9),
                        child: InkWell(
                          onTap: () => _preview(file),
                          borderRadius: BorderRadius.circular(9),
                          child: const Center(
                            child: Icon(
                              Icons.play_circle_fill_rounded,
                              size: 25,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        color: c.text,
                      ),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        meta.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppFonts.mono,
                          fontSize: 10,
                          color: c.faint,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (file.canPreview)
                IconButton(
                  onPressed: () => _preview(file),
                  icon: Icon(
                    file.hasDirectLink
                        ? Icons.play_arrow_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 20,
                  ),
                  color: c.muted,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Putar pratinjau',
                )
              else
                Icon(
                  file.hasDirectLink ? Icons.download_rounded : Icons.lock_outline_rounded,
                  size: 16,
                  color: file.hasDirectLink ? c.accent : c.faint,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final share = _share!;
    final selectedFiles =
        share.files.where((file) => _selected.contains(file.fsId)).toList();
    final selectedBytes = selectedFiles.fold<int>(0, (sum, file) => sum + file.size);
    final allSelected = _selected.length == share.files.length && share.files.isNotEmpty;
    final count = selectedFiles.length;

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.stroke)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    'Terpilih $count dari ${share.files.length}',
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                  if (selectedBytes > 0) ...[
                    const SizedBox(width: 6),
                    Text(
                      '· ${formatBytes(selectedBytes)}',
                      style: TextStyle(
                        fontFamily: AppFonts.mono,
                        fontSize: 11,
                        color: c.faint,
                      ),
                    ),
                  ],
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      if (allSelected) {
                        _selected.clear();
                      } else {
                        _selected.addAll(share.files.map((file) => file.fsId));
                      }
                    }),
                    child: Text(allSelected ? 'Kosongkan' : 'Pilih semua'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: count == 0 || _starting ? null : _startDownload,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: _starting
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: c.onAccent),
                        )
                      : const Icon(Icons.download_rounded, size: 19),
                  label: Text(
                    _starting
                        ? 'Menambahkan…'
                        : count == 0
                            ? 'Pilih file untuk diunduh'
                            : 'Unduh $count file',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckBox extends StatelessWidget {
  const _CheckBox({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: checked ? c.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: checked ? c.accent : c.stroke,
          width: checked ? 1.4 : 1.4,
        ),
      ),
      child: checked
          ? Icon(Icons.check_rounded, size: 14, color: c.onAccent)
          : null,
    );
  }
}
