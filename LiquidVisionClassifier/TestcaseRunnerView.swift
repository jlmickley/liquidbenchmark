import SwiftUI

struct TestcaseRunnerView: View {
    @ObservedObject var datasetManager: DatasetManager
    @ObservedObject var apiClient: LiquidAPIClient
    
    @AppStorage("classification_mode") var classificationMode: String = "cloud"
    @AppStorage("liquid_api_key") var apiKey: String = ""
    @AppStorage("liquid_base_url") var baseURL: String = "https://api.liquid.ai/v1"
    @AppStorage("liquid_model") var modelName: String = "lfm-2.5-vl-1.6b"
    @AppStorage("classification_prompt") var prompt: String = "The image shows a person presenting a document, QR code, or form, either on\na physical sheet of paper or on a phone or tablet screen.\n\n - paper: printed on a physical sheet — flat, non-emissive, no UI chrome.\n - phone: displayed on a phone or tablet screen — screen bezel, status bar,\n  nav bar, app chrome, pixel glow, reflective glass.\n - unknown: genuinely ambiguous — cannot tell.\n\n If a phone is showing a photo or screenshot of paper, answer \"phone\" —\n classify the physical surface, not the displayed content.\n\n Reply with exactly one word: paper, phone, or unknown.\n\n Grammar (applied in structured mode only):\n {\"type\":\"string\",\"enum\":[\"paper\",\"phone\",\"unknown\"]}"
    
    @State private var selectedFilter: String = "all"
    @State private var scanLimit: Int = 10
    @State private var scanOnlyIncorrects = true
    @State private var progressText: String = ""
    @State private var progressValue: Double = 0.0
    @State private var isRunningSuite = false
    @State private var activeScanIndex: Int = 0
    @State private var totalScanCount: Int = 0
    @State private var searchQuery: String = ""
    @State private var paperCorrectRunSummary = CategoryRunSummary()
    @State private var paperIncorrectRunSummary = CategoryRunSummary()
    @State private var phoneCorrectRunSummary = CategoryRunSummary()
    @State private var phoneIncorrectRunSummary = CategoryRunSummary()
    @State private var runMetrics = InferenceMetricsSnapshot()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dataset Testcase Suite")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textMain)
                    Text("Inference Mode: \(InferenceMode.fromStorage(classificationMode).displayName)")
                        .font(.caption)
                        .foregroundColor(Theme.secondary)
                }
                
                Spacer()
                
                Button(action: {
                    resetRunSummaries()
                    datasetManager.scanDataset()
                }) {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("Reload")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.cardBorder)
                    .foregroundColor(.white)
                    .cornerRadius(6)
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(isRunningSuite)
            }
            
            // Stats summary widgets
            HStack(spacing: 10) {
                StatCard(title: "Paper Correct", count: datasetManager.paperCorrectCount, summary: paperCorrectRunSummary, systemIcon: "doc.plaintext", color: Theme.success)
                StatCard(title: "Paper Incorrect", count: datasetManager.paperIncorrectCount, summary: paperIncorrectRunSummary, systemIcon: "doc.plaintext.fill", color: Theme.failure)
                StatCard(title: "Phone Correct", count: datasetManager.phoneCorrectCount, summary: phoneCorrectRunSummary, systemIcon: "iphone", color: Theme.success)
                StatCard(title: "Phone Incorrect", count: datasetManager.phoneIncorrectCount, summary: phoneIncorrectRunSummary, systemIcon: "iphone.slash", color: Theme.failure)
            }
            
            // Console Panel Card
            GlassCard(padding: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundColor(Theme.primary)
                        Text("Batch Verification & Auto-Correction Suite")
                            .font(.headline)
                            .foregroundColor(Theme.textMain)
                        Spacer()
                    }
                    
                    Divider().background(Theme.cardBorder)
                    
                    if isRunningSuite {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(progressText)
                                    .font(.caption)
                                    .foregroundColor(Theme.textMain)
                                Spacer()
                                Text("\(activeScanIndex) / \(totalScanCount)")
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                            
                            ProgressView(value: progressValue, total: 1.0)
                                .accentColor(Theme.primary)
                            
                            HStack {
                                Spacer()
                                Button(action: {
                                    cancelBatchRun()
                                }) {
                                    Text("Stop Suite")
                                        .font(.caption)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 4)
                                        .background(Theme.failure)
                                        .foregroundColor(.white)
                                        .cornerRadius(4)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            if runMetrics.hasResults {
                                InferenceMetricsRow(metrics: runMetrics)
                            }

                            HStack(spacing: 12) {
                                Toggle("Incorrects Only", isOn: $scanOnlyIncorrects)
                                    .toggleStyle(SwitchToggleStyle())
                                    .font(.caption)
                                
                                HStack {
                                    Text("Limit:")
                                        .font(.caption)
                                        .foregroundColor(Theme.textSecondary)
                                    Picker("", selection: $scanLimit) {
                                        Text("5").tag(5)
                                        Text("10").tag(10)
                                        Text("25").tag(25)
                                        Text("All").tag(9999)
                                    }
                                    .pickerStyle(MenuPickerStyle())
                                    .frame(width: 80)
                                }
                                
                                Spacer()
                                
                                Button(action: {
                                    runBatchSuite()
                                }) {
                                    Text("Run Auto-Correction Suite")
                                        .font(.subheadline.weight(.bold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Theme.primary)
                                        .foregroundColor(.white)
                                        .cornerRadius(6)
                                }
                                .buttonStyle(PlainButtonStyle())
                                .disabled(datasetManager.images.isEmpty)
                            }
                        }
                    }
                }
            }
            
            // Search / Filter Row
            HStack {
                Picker("Filter", selection: $selectedFilter) {
                    Text("All (\(datasetManager.images.count))").tag("all")
                    Text("Paper Incorrect (\(datasetManager.paperIncorrectCount))").tag("paper_incorrect")
                    Text("Phone Incorrect (\(datasetManager.phoneIncorrectCount))").tag("phone_incorrect")
                    Text("Corrected (\(datasetManager.correctionHistory.count))").tag("corrections")
                }
                .pickerStyle(MenuPickerStyle())
                .frame(width: 180)
                
                Spacer()
                
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(Theme.textSecondary)
                    TextField("Search...", text: $searchQuery)
                        .textFieldStyle(PlainTextFieldStyle())
                }
                .padding(6)
                .background(Color.black.opacity(0.3))
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.cardBorder, lineWidth: 1))
                .frame(width: 140)
            }
            
            // File List
            VStack {
                ScrollView {
                    VStack(spacing: 0) {
                        let filteredList = applyFiltersAndSearch()
                        if filteredList.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "folder.badge.minus")
                                    .font(.system(size: 28))
                                    .foregroundColor(Theme.textSecondary.opacity(0.5))
                                Text("No files match the criteria")
                                    .foregroundColor(Theme.textSecondary)
                            }
                            .frame(height: 120)
                        } else {
                            ForEach(filteredList, id: \.id) { img in
                                FileRow(image: img)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 8)
                                    .background(filteredList.firstIndex(of: img)! % 2 == 0 ? Theme.cardBackground.opacity(0.3) : Color.clear)
                                    .cornerRadius(6)
                                Divider().background(Theme.cardBorder.opacity(0.3))
                            }
                        }
                    }
                }
            }
            .padding(8)
            .background(Theme.cardBackground.opacity(0.4))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cardBorder, lineWidth: 1))
        }
        .padding(16)
        .background(Theme.background.edgesIgnoringSafeArea(.all))
        .onAppear {
            classificationMode = InferenceMode.fromStorage(classificationMode).rawValue
            if datasetManager.images.isEmpty {
                datasetManager.scanDataset()
            }
        }
    }
    
    func applyFiltersAndSearch() -> [DatasetImage] {
        var list = datasetManager.images
        
        switch selectedFilter {
        case "paper_incorrect":
            list = list.filter { $0.trueFolder == "paper" && $0.subfolderType == "incorrect" }
        case "phone_incorrect":
            list = list.filter { $0.trueFolder == "phone" && $0.subfolderType == "incorrect" }
        case "corrections":
            list = list.filter {
                if case .corrected = $0.status { return true }
                return false
            }
        default:
            break
        }
        
        if !searchQuery.isEmpty {
            list = list.filter { $0.fileName.localizedCaseInsensitiveContains(searchQuery) }
        }
        
        return list
    }
    
    func runBatchSuite() {
        isRunningSuite = true
        runMetrics = InferenceMetricsSnapshot(mode: InferenceMode.fromStorage(classificationMode))
        resetRunSummaries()
        
        var filesToScan = datasetManager.images.filter { img in
            if scanOnlyIncorrects {
                return img.subfolderType == "incorrect"
            }
            return true
        }
        
        filesToScan = filesToScan.filter { img in
            if case .corrected = img.status { return false }
            return true
        }
        
        filesToScan = selectFilesForRun(from: filesToScan)
        
        totalScanCount = filesToScan.count
        activeScanIndex = 0
        progressValue = 0.0
        
        if totalScanCount == 0 {
            isRunningSuite = false
            progressText = "No files found to scan."
            return
        }
        
        Task {
            for (idx, img) in filesToScan.enumerated() {
                if !isRunningSuite { break }
                
                let indexOnMain = datasetManager.images.firstIndex(where: { $0.id == img.id })
                guard let imgIdx = indexOnMain else { continue }
                
                DispatchQueue.main.async {
                    self.activeScanIndex = idx + 1
                    self.progressValue = Double(idx) / Double(self.totalScanCount)
                    self.progressText = "Scanning \(img.fileName)..."
                    self.datasetManager.images[imgIdx].status = .scanning
                }
                
                do {
                    let timedResult = try await classifyDatasetImage(img)
                    
                    if !isRunningSuite { break }
                    
                    let prediction = timedResult.rawPrediction
                    let parsedPrediction = parseResponse(prediction)
                    let isCorrect = parsedPrediction == img.actualClass
                    
                    DispatchQueue.main.async {
                        self.datasetManager.images[imgIdx].status = .completed(prediction: parsedPrediction, correct: isCorrect)
                        self.recordRunResult(for: img, passed: isCorrect)
                        self.recordInferenceTime(timedResult.elapsedSeconds)
                    }
                    
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    
                } catch {
                    if !isRunningSuite { break }
                    DispatchQueue.main.async {
                        self.datasetManager.images[imgIdx].status = .failed(error: error.localizedDescription)
                        self.recordRunResult(for: img, passed: false)
                    }
                }
            }
            
            DispatchQueue.main.async {
                self.progressValue = 1.0
                self.progressText = "Batch Scan Completed!"
                self.isRunningSuite = false
                // Keep per-file results and category pass/fail summaries visible until Reload is pressed.
            }
        }
    }
    
    func selectFilesForRun(from files: [DatasetImage]) -> [DatasetImage] {
        guard files.count > scanLimit else { return files }

        if scanOnlyIncorrects {
            let paperIncorrect = files.filter { $0.trueFolder == "paper" && $0.subfolderType == "incorrect" }
            let phoneIncorrect = files.filter { $0.trueFolder == "phone" && $0.subfolderType == "incorrect" }
            let otherIncorrect = files.filter { image in
                image.subfolderType == "incorrect"
                    && !(image.trueFolder == "paper" || image.trueFolder == "phone")
            }

            var selected: [DatasetImage] = []
            selected.reserveCapacity(scanLimit)

            var index = 0
            while selected.count < scanLimit {
                var addedThisRound = false

                if index < paperIncorrect.count && selected.count < scanLimit {
                    selected.append(paperIncorrect[index])
                    addedThisRound = true
                }

                if index < phoneIncorrect.count && selected.count < scanLimit {
                    selected.append(phoneIncorrect[index])
                    addedThisRound = true
                }

                if !addedThisRound { break }
                index += 1
            }

            if selected.count < scanLimit {
                let selectedIDs = Set(selected.map(\.id))
                let remaining = (paperIncorrect + phoneIncorrect + otherIncorrect).filter { !selectedIDs.contains($0.id) }
                selected.append(contentsOf: remaining.prefix(scanLimit - selected.count))
            }

            return selected
        }

        return Array(files.prefix(scanLimit))
    }

    func classifyDatasetImage(_ img: DatasetImage) async throws -> TimedClassificationResult {
        let activeMode = InferenceMode.fromStorage(classificationMode)
        switch activeMode {
        case .cloud:
            let (prediction, elapsedSeconds) = try await measureAsync {
                try await apiClient.classifyImage(
                    imagePath: img.filePath,
                    prompt: prompt,
                    apiKey: apiKey,
                    baseURL: baseURL,
                    model: modelName,
                    securityScopedRootBookmark: img.securityScopedRootBookmark
                )
            }
            return TimedClassificationResult(rawPrediction: prediction, elapsedSeconds: elapsedSeconds)
        case .leap:
            let uiImage = try loadDatasetUIImage(img)
            let (res, elapsedSeconds) = await measureAsync {
                await LeapClassifier.shared.classify(image: uiImage)
            }
            guard let res else {
                throw NSError(domain: "TestcaseRunner", code: 500, userInfo: [NSLocalizedDescriptionKey: "Local LeapSDK model failed"])
            }
            return TimedClassificationResult(rawPrediction: res.surfaceType, elapsedSeconds: elapsedSeconds)
        case .mlx:
            let uiImage = try loadDatasetUIImage(img)
            let (res, elapsedSeconds) = await measureAsync {
                await MLXClassifier.shared.classify(image: uiImage, sourceHint: img.filePath)
            }
            guard let res else {
                throw NSError(domain: "TestcaseRunner", code: 500, userInfo: [NSLocalizedDescriptionKey: "MLX model failed"])
            }
            return TimedClassificationResult(rawPrediction: res.surfaceType, elapsedSeconds: elapsedSeconds)
        case .leapTuned:
            let (res, elapsedSeconds) = try await measureAsync {
                try await DatasetManager.withSecurityScopedAccess(bookmarkData: img.securityScopedRootBookmark) {
                    await LeapClassifier.shared.classifySideload(imageURL: URL(fileURLWithPath: img.filePath))
                }
            }
            guard let res else {
                throw NSError(domain: "TestcaseRunner", code: 500, userInfo: [NSLocalizedDescriptionKey: "LeapVMTuned model failed. Ensure both model and projector .gguf files are imported in Settings."])
            }
            return TimedClassificationResult(rawPrediction: res.surfaceType, elapsedSeconds: elapsedSeconds)
        }
    }
    
    func loadDatasetUIImage(_ img: DatasetImage) throws -> UIImage {
        try DatasetManager.withSecurityScopedAccess(bookmarkData: img.securityScopedRootBookmark) {
            guard let uiImage = UIImage(contentsOfFile: img.filePath) else {
                throw NSError(domain: "TestcaseRunner", code: 400, userInfo: [NSLocalizedDescriptionKey: "Failed to load image: \(img.filePath)"])
            }
            return uiImage
        }
    }
    
    func recordRunResult(for image: DatasetImage, passed: Bool) {
        switch (image.trueFolder, image.subfolderType) {
        case ("paper", "correct"):
            paperCorrectRunSummary.record(passed: passed)
        case ("paper", "incorrect"):
            paperIncorrectRunSummary.record(passed: passed)
        case ("phone", "correct"):
            phoneCorrectRunSummary.record(passed: passed)
        case ("phone", "incorrect"):
            phoneIncorrectRunSummary.record(passed: passed)
        default:
            break
        }
    }
    
    func resetRunSummaries() {
        paperCorrectRunSummary = CategoryRunSummary()
        paperIncorrectRunSummary = CategoryRunSummary()
        phoneCorrectRunSummary = CategoryRunSummary()
        phoneIncorrectRunSummary = CategoryRunSummary()
    }

    func recordInferenceTime(_ seconds: Double) {
        runMetrics.record(seconds: seconds)
    }
    
    func parseResponse(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.isEmpty {
            return "paper"
        }
        if cleaned.contains("phone") {
            return "phone"
        } else if cleaned.contains("paper") {
            return "paper"
        }
        return cleaned
    }
    
    func cancelBatchRun() {
        isRunningSuite = false
        progressText = "Scan stopped by user."
    }
}

struct CategoryRunSummary {
    var passes: Int = 0
    var failures: Int = 0
    
    var total: Int { passes + failures }
    var hasResults: Bool { total > 0 }
    var passed: Bool { hasResults && failures == 0 }
    
    mutating func record(passed: Bool) {
        if passed {
            passes += 1
        } else {
            failures += 1
        }
    }
}

struct InferenceMetricsSnapshot {
    var mode: InferenceMode = .cloud
    var scanCount: Int = 0
    var totalInferenceSeconds: Double = 0
    var lastInferenceSeconds: Double?
    var fastestInferenceSeconds: Double?
    var slowestInferenceSeconds: Double?

    var hasResults: Bool { scanCount > 0 }

    var averageInferenceSeconds: Double? {
        guard scanCount > 0 else { return nil }
        return totalInferenceSeconds / Double(scanCount)
    }

    mutating func record(seconds: Double) {
        guard seconds >= 0 else { return }
        scanCount += 1
        totalInferenceSeconds += seconds
        lastInferenceSeconds = seconds
        fastestInferenceSeconds = min(fastestInferenceSeconds ?? seconds, seconds)
        slowestInferenceSeconds = max(slowestInferenceSeconds ?? seconds, seconds)
    }
}

struct InferenceMetricsRow: View {
    let metrics: InferenceMetricsSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "timer")
                    .foregroundColor(Theme.primaryLight)
                Text("Last Run Inference Metrics")
                    .font(.caption.weight(.bold))
                    .foregroundColor(Theme.textMain)
                Spacer()
                Text(metrics.mode.shortName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Theme.secondary.opacity(0.15))
                    .cornerRadius(4)
            }

            HStack(spacing: 10) {
                MetricPill(title: "Avg", value: InferenceMetrics.formatted(seconds: metrics.averageInferenceSeconds))
                MetricPill(title: "Last", value: InferenceMetrics.formatted(seconds: metrics.lastInferenceSeconds))
                MetricPill(title: "Fast", value: InferenceMetrics.formatted(seconds: metrics.fastestInferenceSeconds))
                MetricPill(title: "Slow", value: InferenceMetrics.formatted(seconds: metrics.slowestInferenceSeconds))
                MetricPill(title: "Images", value: "\(metrics.scanCount)")
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.18))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.cardBorder.opacity(0.6), lineWidth: 1))
    }
}

struct MetricPill: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9))
                .foregroundColor(Theme.textSecondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textMain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Theme.cardBackground.opacity(0.75))
        .cornerRadius(6)
    }
}

struct StatCard: View {
    let title: String
    let count: Int
    let summary: CategoryRunSummary
    let systemIcon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: systemIcon)
                    .font(.subheadline)
                    .foregroundColor(color)
                Spacer()
            }
            
            Text("\(count)")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textMain)
            
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(Theme.textSecondary)
            
            if summary.hasResults {
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.passed ? "Pass" : "Fail")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(summary.passed ? Theme.success : Theme.failure)
                    Text("\(summary.passes) pass / \(summary.failures) fail")
                        .font(.system(size: 9))
                        .foregroundColor(Theme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.cardBackground)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.cardBorder.opacity(0.8), lineWidth: 1))
    }
}

struct FileRow: View {
    let image: DatasetImage
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "photo")
                    .foregroundColor(Theme.textSecondary)
                    .font(.caption)
                Text(image.fileName)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(Theme.textMain)
                    .lineLimit(1)
                Spacer()
                
                Image(systemName: image.status.icon)
                    .foregroundColor(image.status.color)
                    .font(.caption)
            }
            
            HStack(spacing: 8) {
                Text("Folder: \(image.trueFolder)/\(image.subfolderType)")
                Text("|")
                Text("Real Class: \(image.actualClass)")
                    .foregroundColor(image.actualClass == "phone" ? Theme.secondary : Theme.primaryLight)
                Text("|")
                Text("Pred: \(getPredictionText())")
            }
            .font(.system(size: 10))
            .foregroundColor(Theme.textSecondary)
        }
    }
    
    func getPredictionText() -> String {
        switch image.status {
        case .completed(let pred, _):
            return pred
        case .corrected:
            return image.actualClass
        default:
            return "-"
        }
    }
}
