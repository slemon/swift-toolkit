//
//  TranslationPrefetchCoordinator.swift
//  TestApp
//
//  Created by Codex Assistant on 2025/02/16.
//

import Foundation
import ReadiumShared

/// Small helper that bridges `StreamingTranslationResource` with the translation service.
/// It keeps track of the configured chunk size and delegates caching to the service itself.
actor TranslationPrefetchCoordinator {
    private let service: SimulatedTranslationService
    let chunkSize: Int

    init(service: SimulatedTranslationService, chunkSize: Int) {
        self.service = service
        self.chunkSize = chunkSize
    }

    func translatedChunk(
        for href: AnyURL,
        index: Int,
        injectBanner: Bool,
        loadOriginal: @Sendable @escaping () async -> ReadResult<Data>
    ) async -> ReadResult<SimulatedTranslationService.ChunkRecord> {
        await service.translatedChunk(
            for: href,
            chunkIndex: index,
            injectBanner: injectBanner,
            loadOriginalChunk: loadOriginal
        )
    }
}
