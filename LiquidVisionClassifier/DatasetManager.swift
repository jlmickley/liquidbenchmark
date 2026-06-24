import Foundation
import Combine
import SwiftUI

enum ScanStatus: Equatable, Hashable {
    case notScanned
    case scanning
    case completed(prediction: String, correct: Bool)
    case failed(error: String)
    case corrected(movedTo: String)
    
    var icon: String {
        switch self {
        case .notScanned: return "circle"
        case .scanning: return "arrow.triangle.2.circlepath"
        case .completed(_, let correct): return correct ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        case .failed: return "xmark.circle.fill"
        case .corrected: return "arrow.right.circle.fill"
        }
    }
    
    var color: SwiftUI.Color {
        switch self {
        case .notScanned: return Theme.textSecondary
        case .scanning: return Theme.primary
        case .completed(_, let correct): return correct ? Theme.success : Theme.failure
        case .failed: return Theme.failure
        case .corrected: return Theme.success
        }
    }
}

struct DatasetImage: Identifiable, Hashable, Equatable {
    let id: UUID
    let filePath: String
    let fileName: String
    let trueFolder: String          // "paper" or "phone"
    let subfolderType: String       // "correct" or "incorrect"
    let securityScopedRootBookmark: Data?
    var status: ScanStatus
    
    init(filePath: String, fileName: String, trueFolder: String, subfolderType: String, securityScopedRootBookmark: Data? = nil) {
        self.id = UUID()
        self.filePath = filePath
        self.fileName = fileName
        self.trueFolder = trueFolder
        self.subfolderType = subfolderType
        self.securityScopedRootBookmark = securityScopedRootBookmark
        self.status = .notScanned
    }
    
    var expectedLabel: String {
        return trueFolder
    }
    
    var actualClass: String {
        // The category folder is the ground-truth class for both correct and incorrect buckets.
        // "incorrect" means the source detector previously misclassified it; it does not invert the label.
        return trueFolder
    }
}

struct CorrectionLog: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let fileName: String
    let fromPath: String
    let toPath: String
    let resultClass: String
}

class DatasetManager: ObservableObject {
    @Published var images: [DatasetImage] = []
    @Published var correctionHistory: [CorrectionLog] = []
    @Published var isScanning = false
    @Published var datasetRoot: String
    
    private var datasetURL: URL?
    private var datasetBookmarkData: Data?

    init(datasetRoot: String? = nil) {
        self.datasetRoot = datasetRoot
            ?? UserDefaults.standard.string(forKey: "dataset_root_path")
            ?? "/Users/jmickley/gemini/data"
        resolveBookmark()
    }
    
    func resolveBookmark() {
        guard let bookmarkData = UserDefaults.standard.data(forKey: "dataset_folder_bookmark") else { return }
        self.datasetBookmarkData = bookmarkData
        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            if isStale {
                let newBookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
                UserDefaults.standard.set(newBookmark, forKey: "dataset_folder_bookmark")
                self.datasetBookmarkData = newBookmark
            }
            let success = url.startAccessingSecurityScopedResource()
            print("DatasetManager: startAccessingSecurityScopedResource resolved \(success)")
            self.datasetURL = url
            self.datasetRoot = url.path
            UserDefaults.standard.set(url.path, forKey: "dataset_root_path")
        } catch {
            print("DatasetManager: failed to resolve bookmark: \(error)")
        }
    }

    func saveBookmark(url: URL) {
        do {
            let success = url.startAccessingSecurityScopedResource()
            defer {
                if success {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            print("DatasetManager: saveBookmark startAccessingSecurityScopedResource \(success)")
            let bookmarkData = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmarkData, forKey: "dataset_folder_bookmark")
            UserDefaults.standard.set(url.path, forKey: "dataset_root_path")
            self.datasetBookmarkData = bookmarkData
            self.datasetURL = url
            self.datasetRoot = url.path
        } catch {
            print("DatasetManager: failed to save bookmark: \(error)")
        }
    }
    
    var paperCorrectCount: Int { images.filter { $0.trueFolder == "paper" && $0.subfolderType == "correct" }.count }
    var paperIncorrectCount: Int { images.filter { $0.trueFolder == "paper" && $0.subfolderType == "incorrect" }.count }
    var phoneCorrectCount: Int { images.filter { $0.trueFolder == "phone" && $0.subfolderType == "correct" }.count }
    var phoneIncorrectCount: Int { images.filter { $0.trueFolder == "phone" && $0.subfolderType == "incorrect" }.count }
    
    func scanDataset() {
        let fm = FileManager.default
        var loadedImages: [DatasetImage] = []
        var visitedDirectories = Set<String>()
        
        let categories: [(label: String, directoryNames: [String])] = [
            ("paper", ["paper"]),
            ("phone", ["phone", "iphone"])
        ]
        let subfolders = ["correct", "incorrect"]
        
        let accessed = datasetURL?.startAccessingSecurityScopedResource() ?? false
        defer {
            if accessed {
                datasetURL?.stopAccessingSecurityScopedResource()
            }
        }
        
        for category in categories {
            for directoryName in category.directoryNames {
                for subfolder in subfolders {
                    let path: String
                    let dirURL: URL
                    
                    if let base = datasetURL {
                        dirURL = base.appendingPathComponent("\(directoryName)/\(subfolder)")
                        path = dirURL.path
                    } else {
                        path = "\(datasetRoot)/\(directoryName)/\(subfolder)"
                        dirURL = URL(fileURLWithPath: path)
                    }
                    
                    let standardizedPath = dirURL.standardizedFileURL.path
                    guard !visitedDirectories.contains(standardizedPath) else { continue }
                    visitedDirectories.insert(standardizedPath)
                    
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                        do {
                            let files = try fm.contentsOfDirectory(atPath: path)
                            for file in files {
                                let ext = URL(fileURLWithPath: file).pathExtension.lowercased()
                                if DatasetManager.imageExtensions.contains(ext) {
                                    let image = DatasetImage(
                                        filePath: "\(path)/\(file)",
                                        fileName: file,
                                        trueFolder: category.label,
                                        subfolderType: subfolder,
                                        securityScopedRootBookmark: datasetBookmarkData
                                    )
                                    loadedImages.append(image)
                                }
                            }
                        } catch {
                            print("Error reading directory \(path): \(error)")
                        }
                    }
                }
            }
        }
        
        scanDatasetRecursively(into: &loadedImages, visitedDirectories: &visitedDirectories)
        
        self.images = loadedImages.sorted {
            if $0.trueFolder != $1.trueFolder { return $0.trueFolder < $1.trueFolder }
            if $0.subfolderType != $1.subfolderType { return $0.subfolderType < $1.subfolderType }
            return $0.fileName < $1.fileName
        }
        
        print("DatasetManager: scan loaded paper/correct=\(paperCorrectCount), paper/incorrect=\(paperIncorrectCount), phone/correct=\(phoneCorrectCount), phone/incorrect=\(phoneIncorrectCount) from \(datasetRoot)")
    }
    
    private func scanDatasetRecursively(into loadedImages: inout [DatasetImage], visitedDirectories: inout Set<String>) {
        let fm = FileManager.default
        let rootURL = datasetURL ?? URL(fileURLWithPath: datasetRoot)
        let existingPaths = Set(loadedImages.map { URL(fileURLWithPath: $0.filePath).standardizedFileURL.path })
        var seenPaths = existingPaths
        
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return
        }
        
        for case let fileURL as URL in enumerator {
            let standardizedPath = fileURL.standardizedFileURL.path
            guard !seenPaths.contains(standardizedPath) else { continue }
            
            let ext = fileURL.pathExtension.lowercased()
            guard DatasetManager.imageExtensions.contains(ext) else { continue }
            
            guard let labels = DatasetManager.inferLabels(for: fileURL, rootURL: rootURL) else { continue }
            
            seenPaths.insert(standardizedPath)
            visitedDirectories.insert(fileURL.deletingLastPathComponent().standardizedFileURL.path)
            loadedImages.append(
                DatasetImage(
                    filePath: fileURL.path,
                    fileName: fileURL.lastPathComponent,
                    trueFolder: labels.category,
                    subfolderType: labels.subfolder,
                    securityScopedRootBookmark: datasetBookmarkData
                )
            )
        }
    }
    
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp"]
    
    private static func inferLabels(for fileURL: URL, rootURL: URL) -> (category: String, subfolder: String)? {
        let rootComponents = rootURL.standardizedFileURL.pathComponents.map { $0.lowercased() }
        let fileComponents = fileURL.standardizedFileURL.pathComponents.map { $0.lowercased() }
        let directoryComponents = Array(fileComponents.dropLast())
        let relativeDirectories = Array(directoryComponents.dropFirst(min(rootComponents.count, directoryComponents.count)))
        let searchableDirectories = relativeDirectories.isEmpty ? directoryComponents : relativeDirectories
        let fileName = fileURL.deletingPathExtension().lastPathComponent.lowercased()
        
        let subfolder: String?
        if searchableDirectories.contains("incorrect") {
            subfolder = "incorrect"
        } else if searchableDirectories.contains("correct") {
            subfolder = "correct"
        } else if fileName.contains("incorrect") {
            subfolder = "incorrect"
        } else if fileName.contains("correct") {
            subfolder = "correct"
        } else {
            subfolder = nil
        }
        
        let category: String?
        if searchableDirectories.contains(where: { DatasetManager.normalizedDirectoryName($0) == "phone" }) {
            category = "phone"
        } else if searchableDirectories.contains(where: { DatasetManager.normalizedDirectoryName($0) == "paper" }) {
            category = "paper"
        } else if fileName.contains("iphone") || fileName.contains("phone") {
            category = "phone"
        } else if fileName.contains("paper") {
            category = "paper"
        } else {
            category = nil
        }
        
        guard let category, let subfolder else { return nil }
        return (category, subfolder)
    }
    
    private static func normalizedDirectoryName(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["phone", "phones", "iphone", "iphones"].contains(cleaned) { return "phone" }
        if ["paper", "papers"].contains(cleaned) { return "paper" }
        return cleaned
    }
    

    static func withSecurityScopedAccess<T>(bookmarkData: Data?, operation: () throws -> T) rethrows -> T {
        guard let bookmarkData else {
            return try operation()
        }

        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            return try operation()
        } catch {
            print("DatasetManager: failed to open scoped bookmark for file access: \(error)")
            return try operation()
        }
    }

    static func withSecurityScopedAccess<T>(bookmarkData: Data?, operation: () async throws -> T) async rethrows -> T {
        guard let bookmarkData else {
            return try await operation()
        }

        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            return try await operation()
        } catch {
            print("DatasetManager: failed to open scoped bookmark for async file access: \(error)")
            return try await operation()
        }
    }

    func moveFileToCorrectFolder(image: DatasetImage, predictedClass: String) throws -> String {
        let fm = FileManager.default
        
        let targetCategory = DatasetManager.normalizedClass(from: predictedClass) ?? predictedClass.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard targetCategory == "paper" || targetCategory == "phone" else {
            throw NSError(domain: "DatasetManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid prediction '\(predictedClass)'. Must be 'paper' or 'phone' to move."])
        }
        
        let accessed = datasetURL?.startAccessingSecurityScopedResource() ?? false
        defer {
            if accessed {
                datasetURL?.stopAccessingSecurityScopedResource()
            }
        }
        
        let targetDir: String
        let targetPath: String
        
        if let base = datasetURL {
            let dirURL = base.appendingPathComponent("\(targetCategory)/correct")
            targetDir = dirURL.path
            targetPath = dirURL.appendingPathComponent(image.fileName).path
        } else {
            targetDir = "\(datasetRoot)/\(targetCategory)/correct"
            targetPath = "\(targetDir)/\(image.fileName)"
        }
        
        if !fm.fileExists(atPath: targetDir) {
            try fm.createDirectory(atPath: targetDir, withIntermediateDirectories: true, attributes: nil)
        }
        
        var finalTargetPath = targetPath
        if fm.fileExists(atPath: targetPath) {
            let nameURL = URL(fileURLWithPath: targetPath)
            let baseName = nameURL.deletingPathExtension().lastPathComponent
            let ext = nameURL.pathExtension
            let timestamp = Int(Date().timeIntervalSince1970)
            finalTargetPath = "\(targetDir)/\(baseName)_\(timestamp).\(ext)"
        }
        
        guard fm.fileExists(atPath: image.filePath) else {
            throw NSError(domain: "DatasetManager", code: 404, userInfo: [NSLocalizedDescriptionKey: "Source file no longer exists: \(image.filePath)"])
        }
        
        try fm.moveItem(atPath: image.filePath, toPath: finalTargetPath)
        
        DispatchQueue.main.async {
            self.correctionHistory.append(
                CorrectionLog(
                    fileName: image.fileName,
                    fromPath: image.filePath,
                    toPath: finalTargetPath,
                    resultClass: targetCategory
                )
            )
        }
        
        return finalTargetPath
    }

    static func normalizedClass(from raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Prefer exact one-word / JSON-ish answers over longer explanations containing both words.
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
