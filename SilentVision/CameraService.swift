//
//  CameraService.swift
//  SilentVision
//

import AVFoundation
import Combine
import CoreGraphics
import CoreImage
import ImageIO
import SwiftUI
import UIKit

struct CapturedFrame: @unchecked Sendable {
    let cgImage: CGImage
    let orientation: CGImagePropertyOrientation
}

final class CameraService: NSObject, ObservableObject {
    enum CameraError: LocalizedError {
        case unavailable
        case notAuthorized
        case noFrameAvailable
        case captureFailed

        var errorDescription: String? {
            switch self {
            case .unavailable:
                return "The camera could not be configured on this device."
            case .notAuthorized:
                return "Camera access is required to analyze the scene."
            case .noFrameAvailable:
                return "The camera is still warming up."
            case .captureFailed:
                return "The app couldn't capture a usable frame."
            }
        }
    }

    @Published private(set) var authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isReady = false
    @Published private(set) var errorMessage: String?

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "cc.shadman.SilentVision.camera")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let ciContext = CIContext()

    private var latestPixelBuffer: CVPixelBuffer?
    private var didConfigureSession = false

    func prepare() async {
        do {
            let granted = await requestCameraAccessIfNeeded()

            await MainActor.run {
                authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
            }

            guard granted else { return }

            try await configureSessionIfNeeded()
            startRunningIfNeeded()
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
            }
        }
    }

    func stop() {
        sessionQueue.async { [session] in
            guard session.isRunning else { return }
            session.stopRunning()
        }

        DispatchQueue.main.async {
            self.isReady = false
        }
    }

    func captureFrame() throws -> CapturedFrame {
        guard authorizationStatus == .authorized else {
            throw CameraError.notAuthorized
        }

        guard let latestPixelBuffer else {
            throw CameraError.noFrameAvailable
        }

        let ciImage = CIImage(cvPixelBuffer: latestPixelBuffer)

        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            throw CameraError.captureFailed
        }

        return CapturedFrame(cgImage: cgImage, orientation: .up)
    }

    private func requestCameraAccessIfNeeded() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    continuation.resume(returning: granted)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func configureSessionIfNeeded() async throws {
        guard !didConfigureSession else { return }

        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async {
                do {
                    try self.configureSession()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func configureSession() throws {
        guard !didConfigureSession else { return }

        session.beginConfiguration()
        session.sessionPreset = .high

        defer {
            session.commitConfiguration()
        }

        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraError.unavailable
        }

        let input = try AVCaptureDeviceInput(device: camera)

        guard session.canAddInput(input) else {
            throw CameraError.unavailable
        }

        session.addInput(input)

        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: .main)

        guard session.canAddOutput(videoOutput) else {
            throw CameraError.unavailable
        }

        session.addOutput(videoOutput)

        if let connection = videoOutput.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }

        didConfigureSession = true
    }

    private func startRunningIfNeeded() {
        sessionQueue.async { [session] in
            guard !session.isRunning else {
                DispatchQueue.main.async {
                    self.isReady = true
                }
                return
            }

            session.startRunning()

            DispatchQueue.main.async {
                self.isReady = session.isRunning
            }
        }
    }
}

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        latestPixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = session

        if let connection = view.previewLayer.connection, connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }

        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.previewLayer.session = session

        if let connection = uiView.previewLayer.connection, connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}
