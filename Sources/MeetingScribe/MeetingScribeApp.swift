import SwiftUI
import MeetingScribeCore

@main
struct MeetingScribeApp: App {
    @StateObject private var keyStore = APIKeyStore()
    @StateObject private var recorder = MeetingRecorder()

    var body: some Scene {
        WindowGroup("MeetingScribe") {
            ContentView()
                .environmentObject(keyStore)
                .environmentObject(recorder)
                .frame(minWidth: 1060, minHeight: 720)
        }
        .windowStyle(.titleBar)
    }
}
