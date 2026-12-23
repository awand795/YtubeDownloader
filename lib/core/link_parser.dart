import 'package:flutter/material.dart';

/// A service the app can read a link from.
enum LinkPlatform {
  youtube('YouTube', 'Video, Shorts, dan playlist', Icons.smart_display_rounded),
  instagram('Instagram', 'Reels, Story, carousel, dan postingan', Icons.camera_alt_outlined),
  tiktok('TikTok', 'Video, tanpa watermark, dan audio', Icons.music_note_rounded),
  facebook('Facebook', 'Video, Reels, dan tautan bagikan', Icons.public_rounded),
  x('X', 'Video dan GIF', Icons.alternate_email_rounded),
  pinterest('Pinterest', 'Video dan gambar', Icons.push_pin_outlined),
  reddit('Reddit', 'Video dan GIF', Icons.forum_outlined),
  linkedin('LinkedIn', 'Video postingan', Icons.business_center_outlined),
  snapchat('Snapchat', 'Spotlight publik', Icons.auto_awesome_rounded),
  vimeo('Vimeo', 'Video', Icons.videocam_outlined),
  dailymotion('Dailymotion', 'Video', Icons.play_circle_outline_rounded),
  twitch('Twitch', 'Klip dan VOD', Icons.live_tv_rounded),
  soundcloud('SoundCloud', 'Audio dan playlist', Icons.graphic_eq_rounded),
  likee('Likee', 'Video dan tautan pendek', Icons.music_video_outlined),
  bilibili('Bilibili', 'Video', Icons.ondemand_video_rounded),
  weibo('Weibo', 'Video dan foto', Icons.public_outlined),
  terabox('TeraBox', 'File dan folder berbagi', Icons.cloud_outlined);

  const LinkPlatform(this.label, this.hint, this.icon);

  final String label;
  final String hint;
  final IconData icon;
}

/// A link the app recognises, with the service it belongs to.
class LinkTarget {
  const LinkTarget({
    required this.platform,
    required this.url,
    required this.uri,
  });

  final LinkPlatform platform;
  final String url;
  final Uri uri;

  bool get isTerabox => platform == LinkPlatform.terabox;

  bool get isPlaylist {
    if (platform != LinkPlatform.youtube) return false;
    final list = uri.queryParameters['list'];
    return list != null && list.isNotEmpty;
  }

  bool get isYouTubeShortLink =>
      platform == LinkPlatform.youtube &&
      (uri.host.endsWith('youtu.be') || uri.path.startsWith('/shorts'));
}

const Map<LinkPlatform, List<String>> _roots = {
  LinkPlatform.youtube: [
    'youtube.com',
    'youtu.be',
    'youtube-nocookie.com',
  ],
  LinkPlatform.instagram: [
    'instagram.com',
    'instagr.am',
  ],
  LinkPlatform.facebook: [
    'facebook.com',
    'fb.watch',
    'fb.me',
    'fb.com',
  ],
  LinkPlatform.tiktok: [
    'tiktok.com',
  ],
  LinkPlatform.x: [
    'x.com',
    'twitter.com',
    't.co',
  ],
  LinkPlatform.reddit: [
    'reddit.com',
    'redd.it',
  ],
  LinkPlatform.linkedin: [
    'linkedin.com',
    'lnkd.in',
  ],
  LinkPlatform.snapchat: [
    'snapchat.com',
    't.snapchat.com',
  ],
  LinkPlatform.vimeo: [
    'vimeo.com',
  ],
  LinkPlatform.dailymotion: [
    'dailymotion.com',
    'dai.ly',
  ],
  LinkPlatform.twitch: [
    'twitch.tv',
  ],
  LinkPlatform.soundcloud: [
    'soundcloud.com',
    'snd.sc',
  ],
  LinkPlatform.likee: [
    'likee.video',
    'likee.com',
  ],
  LinkPlatform.bilibili: [
    'bilibili.com',
    'b23.tv',
    'bilibili.tv',
  ],
  LinkPlatform.weibo: [
    'weibo.com',
    'weibo.cn',
  ],
  LinkPlatform.terabox: [
    'terabox.com',
    '1024terabox.com',
    'terabox.app',
    'teraboxapp.com',
    '1024tera.com',
    'terasharelink.com',
    'terafileshare.com',
    '4funbox.com',
    'mirrobox.com',
    'nephobox.com',
    'momerybox.com',
    'terabox.club',
    'freeterabox.com',
    'teraboxshare.com',
    'teraboxlink.com',
    'terabox.cc',
    'terabox.io',
    'terabox.net',
    'terabox.pro',
  ],
};

final _bareYouTubeId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _domainLike = RegExp(r'^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(:\d+)?([/?#].*)?$');
final _urlPattern = RegExp("https?://[^\\s<>\"']+");

/// Share captions often put punctuation right after a link, like
/// "https://youtu.be/abc." or "(https://vt.tiktok.com/xyz)".
const _trailingPunctuation = {
  '.', ',', ';', ':', '!', '?', ')', ']', '}', '"', "'",
};

String _cleanCandidate(String raw) {
  var text = raw.trim();
  while (text.isNotEmpty && _trailingPunctuation.contains(text[text.length - 1])) {
    text = text.substring(0, text.length - 1);
  }
  return text.trim();
}

/// Finds a supported service link inside free text (a paste, a share sheet
/// payload, or a message that also contains words). When the text holds
/// several links, the first supported one wins.
LinkTarget? findLink(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;

  if (_bareYouTubeId.hasMatch(text)) {
    return LinkTarget(
      platform: LinkPlatform.youtube,
      url: 'https://www.youtube.com/watch?v=$text',
      uri: Uri.parse('https://www.youtube.com/watch?v=$text'),
    );
  }

  for (final match in _urlPattern.allMatches(text)) {
    final target = detectLink(match.group(0)!);
    if (target != null) return target;
  }
  // Bare domains such as "instagram.com/reel/..." without a scheme.
  return detectLink(text);
}

/// Finds every supported service link inside free text (a paste with several
/// links, one per line or separated by spaces), in order and without duplicates.
List<LinkTarget> findLinks(String input) {
  final text = input.trim();
  if (text.isEmpty) return const [];
  final results = <LinkTarget>[];
  final seen = <String>{};
  void add(LinkTarget? target) {
    if (target == null) return;
    if (seen.add(target.url)) results.add(target);
  }

  if (!text.contains(RegExp(r'\s')) && _bareYouTubeId.hasMatch(text)) {
    add(findLink(text));
    return results;
  }
  for (final match in _urlPattern.allMatches(text)) {
    add(detectLink(match.group(0)!));
  }
  if (results.isEmpty) {
    // Bare domains without a scheme, e.g. "instagram.com/reel/x".
    for (final token in text.split(RegExp(r'\s+'))) {
      add(detectLink(token));
    }
  }
  return results;
}

/// Returns the recognised target for [input], or null when the text is not a
/// link to a supported service (e.g. a search keyword).
LinkTarget? detectLink(String input) {
  var text = _cleanCandidate(input);
  if (text.isEmpty) return null;
  if (text.contains(RegExp(r'\s'))) {
    for (final match in _urlPattern.allMatches(text)) {
      final target = detectLink(match.group(0)!);
      if (target != null) return target;
    }
    return null;
  }
  if (!text.startsWith('http://') && !text.startsWith('https://')) {
    if (!_domainLike.hasMatch(text)) return null;
    text = 'https://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  final host = normalizeHost(uri.host);
  for (final entry in _roots.entries) {
    for (final root in entry.value) {
      if (host == root || host.endsWith('.$root')) {
        return LinkTarget(platform: entry.key, url: text, uri: uri);
      }
    }
  }
  // Pinterest uses many country domains (pinterest.co.uk, pinterest.de, ...).
  if (host == 'pin.it' || host.startsWith('pinterest.')) {
    return LinkTarget(platform: LinkPlatform.pinterest, url: text, uri: uri);
  }
  return null;
}

/// Strips common mobile/www prefixes so hosts can be compared by root domain.
String normalizeHost(String host) {
  var value = host.toLowerCase();
  const prefixes = ['www.', 'm.', 'mobile.', 'music.', 'web.', 'mbasic.'];
  var changed = true;
  while (changed) {
    changed = false;
    for (final prefix in prefixes) {
      if (value.startsWith(prefix)) {
        value = value.substring(prefix.length);
        changed = true;
      }
    }
  }
  return value;
}

/// Normalised link text for supported services, or null for a keyword.
String? normalizeSupportedLink(String input) => detectLink(input)?.url;
