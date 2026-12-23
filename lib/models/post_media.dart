import 'download_item.dart';
import 'photo_media.dart';
import 'video_info.dart';

/// One downloadable entry inside a multi-item post (carousel, story highlight,
/// SoundCloud set, ...).
class PostEntry {
  const PostEntry({required this.index, required this.info});

  /// 1-based position inside the yt-dlp playlist. Kept even when other slides
  /// are skipped, so `--playlist-items` still points at the right slide.
  final int index;

  final VideoInfo info;
}

/// A post that yt-dlp returned as a playlist instead of a single video.
class PostCollection {
  const PostCollection({
    required this.url,
    required this.id,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.description,
    required this.entries,
    required this.skipped,
    this.photos = const [],
  });

  final String url;
  final String id;
  final String title;
  final String uploader;
  final String thumbnail;
  final String description;
  final List<PostEntry> entries;

  /// Slides that had no downloadable media (e.g. unavailable slides).
  final int skipped;

  /// Still-image slides resolved separately (Instagram carousel photos).
  final List<PhotoSlide> photos;

  PostCollection withPhotos(List<PhotoSlide> slides) => PostCollection(
        url: url,
        id: id,
        title: title,
        uploader: uploader,
        thumbnail: thumbnail,
        description: description,
        entries: entries,
        skipped: skipped,
        photos: slides,
      );

  /// Jobs for the selected photo slides.
  List<DownloadJob> photoJobs(Set<int> selected) => [
        for (final photo in photos)
          if (selected.contains(photo.index))
            buildPhotoJob(
              title: title,
              uploader: uploader,
              thumbnail: thumbnail.isNotEmpty ? thumbnail : photo.url,
              photo: photo,
              total: photos.length,
              id: id,
            ),
      ];

  factory PostCollection.fromJson(String pageUrl, Map<String, dynamic> json) {
    final rawEntries = (json['entries'] as List?) ?? const [];
    final entries = <PostEntry>[];
    var skipped = 0;
    for (var i = 0; i < rawEntries.length; i++) {
      final raw = rawEntries[i];
      if (raw is! Map) {
        skipped++;
        continue;
      }
      final map = raw.cast<String, dynamic>();
      if ((map['webpage_url'] as String?)?.trim().isEmpty ?? true) {
        map['webpage_url'] = pageUrl;
      }
      final info = VideoInfo.fromJson(map);
      if (info.formats.isEmpty) {
        skipped++;
        continue;
      }
      entries.add(PostEntry(index: i + 1, info: info));
    }

    final title = (json['title'] as String?)?.trim() ?? '';
    return PostCollection(
      url: pageUrl,
      id: (json['id'] as String?) ?? '',
      title: title.isEmpty ? 'Postingan' : title,
      uploader: (json['uploader'] as String?) ??
          (json['channel'] as String?) ??
          (json['uploader_id'] as String?) ??
          'Tidak diketahui',
      thumbnail: _pickThumbnail(json),
      description: (json['description'] as String?) ?? '',
      entries: entries,
      skipped: skipped,
    );
  }

  /// Fixed template for one slide so downloads from the same carousel do not
  /// overwrite each other and a resumed slide keeps matching its `.part` file.
  String templateFor(PostEntry entry) {
    var baseTitle = title
        .replaceAll('%', '%%')
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (baseTitle.length > 70) baseTitle = baseTitle.substring(0, 70).trim();
    if (baseTitle.isEmpty) baseTitle = 'post';
    final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final tag = safeId.isEmpty ? '' : ' [$safeId]';
    return '$baseTitle$tag - ${entry.index}.%(ext)s';
  }

  static String _pickThumbnail(Map<String, dynamic> json) {
    final direct = (json['thumbnail'] as String?) ?? '';
    if (direct.isNotEmpty) return direct;
    final thumbs = json['thumbnails'];
    if (thumbs is List && thumbs.isNotEmpty) {
      final last = thumbs.whereType<Map>().last;
      return (last['url'] as String?) ?? '';
    }
    return '';
  }
}
