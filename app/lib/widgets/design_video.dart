import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../l10n.dart';

/// Owner 19-Dec-2026: SEE VIDEO — the design's video plays right under its
/// photo (the photo stays on top, so colours can still be chosen).
///
/// Plays with sound, again and again. Owner 19-Dec (2): like a player — the
/// bar below the picture has 5 s back, pause / play, 5 s forward, a line to
/// drag, the time and full screen. A tap on the picture pauses / plays too.
/// Nothing is downloaded before the customer asks for the video.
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
              child: RotatedBox(
                quarterTurns: turn ? 1 : 0,
                child: Material(
                  color: Colors.black,
                  child: Column(children: [
                    Expanded(child: _picture(c)),
                    _PlayerBar(c),
                  ]),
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
        return Column(children: [
          Expanded(
            child: Stack(children: [
              Positioned.fill(child: _picture(c)),
              if (widget.urls.length > 1)
                Positioned(
                  top: 2,
                  right: 6,
                  child: IconButton.filled(
                    key: const ValueKey('video-next'),
                    style: IconButton.styleFrom(backgroundColor: Colors.black54),
                    icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 24),
                    onPressed: () {
                      _i++;
                      _open();
                    },
                  ),
                ),
            ]),
          ),
          _PlayerBar(c, onFull: _fullScreen),
        ]);
      },
    );
  }

  /// The moving picture; a tap pauses / plays.
  Widget _picture(VideoPlayerController c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: Center(
          child: AspectRatio(
            aspectRatio: c.value.aspectRatio,
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              child: VideoPlayer(c),
              builder: (_, v, video) => Stack(alignment: Alignment.center, children: [
                video!,
                if (v.isPlaying && v.isBuffering) const CircularProgressIndicator(color: Colors.white),
                if (!v.isPlaying)
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
                  ),
              ]),
            ),
          ),
        ),
      );
}

/// Height of the player bar (the select screen keeps this much room for it).
const double kPlayerBarHeight = 76;

/// 5 s back · pause / play · 5 s forward · line to drag · time · full screen.
class _PlayerBar extends StatefulWidget {
  final VideoPlayerController c;
  final VoidCallback? onFull; // null in full screen (it has its own ✕)
  const _PlayerBar(this.c, {this.onFull});

  @override
  State<_PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends State<_PlayerBar> {
  double? _drag; // where the finger is, in ms; null = not dragging
  bool _seeking = false;

  Future<void> _to(double ms) async {
    final end = widget.c.value.duration.inMilliseconds.toDouble();
    await widget.c.seekTo(Duration(milliseconds: ms.clamp(0.0, end).round()));
  }

  void _step(int seconds) => _to(widget.c.value.position.inMilliseconds + seconds * 1000.0);

  static String _clock(num ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _btn(String key, IconData icon, String tip, VoidCallback onTap, {double size = 28}) => IconButton(
        key: ValueKey(key),
        tooltip: tip,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 52, height: 48),
        icon: Icon(icon, color: Colors.white, size: size),
        onPressed: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final wide = widget.onFull == null; // full screen: everything in one row
    return Container(
      height: wide ? 52 : kPlayerBarHeight,
      color: const Color(0xFF1B1A18),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: widget.c,
        builder: (context, v, _) {
          final end = v.duration.inMilliseconds.toDouble();
          final at = (_drag ?? v.position.inMilliseconds.toDouble()).clamp(0.0, end);
          final line = _line(at, end);
          final clock = Text('${_clock(at)} / ${_clock(end)}',
              textScaler: TextScaler.noScaling,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]));
          final buttons = [
            _btn('video-back', Icons.replay_5_rounded, t('5 seconds back', '5 सेकंड पीछे'), () => _step(-5)),
            _btn('video-play', v.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                v.isPlaying ? t('Pause', 'रोकें') : t('Play', 'चलाएँ'),
                () => v.isPlaying ? widget.c.pause() : widget.c.play(), size: 42),
            _btn('video-forward', Icons.forward_5_rounded, t('5 seconds forward', '5 सेकंड आगे'), () => _step(5)),
          ];
          if (wide) {
            return Row(children: [...buttons, Expanded(child: line), clock, const SizedBox(width: 12)]);
          }
          return Column(children: [
            SizedBox(height: 28, child: line),
            Expanded(
              child: Row(children: [
                Expanded(child: Padding(padding: const EdgeInsets.only(left: 12), child: clock)),
                ...buttons,
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _btn('video-full', Icons.fullscreen_rounded, t('Full screen', 'पूरी स्क्रीन'), widget.onFull!),
                  ),
                ),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _line(double at, double end) => SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          activeTrackColor: const Color(0xFFE0B354),
          inactiveTrackColor: Colors.white30,
          thumbColor: const Color(0xFFE0B354),
          overlayColor: const Color(0x33E0B354),
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        ),
        child: Slider(
          key: const ValueKey('video-line'),
          max: end <= 0 ? 1 : end,
          value: end <= 0 ? 0 : at,
          onChangeStart: (x) => setState(() => _drag = x),
          onChanged: (x) async {
            setState(() => _drag = x);
            if (_seeking) return; // the picture follows the finger, one jump at a time
            _seeking = true;
            try {
              await _to(x);
            } finally {
              _seeking = false;
            }
          },
          onChangeEnd: (x) async {
            await _to(x);
            if (mounted) setState(() => _drag = null);
          },
        ),
      );
}
