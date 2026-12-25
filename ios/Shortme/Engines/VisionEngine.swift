import AVFoundation
import Vision

/// Gesichter (5×/s) und Kameraschnitte (jedes Bild) für ausgewählte Quellbereiche. Verarbeitet gestreamt, ein Bild zurzeit im Speicher.
enum VisionEngine {
    static let sampleInterval = 0.2
    private static let grid = (w: 24, h: 14)

    static func orientation(_ t: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (t.a.rounded(), t.b.rounded()) {
        case (0, 1): .right
        case (0, -1): .left
        case (-1, 0): .down
        default: .up
        }
    }

    static func analyze(_ url: URL, spans: [TimeSpan], existing: VisualAnalysis, progress: @escaping @Sendable (Double) -> Void) async throws -> VisualAnalysis {
        var out = existing.version == VisualAnalysis.currentVersion ? existing : VisualAnalysis()
        // Nur Bereiche, die noch nicht vollständig untersucht sind
        let todo = spans.filter { s in !out.covered.contains { $0.start <= s.start + 0.05 && $0.end >= s.end - 0.05 } }
        let total = todo.reduce(0) { $0 + $1.duration }
        guard total > 0 else { return out }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw AppError.noVideoTrack }
        let o = orientation(try await track.load(.preferredTransform))
        var done = 0.0
        for span in todo {
            let reader = try AVAssetReader(asset: asset)
            reader.timeRange = CMTimeRange(start: CMTime(seconds: span.start, preferredTimescale: 600), end: CMTime(seconds: span.end, preferredTimescale: 600))
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? AppError.unreadable }
            defer { reader.cancelReading() }
            var samples: [FaceSample] = []
            var cuts: [Double] = []
            var last: [Float]?
            var recent: [Float] = []
            var nextSample = span.start
            while let sb = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let px = CMSampleBufferGetImageBuffer(sb) else { continue }
                let t = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                let luma = thumbnail(px)
                if let last {
                    let d = zip(last, luma).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / Float(luma.count)
                    // Schnitt = großer Sprung, der sich deutlich von der laufenden Bewegung abhebt
                    let base = recent.isEmpty ? 0 : recent.reduce(0, +) / Float(recent.count)
                    if d > 0.10, d > base * 4, t - (cuts.last ?? -1) > 0.3 { cuts.append(t); nextSample = t } else { recent.append(d); if recent.count > 12 { recent.removeFirst() } }
                }
                last = luma
                if t + 1e-3 >= nextSample {
                    samples.append(FaceSample(time: t, faces: try autoreleasepool { try faces(px, o) }))
                    nextSample = t + sampleInterval
                    progress(min(1, (done + t - span.start) / total))
                }
            }
            if reader.status == .failed { throw reader.error ?? AppError.unreadable }
            // Überlappende ältere Ergebnisse ersetzen, nicht doppelt führen
            out.samples = (out.samples.filter { !span.contains($0.time) } + samples).sorted { $0.time < $1.time }
            out.shotCuts = (out.shotCuts.filter { !span.contains($0) } + cuts).sorted()
            var covered: [TimeSpan] = []
            for s in (out.covered + [span]).sorted(by: { $0.start < $1.start }) {
                if let l = covered.last, s.start <= l.end { covered[covered.count - 1].end = max(l.end, s.end) } else { covered.append(s) }
            }
            out.covered = covered
            done += span.duration
        }
        return out
    }

    static func faces(_ px: CVPixelBuffer, _ o: CGImagePropertyOrientation) throws -> [FaceBox] {
        let r = VNDetectFaceRectanglesRequest()
        #if targetEnvironment(simulator)
        // Der Simulator hat keine Neural Engine; ohne CPU-Vorgabe schlägt Vision dort fehl
        if let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }) { r.setComputeDevice(cpu, for: .main) }
        #endif
        try VNImageRequestHandler(cvPixelBuffer: px, orientation: o).perform([r])
        return (r.results ?? []).filter { $0.confidence > 0.5 }.map {
            let b = $0.boundingBox // Ursprung unten links
            return FaceBox(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
        }
    }

    /// Winziges Helligkeitsraster direkt aus der Y-Ebene, ohne das Bild zu skalieren.
    private static func thumbnail(_ px: CVPixelBuffer) -> [Float] {
        CVPixelBufferLockBaseAddress(px, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(px, 0)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let w = CVPixelBufferGetWidthOfPlane(px, 0), h = CVPixelBufferGetHeightOfPlane(px, 0), row = CVPixelBufferGetBytesPerRowOfPlane(px, 0)
        var out: [Float] = []
        out.reserveCapacity(grid.w * grid.h)
        for gy in 0..<grid.h {
            for gx in 0..<grid.w {
                var sum = 0
                for k in 0..<16 { // 4×4 Stichproben je Feld gegen Rauschen
                    let x = (gx * 4 + k % 4) * w / (grid.w * 4), y = (gy * 4 + k / 4) * h / (grid.h * 4)
                    sum += Int(base[y * row + x])
                }
                out.append(Float(sum) / (16 * 255))
            }
        }
        return out
    }
}
