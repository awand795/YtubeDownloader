import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../core/history_actions.dart';
import '../core/theme.dart';
import '../models/video_info.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import '../widgets/active_download_panel.dart';
import '../widgets/engine_badge.dart';
import '../widgets/history_tile.dart';
import '../widgets/queue_panel.dart';
import 'playlist_screen.dart';
import 'result_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onOpenDownloads});

  final VoidCallback onOpenDownloads;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _manager = DownloadManager.instance;

  StreamSubscription<String>? _linkSubscription;
  String? _lastClipboardLink;

  EngineStatus? _status;
  bool _preparing = true;
  bool _analyzing = false;
  String? _engineError;
  DateTime? _analyzeStartedAt;
  Timer? _analyzeTicker;

  AppPalette get c => AppPalette.of(context);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    WidgetsBinding.instance.addObserver(this);
    _listenForSharedLinks();
    _prepareEngine();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumeSharedLink();
      _maybeFillFromClipboard();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSubscription?.cancel();
    _analyzeTicker?.cancel();
    _controller
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _consumeSharedLink();
    _maybeFillFromClipboard();
  }

  /// Links shared from YouTube (or any app) land in the field automatically.
  void _listenForSharedLinks() {
    try {
      _linkSubscription = YtEngine.instance.sharedLinks.listen(
        (link) => _applyLink(link, source: 'bagikan'),
        onError: (_) {},
      );
    } catch (_) {
      // Running without the Android engine (tests, desktop).
    }
  }

  Future<void> _consumeSharedLink() async {
    try {
      final link = await YtEngine.instance.takeSharedLink();
      if (link == null || link.isEmpty) return;
      _applyLink(link, source: 'bagikan');
    } catch (_) {}
  }

  void _applyLink(String link, {required String source}) {
    if (!mounted) return;
    // The channel may deliver the same link twice (initial intent + stream).
    if (_controller.text.trim() == link) return;
    _controller
      ..text = link
      ..selection = TextSelection.collapsed(offset: link.length);
    _toast('Tautan dari $source siap dianalisa');
  }

  /// Offers the link sitting in the clipboard when the field is still empty.
  Future<void> _maybeFillFromClipboard() async {
    if (!mounted || _controller.text.trim().isNotEmpty) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      final link = _normalizeLink(text);
      if (link == null || link == _lastClipboardLink) return;
      _lastClipboardLink = link;
      if (!mounted || _controller.text.trim().isNotEmpty) return;
      _controller
        ..text = link
        ..selection = TextSelection.collapsed(offset: link.length);
      _toast('Tautan YouTube terdeteksi di clipboard');
    } catch (_) {}
  }

  void _onTextChanged() => setState(() {});

  Future<void> _prepareEngine() async {
    setState(() {
      _preparing = true;
      _engineError = null;
    });
    try {
      final status = await YtEngine.instance.init();
      if (!mounted) return;
      setState(() {
        _status = status;
        _preparing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _engineError = error.toString();
        _preparing = false;
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Accepts a full link, a share link, or a bare 11-character video id.
  String? _normalizeLink(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(text)) {
      return 'https://www.youtube.com/watch?v=$text';
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return null;
    final host = uri.host.toLowerCase().replaceFirst('www.', '');
    const hosts = {
      'youtube.com',
      'm.youtube.com',
      'music.youtube.com',
      'youtu.be',
      'youtube-nocookie.com',
    };
    if (!hosts.contains(host)) return null;
    return text;
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('Clipboard kosong');
      return;
    }
    _controller
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
  }

  /// One field, two jobs: a link opens the quality picker, anything else is a
  /// title search (VidMate style).
  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      _toast('Tulis judul video atau tempel tautan YouTube.');
      return;
    }
    FocusScope.of(context).unfocus();
    final link = _normalizeLink(text);
    if (link == null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SearchScreen(query: text)),
      );
      return;
    }
    if (_looksLikePlaylist(link)) {
      _askPlaylist(link);
      return;
    }
    _analyze(link);
  }

  bool _looksLikePlaylist(String link) {
    final uri = Uri.tryParse(link);
    final list = uri?.queryParameters['list'];
    return list != null && list.isNotEmpty;
  }

  Future<void> _askPlaylist(String link) async {
    final playlist = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Tautan playlist',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
        ),
        content: Text(
          'Tautan ini bagian dari playlist. Unduh semua video di playlist, atau hanya video ini saja?',
          style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Video ini saja', style: TextStyle(color: c.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Pilih playlist'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (playlist == true) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => PlaylistScreen(url: link)),
      );
    } else {
      await _analyze(link);
    }
  }

  Future<void> _analyze(String link) async {
    setState(() {
      _analyzing = true;
      _analyzeStartedAt = DateTime.now();
    });
    // yt-dlp gives no progress while it reads the page, so tick a counter to
    // make the wait visible instead of a silent spinner.
    _analyzeTicker?.cancel();
    _analyzeTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    try {
      Map<String, dynamic> json;
      try {
        json = await YtEngine.instance.analyze(link);
      } on EngineException catch (error) {
        // The bundled yt-dlp is often too old; a stale engine commonly fails
        // with "The page needs to be reloaded" or 403. Try one automatic
        // update + retry before surfacing the error.
        final lower = error.message.toLowerCase();
        final retriable = lower.contains('page needs to be reloaded') ||
            lower.contains('unable to extract') ||
            lower.contains('403') ||
            lower.contains('forbidden');
        if (!retriable) rethrow;
        _toast('Memperbarui mesin yt-dlp…');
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
        json = await YtEngine.instance.analyze(link);
      }
      final info = VideoInfo.fromJson(json);
      if (info.formats.isEmpty) {
        throw EngineException('Video ini tidak punya format yang bisa diunduh.');
      }
      _analyzeTicker?.cancel();
      if (!mounted) return;
      setState(() => _analyzing = false);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ResultScreen(info: info)),
      );
    } on EngineException catch (error) {
      _analyzeTicker?.cancel();
      if (!mounted) return;
      setState(() => _analyzing = false);
      final lower = error.message.toLowerCase();
      if (lower.contains('sign in to confirm') || lower.contains('not a bot')) {
        _toast('YouTube meminta verifikasi. Impor cookies di menu Pengaturan.');
      } else if (lower.contains('page needs to be reloaded')) {
        _toast('Mesin yt-dlp perlu diperbarui. Buka Pengaturan → Perbarui mesin sekarang.');
      } else if (lower.contains('403') || lower.contains('forbidden')) {
        _toast('YouTube menolak akses (403). Coba perbarui mesin di menu Pengaturan.');
      } else {
        _toast(error.message);
      }
    } catch (error) {
      _analyzeTicker?.cancel();
      if (!mounted) return;
      setState(() => _analyzing = false);
      _toast('Gagal membaca video: $error');
    }
  }

  String get _submitLabel {
    if (_normalizeLink(_controller.text) != null) {
      final started = _analyzeStartedAt;
      if (!_analyzing || started == null) return 'Analisa tautan';
      final seconds = DateTime.now().difference(started).inSeconds;
      return seconds < 1 ? 'Menganalisa video…' : 'Menganalisa video… ${formatEta(seconds)}';
    }
    return 'Cari video';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: _manager,
          builder: (context, _) {
            final task = _manager.active;
            final recent = _manager.history.take(3).toList();
            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                    child: _buildHeader(),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                    child: _buildSearchCard(),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: EngineBadge(
                      status: _status,
                      preparing: _preparing,
                      error: _engineError,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
                      ),
                    ),
                  ),
                ),
                if (task != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                      child: ActiveDownloadPanel(task: task),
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
                    padding: const EdgeInsets.fromLTRB(20, 26, 6, 10),
                    child: Row(
                      children: [
                        Text(
                          'Terakhir diunduh',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 15),
                        ),
                        const Spacer(),
                        if (_manager.history.isNotEmpty)
                          TextButton(
                            onPressed: widget.onOpenDownloads,
                            child: const Text('Lihat semua'),
                          ),
                      ],
                    ),
                  ),
                ),
                if (recent.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _buildEmptyState(),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: recent.length,
                      itemBuilder: (context, index) {
                        final item = recent[index];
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
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.paddingOf(context).bottom + 20),
                    child: Row(
                      children: [
                        Icon(Icons.shield_outlined, size: 13, color: c.faint),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                                                         'Gunakan hanya untuk konten yang Anda miliki haknya. YtubeDownloader tidak berafiliasi dengan YouTube.',
                            style: TextStyle(fontSize: 10.5, height: 1.4, color: c.faint),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final themeMode = AppSettings.instance.themeMode;
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c.accent, c.accentWarm],
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: c.accent.withValues(alpha: 0.28),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 27),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
                         Text('YtubeDownloader', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 2),
            Text(
              'YOUTUBE DOWNLOADER',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.8,
                color: c.faint,
              ),
            ),
          ],
        ),
        const Spacer(),
        IconButton(
          onPressed: () {
            final dark = Theme.of(context).brightness == Brightness.dark;
            AppSettings.instance.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark);
          },
          icon: Icon(
            themeMode == ThemeMode.system
                ? Icons.brightness_auto_rounded
                : themeMode == ThemeMode.light
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
            size: 19,
          ),
          color: c.muted,
          style: IconButton.styleFrom(
            backgroundColor: c.surface,
            side: BorderSide(color: c.stroke),
          ),
          tooltip: 'Ganti tema',
        ),
      ],
    );
  }

  Widget _buildSearchCard() {
    final hasText = _controller.text.trim().isNotEmpty;
    final isLink = _normalizeLink(_controller.text) != null;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.surface, c.surfaceAlt.withValues(alpha: c.isDark ? 0.6 : 0.9)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.stroke),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(isLink ? Icons.link_rounded : Icons.search_rounded, size: 19, color: c.faint),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _controller,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _submit(),
                  style: TextStyle(fontSize: 13.5, color: c.text),
                  cursorColor: c.accent,
                  decoration: const InputDecoration(
                    hintText: 'Cari judul video atau tempel tautan',
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              if (hasText)
                IconButton(
                  onPressed: _controller.clear,
                  icon: Icon(Icons.close_rounded, size: 16, color: c.faint),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Bersihkan',
                )
              else
                TextButton.icon(
                  onPressed: _paste,
                  icon: const Icon(Icons.content_paste_rounded, size: 14),
                  label: const Text('Tempel'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _analyzing ? null : _submit,
              style: FilledButton.styleFrom(
                disabledBackgroundColor: c.accent.withValues(alpha: 0.55),
                disabledForegroundColor: Colors.white,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_analyzing)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  else
                    Icon(isLink ? Icons.travel_explore_rounded : Icons.search_rounded, size: 19),
                  const SizedBox(width: 9),
                  Text(_submitLabel),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(isLink ? Icons.check_circle_outline_rounded : Icons.lightbulb_outline_rounded, size: 12, color: c.faint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isLink
                      ? 'Tautan dikenali. Tekan tombol untuk memilih kualitas HD, video saja, atau audio saja.'
                      : 'Tulis judul untuk mencari, atau tempel tautan YouTube untuk langsung memilih kualitas.',
                  style: TextStyle(fontSize: 10.5, height: 1.4, color: c.faint),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 22),
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.stroke),
      ),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: c.surfaceAlt,
              shape: BoxShape.circle,
              border: Border.all(color: c.stroke),
            ),
            child: Icon(Icons.download_done_rounded, size: 20, color: c.faint),
          ),
          const SizedBox(height: 12),
          Text(
            'Belum ada unduhan',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
          ),
          const SizedBox(height: 5),
          Text(
            'Cari judul atau tempel tautan di atas, lalu pilih kualitas HD, video tanpa suara, atau audio saja.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, height: 1.45, color: c.faint),
          ),
        ],
      ),
    );
  }
}
