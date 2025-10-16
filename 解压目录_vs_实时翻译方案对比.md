# 解压目录方案 vs 实时翻译方案对比

## 一、你的疑问

> "为什么不用 `TransformingResource` 实时翻译方案？"

**答案**：**两种方案可以结合使用！** 它们解决的是不同的问题。

---

## 二、两种方案的本质区别

### 方案 1：读取解压目录（上一份文档）

**解决的问题**：如何读取**已经解压到磁盘**的 EPUB 文件？

```
你的输入：解压后的文件夹
        ↓
DirectoryContainer：从文件系统读取
        ↓
Publication：原始内容
        ↓
Navigator：显示原文
```

**核心**：**数据源**是本地文件系统。

---

### 方案 2：TransformingResource 实时翻译（翻译文档）

**解决的问题**：如何**在阅读时动态修改内容**（翻译、样式、去广告等）？

```
你的输入：任意 Publication（ZIP 或目录都可以）
        ↓
TransformingContainer：拦截资源读取
        ↓
TransformingResource：修改内容（翻译）
        ↓
Publication：翻译后的内容
        ↓
Navigator：显示译文
```

**核心**：**内容转换**，动态修改资源。

---

## 三、关键理解：它们是**互补**的！

### 完整流程图

```
┌─────────────────────────────────────────────────────┐
│ 第 1 步：选择数据源                                   │
│                                                     │
│ 选项 A：ZIP 文件                                     │
│   ZIPFoundationContainer → 从 ZIP 读取              │
│                                                     │
│ 选项 B：解压目录（你的场景）                          │
│   DirectoryContainer → 从文件系统读取                │
│                                                     │
│ 选项 C：网络 URL                                     │
│   HTTPContainer → 从远程服务器读取                   │
└─────────────────────────────────────────────────────┘
                        ↓
┌─────────────────────────────────────────────────────┐
│ 第 2 步：（可选）内容转换                              │
│                                                     │
│ 使用 TransformingContainer 包装原始 Container        │
│                                                     │
│ 选项 1：不转换                                       │
│   container = originalContainer  (显示原文)          │
│                                                     │
│ 选项 2：实时翻译                                     │
│   container = TransformingContainer(originalContainer) {
│       translateResource($0, to: "zh")               │
│   }                                                 │
│                                                     │
│ 选项 3：注入自定义样式                                │
│   container = TransformingContainer(originalContainer) {
│       injectCustomCSS($0)                           │
│   }                                                 │
│                                                     │
│ 选项 4：组合多个转换                                  │
│   container = TransformingContainer(originalContainer) {
│       injectCSS(translate($0, to: "zh"))            │
│   }                                                 │
└─────────────────────────────────────────────────────┘
                        ↓
┌─────────────────────────────────────────────────────┐
│ 第 3 步：创建 Publication                            │
│                                                     │
│ Publication(manifest: ..., container: container)    │
└─────────────────────────────────────────────────────┘
                        ↓
┌─────────────────────────────────────────────────────┐
│ 第 4 步：渲染到 Navigator                            │
│                                                     │
│ EPUBNavigatorViewController(publication, httpServer)│
└─────────────────────────────────────────────────────┘
```

---

## 四、组合使用：解压目录 + 实时翻译

### 完整代码示例

```swift
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import ReadiumAdapterGCDWebServer

// ============================================
// 场景：你有解压的 EPUB 目录，想要实时翻译
// ============================================

func openExtractedEPUBWithTranslation(at directoryPath: String) async throws -> Publication {

    // ========================================
    // 第 1 步：从解压目录读取（你的需求）
    // ========================================

    let directoryURL = URL(fileURLWithPath: directoryPath).fileURL!

    // 创建 DirectoryContainer
    let originalContainer = try await DirectoryContainer(
        directory: directoryURL
    )

    print("✅ 成功读取解压目录")
    print("文件数: \(originalContainer.entries.count)")


    // ========================================
    // 第 2 步：解析 EPUB 结构（如果有完整 EPUB）
    // ========================================

    // 方式 A：使用 EPUBParser 自动解析（推荐）
    let asset = ContainerAsset(
        container: originalContainer,
        format: Format(
            specifications: [.zip, .epub],
            mediaType: MediaType("application/epub+zip")!,
            fileExtension: FileExtension("epub")!
        )
    )

    let publicationOpener = PublicationOpener(
        parser: CompositePublicationParser(parsers: [EPUBParser()])
    )

    var builder = try await publicationOpener.open(asset: .container(asset)).get()

    // 现在 builder 包含：
    // - manifest: 从 OPF 解析的元数据、阅读顺序
    // - container: originalContainer


    // ========================================
    // 第 3 步：添加实时翻译（翻译方案！）
    // ========================================

    // 创建翻译缓存
    let translationCache = TranslationCache()

    // 创建翻译服务
    let translationService = OpenAITranslationService(apiKey: "your-api-key")

    // 创建翻译资源工厂
    let factory = TranslatingResourceFactory(
        cache: translationCache,
        translationService: translationService,
        targetLanguage: "zh"
    )

    // 使用 Builder.Transform 包装 Container
    builder.apply { manifest, container, services in
        // 🔥 关键：用 TransformingContainer 包装原始 Container
        container = TransformingContainer(
            container: container,  // 原始的 DirectoryContainer
            transformer: { href, resource in
                factory.makeTranslator(for: href, resource: resource)
            }
        )

        print("✅ 已添加翻译转换器")
    }

    // 构建最终的 Publication
    let publication = builder.build()

    print("✅ Publication 创建成功")
    print("标题: \(publication.metadata.title)")
    print("章节数: \(publication.readingOrder.count)")

    return publication
}


// ========================================
// 使用示例
// ========================================

Task {
    do {
        // 1. 打开解压目录 + 添加翻译
        let publication = try await openExtractedEPUBWithTranslation(
            at: "/Users/username/Downloads/extracted-epub"
        )

        // 2. 创建阅读器
        let httpServer = GCDHTTPServer()
        try httpServer.start()

        let navigator = try EPUBNavigatorViewController(
            publication: publication,
            initialLocation: nil,
            config: .init(),
            httpServer: httpServer
        )

        // 3. 显示
        present(navigator, animated: true)

        print("✅ 阅读器已启动，内容会自动翻译！")

    } catch {
        print("❌ 错误: \(error)")
    }
}
```

---

## 五、关键代码解析

### 核心部分：结合两种方案

```swift
// 1️⃣ 数据源：DirectoryContainer（读取解压目录）
let originalContainer = try await DirectoryContainer(directory: url)

// 2️⃣ 内容转换：TransformingContainer（添加翻译）
let translatedContainer = TransformingContainer(
    container: originalContainer,  // ← 包装原始 Container
    transformer: { href, resource in
        // 只翻译 XHTML 文件
        if href.string.hasSuffix(".xhtml") || href.string.hasSuffix(".html") {
            return TransformingResource(resource) { data in
                let html = String(data: data, encoding: .utf8) ?? ""
                let translated = try await translateHTML(html, to: "zh")
                return translated.data(using: .utf8) ?? data
            }
        }
        return resource  // 其他文件（图片、CSS）不转换
    }
)

// 3️⃣ 创建 Publication
let publication = Publication(
    manifest: manifest,
    container: translatedContainer  // ← 使用包装后的 Container
)
```

---

## 六、详细对比

### 场景 1：只读取解压目录，不翻译

```swift
// 简化版（上一份文档的方案）
let container = try await DirectoryContainer(directory: url)
let publication = Publication(manifest: manifest, container: container)
```

**结果**：显示**原文**。

---

### 场景 2：读取解压目录 + 实时翻译

```swift
// 完整版（结合两种方案）
let originalContainer = try await DirectoryContainer(directory: url)

let translatedContainer = TransformingContainer(
    container: originalContainer,
    transformer: { href, resource in
        translateResource(resource, to: "zh")
    }
)

let publication = Publication(manifest: manifest, container: translatedContainer)
```

**结果**：显示**译文**。

---

### 场景 3：读取 ZIP + 实时翻译

```swift
// ZIP 版本（翻译文档中的方案）
let asset = try await assetRetriever.retrieve(url: epubZipURL).get()

var builder = try await publicationOpener.open(asset: asset).get()

builder.apply { manifest, container, services in
    container = TransformingContainer(container: container) { href, resource in
        translateResource(resource, to: "zh")
    }
}

let publication = builder.build()
```

**结果**：从 ZIP 读取并翻译。

---

## 七、为什么上一份文档没有提到翻译？

### 原因 1：问题聚焦

你的问题是：
> "我有解压好的 XHTML，如何调用 Readium 阅读器？"

**焦点**：如何读取已有的文件，而不是如何修改内容。

---

### 原因 2：避免混淆

如果在"读取解压目录"的文档中同时讲翻译，容易让人误以为：
- ❌ "只有解压目录才能翻译"
- ❌ "翻译必须先解压"

**实际上**：
- ✅ ZIP 和解压目录都可以翻译
- ✅ 翻译和数据源是独立的

---

### 原因 3：分步骤学习

**学习路径**：
```
第 1 步：理解如何读取数据
   ↓
第 2 步：理解如何转换内容
   ↓
第 3 步：组合使用
```

分开讲解更清晰。

---

## 八、什么时候用哪种方案？

### 决策树

```
你有什么？
├─ ZIP 文件
│  ├─ 需要翻译？
│  │  ├─ 是 → 方案: ZIP + TransformingContainer
│  │  └─ 否 → 方案: ZIP + 原始 Container
│  └─
└─ 解压目录
   ├─ 需要翻译？
   │  ├─ 是 → 方案: DirectoryContainer + TransformingContainer ⭐ (你的场景)
   │  └─ 否 → 方案: DirectoryContainer + 原始 Container
   └─
```

---

### 方案矩阵

| 数据源 | 需要翻译 | 使用方案 |
|--------|---------|---------|
| ZIP 文件 | ❌ 否 | AssetRetriever + PublicationOpener |
| ZIP 文件 | ✅ 是 | AssetRetriever + PublicationOpener + TransformingContainer |
| 解压目录 | ❌ 否 | DirectoryContainer + Publication |
| 解压目录 | ✅ 是 | DirectoryContainer + TransformingContainer + Publication ⭐ |
| 网络 URL | ❌ 否 | HTTPContainer + Publication |
| 网络 URL | ✅ 是 | HTTPContainer + TransformingContainer + Publication |

---

## 九、实际项目建议

### 架构设计

```swift
// 分层架构：数据层 → 转换层 → 展示层

// ==========================================
// 1. 数据层：统一的 Container 获取
// ==========================================
protocol ContentProvider {
    func getContainer() async throws -> Container
}

class ZIPContentProvider: ContentProvider {
    let zipURL: URL
    func getContainer() async throws -> Container {
        let asset = try await assetRetriever.retrieve(url: zipURL).get()
        return asset.container
    }
}

class DirectoryContentProvider: ContentProvider {
    let directoryURL: FileURL
    func getContainer() async throws -> Container {
        return try await DirectoryContainer(directory: directoryURL)
    }
}


// ==========================================
// 2. 转换层：可选的内容转换
// ==========================================
protocol ContentTransformer {
    func transform(container: Container) -> Container
}

class TranslationTransformer: ContentTransformer {
    let translationService: TranslationService

    func transform(container: Container) -> Container {
        return TransformingContainer(container: container) { href, resource in
            if href.string.hasSuffix(".xhtml") {
                return translateResource(resource)
            }
            return resource
        }
    }
}

class NoOpTransformer: ContentTransformer {
    func transform(container: Container) -> Container {
        return container  // 不转换
    }
}


// ==========================================
// 3. 组合使用
// ==========================================
class EPUBReader {
    let contentProvider: ContentProvider
    let contentTransformer: ContentTransformer

    func open() async throws -> Publication {
        // 1. 获取原始 Container
        let originalContainer = try await contentProvider.getContainer()

        // 2. 应用转换
        let transformedContainer = contentTransformer.transform(container: originalContainer)

        // 3. 创建 Publication
        // ... 解析 Manifest
        let publication = Publication(
            manifest: manifest,
            container: transformedContainer
        )

        return publication
    }
}


// ==========================================
// 4. 使用示例
// ==========================================

// 场景 A：解压目录 + 不翻译
let reader = EPUBReader(
    contentProvider: DirectoryContentProvider(directoryURL: url),
    contentTransformer: NoOpTransformer()
)

// 场景 B：解压目录 + 翻译（你的场景！）
let reader = EPUBReader(
    contentProvider: DirectoryContentProvider(directoryURL: url),
    contentTransformer: TranslationTransformer(translationService: service)
)

// 场景 C：ZIP + 翻译
let reader = EPUBReader(
    contentProvider: ZIPContentProvider(zipURL: url),
    contentTransformer: TranslationTransformer(translationService: service)
)

let publication = try await reader.open()
```

---

## 十、最佳实践总结

### ✅ 推荐做法

1. **分离关注点**
   - 数据源（ZIP、目录、网络）是一个问题
   - 内容转换（翻译、样式）是另一个问题
   - 不要混在一起

2. **使用 Builder Pattern**
   ```swift
   var builder = try await publicationOpener.open(asset: asset).get()

   builder.apply { manifest, container, services in
       // 修改 Container
       container = TransformingContainer(container: container) { ... }

       // 修改 Manifest
       manifest.metadata.title = "translated"

       // 添加服务
       services.set(CustomService.self) { ... }
   }

   let publication = builder.build()
   ```

3. **组合优于继承**
   ```swift
   // ✅ 好：组合多个 Transformer
   let container = TransformingContainer(originalContainer) { href, resource in
       injectCSS(translate(resource))
   }

   // ❌ 差：创建复杂的继承层次
   class TranslatingDirectoryContainer: DirectoryContainer { ... }
   ```

---

### ❌ 常见误区

1. **误区 1**："必须先解压才能翻译"
   ```swift
   // ❌ 错误
   unzip(epub)
   translate(unzippedFiles)

   // ✅ 正确：直接从 ZIP 翻译
   let container = TransformingContainer(zipContainer) { translate($0) }
   ```

2. **误区 2**："翻译必须修改原文件"
   ```swift
   // ❌ 错误
   for file in xhtmlFiles {
       let translated = translate(file.content)
       file.write(translated)  // 修改磁盘文件
   }

   // ✅ 正确：运行时翻译，不修改原文件
   TransformingResource(resource) { data in
       translate(data)  // 内存中转换
   }
   ```

3. **误区 3**："每次都重新翻译"
   ```swift
   // ❌ 效率低
   TransformingResource(resource) { data in
       translateWithAPI(data)  // 每次都调用 API
   }

   // ✅ 使用缓存
   TransformingResource(resource) { data in
       if let cached = cache.get(href) {
           return cached
       }
       let translated = translateWithAPI(data)
       cache.set(href, translated)
       return translated
   }
   ```

---

## 十一、总结

### 核心要点

1. **两种方案解决不同问题**
   - 解压目录方案：解决"如何读取已有文件"
   - 翻译方案：解决"如何动态修改内容"

2. **它们可以完美结合**
   ```swift
   DirectoryContainer (数据源)
        ↓
   TransformingContainer (内容转换)
        ↓
   Publication (最终对象)
   ```

3. **选择合适的组合**
   - 解压目录 + 不翻译 → DirectoryContainer
   - 解压目录 + 翻译 → DirectoryContainer + TransformingContainer ⭐
   - ZIP + 翻译 → ZIPContainer + TransformingContainer

---

### 你应该用哪种？

**如果你的场景是**：
- ✅ 有解压后的 EPUB 目录
- ✅ 想要实时翻译

**那么应该**：
```swift
// 1. 用 DirectoryContainer 读取目录（上一份文档）
let container = try await DirectoryContainer(directory: url)

// 2. 用 TransformingContainer 添加翻译（翻译文档）
let translated = TransformingContainer(container: container) { href, resource in
    translateResource(resource)
}

// 3. 创建 Publication
let publication = Publication(manifest: manifest, container: translated)
```

**两种方案都用上了！** 🎉

---

希望这份对比文档解答了你的疑问！有任何问题随时问我 🚀
