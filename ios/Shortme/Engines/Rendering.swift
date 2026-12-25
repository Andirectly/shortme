import AVFoundation
import CoreImage

/// Alles, was ein Bild bestimmt. Unveränderlich; Vorschau und Export bekommen denselben Plan.
struct RenderPlan: Sendable {
    var map: TimeMap
    var lines: [CaptionLine]
    var style: CaptionStyle
    var captions: Bool
    var crop: CropSettings
    var path: CropPath?
    var source: CGSize
    var output: CGSize
    var orientation: CGImagePropertyOrientation

    init(project p: Project, edit e: ClipEdit, orientation: CGImagePropertyOrientation) {
        // Auf das Zeitraster der Komposition runden, damit Ausgabezeiten exakt den eingefügten Stücken entsprechen
        map = TimeMap(e.segments.map { TimeSpan(start: CompositionBuilder.time($0.start).seconds, end: CompositionBuilder.time($0.end).seconds) })
        source = CGSize(width: p.media.width, height: p.media.height)
        output = e.crop.aspect.size
        style = e.captions.style
        captions = e.captions.enabled
        lines = e.captions.enabled ? CaptionLayout.lines(map.words(p.words), style: e.captions.style, frame: output) : []
        crop = e.crop
        let f = CropGeometry.fraction(source: source, output: output)
        path = e.crop.mode == .auto ? Reframer.path(p.visual, settings: e.crop, cropW: f.width / max(1, e.crop.zoom), cropH: f.height / max(1, e.crop.zoom)) : nil
        self.orientation = orientation
    }

    func cropRect(atOutput t: Double) -> CGRect {
        let src = map.source(atOutput: t)
        let c = path?.center(at: src) ?? CGPoint(x: crop.x, y: crop.y)
        let punch = crop.punchIn && (map.index(atOutput: t) ?? 0) % 2 == 1 ? 1.12 : 1
        return CropGeometry.rect(center: c, zoom: crop.zoom * punch, source: source, output: output)
    }

    func caption(at t: Double) -> CaptionFrame? {
        guard let l = lines.last(where: { $0.start <= t }), t < l.end else { return nil }
        return CaptionAnimator.frame(l, style: style, at: t)
    }
}

final class RenderInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let trackID: CMPersistentTrackID
    let plan: RenderPlan

    init(timeRange: CMTimeRange, trackID: CMPersistentTrackID, plan: RenderPlan) {
        self.timeRange = timeRange
        self.trackID = trackID
        self.plan = plan
        requiredSourceTrackIDs = [NSNumber(value: trackID)]
    }
}

final class ShortCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    let sourcePixelBufferAttributes: [String: any Sendable]? = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferMetalCompatibilityKey as String: true]
    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferMetalCompatibilityKey as String: true]

    private static let space = CGColorSpace(name: CGColorSpace.itur_709)!
    private let queue = DispatchQueue(label: "shortme.compositor", qos: .userInitiated)
    private let ci = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: ShortCompositor.space])
    private let lock = NSLock()
    private var generation = 0
    // Nur auf `queue` benutzt
    private var cached: (key: CaptionFrame, style: CaptionStyle, size: CGSize, image: CIImage)?

    func renderContextChanged(_ c: AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() { lock.withLock { generation += 1 } }

    func startRequest(_ r: AVAsynchronousVideoCompositionRequest) {
        let g = lock.withLock { generation }
        queue.async { [self] in
            guard lock.withLock({ g == generation }) else { return r.finishCancelledRequest() }
            autoreleasepool {
                guard let ins = r.videoCompositionInstruction as? RenderInstruction, let src = r.sourceFrame(byTrackID: ins.trackID), let dst = r.renderContext.newPixelBuffer() else {
                    return r.finish(with: AppError.exportFailed("Bild fehlt"))
                }
                let size = CGSize(width: CVPixelBufferGetWidth(dst), height: CVPixelBufferGetHeight(dst))
                ci.render(compose(CIImage(cvPixelBuffer: src), ins.plan, r.compositionTime.seconds, size), to: dst, bounds: CGRect(origin: .zero, size: size), colorSpace: Self.space)
                r.finish(withComposedVideoFrame: dst)
            }
        }
    }

    func compose(_ raw: CIImage, _ p: RenderPlan, _ t: Double, _ size: CGSize) -> CIImage {
        let img = raw.oriented(p.orientation)
        let e = img.extent
        let bounds = CGRect(origin: .zero, size: size)
        var out: CIImage
        if p.crop.mode == .fit {
            let fill = max(size.width / e.width, size.height / e.height), fit = min(size.width / e.width, size.height / e.height)
            let place: (CIImage, Double) -> CIImage = { i, s in
                i.transformed(by: CGAffineTransform(translationX: -e.midX, y: -e.midY)).transformed(by: CGAffineTransform(scaleX: s, y: s)).transformed(by: CGAffineTransform(translationX: size.width / 2, y: size.height / 2))
            }
            // Hintergrund klein rechnen und weichzeichnen: gleicher Eindruck, Bruchteil der Kosten
            let small = place(img, fill * 1.1).transformed(by: CGAffineTransform(scaleX: 0.1, y: 0.1)).clampedToExtent().applyingGaussianBlur(sigma: size.width * 0.005)
            let bg = small.transformed(by: CGAffineTransform(scaleX: 10, y: 10)).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.12]).cropped(to: bounds)
            out = place(img, fit).composited(over: bg)
        } else {
            let r = p.cropRect(atOutput: t)
            // Normiert (oben links) → Core Image (unten links)
            let px = CGRect(x: e.minX + r.minX * e.width, y: e.minY + (1 - r.maxY) * e.height, width: r.width * e.width, height: r.height * e.height)
            out = img.clampedToExtent().transformed(by: CGAffineTransform(translationX: -px.minX, y: -px.minY)).transformed(by: CGAffineTransform(scaleX: size.width / px.width, y: size.height / px.height))
        }
        out = out.cropped(to: bounds)
        if let f = p.caption(at: t) {
            let k = size.width / p.output.width
            let h = CaptionRenderer.bandHeight(p.style, frame: p.output)
            let image: CIImage?
            if let c = cached, c.key == f, c.style == p.style, c.size == p.output { image = c.image } else {
                image = CaptionRenderer.draw(f, style: p.style, frame: p.output).map { CIImage(cgImage: $0) }
                if let image { cached = (f, p.style, p.output, image) }
            }
            if let image {
                let y = (1 - p.style.y) * p.output.height - h / 2
                out = image.transformed(by: CGAffineTransform(translationX: 0, y: y)).transformed(by: CGAffineTransform(scaleX: k, y: k)).composited(over: out).cropped(to: bounds)
            }
        }
        return out
    }
}

struct RenderBundle: @unchecked Sendable {
    var asset: AVComposition
    var video: AVVideoComposition
    var audio: AVAudioMix?
    var duration: Double
    var fps: Double
}

enum CompositionBuilder {
    static func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    static func orientation(_ p: Project) async throws -> CGImagePropertyOrientation {
        guard let t = try await AVURLAsset(url: Paths.media(p)).loadTracks(withMediaType: .video).first else { throw AppError.noVideoTrack }
        return VisionEngine.orientation(try await t.load(.preferredTransform))
    }

    /// `scale` < 1 verkleinert nur die Rechengröße der Vorschau; Geometrie und Animation bleiben identisch.
    static func build(project p: Project, edit e: ClipEdit, levels: AudioLevels?, fps wanted: Double? = nil, scale: Double = 1) async throws -> RenderBundle {
        let asset = AVURLAsset(url: Paths.media(p), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let sv = try await asset.loadTracks(withMediaType: .video).first else { throw AppError.noVideoTrack }
        let sa = try await asset.loadTracks(withMediaType: .audio).first
        let videoRange = try await sv.load(.timeRange)
        let audioRange = try await sa?.load(.timeRange)
        let comp = AVMutableComposition()
        guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw AppError.exportFailed("Spur") }
        let ca = sa == nil ? nil : comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        var cursor = CMTime.zero
        for s in e.segments {
            let range = CMTimeRange(start: time(s.start), end: time(s.end))
            // Beginnt/endet eine Spur später bzw. früher, bleibt dort eine Lücke statt eines Versatzes
            let v = range.intersection(videoRange)
            if v.duration > .zero { try cv.insertTimeRange(v, of: sv, at: cursor + v.start - range.start) }
            if let sa, let ca, let audioRange {
                let a = range.intersection(audioRange)
                if a.duration > .zero { try ca.insertTimeRange(a, of: sa, at: cursor + a.start - range.start) }
            }
            cursor = cursor + range.duration
        }
        let total = cursor.seconds
        guard total > 0 else { throw AppError.exportFailed("Leerer Clip") }
        let plan = RenderPlan(project: p, edit: e, orientation: VisionEngine.orientation(try await sv.load(.preferredTransform)))

        var params: [AVMutableAudioMixInputParameters] = []
        func envelope(_ track: AVMutableCompositionTrack, _ nodes: [AudioMath.Node]) {
            let m = AVMutableAudioMixInputParameters(track: track)
            for (a, b) in zip(nodes, nodes.dropFirst()) {
                let start = CMTime(seconds: a.time, preferredTimescale: 48_000), end = CMTime(seconds: b.time, preferredTimescale: 48_000)
                if end > start { m.setVolumeRamp(fromStartVolume: Float(a.value), toEndVolume: Float(b.value), timeRange: CMTimeRange(start: start, end: end)) }
            }
            params.append(m)
        }
        if let ca {
            let gain = (e.audio.normalize ? levels.map { AudioMath.normalizationGain(rms: $0.rms, peak: $0.peak) } ?? 1 : 1) * e.audio.voiceVolume
            envelope(ca, AudioMath.voiceEnvelope(cuts: Array(plan.map.starts.dropFirst()), total: total, gain: gain))
        }
        if let music = e.audio.music {
            let ma = AVURLAsset(url: Paths.project(p.id).appending(path: music.fileName))
            if let mt = try await ma.loadTracks(withMediaType: .audio).first, let cm = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let len = try await mt.load(.timeRange).duration
                var at = CMTime.zero
                while len > .zero, at < cursor { // kurze Musik wiederholen
                    let d = min(len, cursor - at)
                    try cm.insertTimeRange(CMTimeRange(start: .zero, duration: d), of: mt, at: at)
                    at = at + d
                }
                envelope(cm, AudioMath.musicEnvelope(speech: plan.map.words(p.words).map { TimeSpan(start: $0.start, end: $0.end) }, total: total, volume: music.volume, ducking: music.ducking))
            }
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = params
        let fps = wanted ?? min(60, max(24, p.media.fps.rounded()))
        return RenderBundle(asset: comp, video: videoComposition(plan: plan, trackID: cv.trackID, duration: cursor, fps: fps, scale: scale), audio: params.isEmpty ? nil : mix, duration: total, fps: fps)
    }

    static func videoComposition(plan: RenderPlan, trackID: CMPersistentTrackID, duration: CMTime, fps: Double, scale: Double) -> AVVideoComposition {
        let vc = AVMutableVideoComposition()
        vc.customVideoCompositorClass = ShortCompositor.self
        vc.instructions = [RenderInstruction(timeRange: CMTimeRange(start: .zero, duration: duration), trackID: trackID, plan: plan)]
        vc.renderSize = CGSize(width: (plan.output.width * scale / 2).rounded() * 2, height: (plan.output.height * scale / 2).rounded() * 2)
        vc.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
        // HDR-Quellen werden nach SDR gewandelt, damit der Export überall gleich aussieht
        vc.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        vc.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        vc.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        return vc
    }
}

struct ExportOptions: Hashable, Sendable {
    enum Codec: String, CaseIterable, Sendable { case h264 = "H.264", hevc = "HEVC" }
    var codec = Codec.h264
    /// nil = Bildrate der Quelle (24…60).
    var fps: Double?
}

enum Exporter {
    /// Rendert in eine temporäre Datei und verschiebt sie erst nach vollständigem Erfolg ans Ziel.
    static func export(project: Project, clip: Clip, levels: AudioLevels?, options: ExportOptions, to dest: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let b = try await CompositionBuilder.build(project: project, edit: clip.edit, levels: levels, fps: options.fps)
        let size = b.video.renderSize
        let bitrate = Double(size.width * size.height) * b.fps * (options.codec == .hevc ? 0.11 : 0.19)
        try Paths.requireFree(Int64(b.duration * (bitrate + 192_000) / 8 * 1.3))
        // Eigener Ordner: AVAssetWriter legt neben der Datei weitere Zwischendateien an, die nach einem Abbruch sonst liegen blieben
        let work = URL.temporaryDirectory.appending(path: "export-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let tmp = work.appending(path: "clip.mp4")

        let reader = try AVAssetReader(asset: b.asset)
        let vo = AVAssetReaderVideoCompositionOutput(videoTracks: try await b.asset.loadTracks(withMediaType: .video), videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        vo.videoComposition = b.video
        vo.alwaysCopiesSampleData = false
        reader.add(vo)
        let writer = try AVAssetWriter(outputURL: tmp, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        var compression: [String: Any] = [AVVideoAverageBitRateKey: Int(bitrate), AVVideoExpectedSourceFrameRateKey: b.fps, AVVideoMaxKeyFrameIntervalKey: Int(b.fps * 2)]
        if options.codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let vi = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: options.codec == .hevc ? AVVideoCodecType.hevc : .h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height, AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        ])
        writer.add(vi)
        var pumps = [Pump(output: vo, input: vi)]
        let audio = try await b.asset.loadTracks(withMediaType: .audio)
        if !audio.isEmpty {
            let ao = AVAssetReaderAudioMixOutput(audioTracks: audio, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
            ao.audioMix = b.audio
            ao.alwaysCopiesSampleData = false
            reader.add(ao)
            let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
            writer.add(ai)
            pumps.append(Pump(output: ao, input: ai))
        }
        guard reader.startReading() else { throw reader.error ?? AppError.exportFailed("Lesen") }
        guard writer.startWriting() else { throw writer.error ?? AppError.exportFailed("Schreiben") }
        writer.startSession(atSourceTime: .zero)
        let duration = b.duration
        let all = pumps
        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { g in
                for (i, p) in all.enumerated() { g.addTask { await p.run { t in if i == 0 { progress(min(1, t / duration)) } } } }
            }
        } onCancel: { all.forEach { $0.cancel() } }
        if Task.isCancelled { reader.cancelReading(); writer.cancelWriting(); throw CancellationError() }
        guard reader.status == .completed else { writer.cancelWriting(); throw AppError.exportFailed(reader.error?.localizedDescription ?? "Lesen abgebrochen") }
        writer.endSession(atSourceTime: CMTime(seconds: duration, preferredTimescale: 600))
        await writer.finishWriting()
        guard writer.status == .completed else { throw AppError.exportFailed(writer.error?.localizedDescription ?? "Schreiben abgebrochen") }
        // Ergebnis öffnen, bevor es als fertig gilt
        let info = try await MediaProbe.info(tmp)
        guard abs(info.duration - duration) < 0.25 else { throw AppError.exportFailed("Länge \(info.duration) statt \(duration)") }
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        progress(1)
    }

    /// Kopiert eine Spur vom Leser zum Schreiber, im Takt des Encoders.
    private final class Pump: @unchecked Sendable {
        let output: AVAssetReaderOutput
        let input: AVAssetWriterInput
        private let queue = DispatchQueue(label: "shortme.export", qos: .userInitiated)
        private var finished = false // nur auf `queue`
        private var cancelled = false // nur auf `queue`

        init(output: AVAssetReaderOutput, input: AVAssetWriterInput) {
            self.output = output
            self.input = input
            input.expectsMediaDataInRealTime = false
        }

        func cancel() { queue.async { self.cancelled = true } }

        func run(_ progress: @escaping @Sendable (Double) -> Void) async {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                input.requestMediaDataWhenReady(on: queue) { [self] in
                    guard !finished else { return }
                    while input.isReadyForMoreMediaData {
                        if !cancelled, let sb = output.copyNextSampleBuffer(), input.append(sb) {
                            progress(CMSampleBufferGetPresentationTimeStamp(sb).seconds)
                        } else {
                            finished = true
                            input.markAsFinished()
                            c.resume()
                            return
                        }
                    }
                }
            }
        }
    }
}
