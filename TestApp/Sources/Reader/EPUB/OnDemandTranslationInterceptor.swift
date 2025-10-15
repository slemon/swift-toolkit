//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation
import ReadiumShared
import SwiftSoup

/// Intercepts EPUB HTML resources on-demand as they are loaded by the user.
///
/// This transformer is applied via HTTPServer.transformResources(), which means:
/// - Resources are only transformed when they are actually requested by the WebView
/// - User flips to page N → HTTP request for chapter N → transform is applied
/// - Unused pages are never transformed, saving resources
class OnDemandTranslationInterceptor {

    /// Counter to track how many resources have been intercepted
    private var interceptCount = 0

    /// Simulates translation API call
    /// In a real app, this would call an async translation service
    private func translateText(_ text: String) -> String {
        // Simulate different translation results
        let templates = [
            "【译】\(text)",
            "🌐 \(text)",
            "📖 Trans: \(text)",
        ]
        return templates[interceptCount % templates.count]
    }

    /// Transforms HTML content by extracting visible text and adding translations
    func transformHTML(_ html: String, href: String) -> String {
        interceptCount += 1

        print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        print("📄 [OnDemandTranslation] Intercepting resource #\(interceptCount)")
        print("📍 HREF: \(href)")
        print("⏰ Time: \(Date())")
        print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")

        do {
            let document = try SwiftSoup.parse(html)
            guard let body = document.body() else {
                print("⚠️ No body found, skipping transformation")
                return html
            }

            // Process only paragraph elements for cleaner demonstration
            // In production, you might want to process more elements
            let paragraphs = try body.select("p, h1, h2, h3, h4, h5, h6")
            var processedCount = 0

            for paragraph in paragraphs.array() {
                let originalText = try paragraph.text().trimmingCharacters(in: .whitespacesAndNewlines)

                // Skip empty or very short text
                guard originalText.count > 10 else { continue }

                // Log the intercepted text
                let preview = String(originalText.prefix(60))
                print("🔍 Intercepted: \"\(preview)...\"")

                // Simulate translation
                let translation = translateText(preview)

                // Create a translation overlay
                // Using HTML to insert translation after original text
                let translationHTML = """
                <span style="color: #2563eb; font-style: italic; font-size: 0.95em; display: block; margin-top: 4px; padding: 4px 8px; background: #eff6ff; border-left: 3px solid #3b82f6; border-radius: 4px;">
                    💬 \(translation)
                </span>
                """

                try paragraph.append(translationHTML)
                processedCount += 1
            }

            let modifiedHTML = try document.html()

            print("✅ Successfully transformed \(processedCount) text blocks")
            print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n")

            return modifiedHTML

        } catch {
            print("❌ Error transforming HTML: \(error)")
            return html
        }
    }

    /// Creates a ResourceTransformer that can be registered with HTTPServer
    func makeResourceTransformer() -> ResourceTransformer {
        return { [weak self] href, resource in
            guard let self = self else { return resource }

            // Only transform HTML resources
            let path = href.string.lowercased()
            let isHTML = path.hasSuffix(".html") ||
                        path.hasSuffix(".xhtml") ||
                        path.hasSuffix(".htm") ||
                        path.contains(".html#") ||
                        path.contains(".xhtml#")

            guard isHTML else {
                return resource
            }

            print("🎯 [OnDemandTranslation] Will transform when requested: \(href)")

            // Use mapAsString to transform the HTML content
            // This transformation happens LAZILY - only when the resource is actually read
            return resource.mapAsString(encoding: .utf8) { [weak self] html in
                guard let self = self else { return html }
                return self.transformHTML(html, href: href.string)
            }
        }
    }
}
