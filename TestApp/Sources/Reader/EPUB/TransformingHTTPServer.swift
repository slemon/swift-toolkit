//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import Foundation
import ReadiumShared

/// Wraps an HTTPServer to apply resource transformations before serving.
///
/// This allows injecting custom transformations (like real-time translation)
/// into the EPUB content stream.
class TransformingHTTPServer: HTTPServer {
    private let wrapped: HTTPServer
    private let transformer: ResourceTransformer
    private var registeredEndpoints: Set<HTTPServerEndpoint> = []

    init(wrapped: HTTPServer, transformer: @escaping ResourceTransformer) {
        self.wrapped = wrapped
        self.transformer = transformer
    }

    func serve(at endpoint: HTTPServerEndpoint, handler: HTTPRequestHandler) throws -> HTTPURL {
        // Wrap the handler to apply transformation
        let wrappedHandler = HTTPRequestHandler(
            onRequest: { [transformer] request in
                var response = handler.onRequest(request)

                // Apply transformation to the resource
                if let href = request.href {
                    response.resource = transformer(href.anyURL, response.resource)
                }

                return response
            },
            onFailure: handler.onFailure
        )

        registeredEndpoints.insert(endpoint)
        return try wrapped.serve(at: endpoint, handler: wrappedHandler)
    }

    func transformResources(at endpoint: HTTPServerEndpoint, with transformer: @escaping ResourceTransformer) throws {
        // Forward to the wrapped server
        try wrapped.transformResources(at: endpoint, with: transformer)
    }

    func remove(at endpoint: HTTPServerEndpoint) throws {
        registeredEndpoints.remove(endpoint)
        try wrapped.remove(at: endpoint)
    }
}
