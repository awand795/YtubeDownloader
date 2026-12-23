import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/photo_media.dart';
import 'engine.dart';

/// Reads a public TikTok video through the public tikwm endpoint.
///
/// The on-device yt-dlp build ships without `curl_cffi`, so its TikTok
/// extractor cannot impersonate a browser and fails with "Unexpected response
/// from webpage request". tikwm returns the no-watermark MP4 URLs instead,
/// which yt-dlp can still download as a plain file.
class TikTokResolver {
  TikTokResolver._();

  static const _endpoint = 'https://www.tikwm.com/api/';

  static Future<Map<String, dynamic>> resolve(String url) async {
    final response = await _fetchResponse(url);
    return fromResponse(response, url);
  }

  /// Reads a TikTok photo post (slideshow) through tikwm.
  static Future<PhotoCollection> resolvePhotos(String url) async {
    final response = await _fetchResponse(url);
    final data = response['data'];
    if (response['code'] != 0 || data is! Map) {
      // Reuse the readable error mapping of the video resolver; it always
      // throws for a failed response.
      fromResponse(response, url);
      throw EngineException(
        'Tautan TikTok ini tidak bisa dibaca.',
        code: 'TIKTOK_UNRESOLVED',
      );
    }
    final collection = PhotoCollection.fromTikTokData(
      url,
      data.cast<String, dynamic>(),
    );
    if (collection.isEmpty) {
      throw EngineException(
        'Postingan TikTok ini tidak punya video atau foto yang bisa diunduh.',
        code: 'NO_MEDIA',
      );
    }
    return collection;
  }

  static Future<Map<String, dynamic>> _fetchResponse(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse(_endpoint).replace(queryParameters: {
        'url': url,
        'hd': '1',
      });
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      request.headers.set('User-Agent', 'Mozilla/5.0');
      request.headers.set('Accept', 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 20));
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw EngineException(
          'Layanan TikTok sedang bermasalah (HTTP ${response.statusCode}). Coba lagi nanti.',
          code: 'TIKTOK_HTTP',
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw EngineException(
          'Jawaban layanan TikTok tidak dikenali.',
          code: 'TIKTOK_FORMAT',
        );
      }
      return decoded.cast<String, dynamic>();
    } on EngineException {
      rethrow;
    } on TimeoutException {
      throw EngineException(
        'Koneksi ke TikTok terlalu lama. Periksa internet lalu coba lagi.',
        code: 'TIKTOK_TIMEOUT',
      );
    } on FormatException {
      throw EngineException(
        'Jawaban layanan TikTok tidak dikenali.',
        code: 'TIKTOK_FORMAT',
      );
    } catch (_) {
      throw EngineException(
        'Gagal membaca video TikTok. Periksa koneksi internet lalu coba lagi.',
        code: 'TIKTOK_ERROR',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Converts a tikwm payload into the same shape as yt-dlp's JSON dump, with
  /// `direct_url` carrying the media URL and `webpage_url` kept at the TikTok
  /// page so a failed download can be refreshed by re-resolving the page.
  static Map<String, dynamic> fromResponse(
    Map<String, dynamic> response,
    String pageUrl,
  ) {
    final data = response['data'];
    if (response['code'] != 0 || data is! Map) {
      final message = _text(response['msg']);
      final lower = message.toLowerCase();
      if (lower.contains('parsing') || lower.contains('check url')) {
        throw EngineException(
          'Tautan TikTok ini tidak bisa dibaca. Pastikan videonya publik '
          'dan bukan slideshow foto.',
          code: 'TIKTOK_UNRESOLVED',
        );
      }
      throw EngineException(
        message.isEmpty
            ? 'Tautan TikTok ini tidak bisa dibaca.'
            : 'Tautan TikTok ini tidak bisa dibaca: $message',
        code: 'TIKTOK_UNRESOLVED',
      );
    }
    final map = data.cast<String, dynamic>();
    final play = _absolute(_text(map['play']));
    final hdPlay = _absolute(_text(map['hdplay']));
    // HD is only sent when the request carries hd=1, and is frequently empty.
    final hd = hdPlay.isNotEmpty;
    final direct = hd ? hdPlay : play;
    if (direct.isEmpty) {
      throw EngineException(
        'Postingan TikTok ini tidak punya video yang bisa diunduh '
        '(mungkin hanya berisi foto).',
        code: 'NO_MEDIA',
      );
    }

    final title = _text(map['title']);
    final description = _text(map['content_desc']);
    final author = map['author'] is Map
        ? (map['author'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final nickname = _text(author['nickname']);
    final uniqueId = _text(author['unique_id']);
    final sizeValue = hd ? (map['hd_size'] ?? map['size']) : map['size'];
    final thumbnail = _firstNonEmpty([
      _text(map['cover']),
      _text(map['origin_cover']),
      _text(map['ai_dynamic_cover']),
    ]);
    final uploadDate = _uploadDate(map['create_time']);

    return {
      'id': _text(map['id']),
      'title': title.isNotEmpty ? title : (description.isEmpty ? 'Video TikTok' : description),
      'webpage_url': pageUrl,
      'direct_url': direct,
      'extractor': 'TikTok',
      'uploader': nickname.isNotEmpty ? nickname : uniqueId,
      'uploader_id': uniqueId,
      'thumbnail': thumbnail,
      'duration': map['duration'] is num ? (map['duration'] as num).toInt() : null,
      'view_count': map['play_count'] is num ? (map['play_count'] as num).toInt() : null,
      'upload_date': ?uploadDate,
      'description': description.isNotEmpty ? description : title,
      'formats': [
        {
          // `vcodec` stays empty on purpose: with no reported height this is
          // what MediaFormat.isUsable accepts, so the "Terbaik" fallback row is
          // offered for the single ready-made file.
          'format_id': hd ? 'hd' : 'play',
          'ext': 'mp4',
          'vcodec': '',
          'acodec': 'aac',
          'protocol': 'https',
          'filesize': sizeValue is num ? sizeValue.toInt() : null,
          'format_note': hd ? 'HD asli TikTok' : 'Video asli TikTok',
        },
      ],
    };
  }

  static String _text(Object? value) => value is String ? value.trim() : '';

  static String _firstNonEmpty(List<String> values) {
    for (final value in values) {
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static String _absolute(String value) {
    if (value.isEmpty) return '';
    if (value.startsWith('http://') || value.startsWith('https://')) return value;
    if (value.startsWith('//')) return 'https:$value';
    if (value.startsWith('/')) return 'https://www.tikwm.com$value';
    return value;
  }

  static String? _uploadDate(Object? value) {
    final seconds = value is num ? value.toInt() : null;
    if (seconds == null || seconds <= 0) return null;
    final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    String two(int number) => number.toString().padLeft(2, '0');
    return '${date.year.toString().padLeft(4, '0')}${two(date.month)}${two(date.day)}';
  }
}
