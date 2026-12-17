import Foundation
import SwiftUI

enum HotkeyOption: String, CaseIterable, Identifiable, Codable {
    case rightOption = "right_option"
    case fnGlobe = "fn_globe"
    case rightCommand = "right_command"
    case optionSpace = "option_space"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rightOption: return "Right Option (⌥)"
        case .fnGlobe: return "Fn / Globe (🌐)"
        case .rightCommand: return "Right Command (⌘)"
        case .optionSpace: return "Option + Space (⌥ Space)"
        }
    }

    var shortBadge: String {
        switch self {
        case .rightOption: return "Right ⌥"
        case .fnGlobe: return "Fn 🌐"
        case .rightCommand: return "Right ⌘"
        case .optionSpace: return "⌥ Space"
        }
    }

    var isHoldModifier: Bool {
        self != .optionSpace
    }

    var subtitle: String {
        switch self {
        case .rightOption:
            return "Recommended — zero macOS shortcut conflicts. Hold to talk, or double-tap for hands-free."
        case .fnGlobe:
            return "Classic Wispr Flow feel. Set macOS Keyboard › \"Press 🌐 key to\" › \"Do Nothing\" for best results."
        case .rightCommand:
            return "Hold Right ⌘ to talk, or double-tap for hands-free recording."
        case .optionSpace:
            return "Press ⌥ Space once to start recording, press again to stop and paste."
        }
    }
}

struct ASRModelOption: Identifiable, Hashable {
    let id: String
    let name: String
    let badge: String
    let sizeText: String
    let description: String

    static let presets: [ASRModelOption] = [
        ASRModelOption(
            id: "koelony/Qwen3-ASR-0.6B-Cantonese-HK",
            name: "Qwen3-ASR 0.6B · HK Cantonese",
            badge: "Recommended",
            sizeText: "~1.5 GB",
            description: "Fine-tuned specifically for Hong Kong Cantonese & English code-switching with native HK Traditional Chinese (係、喺、嘅、咗、㗎)."
        ),
        ASRModelOption(
            id: "mlx-community/Qwen3-ASR-0.6B-8bit",
            name: "Qwen3-ASR 0.6B · 8-bit MLX",
            badge: "Compact",
            sizeText: "~700 MB",
            description: "Quantized 8-bit multilingual Qwen3-ASR with low memory footprint + automatic HK Traditional conversion."
        ),
        ASRModelOption(
            id: "mlx-community/Qwen3-ASR-0.6B-4bit",
            name: "Qwen3-ASR 0.6B · 4-bit MLX",
            badge: "Ultra-Light",
            sizeText: "~450 MB",
            description: "Smallest footprint 4-bit model for ultra-low RAM usage + automatic HK Traditional conversion."
        )
    ]
}

enum EngineState: Equatable {
    case starting
    case loadingModel(String)
    case ready
    case error(String)

    var label: String {
        switch self {
        case .starting: return "Starting local MLX engine..."
        case .loadingModel: return "Loading Cantonese model..."
        case .ready: return "Ready · Local M1 MLX"
        case .error(let msg): return "Error: \(msg)"
        }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

enum DictationPhase: Equatable {
    case idle
    case listening(handsFree: Bool)
    case transcribing
    case completed(String)
    case notice(String)

    var isListening: Bool {
        if case .listening = self { return true }
        return false
    }
}

struct TranscriptItem: Identifiable, Codable, Equatable {
    let id: UUID
    let text: String
    let timestamp: Date
    let inferenceSeconds: Double
    let modelId: String

    init(id: UUID = UUID(), text: String, timestamp: Date = Date(), inferenceSeconds: Double, modelId: String) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
        self.inferenceSeconds = inferenceSeconds
        self.modelId = modelId
    }
}
