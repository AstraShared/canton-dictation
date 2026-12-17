import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case settings = "Settings"
    case history = "History"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .overview: return "waveform.circle"
        case .settings: return "slider.horizontal.3"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
final class MainWindowUIState: ObservableObject {
    @Published var selectedTab: MainTab = .overview
    @Published var scratchpadText: String = ""
    @Published var historySearch: String = ""
}

struct MainWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var uiState: MainWindowUIState

    var body: some View {
        NavigationSplitView {
            List(MainTab.allCases, selection: $uiState.selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 160, ideal: 175, max: 200)
        } detail: {
            Group {
                switch uiState.selectedTab {
                case .overview:
                    overviewTab
                case .settings:
                    settingsTab
                case .history:
                    historyTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 680, minHeight: 500)
    }

    // MARK: - Overview Tab

    private var overviewTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Hero Header
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.16, green: 0.45, blue: 0.96), Color(red: 0.48, green: 0.26, blue: 0.94)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 52, height: 52)
                        Image(systemName: "waveform")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Canton Dictation")
                            .font(.system(size: 22, weight: .bold))
                        Text("100% Local Hong Kong Cantonese → Traditional Chinese Voice Dictation")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                // Engine Status Card
                GroupBox {
                    HStack(spacing: 12) {
                        engineBadge
                        VStack(alignment: .leading, spacing: 3) {
                            Text(appState.engineState.label)
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(appState.selectedModelId)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if !appState.downloadStatus.isEmpty {
                                Text(appState.downloadStatus)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.blue)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Button("Reload") {
                            appState.reloadModel()
                        }
                        .controlSize(.small)
                    }
                    .padding(6)
                } label: {
                    Label("Local Apple Silicon Engine (MLX)", systemImage: "cpu")
                        .font(.system(size: 12.5, weight: .semibold))
                }

                // Permissions Checklist
                GroupBox {
                    VStack(spacing: 12) {
                        permissionRow(
                            title: "Microphone",
                            subtitle: "Required to record your Cantonese voice locally.",
                            granted: appState.permissions.microphoneGranted,
                            actionTitle: "Grant Microphone"
                        ) {
                            appState.permissions.requestMicrophonePermission()
                        }

                        Divider()

                        permissionRow(
                            title: "Accessibility",
                            subtitle: "Required for global hotkey capture and auto-pasting into any app.",
                            granted: appState.permissions.accessibilityGranted,
                            actionTitle: "Open Accessibility"
                        ) {
                            appState.permissions.requestAccessibilityPermission()
                        }
                    }
                    .padding(6)
                } label: {
                    Label("macOS Permissions", systemImage: "checkmark.shield")
                        .font(.system(size: 12.5, weight: .semibold))
                }

                // How to Use + Live Scratchpad
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "keyboard")
                                .foregroundStyle(Color.accentColor)
                            if appState.hotkeyOption.isHoldModifier {
                                Text("Hold **\(appState.hotkeyOption.title)** to talk, release to auto-paste. Double-tap for hands-free mode. Press **Esc** to cancel.")
                                    .font(.system(size: 12.5))
                            } else {
                                Text("Press **\(appState.hotkeyOption.title)** to start recording, press again to stop and auto-paste.")
                                    .font(.system(size: 12.5))
                            }
                        }

                        Text("Click inside the box below and try speaking Hong Kong Cantonese (or mixed Cantonese + English):")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)

                        TextEditor(text: $uiState.scratchpadText)
                            .font(.system(size: 14))
                            .frame(height: 110)
                            .padding(6)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                            )

                        HStack {
                            Button {
                                appState.toggleDictationFromUI()
                            } label: {
                                Label(
                                    appState.phase.isListening ? "Stop & Transcribe" : "Test Dictation Now",
                                    systemImage: appState.phase.isListening ? "stop.circle.fill" : "mic.fill"
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(appState.phase.isListening ? .red : .accentColor)
                            .disabled(!appState.engineState.isReady && !appState.phase.isListening)

                            if !uiState.scratchpadText.isEmpty {
                                Button("Clear") {
                                    uiState.scratchpadText = ""
                                }
                                .buttonStyle(.bordered)
                            }
                            Spacer()
                        }
                    }
                    .padding(6)
                } label: {
                    Label("Quick Test Scratchpad", systemImage: "text.cursor")
                        .font(.system(size: 12.5, weight: .semibold))
                }
            }
            .padding(24)
        }
    }

    // MARK: - Settings Tab

    private var settingsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Settings")
                    .font(.system(size: 20, weight: .bold))

                // Hotkey Section
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Dictation Trigger Key", selection: $appState.hotkeyOption) {
                            ForEach(HotkeyOption.allCases) { opt in
                                Text(opt.title).tag(opt)
                            }
                        }
                        .pickerStyle(.radioGroup)

                        Text(appState.hotkeyOption.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Label("Global Hotkey", systemImage: "command")
                        .font(.system(size: 12.5, weight: .semibold))
                }

                // Model Section
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(ASRModelOption.presets) { preset in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: appState.selectedModelId == preset.id ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(appState.selectedModelId == preset.id ? Color.accentColor : .secondary)
                                    .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(preset.name)
                                            .font(.system(size: 13, weight: .semibold))
                                        Text(preset.badge)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                                            .foregroundStyle(Color.accentColor)
                                        Text(preset.sizeText)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(preset.description)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                appState.selectedModelId = preset.id
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .padding(6)
                } label: {
                    Label("Local Cantonese ASR Model", systemImage: "sparkles")
                        .font(.system(size: 12.5, weight: .semibold))
                }

                // Output & Behavior
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Enforce Hong Kong Traditional Chinese (粵語繁體修正)", isOn: $appState.ensureTraditionalHK)
                        Toggle("Auto-space between Chinese & English (中英之間自動加空格)", isOn: $appState.autoSpaceCJKLatin)
                        Divider()
                        Toggle("Auto-paste into active app (like Wispr Flow)", isOn: $appState.autoPaste)
                        Toggle("Restore previous clipboard after auto-paste", isOn: $appState.restoreClipboard)
                            .disabled(!appState.autoPaste)
                        Toggle("Play subtle start/stop sound effects", isOn: $appState.playSoundFeedback)
                        Divider()
                        Toggle("Launch Canton Dictation at Login", isOn: Binding(
                            get: { appState.launchAtLogin },
                            set: { appState.setLaunchAtLogin($0) }
                        ))
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Label("Text & Behavior", systemImage: "text.badge.checkmark")
                        .font(.system(size: 12.5, weight: .semibold))
                }

                // Custom Hotwords / Vocabulary
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Optional comma-separated names, HK slang, or English jargon to bias recognition accuracy (e.g., Wispr Flow, Antigravity, GitHub, 銅鑼灣).")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        TextField("e.g. Claude, GitHub, Slack, 尖沙咀, 唔該晒", text: $appState.customHotwords)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(6)
                } label: {
                    Label("Custom Vocabulary / Hotwords", systemImage: "text.book.closed")
                        .font(.system(size: 12.5, weight: .semibold))
                }
            }
            .padding(24)
        }
    }

    // MARK: - History Tab

    private var historyTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Dictation History")
                    .font(.system(size: 20, weight: .bold))
                Spacer()
                TextField("Search transcripts...", text: $uiState.historySearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                if !appState.history.isEmpty {
                    Button("Clear All", role: .destructive) {
                        appState.clearHistory()
                    }
                    .controlSize(.small)
                }
            }
            .padding(20)

            Divider()

            let filtered = appState.history.filter {
                uiState.historySearch.isEmpty || $0.text.localizedCaseInsensitiveContains(uiState.historySearch)
            }

            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.and.magnifyingglass")
                        .font(.system(size: 36))
                        .foregroundStyle(.tertiary)
                    Text(appState.history.isEmpty ? "No dictations yet" : "No matching transcripts")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Hold \(appState.hotkeyOption.title) anywhere on your Mac to start speaking Cantonese.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filtered) { item in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.text)
                                .font(.system(size: 13.5))
                                .textSelection(.enabled)
                            HStack(spacing: 10) {
                                Text(item.timestamp, format: .dateTime.month().day().hour().minute())
                                Text("·")
                                Text(String(format: "%.2fs", item.inferenceSeconds))
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            appState.copyToClipboard(item.text)
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var engineBadge: some View {
        switch appState.engineState {
        case .ready:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.green)
        case .loadingModel, .starting:
            ProgressView()
                .controlSize(.regular)
                .frame(width: 24, height: 24)
        case .error:
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.system(size: 22))
                .foregroundStyle(.red)
        }
    }

    private func permissionRow(
        title: String,
        subtitle: String,
        granted: Bool,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Granted")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
    }
}
