# Custom YouTube Player — Flutter

A fully custom YouTube player built **without WebView**, solving the core
issues with `youtube_player_flutter`:

| Issue (old) | Solution (new) |
|---|---|
| No quality controls | Full manual quality selector + adaptive default |
| Fullscreen broken | Native `SystemChrome` + orientation handling |
| Double-tap skip broken | Native `GestureDetector.onDoubleTapDown` |

---

## Features

- **Inline playback** — `AspectRatio` + `VideoPlayer` widget, embeds anywhere
- **Captions** — fetches all available tracks via `youtube_explode_dart`, renders timed subtitles
- **Custom controls** — fully custom Flutter overlay (no WebView limitations)
- **Video metadata** — title, author, view count, channel ID, duration, live flag
- **Live streams** — HLS manifest support, LIVE badge, no seek bar for live
- **Playback rate** — 0.25× → 2.0× selector
- **Android + iOS** — `video_player` package supports both platforms
- **Quality control** — manual quality selector + quality switches without losing position
- **Fast forward / rewind** — double-tap left/right halves skip ±10 s; horizontal drag seek
- **Pinch-to-zoom** — `ScaleGestureDetector` scales the video up to 3×
- **Auto-hide controls** — controls disappear after 3 s of inactivity
- **Keep-awake** — `wakelock_plus` prevents screen sleep during playback

---

## Setup

### 1. Add dependencies

```yaml
dependencies:
  video_player: ^2.8.6
  chewie: ^1.7.5
  youtube_explode_dart: ^2.3.0
  provider: ^6.1.2
  wakelock_plus: ^1.2.5
```

### 2. Android permissions

In `android/app/src/main/AndroidManifest.xml`, add inside `<manifest>`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

### 3. iOS permissions

In `ios/Runner/Info.plist`:

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
</dict>
```

---

## Usage

### Option A — full screen route (recommended)

```dart
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => PlayerPage(videoId: 'dQw4w9WgXcQ'),
  ),
);
```

### Option B — embed in your own screen

```dart
ChangeNotifierProvider(
  create: (_) => CustomYoutubePlayerController(),
  child: Column(
    children: [
      CustomYoutubePlayer(videoId: 'dQw4w9WgXcQ'),
      // your other widgets below the player
    ],
  ),
)
```

### Option C — load dynamically / switch videos

```dart
final ctrl = context.read<CustomYoutubePlayerController>();
await ctrl.load('https://youtu.be/dQw4w9WgXcQ');
```

---

## Architecture

```
CustomYoutubePlayerController (ChangeNotifier)
│
├── YoutubeExplode          → stream URLs, metadata, captions
├── VideoPlayerController   → native playback (Android/iOS)
│
└── Notifies:
    CustomYoutubePlayer
    └── Stack
        ├── AspectRatio + VideoPlayer   (video surface)
        ├── CustomControls              (gesture + overlay)
        │   ├── _TopBar                 (title, quality, speed, captions)
        │   ├── _CenterControls         (play/pause, ±10s)
        │   └── _BottomBar              (seek bar, time, volume, fullscreen)
        └── _CaptionDisplay             (subtitle overlay)
```

---

## Extending

### Add 1080p+ quality (video + audio merge)

For 1080p and above, YouTube serves separate audio and video streams.
You would need `ffmpeg_kit_flutter` to merge them on-device, or serve
a pre-merged HLS stream from your backend. The controller's `_loadVodStream`
method is the entry point — add adaptive stream selection there.

### Add brightness control

`screen_brightness` is already in `pubspec.yaml`. Add a vertical drag
gesture on the left half of the screen in `CustomControls`:

```dart
onVerticalDragUpdate: (details) {
  if (details.globalPosition.dx < screenWidth / 2) {
    ScreenBrightness().setScreenBrightness(newValue);
  }
}
```

### Add volume gesture (right half vertical drag)

Same pattern as brightness — capture vertical drag on the right half
and call `ctrl.setVolume(newVolume)`.
