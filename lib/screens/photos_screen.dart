import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/photo_media.dart';
import '../services/download_manager.dart';
import '../widgets/caption_card.dart';
import '../widgets/remote_thumb.dart';

/// Photo posts: TikTok slideshows, Instagram carousel photos and Pinterest
/// image pins. Every selected image is queued as a direct file download.
class PhotosScreen extends StatefulWidget {
  const PhotosScreen({super.key, required this.collection});

  final PhotoCollection collection;

  @override
  State<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends State<PhotosScreen> {
  late final Set<int> _selected;
  bool _queued = false;

  AppPalette get c => AppPalette.of(context);

  @override
  void initState() {
    super.initState();
    _selected = widget.collection.photos.map((photo) => photo.index).toSet();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _queueSelected() async {
    final collection = widget.collection;
    final jobs = collection.jobs(indices: _selected);
    if (jobs.isEmpty) {
      _toast('Tidak ada foto terpilih yang bisa diunduh.');
      return;
    }
    setState(() => _queued = true);
    try {
      await DownloadManager.instance.enqueueAll(jobs);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('${jobs.length} foto masuk antrean unduhan')));
    } catch (error) {
      if (!mounted) return;
      setState(() => _queued = false);
      _toast('Gagal menambah antrean: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final collection = widget.collection;
    final photos = collection.photos;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          photos.length > 1 ? 'Pilih foto' : 'Unduh foto',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text),
        ),
      ),
      bottomNavigationBar: photos.isEmpty ? null : _buildBottomBar(photos),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          physics: const BouncingScrollPhysics(),
          children: [
            _buildHeader(collection, photos.length),
            const SizedBox(height: 12),
            if (collection.description.trim().isNotEmpty) ...[
              CaptionCard(
                title: collection.title,
                description: collection.description,
              ),
              const SizedBox(height: 14),
            ],
            for (final photo in photos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildPhotoTile(photo, photos.length),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(PhotoCollection collection, int count) {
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
                  child: Text(
                    '$count foto · ${collection.platformLabel}',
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

  Widget _buildPhotoTile(PhotoSlide photo, int total) {
    final checked = _selected.contains(photo.index);
    final meta = <String>[
      'Foto ${photo.ext.toUpperCase()}',
      if ((photo.width ?? 0) > 0 && (photo.height ?? 0) > 0)
        '${photo.width}×${photo.height}',
    ];
    final label = total > 1 ? 'Foto ${photo.index}' : 'Gambar asli';
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          if (checked) {
            _selected.remove(photo.index);
          } else {
            _selected.add(photo.index);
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
              RemoteThumb(
                url: photo.url,
                width: 64,
                height: 64,
                radius: 9,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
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

  Widget _buildBottomBar(List<PhotoSlide> photos) {
    final total = _selected.length;
    final allSelected = total == photos.length;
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
                    'Terpilih $total foto',
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      if (allSelected) {
                        _selected.clear();
                      } else {
                        _selected
                          ..clear()
                          ..addAll(photos.map((photo) => photo.index));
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
                  onPressed: _queued || total == 0 ? null : _queueSelected,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: _queued
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: c.onAccent),
                        )
                      : const Icon(Icons.download_rounded, size: 19),
                  label: Text(_queued ? 'Menambahkan…' : 'Unduh $total foto'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
