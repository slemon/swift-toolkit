# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is the Readium Test App, a sample iOS application demonstrating integration of the Readium Swift toolkit for reading digital publications. The app supports EPUB 2/3, CBZ, PDF formats with features like custom styles, night mode, pagination, OPDS catalog support, and Readium LCP DRM.

## Development Setup

### Build Configuration
This project uses XcodeGen to generate Xcode project files for different dependency managers. The build process is controlled via the Makefile.

**Important**: The Xcode project is NOT committed to the repository and must be regenerated after pulling changes.

### Build Commands
```bash
# Generate project with Swift Package Manager (recommended)
make spm

# Generate with Carthage integration
make carthage

# Generate with CocoaPods integration
make cocoapods

# Generate for local development (contributors)
make dev

# Clean all generated files
make clean
```

### Building with Readium LCP
For LCP support, provide the EDRLab-provided URL:
```bash
make spm lcp=https://.../Package.swift
```

### Opening the Project
- For SPM/Carthage: `open TestApp.xcodeproj`
- For CocoaPods: `open TestApp.xcworkspace`

## Architecture

### Modular Design
The app follows a modular architecture with clear separation of concerns:

- **AppModule** (`Sources/App/AppModule.swift`): Main orchestrator that owns and coordinates all sub-modules
- **LibraryModule** (`Sources/Library/`): Handles bookshelf presentation and publication management
- **ReaderModule** (`Sources/Reader/`): Handles publication reading with format-specific sub-modules
- **OPDSModule** (`Sources/OPDS/`): Manages OPDS catalog browsing and downloading

### Key Components

#### Data Layer (`Sources/Data/`)
- **Database.swift**: SQLite database management using GRDB
- **Book.swift**: Publication metadata and reading state
- **Bookmark.swift** & **Highlight.swift**: User annotations
- **UserPreferencesStore.swift**: Reading preferences persistence

#### Reader Format Modules (`Sources/Reader/`)
- **EPUBModule**: EPUB 2/3 reading with custom styles and night mode
- **CBZModule**: Comic book archive support
- **PDFModule**: PDF reading functionality
- **AudiobookModule**: Audiobook playback

#### Common Utilities (`Sources/Common/`)
- **Paths.swift**: File system path management
- **Publication.swift**: Publication model extensions
- **Toolkit/**: UI extensions and utilities

### Module Communication
Modules communicate through delegate protocols:
- `LibraryModuleDelegate`: Publication selection events
- `ReaderModuleDelegate`: Reader lifecycle events
- `OPDSModuleDelegate`: OPDS download requests

### Dependencies
Core dependencies managed via package managers:
- **Readium Swift Toolkit**: Core reading functionality (ReadiumShared, ReadiumStreamer, ReadiumNavigator, ReadiumOPDS)
- **GRDB**: SQLite database wrapper
- **Kingfisher**: Image loading and caching
- **MBProgressHUD**: Progress indicators

## File Organization

```
Sources/
├── App/                 # App initialization and coordination
├── Library/             # Local publication management
├── Reader/              # Reading interface and format modules
├── OPDS/                # Catalog browsing and downloading
├── Data/                # Database models and persistence
├── Common/              # Shared utilities and extensions
├── LCP/                 # DRM management (optional)
└── Resources/           # Assets, fonts, localization
```

## Common Tasks

### Adding a New Publication Format
1. Create a new module in `Sources/Reader/[Format]/`
2. Implement `ReaderFormatModule` protocol
3. Add to `formatModules` array in `ReaderModule.init()`

### Database Schema Changes
1. Update model in `Sources/Data/`
2. Create migration in `Database.swift`
3. Update repository classes as needed

### Adding UI Features
- Follow existing SwiftUI/UIKit patterns from similar components
- Use delegation pattern for module communication
- Leverage `Sources/Common/Toolkit/` extensions

## Integration Notes

The project supports multiple dependency management approaches through XcodeGen configurations in `Integrations/`:
- `SPM/`: Swift Package Manager integration
- `Carthage/`: Carthage framework integration
- `CocoaPods/`: CocoaPods pod integration
- `Local/`: Local development setup

Each integration has its own `project.yml` template that gets processed by the Makefile to generate the final Xcode project.