import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yt_downloader/models/download_item.dart';
import 'package:yt_downloader/models/download_options.dart';
import 'package:yt_downloader/models/post_media.dart';

void main() {
  test('carousel entries keep their playlist position and skip photo slides', () {
    final collection = PostCollection.fromJson(
      'https://www.instagram.com/p/POST1/',
      {
        'id': 'POST1',
        'title': 'Post by uji',
        'uploader': 'Uji',
        'description': 'Caption panjang',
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
                'height': 1280,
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
      },
    );

    expect(collection.entries, hasLength(1));
    expect(collection.skipped, 1);
    expect(collection.entries.single.index, 2);
    expect(collection.description, 'Caption panjang');
    expect(collection.templateFor(collection.entries.single), contains(' - 2.%(ext)s'));
  });

  test('playlist job fields survive pending JSON', () {
    final job = DownloadJob(
      url: 'https://www.instagram.com/p/POST1/',
      title: 'Post by uji · 2',
      uploader: 'Uji',
      thumbnail: '',
      duration: null,
      option: const DownloadOption(
        kind: DownloadKind.videoAudio,
        title: '1280',
        subtitle: 'MP4',
        badge: '',
        container: 'MP4',
        args: ['-f', 'selector', '--yes-playlist', '--playlist-items', '2'],
        ext: 'mp4',
        mime: 'video/mp4',
        bytes: null,
        merge: true,
      ),
      outputTemplate: 'Post by uji [POST1] - 2.%(ext)s',
      refreshUrl: 'https://www.instagram.com/p/POST1/',
      playlistIndex: 2,
    );

    final restored = DownloadJob.fromJson(
      jsonDecode(jsonEncode(job.toJson())) as Map<String, dynamic>,
    );
    expect(restored.playlistIndex, 2);
    expect(restored.option.args, containsAll(['--yes-playlist', '--playlist-items', '2']));
    expect(restored.outputTemplate, 'Post by uji [POST1] - 2.%(ext)s');
  });
}
