import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../l10n.dart';

/// Owner 19-Dec-2026: SEE VIDEO — the design's video plays right under its
/// photo (the photo stays on top, so colours can still be chosen).
///
/// Plays with sound, again and again. Tap = pause / play, corner button = full
/// screen. Nothing is downloaded before the customer asks for the video.
class DesignVideo extends StatefulWidget {
  final List<String> urls;
  const DesignVideo({super.key, required this.urls});

  @override
  State<DesignVideo> createState() => _DesignVideoState();
}

class _DesignVideoState extends State<DesignVideo> {
  VideoPlayerController? _c;
  int _i = 0;
  bool _failed = false;
  bool _full = false; // our own full-screen page is open: keep playing
  bool _held = false; // paused because another screen / box came on top

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    final old = _c;
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.urls[_i % widget.urls.length]));
    setState(() {
      _c = c;
      _failed = false;
    });
    unawaited(old?.dispose());
    try {
      await c.initialize().timeout(const Duration(seconds: 30));
      if (!mounted || _c != c) return;
      await c.setLooping(true);
      if (!mounted || _c != c) return;
      if (_covered) {
        _held = true;
      } else {
        await c.play();
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted && _c == c) setState(() => _failed = true);
    }
  }

  bool _covered = false;

  /// Another screen or box over this one: the song must not go on behind it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _covered = !(ModalRoute.isCurrentOf(context) ?? true) && !_full;
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    if (_covered && c.value.isPlaying) {
      _held = true;
      c.pause();
    } else if (!_covered && _held) {
      _held = false;
      c.play();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  void _toggle() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    c.value.isPlaying ? c.pause() : c.play();
  }

  Future<void> _fullScreen() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _full) return;
    _full = true;
    await showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.black,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, __) {
        final size = MediaQuery.sizeOf(ctx);
        // a wide video on an upright phone is turned, so it fills the screen
        final turn = c.value.aspectRatio > 1 && size.height > size.width;
        return SafeArea(
          child: Stack(children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggle,
                child: Center(
                  child: RotatedBox(
                    quarterTurns: turn ? 1 : 0,
                    child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                key: const ValueKey('video-full-close'),
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 30),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ]),
        );
      },
    );
    _full = false;
  }

  Widget _corner(IconData icon, VoidCallback onTap, Key key) => IconButton.filled(
        key: key,
        style: IconButton.styleFrom(backgroundColor: Colors.black54),
        icon: Icon(icon, color: Colors.white, size: 24),
        onPressed: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed || c == null) {
      return Center(
        child: TextButton.icon(
          key: const ValueKey('video-retry'),
          onPressed: _open,
          icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          label: Text(t('The video did not open — tap to retry', 'वीडियो नहीं खुला — फिर से दबाएँ'),
              style: const TextStyle(color: Colors.white)),
        ),
      );
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: c,
      builder: (context, v, _) {
        if (v.hasError) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _c == c && !_failed) setState(() => _failed = true);
          });
        }
        if (!v.isInitialized) {
          return const Center(key: ValueKey('video-loading'), child: CircularProgressIndicator(color: Colors.white));
        }
        return Stack(alignment: Alignment.center, children: [
          GestureDetector(
            key: const ValueKey('video-picture'),
            onTap: _toggle,
            child: AspectRatio(
              aspectRatio: v.aspectRatio,
              child: Stack(alignment: Alignment.center, children: [
                VideoPlayer(c),
                if (v.isPlaying && v.isBuffering) const CircularProgressIndicator(color: Colors.white),
                if (!v.isPlaying)
                  const IgnorePointer(
                    child: CircleAvatar(
                      radius: 28,
                      backgroundColor: Colors.black54,
                      child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: VideoProgressIndicator(c,
                      allowScrubbing: true, colors: const VideoProgressColors(playedColor: Color(0xFFE0B354))),
                ),
              ]),
            ),
          ),
          Positioned(top: 2, right: 6, child: _corner(Icons.fullscreen_rounded, _fullScreen, const ValueKey('video-full'))),
          if (widget.urls.length > 1)
            Positioned(
              top: 2,
              left: 6,
              child: _corner(Icons.skip_next_rounded, () {
                _i++;
                _open();
              }, const ValueKey('video-next')),
            ),
        ]);
      },
    );
  }
}
