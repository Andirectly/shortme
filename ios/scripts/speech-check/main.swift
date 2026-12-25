// Führt die echte Erkennung der App (Engines/Speech.swift) auf dem Mac aus: speech-check <ton> <de|en> <aus.json>
import AVFoundation
import Speech

let a = CommandLine.arguments
print("SpeechTranscriber verfügbar:", SpeechTranscriber.isAvailable, "· Sprachen:", await SpeechTranscriber.supportedLocales.count, "· Diktat:", await DictationTranscriber.supportedLocales.count)
print("Modellstatus \(a[2]):", await AppleSpeech.support(a[2]))
let t0 = Date()
do {
    let words = try await AppleSpeech().transcribe(URL(filePath: a[1]), language: a[2]) { _ in }
    let f = try AVAudioFile(forReading: URL(filePath: a[1]))
    let audio = Double(f.length) / f.processingFormat.sampleRate
    print(String(format: "%d Wörter, %.1f s Ton in %.1f s", words.count, audio, Date().timeIntervalSince(t0)))
    for s in SentenceSplitter.split(words) { print(String(format: "%6.2f–%6.2f  ", s.span.start, s.span.end) + s.text) }
    try JSONEncoder().encode(words).write(to: URL(filePath: a[3]))
} catch { print("FEHLER:", error.localizedDescription, error); exit(1) }
