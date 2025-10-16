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
/// This actor is intentionally naive: it injects a banner at the top of the HTML
/// payload and performs a couple of string substitutions so we can observe the
/// end-to-end flow without calling an external API.
actor SimulatedTranslationService {
    private var cache: [AnyURL: String] = [:]

    func translatedHTML(for href: AnyURL, originalHTML: String) async -> String {
        if let cached = cache[href] {
            return cached
        }

        // Simulate latency coming from a network call.
        try? await Task.sleep(nanoseconds: 60_000_000)

        let translated = decorate(html: originalHTML)
        cache[href] = translated
        return translated
    }

    private func decorate(html: String) -> String {
        guard !html.isEmpty else {
            return html
        }

        let substitutions: [String: String] = [
            "the": "【译】the",
            "The": "【译】The",
            "and": "【译】and",
            "And": "【译】And",
            "you": "【译】you",
            "You": "【译】You"
        ]

        var translated = html
        for (original, replacement) in substitutions {
            translated = translated.replacingOccurrences(of: original, with: replacement)
        }

        let banner = """
        <div class="simulated-translation-banner" style="background:#F2F9FF;border-left:4px solid #2E86DE;padding:12px;margin-bottom:12px;font-size:0.9em;color:#24527A;">
            🤖 模拟翻译：以下内容经过实时转换示例。
        </div>
        """

        if let bodyRange = translated.range(of: "<body") {
            if let closingIndex = translated[bodyRange.lowerBound...].range(of: ">")?.upperBound {
                translated.insert(contentsOf: banner, at: closingIndex)
                return translated
            }
        }

        return banner + translated
    }
}
