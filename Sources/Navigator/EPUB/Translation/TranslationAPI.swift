//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation

/// A paragraph to be translated
public struct TranslationParagraph: Codable, Sendable {
    public let id: String
    public let text: String
    public let tag: String
    public let progression: Double

    public init(id: String, text: String, tag: String, progression: Double) {
        self.id = id
        self.text = text
        self.tag = tag
        self.progression = progression
    }
}

/// Result of a translation request
public struct TranslationResult: Sendable {
    public let paragraphId: String
    public let originalText: String
    public let translatedText: String

    public init(paragraphId: String, originalText: String, translatedText: String) {
        self.paragraphId = paragraphId
        self.originalText = originalText
        self.translatedText = translatedText
    }
}

/// Protocol for translation API implementations
public protocol TranslationAPI: Sendable {
    /// Translate a single paragraph
    func translate(
        text: String,
        to targetLanguage: TranslationLanguage
    ) async throws -> String

    /// Translate multiple paragraphs (batch)
    func translateBatch(
        paragraphs: [TranslationParagraph],
        to targetLanguage: TranslationLanguage
    ) async throws -> [TranslationResult]
}

/// Mock translation API for testing
public final class MockTranslationAPI: TranslationAPI, @unchecked Sendable {
    /// Simulated delay range in milliseconds
    private let minDelay: UInt64
    private let maxDelay: UInt64

    public init(minDelayMs: UInt64 = 100, maxDelayMs: UInt64 = 500) {
        self.minDelay = minDelayMs
        self.maxDelay = maxDelayMs
    }

    public func translate(
        text: String,
        to targetLanguage: TranslationLanguage
    ) async throws -> String {
        // Simulate network delay
        let delay = UInt64.random(in: minDelay ... maxDelay)
        try await Task.sleep(nanoseconds: delay * 1_000_000)

        // Generate mock translation based on target language
        return mockTranslate(text: text, to: targetLanguage)
    }

    public func translateBatch(
        paragraphs: [TranslationParagraph],
        to targetLanguage: TranslationLanguage
    ) async throws -> [TranslationResult] {
        // Simulate network delay (longer for batch)
        let delay = UInt64.random(in: minDelay ... maxDelay) * UInt64(min(paragraphs.count, 3))
        try await Task.sleep(nanoseconds: delay * 1_000_000)

        return paragraphs.map { paragraph in
            TranslationResult(
                paragraphId: paragraph.id,
                originalText: paragraph.text,
                translatedText: mockTranslate(text: paragraph.text, to: targetLanguage)
            )
        }
    }

    private func mockTranslate(text: String, to targetLanguage: TranslationLanguage) -> String {
        // Simple mock: add a prefix to indicate translation
        let prefix: String
        switch targetLanguage {
        case .chinese:
            prefix = "【译】"
        case .japanese:
            prefix = "【訳】"
        case .korean:
            prefix = "【번역】"
        case .english:
            prefix = "[Trans] "
        case .french:
            prefix = "[Trad] "
        case .german:
            prefix = "[Übers] "
        case .spanish:
            prefix = "[Trad] "
        case .russian:
            prefix = "[Перевод] "
        }

        // For demo purposes, we'll create a simple "translation"
        // In real implementation, this would call actual translation API
        return "\(prefix)\(text)"
    }
}

/// OpenAI-based translation API (placeholder for real implementation)
public final class OpenAITranslationAPI: TranslationAPI, @unchecked Sendable {
    private let apiKey: String
    private let model: String

    public init(apiKey: String, model: String = "gpt-4o-mini") {
        self.apiKey = apiKey
        self.model = model
    }

    public func translate(
        text: String,
        to targetLanguage: TranslationLanguage
    ) async throws -> String {
        // TODO: Implement actual OpenAI API call
        // For now, fall back to mock
        let mock = MockTranslationAPI()
        return try await mock.translate(text: text, to: targetLanguage)
    }

    public func translateBatch(
        paragraphs: [TranslationParagraph],
        to targetLanguage: TranslationLanguage
    ) async throws -> [TranslationResult] {
        // TODO: Implement actual OpenAI API call
        // For now, fall back to mock
        let mock = MockTranslationAPI()
        return try await mock.translateBatch(paragraphs: paragraphs, to: targetLanguage)
    }
}
