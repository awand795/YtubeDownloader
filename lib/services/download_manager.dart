import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_settings.dart';
import '../core/download_stats.dart';
import '../core/link_parser.dart';
import '../models/download_item.dart';
import '../models/download_options.dart';
import '../models/video_info.dart';
import 'engine.dart';
import 'terabox_service.dart';
import 'tiktok_resolver.dart';

/// Owns the download queue (one task at a time, the rest waits), pause/resume,
/// and the persisted history list.
class DownloadManager extends ChangeNotifier {
  DownloadManager._();

  static final DownloadManager instance = DownloadManager._();

  static const _historyKey = 'history_v1';
  static const _pendingKey = 'pending_v1';

  final List<DownloadTask> _waiting = [];
  final List<DownloadTask> _paused = [];

  /// URL + chosen format per task id, needed to resume a paused download.
  final Map<String, DownloadJob> _jobs = {};

  DownloadTask? _active;
  List<HistoryItem> _history = const [];
  StreamSubscription<EngineProgress>? _subscription;
  Timer? _wifiTimer;
  bool _loaded = false;
  bool _pumping = false;
  int _sequence = 0;

  DownloadTask? get active => _active;
  List<DownloadTask> get waiting => List.unmodifiable(_waiting);
  List<DownloadTask> get pausedTasks => List.unmodifiable(_paused);

  /// Paused first, then the tasks still waiting for their turn.
  List<DownloadTask> get queue => List.unmodifiable([..._paused, ..._waiting]);

  List<HistoryItem> get history => _history;

  bool get isBusy => _active != null && !_active!.isFinished;
  bool get hasWork => isBusy || _waiting.isNotEmpty || _paused.isNotEmpty;
  int get pendingCount => _waiting.length + _paused.length;
  bool get isWaitingForWifi =>
      _waiting.isNotEmpty && _waiting.first.status == TaskStatus.waitingWifi;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    _subscription ??= YtEngine.instance.progress.listen(_onProgress);

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _history = decoded
              .whereType<Map>()
              .map((map) => HistoryItem.fromJson(map.cast<String, dynamic>()))
              .where((item) => item.locator.isNotEmpty)
              .toList();
        }
      } catch (_) {
        // Corrupted history should never block the app.
      }
    }

    // Restore unfinished downloads as paused. Their .part files are still in
    // the work folder, so they can be continued days later.
    final rawPending = prefs.getString(_pendingKey);
    if (rawPending != null) {
      try {
        final decoded = jsonDecode(rawPending);
        if (decoded is List) {
          for (final entry in decoded.whereType<Map>()) {
            final map = entry.cast<String, dynamic>();
            final taskMap = map['task'];
            final jobMap = map['job'];
            if (taskMap is! Map || jobMap is! Map) continue;
            final task = DownloadTask.fromPendingJson(taskMap.cast<String, dynamic>());
            final job = DownloadJob.fromJson(jobMap.cast<String, dynamic>());
            if (task.id.isEmpty || job.url.isEmpty || _jobs.containsKey(task.id)) continue;
            _jobs[task.id] = job;
            _paused.add(task);
          }
        }
      } catch (_) {
        // A corrupted queue must not block history from loading.
      }
    }
    if (_history.isNotEmpty || _paused.isNotEmpty) notifyListeners();
  }

  void _onProgress(EngineProgress event) {
    final task = _active;
    if (task == null || task.id != event.taskId) return;
    if (task.status == TaskStatus.paused || task.isFinished) return;

    if (task.merge && event.fraction + 0.05 < task.fraction && task.phase == 1) {
      task.phase = 2;
      // The audio stream is a new download: do not show the video's totals.
      task.speedBytesPerSecond = null;
      task.downloadedBytes = null;
      task.totalBytes = null;
    }
    task.fraction = event.fraction.clamp(0, 1);
    task.etaSeconds = event.etaSeconds;
    if (event.line.trim().isNotEmpty) {
      task.lastLine = event.line.trim();
      final stats = parseDownloadStats(event.line);
      if (stats != null) {
        task.speedBytesPerSecond = stats.speedBytesPerSecond;
        task.downloadedBytes = stats.downloadedBytes;
        task.totalBytes = stats.totalBytes;
      }
    }
    if (task.status != TaskStatus.saving && task.status != TaskStatus.done) {
      // Zero progress before the first byte keeps the card in "preparing";
      // it must never fall back to preparing once data has arrived.
      if (task.fraction > 0) {
        task.status = task.fraction >= 0.999
            ? TaskStatus.processing
            : TaskStatus.downloading;
      }
    }
    notifyListeners();
  }

  Future<void> start({
    required VideoInfo info,
    required DownloadOption option,
  }) {
    return enqueue(
      DownloadJob(
        url: info.directUrl ?? info.url,
        title: info.title,
        uploader: info.uploader,
        thumbnail: info.thumbnail,
        duration: info.duration,
        option: option,
        outputTemplate: option.outputTemplate ?? _stableTemplate(info),
        refreshUrl: info.url,
      ),
    );
  }

  /// Fixes the title part of the filename at selection time so a download
  /// continued days later still maps to the same `.part` file even when the
  /// service changes the title text.
  String _stableTemplate(VideoInfo info) {
    var title = info.title
        .replaceAll('%', '%%')
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.length > 90) title = title.substring(0, 90).trim();
    if (title.isEmpty) title = 'video';
    final id = info.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return id.isEmpty ? '$title.%(ext)s' : '$title [$id].%(ext)s';
  }

  Future<void> enqueue(DownloadJob job) => enqueueAll([job]);

  /// Adds every job to the queue and starts working through it.
  Future<void> enqueueAll(List<DownloadJob> jobs) async {
    if (jobs.isEmpty) return;
    for (final job in jobs) {
      final task = DownloadTask(
        id: 'tg-${DateTime.now().microsecondsSinceEpoch}-${_sequence++}',
        title: job.title,
        uploader: job.uploader,
        thumbnail: job.thumbnail,
        label: '${job.option.title} · ${job.option.container}',
        kind: job.option.kind,
        merge: job.option.merge,
        mime: job.option.mime,
        duration: job.duration,
        url: job.url,
      );
      _jobs[task.id] = job;
      _waiting.add(task);
    }
    await _persistPending();
    notifyListeners();
    unawaited(_pump());
  }

  /// Runs queued tasks one after another. Never leaves a timer running when the
  /// queue is empty, so an idle app does no background work.
  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (true) {
        if (_active != null && !_active!.isFinished) return;
        if (_waiting.isEmpty) {
          _stopWifiWatcher();
          return;
        }
        if (_active?.isFinished == true) _active = null;

        if (AppSettings.instance.wifiOnly && await _shouldWaitForWifi()) {
          final head = _waiting.first;
          if (head.status != TaskStatus.waitingWifi) {
            head.status = TaskStatus.waitingWifi;
            _startWifiWatcher();
            notifyListeners();
          }
          return;
        }

        final task = _waiting.removeAt(0);
        if (task.status == TaskStatus.waitingWifi) task.status = TaskStatus.queued;
        _active = task;
        notifyListeners();
        await _run(task);

        if (_active != task) {
          // Paused, cancelled or replaced while running: continue with the rest.
          continue;
        }
        if (task.status == TaskStatus.done && _waiting.isNotEmpty) {
          _active = null;
          continue;
        }
        // A finished or failed task stays on screen until it is dismissed.
        return;
      }
    } finally {
      _pumping = false;
    }
  }

  /// True when "Wi-Fi only" should hold the queue back: mobile data or no
  /// connection at all.
  Future<bool> _shouldWaitForWifi() async {
    try {
      final type = await YtEngine.instance.networkType();
      return type != 'wifi' && type != 'other';
    } catch (_) {
      // Cannot tell: do not block the download.
      return false;
    }
  }

  Future<void> _run(DownloadTask task) async {
    final job = _jobs[task.id];
    if (job == null) return;

    task
      ..status = TaskStatus.preparing
      ..phase = 1
      ..fraction = 0
      ..etaSeconds = 0
      ..speedBytesPerSecond = null
      ..downloadedBytes = null
      ..totalBytes = null
      ..lastLine = null
      ..error = null
      ..attempt = 0;
    notifyListeners();

    try {
      await YtEngine.instance.init();
      final path = await _downloadWithRetry(task, job);

      task.status = TaskStatus.saving;
      notifyListeners();

      final extras = _sidecarsEnabled(job.option)
          ? await YtEngine.instance.saveSiblings(path)
          : const <DownloadExtra>[];
      final bytes = await YtEngine.instance.fileSize(path);
      final locator = await _publish(path, job.option);

      task
        ..locator = locator
        ..bytes = bytes > 0 ? bytes : (job.option.bytes ?? 0)
        ..fraction = 1
        ..status = TaskStatus.done;

      _history = [
        HistoryItem(
          id: task.id,
          title: job.title,
          uploader: job.uploader,
          thumbnail: job.thumbnail,
          label: task.label,
          locator: locator,
          mime: job.option.mime,
          bytes: task.bytes,
          savedAt: DateTime.now(),
          duration: job.duration,
          kind: job.option.kind,
          extras: extras,
        ),
        ..._history,
      ];
      _jobs.remove(task.id);
      await _persist();
    } on EngineException catch (error) {
      if (task.status == TaskStatus.paused) return;
      if (error.code == 'PAUSED') {
        // Paused from the notification while the app was in the background.
        task.status = TaskStatus.paused;
        if (!_paused.contains(task)) _paused.add(task);
        if (identical(_active, task)) _active = null;
        await _persistPending();
        notifyListeners();
        return;
      }
      if (task.status == TaskStatus.canceled || error.isCancelled) {
        task
          ..status = TaskStatus.canceled
          ..error = null;
        _jobs.remove(task.id);
      } else {
        // Keep the job and its partial file. The task waits in the queue with
        // its error; tapping "Coba lagi" refreshes the link and continues
        // from the last downloaded byte.
        task
          ..error = _friendlyError(error)
          ..status = TaskStatus.paused;
        if (identical(_active, task)) _active = null;
        if (!_paused.contains(task)) _paused.add(task);
      }
      await _persistPending();
    } catch (error) {
      if (task.status == TaskStatus.paused) return;
      task
        ..error = error.toString()
        ..status = TaskStatus.paused;
      if (identical(_active, task)) _active = null;
      if (!_paused.contains(task)) _paused.add(task);
      await _persistPending();
    }
    notifyListeners();
  }

  static bool _looksExpired(String lower) =>
      lower.contains('403') ||
      lower.contains('forbidden') ||
      lower.contains('404') ||
      lower.contains('410') ||
      lower.contains('expired') ||
      lower.contains('unable to extract') ||
      lower.contains('unable to download webpage') ||
      lower.contains('page needs to be reloaded') ||
      lower.contains('unexpected response') ||
      lower.contains('requested format is not available');

  static bool _looksTransient(String lower) =>
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('connection') ||
      lower.contains('reset') ||
      lower.contains('429') ||
      lower.contains('http error 5') ||
      lower.contains('temporarily unavailable');

  /// Retries transient network failures, renews an expired link and refreshes
  /// a stale yt-dlp once. yt-dlp keeps its `.part` file, so every retry
  /// continues from the last downloaded byte instead of starting over.
  Future<String> _downloadWithRetry(DownloadTask task, DownloadJob job) async {
    var refreshedEngine = false;
    var refreshedLink = false;
    var transientRetries = 0;
    while (true) {
      if (task.status == TaskStatus.paused) {
        throw EngineException('Unduhan dijeda', code: 'PAUSED');
      }
      if (task.status == TaskStatus.canceled) {
        throw EngineException('Unduhan dibatalkan', code: 'CANCELLED');
      }
      final args = [...job.option.args, ..._sidecarArgs(job.option)];
      try {
        return await YtEngine.instance.download(
          url: job.url,
          args: args,
          taskId: task.id,
          template: job.outputTemplate,
        );
      } on EngineException catch (error) {
        if (task.status == TaskStatus.paused ||
            task.status == TaskStatus.canceled ||
            error.isCancelled) {
          rethrow;
        }
        final lower = error.message.toLowerCase();
        final expired = _looksExpired(lower);
        final transient = _looksTransient(lower);

        // 1. Renew the link (TeraBox dlink or a fresh analysis for yt-dlp).
        if (expired && !refreshedLink && job.canRefresh) {
          refreshedLink = true;
          task
            ..attempt += 1
            ..status = TaskStatus.refreshing;
          notifyListeners();
          try {
            await _refreshJob(job);
          } on EngineException catch (refreshError) {
            final refreshLower = refreshError.message.toLowerCase();
            if (_looksExpired(refreshLower) && !refreshedEngine) {
              refreshedEngine = true;
              try {
                await YtEngine.instance.update();
              } catch (_) {}
              refreshedLink = false;
              if (task.status == TaskStatus.paused) {
                throw EngineException('Unduhan dijeda', code: 'PAUSED');
              }
              task
                ..attempt += 1
                ..status = TaskStatus.preparing;
              notifyListeners();
              continue;
            }
            rethrow;
          }
          if (task.status == TaskStatus.paused) {
            throw EngineException('Unduhan dijeda', code: 'PAUSED');
          }
          if (task.status == TaskStatus.canceled) {
            throw EngineException('Unduhan dibatalkan', code: 'CANCELLED');
          }
          task
            ..attempt += 1
            ..status = TaskStatus.preparing;
          notifyListeners();
          continue;
        }

        // 2. A stale yt-dlp is the other common reason a link stops working.
        if (expired && !refreshedEngine) {
          refreshedEngine = true;
          task
            ..attempt += 1
            ..status = TaskStatus.refreshing;
          notifyListeners();
          try {
            await YtEngine.instance.update();
          } catch (_) {
            // A fallback engine may still work; the retry will tell.
          }
          if (task.status == TaskStatus.paused) {
            throw EngineException('Unduhan dijeda', code: 'PAUSED');
          }
          if (task.status == TaskStatus.canceled) {
            throw EngineException('Unduhan dibatalkan', code: 'CANCELLED');
          }
          task
            ..attempt += 1
            ..status = TaskStatus.preparing;
          notifyListeners();
          continue;
        }

        // 3. Short network hiccups: retry with backoff.
        if (transient && transientRetries < 2) {
          transientRetries += 1;
          task.attempt += 1;
          notifyListeners();
          await Future<void>.delayed(Duration(seconds: 2 * transientRetries));
          continue;
        }
        rethrow;
      }
    }
  }

  /// Gets a fresh download URL for the same media without touching the
  /// partial file. TeraBox shares are re-read for a new signed dlink; yt-dlp
  /// links are analysed again so the format selector uses fresh streams.
  Future<void> _refreshJob(DownloadJob job) async {
    if (job.isTerabox) {
      final shareUrl = job.refreshUrl;
      if (shareUrl == null || shareUrl.isEmpty) {
        throw EngineException(
          'Tautan sumber TeraBox tidak tersimpan. Unduh ulang dari tautan berbagi.',
          code: 'NO_SOURCE',
        );
      }
      final share = await YtEngine.instance.teraboxResolve(shareUrl);
      TeraboxFile? match;
      for (final file in share.files) {
        if (file.fsId == job.teraboxFileId) {
          match = file;
          break;
        }
      }
      if (match == null) {
        for (final file in share.files) {
          if (file.name == job.title) {
            match = file;
            break;
          }
        }
      }
      final file = match;
      if (file == null) {
        throw EngineException(
          'Berkas "${job.title}" sudah tidak ada di tautan TeraBox. Batalkan lalu pilih file lain.',
          code: 'NOT_FOUND',
        );
      }
      if (!file.hasDirectLink) {
        throw EngineException(
          'Tautan TeraBox perlu diperbarui, tetapi cookies TeraBox belum diatur atau sudah kedaluwarsa. '
          'Buka Pengaturan → Cookies TeraBox, lalu tekan Coba lagi.',
          code: 'TERABOX_COOKIE',
        );
      }
      final args = <String>['--no-playlist'];
      file.headers.forEach((key, value) => args.addAll(['--add-header', '$key: $value']));
      job.url = file.dlink;
      job.option = job.option.copyWith(
        args: args,
        bytes: file.size > 0 ? file.size : job.option.bytes,
      );
      return;
    }

    final refreshUrl = job.refreshUrl;
    if (refreshUrl == null || refreshUrl.isEmpty) {
      throw EngineException('Tautan sumber tidak tersedia untuk diperbarui.', code: 'NO_SOURCE');
    }
    // TikTok pages cannot be read by the on-device yt-dlp build (no browser
    // impersonation), so the media URL comes from the tikwm resolver again.
    // The CDN links it returns carry an expiry, which is why this refresh
    // exists in the first place.
    final target = detectLink(refreshUrl);
    if (target?.platform == LinkPlatform.tiktok) {
      final info = VideoInfo.fromJson(
        await TikTokResolver.resolve(refreshUrl),
      );
      final direct = info.directUrl;
      if (direct == null || direct.isEmpty) {
        throw EngineException(
          'Postingan TikTok ini tidak punya video yang bisa diunduh lagi. '
          'Batalkan lalu pilih ulang dari tautan.',
          code: 'NO_MEDIA',
        );
      }
      final options = buildDownloadOptions(info, job.option.kind);
      DownloadOption? match;
      for (final option in options) {
        if (option.title == job.option.title) {
          match = option;
          break;
        }
      }
      if (match == null && job.option.kind == DownloadKind.audioOnly) {
        for (final option in options) {
          if (option.container == job.option.container) {
            match = option;
            break;
          }
        }
      }
      final fresh = match;
      if (fresh == null) {
        throw EngineException(
          'Format ${job.option.title} untuk tautan ini sudah tidak tersedia. '
          'Batalkan lalu pilih ulang dari tautan.',
          code: 'FORMAT_GONE',
        );
      }
      job
        ..option = fresh
        ..url = direct;
      return;
    }
    final playlistIndex = job.playlistIndex;
    final json = await YtEngine.instance.analyze(
      refreshUrl,
      playlist: playlistIndex != null,
    );
    final VideoInfo info;
    if (playlistIndex != null) {
      final rawEntries = json['entries'];
      final position = playlistIndex - 1;
      if (rawEntries is! List ||
          position < 0 ||
          position >= rawEntries.length ||
          rawEntries[position] is! Map) {
        throw EngineException(
          'Bagian $playlistIndex dari postingan ini sudah tidak tersedia. '
          'Batalkan lalu pilih ulang dari tautan.',
          code: 'FORMAT_GONE',
        );
      }
      final entry = (rawEntries[position] as Map).cast<String, dynamic>();
      if ((entry['webpage_url'] as String?)?.trim().isEmpty ?? true) {
        entry['webpage_url'] = refreshUrl;
      }
      info = VideoInfo.fromJson(entry);
    } else {
      info = VideoInfo.fromJson(json);
    }
    final options = buildDownloadOptions(info, job.option.kind);
    DownloadOption? match;
    for (final option in options) {
      if (option.title == job.option.title) {
        match = option;
        break;
      }
    }
    if (match == null && job.option.kind == DownloadKind.audioOnly) {
      for (final option in options) {
        if (option.container == job.option.container) {
          match = option;
          break;
        }
      }
    }
    final fresh = match;
    if (fresh == null) {
      throw EngineException(
        'Format ${job.option.title} untuk tautan ini sudah tidak tersedia. '
        'Batalkan lalu pilih ulang dari tautan.',
        code: 'FORMAT_GONE',
      );
    }
    job.option = playlistIndex == null
        ? fresh
        : fresh.copyWith(
            args: [
              ...fresh.args,
              '--yes-playlist',
              '--playlist-items',
              '$playlistIndex',
            ],
          );
    if (playlistIndex != null) {
      // Playlist jobs always re-download the page URL and pick the same slide.
      job.url = refreshUrl;
    } else if (info.url.isNotEmpty) {
      job.url = info.url;
    }
  }

  bool _sidecarsEnabled(DownloadOption option) =>
      AppSettings.instance.saveSubtitles &&
      (option.kind == DownloadKind.videoAudio || option.kind == DownloadKind.videoOnly);

  List<String> _sidecarArgs(DownloadOption option) {
    if (!_sidecarsEnabled(option)) return const [];
    return const [
      '--write-subs',
      '--write-auto-subs',
      '--sub-langs',
      'id.*,en.*',
      '--convert-subs',
      'srt',
      '--write-thumbnail',
      '--convert-thumbnails',
      'jpg',
    ];
  }

  String _friendlyError(EngineException error) {
    final lower = error.message.toLowerCase();
    if (lower.contains('page needs to be reloaded')) {
      return 'Mesin yt-dlp perlu diperbarui. Buka Pengaturan → Perbarui mesin sekarang, '
          'lalu unduh ulang.\n${error.message}';
    }
    if (lower.contains('403') || lower.contains('forbidden')) {
      return 'Server menolak unduhan (HTTP 403). Tekan Coba lagi untuk memperbarui tautan, '
          'atau perbarui mesin/cookies di Pengaturan.\n${error.message}';
    }
    return error.message;
  }

  /// Copies the finished file into Download/TubeGrab. Falls back to the app's
  /// own folder when the user denies a storage permission on old Androids.
  Future<String> _publish(String path, DownloadOption option) async {
    final name = path.split(RegExp(r'[\\/]')).last;
    try {
      return await YtEngine.instance.saveToDownloads(
        path: path,
        name: name,
        mime: option.mime,
      );
    } on EngineException catch (error) {
      if (error.code == 'PERMISSION_REQUIRED') {
        final granted = await YtEngine.instance.requestStoragePermission();
        if (granted) {
          return YtEngine.instance.saveToDownloads(
            path: path,
            name: name,
            mime: option.mime,
          );
        }
      }
      return path;
    }
  }

  /// Pauses the running download. The partial file is kept, so resuming
  /// continues where it stopped instead of starting over.
  Future<void> pause() async {
    final task = _active;
    if (task == null || task.isFinished || task.status == TaskStatus.paused) return;
    task
      ..status = TaskStatus.paused
      ..error = null;
    if (!_paused.contains(task)) _paused.add(task);
    _active = null;
    notifyListeners();
    await _persistPending();
    try {
      await YtEngine.instance.cancel(task.id);
    } catch (_) {}
    unawaited(_pump());
  }

  Future<void> resume(DownloadTask task) async {
    if (!_paused.remove(task)) return;
    task
      ..status = TaskStatus.queued
      ..error = null;
    _waiting.insert(0, task);
    notifyListeners();
    await _persistPending();
    unawaited(_pump());
  }

  /// Cancels a queued, paused or running task.
  Future<void> cancelTask(DownloadTask task) async {
    if (identical(task, _active)) {
      await cancel();
      return;
    }
    if (_paused.remove(task) || _waiting.remove(task)) {
      task.status = TaskStatus.canceled;
      _jobs.remove(task.id);
      notifyListeners();
      await _persistPending();
      await _pump();
    }
  }

  Future<void> cancel() async {
    final task = _active;
    if (task == null || task.isFinished) return;
    task
      ..status = TaskStatus.canceled
      ..error = null;
    _jobs.remove(task.id);
    _active = null;
    notifyListeners();
    await _persistPending();
    try {
      await YtEngine.instance.cancel(task.id);
    } catch (_) {}
    unawaited(_pump());
  }

  /// Clears a finished card from the screen and continues the queue.
  void dismissActive() {
    if (_active == null) return;
    if (!_active!.isFinished) return;
    _active = null;
    notifyListeners();
    unawaited(_pump());
  }

  /// Re-checks the connection when the user taps "Coba sekarang".
  Future<void> retryWaiting() async {
    if (_waiting.isEmpty) return;
    for (final task in _waiting) {
      if (task.status == TaskStatus.waitingWifi) task.status = TaskStatus.queued;
    }
    _stopWifiWatcher();
    notifyListeners();
    await _pump();
  }

  void _startWifiWatcher() {
    _wifiTimer ??= Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(_checkNetwork());
    });
  }

  Future<void> _checkNetwork() async {
    if (_waiting.isEmpty) {
      _stopWifiWatcher();
      return;
    }
    if (await _shouldWaitForWifi()) return;
    for (final task in _waiting) {
      if (task.status == TaskStatus.waitingWifi) task.status = TaskStatus.queued;
    }
    _stopWifiWatcher();
    notifyListeners();
    unawaited(_pump());
  }

  void _stopWifiWatcher() {
    _wifiTimer?.cancel();
    _wifiTimer = null;
  }

  Future<void> removeHistory(HistoryItem item) async {
    _history = _history.where((entry) => entry.id != item.id).toList();
    notifyListeners();
    try {
      await YtEngine.instance.delete(item.locator);
    } catch (_) {
      // The file may already be gone; the entry is removed either way.
    }
    for (final extra in item.extras) {
      try {
        await YtEngine.instance.delete(extra.locator);
      } catch (_) {}
    }
    await _persist();
  }

  Future<void> openHistory(HistoryItem item) =>
      YtEngine.instance.open(item.locator, item.mime);

  Future<void> shareHistory(HistoryItem item) =>
      YtEngine.instance.share(item.locator, item.mime);

  /// Unfinished tasks kept on disk so paused downloads and their jobs survive
  /// an app restart (and can be resumed days later).
  List<Map<String, dynamic>> _pendingSnapshot() {
    final tasks = <DownloadTask>[
      ..._paused,
      ..._waiting,
      if (_active != null && !_active!.isFinished) _active!,
    ];
    final seen = <String>{};
    final entries = <Map<String, dynamic>>[];
    for (final task in tasks) {
      if (!seen.add(task.id)) continue;
      final job = _jobs[task.id];
      if (job == null) continue;
      entries.add({'task': task.toPendingJson(), 'job': job.toJson()});
    }
    return entries;
  }

  Future<void> _persistPending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_pendingKey, jsonEncode(_pendingSnapshot()));
    } catch (_) {
      // Keep the queue in memory even when preferences are unavailable.
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _historyKey,
        jsonEncode(_history.map((item) => item.toJson()).toList()),
      );
      await prefs.setString(_pendingKey, jsonEncode(_pendingSnapshot()));
    } catch (_) {
      // History still lives in memory for this session.
    }
  }

  @override
  void dispose() {
    _stopWifiWatcher();
    _subscription?.cancel();
    super.dispose();
  }
}
