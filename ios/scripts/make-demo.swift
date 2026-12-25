// Demo-Video mit Sprache und Gesicht: make-demo <ton.aiff> <bild.png> <aus.mov>
import AVFoundation
import CoreImage

let a = CommandLine.arguments
let audio = AVURLAsset(url: URL(filePath: a[1]))
let photo = CIImage(contentsOf: URL(filePath: a[2]))!
let out = URL(filePath: a[3])
let duration = try await audio.load(.duration).seconds
let size = CGSize(width: 1920, height: 1080), fps: Int32 = 30
let w = try AVAssetWriter(outputURL: out, fileType: .mov)
let vi = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vi, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000])
w.add(vi); w.add(ai)
let r = try AVAssetReader(asset: audio)
let ro = AVAssetReaderTrackOutput(track: try await audio.loadTracks(withMediaType: .audio)[0], outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
r.add(ro); r.startReading()
w.startWriting(); w.startSession(atSourceTime: .zero)
let ci = CIContext()
let audioTask = Task {
    while let s = ro.copyNextSampleBuffer() { while !ai.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(3)) }; ai.append(s) }
    ai.markAsFinished()
}
let n = Int(duration * Double(fps))
for i in 0..<n {
    let t = Double(i) / Double(fps), second = t > duration * 0.55
    // Einstellung 1: Person links, wandert langsam zur Mitte; Einstellung 2: Person rechts, still
    let x = second ? 1150.0 : 60 + 420 * max(0, min(1, (t - 4) / 12))
    let bg = CIImage(color: second ? CIColor(red: 0.50, green: 0.36, blue: 0.27) : CIColor(red: 0.16, green: 0.24, blue: 0.33)).cropped(to: CGRect(origin: .zero, size: size))
    let s = 1000 / photo.extent.height
    let person = photo.transformed(by: CGAffineTransform(scaleX: s, y: s)).transformed(by: CGAffineTransform(translationX: x + 6 * sin(t * 2), y: 0))
    while !vi.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(3)) }
    var px: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &px)
    ci.render(person.composited(over: bg), to: px!, bounds: CGRect(origin: .zero, size: size), colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
    ad.append(px!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
}
vi.markAsFinished()
try await audioTask.value
await w.finishWriting()
print("Demo:", out.path, String(format: "%.1f s", duration), w.status == .completed ? "ok" : "\(String(describing: w.error))")
