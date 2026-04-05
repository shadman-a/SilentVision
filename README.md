# Ambient AI Companion MVP

This MVP is a foreground-active iPhone app that uses the camera to watch the scene, decides whether anything is worth mentioning, and speaks short prompts through iOS text to speech. The intended audio path is AirPods or any connected Bluetooth audio device.

## What The MVP Does

- Shows a live camera preview
- Captures frames on an interval while the app is active
- Uses `Vision` for OCR, image classification, and lightweight rectangle detection
- Detects a few useful context types:
  - readable text
  - common objects
  - storefront or place-like hints
  - product or packaging-like hints
- Applies simple relevance and cooldown heuristics so it does not narrate constantly
- Speaks short prompts such as “There’s readable text nearby. Want me to read it?”
- Supports a follow-up mode with yes or no responses
- Uses `CMHeadphoneMotionManager` for simple AirPods head-gesture input when available:
  - nod = yes
  - shake = no
- Keeps manual debug buttons as a fallback through the same `IntentInputService` abstraction

## Architecture

- `CameraService`: manages camera permission, live preview, and current frame capture
- `SceneAnalyzer`: runs Vision requests and turns results into a lightweight scene insight
- `PromptGenerator`: creates short spoken prompts and richer follow-up responses using Apple Foundation Models only
- `SpeechService`: handles text to speech and Bluetooth-friendly audio session setup
- `IntentInputService`: yes or no input abstraction used by both headphone motion and manual debug buttons
- `AppViewModel`: orchestrates the capture loop, relevance filtering, cooldowns, speaking, and follow-up flow
- `ContentView`: minimal iPhone-first UI with preview, state, and debug controls

## Apple Frameworks Used

- `SwiftUI`
- `AVFoundation`
- `Vision`
- `CoreMotion`
- `AVFAudio`
- `Foundation`
- `FoundationModels`

## What Is Stubbed Or Deliberately Simple

- The MVP stays foreground-active only. iOS does not permit true continuous background camera use for this app shape.
- Headphone motion is intentionally simple. The v1 gesture detection uses threshold and debounce logic instead of a richer calibration flow.
- Storefront, place, and packaging detection are heuristic. They are inferred from OCR, classification labels, and simple shape cues rather than a custom trained model.
- Prompt generation is LLM-only. If Apple Foundation Models is unavailable or does not return a usable answer, the app does not speak a prompt.
- Frames are analyzed in memory only. No persistence or backend is used.

## How To Run

1. Open `/Users/shadman/SilentVision/SilentVision.xcodeproj` in Xcode.
2. Run on a physical iPhone for the real camera experience.
3. Grant camera access.
4. Run on hardware that supports Apple Foundation Models.
5. Connect supported AirPods or Beats headphones if you want head-gesture yes or no input.
6. Grant motion permission if the system asks for it.
7. Keep the app open and pointed outward. You can nod yes or shake no when motion is available, or use the debug buttons as fallback.
