# SmolMaxxIpad

**Run local AI models on your iPad Air M2 — weights stay on disk, only active pages in RAM.**

A native iOS/iPadOS app (SwiftUI + llama.cpp) that runs large language models locally on iPad with disk-backed model loading. Designed to run inside **LiveContainer** via **AltStore**, using the **Get More RAM** entitlement to raise the memory limit.

## What it does

- Loads `.gguf` models from the app's Documents/Models folder
- **mmap-backed weights**: model data stays on disk; only the pages actively used by inference are faulted into RAM
- Runs fully locally — no server, no network required after download
- Chat interface with system prompt, temperature, max tokens control
- Import custom `.gguf` files from Files app / AirDrop / any file picker
- Delete/unload models from the app

## Requirements

- iPad Air M2 (or any iOS 16+ device)
- **AltStore 2.2.1+** installed
- **LiveContainer** sideloaded via AltStore
- **Get More RAM** app installed and used to give LiveContainer the `com.apple.developer.kernel.increased-memory-limit` entitlement
- iOS 16.0+

## Install steps

1. Sideload LiveContainer via AltStore (see [LiveContainer Installation](https://livecontainer.github.io/docs/installation))
2. Open LiveContainer Settings → **Import Certificate from AltStore/SideStore**
3. Run **JIT-Less Mode Diagnose** until it passes
4. Use **Get More RAM** to add the increased-memory-limit entitlement to LiveContainer's App ID, then reinstall LiveContainer
5. Import the unsigned `SmolMaxxIpad.ipa` from this repo's Actions artifacts into LiveContainer
6. Open the app inside LiveContainer, import your `.gguf` models

## Custom models

Put your own `.gguf` files in the app's Models folder (import via the app's file picker). Any GGUF-format model compatible with llama.cpp works — quantized Q4/Q5/Q8 recommended for iPad.

## Build yourself

This repo builds unsigned IPAs via GitHub Actions on macOS runners — no Mac needed.

```bash
# Fork this repo, then run the workflow manually from Actions tab
# or push a commit to trigger it
```

See `.github/workflows/build-ipa.yml`.

## Credits

- llama.cpp: https://github.com/ggml-org/llama.cpp
- smolmaxxing (inspiration): https://github.com/hyperionaidev/smolmaxxing
- LiveContainer: https://github.com/LiveContainer/LiveContainer