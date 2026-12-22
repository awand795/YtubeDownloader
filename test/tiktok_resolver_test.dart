import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yt_downloader/models/download_options.dart';
import 'package:yt_downloader/models/video_info.dart';
import 'package:yt_downloader/services/engine.dart';
import 'package:yt_downloader/services/tiktok_resolver.dart';

import 'fake_http_overrides.dart';

const _page = 'https://www.tiktok.com/@tiktok/video/7106594312292453675';

Map<String, dynamic> _payload({String play = 'https://cdn.example/play.mp4', String hdplay = ''}) => {
      'code': 0,
      'msg': 'success',
      'data': {
        'id': '7106594312292453675',
        'region': 'US',
        'title': 'how many frogs did you find?',
        'content_desc': [],
        'cover': 'https://cdn.example/cover.jpg',
        'origin_cover': 'https://cdn.example/origin.jpg',
        'ai_dynamic_cover': 'https://cdn.example/dynamic.jpg',
        'duration': 24,
        'play': play,
        'hdplay': hdplay,
        'wmplay': 'https://cdn.example/watermark.mp4',
        'wm_size': 3308379,
        'size': 3288875,
        'hd_size': 3360445,
        'play_count': 607409,
        'create_time': 1654632929,
        'author': {
          'unique_id': 'tiktok',
          'nickname': 'TikTok',
        },
      },
    };

void main() {
  test('asks tikwm with hd=1 and returns the HD mp4 without watermark', () async {
    final http = FakeHttpOverrides((uri) => jsonEncode(_payload(hdplay: 'https://cdn.example/hd.mp4')));
    HttpOverrides.runWithHttpOverrides(() async {
      final json = await TikTokResolver.resolve(_page);
      final query = http.requests.single.queryParameters;
      expect(http.requests.single.path, '/api/');
      expect(query['url'], _page);
      expect(query['hd'], '1');

      final info = VideoInfo.fromJson(json);
      expect(info.directUrl, 'https://cdn.example/hd.mp4');
      expect(info.url, _page);
      expect(info.title, 'how many frogs did you find?');
      expect(info.uploader, 'TikTok');
      expect(info.uploader, isNot('tiktok'));
      expect(info.extractor, 'TikTok');
      expect(info.platform?.name, 'tiktok');
      expect(info.duration, const Duration(seconds: 24));
      expect(info.viewCount, 607409);
      expect(info.uploadedAt, DateTime(2022, 6, 7));
      expect(info.thumbnail, 'https://cdn.example/cover.jpg');
      expect(info.formats, hasLength(1));
      expect(info.formats.single.bytes, 3360445);
      expect(info.formats.single.isWatermarked, isFalse);

      final options = buildDownloadOptions(info, DownloadKind.videoAudio);
      expect(options, hasLength(1));
      expect(options.single.title, 'Terbaik');
      expect(options.single.subtitle, 'MP4 · — · AAC audio');
      expect(options.single.bytes, 3360445);
      expect(options.single.args, containsAllInOrder(['-f', 'b[ext=mp4]/b']));
      expect(options.single.merge, isFalse);
      expect(buildDownloadOptions(info, DownloadKind.videoOnly), isEmpty);
      expect(buildDownloadOptions(info, DownloadKind.audioOnly), isNotEmpty);
    }, http);
  });

  test('falls back to play when tikwm has no HD file', () async {
    final http = FakeHttpOverrides((_) => jsonEncode(_payload()));
    HttpOverrides.runWithHttpOverrides(() async {
      final info = VideoInfo.fromJson(await TikTokResolver.resolve(_page));
      expect(info.directUrl, 'https://cdn.example/play.mp4');
      expect(info.formats.single.bytes, 3288875);
      expect(info.formats.single.note, 'Video asli TikTok');
    }, http);
  });

  test('never offers the watermarked stream', () async {
    final http = FakeHttpOverrides((_) => jsonEncode(_payload()));
    HttpOverrides.runWithHttpOverrides(() async {
      final json = await TikTokResolver.resolve(_page);
      expect(jsonEncode(json), isNot(contains('wmplay')));
      expect(jsonEncode(json), isNot(contains('watermark.mp4')));
    }, http);
  });

  test('turns an unresolved tikwm answer into a readable EngineException', () async {
    final http = FakeHttpOverrides((_) => jsonEncode({
          'code': -1,
          'msg': 'Url parsing is failed! Please check url.',
        }));
    HttpOverrides.runWithHttpOverrides(() async {
      await expectLater(
        TikTokResolver.resolve('https://www.tiktok.com/@x/video/1'),
        throwsA(isA<EngineException>()
            .having((e) => e.code, 'code', 'TIKTOK_UNRESOLVED')
            .having((e) => e.message, 'message', contains('tidak bisa dibaca'))),
      );
    }, http);
  });

  test('reports a slideshow without video as NO_MEDIA', () async {
    final http = FakeHttpOverrides((_) => jsonEncode({
          'code': 0,
          'data': {
            'id': '1',
            'title': 'slideshow',
            'play': '',
            'hdplay': '',
            'images': ['https://cdn.example/1.jpg'],
          },
        }));
    HttpOverrides.runWithHttpOverrides(() async {
      await expectLater(
        TikTokResolver.resolve(_page),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'NO_MEDIA')),
      );
    }, http);
  });

  test('maps an HTTP failure to TIKTOK_HTTP', () async {
    final http = FakeHttpOverrides((_) => '', statusCode: 502);
    HttpOverrides.runWithHttpOverrides(() async {
      await expectLater(
        TikTokResolver.resolve(_page),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'TIKTOK_HTTP')),
      );
    }, http);
  });

  test('normalises relative CDN paths returned by tikwm', () async {
    final http = FakeHttpOverrides((_) => jsonEncode(_payload(play: '/video/play.mp4')));
    HttpOverrides.runWithHttpOverrides(() async {
      final json = await TikTokResolver.resolve(_page);
      expect(json['direct_url'], 'https://www.tikwm.com/video/play.mp4');
    }, http);
  });
}
