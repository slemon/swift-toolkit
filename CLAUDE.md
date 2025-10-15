# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

The Readium Swift Toolkit is a modular iOS/iPadOS reading system that supports multiple publication formats (EPUB, PDF, audiobooks, comics) with optional DRM support via Readium LCP. The toolkit is designed to be modular, extensible, and follows open standards.

## Build System

### Swift Package Manager (Primary)

This project uses Swift Package Manager as defined in [Package.swift](Package.swift).

**Requirements:**
- iOS 13.4+
- Swift 5.10+ (develop branch requires Swift 6.0, Xcode 16.2)
- Xcode 15.4+

### Running Tests

```bash
# Run all tests
make test

# Run tests with specific suite
xcodebuild test -scheme "Readium-Package" -destination "platform=iOS Simulator,name=iPhone 15" -only-testing:ReadiumSharedTests | xcbeautify -q
```

### Code Formatting

This project uses SwiftFormat for code formatting. **Always format before committing:**

```bash
# Format all sources
make format

# Verify formatting without changes
make lint-format
```

SwiftFormat configuration is in [.swiftformat](.swiftformat) with Swift 5.6 compatibility and custom headers.

### JavaScript Development

If modifying the EPUB Navigator's JavaScript layer:

1. JavaScript sources are in `Sources/Navigator/EPUB/Scripts/`
2. `index-reflowable.js` - injected into reflowable EPUB resources
3. `index-fixed.js` - injected into fixed-layout EPUB resources
4. Fixed-layout uses HTML wrappers (`fxl-spread-one.html`, `fxl-spread-two.html`) with corresponding `index-fixed-wrapper-*.js` scripts

**After any JavaScript changes:**

```bash
# Requires corepack to be installed
make scripts
```

This bundles and formats the JavaScript files for embedding in the app.

## Architecture

### Module Structure

The toolkit is divided into independent modules that can be used separately:

#### Core Modules

- **ReadiumShared** (`Sources/Shared/`) - Foundation layer containing:
  - `Publication` models - metadata, links, locators (based on Readium Web Publication Manifest)
  - `Asset` and `Resource` abstractions for file/archive access
  - `Container` for collections of resources
  - Logger and toolkit utilities in `Toolkit/`

- **ReadiumStreamer** (`Sources/Streamer/`) - Publication parsing:
  - `PublicationOpener` - main entry point for opening publications
  - Format-specific parsers in `Parser/` (EPUB, PDF, audiobook, etc.)
  - Converts publication files into `Publication` objects

- **ReadiumNavigator** (`Sources/Navigator/`) - Rendering layer:
  - Format-specific navigators: `EPUB/`, `PDF/`, `Audiobook/`, `CBZ/`
  - `Navigator` protocol - renders publication content with navigation APIs
  - `Preferences/` - user preferences (font size, colors, etc.)
  - `Decorator/` - highlighting and decoration system
  - `TTS/` - text-to-speech support
  - `Input/` - user input handling

#### Specialized Modules

- **ReadiumOPDS** (`Sources/OPDS/`) - OPDS catalog parsing (v1.2 and v2.0)
- **ReadiumLCP** (`Sources/LCP/`) - Readium LCP DRM support:
  - License acquisition and validation
  - Content decryption
  - Requires proprietary `R2LCPClient.framework` from EDRLab (contact@edrlab.org)

#### Adapter Modules

- **ReadiumAdapterGCDWebServer** (`Sources/Adapters/GCDWebServer/`) - HTTP server integration
- **ReadiumAdapterLCPSQLite** (`Sources/Adapters/LCPSQLite/`) - SQLite-based LCP storage

#### Internal Module

- **ReadiumInternal** (`Sources/Internal/`) - Shared internal utilities and extensions (not public API)

### Key Architectural Patterns

**Publication Opening Flow:**
1. `AssetRetriever` retrieves an `Asset` from a URL (file or HTTP)
2. `Asset.format` identifies media type and capabilities (e.g., `.epub`, `.lcp`, `.pdf`)
3. `PublicationOpener` uses `PublicationParser` to create a `Publication` from the `Asset`
4. `Publication` exposes metadata, content access, and services (search, TTS, etc.)

**Navigator Rendering Flow:**
1. `Publication` provides the content to render
2. Format-specific navigator (EPUBNavigator, PDFNavigator, etc.) renders resources
3. Navigator uses `Container` to access publication resources
4. EPUB navigator injects JavaScript layer for reflowable/fixed-layout resources
5. User preferences applied via `Preferences` system

**Resource Access:**
- `Resource` - single resource (file, HTTP, archive entry)
- `Container` - collection of resources (archive, publication content)
- `ResourceFactory` creates `Resource` instances
- `ArchiveOpener` creates `Container` instances (e.g., ZIP archives)

### Data Models

- **Link** - URL pointer with metadata (media type, title), used in reading order, TOC, resources
- **Locator** - precise location in a publication (more specific than Link), used for bookmarks, highlights, search results
- **Publication.readingOrder** - ordered list of primary resources
- **Publication.resources** - secondary resources (images, fonts, stylesheets)
- **Publication.tableOfContents** - hierarchical TOC as Link tree

## Test App

The [TestApp](TestApp/) demonstrates toolkit integration with examples for SPM, Carthage, and CocoaPods:

```bash
cd TestApp

# Generate Xcode project with XcodeGen
make spm        # Swift Package Manager (recommended)
make carthage   # Carthage
make cocoapods  # CocoaPods
make dev        # Local development with SPM

# Building with LCP support
make spm lcp=https://.../Package.swift
```

The Test App must be regenerated after pulling changes: `make <target>`

## Code Conventions

- Uses BSD-style license headers (automatically added by SwiftFormat)
- Swift 5.10+ language features (develop branch uses Swift 6.0)
- iOS 13.4+ deployment target
- Modular design - modules should work independently
- Follow existing architectural patterns for extensibility

## Common Development Tasks

When working on EPUB Navigator JavaScript changes, always regenerate bundles with `make scripts` before testing.

When contributing code, ensure formatting with `make format` before committing.

For architectural changes affecting multiple modules, understand the dependency graph in Package.swift to avoid breaking module independence.
