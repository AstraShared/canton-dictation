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
- **~2 GB free disk space** (~150 MB for the `.dmg` / bundled runtime + ~1.5 GB for the default HK Cantonese model weights)
- For compiling from source:
  - **Swift 6** via Apple Command Line Tools (`xcode-select --install`) — full Xcode is **not** required
  - **[`uv`](https://docs.astral.sh/uv/)** (used to bundle a self-contained, relocatable Python 3.12 + MLX runtime)

---

## 🤖 Guide for AI Coding Agents (Build, Verify & Guide Your User)

If you are an AI agent asked to build **Canton Dictation** from this repository and help your user install and use it, follow the steps below in order.

### Step 1: Check Prerequisites

Run a quick environment check on the user's Mac:

```bash
uname -m          # Must be arm64 (Apple Silicon)
sw_vers           # Must be macOS 14.0+
swift --version   # Must be Swift 6.0+ (Command Line Tools is sufficient)
which uv          # Must be installed
```

- If `swift` is missing, prompt the user to install Apple Command Line Tools: `xcode-select --install`.
- If `uv` is missing, install it with:
  ```bash
  curl -LsSf https://astral.sh/uv/install.sh | sh
  # or: brew install uv
  ```
- **Important:** Do **not** require full Xcode. The Swift app compiles with standard Command Line Tools, and MLX uses prebuilt Apple Silicon Metal wheels bundled inside Python.

### Step 2: Compile & Package the Standalone `.app` and `.dmg`

From the repository root, run the all-in-one build script:

```bash
chmod +x scripts/build_dmg.sh scripts/generate_icon.swift
./scripts/build_dmg.sh
```

What `./scripts/build_dmg.sh` does automatically:
1. Compiles the native macOS app in release mode (`swift build -c release`) from `Package.swift` and `Sources/CantonDictation/`.
2. Generates a native macOS `AppIcon.icns` via `scripts/generate_icon.swift` and `iconutil`.
3. Assembles `dist/Canton Dictation.app` with `Info.plist` and `worker/asr_worker.py`.
4. Downloads a relocatable standalone Python 3.12 (`uv python install 3.12 --managed-python`), copies it into `Contents/Resources/runtime/python/`, and installs `worker/requirements.txt` (`mlx-qwen3-asr` and `opencc-python-reimplemented`).
5. Trims unused stdlib test suites and caches, then verifies `mlx`, `mlx_qwen3_asr`, and `opencc` imports inside the bundled Python.
6. Ad-hoc signs all bundled native libraries and the `.app` bundle (`codesign --force --deep --sign -`).
7. Packages a compressed drag-and-drop installer at `dist/CantonDictation-1.0.0-arm64.dmg` (containing `Canton Dictation.app` and an `Applications` symlink).

> **Development-only build (no DMG):** If you only want to compile and run locally without packaging a `.dmg`:
> ```bash
> uv venv worker/.venv --python 3.12
> uv pip install --python worker/.venv/bin/python -r worker/requirements.txt
> swift build -c release
> swift run
> ```

### Step 3: Verify the Build (and Optionally Pre-Cache the Model)

Verify DMG integrity and the bundle signature:

```bash
hdiutil verify "dist/CantonDictation-1.0.0-arm64.dmg"
codesign --verify --deep --strict "dist/Canton Dictation.app"
```

*(Optional, recommended)* Pre-download and verify the default Cantonese model (`koelony/Qwen3-ASR-0.6B-Cantonese-HK`, ~1.5 GB) into `~/.cache/huggingface` so the app is ready immediately when the user launches it:

```bash
PYTHONHOME="dist/Canton Dictation.app/Contents/Resources/runtime/python" \
printf '{"cmd":"load","model":"koelony/Qwen3-ASR-0.6B-Cantonese-HK"}\n{"cmd":"quit"}\n' | \
"dist/Canton Dictation.app/Contents/Resources/runtime/python/bin/python3" -u \
"dist/Canton Dictation.app/Contents/Resources/worker/asr_worker.py"
```

### Step 4: Instruct Your User to Install & Use Canton Dictation

Once `dist/CantonDictation-1.0.0-arm64.dmg` is built, present these exact steps to your user (and optionally open the DMG for them with `open "dist/CantonDictation-1.0.0-arm64.dmg"`):

1. **Install the App:**
   - Open `dist/CantonDictation-1.0.0-arm64.dmg` and drag **Canton Dictation** into the **Applications** folder.
2. **First Launch (Gatekeeper):**
   - Open **Canton Dictation** from `/Applications`. Because it is locally ad-hoc signed rather than Apple-notarized, if macOS shows an unidentified developer warning, **right-click → Open** once.
3. **Grant macOS Permissions (in the Overview tab):**
   - Click **Grant Microphone** so the app can record voice locally.
   - Click **Open Accessibility** and toggle **Canton Dictation** ON in *System Settings → Privacy & Security → Accessibility* (required for global hotkeys and auto-pasting into other apps).
   - *Note:* If you later rebuild and reinstall the app, macOS may require toggling Canton Dictation OFF and back ON in Accessibility settings because the ad-hoc signature changed.
4. **Wait for Initial Model Load:**
   - If the model was not pre-cached in Step 3, the app will download `koelony/Qwen3-ASR-0.6B-Cantonese-HK` (~1.5 GB) once on first launch and display progress in the Overview card. Subsequent launches load in ~2 seconds and work 100% offline.
5. **How to Dictate Cantonese:**
   - **Hold `Right Option (⌥)`** anywhere (Notes, Slack, WhatsApp, Chrome, Cursor, Terminal, etc.), speak Hong Kong Cantonese (or mixed Cantonese + English), and **release** — Traditional Chinese text is transcribed and pasted directly at your cursor.
   - **Double-tap `Right Option (⌥)`** for hands-free continuous recording; tap once again to stop and paste.
   - Press **`Esc`** while recording to cancel without pasting.
   - Click the **waveform icon in the menu bar** anytime to view recent transcriptions, copy past results, or reopen **Settings & History**.
6. **Optional Customization (Settings Tab):**
   - **Trigger Key:** Switch between `Right Option (⌥)` (default), `Fn / Globe (🌐)` *(set macOS Keyboard → "Press 🌐 key to" → "Do Nothing" to avoid the emoji picker)*, `Right Command (⌘)`, or `Option + Space`.
   - **Model Size:** Switch to `mlx-community/Qwen3-ASR-0.6B-8bit` (~700 MB) or `4bit` (~450 MB) if you prefer a smaller memory footprint.
   - **Custom Vocabulary / Hotwords:** Add comma-separated names, HK places, or English jargon to improve recognition accuracy.
   - **Launch at Login:** Toggle on to start automatically in the menu bar.

---

## Project Structure

```text
canton-dictation/
├── Package.swift                                   # Swift 6 / macOS 14+ package manifest
├── Sources/CantonDictation/
│   ├── CantonDictationApp.swift                    # App entry point, menu bar status item, main window
│   ├── AppState.swift                              # Central state, settings persistence, dictation orchestration
│   ├── AudioRecorder.swift                         # AVAudioEngine 16 kHz mono WAV recorder + live RMS levels
│   ├── ASRBridge.swift                             # Persistent JSON-lines stdio bridge to local MLX worker
│   ├── HotkeyManager.swift                         # Global CGEventTap / NSEvent hotkey & double-tap detector
│   ├── TextInjector.swift                          # Auto-paste via NSPasteboard + CGEvent Cmd+V + clipboard restore
│   ├── PermissionsManager.swift                    # Microphone & Accessibility checks + System Settings links
│   ├── OverlayPanelController.swift                # Non-activating floating Wispr-Flow-style HUD NSPanel
│   ├── Models.swift                                # Hotkey, model preset, state, and transcript models
│   └── Views/                                      # SwiftUI views (OverlayPillView, MenuBarView, MainWindowView)
├── worker/
│   ├── asr_worker.py                               # Persistent MLX Qwen3-ASR worker + HK Traditional normalizer
│   └── requirements.txt                            # mlx-qwen3-asr, opencc-python-reimplemented
├── scripts/
│   ├── build_dmg.sh                                # End-to-end release build, Python+MLX bundler, signer & DMG packager
│   └── generate_icon.swift                         # Programmatic macOS AppIcon.icns generator
├── LICENSE                                         # MIT License
└── README.md
```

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
