import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yt_downloader/models/download_item.dart';
import 'package:yt_downloader/models/download_options.dart';
import 'package:yt_downloader/services/download_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const engine = MethodChannel('tubegrab/engine');
  const progress = MethodChannel('tubegrab/progress');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  testWidgets('resuming a restored TeraBox download refreshes an expired link and continues',
      (tester) async {
    final savedTask = DownloadTask(
      id: 'tg-resume-1',
      title: 'Film contoh.mkv',
      uploader: 'TeraBox',
      thumbnail: '',
      label: 'Film contoh.mkv · MKV',
      kind: DownloadKind.file,
      merge: false,
      mime: 'video/x-matroska',
      duration: null,
      url: 'https://d.terabox.com/expired-link',
    )
      ..status = TaskStatus.paused
      ..fraction = 0.7;
    final savedJob = DownloadJob(
      url: 'https://d.terabox.com/expired-link',
      title: 'Film contoh.mkv',
      uploader: 'TeraBox',
      thumbnail: '',
      duration: null,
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

    SharedPreferences.setMockInitialValues({
      'pending_v1': jsonEncode([
        {'task': savedTask.toPendingJson(), 'job': savedJob.toJson()},
      ]),
    });

    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(progress, (call) async => null);
    messenger.setMockMethodCallHandler(engine, (call) async {
      calls.add(call);
      final args = call.arguments is Map ? (call.arguments as Map).cast<String, dynamic>() : <String, dynamic>{};
      switch (call.method) {
        case 'init':
          return {'ready': true, 'version': 'test', 'update': 'hari ini'};
        case 'download':
          if ((args['url'] as String).contains('expired')) {
            throw PlatformException(
              code: 'ENGINE_ERROR',
              message: 'ERROR: unable to download video data: HTTP Error 403: Forbidden',
            );
          }
          return '/storage/media/Film contoh.mkv [123].mkv';
        case 'teraboxResolve':
          return jsonEncode({
            'title': 'Film contoh',
            'hasCookie': true,
            'folderCount': 0,
            'files': [
              {
                'fsId': '123',
                'name': 'Film contoh.mkv',
                'path': '/Film contoh.mkv',
                'size': 115823996,
                'category': '1',
                'dlink': 'https://d.terabox.com/fresh-link',
                'headers': {
                  'User-Agent': 'UA',
                  'Referer': 'https://www.terabox.com/',
                  'Cookie': 'ndus=abc',
                },
              },
            ],
          });
        case 'fileSize':
          return 115823996;
        case 'saveToDownloads':
          return 'content://media/external/downloads/1';
        default:
          return null;
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(engine, null);
      messenger.setMockMethodCallHandler(progress, null);
    });

    final manager = DownloadManager.instance;
    await manager.load();
    expect(manager.pausedTasks, hasLength(1));
    final task = manager.pausedTasks.single;
    expect(task.status, TaskStatus.paused);
    expect(task.fraction, closeTo(0.7, 0.001));

    await manager.resume(task);
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && task.status != TaskStatus.done; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();

    expect(task.status, TaskStatus.done, reason: task.error ?? '');
    final downloads = calls.where((call) => call.method == 'download').toList();
    expect(downloads, hasLength(2));
    final firstArgs = (downloads.first.arguments as Map).cast<String, dynamic>();
    final secondArgs = (downloads.last.arguments as Map).cast<String, dynamic>();
    expect(firstArgs['url'], 'https://d.terabox.com/expired-link');
    expect(secondArgs['url'], 'https://d.terabox.com/fresh-link');
    // The fixed filename template is reused, so the .part file matches.
    expect(secondArgs['template'], 'Film contoh.mkv [123].mkv');
    expect((secondArgs['args'] as List).join(' '), contains('Cookie: ndus=abc'));
    expect(calls.where((call) => call.method == 'teraboxResolve'), hasLength(1));
    expect(manager.pausedTasks, isEmpty);
  });

  testWidgets('a yt-dlp download refreshes its analysis on 403 and keeps the template',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(progress, (call) async => null);
    messenger.setMockMethodCallHandler(engine, (call) async {
      calls.add(call);
      final args = call.arguments is Map
          ? (call.arguments as Map).cast<String, dynamic>()
          : <String, dynamic>{};
      switch (call.method) {
        case 'init':
          return {'ready': true, 'version': 'test', 'update': 'hari ini'};
        case 'download':
          if ((args['url'] as String).contains('watch?v=abc123def45') &&
              calls.where((c) => c.method == 'download').length == 1) {
            throw PlatformException(
              code: 'ENGINE_ERROR',
              message: 'ERROR: unable to download video data: HTTP Error 403: Forbidden',
            );
          }
          return '/storage/media/Video uji [abc123def45].mp4';
        case 'analyze':
          return jsonEncode({
            'id': 'abc123def45',
            'title': 'Video uji versi baru',
            'webpage_url': 'https://www.youtube.com/watch?v=abc123def45',
            'uploader': 'Kanal',
            'duration': 60,
            'formats': [
              {
                'format_id': '136',
                'ext': 'mp4',
                'vcodec': 'avc1.4d401f',
                'acodec': 'none',
                'height': 720,
                'protocol': 'https',
              },
              {
                'format_id': '140',
                'ext': 'm4a',
                'vcodec': 'none',
                'acodec': 'mp4a.40.2',
                'abr': 128,
                'protocol': 'https',
              },
            ],
          });
        case 'fileSize':
          return 1000;
        case 'saveToDownloads':
          return 'content://media/external/downloads/2';
        default:
          return null;
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(engine, null);
      messenger.setMockMethodCallHandler(progress, null);
    });

    final manager = DownloadManager.instance;
    final job = DownloadJob(
      url: 'https://www.youtube.com/watch?v=abc123def45',
      title: 'Video uji',
      uploader: 'Kanal',
      thumbnail: '',
      duration: const Duration(seconds: 60),
      option: const DownloadOption(
        kind: DownloadKind.videoAudio,
        title: '720',
        subtitle: 'MP4 · H.264',
        badge: 'HD · Terbaik',
        container: 'MP4',
        args: ['-f', 'old-selector'],
        ext: 'mp4',
        mime: 'video/mp4',
        bytes: 1000,
        merge: true,
      ),
      outputTemplate: 'Video uji [abc123def45].%(ext)s',
      refreshUrl: 'https://www.youtube.com/watch?v=abc123def45',
    );
    await manager.enqueue(job);
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && calls.where((c) => c.method == 'download').length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      // Give the saving phase a moment to finish.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();

    final downloads = calls.where((c) => c.method == 'download').toList();
    expect(downloads, hasLength(2));
    final analyzeCalls = calls.where((c) => c.method == 'analyze').toList();
    expect(analyzeCalls, hasLength(1));
    final analyzeArgs = (analyzeCalls.single.arguments as Map).cast<String, dynamic>();
    expect(analyzeArgs['url'], 'https://www.youtube.com/watch?v=abc123def45');
    final secondArgs = (downloads.last.arguments as Map).cast<String, dynamic>();
    expect(secondArgs['template'], 'Video uji [abc123def45].%(ext)s');
    expect((secondArgs['args'] as List).join(' '), contains('height=720'));
    expect(manager.pausedTasks, isEmpty);
    expect(manager.history.first.title, 'Video uji');
  });

  testWidgets('a carousel slide keeps its playlist index when the link is refreshed',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(progress, (call) async => null);
    messenger.setMockMethodCallHandler(engine, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'init':
          return {'ready': true, 'version': 'test', 'update': 'hari ini'};
        case 'download':
          if (calls.where((c) => c.method == 'download').length == 1) {
            throw PlatformException(
              code: 'ENGINE_ERROR',
              message: 'ERROR: unable to download video data: HTTP Error 403: Forbidden',
            );
          }
          return '/storage/media/Post by uji [POST1] - 2.mp4';
        case 'analyze':
          return jsonEncode({
            'id': 'POST1',
            'title': 'Post by uji',
            'entries': [
              null,
              {
                'id': 'slide2',
                'title': 'Video by uji',
                'webpage_url': 'https://www.instagram.com/p/POST1/',
                'formats': [
                  {
                    'format_id': 'dash-1v',
                    'ext': 'mp4',
                    'vcodec': 'avc1.64001F',
                    'acodec': 'none',
                    'height': 720,
                    'protocol': 'https',
                  },
                  {
                    'format_id': 'dash-1a',
                    'ext': 'm4a',
                    'vcodec': 'none',
                    'acodec': 'mp4a.40.2',
                    'abr': 128,
                    'protocol': 'https',
                  },
                ],
              },
            ],
          });
        case 'fileSize':
          return 1000;
        case 'saveToDownloads':
          return 'content://media/external/downloads/3';
        default:
          return null;
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(engine, null);
      messenger.setMockMethodCallHandler(progress, null);
    });

    final manager = DownloadManager.instance;
    final job = DownloadJob(
      url: 'https://www.instagram.com/p/POST1/',
      title: 'Post by uji · 2',
      uploader: 'Uji',
      thumbnail: '',
      duration: null,
      option: const DownloadOption(
        kind: DownloadKind.videoAudio,
        title: '720',
        subtitle: 'MP4 · H.264',
        badge: '',
        container: 'MP4',
        args: ['-f', 'old-selector', '--yes-playlist', '--playlist-items', '2'],
        ext: 'mp4',
        mime: 'video/mp4',
        bytes: 1000,
        merge: true,
      ),
      outputTemplate: 'Post by uji [POST1] - 2.%(ext)s',
      refreshUrl: 'https://www.instagram.com/p/POST1/',
      playlistIndex: 2,
    );
    await manager.enqueue(job);
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && calls.where((c) => c.method == 'download').length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();

    final downloads = calls.where((c) => c.method == 'download').toList();
    expect(downloads, hasLength(2));
    final analyzeCalls = calls.where((c) => c.method == 'analyze').toList();
    expect(analyzeCalls, hasLength(1));
    final analyzeArgs = (analyzeCalls.single.arguments as Map).cast<String, dynamic>();
    expect(analyzeArgs['playlist'], isTrue);
    final secondArgs = (downloads.last.arguments as Map).cast<String, dynamic>();
    expect(secondArgs['url'], 'https://www.instagram.com/p/POST1/');
    expect(secondArgs['template'], 'Post by uji [POST1] - 2.%(ext)s');
    final joined = (secondArgs['args'] as List).join(' ');
    expect(joined, contains('--yes-playlist'));
    expect(joined, contains('--playlist-items 2'));
    expect(joined, contains('height=720'));
    expect(manager.pausedTasks, isEmpty);
  });
}
