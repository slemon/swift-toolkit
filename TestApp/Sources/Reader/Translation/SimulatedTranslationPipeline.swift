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
    private let acceptableExtensions: Set<String> = ["html", "htm", "xhtml"]

    private var readingOrder: [Link] = []
    private var hrefIndexes: [String: Int] = [:]
    private var publicationPointer = Weak<Publication>()

    init(
        translationService: SimulatedTranslationService = SimulatedTranslationService(),
        prefetchDistance: Int = 2
    ) {
        self.translationService = translationService
        self.prefetchDistance = prefetchDistance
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

            return TransformingResource(resource) { [weak self] dataResult in
                guard let self else { return dataResult }
                return await dataResult.asyncMap { data in
                    guard let html = String(data: data, encoding: .utf8) else {
                        return data
                    }
                    let translated = await self.translationService.translatedHTML(
                        for: href,
                        originalHTML: html
                    )
                    return Data(translated.utf8)
                }
            }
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
                await self.prepareChapter(at: index)
            }
        }
    }

    private func prepareChapter(at index: Int) async {
        guard let publication = publicationPointer.ref else { return }
        guard index < readingOrder.count else { return }
        let link = readingOrder[index]

        guard let resource = publication.get(link) else { return }
        _ = await resource.read()
    }

    private func shouldTranslateResource(with href: AnyURL) -> Bool {
        guard let ext = href.pathExtension?.rawValue.lowercased() else {
            return false
        }
        return acceptableExtensions.contains(ext)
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
