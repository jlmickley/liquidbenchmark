import SwiftUI
import PhotosUI

struct QuickScanView: View {
    @ObservedObject var apiClient: LiquidAPIClient
    @StateObject var localClassifier = LeapClassifier.shared
    @StateObject var mlxClassifier = MLXClassifier.shared
    
    @State private var selectedImage: UIImage? = nil
    @State private var imagePath: String = ""
    @State private var classificationResult: String = ""
    @State private var isScanning = false
    @State private var errorMessage: String = ""
    
    @State private var selectedPhotosItem: PhotosPickerItem? = nil
    @State private var showFileImporter = false
    
    @AppStorage("classification_mode") var classificationMode: String = "cloud"
    @AppStorage("liquid_api_key") var apiKey: String = ""
    @AppStorage("liquid_base_url") var baseURL: String = "https://api.liquid.ai/v1"
    @AppStorage("liquid_model") var modelName: String = "lfm-2.5-vl-1.6b"
    @AppStorage("classification_prompt") var prompt: String = "The image shows a person presenting a document, QR code, or form, either on\na physical sheet of paper or on a phone or tablet screen.\n\n - paper: printed on a physical sheet — flat, non-emissive, no UI chrome.\n - phone: displayed on a phone or tablet screen — screen bezel, status bar,\n  nav bar, app chrome, pixel glow, reflective glass.\n - unknown: genuinely ambiguous — cannot tell.\n\n If a phone is showing a photo or screenshot of paper, answer \"phone\" —\n classify the physical surface, not the displayed content.\n\n Reply with exactly one word: paper, phone, or unknown.\n\n Grammar (applied in structured mode only):\n {\"type\":\"string\",\"enum\":[\"paper\",\"phone\",\"unknown\"]}"
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Single Image Quick Scan")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textMain)
                
                Text("Import a photo from your library or local simulator folder to inspect with Liquid VLM.")
                    .font(.body)
                    .foregroundColor(Theme.textSecondary)
                
                VStack(spacing: 20) {
                    // Image Box
                    if let img = selectedImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .frame(height: 250)
                            .cornerRadius(12)
                            .shadow(radius: 6)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cardBorder, lineWidth: 1))
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 44))
                                .foregroundColor(Theme.textSecondary)
                            Text("No image selected")
                                .font(.headline)
                                .foregroundColor(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                        .background(Color.black.opacity(0.2))
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                                .foregroundColor(Theme.cardBorder)
                        )
                    }
                    
                    // Buttons Row
                    HStack(spacing: 12) {
                        PhotosPicker(selection: $selectedPhotosItem, matching: .images) {
                            HStack {
                                Image(systemName: "photo.fill")
                                Text("Photos Library")
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.cardBorder)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                        
                        Button(action: {
                            showFileImporter = true
                        }) {
                            HStack {
                                Image(systemName: "folder.fill")
                                Text("Simulator Disk")
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Theme.cardBorder)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                        
                        if selectedImage != nil {
                            Button(action: {
                                selectedImage = nil
                                imagePath = ""
                                classificationResult = ""
                                errorMessage = ""
                            }) {
                                Text("Clear")
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Theme.failure.opacity(0.2))
                                    .foregroundColor(Theme.failure)
                                    .cornerRadius(8)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    
                    // Results Card
                    GlassCard {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("Classification Output (\(InferenceMode.fromStorage(classificationMode).displayName))")
                                    .font(.headline)
                                    .foregroundColor(Theme.textMain)
                                Spacer()
                            }
                            
                            Divider().background(Theme.cardBorder)
                            
                            if isScanning {
                                VStack(spacing: 12) {
                                    ProgressView()
                                    Text("Processing vision inference...")
                                        .font(.caption)
                                        .foregroundColor(Theme.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 100)
                            } else if !classificationResult.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack {
                                        Text("Predicted Surface:")
                                            .font(.subheadline)
                                            .foregroundColor(Theme.textSecondary)
                                        
                                        let cleanResult = classificationResult.lowercased()
                                        let isPhone = cleanResult.contains("phone")
                                        let isPaper = cleanResult.contains("paper")
                                        
                                        Text(isPhone ? "PHONE" : (isPaper ? "PAPER" : "UNKNOWN"))
                                            .font(.subheadline.weight(.bold))
                                            .foregroundColor(isPhone ? Theme.secondary : (isPaper ? Theme.primaryLight : Theme.warning))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 2)
                                            .background(isPhone ? Theme.secondary.opacity(0.2) : (isPaper ? Theme.primary.opacity(0.2) : Theme.warning.opacity(0.2)))
                                            .cornerRadius(4)
                                    }
                                    
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Raw Output:")
                                            .font(.caption)
                                            .foregroundColor(Theme.textSecondary)
                                        Text(classificationResult)
                                            .font(.system(.body, design: .monospaced))
                                            .padding(10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(Color.black.opacity(0.3))
                                            .cornerRadius(6)
                                    }
                                }
                            } else if !errorMessage.isEmpty {
                                Text(errorMessage)
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundColor(Theme.failure)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.failure.opacity(0.1))
                                    .cornerRadius(6)
                            } else {
                                Text("Import an image and click classify to inspect.")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 60)
                            }
                            
                            if selectedImage != nil && !isScanning {
                                Button(action: {
                                    runScan()
                                }) {
                                    Text("Classify Image")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Theme.primaryGradient)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.background.edgesIgnoringSafeArea(.all))
        .onChange(of: selectedPhotosItem) { newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    DispatchQueue.main.async {
                        self.selectedImage = img
                        self.classificationResult = ""
                        self.errorMessage = ""
                    }
                }
            }
        }
        .onAppear {
            classificationMode = InferenceMode.fromStorage(classificationMode).rawValue
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    _ = url.startAccessingSecurityScopedResource()
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
                        self.selectedImage = img
                        self.classificationResult = ""
                        self.errorMessage = ""
                    }
                }
            case .failure(let err):
                self.errorMessage = "Failed to load file: \(err.localizedDescription)"
            }
        }
    }
    
    func runScan() {
        guard let img = selectedImage else { return }
        isScanning = true
        errorMessage = ""
        classificationResult = ""
        
        Task {
            do {
                let activeMode = InferenceMode.fromStorage(classificationMode)
                let output: String
                switch activeMode {
                case .cloud:
                    output = try await apiClient.classifyImage(
                        image: img,
                        prompt: prompt,
                        apiKey: apiKey,
                        baseURL: baseURL,
                        model: modelName
                    )
                case .leap:
                    guard let result = await LeapClassifier.shared.classify(image: img) else {
                        throw NSError(domain: "QuickScan", code: 500, userInfo: [NSLocalizedDescriptionKey: "Local LeapSDK VLM returned nil result. Ensure the local model is preloaded."])
                    }
                    output = "Surface Type: \(result.surfaceType) (Confidence: \(Int(result.confidence * 100))%)"
                case .mlx:
                    guard let result = await MLXClassifier.shared.classify(image: img, sourceHint: imagePath) else {
                        throw NSError(domain: "QuickScan", code: 500, userInfo: [NSLocalizedDescriptionKey: "MLX model failed. Ensure MLX frameworks/model are available or use the placeholder backend."])
                    }
                    output = "Surface Type: \(result.surfaceType) (Confidence: \(Int(result.confidence * 100))%)"
                case .leapTuned:
                    guard let result = await LeapClassifier.shared.classifySideload(image: img) else {
                        throw NSError(domain: "QuickScan", code: 500, userInfo: [NSLocalizedDescriptionKey: "LeapVMTuned VLM returned nil. Ensure both model and projector .gguf files are imported in Settings."])
                    }
                    output = "Surface Type: \(result.surfaceType) (Confidence: \(Int(result.confidence * 100))%)"
                }
                DispatchQueue.main.async {
                    self.isScanning = false
                    self.classificationResult = output
                }
            } catch {
                DispatchQueue.main.async {
                    self.isScanning = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
}
