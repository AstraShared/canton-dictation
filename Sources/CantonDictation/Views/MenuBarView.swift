import SwiftUI

struct MenuBarView: View {
    @ObservedObject var appState: AppState
    let onOpenMainWindow: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header + Status
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(statusColor.opacity(0.16))
                        .frame(width: 32, height: 32)
                    Image(systemName: "waveform")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(statusColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Canton Dictation")
                        .font(.system(size: 13.5, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 7, height: 7)
                        Text(appState.engineState.label)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            if !appState.downloadStatus.isEmpty {
                Text(appState.downloadStatus)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            // Permissions alert if needed
            if !appState.permissions.microphoneGranted || !appState.permissions.accessibilityGranted {
                VStack(alignment: .leading, spacing: 6) {
                    if !appState.permissions.microphoneGranted {
                        Button {
                            appState.permissions.requestMicrophonePermission()
                        } label: {
                            Label("Allow Microphone Access", systemImage: "mic.slash.fill")
                                .font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                    }

                    if !appState.permissions.accessibilityGranted {
                        Button {
                            appState.permissions.requestAccessibilityPermission()
                        } label: {
                            Label("Allow Accessibility (Auto-Paste)", systemImage: "hand.raised.fill")
                                .font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            // Primary Action
            Button {
                appState.toggleDictationFromUI()
            } label: {
                HStack {
                    Image(systemName: appState.phase.isListening ? "stop.fill" : "mic.fill")
                    Text(appState.phase.isListening ? "Stop & Transcribe" : "Start Dictation")
                        .fontWeight(.medium)
                    Spacer()
                    Text(appState.hotkeyOption.shortBadge)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.1), in: Capsule())
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(appState.phase.isListening ? .red : .accentColor)
            .disabled(!appState.engineState.isReady && !appState.phase.isListening)

            Divider()

            // Recent Dictations
            VStack(alignment: .leading, spacing: 6) {
                Text("Recent")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                if appState.history.isEmpty {
                    Text("Hold \(appState.hotkeyOption.title) anywhere to dictate Cantonese.")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(appState.history.prefix(4)) { item in
                        HStack(alignment: .top, spacing: 8) {
                            Text(item.text)
                                .font(.system(size: 12.5))
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button {
                                appState.copyToClipboard(item.text)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Copy")
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            Divider()

            HStack {
                Button("Settings & History...") {
                    onOpenMainWindow()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))

                Spacer()

                if case .error = appState.engineState {
                    Button("Reload") {
                        appState.reloadModel()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.orange)
                }

                Button("Quit") {
                    onQuit()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var statusColor: Color {
        switch appState.engineState {
        case .ready: return .green
        case .loadingModel, .starting: return .blue
        case .error: return .red
        }
    }
}
