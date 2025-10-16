# Readium 实时翻译阅读器 - 技术方案

## 一、需求分析

### 核心需求
**"边阅读边翻译"** - 根据用户的阅读位置，提前翻译后续章节内容，让用户阅读翻译后的内容而非整本书翻译。

### 关键特点
- ✅ **按需翻译**：只翻译用户即将阅读的内容
- ✅ **预加载策略**：提前翻译后续章节，无缝衔接
- ✅ **缓存机制**：翻译结果持久化，避免重复翻译
- ✅ **性能优化**：不阻塞 UI，后台异步翻译
- ✅ **双语对照**（可选）：原文和译文切换

---

## 二、Readium 架构分析 - 完美支持此功能！

### ✅ Readium 设计的关键优势

#### 1. **TransformingResource - 内容转换的利器**
Readium 提供了 `TransformingResource` 类，专门用于**运行时转换资源内容**。

**关键代码**（[TransformingResource.swift:9-82](Sources/Shared/Toolkit/Data/Resource/TransformingResource.swift#L9-L82)）：
```swift
open class TransformingResource: Resource {
    open func transform(data: ReadResult<Data>) async -> ReadResult<Data> {
        // 在这里可以修改内容！
    }
}

// 便捷扩展
public extension Resource {
    func mapAsString(encoding: String.Encoding = .utf8,
                     transform: @escaping (String) -> String) -> Resource {
        // 将资源内容转换为字符串，应用转换，再转回 Data
    }
}
```

**这意味着**：你可以拦截 EPUB 的 HTML 内容，将其翻译后返回给 WKWebView 渲染！

---

#### 2. **TransformingContainer - 批量转换容器**
可以对整个 EPUB 的所有资源应用转换。

**关键代码**（[TransformingContainer.swift:14-51](Sources/Shared/Toolkit/Data/Container/TransformingContainer.swift#L14-L51)）：
```swift
public typealias ResourceTransformer = (_ href: AnyURL, _ resource: Resource) -> Resource

public final class TransformingContainer: Container {
    public init(container: Container, transformers: [ResourceTransformer])
}
```

**这意味着**：可以为所有 HTML 章节添加翻译转换器，统一处理！

---

#### 3. **位置跟踪 - 精准知道用户在哪**
Navigator 提供了精确的位置跟踪。

**关键代码**（[EPUBNavigatorViewController.swift:249-717](Sources/Navigator/EPUB/EPUBNavigatorViewController.swift#L249-L717)）：
```swift
public private(set) var currentLocation: Locator?

// 位置变化通知
delegate.navigator(self, locationDidChange: location)
```

**这意味着**：你可以精确知道用户正在阅读哪个章节，提前翻译后续内容！

---

#### 4. **Publication 结构 - 清晰的章节组织**
EPUB 的章节结构清晰可访问。

**关键代码**（[Publication.swift:20-98](Sources/Shared/Publication/Publication.swift#L20-L98)）：
```swift
public var readingOrder: [Link]  // 阅读顺序（章节列表）

public func get(_ link: Link) -> Resource?  // 获取指定章节资源
```

**这意味着**：可以遍历所有章节，按需翻译！

---

## 三、技术实现方案

### **方案 A：TransformingResource 方案（推荐）**

#### 架构图
```
用户阅读位置监听
    ↓
确定当前章节索引
    ↓
预翻译策略：翻译 [当前章节, 后续 2 章节]
    ↓
TransformingResource 拦截 HTML
    ↓
检查缓存 → 有 → 返回缓存
    ↓ 无
AI 翻译 HTML → 缓存结果 → 返回翻译内容
    ↓
WKWebView 渲染翻译后的内容
```

---

### 核心实现步骤

#### **步骤 1：创建翻译缓存管理器**
```swift
import Foundation
import ReadiumShared

actor TranslationCache {
    private var cache: [String: String] = [:]  // href -> translated HTML
    private let cacheDirectory: URL

    init() {
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        cacheDirectory = docDir.appendingPathComponent("TranslationCache")
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        loadFromDisk()
    }

    // 获取缓存的翻译
    func get(href: String) -> String? {
        cache[href]
    }

    // 保存翻译
    func set(href: String, translatedHTML: String) {
        cache[href] = translatedHTML
        saveToDisk(href: href, html: translatedHTML)
    }

    // 检查是否已翻译
    func contains(href: String) -> Bool {
        cache[href] != nil
    }

    private func loadFromDisk() {
        // 从磁盘加载所有缓存（可选优化：只加载元数据）
    }

    private func saveToDisk(href: String, html: String) {
        let filename = href.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? href
        let fileURL = cacheDirectory.appendingPathComponent(filename)
        try? html.write(to: fileURL, atomically: true, encoding: .utf8)
    }
}
```

---

#### **步骤 2：创建 AI 翻译服务**
```swift
protocol TranslationService {
    func translate(html: String, from: String, to: String) async throws -> String
}

class OpenAITranslationService: TranslationService {
    private let apiKey: String
    private let baseURL = "https://api.openai.com/v1/chat/completions"

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    func translate(html: String, from: String = "en", to: String = "zh") async throws -> String {
        // 1. 解析 HTML，提取文本节点
        let textSegments = extractTextFromHTML(html)

        // 2. 调用 AI 翻译（保留 HTML 标签）
        let prompt = """
        Translate the following HTML content from \(from) to \(to).
        IMPORTANT: Keep all HTML tags unchanged, only translate the text content.
        Preserve the structure and formatting.

        HTML:
        \(html)
        """

        let requestBody: [String: Any] = [
            "model": "gpt-4o-mini",  // 快速且便宜
            "messages": [
                ["role": "system", "content": "You are a professional translator. Translate HTML while preserving all tags."],
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.3  // 降低随机性
        ]

        var request = URLRequest(url: URL(string: baseURL)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, _) = try await URLSession.shared.data(for: request)
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: data)

        return response.choices.first?.message.content ?? html
    }

    private func extractTextFromHTML(_ html: String) -> [String] {
        // 可以用 SwiftSoup 提取纯文本
        // 这里简化处理
        return []
    }
}

struct OpenAIResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}
```

---

#### **步骤 3：创建翻译资源转换器**
```swift
import ReadiumShared

class TranslatingResourceFactory {
    private let cache: TranslationCache
    private let translationService: TranslationService
    private let targetLanguage: String

    init(cache: TranslationCache,
         translationService: TranslationService,
         targetLanguage: String = "zh") {
        self.cache = cache
        self.translationService = translationService
        self.targetLanguage = targetLanguage
    }

    func makeTranslator(for href: AnyURL, resource: Resource) -> Resource {
        // 只翻译 HTML 资源
        guard href.string.hasSuffix(".html") || href.string.hasSuffix(".xhtml") else {
            return resource
        }

        return TransformingResource(resource) { [weak self] dataResult in
            guard let self = self else { return dataResult }

            return await dataResult.asyncMap { data in
                guard let originalHTML = String(data: data, encoding: .utf8) else {
                    return data
                }

                // 检查缓存
                let hrefString = href.string
                if let cachedHTML = await self.cache.get(href: hrefString) {
                    print("✅ 使用缓存翻译：\(hrefString)")
                    return cachedHTML.data(using: .utf8) ?? data
                }

                // 执行翻译
                print("🔄 正在翻译：\(hrefString)")
                do {
                    let translatedHTML = try await self.translationService.translate(
                        html: originalHTML,
                        from: "en",
                        to: self.targetLanguage
                    )

                    // 保存到缓存
                    await self.cache.set(href: hrefString, translatedHTML: translatedHTML)
                    print("✅ 翻译完成：\(hrefString)")

                    return translatedHTML.data(using: .utf8) ?? data
                } catch {
                    print("❌ 翻译失败：\(hrefString) - \(error)")
                    return data  // 失败时返回原文
                }
            }
        }
    }
}
```

---

#### **步骤 4：集成到 Publication 打开流程**
```swift
import ReadiumShared
import ReadiumStreamer

class TranslatingPublicationOpener {
    private let baseOpener: PublicationOpener
    private let translationCache = TranslationCache()
    private let translationService: TranslationService

    init(apiKey: String) {
        self.translationService = OpenAITranslationService(apiKey: apiKey)

        self.baseOpener = PublicationOpener(
            parsers: [EPUBParser()],
            contentProtections: []
        )
    }

    func openWithTranslation(asset: Asset) async throws -> Publication {
        // 1. 打开原始 Publication
        let publication = try await baseOpener.open(asset: asset, allowUserInteraction: false)

        // 2. 创建翻译转换器
        let factory = TranslatingResourceFactory(
            cache: translationCache,
            translationService: translationService
        )

        // 3. 包装 Container 以应用翻译
        let transformedContainer = TransformingContainer(
            container: publication.container,
            transformer: { href, resource in
                factory.makeTranslator(for: href, resource: resource)
            }
        )

        // 4. 创建新的 Publication（带翻译功能）
        return Publication(
            manifest: publication.manifest,
            container: transformedContainer
        )
    }
}
```

---

#### **步骤 5：预翻译策略 - 监听阅读位置**
```swift
import ReadiumNavigator

class SmartTranslationManager: EPUBNavigatorDelegate {
    private let publication: Publication
    private let cache: TranslationCache
    private let translationService: TranslationService

    // 配置：预翻译后续 N 个章节
    private let preloadCount: Int = 2

    private var translatingHrefs = Set<String>()

    init(publication: Publication, cache: TranslationCache, translationService: TranslationService) {
        self.publication = publication
        self.cache = cache
        self.translationService = translationService
    }

    // EPUBNavigatorDelegate 方法
    func navigator(_ navigator: EPUBNavigatorViewController, locationDidChange locator: Locator) {
        Task {
            await preloadTranslations(from: locator)
        }
    }

    private func preloadTranslations(from locator: Locator) async {
        // 1. 找到当前章节索引
        guard let currentIndex = publication.readingOrder.firstIndex(where: { $0.href == locator.href }) else {
            return
        }

        // 2. 确定需要预翻译的章节范围
        let startIndex = currentIndex
        let endIndex = min(currentIndex + preloadCount, publication.readingOrder.count - 1)

        // 3. 并发翻译未缓存的章节
        await withTaskGroup(of: Void.self) { group in
            for index in startIndex...endIndex {
                let link = publication.readingOrder[index]
                let href = link.href.string

                // 跳过已翻译或正在翻译的
                guard !await cache.contains(href: href),
                      !translatingHrefs.contains(href) else {
                    continue
                }

                translatingHrefs.insert(href)

                group.addTask {
                    await self.translateChapter(link: link, href: href)
                }
            }
        }
    }

    private func translateChapter(link: Link, href: String) async {
        defer { translatingHrefs.remove(href) }

        guard let resource = publication.get(link) else { return }

        do {
            let data = try await resource.read().get()
            guard let html = String(data: data, encoding: .utf8) else { return }

            print("🔄 预翻译章节：\(link.title ?? href)")
            let translatedHTML = try await translationService.translate(html: html, from: "en", to: "zh")

            await cache.set(href: href, translatedHTML: translatedHTML)
            print("✅ 预翻译完成：\(link.title ?? href)")
        } catch {
            print("❌ 预翻译失败：\(href) - \(error)")
        }
    }
}
```

---

#### **步骤 6：完整使用示例**
```swift
class EPUBReaderViewController: UIViewController {
    private var navigator: EPUBNavigatorViewController!
    private var translationManager: SmartTranslationManager!

    func openTranslatedEPUB(fileURL: URL, apiKey: String) async throws {
        // 1. 打开 EPUB（带翻译功能）
        let opener = TranslatingPublicationOpener(apiKey: apiKey)
        let asset = try await AssetRetriever().retrieve(url: fileURL)
        let publication = try await opener.openWithTranslation(asset: asset)

        // 2. 创建 Navigator
        navigator = EPUBNavigatorViewController(
            publication: publication,
            initialLocation: nil,
            configuration: .init()
        )

        // 3. 设置预翻译管理器
        translationManager = SmartTranslationManager(
            publication: publication,
            cache: TranslationCache(),
            translationService: OpenAITranslationService(apiKey: apiKey)
        )
        navigator.delegate = translationManager

        // 4. 显示阅读器
        addChild(navigator)
        view.addSubview(navigator.view)
        navigator.view.frame = view.bounds
    }
}
```

---

## 四、进阶优化

### 1. **增量翻译 - 段落级缓存**
```swift
// 将整页 HTML 拆分为段落，只翻译未缓存的段落
struct ParagraphCache {
    func translate(html: String) async -> String {
        let paragraphs = splitIntoParagraphs(html)

        var translatedParagraphs: [String] = []
        for paragraph in paragraphs {
            let hash = paragraph.md5  // 段落内容哈希
            if let cached = getCached(hash: hash) {
                translatedParagraphs.append(cached)
            } else {
                let translated = try await translateParagraph(paragraph)
                setCached(hash: hash, content: translated)
                translatedParagraphs.append(translated)
            }
        }

        return combineParagraphs(translatedParagraphs)
    }
}
```

---

### 2. **双语对照模式**
```swift
class BilingualTransformingResource: TransformingResource {
    override func transform(data: ReadResult<Data>) async -> ReadResult<Data> {
        await data.asyncMap { originalData in
            guard let originalHTML = String(data: originalData, encoding: .utf8) else {
                return originalData
            }

            let translatedHTML = try await translateHTML(originalHTML)

            // 使用 CSS 创建左右分栏
            let bilingualHTML = """
            <div style="display: flex; gap: 20px;">
                <div style="flex: 1;">
                    <h3>原文</h3>
                    \(originalHTML)
                </div>
                <div style="flex: 1;">
                    <h3>译文</h3>
                    \(translatedHTML)
                </div>
            </div>
            """

            return bilingualHTML.data(using: .utf8) ?? originalData
        }
    }
}
```

---

### 3. **翻译质量提升 - 上下文感知**
```swift
class ContextAwareTranslator {
    private var previousChapterContext: String = ""

    func translate(html: String, chapterTitle: String) async throws -> String {
        let prompt = """
        You are translating chapter "\(chapterTitle)" of a book.
        Previous context: \(previousChapterContext)

        Translate the following HTML to Chinese, maintaining:
        - Character names consistency
        - Technical terms consistency
        - Narrative tone

        HTML:
        \(html)
        """

        let translated = try await callAI(prompt: prompt)

        // 更新上下文（保存最后几句话）
        previousChapterContext = extractLastSentences(translated, count: 3)

        return translated
    }
}
```

---

### 4. **性能优化 - 流式翻译**
```swift
class StreamingTranslationService {
    func translateStreaming(html: String) -> AsyncStream<String> {
        AsyncStream { continuation in
            Task {
                // 使用 OpenAI 流式 API
                var request = createStreamRequest(html: html)

                let (bytes, _) = try await URLSession.shared.bytes(for: request)

                for try await line in bytes.lines {
                    if line.hasPrefix("data: ") {
                        let chunk = parseSSEChunk(line)
                        continuation.yield(chunk)
                    }
                }

                continuation.finish()
            }
        }
    }
}
```

---

## 五、成本估算

### OpenAI API 成本（GPT-4o-mini）
- **输入**：$0.15 / 1M tokens
- **输出**：$0.60 / 1M tokens

### 示例计算
假设一本中等长度 EPUB（30万字）：
- 英文字数约：300,000 words
- Token 数约：400,000 tokens（英文约 1.33 tokens/word）
- 翻译成本：
  - 输入：400k × $0.15/1M = $0.06
  - 输出：400k × $0.60/1M = $0.24
  - **总计：约 $0.30（约 2 元人民币）**

### 优化建议
- 使用段落级缓存，避免重复翻译
- 批量翻译多个段落，减少 API 调用次数
- 考虑使用本地模型（如 Llama 3）降低成本

---

## 六、替代方案 - 本地翻译

### 使用 Apple 的 Translation API（iOS 15+）
```swift
import Translation

class AppleTranslationService: TranslationService {
    func translate(html: String, from: String, to: String) async throws -> String {
        let translator = Translator(
            from: .english,
            to: .chinese
        )

        let text = extractTextFromHTML(html)
        let translated = try await translator.translate(text)

        return replaceTextInHTML(html, with: translated)
    }
}
```

**优势**：
- ✅ 免费、离线
- ✅ 隐私保护

**劣势**：
- ❌ 质量不如 GPT-4
- ❌ 不支持 HTML 保留

---

## 七、总结

### ✅ Readium 完美支持实时翻译！

**关键设计优势**：
1. **TransformingResource** - 可以拦截并转换任何资源内容
2. **TransformingContainer** - 批量应用转换到所有章节
3. **位置跟踪** - 精确知道用户阅读位置
4. **异步架构** - 不阻塞 UI，后台翻译

### 推荐实施路径

#### **阶段 1：MVP（1-2 周）**
- ✅ 实现基础 TransformingResource
- ✅ 集成 OpenAI API
- ✅ 简单缓存机制
- ✅ 当前章节翻译

#### **阶段 2：优化（1 周）**
- ✅ 预翻译后续章节
- ✅ 磁盘缓存持久化
- ✅ 翻译进度 UI

#### **阶段 3：进阶（2-3 周）**
- ✅ 段落级缓存
- ✅ 双语对照模式
- ✅ 上下文感知翻译
- ✅ 本地模型集成

---

## 八、潜在挑战和解决方案

### 挑战 1：HTML 标签被破坏
**问题**：AI 可能修改或移除 HTML 标签

**解决方案**：
```swift
// 方案 A：提取纯文本，翻译后重新注入
func safeTranslate(html: String) async -> String {
    let (text, structure) = extractTextAndStructure(html)
    let translatedText = try await translateText(text)
    return reconstructHTML(text: translatedText, structure: structure)
}

// 方案 B：使用专门的 prompt
let prompt = """
CRITICAL: You MUST preserve ALL HTML tags exactly as they appear.
Only translate the TEXT content between tags.
Example:
<p class="foo">Hello</p> → <p class="foo">你好</p>
"""
```

---

### 挑战 2：翻译速度慢
**问题**：用户翻页时可能还未翻译完成

**解决方案**：
```swift
// 显示加载指示器
class TranslationLoadingView: UIView {
    func show(on navigator: EPUBNavigatorViewController) {
        // 显示"正在翻译中..."提示
    }
}

// 或者显示原文，后台翻译完成后替换
func showOriginalFirst() {
    // 立即显示原文
    // 后台翻译完成后，平滑替换为译文
}
```

---

### 挑战 3：术语一致性
**问题**：人名、地名翻译不一致

**解决方案**：
```swift
class TerminologyManager {
    private var glossary: [String: String] = [:]

    func translate(text: String) async -> String {
        let prompt = """
        Use this terminology glossary:
        \(glossary.map { "\($0.key) → \($0.value)" }.joined(separator: "\n"))

        Translate: \(text)
        """
        // ...
    }

    func addTerm(original: String, translation: String) {
        glossary[original] = translation
    }
}
```

---

## 九、完整示例项目结构

```
EPUBTranslator/
├── Models/
│   ├── TranslationCache.swift
│   └── TranslationProgress.swift
├── Services/
│   ├── TranslationService.swift
│   ├── OpenAITranslationService.swift
│   └── AppleTranslationService.swift
├── Transformer/
│   ├── TranslatingResourceFactory.swift
│   └── SmartTranslationManager.swift
├── UI/
│   ├── TranslatedReaderViewController.swift
│   └── TranslationSettingsView.swift
└── Utils/
    ├── HTMLProcessor.swift
    └── TranslationMetrics.swift
```

---

**祝你开发顺利！这个功能非常有创意，Readium 的架构为其提供了完美的技术支持。** 🚀
