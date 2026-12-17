# Canton Dictation

A lightweight, open-source, 100% local macOS voice dictation app (inspired by Wispr Flow) purpose-built for **Hong Kong Cantonese → Traditional Chinese**, accelerated natively on Apple Silicon via **MLX**.

Speak natural Hong Kong Cantonese—including everyday colloquialisms (`係`、`喺`、`嘅`、`咗`、`㗎`、`唔該晒`) and mixed Cantonese–English code-switching—and have accurate **Traditional Chinese** typed straight into whatever macOS app you are currently using.

---

## ⚠️ Disclaimer & Limitation of Liability

> **USE AT YOUR OWN RISK.**
>
> This project is an experimental, open-source utility provided strictly **"AS IS"** and **"AS AVAILABLE"**, without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose, accuracy, reliability, or non-infringement.
>
> **The author(s), maintainer(s), and contributor(s) are NOT responsible or liable for any problem, loss, or damage of any kind arising out of or in connection with the installation, modification, or use of this software**, including without limitation:
>
> - **Inaccurate or unintended transcriptions**, misheard words, or embarrassing/erroneous text automatically pasted into messages, emails, documents, terminals, or other applications;
> - **Clipboard or keyboard automation side effects** resulting from macOS Accessibility permissions (`Cmd+V` paste simulation, clipboard restoration, or global hotkey interception);
> - **System instability, compatibility issues, macOS permission changes, disk/memory usage, or data loss** on your computer;
> - **Third-party model weights, Python packages, or external downloads** fetched from Hugging Face or PyPI, which are governed by their own respective licenses and terms.
>
> You are solely responsible for reviewing all dictated text before sending, saving, or executing it—especially in sensitive environments such as messaging apps, email clients, financial/medical tools, or command-line terminals. By downloading, building, or running this software, you accept full responsibility for any consequences of its use.

---

## What This Project Does

- **Native macOS Menu Bar & Floating HUD App (Swift 6 + SwiftUI + AppKit):**
  - **Hold-to-Talk & Hands-Free Toggle:** Hold **Right Option (`⌥`)** anywhere on macOS to speak Cantonese and release to transcribe and auto-paste into your active cursor. Double-tap to lock hands-free recording; press **`Esc`** to cancel. (Also supports **Fn / Globe**, **Right Command**, or **Option + Space**.)
  - **Non-Activating Floating Pill:** Displays a live 16-bar microphone waveform at the bottom-center of your active screen without stealing window focus.
  - **Clipboard-Safe Auto-Paste:** Pastes transcribed text into any active app and restores your previous clipboard contents afterward (marking transient pastes with `org.nspasteboard.TransientType`).
- **Local Apple Silicon ASR Engine (MLX + Qwen3-ASR):**
  - Default model: **[`koelony/Qwen3-ASR-0.6B-Cantonese-HK`](https://huggingface.co/koelony/Qwen3-ASR-0.6B-Cantonese-HK)** (0.6B parameters, ~1.5 GB) via [`mlx-qwen3-asr`](https://github.com/moona3k/mlx-qwen3-asr).
  - Keeps a persistent local MLX worker warm in Apple Silicon unified memory for fast (< 1s) offline transcription.
  - Optional smaller quantized presets selectable in Settings (`mlx-community/Qwen3-ASR-0.6B-8bit` ~700 MB and `mlx-community/Qwen3-ASR-0.6B-4bit` ~450 MB).
  - **Cantonese-Aware HK Traditional Normalizer:** Uses OpenCC (`s2hk`) with Cantonese colloquial safeguards (e.g., preserves `喂` vs `餵貓` and `唔該晒` vs `曬太陽`) plus optional automatic spacing between Chinese and English.
  - **Custom Hotwords / Vocabulary:** Add personal names, Hong Kong places, or English technical terms in Settings to bias recognition accuracy.

---

## Privacy & Security Architecture

- **100% On-Device Inference:** After the one-time download of open-weight model files from Hugging Face, all speech recognition runs completely offline on your Apple Silicon GPU. No audio or transcripts are sent to any external server.
- **Ephemeral Audio Files:** Temporary 16 kHz mono WAV recordings are written to macOS's user-private temporary directory with `0600` permissions, deleted immediately after transcription or cancellation, and scrubbed on app startup if any stale files remain.
- **Local History Only:** Recent dictation history (up to 100 items) is stored locally in macOS `UserDefaults` and can be cleared at any time from the History tab.
- **Minimal Permissions:**
  - **Microphone:** Used strictly while you actively hold/toggle the dictation hotkey.
  - **Accessibility:** Used only to listen for your configured trigger key and simulate `Cmd+V` when auto-paste is enabled. No other keystrokes are recorded, logged, or stored.

---

## Requirements

- **Apple Silicon Mac** (M1 / M2 / M3 / M4, `arm64`)
- **macOS 14.0 (Sonoma)** or later
- For building from source:
  - Swift 6 (Xcode or Apple Command Line Tools)
  - [`uv`](https://docs.astral.sh/uv/) (used to bundle a self-contained Python 3.12 + MLX runtime)

---

## Build & Package DMG from Source

```bash
git clone https://github.com/AstraShared/canton-dictation.git
cd canton-dictation

chmod +x scripts/build_dmg.sh scripts/generate_icon.swift
./scripts/build_dmg.sh
```

This builds:
- `dist/Canton Dictation.app` — self-contained macOS app bundle (includes a relocatable Python 3.12 + MLX runtime)
- `dist/CantonDictation-1.0.0-arm64.dmg` — compressed drag-and-drop installer image

### Installing

1. Open `dist/CantonDictation-1.0.0-arm64.dmg` and drag **Canton Dictation** into **Applications**.
2. Launch **Canton Dictation** (for locally ad-hoc signed builds, right-click → **Open** on first launch if prompted by macOS Gatekeeper).
3. Grant **Microphone** and **Accessibility** permissions from the Overview tab.
4. Hold **Right Option (`⌥`)**, speak Cantonese, and release!

---

## Third-Party Models & Open-Source Attributions

This project builds upon great open-source software and open-weight models (each subject to its own license):

- **Qwen3-ASR-0.6B-Cantonese-HK** by Koelony (based on Qwen3-ASR by Alibaba) — Apache-2.0
- **Apple MLX** (`mlx`) — MIT License
- **mlx-qwen3-asr** — Apache-2.0 License
- **OpenCC (`opencc-python-reimplemented`)** — Apache-2.0 License

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for full details.
