import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'controller.dart';
import 'custom_controls.dart';

// ─────────────────────────────────────────────────────────────
//  CustomYoutubePlayer
//
//  Inline player — always bounded by AspectRatio.
//  Fullscreen is handled by pushing a dedicated PageRoute so
//  the Stack always has concrete constraints (never infinite).
// ─────────────────────────────────────────────────────────────

class CustomYoutubePlayer extends StatefulWidget {
  final String? videoId;
  final double aspectRatio;
  final Color backgroundColor;

  const CustomYoutubePlayer({
    super.key,
    this.videoId,
    this.aspectRatio = 16 / 9,
    this.backgroundColor = Colors.black,
  });

  @override
  State<CustomYoutubePlayer> createState() => _CustomYoutubePlayerState();
}

class _CustomYoutubePlayerState extends State<CustomYoutubePlayer> {
  // Guard so we don't push the route twice if the flag fires multiple times
  bool _fullscreenRouteActive = false;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.videoId != null && mounted) {
        context.read<CustomYoutubePlayerController>().load(widget.videoId!);
      }
    });
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<CustomYoutubePlayerController>();

    // Watch fullscreen flag and push/restore after the current frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ctrl.isFullScreen && !_fullscreenRouteActive) {
        _enterFullscreen(ctrl);
      }
    });

    // Inline player — AspectRatio provides bounded height
    return AspectRatio(
      aspectRatio: widget.aspectRatio,
      child: _PlayerBody(backgroundColor: widget.backgroundColor),
    );
  }

  Future<void> _enterFullscreen(CustomYoutubePlayerController ctrl) async {
    _fullscreenRouteActive = true;

    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    if (!mounted) return;

    // Push a fullscreen route that shares the SAME controller instance —
    // playback continues uninterrupted.
    await Navigator.of(context).push(_FullscreenRoute(ytcontroller: ctrl));

    // ── Back from fullscreen ──────────────────────────────────
    _fullscreenRouteActive = false;

    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);

    // Sync flag in case the user pressed the system back button
    if (mounted) ctrl.setFullScreen(false);
  }
}

// ─────────────────────────────────────────────────────────────
//  _PlayerBody
//
//  The actual video + controls Stack.
//  Used both in the inline AspectRatio and the fullscreen
//  Scaffold — in both cases the parent provides bounded
//  constraints, so StackFit.expand is always safe.
// ─────────────────────────────────────────────────────────────
class _PlayerBody extends StatelessWidget {
  final Color backgroundColor;
  const _PlayerBody({required this.backgroundColor});

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<CustomYoutubePlayerController>();

    // LayoutBuilder lets us assert concrete bounds and gives the
    // Stack explicit width/height — eliminates infinite-height errors.
    return ColoredBox(
      color: backgroundColor,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SizedBox(
            width: constraints.maxWidth,
            // If maxHeight is still infinite (e.g. inside an unbounded
            // Column), fall back to a 16:9 height derived from the width.
            height: constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : constraints.maxWidth * (9 / 16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Spinner while loading
                // if (ctrl.state == YtPlayerState.loading ||
                //     ctrl.state == YtPlayerState.idle)
                //   const Center(
                //     child: CircularProgressIndicator(color: Colors.white),
                //   ),

                // Controls overlay (contains the VideoPlayer surface)
                const CustomControls(),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  _FullscreenRoute
//
//  A PageRoute that fills the screen. Uses Provider.value to
//  pass the existing controller — no new controller, no stutter.
// ─────────────────────────────────────────────────────────────
class _FullscreenRoute extends PageRoute<void> {
  final CustomYoutubePlayerController ytcontroller;

  _FullscreenRoute({required this.ytcontroller});

  @override
  Color get barrierColor => Colors.black;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return ChangeNotifierProvider<CustomYoutubePlayerController>.value(
      value: ytcontroller,
      child: const _FullscreenPage(),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(opacity: animation, child: child);
  }
}

// ─────────────────────────────────────────────────────────────
//  _FullscreenPage
//
//  Scaffold gives the _PlayerBody a concrete, bounded size equal
//  to the full screen — no infinite constraints possible.
// ─────────────────────────────────────────────────────────────
class _FullscreenPage extends StatelessWidget {
  const _FullscreenPage();

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<CustomYoutubePlayerController>();

    return WillPopScope(
      onWillPop: () async {
        ctrl.setFullScreen(false);
        return true;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          // Keep video edge-to-edge in landscape
          top: false,
          bottom: false,
          child: _PlayerBody(backgroundColor: Colors.black),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  _MetaChip  — author + view count badge
// ─────────────────────────────────────────────────────────────
class _MetaChip extends StatelessWidget {
  final YtVideoMetaData meta;
  const _MetaChip(this.meta);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.person_outline, color: Colors.white70, size: 14),
          const SizedBox(width: 4),
          Text(
            meta.author,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          if (meta.viewCount > 0) ...[
            const SizedBox(width: 8),
            Text(
              '${_formatViews(meta.viewCount)} views',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  String _formatViews(int count) {
    if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
    return count.toString();
  }
}

// ─────────────────────────────────────────────────────────────
//  PlayerPage  — convenience full demo screen
// ─────────────────────────────────────────────────────────────
class PlayerPage extends StatelessWidget {
  final String videoId;
  const PlayerPage({super.key, required this.videoId});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => CustomYoutubePlayerController(),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text(
            'Now Playing',
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // AspectRatio ensures bounded height inside the Column
            CustomYoutubePlayer(videoId: videoId),
            const Expanded(
              child: SingleChildScrollView(child: _VideoInfoPanel()),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  _VideoInfoPanel  — title, author, captions info
// ─────────────────────────────────────────────────────────────
class _VideoInfoPanel extends StatelessWidget {
  const _VideoInfoPanel();

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<CustomYoutubePlayerController>();
    final meta = ctrl.metaData;

    if (meta == null || ctrl.state == YtPlayerState.loading) {
      return const _InfoSkeleton();
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            meta.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          _InfoSection(
            title: 'Overview',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Author: ${meta.author}',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  'Video ID: ${meta.videoId}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Channel ID: ${meta.channelId}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Duration: ${_fmtDuration(meta.duration)}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Views: ${_formatViews(meta.viewCount)}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Live Stream: ${meta.isLiveStream ? 'Yes' : 'No'}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  'Thumbnail URL: ${meta.thumbnailUrl}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _InfoSection(
            title: 'Playback Data',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Current Quality: ${ctrl.currentQuality?.label ?? 'Unknown'}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Available Qualities: ${ctrl.availableQualities.isEmpty ? 'None' : ctrl.availableQualities.map((q) => q.label).join(', ')}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  'Playback Speed: ${ctrl.playbackRate}x',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                // Text(
                //   'Captions: ${ctrl.captionTracks.isEmpty ? 'None' : ctrl.captionTracks.map((t) => t.languageName).join(', ')}',
                //   style: const TextStyle(color: Colors.white60, fontSize: 12),
                // ),
              ],
            ),
          ),
          if (meta.description.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            _InfoSection(
              title: 'Description',
              child: SelectableText(
                meta.description,
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _fmtDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  String _formatViews(int count) {
    if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
    return count.toString();
  }
}

class _InfoSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _InfoSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _InfoSkeleton extends StatelessWidget {
  const _InfoSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          _SkeletonLine(width: 220, height: 18),
          SizedBox(height: 12),
          _SkeletonCard(),
          SizedBox(height: 10),
          _SkeletonCard(),
        ],
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SkeletonLine(width: 120, height: 12),
          SizedBox(height: 10),
          _SkeletonLine(width: double.infinity, height: 10),
          SizedBox(height: 8),
          _SkeletonLine(width: double.infinity, height: 10),
          SizedBox(height: 8),
          _SkeletonLine(width: 180, height: 10),
        ],
      ),
    );
  }
}

class _SkeletonLine extends StatelessWidget {
  final double width;
  final double height;

  const _SkeletonLine({required this.width, required this.height});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.25, end: 0.45),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOut,
      builder: (context, opacity, child) {
        return Opacity(opacity: opacity, child: child);
      },
      onEnd: () {},
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}
