import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yt_downloader/models/download_options.dart';
import 'package:yt_downloader/models/video_info.dart';
import 'package:yt_downloader/services/download_manager.dart';
import 'package:yt_downloader/services/tiktok_resolver.dart';

import 'fake_http_overrides.dart';

const _page = 'https://www.tiktok.com/@tiktok/video/7106594312292453675';

Map<String, dynamic> _payload(String play) => {
      'code': 0,
      'msg': 'success',
      'data': {
        'id': '7106594312292453675',
        'title': 'how many frogs did you find?',
        'content_desc': [],
        'cover': 'https://cdn.example/cover.jpg',
        'duration': 24,
        'play': play,
        'hdplay': '',
        'wmplay': 'https://cdn.example/watermark.mp4',
        'size': 3288875,
        'play_count': 607409,
        'create_time': 1654632929,
        'author': {'unique_id': 'tiktok', 'nickname': 'TikTok'},
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const engine = MethodChannel('tubegrab/engine');
  const progress = MethodChannel('tubegrab/progress');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  testWidgets('a TikTok download uses the resolved CDN link and refreshes it through tikwm',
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
          if ((args['url'] as String).contains('old.mp4')) {
            throw PlatformException(
              code: 'ENGINE_ERROR',
              message: 'ERROR: unable to download video data: HTTP Error 403: Forbidden',
            );
          }
          return '/storage/media/how many frogs did you find [7106594312292453675].mp4';
        case 'fileSize':
          return 3288875;
        case 'saveToDownloads':
          return 'content://media/external/downloads/9';
        default:
          return null;
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(engine, null);
      messenger.setMockMethodCallHandler(progress, null);
    });

    var tikwmRequests = 0;
    final http = FakeHttpOverrides((_) {
      tikwmRequests += 1;
      // The info handed to the manager carries the expired CDN link; every
      // resolve through tikwm (the refresh) hands back a fresh one.
      return jsonEncode(_payload('https://cdn.example/fresh.mp4'));
    });
    final previous = HttpOverrides.current;
    HttpOverrides.global = http;
    addTearDown(() => HttpOverrides.global = previous);

    final manager = DownloadManager.instance;
    await manager.load();
    final info = VideoInfo.fromJson(
      TikTokResolver.fromResponse(_payload('https://cdn.example/old.mp4'), _page),
    );
    final option = buildDownloadOptions(info, DownloadKind.videoAudio).single;

    await tester.runAsync(() async {
      await manager.start(info: info, option: option);
      for (var i = 0; i < 200 && calls.where((c) => c.method == 'download').length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();

    final downloads = calls.where((c) => c.method == 'download').toList();
    expect(downloads, hasLength(2));
    final first = (downloads.first.arguments as Map).cast<String, dynamic>();
    final second = (downloads.last.arguments as Map).cast<String, dynamic>();
    expect(first['url'], 'https://cdn.example/old.mp4');
    expect(first['template'], 'how many frogs did you find [7106594312292453675].%(ext)s');
    expect(second['url'], 'https://cdn.example/fresh.mp4');
    expect(second['template'], first['template']);
    expect((second['args'] as List).join(' '), contains('-f b[ext=mp4]/b'));
    // The page itself is never handed to yt-dlp's broken TikTok extractor.
    expect(calls.where((c) => c.method == 'analyze'), isEmpty);
    expect(tikwmRequests, 1);
    expect(http.requests, hasLength(1));
    for (final uri in http.requests) {
      expect(uri.queryParameters['url'], _page);
      expect(uri.queryParameters['hd'], '1');
    }
    expect(manager.pausedTasks, isEmpty);
    expect(manager.history.first.title, 'how many frogs did you find?');
    expect(manager.history.first.uploader, 'TikTok');
  });
}
