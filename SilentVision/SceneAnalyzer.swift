//
//  SceneAnalyzer.swift
//  SilentVision
//

import Foundation
import Vision

enum SceneCategory: String, Sendable, CaseIterable {
    case text = "Text"
    case object = "Object"
    case storefront = "Storefront"
    case place = "Place"
    case product = "Product"
}

struct SceneInsight: Sendable {
    let recognizedText: String
    let detectedLabels: [String]
    let categories: [SceneCategory]
    let contextLine: String
    let relevanceScore: Double
    let sceneSignature: String

    var hasUsefulContent: Bool {
        !recognizedText.isEmpty || !detectedLabels.isEmpty
    }

    var visibleTextLine: String {
        recognizedText.isEmpty ? "No readable text in the latest scene." : recognizedText
    }

    var labelLine: String {
        detectedLabels.isEmpty ? "No strong object labels." : detectedLabels.joined(separator: " • ")
    }

    static let placeholder = SceneInsight(
        recognizedText: "",
        detectedLabels: [],
        categories: [],
        contextLine: "No scene analyzed yet.",
        relevanceScore: 0,
        sceneSignature: ""
    )
}

final class SceneAnalyzer {
    func analyze(frame: CapturedFrame) async -> SceneInsight {
        await Task.detached(priority: .userInitiated) {
            Self.performAnalysis(frame: frame)
        }.value
    }

    nonisolated private static func performAnalysis(frame: CapturedFrame) -> SceneInsight {
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.automaticallyDetectsLanguage = true
        textRequest.minimumTextHeight = 0.02

        let classificationRequest = VNClassifyImageRequest()
        let rectangleRequest = VNDetectRectanglesRequest()
        rectangleRequest.maximumObservations = 6
        rectangleRequest.minimumSize = 0.08

        let handler = VNImageRequestHandler(cgImage: frame.cgImage, orientation: frame.orientation, options: [:])

        do {
            try handler.perform([textRequest, classificationRequest, rectangleRequest])
        } catch {
            return SceneInsight(
                recognizedText: "",
                detectedLabels: [],
                categories: [],
                contextLine: "I couldn't extract much from this frame.",
                relevanceScore: 0,
                sceneSignature: ""
            )
        }

        let recognizedText = recognizedText(from: textRequest)
        let labels = classifiedLabels(from: classificationRequest)
        let rectangleCount = rectangleRequest.results?.count ?? 0
        let categories = inferredCategories(recognizedText: recognizedText, labels: labels.map(\.name), rectangleCount: rectangleCount)
        let score = relevanceScore(
            recognizedText: recognizedText,
            labels: labels,
            categories: categories,
            rectangleCount: rectangleCount
        )
        let contextLine = contextLine(
            recognizedText: recognizedText,
            labels: labels.map(\.name),
            categories: categories
        )

        let signatureParts = [
            recognizedText.lowercased(),
            labels.map { $0.name.lowercased() }.joined(separator: "|"),
            categories.map { $0.rawValue.lowercased() }.joined(separator: "|")
        ]

        return SceneInsight(
            recognizedText: recognizedText,
            detectedLabels: labels.map(\.name),
            categories: categories,
            contextLine: contextLine,
            relevanceScore: min(score, 1),
            sceneSignature: signatureParts.joined(separator: "::")
        )
    }

    nonisolated private static func recognizedText(from request: VNRecognizeTextRequest) -> String {
        let lines = (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return Array(lines.prefix(6)).joined(separator: "\n")
    }

    nonisolated private static func classifiedLabels(from request: VNClassifyImageRequest) -> [DetectedLabel] {
        var labels: [DetectedLabel] = []

        for observation in request.results ?? [] where observation.confidence >= 0.24 {
            let cleaned = cleanedIdentifier(observation.identifier)
            guard !cleaned.isEmpty else { continue }
            guard !labels.contains(where: { $0.name == cleaned }) else { continue }

            labels.append(DetectedLabel(name: cleaned, confidence: Double(observation.confidence)))

            if labels.count == 4 {
                break
            }
        }

        return labels
    }

    nonisolated private static func cleanedIdentifier(_ rawIdentifier: String) -> String {
        rawIdentifier
            .components(separatedBy: ",")
            .first?
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .capitalized ?? ""
    }

    nonisolated private static func inferredCategories(
        recognizedText: String,
        labels: [String],
        rectangleCount: Int
    ) -> [SceneCategory] {
        let loweredText = recognizedText.lowercased()
        let loweredLabels = labels.map { $0.lowercased() }

        let storefrontKeywords = [
            "cafe", "coffee", "bakery", "market", "pharmacy", "restaurant",
            "open", "hours", "menu", "deli", "salon", "barber", "shop", "store"
        ]
        let productKeywords = [
            "bottle", "box", "bag", "can", "carton", "package",
            "packet", "label", "jar", "tin", "soap", "snack", "beverage"
        ]
        let placeKeywords = [
            "building", "street", "restaurant", "library", "church",
            "school", "park", "bridge", "awning", "sign"
        ]

        var categories: [SceneCategory] = []

        if !recognizedText.isEmpty {
            categories.append(.text)
        }

        if !labels.isEmpty {
            categories.append(.object)
        }

        if containsKeyword(from: storefrontKeywords, in: loweredText, or: loweredLabels) || looksLikeStoreHours(loweredText) {
            categories.append(.storefront)
        }

        if containsKeyword(from: productKeywords, in: loweredText, or: loweredLabels) || (rectangleCount >= 2 && !recognizedText.isEmpty) {
            categories.append(.product)
        }

        if containsKeyword(from: placeKeywords, in: loweredText, or: loweredLabels) {
            categories.append(.place)
        }

        var uniqueCategories: [SceneCategory] = []
        for category in categories where !uniqueCategories.contains(category) {
            uniqueCategories.append(category)
        }

        return uniqueCategories
    }

    nonisolated private static func relevanceScore(
        recognizedText: String,
        labels: [DetectedLabel],
        categories: [SceneCategory],
        rectangleCount: Int
    ) -> Double {
        var score = 0.0

        if !recognizedText.isEmpty {
            score += 0.35
            score += min(Double(recognizedText.count) / 200.0, 0.18)
        }

        if categories.contains(.storefront) {
            score += 0.22
        }

        if categories.contains(.product) {
            score += 0.2
        }

        if categories.contains(.place) {
            score += 0.16
        }

        if categories.contains(.object) {
            score += 0.08
        }

        if rectangleCount >= 2 {
            score += 0.08
        }

        if let topConfidence = labels.first?.confidence {
            score += min(topConfidence * 0.18, 0.18)
        }

        return score
    }

    nonisolated private static func contextLine(
        recognizedText: String,
        labels: [String],
        categories: [SceneCategory]
    ) -> String {
        if categories.contains(.storefront) && !recognizedText.isEmpty {
            return "Possible storefront signage with readable text."
        }

        if categories.contains(.product) && !recognizedText.isEmpty {
            return "Possible product packaging with text."
        }

        if categories.contains(.product) {
            return "Possible product or packaging nearby."
        }

        if categories.contains(.place) {
            return "Place-like context nearby."
        }

        if !recognizedText.isEmpty {
            return "Readable text detected nearby."
        }

        if let firstLabel = labels.first {
            return "Likely seeing \(firstLabel.lowercased())."
        }

        return "No strong context yet."
    }

    nonisolated private static func looksLikeStoreHours(_ text: String) -> Bool {
        let markers = ["mon", "tue", "wed", "thu", "fri", "sat", "sun", "am", "pm", "hours"]
        return markers.contains(where: text.contains)
    }

    nonisolated private static func containsKeyword(from keywords: [String], in text: String, or labels: [String]) -> Bool {
        keywords.contains { keyword in
            text.contains(keyword) || labels.contains(where: { $0.contains(keyword) })
        }
    }
}

private struct DetectedLabel: Sendable {
    let name: String
    let confidence: Double
}
