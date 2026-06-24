import Foundation
import LiquidVisionClassifierCore

struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw TestFailure(description: message) }
}

func expectEqual<T: Equatable>(_ lhs: @autoclosure () -> T, _ rhs: @autoclosure () -> T, _ message: String) throws {
    let left = lhs()
    let right = rhs()
    if left != right { throw TestFailure(description: "\(message) — got \(left), expected \(right)") }
}

func expectNearlyEqual(_ lhs: @autoclosure () -> Double?, _ rhs: Double, accuracy: Double, _ message: String) throws {
    guard let left = lhs(), abs(left - rhs) <= accuracy else {
        throw TestFailure(description: "\(message) — got \(String(describing: lhs())), expected \(rhs)")
    }
}

func makeTempDataset() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    for path in ["paper/correct", "paper/incorrect", "phone/correct", "phone/incorrect"] {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
    }
    try Data("paper-ok".utf8).write(to: root.appendingPathComponent("paper/correct/paper_correct_1.png"))
    try Data("wrong-folder-phone".utf8).write(to: root.appendingPathComponent("paper/incorrect/paper_incorrect_1.jpg"))
    try Data("phone-ok".utf8).write(to: root.appendingPathComponent("phone/correct/phone_correct_1.webp"))
    try Data("wrong-folder-paper".utf8).write(to: root.appendingPathComponent("phone/incorrect/phone_incorrect_1.jpeg"))
    try Data("ignored".utf8).write(to: root.appendingPathComponent("phone/incorrect/readme.txt"))
    return root
}

func run(_ name: String, _ body: () throws -> Void) rethrows {
    do {
        try body()
        print("✅ \(name)")
    } catch {
        print("❌ \(name): \(error)")
        throw error
    }
}

try run("Inference mode includes MLX and Leap VLM Tuned while preserving compatibility") {
    try expectEqual(InferenceMode.fromStorage("cloud"), .cloud, "cloud mode")
    try expectEqual(InferenceMode.fromStorage("leap"), .leap, "leap mode")
    try expectEqual(InferenceMode.fromStorage("mlx"), .mlx, "mlx mode")
    try expectEqual(InferenceMode.fromStorage("leap_tuned"), .leapTuned, "leap tuned mode")
    try expectEqual(InferenceMode.fromStorage("local"), .leap, "legacy local mode")
    try expectEqual(InferenceMode.fromStorage("tuned"), .leapTuned, "legacy tuned mode")
    try expect(Set(InferenceMode.allCases) == Set([.cloud, .leap, .mlx, .leapTuned]), "must expose exactly four modes")
}

try run("Average inference scan time metric") {
    var metrics = InferenceMetrics()
    try expect(metrics.averageInferenceSeconds == nil, "new metrics should not have an average")
    metrics.recordInference(seconds: 0.2)
    metrics.recordInference(seconds: 0.4)
    try expectEqual(metrics.scanCount, 2, "scan count")
    try expectNearlyEqual(metrics.averageInferenceSeconds, 0.3, accuracy: 0.0001, "average inference time")
    metrics.reset()
    try expectEqual(metrics.scanCount, 0, "reset scan count")
    try expect(metrics.averageInferenceSeconds == nil, "reset average")
}

try run("Dataset scan counts supported images and derives actual class") {
    let root = try makeTempDataset()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = DatasetManagerCore(datasetRoot: root.path)
    manager.scanDataset()
    try expectEqual(manager.paperCorrectCount, 1, "paper correct count")
    try expectEqual(manager.paperIncorrectCount, 1, "paper incorrect count")
    try expectEqual(manager.phoneCorrectCount, 1, "phone correct count")
    try expectEqual(manager.phoneIncorrectCount, 1, "phone incorrect count")
    try expectEqual(manager.images.first { $0.fileName == "paper_incorrect_1.jpg" }?.actualClass, "phone", "paper/incorrect actual class")
    try expectEqual(manager.images.first { $0.fileName == "phone_incorrect_1.jpeg" }?.actualClass, "paper", "phone/incorrect actual class")
    try expect(!manager.images.contains { $0.fileName == "readme.txt" }, "non-image files ignored")
}

try run("Normalized class handles model outputs") {
    try expectEqual(DatasetManagerCore.normalizedClass(from: "paper"), "paper", "paper output")
    try expectEqual(DatasetManagerCore.normalizedClass(from: "{\"label\": \"phone\"}"), "phone", "json phone output")
    try expectEqual(DatasetManagerCore.normalizedClass(from: "tablet screen"), "phone", "tablet screen output")
    try expectEqual(DatasetManagerCore.normalizedClass(from: "printed document"), "paper", "printed document output")
    try expect(DatasetManagerCore.normalizedClass(from: "unknown") == nil, "unknown output")
    try expect(DatasetManagerCore.normalizedClass(from: "phone or paper") == nil, "ambiguous output")
}

try run("Runner category outcomes retain pass/fail status by category") {
    let root = try makeTempDataset()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = DatasetManagerCore(datasetRoot: root.path)
    manager.scanDataset()
    try expectEqual(categoryOutcome(summaries: manager.categorySummaries, category: "paper", subfolder: "correct"), .notRun(passCount: 0, failCount: 0), "initial category outcome")
    if let paperCorrect = manager.images.first(where: { $0.trueFolder == "paper" && $0.subfolderType == "correct" }) {
        manager.recordCategoryResult(for: paperCorrect, correct: true)
        manager.updateStatus(for: paperCorrect, status: .completed(prediction: "paper", correct: true))
    }
    if let paperIncorrect = manager.images.first(where: { $0.trueFolder == "paper" && $0.subfolderType == "incorrect" }) {
        manager.recordCategoryResult(for: paperIncorrect, correct: false)
        manager.updateStatus(for: paperIncorrect, status: .completed(prediction: "paper", correct: false))
    }
    try expectEqual(categoryOutcome(summaries: manager.categorySummaries, category: "paper", subfolder: "correct"), .pass(passCount: 1, failCount: 0), "paper correct pass")
    try expectEqual(categoryOutcome(summaries: manager.categorySummaries, category: "paper", subfolder: "incorrect"), .fail(passCount: 0, failCount: 1), "paper incorrect fail")
}


try run("Reload clears retained category summaries and file details") {
    let root = try makeTempDataset()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = DatasetManagerCore(datasetRoot: root.path)
    manager.scanDataset()
    guard let paperCorrect = manager.images.first(where: { $0.trueFolder == "paper" && $0.subfolderType == "correct" }) else {
        throw TestFailure(description: "missing paper correct image")
    }
    manager.recordCategoryResult(for: paperCorrect, correct: true)
    manager.updateStatus(for: paperCorrect, status: .completed(prediction: "paper", correct: true))
    manager.scanDataset()
    try expectEqual(categoryOutcome(summaries: manager.categorySummaries, category: "paper", subfolder: "correct"), .pass(passCount: 1, failCount: 0), "summary retained across scan")
    try expectEqual(manager.images.first { $0.filePath == paperCorrect.filePath }?.status, .completed(prediction: "paper", correct: true), "file detail retained across scan")
    manager.reloadDataset()
    try expectEqual(categoryOutcome(summaries: manager.categorySummaries, category: "paper", subfolder: "correct"), .notRun(passCount: 0, failCount: 0), "summary cleared by reload")
    try expectEqual(manager.images.first { $0.filePath == paperCorrect.filePath }?.status, .notScanned, "file detail cleared by reload")
}

try run("Scan refresh retains per-file result details") {
    let root = try makeTempDataset()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = DatasetManagerCore(datasetRoot: root.path)
    manager.scanDataset()
    guard let phoneCorrect = manager.images.first(where: { $0.trueFolder == "phone" && $0.subfolderType == "correct" }) else {
        throw TestFailure(description: "missing phone correct image")
    }
    manager.updateStatus(for: phoneCorrect, status: .completed(prediction: "phone", correct: true))
    manager.scanDataset()
    let refreshed = manager.images.first { $0.filePath == phoneCorrect.filePath }
    try expectEqual(refreshed?.status, .completed(prediction: "phone", correct: true), "status retained after rescan")
}

try run("Move incorrect paper-folder image to phone/correct") {
    let root = try makeTempDataset()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = DatasetManagerCore(datasetRoot: root.path)
    let image = DatasetImage(
        filePath: root.appendingPathComponent("paper/incorrect/paper_incorrect_1.jpg").path,
        fileName: "paper_incorrect_1.jpg",
        trueFolder: "paper",
        subfolderType: "incorrect"
    )
    let movedPath = try manager.moveFileToCorrectFolder(image: image, predictedClass: "phone")
    try expect(movedPath.contains("/phone/correct/"), "moved path should be phone/correct")
    try expect(FileManager.default.fileExists(atPath: movedPath), "moved file exists")
    try expect(!FileManager.default.fileExists(atPath: image.filePath), "source file removed by move")
    try expectEqual(manager.correctionHistory.count, 1, "correction history count")
    try expectEqual(manager.correctionHistory.first?.resultClass, "phone", "correction history result")
}

try run("Unknown prediction does not delete source") {
    let root = try makeTempDataset()
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = DatasetManagerCore(datasetRoot: root.path)
    let image = DatasetImage(
        filePath: root.appendingPathComponent("paper/incorrect/paper_incorrect_1.jpg").path,
        fileName: "paper_incorrect_1.jpg",
        trueFolder: "paper",
        subfolderType: "incorrect"
    )
    do {
        _ = try manager.moveFileToCorrectFolder(image: image, predictedClass: "unknown")
        throw TestFailure(description: "expected move to throw for unknown prediction")
    } catch let error as NSError where error.domain == "DatasetManager" && error.code == 400 {
        // expected
    }
    try expect(FileManager.default.fileExists(atPath: image.filePath), "source file remains after rejected prediction")
    try expectEqual(manager.correctionHistory.count, 0, "no correction history on failed move")
}

print("\nAll local unit tests passed.")
