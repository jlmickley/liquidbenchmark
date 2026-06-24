import Foundation

public enum InferenceMode: String, CaseIterable, Equatable {
    case cloud
    case leap
    case mlx
    case leapTuned = "leap_tuned"

    public static func fromStorage(_ value: String) -> InferenceMode {
        if value == "local" { return .leap }
        if value == "tuned" { return .leapTuned }
        return InferenceMode(rawValue: value) ?? .cloud
    }
}

public struct InferenceMetrics: Equatable {
    public private(set) var scanCount: Int = 0
    public private(set) var totalInferenceSeconds: Double = 0
    public private(set) var lastInferenceSeconds: Double?

    public init() {}

    public var averageInferenceSeconds: Double? {
        guard scanCount > 0 else { return nil }
        return totalInferenceSeconds / Double(scanCount)
    }

    public mutating func recordInference(seconds: Double) {
        guard seconds >= 0 else { return }
        scanCount += 1
        totalInferenceSeconds += seconds
        lastInferenceSeconds = seconds
    }

    public mutating func reset() {
        scanCount = 0
        totalInferenceSeconds = 0
        lastInferenceSeconds = nil
    }
}


public enum ScanStatus: Equatable {
    case notScanned
    case scanning
    case completed(prediction: String, correct: Bool)
    case failed(error: String)
    case corrected(movedTo: String, prediction: String, correct: Bool)
}

public enum CategoryOutcome: Equatable {
    case notRun(passCount: Int, failCount: Int)
    case pass(passCount: Int, failCount: Int)
    case fail(passCount: Int, failCount: Int)
}

public struct CategorySummary: Equatable, Hashable {
    public var passCount: Int = 0
    public var failCount: Int = 0
    public var hasResults: Bool { passCount > 0 || failCount > 0 }
    public init(passCount: Int = 0, failCount: Int = 0) {
        self.passCount = passCount
        self.failCount = failCount
    }
}

public struct CategoryKey: Hashable {
    public let trueFolder: String
    public let subfolderType: String
    public init(trueFolder: String, subfolderType: String) {
        self.trueFolder = trueFolder
        self.subfolderType = subfolderType
    }
}

public func categoryOutcome(summaries: [CategoryKey: CategorySummary], category: String, subfolder: String) -> CategoryOutcome {
    let summary = summaries[CategoryKey(trueFolder: category, subfolderType: subfolder)] ?? CategorySummary()
    if !summary.hasResults {
        return .notRun(passCount: 0, failCount: 0)
    }
    return summary.failCount > 0 ? .fail(passCount: summary.passCount, failCount: summary.failCount) : .pass(passCount: summary.passCount, failCount: summary.failCount)
}

public struct DatasetImage: Equatable {
    public let filePath: String
    public let fileName: String
    public let trueFolder: String
    public let subfolderType: String
    public var status: ScanStatus

    public init(filePath: String, fileName: String, trueFolder: String, subfolderType: String, status: ScanStatus = .notScanned) {
        self.filePath = filePath
        self.fileName = fileName
        self.trueFolder = trueFolder
        self.subfolderType = subfolderType
        self.status = status
    }

    public var actualClass: String {
        if subfolderType == "correct" { return trueFolder }
        return trueFolder == "paper" ? "phone" : "paper"
    }
}

public final class DatasetManagerCore {
    public private(set) var images: [DatasetImage] = []
    public private(set) var correctionHistory: [(fileName: String, fromPath: String, toPath: String, resultClass: String)] = []
    public private(set) var categorySummaries: [CategoryKey: CategorySummary] = [:]
    public let datasetRoot: String
    private var retainedStatuses: [String: ScanStatus] = [:]

    public init(datasetRoot: String) {
        self.datasetRoot = datasetRoot
    }

    public var paperCorrectCount: Int { images.filter { $0.trueFolder == "paper" && $0.subfolderType == "correct" }.count }
    public var paperIncorrectCount: Int { images.filter { $0.trueFolder == "paper" && $0.subfolderType == "incorrect" }.count }
    public var phoneCorrectCount: Int { images.filter { $0.trueFolder == "phone" && $0.subfolderType == "correct" }.count }
    public var phoneIncorrectCount: Int { images.filter { $0.trueFolder == "phone" && $0.subfolderType == "incorrect" }.count }

    public func reloadDataset() {
        retainedStatuses.removeAll()
        categorySummaries.removeAll()
        correctionHistory.removeAll()
        scanDataset()
    }

    public func scanDataset() {
        let fm = FileManager.default
        var loaded: [DatasetImage] = []
        for category in ["paper", "phone"] {
            for subfolder in ["correct", "incorrect"] {
                let path = "\(datasetRoot)/\(category)/\(subfolder)"
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
                guard let files = try? fm.contentsOfDirectory(atPath: path) else { continue }
                for file in files {
                    let ext = URL(fileURLWithPath: file).pathExtension.lowercased()
                    if ["png", "jpg", "jpeg", "heic", "heif", "webp"].contains(ext) {
                        let filePath = "\(path)/\(file)"
                        loaded.append(DatasetImage(filePath: filePath, fileName: file, trueFolder: category, subfolderType: subfolder, status: retainedStatuses[filePath] ?? .notScanned))
                    }
                }
            }
        }
        images = loaded.sorted { $0.fileName < $1.fileName }
    }

    public func updateStatus(for image: DatasetImage, status: ScanStatus) {
        retainedStatuses[image.filePath] = status
        if let idx = images.firstIndex(of: image) {
            images[idx].status = status
        }
    }

    public func recordCategoryResult(for image: DatasetImage, correct: Bool) {
        let key = CategoryKey(trueFolder: image.trueFolder, subfolderType: image.subfolderType)
        var summary = categorySummaries[key] ?? CategorySummary()
        if correct {
            summary.passCount += 1
        } else {
            summary.failCount += 1
        }
        categorySummaries[key] = summary
    }

    @discardableResult
    public func moveFileToCorrectFolder(image: DatasetImage, predictedClass: String) throws -> String {
        let targetCategory = Self.normalizedClass(from: predictedClass) ?? predictedClass.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard targetCategory == "paper" || targetCategory == "phone" else {
            throw NSError(domain: "DatasetManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid prediction '\(predictedClass)'. Must be 'paper' or 'phone' to move."])
        }
        let fm = FileManager.default
        let targetDir = "\(datasetRoot)/\(targetCategory)/correct"
        try fm.createDirectory(atPath: targetDir, withIntermediateDirectories: true)
        let targetPath = "\(targetDir)/\(image.fileName)"
        var finalTargetPath = targetPath
        if fm.fileExists(atPath: targetPath) {
            let url = URL(fileURLWithPath: targetPath)
            finalTargetPath = "\(targetDir)/\(url.deletingPathExtension().lastPathComponent)_\(Int(Date().timeIntervalSince1970)).\(url.pathExtension)"
        }
        guard fm.fileExists(atPath: image.filePath) else {
            throw NSError(domain: "DatasetManager", code: 404, userInfo: [NSLocalizedDescriptionKey: "Source file no longer exists: \(image.filePath)"])
        }
        try fm.moveItem(atPath: image.filePath, toPath: finalTargetPath)
        retainedStatuses[finalTargetPath] = .corrected(movedTo: finalTargetPath, prediction: targetCategory, correct: targetCategory == image.actualClass)
        retainedStatuses.removeValue(forKey: image.filePath)
        correctionHistory.append((image.fileName, image.filePath, finalTargetPath, targetCategory))
        return finalTargetPath
    }

    public static func normalizedClass(from raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let stripped = cleaned
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: ":", with: " ")
        let tokens = Set(stripped.split { !$0.isLetter }.map(String.init))
        if tokens.contains("phone") && !tokens.contains("paper") { return "phone" }
        if tokens.contains("paper") && !tokens.contains("phone") { return "paper" }

        let mentionsPhone = cleaned.contains("phone") || cleaned.contains("tablet") || cleaned.contains("screen")
        let mentionsPaper = cleaned.contains("paper") || cleaned.contains("printed") || cleaned.contains("document")
        if mentionsPhone && !mentionsPaper { return "phone" }
        if mentionsPaper && !mentionsPhone { return "paper" }
        return nil
    }
}
