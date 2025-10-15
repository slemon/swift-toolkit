//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation
import ReadiumShared
import SwiftSoup

/// Transforms HTML content by intercepting text nodes and appending simulated translations.
///
/// This transformer demonstrates how to intercept and modify EPUB content before it's displayed.
/// It walks through all text nodes in the HTML and appends a random "translation" string after each text segment.
class HTMLContentTransformer {
    /// Generates a random translation suffix to simulate real-time translation.
    private func generateRandomTranslation() -> String {
        let translations = [
            "[翻译: 示例文本]",
            "[译文: 内容已翻译]",
            "[Translation: Sample Text]",
            "[翻訳: サンプル]",
            "[번역: 예시 텍스트]"
        ]
        return translations.randomElement() ?? "[翻译]"
    }

    /// Processes HTML content by injecting simulated translations.
    ///
    /// - Parameter html: The original HTML string
    /// - Returns: Modified HTML with translations appended
    func transform(html: String) -> String {
        do {
            let document = try SwiftSoup.parse(html)

            // Get all text nodes in the body
            guard let body = document.body() else {
                return html
            }

            // Process all elements that contain text
            try processElement(body)

            let modifiedHTML = try document.html()

            // Print the first 500 characters for debugging
            let preview = String(modifiedHTML.prefix(500))
            print("📝 [HTMLContentTransformer] Intercepted HTML content (first 500 chars):")
            print(preview)
            print("...")

            return modifiedHTML

        } catch {
            print("❌ [HTMLContentTransformer] Failed to parse HTML: \(error)")
            return html
        }
    }

    /// Recursively processes elements and their text content.
    private func processElement(_ element: Element) throws {
        // Get all text nodes directly under this element
        for node in element.getChildNodes() {
            if let textNode = node as? TextNode {
                let originalText = textNode.text()

                // Skip empty or whitespace-only text
                let trimmed = originalText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    continue
                }

                // Skip very short text (like single punctuation marks)
                if trimmed.count < 3 {
                    continue
                }

                // Print intercepted text
                print("🔍 [HTMLContentTransformer] Intercepted text: \"\(trimmed)\"")

                // Append simulated translation
                let translation = generateRandomTranslation()
                let modifiedText = originalText + " " + translation

                try textNode.after(html: translation)

            } else if let childElement = node as? Element {
                // Skip script and style elements
                let tagName = childElement.tagName().lowercased()
                if tagName != "script" && tagName != "style" {
                    try processElement(childElement)
                }
            }
        }
    }

    /// Creates a Resource transformer function that can be used with HTTPServer.
    ///
    /// - Returns: A closure that transforms HTML resources
    func makeResourceTransformer() -> ResourceTransformer {
        return { [weak self] href, resource in
            guard let self = self else { return resource }

            // Only transform HTML resources
            let isHTML = href.string.hasSuffix(".html") ||
                        href.string.hasSuffix(".xhtml") ||
                        href.string.hasSuffix(".htm")

            guard isHTML else {
                return resource
            }

            print("🎯 [HTMLContentTransformer] Transforming resource: \(href)")

            // Use mapAsString to transform the HTML content
            return resource.mapAsString(encoding: .utf8) { html in
                self.transform(html: html)
            }
        }
    }
}
