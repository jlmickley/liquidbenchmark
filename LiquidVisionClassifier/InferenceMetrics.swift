import Foundation

enum ClassificationPrompts {
    static let legacyDefaults: Set<String> = [
        "Is there a phone or a piece of paper in this image? Respond with exactly 'phone' or 'paper'.",
        "Is there a phone or a piece of paper in this image? Respond with exactly 'phone' or 'paper'. Do not include other words or punctuation."
    ]

    static let defaultSurfacePrompt = """
    The image shows a person presenting a document, QR code, or form, either on
    a physical sheet of paper or on a phone or tablet screen.

    - paper: printed on a physical sheet — flat, non-emissive, no UI chrome.
    - phone: displayed on a phone or tablet screen — screen bezel, status bar,
      nav bar, app chrome, pixel glow, reflective glass.
    - unknown: genuinely ambiguous — cannot tell.

    If a phone is showing a photo or screenshot of paper, answer "phone" —
    classify the physical surface, not the displayed content.

    Reply with exactly one word: paper, phone, or unknown.

    Grammar (applied in structured mode only):
    {"type":"string","enum":["paper","phone","unknown"]}
    """

    static func migrateStoredPromptIfNeeded(defaults: UserDefaults = .standard) {
        let key = "classification_prompt"
        guard let storedPrompt = defaults.string(forKey: key) else {
            defaults.set(defaultSurfacePrompt, forKey: key)
            return
        }

        let normalizedStoredPrompt = storedPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedStoredPrompt.isEmpty || legacyDefaults.contains(normalizedStoredPrompt) {
            defaults.set(defaultSurfacePrompt, forKey: key)
        }
    }
}

struct TimedClassificationResult: Equatable {
    let rawPrediction: String
    let elapsedSeconds: Double
}

final class InferenceMetrics: ObservableObject {
    @Published private(set) var scanCount: Int = 0
    @Published private(set) var totalInferenceSeconds: Double = 0
    @Published private(set) var lastInferenceSeconds: Double?

    var averageInferenceSeconds: Double? {
        guard scanCount > 0 else { return nil }
        return totalInferenceSeconds / Double(scanCount)
    }

    func recordInference(seconds: Double) {
        guard seconds >= 0 else { return }
        scanCount += 1
        totalInferenceSeconds += seconds
        lastInferenceSeconds = seconds
    }

    func reset() {
        scanCount = 0
        totalInferenceSeconds = 0
        lastInferenceSeconds = nil
    }

    static func formatted(seconds: Double?) -> String {
        guard let seconds else { return "—" }
        if seconds < 1 {
            return "\(Int((seconds * 1000).rounded())) ms"
        }
        return String(format: "%.2f s", seconds)
    }
}

enum InferenceMode: String, CaseIterable, Equatable {
    case cloud
    case leap
    case mlx
    case leapTuned = "leap_tuned"

    var displayName: String {
        switch self {
        case .cloud: return "Cloud API Model"
        case .leap: return "Local Leap VLM"
        case .mlx: return "Local MLX Model"
        case .leapTuned: return "Leap VLM Tuned"
        }
    }

    var shortName: String {
        switch self {
        case .cloud: return "Cloud API"
        case .leap: return "Leap VLM"
        case .mlx: return "MLX"
        case .leapTuned: return "Leap Tuned"
        }
    }

    static func fromStorage(_ value: String) -> InferenceMode {
        if value == "local" { return .leap } // Backward compatibility with previous setting.
        if value == "tuned" { return .leapTuned } // Backward compatibility with sideload setting.
        return InferenceMode(rawValue: value) ?? .cloud
    }
}

func measureAsync<T>(_ operation: () async throws -> T) async rethrows -> (T, Double) {
    let start = Date()
    let value = try await operation()
    return (value, Date().timeIntervalSince(start))
}
