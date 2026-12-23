import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/download_item.dart';
import '../models/search_hit.dart';
import 'terabox_service.dart';

/// Raised for anything the native yt-dlp engine reports.
class EngineException implements Exception {
  EngineException(this.message, {this.code});

  final String message;
  final String? code;

  bool get isCancelled => code == 'CANCELLED';

  @override
  String toString() => message;
}

class EngineStatus {
  const EngineStatus({
    required this.version,
    required this.update,
    this.ready = false,
  });

  final String version;
  final String update;
  final bool ready;
}

class EngineProgress {
  const EngineProgress({
    required this.taskId,
    required this.fraction,
    required this.etaSeconds,
    required this.line,
  });

  final String taskId;

  /// 0..1 for the stream currently being fetched.
  final double fraction;
  final int etaSeconds;
  final String line;
}

/// Thin wrapper around the Kotlin channel that hosts yt-dlp on device.
class YtEngine {
  YtEngine._();

  static final YtEngine instance = YtEngine._();

  static const MethodChannel _channel = MethodChannel('tubegrab/engine');
  static const MethodChannel _browserChannel = MethodChannel('tubegrab/browser');
  static const EventChannel _events = EventChannel('tubegrab/progress');
  static const EventChannel _links = EventChannel('tubegrab/links');

  Stream<EngineProgress>? _progressStream;
  Stream<String>? _sharedLinkStream;
  final StreamController<Map<String, dynamic>> _browserCaptures =
      StreamController<Map<String, dynamic>>.broadcast();
  bool _browserHandlerReady = false;

  /// Links the built-in browser hands to the downloader.
  Stream<Map<String, dynamic>> get browserCaptures => _browserCaptures.stream;

  void _ensureBrowserHandler() {
    if (_browserHandlerReady) return;
    _browserHandlerReady = true;
    _browserChannel.setMethodCallHandler((call) async {
      if (call.method == 'onCaptured' && call.arguments is Map) {
        _browserCaptures.add(
          (call.arguments as Map).cast<String, dynamic>(),
        );
        return true;
      }
      return null;
    });
  }

  /// YouTube links shared into the app while it is already open.
  Stream<String> get sharedLinks {
    return _sharedLinkStream ??= _links.receiveBroadcastStream().map(
          (event) => event is String ? event : '',
        ).where((link) => link.isNotEmpty);
  }

  /// A link that launched the app before any listener was attached.
  Future<String?> takeSharedLink() => _invoke<String>('takeSharedLink');

  /// Opens the built-in browser. Pass [refreshTaskId] to arm a link refresh
  /// for a failed browser download.
  Future<bool> openBrowser({
    String? url,
    String? refreshTaskId,
    String? refreshTitle,
  }) async {
    _ensureBrowserHandler();
    final result = await _invoke<bool>('openBrowser', {
      'url': url,
      'refreshTaskId': refreshTaskId,
      'refreshTitle': refreshTitle,
    });
    return result ?? false;
  }

  /// "wifi", "mobile", "other" or "none".
  Future<String> networkType() async {
    final type = await _invoke<String>('networkType');
    return type ?? 'none';
  }

  /// Publishes subtitle/thumbnail files written next to [path].
  Future<List<DownloadExtra>> saveSiblings(String path) async {
    final raw = await _invoke<List<Object?>>('saveSiblings', {'path': path});
    if (raw == null) return const [];
    return raw
        .whereType<Map>()
        .map((map) => DownloadExtra.fromJson(map.cast<String, dynamic>()))
        .where((extra) => extra.locator.isNotEmpty)
        .toList();
  }

  /// Flat list of playlist entries (id, title, duration, thumbnail).
  Future<List<SearchHit>> playlist(String url, {int limit = 25}) async {
    final raw = await _invoke<String>(
      'playlist',
      {'url': url, 'limit': limit},
      const Duration(seconds: 40),
    );
    if (raw == null || raw.isEmpty) {
      throw EngineException('Playlist tidak mengembalikan data.');
    }
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw EngineException('Format playlist tidak dikenali.');
    }
    final decoded = jsonDecode(raw.substring(start, end + 1));
    if (decoded is! Map) throw EngineException('Format playlist tidak dikenali.');
    final entries = decoded['entries'];
    if (entries is! List) return const [];
    return entries
        .whereType<Map>()
        .map((entry) => SearchHit.fromJson(entry.cast<String, dynamic>()))
        .where((hit) => hit.id.isNotEmpty)
        .toList();
  }

  Stream<EngineProgress> get progress {
    return _progressStream ??= _events.receiveBroadcastStream().map((event) {
      final map = (event as Map).cast<Object?, Object?>();
      return EngineProgress(
        taskId: (map['taskId'] as String?) ?? '',
        fraction: ((map['progress'] as num?)?.toDouble() ?? 0) / 100,
        etaSeconds: (map['eta'] as num?)?.toInt() ?? 0,
        line: (map['line'] as String?) ?? '',
      );
    });
  }

  Future<EngineStatus> init() async {
    _ensureBrowserHandler();
    final result = await _invoke<Map<Object?, Object?>>('init');
    return _status(result);
  }

  Future<EngineStatus> info() async {
    final result = await _invoke<Map<Object?, Object?>>('engineInfo');
    return _status(result);
  }

  Future<EngineStatus> update() async {
    final result = await _invoke<Map<Object?, Object?>>('updateEngine');
    return _status(result);
  }

  EngineStatus _status(Map<Object?, Object?>? map) {
    final version = (map?['version'] as String?) ?? '';
    return EngineStatus(
      version: version,
      update: (map?['update'] as String?) ?? '',
      ready: (map?['ready'] as bool?) ??
          (version.isNotEmpty && version != 'tidak diketahui'),
    );
  }

  Future<String> workDir() async {
    final dir = await _invoke<String>('workDir');
    return dir ?? '';
  }

  /// Reads a link. With [playlist] true, yt-dlp keeps playlist/carousel
  /// results (Instagram carousel and stories, SoundCloud sets, ...).
  Future<Map<String, dynamic>> analyze(String url, {bool playlist = false}) async {
    final raw = await _invoke<String>(
      'analyze',
      {'url': url, 'playlist': playlist},
      const Duration(seconds: 70),
    );
    if (raw == null || raw.isEmpty) {
      throw EngineException('Layanan tidak mengembalikan data untuk tautan ini.');
    }
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw EngineException('Format data tidak dikenali.');
    }
    final decoded = jsonDecode(raw.substring(start, end + 1));
    if (decoded is! Map<String, dynamic>) {
      throw EngineException('Format data tidak dikenali.');
    }
    return decoded;
  }

  /// Searches YouTube by title through `ytsearch`, without downloading.
  Future<List<SearchHit>> search(String query, {int limit = 15}) async {
    final raw = await _invoke<String>(
      'search',
      {'query': query, 'limit': limit},
      const Duration(seconds: 35),
    );
    if (raw == null || raw.isEmpty) {
      throw EngineException('Pencarian tidak mengembalikan hasil.');
    }
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw EngineException('Format hasil pencarian tidak dikenali.');
    }
    final decoded = jsonDecode(raw.substring(start, end + 1));
    if (decoded is! Map) {
      throw EngineException('Format hasil pencarian tidak dikenali.');
    }
    final entries = decoded['entries'];
    if (entries is! List) return const [];
    return entries
        .whereType<Map>()
        .map((entry) => SearchHit.fromJson(entry.cast<String, dynamic>()))
        .where((hit) => hit.id.isNotEmpty)
        .toList();
  }

  Future<String> download({
    required String url,
    required List<String> args,
    required String taskId,
    String? template,
  }) async {
    final path = await _invoke<String>('download', {
      'url': url,
      'args': args,
      'taskId': taskId,
      'template': template ?? '%(title).100B [%(id)s].%(ext)s',
    });
    if (path == null || path.isEmpty) {
      throw EngineException('Unduhan selesai tanpa menghasilkan berkas.');
    }
    return path;
  }

  Future<bool> cancel(String taskId) async {
    final result = await _invoke<bool>('cancel', {'taskId': taskId});
    return result ?? false;
  }

  Future<int> fileSize(String path) async {
    final size = await _invoke<int>('fileSize', {'path': path});
    return size ?? 0;
  }

  /// Saves a post caption/description as `<title> caption.txt` in Download.
  Future<String> saveCaption({required String title, required String content}) async {
    Future<String?> invoke() => _invoke<String>('saveCaption', {
          'title': title,
          'content': content,
        });
    try {
      final result = await invoke();
      if (result == null || result.isEmpty) {
        throw EngineException('Gagal menyimpan caption.');
      }
      return result;
    } on EngineException catch (error) {
      if (error.code == 'PERMISSION_REQUIRED') {
        final granted = await requestStoragePermission();
        if (granted) {
          final result = await invoke();
          if (result != null && result.isNotEmpty) return result;
        }
      }
      rethrow;
    }
  }

  Future<String> saveToDownloads({
    required String path,
    required String name,
    required String mime,
  }) async {
    final result = await _invoke<String>('saveToDownloads', {
      'path': path,
      'name': name,
      'mime': mime,
    });
    if (result == null || result.isEmpty) {
      throw EngineException('Gagal menyimpan berkas ke folder Download.');
    }
    return result;
  }

  Future<bool> requestStoragePermission() async {
    final result = await _invoke<bool>('requestStoragePermission');
    return result ?? false;
  }

  Future<void> open(String locator, String mime) async {
    await _invoke<bool>('openFile', {'locator': locator, 'mime': mime});
  }

  Future<void> share(String locator, String mime) async {
    await _invoke<bool>('shareFile', {'locator': locator, 'mime': mime});
  }

  Future<bool> delete(String locator) async {
    final result = await _invoke<bool>('deleteFile', {'locator': locator});
    return result ?? false;
  }

  Future<Map<String, dynamic>> cookiesStatus() async {
    final result = await _invoke<Map<Object?, Object?>>('cookiesStatus');
    return (result ?? const {}).cast<String, dynamic>();
  }

  Future<String?> saveCookies(String content) async {
    return _invoke<String>('saveCookies', {'content': content});
  }

  Future<bool> clearCookies() async {
    final result = await _invoke<bool>('clearCookies');
    return result ?? false;
  }

  /// Opens the system file picker and imports a Netscape cookies.txt file.
  /// Returns the stored path, or null if the user cancelled.
  Future<String?> pickCookiesFile() async {
    return _invoke<String>('pickCookiesFile');
  }

  // ---------------------------------------------------------------- terabox

  /// Reads a TeraBox share link into its file list. Works with or without a
  /// TeraBox cookie; the original file link is only present with a cookie.
  Future<TeraboxShare> teraboxResolve(String url) async {
    final raw = await _invoke<String>(
      'teraboxResolve',
      {'url': url},
      const Duration(seconds: 75),
    );
    if (raw == null || raw.isEmpty) {
      throw const TeraboxException('TeraBox tidak mengembalikan data untuk tautan ini.');
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const TeraboxException('Format data TeraBox tidak dikenali.');
      }
      final map = decoded.cast<String, dynamic>();
      final rawFiles = (map['files'] as List?) ?? const [];
      return TeraboxShare(
        title: (map['title'] as String?) ?? 'Berbagi TeraBox',
        hasCookie: map['hasCookie'] == true,
        folderCount: (map['folderCount'] as num?)?.toInt() ?? 0,
        files: rawFiles
            .whereType<Map>()
            .map((entry) => TeraboxFile.fromJson(entry.cast<String, dynamic>()))
            .toList(),
      );
    } on TeraboxException {
      rethrow;
    } catch (_) {
      throw const TeraboxException('Format data TeraBox tidak dikenali.');
    }
  }

  Future<bool> teraboxHasCookie() async {
    try {
      final result = await _invoke<Map<Object?, Object?>>('teraboxCookieStatus');
      return result?['hasCookie'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> saveTeraboxCookie(String content) async {
    final result = await _invoke<Map<Object?, Object?>>(
      'saveTeraboxCookie',
      {'content': content},
    );
    return result?['hasCookie'] == true;
  }

  Future<bool> clearTeraboxCookie() async {
    final result = await _invoke<Map<Object?, Object?>>('clearTeraboxCookie');
    return result?['hasCookie'] == true;
  }

  /// Checks the stored cookies for format, login cookie and expiry.
  Future<Map<String, dynamic>> testCookies() async {
    final result = await _invoke<Map<Object?, Object?>>('testCookies');
    return (result ?? const {}).cast<String, dynamic>();
  }

  /// Reads the photo slides of an Instagram post (needs Instagram cookies).
  /// Returns the raw JSON produced by the native resolver.
  Future<String> instagramPhotos(String url) async {
    final raw = await _invoke<String>(
      'instagramPhotos',
      {'url': url},
      const Duration(seconds: 50),
    );
    if (raw == null || raw.isEmpty) {
      throw EngineException('Instagram tidak mengembalikan foto untuk tautan ini.');
    }
    return raw;
  }

  // --------------------------------------------------------------- storage

  /// Current output folder: `{custom: bool, label: String}`.
  Future<Map<String, dynamic>> destinationFolder() async {
    try {
      final result = await _invoke<Map<Object?, Object?>>('destinationFolder');
      return (result ?? const {}).cast<String, dynamic>();
    } catch (_) {
      return const {'custom': false, 'label': 'Download / YtubeDownloader'};
    }
  }

  /// Opens the system folder picker. Returns null when the user cancels.
  Future<Map<String, dynamic>?> pickDownloadFolder() async {
    final result = await _invoke<Map<Object?, Object?>>('pickDownloadFolder');
    if (result == null) return null;
    return result.cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> resetDownloadFolder() async {
    final result = await _invoke<Map<Object?, Object?>>('resetDownloadFolder');
    return (result ?? const {}).cast<String, dynamic>();
  }

  // ----------------------------------------------------------- notifications

  /// Posts a "download finished" or "download failed" notice with Buka/Bagikan
  /// actions when the download succeeds.
  Future<void> notifyDownloadResult({
    required String taskId,
    required String title,
    required bool success,
    String? locator,
    String? mime,
    String? error,
  }) async {
    try {
      await _invoke<bool>('notifyDownloadResult', {
        'taskId': taskId,
        'title': title,
        'success': success,
        'locator': locator,
        'mime': mime,
        'error': error,
      });
    } catch (_) {
      // A missing notification is not worth failing a finished download.
    }
  }

  Future<T?> _invoke<T>(
    String method, [
    Map<String, dynamic>? args,
    Duration? timeout,
  ]) async {
    try {
      final future = _channel.invokeMethod<T>(method, args);
      if (timeout == null) return await future;
      return await future.timeout(timeout);
    } on TimeoutException {
      throw EngineException(
        'Server tidak menjawab tepat waktu. Periksa koneksi lalu coba lagi.',
        code: 'TIMEOUT',
      );
    } on PlatformException catch (error) {
      throw EngineException(
        error.message ?? 'Mesin unduhan gagal memproses permintaan.',
        code: error.code,
      );
    } on MissingPluginException {
      throw EngineException(
        'Mesin unduhan hanya tersedia di Android.',
        code: 'UNSUPPORTED',
      );
    }
  }
}
