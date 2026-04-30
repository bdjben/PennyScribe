import SwiftUI
import MeetingScribeCore

@main
struct PennyScribeApp: App {
    @StateObject private var keyStore = APIKeyStore()
    @StateObject private var recorder = MeetingRecorder()

    var body: some Scene {
        WindowGroup("PennyScribe") {
            ContentView()
                .environmentObject(keyStore)
                .environmentObject(recorder)
                .frame(minWidth: 1060, minHeight: 720)
        }
        .windowStyle(.titleBar)
    }
}
