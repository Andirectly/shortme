import AVFoundation
import UIKit

enum MediaProbe {
    static func info(_ url: URL) async throws -> MediaInfo {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        do {
            guard try await asset.load(.isPlayable) else { throw AppError.unreadable }
            tracks = try await asset.loadTracks(withMediaType: .video)
        } catch { throw AppError.unreadable }
        guard let v = tracks.first else { throw AppError.noVideoTrack }
        let (size, transform, fps, range) = try await v.load(.naturalSize, .preferredTransform, .nominalFrameRate, .timeRange)
        let r = CGRect(origin: .zero, size: size).applying(transform)
        guard range.duration.seconds > 0.1, r.width != 0 else { throw AppError.unreadable }
        return MediaInfo(fileName: url.lastPathComponent, duration: range.end.seconds, width: abs(r.width), height: abs(r.height), fps: Double(fps), hasAudio: try await !asset.loadTracks(withMediaType: .audio).isEmpty)
    }

    static func generator(_ url: URL, maxHeight: Double) -> AVAssetImageGenerator {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 0, height: maxHeight)
        g.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        g.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        return g
    }

    static func poster(_ url: URL, at t: Double) async -> Data? {
        guard let img = try? await generator(url, maxHeight: 720).image(at: CMTime(seconds: t, preferredTimescale: 600)).image else { return nil }
        return UIImage(cgImage: img).jpegData(compressionQuality: 0.8)
    }
}

struct AudioLevels: Sendable {
    static let hop = 0.05
    var rms: [Float]
    var peak: Float

    func save(_ url: URL) throws {
        var d = withUnsafeBytes(of: peak) { Data($0) }
        rms.withUnsafeBytes { d.append(contentsOf: $0) }
        try d.write(to: url, options: .atomic)
    }

    static func load(_ url: URL) -> AudioLevels? {
        guard let d = try? Data(contentsOf: url), d.count >= 4, d.count % 4 == 0 else { return nil }
        let f = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        return AudioLevels(rms: Array(f.dropFirst()), peak: f[0])
    }
}

enum AudioExtractor {
    static let rate = 16_000.0

    /// Tonspur gestreamt nach 16 kHz mono; Pegel im selben Durchlauf. Lücken und Versatz der Quelle werden mit Stille gefüllt,
    /// sonst laufen Wortzeiten und Bild auseinander (Lehre aus der Desktop-App, `aresample=async`).
    static func extract(_ url: URL, to out: URL, progress: @Sendable (Double) -> Void) async throws -> AudioLevels {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw AppError.noAudio }
        let duration = try await asset.load(.duration).seconds
        try Paths.requireFree(Int64(duration * rate * 2))
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true)!
        try? FileManager.default.removeItem(at: out)
        let file = try AVAudioFile(forWriting: out, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        guard reader.startReading() else { throw reader.error ?? AppError.unreadable }
        defer { reader.cancelReading() }

        let window = Int(rate * AudioLevels.hop)
        var rms: [Float] = []
        var peak: Float = 0
        var acc: Float = 0
        var n = 0
        var written = 0

        func push(_ samples: UnsafeBufferPointer<Int16>) throws {
            guard samples.count > 0, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
            b.frameLength = AVAudioFrameCount(samples.count)
            b.int16ChannelData![0].update(from: samples.baseAddress!, count: samples.count)
            try file.write(from: b)
            for s in samples {
                let v = Float(s) / 32768
                peak = max(peak, abs(v)); acc += v * v; n += 1
                if n == window { rms.append((acc / Float(window)).squareRoot()); acc = 0; n = 0 }
            }
            written += samples.count
        }

        while let sb = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
            let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
            var length = 0
            var ptr: UnsafeMutablePointer<CChar>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &ptr) == noErr, let ptr else { continue }
            let count = length / 2
            let gap = Int((pts * rate).rounded()) - written
            if gap > Int(rate * 0.02) {
                var left = gap
                while left > 0 { let c = min(left, 16_000); try [Int16](repeating: 0, count: c).withUnsafeBufferPointer(push); left -= c }
            }
            let skip = gap < -Int(rate * 0.02) ? min(count, -gap) : 0
            try ptr.withMemoryRebound(to: Int16.self, capacity: count) { try push(UnsafeBufferPointer(start: $0 + skip, count: count - skip)) }
            progress(min(1, pts / max(0.1, duration)))
        }
        if reader.status == .failed { throw reader.error ?? AppError.unreadable }
        return AudioLevels(rms: rms, peak: peak)
    }
}
