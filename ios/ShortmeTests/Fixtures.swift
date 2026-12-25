import AVFoundation
import CoreImage
import XCTest
@testable import Shortme

/// Erzeugt echte Videodateien: linke Bildhälfte rot, rechte blau, ab `cutAt` grün/gelb. Ton: 440 Hz mit Pausen.
enum Fixture {
    static func video(size: CGSize = CGSize(width: 640, height: 360), seconds: Double = 4, fps: Int32 = 30, cutAt: Double? = nil, transform: CGAffineTransform = .identity, audio: Bool = true, audioDelay: Double = 0, amplitude: Float = 0.2, variableRate: Bool = false) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "fixture-\(UUID().uuidString).mov")
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let vi = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        vi.transform = transform
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vi, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
        w.add(vi)
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000])
        if audio { w.add(ai) }
        XCTAssertTrue(w.startWriting(), "\(String(describing: w.error))")
        w.startSession(atSourceTime: .zero)
        let frames = Int(seconds * Double(fps))
        let feedVideo = Task {
            for i in 0..<frames {
                if variableRate, i % 5 == 3 { continue } // ungleichmäßige Bildabstände
                while !vi.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(3)) }
                var px: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &px)
                let t = Double(i) / Double(fps)
                paint(px!, after: cutAt.map { t >= $0 } ?? false)
                ad.append(px!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
            }
            vi.markAsFinished()
        }
        if audio {
            let total = Int((seconds - audioDelay) * 44_100)
            var at = 0
            while at < total {
                while !ai.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(3)) }
                let n = min(4096, total - at)
                let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))!
                b.frameLength = AVAudioFrameCount(n)
                for k in 0..<n { let t = Double(at + k) / 44_100; b.floatChannelData![0][k] = amplitude * sin(Float(2 * .pi * 440 * t)) }
                XCTAssertTrue(ai.append(try sample(b, at: CMTime(seconds: audioDelay, preferredTimescale: 44_100) + CMTime(value: CMTimeValue(at), timescale: 44_100))))
                at += n
            }
            ai.markAsFinished()
        }
        try await feedVideo.value
        w.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: fps))
        await w.finishWriting()
        XCTAssertEqual(w.status, .completed, "\(String(describing: w.error))")
        return url
    }

    private static func paint(_ px: CVPixelBuffer, after: Bool) {
        CVPixelBufferLockBaseAddress(px, [])
        defer { CVPixelBufferUnlockBaseAddress(px, []) }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px), row = CVPixelBufferGetBytesPerRow(px)
        let base = CVPixelBufferGetBaseAddress(px)!.assumingMemoryBound(to: UInt32.self)
        let l: UInt32 = after ? 0xFF00C000 : 0xFFC00000, r: UInt32 = after ? 0xFFE0E000 : 0xFF0000C0
        for y in 0..<h { let p = base + y * row / 4; for x in 0..<w { p[x] = x < w / 2 ? l : r } }
    }

    private static func sample(_ b: AVAudioPCMBuffer, at t: CMTime) throws -> CMSampleBuffer {
        var s: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 44_100), presentationTimeStamp: t, decodeTimeStamp: .invalid)
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: b.format.formatDescription, sampleCount: CMItemCount(b.frameLength), sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &s)
        CMSampleBufferSetDataBufferFromAudioBufferList(s!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: b.audioBufferList)
        return s!
    }

    static func words(_ list: [(String, Double, Double)]) -> [Word] { list.enumerated().map { Word(id: $0.offset, text: $0.element.0, start: $0.element.1, end: $0.element.2) } }

    /// Fließtext → Wörter mit 0,3 s je Wort und 0,8 s Pause nach jedem Satz.
    static func speech(_ text: String, from: Double = 0) -> [Word] {
        var t = from
        return text.split(separator: " ").enumerated().map { i, w in
            let word = Word(id: i, text: String(w), start: t, end: t + 0.3)
            t += SentenceSplitter.isEnd(String(w)) ? 1.1 : 0.34
            return word
        }
    }
}

/// Mittlere Farbe eines normierten Bereichs (Ursprung oben links).
func average(_ i: CGImage, _ r: CGRect) -> (r: Double, g: Double, b: Double) {
    let crop = i.cropping(to: CGRect(x: r.minX * Double(i.width), y: r.minY * Double(i.height), width: r.width * Double(i.width), height: r.height * Double(i.height)))!
    var px = [UInt8](repeating: 0, count: 4)
    let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .medium
    c.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return (Double(px[0]) / 255, Double(px[1]) / 255, Double(px[2]) / 255)
}

func frame(_ url: URL, at t: Double, composition: AVVideoComposition? = nil, asset: AVAsset? = nil) async throws -> CGImage {
    let g = AVAssetImageGenerator(asset: asset ?? AVURLAsset(url: url))
    g.requestedTimeToleranceBefore = .zero
    g.requestedTimeToleranceAfter = .zero
    g.appliesPreferredTrackTransform = true
    if let composition { g.videoComposition = composition }
    return try await g.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
}
