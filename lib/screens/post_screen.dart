import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/download_item.dart';
import '../models/download_options.dart';
import '../models/photo_media.dart';
import '../models/post_media.dart';
import '../models/video_info.dart';
import '../services/download_manager.dart';
import '../widgets/caption_card.dart';
import '../widgets/remote_thumb.dart';

enum _PostMode { video, audio }

/// Multi-item posts: Instagram carousel/story highlights, SoundCloud sets and
/// any other link that yt-dlp returns as a playlist.
class PostScreen extends StatefulWidget {
  const PostScreen({super.key, required this.collection});

  final PostCollection collection;

  @override
  State<PostScreen> createState() => _PostScreenState();
}

class _PostScreenState extends State<PostScreen> {
  late final Set<int> _selected;
  late final Set<int> _selectedPhotos;
  _PostMode _mode = _PostMode.video;
  bool _queued = false;

  AppPalette get c => AppPalette.of(context);

  @override
  void initState() {
    super.initState();
    _selected = widget.collection.entries.map((entry) => entry.index).toSet();
    _selectedPhotos = widget.collection.photos.map((photo) => photo.index).toSet();
  }

  @override
  Widget build(BuildContext context) {
    final collection = widget.collection;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Pilih item',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text),
        ),
      ),
      bottomNavigationBar: collection.entries.isEmpty && collection.photos.isEmpty
          ? null
          : _buildBottomBar(),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          physics: const BouncingScrollPhysics(),
          children: [
            _buildHeader(),
            if (collection.skipped > 0) ...[
              const SizedBox(height: 10),
              _buildSkippedNote(),
            ],
            const SizedBox(height: 12),
            CaptionCard(title: collection.title, description: collection.description),
            const SizedBox(height: 14),
            for (final entry in collection.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildEntryTile(entry),
              ),
            for (final photo in collection.photos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildPhotoTile(photo),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final collection = widget.collection;
    final count = collection.entries.length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.stroke),
      ),
      child: Row(
        children: [
          RemoteThumb(url: collection.thumbnail, width: 78, height: 78, radius: 12),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  collection.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  collection.uploader,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: c.muted),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                  ),
                  child:                 Text(
                  '${count + collection.photos.length} item',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: c.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSkippedNote() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.stroke),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 14, color: c.faint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${widget.collection.skipped} slide dilewati karena media tidak tersedia untuk diunduh.',
              style: TextStyle(fontSize: 11, height: 1.4, color: c.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntryTile(PostEntry entry) {
    final checked = _selected.contains(entry.index);
    final info = entry.info;
    final label = _entryLabel(info);
    final title = widget.collection.entries.length > 1
        ? '${widget.collection.title} · ${entry.index}'
        : info.title;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          if (checked) {
            _selected.remove(entry.index);
          } else {
            _selected.add(entry.index);
          }
        }),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: checked ? c.accent.withValues(alpha: 0.5) : c.stroke,
            ),
          ),
          child: Row(
            children: [
              Stack(
                children: [
                  RemoteThumb(url: info.thumbnail, width: 78, height: 64, radius: 9),
                  Positioned(
                    left: 4,
                    bottom: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '${entry.index}',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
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
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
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
    );
  }

  Widget _buildPhotoTile(PhotoSlide photo) {
    final checked = _selectedPhotos.contains(photo.index);
    final meta = <String>[
      'Foto ${photo.ext.toUpperCase()}',
      if ((photo.width ?? 0) > 0 && (photo.height ?? 0) > 0)
        '${photo.width}×${photo.height}',
    ];
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          if (checked) {
            _selectedPhotos.remove(photo.index);
          } else {
            _selectedPhotos.add(photo.index);
          }
        }),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: checked ? c.accent.withValues(alpha: 0.5) : c.stroke,
            ),
          ),
          child: Row(
            children: [
              RemoteThumb(url: photo.url, width: 78, height: 64, radius: 9),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Foto ${photo.index}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta.join(' · '),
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
    );
  }

  String _entryLabel(VideoInfo info) {
    final video = buildDownloadOptions(info, DownloadKind.videoAudio);
    if (video.isNotEmpty) return 'Video · ${video.first.title}';
    final audio = buildDownloadOptions(info, DownloadKind.audioOnly);
    if (audio.isNotEmpty) return 'Audio · ${audio.first.title}';
    return 'Media';
  }

  DownloadOption? _optionFor(VideoInfo info) {
    final primary = _mode == _PostMode.video
        ? DownloadKind.videoAudio
        : DownloadKind.audioOnly;
    final secondary = _mode == _PostMode.video
        ? DownloadKind.audioOnly
        : DownloadKind.videoAudio;
    var options = buildDownloadOptions(info, primary);
    var kind = primary;
    if (options.isEmpty) {
      options = buildDownloadOptions(info, secondary);
      kind = secondary;
    }
    if (options.isEmpty) {
      // Video-only slides (no audio track) still download in Video mode.
      final silent = buildDownloadOptions(info, DownloadKind.videoOnly);
      if (silent.isNotEmpty) return defaultOption(silent, DownloadKind.videoOnly);
      return null;
    }
    return defaultOption(options, kind);
  }

  Future<void> _queueSelected() async {
    final collection = widget.collection;
    final jobs = <DownloadJob>[];
    for (final entry in collection.entries) {
      if (!_selected.contains(entry.index)) continue;
      final option = _optionFor(entry.info);
      if (option == null) continue;
      final playlistOption = option.copyWith(
        args: [
          ...option.args,
          '--yes-playlist',
          '--playlist-items',
          '${entry.index}',
        ],
      );
      jobs.add(
        DownloadJob(
          url: collection.url,
          title: '${collection.title} · ${entry.index}',
          uploader: entry.info.uploader,
          thumbnail: entry.info.thumbnail.isNotEmpty
              ? entry.info.thumbnail
              : collection.thumbnail,
          duration: entry.info.duration,
          option: playlistOption,
          outputTemplate: collection.templateFor(entry),
          refreshUrl: collection.url,
          playlistIndex: entry.index,
        ),
      );
    }
    jobs.addAll(collection.photoJobs(_selectedPhotos));
    if (jobs.isEmpty) {
      _toast('Tidak ada item terpilih yang bisa diunduh.');
      return;
    }
    setState(() => _queued = true);
    try {
      await DownloadManager.instance.enqueueAll(jobs);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('${jobs.length} unduhan masuk antrean')));
    } catch (error) {
      if (!mounted) return;
      setState(() => _queued = false);
      _toast('Gagal menambah antrean: $error');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildBottomBar() {
    final entries = widget.collection.entries;
    final photos = widget.collection.photos;
    final total = _selected.length + _selectedPhotos.length;
    final allSelected = total == entries.length + photos.length;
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
                    'Terpilih $total item',
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      if (allSelected) {
                        _selected.clear();
                        _selectedPhotos.clear();
                      } else {
                        _selected
                          ..clear()
                          ..addAll(entries.map((entry) => entry.index));
                        _selectedPhotos
                          ..clear()
                          ..addAll(photos.map((photo) => photo.index));
                      }
                    }),
                    child: Text(allSelected ? 'Kosongkan' : 'Pilih semua'),
                  ),
                ],
              ),
              Row(
                children: [
                  _ModeChip(
                    label: 'Video',
                    icon: Icons.movie_rounded,
                    selected: _mode == _PostMode.video,
                    onTap: () => setState(() => _mode = _PostMode.video),
                  ),
                  const SizedBox(width: 8),
                  _ModeChip(
                    label: 'Audio',
                    icon: Icons.music_note_rounded,
                    selected: _mode == _PostMode.audio,
                    onTap: () => setState(() => _mode = _PostMode.audio),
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
            border: Border.all(
              color: selected ? c.accent.withValues(alpha: 0.6) : c.stroke,
            ),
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
