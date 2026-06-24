import UIKit
import LeapSDK

struct LeapClassificationResult {
    let surfaceType: String
    let confidence: Float
}

@MainActor
final class LeapClassifier: ObservableObject {

    static let shared = LeapClassifier()

    @Published var downloadProgress: Double = 0.0
    @Published var modelStatus: String = "Not Preloaded"
    @Published var sideloadStatus: String = "GGUF Files Not Imported"
    @Published var importedFiles: [String] = []

    private var modelRunner: LeapModelRunner?
    private var sideloadModelRunner: LeapModelRunner?
    private var isLoading = false
    
    private typealias LeapChatMessage = LeapSDK.ChatMessage
    private typealias LeapModelRunner = LeapSDK.ModelRunner
    private typealias LeapChatMessageContent = LeapSDK.ChatMessageContent

    private init() {
        refreshImportedFiles()
    }

    func preload() {
        guard modelRunner == nil, !isLoading else { return }
        Task { await loadModelIfNeeded() }
    }

    func preloadSideload() {
        guard sideloadModelRunner == nil, !isLoading else { return }
        Task { await loadSideloadModelIfNeeded() }
    }

    // MARK: - Sideloaded Fine-Tuned Model Inference (LeapVMTuned)
    
    func classifySideload(image: UIImage) async -> LeapClassificationResult? {
        guard let imageData = image.jpegData(compressionQuality: 1.0) else {
            print("LeapClassifier: failed to extract JPEG bytes from image")
            return nil
        }
        return await classifySideload(imageData: imageData)
    }

    func classifySideload(imageURL: URL) async -> LeapClassificationResult? {
        do {
            let imageData = try Data(contentsOf: imageURL)
            return await classifySideload(imageData: imageData)
        } catch {
            print("LeapClassifier: failed to read raw bytes from URL \(imageURL): \(error)")
            return nil
        }
    }

    func classifySideload(imageData: Data) async -> LeapClassificationResult? {
        guard let runner = await loadSideloadModelIfNeeded() else {
            print("LeapClassifier: sideload model not available – skipping classification")
            return nil
        }
        
        let prompt = """
        The image shows a person presenting a document, QR code, or form, either on
          a physical sheet of paper or on a phone or tablet screen.

          - paper: printed on a physical sheet — flat, non-emissive, no UI chrome.
          - phone: displayed on a phone or tablet screen — screen bezel, status bar,
            nav bar, app chrome, pixel glow, reflective glass.

        Classify as phone or paper. Reply with one word only: phone or paper.
        """
        
        do {
            // High-quality internal Lanczos resize: pass raw bytes with maxLongSide: 512
            let imageContent = try ChatMessageContent.fromImageData(imageData, maxLongSide: 512)
            
            // Multimodal input MUST be placed inside the USER message alongside the image, not in the system prompt
            let message = ChatMessage(
                role: .user,
                content: [imageContent, ChatMessageContent.text(prompt)],
                reasoningContent: nil,
                functionCalls: nil
            )
            
            print("LeapClassifier: prompt for image (LeapVMTuned user message):\n\(prompt)")
            
            let conversation = runner.createConversation(systemPrompt: "")
            var fullText = ""
            let options = GenerationOptions()
                .with(temperature: 0.0)
                .with(topK: 1)
                .with(rngSeed: 42)
                .with(maxTokens: 1)
            
            for try await response in conversation.generateResponse(
                message: message,
                generationOptions: options
            ) {
                switch onEnum(of: response) {
                case .chunk(let chunk):
                    fullText.append(chunk.text)
                case .complete:
                    break
                default:
                    break
                }
            }
            
            return parseResult(from: fullText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), isSideload: true)
        } catch {
            print("LeapClassifier: sideload classification error – \(error)")
            return nil
        }
    }

    // MARK: - Preloaded Base Model Inference
    
    func classify(image: UIImage) async -> LeapClassificationResult? {
        guard let runner = await loadModelIfNeeded() else {
            print("LeapClassifier: base model not available – skipping classification")
            return nil
        }
        
        let systemPrompt =
        """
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
        print("LeapClassifier: prompt for image (Base VLM system prompt):\n\(systemPrompt)")
        
        let conversation = runner.createConversation(systemPrompt: systemPrompt)
        
        let userMessage: LeapChatMessage
        do {
            let smallImage = resized(image, maxDimension: 256)
            userMessage = ChatMessage(
                role: .user,
                content: try LeapChatMessageContent.fromUIImage(smallImage)
            )
        } catch {
            print("LeapClassifier: failed to build chat message from image – \(error)")
            return nil
        }
        
        var fullText = ""
        do {
            let options = GenerationOptions()
                .with(temperature: 0.0)
                .with(topK: 1)
                .with(rngSeed: 42)
                .with(maxTokens: 1)
            
            for try await response in conversation.generateResponse(
                message: userMessage,
                generationOptions: options
            ) {
                switch onEnum(of: response){
                case .chunk(let chunk):
                    fullText.append(chunk.text)
                case .complete:
                    break
                default:
                    break
                }
            }
        } catch {
            print("LeapClassifier: generation error – \(error)")
            return nil
        }
        
        return parseResult(from: fullText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), isSideload: false)
    }

    func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(maxDimension / size.width, maxDimension / size.height, 1.0)
        guard scale < 1.0 else { return image }
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
    }

    // MARK: - Sandbox Helper Operations
    
    func refreshImportedFiles() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        do {
            let files = try fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)
            let ggufFiles = files.filter { $0.pathExtension.lowercased() == "gguf" }.map { $0.lastPathComponent }
            DispatchQueue.main.async {
                self.importedFiles = ggufFiles
                if ggufFiles.isEmpty {
                    self.sideloadStatus = "No GGUF files imported yet."
                } else {
                    let models = ggufFiles.filter { !$0.lowercased().contains("mmproj") }
                    let projectors = ggufFiles.filter { $0.lowercased().contains("mmproj") }
                    
                    if models.isEmpty {
                        self.sideloadStatus = "Need Model GGUF (e.g., LFM2-VL-450M-ailatech-paper-phone-Q8_0.gguf)"
                    } else if projectors.isEmpty {
                        self.sideloadStatus = "Need Projector GGUF (e.g., mmproj-LFM2-VL-450M-Q8_0.gguf)"
                    } else {
                        self.sideloadStatus = "Ready: \(models.first!)"
                    }
                }
            }
        } catch {
            print("LeapClassifier: failed to list documents: \(error)")
        }
    }

    func importFile(at sourceURL: URL) throws {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        
        let destinationURL = docs.appendingPathComponent(sourceURL.lastPathComponent)
        
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        
        try fm.copyItem(at: sourceURL, to: destinationURL)
        refreshImportedFiles()
    }
    
    func clearAllImportedFiles() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        do {
            let files = try fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)
            for file in files {
                if file.pathExtension.lowercased() == "gguf" {
                    try fm.removeItem(at: file)
                }
            }
            self.sideloadModelRunner = nil
            refreshImportedFiles()
        } catch {
            print("LeapClassifier: failed to clear documents: \(error)")
        }
    }

    // MARK: - Model Loaders
    
    @discardableResult
    private func loadSideloadModelIfNeeded() async -> LeapModelRunner? {
        if let existing = sideloadModelRunner { return existing }
        guard !isLoading else { return nil }
        
        isLoading = true
        DispatchQueue.main.async {
            self.sideloadStatus = "Loading local GGUFs..."
        }
        defer { isLoading = false }
        
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        
        var modelFileURL: URL? = nil
        do {
            let files = try fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)
            modelFileURL = files.first { $0.pathExtension.lowercased() == "gguf" && !$0.lastPathComponent.lowercased().contains("mmproj") }
        } catch {
            print("LeapClassifier: failed to list documents container: \(error)")
        }
        
        guard let modelURL = modelFileURL else {
            DispatchQueue.main.async {
                self.sideloadStatus = "Error: No model GGUF file found in Documents."
            }
            return nil
        }
        
        do {
            let runner = try await Leap.shared.load(
                url: modelURL,
                contextSize: 1024,
                cpuThreads: nil,
                autoDetectCompanionFiles: true
            )
            self.sideloadModelRunner = runner
            DispatchQueue.main.async {
                self.sideloadStatus = "Preloaded & Ready (LeapVMTuned)"
            }
            return runner
        } catch {
            DispatchQueue.main.async {
                self.sideloadStatus = "Error loading GGUF: \(error.localizedDescription)"
            }
            return nil
        }
    }

    @discardableResult
    private func loadModelIfNeeded() async -> LeapModelRunner? {
        if let existing = modelRunner { return existing }
        guard !isLoading else { return nil }
        
        isLoading = true
        
        DispatchQueue.main.async {
            self.modelStatus = "Downloading Model..."
        }
        
        defer { isLoading = false }

        do {
            let runner = try await Leap.shared.load(
                model: "LFM2.5-VL-1.6B",
                quantization: "Q4_0",
                options: LiquidInferenceEngineManifestOptions(
                    contextSize: 1024,
                    nGpuLayers: 99,
                )
            ) { [weak self] progress, speed in
                Task { @MainActor in
                    self?.downloadProgress = Double(progress)
                    if progress < 1.0 {
                        self?.modelStatus = "Downloading: \(Int(progress * 100))%"
                    } else {
                        self?.modelStatus = "Loading model into memory..."
                    }
                }
            }
            self.modelRunner = runner
            DispatchQueue.main.async {
                self.modelStatus = "Preloaded & Ready (Local VLM)"
            }
            return runner
        } catch {
            DispatchQueue.main.async {
                self.modelStatus = "Failed to load local model: \(error.localizedDescription)"
            }
            return nil
        }
    }

    private func parseResult(from text: String, isSideload: Bool) -> LeapClassificationResult {
        let isPhone = text.contains("phone")
        let isPaper = text.contains("paper")
        let sourceTag = isSideload ? "LeapVMTuned" : "Base VLM"
        print("LeapClassifier: raw text '\(text)' (\(sourceTag))")
        
        if isPhone && !isPaper {
            return LeapClassificationResult(surfaceType: "Phone (\(sourceTag))", confidence: 0.95)
        } else if isPaper && !isPhone {
            return LeapClassificationResult(surfaceType: "Paper (\(sourceTag))", confidence: 0.95)
        } else {
            print("LeapClassifier: ambiguous response '\(text)' – defaulting to Paper")
            return LeapClassificationResult(surfaceType: "Paper (\(sourceTag))", confidence: 0.50)
        }
    }
}
