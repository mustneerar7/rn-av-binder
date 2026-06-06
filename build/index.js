"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.createVideo = createVideo;
const expo_modules_core_1 = require("expo-modules-core");
const native = (0, expo_modules_core_1.requireNativeModule)("ImageAudioVideo");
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
async function createVideo(options, onProgress) {
    const nativeOptions = {
        imageUri: options.imageUri.replace(/^file:\/\//, ""),
        audioUri: options.audioUri.replace(/^file:\/\//, ""),
        outputUri: options.outputUri?.replace(/^file:\/\//, ""),
    };
    let subscription;
    if (onProgress) {
        subscription = native.addListener("onProgress", onProgress);
    }
    try {
        const result = await native.createVideoAsync(nativeOptions);
        return {
            uri: result.uri.startsWith("file://")
                ? result.uri
                : `file://${result.uri}`,
            durationMs: result.durationMs,
        };
    }
    finally {
        subscription?.remove();
    }
}
