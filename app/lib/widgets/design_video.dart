import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../l10n.dart';

/// Owner 19-Dec-2026 (his last word): SEE VIDEO plays right under the design's
/// photo, CLOSE VIDEO comes below the video. One slim row under the picture:
/// 5 s back, pause / play, 5 s forward, a line to drag, full screen. A tap on
/// the picture pauses / plays.
class DesignVideo extends StatefulWidget {
  final List<String> urls;
  const DesignVideo({super.key, required this.urls});

  @override
  State<DesignVideo> createState() => _DesignVideoState();
}

/// Height of the slim player row (the select screen keeps room for it).
const double kPlayerRowHeight = 48;

class _DesignVideoState extends State<DesignVideo> {
  VideoPlayerController? _c;
  int _i = 0;
  bool _failed = false;
  bool _full = false; // our own full screen is open: the video goes on there
  bool _covered = false, _held = false; // another screen is on top: the song stops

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

  Future<void> _fullScreen() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _full) return;
    _full = true;
    await showDesignVideo(context, c);
    _full = false;
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed || c == null) return Center(child: _retryButton(_open));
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
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('video-inline-picture'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => v.isPlaying ? c.pause() : c.play(),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: v.aspectRatio,
                      child: Stack(alignment: Alignment.center, children: [
                        VideoPlayer(c),
                        if (v.isPlaying && v.isBuffering) const CircularProgressIndicator(color: Colors.white),
                      ]),
                    ),
                  ),
                ),
              ),
              if (widget.urls.length > 1)
                Positioned(
                  top: 4,
                  left: 6,
                  child: FilledButton.icon(
                    key: const ValueKey('video-next'),
                    style: FilledButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                    icon: const Icon(Icons.skip_next_rounded),
                    label: Text('${_i % widget.urls.length + 1} / ${widget.urls.length}'),
                    onPressed: () {
                      _i++;
                      _open();
                    },
                  ),
                ),
            ]),
          ),
          _PlayerBar(c, wide: false, onFull: _fullScreen),
        ]);
      },
    );
  }
}

Widget _retryButton(VoidCallback again) => TextButton.icon(
      key: const ValueKey('video-retry'),
      onPressed: again,
      icon: const Icon(Icons.refresh_rounded, color: Colors.white),
      label: Text(t('The video did not open — tap to retry', 'वीडियो नहीं खुला — फिर से दबाएँ'),
          style: const TextStyle(color: Colors.white)),
    );

/// Full screen of the same video, going on where it is — only the video, in
/// the middle of a black screen.
///
/// Tap = the player bar comes / goes (it also goes by itself after 3 seconds):
/// 5 s back, pause / play, 5 s forward, a line to drag, the time, ROTATE and
/// ✕. The phone turned sideways turns the video too; ROTATE does the same for
/// a phone whose own rotation is switched off. Pull down = close.
Future<void> showDesignVideo(BuildContext context, VideoPlayerController c) {
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (_, __, ___) => DesignVideoPage(c),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  ));
}

class DesignVideoPage extends StatefulWidget {
  final VideoPlayerController c; // belongs to the video under the photo
  const DesignVideoPage(this.c, {super.key});

  @override
  State<DesignVideoPage> createState() => _DesignVideoPageState();
}

class _DesignVideoPageState extends State<DesignVideoPage> {
  VideoPlayerController get _c => widget.c;
  bool _turned = false; // ROTATE pressed (an upright phone shows the video sideways)
  bool _bar = true; // player bar + ✕ are on the screen
  bool _touching = false; // a finger is on the bar: it stays
  Timer? _hide;
  bool _covered = false, _held = false; // another screen is on top: the song stops

  @override
  void initState() {
    super.initState();
    // the app itself is upright only (main.dart); the video may turn
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _hideLater();
  }

  /// Back to upright before the design's page is seen again.
  void _upright() => SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _covered = !(ModalRoute.isCurrentOf(context) ?? true);
    final c = _c;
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
    _hide?.cancel();
    _upright();
    super.dispose();
  }

  /// Bar on the screen, and away again after 3 seconds — never while the
  /// video is paused or a finger is on the bar.
  void _show() {
    if (!mounted) return;
    setState(() => _bar = true);
    _hideLater();
  }

  void _hideLater() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (_touching || !_c.value.isPlaying) return _hideLater();
      setState(() => _bar = false);
    });
  }

  void _tap() {
    if (_bar && _c.value.isPlaying) {
      _hide?.cancel();
      setState(() => _bar = false);
    } else {
      _show();
    }
  }

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final sideways = size.width > size.height; // the phone itself is turned
    final c = _c;
    final turned = _turned && !sideways;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _upright();
      },
      child: Scaffold(
        key: const ValueKey('design-video'),
        backgroundColor: Colors.black,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: SafeArea(
            child: RotatedBox(
              quarterTurns: turned ? 1 : 0,
              child: Stack(children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('video-picture'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _tap,
                    onVerticalDragEnd: (d) {
                      if ((d.primaryVelocity ?? 0) > 700) _close();
                    },
                    child: Center(child: _picture(c)),
                  ),
                ),
                if (_bar)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Listener(
                      onPointerDown: (_) => _touching = true,
                      onPointerUp: (_) => _letGo(),
                      onPointerCancel: (_) => _letGo(),
                      child: _PlayerBar(
                        c,
                        wide: sideways || turned,
                        // only where turning makes the video bigger
                        onTurn: !sideways && (turned || c.value.aspectRatio > 1)
                            ? () => setState(() => _turned = !_turned)
                            : null,
                      ),
                    ),
                  ),
                if (_bar)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton.filled(
                      key: const ValueKey('video-close'),
                      tooltip: t('Close', 'बंद करें'),
                      style: IconButton.styleFrom(backgroundColor: Colors.black54),
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 30),
                      onPressed: _close,
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  void _letGo() {
    _touching = false;
    _hideLater();
  }

  Widget _picture(VideoPlayerController c) => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: c,
        child: VideoPlayer(c),
        builder: (_, v, video) {
          return AspectRatio(
            aspectRatio: v.aspectRatio,
            child: Stack(alignment: Alignment.center, children: [
              video!,
              if (v.isPlaying && v.isBuffering) const CircularProgressIndicator(color: Colors.white),
            ]),
          );
        },
      );
}

/// 5 s back · pause / play · 5 s forward · line to drag · time · ROTATE.
class _PlayerBar extends StatefulWidget {
  final VideoPlayerController c;
  final bool wide; // sideways: everything in one row
  final VoidCallback? onTurn;
  final VoidCallback? onFull; // given = the slim row under the design's photo
  const _PlayerBar(this.c, {required this.wide, this.onTurn, this.onFull});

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

  Widget _btn(String key, IconData icon, String tip, VoidCallback onTap, {double size = 32}) => IconButton(
        key: ValueKey(key),
        tooltip: tip,
        padding: EdgeInsets.zero,
        constraints: widget.onFull != null
            ? const BoxConstraints.tightFor(width: 46, height: kPlayerRowHeight)
            : const BoxConstraints.tightFor(width: 56, height: 56),
        icon: Icon(icon, color: Colors.white, size: size),
        onPressed: onTap,
      );

  @override
  Widget build(BuildContext context) => Container(
        color: widget.onFull != null ? const Color(0xFF1B1A18) : const Color(0x99000000),
        padding: widget.onFull != null ? const EdgeInsets.symmetric(horizontal: 4) : const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: widget.c,
          builder: (context, v, _) {
            final end = v.duration.inMilliseconds.toDouble();
            final at = (_drag ?? v.position.inMilliseconds.toDouble()).clamp(0.0, end);
            final line = _line(at, end);
            final clock = Text('${_clock(at)} / ${_clock(end)}',
                textScaler: TextScaler.noScaling,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontFeatures: [FontFeature.tabularFigures()]));
            final buttons = [
              _btn('video-back', Icons.replay_5_rounded, t('5 seconds back', '5 सेकंड पीछे'), () => _step(-5)),
              _btn('video-play', v.isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                  v.isPlaying ? t('Pause', 'रोकें') : t('Play', 'चलाएँ'),
                  () => v.isPlaying ? widget.c.pause() : widget.c.play(), size: widget.onFull != null ? 40 : 50),
              _btn('video-forward', Icons.forward_5_rounded, t('5 seconds forward', '5 सेकंड आगे'), () => _step(5)),
            ];
            final turn = widget.onTurn == null
                ? const SizedBox(width: 8)
                : TextButton.icon(
                    key: const ValueKey('video-turn'),
                    style: TextButton.styleFrom(
                        foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 6)),
                    onPressed: widget.onTurn,
                    icon: const Icon(Icons.screen_rotation_rounded, size: 24),
                    label: Text(t('ROTATE', 'घुमाएँ'),
                        maxLines: 1,
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  );
            if (widget.onFull != null) {
              return SizedBox(
                height: kPlayerRowHeight,
                child: Row(children: [
                  ...buttons,
                  Expanded(child: line),
                  Text(_clock(at),
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()])),
                  _btn('video-full', Icons.fullscreen_rounded, t('Full screen', 'पूरी स्क्रीन'), widget.onFull!),
                ]),
              );
            }
            if (widget.wide) {
              return Row(children: [...buttons, Expanded(child: line), clock, const SizedBox(width: 8), turn]);
            }
            return Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(height: 32, child: line),
              Row(children: [
                Expanded(child: Padding(padding: const EdgeInsets.only(left: 12), child: clock)),
                ...buttons,
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(fit: BoxFit.scaleDown, child: turn),
                  ),
                ),
              ]),
            ]);
          },
        ),
      );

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
