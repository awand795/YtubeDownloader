import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yt_downloader/models/download_item.dart';
import 'package:yt_downloader/models/download_options.dart';

void main() {
  test('download job round-trips through JSON with refresh fields', () {
    final job = DownloadJob(
      url: 'https://d.terabox.com/file/old-expired-link',
      title: 'Film contoh.mkv',
      uploader: 'TeraBox',
      thumbnail: 'https://thumb',
      duration: const Duration(seconds: 95),
      option: const DownloadOption(
        kind: DownloadKind.file,
        title: 'Film contoh.mkv',
        subtitle: 'MKV · file asli TeraBox',
        badge: '',
        container: 'MKV',
        args: ['--no-playlist', '--add-header', 'Referer: https://www.terabox.com/'],
        ext: 'mkv',
        mime: 'video/x-matroska',
        bytes: 115823996,
        merge: false,
      ),
      outputTemplate: 'Film contoh.mkv [123].mkv',
      refreshUrl: 'https://www.terabox.com/s/1MTnoWrEuFn5fI-8FodH0Qw',
      teraboxFileId: '123',
    );

    final restored = DownloadJob.fromJson(
      jsonDecode(jsonEncode(job.toJson())) as Map<String, dynamic>,
    );

    expect(restored.url, job.url);
    expect(restored.title, job.title);
    expect(restored.duration, const Duration(seconds: 95));
    expect(restored.outputTemplate, 'Film contoh.mkv [123].mkv');
    expect(restored.refreshUrl, 'https://www.terabox.com/s/1MTnoWrEuFn5fI-8FodH0Qw');
    expect(restored.teraboxFileId, '123');
    expect(restored.isTerabox, isTrue);
    expect(restored.canRefresh, isTrue);
    expect(restored.option.kind, DownloadKind.file);
    expect(restored.option.args, job.option.args);
    expect(restored.option.bytes, 115823996);
  });

  test('refreshed options keep the same title so a partial file can resume', () {
    const original = DownloadOption(
      kind: DownloadKind.videoAudio,
      title: '1080',
      subtitle: 'MP4 · H.264 · AAC 128 kbps',
      badge: 'Full HD · Terbaik',
      container: 'MP4',
      args: ['-f', 'bv*[height=1080][vcodec^=avc1]+ba[ext=m4a]'],
      ext: 'mp4',
      mime: 'video/mp4',
      bytes: 100,
      merge: true,
    );
    final refreshed = original.copyWith(
      args: const ['-f', 'b[height=1080]'],
      bytes: 120,
    );
    expect(refreshed.title, original.title);
    expect(refreshed.kind, original.kind);
    expect(refreshed.merge, isTrue);
    expect(refreshed.args, ['-f', 'b[height=1080]']);
    expect(refreshed.bytes, 120);
  });

  test('pending task snapshot restores as paused with its last progress', () {
    final task = DownloadTask(
      id: 'tg-1',
      title: 'Video panjang',
      uploader: 'Kanal',
      thumbnail: '',
      label: '1080 · MP4',
      kind: DownloadKind.videoAudio,
      merge: true,
      mime: 'video/mp4',
      duration: const Duration(minutes: 10),
      url: 'https://www.youtube.com/watch?v=abc123def45',
    );
    // 84% of the first stream in a merged download = 42% overall.
    task
      ..status = TaskStatus.downloading
      ..fraction = 0.84
      ..phase = 1
      ..downloadedBytes = 8400
      ..totalBytes = 10000;

    final restored = DownloadTask.fromPendingJson(
      jsonDecode(jsonEncode(task.toPendingJson())) as Map<String, dynamic>,
    );

    expect(restored.id, 'tg-1');
    expect(restored.status, TaskStatus.paused);
    expect(restored.fraction, closeTo(0.84, 0.0001));
    expect(restored.phase, 1);
    expect(restored.kind, DownloadKind.videoAudio);
    expect(restored.merge, isTrue);
    expect(restored.url, task.url);
    expect(restored.statusLabel, contains('42%'));
  });

  test('paused task error is shown as the retry hint', () {
    final task = DownloadTask(
      id: 'tg-2',
      title: 'Berkas',
      uploader: 'TeraBox',
      thumbnail: '',
      label: 'Berkas · MKV',
      kind: DownloadKind.file,
      merge: false,
      mime: 'video/x-matroska',
      duration: null,
      url: 'https://d.terabox.com/file/x',
    );
    task
      ..status = TaskStatus.paused
      ..error = 'Tautan TeraBox perlu diperbarui.';
    expect(task.statusLabel, 'Tautan TeraBox perlu diperbarui.');
    expect(task.isPaused, isTrue);
    expect(task.isFinished, isFalse);
  });
}
