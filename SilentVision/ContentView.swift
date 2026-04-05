//
//  ContentView.swift
//  SilentVision
//
//  Created by Shadman Ahmed on 3/19/26.
//

import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = AppViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                cameraSection

                VStack(alignment: .leading, spacing: 10) {
                    Text("Ambient AI Companion")
                        .font(.title2.weight(.semibold))

                    Text("Foreground-only MVP. The app watches quietly, speaks short prompts, and waits for a simple yes or no.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    StatusBadge(title: "Listening", isActive: viewModel.isListening)
                    StatusBadge(title: "Speaking", isActive: viewModel.isSpeaking)
                    Text(viewModel.inputModeDescription)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .secondarySystemBackground))
                        .clipShape(Capsule())
                }

                DetailCard(title: "Status", bodyText: viewModel.statusText)
                DetailCard(title: "Current Detected Context", bodyText: viewModel.currentContext)
                DetailCard(title: "Visible Text", bodyText: viewModel.visibleText)
                DetailCard(title: "Last Prompt Spoken", bodyText: viewModel.lastPromptSpoken)

                if !viewModel.lastDetailSpoken.isEmpty {
                    DetailCard(title: "Last Follow-up", bodyText: viewModel.lastDetailSpoken)
                }

                HStack(spacing: 12) {
                    Button("Yes") {
                        viewModel.sendDebugIntent(.yes)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .disabled(!viewModel.awaitingFollowUp)

                    Button("No") {
                        viewModel.sendDebugIntent(.no)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .disabled(!viewModel.awaitingFollowUp)
                }

                Text(viewModel.isHandsFreeReady
                    ? "AirPods head motion is active. Nod yes or shake no. The buttons remain as a backup."
                    : "Headphone motion is unavailable right now, so the manual buttons stay enabled as a fallback."
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task {
            await viewModel.start()
        }
        .onDisappear {
            viewModel.stop()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                Task {
                    await viewModel.resume()
                }
            case .inactive, .background:
                viewModel.pause()
            @unknown default:
                break
            }
        }
    }

    private var cameraSection: some View {
        ZStack(alignment: .bottomLeading) {
            CameraPreview(session: viewModel.session)
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
                }

            if let overlay = viewModel.cameraOverlayText {
                LinearGradient(
                    colors: [.black.opacity(0.68), .black.opacity(0.15)],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                Text(overlay)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(16)
            }
        }
    }
}

private struct StatusBadge: View {
    let title: String
    let isActive: Bool

    var body: some View {
        Label {
            Text(title)
                .font(.caption.weight(.medium))
        } icon: {
            Circle()
                .fill(isActive ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(Capsule())
    }
}

private struct DetailCard: View {
    let title: String
    let bodyText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)

            Text(bodyText)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

#Preview {
    ContentView()
}
