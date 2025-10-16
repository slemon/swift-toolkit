# Readium Swift Toolkit - macOS 移植方案

## 一、可行性分析

### ✅ 好消息：理论上完全可以移植到 macOS！

**原因**：
1. **核心库已支持跨平台** - ReadiumShared 和 ReadiumStreamer 主要基于 Foundation，不依赖 UIKit
2. **WKWebView 跨平台** - macOS 和 iOS 都支持 WebKit
3. **HTTP 服务器跨平台** - GCDWebServer 支持 macOS
4. **依赖库支持 macOS** - CryptoSwift、SwiftSoup、SQLite 等都支持 macOS

---

## 二、当前状态分析

### 当前平台支持
```swift
// Package.swift 第 13 行
platforms: [.iOS("13.4")]  // ❌ 仅声明 iOS
```

**实际情况**：
- ✅ **ReadiumShared** - 95% 可直接用于 macOS（仅需替换少量 UIKit）
- ✅ **ReadiumStreamer** - 100% 可直接用于 macOS（纯 Foundation）
- ⚠️ **ReadiumNavigator** - 需要适配（大量 UIKit 代码）
- ✅ **ReadiumOPDS** - 100% 可直接用于 macOS
- ✅ **ReadiumLCP** - 100% 可直接用于 macOS

---

### UIKit 依赖分析

我扫描了代码库，发现 **Navigator 模块** 有 24 个文件使用了 UIKit：

**主要依赖项**：
- `UIViewController` → 需替换为 `NSViewController`
- `UIView` → 需替换为 `NSView`
- `UIScrollView` → 需替换为 `NSScrollView`
- `UIGestureRecognizer` → 需替换为 `NSGestureRecognizer`
- `UIColor` → 需替换为 `NSColor`
- `UIFont` → 需替换为 `NSFont`
- `UIImage` → 需替换为 `NSImage`
- `UIMenuBuilder` → 需替换为 `NSMenu`

**好消息**：
- WKWebView 在 macOS 和 iOS 上 API 基本一致
- WebView.swift 已有 macOS 兼容性检查（第 32 行）

---

## 三、移植策略

### 方案 A：条件编译（推荐）

使用 `#if os(iOS)` / `#if os(macOS)` 在同一代码库中支持两个平台。

**优势**：
- ✅ 单一代码库，易于维护
- ✅ 可以共享大部分代码
- ✅ 跟随官方更新

**劣势**：
- ⚠️ 需要修改源码（但可以贡献回官方）

---

### 方案 B：创建 macOS 专用 Navigator

创建独立的 `ReadiumNavigatorMacOS` 模块，只移植必要的部分。

**优势**：
- ✅ 不修改原始代码
- ✅ 可以针对 macOS 优化

**劣势**：
- ❌ 需要维护两套代码
- ❌ 无法跟随官方更新

---

### 方案 C：仅使用 Shared + Streamer（最简单）

只使用解析功能，自己实现 macOS Navigator。

**优势**：
- ✅ 最简单，无需修改源码
- ✅ 完全控制 UI/UX

**劣势**：
- ❌ 需要从头实现渲染引擎
- ❌ 工作量大

---

## 四、推荐方案：条件编译 + Pull Request

### 实施步骤

#### **Phase 1: 修改 Package.swift 添加 macOS 支持**

```swift
// Package.swift
let package = Package(
    name: "Readium",
    defaultLocalization: "en",
    platforms: [
        .iOS("13.4"),
        .macOS("10.15")  // 添加 macOS 支持
    ],
    // ...
)
```

```swift
// ReadiumShared target
.target(
    name: "ReadiumShared",
    // ...
    linkerSettings: [
        .linkedFramework("CoreServices"),
        #if os(iOS)
        .linkedFramework("UIKit", .when(platforms: [.iOS])),
        #else
        .linkedFramework("AppKit", .when(platforms: [.macOS])),
        #endif
    ]
)
```

---

#### **Phase 2: 创建跨平台类型别名**

创建 `Sources/Navigator/Toolkit/CrossPlatform.swift`：

```swift
//
//  CrossPlatform.swift
//  统一 UIKit 和 AppKit 的类型差异
//

import Foundation

#if os(iOS)
import UIKit

public typealias PlatformViewController = UIViewController
public typealias PlatformView = UIView
public typealias PlatformScrollView = UIScrollView
public typealias PlatformColor = UIColor
public typealias PlatformFont = UIFont
public typealias PlatformImage = UIImage
public typealias PlatformEdgeInsets = UIEdgeInsets
public typealias PlatformGestureRecognizer = UIGestureRecognizer
public typealias PlatformTapGestureRecognizer = UITapGestureRecognizer

#elseif os(macOS)
import AppKit

public typealias PlatformViewController = NSViewController
public typealias PlatformView = NSView
public typealias PlatformScrollView = NSScrollView
public typealias PlatformColor = NSColor
public typealias PlatformFont = NSFont
public typealias PlatformImage = NSImage
public typealias PlatformEdgeInsets = NSEdgeInsets
public typealias PlatformGestureRecognizer = NSGestureRecognizer
public typealias PlatformTapGestureRecognizer = NSClickGestureRecognizer

#endif
```

---

#### **Phase 3: 修改 EPUBNavigatorViewController**

**原代码**：
```swift
// Sources/Navigator/EPUB/EPUBNavigatorViewController.swift
import UIKit

open class EPUBNavigatorViewController: UIViewController {
    // ...
}
```

**修改后**：
```swift
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

open class EPUBNavigatorViewController: PlatformViewController {
    // ...

    #if os(iOS)
    override open func viewDidLoad() {
        super.viewDidLoad()
        // iOS specific
    }
    #elseif os(macOS)
    override open func viewDidLoad() {
        super.viewDidLoad()
        // macOS specific
    }
    #endif
}
```

---

#### **Phase 4: 处理平台差异**

##### **1. 视图层次管理**

```swift
// iOS
addChild(childViewController)
view.addSubview(childViewController.view)
childViewController.didMove(toParent: self)

// macOS
addChild(childViewController)
view.addSubview(childViewController.view)
// NSViewController 没有 didMove(toParent:)
```

**统一处理**：
```swift
func addChildViewController(_ child: PlatformViewController) {
    addChild(child)
    view.addSubview(child.view)
    #if os(iOS)
    child.didMove(toParent: self)
    #endif
}
```

---

##### **2. 手势识别**

```swift
// iOS
let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTap))
view.addGestureRecognizer(tapGesture)

// macOS
let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
view.addGestureRecognizer(clickGesture)
```

**统一处理**：
```swift
#if os(iOS)
let gesture = UITapGestureRecognizer(target: self, action: #selector(handleTap))
#elseif os(macOS)
let gesture = NSClickGestureRecognizer(target: self, action: #selector(handleTap))
#endif
view.addGestureRecognizer(gesture)
```

---

##### **3. 颜色和字体**

```swift
// 使用 typealias 后
let textColor = PlatformColor.label  // iOS & macOS 13+ 都支持
let font = PlatformFont.systemFont(ofSize: 16)
```

---

##### **4. UIScrollView vs NSScrollView**

这是**最大的差异**之一：

```swift
// iOS: WKWebView.scrollView 可直接访问
let scrollView = webView.scrollView
scrollView.delegate = self

// macOS: WKWebView 没有 scrollView 属性
// 需要通过 enclosingScrollView 或子视图查找
#if os(macOS)
let scrollView = webView.enclosingScrollView
// 或者
let scrollView = webView.subviews.first as? NSScrollView
#endif
```

**解决方案**：
```swift
extension WKWebView {
    var platformScrollView: PlatformScrollView? {
        #if os(iOS)
        return scrollView
        #elseif os(macOS)
        return enclosingScrollView ?? (subviews.first as? NSScrollView)
        #endif
    }
}
```

---

##### **5. 菜单系统**

```swift
// iOS: UIMenuBuilder (iOS 13+)
override func buildMenu(with builder: UIMenuBuilder) {
    // ...
}

// macOS: NSMenu
override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    // ...
}
```

**需要分别实现**：
```swift
#if os(iOS)
override func buildMenu(with builder: UIMenuBuilder) {
    // iOS menu logic
}
#elseif os(macOS)
override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    // macOS menu logic
    return true
}
#endif
```

---

##### **6. 无障碍（Accessibility）**

```swift
// iOS
view.accessibilityTraits.insert(.causesPageTurn)

// macOS
view.setAccessibilityRole(.scrollArea)
```

---

#### **Phase 5: WebView 适配**

**好消息**：`WebView.swift` 已经有 macOS 兼容代码（第 32-35 行）

需要修改的部分：

```swift
// 原代码（仅 iOS）
override func buildMenu(with builder: any UIMenuBuilder) {
    // ...
}

// 修改后
#if os(iOS)
override func buildMenu(with builder: any UIMenuBuilder) {
    editingActions.buildMenu(with: builder)
}
#elseif os(macOS)
override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
    // macOS menu handling
}
#endif
```

```swift
// 原代码（UIScrollView 特定）
private func setupDragAndDrop() {
    guard let webScrollView = subviews.first(where: { $0 is UIScrollView }) else {
        return
    }
    // ...
}

// 修改后
private func setupDragAndDrop() {
    #if os(iOS)
    guard let webScrollView = subviews.first(where: { $0 is UIScrollView }) else {
        return
    }
    // iOS drag & drop logic
    #elseif os(macOS)
    // macOS 使用不同的拖放 API
    registerForDraggedTypes([.string, .fileURL])
    #endif
}
```

---

## 五、完整示例：macOS EPUB 阅读器

### 项目结构
```
ReadiumMacDemo/
├── ReadiumMacDemo.swift            # App 入口
├── ContentView.swift               # SwiftUI 主界面
├── ReaderWindowController.swift   # NSWindowController
├── EPUBReaderViewController.swift # 基于 EPUBNavigatorViewController
└── ReadiumManager.swift            # Readium 初始化
```

---

### 1. Package.swift
```swift
// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ReadiumMacDemo",
    platforms: [
        .macOS(.v13)  // macOS 13+
    ],
    dependencies: [
        // 使用修改后支持 macOS 的 Readium fork
        .package(url: "https://github.com/readium/swift-toolkit.git", branch: "develop")
        // 或使用本地路径
        // .package(path: "../swift-toolkit")
    ],
    targets: [
        .executableTarget(
            name: "ReadiumMacDemo",
            dependencies: [
                .product(name: "ReadiumShared", package: "swift-toolkit"),
                .product(name: "ReadiumStreamer", package: "swift-toolkit"),
                .product(name: "ReadiumNavigator", package: "swift-toolkit"),
                .product(name: "ReadiumAdapterGCDWebServer", package: "swift-toolkit"),
            ]
        )
    ]
)
```

---

### 2. ReadiumManager.swift
```swift
import Foundation
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import ReadiumAdapterGCDWebServer

class ReadiumManager {
    static let shared = ReadiumManager()

    let httpServer: HTTPServer
    let assetRetriever: AssetRetriever
    let publicationOpener: PublicationOpener

    private init() {
        // HTTP 服务器
        httpServer = GCDHTTPServer()
        do {
            try httpServer.start()
            print("✅ HTTP Server started at: \(httpServer.baseURL)")
        } catch {
            fatalError("Failed to start HTTP server: \(error)")
        }

        // 资源检索器
        assetRetriever = AssetRetriever(
            httpClient: DefaultHTTPClient()
        )

        // 出版物打开器
        publicationOpener = PublicationOpener(
            parser: CompositePublicationParser(parsers: [
                EPUBParser()
            ])
        )
    }

    func openEPUB(at url: URL) async throws -> Publication {
        // 1. 获取 Asset
        let asset = try await assetRetriever.retrieve(url: url.absoluteURL).get()

        // 2. 打开 Publication
        let publication = try await publicationOpener.open(
            asset: asset,
            allowUserInteraction: false
        ).get()

        return publication
    }
}
```

---

### 3. EPUBReaderViewController.swift (macOS 版本)
```swift
import AppKit
import ReadiumNavigator
import ReadiumShared

class EPUBReaderViewController: NSViewController {
    private var navigator: EPUBNavigatorViewController!
    private let publication: Publication

    init(publication: Publication) {
        self.publication = publication
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        do {
            // 创建 Navigator
            navigator = try EPUBNavigatorViewController(
                publication: publication,
                initialLocation: nil,
                config: .init(),
                httpServer: ReadiumManager.shared.httpServer
            )

            // 添加到视图层次
            addChild(navigator)
            view.addSubview(navigator.view)
            navigator.view.frame = view.bounds
            navigator.view.autoresizingMask = [.width, .height]

            // 设置代理
            navigator.delegate = self

        } catch {
            let alert = NSAlert()
            alert.messageText = "加载失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    // MARK: - 导航控制
    @objc func goToNextPage() {
        Task {
            await navigator.goForward()
        }
    }

    @objc func goToPreviousPage() {
        Task {
            await navigator.goBackward()
        }
    }
}

// MARK: - EPUBNavigatorDelegate
extension EPUBReaderViewController: EPUBNavigatorDelegate {
    func navigator(_ navigator: EPUBNavigatorViewController,
                   locationDidChange locator: Locator) {
        print("📍 Location changed: \(locator.locations.progression ?? 0)")

        // 更新窗口标题
        if let title = locator.title {
            view.window?.title = "\(publication.metadata.title) - \(title)"
        }
    }

    func navigator(_ navigator: EPUBNavigatorViewController,
                   didTapAt point: CGPoint) {
        // macOS: 点击显示/隐藏工具栏
        toggleToolbar()
    }

    private func toggleToolbar() {
        view.window?.toolbar?.isVisible.toggle()
    }
}
```

---

### 4. ReaderWindowController.swift
```swift
import AppKit
import ReadiumShared

class ReaderWindowController: NSWindowController {
    private let publication: Publication

    init(publication: Publication) {
        self.publication = publication

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = publication.metadata.title
        window.center()

        super.init(window: window)

        setupToolbar()
        setupContentViewController()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupContentViewController() {
        let readerVC = EPUBReaderViewController(publication: publication)
        contentViewController = readerVC
    }

    private func setupToolbar() {
        let toolbar = NSToolbar(identifier: "ReaderToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window?.toolbar = toolbar
    }
}

// MARK: - NSToolbarDelegate
extension ReaderWindowController: NSToolbarDelegate {
    func toolbar(_ toolbar: NSToolbar,
                 itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {

        switch itemIdentifier {
        case .previousPage:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "上一页"
            item.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
            item.action = #selector(EPUBReaderViewController.goToPreviousPage)
            return item

        case .nextPage:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "下一页"
            item.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
            item.action = #selector(EPUBReaderViewController.goToNextPage)
            return item

        default:
            return nil
        }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.previousPage, .flexibleSpace, .nextPage]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
}

extension NSToolbarItem.Identifier {
    static let previousPage = NSToolbarItem.Identifier("previousPage")
    static let nextPage = NSToolbarItem.Identifier("nextPage")
}
```

---

### 5. ContentView.swift (SwiftUI)
```swift
import SwiftUI

struct ContentView: View {
    @State private var selectedFile: URL?
    @State private var isImporting = false

    var body: some View {
        VStack(spacing: 20) {
            Text("Readium macOS Demo")
                .font(.largeTitle)

            Button("打开 EPUB 文件") {
                isImporting = true
            }
            .buttonStyle(.borderedProminent)
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.epub]
            ) { result in
                switch result {
                case .success(let url):
                    openEPUB(at: url)
                case .failure(let error):
                    print("❌ Error: \(error)")
                }
            }
        }
        .frame(width: 400, height: 300)
    }

    private func openEPUB(at url: URL) {
        Task {
            do {
                let publication = try await ReadiumManager.shared.openEPUB(at: url)

                // 在主线程创建窗口
                await MainActor.run {
                    let windowController = ReaderWindowController(publication: publication)
                    windowController.showWindow(nil)
                }
            } catch {
                print("❌ Failed to open EPUB: \(error)")
            }
        }
    }
}

// 声明 EPUB 文件类型
extension UTType {
    static let epub = UTType(filenameExtension: "epub")!
}
```

---

## 六、关键差异总结

| 功能 | iOS | macOS | 解决方案 |
|------|-----|-------|---------|
| **视图控制器** | `UIViewController` | `NSViewController` | 使用 typealias |
| **视图** | `UIView` | `NSView` | 使用 typealias |
| **滚动视图** | `UIScrollView` | `NSScrollView` | 扩展 WKWebView |
| **手势** | `UIGestureRecognizer` | `NSGestureRecognizer` | 条件编译 |
| **菜单** | `UIMenuBuilder` | `NSMenu` | 分别实现 |
| **拖放** | `UIDragInteraction` | `registerForDraggedTypes` | 分别实现 |
| **颜色** | `UIColor` | `NSColor` | 使用 typealias |
| **字体** | `UIFont` | `NSFont` | 使用 typealias |
| **图片** | `UIImage` | `NSImage` | 使用 typealias |

---

## 七、预期工作量

### 工作量评估

| 模块 | 工作量 | 难度 |
|------|--------|------|
| **ReadiumShared** | 1-2 天 | ⭐ 简单 |
| **ReadiumStreamer** | 0 天 | ⭐ 无需修改 |
| **ReadiumNavigator - EPUB** | 5-7 天 | ⭐⭐⭐ 中等 |
| **ReadiumNavigator - PDF** | 3-4 天 | ⭐⭐ 中等 |
| **ReadiumNavigator - Audiobook** | 2-3 天 | ⭐⭐ 中等 |
| **测试和调试** | 3-5 天 | ⭐⭐⭐ 中等 |
| **文档和示例** | 2 天 | ⭐ 简单 |
| **总计** | **16-23 天** | |

---

## 八、官方支持情况

### 检查 CHANGELOG
我在 `CHANGELOG.md` 中发现了这条记录：
```
Fixed multiple tap events broadcasted while running on macOS.
```

**这说明**：
- ✅ Readium 团队**已经意识到** macOS 兼容性
- ✅ 可能已经有人在 macOS 上运行过（至少是 Mac Catalyst）
- ✅ 官方可能会接受 macOS 支持的 Pull Request

---

### 你的 EPUBDemo 已支持 macOS！

我注意到你的 `EPUBDemo/Package.swift` 已经声明了 macOS 支持：
```swift
platforms: [
    .iOS(.v17),
    .macOS(.v14)  // ✅ 已支持 macOS！
]
```

**这意味着**：
- 你可以直接在 `EPUBDemo` 项目中尝试 macOS 构建
- ReadiumShared 和 ReadiumStreamer 应该可以直接编译

---

## 九、下一步行动建议

### 立即可行的步骤

#### 1. **验证基础模块（1 小时）**
```bash
cd EPUBDemo
swift build --platform macOS
```

看看哪些模块可以直接编译，哪些需要修改。

---

#### 2. **创建最小 macOS Demo（1 天）**
不使用 Navigator，只用 Shared + Streamer：
```swift
import ReadiumShared
import ReadiumStreamer

// macOS 命令行工具
func printEPUBInfo(at path: String) async throws {
    let url = URL(fileURLWithPath: path)
    let asset = try await assetRetriever.retrieve(url: url.absoluteURL).get()
    let publication = try await publicationOpener.open(asset: asset).get()

    print("标题: \(publication.metadata.title)")
    print("作者: \(publication.metadata.authors.first?.name ?? "未知")")
    print("章节数: \(publication.readingOrder.count)")

    for (index, link) in publication.readingOrder.enumerated() {
        print("\(index + 1). \(link.title ?? link.href)")
    }
}
```

---

#### 3. **实现简单的 WebView 阅读器（2-3 天）**
使用 WKWebView 直接渲染 EPUB 内容：
```swift
class SimpleEPUBReader: NSViewController {
    let webView = WKWebView()
    let publication: Publication

    func loadChapter(at index: Int) {
        let link = publication.readingOrder[index]
        guard let resource = publication.get(link) else { return }

        Task {
            let html = try await resource.readAsString().get()
            webView.loadHTMLString(html, baseURL: nil)
        }
    }
}
```

---

#### 4. **Fork 并提交 PR 到官方（可选）**
如果你成功移植，可以贡献回 Readium 社区：
1. Fork `readium/swift-toolkit`
2. 创建 `feature/macos-support` 分支
3. 添加条件编译支持
4. 提交 Pull Request

---

## 十、替代方案

### 如果官方 Readium 太复杂

#### **使用 Swift 原生实现简单的 EPUB 阅读器**

仅使用 Readium 的解析部分，自己实现渲染：

```swift
// 1. 解析 EPUB
let publication = try await ReadiumStreamer.parse(epub: url)

// 2. 提取章节内容
for link in publication.readingOrder {
    let html = try await publication.get(link)?.readAsString().get()
    // 自己渲染 HTML
}

// 3. 使用 WKWebView + 自定义 CSS 渲染
class CustomEPUBRenderer {
    let webView = WKWebView()

    func render(html: String) {
        let styledHTML = """
        <!DOCTYPE html>
        <html>
        <head>
            <style>
                body { font-size: 18px; line-height: 1.6; }
            </style>
        </head>
        <body>\(html)</body>
        </html>
        """
        webView.loadHTMLString(styledHTML, baseURL: nil)
    }
}
```

---

## 十一、总结

### ✅ 结论：完全可以移植到 macOS！

**推荐路径**：
1. ✅ **立即可行**：使用 Shared + Streamer 解析 EPUB
2. ✅ **短期方案**（1-2 周）：创建简化版 macOS Navigator
3. ✅ **长期方案**（3-4 周）：完整移植官方 Navigator，贡献 PR

**工作量**：
- 🟢 **简单**：仅解析（0 天修改）
- 🟡 **中等**：基础阅读器（1-2 周）
- 🔴 **复杂**：完整功能（3-4 周）

**价值**：
- ✅ macOS EPUB 阅读器市场空白较大
- ✅ 可以在 Mac 上提供更好的阅读体验
- ✅ 为 Readium 社区做贡献

---

**我的建议**：
先从 **EPUBDemo** 开始，尝试编译 macOS 版本，看看实际遇到哪些问题，然后我可以帮你逐一解决！

需要我帮你创建一个最小可行的 macOS Demo 项目吗？
