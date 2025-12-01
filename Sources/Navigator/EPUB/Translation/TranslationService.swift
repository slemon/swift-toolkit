//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation

/// Delegate for translation service events
public protocol TranslationServiceDelegate: AnyObject {
    /// Called when translations are ready to be injected
    func translationService(
        _ service: TranslationService,
        didTranslate results: [TranslationResult],
        forChapter chapterHref: String
    )

    /// Called when translation fails
    func translationService(
        _ service: TranslationService,
        didFailWithError error: Error,
        forParagraphs paragraphIds: [String]
    )

    /// Called when translation queue status changes
    func translationService(
        _ service: TranslationService,
        didUpdateStatus status: TranslationService.Status
    )
}

/// Main translation service that coordinates API calls, caching, and queue management
public final class TranslationService: @unchecked Sendable {
    /// Translation service status
    public struct Status: Sendable {
        public let pendingCount: Int
        public let translatingCount: Int
        public let completedCount: Int
        public let isActive: Bool

        public init(pendingCount: Int = 0, translatingCount: Int = 0, completedCount: Int = 0, isActive: Bool = false) {
            self.pendingCount = pendingCount
            self.translatingCount = translatingCount
            self.completedCount = completedCount
            self.isActive = isActive
        }
    }

    /// Translation task
    private struct TranslationTask: Sendable {
        let bookId: String
        let chapterHref: String
        let paragraphs: [TranslationParagraph]
        let targetLanguage: TranslationLanguage
    }

    // MARK: - Properties

    public weak var delegate: TranslationServiceDelegate?

    private let api: TranslationAPI
    private let cache: TranslationCache
    private var settings: TranslationSettings

    private let queue = DispatchQueue(label: "com.readium.translation", qos: .userInitiated)
    private var pendingTasks: [TranslationTask] = []
    private var isProcessing = false
    private var currentBookId: String?
    private var currentChapterHref: String?

    /// Debounce timer for translation requests
    private var debounceWorkItem: DispatchWorkItem?

    // MARK: - Initialization

    public init(
        api: TranslationAPI = MockTranslationAPI(),
        cache: TranslationCache = TranslationCache(),
        settings: TranslationSettings = TranslationSettings()
    ) {
        self.api = api
        self.cache = cache
        self.settings = settings
    }

    // MARK: - Public Methods

    /// Update translation settings
    public func updateSettings(_ settings: TranslationSettings) {
        self.settings = settings
    }

    /// Get current settings
    public func getSettings() -> TranslationSettings {
        return settings
    }

    /// Set current book context
    public func setCurrentBook(bookId: String, chapterHref: String) {
        currentBookId = bookId
        currentChapterHref = chapterHref
    }

    /// Request translation for paragraphs (with debouncing)
    public func requestTranslation(
        bookId: String,
        chapterHref: String,
        paragraphs: [TranslationParagraph]
    ) {
        guard settings.isEnabled, !paragraphs.isEmpty else { return }

        // Cancel previous debounce
        debounceWorkItem?.cancel()

        // Create new debounce work item
        let workItem = DispatchWorkItem { [weak self] in
            self?.processTranslationRequest(
                bookId: bookId,
                chapterHref: chapterHref,
                paragraphs: paragraphs
            )
        }

        debounceWorkItem = workItem

        // Schedule with debounce delay
        queue.asyncAfter(
            deadline: .now() + .milliseconds(settings.debounceDelay),
            execute: workItem
        )
    }

    /// Check which paragraphs need translation (not in cache)
    public func filterUntranslatedParagraphs(
        bookId: String,
        chapterHref: String,
        paragraphs: [TranslationParagraph]
    ) async -> [TranslationParagraph] {
        var untranslated: [TranslationParagraph] = []

        for paragraph in paragraphs {
            let key = TranslationCacheKey(
                bookId: bookId,
                chapterHref: chapterHref,
                paragraphId: paragraph.id,
                targetLanguage: settings.targetLanguage
            )

            let isCached = await cache.contains(key: key)
            if !isCached {
                untranslated.append(paragraph)
            }
        }

        return untranslated
    }

    /// Get cached translations for paragraphs
    public func getCachedTranslations(
        bookId: String,
        chapterHref: String,
        paragraphIds: [String]
    ) async -> [TranslationResult] {
        var results: [TranslationResult] = []

        for paragraphId in paragraphIds {
            let key = TranslationCacheKey(
                bookId: bookId,
                chapterHref: chapterHref,
                paragraphId: paragraphId,
                targetLanguage: settings.targetLanguage
            )

            if let cached = await cache.get(key: key) {
                results.append(TranslationResult(
                    paragraphId: paragraphId,
                    originalText: cached.originalText,
                    translatedText: cached.translatedText
                ))
            }
        }

        return results
    }

    /// Cancel all pending translations
    public func cancelAll() {
        debounceWorkItem?.cancel()
        queue.async { [weak self] in
            self?.pendingTasks.removeAll()
            self?.isProcessing = false
            self?.notifyStatusUpdate()
        }
    }

    /// Clear cache for current book
    public func clearCurrentBookCache() async {
        guard let bookId = currentBookId else { return }
        await cache.clearForBook(bookId: bookId)
    }

    /// Clear all caches
    public func clearAllCache() async {
        await cache.clearAll()
    }

    // MARK: - Private Methods

    private func processTranslationRequest(
        bookId: String,
        chapterHref: String,
        paragraphs: [TranslationParagraph]
    ) {
        Task {
            // Filter out already cached paragraphs
            let untranslated = await filterUntranslatedParagraphs(
                bookId: bookId,
                chapterHref: chapterHref,
                paragraphs: paragraphs
            )

            guard !untranslated.isEmpty else {
                // All paragraphs are already cached, return cached results
                let cached = await getCachedTranslations(
                    bookId: bookId,
                    chapterHref: chapterHref,
                    paragraphIds: paragraphs.map(\.id)
                )
                if !cached.isEmpty {
                    await MainActor.run {
                        self.delegate?.translationService(self, didTranslate: cached, forChapter: chapterHref)
                    }
                }
                return
            }

            // Add to queue
            let task = TranslationTask(
                bookId: bookId,
                chapterHref: chapterHref,
                paragraphs: untranslated,
                targetLanguage: settings.targetLanguage
            )

            queue.async { [weak self] in
                self?.pendingTasks.append(task)
                self?.processQueue()
            }
        }
    }

    private func processQueue() {
        guard !isProcessing, !pendingTasks.isEmpty else { return }

        isProcessing = true
        notifyStatusUpdate()

        let task = pendingTasks.removeFirst()

        Task {
            do {
                let results = try await api.translateBatch(
                    paragraphs: task.paragraphs,
                    to: task.targetLanguage
                )

                // Cache results
                for result in results {
                    let key = TranslationCacheKey(
                        bookId: task.bookId,
                        chapterHref: task.chapterHref,
                        paragraphId: result.paragraphId,
                        targetLanguage: task.targetLanguage
                    )
                    let cached = CachedTranslation(
                        originalText: result.originalText,
                        translatedText: result.translatedText
                    )
                    await cache.set(key: key, translation: cached)
                }

                // Notify delegate on main thread
                await MainActor.run {
                    self.delegate?.translationService(self, didTranslate: results, forChapter: task.chapterHref)
                }

            } catch {
                await MainActor.run {
                    self.delegate?.translationService(
                        self,
                        didFailWithError: error,
                        forParagraphs: task.paragraphs.map(\.id)
                    )
                }
            }

            // Continue processing queue
            queue.async { [weak self] in
                self?.isProcessing = false
                self?.notifyStatusUpdate()
                self?.processQueue()
            }
        }
    }

    private func notifyStatusUpdate() {
        let status = Status(
            pendingCount: pendingTasks.count,
            translatingCount: isProcessing ? 1 : 0,
            completedCount: 0, // Could track this if needed
            isActive: isProcessing || !pendingTasks.isEmpty
        )

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.translationService(self, didUpdateStatus: status)
        }
    }
}
