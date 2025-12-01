//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation

/// Supported target languages for translation
public enum TranslationLanguage: String, CaseIterable, Sendable {
    case chinese = "zh"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case french = "fr"
    case german = "de"
    case spanish = "es"
    case russian = "ru"

    public var displayName: String {
        switch self {
        case .chinese: return "中文"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .spanish: return "Español"
        case .russian: return "Русский"
        }
    }
}

/// Settings for the translation feature
public struct TranslationSettings: Sendable {
    /// Whether translation is enabled
    public var isEnabled: Bool

    /// Target language for translation
    public var targetLanguage: TranslationLanguage

    /// Whether to show translations (can be toggled independently of isEnabled)
    public var showTranslations: Bool

    /// Number of pages to pre-translate ahead
    public var preloadPageCount: Int

    /// Debounce delay in milliseconds before triggering translation after scroll
    public var debounceDelay: Int

    public init(
        isEnabled: Bool = false,
        targetLanguage: TranslationLanguage = .chinese,
        showTranslations: Bool = true,
        preloadPageCount: Int = 3,
        debounceDelay: Int = 300
    ) {
        self.isEnabled = isEnabled
        self.targetLanguage = targetLanguage
        self.showTranslations = showTranslations
        self.preloadPageCount = preloadPageCount
        self.debounceDelay = debounceDelay
    }
}
