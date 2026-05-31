import ScreenCaptureKit
import AVFoundation
import CoreMedia
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import QuartzCore
import AppKit

final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    enum Mode {
        case mp4
        case gif
    }

    private var stream: SCStream?
    private var mode: Mode = .mp4
    private var outputURL: URL?

    // MP4 state
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var sessionStarted = false

    // GIF state
    private var frames: [CapturedFrame] = []
    private var startTime: TimeInterval = 0
    private let ciContext = CIContext()

    private let writeQueue = DispatchQueue(label: "com.kuba.slackgif.write")
    private let maxOutputWidth = 1440
    private let gifMaxWidth: CGFloat = 900
    private let gifTargetFPS: Double = 20

    private(set) var isRecording = false

    struct CapturedFrame {
        let image: CGImage
        let timestamp: TimeInterval
    }

    func start(mode: Mode, region: CGRect? = nil) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else {
            throw NSError(domain: "SlackGif", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No display found"])
        }

        let captureRect = region ?? CGRect(x: 0, y: 0, width: display.width, height: display.height)
        let scale = min(1.0, Double(maxOutputWidth) / Double(captureRect.width))
        let targetW = Int((Double(captureRect.width) * scale).rounded()) & ~1
        let targetH = Int((Double(captureRect.height) * scale).rounded()) & ~1

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = targetW
        config.height = targetH
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 8
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true
        if region != nil {
            config.sourceRect = captureRect
        }

        self.mode = mode
        switch mode {
        case .mp4:
            let url = ClipStorage.newVideoURL()
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: targetW,
                AVVideoHeightKey: targetH,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 4_000_000,
                    AVVideoExpectedSourceFrameRateKey: 30,
                    AVVideoMaxKeyFrameIntervalKey: 60,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                ]
            ]
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            videoInput.expectsMediaDataInRealTime = true
            writer.add(videoInput)
            self.writer = writer
            self.videoInput = videoInput
            self.outputURL = url
            self.sessionStarted = false
        case .gif:
            self.outputURL = ClipStorage.newGifURL()
            self.frames = []
            self.startTime = CACurrentMediaTime()
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: writeQueue)
        try await stream.startCapture()

        self.stream = stream
        self.isRecording = true
    }

    func stop() async -> URL? {
        guard let stream else { return nil }
        try? await stream.stopCapture()
        self.stream = nil
        self.isRecording = false

        switch mode {
        case .mp4:
            guard let writer, let videoInput, let url = outputURL else { return nil }
            videoInput.markAsFinished()
            await writer.finishWriting()
            self.writer = nil
            self.videoInput = nil
            self.outputURL = nil
            if writer.status == .failed {
                NSLog("SlackGif AVAssetWriter failed: \(writer.error?.localizedDescription ?? "unknown")")
                return nil
            }
            return url

        case .gif:
            guard let url = outputURL else { return nil }
            let collected = writeQueue.sync { self.frames }
            self.frames = []
            self.outputURL = nil
            return encodeGif(frames: collected, to: url) ? url : nil
        }
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream,
                didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of outputType: SCStreamOutputType) {
        guard outputType == .screen, sampleBuffer.isValid else { return }

        if let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let attachments = attachmentsArray.first,
           let statusRaw = attachments[.status] as? Int,
           let status = SCFrameStatus(rawValue: statusRaw),
           status != .complete {
            return
        }

        switch mode {
        case .mp4:
            guard let videoInput, let writer else { return }
            if !sessionStarted {
                let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                guard writer.startWriting() else {
                    NSLog("SlackGif startWriting failed: \(writer.error?.localizedDescription ?? "unknown")")
                    return
                }
                writer.startSession(atSourceTime: pts)
                sessionStarted = true
            }
            if videoInput.isReadyForMoreMediaData {
                videoInput.append(sampleBuffer)
            }

        case .gif:
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let ci = CIImage(cvPixelBuffer: pixelBuffer)
            guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return }
            let t = CACurrentMediaTime() - startTime
            frames.append(CapturedFrame(image: cg, timestamp: t))
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("SlackGif stream stopped: \(error)")
    }

    // MARK: - GIF encoding

    private func encodeGif(frames: [CapturedFrame], to url: URL) -> Bool {
        guard frames.count >= 2 else { return false }
        let thinned = thin(frames: frames, targetFPS: gifTargetFPS)
        guard thinned.count >= 2 else { return false }

        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.gif.identifier as CFString,
            thinned.count,
            nil
        ) else { return false }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)

        for i in 0..<thinned.count {
            let f = thinned[i]
            let nextTs = (i + 1 < thinned.count) ? thinned[i + 1].timestamp : (f.timestamp + 1.0 / gifTargetFPS)
            let delay = max(0.02, nextTs - f.timestamp)
            guard let scaled = downscale(image: f.image, maxWidth: gifMaxWidth) else { continue }
            let frameProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay,
                    kCGImagePropertyGIFUnclampedDelayTime: delay
                ]
            ]
            CGImageDestinationAddImage(dest, scaled, frameProps as CFDictionary)
        }

        return CGImageDestinationFinalize(dest)
    }

    private func thin(frames: [CapturedFrame], targetFPS: Double) -> [CapturedFrame] {
        guard !frames.isEmpty else { return [] }
        let interval = 1.0 / targetFPS
        var result: [CapturedFrame] = [frames[0]]
        var nextAccept = frames[0].timestamp + interval
        for f in frames.dropFirst() where f.timestamp >= nextAccept {
            result.append(f)
            nextAccept = f.timestamp + interval
        }
        return result
    }

    private func downscale(image: CGImage, maxWidth: CGFloat) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        guard w > maxWidth else { return image }
        let scale = maxWidth / w
        let newW = Int(w * scale)
        let newH = Int(h * scale)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage()
    }
}
