import 'dart:convert';

import 'download_item.dart';
import 'download_options.dart';

/// MIME type for the still-image formats the app downloads.
String imageMime(String ext) {
  switch (ext.toLowerCase()) {
    case 'png':
      return 'image/png';
    case 'webp':
      return 'image/webp';
    case 'gif':
      return 'image/gif';
    case 'heic':
      return 'image/heic';
    case 'jpeg':
    case 'jpg':
    default:
      return 'image/jpeg';
  }
}

/// One still image inside a photo post (TikTok slideshow, Instagram carousel
/// photo, Pinterest image pin).
class PhotoSlide {
  const PhotoSlide({
    required this.index,
    required this.url,
    required this.ext,
    this.width,
    this.height,
    this.headers = const {},
  });

  /// 1-based position inside the post.
  final int index;
  final String url;
  final String ext;
  final int? width;
  final int? height;
  final Map<String, String> headers;

  factory PhotoSlide.fromJson(Map<String, dynamic> json, {int? fallbackIndex}) {
    final url = (json['url'] as String?)?.trim() ?? '';
    final rawHeaders = json['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((key, value) {
        if (key != null && value != null) headers[key.toString()] = value.toString();
      });
    }
    var ext = ((json['ext'] as String?) ?? '').trim().toLowerCase();
    if (ext.isEmpty) ext = extensionFromUrl(url);
    if (ext == 'jpeg') ext = 'jpg';
    return PhotoSlide(
      index: (json['index'] as num?)?.toInt() ?? fallbackIndex ?? 1,
      url: url,
      ext: ext.isEmpty ? 'jpg' : ext,
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      headers: headers,
    );
  }
}

/// Extension from an image URL, ignoring the query string.
String extensionFromUrl(String url) {
  final path = url.split('?').first.split('#').first;
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return 'jpg';
  final ext = name.substring(dot + 1).toLowerCase();
  return ext.isEmpty ? 'jpg' : ext;
}

String _safeBase(String raw) {
  var text = raw
      .replaceAll('%', '%%')
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.length > 70) text = text.substring(0, 70).trim();
  return text.isEmpty ? 'foto' : text;
}

/// Builds a `DownloadKind.file` job that fetches one image URL directly.
DownloadJob buildPhotoJob({
  required String title,
  required String uploader,
  required String thumbnail,
  required PhotoSlide photo,
  required int total,
  String id = '',
}) {
  final ext = photo.ext.isEmpty ? 'jpg' : photo.ext.toLowerCase();
  final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  final tag = safeId.isEmpty ? '' : ' [$safeId]';
  final suffix = total > 1 ? ' - ${photo.index}' : '';
  final template = '${_safeBase(title)}$tag$suffix.$ext';

  final args = <String>['--no-playlist'];
  photo.headers.forEach((key, value) {
    args.addAll(['--add-header', '$key: $value']);
  });
  final hasSize = (photo.width ?? 0) > 0 && (photo.height ?? 0) > 0;
  final option = DownloadOption(
    kind: DownloadKind.file,
    title: 'Foto ${ext.toUpperCase()}',
    subtitle: hasSize ? '${photo.width}×${photo.height} · gambar asli' : 'Gambar asli',
    badge: 'Foto',
    container: ext.toUpperCase(),
    args: args,
    ext: ext,
    mime: imageMime(ext),
    bytes: null,
    merge: false,
  );

  return DownloadJob(
    url: photo.url,
    title: total > 1 ? '$title · ${photo.index}' : title,
    uploader: uploader,
    thumbnail: thumbnail.isNotEmpty ? thumbnail : photo.url,
    duration: null,
    option: option,
    outputTemplate: template,
  );
}

/// A post that only offers still images.
class PhotoCollection {
  const PhotoCollection({
    required this.url,
    required this.platformLabel,
    required this.id,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.description,
    required this.photos,
  });

  final String url;
  final String platformLabel;
  final String id;
  final String title;
  final String uploader;
  final String thumbnail;
  final String description;
  final List<PhotoSlide> photos;

  bool get isEmpty => photos.isEmpty;

  /// Jobs for every photo, or only for the selected slide indexes.
  List<DownloadJob> jobs({Set<int>? indices}) => [
        for (final photo in photos)
          if (indices == null || indices.contains(photo.index))
            buildPhotoJob(
              title: title,
              uploader: uploader,
              thumbnail: thumbnail.isNotEmpty ? thumbnail : photo.url,
              photo: photo,
              total: photos.length,
              id: id,
            ),
      ];

  /// Parses the JSON returned by the native Instagram photo resolver.
  factory PhotoCollection.fromInstagramJson(String pageUrl, String raw) {
    final decoded = jsonDecode(raw);
    final map = decoded is Map ? decoded.cast<String, dynamic>() : const <String, dynamic>{};
    final rawPhotos = map['photos'];
    final photos = <PhotoSlide>[];
    if (rawPhotos is List) {
      var index = 1;
      for (final entry in rawPhotos) {
        if (entry is! Map) continue;
        final slide = PhotoSlide.fromJson(
          entry.cast<String, dynamic>(),
          fallbackIndex: index,
        );
        if (slide.url.isNotEmpty) {
          photos.add(slide);
          index++;
        }
      }
    }
    return PhotoCollection(
      url: pageUrl,
      platformLabel: 'Instagram',
      id: ((map['id'] as String?) ?? '').trim(),
      title: _nonEmpty((map['title'] as String?) ?? '', 'Foto Instagram'),
      uploader: _nonEmpty((map['uploader'] as String?) ?? '', 'Instagram'),
      thumbnail: ((map['thumbnail'] as String?) ?? '').trim(),
      description: ((map['description'] as String?) ?? '').trim(),
      photos: photos,
    );
  }

  /// Reads a tikwm `data` payload from a TikTok photo post / slideshow.
  factory PhotoCollection.fromTikTokData(String pageUrl, Map<String, dynamic> data) {
    final rawImages = <Object?>[];
    final direct = data['images'];
    if (direct is List && direct.isNotEmpty) {
      rawImages.addAll(direct);
    } else {
      final info = data['image_post_info'];
      if (info is Map) {
        final nested = info['images'];
        if (nested is List) rawImages.addAll(nested);
      }
    }
    final headers = {
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      'Referer': pageUrl,
    };
    final photos = <PhotoSlide>[];
    var index = 1;
    for (final item in rawImages) {
      final url = _tiktokImageUrl(item);
      if (url.isEmpty) continue;
      final ext = extensionFromUrl(url);
      photos.add(
        PhotoSlide(
          index: index,
          url: url,
          ext: ext == 'jpeg' ? 'jpg' : ext,
          headers: headers,
        ),
      );
      index++;
    }

    final title = _text(data['title']);
    final description = _text(data['content_desc']);
    final author = data['author'] is Map
        ? (data['author'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final nickname = _text(author['nickname']);
    final uniqueId = _text(author['unique_id']);
    final cover = _firstNonEmpty([
      _absoluteUrl(_text(data['cover'])),
      _absoluteUrl(_text(data['origin_cover'])),
      _absoluteUrl(_text(data['ai_dynamic_cover'])),
      if (photos.isNotEmpty) photos.first.url,
    ]);
    return PhotoCollection(
      url: pageUrl,
      platformLabel: 'TikTok',
      id: _text(data['id']),
      title: title.isNotEmpty ? title : (description.isEmpty ? 'Foto TikTok' : description),
      uploader: nickname.isNotEmpty ? nickname : (uniqueId.isEmpty ? 'TikTok' : uniqueId),
      thumbnail: cover,
      description: description.isNotEmpty ? description : title,
      photos: photos,
    );
  }

  static String _tiktokImageUrl(Object? item) {
    if (item is String) return _absoluteUrl(item.trim());
    if (item is! Map) return '';
    final display = item['display_image'] ?? item['owner_watermark_image'] ?? item['thumbnail'];
    if (display is String) return _absoluteUrl(display.trim());
    if (display is Map) {
      final list = display['url_list'];
      if (list is List) {
        for (final entry in list) {
          if (entry is String && entry.trim().isNotEmpty) return _absoluteUrl(entry.trim());
        }
      }
      final url = display['url'];
      if (url is String) return _absoluteUrl(url.trim());
    }
    final url = item['url'];
    if (url is String) return _absoluteUrl(url.trim());
    return '';
  }

  static String _absoluteUrl(String value) {
    if (value.isEmpty) return '';
    if (value.startsWith('http://') || value.startsWith('https://')) return value;
    if (value.startsWith('//')) return 'https:$value';
    if (value.startsWith('/')) return 'https://www.tikwm.com$value';
    return value;
  }

  static String _text(Object? value) => value is String ? value.trim() : '';

  static String _nonEmpty(String value, String fallback) =>
      value.trim().isEmpty ? fallback : value.trim();

  static String _firstNonEmpty(List<String> values) {
    for (final value in values) {
      if (value.isNotEmpty) return value;
    }
    return '';
  }
}
