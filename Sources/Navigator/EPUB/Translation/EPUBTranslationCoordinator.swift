//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation
import ReadiumShared

/// Delegate for translation coordinator events
@MainActor
public protocol EPUBTranslationCoordinatorDelegate: AnyObject {
    /// Called when translation status changes
    func translationCoordinator(
        _ coordinator: EPUBTranslationCoordinator,
        didUpdateStatus status: TranslationService.Status
    )

    /// Called when an error occurs during translation
    func translationCoordinator(
        _ coordinator: EPUBTranslationCoordinator,
        didEncounterError error: Error
    )
}

/// Coordinates translation between the TranslationService and EPUBNavigatorViewController
@MainActor
public final class EPUBTranslationCoordinator {
    // MARK: - Types

    /// Script execution callback type
    public typealias ScriptExecutor = (String) async -> Result<Any, Error>

    // MARK: - Properties

    public weak var delegate: EPUBTranslationCoordinatorDelegate?

    private let translationService: TranslationService
    private var bookId: String
    private var currentChapterHref: String?

    private var scriptExecutor: ScriptExecutor?

    /// Current settings
    public var settings: TranslationSettings {
        get { translationService.getSettings() }
        set {
            translationService.updateSettings(newValue)
            Task {
                await applyVisibilitySettings()
            }
        }
    }

    // MARK: - Initialization

    public init(
        bookId: String,
        translationService: TranslationService? = nil
    ) {
        self.bookId = bookId
        self.translationService = translationService ?? TranslationService()
        self.translationService.delegate = self
    }

    /// Set the script executor for running JavaScript in the WebView
    public func setScriptExecutor(_ executor: @escaping ScriptExecutor) {
        self.scriptExecutor = executor
    }

    // MARK: - Public Methods

    /// Notify that the viewport changed (user scrolled/turned page)
    public func viewportDidChange(
        chapterHref: String,
        progression: ClosedRange<Double>
    ) {
        guard settings.isEnabled else { return }

        currentChapterHref = chapterHref
        translationService.setCurrentBook(bookId: bookId, chapterHref: chapterHref)

        Task {
            await requestTranslationForVisibleAndAhead(
                chapterHref: chapterHref,
                currentProgression: progression
            )
        }
    }

    /// Notify that a new chapter was loaded
    public func chapterDidLoad(href: String) {
        currentChapterHref = href
        translationService.setCurrentBook(bookId: bookId, chapterHref: href)

        guard settings.isEnabled else { return }

        Task {
            // Get initial visible paragraphs and translate
            await translateVisibleParagraphs(chapterHref: href)
        }
    }

    /// Toggle translation on/off
    public func setEnabled(_ enabled: Bool) {
        var newSettings = settings
        newSettings.isEnabled = enabled
        settings = newSettings

        if enabled {
            // Trigger translation for current view
            if let href = currentChapterHref {
                Task {
                    await translateVisibleParagraphs(chapterHref: href)
                }
            }
        }
    }

    /// Toggle translation visibility
    public func setTranslationVisible(_ visible: Bool) {
        var newSettings = settings
        newSettings.showTranslations = visible
        settings = newSettings
    }

    /// Change target language
    public func setTargetLanguage(_ language: TranslationLanguage) {
        var newSettings = settings
        newSettings.targetLanguage = language
        settings = newSettings

        // Re-translate with new language if enabled
        if settings.isEnabled, let href = currentChapterHref {
            Task {
                // Clear existing translations first
                await clearTranslations()
                await translateVisibleParagraphs(chapterHref: href)
            }
        }
    }

    /// Clear all translations from current view
    public func clearTranslations() async {
        _ = await scriptExecutor?("readium.clearAllTranslations()")
    }

    /// Get current translation statistics
    public func getTranslationStats() async -> (total: Int, translated: Int, visible: Int)? {
        guard let result = await scriptExecutor?("JSON.stringify(readium.getTranslationStats())"),
              case let .success(value) = result,
              let jsonString = value as? String,
              let data = jsonString.data(using: .utf8),
              let stats = try? JSONDecoder().decode(TranslationStatsResponse.self, from: data)
        else {
            return nil
        }
        return (stats.total, stats.translated, stats.visible)
    }

    // MARK: - Private Methods

    private func requestTranslationForVisibleAndAhead(
        chapterHref: String,
        currentProgression: ClosedRange<Double>
    ) async {
        // Get page size to calculate how much to preload
        let pageSizeResult = await scriptExecutor?("readium.getPageProgressionSize()")
        let pageSize: Double
        if case let .success(value) = pageSizeResult, let size = value as? Double {
            pageSize = max(size, 0.05) // Minimum 5% of document
        } else {
            pageSize = 0.1 // Default to 10%
        }

        // Calculate range: current position + N pages ahead
        let preloadPages = Double(settings.preloadPageCount)
        let startProgression = max(0, currentProgression.lowerBound - pageSize) // Include a bit before
        let endProgression = min(1, currentProgression.upperBound + (pageSize * preloadPages))

        // Extract paragraphs in range
        let script = "JSON.stringify(readium.extractParagraphsInRange(\(startProgression), \(endProgression)))"
        guard let result = await scriptExecutor?(script),
              case let .success(value) = result,
              let jsonString = value as? String,
              let paragraphs = parseParagraphs(from: jsonString)
        else {
            return
        }

        guard !paragraphs.isEmpty else { return }

        // Request translation
        translationService.requestTranslation(
            bookId: bookId,
            chapterHref: chapterHref,
            paragraphs: paragraphs
        )
    }

    private func translateVisibleParagraphs(chapterHref: String) async {
        // Extract currently visible paragraphs
        let script = "JSON.stringify(readium.extractVisibleParagraphs())"
        guard let result = await scriptExecutor?(script),
              case let .success(value) = result,
              let jsonString = value as? String,
              let paragraphs = parseParagraphs(from: jsonString)
        else {
            return
        }

        guard !paragraphs.isEmpty else { return }

        // Request translation
        translationService.requestTranslation(
            bookId: bookId,
            chapterHref: chapterHref,
            paragraphs: paragraphs
        )
    }

    private func applyVisibilitySettings() async {
        let visible = settings.showTranslations
        _ = await scriptExecutor?("readium.setTranslationVisibility(\(visible))")
    }

    private func injectTranslations(_ results: [TranslationResult]) async {
        guard !results.isEmpty else { return }

        // Build injection script
        let translations = results.map { result -> [String: String] in
            [
                "paragraphId": result.paragraphId,
                "translatedText": result.translatedText,
            ]
        }

        guard let jsonData = try? JSONEncoder().encode(translations),
              let jsonString = String(data: jsonData, encoding: .utf8)
        else {
            return
        }

        let targetLang = settings.targetLanguage.rawValue
        let script = "readium.injectTranslations(\(jsonString), '\(targetLang)')"
        _ = await scriptExecutor?(script)

        // Apply visibility setting
        await applyVisibilitySettings()
    }

    private func parseParagraphs(from jsonString: String) -> [TranslationParagraph]? {
        guard let data = jsonString.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([TranslationParagraph].self, from: data)
    }
}

// MARK: - TranslationServiceDelegate

extension EPUBTranslationCoordinator: TranslationServiceDelegate {
    public nonisolated func translationService(
        _ service: TranslationService,
        didTranslate results: [TranslationResult],
        forChapter chapterHref: String
    ) {
        Task { @MainActor in
            // Only inject if still on the same chapter
            if chapterHref == currentChapterHref {
                await injectTranslations(results)
            }
        }
    }

    public nonisolated func translationService(
        _ service: TranslationService,
        didFailWithError error: Error,
        forParagraphs paragraphIds: [String]
    ) {
        Task { @MainActor in
            delegate?.translationCoordinator(self, didEncounterError: error)
        }
    }

    public nonisolated func translationService(
        _ service: TranslationService,
        didUpdateStatus status: TranslationService.Status
    ) {
        Task { @MainActor in
            delegate?.translationCoordinator(self, didUpdateStatus: status)
        }
    }
}

// MARK: - Response Types

private struct TranslationStatsResponse: Decodable {
    let total: Int
    let translated: Int
    let visible: Int
}
