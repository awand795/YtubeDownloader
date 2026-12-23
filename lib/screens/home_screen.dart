import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_settings.dart';
import '../core/formatters.dart';
import '../core/history_actions.dart';
import '../core/link_parser.dart';
import '../core/theme.dart';
import '../models/post_media.dart';
import '../models/video_info.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import '../services/tiktok_resolver.dart';
import '../widgets/active_download_panel.dart';
import '../widgets/engine_badge.dart';
import '../widgets/history_tile.dart';
import '../widgets/queue_panel.dart';
import 'playlist_screen.dart';
import 'post_screen.dart';
import 'result_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'terabox_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onOpenDownloads, this.onOpenHome});

  final VoidCallback onOpenDownloads;

  /// Brings the Beranda tab to front when a link is shared into the app.
  final VoidCallback? onOpenHome;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _manager = DownloadManager.instance;

  StreamSubscription<String>? _linkSubscription;
  String? _lastClipboardLink;
  String? _lastSharedUrl;
  DateTime? _lastSharedAt;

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

  /// Links shared from any app land in the field automatically when the
  /// service is supported.
  void _listenForSharedLinks() {
    try {
      _linkSubscription = YtEngine.instance.sharedLinks.listen(
        (link) => _applyLink(link),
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
      _applyLink(link);
    } catch (_) {}
  }

  /// A link shared from another app (or opened with this app) lands in the
  /// field and starts right away, so sharing is enough to download.
  void _applyLink(String payload) {
    if (!mounted) return;
    final target = findLink(payload);
    if (target == null) {
      _toast('Tautan ini belum didukung.');
      return;
    }
    // The channel may deliver the same share twice (initial intent + stream).
    final now = DateTime.now();
    final last = _lastSharedAt;
    if (_lastSharedUrl == target.url && last != null && now.difference(last).inSeconds < 4) {
      return;
    }
    _lastSharedUrl = target.url;
    _lastSharedAt = now;
    _controller
      ..text = target.url
      ..selection = TextSelection.collapsed(offset: target.url.length);
    widget.onOpenHome?.call();
    _toast('Tautan ${target.platform.label} diterima');
    if (_analyzing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _analyzing) return;
      _submit();
    });
  }

  /// Offers the link sitting in the clipboard when the field is still empty.
  Future<void> _maybeFillFromClipboard() async {
    if (!mounted || _controller.text.trim().isNotEmpty) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      final target = findLink(text);
      if (target == null || target.url == _lastClipboardLink) return;
      _lastClipboardLink = target.url;
      if (!mounted || _controller.text.trim().isNotEmpty) return;
      _controller
        ..text = target.url
        ..selection = TextSelection.collapsed(offset: target.url.length);
      _toast('Tautan ${target.platform.label} terdeteksi di clipboard');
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

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _toast('Clipboard kosong');
      return;
    }
    final target = findLink(text);
    final value = target?.url ?? text;
    _controller
      ..text = value
      ..selection = TextSelection.collapsed(offset: value.length);
  }

  /// One field, two jobs: a supported link opens the right tool (quality
  /// picker, playlist or TeraBox file list); anything else searches YouTube.
  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      _toast('Tulis judul video atau tempel tautan.');
      return;
    }
    FocusScope.of(context).unfocus();
    final target = findLink(text);
    if (target == null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SearchScreen(query: text)),
      );
      return;
    }
    if (target.isTerabox) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => TeraboxScreen(url: target.url)),
      );
      return;
    }
    if (target.isPlaylist) {
      _askPlaylist(target);
      return;
    }
    _analyze(target.url, target.platform);
  }

  Future<void> _askPlaylist(LinkTarget target) async {
    final playlist = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tautan playlist'),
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
        MaterialPageRoute<void>(builder: (_) => PlaylistScreen(url: target.url)),
      );
    } else {
      await _analyze(target.url, target.platform);
    }
  }

  Future<void> _analyze(String link, LinkPlatform platform) async {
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
    // YouTube stays single-item (playlists have their own picker). Other
    // services may return a carousel/story/set playlist, so keep playlist
    // mode on for them.
    final wantPlaylist = platform != LinkPlatform.youtube;
    Future<Map<String, dynamic>> readLink() {
      if (platform == LinkPlatform.tiktok) {
        // The bundled yt-dlp lacks curl_cffi, so its TikTok extractor fails
        // with "Unexpected response from webpage request". Resolve through
        // tikwm instead, which returns the no-watermark MP4 directly.
        return TikTokResolver.resolve(link);
      }
      return YtEngine.instance.analyze(link, playlist: wantPlaylist);
    }
    try {
      Map<String, dynamic> json;
      try {
        json = await readLink();
      } on EngineException catch (error) {
        // The bundled yt-dlp is often too old; a stale engine commonly fails
        // with "The page needs to be reloaded" or 403. Try one automatic
        // update + retry before surfacing the error.
        final lower = error.message.toLowerCase();
        final retriable = lower.contains('page needs to be reloaded') ||
            lower.contains('unable to extract') ||
            lower.contains('unable to download webpage') ||
            lower.contains('403') ||
            lower.contains('forbidden');
        if (platform == LinkPlatform.tiktok || !retriable || error.code == 'TIMEOUT') rethrow;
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
        json = await readLink();
      }
      final rawEntries = json['entries'];
      if (rawEntries is List) {
        final collection = PostCollection.fromJson(link, json);
        if (collection.entries.isEmpty) {
          throw EngineException(_noMediaMessage(platform));
        }
        _analyzeTicker?.cancel();
        if (!mounted) return;
        setState(() => _analyzing = false);
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => PostScreen(collection: collection)),
        );
        return;
      }
      final info = VideoInfo.fromJson(json);
      if (info.formats.isEmpty) {
        throw EngineException(_noMediaMessage(platform));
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
      _showAnalyzeError(error.message, platform);
    } catch (error) {
      _analyzeTicker?.cancel();
      if (!mounted) return;
      setState(() => _analyzing = false);
      _showAnalyzeError('Gagal membaca video: ${error.toString()}', platform);
    }
  }

  /// Shows the friendly message and, when the service is asking for a login,
  /// offers a shortcut straight to the cookie settings.
  void _showAnalyzeError(String raw, LinkPlatform platform) {
    final message = _friendlyAnalyzeError(raw, platform);
    if (!_needsCookiesGuidance(raw)) {
      _toast(message);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 9),
          action: SnackBarAction(
            label: 'Pengaturan',
            onPressed: () {
              if (!mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              );
            },
          ),
        ),
      );
  }

  bool _needsCookiesGuidance(String raw) {
    final lower = raw.toLowerCase();
    return lower.contains("isn't available to everyone") ||
        lower.contains('certain audiences') ||
        lower.contains('restricted video') ||
        lower.contains('rate-limit') ||
        lower.contains('rate limit') ||
        lower.contains('empty media response') ||
        lower.contains('login required') ||
        lower.contains('sign in') ||
        lower.contains('not a bot') ||
        lower.contains('cookies') ||
        lower.contains('private');
  }

  String _noMediaMessage(LinkPlatform platform) {
    switch (platform) {
      case LinkPlatform.instagram:
        return 'Postingan ini tidak punya video yang bisa diunduh. '
            'Mesin yt-dlp belum mendukung unduhan foto Instagram; '
            'carousel yang berisi video tetap bisa dipilih.';
      case LinkPlatform.pinterest:
        return 'Pin Pinterest ini tidak berisi video. '
            'Mesin yt-dlp saat ini hanya bisa mengunduh video Pinterest, bukan gambar.';
      case LinkPlatform.tiktok:
        return 'Postingan TikTok ini tidak punya video atau audio yang bisa diunduh. '
            'Slideshow foto TikTok belum didukung.';
      default:
        return 'Tautan ini tidak punya video atau audio yang bisa diunduh.';
    }
  }

  String _friendlyAnalyzeError(String raw, LinkPlatform platform) {
    final lower = raw.toLowerCase();
    final service = platform == LinkPlatform.youtube ? 'YouTube' : platform.label;
    if (lower.contains('no video formats') ||
        lower.contains('no video in this post') ||
        lower.contains('no formats') ||
        lower.contains('tidak punya video')) {
      return _noMediaMessage(platform);
    }
    if (lower.contains("isn't available to everyone") ||
        lower.contains('certain audiences') ||
        lower.contains('restricted video')) {
      final audienceService =
          platform == LinkPlatform.instagram ? 'Instagram' : service;
      return 'Konten $audienceService ini dibatasi audiensnya (misalnya batas usia '
          'atau hanya untuk pengikut). Impor cookies akun yang memang bisa melihatnya di '
          'Pengaturan → Cookies layanan, lalu coba lagi.';
    }
    if (platform == LinkPlatform.instagram &&
        (lower.contains('rate-limit') ||
            lower.contains('rate limit') ||
            lower.contains('empty media response') ||
            lower.contains('login required'))) {
      return 'Instagram membatasi akses tanpa login untuk tautan ini. Impor cookies '
          'Instagram di Pengaturan → Cookies layanan, lalu coba lagi. Sebaiknya pakai '
          'akun cadangan karena cookies dipakai untuk mengunduh.';
    }
    if (lower.contains('impersonat')) {
      return 'Mesin yt-dlp belum mendukung sidik jari browser untuk $service. '
          'Coba perbarui mesin di Pengaturan atau gunakan jaringan lain.';
    }
    if (lower.contains('sign in to confirm') || lower.contains('not a bot')) {
      return '$service meminta verifikasi. Impor cookies di menu Pengaturan, atau ganti jaringan.';
    }
    if (lower.contains('login') ||
        lower.contains('cookies') ||
        lower.contains('private') ||
        lower.contains('rate-limit') ||
        lower.contains('rate limit')) {
      return '$service meminta login atau konten ini privat. '
          'Gunakan tautan publik; untuk konten privat impor cookies $service di Pengaturan.';
    }
    if (lower.contains('page needs to be reloaded')) {
      return 'Mesin yt-dlp perlu diperbarui. Buka Pengaturan → Perbarui mesin sekarang.';
    }
    if (lower.contains('unsupported url')) {
      return 'Tautan $service ini tidak didukung. Salin ulang tautan dari tombol Bagikan di aplikasi $service.';
    }
    if (lower.contains('timed out') || lower.contains('tepat waktu')) {
      return 'Koneksi ke $service terlalu lama. Periksa internet lalu coba lagi.';
    }
    if (lower.contains('403') || lower.contains('forbidden')) {
      return '$service menolak akses (403). Coba perbarui mesin di menu Pengaturan.';
    }
    return raw;
  }

  String get _submitLabel {
    if (findLink(_controller.text) != null) {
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
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: _buildHeader(),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: _buildSearchCard(),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: _buildServicesStrip(),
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
                    padding: const EdgeInsets.fromLTRB(20, 24, 8, 10),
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
                          )
                        else
                          const SizedBox(height: 40),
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
                          padding: const EdgeInsets.only(bottom: 8),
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
                const SliverToBoxAdapter(child: SizedBox(height: 20)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.paddingOf(context).bottom + 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(Icons.shield_outlined, size: 13, color: c.faint),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Gunakan hanya untuk konten yang Anda miliki haknya. '
                            'YtubeDownloader tidak berafiliasi dengan layanan mana pun.',
                            style: TextStyle(fontSize: 10.5, height: 1.45, color: c.faint),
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
          width: 38,
          height: 38,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: c.stroke),
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(
            'assets/YtubeDownloader-512.png',
            width: 28,
            height: 28,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'YtubeDownloader',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 19),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 1),
              Text(
                'Unduh dari banyak layanan',
                style: TextStyle(fontSize: 11.5, color: c.muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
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
            fixedSize: const Size(38, 38),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          ),
          tooltip: 'Ganti tema',
        ),
      ],
    );
  }

  Widget _buildSearchCard() {
    final hasText = _controller.text.trim().isNotEmpty;
    final target = findLink(_controller.text);
    final isLink = target != null;

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.stroke),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: c.surfaceLowest,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: isLink ? c.accent.withValues(alpha: 0.55) : c.stroke,
              ),
            ),
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                Icon(
                  isLink
                      ? target.platform.icon
                      : Icons.search_rounded,
                  size: 18,
                  color: isLink ? c.accent : c.faint,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _submit(),
                    style: TextStyle(fontSize: 13.5, color: c.text),
                    cursorColor: c.accent,
                    decoration: const InputDecoration(
                      hintText: 'Tempel tautan atau tulis judul',
                      contentPadding: EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
                if (hasText)
                  IconButton(
                    onPressed: _controller.clear,
                    icon: Icon(Icons.close_rounded, size: 17, color: c.muted),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    tooltip: 'Bersihkan',
                  )
                else
                  TextButton(
                    onPressed: _paste,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Tempel'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _analyzing ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                disabledBackgroundColor: c.accent.withValues(alpha: 0.45),
                disabledForegroundColor: c.onAccent.withValues(alpha: 0.75),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_analyzing)
                    SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2, color: c.onAccent),
                    )
                  else
                    Icon(
                      isLink
                          ? (target.isTerabox
                              ? Icons.cloud_download_outlined
                              : Icons.link_rounded)
                          : Icons.search_rounded,
                      size: 18,
                    ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _submitLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            isLink
                ? 'Tautan ${target.platform.label} dikenali. Tekan tombol untuk melanjutkan.'
                : 'Tempel tautan dari layanan yang didukung, atau tulis judul untuk '
                    'mencari video di YouTube.',
            style: TextStyle(fontSize: 11, height: 1.4, color: c.faint),
          ),
        ],
      ),
    );
  }

  Widget _buildServicesStrip() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          for (final platform in LinkPlatform.values) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: c.stroke),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(platform.icon, size: 14, color: c.muted),
                  const SizedBox(width: 6),
                  Text(
                    platform.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: c.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.stroke),
      ),
      child: Column(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: c.surfaceAlt,
              shape: BoxShape.circle,
              border: Border.all(color: c.stroke),
            ),
            child: Icon(Icons.download_done_rounded, size: 19, color: c.faint),
          ),
          const SizedBox(height: 12),
          Text(
            'Belum ada unduhan',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
          ),
          const SizedBox(height: 5),
          Text(
            'Tempel tautan atau cari judul di atas, lalu pilih kualitas dan mulai unduh.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, height: 1.5, color: c.faint),
          ),
        ],
      ),
    );
  }
}
