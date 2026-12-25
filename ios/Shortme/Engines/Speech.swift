import AVFoundation
import Speech

/// Austauschbar, falls später ein eigenes Modell dazukommt.
protocol SpeechBackend: Sendable {
    /// Wörter mit Zeiten in Sekunden ab Dateianfang.
    func transcribe(_ audio: URL, language: String, progress: @escaping @Sendable (SpeechProgress) -> Void) async throws -> [Word]
}

enum SpeechProgress: Sendable { case downloadingModel(Double), transcribing(Double) }

/// Apples lokale Erkennung (iOS 26). Sprachmodelle verwaltet das System; nach einmaligem Laden komplett offline.
struct AppleSpeech: SpeechBackend {
    enum Support: Sendable, Equatable { case installed, downloadable, unavailable }

    private enum Module {
        case speech(SpeechTranscriber), dictation(DictationTranscriber)
        var any: any SpeechModule { switch self { case .speech(let m): m; case .dictation(let m): m } }
    }

    private static func module(_ language: String) async -> Module? {
        let want = Locale(identifier: language == "de" ? "de_DE" : "en_US")
        if SpeechTranscriber.isAvailable, let l = await SpeechTranscriber.supportedLocale(equivalentTo: want) {
            return .speech(SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence]))
        }
        // Ältere Chips: Diktiermodell desselben Frameworks, ebenfalls lokal
        if let l = await DictationTranscriber.supportedLocale(equivalentTo: want) {
            return .dictation(DictationTranscriber(locale: l, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence]))
        }
        return nil
    }

    static func support(_ language: String) async -> Support {
        guard let m = await module(language) else { return .unavailable }
        switch await AssetInventory.status(forModules: [m.any]) {
        case .installed: return .installed
        case .supported, .downloading: return .downloadable
        default: return .unavailable
        }
    }

    func transcribe(_ audio: URL, language: String, progress: @escaping @Sendable (SpeechProgress) -> Void) async throws -> [Word] {
        guard let module = await Self.module(language) else {
            let any = await !SpeechTranscriber.supportedLocales.isEmpty
            throw any ? AppError.speechLanguage(language) : AppError.speechUnavailable
        }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module.any]) {
            let watch = Task { while !Task.isCancelled { progress(.downloadingModel(request.progress.fractionCompleted)); try? await Task.sleep(for: .milliseconds(300)) } }
            defer { watch.cancel() }
            try await request.downloadAndInstall()
        }
        let file = try AVAudioFile(forReading: audio)
        let duration = Double(file.length) / file.processingFormat.sampleRate
        let analyzer = SpeechAnalyzer(modules: [module.any])
        return try await withTaskCancellationHandler {
            async let words: [Word] = {
                var out: [Word] = []
                func add(_ text: AttributedString) {
                    Self.append(text, to: &out)
                    progress(.transcribing(min(1, (out.last?.end ?? 0) / max(0.1, duration))))
                }
                switch module {
                case .speech(let m): for try await r in m.results { add(r.text) }
                case .dictation(let m): for try await r in m.results { add(r.text) }
                }
                return out
            }()
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else { await analyzer.cancelAndFinishNow() }
            let result = try await words
            try Task.checkCancellation()
            return result
        } onCancel: { Task { await analyzer.cancelAndFinishNow() } }
    }

    /// Erkannte Läufe → einzelne Wörter. Enthält ein Lauf mehrere Wörter, wird seine Zeit nach Zeichenzahl verteilt.
    static func append(_ text: AttributedString, to out: inout [Word]) {
        for run in text.runs {
            guard let range = run.audioTimeRange else { continue }
            let parts = String(text[run.range].characters).split(whereSeparator: \.isWhitespace).map(String.init)
            guard !parts.isEmpty else { continue }
            // Satzzeichen als eigener Lauf gehören zum vorigen Wort
            if parts.count == 1, !out.isEmpty, parts[0].allSatisfy({ $0.isPunctuation }) { out[out.count - 1].text += parts[0]; continue }
            let total = Double(parts.reduce(0) { $0 + $1.count })
            var t = range.start.seconds
            for p in parts {
                let d = range.duration.seconds * Double(p.count) / total
                out.append(Word(id: out.count, text: p, start: t, end: t + d, confidence: run.transcriptionConfidence))
                t += d
            }
        }
    }
}
