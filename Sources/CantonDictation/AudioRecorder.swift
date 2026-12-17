@preconcurrency import AVFoundation
import Foundation

final class AudioRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.cantondictation.audiorecorder")
    private var engine: AVAudioEngine?
    private var outputFile: AVAudioFile?
    private var currentFileURL: URL?
    private var recordingStartDate: Date?
    private var isRecording = false

    private let onLevel: @Sendable (Float) -> Void

    init(onLevel: @escaping @Sendable (Float) -> Void) {
        self.onLevel = onLevel
    }

    static func cleanupStaleTempFiles() {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        guard let entries = try? fm.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil) else {
            return
        }
        for url in entries where url.lastPathComponent.hasPrefix("canton_dictation_") && url.pathExtension == "wav" {
            try? fm.removeItem(at: url)
        }
    }

    func startRecording() throws {
        var thrownError: Error?
        queue.sync {
            do {
                try startRecordingLocked()
            } catch {
                thrownError = error
            }
        }
        if let thrownError {
            throw thrownError
        }
    }

    func stopRecording() -> (url: URL, duration: TimeInterval)? {
        queue.sync {
            stopRecordingLocked(discard: false)
        }
    }

    func cancelRecording() {
        queue.sync {
            _ = stopRecordingLocked(discard: true)
        }
    }

    private func startRecordingLocked() throws {
        if isRecording {
            _ = stopRecordingLocked(discard: true)
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(
                domain: "AudioRecorder",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "No active audio input device detected."]
            )
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ) else {
            throw NSError(
                domain: "AudioRecorder",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Unable to create 16kHz mono audio format."]
            )
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw NSError(
                domain: "AudioRecorder",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Unable to initialize audio sample-rate converter."]
            )
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("canton_dictation_\(UUID().uuidString).wav")

        let fileSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let audioFile = try AVAudioFile(
            forWriting: tempURL,
            settings: fileSettings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempURL.path)

        self.engine = engine
        self.outputFile = audioFile
        self.currentFileURL = tempURL
        self.recordingStartDate = Date()
        self.isRecording = true

        let levelCallback = self.onLevel
        let writerQueue = self.queue

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            // Compute RMS level for live waveform UI
            let rms = Self.computeRMS(buffer: buffer)
            levelCallback(rms)

            let ratio = targetFormat.sampleRate / inputFormat.sampleRate
            let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
                return
            }

            var conversionError: NSError?
            var didProvideInput = false
            let status = converter.convert(to: converted, error: &conversionError) { _, outStatus in
                if didProvideInput {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                didProvideInput = true
                outStatus.pointee = .haveData
                return buffer
            }

            guard status != .error, conversionError == nil, converted.frameLength > 0 else {
                return
            }

            writerQueue.async { [weak self] in
                guard let self, self.isRecording, let file = self.outputFile else { return }
                try? file.write(from: converted)
            }
        }

        engine.prepare()
        try engine.start()
    }

    private func stopRecordingLocked(discard: Bool) -> (url: URL, duration: TimeInterval)? {
        guard isRecording else { return nil }
        isRecording = false

        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        outputFile = nil

        let duration = recordingStartDate.map { Date().timeIntervalSince($0) } ?? 0
        recordingStartDate = nil

        let url = currentFileURL
        currentFileURL = nil

        onLevel(0)

        guard let url else { return nil }
        if discard {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return (url, duration)
    }

    private static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }

        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameLength))
        // Scale human speech RMS (~0.01 - 0.15) into responsive 0..1 range
        let normalized = min(max((rms - 0.004) / 0.12, 0), 1)
        return normalized
    }
}
