import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/formatters.dart';
import '../core/theme.dart';

/// Plays a finished download without leaving the app. Uses the platform player
/// (ExoPlayer) through `video_player`, so both video and audio files work.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.title,
    required this.locator,
    required this.mime,
    this.networkUrl,
    this.httpHeaders = const {},
  });

  /// Plays a remote stream (for example a TeraBox preview playlist) instead of
  /// a finished local file.
  const PlayerScreen.network({
    super.key,
    required this.title,
    required String url,
    this.httpHeaders = const {},
  })  : locator = url,
        mime = 'video/mp4',
        networkUrl = url;

  final String title;
  final String locator;
  final String mime;
  final String? networkUrl;
  final Map<String, String> httpHeaders;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final networkUrl = widget.networkUrl;
      final controller = networkUrl != null
          ? VideoPlayerController.networkUrl(
              Uri.parse(networkUrl),
              httpHeaders: widget.httpHeaders,
            )
          : widget.locator.startsWith('content://')
              ? VideoPlayerController.contentUri(Uri.parse(widget.locator))
              : VideoPlayerController.file(File(widget.locator));
      await controller.initialize();
      await controller.play();
      controller.addListener(_onTick);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Tidak bisa memutar berkas ini.\n$error');
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    super.dispose();
  }

  String _sizeLabel() {
    try {
      if (widget.locator.startsWith('content://')) return '';
      final file = File(widget.locator);
      return file.existsSync() ? formatBytes(file.lengthSync()) : '';
    } catch (_) {
      return '';
    }
  }

  String get _position => _format(_controller?.value.position);
  String get _duration => _format(_controller?.value.duration);

  String _format(Duration? value) {
    if (value == null || value.inSeconds <= 0) return '0:00';
    final minutes = value.inMinutes;
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final controller = _controller;
    final audioOnly = widget.mime.startsWith('audio');

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.5),
                        ),
                      )
                    : controller == null
                        ? const SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                          )
                        : audioOnly
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.graphic_eq_rounded, size: 64, color: c.mint),
                                  const SizedBox(height: 12),
                                  Text(
                                    widget.title,
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white, fontSize: 13),
                                  ),
                                  const SizedBox(height: 4),
                                  if (_sizeLabel().isNotEmpty)
                                    Text(
                                      _sizeLabel(),
                                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                                    ),
                                ],
                              )
                            : AspectRatio(
                                aspectRatio: controller.value.aspectRatio == 0
                                    ? 16 / 9
                                    : controller.value.aspectRatio,
                                child: VideoPlayer(controller),
                              ),
              ),
            ),
            if (controller != null && controller.value.isInitialized)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  children: [
                    VideoProgressIndicator(
                      controller,
                      allowScrubbing: !audioOnly,
                      colors: VideoProgressColors(
                        playedColor: c.accent,
                        bufferedColor: Colors.white24,
                        backgroundColor: Colors.white12,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    Row(
                      children: [
                        IconButton(
                          onPressed: () {
                            controller.value.isPlaying ? controller.pause() : controller.play();
                            setState(() {});
                          },
                          icon: Icon(
                            controller.value.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                          ),
                          tooltip: controller.value.isPlaying ? 'Jeda' : 'Putar',
                        ),
                        Text(
                          '$_position / $_duration',
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                        const Spacer(),
                        if (controller.value.isPlaying == false)
                          TextButton(
                            onPressed: () {
                              controller.seekTo(Duration.zero);
                              controller.play();
                              setState(() {});
                            },
                            child: const Text('Ulang'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
