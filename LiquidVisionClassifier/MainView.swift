import SwiftUI

struct MainView: View {
    @StateObject var apiClient = LiquidAPIClient()
    @StateObject var datasetManager = DatasetManager()
    
    var body: some View {
        TabView {
            TestcaseRunnerView(datasetManager: datasetManager, apiClient: apiClient)
                .tabItem {
                    Label("Runner", systemImage: "play.circle.fill")
                }
            
            QuickScanView(apiClient: apiClient)
                .tabItem {
                    Label("Quick Scan", systemImage: "photo.fill")
                }
            
            SettingsView(apiClient: apiClient, datasetManager: datasetManager)
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
        }
        .preferredColorScheme(.dark)
    }
}
