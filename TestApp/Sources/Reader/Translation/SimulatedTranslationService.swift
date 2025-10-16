//
//  SimulatedTranslationService.swift
//  TestApp
//
//  Created by Codex Assistant on 2025/02/15.
//

import Foundation
import ReadiumShared

/// Simple in-memory translator that simulates a streaming translation backend.
///
/// In addition to the classic whole-document API used by earlier demos, this
/// service also exposes chunk-oriented helpers so callers can translate and
/// cache smaller portions of a resource progressively.
actor SimulatedTranslationService {
    struct ChunkRecord {
        let data: Data
        let originalCount: Int
    }

    private struct ChunkKey: Hashable {
        let href: String
        let index: Int
    }

    private var documentCache: [String: String] = [:]
    private var chunkCache: [ChunkKey: ChunkRecord] = [:]
    private var inFlightChunks: [ChunkKey: Task<ReadResult<ChunkRecord>, Never>] = [:]

    private let artificialLatency: UInt64 = 60_000_000
    private let substitutions: [String: String] = [
        "the": "【译】the",
        "The": "【译】The",
        "and": "【译】and",
        "And": "【译】And",
        "you": "【译】you",
        "You": "【译】You"
    ]

    private let banner = """
    <div class="simulated-translation-banner" style="background:#F2F9FF;border-left:4px solid #2E86DE;padding:12px;margin-bottom:12px;font-size:0.9em;color:#24527A;">
        🤖 模拟翻译：以下内容经过实时转换示例。
    </div>
    """

    func translatedHTML(for href: AnyURL, originalHTML: String) async -> String {
        let key = cacheKey(for: href)
        if let cached = documentCache[key] {
            return cached
        }

        // Simulate latency coming from a network call.
        try? await Task.sleep(nanoseconds: artificialLatency)

        let translated = decorate(html: originalHTML)
        documentCache[key] = translated
        return translated
    }

    /// Translates a single HTML chunk and caches the result.
    ///
    /// - Parameters:
    ///   - href: Identifier for the resource being translated.
    ///   - chunkIndex: Zero-based chunk index within the resource.
    ///   - injectBanner: Whether the informational banner should be inserted.
    ///     Callers should set this to `true` only for the very first chunk.
    ///   - loadOriginalChunk: Closure providing the original data to translate.
    func translatedChunk(
        for href: AnyURL,
        chunkIndex: Int,
        injectBanner: Bool,
        loadOriginalChunk: @Sendable @escaping () async -> ReadResult<Data>
    ) async -> ReadResult<ChunkRecord> {
        let key = ChunkKey(href: cacheKey(for: href), index: chunkIndex)

        if let cached = chunkCache[key] {
            return .success(cached)
        }

        if let running = inFlightChunks[key] {
            return await running.value
        }

        let task = Task<ReadResult<ChunkRecord>, Never> {
            try? await Task.sleep(nanoseconds: artificialLatency / 2)

            let originalResult = await loadOriginalChunk()
            return await originalResult.asyncMap { [substitutions, banner] data in
                guard !data.isEmpty else {
                    return ChunkRecord(data: Data(), originalCount: 0)
                }

                guard var html = String(data: data, encoding: .utf8) else {
                    return ChunkRecord(data: data, originalCount: data.count)
                }

                html = self.applySubstitutions(on: html, using: substitutions)

                if injectBanner {
                    html = self.insertBanner(into: html, banner: banner)
                }

                let translated = Data(html.utf8)
                return ChunkRecord(data: translated, originalCount: data.count)
            }
        }

        inFlightChunks[key] = task
        let result = await task.value
        inFlightChunks[key] = nil

        if case let .success(record) = result {
            chunkCache[key] = record
        }

        return result
    }

    /// Clears cached chunks and full-document results for the given `href`.
    func invalidateTranslation(for href: AnyURL) {
        let key = cacheKey(for: href)
        documentCache.removeValue(forKey: key)
        chunkCache.keys
            .filter { $0.href == key }
            .forEach { chunkCache.removeValue(forKey: $0) }
    }

    private func decorate(html: String) -> String {
        guard !html.isEmpty else {
            return html
        }

        let translated = applySubstitutions(on: html, using: substitutions)
        return insertBanner(into: translated, banner: banner)
    }

    private func applySubstitutions(on html: String, using rules: [String: String]) -> String {
        var translated = html
        for (original, replacement) in rules {
            translated = translated.replacingOccurrences(of: original, with: replacement)
        }
        return translated
    }

    private func insertBanner(into html: String, banner: String) -> String {
        guard !html.isEmpty else {
            return banner + html
        }

        if let bodyRange = html.range(of: "<body"),
           let closingIndex = html[bodyRange.lowerBound...].range(of: ">")?.upperBound {
            var mutable = html
            mutable.insert(contentsOf: banner, at: closingIndex)
            return mutable
        }

        return banner + html
    }

    private func cacheKey(for href: AnyURL) -> String {
        href.normalized.string
    }
}
