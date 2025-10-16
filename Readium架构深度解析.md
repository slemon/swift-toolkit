# Readium Swift Toolkit 架构深度解析

> 从 EPUB 文件打开到渲染的完整流程详解

---

## 目录
1. [架构总览](#架构总览)
2. [第一层：资源识别与获取](#第一层资源识别与获取-assetretriever)
3. [第二层：出版物解析](#第二层出版物解析-publicationopener)
4. [第三层：Publication 数据模型](#第三层publication-数据模型)
5. [第四层：渲染引擎](#第四层渲染引擎-epubnavigatorviewcontroller)
6. [关键设计模式](#关键设计模式)
7. [移植指南](#移植指南)

---

## 架构总览

### 完整流程图

```
用户选择 EPUB 文件
        ↓
┌──────────────────────────────────────────────────┐
│ 第一层：资源识别与获取 (ReadiumShared)             │
│ ◆ AssetRetriever                                 │
│   - FormatSniffer (格式嗅探)                      │
│   - ResourceFactory (资源工厂)                    │
│   - ArchiveOpener (ZIP 解压)                     │
│                                                  │
│ 输入：URL → 输出：Asset (Resource/Container)      │
└──────────────────────────────────────────────────┘
        ↓
┌──────────────────────────────────────────────────┐
│ 第二层：出版物解析 (ReadiumStreamer)              │
│ ◆ PublicationOpener                              │
│   ├─ ContentProtection (DRM 解锁)                │
│   └─ PublicationParser                           │
│       └─ EPUBParser                              │
│           ├─ EPUBContainerParser (container.xml)│
│           ├─ EPUBManifestParser (OPF)           │
│           ├─ EPUBMetadataParser (元数据)         │
│           ├─ EPUBEncryptionParser (加密)         │
│           └─ NavigationParser (导航/目录)        │
│                                                  │
│ 输入：Asset → 输出：Publication.Builder           │
└──────────────────────────────────────────────────┘
        ↓
┌──────────────────────────────────────────────────┐
│ 第三层：Publication 数据模型 (ReadiumShared)      │
│ ◆ Publication                                    │
│   ├─ Manifest (清单)                             │
│   │   ├─ Metadata (元数据)                       │
│   │   ├─ ReadingOrder (阅读顺序)                 │
│   │   ├─ Resources (资源列表)                    │
│   │   └─ TableOfContents (目录)                  │
│   ├─ Container (内容容器)                        │
│   │   └─ Resource (资源访问接口)                 │
│   └─ PublicationServices (服务)                  │
│       ├─ PositionsService (位置计算)             │
│       ├─ SearchService (搜索)                    │
│       ├─ ContentService (内容提取)               │
│       └─ CoverService (封面)                     │
│                                                  │
│ 输入：Builder → 输出：Publication 实例            │
└──────────────────────────────────────────────────┘
        ↓
┌──────────────────────────────────────────────────┐
│ 第四层：渲染引擎 (ReadiumNavigator)               │
│ ◆ EPUBNavigatorViewController                    │
│   ├─ EPUBNavigatorViewModel                      │
│   │   ├─ HTTPServer (本地服务器)                 │
│   │   ├─ ReadiumCSS (样式系统)                   │
│   │   └─ EPUBSettings (阅读设置)                 │
│   ├─ PaginationView (翻页容器)                   │
│   └─ EPUBSpreadView (页面视图)                   │
│       ├─ WKWebView (WebKit 渲染)                 │
│       ├─ JavaScript 注入                         │
│       └─ 用户交互处理                            │
│                                                  │
│ 输入：Publication → 输出：可交互的阅读界面         │
└──────────────────────────────────────────────────┘
        ↓
用户阅读、翻页、调整样式
```

---

## 第一层：资源识别与获取 (AssetRetriever)

### 职责
从 URL 识别文件格式，并提供统一的访问接口。

### 核心类

#### 1. **AssetRetriever**
**位置**: [Sources/Shared/Toolkit/Data/Asset/AssetRetriever.swift](Sources/Shared/Toolkit/Data/Asset/AssetRetriever.swift)

**关键代码**:
```swift
public final class AssetRetriever {
    private let formatSniffer: FormatSniffer      // 格式嗅探器
    private let resourceFactory: ResourceFactory  // 资源工厂
    private let archiveOpener: ArchiveOpener      // 归档打开器

    /// 从 URL 获取 Asset
    public func retrieve(url: AbsoluteURL, hints: FormatHints) async
        -> Result<Asset, AssetRetrieveURLError>
}
```

**工作流程**:
```
1. openResource(at: url)
   ↓ 根据 URL scheme (file://, http://) 创建 Resource

2. fill(hints: hints)
   ↓ 提取文件扩展名、MIME 类型等提示信息

3. formatSniffer.sniffHints(hints)
   ↓ 嗅探格式（检查文件头、扩展名、MIME 类型）

4. tryOpenArchive(resource, format)
   ↓ 如果是 ZIP 格式，解压为 Container

5. refine(format, asset)
   ↓ 递归细化格式（zip → zip+epub）

6. return Asset(.resource 或 .container)
```

---

#### 2. **Asset** - 资源抽象
**位置**: [Sources/Shared/Toolkit/Data/Asset/Asset.swift](Sources/Shared/Toolkit/Data/Asset/Asset.swift)

```swift
/// Asset 是单个资源或资源容器的抽象
public enum Asset: AssetProtocol {
    case resource(ResourceAsset)  // 单个文件（如 PDF）
    case container(ContainerAsset) // 容器（如 EPUB ZIP）

    public var format: Format  // 文件格式
}

/// 单个资源
public struct ResourceAsset {
    public var resource: Resource  // 资源访问接口
    public var format: Format
}

/// 容器资源
public struct ContainerAsset {
    public var container: Container  // 容器访问接口
    public var format: Format
}
```

**关键概念**:
- **Resource**: 对单个文件的抽象（可以是本地文件、HTTP 资源、内存数据）
- **Container**: 对多个文件的抽象（如 ZIP、目录）
- **Format**: 文件格式描述（MediaType + Specifications）

---

#### 3. **FormatSniffer** - 格式嗅探
通过多种线索识别文件格式：
- 文件扩展名 (`.epub`)
- MIME 类型 (`application/epub+zip`)
- 文件头魔数 (`PK\x03\x04` for ZIP)
- 容器结构（EPUB 必须有 `META-INF/container.xml`）

---

#### 4. **ArchiveOpener** - ZIP 解压
将 EPUB ZIP 文件解压为 `Container`：
```swift
/// 打开 ZIP 归档
public func open(resource: Resource, format: Format) async
    -> Result<ContainerAsset?, ArchiveOpenError>
```

支持两种 ZIP 实现：
- **ZIPFoundation** (Apple 官方)
- **Minizip** (更快，跨平台)

---

### 第一层输出

```swift
// 示例：打开一个 EPUB 文件
let retriever = AssetRetriever(httpClient: DefaultHTTPClient())
let asset = try await retriever.retrieve(url: fileURL).get()

// asset.format.specifications 包含: ["zip", "epub"]
// asset 类型: .container(ContainerAsset)
// asset.container 可以访问 ZIP 内的所有文件
```

---

## 第二层：出版物解析 (PublicationOpener)

### 职责
将 Asset 解析为 Publication 数据模型。

### 核心类

#### 1. **PublicationOpener**
**位置**: [Sources/Streamer/PublicationOpener.swift](Sources/Streamer/PublicationOpener.swift)

**关键代码**:
```swift
public class PublicationOpener {
    private let parser: PublicationParser         // 出版物解析器
    private let contentProtections: [ContentProtection]  // DRM 保护

    public func open(
        asset: Asset,
        allowUserInteraction: Bool,
        credentials: String?,
        warnings: WarningLogger?
    ) async -> Result<Publication, PublicationOpenError>
}
```

**工作流程**:
```
1. 遍历 contentProtections（DRM 解锁）
   ↓ 如果文件加密，尝试解锁

2. parser.parse(asset: asset)
   ↓ 调用具体的解析器（EPUBParser, PDFParser 等）

3. 获得 Publication.Builder
   ↓ 应用自定义转换（onCreatePublication）

4. builder.build()
   ↓ 构建最终的 Publication 实例

5. return Publication
```

---

#### 2. **EPUBParser** - EPUB 专用解析器
**位置**: [Sources/Streamer/Parser/EPUB/EPUBParser.swift](Sources/Streamer/Parser/EPUB/EPUBParser.swift)

**核心逻辑**:
```swift
public final class EPUBParser: PublicationParser {
    public func parse(asset: Asset, warnings: WarningLogger?) async
        -> Result<Publication.Builder, PublicationParseError> {

        // 1. 检查格式是否为 EPUB
        guard asset.format.conformsTo(.epub) else {
            return .failure(.formatNotSupported)
        }

        // 2. 解析加密信息 (encryption.xml)
        let encryptions = try? EPUBEncryptionParser(container: container)
            .parseEncryptions()

        // 3. 解析 Manifest (OPF 文件)
        let manifest = try await EPUBManifestParser(
            container: asset.container,
            encryptions: encryptions
        ).parseManifest()

        // 4. 创建去混淆器（用于字体去混淆）
        let deobfuscator = EPUBDeobfuscator(
            publicationId: manifest.metadata.identifier,
            encryptions: encryptions
        )

        // 5. 返回 Builder
        return .success(Publication.Builder(
            manifest: manifest,
            container: container.map { url, resource in
                deobfuscator.deobfuscate(resource: resource, at: url)
            },
            servicesBuilder: .init(
                positions: EPUBPositionsService.makeFactory(),
                search: StringSearchService.makeFactory()
            )
        ))
    }
}
```

---

#### 3. **EPUBManifestParser** - 核心解析逻辑
**位置**: [Sources/Streamer/Parser/EPUB/EPUBManifestParser.swift](Sources/Streamer/Parser/EPUB/EPUBManifestParser.swift)

**EPUB 解析步骤**:

```
┌─────────────────────────────────────────────┐
│ Step 1: EPUBContainerParser                 │
│ 解析: META-INF/container.xml                │
│ 目的: 找到 OPF 文件位置                      │
│ 示例: <rootfile full-path="OEBPS/content.opf"/> │
└─────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────┐
│ Step 2: OPFParser                           │
│ 解析: content.opf (Package Document)        │
│ 提取:                                        │
│  ◆ <metadata> → Metadata (标题、作者...)    │
│  ◆ <manifest> → Resources (所有文件列表)    │
│  ◆ <spine> → ReadingOrder (阅读顺序)        │
│  ◆ <guide> → Landmarks (地标/快速导航)      │
└─────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────┐
│ Step 3: NavigationParser                    │
│ 解析: toc.ncx (EPUB 2) 或 nav.xhtml (EPUB 3)│
│ 提取:                                        │
│  ◆ Table of Contents (目录树)               │
│  ◆ Page List (页码列表)                     │
│  ◆ Landmarks (地标)                         │
└─────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────┐
│ Step 4: 构建 Manifest                       │
│ 组合所有解析结果为统一的 Manifest 对象       │
└─────────────────────────────────────────────┘
```

**代码示例**:
```swift
final class EPUBManifestParser {
    func parseManifest() async throws -> Manifest {
        // 1. 找到 OPF 文件
        let opfHREF = try await EPUBContainerParser(container: container)
            .parseOPFHREF()

        // 2. 解析 OPF
        let opfPackage = try await OPFParser(
            container: container,
            opfHREF: opfHREF,
            encryptions: encryptions
        ).parsePublication()

        // 3. 解析导航文档
        let collections = await parseNavigationDocument(
            in: container,
            links: opfPackage.readingOrder + opfPackage.resources
        )

        // 4. 构建 Manifest
        return Manifest(
            metadata: opfPackage.metadata,
            readingOrder: opfPackage.readingOrder,
            resources: opfPackage.resources,
            subcollections: collections  // toc, landmarks, pageList
        )
    }
}
```

---

### OPF 文件结构示例

```xml
<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">

  <!-- 元数据 -->
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>示例书籍</dc:title>
    <dc:creator>作者名</dc:creator>
    <dc:language>zh-CN</dc:language>
    <dc:identifier>urn:uuid:12345</dc:identifier>
  </metadata>

  <!-- 清单（所有文件） -->
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="chapter1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
    <item id="chapter2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
    <item id="css" href="styles.css" media-type="text/css"/>
    <item id="cover" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>
  </manifest>

  <!-- Spine（阅读顺序） -->
  <spine>
    <itemref idref="chapter1"/>
    <itemref idref="chapter2"/>
  </spine>

  <!-- Guide（快速导航，EPUB 2） -->
  <guide>
    <reference type="cover" title="封面" href="cover.xhtml"/>
    <reference type="toc" title="目录" href="nav.xhtml"/>
  </guide>

</package>
```

---

### 第二层输出

```swift
// Publication.Builder 包含:
Publication.Builder(
    manifest: Manifest(
        metadata: Metadata(
            title: "示例书籍",
            authors: [Contributor(name: "作者名")],
            identifier: "urn:uuid:12345",
            language: "zh-CN"
        ),
        readingOrder: [
            Link(href: "chapter1.xhtml", mediaType: "application/xhtml+xml"),
            Link(href: "chapter2.xhtml", mediaType: "application/xhtml+xml")
        ],
        resources: [
            Link(href: "nav.xhtml", rels: [.contents]),
            Link(href: "styles.css", mediaType: "text/css"),
            Link(href: "cover.jpg", rels: [.cover])
        ],
        tableOfContents: [
            Link(href: "chapter1.xhtml", title: "第一章"),
            Link(href: "chapter2.xhtml", title: "第二章")
        ]
    ),
    container: Container(/* 访问 EPUB 内文件 */),
    servicesBuilder: PublicationServicesBuilder(/* 服务工厂 */)
)
```

---

## 第三层：Publication 数据模型

### 职责
提供对出版物内容的统一访问接口。

### 核心结构

#### 1. **Publication** - 出版物主类
**位置**: [Sources/Shared/Publication/Publication.swift](Sources/Shared/Publication/Publication.swift)

```swift
public class Publication: Closeable {
    // 清单数据
    public var manifest: Manifest
    public var metadata: Metadata         // 元数据
    public var readingOrder: [Link]       // 阅读顺序（章节列表）
    public var resources: [Link]          // 资源列表（CSS, 图片等）
    public var tableOfContents: [Link]    // 目录

    // 内容访问
    private let container: Container
    public func get(_ link: Link) -> Resource?  // 获取资源
    public func get(_ href: String) -> Resource?

    // 服务
    private let services: [PublicationService]
    public func findService<T>(_ type: T.Type) -> T?
}
```

---

#### 2. **Manifest** - 清单
出版物的"说明书"，包含所有元数据和资源索引。

```swift
public struct Manifest {
    public var metadata: Metadata
    public var readingOrder: [Link]
    public var resources: [Link]
    public var tableOfContents: [Link]
    public var subcollections: [String: [PublicationCollection]]

    // 便捷方法
    public func linkWithHREF(_ href: String) -> Link?
    public func linkWithRel(_ rel: LinkRelation) -> Link?
}
```

---

#### 3. **Metadata** - 元数据
书籍的基本信息。

```swift
public struct Metadata {
    public var identifier: String?        // ISBN, UUID
    public var title: String              // 标题
    public var subtitle: String?          // 副标题
    public var authors: [Contributor]     // 作者
    public var translators: [Contributor] // 译者
    public var publishers: [Contributor]  // 出版社
    public var languages: [Language]      // 语言
    public var published: Date?           // 出版日期
    public var description: String?       // 简介
    public var subjects: [Subject]        // 主题/分类

    // EPUB 特定
    public var readingProgression: ReadingProgression  // LTR, RTL
    public var presentation: Presentation  // 固定布局 or 回流式
}
```

---

#### 4. **Link** - 链接/资源
指向出版物中的一个资源。

```swift
public struct Link {
    public var href: String               // 相对路径
    public var mediaType: MediaType?      // MIME 类型
    public var title: String?             // 标题
    public var rels: [LinkRelation]       // 关系（cover, contents...）
    public var properties: Properties     // 额外属性
    public var duration: Double?          // 时长（音频）
    public var templated: Bool            // 是否为模板链接

    // 便捷方法
    public func url() -> AnyURL
}
```

---

#### 5. **Container** - 内容容器
提供对 EPUB ZIP 内文件的访问。

```swift
public protocol Container: Closeable {
    var sourceURL: AbsoluteURL? { get }
    var entries: Set<AnyURL> { get }  // 所有文件列表

    /// 获取指定路径的资源
    subscript(url: any URLConvertible) -> Resource? { get }
}

// 使用示例
let resource = container["chapter1.xhtml"]
let html = try await resource?.readAsString().get()
```

---

#### 6. **Resource** - 资源访问接口
对单个文件内容的抽象。

```swift
public protocol Resource: Streamable {
    var sourceURL: AbsoluteURL? { get }
    func properties() async -> ReadResult<ResourceProperties>
}

// 读取方式
extension Resource {
    func read() async -> ReadResult<Data>  // 读取全部
    func readAsString() async -> ReadResult<String>
    func stream(range: Range<UInt64>?) async -> ReadResult<Void>
}
```

---

#### 7. **PublicationService** - 出版物服务
为 Publication 提供附加功能。

**内置服务**:

##### **PositionsService** - 位置计算
```swift
public protocol PositionsService: PublicationService {
    func positionsByReadingOrder() async -> ReadResult<[[Locator]]>
}

// 使用
let positions = try await publication.positionsByReadingOrder().get()
// positions[0] = Chapter 1 的所有位置点
// positions[1] = Chapter 2 的所有位置点
```

##### **SearchService** - 全文搜索
```swift
public protocol SearchService: PublicationService {
    func search(query: String, options: SearchOptions?) async
        -> AsyncStream<SearchResult>
}

// 使用
for await result in publication.search(query: "Readium") {
    print("找到: \(result.locator.text)")
}
```

##### **ContentService** - 内容提取
```swift
public protocol ContentService: PublicationService {
    func content(from locator: Locator) async throws -> ContentIterator
}

// 用于提取纯文本，例如 TTS 或索引
```

##### **CoverService** - 封面
```swift
public protocol CoverService: PublicationService {
    func cover() async -> Image?
}
```

---

### Publication.Builder 模式

```swift
public struct Builder {
    private var manifest: Manifest
    private var container: Container
    private var servicesBuilder: PublicationServicesBuilder

    public mutating func apply(_ transform: Transform?)
    public func build() -> Publication
}

// Transform 允许在构建前修改组件
public typealias Transform = (
    _ manifest: inout Manifest,
    _ container: inout Container,
    _ services: inout PublicationServicesBuilder
) -> Void
```

**使用场景**:
```swift
let builder = Publication.Builder(manifest: ..., container: ...)

builder.apply { manifest, container, services in
    // 1. 修改 Manifest（如添加自定义元数据）
    manifest.metadata.title = "修改后的标题"

    // 2. 包装 Container（如添加翻译、解密）
    container = TransformingContainer(container: container) { href, resource in
        translateResource(resource)
    }

    // 3. 添加自定义服务
    services.set(MyCustomService.self) { context in
        MyCustomService(publication: context.publication)
    }
}

let publication = builder.build()
```

---

### 第三层输出

```swift
// 最终的 Publication 实例
let publication: Publication = builder.build()

// 访问元数据
print(publication.metadata.title)
print(publication.metadata.authors.first?.name)

// 访问章节
for link in publication.readingOrder {
    print("章节: \(link.title ?? link.href)")
}

// 获取资源内容
let chapter1 = publication.get("chapter1.xhtml")
let html = try await chapter1?.readAsString().get()

// 使用服务
let positions = try await publication.positionsByReadingOrder().get()
let searchResults = publication.search(query: "关键词")
```

---

## 第四层：渲染引擎 (EPUBNavigatorViewController)

### 职责
将 Publication 内容渲染到屏幕上，处理用户交互。

### 核心架构

```
EPUBNavigatorViewController (主控制器)
    ↓
EPUBNavigatorViewModel (业务逻辑)
    ├─ HTTPServer (提供 EPUB 内容)
    ├─ ReadiumCSS (样式系统)
    └─ EPUBSettings (阅读设置)
    ↓
PaginationView (翻页容器，UIPageViewController 替代)
    ↓
EPUBSpreadView (单页/双页视图)
    ├─ EPUBReflowableSpreadView (回流式)
    └─ EPUBFixedSpreadView (固定布局)
        ↓
    WKWebView (WebKit 渲染)
        ├─ HTML 内容
        ├─ Readium CSS 样式
        └─ JavaScript 交互
```

---

### 核心类详解

#### 1. **EPUBNavigatorViewController**
**位置**: [Sources/Navigator/EPUB/EPUBNavigatorViewController.swift](Sources/Navigator/EPUB/EPUBNavigatorViewController.swift)

**职责**:
- 管理阅读器生命周期
- 协调翻页逻辑
- 跟踪当前位置
- 处理用户输入

**关键属性**:
```swift
public class EPUBNavigatorViewController: UIViewController {
    public let publication: Publication
    public private(set) var currentLocation: Locator?  // 当前位置

    private let viewModel: EPUBNavigatorViewModel
    private let readingOrder: [Link]
    private var spreads: [EPUBSpread] = []  // 当前加载的页面
    private var paginationView: PaginationView?
}
```

**初始化**:
```swift
public init(
    publication: Publication,
    initialLocation: Locator?,  // 起始位置
    config: Configuration = .init(),
    httpServer: HTTPServer
) throws {
    // 1. 检查 Publication 是否被 DRM 限制
    guard !publication.isRestricted else {
        throw EPUBError.publicationRestricted
    }

    // 2. 创建 ViewModel
    let viewModel = try EPUBNavigatorViewModel(
        publication: publication,
        config: config,
        httpServer: httpServer
    )

    // 3. 初始化
    self.viewModel = viewModel
    self.currentLocation = initialLocation
    self.readingOrder = publication.readingOrder
}
```

**状态机**:
```swift
private enum State {
    case initializing  // 初始化中
    case idle          // 空闲，可以交互
    case loading       // 加载页面中
    case jumping       // 跳转到新位置
    case moving        // 翻页中
}
```

---

#### 2. **EPUBNavigatorViewModel**
**位置**: [Sources/Navigator/EPUB/EPUBNavigatorViewModel.swift](Sources/Navigator/EPUB/EPUBNavigatorViewModel.swift)

**职责**:
- 启动 HTTP 服务器
- 管理 Readium CSS
- 注入 JavaScript
- 处理阅读设置

**关键代码**:
```swift
final class EPUBNavigatorViewModel {
    let publication: Publication
    let config: Configuration
    private let httpServer: HTTPServer
    private(set) var publicationBaseURL: HTTPURL!  // 章节的基础 URL
    let assetsURL: HTTPURL                         // 静态资源 URL

    init(publication: Publication, config: Configuration, httpServer: HTTPServer) throws {
        // 1. 在 HTTP 服务器上提供出版物内容
        publicationBaseURL = try httpServer.serve(
            at: UUID().uuidString,  // 随机端点
            publication: publication
        )
        // 结果: http://localhost:8080/{uuid}/chapter1.xhtml

        // 2. 提供静态资源（Readium CSS, JavaScript）
        assetsURL = httpServer.serve(
            at: "readium",
            contentsOf: Bundle.module.resourceURL!
                .appendingPath("Assets/Static")
        )
        // 结果: http://localhost:8080/readium/readium-css/...

        // 3. 注入 Readium CSS
        try httpServer.transformResources(at: endpoint) { href, resource in
            self.injectReadiumCSS(in: resource, at: href)
        }
    }
}
```

**Readium CSS 注入**:
```swift
private func injectReadiumCSS(in resource: Resource, at href: AnyURL) -> Resource {
    guard href.string.hasSuffix(".xhtml") || href.string.hasSuffix(".html") else {
        return resource
    }

    return resource.mapAsString { html in
        // 在 <head> 中注入 CSS 链接
        let cssLinks = """
        <link rel="stylesheet" href="\(assetsURL)/readium-css/ReadiumCSS-before.css">
        <link rel="stylesheet" href="\(assetsURL)/readium-css/ReadiumCSS-default.css">
        <link rel="stylesheet" href="\(assetsURL)/readium-css/ReadiumCSS-after.css">
        """

        return html.replacingOccurrences(
            of: "</head>",
            with: "\(cssLinks)</head>"
        )
    }
}
```

---

#### 3. **HTTPServer** - 本地服务器
**为什么需要 HTTP 服务器？**

EPUB 是 ZIP 压缩包，内部的 HTML 文件通过相对路径引用 CSS、图片等资源：
```html
<!-- chapter1.xhtml -->
<link rel="stylesheet" href="../styles/main.css">
<img src="../images/cover.jpg">
```

WKWebView 无法直接加载 ZIP 内的文件，必须通过 HTTP 协议：
```
file:///path/to/epub.zip/chapter1.xhtml  ❌ 不支持
http://localhost:8080/{uuid}/chapter1.xhtml  ✅ 支持
```

**实现**:
```swift
public protocol HTTPServer {
    /// 在指定端点提供出版物内容
    func serve(
        at endpoint: String,
        publication: Publication,
        onFailure: @escaping (Request, ReadError) -> Void
    ) throws -> HTTPURL

    /// 在指定端点提供文件夹内容
    func serve(
        at endpoint: String,
        contentsOf directory: FileURL
    ) -> HTTPURL

    /// 转换资源（用于注入 CSS）
    func transformResources(
        at endpoint: String,
        transformer: @escaping ResourceTransformer
    ) throws
}
```

**GCDWebServer 实现** (推荐):
```swift
import ReadiumAdapterGCDWebServer

let httpServer = GCDHTTPServer()
try httpServer.start()
// 监听: http://127.0.0.1:随机端口
```

---

#### 4. **ReadiumCSS** - 样式系统
**位置**: [Sources/Navigator/EPUB/CSS/ReadiumCSS.swift](Sources/Navigator/EPUB/CSS/ReadiumCSS.swift)

**职责**:
- 提供可定制的阅读样式
- 响应用户偏好（字体大小、颜色、行距）
- 支持 RTL、垂直书写

**CSS 架构**:
```
ReadiumCSS-before.css   (最高优先级，覆盖出版商样式)
    ↓
Publication CSS         (出版商原始样式)
    ↓
ReadiumCSS-default.css  (默认样式)
    ↓
ReadiumCSS-after.css    (最低优先级)
```

**CSS 变量** (通过 JavaScript 动态设置):
```css
:root {
  --USER__fontSize: 1.2em;        /* 字体大小 */
  --USER__fontFamily: serif;      /* 字体 */
  --USER__textColor: #000000;     /* 文字颜色 */
  --USER__backgroundColor: #FFFFFF; /* 背景色 */
  --USER__lineHeight: 1.5;        /* 行高 */
  --USER__wordSpacing: 0.1em;     /* 词间距 */
  --USER__paraSpacing: 1.5em;     /* 段间距 */
}
```

**应用偏好**:
```swift
class ReadiumCSS {
    func update(with settings: EPUBSettings) {
        var properties: [String: String] = [:]

        if let fontSize = settings.fontSize {
            properties["--USER__fontSize"] = "\(fontSize)em"
        }

        if let theme = settings.theme {
            switch theme {
            case .light:
                properties["--USER__backgroundColor"] = "#FFFFFF"
                properties["--USER__textColor"] = "#000000"
            case .dark:
                properties["--USER__backgroundColor"] = "#000000"
                properties["--USER__textColor"] = "#FFFFFF"
            case .sepia:
                properties["--USER__backgroundColor"] = "#F4ECD8"
                properties["--USER__textColor"] = "#5B4636"
            }
        }

        // 通过 JavaScript 应用
        applyProperties(properties)
    }
}
```

---

#### 5. **EPUBSpreadView** - 页面视图
**位置**: [Sources/Navigator/EPUB/EPUBSpreadView.swift](Sources/Navigator/EPUB/EPUBSpreadView.swift)

**职责**:
- 包装 WKWebView
- 加载章节 HTML
- 注入 JavaScript
- 处理用户交互

**子类**:

##### **EPUBReflowableSpreadView** - 回流式（可调整字体大小）
```swift
class EPUBReflowableSpreadView: EPUBSpreadView {
    func loadSpread() {
        // 1. 构建 HTML
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <link rel="stylesheet" href="\(assetsURL)/readium-css/ReadiumCSS-before.css">
            \(spread.links.map { linkHTML($0) }.joined())
        </head>
        <body>
            <!-- 章节内容通过 iframe 加载 -->
        </body>
        </html>
        """

        // 2. 加载到 WebView
        webView.loadHTMLString(html, baseURL: publicationBaseURL)
    }

    private func linkHTML(_ link: Link) -> String {
        """
        <iframe src="\(publicationBaseURL)/\(link.href)"
                seamless="seamless"
                sandbox="allow-same-origin allow-scripts">
        </iframe>
        """
    }
}
```

##### **EPUBFixedSpreadView** - 固定布局（如漫画）
```swift
class EPUBFixedSpreadView: EPUBSpreadView {
    func loadSpread() {
        // 直接加载 XHTML 文件，不使用 iframe
        let url = publicationBaseURL.appendingPath(spread.links[0].href)
        webView.load(URLRequest(url: url))
    }
}
```

---

#### 6. **JavaScript 注入**
**位置**: [Sources/Navigator/EPUB/Scripts/src/](Sources/Navigator/EPUB/Scripts/src/)

**核心脚本**:
- **index-reflowable.js** - 回流式功能
- **index-fixed.js** - 固定布局功能
- **decorator.js** - 高亮、下划线装饰
- **selection.js** - 文本选择
- **keyboard.js** - 键盘导航

**注入方式**:
```swift
let script = WKUserScript(
    source: javascriptCode,
    injectionTime: .atDocumentEnd,
    forMainFrameOnly: false
)
webView.configuration.userContentController.addUserScript(script)
```

**JavaScript ↔ Swift 通信**:
```swift
// JavaScript 调用 Swift
window.webkit.messageHandlers.readium.postMessage({
    type: "tap",
    x: 100,
    y: 200
});

// Swift 接收
class EPUBSpreadView: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController,
                                didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else {
            return
        }

        switch type {
        case "tap":
            let x = body["x"] as! Double
            let y = body["y"] as! Double
            delegate?.spreadView(self, didTapAt: CGPoint(x: x, y: y))
        // ...
        }
    }
}
```

---

### 渲染流程详解

```
┌─────────────────────────────────────────────────────┐
│ 1. 用户打开书籍                                      │
└─────────────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────────────┐
│ 2. EPUBNavigatorViewController.init()               │
│    ◆ 创建 EPUBNavigatorViewModel                    │
│    ◆ 启动 HTTPServer                                │
│    ◆ Serve publication at http://localhost:8080/uuid│
└─────────────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────────────┐
│ 3. viewDidLoad() → initialize()                     │
│    ◆ 创建 PaginationView (翻页容器)                 │
│    ◆ 加载位置列表 (positionsByReadingOrder)         │
│    ◆ 调用 _reloadSpreads(at: initialLocation)       │
└─────────────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────────────┐
│ 4. _reloadSpreads()                                 │
│    ◆ 根据 currentLocation 计算需要显示的 Spread      │
│    ◆ 创建 EPUBSpreadView 实例                       │
│    ◆ 添加到 PaginationView                          │
└─────────────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────────────┐
│ 5. EPUBSpreadView.loadSpread()                      │
│    ◆ 构建 HTML (包含 Readium CSS 链接)              │
│    ◆ webView.loadHTMLString(html, baseURL: ...)     │
└─────────────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────────────┐
│ 6. WKWebView 渲染                                    │
│    ◆ 请求 http://localhost:8080/uuid/chapter1.xhtml │
│    ◆ HTTPServer 从 Container 读取资源                │
│    ◆ 注入 Readium CSS                               │
│    ◆ 返回 HTML 给 WebView                           │
└─────────────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────────────┐
│ 7. JavaScript 初始化                                 │
│    ◆ 执行 index-reflowable.js                       │
│    ◆ 设置消息处理器 (Swift ↔ JS 通信)               │
│    ◆ 应用 CSS 变量 (字体大小、主题等)                │
└─────────────────────────────────────────────────────┘
        ↓
┌─────────────────────────────────────────────────────┐
│ 8. webViewDidFinishLoad                             │
│    ◆ 调用 delegate.spreadViewDidLoad()              │
│    ◆ 更新 currentLocation                           │
│    ◆ 通知 delegate.locationDidChange()              │
└─────────────────────────────────────────────────────┘
        ↓
用户可以阅读、翻页、调整样式
```

---

### 用户交互处理

#### **翻页**
```swift
// 用户滑动翻页
func go(to direction: Direction) async -> Bool {
    state = .moving

    // 计算下一页的 Locator
    let nextLocator = calculateNextLocator(from: currentLocation, direction: direction)

    // 重新加载 Spreads
    await _reloadSpreads(at: nextLocator)

    state = .idle
    return true
}
```

#### **跳转到位置**
```swift
public func go(to locator: Locator) async -> Bool {
    state = .jumping

    // 找到包含该 Locator 的 Spread
    await _reloadSpreads(at: locator)

    // 在 WebView 中滚动到精确位置
    if let progression = locator.locations.progression {
        await evaluateScript("scrollToProgression(\(progression))")
    }

    state = .idle
    return true
}
```

#### **调整样式**
```swift
public func submitPreferences(_ preferences: EPUBPreferences) {
    viewModel.submitPreferences(preferences)

    // 重新加载所有页面以应用新样式
    Task {
        await _reloadSpreads(at: currentLocation, force: true)
    }
}
```

---

## 关键设计模式

### 1. **Builder 模式**
用于构建复杂的 `Publication` 对象。

```swift
Publication.Builder
    .withManifest(manifest)
    .withContainer(container)
    .apply(customTransform)
    .build()
```

---

### 2. **装饰器模式**
`TransformingResource` 和 `TransformingContainer` 允许在不修改原始资源的情况下转换内容。

```swift
let translatedContainer = TransformingContainer(originalContainer) { href, resource in
    translateResource(resource, from: "en", to: "zh")
}
```

---

### 3. **服务定位器模式**
`Publication` 通过 `PublicationService` 提供可扩展功能。

```swift
let searchService = publication.findService(SearchService.self)
let results = await searchService?.search(query: "keyword")
```

---

### 4. **策略模式**
不同格式使用不同的 Parser：

```swift
let parser = CompositePublicationParser(parsers: [
    EPUBParser(),
    PDFParser(),
    AudiobookParser()
])
```

---

### 5. **委托模式**
`EPUBNavigatorViewController` 通过 Delegate 与外部通信：

```swift
public protocol EPUBNavigatorDelegate {
    func navigator(_ navigator: EPUBNavigatorViewController,
                   locationDidChange locator: Locator)

    func navigator(_ navigator: EPUBNavigatorViewController,
                   didTapAt point: CGPoint)
}
```

---

### 6. **MVVM 模式**
`EPUBNavigatorViewController` (View) + `EPUBNavigatorViewModel` (ViewModel)

---

## 移植指南

### 最小集成（仅阅读功能）

#### **1. 添加依赖**
```swift
// Package.swift
dependencies: [
    .product(name: "ReadiumShared", package: "swift-toolkit"),
    .product(name: "ReadiumStreamer", package: "swift-toolkit"),
    .product(name: "ReadiumNavigator", package: "swift-toolkit"),
    .product(name: "ReadiumAdapterGCDWebServer", package: "swift-toolkit")
]
```

---

#### **2. 初始化 Readium**
```swift
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import ReadiumAdapterGCDWebServer

class ReadiumManager {
    let httpServer: HTTPServer
    let assetRetriever: AssetRetriever
    let publicationOpener: PublicationOpener

    init() {
        // HTTP 服务器
        httpServer = GCDHTTPServer()
        try! httpServer.start()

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
}
```

---

#### **3. 打开 EPUB**
```swift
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
```

---

#### **4. 创建阅读器**
```swift
func showReader(publication: Publication) throws {
    let navigator = try EPUBNavigatorViewController(
        publication: publication,
        initialLocation: nil,
        config: .init(),
        httpServer: httpServer
    )

    navigator.delegate = self

    // 添加到视图层次
    addChild(navigator)
    view.addSubview(navigator.view)
    navigator.view.frame = view.bounds
}
```

---

#### **5. 处理事件**
```swift
extension MyViewController: EPUBNavigatorDelegate {
    func navigator(_ navigator: EPUBNavigatorViewController,
                   locationDidChange locator: Locator) {
        // 保存阅读进度
        saveProgress(locator)

        // 更新 UI（如页码）
        updatePageLabel(locator.locations.totalProgression)
    }

    func navigator(_ navigator: EPUBNavigatorViewController,
                   didTapAt point: CGPoint) {
        // 显示/隐藏工具栏
        toggleToolbar()
    }
}
```

---

### 进阶功能

#### **书签**
```swift
// 保存当前位置为书签
let bookmark = navigator.currentLocation

// 跳转到书签
await navigator.go(to: bookmark)
```

---

#### **高亮**
```swift
// 添加高亮
let decoration = Decoration(
    id: UUID().uuidString,
    locator: selectedLocator,
    style: .highlight(tint: .yellow)
)

navigator.apply(decorations: [decoration])

// 移除高亮
navigator.apply(decorations: [])
```

---

#### **搜索**
```swift
let searchService = publication.findService(SearchService.self)

for await result in searchService.search(query: "Readium") {
    print("找到: \(result.locator.text)")

    // 跳转到搜索结果
    await navigator.go(to: result.locator)
}
```

---

#### **阅读设置**
```swift
var preferences = EPUBPreferences()

// 字体大小
preferences.fontSize = 1.5

// 主题
preferences.theme = .dark

// 字体
preferences.fontFamily = .serif

// 应用
navigator.submitPreferences(preferences)
```

---

## 总结

### Readium 的核心优势

1. ✅ **模块化设计** - 每一层职责清晰，可独立使用
2. ✅ **可扩展性** - Builder、Service、Transformer 模式支持自定义
3. ✅ **高性能** - 异步加载、缓存、预加载
4. ✅ **标准兼容** - 完整支持 EPUB 2/3 标准
5. ✅ **用户体验** - Readium CSS 提供可定制的阅读体验

---

### 关键文件速查表

| 功能 | 文件路径 |
|------|---------|
| **第一层：资源获取** |
| Asset 定义 | `Sources/Shared/Toolkit/Data/Asset/Asset.swift` |
| AssetRetriever | `Sources/Shared/Toolkit/Data/Asset/AssetRetriever.swift` |
| **第二层：解析** |
| PublicationOpener | `Sources/Streamer/PublicationOpener.swift` |
| EPUBParser | `Sources/Streamer/Parser/EPUB/EPUBParser.swift` |
| EPUBManifestParser | `Sources/Streamer/Parser/EPUB/EPUBManifestParser.swift` |
| **第三层：数据模型** |
| Publication | `Sources/Shared/Publication/Publication.swift` |
| Manifest | `Sources/Shared/Publication/Manifest.swift` |
| Container | `Sources/Shared/Toolkit/Data/Container/Container.swift` |
| Resource | `Sources/Shared/Toolkit/Data/Resource/Resource.swift` |
| **第四层：渲染** |
| EPUBNavigatorViewController | `Sources/Navigator/EPUB/EPUBNavigatorViewController.swift` |
| EPUBNavigatorViewModel | `Sources/Navigator/EPUB/EPUBNavigatorViewModel.swift` |
| EPUBSpreadView | `Sources/Navigator/EPUB/EPUBSpreadView.swift` |
| ReadiumCSS | `Sources/Navigator/EPUB/CSS/ReadiumCSS.swift` |

---

**现在你已经掌握了 Readium 从文件打开到渲染的完整架构！** 🚀

可以开始移植到你的 App 了。如有具体问题，欢迎随时询问！
