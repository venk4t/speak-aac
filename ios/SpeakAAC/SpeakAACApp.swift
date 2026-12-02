import SwiftUI

@main
struct SpeakAACApp: App {
    @StateObject private var viewModel = AppViewModel()
    @StateObject private var gazeTracker = GazeTracker()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(viewModel)
                .environmentObject(gazeTracker)
                .onAppear {
                    // Prevent screen dimming/locking during eye-tracking use
                    UIApplication.shared.isIdleTimerDisabled = true
                }
                .task {
                    viewModel.audio.refreshPersonalVoice()
                    await viewModel.preloadOnDeviceModel()
                }
        }
    }
}
