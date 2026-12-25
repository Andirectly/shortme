import AVFoundation
import Vision

/// Gesichter (5×/s) und Kameraschnitte (jedes Bild) für ausgewählte Quellbereiche. Verarbeitet gestreamt, ein Bild zurzeit im Speicher.
enum VisionEngine {
    #if targetEnvironment(simulator)
    static let sampleInterval = 1.0 // nur CPU: rund 3 s je Bild auf den Test-Macs
    #else
    static let sampleInterval = 0.2
    #endif
    private static let grid = (w: 24, h: 14)

    static func orientation(_ t: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (t.a.rounded(), t.b.rounded()) {
        case (0, 1): .right
        case (0, -1): .left
        case (-1, 0): .down
        default: .up
        }
    }

    static func analyze(_ url: URL, spans: [TimeSpan], existing: VisualAnalysis, partial: (@Sendable (VisualAnalysis) -> Void)? = nil, progress: @escaping @Sendable (Double) -> Void) async throws -> VisualAnalysis {
        var out = existing.version == VisualAnalysis.currentVersion ? existing : VisualAnalysis()
        // Nur Bereiche, die noch nicht vollständig untersucht sind
        let todo = spans.filter { s in !out.covered.contains { $0.start <= s.start + 0.05 && $0.end >= s.end - 0.05 } }.map { s in
            // Schon untersuchten Anfang überspringen; kleine Überlappung, damit ein Schnitt an der Naht nicht fehlt
            guard let c = out.covered.first(where: { $0.contains(s.start) }) else { return s }
            return TimeSpan(start: max(s.start, c.end - 0.1), end: s.end)
        }
        let total = todo.reduce(0) { $0 + $1.duration }
        guard total > 0 else { return out }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw AppError.noVideoTrack }
        let o = orientation(try await track.load(.preferredTransform))
        let request = faceRequest()
        var done = 0.0
        for span in todo {
            let before = out
            // Ergebnis bis `end` in die Gesamtanalyse einfügen; überlappende ältere Werte ersetzen
            func merge(_ samples: [FaceSample], _ cuts: [Double], _ end: Double) -> VisualAnalysis {
                let s = TimeSpan(start: span.start, end: end)
                var v = before
                v.samples = (before.samples.filter { !s.contains($0.time) } + samples).sorted { $0.time < $1.time }
                v.shotCuts = (before.shotCuts.filter { !s.contains($0) } + cuts).sorted()
                v.covered = []
                for c in (before.covered + [s]).sorted(by: { $0.start < $1.start }) {
                    if let l = v.covered.last, c.start <= l.end { v.covered[v.covered.count - 1].end = max(l.end, c.end) } else { v.covered.append(c) }
                }
                return v
            }
            var nextPartial = span.start + 3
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
                    samples.append(FaceSample(time: t, faces: try autoreleasepool { try faces(px, o, request) }))
                    nextSample = t + sampleInterval
                    progress(min(1, (done + t - span.start) / total))
                    if let partial, t >= nextPartial { nextPartial = t + 6; partial(merge(samples, cuts, t)) }
                }
            }
            if reader.status == .failed { throw reader.error ?? AppError.unreadable }
            out = merge(samples, cuts, span.end)
            done += span.duration
        }
        return out
    }

    private static func faceRequest() -> VNDetectFaceRectanglesRequest {
        let r = VNDetectFaceRectanglesRequest()
        #if targetEnvironment(simulator)
        // Der Simulator hat keine Neural Engine; ohne CPU-Vorgabe schlägt Vision dort fehl
        if let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }) { r.setComputeDevice(cpu, for: .main) }
        #endif
        return r
    }

    private static func faces(_ px: CVPixelBuffer, _ o: CGImagePropertyOrientation, _ r: VNDetectFaceRectanglesRequest) throws -> [FaceBox] {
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
