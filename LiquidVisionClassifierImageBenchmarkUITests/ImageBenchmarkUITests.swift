import XCTest

/// Real-device image benchmark driven from Xcode via XCUITest.
///
/// Add this file to your app's UI test target. The app target must expose the
/// accessibility identifiers documented in README.md when launched with
/// `--ui-testing --image-benchmark-mode`.
final class ImageBenchmarkUITests: XCTestCase {
    private var app: XCUIApplication!

    // Tune these for your benchmark criteria.
    private let benchmarkReadyTimeout: TimeInterval = 20
    private let imageRunTimeout: TimeInterval = 15
    private let maxAllowedAppTimeMs: Double? = nil // Example: set to 250.0 to fail slow cases.
    private let maxAllowedTestElapsedMs: Double? = nil

    override func setUpWithError() throws {
        continueAfterFailure = false

        app = XCUIApplication()
        app.launchArguments += [
            "--ui-testing",
            "--image-benchmark-mode"
        ]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testAllDeviceImagesBenchmark() throws {
        let suiteStart = CACurrentMediaTime()

        let ready = app.staticTexts["BenchmarkReady"]
        XCTAssertTrue(
            ready.waitForExistence(timeout: benchmarkReadyTimeout),
            "Benchmark surface did not become ready. Confirm app handles --image-benchmark-mode."
        )

        let countElement = app.staticTexts["BenchmarkImageCount"]
        XCTAssertTrue(countElement.exists, "Missing BenchmarkImageCount accessibility element")

        let imageCount = Int(countElement.label.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        XCTAssertGreaterThan(imageCount, 0, "No images were exposed for benchmark")

        var failures: [String] = []
        var resultRows: [ImageBenchmarkResult] = []

        print("IMAGE_BENCHMARK_START images=\(imageCount)")

        for index in 0..<imageCount {
            let result = runBenchmarkCase(index: index)
            resultRows.append(result)

            print(result.logLine)

            if let failure = result.failureDescription(
                maxAllowedAppTimeMs: maxAllowedAppTimeMs,
                maxAllowedTestElapsedMs: maxAllowedTestElapsedMs
            ) {
                failures.append(failure)
            }
        }

        let totalElapsedMs = (CACurrentMediaTime() - suiteStart) * 1000.0
        let passCount = resultRows.filter(\.passed).count
        let failCount = failures.count
        let averageAppTimeMs = resultRows.compactMap(\.appReportedTimeMs).average
        let averageTestElapsedMs = resultRows.map(\.testElapsedMs).average ?? 0

        print(
            "IMAGE_BENCHMARK_SUMMARY " +
            "images=\(imageCount) " +
            "passed=\(passCount) " +
            "failures=\(failCount) " +
            "averageAppReportedTimeMs=\(format(averageAppTimeMs)) " +
            "averageTestElapsedMs=\(format(averageTestElapsedMs)) " +
            "totalElapsedMs=\(format(totalElapsedMs))"
        )

        XCTAssertTrue(
            failures.isEmpty,
            "Image benchmark failures:\n" + failures.joined(separator: "\n")
        )
    }

    private func runBenchmarkCase(index: Int) -> ImageBenchmarkResult {
        let caseStart = CACurrentMediaTime()

        let loadButton = app.buttons["LoadImage_\(index)"]
        guard loadButton.waitForExistence(timeout: 5) else {
            let elapsedMs = (CACurrentMediaTime() - caseStart) * 1000.0
            return ImageBenchmarkResult(
                index: index,
                passed: false,
                score: "missing-load-button",
                appReportedTimeMs: nil,
                testElapsedMs: elapsedMs,
                reason: "Missing LoadImage_\(index) button"
            )
        }

        loadButton.tap()

        let loadedMarker = app.staticTexts["ImageLoaded_\(index)"]
        guard loadedMarker.waitForExistence(timeout: imageRunTimeout) else {
            let elapsedMs = (CACurrentMediaTime() - caseStart) * 1000.0
            return ImageBenchmarkResult(
                index: index,
                passed: false,
                score: "timeout",
                appReportedTimeMs: nil,
                testElapsedMs: elapsedMs,
                reason: "ImageLoaded_\(index) did not appear within \(imageRunTimeout)s"
            )
        }

        simulateTouchSequence()

        let passElement = app.staticTexts["BenchmarkPass"]
        let scoreElement = app.staticTexts["BenchmarkScore"]
        let timeElement = app.staticTexts["BenchmarkTimeMs"]
        let reasonElement = app.staticTexts["BenchmarkFailureReason"]

        let passed = passElement.waitForExistence(timeout: 5) && passElement.label == "true"
        let score = scoreElement.exists ? scoreElement.label : "missing-score"
        let appTimeMs = timeElement.exists ? Double(timeElement.label) : nil
        let elapsedMs = (CACurrentMediaTime() - caseStart) * 1000.0
        let reason = reasonElement.exists ? reasonElement.label : nil

        // Attach a screenshot for failing cases so Xcode/.xcresult has evidence.
        if !passed {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "ImageBenchmarkFailure_\(index)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        return ImageBenchmarkResult(
            index: index,
            passed: passed,
            score: score,
            appReportedTimeMs: appTimeMs,
            testElapsedMs: elapsedMs,
            reason: reason
        )
    }

    /// Keep this sequence deterministic so benchmark runs are comparable.
    /// Adjust normalized coordinates to match your image viewport.
    private func simulateTouchSequence() {
        let viewport = app.windows.element(boundBy: 0)

        let center = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.50))
        let upperLeft = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.25))
        let lowerRight = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.75))
        let upperRight = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.25))
        let lowerLeft = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.75))

        center.tap()
        upperLeft.press(forDuration: 0.10, thenDragTo: lowerRight)
        upperRight.press(forDuration: 0.10, thenDragTo: lowerLeft)
        viewport.pinch(withScale: 1.25, velocity: 1.0)
        viewport.pinch(withScale: 0.80, velocity: -1.0)
    }
}

private struct ImageBenchmarkResult {
    let index: Int
    let passed: Bool
    let score: String
    let appReportedTimeMs: Double?
    let testElapsedMs: Double
    let reason: String?

    var logLine: String {
        "IMAGE_BENCHMARK_RESULT " +
        "index=\(index) " +
        "passed=\(passed) " +
        "score=\(score) " +
        "appReportedTimeMs=\(format(appReportedTimeMs)) " +
        "testElapsedMs=\(format(testElapsedMs)) " +
        "reason=\(sanitize(reason ?? "none"))"
    }

    func failureDescription(maxAllowedAppTimeMs: Double?, maxAllowedTestElapsedMs: Double?) -> String? {
        if !passed {
            return "index=\(index) failed score=\(score) appReportedTimeMs=\(format(appReportedTimeMs)) testElapsedMs=\(format(testElapsedMs)) reason=\(reason ?? "none")"
        }

        if let maxAllowedAppTimeMs, let appReportedTimeMs, appReportedTimeMs > maxAllowedAppTimeMs {
            return "index=\(index) exceeded app time: \(format(appReportedTimeMs))ms > \(format(maxAllowedAppTimeMs))ms"
        }

        if let maxAllowedTestElapsedMs, testElapsedMs > maxAllowedTestElapsedMs {
            return "index=\(index) exceeded test elapsed time: \(format(testElapsedMs))ms > \(format(maxAllowedTestElapsedMs))ms"
        }

        return nil
    }
}

private extension Array where Element == Double {
    var average: Double? {
        guard !isEmpty else { return nil }
        return reduce(0, +) / Double(count)
    }
}

private func format(_ value: Double?) -> String {
    guard let value else { return "nil" }
    return String(format: "%.2f", value)
}

private func sanitize(_ value: String) -> String {
    value
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
        .replacingOccurrences(of: " ", with: "_")
}
