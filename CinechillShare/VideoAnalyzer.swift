//
//  VideoAnalyzer.swift
//  CinechillShare
//

import AVFoundation
import Foundation
import Speech
import Vision

/// Ce qu'on a lu et entendu dans une vidéo partagée en fichier.
nonisolated struct VideoAnalysis: Sendable {
    /// Les lignes de texte écrites sur l'image, dans l'ordre d'apparition,
    /// sans doublon.
    let screenText: String?
    /// La transcription de ce qui est dit.
    let speech: String?

    static let none = VideoAnalysis(screenText: nil, speech: nil)

    var isEmpty: Bool { screenText == nil && speech == nil }
}

/// L'analyse d'une vidéo, entièrement sur le téléphone.
///
/// Deux signaux, choisis par Pierre le 10 décembre 2026 : le texte écrit sur
/// la vidéo et ce qui y est dit. Les images elles-mêmes (reconnaître un film
/// à ses plans) demanderaient un modèle payant hors de l'appareil : écarté.
///
/// Rien ne quitte le téléphone ici. La transcription n'a lieu que si l'appareil
/// sait la faire sans réseau (`supportsOnDeviceRecognition`) ; sinon on s'en
/// passe plutôt que d'envoyer le son chez Apple. Seul le texte obtenu part
/// ensuite au serveur, qui le cherche dans TMDB.
nonisolated enum VideoAnalyzer {
    /// Images analysées au plus. Un texte de titre reste à l'écran au moins
    /// deux secondes ; trente images couvrent une vidéo d'une minute à ce
    /// rythme, sans faire attendre plus de quelques secondes.
    private static let maxFrames = 30
    /// La transcription s'arrête là, quoi qu'il arrive : la feuille de partage
    /// ne doit pas rester bloquée.
    private static let speechTimeout: TimeInterval = 40

    // MARK: - Le texte écrit

    @concurrent
    static func screenText(in url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        let seconds = duration.seconds
        guard seconds.isFinite, seconds > 0 else { return nil }

        let step = max(1.0, seconds / Double(maxFrames))
        let times = stride(from: min(0.5, seconds / 2), to: seconds, by: step)
            .prefix(maxFrames)
            .map { CMTime(seconds: $0, preferredTimescale: 600) }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        // Assez pour lire un texte de vidéo verticale, assez peu pour tenir
        // dans la mémoire d'une extension.
        generator.maximumSize = CGSize(width: 720, height: 1280)
        let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        var lines: [String] = []
        var seen = Set<String>()
        for await result in generator.images(for: times) {
            if Task.isCancelled { break }
            guard let image = try? result.image else { continue }
            for line in recognizeText(in: image) {
                let key = line.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard key.count >= 2, seen.insert(key).inserted else { continue }
                lines.append(line)
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func recognizeText(in image: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["fr-FR", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image)
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first,
                  candidate.confidence >= 0.5
            else { return nil }
            return candidate.string
        }
    }

    // MARK: - Ce qui est dit

    @concurrent
    static func speech(in url: URL) async -> String? {
        guard await authorizeSpeech() else { return nil }
        // Le français d'abord : ce sont les vidéos que Pierre partage. Un titre
        // anglais prononcé en français sort parfois écorché ; le texte écrit
        // et la légende rattrapent ce cas.
        let locale = Locale(identifier: ShareLanguage.isFrench ? "fr-FR" : "en-US")
        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition
        else { return nil }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true

        let once = ResumeOnce()
        return await withCheckedContinuation { continuation in
            once.task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString
                    once.run { continuation.resume(returning: text.isEmpty ? nil : text) }
                } else if error != nil {
                    once.run { continuation.resume(returning: nil) }
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + speechTimeout) {
                once.run {
                    once.task?.cancel()
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func authorizeSpeech() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        default:
            return false
        }
    }
}

/// Garantit qu'une continuation n'est reprise qu'une fois : la reconnaissance
/// peut rappeler plusieurs fois, et le délai de garde court en parallèle.
///
/// `@unchecked` parce que tout son état passe par le verrou.
private nonisolated final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var storedTask: SFSpeechRecognitionTask?

    /// La reconnaissance en cours, que le délai de garde annule.
    var task: SFSpeechRecognitionTask? {
        get { lock.withLock { storedTask } }
        set { lock.withLock { storedTask = newValue } }
    }

    func run(_ body: () -> Void) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { body() }
    }
}
