import AppKit
import Foundation
import ServiceManagement
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    // MARK: - Live Runtime State
    @Published var engineState: EngineState = .starting
    @Published var downloadStatus: String = ""
    @Published var phase: DictationPhase = .idle
    @Published var audioLevel: Float = 0
    @Published var waveformSamples: [CGFloat] = Array(repeating: 0.12, count: 16)
    @Published var recordingElapsed: TimeInterval = 0
    @Published var history: [TranscriptItem] = []

    // MARK: - Persisted Settings
    @Published var selectedModelId: String {
        didSet {
            UserDefaults.standard.set(selectedModelId, forKey: Keys.selectedModelId)
            if oldValue != selectedModelId {
                reloadModel()
            }
        }
    }

    @Published var hotkeyOption: HotkeyOption {
        didSet {
            UserDefaults.standard.set(hotkeyOption.rawValue, forKey: Keys.hotkeyOption)
            hotkeyManager.option = hotkeyOption
        }
    }

    @Published var ensureTraditionalHK: Bool {
        didSet { UserDefaults.standard.set(ensureTraditionalHK, forKey: Keys.ensureTraditionalHK) }
    }

    @Published var autoSpaceCJKLatin: Bool {
        didSet { UserDefaults.standard.set(autoSpaceCJKLatin, forKey: Keys.autoSpaceCJKLatin) }
    }

    @Published var autoPaste: Bool {
        didSet { UserDefaults.standard.set(autoPaste, forKey: Keys.autoPaste) }
    }

    @Published var restoreClipboard: Bool {
        didSet { UserDefaults.standard.set(restoreClipboard, forKey: Keys.restoreClipboard) }
    }

    @Published var playSoundFeedback: Bool {
        didSet { UserDefaults.standard.set(playSoundFeedback, forKey: Keys.playSoundFeedback) }
    }

    @Published var customHotwords: String {
        didSet { UserDefaults.standard.set(customHotwords, forKey: Keys.customHotwords) }
    }

    @Published var launchAtLogin: Bool = false

    // MARK: - Services
    let permissions = PermissionsManager()
    private lazy var recorder = AudioRecorder { [weak self] level in
        Task { @MainActor [weak self] in
            self?.handleAudioLevel(level)
        }
    }
    private lazy var asrBridge = ASRBridge { [weak self] event in
        Task { @MainActor [weak self] in
            self?.handleASREvent(event)
        }
    }
    private let hotkeyManager = HotkeyManager()
    private let textInjector = TextInjector()

    private var recordingTimer: Timer?
    private var recordingStartTime: Date?
    private var hideOverlayWorkItem: DispatchWorkItem?
    private var hasStarted = false

    private enum Keys {
        static let selectedModelId = "selectedModelId"
        static let hotkeyOption = "hotkeyOption"
        static let ensureTraditionalHK = "ensureTraditionalHK"
        static let autoSpaceCJKLatin = "autoSpaceCJKLatin"
        static let autoPaste = "autoPaste"
        static let restoreClipboard = "restoreClipboard"
        static let playSoundFeedback = "playSoundFeedback"
        static let customHotwords = "customHotwords"
        static let history = "transcriptHistory"
    }

    init() {
        let ud = UserDefaults.standard
        self.selectedModelId = ud.string(forKey: Keys.selectedModelId) ?? "koelony/Qwen3-ASR-0.6B-Cantonese-HK"
        self.hotkeyOption = ud.string(forKey: Keys.hotkeyOption).flatMap(HotkeyOption.init(rawValue:)) ?? .rightOption
        self.ensureTraditionalHK = ud.object(forKey: Keys.ensureTraditionalHK) as? Bool ?? true
        self.autoSpaceCJKLatin = ud.object(forKey: Keys.autoSpaceCJKLatin) as? Bool ?? true
        self.autoPaste = ud.object(forKey: Keys.autoPaste) as? Bool ?? true
        self.restoreClipboard = ud.object(forKey: Keys.restoreClipboard) as? Bool ?? true
        self.playSoundFeedback = ud.object(forKey: Keys.playSoundFeedback) as? Bool ?? true
        self.customHotwords = ud.string(forKey: Keys.customHotwords) ?? ""

        if let data = ud.data(forKey: Keys.history),
           let decoded = try? JSONDecoder().decode([TranscriptItem].self, from: data) {
            self.history = decoded
        }

        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func startServices() {
        guard !hasStarted else { return }
        hasStarted = true

        AudioRecorder.cleanupStaleTempFiles()

        hotkeyManager.option = hotkeyOption
        hotkeyManager.onStartListening = { [weak self] handsFree in
            self?.startDictation(handsFree: handsFree)
        }
        hotkeyManager.onStopListening = { [weak self] in
            self?.stopDictationAndTranscribe()
        }
        hotkeyManager.onCancelListening = { [weak self] in
            self?.cancelDictation()
        }
        hotkeyManager.start()

        permissions.refresh()
        permissions.startPolling { [weak self] axGranted in
            guard let self else { return }
            if axGranted {
                // Upgrade from NSEvent fallback to CGEventTap once Accessibility is granted
                self.hotkeyManager.start()
            }
        }

        asrBridge.start(modelId: selectedModelId)
    }

    func shutdown() {
        recordingTimer?.invalidate()
        permissions.stopPolling()
        hotkeyManager.stop()
        recorder.cancelRecording()
        asrBridge.stop()
    }

    func reloadModel() {
        downloadStatus = ""
        engineState = .loadingModel(selectedModelId)
        asrBridge.loadModel(selectedModelId)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    // MARK: - Dictation Control

    func toggleDictationFromUI() {
        if phase.isListening {
            hotkeyManager.externalDidStop()
            stopDictationAndTranscribe()
        } else {
            startDictation(handsFree: true)
        }
    }

    func startDictation(handsFree: Bool) {
        hideOverlayWorkItem?.cancel()

        permissions.refresh()
        guard permissions.microphoneGranted else {
            permissions.requestMicrophonePermission()
            showTransientNotice("請先允許咪高峰權限 (Microphone)")
            return
        }

        guard engineState.isReady else {
            switch engineState {
            case .loadingModel, .starting:
                showTransientNotice("粵語模型載入中，請稍候...")
            case .error(let msg):
                showTransientNotice("引擎錯誤: \(msg)")
            case .ready:
                break
            }
            return
        }

        do {
            try recorder.startRecording()
            recordingStartTime = Date()
            recordingElapsed = 0
            waveformSamples = Array(repeating: 0.14, count: 16)
            phase = .listening(handsFree: handsFree)

            if playSoundFeedback {
                NSSound(named: "Tink")?.play()
            }

            recordingTimer?.invalidate()
            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let start = self.recordingStartTime else { return }
                    self.recordingElapsed = Date().timeIntervalSince(start)
                }
            }
        } catch {
            hotkeyManager.externalDidStop()
            showTransientNotice("錄音失敗: \(error.localizedDescription)")
        }
    }

    func cancelDictation() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        recordingStartTime = nil
        recordingElapsed = 0
        recorder.cancelRecording()
        hotkeyManager.externalDidStop()
        audioLevel = 0
        phase = .idle
    }

    func stopDictationAndTranscribe() {
        guard phase.isListening else { return }
        recordingTimer?.invalidate()
        recordingTimer = nil
        recordingStartTime = nil

        guard let recording = recorder.stopRecording() else {
            phase = .idle
            return
        }

        // Guard against accidental micro-taps (<0.22s)
        if recording.duration < 0.22 {
            try? FileManager.default.removeItem(at: recording.url)
            phase = .idle
            return
        }

        if playSoundFeedback {
            NSSound(named: "Pop")?.play()
        }

        phase = .transcribing
        let modelId = selectedModelId
        let context = customHotwords.trimmingCharacters(in: .whitespacesAndNewlines)
        let ensureTrad = ensureTraditionalHK
        let autoSpace = autoSpaceCJKLatin

        asrBridge.transcribe(
            audioURL: recording.url,
            language: "Cantonese",
            context: context,
            ensureTraditional: ensureTrad,
            autoSpaceCJKLatin: autoSpace
        ) { [weak self] result in
            try? FileManager.default.removeItem(at: recording.url)
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch result {
                case .success(let response):
                    let text = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else {
                        self.showTransientNotice("聽唔清楚，請再講一次")
                        return
                    }

                    let outcome = self.textInjector.inject(
                        text: text,
                        autoPaste: self.autoPaste,
                        restoreClipboard: self.restoreClipboard
                    )

                    let item = TranscriptItem(
                        text: text,
                        inferenceSeconds: response.durationSeconds,
                        modelId: modelId
                    )
                    self.appendHistory(item)

                    switch outcome {
                    case .pasted:
                        self.showTransientCompleted(text)
                    case .copiedOnly:
                        if self.autoPaste {
                            self.showTransientNotice("已複製（開啟輔助使用即可自動貼上）")
                        } else {
                            self.showTransientCompleted("已複製：\(text)")
                        }
                    }

                case .failure(let error):
                    self.showTransientNotice("辨識失敗：\(error.localizedDescription)")
                }
            }
        }
    }

    func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    func clearHistory() {
        history.removeAll()
        UserDefaults.standard.removeObject(forKey: Keys.history)
    }

    // MARK: - Helpers

    private func handleAudioLevel(_ level: Float) {
        audioLevel = level
        guard phase.isListening else { return }
        let clamped = CGFloat(min(max(level, 0.08), 1.0))
        var next = waveformSamples
        next.removeFirst()
        next.append(clamped)
        waveformSamples = next
    }

    private func handleASREvent(_ event: ASREvent) {
        switch event {
        case .started:
            engineState = .loadingModel(selectedModelId)

        case .loading(let model, _):
            engineState = .loadingModel(model)

        case .downloadProgress(let line):
            downloadStatus = line

        case .ready(_, _):
            downloadStatus = ""
            engineState = .ready

        case .error(let message):
            engineState = .error(message)

        case .terminated(let code):
            engineState = .error("Worker stopped (exit \(code)). Click Reload Engine to restart.")
        }
    }

    private func appendHistory(_ item: TranscriptItem) {
        history.insert(item, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        if let encoded = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(encoded, forKey: Keys.history)
        }
    }

    private func showTransientCompleted(_ text: String) {
        phase = .completed(text)
        scheduleOverlayDismiss(after: 1.4)
    }

    private func showTransientNotice(_ message: String) {
        phase = .notice(message)
        scheduleOverlayDismiss(after: 2.3)
    }

    private func scheduleOverlayDismiss(after seconds: TimeInterval) {
        hideOverlayWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !self.phase.isListening && self.phase != .transcribing {
                self.phase = .idle
            }
        }
        hideOverlayWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
}
