//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation

/// Key for caching translations
public struct TranslationCacheKey: Hashable, Sendable {
    public let bookId: String
    public let chapterHref: String
    public let paragraphId: String
    public let targetLanguage: TranslationLanguage

    public init(bookId: String, chapterHref: String, paragraphId: String, targetLanguage: TranslationLanguage) {
        self.bookId = bookId
        self.chapterHref = chapterHref
        self.paragraphId = paragraphId
        self.targetLanguage = targetLanguage
    }

    public var diskKey: String {
        let components = [bookId, chapterHref, paragraphId, targetLanguage.rawValue]
        let combined = components.joined(separator: "|")
        // Use SHA256 hash for disk storage to handle special characters
        return combined.sha256Hash
    }
}

/// Cached translation entry
public struct CachedTranslation: Codable, Sendable {
    public let originalText: String
    public let translatedText: String
    public let timestamp: Date

    public init(originalText: String, translatedText: String, timestamp: Date = Date()) {
        self.originalText = originalText
        self.translatedText = translatedText
        self.timestamp = timestamp
    }
}

/// Translation cache with memory and disk storage
public actor TranslationCache {
    /// Memory cache
    private var memoryCache: [TranslationCacheKey: CachedTranslation] = [:]

    /// Maximum entries in memory cache
    private let maxMemoryEntries: Int

    /// Disk cache directory
    private let cacheDirectory: URL?

    /// Cache expiration time (default: 30 days)
    private let expirationInterval: TimeInterval

    public init(
        maxMemoryEntries: Int = 1000,
        expirationDays: Int = 30
    ) {
        self.maxMemoryEntries = maxMemoryEntries
        self.expirationInterval = TimeInterval(expirationDays * 24 * 60 * 60)

        // Setup disk cache directory
        if let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let translationCacheDir = cachesDir.appendingPathComponent("ReadiumTranslations", isDirectory: true)
            try? FileManager.default.createDirectory(at: translationCacheDir, withIntermediateDirectories: true)
            self.cacheDirectory = translationCacheDir
        } else {
            self.cacheDirectory = nil
        }
    }

    /// Get cached translation
    public func get(key: TranslationCacheKey) -> CachedTranslation? {
        // First check memory cache
        if let cached = memoryCache[key] {
            if !isExpired(cached) {
                return cached
            } else {
                memoryCache.removeValue(forKey: key)
            }
        }

        // Then check disk cache
        if let diskCached = loadFromDisk(key: key) {
            if !isExpired(diskCached) {
                // Promote to memory cache
                memoryCache[key] = diskCached
                trimMemoryCacheIfNeeded()
                return diskCached
            } else {
                removeFromDisk(key: key)
            }
        }

        return nil
    }

    /// Set cached translation
    public func set(key: TranslationCacheKey, translation: CachedTranslation) {
        // Save to memory
        memoryCache[key] = translation
        trimMemoryCacheIfNeeded()

        // Save to disk asynchronously
        saveToDisk(key: key, translation: translation)
    }

    /// Check if a key exists in cache
    public func contains(key: TranslationCacheKey) -> Bool {
        if memoryCache[key] != nil {
            return true
        }
        return loadFromDisk(key: key) != nil
    }

    /// Get multiple cached translations
    public func getBatch(keys: [TranslationCacheKey]) -> [TranslationCacheKey: CachedTranslation] {
        var results: [TranslationCacheKey: CachedTranslation] = [:]
        for key in keys {
            if let cached = get(key: key) {
                results[key] = cached
            }
        }
        return results
    }

    /// Set multiple cached translations
    public func setBatch(translations: [(key: TranslationCacheKey, translation: CachedTranslation)]) {
        for (key, translation) in translations {
            set(key: key, translation: translation)
        }
    }

    /// Clear all caches
    public func clearAll() {
        memoryCache.removeAll()

        // Clear disk cache
        if let cacheDir = cacheDirectory {
            try? FileManager.default.removeItem(at: cacheDir)
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        }
    }

    /// Clear cache for a specific book
    public func clearForBook(bookId: String) {
        // Clear from memory
        memoryCache = memoryCache.filter { $0.key.bookId != bookId }

        // For disk cache, we'd need to iterate and check each file
        // This is a simplified implementation
    }

    // MARK: - Private Methods

    private func isExpired(_ cached: CachedTranslation) -> Bool {
        return Date().timeIntervalSince(cached.timestamp) > expirationInterval
    }

    private func trimMemoryCacheIfNeeded() {
        if memoryCache.count > maxMemoryEntries {
            // Remove oldest entries (simple LRU approximation)
            let sorted = memoryCache.sorted { $0.value.timestamp < $1.value.timestamp }
            let toRemove = sorted.prefix(memoryCache.count - maxMemoryEntries)
            for (key, _) in toRemove {
                memoryCache.removeValue(forKey: key)
            }
        }
    }

    private func diskCacheURL(for key: TranslationCacheKey) -> URL? {
        return cacheDirectory?.appendingPathComponent("\(key.diskKey).json")
    }

    private func loadFromDisk(key: TranslationCacheKey) -> CachedTranslation? {
        guard let url = diskCacheURL(for: key),
              FileManager.default.fileExists(atPath: url.path)
        else {
            return nil
        }

        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(CachedTranslation.self, from: data)
        } catch {
            return nil
        }
    }

    private func saveToDisk(key: TranslationCacheKey, translation: CachedTranslation) {
        guard let url = diskCacheURL(for: key) else { return }

        do {
            let data = try JSONEncoder().encode(translation)
            try data.write(to: url, options: .atomic)
        } catch {
            // Silently fail disk writes
        }
    }

    private func removeFromDisk(key: TranslationCacheKey) {
        guard let url = diskCacheURL(for: key) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - String Extension for Hashing

extension String {
    var sha256Hash: String {
        let data = Data(utf8)
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))

        data.withUnsafeBytes { buffer in
            _ = CC_SHA256(buffer.baseAddress, CC_LONG(buffer.count), &hash)
        }

        return hash.map { String(format: "%02x", $0) }.joined()
    }
}

import CommonCrypto
