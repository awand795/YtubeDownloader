import '../core/link_parser.dart';

/// Parsed view of a single yt-dlp JSON dump (`--dump-single-json`).
class VideoInfo {
  const VideoInfo({
    required this.id,
    required this.title,
    required this.url,
    required this.uploader,
    required this.thumbnail,
    required this.duration,
    required this.viewCount,
    required this.uploadedAt,
    required this.formats,
    required this.description,
    this.extractor = '',
    this.directUrl,
  });

  final String id;
  final String title;
  final String url;
  final String uploader;
  final String thumbnail;
  final Duration? duration;
  final int? viewCount;
  final DateTime? uploadedAt;
  final List<MediaFormat> formats;
  final String description;
  final String extractor;

  /// Direct media URL when the page URL itself cannot be handed to yt-dlp
  /// (TikTok, resolved through tikwm). Downloads use this URL, while [url]
  /// stays the page link so an expired link can be resolved again.
  final String? directUrl;

  factory VideoInfo.fromJson(Map<String, dynamic> json) {
    final rawFormats = (json['formats'] as List?) ?? const [];
    final formats = rawFormats
        .whereType<Map>()
        .map((f) => MediaFormat.fromJson(f.cast<String, dynamic>()))
        .where((f) => f.isUsable)
        .toList();

    String pickUrl() {
      final webpage = (json['webpage_url'] as String?) ?? '';
      if (webpage.isNotEmpty) return webpage;
      final original = (json['original_url'] as String?) ?? '';
      if (original.isNotEmpty) return original;
      return (json['url'] as String?) ?? '';
    }

    final direct = (json['direct_url'] as String?)?.trim();

    return VideoInfo(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? json['title'] as String
          : 'Video tanpa judul',
      url: pickUrl(),
      uploader: (json['uploader'] as String?) ??
          (json['channel'] as String?) ??
          (json['uploader_id'] as String?) ??
          'Tidak diketahui',
      thumbnail: _pickThumbnail(json),
      duration: _parseDuration(json['duration']),
      viewCount: (json['view_count'] as num?)?.toInt(),
      uploadedAt: _parseDate(json['upload_date'] as String?),
      formats: formats,
      description: (json['description'] as String?) ?? '',
      extractor: (json['extractor'] as String?) ??
          (json['extractor_key'] as String?) ??
          '',
      directUrl: (direct != null && direct.isNotEmpty) ? direct : null,
    );
  }

  bool get hasVideo => formats.any((f) => f.hasVideo);
  bool get hasAudio => formats.any((f) => f.hasAudio);
  bool get hasImage => formats.any((f) => f.isImage);

  /// The service this video came from, matched from the yt-dlp extractor name
  /// or the page URL.
  LinkPlatform? get platform {
    final key = extractor.toLowerCase();
    if (key.contains('youtube') || key.contains('youtu')) {
      return LinkPlatform.youtube;
    }
    if (key.contains('instagram')) return LinkPlatform.instagram;
    if (key.contains('facebook')) return LinkPlatform.facebook;
    if (key.contains('tiktok')) return LinkPlatform.tiktok;
    if (key.contains('twitter')) return LinkPlatform.x;
    if (key.contains('pinterest')) return LinkPlatform.pinterest;
    if (key.contains('reddit')) return LinkPlatform.reddit;
    if (key.contains('linkedin')) return LinkPlatform.linkedin;
    if (key.contains('snapchat')) return LinkPlatform.snapchat;
    if (key.contains('vimeo')) return LinkPlatform.vimeo;
    if (key.contains('dailymotion')) return LinkPlatform.dailymotion;
    if (key.contains('twitch')) return LinkPlatform.twitch;
    if (key.contains('soundcloud')) return LinkPlatform.soundcloud;
    if (key.contains('likee')) return LinkPlatform.likee;
    if (key.contains('bilibili')) return LinkPlatform.bilibili;
    if (key.contains('weibo')) return LinkPlatform.weibo;
    if (key.contains('terabox')) return LinkPlatform.terabox;
    final detected = detectLink(url);
    return detected?.platform;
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

  static Duration? _parseDuration(Object? value) {
    if (value is num) return Duration(seconds: value.round());
    if (value is String) {
      final seconds = double.tryParse(value);
      if (seconds != null) return Duration(seconds: seconds.round());
    }
    return null;
  }

  static DateTime? _parseDate(String? value) {
    if (value == null || value.length != 8) return null;
    final year = int.tryParse(value.substring(0, 4));
    final month = int.tryParse(value.substring(4, 6));
    final day = int.tryParse(value.substring(6, 8));
    if (year == null || month == null || day == null) return null;
    return DateTime(year, month, day);
  }
}

/// One entry from yt-dlp's `formats` array.
class MediaFormat {
  const MediaFormat({
    required this.id,
    required this.ext,
    required this.vcodec,
    required this.acodec,
    required this.height,
    required this.fps,
    required this.bytes,
    required this.bitrateKbps,
    required this.audioBitrateKbps,
    required this.note,
    required this.protocol,
  });

  final String id;
  final String ext;
  final String vcodec;
  final String acodec;
  final int? height;
  final int? fps;
  final int? bytes;
  final int? bitrateKbps;
  final int? audioBitrateKbps;
  final String note;
  final String protocol;

  factory MediaFormat.fromJson(Map<String, dynamic> json) {
    final filesize = (json['filesize'] as num?)?.toInt() ??
        (json['filesize_approx'] as num?)?.toInt();
    return MediaFormat(
      id: (json['format_id'] as String?) ?? '',
      ext: (json['ext'] as String?) ?? '',
      // yt-dlp reports an unknown codec as null and a missing stream as the
      // string "none". Keep the difference: null formats (LinkedIn,
      // Pinterest, Facebook progressive, ...) are still downloadable files.
      vcodec: (json['vcodec'] as String?) ?? '',
      acodec: (json['acodec'] as String?) ?? '',
      height: (json['height'] as num?)?.toInt(),
      fps: (json['fps'] as num?)?.round(),
      bytes: (filesize != null && filesize > 0) ? filesize : null,
      bitrateKbps: (json['tbr'] as num?)?.round(),
      audioBitrateKbps: (json['abr'] as num?)?.round(),
      note: (json['format_note'] as String?) ?? '',
      protocol: (json['protocol'] as String?) ?? '',
    );
  }

  static const imageExts = {
    'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'avif', 'heic',
  };

  /// A still image entry (Pinterest image pin, photo slides) with no streams.
  bool get isImage =>
      imageExts.contains(ext.toLowerCase()) &&
      (vcodec == 'none' || vcodec.isEmpty) &&
      (acodec == 'none' || acodec.isEmpty);

  /// TikTok marks its watermarked copies with "watermark" in the note/id.
  bool get isWatermarked =>
      note.toLowerCase().contains('watermark') ||
      id.toLowerCase().contains('watermark');

  /// An empty vcodec/acodec means yt-dlp did not inspect the file; treat that
  /// as present, while an explicit "none" means that stream is missing.
  bool get hasVideo => !isImage && vcodec != 'none';
  bool get hasAudio => !isImage && acodec != 'none';

  /// A single file that already carries both picture and sound.
  bool get hasBoth => hasVideo && hasAudio;

  /// Drops storyboard/manifest/watermarked entries and silent video pieces that
  /// do not declare a resolution (their merged options come from the real
  /// streams). Formats with unknown metadata and no height (LinkedIn etc.) stay.
  bool get isUsable {
    if (id.isEmpty) return false;
    if (protocol.startsWith('mhtml')) return false;
    if (isWatermarked) return false;
    if (isImage) return true;
    if (hasVideo) {
      if ((height ?? 0) > 0) return true;
      return vcodec.isEmpty && acodec != 'none';
    }
    return hasAudio;
  }

  String get videoCodecName => codecLabel(vcodec);
  String get audioCodecName => codecLabel(acodec);

  static String codecLabel(String raw) {
    final codec = raw.toLowerCase();
    if (codec.startsWith('avc') || codec.contains('h264')) return 'H.264';
    if (codec.startsWith('hev') || codec.startsWith('hvc') || codec.contains('hevc')) {
      return 'HEVC';
    }
    if (codec.startsWith('av01') || codec.contains('av1')) return 'AV1';
    if (codec.startsWith('vp09') || codec.startsWith('vp9')) return 'VP9';
    if (codec.startsWith('vp8')) return 'VP8';
    if (codec.startsWith('mp4a') || codec.contains('aac')) return 'AAC';
    if (codec.contains('opus')) return 'Opus';
    if (codec.contains('vorbis')) return 'Vorbis';
    if (codec.contains('mp3')) return 'MP3';
    if (codec == 'none' || codec.isEmpty) return '—';
    return raw.toUpperCase();
  }
}
