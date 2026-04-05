# Ambient AI Companion

Ambient AI Companion is a foreground-only iPhone MVP that watches the scene through the camera, decides whether something looks useful, and speaks short prompts through AirPods or other iOS audio output.

The repo is still named `SilentVision`, but the current product direction and UI are centered on the ambient hands-free companion concept.

## What It Does

- Shows a live camera preview while the app is open
- Captures frames on an interval and analyzes them on-device
- Uses `Vision` for:
  - OCR / readable text detection
  - image classification
  - rectangle detection as a lightweight packaging / sign cue
- Infers a few useful scene types:
  - readable text
  - common objects
  - storefront-like context
  - place-like context
  - product / packaging-like context
- Uses Apple Foundation Models to turn vision results into:
  - a short spoken prompt
  - a richer follow-up response
  - a compact context line for the UI
- Speaks prompts through `AVSpeechSynthesizer`
- Supports a follow-up flow:
  - the app asks a short yes/no question
  - `yes` speaks a little more detail
  - `no` skips and keeps scanning
- Supports simple AirPods head-motion input when available:
  - nod = yes
  - shake = no
- Keeps manual debug buttons on screen as a fallback

## Architecture

- `SilentVision/SilentVisionApp.swift`
  - App entry point
- `SilentVision/ContentView.swift`
  - Single-screen SwiftUI UI
  - Live preview, status, last prompt, and debug yes/no controls
- `SilentVision/AppViewModel.swift`
  - Orchestration layer
  - Runs the analysis loop, cooldown logic, speaking flow, and follow-up state
- `SilentVision/CameraService.swift`
  - Camera permission
  - `AVCaptureSession` setup
  - Live preview and current frame capture
- `SilentVision/SceneAnalyzer.swift`
  - Vision OCR, classification, rectangle detection
  - Builds a `SceneInsight` with relevance and categories
- `SilentVision/PromptGenerator.swift`
  - Apple Foundation Models integration
  - Normalizes and validates model output before it is spoken
- `SilentVision/SpeechService.swift`
  - Text-to-speech
  - Audio session setup for Bluetooth / AirPods playback
  - Prefers the best installed Apple voice for the current locale
- `SilentVision/IntentInputService.swift`
  - Yes/no input abstraction
  - Manual debug input plus `CMHeadphoneMotionManager` implementation

## Apple Frameworks Used

- `SwiftUI`
- `AVFoundation`
- `Vision`
- `CoreMotion`
- `AVFAudio`
- `Foundation`
- `FoundationModels`

## Requirements

- Xcode with the iOS 26 SDK used by this project
- A physical iPhone for the real camera experience
- A device that supports Apple Foundation Models
- Supported AirPods or Beats hardware if you want head-motion yes/no input

The simulator can build the app, but it is not a realistic test environment for camera, on-device model availability, or headphone motion.

## How To Run

1. Open [SilentVision.xcodeproj](/Users/shadman/SilentVision/SilentVision.xcodeproj) in Xcode.
2. Select a physical iPhone as the run destination.
3. Build and run the app.
4. Grant camera access when prompted.
5. Grant motion access if you want hands-free yes/no input.
6. Keep the app in the foreground and point the camera outward.
7. Wear supported AirPods if you want nod / shake controls, or use the on-screen debug buttons.

## Current Behavior

- The app analyzes a frame every few seconds while the camera session is active.
- It does not try to narrate everything.
- A simple relevance threshold and cooldown window keep it quieter.
- If the scene looks useful, the app asks a short yes/no question.
- If you answer yes, it speaks one short follow-up.
- If the model skips a scene, the app quietly continues scanning.

## Privacy Notes

- Frames are analyzed in memory only
- No backend is used
- No auth is used
- No persistence is used
- No cloud OCR or cloud vision service is used

## Public API Limits

- This is foreground-only. iOS does not allow this app to keep using the camera continuously in the background.
- `AVSpeechSynthesizer` does not expose Siri voices. The app uses the best available public Apple voice instead.
- Headphone motion support depends on compatible hardware and system support.
- Scene understanding is heuristic. Storefront, place, and packaging hints come from OCR, classification labels, and simple visual cues rather than a custom trained model.
- Prompt generation is LLM-only. If Apple Foundation Models is unavailable or declines to produce a usable prompt, the app stays quiet and keeps scanning.

## Development Notes

- The project is intentionally small and MVP-shaped.
- There is no backend protocol layer because the current design is on-device only.
- The app should be treated as a foreground approximation of an ambient assistant, not a true background wearable assistant.

## Next Steps

- Add an in-app voice picker for installed Apple speech voices
- Tune nod and shake thresholds on real hardware
- Add a small freeze-frame thumbnail for the last analyzed scene
- Improve repetition filtering across similar nearby scenes
- Add richer OCR handling for signs, menus, prices, and product labels
