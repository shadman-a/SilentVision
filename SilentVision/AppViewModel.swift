//
//  AppViewModel.swift
//  SilentVision
//

import AVFoundation
import Combine
import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published private(set) var statusText = "Preparing camera..."
    @Published private(set) var currentContext = "No scene analyzed yet."
    @Published private(set) var visibleText = "No readable text in the latest scene."
    @Published private(set) var lastPromptSpoken = "Nothing spoken yet."
    @Published private(set) var lastDetailSpoken = ""
    @Published private(set) var isListening = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var isHandsFreeReady = false
    @Published private(set) var inputModeDescription = "Manual buttons fallback"
    @Published private(set) var awaitingFollowUp = false
    @Published private(set) var cameraOverlayText: String? = "Camera permission is required."

    var session: AVCaptureSession {
        cameraService.session
    }

    private let cameraService: CameraService
    private let sceneAnalyzer: SceneAnalyzer
    private let promptGenerator: PromptGenerator
    private let speechService: SpeechService
    private let intentInputService: any IntentInputService

    private var subscriptions = Set<AnyCancellable>()
    private var analysisTask: Task<Void, Never>?
    private var activePrompt = PromptBundle.empty
    private var hasStarted = false
    private var lastSpokenSceneSignature = ""
    private var lastSpokenDate = Date.distantPast

    private let analysisInterval: TimeInterval = 6
    private let calmDownWindow: TimeInterval = 20
    private let minimumRelevance: Double = 0.45

    convenience init() {
        self.init(
            cameraService: CameraService(),
            sceneAnalyzer: SceneAnalyzer(),
            promptGenerator: PromptGenerator(),
            speechService: SpeechService(),
            intentInputService: HeadphoneMotionIntentInputService()
        )
    }

    init(
        cameraService: CameraService,
        sceneAnalyzer: SceneAnalyzer,
        promptGenerator: PromptGenerator,
        speechService: SpeechService,
        intentInputService: any IntentInputService
    ) {
        self.cameraService = cameraService
        self.sceneAnalyzer = sceneAnalyzer
        self.promptGenerator = promptGenerator
        self.speechService = speechService
        self.intentInputService = intentInputService
        self.inputModeDescription = intentInputService.displayName
        self.isHandsFreeReady = intentInputService.isHandsFreeReady

        bindServices()
    }

    func start() async {
        guard !hasStarted else {
            await resume()
            return
        }

        hasStarted = true
        intentInputService.start()
        await cameraService.prepare()
        refreshState()
        startAnalysisLoop()
    }

    func resume() async {
        intentInputService.start()
        await cameraService.prepare()
        refreshState()
        startAnalysisLoop()
    }

    func pause() {
        analysisTask?.cancel()
        analysisTask = nil
        speechService.stop()
        cameraService.stop()
        isListening = false
        refreshState()
    }

    func stop() {
        analysisTask?.cancel()
        analysisTask = nil
        speechService.stop()
        cameraService.stop()
        intentInputService.stop()
        isListening = false
        hasStarted = false
        refreshState()
    }

    func sendDebugIntent(_ action: IntentAction) {
        intentInputService.sendDebug(action)
    }

    private func bindServices() {
        cameraService.$authorizationStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshState()
            }
            .store(in: &subscriptions)

        cameraService.$isReady
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshState()
            }
            .store(in: &subscriptions)

        cameraService.$errorMessage
            .receive(on: RunLoop.main)
            .sink { [weak self] errorMessage in
                guard let self else { return }
                if let errorMessage {
                    self.statusText = errorMessage
                }
                self.refreshState()
            }
            .store(in: &subscriptions)

        speechService.$isSpeaking
            .receive(on: RunLoop.main)
            .sink { [weak self] isSpeaking in
                self?.isSpeaking = isSpeaking
                self?.refreshState()
            }
            .store(in: &subscriptions)

        intentInputService.intentPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] action in
                self?.handleIntent(action)
            }
            .store(in: &subscriptions)

        intentInputService.statusPublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                self?.inputModeDescription = status.displayName
                self?.isHandsFreeReady = status.isHandsFreeReady
            }
            .store(in: &subscriptions)
    }

    private func startAnalysisLoop() {
        guard analysisTask == nil else { return }

        analysisTask = Task { [weak self] in
            guard let self else { return }

            while !Task.isCancelled {
                await self.analyzeCurrentFrameIfNeeded()
                try? await Task.sleep(nanoseconds: UInt64(self.analysisInterval * 1_000_000_000))
            }
        }
    }

    private func analyzeCurrentFrameIfNeeded() async {
        guard cameraService.authorizationStatus == .authorized else {
            refreshState()
            return
        }

        guard cameraService.isReady else {
            refreshState()
            return
        }

        guard !awaitingFollowUp else {
            statusText = "Waiting for a yes or no response."
            return
        }

        guard !isSpeaking else { return }

        do {
            let frame = try cameraService.captureFrame()
            let insight = await sceneAnalyzer.analyze(frame: frame)

            currentContext = insight.contextLine
            visibleText = insight.visibleTextLine

            guard shouldMention(insight) else {
                statusText = insight.hasUsefulContent ? "Watching quietly for a better moment." : "Scanning the scene."
                return
            }

            switch promptGenerator.availability() {
            case .ready:
                break
            case .unavailable(let message):
                statusText = message
                return
            }

            statusText = "Preparing a short prompt..."
            let prompt = await promptGenerator.generatePrompt(for: insight)

            guard !prompt.spokenPrompt.isEmpty else {
                statusText = "The on-device model skipped this scene. Scanning again."
                return
            }

            activePrompt = prompt
            awaitingFollowUp = true
            lastSpokenSceneSignature = insight.sceneSignature
            lastSpokenDate = Date()
            currentContext = prompt.contextLine
            lastPromptSpoken = prompt.spokenPrompt
            lastDetailSpoken = ""
            statusText = "Speaking a prompt."
            speechService.speak(prompt.spokenPrompt)
        } catch CameraService.CameraError.noFrameAvailable {
            statusText = "Warming up the camera preview..."
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func shouldMention(_ insight: SceneInsight) -> Bool {
        guard insight.hasUsefulContent else { return false }
        guard insight.relevanceScore >= minimumRelevance else { return false }

        let now = Date()
        if now.timeIntervalSince(lastSpokenDate) < calmDownWindow {
            if insight.sceneSignature == lastSpokenSceneSignature {
                return false
            }

            if insight.relevanceScore < 0.72 {
                return false
            }
        }

        if insight.sceneSignature == lastSpokenSceneSignature && now.timeIntervalSince(lastSpokenDate) < calmDownWindow {
            return false
        }

        return true
    }

    private func handleIntent(_ action: IntentAction) {
        guard awaitingFollowUp else { return }

        awaitingFollowUp = false

        switch action {
        case .yes:
            let detail = activePrompt.detailResponse.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !detail.isEmpty else {
                statusText = "There was not much more to add."
                return
            }

            lastDetailSpoken = detail
            statusText = "Sharing a little more."
            speechService.speak(detail)

        case .no:
            speechService.stop()
            statusText = "Okay, moving on."
        }
    }

    private func refreshState() {
        isListening = cameraService.authorizationStatus == .authorized && cameraService.isReady

        if let errorMessage = cameraService.errorMessage, !errorMessage.isEmpty {
            cameraOverlayText = errorMessage
            return
        }

        switch cameraService.authorizationStatus {
        case .authorized:
            cameraOverlayText = cameraService.isReady ? nil : "Starting camera..."

            if isSpeaking {
                statusText = "Speaking through audio output."
            } else if awaitingFollowUp {
                statusText = "Waiting for a yes or no response."
            } else if cameraService.isReady {
                statusText = "Scanning the scene."
            } else {
                statusText = "Starting camera..."
            }

        case .denied:
            cameraOverlayText = "Camera access is off. Enable it in Settings to use Ambient AI Companion."
            statusText = "Camera access is required."

        case .restricted:
            cameraOverlayText = "Camera access is restricted on this device."
            statusText = "Camera access is restricted."

        case .notDetermined:
            cameraOverlayText = "Camera permission is required to begin."
            statusText = "Waiting for camera permission."

        @unknown default:
            cameraOverlayText = "Camera status is unavailable."
            statusText = "Camera status is unavailable."
        }
    }
}
