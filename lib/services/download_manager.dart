import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_settings.dart';
import '../core/download_stats.dart';
import '../models/download_item.dart';
import '../models/download_options.dart';
import '../models/video_info.dart';
import 'engine.dart';

/// Owns the download queue (one task at a time, the rest waits), pause/resume,
/// and the persisted history list.
class DownloadManager extends ChangeNotifier {
  DownloadManager._();

  static final DownloadManager instance = DownloadManager._();

  static const _historyKey = 'history_v1';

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
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _history = decoded
            .whereType<Map>()
            .map((map) => HistoryItem.fromJson(map.cast<String, dynamic>()))
            .where((item) => item.locator.isNotEmpty)
            .toList();
        notifyListeners();
      }
    } catch (_) {
      // Corrupted history should never block the app.
    }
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
        url: info.url,
        title: info.title,
        uploader: info.uploader,
        thumbnail: info.thumbnail,
        duration: info.duration,
        option: option,
      ),
    );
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
        _paused.add(task);
        if (identical(_active, task)) _active = null;
        notifyListeners();
        return;
      }
      if (task.status == TaskStatus.canceled || error.isCancelled) {
        task
          ..status = TaskStatus.canceled
          ..error = null;
      } else {
        task.error = _friendlyError(error);
        task.status = TaskStatus.failed;
      }
      _jobs.remove(task.id);
    } catch (error) {
      if (task.status == TaskStatus.paused) return;
      task
        ..status = TaskStatus.failed
        ..error = error.toString();
      _jobs.remove(task.id);
    }
    notifyListeners();
  }

  /// Retries transient network failures and refreshes a stale yt-dlp once.
  Future<String> _downloadWithRetry(DownloadTask task, DownloadJob job) async {
    final args = [...job.option.args, ..._sidecarArgs(job.option)];
    var refreshedEngine = false;
    var attempt = 0;
    while (true) {
      try {
        return await YtEngine.instance.download(
          url: job.url,
          args: args,
          taskId: task.id,
        );
      } on EngineException catch (error) {
        if (task.status == TaskStatus.paused ||
            task.status == TaskStatus.canceled ||
            error.isCancelled) {
          rethrow;
        }
        final lower = error.message.toLowerCase();
        final stale = lower.contains('page needs to be reloaded') ||
            lower.contains('unable to extract') ||
            lower.contains('403') ||
            lower.contains('forbidden');
        final transient = lower.contains('timed out') ||
            lower.contains('timeout') ||
            lower.contains('connection') ||
            lower.contains('reset') ||
            lower.contains('429') ||
            lower.contains('http error 5') ||
            lower.contains('temporarily unavailable');

        if (stale && !refreshedEngine && attempt < 2) {
          refreshedEngine = true;
          task.attempt = ++attempt;
          notifyListeners();
          try {
            await YtEngine.instance.update();
          } catch (_) {
            // A fallback engine may still work; the retry will tell.
          }
          continue;
        }
        if (transient && attempt < 2) {
          task.attempt = ++attempt;
          notifyListeners();
          await Future<void>.delayed(Duration(seconds: 2 * attempt));
          continue;
        }
        rethrow;
      }
    }
  }

  bool _sidecarsEnabled(DownloadOption option) =>
      AppSettings.instance.saveSubtitles && option.kind != DownloadKind.audioOnly;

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
      return 'YouTube menolak unduhan (HTTP 403). Coba perbarui mesin di menu Pengaturan '
          'atau impor cookies YouTube.\n${error.message}';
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
    task.status = TaskStatus.paused;
    _paused.add(task);
    _active = null;
    notifyListeners();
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

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _historyKey,
      jsonEncode(_history.map((item) => item.toJson()).toList()),
    );
  }

  @override
  void dispose() {
    _stopWifiWatcher();
    _subscription?.cancel();
    super.dispose();
  }
}
