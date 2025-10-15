//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation
import ReadiumShared

/// Wraps an HTTPServer to automatically apply resource transformations to served publications.
///
/// **Key Insight**: This wrapper intercepts the `serve()` call and automatically registers
/// our transformer on the same endpoint. This ensures transformations are applied lazily
/// when resources are actually requested by the WebView.
///
/// **On-Demand Flow**:
/// 1. User opens EPUB → EPUBNavigatorViewModel.init() → httpServer.serve(publication)
/// 2. TransformingHTTPServer intercepts and calls transformResources() with our transformer
/// 3. User flips to page 5 → WebView requests chapter5.xhtml
/// 4. GCDHTTPServer receives request → applies our transformer → returns transformed HTML
/// 5. Only chapter5.xhtml is transformed; other chapters remain untouched until requested
class TransformingHTTPServer: HTTPServer {
    private let wrapped: HTTPServer
    private let transformer: ResourceTransformer
    private var registeredEndpoints: Set<HTTPServerEndpoint> = []

    init(wrapped: HTTPServer, transformer: @escaping ResourceTransformer) {
        self.wrapped = wrapped
        self.transformer = transformer
    }

    func serve(at endpoint: HTTPServerEndpoint, handler: HTTPRequestHandler) throws -> HTTPURL {
        // First, serve using the wrapped server
        let url = try wrapped.serve(at: endpoint, handler: handler)

        // Then, automatically register our transformer for this endpoint
        // This is the magic: transformResources() applies transformations LAZILY
        // when resources are requested, not when they're registered
        do {
            try wrapped.transformResources(at: endpoint, with: transformer)
            print("✅ [TransformingHTTPServer] Registered on-demand transformer for endpoint: \(endpoint)")
            registeredEndpoints.insert(endpoint)
        } catch {
            print("⚠️ [TransformingHTTPServer] Failed to register transformer: \(error)")
        }

        return url
    }

    func transformResources(at endpoint: HTTPServerEndpoint, with transformer: @escaping ResourceTransformer) throws {
        // Also allow additional transformers to be registered
        try wrapped.transformResources(at: endpoint, with: transformer)
    }

    func remove(at endpoint: HTTPServerEndpoint) throws {
        registeredEndpoints.remove(endpoint)
        try wrapped.remove(at: endpoint)
    }
}
