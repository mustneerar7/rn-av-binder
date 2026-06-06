# Claude Code Task: `react-native-image-audio-video` — Publishable npm Package + Example App

## Mission

Build a **production-ready, npm-publishable Expo Module** that composes a static image and an audio file into an MP4 video entirely on-device — no FFmpeg, no third-party media libraries. Alongside it, build a standalone **example app** that installs the package via `"file:.."` (simulating a post-publish `yarn add`) and acts as both a test harness and usage reference.

Target: **React Native New Architecture** (Fabric + JSI). Zero legacy bridge. iOS 15+, Android API 26+, Expo SDK 52, RN 0.76.

---

## Repo Structure

```
rn-av-binder/          ← root: the npm package
├── src/
│   └── index.ts                         ← public TypeScript API
├── build/                               ← compiled JS + type defs (gitignored, npm-included)
├── ios/
│   └── ImageAudioVideoModule.swift      ← AVFoundation implementation
├── android/
│   └── src/main/java/expo/modules/imageaudiovideo/
│       ├── ImageAudioVideoModule.kt     ← MediaCodec + MediaMuxer implementation
│       └── ImageAudioVideoPackage.kt    ← Expo Modules package registration
├── example/                             ← standalone sample app
│   ├── app.json
│   ├── App.tsx
│   ├── package.json
│   ├── tsconfig.json
│   └── babel.config.js
├── package.json                         ← npm package manifest
├── tsconfig.json
├── tsconfig.build.json
├── react-native-image-audio-video.podspec
├── app.plugin.js
├── .npmignore
└── README.md
```

---

## Package Manifest (`package.json`)

```json
{
  "name": "rn-av-binder",
  "version": "1.0.0",
  "description": "On-device image + audio → MP4 composition for React Native. AVFoundation (iOS) and MediaCodec/MediaMuxer (Android). New Architecture compatible.",
  "main": "build/index.js",
  "types": "build/index.d.ts",
  "files": [
    "build/",
    "ios/",
    "android/",
    "react-native-image-audio-video.podspec",
    "app.plugin.js"
  ],
  "scripts": {
    "build": "tsc -p tsconfig.build.json",
    "prepare": "npm run build",
    "typecheck": "tsc --noEmit"
  },
  "keywords": [
    "react-native",
    "expo",
    "video",
    "audio",
    "mp4",
    "avfoundation",
    "mediacodec"
  ],
  "license": "MIT",
  "peerDependencies": {
    "expo": ">=52.0.0",
    "expo-modules-core": "*",
    "react-native": ">=0.76.0"
  },
  "devDependencies": {
    "@types/react-native": "^0.76.0",
    "expo-modules-core": "^2.0.0",
    "typescript": "^5.3.0"
  }
}
```

---

## TypeScript Config

### `tsconfig.json` (for editor/typecheck)

```json
{
  "extends": "expo-modules-core/tsconfig.base",
  "compilerOptions": {
    "strict": true,
    "rootDir": "src",
    "outDir": "build",
    "declaration": true,
    "declarationMap": true,
    "sourceMap": true
  },
  "include": ["src"]
}
```

### `tsconfig.build.json` (for `npm run build` — no sourcemaps in published output)

```json
{
  "extends": "./tsconfig.json",
  "compilerOptions": {
    "declarationMap": false,
    "sourceMap": false
  }
}
```

---

## Public TypeScript API (`src/index.ts`)

```ts
import {
  NativeModule,
  requireNativeModule,
  EventEmitter,
} from "expo-modules-core";

// ─── Types ────────────────────────────────────────────────────────────────────

export interface CreateVideoOptions {
  /** file:// URI to a JPEG or PNG image */
  imageUri: string;
  /** file:// URI to an AAC, MP3, or M4A audio file */
  audioUri: string;
  /**
   * Optional file:// URI for the output MP4.
   * Defaults to <cacheDir>/image_audio_<timestamp>.mp4
   */
  outputUri?: string;
}

export interface CreateVideoResult {
  /** file:// URI of the created MP4 */
  uri: string;
  /** Duration of the output video in milliseconds */
  durationMs: number;
}

export interface ProgressEvent {
  /** Encoding progress from 0.0 to 1.0 */
  progress: number;
}

// ─── Native module binding ────────────────────────────────────────────────────

type NativeOptions = {
  imageUri: string;
  audioUri: string;
  outputUri?: string;
};

type NativeResult = {
  uri: string;
  durationMs: number;
};

const native = requireNativeModule<NativeModule>("ImageAudioVideo");
const emitter = new EventEmitter(native);

// ─── Public API ───────────────────────────────────────────────────────────────

/**
 * Compose a static image and an audio file into an MP4 video, entirely on-device.
 *
 * @example
 * const result = await createVideo(
 *   { imageUri: 'file:///path/to/image.jpg', audioUri: 'file:///path/to/audio.m4a' },
 *   ({ progress }) => console.log(`${Math.round(progress * 100)}%`)
 * );
 * console.log(result.uri); // file:///path/to/output.mp4
 */
export async function createVideo(
  options: CreateVideoOptions,
  onProgress?: (event: ProgressEvent) => void,
): Promise<CreateVideoResult> {
  const nativeOptions: NativeOptions = {
    imageUri: options.imageUri.replace(/^file:\/\//, ""),
    audioUri: options.audioUri.replace(/^file:\/\//, ""),
    outputUri: options.outputUri?.replace(/^file:\/\//, ""),
  };

  let subscription: ReturnType<typeof emitter.addListener> | undefined;
  if (onProgress) {
    subscription = emitter.addListener<ProgressEvent>("onProgress", onProgress);
  }

  try {
    const result: NativeResult = await (native as any).createVideoAsync(
      nativeOptions,
    );
    return {
      uri: result.uri.startsWith("file://")
        ? result.uri
        : `file://${result.uri}`,
      durationMs: result.durationMs,
    };
  } finally {
    subscription?.remove();
  }
}
```

---

## iOS Implementation (`ios/ImageAudioVideoModule.swift`)

Use **AVFoundation exclusively**. No third-party dependencies.

### Imports

```swift
import ExpoModulesCore
import AVFoundation
import UIKit
import CoreVideo
import CoreMedia
```

### Module shell

```swift
public class ImageAudioVideoModule: Module {
  public func definition() -> ModuleDefinition {
    Name("ImageAudioVideo")
    Events("onProgress")

    AsyncFunction("createVideoAsync") { (options: [String: String?], promise: Promise) in
      Task {
        do {
          let result = try await self.createVideo(options: options)
          promise.resolve(result)
        } catch {
          promise.reject("ERR_CREATE_VIDEO", error.localizedDescription)
        }
      }
    }
  }
}
```

### `createVideo` — step by step

**Step 1 — Resolve paths**

- Read `imageUri`, `audioUri`, `outputUri` from `options`
- If `outputUri` is nil or empty: generate `NSTemporaryDirectory() + "image_audio_\(Int(Date().timeIntervalSince1970 * 1000)).mp4"`
- Ensure output parent directory exists; create with `FileManager.default.createDirectory(atPath:withIntermediateDirectories:true)` if missing
- Delete any pre-existing file at the output path (`AVAssetWriter` will fail if the file exists)
- Emit `sendEvent("onProgress", ["progress": 0.0])`

**Step 2 — Load and prepare image**

- `guard let image = UIImage(contentsOfFile: imagePath) else { throw ... }`
- Read `cgImage.width` and `cgImage.height`
- If either dimension > 4096: calculate scale factor to bring the larger dimension to 4096, render into a `UIGraphicsImageRenderer` at the scaled size
- Round both final dimensions **down** to the nearest even integer (H.264 requires even dimensions)

**Step 3 — Load audio and get duration**

- `let audioAsset = AVURLAsset(url: audioURL)`
- `let duration = try await audioAsset.load(.duration)` — async API only, not deprecated `.duration` property
- If `duration == .invalid || CMTimeGetSeconds(duration) <= 0` → throw with message `"ERR_INVALID_AUDIO: audio has zero or invalid duration"`
- `let tracks = try await audioAsset.loadTracks(withMediaType: .audio)`
- If `tracks.isEmpty` → throw `"ERR_NO_AUDIO_TRACK: audio file has no audio track"`

**Step 4 — Set up AVAssetWriter**

```swift
// Delete existing output file first
try? FileManager.default.removeItem(at: outputURL)
let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
```

**Step 5 — Video input (H.264, 1 fps)**

```swift
let videoSettings: [String: Any] = [
  AVVideoCodecKey: AVVideoCodecType.h264,
  AVVideoWidthKey: NSNumber(value: width),
  AVVideoHeightKey: NSNumber(value: height),
  AVVideoCompressionPropertiesKey: [
    AVVideoAverageBitRateKey: width * height * 2,
    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
  ] as [String: Any]
]
let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
videoInput.expectsMediaDataInRealTime = false

let adaptor = AVAssetWriterInputPixelBufferAdaptor(
  assetWriterInput: videoInput,
  sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32ARGB),
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
  ]
)
writer.add(videoInput)
```

**Step 6 — Audio input (passthrough, no re-encoding)**

```swift
let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil)
audioInput.expectsMediaDataInRealTime = false
writer.add(audioInput)
```

**Step 7 — Image → CVPixelBuffer helper**

Implement `func imageToPixelBuffer(_ image: UIImage, width: Int, height: Int) throws -> CVPixelBuffer`:

- `CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB, attrs, &pixelBuffer)`
- `CVPixelBufferLockBaseAddress(pixelBuffer, [])`
- Create `CGContext` over the pixel buffer base address
- Draw: `context.draw(image.cgImage!, in: CGRect(x: 0, y: 0, width: width, height: height))`
- `CVPixelBufferUnlockBaseAddress`

**Step 8 — Write exactly 2 video frames**

```swift
writer.startWriting()
writer.startSession(atSourceTime: .zero)

let pixelBuffer = try imageToPixelBuffer(image, width: width, height: height)

// Frame 1: presentation time = 0
adaptor.append(pixelBuffer, withPresentationTime: .zero)

// Frame 2: presentation time = duration - 1 tick (avoids single-frame player quirks)
let lastFrameTime = CMTimeSubtract(duration, CMTime(value: 1, timescale: 600))
adaptor.append(pixelBuffer, withPresentationTime: lastFrameTime)

videoInput.markAsFinished()
sendEvent("onProgress", ["progress": 0.5])
```

**Step 9 — Pipe audio via AVAssetReader (passthrough)**

```swift
let reader = try AVAssetReader(asset: audioAsset)
let audioTrack = tracks.first!
let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil) // nil = compressed passthrough
reader.add(readerOutput)
reader.startReading()

while let sampleBuffer = readerOutput.copyNextSampleBuffer() {
  while !audioInput.isReadyForMoreMediaData {
    await Task.yield()
  }
  audioInput.append(sampleBuffer)
}
audioInput.markAsFinished()
```

**Step 10 — Finish and return**

```swift
await writer.finishWriting()
guard writer.status == .completed else {
  throw writer.error ?? NSError(domain: "ImageAudioVideo", code: -1,
    userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed with status \(writer.status.rawValue)"])
}
sendEvent("onProgress", ["progress": 1.0])
return [
  "uri": outputURL.path,
  "durationMs": CMTimeGetSeconds(duration) * 1000.0
]
```

---

## Android Implementation (`android/.../ImageAudioVideoModule.kt`)

Use **MediaCodec + MediaMuxer + MediaExtractor** only. No third-party dependencies.

### Module shell

```kotlin
class ImageAudioVideoModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("ImageAudioVideo")
    Events("onProgress")

    AsyncFunction("createVideoAsync") { options: Map<String, String?> ->
      withContext(Dispatchers.IO) {
        createVideo(options)
      }
    }
  }
}
```

### `createVideo` — step by step

**Step 1 — Resolve paths**

- Read `imageUri`, `audioUri`, `outputUri` from options
- If `outputUri` is null: `val outputPath = appContext.reactContext!!.cacheDir.absolutePath + "/image_audio_${System.currentTimeMillis()}.mp4"`
- Create parent directories: `File(outputPath).parentFile?.mkdirs()`
- Delete pre-existing output file
- Emit `sendEvent("onProgress", mapOf("progress" to 0.0))`

**Step 2 — Load and prepare image**

- `var bitmap = BitmapFactory.decodeFile(imagePath) ?: throw Exception("ERR_INVALID_IMAGE: could not decode image at $imagePath")`
- If `bitmap.width > 4096 || bitmap.height > 4096`: scale proportionally with `Bitmap.createScaledBitmap`
- Round width and height down to nearest even: `val w = (bitmap.width / 2) * 2`
- If bitmap is not `ARGB_8888`: `bitmap = bitmap.copy(Bitmap.Config.ARGB_8888, false)`

**Step 3 — Get audio duration and validate**

```kotlin
val retriever = MediaMetadataRetriever()
retriever.setDataSource(audioPath)
val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
  ?.toLongOrNull() ?: throw Exception("ERR_INVALID_AUDIO: cannot read audio duration")
retriever.release()
val durationUs = durationMs * 1000L

// Validate audio track exists
val validator = MediaExtractor()
validator.setDataSource(audioPath)
val hasAudio = (0 until validator.trackCount).any {
  validator.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
}
validator.release()
if (!hasAudio) throw Exception("ERR_NO_AUDIO_TRACK: audio file has no audio track")
```

**Step 4 — Configure H.264 encoder**

```kotlin
val videoFormat = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
  setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
  setInteger(MediaFormat.KEY_BIT_RATE, width * height * 2)
  setInteger(MediaFormat.KEY_FRAME_RATE, 1)
  setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
}
val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
encoder.configure(videoFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
encoder.start()
```

**Step 5 — RGB → YUV420 conversion**

Implement `fun bitmapToYuv420(bitmap: Bitmap, width: Int, height: Int): ByteArray`:

- Output: Y plane (width×height bytes), then U plane (width/2 × height/2 bytes), then V plane (same)
- Formulas:
  - `Y = (( 66 * R + 129 * G +  25 * B + 128) shr 8) + 16`
  - `U = ((-38 * R -  74 * G + 112 * B + 128) shr 8) + 128`
  - `V = ((112 * R -  94 * G -  18 * B + 128) shr 8) + 128`
- Clamp all values to 0..255
- U and V: subsample by averaging the 2×2 pixel block at each chroma position
- No RenderScript, no GPU

**Step 6 — Encode exactly 2 frames and collect output**

```kotlin
data class EncodedChunk(val data: ByteArray, val info: MediaCodec.BufferInfo)
val videoChunks = mutableListOf<EncodedChunk>()
var outputFormat: MediaFormat? = null

fun encodeFrame(yuvData: ByteArray, presentationTimeUs: Long, isLast: Boolean) {
  val inputIndex = encoder.dequeueInputBuffer(10_000L)
  if (inputIndex >= 0) {
    val inputBuffer = encoder.getInputBuffer(inputIndex)!!
    inputBuffer.clear()
    inputBuffer.put(yuvData)
    val flags = if (isLast) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0
    encoder.queueInputBuffer(inputIndex, 0, yuvData.size, presentationTimeUs, flags)
  }
  // Drain output
  val bufferInfo = MediaCodec.BufferInfo()
  var draining = true
  while (draining) {
    val outputIndex = encoder.dequeueOutputBuffer(bufferInfo, 10_000L)
    when {
      outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> outputFormat = encoder.outputFormat
      outputIndex >= 0 -> {
        val outputBuffer = encoder.getOutputBuffer(outputIndex)!!
        val chunk = ByteArray(bufferInfo.size)
        outputBuffer.get(chunk)
        videoChunks.add(EncodedChunk(chunk, MediaCodec.BufferInfo().also {
          it.offset = 0; it.size = bufferInfo.size
          it.presentationTimeUs = bufferInfo.presentationTimeUs
          it.flags = bufferInfo.flags
        }))
        encoder.releaseOutputBuffer(outputIndex, false)
        if (bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) draining = false
      }
      else -> draining = false
    }
  }
}

val yuvData = bitmapToYuv420(bitmap, width, height)
encodeFrame(yuvData, 0L, false)
encodeFrame(yuvData, durationUs - 1000L, true)

encoder.stop()
encoder.release()
sendEvent("onProgress", mapOf("progress" to 0.5))
```

**Step 7 — Mux video + audio**

```kotlin
val muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
val videoTrack = muxer.addTrack(outputFormat!!)

// Add audio track from extractor
val extractor = MediaExtractor()
extractor.setDataSource(audioPath)
val audioTrackIndex = (0 until extractor.trackCount).first {
  extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
}
extractor.selectTrack(audioTrackIndex)
val audioTrack = muxer.addTrack(extractor.getTrackFormat(audioTrackIndex))
muxer.start()

// Write video
val videoBuffer = ByteBuffer.allocate(1024 * 512)
for (chunk in videoChunks) {
  videoBuffer.clear()
  videoBuffer.put(chunk.data)
  videoBuffer.flip()
  muxer.writeSampleData(videoTrack, videoBuffer, chunk.info)
}

// Write audio (passthrough)
val audioBuffer = ByteBuffer.allocate(1024 * 512)
val audioInfo = MediaCodec.BufferInfo()
while (true) {
  val sampleSize = extractor.readSampleData(audioBuffer, 0)
  if (sampleSize < 0) break
  audioInfo.offset = 0
  audioInfo.size = sampleSize
  audioInfo.presentationTimeUs = extractor.sampleTime
  audioInfo.flags = extractor.sampleFlags
  muxer.writeSampleData(audioTrack, audioBuffer, audioInfo)
  extractor.advance()
}

extractor.release()
muxer.stop()
muxer.release()
```

- Emit `sendEvent("onProgress", mapOf("progress" to 1.0))`
- Return `mapOf("uri" to outputPath, "durationMs" to durationMs)`

---

## Android Package Registration (`ImageAudioVideoPackage.kt`)

```kotlin
package expo.modules.imageaudiovideo

import expo.modules.kotlin.Package

class ImageAudioVideoPackage : Package {
  override fun createModules() = listOf(ImageAudioVideoModule())
}
```

---

## CocoaPods Podspec (`react-native-image-audio-video.podspec`)

```ruby
require 'json'
package = JSON.parse(File.read(File.join(__dir__, 'package.json')))

Pod::Spec.new do |s|
  s.name           = 'react-native-image-audio-video'
  s.version        = package['version']
  s.summary        = package['description']
  s.license        = { :type => 'MIT' }
  s.homepage       = 'https://github.com/yourname/react-native-image-audio-video'
  s.authors        = { 'Your Name' => 'you@example.com' }
  s.source         = { :git => 'https://github.com/yourname/react-native-image-audio-video.git',
                       :tag => s.version.to_s }
  s.platforms      = { :ios => '15.0' }
  s.swift_version  = '5.9'
  s.source_files   = 'ios/**/*.swift'
  s.dependency     'ExpoModulesCore'
end
```

---

## Expo Config Plugin (`app.plugin.js`)

```js
const { withPlugins } = require("@expo/config-plugins");

/**
 * Expo Config Plugin for react-native-image-audio-video.
 * Pass-through: native linking is handled automatically by Expo Modules autolinking.
 * Exists to satisfy app.json `plugins` array and allow future native config modifications.
 */
module.exports = (config) => withPlugins(config, []);
```

---

## `.npmignore`

```
example/
.github/
*.test.ts
*.spec.ts
__tests__/
.eslintrc*
.prettierrc*
tsconfig.json
tsconfig.build.json
```

---

## Example App (`example/`)

Standalone Expo app. Installs the package via `"react-native-image-audio-video": "file:.."` — identical to what a consumer does post-publish.

### `example/package.json`

```json
{
  "name": "image-audio-video-example",
  "version": "1.0.0",
  "main": "node_modules/expo/AppEntry.js",
  "scripts": {
    "start": "expo start",
    "android": "expo run:android",
    "ios": "expo run:ios"
  },
  "dependencies": {
    "expo": "~52.0.0",
    "expo-av": "~15.0.0",
    "expo-document-picker": "~12.0.0",
    "expo-image-picker": "~15.0.0",
    "expo-modules-core": "~2.0.0",
    "react": "18.3.2",
    "react-native": "0.76.3",
    "react-native-image-audio-video": "file:.."
  },
  "devDependencies": {
    "@babel/core": "^7.24.0",
    "typescript": "^5.3.0"
  }
}
```

### `example/app.json`

```json
{
  "expo": {
    "name": "ImageAudioVideoExample",
    "slug": "image-audio-video-example",
    "version": "1.0.0",
    "orientation": "portrait",
    "newArchEnabled": true,
    "ios": {
      "bundleIdentifier": "com.example.imageaudiovideo",
      "supportsTablet": false
    },
    "android": {
      "package": "com.example.imageaudiovideo",
      "minSdkVersion": 26
    },
    "plugins": [
      "react-native-image-audio-video",
      [
        "expo-image-picker",
        {
          "photosPermission": "Allow $(PRODUCT_NAME) to access your photos for testing."
        }
      ]
    ]
  }
}
```

### `example/App.tsx` — full implementation required

**State**

```ts
const [imageUri, setImageUri] = useState<string | null>(null);
const [audioUri, setAudioUri] = useState<string | null>(null);
const [outputUri, setOutputUri] = useState<string | null>(null);
const [progress, setProgress] = useState<number>(0);
const [status, setStatus] = useState<"idle" | "encoding" | "done" | "error">(
  "idle",
);
const [errorMessage, setErrorMessage] = useState<string | null>(null);
const [durationMs, setDurationMs] = useState<number | null>(null);
```

**UI — top to bottom**

1. **Header** — title "Image + Audio → MP4"

2. **Image picker**
   - Button: "Pick Image" → `ImagePicker.launchImageLibraryAsync({ mediaTypes: 'Images' })`
   - If picked: show `<Image>` preview, 200px height, `resizeMode="contain"`, full width
   - Show filename (basename) below preview

3. **Audio picker**
   - Button: "Pick Audio" → `DocumentPicker.getDocumentAsync({ type: 'audio/*' })`
   - If picked: show filename in a `<Text>` component

4. **Create Video button**
   - Disabled (opacity 0.4) when `!imageUri || !audioUri || status === 'encoding'`
   - On press:
     - Set `status = 'encoding'`, `progress = 0`, `outputUri = null`, `errorMessage = null`
     - Call `createVideo({ imageUri, audioUri }, ({ progress }) => setProgress(progress))`
     - On resolve: set `outputUri`, `durationMs`, `status = 'done'`
     - On reject: set `errorMessage = err.message`, `status = 'error'`

5. **Progress bar** — visible when `status === 'encoding'`
   - Label: `Encoding… ${Math.round(progress * 100)}%`
   - Outer `<View>` full width, grey background, height 8, borderRadius 4
   - Inner `<View>` width = `${progress * 100}%`, blue background, same height

6. **Result section** — visible when `status === 'done'`
   - `expo-av` `<Video>` pointing at `outputUri`, height 300, `useNativeControls`, `resizeMode="contain"`, `shouldPlay`
   - Duration text: `Duration: ${(durationMs! / 1000).toFixed(1)}s`
   - Output path text (small, monospace, selectable)

7. **Error section** — visible when `status === 'error'`
   - Red `<Text>` showing `errorMessage`

Use plain `StyleSheet.create`. No third-party UI libraries.

---

## New Architecture Compliance Checklist

- No `RCTBridgeModule`, `RCTEventEmitter`, or any `@objc` bridge annotations in the module
- Only `expo-modules-core` primitives: `Module`, `ModuleDefinition`, `AsyncFunction`, `Events`
- `AsyncFunction` is already async — do not wrap in `DispatchQueue.global()` on iOS; the `Task {}` inside is correct
- `withContext(Dispatchers.IO)` goes inside `createVideo`, not wrapping `AsyncFunction`
- iOS: auto-registered by Expo Modules `AppDelegate` hook — zero changes to `AppDelegate.mm`
- Android: auto-linked via `ImageAudioVideoPackage` — zero changes to `MainApplication.kt`
- `newArchEnabled: true` in `example/app.json`

---

## What NOT to Do

- Do **not** use FFmpeg, ffmpeg-kit, or any third-party media processing library
- Do **not** use `AVAssetExportSession` — use `AVAssetWriter` directly
- Do **not** re-encode audio — passthrough only (`outputSettings: nil` iOS, `MediaExtractor` raw copy Android)
- Do **not** encode video at 30fps — 1fps with 2 frames is correct for a static image
- Do **not** use `RenderScript` on Android (deprecated, removed API 31+)
- Do **not** use deprecated synchronous AVAsset property accessors — always use async `load()`
- Do **not** add UI frameworks, navigation, or state management to the example app
- Do **not** assume the output directory exists — always create it
- Do **not** leave `file://` prefix on paths passed to native — strip in JS, re-add on result

---

## Build & Publish Instructions (for README)

```bash
# 1. Build TypeScript
cd react-native-image-audio-video
yarn install
yarn build          # outputs to build/

# 2. Run example on iOS
cd example
yarn install
npx expo run:ios    # requires Xcode + iOS 15 simulator or device

# 3. Run example on Android
npx expo run:android   # requires Android Studio + API 26 emulator or device

# 4. Publish to npm
cd ..
npm publish         # runs `prepare` → `yarn build` automatically
```

---

## Verification Checklist

1. `yarn build` in package root completes with no TypeScript errors; `build/index.js` and `build/index.d.ts` are present
2. `npx expo run:ios` in `example/` builds without native compile errors
3. `npx expo run:android` in `example/` builds without native compile errors
4. Both files picked → "Create Video" button enables
5. Progress bar advances from 0% to 100% during encoding
6. Output `<Video>` plays the encoded MP4 immediately on completion
7. Output MP4 duration matches source audio duration (±1 second)
8. An image with odd dimensions (e.g. 1279×853) produces a valid MP4 without encoder errors
9. Grep for `RCTBridgeModule`, `RCTEventEmitter`, `getPackages` returns zero hits in `ios/` and `android/`
10. `npm pack --dry-run` shows `build/`, `ios/`, `android/`, `*.podspec`, `app.plugin.js` in the package — and excludes `example/`

---

## README.md — required sections

1. Package description and motivation (FFmpegKit retired April 2025, this is the pure-native replacement)
2. Installation:
   ```bash
   yarn add react-native-image-audio-video
   npx expo run:ios   # or eas build
   ```
   Add `"react-native-image-audio-video"` to `plugins` in `app.json`, then rebuild
3. Full API reference with TypeScript types
4. Complete usage example (pick files, call `createVideo`, play result)
5. Platform requirements: iOS 15+, Android API 26+, Expo SDK 52+, New Architecture required
6. How to run the example app
7. Publishing checklist
8. Known limitations: single static image only, no slideshow, no video-to-video, camera roll on iOS simulator may require physical device
