import ExpoModulesCore
import AVFoundation
import UIKit
import CoreVideo
import CoreMedia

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

  // MARK: - Core

  private func createVideo(options: [String: String?]) async throws -> [String: Any] {
    // ── Step 1 — Resolve paths ────────────────────────────────────────────────
    guard let imagePath = options["imageUri"] ?? nil, !imagePath.isEmpty else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_INVALID_IMAGE: imageUri is required"])
    }
    guard let audioPath = options["audioUri"] ?? nil, !audioPath.isEmpty else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_INVALID_AUDIO: audioUri is required"])
    }

    let outputPath: String
    if let provided = options["outputUri"] ?? nil, !provided.isEmpty {
      outputPath = provided
    } else {
      let ts = Int(Date().timeIntervalSince1970 * 1000)
      outputPath = NSTemporaryDirectory() + "image_audio_\(ts).mp4"
    }
    let outputURL = URL(fileURLWithPath: outputPath)

    // Ensure parent directory exists
    let parentDir = outputURL.deletingLastPathComponent()
    if !FileManager.default.fileExists(atPath: parentDir.path) {
      try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
    }
    // Delete any pre-existing file (AVAssetWriter fails if it exists)
    try? FileManager.default.removeItem(at: outputURL)

    sendEvent("onProgress", ["progress": 0.0])

    // ── Step 2 — Load and prepare image ───────────────────────────────────────
    guard var image = UIImage(contentsOfFile: imagePath) else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_INVALID_IMAGE: could not decode image at \(imagePath)"])
    }
    guard image.cgImage != nil else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_INVALID_IMAGE: image has no backing bitmap"])
    }

    var rawWidth = image.cgImage!.width
    var rawHeight = image.cgImage!.height

    // Clamp the larger dimension to 4096
    let maxDim = 4096
    if rawWidth > maxDim || rawHeight > maxDim {
      let scale = Double(maxDim) / Double(max(rawWidth, rawHeight))
      let scaledSize = CGSize(width: CGFloat(Double(rawWidth) * scale),
                              height: CGFloat(Double(rawHeight) * scale))
      let renderer = UIGraphicsImageRenderer(size: scaledSize)
      image = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: scaledSize))
      }
      rawWidth = image.cgImage!.width
      rawHeight = image.cgImage!.height
    }

    // Round both dimensions down to the nearest even integer (H.264 requires even dims)
    let width = (rawWidth / 2) * 2
    let height = (rawHeight / 2) * 2
    guard width > 0 && height > 0 else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_INVALID_IMAGE: image dimensions are too small"])
    }

    // ── Step 3 — Load audio and get duration ──────────────────────────────────
    let audioURL = URL(fileURLWithPath: audioPath)
    let audioAsset = AVURLAsset(url: audioURL)
    let duration = try await audioAsset.load(.duration)
    if duration == .invalid || CMTimeGetSeconds(duration) <= 0 {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_INVALID_AUDIO: audio has zero or invalid duration"])
    }
    let tracks = try await audioAsset.loadTracks(withMediaType: .audio)
    if tracks.isEmpty {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_NO_AUDIO_TRACK: audio file has no audio track"])
    }

    // ── Step 4 — Set up AVAssetWriter ─────────────────────────────────────────
    let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

    // ── Step 5 — Video input (H.264, static frames) ───────────────────────────
    let videoSettings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: NSNumber(value: width),
      AVVideoHeightKey: NSNumber(value: height),
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: width * height * 2,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
      ] as [String: Any],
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

    // ── Step 6 — Audio input (passthrough, no re-encoding) ────────────────────
    let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil)
    audioInput.expectsMediaDataInRealTime = false
    writer.add(audioInput)

    // ── Step 8 — Write exactly 2 video frames ─────────────────────────────────
    guard writer.startWriting() else {
      throw writer.error ?? NSError(domain: "ImageAudioVideo", code: -1,
        userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to start writing"])
    }
    writer.startSession(atSourceTime: .zero)

    let pixelBuffer = try imageToPixelBuffer(image, width: width, height: height)

    // Frame 1: presentation time = 0
    while !videoInput.isReadyForMoreMediaData { await Task.yield() }
    adaptor.append(pixelBuffer, withPresentationTime: .zero)

    // Frame 2: presentation time = duration - 1 tick (avoids single-frame player quirks)
    let lastFrameTime = CMTimeSubtract(duration, CMTime(value: 1, timescale: 600))
    while !videoInput.isReadyForMoreMediaData { await Task.yield() }
    adaptor.append(pixelBuffer, withPresentationTime: lastFrameTime)

    videoInput.markAsFinished()
    sendEvent("onProgress", ["progress": 0.5])

    // ── Step 9 — Pipe audio via AVAssetReader (passthrough) ───────────────────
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

    // ── Step 10 — Finish and return ───────────────────────────────────────────
    await writer.finishWriting()
    guard writer.status == .completed else {
      throw writer.error ?? NSError(domain: "ImageAudioVideo", code: -1,
        userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed with status \(writer.status.rawValue)"])
    }
    sendEvent("onProgress", ["progress": 1.0])
    return [
      "uri": outputURL.path,
      "durationMs": CMTimeGetSeconds(duration) * 1000.0,
    ]
  }

  // MARK: - Step 7 — Image → CVPixelBuffer helper

  private func imageToPixelBuffer(_ image: UIImage, width: Int, height: Int) throws -> CVPixelBuffer {
    let attrs: [String: Any] = [
      kCVPixelBufferCGImageCompatibilityKey as String: true,
      kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
    ]
    var pixelBuffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(
      kCFAllocatorDefault, width, height,
      kCVPixelFormatType_32ARGB, attrs as CFDictionary, &pixelBuffer
    )
    guard status == kCVReturnSuccess, let buffer = pixelBuffer else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_PIXEL_BUFFER: could not allocate pixel buffer"])
    }

    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

    guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_PIXEL_BUFFER: could not lock pixel buffer"])
    }

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let context = CGContext(
      data: baseAddress,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
      space: colorSpace,
      bitmapInfo: bitmapInfo
    ) else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_PIXEL_BUFFER: could not create CGContext"])
    }

    guard let cgImage = image.cgImage else {
      throw NSError(domain: "ImageAudioVideo", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "ERR_INVALID_IMAGE: missing cgImage"])
    }
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    return buffer
  }
}
