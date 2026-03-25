import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Represents a single available stream quality
class StreamQuality {
  final String label; // e.g. "1080p", "720p", "360p"
  final String url;
  final int bitrate;
  final bool isAdaptive;

  const StreamQuality({
    required this.label,
    required this.url,
    required this.bitrate,
    this.isAdaptive = false,
  });
}

/// All video meta data exposed to the UI
class YtVideoMetaData {
  final String videoId;
  final String title;
  final String author;
  final String channelId;
  final String description;
  final Duration duration;
  final String thumbnailUrl;
  final bool isLiveStream;
  final int viewCount;

  const YtVideoMetaData({
    required this.videoId,
    required this.title,
    required this.author,
    required this.channelId,
    required this.description,
    required this.duration,
    required this.thumbnailUrl,
    required this.isLiveStream,
    required this.viewCount,
  });
}

/// Playback state enum
enum YtPlayerState {
  idle,
  loading,
  ready,
  playing,
  paused,
  buffering,
  ended,
  error,
}

/// ─────────────────────────────────────────────────────────────
///  CustomYoutubePlayerController
///
///  Drop-in ChangeNotifier. Owns:
///   • YoutubeExplode  – fetches streams + captions
///   • VideoPlayerController – actual native playback
///   • Quality switching (re-seeks to current position)
///   • Caption sync (polls position every 250 ms)
///   • Playback rate
///   • Volume
/// ─────────────────────────────────────────────────────────────
class CustomYoutubePlayerController extends ChangeNotifier {
  final YoutubeExplode _yt = YoutubeExplode();

  VideoPlayerController? _videoController;
  VideoPlayerController? get videoController => _videoController;

  // ── State ──────────────────────────────────────────────────
  YtPlayerState _state = YtPlayerState.idle;
  YtPlayerState get state => _state;

  YtVideoMetaData? _metaData;
  YtVideoMetaData? get metaData => _metaData;

  List<StreamQuality> _availableQualities = [];
  List<StreamQuality> get availableQualities => _availableQualities;

  StreamQuality? _currentQuality;
  StreamQuality? get currentQuality => _currentQuality;

  double _playbackRate = 1.0;
  double get playbackRate => _playbackRate;

  double _volume = 1.0;
  double get volume => _volume;

  bool _isMuted = false;
  bool get isMuted => _isMuted;

  bool _isFullScreen = false;
  bool get isFullScreen => _isFullScreen;

  Duration _position = Duration.zero;
  Duration get position => _position;

  Duration _duration = Duration.zero;
  Duration get duration => _duration;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  Timer? _positionTimer;

  // ── Public API ─────────────────────────────────────────────

  /// Load a YouTube video by ID or URL
  /// Priority: Fetch manifest + isLive flag → Start video playback → Load full metadata + captions in background
  Future<void> load(String videoIdOrUrl) async {
    _setState(YtPlayerState.loading);
    _clearError();

    try {
      final videoId = _extractVideoId(videoIdOrUrl);
      await _disposeVideoController();

      debugPrint('[Load] Starting video load for: $videoId');

      // 1. Fetch manifest + isLive flag in parallel (both needed for playback decision)
      debugPrint('[Load] Fetching stream manifest and video info...');
      final results = await Future.wait([
        _yt.videos.streamsClient.getManifest(videoId),
        _yt.videos.get(videoId).then((v) => v.isLive).catchError((_) => false),
      ]);

      final manifest = results[0] as StreamManifest;
      final isLive = results[1] as bool;

      // 2. Build quality list and start video playback IMMEDIATELY
      debugPrint('[Load] Building quality list (isLive: $isLive)...');
      if (isLive) {
        await _loadLiveStream(videoId);
      } else {
        await _loadVodStream(manifest);
      }

      debugPrint('[Load] Video playback initiated');

      // 3. Fetch full metadata in background (non-blocking)
      _loadMetadataInBackground(videoId);

      notifyListeners();
    } catch (e) {
      debugPrint('[Load] ERROR: Failed to load video: $e');
      _setError('Failed to load video: ${e.toString()}');
    }
  }

  Future<void> _loadMetadataInBackground(String videoId) async {
    try {
      debugPrint('[Metadata] Fetching video metadata in background...');
      final video = await _yt.videos.get(videoId);

      _metaData = YtVideoMetaData(
        videoId: videoId,
        title: video.title,
        author: video.author,
        channelId: video.channelId.value,
        description: video.description,
        duration: video.duration ?? Duration.zero,
        thumbnailUrl: video.thumbnails.highResUrl,
        isLiveStream: video.isLive,
        viewCount: video.engagement.viewCount,
      );

      _logLoadedVideoData(videoId);
      debugPrint('[Metadata] Loaded successfully');
      notifyListeners();
    } catch (e) {
      debugPrint('[Metadata] ERROR: Failed to fetch metadata: $e');
      // Metadata is non-critical; swallow error
    }
  }

  Future<void> _loadLiveStream(String videoId) async {
    // youtube_explode_dart exposes the HLS manifest URL for live streams
    final hlsManifest = await _yt.videos.streamsClient.getHttpLiveStreamUrl(
      VideoId(videoId),
    );

    _availableQualities = [
      StreamQuality(
        label: 'Auto (Live)',
        url: hlsManifest.toString(),
        bitrate: 0,
        isAdaptive: true,
      ),
    ];
    _currentQuality = _availableQualities.first;
    await _initVideoController(_currentQuality!.url);
  }

  Future<void> _loadVodStream(StreamManifest manifest) async {
    // Use only muxed streams (audio+video combined).
    // Video-only adaptive streams require separate audio merging which
    // the video_player plugin cannot do on its own.
    final muxed = manifest.muxed.sortByVideoQuality();

    _availableQualities = muxed.map((s) {
      final qualityName = s.videoQuality.name.replaceAll('videoQuality', '');
      return StreamQuality(
        label: qualityName,
        url: s.url.toString(),
        bitrate: s.bitrate.bitsPerSecond,
      );
    }).toList();

    // Default to best quality
    if (_availableQualities.isEmpty) {
      throw Exception('No playable muxed streams found (audio+video)');
    }

    _currentQuality = _availableQualities.first;
    debugPrint(
      '[Stream] Loading muxed stream: ${_currentQuality!.label} (${_currentQuality!.bitrate} bps)',
    );
    await _initVideoController(_currentQuality!.url);
  }

  void _logLoadedVideoData(String videoId) {
    final meta = _metaData;
    if (meta == null) return;

    debugPrint('========== Video Loaded ==========');
    debugPrint('videoId: ${meta.videoId}');
    debugPrint('requestedId: $videoId');
    debugPrint('title: ${meta.title}');
    debugPrint('author: ${meta.author}');
    debugPrint('channelId: ${meta.channelId}');
    debugPrint('duration: ${meta.duration}');
    debugPrint('thumbnailUrl: ${meta.thumbnailUrl}');
    debugPrint('isLiveStream: ${meta.isLiveStream}');
    debugPrint('viewCount: ${meta.viewCount}');
    debugPrint('descriptionLength: ${meta.description.length}');
    debugPrint(
      'availableQualities: ${_availableQualities.map((q) => q.label).join(', ')}',
    );
    debugPrint('activeQuality: ${_currentQuality?.label ?? 'none'}');
    debugPrint('==================================');
  }

  Future<void> _initVideoController(String url) async {
    try {
      debugPrint(
        '[Init] Creating VideoPlayerController for: ${url.split('?').first}',
      );
      _videoController = VideoPlayerController.networkUrl(Uri.parse(url));

      debugPrint('[Init] Initializing video player...');
      await _videoController!.initialize();
      _duration = _videoController!.value.duration;

      debugPrint(
        '[Init] Video initialized - Duration: ${_duration.inSeconds}s',
      );
      _videoController!.addListener(_onVideoControllerUpdate);
      await _videoController!.setPlaybackSpeed(_playbackRate);
      await _videoController!.setVolume(_isMuted ? 0 : _volume);
      await _videoController!.play();

      _setState(YtPlayerState.playing);
      _startPositionTimer();
      debugPrint('[Init] Playback started successfully');
    } catch (e) {
      debugPrint('[Init] ERROR: Failed to initialize video player: $e');
      rethrow;
    }
  }

  // ── Quality switching ──────────────────────────────────────

  Future<void> setQuality(StreamQuality quality) async {
    if (_currentQuality?.url == quality.url) return;

    final savedPosition = _videoController?.value.position ?? Duration.zero;
    final wasPlaying = _videoController?.value.isPlaying ?? false;

    _setState(YtPlayerState.loading);
    await _disposeVideoController();

    _currentQuality = quality;
    await _initVideoController(quality.url);

    // Restore position + play state after quality switch
    await _videoController!.seekTo(savedPosition);
    if (!wasPlaying) await _videoController!.pause();

    notifyListeners();
  }

  // ── Playback controls ──────────────────────────────────────

  Future<void> play() async {
    await _videoController?.play();
    _setState(YtPlayerState.playing);
  }

  Future<void> pause() async {
    await _videoController?.pause();
    _setState(YtPlayerState.paused);
  }

  Future<void> togglePlayPause() async {
    if (_state == YtPlayerState.playing) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> seekTo(Duration position) async {
    await _videoController?.seekTo(position);
    _position = position;
    notifyListeners();
  }

  /// Skip forward / backward by [seconds]
  Future<void> skip(int seconds) async {
    final target = _position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration ? _duration : target);
    await seekTo(clamped);
  }

  Future<void> setPlaybackRate(double rate) async {
    _playbackRate = rate;
    await _videoController?.setPlaybackSpeed(rate);
    notifyListeners();
  }

  Future<void> setVolume(double vol) async {
    _volume = vol.clamp(0.0, 1.0);
    _isMuted = false;
    await _videoController?.setVolume(_volume);
    notifyListeners();
  }

  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    await _videoController?.setVolume(_isMuted ? 0 : _volume);
    notifyListeners();
  }

  // ── Fullscreen ─────────────────────────────────────────────

  void setFullScreen(bool value) {
    _isFullScreen = value;
    notifyListeners();
  }

  // ── Internal helpers ───────────────────────────────────────

  void _onVideoControllerUpdate() {
    final ctrl = _videoController;
    if (ctrl == null) return;

    if (ctrl.value.hasError) {
      final errorMsg = ctrl.value.errorDescription ?? 'Unknown playback error';
      debugPrint('[Playback] ERROR: $errorMsg');
      _setError('Playback error: $errorMsg');
      return;
    }

    if (ctrl.value.isBuffering && _state != YtPlayerState.buffering) {
      _setState(YtPlayerState.buffering);
    } else if (!ctrl.value.isBuffering) {
      if (ctrl.value.isPlaying && _state != YtPlayerState.playing) {
        _setState(YtPlayerState.playing);
      } else if (!ctrl.value.isPlaying && _state == YtPlayerState.buffering) {
        _setState(YtPlayerState.paused);
      }
    }

    // Detect ended
    if (ctrl.value.position >= ctrl.value.duration &&
        ctrl.value.duration > Duration.zero &&
        !ctrl.value.isPlaying) {
      _setState(YtPlayerState.ended);
    }
  }

  void _startPositionTimer() {
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final pos = _videoController?.value.position;
      if (pos != null && pos != _position) {
        _position = pos;
        notifyListeners();
      }
    });
  }

  String _extractVideoId(String input) {
    // Handles: full URLs, youtu.be short links, and bare IDs
    final uri = Uri.tryParse(input);
    if (uri != null && uri.host.contains('youtube')) {
      return uri.queryParameters['v'] ?? uri.pathSegments.last;
    }
    if (input.contains('youtu.be/')) {
      return input.split('youtu.be/').last.split('?').first;
    }
    return input.trim();
  }

  void _setState(YtPlayerState newState) {
    if (_state != newState) {
      _state = newState;
      notifyListeners();
    }
  }

  void _clearError() {
    _errorMessage = null;
  }

  void _setError(String msg) {
    _errorMessage = msg;
    _setState(YtPlayerState.error);
  }

  Future<void> _disposeVideoController() async {
    _positionTimer?.cancel();
    _videoController?.removeListener(_onVideoControllerUpdate);
    await _videoController?.dispose();
    _videoController = null;
  }

  @override
  void dispose() {
    _disposeVideoController();
    _yt.close();
    super.dispose();
  }
}
