# EPUB 阅读能力移植指南

## 项目概览

这是 **Readium Swift Toolkit** - 一个专业的电子书阅读开源库，支持 EPUB 2/3、PDF、有声书等多种格式。你想要移植的是其中的 **EPUB 阅读能力**。

## 一、核心架构分析

Readium Swift Toolkit 采用模块化设计，包含以下核心模块：

### 1. **ReadiumShared** - 核心基础层
- **作用**：提供通用数据模型和工具
- **关键组件**：
  - `Publication` - 出版物模型（表示一本书）
  - `Link` - 资源链接（章节、图片等）
  - `Manifest` - 书籍清单
  - `Locator` - 位置定位器（书签、进度）
  - `Asset` - 文件资源抽象
  - `Container` - 内容容器（访问 ZIP 内的文件）
- **依赖**：
  - SwiftSoup（HTML/XML 解析）
  - Zip/ZIPFoundation（ZIP 文件处理）
  - Fuzi（XML 解析）

### 2. **ReadiumStreamer** - 解析层
- **作用**：解析 EPUB 文件，将其转换为 `Publication` 对象
- **关键组件**：
  - `EPUBParser` - EPUB 格式解析器
  - `EPUBMetadataParser` - 元数据解析（标题、作者等）
  - `EPUBManifestParser` - 清单解析（目录结构）
  - `EPUBContainerParser` - 容器解析
  - `EPUBEncryptionParser` - 加密信息解析
  - `PublicationOpener` - 出版物打开器
  - `AssetRetriever` - 资源获取器
- **解析流程**：
  ```
  EPUB 文件 → AssetRetriever → EPUBParser → Publication 对象
  ```

### 3. **ReadiumNavigator** - 渲染层
- **作用**：将 `Publication` 内容渲染到屏幕上供用户阅读
- **关键组件**：
  - `EPUBNavigatorViewController` - EPUB 阅读器视图控制器（UIKit）
  - `EPUBReflowableSpreadView` - 回流式 EPUB 显示（可调整字体大小）
  - `EPUBFixedSpreadView` - 固定布局 EPUB 显示
  - `EPUBPreferences` - 用户阅读偏好（字体、主题、行间距等）
  - `ReadiumCSS` - 阅读样式系统
  - `DecorableNavigator` - 装饰系统（高亮、下划线等）
- **渲染技术**：使用 WKWebView + JavaScript + CSS

### 4. **ReadiumOPDS** - 图书目录（可选）
- 用于在线书店和图书馆集成

### 5. **ReadiumLCP** - DRM 保护（可选）
- Readium LCP 数字版权管理

---

## 二、EPUB 阅读核心流程

### 完整流程图：
```
1. 用户选择 EPUB 文件
   ↓
2. AssetRetriever 识别文件类型
   ↓
3. PublicationOpener 打开文件
   ↓
4. EPUBParser 解析 EPUB 结构
   ↓
5. 生成 Publication 对象（包含元数据、章节列表、资源）
   ↓
6. EPUBNavigatorViewController 渲染内容
   ↓
7. 用户阅读、翻页、调整样式
```

### 详细步骤：

#### **第一步：文件识别和资源获取**
```swift
// 使用 AssetRetriever 获取文件
let asset = try await assetRetriever.retrieve(url: fileURL)

// 识别文件格式
let mediaType = asset.format.mediaType // 判断是否为 EPUB
```

#### **第二步：打开出版物**
```swift
// 使用 PublicationOpener 打开
let publication = try await publicationOpener.open(
    asset: asset,
    allowUserInteraction: false
)
```

#### **第三步：解析 EPUB 内容**
内部自动完成：
- 解压 EPUB ZIP 文件
- 解析 `META-INF/container.xml`（找到内容文件位置）
- 解析 `content.opf`（元数据、清单、spine）
- 解析 `toc.ncx` 或 `nav.xhtml`（目录）
- 构建 `Publication` 对象

#### **第四步：渲染到界面**
```swift
// 创建 Navigator
let navigator = EPUBNavigatorViewController(
    publication: publication,
    initialLocation: nil,
    configuration: .init()
)

// 添加到视图层次
addChild(navigator)
view.addSubview(navigator.view)
```

---

## 三、移植 EPUB 阅读能力需要做什么

### **最小化移植（MVP）- 基础阅读功能**

#### 1. **必需的模块**
```swift
// Package.swift 中的依赖
dependencies: [
    .product(name: "ReadiumShared", package: "swift-toolkit"),     // 必需
    .product(name: "ReadiumStreamer", package: "swift-toolkit"),   // 必需
    .product(name: "ReadiumNavigator", package: "swift-toolkit"),  // 必需
]
```

#### 2. **核心代码结构**
```
你的项目/
├── Models/
│   └── Book.swift                    // 书籍数据模型
├── Services/
│   ├── Readium.swift                 // Readium 配置和初始化
│   └── LibraryService.swift          // 书库管理服务
├── Views/
│   ├── BookListView.swift            // 书籍列表
│   ├── BookDetailView.swift          // 书籍详情
│   └── ReaderView.swift              // 阅读器界面
└── Utils/
    └── Extensions.swift              // 辅助扩展
```

#### 3. **实现步骤**

##### **步骤 1：初始化 Readium**
创建 `Readium.swift`：
```swift
import ReadiumShared
import ReadiumStreamer

class Readium {
    static let shared = Readium()

    let assetRetriever: AssetRetriever
    let publicationOpener: PublicationOpener
    let httpServer: HTTPServer

    private init() {
        // 初始化 HTTP 服务器（用于提供 EPUB 内容）
        self.httpServer = GCDHTTPServer()

        // 创建资源获取器
        self.assetRetriever = AssetRetriever(
            httpClient: DefaultHTTPClient()
        )

        // 创建出版物打开器
        self.publicationOpener = PublicationOpener(
            parsers: [EPUBParser()], // EPUB 解析器
            contentProtections: [],   // 如不需要 DRM，留空
            onCreatePublication: { _, _, _ in }
        )
    }

    // 打开 EPUB 文件
    func openPublication(at url: URL) async throws -> Publication {
        let asset = try await assetRetriever.retrieve(url: url)
        let publication = try await publicationOpener.open(
            asset: asset,
            allowUserInteraction: false
        )
        return publication
    }
}
```

##### **步骤 2：创建书库服务**
管理已导入的书籍：
```swift
class LibraryService: ObservableObject {
    @Published var books: [Book] = []

    func importEPUB(from url: URL) async throws {
        // 1. 解析 EPUB
        let publication = try await Readium.shared.openPublication(at: url)

        // 2. 复制文件到应用文档目录
        let destinationURL = getDocumentsDirectory()
            .appendingPathComponent(url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: destinationURL)

        // 3. 创建书籍记录
        let book = Book(
            id: UUID(),
            title: publication.metadata.title,
            author: publication.metadata.authors.first?.name,
            fileURL: destinationURL,
            publication: publication
        )

        books.append(book)
    }
}
```

##### **步骤 3：创建阅读器视图（SwiftUI + UIKit 桥接）**
```swift
import SwiftUI
import ReadiumNavigator

struct ReaderView: UIViewControllerRepresentable {
    let publication: Publication

    func makeUIViewController(context: Context) -> EPUBNavigatorViewController {
        let navigator = EPUBNavigatorViewController(
            publication: publication,
            initialLocation: nil,
            configuration: EPUBNavigatorViewController.Configuration()
        )
        return navigator
    }

    func updateUIViewController(_ uiViewController: EPUBNavigatorViewController, context: Context) {
        // 更新配置
    }
}
```

##### **步骤 4：创建用户界面**
```swift
struct ContentView: View {
    @StateObject var library = LibraryService()
    @State var selectedBook: Book?

    var body: some View {
        NavigationStack {
            List(library.books) { book in
                NavigationLink(destination: ReaderView(publication: book.publication)) {
                    VStack(alignment: .leading) {
                        Text(book.title)
                            .font(.headline)
                        Text(book.author ?? "未知作者")
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("我的书库")
            .toolbar {
                Button("导入") {
                    // 文件选择器
                }
            }
        }
    }
}
```

---

### **进阶功能移植**

#### 1. **阅读偏好设置**
```swift
// 字体大小调整
var preferences = EPUBPreferences()
preferences.fontSize = 1.2

// 主题切换
preferences.theme = .night

// 应用到 Navigator
navigator.submitPreferences(preferences)
```

#### 2. **书签和高亮**
```swift
// 实现 DecorableNavigator 协议
navigator.apply(decorations: [
    Decoration(
        id: "highlight-1",
        locator: currentLocator,
        style: .highlight(tint: .yellow)
    )
])
```

#### 3. **阅读进度保存**
```swift
// 监听位置变化
navigator.addLocationObserver { location in
    saveReadingProgress(location.locator)
}
```

#### 4. **搜索功能**
```swift
// 使用 Publication 的内容 API
let searchResults = await publication.search(query: "关键词")
```

---

## 四、技术要点和注意事项

### 1. **HTTP 服务器必需性**
EPUB 内容通过本地 HTTP 服务器提供给 WKWebView：
- **原因**：EPUB 是 ZIP 压缩包，内部的 HTML/CSS/JS 需要通过 HTTP 协议加载
- **解决方案**：使用 `ReadiumAdapterGCDWebServer`
```swift
dependencies: [
    .product(name: "ReadiumAdapterGCDWebServer", package: "swift-toolkit")
]
```

### 2. **资源管理**
- EPUB 文件需要解压到临时目录
- 图片、字体等资源通过相对路径引用
- 注意清理临时文件

### 3. **多线程处理**
- 解析操作在后台线程执行（使用 async/await）
- UI 更新在主线程

### 4. **内存管理**
- `Publication` 对象可能较大，注意及时释放
- WKWebView 的内存占用需要监控

### 5. **权限配置**
在 `Info.plist` 中添加：
```xml
<key>UISupportsDocumentBrowser</key>
<true/>
<key>LSSupportsOpeningDocumentsInPlace</key>
<true/>
```

---

## 五、最小 Demo 检查清单

基于你项目中的 [EPUBDemo](EPUBDemo/)，你已经有了一个很好的起点。检查以下内容：

- [x] **依赖配置**：Package.swift 已正确配置
- [x] **Readium 初始化**：Utils/Readium.swift
- [x] **书库服务**：Services/EPUBLibraryService.swift
- [x] **数据模型**：Models/EPUBBook.swift
- [x] **阅读器界面**：Views/EPUBReaderView.swift
- [ ] **HTTP 服务器**：需要集成 GCDWebServer
- [ ] **文件导入**：文档选择器集成
- [ ] **阅读进度**：本地持久化

---

## 六、进一步学习资源

### 官方文档
- [Getting Started Guide](docs/Guides/Getting%20Started.md)
- [Open Publication Guide](docs/Guides/Open%20Publication.md)
- [Navigator Guide](docs/Guides/Navigator/Navigator.md)

### 示例代码
- **TestApp**：完整功能的测试应用（[TestApp/](TestApp/)）
  - 数据库集成（GRDB）
  - 完整的阅读器功能
  - OPDS 支持
- **EPUBDemo**：你已经创建的最小 Demo

### 关键文件位置
| 功能 | 文件路径 |
|------|---------|
| EPUB 解析器 | `Sources/Streamer/Parser/EPUB/EPUBParser.swift` |
| EPUB Navigator | `Sources/Navigator/EPUB/EPUBNavigatorViewController.swift` |
| Publication 模型 | `Sources/Shared/Publication/Publication.swift` |
| 偏好设置 | `Sources/Navigator/EPUB/Preferences/EPUBPreferences.swift` |
| CSS 样式系统 | `Sources/Navigator/EPUB/CSS/ReadiumCSS.swift` |

---

## 七、常见问题

### Q1：是否必须使用全部模块？
**A**：不必须。最小集合是 `ReadiumShared` + `ReadiumStreamer` + `ReadiumNavigator`。

### Q2：能否不使用 HTTP 服务器？
**A**：理论上可以，但需要大量自定义工作，不推荐。Readium 的设计依赖本地服务器。

### Q3：如何处理 DRM 保护的 EPUB？
**A**：需要集成 `ReadiumLCP` 模块，并联系 EDRLab 获取 `R2LCPClient.framework`。

### Q4：iOS 最低版本支持？
**A**：iOS 13.4+（当前版本）

### Q5：能否用于 macOS/tvOS？
**A**：理论上可以，但主要针对 iOS 优化。

---

## 八、总结 - 你需要做什么

### **如果从零开始：**
1. ✅ 添加 SPM 依赖（Readium 三个核心模块）
2. ✅ 创建 Readium 初始化类
3. ✅ 实现文件导入逻辑
4. ✅ 创建书库服务（可选数据库持久化）
5. ✅ 集成 EPUBNavigatorViewController
6. ✅ 配置 HTTP 服务器
7. ⚡ 测试基本阅读功能

### **如果基于现有 EPUBDemo：**
你的 EPUBDemo 已经实现了基础框架，建议：
1. ✅ 完善 HTTP 服务器集成（添加 GCDWebServer）
2. ✅ 添加阅读进度保存
3. ✅ 改进错误处理
4. ✅ 添加阅读偏好设置 UI
5. ✅ 实现书签/高亮功能
6. ✅ 优化性能和用户体验

---

## 九、推荐的实施路径

### **阶段 1：最小可行产品（1-2 天）**
- 能打开 EPUB 文件
- 显示基本内容
- 支持翻页

### **阶段 2：基础功能（3-5 天）**
- 目录导航
- 阅读进度保存
- 书签功能

### **阶段 3：进阶功能（1-2 周）**
- 字体/主题设置
- 高亮/笔记
- 全文搜索
- 性能优化

### **阶段 4：产品级完善（2-4 周）**
- 完善的错误处理
- 离线缓存
- 云同步
- 无障碍支持

---

**祝你移植顺利！如有具体问题，可以随时询问。** 🚀
