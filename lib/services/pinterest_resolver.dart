import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/photo_media.dart';
import 'engine.dart';

/// Reads an image pin from the public Pinterest page (`og:image`).
///
/// yt-dlp only handles Pinterest videos, so image pins fall back to this
/// resolver when the engine reports no downloadable video.
class PinterestResolver {
  PinterestResolver._();

  static const _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static Future<PhotoCollection> resolve(String link) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      var target = Uri.parse(link.trim());
      String html = '';
      var finalUri = target;
      for (var hop = 0; hop < 4; hop++) {
        final request = await client.getUrl(finalUri).timeout(const Duration(seconds: 20));
        request.headers.set('User-Agent', _ua);
        request.headers.set('Accept', 'text/html,application/xhtml+xml');
        request.headers.set('Accept-Language', 'en-US,en;q=0.9');
        request.followRedirects = true;
        final response = await request.close().timeout(const Duration(seconds: 20));
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 20));
        if (response.redirects.isNotEmpty) {
          final loc = response.redirects.last.location;
          finalUri = finalUri.resolveUri(loc);
        }
        if (response.statusCode >= 200 && response.statusCode < 300) {
          html = body;
          break;
        }
        if (response.statusCode >= 300 && response.statusCode < 400) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          if (location == null || location.isEmpty) break;
          finalUri = finalUri.resolve(location);
          continue;
        }
        throw EngineException(
          'Pinterest membalas HTTP ${response.statusCode}. Coba lagi nanti.',
          code: 'PINTEREST_HTTP',
        );
      }
      if (html.isEmpty) {
        throw EngineException(
          'Halaman pin Pinterest tidak bisa dibaca.',
          code: 'PINTEREST_EMPTY',
        );
      }
      return fromHtml(finalUri.toString(), html);
    } on EngineException {
      rethrow;
    } on TimeoutException {
      throw EngineException(
        'Koneksi ke Pinterest terlalu lama. Periksa internet lalu coba lagi.',
        code: 'PINTEREST_TIMEOUT',
      );
    } catch (_) {
      throw EngineException(
        'Gagal membaca pin Pinterest. Periksa koneksi internet lalu coba lagi.',
        code: 'PINTEREST_ERROR',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Extracts the pin image and metadata from the page HTML.
  static PhotoCollection fromHtml(String pageUrl, String html) {
    final image = _meta(html, 'og:image');
    if (image.isEmpty) {
      throw EngineException(
        'Pin Pinterest ini tidak berisi gambar atau video yang bisa diunduh.',
        code: 'NO_MEDIA',
      );
    }
    final title = _nonEmpty(
      _meta(html, 'og:title').isNotEmpty ? _meta(html, 'og:title') : _titleTag(html),
      'Gambar Pinterest',
    );
    final description = _nonEmpty(_meta(html, 'og:description'), title);
    final ext = extensionFromUrl(image);
    final photo = PhotoSlide(
      index: 1,
      url: image,
      ext: ext == 'jpeg' ? 'jpg' : ext,
      headers: const {
        'User-Agent': _ua,
        'Referer': 'https://www.pinterest.com/',
      },
    );
    return PhotoCollection(
      url: pageUrl,
      platformLabel: 'Pinterest',
      id: _pinId(pageUrl),
      title: title,
      uploader: 'Pinterest',
      thumbnail: image,
      description: description,
      photos: [photo],
    );
  }

  static String _meta(String html, String property) {
    final escaped = RegExp.escape(property);
    final propertyFirst = RegExp(
      '<meta[^>]+(?:property|name)=["\']$escaped["\'][^>]*>',
      caseSensitive: false,
      dotAll: true,
    );
    for (final match in propertyFirst.allMatches(html)) {
      final tag = match.group(0)!;
      final content = RegExp(
        'content=["\']([^"\']+)["\']',
        caseSensitive: false,
      ).firstMatch(tag);
      if (content != null) {
        final value = _decode(content.group(1)!.trim());
        if (value.isNotEmpty) return value;
      }
    }
    final contentFirst = RegExp(
      '<meta[^>]+content=["\']([^"\']+)["\'][^>]*(?:property|name)=["\']$escaped["\']',
      caseSensitive: false,
      dotAll: true,
    );
    final fallback = contentFirst.firstMatch(html);
    if (fallback != null) return _decode(fallback.group(1)!.trim());
    return '';
  }

  static String _titleTag(String html) {
    final match = RegExp(
      '<title[^>]*>([^<]+)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return '';
    return _decode(match.group(1)!.trim());
  }

  static String _decode(String raw) {
    return raw
        .replaceAll('&amp;', '&')
        .replaceAll('&#x2F;', '/')
        .replaceAll('&#47;', '/')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static String _nonEmpty(String value, String fallback) =>
      value.trim().isEmpty ? fallback : value.trim();

  static String _pinId(String pageUrl) {
    final match = RegExp(r'/pin/([A-Za-z0-9_-]+)').firstMatch(pageUrl);
    return match?.group(1) ?? '';
  }
}
