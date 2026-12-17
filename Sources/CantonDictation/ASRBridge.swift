import Foundation

struct ASRTranscriptionResponse: Sendable {
    let text: String
    let rawText: String
    let language: String
    let durationSeconds: Double
}

enum ASREvent: Sendable {
    case started
    case loading(model: String, message: String)
    case ready(model: String, loadSeconds: Double)
    case downloadProgress(String)
    case error(String)
    case terminated(Int32)
}

final class ASRBridge: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.cantondictation.asrbridge")
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutBuffer = Data()
    private var pendingCallbacks: [String: @Sendable (Result<ASRTranscriptionResponse, Error>) -> Void] = [:]
    private var isStopping = false

    private let onEvent: @Sendable (ASREvent) -> Void

    init(onEvent: @escaping @Sendable (ASREvent) -> Void) {
        self.onEvent = onEvent
    }

    deinit {
        stop()
    }

    func start(modelId: String) {
        queue.async { [weak self] in
            self?.startLocked(modelId: modelId)
        }
    }

    func loadModel(_ modelId: String) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.process == nil || !(self.process?.isRunning ?? false) {
                self.startLocked(modelId: modelId)
                return
            }
            self.sendCommandLocked(["cmd": "load", "model": modelId])
        }
    }

    func transcribe(
        audioURL: URL,
        language: String = "Cantonese",
        context: String = "",
        ensureTraditional: Bool = true,
        autoSpaceCJKLatin: Bool = true,
        completion: @escaping @Sendable (Result<ASRTranscriptionResponse, Error>) -> Void
    ) {
        let reqId = UUID().uuidString
        queue.async { [weak self] in
            guard let self else { return }
            guard let process = self.process, process.isRunning else {
                completion(.failure(NSError(
                    domain: "ASRBridge",
                    code: 10,
                    userInfo: [NSLocalizedDescriptionKey: "ASR engine is not running."]
                )))
                return
            }

            self.pendingCallbacks[reqId] = completion
            self.sendCommandLocked([
                "cmd": "transcribe",
                "id": reqId,
                "audio_path": audioURL.path,
                "language": language,
                "context": context,
                "ensure_traditional": ensureTraditional,
                "auto_space_cjk_latin": autoSpaceCJKLatin
            ])
        }
    }

    func stop() {
        queue.sync {
            isStopping = true
            if let process, process.isRunning {
                sendCommandLocked(["cmd": "quit"])
                process.terminate()
            }
            process = nil
            stdinHandle = nil
            failAllPendingLocked("Engine stopped.")
        }
    }

    private func startLocked(modelId: String) {
        isStopping = false
        if let existing = process, existing.isRunning {
            existing.terminate()
        }

        guard let (pythonURL, workerScriptURL, pythonHome) = Self.locateRuntime() else {
            onEvent(.error("Could not find bundled MLX Python runtime or worker/asr_worker.py."))
            return
        }

        let proc = Process()
        proc.executableURL = pythonURL
        proc.arguments = ["-u", workerScriptURL.path]

        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["HF_HUB_DISABLE_TELEMETRY"] = "1"
        // Ensure Homebrew/local paths are available if needed
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        if let pythonHome {
            env["PYTHONHOME"] = pythonHome.path
        }
        proc.environment = env

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        stdoutBuffer.removeAll()

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let bridge = self else { return }
            bridge.queue.async {
                bridge.handleStdoutLocked(data)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            let lines = text
                .replacingOccurrences(of: "\r", with: "\n")
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if let last = lines.last, last.contains("%") || last.contains("MB") || last.contains("GB") {
                self?.onEvent(.downloadProgress(last))
            }
        }

        proc.terminationHandler = { [weak self] terminatedProc in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            guard let bridge = self else { return }
            let status = terminatedProc.terminationStatus
            bridge.queue.async {
                bridge.process = nil
                bridge.stdinHandle = nil
                bridge.failAllPendingLocked("ASR worker exited (code \(status)).")
                if !bridge.isStopping {
                    bridge.onEvent(.terminated(status))
                }
            }
        }

        do {
            try proc.run()
            self.process = proc
            self.stdinHandle = stdinPipe.fileHandleForWriting
            self.sendCommandLocked(["cmd": "load", "model": modelId])
        } catch {
            onEvent(.error("Failed to launch ASR worker: \(error.localizedDescription)"))
        }
    }

    private func sendCommandLocked(_ dict: [String: Any]) {
        guard let stdinHandle,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              var line = String(data: data, encoding: .utf8) else {
            return
        }
        line.append("\n")
        if let bytes = line.data(using: .utf8) {
            try? stdinHandle.write(contentsOf: bytes)
        }
    }

    private static let maxStdoutBufferBytes = 4 * 1024 * 1024

    private func handleStdoutLocked(_ data: Data) {
        stdoutBuffer.append(data)
        if stdoutBuffer.count > Self.maxStdoutBufferBytes {
            stdoutBuffer.removeAll(keepingCapacity: false)
            onEvent(.error("ASR worker output exceeded safe buffer limit."))
            return
        }
        while let newlineIndex = stdoutBuffer.firstIndex(of: 0x0A) {
            let lineData = stdoutBuffer.subdata(in: 0..<newlineIndex)
            stdoutBuffer.removeSubrange(0...newlineIndex)
            guard !lineData.isEmpty else { continue }
            processJSONLineLocked(lineData)
        }
    }

    private func processJSONLineLocked(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = json["event"] as? String else {
            return
        }

        switch event {
        case "started":
            onEvent(.started)

        case "status":
            let model = json["model"] as? String ?? ""
            let msg = json["message"] as? String ?? "Loading model..."
            onEvent(.loading(model: model, message: msg))

        case "ready":
            let model = json["model"] as? String ?? ""
            let loadSec = json["load_seconds"] as? Double ?? 0
            onEvent(.ready(model: model, loadSeconds: loadSec))

        case "result":
            let reqId = json["id"] as? String ?? ""
            let text = json["text"] as? String ?? ""
            let rawText = json["raw_text"] as? String ?? text
            let lang = json["language"] as? String ?? "Cantonese"
            let duration = json["duration_seconds"] as? Double ?? 0
            let response = ASRTranscriptionResponse(
                text: text,
                rawText: rawText,
                language: lang,
                durationSeconds: duration
            )
            if let callback = pendingCallbacks.removeValue(forKey: reqId) {
                callback(.success(response))
            }

        case "error":
            let reqId = json["id"] as? String ?? ""
            let msg = json["message"] as? String ?? "Unknown ASR error"
            if !reqId.isEmpty, let callback = pendingCallbacks.removeValue(forKey: reqId) {
                callback(.failure(NSError(
                    domain: "ASRBridge",
                    code: 20,
                    userInfo: [NSLocalizedDescriptionKey: msg]
                )))
            } else {
                onEvent(.error(msg))
            }

        default:
            break
        }
    }

    private func failAllPendingLocked(_ message: String) {
        let callbacks = pendingCallbacks
        pendingCallbacks.removeAll()
        let err = NSError(domain: "ASRBridge", code: 30, userInfo: [NSLocalizedDescriptionKey: message])
        for (_, cb) in callbacks {
            cb(.failure(err))
        }
    }

    private static func locateRuntime() -> (python: URL, script: URL, pythonHome: URL?)? {
        let fm = FileManager.default

        // 1. Production .app bundle: Contents/Resources/runtime/python/bin/python3 + Contents/Resources/worker/asr_worker.py
        if let resourceURL = Bundle.main.resourceURL {
            let bundledPythonHome = resourceURL.appendingPathComponent("runtime/python")
            let bundledPython = bundledPythonHome.appendingPathComponent("bin/python3")
            let bundledScript = resourceURL.appendingPathComponent("worker/asr_worker.py")
            if fm.isExecutableFile(atPath: bundledPython.path) && fm.fileExists(atPath: bundledScript.path) {
                return (bundledPython, bundledScript, bundledPythonHome)
            }
        }

        // Do not fall back to arbitrary working-directory binaries when running inside a packaged .app bundle
        guard !Bundle.main.bundlePath.hasSuffix(".app") else {
            return nil
        }

        // 2. Development workspace fallback (swift run only): ./worker/.venv/bin/python + ./worker/asr_worker.py
        let candidateRoots: [URL] = [
            URL(fileURLWithPath: fm.currentDirectoryPath),
            Bundle.main.bundleURL.deletingLastPathComponent(),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent(),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        ]

        for root in candidateRoots {
            let devPython = root.appendingPathComponent("worker/.venv/bin/python")
            let devScript = root.appendingPathComponent("worker/asr_worker.py")
            if fm.isExecutableFile(atPath: devPython.path) && fm.fileExists(atPath: devScript.path) {
                return (devPython, devScript, nil)
            }
        }

        return nil
    }
}
