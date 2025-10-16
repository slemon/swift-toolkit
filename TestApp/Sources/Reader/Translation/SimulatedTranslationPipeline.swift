//
//  SimulatedTranslationPipeline.swift
//  TestApp
//
//  Created by Codex Assistant on 2025/02/15.
//

import Foundation
import ReadiumShared

/// Bridges the simulated translation service with Readium's resource pipeline.
final class SimulatedTranslationPipeline {
    private let translationService: SimulatedTranslationService
    private let prefetchDistance: Int
    private let chunkSize: Int
    private let prefetchWindow: TimeInterval
    private let maxPrefetchChunks: Int
    private let defaultPrefetchChunks: Int
    private let acceptableExtensions: Set<String> = ["html", "htm", "xhtml"]
    private let coordinator: TranslationPrefetchCoordinator

    private var readingOrder: [Link] = []
    private var hrefIndexes: [String: Int] = [:]
    private var publicationPointer = Weak<Publication>()
    private var speedEstimators: [String: ReadingSpeedEstimator] = [:]

    init(
        translationService: SimulatedTranslationService = SimulatedTranslationService(),
        prefetchDistance: Int = 2,
        chunkSize: Int = 4096,
        prefetchWindow: TimeInterval = 12,
        maxPrefetchChunks: Int = 8,
        defaultPrefetchChunks: Int = 2
    ) {
        self.translationService = translationService
        self.prefetchDistance = prefetchDistance
        self.chunkSize = max(512, chunkSize)
        self.prefetchWindow = prefetchWindow
        self.maxPrefetchChunks = max(1, maxPrefetchChunks)
        self.defaultPrefetchChunks = max(1, min(self.maxPrefetchChunks, defaultPrefetchChunks))
        coordinator = TranslationPrefetchCoordinator(
            service: translationService,
            chunkSize: self.chunkSize
        )
    }

    /// Closure passed to `PublicationOpener` so every HTML resource is wrapped in a translating resource.
    lazy var transform: Publication.Builder.Transform = { [weak self] manifest, container, services in
        guard let self else { return }

        self.readingOrder = manifest.readingOrder
        self.hrefIndexes = Dictionary(uniqueKeysWithValues: manifest.readingOrder.enumerated().map { index, link in
            (link.url().normalized.string, index)
        })

        container = TransformingContainer(container: container) { href, resource in
            guard self.shouldTranslateResource(with: href) else {
                return resource
            }

            return StreamingTranslationResource(
                href: href,
                resource: resource,
                coordinator: self.coordinator,
                chunkSize: self.chunkSize
            )
        }

        services.set(SimulatedTranslationPublicationService.self) { [weak self] context in
            guard let self else { return nil }
            self.publicationPointer = context.publication
            return SimulatedTranslationPublicationService(pipeline: self)
        }
    }

    func prefetchInitialContent() {
        prefetchChapters(after: -1)
    }

    func handleLocationChange(locator: Locator) {
        guard let index = indexForLocator(locator) else { return }
        prefetchChapters(after: index)
        Task.detached { [weak self] in
            await self?.prefetchAhead(for: locator, at: index)
        }
    }

    private func indexForLocator(_ locator: Locator) -> Int? {
        hrefIndexes[locator.href.normalized.string]
    }

    private func prefetchChapters(after currentIndex: Int) {
        let targets = (1...prefetchDistance).compactMap { offset -> Int? in
            let index = currentIndex + offset
            return index < readingOrder.count ? index : nil
        }

        guard !targets.isEmpty else { return }

        Task.detached { [weak self] in
            guard let self else { return }
            guard self.publicationPointer.ref != nil else { return }

            for index in targets {
                await self.prepareInitialChunk(at: index)
            }
        }
    }

    private func prepareInitialChunk(at index: Int) async {
        guard let publication = publicationPointer.ref else { return }
        guard index < readingOrder.count else { return }
        let link = readingOrder[index]

        guard let resource = publication.get(link) else { return }
        if let translating = resource as? StreamingTranslationResource {
            await translating.prefetchChunks(startingAt: 0, count: defaultPrefetchChunks)
        } else {
            let upperBound = UInt64(chunkSize * defaultPrefetchChunks)
            _ = await resource.read(range: 0 ..< upperBound)
        }
    }

    private func prefetchAhead(for locator: Locator, at index: Int) async {
        guard let publication = publicationPointer.ref else { return }
        guard index < readingOrder.count else { return }
        let link = readingOrder[index]
        guard let resource = publication.get(link) else { return }
        guard let translating = resource as? StreamingTranslationResource else { return }

        let hrefKey = link.url().normalized.string
        let timestamp = Date()
        let progression = locator.locations.progression ?? locator.locations.totalProgression
        guard let progression else { return }
        let clampedProgression = max(0, min(1, progression))

        let speed = registerProgress(for: hrefKey, progression: clampedProgression, at: timestamp)
        if let originalLength = await translating.originalContentLength() {
            let budget = computePrefetchBudget(
                speed: speed,
                originalLength: originalLength,
                chunkSize: translating.chunkSize
            )
            let currentOffset = UInt64(Double(originalLength) * clampedProgression)
            let upperBound = min(originalLength, currentOffset + budget)
            if upperBound > currentOffset {
                await translating.prefetch(byteRange: currentOffset ..< upperBound)
            } else {
                let startChunk = Int(currentOffset / UInt64(translating.chunkSize))
                await translating.prefetchChunks(
                    startingAt: startChunk,
                    count: defaultPrefetchChunks
                )
            }
        } else {
            await translating.prefetchChunks(startingAt: 0, count: defaultPrefetchChunks)
        }
    }

    private func registerProgress(
        for hrefKey: String,
        progression: Double,
        at date: Date
    ) -> Double? {
        var estimator = speedEstimators[hrefKey] ?? ReadingSpeedEstimator()
        let speed = estimator.record(progression: progression, at: date)
        speedEstimators[hrefKey] = estimator
        return speed
    }

    private func computePrefetchBudget(
        speed: Double?,
        originalLength: UInt64,
        chunkSize: Int
    ) -> UInt64 {
        let baseline = UInt64(defaultPrefetchChunks * chunkSize)

        guard let speed, speed > 0 else {
            return baseline
        }

        let bytesPerSecond = speed * Double(originalLength)
        let predicted = bytesPerSecond * prefetchWindow
        let minBytes = Double(baseline)
        let maxBytes = Double(maxPrefetchChunks * chunkSize)
        let clamped = max(minBytes, min(maxBytes, predicted))
        return UInt64(clamped)
    }

    private func shouldTranslateResource(with href: AnyURL) -> Bool {
        guard let ext = href.pathExtension?.rawValue.lowercased() else {
            return false
        }
        return acceptableExtensions.contains(ext)
    }

    private struct ReadingSpeedEstimator {
        private struct Sample {
            let timestamp: Date
            let progression: Double
        }

        private var samples: [Sample] = []
        private let maxSamples = 6

        mutating func record(progression: Double, at date: Date) -> Double? {
            let clamped = max(0, min(1, progression))
            let sample = Sample(timestamp: date, progression: clamped)

            if let last = samples.last, clamped < last.progression {
                samples = [sample]
            } else {
                samples.append(sample)
                if samples.count > maxSamples {
                    samples.removeFirst(samples.count - maxSamples)
                }
            }

            guard samples.count >= 2 else {
                return nil
            }

            var totalProgress: Double = 0
            var totalTime: TimeInterval = 0

            for idx in 1 ..< samples.count {
                let current = samples[idx]
                let previous = samples[idx - 1]
                let deltaProgress = current.progression - previous.progression
                let deltaTime = current.timestamp.timeIntervalSince(previous.timestamp)
                guard deltaProgress > 0, deltaTime > 0 else {
                    continue
                }
                totalProgress += deltaProgress
                totalTime += deltaTime
            }

            guard totalTime > 0 else {
                return nil
            }

            return totalProgress / totalTime
        }
    }
}

/// Exposes the translation pipeline as a publication service so readers can observe user progress.
final class SimulatedTranslationPublicationService: PublicationService {
    private let pipeline: SimulatedTranslationPipeline

    init(pipeline: SimulatedTranslationPipeline) {
        self.pipeline = pipeline
    }

    func prefetchInitialContent() {
        pipeline.prefetchInitialContent()
    }

    func handleLocationChange(locator: Locator) {
        pipeline.handleLocationChange(locator: locator)
    }
}
