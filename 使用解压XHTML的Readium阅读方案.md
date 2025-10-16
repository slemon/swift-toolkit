# 使用解压后的 XHTML 文件调用 Readium 阅读器

## 一、你的场景

你已经有了解压好的 EPUB 文件夹，想直接用 Readium 阅读器渲染：

```
/path/to/extracted-epub/
├── META-INF/
│   └── container.xml
├── OEBPS/
│   ├── content.opf
│   ├── toc.ncx
│   ├── Text/
│   │   ├── chapter1.xhtml  ← 你的 XHTML 文件
│   │   ├── chapter2.xhtml
│   │   └── chapter3.xhtml
│   ├── Styles/
│   │   └── stylesheet.css
│   └── Images/
│       └── cover.jpg
```

---

## 二、三种方案

### 方案 A：完整 EPUB 目录（推荐）⭐

**适用场景**：你有完整的 EPUB 解压目录（包含 META-INF、OPF 等）

**优势**：
- ✅ 最简单，Readium 自动处理一切
- ✅ 支持所有 EPUB 功能（目录、元数据、样式）
- ✅ 无需手动创建 Manifest

---

### 方案 B：仅部分文件（自定义 Manifest）

**适用场景**：只有 XHTML 文件，没有 OPF 或 container.xml

**优势**：
- ✅ 灵活，可以阅读任意 HTML 文件
- ✅ 不需要完整的 EPUB 结构

**劣势**：
- ⚠️ 需要手动创建 Manifest
- ⚠️ 没有目录、元数据

---

### 方案 C：单个 XHTML 文件（最简单）

**适用场景**：只想显示一个 HTML 文件

**优势**：
- ✅ 代码最少

**劣势**：
- ⚠️ 不支持翻页、目录等功能

---

## 三、方案 A：完整 EPUB 目录（推荐）

### 步骤 1：使用 AssetRetriever 打开目录

```swift
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import ReadiumAdapterGCDWebServer

func openExtractedEPUB(at directoryPath: String) async throws -> Publication {
    // 1. 创建目录 URL
    let directoryURL = URL(fileURLWithPath: directoryPath).absoluteURL

    // 2. 使用 AssetRetriever 识别
    let assetRetriever = AssetRetriever(
        httpClient: DefaultHTTPClient()
    )

    let asset = try await assetRetriever.retrieve(url: directoryURL).get()

    // 3. 使用 PublicationOpener 解析
    let publicationOpener = PublicationOpener(
        parser: CompositePublicationParser(parsers: [
            EPUBParser()
        ])
    )

    let publication = try await publicationOpener.open(
        asset: asset,
        allowUserInteraction: false
    ).get()

    return publication
}
```

---

### 步骤 2：创建 HTTPServer 并显示阅读器

```swift
func showReader(for publication: Publication) throws {
    // 1. 启动 HTTP 服务器
    let httpServer = GCDHTTPServer()
    try httpServer.start()

    // 2. 创建 Navigator
    let navigator = try EPUBNavigatorViewController(
        publication: publication,
        initialLocation: nil,
        config: .init(),
        httpServer: httpServer
    )

    // 3. 显示
    present(navigator, animated: true)
}
```

---

### 完整示例

```swift
// 使用示例
Task {
    do {
        // 打开解压后的 EPUB 目录
        let publication = try await openExtractedEPUB(
            at: "/Users/username/Downloads/extracted-epub"
        )

        print("✅ 书名: \(publication.metadata.title)")
        print("✅ 章节数: \(publication.readingOrder.count)")

        // 显示阅读器
        try showReader(for: publication)

    } catch {
        print("❌ 错误: \(error)")
    }
}
```

---

### 工作原理

```
解压的 EPUB 目录
    ↓
AssetRetriever.retrieve(url: directoryURL)
    ↓ 识别为 EPUB 目录
EPUBParser.parse()
    ↓ 读取 container.xml、content.opf
Publication
    ↓
HTTPServer.serve(publication)
    ↓ 将目录内容通过 HTTP 提供
EPUBNavigatorViewController
    ↓
渲染到 WKWebView
```

---

## 四、方案 B：自定义 Manifest（仅有 XHTML 文件）

### 场景：只有部分文件

```
/path/to/my-html-files/
├── chapter1.xhtml
├── chapter2.xhtml
├── chapter3.xhtml
├── styles.css
└── image.jpg
```

没有 `META-INF/container.xml` 或 `content.opf`。

---

### 步骤 1：创建目录 Container

```swift
import ReadiumShared

func createContainerFromDirectory(at path: String) async throws -> Container {
    let directoryURL = URL(fileURLWithPath: path).fileURL!

    // 创建 DirectoryContainer（扫描所有文件）
    let container = try await DirectoryContainer(
        directory: directoryURL,
        options: [.skipsHiddenFiles]
    )

    return container
}
```

---

### 步骤 2：手动创建 Manifest

```swift
func createManifest(for container: Container) -> Manifest {
    // 1. 获取所有 XHTML 文件
    let xhtmlFiles = container.entries
        .filter { $0.string.hasSuffix(".xhtml") || $0.string.hasSuffix(".html") }
        .sorted { $0.string < $1.string }  // 按文件名排序

    // 2. 创建 Link（章节列表）
    let readingOrder = xhtmlFiles.map { href in
        Link(
            href: href.string,
            mediaType: MediaType("application/xhtml+xml")!,
            title: extractTitle(from: href.string)  // 从文件名提取标题
        )
    }

    // 3. 查找 CSS、图片等资源
    let resources = container.entries
        .filter { entry in
            let path = entry.string
            return path.hasSuffix(".css")
                || path.hasSuffix(".jpg")
                || path.hasSuffix(".png")
                || path.hasSuffix(".svg")
        }
        .map { href in
            Link(
                href: href.string,
                mediaType: guessMediaType(from: href.string)
            )
        }

    // 4. 创建 Metadata
    let metadata = Metadata(
        title: "自定义书籍",
        languages: ["zh"],
        readingProgression: .ltr
    )

    // 5. 构建 Manifest
    return Manifest(
        metadata: metadata,
        readingOrder: readingOrder,
        resources: resources
    )
}

// 辅助函数：从文件名提取标题
func extractTitle(from filename: String) -> String {
    let name = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
    return name.replacingOccurrences(of: "-", with: " ").capitalized
}

// 辅助函数：猜测 MIME 类型
func guessMediaType(from filename: String) -> MediaType {
    let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
    switch ext {
    case "css": return MediaType("text/css")!
    case "jpg", "jpeg": return MediaType("image/jpeg")!
    case "png": return MediaType("image/png")!
    case "svg": return MediaType("image/svg+xml")!
    default: return MediaType("application/octet-stream")!
    }
}
```

---

### 步骤 3：创建 Publication

```swift
func createPublication(at directoryPath: String) async throws -> Publication {
    // 1. 创建 Container
    let container = try await createContainerFromDirectory(at: directoryPath)

    // 2. 创建 Manifest
    let manifest = createManifest(for: container)

    // 3. 创建 Publication
    let publication = Publication(
        manifest: manifest,
        container: container
    )

    return publication
}
```

---

### 步骤 4：显示阅读器

```swift
// 完整流程
Task {
    do {
        // 1. 创建 Publication
        let publication = try await createPublication(
            at: "/path/to/my-html-files"
        )

        print("✅ 创建成功")
        print("章节数: \(publication.readingOrder.count)")

        // 2. 启动 HTTPServer
        let httpServer = GCDHTTPServer()
        try httpServer.start()

        // 3. 创建 Navigator
        let navigator = try EPUBNavigatorViewController(
            publication: publication,
            initialLocation: nil,
            config: .init(),
            httpServer: httpServer
        )

        // 4. 显示
        present(navigator, animated: true)

    } catch {
        print("❌ 错误: \(error)")
    }
}
```

---

## 五、方案 C：单个 XHTML 文件（最简单）

### 场景：只有一个 HTML 文件

```swift
func showSingleXHTML(at path: String) async throws {
    // 1. 创建单文件 Container
    let fileURL = URL(fileURLWithPath: path).fileURL!
    let container = FileContainer(
        href: "chapter.xhtml".relativeURL!,
        file: fileURL
    )

    // 2. 创建 Manifest
    let manifest = Manifest(
        metadata: Metadata(
            title: "单个章节",
            languages: ["zh"]
        ),
        readingOrder: [
            Link(
                href: "chapter.xhtml",
                mediaType: MediaType("application/xhtml+xml")!
            )
        ]
    )

    // 3. 创建 Publication
    let publication = Publication(
        manifest: manifest,
        container: container
    )

    // 4. 显示阅读器
    let httpServer = GCDHTTPServer()
    try httpServer.start()

    let navigator = try EPUBNavigatorViewController(
        publication: publication,
        initialLocation: nil,
        config: .init(),
        httpServer: httpServer
    )

    present(navigator, animated: true)
}
```

---

## 六、关键点总结

### ✅ 必需组件

无论哪种方案，都需要：

1. **Container** - 提供文件访问
   ```swift
   let container = try await DirectoryContainer(directory: url)
   ```

2. **Manifest** - 描述书籍结构
   ```swift
   let manifest = Manifest(metadata: ..., readingOrder: ...)
   ```

3. **Publication** - 组合 Container + Manifest
   ```swift
   let publication = Publication(manifest: manifest, container: container)
   ```

4. **HTTPServer** - 提供 HTTP 服务
   ```swift
   let httpServer = GCDHTTPServer()
   try httpServer.start()
   ```

5. **Navigator** - 渲染界面
   ```swift
   let navigator = EPUBNavigatorViewController(
       publication: publication,
       httpServer: httpServer
   )
   ```

---

### ⚠️ 注意事项

#### 1. 相对路径问题

如果 XHTML 文件引用了 CSS：
```html
<link rel="stylesheet" href="styles/main.css"/>
```

**必须确保**：
- CSS 文件存在于正确的相对位置
- Container 能访问到该文件

---

#### 2. HTTPServer 仍然必需

即使文件已解压，**仍然需要 HTTPServer**：

```swift
// ❌ 错误：以为解压了就不需要 HTTPServer
let navigator = EPUBNavigatorViewController(
    publication: publication,
    httpServer: nil  // ❌ 会报错！
)

// ✅ 正确：始终需要 HTTPServer
let httpServer = GCDHTTPServer()
try httpServer.start()
let navigator = EPUBNavigatorViewController(
    publication: publication,
    httpServer: httpServer  // ✅
)
```

**原因**：
- WKWebView 需要通过 HTTP 加载资源
- 即使是本地文件，也通过 `http://127.0.0.1:8080/` 访问
- HTTPServer 从 Container 读取文件并返回

---

#### 3. DirectoryContainer 会扫描所有文件

```swift
// 自动扫描目录下所有文件
let container = try await DirectoryContainer(directory: url)

// 如果目录很大，可能比较慢
// 优化：只包含需要的文件
let container = DirectoryContainer(
    directory: url,
    entries: Set([
        "chapter1.xhtml".relativeURL!,
        "chapter2.xhtml".relativeURL!,
        "styles.css".relativeURL!
    ])
)
```

---

## 七、完整示例代码

### 示例 1：读取解压的 EPUB 目录

```swift
import UIKit
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import ReadiumAdapterGCDWebServer

class EPUBReaderViewController: UIViewController {
    private var httpServer: HTTPServer!
    private var navigator: EPUBNavigatorViewController!

    func openExtractedEPUB(at path: String) {
        Task {
            do {
                // 1. 打开目录
                let directoryURL = URL(fileURLWithPath: path).absoluteURL

                let assetRetriever = AssetRetriever(
                    httpClient: DefaultHTTPClient()
                )
                let asset = try await assetRetriever.retrieve(url: directoryURL).get()

                let publicationOpener = PublicationOpener(
                    parser: CompositePublicationParser(parsers: [
                        EPUBParser()
                    ])
                )
                let publication = try await publicationOpener.open(
                    asset: asset,
                    allowUserInteraction: false
                ).get()

                // 2. 启动服务器
                httpServer = GCDHTTPServer()
                try httpServer.start()

                // 3. 创建 Navigator
                navigator = try EPUBNavigatorViewController(
                    publication: publication,
                    initialLocation: nil,
                    config: .init(),
                    httpServer: httpServer
                )

                // 4. 显示
                addChild(navigator)
                view.addSubview(navigator.view)
                navigator.view.frame = view.bounds

                print("✅ 阅读器启动成功")

            } catch {
                showError(error)
            }
        }
    }

    private func showError(_ error: Error) {
        let alert = UIAlertController(
            title: "错误",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "确定", style: .default))
        present(alert, animated: true)
    }
}

// 使用
let readerVC = EPUBReaderViewController()
readerVC.openExtractedEPUB(at: "/path/to/extracted-epub")
```

---

### 示例 2：读取自定义 HTML 文件夹

```swift
class CustomHTMLReaderViewController: UIViewController {
    private var httpServer: HTTPServer!
    private var navigator: EPUBNavigatorViewController!

    func openHTMLDirectory(at path: String) {
        Task {
            do {
                // 1. 创建 Container
                let directoryURL = URL(fileURLWithPath: path).fileURL!
                let container = try await DirectoryContainer(
                    directory: directoryURL
                )

                // 2. 扫描 HTML 文件
                let htmlFiles = container.entries
                    .filter { $0.string.hasSuffix(".xhtml") || $0.string.hasSuffix(".html") }
                    .sorted { $0.string < $1.string }

                guard !htmlFiles.isEmpty else {
                    throw NSError(domain: "没有找到 HTML 文件", code: -1)
                }

                // 3. 创建 Manifest
                let readingOrder = htmlFiles.map { href in
                    Link(
                        href: href.string,
                        mediaType: MediaType("application/xhtml+xml")!,
                        title: extractTitle(from: href.string)
                    )
                }

                let manifest = Manifest(
                    metadata: Metadata(
                        title: "HTML 文档",
                        languages: ["zh"]
                    ),
                    readingOrder: readingOrder
                )

                // 4. 创建 Publication
                let publication = Publication(
                    manifest: manifest,
                    container: container
                )

                // 5. 显示阅读器
                httpServer = GCDHTTPServer()
                try httpServer.start()

                navigator = try EPUBNavigatorViewController(
                    publication: publication,
                    initialLocation: nil,
                    config: .init(),
                    httpServer: httpServer
                )

                addChild(navigator)
                view.addSubview(navigator.view)
                navigator.view.frame = view.bounds

                print("✅ 成功加载 \(readingOrder.count) 个文件")

            } catch {
                showError(error)
            }
        }
    }

    private func extractTitle(from filename: String) -> String {
        URL(fileURLWithPath: filename)
            .deletingPathExtension()
            .lastPathComponent
            .replacingOccurrences(of: "-", with: " ")
            .capitalized
    }

    private func showError(_ error: Error) {
        print("❌ 错误: \(error)")
    }
}

// 使用
let readerVC = CustomHTMLReaderViewController()
readerVC.openHTMLDirectory(at: "/path/to/html-files")
```

---

## 八、常见问题

### Q1：解压后还需要 HTTPServer 吗？

**A**: 是的，仍然需要！

理由：
- WKWebView 需要通过 HTTP 访问资源
- HTTPServer 从 Container 读取文件
- 支持动态修改（注入 CSS、翻译等）

---

### Q2：可以直接用 file:// URL 吗？

**A**: 可以尝试，但有限制：

```swift
// 方法 1：loadFileURL (iOS 9+)
let fileURL = URL(fileURLWithPath: "/path/to/chapter.xhtml")
webView.loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())

// 优势: 不需要 Readium
// 劣势: 无法使用 Readium 的功能（翻页、目录、设置等）
```

---

### Q3：如何知道解压目录是否完整？

**A**: 检查必需文件：

```swift
func isValidEPUBDirectory(_ path: String) -> Bool {
    let url = URL(fileURLWithPath: path)

    // EPUB 必须有的文件
    let requiredFiles = [
        "META-INF/container.xml",
        // OPF 文件位置在 container.xml 中指定，所以只检查 container.xml
    ]

    for file in requiredFiles {
        let fileURL = url.appendingPathComponent(file)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            return false
        }
    }

    return true
}

// 使用
if isValidEPUBDirectory("/path/to/dir") {
    print("✅ 是有效的 EPUB 目录")
} else {
    print("❌ 不是完整的 EPUB 目录，使用方案 B")
}
```

---

### Q4：性能如何？

**性能对比**：

| 方案 | 加载速度 | 内存占用 |
|------|---------|---------|
| ZIP 直接读取 | ⚡ 快 | 💾 小 |
| 解压目录读取 | 🐌 稍慢 | 💾 中等 |

**建议**：
- 如果已经解压，直接用解压目录
- 如果还是 ZIP，不要先解压，直接用 ZIP

---

## 九、总结

### 三种方案对比

| 方案 | 适用场景 | 代码复杂度 | 功能完整度 |
|------|---------|----------|-----------|
| **方案 A：完整 EPUB 目录** | 有完整解压的 EPUB | ⭐ 简单 | ⭐⭐⭐ 完整 |
| **方案 B：自定义 Manifest** | 只有部分 HTML 文件 | ⭐⭐ 中等 | ⭐⭐ 基础 |
| **方案 C：单个文件** | 只有一个 HTML | ⭐ 简单 | ⭐ 基础 |

---

### 推荐方案

- ✅ **有完整 EPUB 目录** → 使用方案 A（最简单）
- ✅ **只有 XHTML 文件** → 使用方案 B（需要手动创建 Manifest）
- ✅ **只想显示一个文件** → 使用方案 C 或直接用 WKWebView

---

### 关键要点

1. ✅ Readium 支持读取解压后的目录（`DirectoryContainer`）
2. ✅ 仍然需要 HTTPServer（用于提供资源给 WKWebView）
3. ✅ 如果没有完整 EPUB 结构，需要手动创建 Manifest
4. ✅ Container、Manifest、Publication、HTTPServer、Navigator 五者缺一不可

---

希望这份指南能帮到你！有任何问题随时问我 🚀
