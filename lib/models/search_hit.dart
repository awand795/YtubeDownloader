/// One row of a yt-dlp `ytsearch` result (`--flat-playlist`).
class SearchHit {
  const SearchHit({
    required this.id,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.duration,
    required this.url,
  });

  final String id;
  final String title;
  final String uploader;
  final String thumbnail;
  final Duration? duration;
  final String url;

  factory SearchHit.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?) ?? '';
    final direct = (json['webpage_url'] as String?) ?? '';
    final rawUrl = (json['url'] as String?) ?? '';
    final url = direct.isNotEmpty
        ? direct
        : (rawUrl.startsWith('http') ? rawUrl : 'https://www.youtube.com/watch?v=$id');

    // Flat playlists carry a `thumbnails` array; pick the largest.
    var thumb = (json['thumbnail'] as String?) ?? '';
    final thumbs = json['thumbnails'];
    if (thumb.isEmpty && thumbs is List && thumbs.isNotEmpty) {
      final last = thumbs.whereType<Map>().last;
      thumb = (last['url'] as String?) ?? '';
    }

    return SearchHit(
      id: id,
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? json['title'] as String
          : 'Video tanpa judul',
      uploader: (json['uploader'] as String?) ??
          (json['channel'] as String?) ??
          (json['uploader_id'] as String?) ??
          'Tidak diketahui',
      thumbnail: thumb,
      duration: _duration(json['duration']),
      url: url,
    );
  }

  static Duration? _duration(Object? value) {
    if (value is num && value > 0) return Duration(seconds: value.round());
    if (value is String) {
      final seconds = double.tryParse(value);
      if (seconds != null && seconds > 0) {
        return Duration(seconds: seconds.round());
      }
    }
    return null;
  }
}
