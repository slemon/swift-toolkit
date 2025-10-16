//
//  StreamingTranslationResource.swift
//  TestApp
//
//  Created by Codex Assistant on 2025/02/16.
//

import Foundation
import ReadiumShared

/// Resource wrapper that translates HTML content chunk by chunk.
///
/// The translation service caches each chunk so proactive prefetching and
/// on-demand reads share the same work.
actor StreamingTranslationResource: Resource {
    private let href: AnyURL
    private let upstream: Resource
    private let coordinator: TranslationPrefetchCoordinator
    let chunkSize: Int

    private var cachedOriginalLength: UInt64?
    private var didFetchOriginalLength = false
    private var cachedFullTranslation: ReadResult<Data>?

    init(
        href: AnyURL,
        resource: Resource,
        coordinator: TranslationPrefetchCoordinator,
        chunkSize: Int
    ) {
        self.href = href
        self.coordinator = coordinator
        self.chunkSize = max(512, chunkSize)
        upstream = resource.buffered(size: max(self.chunkSize * 2, 1024))
    }

    nonisolated let sourceURL: AbsoluteURL? = nil

    func properties() async -> ReadResult<ResourceProperties> {
        await upstream.properties()
    }

    func estimatedLength() async -> ReadResult<UInt64?> {
        // Translation mutates the payload length, so report it as unknown.
        .success(nil)
    }

    func stream(
        range: Range<UInt64>?,
        consume: @escaping (Data) -> Void
    ) async -> ReadResult<Void> {
        if let requestedRange = range {
            return await streamRange(requestedRange, consume: consume)
        } else {
            return await streamFull(consume: consume)
        }
    }

    func originalContentLength() async -> UInt64? {
        if didFetchOriginalLength {
            return cachedOriginalLength
        }

        didFetchOriginalLength = true
        let lengthResult = await upstream.estimatedLength()
        cachedOriginalLength = lengthResult.getOrNil() ?? nil
        return cachedOriginalLength
    }

    func prefetch(byteRange: Range<UInt64>) async {
        let indexes = chunkIndexes(for: byteRange)
        guard !indexes.isEmpty else { return }

        for index in indexes {
            _ = await fetchChunk(at: index)
        }
    }

    func prefetchChunks(startingAt startIndex: Int, count: Int) async {
        guard count > 0 else { return }
        for index in startIndex ..< (startIndex + count) {
            _ = await fetchChunk(at: index)
        }
    }

    private func streamFull(consume: @escaping (Data) -> Void) async -> ReadResult<Void> {
        var index = 0
        var emitted = false

        while true {
            let result = await fetchChunk(at: index)
            switch result {
            case let .failure(error):
                return .failure(error)
            case let .success(record):
                if record.originalCount == 0 {
                    if !emitted {
                        consume(Data())
                    }
                    return .success(())
                }

                consume(record.data)
                emitted = true

                if record.originalCount < chunkSize {
                    return .success(())
                }
            }

            index += 1
        }
    }

    private func streamRange(
        _ range: Range<UInt64>,
        consume: @escaping (Data) -> Void
    ) async -> ReadResult<Void> {
        let dataResult = await translatedData()
        return dataResult.flatMap { data -> ReadResult<Void> in
            guard !data.isEmpty else {
                consume(Data())
                return .success(())
            }

            let upperBound = UInt64(data.count)
            let clamped = range.clamped(to: 0 ..< upperBound)
            guard !clamped.isEmpty else {
                consume(Data())
                return .success(())
            }

            let lower = Int(clamped.lowerBound)
            let upper = Int(clamped.upperBound)
            consume(data.subdata(in: lower ..< upper))
            return .success(())
        }
    }

    private func translatedData() async -> ReadResult<Data> {
        if let cached = cachedFullTranslation {
            return cached
        }

        var data = Data()
        var index = 0

        while true {
            let result = await fetchChunk(at: index)
            switch result {
            case let .failure(error):
                let failure: ReadResult<Data> = .failure(error)
                cachedFullTranslation = failure
                return failure

            case let .success(record):
                if record.originalCount == 0 {
                    let success: ReadResult<Data> = .success(data)
                    cachedFullTranslation = success
                    return success
                }

                data.append(record.data)

                if record.originalCount < chunkSize {
                    let success: ReadResult<Data> = .success(data)
                    cachedFullTranslation = success
                    return success
                }
            }

            index += 1
        }
    }

    private func fetchChunk(at index: Int) async -> ReadResult<SimulatedTranslationService.ChunkRecord> {
        await coordinator.translatedChunk(
            for: href,
            index: index,
            injectBanner: index == 0,
            loadOriginal: { [upstream, chunkSize] in
                let start = UInt64(index * chunkSize)
                let end = start + UInt64(chunkSize)
                return await upstream.read(range: start ..< end)
            }
        )
    }

    private func chunkIndexes(for range: Range<UInt64>) -> [Int] {
        guard range.lowerBound < range.upperBound else { return [] }
        let lower = chunkIndex(for: range.lowerBound)
        let upper = chunkIndex(for: range.upperBound == 0 ? 0 : range.upperBound - 1)
        return Array(lower ... upper)
    }

    private func chunkIndex(for byteOffset: UInt64) -> Int {
        Int(byteOffset / UInt64(chunkSize))
    }
}
