import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/crash_log.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';

/// Settings tab: appearance, yt-dlp engine and service cookies.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  EngineStatus? _status;
  bool _preparing = true;
  String? _engineError;
  bool _updating = false;

  bool _cookiesExists = false;
  int _cookiesSize = 0;
  bool _cookiesBusy = false;
  bool _cookiesTesting = false;
  bool _teraboxCookie = false;
  bool _teraboxBusy = false;
  bool _destinationCustom = false;
  String _destinationLabel = 'Download / YtubeDownloader';
  bool _folderBusy = false;

  AppPalette get c => AppPalette.of(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await YtEngine.instance.init();
      if (mounted) {
        setState(() {
          _status = status;
          _preparing = false;
          _engineError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _engineError = error.toString();
          _preparing = false;
        });
      }
    }
    await _reloadCookies();
    await _reloadDestination();
  }

  Future<void> _reloadDestination() async {
    try {
      final info = await YtEngine.instance.destinationFolder();
      if (!mounted) return;
      setState(() {
        _destinationCustom = info['custom'] == true;
        _destinationLabel =
            (info['label'] as String?)?.trim().isNotEmpty == true
                ? info['label'] as String
                : 'Download / YtubeDownloader';
      });
    } catch (_) {
      // Keep the default label when the backend is not ready yet.
    }
  }

  Future<void> _pickDestinationFolder() async {
    setState(() => _folderBusy = true);
    try {
      final info = await YtEngine.instance.pickDownloadFolder();
      if (info != null) {
        await _reloadDestination();
        _toast('Folder tujuan disimpan');
      }
    } catch (error) {
      _toast('Gagal memilih folder: $error');
    } finally {
      if (mounted) setState(() => _folderBusy = false);
    }
  }

  Future<void> _resetDestinationFolder() async {
    setState(() => _folderBusy = true);
    try {
      await YtEngine.instance.resetDownloadFolder();
      await _reloadDestination();
      _toast('Folder tujuan kembali ke bawaan');
    } catch (error) {
      _toast('Gagal mengatur ulang: $error');
    } finally {
      if (mounted) setState(() => _folderBusy = false);
    }
  }

  Future<void> _testCookies() async {
    setState(() => _cookiesTesting = true);
    try {
      final result = await YtEngine.instance.testCookies();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Hasil uji cookies'),
          content: SingleChildScrollView(
            child: SelectableText(
              (result['message'] as String?)?.trim().isNotEmpty == true
                  ? result['message'] as String
                  : (result['valid'] == true ? 'Cookies valid.' : 'Cookies tidak valid.'),
              style: TextStyle(fontSize: 12.5, height: 1.5, color: c.text),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (error) {
      _toast('Gagal menguji cookies: $error');
    } finally {
      if (mounted) setState(() => _cookiesTesting = false);
    }
  }

  Future<void> _reloadCookies() async {
    try {
      final status = await YtEngine.instance.cookiesStatus();
      if (!mounted) return;
      setState(() {
        _cookiesExists = status['exists'] == true;
        _cookiesSize = (status['size'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      // Cookie status is cosmetic; ignore a backend that is not ready yet.
    }
    try {
      final hasTerabox = await YtEngine.instance.teraboxHasCookie();
      if (!mounted) return;
      setState(() => _teraboxCookie = hasTerabox);
    } catch (_) {
      // Same here: the section simply stays at its last known state.
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _updateEngine() async {
    setState(() => _updating = true);
    try {
      final status = await YtEngine.instance.update();
      if (mounted) {
        setState(() {
          _status = status;
          _engineError = null;
        });
      }
      _toast('Mesin yt-dlp diperbarui');
    } catch (error) {
      _toast('Gagal memperbarui: $error');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Pengaturan',
          style: TextStyle(
            fontFamily: AppFonts.display,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: c.text,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        physics: const BouncingScrollPhysics(),
        children: [
          _buildThemeSection(),
          const SizedBox(height: 14),
          _buildDownloadSection(),
          const SizedBox(height: 14),
          _buildEngineSection(),
          const SizedBox(height: 14),
          _buildCookiesSection(),
          const SizedBox(height: 14),
          _buildTeraboxSection(),
          const SizedBox(height: 14),
          _buildCrashSection(),
          const SizedBox(height: 14),
          _buildAboutSection(),
        ],
      ),
    );
  }

  Widget _buildDownloadSection() {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) {
        final settings = AppSettings.instance;
        return _section(
          icon: Icons.download_for_offline_outlined,
          title: 'Unduhan',
          children: [
            Text(
              'Unduhan bersamaan',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
            ),
            const SizedBox(height: 2),
            Text(
              'Berapa berkas yang boleh diunduh pada waktu yang sama (1–3).',
              style: TextStyle(fontSize: 10.5, height: 1.4, color: c.faint),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final count in const [1, 2, 3]) ...[
                  if (count > 1) const SizedBox(width: 8),
                  Expanded(
                    child: _ParallelChoice(
                      label: count == 1 ? '1 berkas' : '$count berkas',
                      selected: settings.parallelDownloads == count,
                      onTap: () async {
                        await settings.setParallelDownloads(count);
                        await DownloadManager.instance.pumpQueue();
                      },
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Folder tujuan',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _destinationCustom
                            ? _destinationLabel
                            : 'Bawaan: $_destinationLabel',
                        style: TextStyle(fontSize: 10.5, height: 1.4, color: c.faint),
                      ),
                    ],
                  ),
                ),
                if (_destinationCustom)
                  IconButton(
                    onPressed: _folderBusy ? null : _resetDestinationFolder,
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    color: c.muted,
                    tooltip: 'Kembali ke folder bawaan',
                  ),
                const SizedBox(width: 4),
                OutlinedButton.icon(
                  onPressed: _folderBusy ? null : _pickDestinationFolder,
                  icon: _folderBusy
                      ? SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                        )
                      : const Icon(Icons.folder_open_rounded, size: 16),
                  label: const Text('Pilih'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _toggleRow(
              label: 'Hanya lewat Wi-Fi',
              description: 'Antrean otomatis berhenti di data seluler dan lanjut saat Wi-Fi tersambung.',
              value: settings.wifiOnly,
              onChanged: (value) async {
                await settings.setWifiOnly(value);
                // Turning the limit off should release a queue that is waiting.
                if (!value) await DownloadManager.instance.retryWaiting();
              },
            ),
            const SizedBox(height: 10),
            _toggleRow(
              label: 'Unduh subtitle & thumbnail',
              description: 'Menyertakan .srt (Indonesia/Inggris) dan gambar sampul bersama video.',
              value: settings.saveSubtitles,
              onChanged: settings.setSaveSubtitles,
            ),
          ],
        );
      },
    );
  }

  Widget _toggleRow({
    required String label,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: TextStyle(fontSize: 10.5, height: 1.4, color: c.faint),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: c.accent,
        ),
      ],
    );
  }

  Widget _section({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: c.accent),
              const SizedBox(width: 9),
              Text(
                title,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _buildThemeSection() {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) {
        final mode = AppSettings.instance.themeMode;
        return _section(
          icon: Icons.palette_outlined,
          title: 'Tampilan',
          children: [
            Row(
              children: [
                _ThemeChoice(
                  label: 'Gelap',
                  icon: Icons.dark_mode_rounded,
                  selected: mode == ThemeMode.dark,
                  onTap: () => AppSettings.instance.setThemeMode(ThemeMode.dark),
                ),
                const SizedBox(width: 8),
                _ThemeChoice(
                  label: 'Terang',
                  icon: Icons.light_mode_rounded,
                  selected: mode == ThemeMode.light,
                  onTap: () => AppSettings.instance.setThemeMode(ThemeMode.light),
                ),
                const SizedBox(width: 8),
                _ThemeChoice(
                  label: 'Sistem',
                  icon: Icons.brightness_auto_rounded,
                  selected: mode == ThemeMode.system,
                  onTap: () => AppSettings.instance.setThemeMode(ThemeMode.system),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Pilihan tema disimpan dan dipakai lagi saat aplikasi dibuka.',
              style: TextStyle(fontSize: 10.5, height: 1.4, color: c.faint),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEngineSection() {
    final ready = _status?.ready ?? false;
    return _section(
      icon: Icons.memory_rounded,
      title: 'Mesin unduhan',
      children: [
        Text(
                     'YtubeDownloader menjalankan yt-dlp langsung di perangkat Anda, tanpa server perantara. '
          'Mesin diperbarui otomatis agar tetap kompatibel dengan perubahan YouTube.',
          style: TextStyle(fontSize: 11.5, height: 1.5, color: c.muted),
        ),
        const SizedBox(height: 14),
        _infoRow('Versi yt-dlp', _status?.version ?? '—'),
        const SizedBox(height: 8),
        _infoRow('Pembaruan terakhir', _status?.update ?? '—'),
        if (_engineError != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.danger.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _engineError!,
              style: TextStyle(fontSize: 11, height: 1.4, color: c.danger),
            ),
          ),
        ],
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _updating ? null : _updateEngine,
            icon: _updating
                ? SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c.onAccent),
                  )
                : const Icon(Icons.system_update_alt_rounded, size: 18),
            label: Text(_updating ? 'Memperbarui…' : 'Perbarui mesin sekarang'),
          ),
        ),
        if (_preparing) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(strokeWidth: 1.6, color: c.amber),
              ),
              const SizedBox(width: 8),
              Text('Menyiapkan mesin…', style: TextStyle(fontSize: 10.5, color: c.amber)),
            ],
          ),
        ] else if (!ready) ...[
          const SizedBox(height: 8),
          Text(
            'Mesin belum siap. Unduhan butuh koneksi internet saat pertama kali dipasang.',
            style: TextStyle(fontSize: 10.5, height: 1.4, color: c.danger),
          ),
        ],
      ],
    );
  }

  Widget _buildCookiesSection() {
    return _section(
      icon: Icons.cookie_outlined,
      title: 'Cookies layanan (opsional)',
      children: [
        Row(
          children: [
            Text(
              'Status',
              style: TextStyle(fontSize: 11.5, color: c.faint),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _cookiesExists ? c.mint.withValues(alpha: 0.12) : c.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _cookiesExists ? c.mint.withValues(alpha: 0.4) : c.stroke,
                ),
              ),
              child: Text(
                _cookiesExists ? 'Aktif · ${formatBytes(_cookiesSize)}' : 'Belum diatur',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: _cookiesExists ? c.mint : c.faint,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Dipakai untuk YouTube (verifikasi "bukan bot"), Instagram (Reels yang dibatasi '
          'audiens/umur, Story, Highlight, postingan privat), Facebook (video privat/umur terbatas), '
          'TikTok, dan Reddit. Impor berkas cookies.txt (format Netscape) dari browser Anda; '
          'satu berkas bisa berisi cookies beberapa layanan sekaligus.\n'
          'Cookies disimpan terenkripsi di perangkat (kunci dari Android Keystore).',
          style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _cookiesBusy
                    ? null
                    : () async {
                        setState(() => _cookiesBusy = true);
                        try {
                          final path = await YtEngine.instance.pickCookiesFile();
                          if (path != null) {
                            await _reloadCookies();
                            _toast('Cookies diimpor');
                          }
                        } catch (error) {
                          _toast('Gagal mengimpor: $error');
                        } finally {
                          if (mounted) setState(() => _cookiesBusy = false);
                        }
                      },
                icon: _cookiesBusy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.file_open_rounded, size: 16),
                label: const Text('Impor file'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _cookiesBusy ? null : _pasteCookies,
                icon: const Icon(Icons.content_paste_rounded, size: 16),
                label: const Text('Tempel'),
              ),
            ),
            if (_cookiesExists) ...[
              const SizedBox(width: 4),
              IconButton(
                onPressed: _cookiesBusy ? null : _clearCookies,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                color: c.danger,
                tooltip: 'Hapus cookies',
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _cookiesTesting ? null : _testCookies,
            icon: _cookiesTesting
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                  )
                : const Icon(Icons.fact_check_outlined, size: 16),
            label: Text(_cookiesTesting ? 'Menguji…' : 'Uji cookies'),
          ),
        ),
      ],
    );
  }

  Widget _buildTeraboxSection() {
    return _section(
      icon: Icons.cloud_outlined,
      title: 'Cookies TeraBox (opsional)',
      children: [
        Row(
          children: [
            Text('Status', style: TextStyle(fontSize: 11.5, color: c.faint)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _teraboxCookie ? c.mint.withValues(alpha: 0.12) : c.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _teraboxCookie ? c.mint.withValues(alpha: 0.4) : c.stroke,
                ),
              ),
              child: Text(
                _teraboxCookie ? 'Aktif · unduh file asli' : 'Belum diatur',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: _teraboxCookie ? c.mint : c.faint,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'TeraBox hanya memberi tautan unduh file asli ke akun gratis.\n'
          '1. Masuk ke terabox.com di browser (boleh mode desktop).\n'
          '2. Buka cookie situs untuk terabox.com, salin nilai cookie "ndus".\n'
          '3. Tempel di sini. Tanpa cookies, video hanya bisa dipratinjau 30 detik.',
          style: TextStyle(fontSize: 11.5, height: 1.5, color: c.muted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _teraboxBusy ? null : _pasteTeraboxCookie,
                icon: _teraboxBusy
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                      )
                    : const Icon(Icons.content_paste_rounded, size: 16),
                label: const Text('Tempel cookies TeraBox'),
              ),
            ),
            if (_teraboxCookie) ...[
              const SizedBox(width: 4),
              IconButton(
                onPressed: _teraboxBusy ? null : _clearTeraboxCookie,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                color: c.danger,
                tooltip: 'Hapus cookies TeraBox',
              ),
            ],
          ],
        ),
      ],
    );
  }

  Future<void> _pasteTeraboxCookie() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tempel cookies TeraBox'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Salin nilai cookie "ndus" dari terabox.com. Boleh berupa nilai saja atau "ndus=...".',
              style: TextStyle(fontSize: 11.5, height: 1.45, color: c.muted),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              maxLines: 4,
              style: TextStyle(fontSize: 12, color: c.text),
              decoration: InputDecoration(
                hintText: 'ndus=…',
                filled: true,
                fillColor: c.surfaceLowest,
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: c.stroke),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: c.stroke),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: c.accent),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Batal', style: TextStyle(color: c.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final value = controller.text.trim();
    if (value.isEmpty) {
      _toast('Cookie TeraBox masih kosong');
      return;
    }
    setState(() => _teraboxBusy = true);
    try {
      final saved = await YtEngine.instance.saveTeraboxCookie(value);
      if (mounted) setState(() => _teraboxCookie = saved);
      _toast(saved ? 'Cookies TeraBox disimpan' : 'Cookie tidak dikenali');
    } catch (error) {
      _toast('Gagal menyimpan: $error');
    } finally {
      if (mounted) setState(() => _teraboxBusy = false);
    }
  }

  Future<void> _clearTeraboxCookie() async {
    setState(() => _teraboxBusy = true);
    try {
      await YtEngine.instance.clearTeraboxCookie();
      if (mounted) setState(() => _teraboxCookie = false);
      _toast('Cookies TeraBox dihapus');
    } catch (error) {
      _toast('Gagal menghapus: $error');
    } finally {
      if (mounted) setState(() => _teraboxBusy = false);
    }
  }

  Future<void> _pasteCookies() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Tempel cookies',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
        ),
        content: TextField(
          controller: controller,
          maxLines: 8,
          style: TextStyle(fontSize: 11.5, color: c.text),
          decoration: const InputDecoration(
            hintText: 'Tempel isi cookies.txt (format Netscape)…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Batal', style: TextStyle(color: c.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _cookiesBusy = true);
    try {
      await YtEngine.instance.saveCookies(controller.text);
      await _reloadCookies();
      _toast('Cookies disimpan');
    } catch (error) {
      _toast('Gagal menyimpan: $error');
    } finally {
      if (mounted) setState(() => _cookiesBusy = false);
    }
  }

  Future<void> _clearCookies() async {
    setState(() => _cookiesBusy = true);
    try {
      await YtEngine.instance.clearCookies();
      await _reloadCookies();
      _toast('Cookies dihapus');
    } catch (error) {
      _toast('Gagal menghapus: $error');
    } finally {
      if (mounted) setState(() => _cookiesBusy = false);
    }
  }

  Widget _buildCrashSection() {
    return _section(
      icon: Icons.bug_report_outlined,
      title: 'Laporan crash',
      children: [
        Text(
          'Kalau aplikasi menutup sendiri, detail error terakhir disimpan di perangkat. '
          'Kirimkan berkasnya lewat tombol di bawah agar bisa diperbaiki.',
          style: TextStyle(fontSize: 11.5, height: 1.5, color: c.muted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _shareCrashLog,
                icon: const Icon(Icons.ios_share_rounded, size: 16),
                label: const Text('Bagikan log'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  await CrashLog.clear();
                  _toast('Log crash dibersihkan');
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('Bersihkan'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _shareCrashLog() async {
    try {
      final file = await CrashLog.file();
      final size = await CrashLog.size();
      if (file == null || size == 0) {
        _toast('Belum ada log crash');
        return;
      }
      await YtEngine.instance.share(file.path, 'text/plain');
    } catch (error) {
      _toast('Gagal membagikan log: $error');
    }
  }

  Widget _buildAboutSection() {
    return _section(
      icon: Icons.info_outline_rounded,
      title: 'Tentang',
      children: [
                 _infoRow('Aplikasi', 'YtubeDownloader 1.0.0'),
        const SizedBox(height: 8),
        _infoRow('Mesin', 'yt-dlp ${_status?.version ?? '—'} · FFmpeg'),
        const SizedBox(height: 10),
        Text(
                     'Gunakan hanya untuk konten yang Anda miliki haknya. YtubeDownloader tidak berafiliasi dengan YouTube.',
          style: TextStyle(fontSize: 10.5, height: 1.4, color: c.faint),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(label, style: TextStyle(fontSize: 11.5, color: c.faint)),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.text),
          ),
        ),
      ],
    );
  }
}

class _ParallelChoice extends StatelessWidget {
  const _ParallelChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: 0.16) : c.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? c.accent : c.stroke),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? c.text : c.muted,
          ),
        ),
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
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
    return Expanded(
      child: Material(
        color: selected ? c.accent.withValues(alpha: 0.12) : c.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? c.accent.withValues(alpha: 0.6) : c.stroke),
            ),
            child: Column(
              children: [
                Icon(icon, size: 18, color: selected ? c.accent : c.muted),
                const SizedBox(height: 6),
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
      ),
    );
  }
}
