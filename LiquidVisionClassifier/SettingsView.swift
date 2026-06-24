import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @AppStorage("classification_mode") var classificationMode: String = "cloud"
    @AppStorage("liquid_api_key") var apiKey: String = ""
    @AppStorage("liquid_base_url") var baseURL: String = "https://api.liquid.ai/v1"
    @AppStorage("liquid_model") var modelName: String = "lfm-2.5-vl-1.6b"
    @AppStorage("classification_prompt") var prompt: String = "Is there a phone or a piece of paper in this image? Respond with exactly 'phone' or 'paper'. Do not include other words or punctuation."
    @AppStorage("dataset_root_path") var datasetPath: String = "/Users/jmickley/gemini/data"
    
    @ObservedObject var apiClient: LiquidAPIClient
    @ObservedObject var datasetManager: DatasetManager
    @StateObject var localClassifier = LeapClassifier.shared
    @StateObject var mlxClassifier = MLXClassifier.shared
    
    @State private var testResult: String = ""
    @State private var testStatus: Bool? = nil
    @State private var isTesting = false
    @State private var showFolderPicker = false
    @State private var showGGUFImporter = false
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("API & App Configurations")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textMain)
                
                Text("Configure local on-device inference or cloud API parameters.")
                    .font(.body)
                    .foregroundColor(Theme.textSecondary)
                    .padding(.bottom, 10)
                
                // Mode Select
                GlassCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Active Inference Mode")
                            .font(.headline)
                            .foregroundColor(Theme.textMain)
                        
                        Divider().background(Theme.cardBorder)
                        
                        Picker("Select Model Location", selection: $classificationMode) {
                            Text("Cloud API").tag(InferenceMode.cloud.rawValue)
                            Text("Base VLM").tag(InferenceMode.leap.rawValue)
                            Text("MLX").tag(InferenceMode.mlx.rawValue)
                            Text("LeapVMTuned").tag(InferenceMode.leapTuned.rawValue)
                        }
                        .pickerStyle(SegmentedPickerStyle())
                        .padding(.vertical, 6)
                        
                        let activeMode = InferenceMode.fromStorage(classificationMode)
                        
                        if activeMode == .leap {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Local VLM Status:")
                                        .font(.subheadline)
                                        .foregroundColor(Theme.textSecondary)
                                    Text(localClassifier.modelStatus)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(Theme.secondary)
                                }
                                
                                if localClassifier.downloadProgress > 0.0 && localClassifier.downloadProgress < 1.0 {
                                    ProgressView(value: localClassifier.downloadProgress, total: 1.0)
                                        .accentColor(Theme.secondary)
                                }
                                
                                Button(action: {
                                    localClassifier.preload()
                                }) {
                                    Text("Preload & Download VLM Model")
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(Theme.secondary)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                            .padding(.top, 4)
                        }
                        
                        if activeMode == .mlx {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("MLX Status:")
                                        .font(.subheadline)
                                        .foregroundColor(Theme.textSecondary)
                                    Text(mlxClassifier.modelStatus)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(Theme.secondary)
                                }
                                
                                Button(action: {
                                    mlxClassifier.preload()
                                }) {
                                    Text("Preload MLX Model")
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(Theme.secondary)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(PlainButtonStyle())
                                
                                Text("Planned MLX backend: mlx-community/LFM2.5-VL-1.6B-4bit via MLXVLM/MLXLMCommon. Current implementation is a compile-safe placeholder until MLX frameworks are linked.")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                            .padding(.top, 4)
                        }
                        
                        if activeMode == .leapTuned {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("LeapVMTuned Status:")
                                        .font(.subheadline)
                                        .foregroundColor(Theme.textSecondary)
                                    Text(localClassifier.sideloadStatus)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(Theme.secondary)
                                }
                                
                                if !localClassifier.importedFiles.isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Imported Sandbox Files:")
                                            .font(.caption)
                                            .foregroundColor(Theme.textSecondary)
                                        
                                        ForEach(localClassifier.importedFiles, id: \.self) { file in
                                            Text("• \(file)")
                                                .font(.system(.caption, design: .monospaced))
                                                .foregroundColor(Theme.textMain)
                                                .lineLimit(1)
                                        }
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.black.opacity(0.3))
                                    .cornerRadius(6)
                                }
                                
                                HStack(spacing: 12) {
                                    Button(action: {
                                        showGGUFImporter = true
                                    }) {
                                        HStack {
                                            Image(systemName: "square.and.arrow.down")
                                            Text("Import .gguf Weights...")
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Theme.primary)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                    
                                    Button(action: {
                                        localClassifier.preloadSideload()
                                    }) {
                                        Text("Preload VLM")
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(Theme.secondary)
                                            .foregroundColor(.white)
                                            .cornerRadius(8)
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                    
                                    Button(action: {
                                        localClassifier.clearAllImportedFiles()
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
                                .padding(.top, 4)
                            }
                            .padding(.top, 4)
                        }
                    }
                }
                
                // Cloud API Box
                if InferenceMode.fromStorage(classificationMode) == .cloud {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Cloud API Connection Settings")
                                .font(.headline)
                                .foregroundColor(Theme.textMain)
                            
                            Divider().background(Theme.cardBorder)
                            
                            VStack(alignment: .leading, spacing: 6) {
                                Text("API Base URL")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                TextField("https://api.liquid.ai/v1", text: $baseURL)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                                    .padding(.vertical, 2)
                            }
                            
                            VStack(alignment: .leading, spacing: 6) {
                                Text("API Key")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                SecureField("Enter Liquid AI API Key", text: $apiKey)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                                    .padding(.vertical, 2)
                            }
                            
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Vision Model Name")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                TextField("lfm-2.5-vl-1.6b", text: $modelName)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                                    .padding(.vertical, 2)
                            }
                            
                            HStack {
                                Button(action: {
                                    runConnectionTest()
                                }) {
                                    HStack {
                                        if isTesting {
                                            ProgressView().scaleEffect(0.5).frame(width: 16, height: 16)
                                        } else {
                                            Image(systemName: "network")
                                        }
                                        Text("Test Cloud Connection")
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(Theme.primary)
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                                }
                                .buttonStyle(PlainButtonStyle())
                                .disabled(isTesting || apiKey.isEmpty || baseURL.isEmpty)
                                
                                if testStatus != nil {
                                    HStack(spacing: 6) {
                                        Image(systemName: testStatus! ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundColor(testStatus! ? Theme.success : Theme.failure)
                                        Text(testResult)
                                            .font(.caption)
                                            .foregroundColor(testStatus! ? Theme.success : Theme.failure)
                                    }
                                    .padding(.leading, 10)
                                }
                                
                                Spacer()
                            }
                        }
                    }
                }
                
                // Prompt Box
                GlassCard {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Dataset and Prompt Customization")
                            .font(.headline)
                            .foregroundColor(Theme.textMain)
                        
                        Divider().background(Theme.cardBorder)
                        
                        let activeMode = InferenceMode.fromStorage(classificationMode)
                        if activeMode == .cloud {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("System Prompt")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                TextEditor(text: $prompt)
                                    .font(.system(.body, design: .monospaced))
                                    .padding(4)
                                    .frame(height: 80)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.cardBorder, lineWidth: 1))
                            }
                        } else if activeMode == .leap {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Local Leap Model System Prompt (Hardcoded in LeapClassifier)")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                Text("""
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
""")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(Theme.textSecondary.opacity(0.8))
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.black.opacity(0.2))
                                    .cornerRadius(6)
                            }
                        } else if activeMode == .mlx {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("MLX Model Notes")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                Text("""
MLX is an alternate Apple edge inference backend. Target model: mlx-community/LFM2.5-VL-1.6B-4bit. Expected integration path: LLMModelFactory.shared.loadContainer from mlx-swift-examples, MLXLMCommon.generate(...), prompt tokens, and a Jinja-rendered chat template. Current app code keeps a compile-safe MLXClassifier facade until MLXLLM/MLXLMCommon/MLXVLM are linked.
""")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(Theme.textSecondary.opacity(0.8))
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.black.opacity(0.2))
                                    .cornerRadius(6)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("LeapVMTuned System Prompt (Verbatim in LeapClassifier User Message)")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                                Text("""
The image may show a person presenting a document, QR code, or form, either on a phone screen or on paper. Look for structural cues: phones have screen edges, status bars, navigation bars, search bars, widgets; paper does not. Classify as phone or paper. Reply with one word only: phone or paper.
""")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(Theme.textSecondary.opacity(0.8))
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.black.opacity(0.2))
                                    .cornerRadius(6)
                            }
                        }
                        
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Local Dataset Root Folder")
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)
                            
                            HStack {
                                TextField("Path to dataset", text: $datasetPath)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                                    .disabled(true)
                                
                                Button(action: {
                                    showFolderPicker = true
                                }) {
                                    HStack {
                                        Image(systemName: "folder")
                                        Text("Select...")
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.primary)
                                    .foregroundColor(.white)
                                    .cornerRadius(6)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                            .padding(.vertical, 2)
                        }
                        
                        Button(action: {
                            datasetManager.scanDataset()
                        }) {
                            Text("Reload Dataset Contents")
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Theme.secondary)
                                .foregroundColor(.white)
                                .cornerRadius(8)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.background.edgesIgnoringSafeArea(.all))
        .onAppear {
            classificationMode = InferenceMode.fromStorage(classificationMode).rawValue
        }
        .sheet(isPresented: $showFolderPicker) {
            DocumentFolderPicker { selectedURL in
                datasetManager.saveBookmark(url: selectedURL)
                datasetPath = datasetManager.datasetRoot
                datasetManager.scanDataset()
            }
        }
        .fileImporter(
            isPresented: $showGGUFImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let selectedURL = urls.first else { return }
                do {
                    try localClassifier.importFile(at: selectedURL)
                } catch {
                    print("Failed to import VLM weights: \(error)")
                }
            case .failure(let error):
                print("Failed to select GGUF file: \(error)")
            }
        }
    }
    
    func runConnectionTest() {
        isTesting = true
        testStatus = nil
        testResult = "Testing..."
        
        Task {
            let res = await apiClient.testConnection(apiKey: apiKey, baseURL: baseURL, model: modelName)
            DispatchQueue.main.async {
                isTesting = false
                switch res {
                case .success:
                    testStatus = true
                    testResult = "Connection Successful!"
                case .failure(let err):
                    testStatus = false
                    testResult = "Failed: \(err.localizedDescription)"
                }
            }
        }
    }
}

struct DocumentFolderPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder, .directory], asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: (URL) -> Void
        private let dismiss: DismissAction

        init(onPick: @escaping (URL) -> Void, dismiss: DismissAction) {
            self.onPick = onPick
            self.dismiss = dismiss
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                dismiss()
                return
            }
            onPick(url)
            dismiss()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            dismiss()
        }
    }
}
