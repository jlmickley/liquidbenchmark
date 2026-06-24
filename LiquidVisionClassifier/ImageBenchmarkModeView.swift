import SwiftUI
import QuartzCore
import UIKit

/// UI-only benchmark surface used by ImageBenchmarkUITests.
///
/// Launch the app with `--ui-testing --image-benchmark-mode` and run the
/// `LiquidVisionClassifierImageBenchmarkUITests` scheme/test from Xcode.
struct ImageBenchmarkModeView: View {
    @StateObject private var runner = ImageBenchmarkModeRunner()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Image Benchmark Mode")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textMain)
                Text("XCUITest-visible benchmark harness")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            }

            HStack(spacing: 12) {
                Text("Ready")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Theme.success)
                    .accessibilityIdentifier("BenchmarkReady")

                Text("\(runner.imageCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(Theme.textMain)
                    .accessibilityIdentifier("BenchmarkImageCount")

                Text(runner.mode.shortName)
                    .font(.caption)
                    .foregroundColor(Theme.secondary)
            }

            if let active = runner.activeImage {
                GlassCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(active.fileName)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(Theme.textMain)
                            .lineLimit(1)

                        Text("Expected: \(active.actualClass) • Folder: \(active.trueFolder)/\(active.subfolderType)")
                            .font(.caption2)
                            .foregroundColor(Theme.textSecondary)

                        if let uiImage = runner.activeUIImage {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, minHeight: 240, maxHeight: 420)
                                .background(Color.black.opacity(0.25))
                                .cornerRadius(10)
                                .accessibilityIdentifier("BenchmarkImageViewport")
                        }
                    }
                }
            }

            benchmarkResultPanel

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(runner.images.enumerated()), id: \.element.id) { index, image in
                            Button {
                                Task { await runner.run(index: index) }
                            } label: {
                                HStack {
                                    Text("#\(index)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(Theme.secondary)
                                        .frame(width: 42, alignment: .leading)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(image.fileName)
                                            .font(.system(.caption, design: .monospaced))
                                            .foregroundColor(Theme.textMain)
                                            .lineLimit(1)
                                        Text("\(image.trueFolder)/\(image.subfolderType)")
                                            .font(.caption2)
                                            .foregroundColor(Theme.textSecondary)
                                    }

                                    Spacer()

                                    if runner.currentIndex == index, runner.isRunning {
                                        ProgressView()
                                            .scaleEffect(0.65)
                                    }
                                }
                                .padding(10)
                                .background(Theme.cardBackground.opacity(runner.currentIndex == index ? 0.95 : 0.55))
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.cardBorder.opacity(0.7), lineWidth: 1))
                            }
                            .buttonStyle(PlainButtonStyle())
                            .accessibilityIdentifier("LoadImage_\(index)")
                            .id(index)
                        }
                    }
                }
                .onChange(of: runner.currentIndex) { _, newValue in
                    if let newValue {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
        }
        .padding(16)
        .background(Theme.background.edgesIgnoringSafeArea(.all))
        .onAppear { runner.prepare() }
    }

    @ViewBuilder
    private var benchmarkResultPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let currentIndex = runner.currentIndex, runner.hasLoadedMarker {
                Text("Image \(currentIndex) loaded")
                    .font(.caption)
                    .foregroundColor(Theme.success)
                    .accessibilityIdentifier("ImageLoaded_\(currentIndex)")
            }

            if let result = runner.latestResult {
                HStack(spacing: 10) {
                    Text(result.passed ? "PASS" : "FAIL")
                        .font(.caption.weight(.bold))
                        .foregroundColor(result.passed ? Theme.success : Theme.failure)

                    Text("Pred: \(result.prediction)")
                        .font(.caption)
                        .foregroundColor(Theme.textMain)

                    Text("Expected: \(result.expected)")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)

                    Text("\(Int(result.elapsedSeconds * 1000)) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(Theme.secondary)
                }

                // These hidden/value fields are the XCUITest contract.
                Text(result.passed ? "true" : "false")
                    .accessibilityIdentifier("BenchmarkPass")
                    .accessibilityHidden(true)

                Text(result.score)
                    .accessibilityIdentifier("BenchmarkScore")
                    .accessibilityHidden(true)

                Text(String(format: "%.2f", result.elapsedSeconds * 1000.0))
                    .accessibilityIdentifier("BenchmarkTimeMs")
                    .accessibilityHidden(true)

                Text(result.failureReason ?? "none")
                    .accessibilityIdentifier("BenchmarkFailureReason")
                    .accessibilityHidden(true)
            } else {
                Text("Select an image to run one benchmark case.")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground.opacity(0.7))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.cardBorder.opacity(0.7), lineWidth: 1))
    }
}

@MainActor
final class ImageBenchmarkModeRunner: ObservableObject {
    @Published private(set) var images: [DatasetImage] = []
    @Published private(set) var activeImage: DatasetImage?
    @Published private(set) var activeUIImage: UIImage?
    @Published private(set) var currentIndex: Int?
    @Published private(set) var latestResult: ImageBenchmarkCaseResult?
    @Published private(set) var isRunning = false
    @Published private(set) var hasLoadedMarker = false

    private let datasetManager = DatasetManager()
    private let apiClient = LiquidAPIClient()

    @AppStorage("classification_mode") private var classificationMode: String = "cloud"
    @AppStorage("liquid_api_key") private var apiKey: String = ""
    @AppStorage("liquid_base_url") private var baseURL: String = "https://api.liquid.ai/v1"
    @AppStorage("liquid_model") private var modelName: String = "lfm-2.5-vl-1.6b"
    @AppStorage("classification_prompt") private var prompt: String = ClassificationPrompts.defaultSurfacePrompt

    var imageCount: Int { images.count }
    var mode: InferenceMode { InferenceMode.fromStorage(classificationMode) }

    func prepare() {
        ClassificationPrompts.migrateStoredPromptIfNeeded()
        datasetManager.scanDataset()
        images = datasetManager.images
        if activeImage == nil {
            activeImage = images.first
            activeUIImage = images.first.flatMap { try? loadDatasetUIImage($0) }
        }
        print("IMAGE_BENCHMARK_APP_READY images=\(images.count) mode=\(mode.rawValue) datasetRoot=\(datasetManager.datasetRoot)")
    }

    func run(index: Int) async {
        guard images.indices.contains(index) else { return }
        let image = images[index]

        currentIndex = index
        activeImage = image
        latestResult = nil
        hasLoadedMarker = false
        isRunning = true

        let start = Date()
        do {
            activeUIImage = try loadDatasetUIImage(image)
            let timed = try await classify(image)
            let prediction = parseResponse(timed.rawPrediction)
            let passed = prediction == image.actualClass
            let elapsed = timed.elapsedSeconds > 0 ? timed.elapsedSeconds : Date().timeIntervalSince(start)
            let reason = passed ? nil : "expected_\(image.actualClass)_got_\(prediction)"

            latestResult = ImageBenchmarkCaseResult(
                index: index,
                fileName: image.fileName,
                expected: image.actualClass,
                prediction: prediction,
                passed: passed,
                elapsedSeconds: elapsed,
                failureReason: reason
            )
            hasLoadedMarker = true
        } catch {
            let elapsed = Date().timeIntervalSince(start)
            latestResult = ImageBenchmarkCaseResult(
                index: index,
                fileName: image.fileName,
                expected: image.actualClass,
                prediction: "error",
                passed: false,
                elapsedSeconds: elapsed,
                failureReason: sanitize(error.localizedDescription)
            )
            hasLoadedMarker = true
        }

        if let latestResult {
            print(latestResult.appLogLine)
        }
        isRunning = false
    }

    private func classify(_ image: DatasetImage) async throws -> TimedClassificationResult {
        switch mode {
        case .cloud:
            let (prediction, elapsedSeconds) = try await measureAsync {
                try await apiClient.classifyImage(
                    imagePath: image.filePath,
                    prompt: prompt,
                    apiKey: apiKey,
                    baseURL: baseURL,
                    model: modelName,
                    securityScopedRootBookmark: image.securityScopedRootBookmark
                )
            }
            return TimedClassificationResult(rawPrediction: prediction, elapsedSeconds: elapsedSeconds)
        case .leap:
            let uiImage = try loadDatasetUIImage(image)
            let (result, elapsedSeconds) = await measureAsync {
                await LeapClassifier.shared.classify(image: uiImage)
            }
            guard let result else {
                throw NSError(domain: "ImageBenchmarkMode", code: 500, userInfo: [NSLocalizedDescriptionKey: "Local LeapSDK model failed"])
            }
            return TimedClassificationResult(rawPrediction: result.surfaceType, elapsedSeconds: elapsedSeconds)
        case .mlx:
            let uiImage = try loadDatasetUIImage(image)
            let (result, elapsedSeconds) = await measureAsync {
                await MLXClassifier.shared.classify(image: uiImage, sourceHint: image.filePath)
            }
            guard let result else {
                throw NSError(domain: "ImageBenchmarkMode", code: 500, userInfo: [NSLocalizedDescriptionKey: "MLX model failed"])
            }
            return TimedClassificationResult(rawPrediction: result.surfaceType, elapsedSeconds: elapsedSeconds)
        case .leapTuned:
            let (result, elapsedSeconds) = try await measureAsync {
                await DatasetManager.withSecurityScopedAccess(bookmarkData: image.securityScopedRootBookmark) {
                    await LeapClassifier.shared.classifySideload(imageURL: URL(fileURLWithPath: image.filePath))
                }
            }
            guard let result else {
                throw NSError(domain: "ImageBenchmarkMode", code: 500, userInfo: [NSLocalizedDescriptionKey: "LeapVMTuned model failed"])
            }
            return TimedClassificationResult(rawPrediction: result.surfaceType, elapsedSeconds: elapsedSeconds)
        }
    }

    private func loadDatasetUIImage(_ image: DatasetImage) throws -> UIImage {
        try DatasetManager.withSecurityScopedAccess(bookmarkData: image.securityScopedRootBookmark) {
            guard let uiImage = UIImage(contentsOfFile: image.filePath) else {
                throw NSError(domain: "ImageBenchmarkMode", code: 400, userInfo: [NSLocalizedDescriptionKey: "Failed to load image: \(image.filePath)"])
            }
            return uiImage
        }
    }

    private func parseResponse(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.contains("phone") { return "phone" }
        if cleaned.contains("paper") { return "paper" }
        return cleaned.isEmpty ? "unknown" : cleaned
    }
}

struct ImageBenchmarkCaseResult {
    let index: Int
    let fileName: String
    let expected: String
    let prediction: String
    let passed: Bool
    let elapsedSeconds: Double
    let failureReason: String?

    var score: String { passed ? "1.0" : "0.0" }

    var appLogLine: String {
        "IMAGE_BENCHMARK_APP_RESULT " +
        "index=\(index) " +
        "file=\(sanitize(fileName)) " +
        "expected=\(expected) " +
        "prediction=\(prediction) " +
        "passed=\(passed) " +
        "timeMs=\(String(format: "%.2f", elapsedSeconds * 1000.0)) " +
        "reason=\(failureReason ?? "none")"
    }
}

private func sanitize(_ value: String) -> String {
    value
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
        .replacingOccurrences(of: " ", with: "_")
}
