/// A file inside a TeraBox share link, resolved by the native engine.
class TeraboxFile {
  const TeraboxFile({
    required this.fsId,
    required this.name,
    required this.path,
    required this.size,
    required this.category,
    required this.thumb,
    required this.dlink,
    required this.streamUrl,
    required this.duration,
    required this.width,
    required this.height,
    required this.headers,
  });

  final String fsId;
  final String name;
  final String path;
  final int size;

  /// TeraBox category: 1 video, 2 audio, 3 image, 4 document, 5 app, 6 other.
  final String category;
  final String thumb;

  /// Original file URL. Only present when a TeraBox cookie is configured.
  final String dlink;

  /// Signed 30-second preview playlist for videos (works without login).
  final String streamUrl;

  final int? duration;
  final int? width;
  final int? height;
  final Map<String, String> headers;

  bool get hasDirectLink => dlink.isNotEmpty;

  bool get isVideo {
    if (category == '1') return true;
    final lower = name.toLowerCase();
    return const ['.mp4', '.mkv', '.mov', '.webm', '.avi', '.m4v', '.flv', '.ts', '.3gp']
        .any(lower.endsWith);
  }

  bool get isAudio {
    if (category == '2') return true;
    final lower = name.toLowerCase();
    return const ['.mp3', '.m4a', '.aac', '.wav', '.flac', '.ogg', '.opus']
        .any(lower.endsWith);
  }

  bool get canPreview => isVideo && (streamUrl.isNotEmpty || hasDirectLink);

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  String get mime {
    switch (extension) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mkv':
        return 'video/x-matroska';
      case 'webm':
        return 'video/webm';
      case 'mov':
        return 'video/quicktime';
      case 'avi':
        return 'video/x-msvideo';
      case 'ts':
        return 'video/mp2t';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      case 'aac':
        return 'audio/aac';
      case 'wav':
        return 'audio/wav';
      case 'flac':
        return 'audio/flac';
      case 'ogg':
      case 'opus':
        return 'audio/ogg';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'pdf':
        return 'application/pdf';
      case 'zip':
        return 'application/zip';
      case 'rar':
        return 'application/vnd.rar';
      case '7z':
        return 'application/x-7z-compressed';
      case 'apk':
        return 'application/vnd.android.package-archive';
      case 'txt':
        return 'text/plain';
      default:
        return '*/*';
    }
  }

  factory TeraboxFile.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    return TeraboxFile(
      fsId: (json['fsId'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Berkas',
      path: (json['path'] as String?) ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      category: (json['category'] as String?) ?? '6',
      thumb: (json['thumb'] as String?) ?? '',
      dlink: (json['dlink'] as String?) ?? '',
      streamUrl: (json['streamUrl'] as String?) ?? '',
      duration: (json['duration'] as num?)?.toInt(),
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      headers: rawHeaders is Map
          ? rawHeaders.map((key, value) => MapEntry(key.toString(), value.toString()))
          : const {},
    );
  }
}

/// The result of resolving one TeraBox share link.
class TeraboxShare {
  const TeraboxShare({
    required this.title,
    required this.files,
    required this.hasCookie,
    required this.folderCount,
  });

  final String title;
  final List<TeraboxFile> files;
  final bool hasCookie;
  final int folderCount;

  bool get isEmpty => files.isEmpty;
}

class TeraboxException implements Exception {
  const TeraboxException(this.message);

  final String message;

  @override
  String toString() => message;
}
