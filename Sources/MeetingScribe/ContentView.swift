import AppKit
import MeetingScribeCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var keyStore: APIKeyStore
    @EnvironmentObject private var recorder: MeetingRecorder

    @State private var newKeyName = ""
    @State private var newAPIKey = ""
    @State private var selectedModel: SummaryModel = .gpt54Mini
    @State private var transcript = ""
    @State private var summary = ""
    @State private var workflowStatus = "Add/select an OpenAI API key, record, then transcribe + summarize."
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var sessions: [RecordingSession] = []
    @State private var selectedSessionID: String?
    @State private var selectedInputURL: URL?
    @State private var selectedInputSession: RecordingSession?
    @State private var selectedInputDescription = "No recording or uploaded media selected yet."

    var body: some View {
        NavigationSplitView {
            keySidebar
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 380)
        } detail: {
            mainPanel
        }
        .onAppear(perform: refreshSessions)
    }

    private var keySidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("OpenAI API Keys")
                .font(.title2.bold())

            if keyStore.profiles.isEmpty {
                ContentUnavailableView("No API keys yet", systemImage: "key", description: Text("Store multiple keys securely in Keychain, then select one per meeting."))
                    .frame(minHeight: 150)
            } else {
                Picker("Selected key", selection: Binding(
                    get: { keyStore.selectedProfileID },
                    set: { keyStore.selectedProfileID = $0 }
                )) {
                    ForEach(keyStore.profiles) { profile in
                        Text(profile.name).tag(Optional(profile.id))
                    }
                }
                .pickerStyle(.radioGroup)
            }

            Divider()

            Text("Add Key")
                .font(.headline)
            TextField("Label, e.g. Work", text: $newKeyName)
            SecureField("sk-…", text: $newAPIKey)
            Button {
                addKey()
            } label: {
                Label("Save API Key", systemImage: "plus.circle.fill")
            }
            .disabled(newKeyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let selected = keyStore.selectedProfileID {
                Button(role: .destructive) {
                    deleteSelectedKey(selected)
                } label: {
                    Label("Delete Selected Key", systemImage: "trash")
                }
            }

            Divider()
            pastMeetingsSidebar

            Spacer()

            Text("Keys are stored in macOS Keychain. Only labels are stored in app preferences.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
    }

    private var pastMeetingsSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Past Meetings")
                    .font(.headline)
                Spacer()
                Button {
                    refreshSessions()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh saved meetings")
            }

            if sessions.isEmpty {
                Text("Saved recordings, transcripts, and summaries will appear here after your first completed run.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Saved meeting", selection: $selectedSessionID) {
                    Text("Choose…").tag(Optional<String>.none)
                    ForEach(sessions) { session in
                        Text(session.hasSavedOutputs ? session.displayName : "\(session.displayName) (recording only)")
                            .tag(Optional(session.id))
                    }
                }

                HStack {
                    Button {
                        loadSelectedSession()
                    } label: {
                        Label("Load", systemImage: "doc.text")
                    }
                    .disabled(selectedSession()?.hasSavedOutputs != true)

                    Button {
                        revealSelectedSession()
                    } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .disabled(selectedSessionID == nil)
                }
            }
        }
    }

    private var mainPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            recordingCard
            transcriptionSummaryCard
            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .padding(24)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("PennyScribe")
                    .font(.largeTitle.bold())
                Text("Record microphone + Mac system audio or upload audio/video, transcribe with gpt-4o-transcribe-diarize, then summarize with your selected GPT model.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Summary model", selection: $selectedModel) {
                ForEach(SummaryModel.allCases) { model in
                    Text(model.displayName).tag(model)
                }
            }
            .frame(width: 210)
        }
    }

    private var recordingCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        Task { await startRecording() }
                    } label: {
                        Label("Start Recording", systemImage: "record.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(recorder.isRecording || recorder.isBusy || isWorking)

                    Button {
                        Task { await stopRecording() }
                    } label: {
                        Label("Stop", systemImage: "stop.circle")
                    }
                    .disabled(!recorder.isRecording || recorder.isBusy)

                    Button {
                        chooseMediaFile()
                    } label: {
                        Label("Choose Audio/Video", systemImage: "square.and.arrow.up")
                    }
                    .disabled(isWorking || recorder.isRecording || recorder.isBusy)

                    Button {
                        Task { await transcribeAndSummarize() }
                    } label: {
                        Label("Transcribe + Summarize", systemImage: "sparkles")
                    }
                    .disabled(selectedInputURL == nil || keyStore.selectedProfileID == nil || isWorking || recorder.isRecording || recorder.isBusy)

                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                Text(recorder.status)
                    .font(.callout)
                    .textSelection(.enabled)
                Text(workflowStatus)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                Text(selectedInputDescription)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                if let folder = recorder.currentFolderURL {
                    Text("Recording folder: \(folder.path)")
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        } label: {
            Label("Recording", systemImage: recorder.isRecording ? "waveform.circle.fill" : "waveform.circle")
                .font(.headline)
        }
    }

    private var transcriptionSummaryCard: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading) {
                Text("Diarized Transcript")
                    .font(.headline)
                TextEditor(text: $transcript)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading) {
                Text("Meeting Summary")
                    .font(.headline)
                TextEditor(text: $summary)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func refreshSessions() {
        do {
            sessions = try RecordingSessionStore.listRecordingSessions()
            if let selectedSessionID, !sessions.contains(where: { $0.id == selectedSessionID }) {
                self.selectedSessionID = nil
            }
            errorMessage = nil
        } catch {
            errorMessage = "Could not load saved meetings: \(error.localizedDescription)"
        }
    }

    private func selectedSession() -> RecordingSession? {
        guard let selectedSessionID else { return nil }
        return sessions.first { $0.id == selectedSessionID }
    }

    private func loadSelectedSession() {
        guard let session = selectedSession() else { return }
        do {
            let outputs = try RecordingSessionStore.loadOutputs(for: session)
            transcript = outputs.transcript
            summary = outputs.summary
            errorMessage = nil
            workflowStatus = "Loaded saved meeting: \(session.folderURL.path)"
        } catch {
            errorMessage = "Could not load saved meeting: \(error.localizedDescription)"
        }
    }

    private func revealSelectedSession() {
        guard let session = selectedSession() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([session.folderURL])
    }

    private func addKey() {
        do {
            try keyStore.addProfile(name: newKeyName, apiKey: newAPIKey)
            newKeyName = ""
            newAPIKey = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteSelectedKey(_ id: UUID) {
        do {
            try keyStore.deleteProfile(id: id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func chooseMediaFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose Audio or Video to Transcribe"
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio, .movie, .mpeg4Movie, .quickTimeMovie]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try RecordingSessionStore.importMedia(fileURL: url)
            selectedInputURL = imported.mediaURL
            selectedInputSession = imported.session
            selectedSessionID = imported.session.id
            transcript = ""
            summary = ""
            refreshSessions()
            workflowStatus = "Selected uploaded media for transcription: \(imported.mediaURL.lastPathComponent)"
            selectedInputDescription = "Selected input: \(imported.mediaURL.path)"
            errorMessage = nil
        } catch {
            errorMessage = "Could not import selected media: \(error.localizedDescription)"
            workflowStatus = "Media import failed."
        }
    }

    private func startRecording() async {
        errorMessage = nil
        selectedInputURL = nil
        selectedInputSession = nil
        selectedInputDescription = "Recording in progress…"
        do {
            try await recorder.start()
            workflowStatus = "Recording started. macOS may ask for Microphone and Screen & System Audio Recording permissions."
        } catch {
            errorMessage = error.localizedDescription
            workflowStatus = "Recording did not start. Check permissions and try again."
        }
    }

    private func stopRecording() async {
        errorMessage = nil
        do {
            let url = try await recorder.stop()
            selectedInputURL = url
            selectedInputSession = recorder.lastSession
            selectedInputDescription = "Selected input: \(url.path)"
            if let session = recorder.lastSession {
                selectedSessionID = session.id
            }
            refreshSessions()
            workflowStatus = "Saved mixed audio: \(url.path)"
        } catch {
            errorMessage = error.localizedDescription
            workflowStatus = "Could not stop cleanly."
        }
    }

    private func transcribeAndSummarize() async {
        guard let audioURL = selectedInputURL else { return }
        do {
            guard let key = try keyStore.apiKeyForSelectedProfile() else {
                errorMessage = "Select an OpenAI API key first."
                return
            }
            let model = selectedModel
            let apiClient = OpenAIClient()
            isWorking = true
            errorMessage = nil
            transcript = ""
            summary = ""
            workflowStatus = "Uploading audio to OpenAI transcription…"
            let transcription = try await apiClient.transcribe(audioURL: audioURL, apiKey: key)
            transcript = transcription.detailText
            workflowStatus = "Transcription complete. Summarizing with \(model.displayName)…"
            summary = try await apiClient.summarize(transcript: transcription.detailText, model: model, apiKey: key)
            let outputSession = selectedInputSession ?? recorder.lastSession
            if let session = outputSession {
                try RecordingSessionStore.saveOutputs(transcript: transcript, summary: summary, for: session)
                selectedSessionID = session.id
            }
            refreshSessions()
            workflowStatus = "Complete. Transcript and summary are saved in the meeting folder and are editable/copyable here."
            isWorking = false
        } catch {
            isWorking = false
            errorMessage = error.localizedDescription
            workflowStatus = "Transcription or summarization failed."
        }
    }
}
