import 'package:flutter_test/flutter_test.dart';
import 'package:yt_downloader/core/link_parser.dart';
import 'package:yt_downloader/models/download_options.dart';
import 'package:yt_downloader/models/video_info.dart';

void main() {
  test('detects every supported service from a pasted link', () {
    expect(detectLink('https://www.youtube.com/watch?v=abc123def45')?.platform, LinkPlatform.youtube);
    expect(detectLink('https://www.instagram.com/reel/C9xYzAbC123/')?.platform, LinkPlatform.instagram);
    expect(detectLink('https://m.facebook.com/reel/1234567890/')?.platform, LinkPlatform.facebook);
    expect(detectLink('https://fb.watch/abcdEFGH/')?.platform, LinkPlatform.facebook);
    expect(detectLink('https://vt.tiktok.com/ZSabc123/')?.platform, LinkPlatform.tiktok);
    expect(detectLink('https://www.terabox.com/s/1MTnoWrEuFn5fI-8FodH0Qw')?.platform, LinkPlatform.terabox);
    expect(detectLink('https://1024terabox.com/s/1abcdefghijk')?.platform, LinkPlatform.terabox);
  });

  test('detects the added services and country Pinterest domains', () {
    expect(detectLink('https://x.com/user/status/123456')?.platform, LinkPlatform.x);
    expect(detectLink('https://mobile.twitter.com/user/status/123456')?.platform, LinkPlatform.x);
    expect(detectLink('https://t.co/abc123')?.platform, LinkPlatform.x);
    expect(detectLink('https://www.pinterest.co.uk/pin/123/')?.platform, LinkPlatform.pinterest);
    expect(detectLink('https://pin.it/abc123')?.platform, LinkPlatform.pinterest);
    expect(detectLink('https://www.reddit.com/r/videos/comments/abc/title/')?.platform, LinkPlatform.reddit);
    expect(detectLink('https://v.redd.it/abc123')?.platform, LinkPlatform.reddit);
    expect(detectLink('https://www.linkedin.com/posts/user_post-123')?.platform, LinkPlatform.linkedin);
    expect(detectLink('https://www.snapchat.com/spotlight/abc123')?.platform, LinkPlatform.snapchat);
    expect(detectLink('https://vimeo.com/123456')?.platform, LinkPlatform.vimeo);
    expect(detectLink('https://www.dailymotion.com/video/x5kesuj')?.platform, LinkPlatform.dailymotion);
    expect(detectLink('https://clips.twitch.tv/FaintLightGullWholeWheat')?.platform, LinkPlatform.twitch);
    expect(detectLink('https://soundcloud.com/artist/track')?.platform, LinkPlatform.soundcloud);
    expect(detectLink('https://likee.video/@user/video/7093444807096327263')?.platform, LinkPlatform.likee);
    expect(detectLink('https://b23.tv/abc123')?.platform, LinkPlatform.bilibili);
    expect(detectLink('https://m.weibo.cn/status/4189191225395228')?.platform, LinkPlatform.weibo);
    expect(findLink('Cek ini https://x.com/a/status/1 lalu https://example.com')?.platform, LinkPlatform.x);
  });

  test('finds a link inside share-sheet text and turns ids into YouTube URLs', () {
    final shared = findLink('Cek reel ini https://www.instagram.com/reel/C9xYzAbC123/ keren');
    expect(shared?.platform, LinkPlatform.instagram);
    expect(shared?.url, 'https://www.instagram.com/reel/C9xYzAbC123/');

    final bare = findLink('abc123def45');
    expect(bare?.url, 'https://www.youtube.com/watch?v=abc123def45');

    expect(findLink('lofi hip hop'), isNull);
    expect(detectLink('https://example.com/video'), isNull);
  });

  test('picks the supported link from a share caption with punctuation', () {
    final caption =
        'Lihat promo ini! https://example.com/promo lalu tonton https://vt.tiktok.com/ZSabc123/?k=1. Seru!';
    final target = findLink(caption);
    expect(target?.platform, LinkPlatform.tiktok);
    expect(target?.url, 'https://vt.tiktok.com/ZSabc123/?k=1');

    expect(
      findLink('Cek (https://www.instagram.com/reel/C9xYzAbC123/)')?.url,
      'https://www.instagram.com/reel/C9xYzAbC123/',
    );
    expect(
      findLink('Nonton di https://youtu.be/abc123def45, seru!')?.platform,
      LinkPlatform.youtube,
    );
    expect(
      findLink('https://www.facebook.com/reel/1234567890\nBagikan via @app')?.platform,
      LinkPlatform.facebook,
    );
  });

  test('a YouTube watch link with a list is flagged as a playlist', () {
    final target = detectLink('https://www.youtube.com/watch?v=abc123def45&list=PL123');
    expect(target?.isPlaylist, isTrue);
    expect(detectLink('https://youtu.be/abc123def45')?.isPlaylist, isFalse);
  });

  test('combined-only formats (TikTok/IG) still offer Video + Audio', () {
    final info = VideoInfo.fromJson({
      'id': '7350000000000000000',
      'title': 'Reel uji',
      'webpage_url': 'https://www.tiktok.com/@uji/video/7350000000000000000',
      'extractor': 'TikTok',
      'formats': [
        {
          'format_id': 'download-1',
          'ext': 'mp4',
          'vcodec': 'h264',
          'acodec': 'aac',
          'height': 720,
          'width': 1280,
          'tbr': 1500,
          'filesize': 12000000,
          'protocol': 'https',
        },
        {
          'format_id': 'download-2',
          'ext': 'mp4',
          'vcodec': 'h264',
          'acodec': 'aac',
          'height': 540,
          'width': 960,
          'tbr': 900,
          'filesize': 7000000,
          'protocol': 'https',
        },
      ],
    });
    expect(info.platform, LinkPlatform.tiktok);

    final options = buildDownloadOptions(info, DownloadKind.videoAudio);
    expect(options.map((o) => o.title), ['720', '540']);
    expect(options.first.container, 'MP4');
    expect(options.first.merge, isFalse);
    expect(options.first.args, containsAll(['--remux-video', 'mp4']));
    expect(options.first.args[1], contains('b[height=720]'));
    expect(options.first.subtitle, contains('audio'));

    // There is no silent stream, so "Video saja" is hidden instead of wrong.
    expect(buildDownloadOptions(info, DownloadKind.videoOnly), isEmpty);

    final audio = buildDownloadOptions(info, DownloadKind.audioOnly);
    expect(audio.first.title, 'M4A (asli)');
    expect(audio.first.args, containsAll(['-x', '--audio-format', 'm4a']));
  });
}
