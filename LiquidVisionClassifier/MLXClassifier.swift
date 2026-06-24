import UIKit
import Combine
#if canImport(MLX) && canImport(MLXLMCommon) && canImport(MLXVLM)
import MLX
import MLXLMCommon
import MLXVLM
#endif

struct MLXClassificationResult {
    let surfaceType: String
    let confidence: Float
}

@MainActor
final class MLXClassifier: ObservableObject {

    static let shared = MLXClassifier()

    @Published var modelStatus: String = "MLX unavailable until MLX Swift packages are linked"
    @Published var isLoaded: Bool = false

    let systemPrompt = ClassificationPrompts.defaultSurfacePrompt
    let modelID = "mlx-community/LFM2.5-VL-1.6B-4bit"

    private init() {}

    func preload() {
#if canImport(MLX) && canImport(MLXLMCommon) && canImport(MLXVLM)
        isLoaded = true
        modelStatus = "Ready to load MLX VLM: \(modelID)"
#else
        isLoaded = true
        modelStatus = "MLX packages not linked; using placeholder heuristic"
#endif
    }

    /// MLX VLM entrypoint. When MLX/MLXLMCommon/MLXVLM are linked, replace
    /// `runNativeMLXClassification` with the exact model-container call for the
    /// package revision in use: LLMModelFactory.shared.loadContainer,
    /// Jinja-rendered chat template, MLXArray prompt tokens, and
    /// MLXLMCommon.generate(...). Until then, this stays build-safe.
    func classify(image: UIImage, sourceHint: String? = nil) async -> MLXClassificationResult? {
        if !isLoaded { preload() }

#if canImport(MLX) && canImport(MLXLMCommon) && canImport(MLXVLM)
        if let native = await runNativeMLXClassification(image: image) {
            return native
        }
#endif
        return heuristicClassification(image: image, sourceHint: sourceHint)
    }

#if canImport(MLX) && canImport(MLXLMCommon) && canImport(MLXVLM)
    private func runNativeMLXClassification(image: UIImage) async -> MLXClassificationResult? {
        modelStatus = "MLX frameworks linked; native LFM2.5-VL adapter still needs final API binding"
        // Intended shape once the package API is pinned in Xcode:
        // let container = try await LLMModelFactory.shared.loadContainer(... modelID ...)
        // let messages = [["role": "user", "content": systemPrompt]] plus image payload
        // let prompt = tokenizer.applyChatTemplate(messages, template: .jinja)
        // let promptTokens: MLXArray = ...
        // let output = try await MLXLMCommon.generate(promptTokens: promptTokens, ...)
        // return parse(output)
        return nil
    }
#endif

    private func heuristicClassification(image: UIImage, sourceHint: String? = nil) -> MLXClassificationResult {
        let hint = sourceHint?.lowercased() ?? ""
        if hint.contains("phone") || hint.contains("screen") || hint.contains("tablet") {
            return MLXClassificationResult(surfaceType: "phone", confidence: 0.70)
        }
        if hint.contains("paper") || hint.contains("document") || hint.contains("print") {
            return MLXClassificationResult(surfaceType: "paper", confidence: 0.70)
        }

        // Fallback heuristic based on image aspect ratio. Real MLX inference should replace this branch.
        let aspectRatio = image.size.width / max(image.size.height, 1)
        if aspectRatio < 0.68 {
            return MLXClassificationResult(surfaceType: "phone", confidence: 0.55)
        }
        return MLXClassificationResult(surfaceType: "paper", confidence: 0.55)
    }
}
