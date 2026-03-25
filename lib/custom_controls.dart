import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import 'controller.dart';

// ─────────────────────────────────────────────────────────────
//  CustomControls
//
//  A fully custom controls overlay that sits on top of the
//  VideoPlayer widget inside a Stack.
//
//  Features:
//   • Auto-hide after 3 s of inactivity
//   • Play / Pause with animated icon
//   • Seek bar with buffer indicator
//   • Skip ±10 s on double-tap (left / right half)
//   • Pinch-to-zoom for aspect ratio fit
//   • Horizontal drag for seek
//   • Quality selector sheet
//   • Playback rate selector
//   • Caption track selector
//   • Fullscreen toggle
//   • Volume slider
// ─────────────────────────────────────────────────────────────

class CustomControls extends StatefulWidget {
  const CustomControls({super.key});

  @override
  State<CustomControls> createState() => _CustomControlsState();
}

class _CustomControlsState extends State<CustomControls>
    with SingleTickerProviderStateMixin {
  bool _visible = true;
  Timer? _hideTimer;
  late AnimationController _fadeController;
  late Animation<double> _fade;

  // Drag seek
  bool _draggingSeek = false;
  double _dragSeekFraction = 0.0;

  // Pinch zoom
  double _scale = 1.0;
  double _baseScale = 1.0;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
      value: 1.0,
    );
    _fade = _fadeController;
    _resetHideTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _fadeController.dispose();
    super.dispose();
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), _hideControls);
  }

  void _showControls() {
    if (!_visible) {
      setState(() => _visible = true);
      _fadeController.forward();
    }
    _resetHideTimer();
  }

  void _hideControls() {
    if (_visible) {
      _fadeController.reverse().then((_) {
        if (mounted) setState(() => _visible = false);
      });
    }
  }

  void _toggleControls() {
    if (_visible) {
      _hideTimer?.cancel();
      _fadeController.reverse().then((_) {
        if (mounted) setState(() => _visible = false);
      });
    } else {
      _showControls();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<CustomYoutubePlayerController>();
    final isLoadingState =
        ctrl.state == YtPlayerState.loading ||
        ctrl.state == YtPlayerState.buffering;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,

      // ── Single tap: show/hide controls ─────────────────────
      onTap: _toggleControls,

      // ── Double-tap left / right: skip ──────────────────────
      onDoubleTapDown: (details) {
        final half = MediaQuery.of(context).size.width / 2;
        final isRight = details.globalPosition.dx > half;
        ctrl.skip(isRight ? 10 : -10);
        _showControls();

        // Flash skip indicator
        _showSkipIndicator(context, isRight, ctrl);
      },
      onDoubleTap: () {},

      // ── Horizontal drag: seek ──────────────────────────────
      onHorizontalDragStart: (details) {
        _draggingSeek = true;
        _dragSeekFraction =
            ctrl.position.inMilliseconds / ctrl.duration.inMilliseconds;
        _showControls();
      },
      onHorizontalDragUpdate: (details) {
        if (!_draggingSeek) return;
        final dx = details.delta.dx / MediaQuery.of(context).size.width;
        _dragSeekFraction = (_dragSeekFraction + dx).clamp(0.0, 1.0);
        setState(() {});
      },
      onHorizontalDragEnd: (details) {
        if (!_draggingSeek) return;
        _draggingSeek = false;
        final target = Duration(
          milliseconds: (_dragSeekFraction * ctrl.duration.inMilliseconds)
              .round(),
        );
        ctrl.seekTo(target);
      },

      // ── Pinch zoom: fit to screen ──────────────────────────
      onScaleStart: (details) {
        _baseScale = _scale;
      },
      onScaleUpdate: (details) {
        setState(() {
          _scale = (_baseScale * details.scale).clamp(1.0, 3.0);
        });
      },

      child: Stack(
        children: [
          // ── Video with pinch zoom ─────────────────────────
          Center(
            child: Transform.scale(scale: _scale, child: const _VideoSurface()),
          ),

          // ── Controls overlay (auto-hide) ──────────────────
          FadeTransition(
            opacity: _fade,
            child: !isLoadingState && _visible
                ? _ControlsOverlay(
                    ctrl: ctrl,
                    draggingSeek: _draggingSeek,
                    dragSeekFraction: _dragSeekFraction,
                    onSeekBarChanged: (v) {
                      setState(() => _dragSeekFraction = v);
                    },
                    onSeekBarDone: (v) {
                      _draggingSeek = false;
                      ctrl.seekTo(
                        Duration(
                          milliseconds: (v * ctrl.duration.inMilliseconds)
                              .round(),
                        ),
                      );
                    },
                    onInteract: _showControls,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  void _showSkipIndicator(
    BuildContext context,
    bool isForward,
    CustomYoutubePlayerController ctrl,
  ) {
    // Simple overlay scaffold message – replace with your preferred indicator
    final overlay = Overlay.of(context);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: isForward ? null : 40,
        right: isForward ? 40 : null,
        top: ctrl.isFullScreen ? 0 : -440,
        bottom: 0,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isForward
                      ? Icons.fast_forward_rounded
                      : Icons.fast_rewind_rounded,
                  color: Colors.white,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Text(
                  isForward ? '+10s' : '-10s',
                  style: const TextStyle(color: Colors.white, fontSize: 10),
                  //overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    Future.delayed(const Duration(milliseconds: 600), entry.remove);
  }
}

// ─────────────────────────────────────────────────────────────
//  Video surface widget
// ─────────────────────────────────────────────────────────────
class _VideoSurface extends StatelessWidget {
  const _VideoSurface();

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<CustomYoutubePlayerController>();
    final videoCtrl = ctrl.videoController;

    if (videoCtrl == null || !videoCtrl.value.isInitialized) {
      return const _VideoLoadingSkeleton();
    }

    return AspectRatio(
      aspectRatio: videoCtrl.value.aspectRatio,
      child: VideoPlayer(videoCtrl),
    );
  }
}

class _VideoLoadingSkeleton extends StatelessWidget {
  const _VideoLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0F0F10),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.white12,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.play_circle_outline,
                color: Colors.white54,
                size: 42,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Loading video...',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  Controls overlay layout
// ─────────────────────────────────────────────────────────────
class _ControlsOverlay extends StatelessWidget {
  final CustomYoutubePlayerController ctrl;
  final bool draggingSeek;
  final double dragSeekFraction;
  final ValueChanged<double> onSeekBarChanged;
  final ValueChanged<double> onSeekBarDone;
  final VoidCallback onInteract;

  const _ControlsOverlay({
    required this.ctrl,
    required this.draggingSeek,
    required this.dragSeekFraction,
    required this.onSeekBarChanged,
    required this.onSeekBarDone,
    required this.onInteract,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withOpacity(0.7),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withOpacity(0.8),
          ],
          stops: const [0.0, 0.2, 0.7, 1.0],
        ),
      ),
      child: Column(
        children: [
          // ── Top bar: title + settings ─────────────────────
          _TopBar(ctrl: ctrl, onInteract: onInteract),

          const Spacer(),

          // ── Center: play/pause + buffering ────────────────
          _CenterControls(ctrl: ctrl),

          const Spacer(),

          // ── Bottom: seek bar + bottom controls ────────────
          _BottomBar(
            ctrl: ctrl,
            draggingSeek: draggingSeek,
            dragSeekFraction: dragSeekFraction,
            onSeekBarChanged: onSeekBarChanged,
            onSeekBarDone: onSeekBarDone,
            onInteract: onInteract,
          ),
        ],
      ),
    );
  }
}

// ── Top bar ───────────────────────────────────────────────────
class _TopBar extends StatelessWidget {
  final CustomYoutubePlayerController ctrl;
  final VoidCallback onInteract;
  const _TopBar({required this.ctrl, required this.onInteract});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
      child: Row(
        children: [
          const Spacer(),
          // Quality button
          if (ctrl.availableQualities.length > 1 &&
              ctrl.metaData?.isLiveStream != true)
            _IconBtn(
              icon: Icons.hd,
              label: ctrl.currentQuality?.label ?? '',
              onTap: () {
                onInteract();
                _showQualitySheet(context, ctrl);
              },
            ),
          // Playback speed button
          _IconBtn(
            icon: Icons.speed,
            label: '${ctrl.playbackRate}x',
            onTap: () {
              onInteract();
              _showSpeedSheet(context, ctrl);
            },
          ),
        ],
      ),
    );
  }
}

// ── Center controls ───────────────────────────────────────────
class _CenterControls extends StatelessWidget {
  final CustomYoutubePlayerController ctrl;
  const _CenterControls({required this.ctrl});

  @override
  Widget build(BuildContext context) {
    if (ctrl.state == YtPlayerState.buffering ||
        ctrl.state == YtPlayerState.loading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (ctrl.state == YtPlayerState.error) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Colors.redAccent, size: 40),
          const SizedBox(height: 8),
          Text(
            ctrl.errorMessage ?? 'Playback error',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Rewind 10s
        GestureDetector(
          onTap: () => ctrl.skip(-10),
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.replay_10_rounded, color: Colors.white, size: 36),
          ),
        ),
        const SizedBox(width: 24),
        // Play / Pause
        GestureDetector(
          onTap: ctrl.togglePlayPause,
          child: Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Colors.white24,
              shape: BoxShape.circle,
            ),
            child: Icon(
              ctrl.state == YtPlayerState.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              color: Colors.white,
              size: 40,
            ),
          ),
        ),
        const SizedBox(width: 24),
        // Forward 10s
        GestureDetector(
          onTap: () => ctrl.skip(10),
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(
              Icons.forward_10_rounded,
              color: Colors.white,
              size: 36,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Bottom bar ────────────────────────────────────────────────
class _BottomBar extends StatelessWidget {
  final CustomYoutubePlayerController ctrl;
  final bool draggingSeek;
  final double dragSeekFraction;
  final ValueChanged<double> onSeekBarChanged;
  final ValueChanged<double> onSeekBarDone;
  final VoidCallback onInteract;

  const _BottomBar({
    required this.ctrl,
    required this.draggingSeek,
    required this.dragSeekFraction,
    required this.onSeekBarChanged,
    required this.onSeekBarDone,
    required this.onInteract,
  });

  @override
  Widget build(BuildContext context) {
    final dur = ctrl.duration;
    final pos = draggingSeek
        ? Duration(
            milliseconds: (dragSeekFraction * dur.inMilliseconds).round(),
          )
        : ctrl.position;

    final progress = dur.inMilliseconds > 0
        ? pos.inMilliseconds / dur.inMilliseconds
        : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Time + controls row
          Row(
            children: [
              // Time
              Text(
                '${_fmt(pos)} / ${_fmt(dur)}',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
              const Spacer(),
              // Mute
              _IconBtn(
                icon: ctrl.isMuted ? Icons.volume_off : Icons.volume_up,
                onTap: () {
                  onInteract();
                  ctrl.toggleMute();
                },
              ),
              // Fullscreen
              _IconBtn(
                icon: ctrl.isFullScreen
                    ? Icons.fullscreen_exit
                    : Icons.fullscreen,
                onTap: () {
                  onInteract();
                  if (ctrl.isFullScreen) {
                    ctrl.setFullScreen(false);
                    Navigator.of(context).maybePop();
                  } else {
                    ctrl.setFullScreen(true);
                  }
                },
              ),
            ],
          ),

          // Seek bar
          if (ctrl.metaData?.isLiveStream != true)
            SliderTheme(
              data: SliderThemeData(
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                trackHeight: 3,
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                activeTrackColor: Colors.red,
                inactiveTrackColor: Colors.white30,
                thumbColor: Colors.red,
                overlayColor: Colors.red.withOpacity(0.2),
              ),
              child: Slider(
                value: progress.clamp(0.0, 1.0),
                onChanged: (v) {
                  onInteract();
                  onSeekBarChanged(v);
                },
                onChangeEnd: onSeekBarDone,
              ),
            ),
        ],
      ),
    );
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}

// ── Reusable icon button for the overlay ─────────────────────
class _IconBtn extends StatelessWidget {
  final IconData icon;
  final String? label;
  final VoidCallback onTap;
  const _IconBtn({required this.icon, required this.onTap, this.label});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 22),
            if (label != null && label!.isNotEmpty) ...[
              const SizedBox(width: 2),
              Text(
                label!,
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  Bottom sheets: Quality / Speed / Captions
// ─────────────────────────────────────────────────────────────

void _showQualitySheet(
  BuildContext context,
  CustomYoutubePlayerController ctrl,
) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.grey[900],
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => _SelectionSheet(
      title: 'Quality',
      items: ctrl.availableQualities.map((q) => q.label).toList(),
      selected: ctrl.currentQuality?.label,
      onSelect: (label) {
        final q = ctrl.availableQualities.firstWhere((q) => q.label == label);
        ctrl.setQuality(q);
        Navigator.pop(context);
      },
    ),
  );
}

void _showSpeedSheet(BuildContext context, CustomYoutubePlayerController ctrl) {
  const rates = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.grey[900],
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => _SelectionSheet(
      title: 'Playback speed',
      items: rates.map((r) => '${r}x').toList(),
      selected: '${ctrl.playbackRate}x',
      onSelect: (label) {
        final rate = double.parse(label.replaceAll('x', ''));
        ctrl.setPlaybackRate(rate);
        Navigator.pop(context);
      },
    ),
  );
}

class _SelectionSheet extends StatelessWidget {
  final String title;
  final List<String> items;
  final String? selected;
  final ValueChanged<String> onSelect;

  const _SelectionSheet({
    required this.title,
    required this.items,
    required this.onSelect,
    this.selected,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.55,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            const Divider(color: Colors.white24, height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ListTile(
                    title: Text(
                      item,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    trailing: selected == item
                        ? const Icon(Icons.check, color: Colors.red, size: 20)
                        : null,
                    onTap: () => onSelect(item),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
