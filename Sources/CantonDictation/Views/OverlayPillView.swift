import SwiftUI

struct OverlayPillView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        HStack(spacing: 12) {
            switch appState.phase {
            case .idle:
                EmptyView()

            case .listening(let handsFree):
                listeningContent(handsFree: handsFree)

            case .transcribing:
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                Text("辨識廣東話中...")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)

            case .completed(let preview):
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(red: 0.28, green: 0.90, blue: 0.56))
                Text(preview)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 280, alignment: .leading)

            case .notice(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.yellow)
                Text(message)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .frame(maxWidth: 320, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule(style: .continuous)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.90))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(borderGradient, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 14, x: 0, y: 6)
        )
        .padding(4)
        .fixedSize()
    }

    @ViewBuilder
    private func listeningContent(handsFree: Bool) -> some View {
        // Pulsing red recording dot
        Circle()
            .fill(Color(red: 1.0, green: 0.27, blue: 0.34))
            .frame(width: 9, height: 9)
            .shadow(color: Color.red.opacity(0.7), radius: 5)

        // Live 16-bar waveform
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(Array(appState.waveformSamples.enumerated()), id: \.offset) { _, sample in
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.45, green: 0.78, blue: 1.0),
                                Color(red: 0.65, green: 0.55, blue: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 3, height: max(5, sample * 22))
                    .animation(.easeOut(duration: 0.08), value: sample)
            }
        }
        .frame(height: 22)

        Text(formatDuration(appState.recordingElapsed))
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.8))

        if handsFree {
            Button {
                appState.toggleDictationFromUI()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .buttonStyle(.plain)
            .help("Stop & transcribe")

            Button {
                appState.cancelDictation()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .help("Cancel (Esc)")
        }
    }

    private var borderGradient: LinearGradient {
        switch appState.phase {
        case .listening:
            return LinearGradient(
                colors: [Color.red.opacity(0.65), Color.blue.opacity(0.45)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .transcribing:
            return LinearGradient(
                colors: [Color.cyan.opacity(0.65), Color.indigo.opacity(0.55)],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .completed:
            return LinearGradient(
                colors: [Color.green.opacity(0.6), Color.teal.opacity(0.4)],
                startPoint: .leading,
                endPoint: .trailing
            )
        default:
            return LinearGradient(
                colors: [Color.white.opacity(0.22), Color.white.opacity(0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func formatDuration(_ elapsed: TimeInterval) -> String {
        let totalSeconds = Int(elapsed)
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
