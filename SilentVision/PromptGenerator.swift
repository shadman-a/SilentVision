//
//  PromptGenerator.swift
//  SilentVision
//

import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

struct PromptBundle: Sendable {
    let contextLine: String
    let spokenPrompt: String
    let detailResponse: String

    static let empty = PromptBundle(contextLine: "", spokenPrompt: "", detailResponse: "")
}

enum PromptGeneratorAvailability: Sendable {
    case ready
    case unavailable(String)
}

final class PromptGenerator {
    func availability() -> PromptGeneratorAvailability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return FoundationPromptAdapter.canUseModel
                ? .ready
                : .unavailable("Apple Foundation Models is unavailable on this device, so prompt generation is off.")
        }

        return .unavailable("This build needs iOS 26 or later for Apple Foundation Models.")
        #else
        return .unavailable("This build does not include the Apple Foundation Models framework.")
        #endif
    }

    func generatePrompt(for insight: SceneInsight) async -> PromptBundle {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), FoundationPromptAdapter.canUseModel {
            for strategy in FoundationPromptAdapter.GenerationStrategy.allCases {
                do {
                    let generated = try await FoundationPromptAdapter.generatePrompt(for: insight, strategy: strategy)
                    let prompt = normalized(generated)

                    if !prompt.spokenPrompt.isEmpty {
                        return prompt
                    }
                } catch {
                    continue
                }
            }
        }
        #endif

        return .empty
    }

    private func normalized(_ result: PromptBundle) -> PromptBundle {
        let contextLine = cleanedSentence(result.contextLine, removingPrefixes: ["context", "context line"])
        let spokenPrompt = cleanedQuestion(result.spokenPrompt, removingPrefixes: ["prompt", "spoken prompt", "question"])
        let detailResponse = cleanedSentence(result.detailResponse, removingPrefixes: ["detail", "detail response", "response"])

        guard isUsableContextLine(contextLine),
              isUsableQuestion(spokenPrompt),
              isUsableDetailResponse(detailResponse) else {
            return .empty
        }

        return PromptBundle(
            contextLine: contextLine,
            spokenPrompt: spokenPrompt,
            detailResponse: detailResponse
        )
    }

    private func cleanedSentence(_ text: String, removingPrefixes prefixes: [String] = []) -> String {
        let withoutQuotes = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let stripped = stripPrefix(from: withoutQuotes, prefixes: prefixes)

        return stripped
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanedQuestion(_ text: String, removingPrefixes prefixes: [String] = []) -> String {
        let cleaned = cleanedSentence(text, removingPrefixes: prefixes)
        guard !cleaned.isEmpty else { return "" }

        if cleaned.hasSuffix("?") {
            return cleaned
        }

        return "\(cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ".!")))?"
    }

    private func stripPrefix(from text: String, prefixes: [String]) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()

        for prefix in prefixes {
            if lowered.hasPrefix("\(prefix):") {
                return String(trimmed.dropFirst(prefix.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        return trimmed
    }

    private func isUsableContextLine(_ text: String) -> Bool {
        isUsableSentence(text, minimumWords: 3, minimumCharacters: 12, shouldBeQuestion: false)
    }

    private func isUsableQuestion(_ text: String) -> Bool {
        isUsableSentence(text, minimumWords: 2, minimumCharacters: 10, shouldBeQuestion: true)
    }

    private func isUsableDetailResponse(_ text: String) -> Bool {
        isUsableSentence(text, minimumWords: 4, minimumCharacters: 18, shouldBeQuestion: false)
    }

    private func isUsableSentence(
        _ text: String,
        minimumWords: Int,
        minimumCharacters: Int,
        shouldBeQuestion: Bool
    ) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard cleaned.count >= minimumCharacters else { return false }
        guard !looksLikePlaceholder(cleaned) else { return false }
        guard !containsFieldEcho(cleaned) else { return false }

        let words = cleaned
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        guard words.count >= minimumWords else { return false }

        if shouldBeQuestion {
            return cleaned.hasSuffix("?")
        }

        return !cleaned.hasSuffix("?")
    }

    private func containsFieldEcho(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let echoedFields = [
            "recognized text",
            "detected labels",
            "categories",
            "context line",
            "spoken prompt",
            "detail response"
        ]

        return echoedFields.contains(where: lowered.contains)
    }

    private func looksLikePlaceholder(_ text: String) -> Bool {
        let normalized = text
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let blockedValues: Set<String> = [
            "question",
            "response",
            "prompt",
            "context",
            "detail",
            "summary",
            "none",
            "recognize",
            "recognized",
            "read",
            "read text",
            "labels",
            "objects"
        ]

        return blockedValues.contains(normalized) || normalized.count < 6
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
private enum FoundationPromptAdapter {
    enum GenerationStrategy: CaseIterable {
        case taggedLines
        case structured
    }

    static var canUseModel: Bool {
        let model = SystemLanguageModel(useCase: .general)
        return model.isAvailable && model.supportsLocale()
    }

    static func generatePrompt(for insight: SceneInsight, strategy: GenerationStrategy) async throws -> PromptBundle {
        switch strategy {
        case .taggedLines:
            return try await generateTaggedPrompt(for: insight)
        case .structured:
            return try await generateStructuredPrompt(for: insight)
        }
    }

    private static func generateTaggedPrompt(for insight: SceneInsight) async throws -> PromptBundle {
        let model = SystemLanguageModel(useCase: .general)
        let session = LanguageModelSession(model: model) {
            """
            You write short spoken lines for an ambient iPhone assistant.
            Use only the vision facts that are provided.
            Keep the tone calm, useful, and natural.
            Mention the single most useful thing in the scene.
            Never answer with placeholders like question, response, context, detail, recognize, or recognized.
            Never repeat the input field names back to the user.
            Return exactly three lines and nothing else:
            CONTEXT: one short context sentence
            PROMPT: one short yes or no question
            DETAIL: one short follow-up sentence if the user says yes
            """
        }

        let prompt = Prompt {
            """
            Scene facts:
            - Visible text: \(sanitizedText(insight.recognizedText))
            - Top labels: \(insight.detectedLabels.isEmpty ? "None" : insight.detectedLabels.joined(separator: ", "))
            - Inferred categories: \(insight.categories.isEmpty ? "None" : insight.categories.map(\.rawValue).joined(separator: ", "))
            - Scene hint: \(insight.contextLine)
            """
        }

        let response = try await session.respond(
            to: prompt,
            options: GenerationOptions(
                sampling: .greedy,
                maximumResponseTokens: 120
            )
        )

        return parseTaggedResponse(response.content)
    }

    private static func generateStructuredPrompt(for insight: SceneInsight) async throws -> PromptBundle {
        let model = SystemLanguageModel(useCase: .general)
        let session = LanguageModelSession(model: model) {
            """
            You write compact spoken prompts for an ambient iPhone assistant.
            Use only the provided vision facts.
            The tone should feel subtle, calm, and natural.
            Mention the most useful thing in the scene.
            The spoken prompt must be a short yes or no question.
            The detail response should add one step more context if the user says yes.
            Never output labels or placeholders like question, response, context, detail, recognize, or recognized.
            """
        }

        let response = try await session.respond(
            generating: FoundationPromptPayload.self,
            options: GenerationOptions(
                sampling: .greedy,
                maximumResponseTokens: 120
            )
        ) {
            """
            Scene facts:
            - Visible text: \(sanitizedText(insight.recognizedText))
            - Top labels: \(insight.detectedLabels.isEmpty ? "None" : insight.detectedLabels.joined(separator: ", "))
            - Inferred categories: \(insight.categories.isEmpty ? "None" : insight.categories.map(\.rawValue).joined(separator: ", "))
            - Scene hint: \(insight.contextLine)
            """
        }

        let content = response.content
        return PromptBundle(
            contextLine: content.contextLine.trimmingCharacters(in: .whitespacesAndNewlines),
            spokenPrompt: content.spokenPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
            detailResponse: content.detailResponse.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private static func parseTaggedResponse(_ text: String) -> PromptBundle {
        let lines = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var contextLine = ""
        var spokenPrompt = ""
        var detailResponse = ""

        for line in lines {
            let lowered = line.lowercased()

            if lowered.hasPrefix("context:") {
                contextLine = value(afterColonIn: line)
            } else if lowered.hasPrefix("prompt:") {
                spokenPrompt = value(afterColonIn: line)
            } else if lowered.hasPrefix("detail:") {
                detailResponse = value(afterColonIn: line)
            }
        }

        return PromptBundle(
            contextLine: contextLine,
            spokenPrompt: spokenPrompt,
            detailResponse: detailResponse
        )
    }

    private static func value(afterColonIn line: String) -> String {
        guard let colonIndex = line.firstIndex(of: ":") else {
            return line.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let valueStart = line.index(after: colonIndex)
        return String(line[valueStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sanitizedText(_ text: String) -> String {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "None" }
        return String(cleaned.prefix(220))
    }
}

@available(iOS 26.0, *)
@Generable(description: "Short prompt and follow-up for an ambient vision assistant.")
private struct FoundationPromptPayload {
    @Guide(description: "One short current context sentence.")
    var contextLine: String

    @Guide(description: "One short user-facing yes or no question.")
    var spokenPrompt: String

    @Guide(description: "One short follow-up explanation to speak if the user says yes.")
    var detailResponse: String
}
#endif
