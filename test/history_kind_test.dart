import 'package:flutter_test/flutter_test.dart';
import 'package:yt_downloader/models/download_item.dart';
import 'package:yt_downloader/models/download_options.dart';

void main() {
  test('history keeps the media kind it was saved with', () {
    final item = HistoryItem(
      id: 'a',
      title: 'Lagu',
      uploader: 'Kanal',
      thumbnail: '',
      label: 'M4A (asli) · M4A',
      locator: 'content://1',
      mime: 'audio/mp4',
      bytes: 1000,
      savedAt: DateTime(2026, 1, 1),
      duration: const Duration(seconds: 200),
      kind: DownloadKind.audioOnly,
    );

    // Round-tripping through JSON is what the app persists.
    final restored = HistoryItem.fromJson(item.toJson());
    expect(restored.kind, DownloadKind.audioOnly);
    expect(restored.label, 'M4A (asli) · M4A');
    expect(restored.bytes, 1000);
  });

  test('entries saved before the kind existed fall back to the mime type', () {
    final audio = HistoryItem.fromJson({
      'id': 'b',
      'title': 'Lagu lama',
      'mime': 'audio/mpeg',
      'locator': 'content://2',
    });
    final video = HistoryItem.fromJson({
      'id': 'c',
      'title': 'Video lama',
      'mime': 'video/mp4',
      'locator': 'content://3',
    });

    expect(audio.kind, DownloadKind.audioOnly);
    expect(video.kind, DownloadKind.videoAudio);
  });
}
