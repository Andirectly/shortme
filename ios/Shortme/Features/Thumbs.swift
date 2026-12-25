import AVFoundation
import SwiftUI

/// Kleine Bilder aus der Quelle, auf halbe Sekunden gerundet und zwischengespeichert.
actor ThumbCache {
    static let shared = ThumbCache()
    private let cache = NSCache<NSString, UIImage>()
    private var generators: [UUID: AVAssetImageGenerator] = [:]

    init() { cache.countLimit = 400 }

    func image(_ p: Project, at t: Double) async -> UIImage? {
        let q = (t * 2).rounded() / 2
        let key = "\(p.id)-\(q)" as NSString
        if let i = cache.object(forKey: key) { return i }
        let g = generators[p.id] ?? MediaProbe.generator(Paths.media(p), maxHeight: 200)
        generators = [p.id: g] // nur das aktuelle Projekt offen halten
        guard let i = try? await g.image(at: CMTime(seconds: min(q, max(0, p.media.duration - 0.1)), preferredTimescale: 600)).image else { return nil }
        let u = UIImage(cgImage: i)
        cache.setObject(u, forKey: key)
        return u
    }
}

struct Thumb: View {
    var project: Project
    var time: Double
    @State private var image: UIImage?
    var body: some View {
        Color.clear.overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } else { Theme.sunken } }.clipped()
            .task(id: (time * 2).rounded()) { if let i = await ThumbCache.shared.image(project, at: time) { image = i } }
            .accessibilityHidden(true)
    }
}
