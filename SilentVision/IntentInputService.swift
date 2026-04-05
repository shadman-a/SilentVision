//
//  IntentInputService.swift
//  SilentVision
//

import Combine
import CoreMotion
import Foundation

enum IntentAction: String, Sendable {
    case yes
    case no
}

protocol IntentInputService: AnyObject {
    var intentPublisher: AnyPublisher<IntentAction, Never> { get }
    var displayName: String { get }
    var isHandsFreeReady: Bool { get }
    var statusPublisher: AnyPublisher<IntentInputStatus, Never> { get }

    func start()
    func stop()
    func sendDebug(_ action: IntentAction)
}

struct IntentInputStatus: Sendable {
    let displayName: String
    let isHandsFreeReady: Bool

    static let manualFallback = IntentInputStatus(
        displayName: "Manual buttons fallback",
        isHandsFreeReady: false
    )

    static let headphoneMotion = IntentInputStatus(
        displayName: "AirPods head motion ready",
        isHandsFreeReady: true
    )
}

final class HeadphoneMotionIntentInputService: NSObject, IntentInputService {
    private let subject = PassthroughSubject<IntentAction, Never>()
    private let statusSubject = CurrentValueSubject<IntentInputStatus, Never>(.manualFallback)
    private let motionManager = CMHeadphoneMotionManager()
    private let motionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "cc.shadman.SilentVision.intentInput"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
        return queue
    }()

    private let yesThreshold = 0.32
    private let noThreshold = 0.36
    private let releaseThreshold = 0.12
    private let debounceInterval = 1.0

    private var baselinePitch = 0.0
    private var baselineYaw = 0.0
    private var hasBaseline = false
    private var isArmed = true
    private var lastTriggerDate = Date.distantPast
    private var isStarted = false

    var intentPublisher: AnyPublisher<IntentAction, Never> {
        subject.eraseToAnyPublisher()
    }

    var statusPublisher: AnyPublisher<IntentInputStatus, Never> {
        statusSubject.eraseToAnyPublisher()
    }

    var displayName: String {
        statusSubject.value.displayName
    }

    var isHandsFreeReady: Bool {
        statusSubject.value.isHandsFreeReady
    }

    override init() {
        super.init()
        motionManager.delegate = self
        updateStatus()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        updateStatus()
        motionManager.startConnectionStatusUpdates()

        guard motionManager.isDeviceMotionAvailable else { return }

        motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.handle(motion)
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        motionManager.stopDeviceMotionUpdates()
        motionManager.stopConnectionStatusUpdates()
        resetGestureState()
        updateStatus(isReady: false)
    }

    func sendDebug(_ action: IntentAction) {
        subject.send(action)
    }

    private func handle(_ motion: CMDeviceMotion) {
        let pitch = motion.attitude.pitch
        let yaw = motion.attitude.yaw
        let now = Date()

        if !hasBaseline {
            baselinePitch = pitch
            baselineYaw = yaw
            hasBaseline = true
            return
        }

        if isArmed {
            baselinePitch = (baselinePitch * 0.92) + (pitch * 0.08)
            baselineYaw = (baselineYaw * 0.92) + (yaw * 0.08)
        }

        let pitchDelta = pitch - baselinePitch
        let yawDelta = yaw - baselineYaw
        let isDebounced = now.timeIntervalSince(lastTriggerDate) >= debounceInterval

        if isArmed && isDebounced {
            if abs(pitchDelta) >= yesThreshold && abs(pitchDelta) > abs(yawDelta) + 0.08 {
                emit(.yes, at: now)
            } else if abs(yawDelta) >= noThreshold && abs(yawDelta) > abs(pitchDelta) + 0.08 {
                emit(.no, at: now)
            }
        } else if !isArmed && abs(pitchDelta) < releaseThreshold && abs(yawDelta) < releaseThreshold {
            isArmed = true
        }
    }

    private func emit(_ action: IntentAction, at date: Date) {
        lastTriggerDate = date
        isArmed = false
        subject.send(action)
    }

    private func resetGestureState() {
        baselinePitch = 0
        baselineYaw = 0
        hasBaseline = false
        isArmed = true
        lastTriggerDate = .distantPast
    }

    private func updateStatus(isReady: Bool? = nil) {
        let ready = isReady ?? motionManager.isDeviceMotionAvailable
        statusSubject.send(ready ? .headphoneMotion : .manualFallback)
    }
}

extension HeadphoneMotionIntentInputService: CMHeadphoneMotionManagerDelegate {
    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        resetGestureState()
        updateStatus(isReady: true)
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        resetGestureState()
        updateStatus(isReady: false)
    }
}
