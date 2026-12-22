import '../core/formatters.dart';
import 'video_info.dart';

/// What the user wants out of a link.
enum DownloadKind {
  videoAudio('Video + Audio', 'Audio disertakan'),
  videoOnly('Video saja', 'Tanpa suara'),
  audioOnly('Audio saja', 'M4A / MP3'),
  file('File', 'Berkas umum');

  const DownloadKind(this.label, this.hint);

  final String label;
  final String hint;
}

/// The media kinds offered on the quality picker, in tab order.
const mediaDownloadKinds = [
  DownloadKind.videoAudio,
  DownloadKind.videoOnly,
  DownloadKind.audioOnly,
];

/// One row in the quality list: a ready-to-run yt-dlp argument set.
class DownloadOption {
  const DownloadOption({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.container,
    required this.args,
    required this.ext,
    required this.mime,
    required this.bytes,
    required this.merge,
    this.outputTemplate,
  });

  final DownloadKind kind;

  /// e.g. `1080p`, `MP3 320 kbps`.
  final String title;

  /// e.g. `MP4 · H.264 · 30 fps`.
  final String subtitle;

  /// Short flag shown on the right, e.g. `Full HD`.
  final String badge;

  /// Container/ext label shown as a chip.
  final String container;

  /// yt-dlp arguments (already tokenised).
  final List<String> args;

  final String ext;
  final String mime;

  /// Rough output size, when yt-dlp reported one.
  final int? bytes;

  /// Video + audio merged from two streams (needs the ffmpeg phase).
  final bool merge;

  /// Optional output filename template (used for direct Terabox files).
  final String? outputTemplate;

  String get sizeLabel => bytes == null ? 'Ukuran tidak diketahui' : '± ${formatBytes(bytes)}';

  DownloadOption copyWith({
    List<String>? args,
    int? bytes,
    String? subtitle,
  }) {
    return DownloadOption(
      kind: kind,
      title: title,
      subtitle: subtitle ?? this.subtitle,
      badge: badge,
      container: container,
      args: args ?? this.args,
      ext: ext,
      mime: mime,
      bytes: bytes ?? this.bytes,
      merge: merge,
      outputTemplate: outputTemplate,
    );
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'title': title,
        'subtitle': subtitle,
        'badge': badge,
        'container': container,
        'args': args,
        'ext': ext,
        'mime': mime,
        'bytes': bytes,
        'merge': merge,
        'outputTemplate': outputTemplate,
      };

  factory DownloadOption.fromJson(Map<String, dynamic> json) {
    DownloadKind kind = DownloadKind.videoAudio;
    for (final value in DownloadKind.values) {
      if (value.name == json['kind']) kind = value;
    }
    final rawArgs = json['args'];
    return DownloadOption(
      kind: kind,
      title: (json['title'] as String?) ?? '',
      subtitle: (json['subtitle'] as String?) ?? '',
      badge: (json['badge'] as String?) ?? '',
      container: (json['container'] as String?) ?? '',
      args: rawArgs is List ? rawArgs.map((e) => e.toString()).toList() : const [],
      ext: (json['ext'] as String?) ?? '',
      mime: (json['mime'] as String?) ?? '*/*',
      bytes: (json['bytes'] as num?)?.toInt(),
      merge: json['merge'] == true,
      outputTemplate: json['outputTemplate'] as String?,
    );
  }
}

const _videoQoSLabels = {
  4320: '8K',
  2160: '4K',
  1440: '2K',
  1080: 'Full HD',
  720: 'HD',
  480: 'SD',
  360: '360p',
  240: '240p',
  144: '144p',
};

List<DownloadOption> buildDownloadOptions(VideoInfo info, DownloadKind kind) {
  switch (kind) {
    case DownloadKind.videoAudio:
      return _videoOptions(info, withAudio: true);
    case DownloadKind.videoOnly:
      return _videoOptions(info, withAudio: false);
    case DownloadKind.audioOnly:
      return _audioOptions(info);
    case DownloadKind.file:
      return const [];
  }
}

// ---------------------------------------------------------------- video side

List<DownloadOption> _videoOptions(VideoInfo info, {required bool withAudio}) {
  final bestAudio = _bestAudio(info);
  final allVideos = info.formats.where((f) => f.hasVideo).toList();
  final videos = allVideos.where((f) => (f.height ?? 0) > 0).toList();
  if (videos.isEmpty) {
    // LinkedIn, Pinterest and some Facebook/Instagram entries only ship files
    // without a reported resolution. Offer a single "Terbaik" choice instead
    // of hiding the post.
    if (allVideos.isEmpty) return const [];
    final fallback = allVideos.first;
    if (!withAudio) {
      final silent = allVideos.where((f) => !f.hasAudio).toList();
      if (silent.isEmpty) return const [];
      return [
        DownloadOption(
          kind: DownloadKind.videoOnly,
          title: 'Terbaik',
          subtitle: [
            'MP4',
            silent.first.videoCodecName,
            'tanpa audio',
          ].join(' · '),
          badge: 'Terbaik',
          container: 'MP4',
          args: [
            '-f',
            'b[ext=mp4]/b',
            '--remux-video',
            'mp4',
          ],
          ext: 'mp4',
          mime: 'video/mp4',
          bytes: silent.first.bytes,
          merge: false,
        ),
      ];
    }
    final combined = allVideos.where((f) => f.hasAudio).toList();
    final pick = combined.isNotEmpty ? combined.first : fallback;
    return [
      DownloadOption(
        kind: DownloadKind.videoAudio,
        title: 'Terbaik',
        subtitle: [
          'MP4',
          pick.videoCodecName,
          pick.hasAudio ? '${pick.audioCodecName} audio' : 'tanpa audio',
        ].join(' · '),
        badge: 'Terbaik',
        container: 'MP4',
        args: [
          '-f',
          'b[ext=mp4]/b',
          '--remux-video',
          'mp4',
        ],
        ext: 'mp4',
        mime: 'video/mp4',
        bytes: pick.bytes,
        merge: false,
      ),
    ];
  }

  // Some services (TikTok, Instagram, Facebook) only ship ready-made files that
  // already contain both picture and sound. Keep those per resolution so they
  // can still be offered as "Video + Audio".
  final videoOnlyPerHeight = <int, MediaFormat>{};
  final combinedPerHeight = <int, MediaFormat>{};
  for (final format in videos) {
    final height = format.height!;
    if (format.hasAudio) {
      final current = combinedPerHeight[height];
      if (current == null || _combinedScore(format) > _combinedScore(current)) {
        combinedPerHeight[height] = format;
      }
    } else {
      final current = videoOnlyPerHeight[height];
      if (current == null || _videoScore(format) > _videoScore(current)) {
        videoOnlyPerHeight[height] = format;
      }
    }
  }

  if (!withAudio) {
    // "Video saja" only makes sense when a silent stream really exists.
    final heights = videoOnlyPerHeight.keys.toList()..sort((a, b) => b.compareTo(a));
    if (heights.isEmpty) return const [];
    return [
      for (final height in heights)
        _videoOnlyOption(height, videoOnlyPerHeight[height]!, heights.first == height),
    ];
  }

  final heights = <int>{
    ...videoOnlyPerHeight.keys,
    ...combinedPerHeight.keys,
  }.toList()
    ..sort((a, b) => b.compareTo(a));

  final options = <DownloadOption>[];
  for (final height in heights) {
    final video = videoOnlyPerHeight[height];
    final combined = combinedPerHeight[height];

    // Separate video + audio streams give the best quality and are what
    // YouTube serves for most resolutions.
    if (video != null && bestAudio != null) {
      final size = (video.bytes != null || bestAudio.bytes != null)
          ? (video.bytes ?? 0) + (bestAudio.bytes ?? 0)
          : null;
      options.add(
        DownloadOption(
          kind: DownloadKind.videoAudio,
          title: '$height',
          subtitle: [
            'MP4',
            video.videoCodecName,
            '${bestAudio.audioCodecName} ${bestAudio.audioBitrateKbps ?? '?'} kbps',
            if (video.fps != null && video.fps! > 30) '${video.fps} fps',
          ].join(' · '),
          badge: _badge(height, heights.first),
          container: 'MP4',
          // Attribute selectors survive per-session format ids, which change
          // between the analyze call and the download call.
          args: [
            '-f',
            'bv*[height=$height][vcodec^=avc1]+ba[ext=m4a]'
                '/bv*[height=$height]+ba[ext=m4a]'
                '/bv*[height=$height]+ba'
                '/b[height=$height]',
            '--merge-output-format',
            'mp4',
          ],
          ext: 'mp4',
          mime: 'video/mp4',
          bytes: size,
          merge: true,
        ),
      );
      continue;
    }

    if (combined != null) {
      final container = combined.ext.isEmpty ? 'mp4' : combined.ext.toLowerCase();
      options.add(
        DownloadOption(
          kind: DownloadKind.videoAudio,
          title: '$height',
          subtitle: [
            container.toUpperCase(),
            combined.videoCodecName,
            '${combined.audioCodecName} audio',
            if (combined.fps != null && combined.fps! > 30) '${combined.fps} fps',
          ].join(' · '),
          badge: _badge(height, heights.first),
          container: container.toUpperCase(),
          // One ready-made file: let yt-dlp pick the best combined format at
          // this height and remux it to MP4 for compatibility.
          args: [
            '-f',
            'b[height=$height][ext=mp4]/b[height=$height]/b',
            '--remux-video',
            'mp4',
          ],
          ext: 'mp4',
          mime: 'video/mp4',
          bytes: combined.bytes,
          merge: false,
        ),
      );
      continue;
    }

    // Only a silent stream exists for this height and no audio stream was
    // reported; skip instead of pretending the file has sound.
  }
  return options;
}

String _badge(int height, int bestHeight) {
  final label = _videoQoSLabels[height] ?? '';
  return bestHeight == height ? '$label · Terbaik'.trim() : label;
}

DownloadOption _videoOnlyOption(int height, MediaFormat video, bool best) {
  return DownloadOption(
    kind: DownloadKind.videoOnly,
    title: '$height',
    subtitle: [
      'MP4',
      video.videoCodecName,
      if (video.fps != null && video.fps! > 30) '${video.fps} fps',
      'tanpa audio',
    ].join(' · '),
    badge: _badge(height, best ? height : -1),
    container: 'MP4',
    args: [
      '-f',
      'bv*[height=$height][ext=mp4][vcodec^=avc1]/bv*[height=$height][ext=mp4]/bv*[height=$height]/b[height=$height]',
      '--remux-video',
      'mp4',
    ],
    ext: 'mp4',
    mime: 'video/mp4',
    bytes: video.bytes,
    merge: false,
  );
}

int _videoScore(MediaFormat format) {
  var score = 0;
  // H.264/MP4 plays everywhere, including older TVs and WhatsApp previews.
  if (format.ext == 'mp4') score += 60;
  if (format.vcodec.toLowerCase().startsWith('avc')) score += 40;
  score += ((format.bitrateKbps ?? 0) / 100).round();
  return score;
}

int _combinedScore(MediaFormat format) {
  var score = _videoScore(format);
  score += ((format.bytes ?? 0) / (1024 * 1024)).round();
  return score;
}

MediaFormat? _bestAudio(VideoInfo info) {
  final audios = info.formats.where((f) => f.hasAudio && !f.hasVideo).toList();
  if (audios.isEmpty) return null;
  audios.sort((a, b) {
    final aScore = (a.ext == 'm4a' ? 1000 : 0) + (a.audioBitrateKbps ?? 0);
    final bScore = (b.ext == 'm4a' ? 1000 : 0) + (b.audioBitrateKbps ?? 0);
    return bScore.compareTo(aScore);
  });
  return audios.first;
}

// ---------------------------------------------------------------- audio side

List<DownloadOption> _audioOptions(VideoInfo info) {
  // Images or image-only posts have no sound to extract.
  if (!info.hasAudio && !info.hasVideo) return const [];
  final audio = _bestAudio(info);
  final duration = info.duration;
  final sourceKbps = audio?.audioBitrateKbps ?? 128;

  DownloadOption mp3(int kbps) {
    final estimate = duration == null
        ? null
        : estimateAudioBytes(bitrateKbps: kbps, duration: duration);
    return DownloadOption(
      kind: DownloadKind.audioOnly,
      title: 'MP3 $kbps kbps',
      subtitle: 'MP3 · 44.1 kHz · kompatibel di semua pemutar',
      badge: '',
      container: 'MP3',
      args: [
        '-f',
        'bestaudio/best',
        '-x',
        '--audio-format',
        'mp3',
        '--audio-quality',
        '${kbps}K',
      ],
      ext: 'mp3',
      mime: 'audio/mpeg',
      bytes: estimate,
      merge: false,
    );
  }

  return [
    DownloadOption(
      kind: DownloadKind.audioOnly,
      title: 'M4A (asli)',
      subtitle: audio?.audioBitrateKbps != null
          ? 'M4A · AAC $sourceKbps kbps · tanpa konversi'
          : 'M4A · AAC · diambil dari trek audio terbaik',
      badge: 'Terbaik',
      container: 'M4A',
      args: ['-f', 'bestaudio[ext=m4a]/bestaudio/best', '-x', '--audio-format', 'm4a'],
      ext: 'm4a',
      mime: 'audio/mp4',
      bytes: audio?.bytes ??
          estimateAudioBytes(bitrateKbps: sourceKbps, duration: duration),
      merge: false,
    ),
    mp3(320),
    mp3(192),
    mp3(128),
  ];
}

/// The row that should be pre-selected when a sheet opens: the best video up to
/// 1080p (the practical limit of most phones) or highest audio quality.
DownloadOption? defaultOption(List<DownloadOption> options, DownloadKind kind) {
  if (options.isEmpty) return null;
  if (kind != DownloadKind.videoAudio && kind != DownloadKind.videoOnly) {
    return options.first;
  }
  if (kind == DownloadKind.videoOnly) return options.first;
  for (final option in options) {
    final height = int.tryParse(option.title);
    if (height != null && height <= 1080) return option;
  }
  return options.first;
}
