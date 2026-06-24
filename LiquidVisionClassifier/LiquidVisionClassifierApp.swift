import SwiftUI

@main
struct LiquidVisionClassifierApp: App {
    var body: some Scene {
        WindowGroup {
            if CommandLine.arguments.contains("--image-benchmark-mode") {
                ImageBenchmarkModeView()
                    .preferredColorScheme(.dark)
            } else {
                MainView()
                    .preferredColorScheme(.dark)
            }
        }
    }
}
