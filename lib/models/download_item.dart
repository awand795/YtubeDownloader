import '../core/engine_activity.dart';
import 'download_options.dart';

enum TaskStatus {
  queued,
  waitingWifi,
  preparing,
  refreshing,
  downloading,
  processing,
  saving,
  paused,
  done,
  failed,
  canceled,
}

/// One download request: where it comes from and which format to use.
class DownloadJob {
  DownloadJob({
    required this.url,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.duration,
    required this.option,
    this.outputTemplate,
    this.refreshUrl,
    this.teraboxFileId,
    this.playlistIndex,
    this.captured = false,
  });

  /// The URL handed to yt-dlp. For TeraBox this is the temporary file link
  /// (`dlink`) and is replaced whenever the link is refreshed.
  String url;
  final String title;
  final String uploader;
  final String thumbnail;
  final Duration? duration;

  /// Chosen format. Replaced with an equivalent fresh option after a refresh.
  DownloadOption option;

  /// Fixed output filename template. Keeping it stable lets yt-dlp carry on
  /// from the `.part` file that an earlier session left behind.
  final String? outputTemplate;

  /// Original page / share link that can be analysed again for a fresh URL.
  final String? refreshUrl;

  /// TeraBox file id, used to find the same file after re-reading the share.
  final String? teraboxFileId;

  /// 1-based slide index when this job downloads one entry of a multi-item
  /// post (Instagram carousel/story, SoundCloud set, ...).
  final int? playlistIndex;

  /// True when the link came from the built-in browser. A failed link is
  /// refreshed by capturing the media again from its source page.
  final bool captured;

  bool get canRefresh => refreshUrl != null && refreshUrl!.isNotEmpty;

  bool get isTerabox => teraboxFileId != null;

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        'uploader': uploader,
        'thumbnail': thumbnail,
        'duration': duration?.inSeconds,
        'option': option.toJson(),
        'outputTemplate': outputTemplate,
        'refreshUrl': refreshUrl,
        'teraboxFileId': teraboxFileId,
        'playlistIndex': playlistIndex,
        'captured': captured,
      };

  factory DownloadJob.fromJson(Map<String, dynamic> json) {
    final rawOption = json['option'];
    return DownloadJob(
      url: (json['url'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Video',
      uploader: (json['uploader'] as String?) ?? '',
      thumbnail: (json['thumbnail'] as String?) ?? '',
      duration: (json['duration'] as num?) == null
          ? null
          : Duration(seconds: (json['duration'] as num).toInt()),
      option: DownloadOption.fromJson(
        rawOption is Map ? rawOption.cast<String, dynamic>() : const {},
      ),
      outputTemplate: json['outputTemplate'] as String?,
      refreshUrl: json['refreshUrl'] as String?,
      teraboxFileId: json['teraboxFileId'] as String?,
      playlistIndex: (json['playlistIndex'] as num?)?.toInt(),
      captured: json['captured'] == true,
    );
  }
}

/// A download that is running, queued, paused or just finished.
class DownloadTask {
  DownloadTask({
    required this.id,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.label,
    required this.kind,
    required this.merge,
    required this.mime,
    required this.duration,
    required this.url,
  });

  final String id;
  final String title;
  final String uploader;
  final String thumbnail;
  final String label;
  final DownloadKind kind;
  final bool merge;
  final String mime;
  final Duration? duration;
  final String url;

  TaskStatus status = TaskStatus.queued;
  double fraction = 0;
  int etaSeconds = 0;
  double? speedBytesPerSecond;
  int? downloadedBytes;
  int? totalBytes;
  int bytes = 0;
  String? lastLine;
  final DateTime startedAt = DateTime.now();
  String? error;
  String? locator;
  int phase = 1;
  int attempt = 0;

  bool get isFinished =>
      status == TaskStatus.done ||
      status == TaskStatus.failed ||
      status == TaskStatus.canceled;

  bool get isWaiting =>
      status == TaskStatus.queued || status == TaskStatus.waitingWifi;

  bool get isPaused => status == TaskStatus.paused;

  /// Snapshot stored with the pending queue so a paused download survives an
  /// app restart and can be resumed days later.
  Map<String, dynamic> toPendingJson() => {
        'id': id,
        'title': title,
        'uploader': uploader,
        'thumbnail': thumbnail,
        'label': label,
        'kind': kind.name,
        'merge': merge,
        'mime': mime,
        'duration': duration?.inSeconds,
        'url': url,
        'fraction': fraction,
        'phase': phase,
        'downloadedBytes': downloadedBytes,
        'totalBytes': totalBytes,
      };

  /// Restores a task from disk. Restored tasks always wait as paused so the
  /// user decides when to continue.
  factory DownloadTask.fromPendingJson(Map<String, dynamic> json) {
    DownloadKind kind = DownloadKind.videoAudio;
    for (final value in DownloadKind.values) {
      if (value.name == json['kind']) kind = value;
    }
    final task = DownloadTask(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Video',
      uploader: (json['uploader'] as String?) ?? '',
      thumbnail: (json['thumbnail'] as String?) ?? '',
      label: (json['label'] as String?) ?? '',
      kind: kind,
      merge: json['merge'] == true,
      mime: (json['mime'] as String?) ?? '*/*',
      duration: (json['duration'] as num?) == null
          ? null
          : Duration(seconds: (json['duration'] as num).toInt()),
      url: (json['url'] as String?) ?? '',
    );
    task
      ..status = TaskStatus.paused
      ..fraction = ((json['fraction'] as num?) ?? 0).toDouble().clamp(0, 1)
      ..phase = (json['phase'] as num?)?.toInt() ?? 1
      ..downloadedBytes = (json['downloadedBytes'] as num?)?.toInt()
      ..totalBytes = (json['totalBytes'] as num?)?.toInt();
    return task;
  }

  /// Two-stream downloads are counted as video (first half) + audio (second).
  double get overallProgress {
    if (status == TaskStatus.done) return 1;
    if (!merge) return fraction.clamp(0, 1);
    final value = ((phase - 1) + fraction.clamp(0, 1)) / 2;
    return value.clamp(0, 1);
  }

  /// Human readable description of the current yt-dlp activity, e.g.
  /// "Menggabungkan video dan audio…". Null once nothing useful is known.
  String? get activity {
    final line = lastLine;
    if (line == null) return null;
    return describeEngineLine(line);
  }

  String get statusLabel {
    switch (status) {
      case TaskStatus.queued:
        return 'Menunggu giliran…';
      case TaskStatus.waitingWifi:
        return 'Menunggu Wi-Fi…';
      case TaskStatus.preparing:
        return 'Menyiapkan unduhan…';
      case TaskStatus.refreshing:
        return 'Memperbarui tautan unduhan…';
      case TaskStatus.downloading:
        if (kind == DownloadKind.audioOnly) return 'Mengunduh audio…';
        if (kind == DownloadKind.file) return 'Mengunduh berkas…';
        if (merge && phase >= 2) return 'Mengunduh audio…';
        return 'Mengunduh video…';
      case TaskStatus.processing:
        if (kind == DownloadKind.audioOnly) return 'Mengekstrak audio…';
        if (merge) return 'Menggabungkan video & audio…';
        if (kind == DownloadKind.file) return 'Merapikan berkas…';
        return 'Memproses video…';
      case TaskStatus.saving:
        return 'Menyimpan ke folder Download…';
      case TaskStatus.paused:
        if (error != null && error!.isNotEmpty) return error!;
        final percent = (overallProgress * 100).round();
        return percent > 0 && percent < 100
            ? 'Dijeda di $percent% · lanjutkan kapan saja'
            : 'Dijeda · lanjutkan kapan saja';
      case TaskStatus.done:
        return locator != null && locator!.startsWith('content://')
            ? 'Tersimpan di folder tujuan'
            : 'Tersimpan di penyimpanan aplikasi';
      case TaskStatus.failed:
        return error ?? 'Unduhan gagal';
      case TaskStatus.canceled:
        return 'Unduhan dibatalkan';
    }
  }
}

/// A subtitle or thumbnail published next to the media file.
class DownloadExtra {
  const DownloadExtra({required this.name, required this.locator, required this.mime});

  final String name;
  final String locator;
  final String mime;

  bool get isSubtitle {
    final lower = name.toLowerCase();
    return lower.endsWith('.srt') || lower.endsWith('.vtt') || lower.endsWith('.ass');
  }

  String get label => isSubtitle ? 'SRT' : 'Thumbnail';

  Map<String, dynamic> toJson() => {'name': name, 'locator': locator, 'mime': mime};

  factory DownloadExtra.fromJson(Map<String, dynamic> json) => DownloadExtra(
        name: (json['name'] as String?) ?? 'berkas',
        locator: (json['locator'] as String?) ?? '',
        mime: (json['mime'] as String?) ?? '*/*',
      );
}

/// A finished download, persisted so it is still listed after a restart.
class HistoryItem {
  const HistoryItem({
    required this.id,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.label,
    required this.locator,
    required this.mime,
    required this.bytes,
    required this.savedAt,
    required this.duration,
    required this.kind,
    this.extras = const [],
  });

  final String id;
  final String title;
  final String uploader;
  final String thumbnail;
  final String label;
  final String locator;
  final String mime;
  final int bytes;
  final DateTime savedAt;
  final Duration? duration;
  final DownloadKind kind;
  final List<DownloadExtra> extras;

  bool get inPublicDownloads =>
      locator.startsWith('content://') || locator.contains('/Download/');

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'uploader': uploader,
        'thumbnail': thumbnail,
        'label': label,
        'locator': locator,
        'mime': mime,
        'bytes': bytes,
        'savedAt': savedAt.toIso8601String(),
        'duration': duration?.inSeconds,
        'kind': kind.name,
        'extras': extras.map((extra) => extra.toJson()).toList(),
      };

  factory HistoryItem.fromJson(Map<String, dynamic> json) {
    final mime = (json['mime'] as String?) ?? '*/*';
    final rawExtras = json['extras'];
    return HistoryItem(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Video',
      uploader: (json['uploader'] as String?) ?? '',
      thumbnail: (json['thumbnail'] as String?) ?? '',
      label: (json['label'] as String?) ?? '',
      locator: (json['locator'] as String?) ?? '',
      mime: mime,
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      savedAt: DateTime.tryParse((json['savedAt'] as String?) ?? '') ?? DateTime.now(),
      duration: (json['duration'] as num?) == null
          ? null
          : Duration(seconds: (json['duration'] as num).toInt()),
      // Entries written before the kind was stored fall back to the mime type.
      kind: _parseKind(json['kind'], mime),
      extras: rawExtras is List
          ? rawExtras
              .whereType<Map>()
              .map((map) => DownloadExtra.fromJson(map.cast<String, dynamic>()))
              .where((extra) => extra.locator.isNotEmpty)
              .toList()
          : const [],
    );
  }

  static DownloadKind _parseKind(Object? raw, String mime) {
    for (final kind in DownloadKind.values) {
      if (kind.name == raw) return kind;
    }
    if (mime.startsWith('audio')) return DownloadKind.audioOnly;
    if (mime.startsWith('video') || mime == '*/*') return DownloadKind.videoAudio;
    return DownloadKind.file;
  }
}
