import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO

/// The size and the pace of the video, apart from the class so that the work off the main thread can read them.
private enum RecapVideoFrame {
    static let width = 1080
    static let height = 1920
    static let fps: Int32 = 30
}

/// Ends the wait for the pictures to be written once, whoever comes first: the writer that is done or failed, or the person who
/// stopped it. Asked from the queue of the writer and from the main thread.
private final class WriteFinish: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    func finish(_ error: Error?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        if let error { pending?.resume(throwing: error) } else { pending?.resume() }
    }
}

/// Makes the video of the Recap with AVFoundation, no library added: the pictures are written one after the other by an
/// AVAssetWriter (H.264, 1080 x 1920, 30 frames a second), and a stretch of a song is put under them by an export of an
/// AVMutableComposition, the sound fading out at the end. Nothing of the player of the music is touched.
///
/// A song that cannot be had (no network, a file that will not open, a song shorter than where it should begin) does not stop
/// the video: the one without it is what comes out, and the answer says so.
@MainActor
final class AVRecapVideoMaker: RecapVideoEngine {
    private static let fadeSeconds = 1.5
    private static let folder = "recap-video"

    private let library: MediaLibrary

    /// The run that is going, so that [cancel] can end it.
    private var writer: AVAssetWriter?
    private var finisher: WriteFinish?
    private var exporter: AVAssetExportSession?
    private var running = false
    private var cancelled = false

    init(library: MediaLibrary) {
        self.library = library
    }

    // ------------------------------------------------------------------ RecapVideoEngine

    func make(frames: [Data], holdMs: Int64, videoId: String?, startMs: Int64) async throws -> RecapVideoMade {
        guard !frames.isEmpty, holdMs > 0 else { throw BridgeError(code: "video_failed", message: "Nothing to make a video of") }
        guard !running else {
            EventLog.w("video", "recap video: another one is being made")
            throw BridgeError(code: "video_failed", message: "Another video is being made")
        }
        running = true
        cancelled = false
        defer {
            running = false
            writer = nil
            finisher = nil
            exporter = nil
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(Self.folder, isDirectory: true)
        // The video before this one has been handed on by now, or the person does not want it
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let silent = folder.appendingPathComponent("silent.mp4")
        let id = UUID().uuidString
        let out = folder.appendingPathComponent("sapoche-recap-\(id).mp4")
        let totalMs = holdMs * Int64(frames.count)
        EventLog.k("video", "recap video: \(frames.count) pictures, \(holdMs)ms each, music=\(videoId != nil)")

        do {
            try await write(frames: frames, holdMs: holdMs, to: silent)
            try checkNotCancelled()
            var music = false
            if let videoId {
                do {
                    try await mux(silent: silent, song: videoId, startMs: startMs, totalMs: totalMs, to: out)
                    music = true
                } catch {
                    try checkNotCancelled()
                    EventLog.w("video", "recap video: made without the song: \(error.localizedDescription)")
                    try? FileManager.default.removeItem(at: out)
                }
            }
            if !music { try FileManager.default.moveItem(at: silent, to: out) }
            try? FileManager.default.removeItem(at: silent)
            let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? NSNumber)?.int64Value ?? 0
            EventLog.k("video", "recap video: made, \(size) bytes, music=\(music)")
            return RecapVideoMade(path: out.path, durMs: totalMs, music: music)
        } catch let error as BridgeError {
            try? FileManager.default.removeItem(at: folder)
            throw error
        } catch {
            try? FileManager.default.removeItem(at: folder)
            if cancelled { throw BridgeError(code: "video_cancelled", message: "Stopped") }
            EventLog.w("video", "recap video failed: \(error.localizedDescription)")
            throw BridgeError(code: "video_failed", message: error.localizedDescription)
        }
    }

    func cancel() {
        // Also when the run has not begun to write: it is stopped as it goes on
        cancelled = true
        guard running else { return }
        EventLog.k("video", "recap video: stopped by the person")
        finisher?.finish(BridgeError(code: "video_cancelled", message: "Stopped"))
        writer?.cancelWriting()
        exporter?.cancelExport()
    }

    private func checkNotCancelled() throws {
        if cancelled { throw BridgeError(code: "video_cancelled", message: "Stopped") }
    }

    // ------------------------------------------------------------------ the pictures

    /// Writes the pictures as a video with no sound: every picture for [holdMs], at a steady 30 frames a second.
    private func write(frames: [Data], holdMs: Int64, to url: URL) async throws {
        let buffers = try frames.map { try Self.pixelBuffer(from: $0) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        self.writer = writer
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: RecapVideoFrame.width,
            AVVideoHeightKey: RecapVideoFrame.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 5_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 60,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: RecapVideoFrame.width,
                kCVPixelBufferHeightKey as String: RecapVideoFrame.height,
            ]
        )
        guard writer.canAdd(input) else { throw BridgeError(code: "video_failed", message: "The writer takes no video") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? BridgeError(code: "video_failed", message: "The writer did not start") }
        writer.startSession(atSourceTime: .zero)

        let perPicture = max(1, Int(holdMs * Int64(RecapVideoFrame.fps) / 1000))
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let finish = WriteFinish(continuation)
            self.finisher = finish
            Self.feed(writer: writer, input: input, adaptor: adaptor, buffers: buffers, perPicture: perPicture, finish: finish)
        }
    }

    /// Hands the writer the frames as it asks for them, on a queue of its own: [perPicture] frames of each picture, in turn.
    private nonisolated static func feed(
        writer: AVAssetWriter,
        input: AVAssetWriterInput,
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        buffers: [CVPixelBuffer],
        perPicture: Int,
        finish: WriteFinish
    ) {
        let total = perPicture * buffers.count
        let fps = RecapVideoFrame.fps
        var next = 0
        input.requestMediaDataWhenReady(on: DispatchQueue(label: "app.sapoche.recapvideo")) {
            while input.isReadyForMoreMediaData {
                if next >= total {
                    input.markAsFinished()
                    writer.endSession(atSourceTime: CMTime(value: Int64(total), timescale: fps))
                    writer.finishWriting {
                        if writer.status == .completed {
                            finish.finish(nil)
                        } else {
                            finish.finish(writer.error ?? BridgeError(code: "video_failed", message: "The video was not finished"))
                        }
                    }
                    return
                }
                let time = CMTime(value: Int64(next), timescale: fps)
                if !adaptor.append(buffers[next / perPicture], withPresentationTime: time) {
                    writer.cancelWriting()
                    finish.finish(writer.error ?? BridgeError(code: "video_failed", message: "A picture was not taken"))
                    return
                }
                next += 1
            }
        }
    }

    /// A picture (PNG) drawn into a buffer of the size of the video.
    private nonisolated static func pixelBuffer(from png: Data) throws -> CVPixelBuffer {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw BridgeError(code: "video_failed", message: "A picture could not be read")
        }
        var made: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        _ = CVPixelBufferCreate(
            kCFAllocatorDefault, RecapVideoFrame.width, RecapVideoFrame.height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &made
        )
        guard let buffer = made else { throw BridgeError(code: "video_failed", message: "No room for a picture") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: RecapVideoFrame.width,
            height: RecapVideoFrame.height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw BridgeError(code: "video_failed", message: "No room to draw a picture") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: RecapVideoFrame.width, height: RecapVideoFrame.height))
        return buffer
    }

    // ------------------------------------------------------------------ the song

    /// Puts the stretch of [song] from [startMs] under the video at [silent], fading out at the end, and writes the result to [out].
    private func mux(silent: URL, song: String, startMs: Int64, totalMs: Int64, to out: URL) async throws {
        // The file of the song: what is on the disk, or fetched whole (a song too long to keep has none, and goes without)
        let playable = try await library.playable(song, piecesWhenLong: false)
        guard playable.isFile else { throw BridgeError(code: "video_failed", message: "The song is not a file") }
        try checkNotCancelled()

        let videoAsset = AVURLAsset(url: silent)
        let audioAsset = AVURLAsset(url: playable.url)
        guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
              let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first else {
            throw BridgeError(code: "video_failed", message: "The song has no sound to take")
        }
        let videoDuration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        let start = CMTime(value: startMs, timescale: 1000)
        guard CMTimeCompare(start, audioDuration) < 0 else { throw BridgeError(code: "video_failed", message: "The song is shorter than where it should begin") }
        let length = CMTimeMinimum(videoDuration, CMTimeSubtract(audioDuration, start))

        let composition = AVMutableComposition()
        guard let pictures = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let sound = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw BridgeError(code: "video_failed", message: "The composition has no room")
        }
        try pictures.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: videoTrack, at: .zero)
        try sound.insertTimeRange(CMTimeRange(start: start, duration: length), of: audioTrack, at: .zero)

        // The sound comes down to nothing over the last moments of the video (or of the song, when it is the shorter)
        let fade = CMTime(seconds: Self.fadeSeconds, preferredTimescale: 600)
        let fadeFrom = CMTimeMaximum(.zero, CMTimeSubtract(length, fade))
        let ramp = AVMutableAudioMixInputParameters(track: sound)
        ramp.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: fadeFrom, duration: CMTimeSubtract(length, fadeFrom)))
        let mix = AVMutableAudioMix()
        mix.inputParameters = [ramp]

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw BridgeError(code: "video_failed", message: "The export cannot start")
        }
        export.outputURL = out
        export.outputFileType = .mp4
        export.audioMix = mix
        export.shouldOptimizeForNetworkUse = true
        exporter = export
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { done.resume() }
        }
        try checkNotCancelled()
        guard export.status == .completed else {
            throw export.error ?? BridgeError(code: "video_failed", message: "The export did not finish")
        }
    }
}
