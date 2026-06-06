export interface CreateVideoOptions {
    /** file:// URI to a JPEG or PNG image */
    imageUri: string;
    /** file:// URI to an AAC / .m4a audio file (passed through into the MP4; MP3 is not supported by the MP4 muxer) */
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
export declare function createVideo(options: CreateVideoOptions, onProgress?: (event: ProgressEvent) => void): Promise<CreateVideoResult>;
