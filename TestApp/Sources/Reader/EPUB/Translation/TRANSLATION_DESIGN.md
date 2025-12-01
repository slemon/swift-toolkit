# EPUB 预翻译功能设计文档

## 1. 功能概述

### 1.1 目标
实现 EPUB 阅读器的按需预翻译功能：
- 当用户阅读当前页时，后台预先翻译后续页面内容
- 翻译结果插入到原文段落下方，形成双语对照
- 用户感知不到翻译接口的延迟

### 1.2 核心特性
- **按屏幕页预翻译**：根据当前可视区域 + 后续 N 页进行翻译
- **按段落翻译**：以 `<p>`, `<h1>`-`<h6>`, `<li>` 等块级元素为单位
- **双层缓存**：内存缓存 + 磁盘缓存，避免重复翻译
- **用户控制**：可开关、可选择目标语言、可显示/隐藏译文

---

## 2. 架构设计

### 2.1 整体架构

```
┌──────────────────────────────────────────────────────────────────┐
│                    TranslationService (Swift)                     │
│  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐  │
│  │ TranslationCache │  │ TranslationAPI  │  │ TranslationQueue│  │
│  │ (内存+磁盘)       │  │ (Mock/OpenAI)   │  │ (预翻译调度)     │  │
│  └─────────────────┘  └─────────────────┘  └─────────────────┘  │
└──────────────────────────────────────────────────────────────────┘
                              ↑↓
┌──────────────────────────────────────────────────────────────────┐
│              EPUBTranslationCoordinator (Swift)                   │
│  - 监听 viewportDidChange (页面滑动)                              │
│  - 计算当前屏+后N屏的翻译范围                                       │
│  - 协调 TranslationService 和 JavaScript 层                       │
└──────────────────────────────────────────────────────────────────┘
                              ↑↓
┌──────────────────────────────────────────────────────────────────┐
│                    JavaScript Layer (WebView)                     │
│  - extractParagraphsInRange()  // 提取指定范围的段落                │
│  - injectTranslation()         // 插入翻译到DOM                    │
│  - setTranslationVisibility()  // 显示/隐藏译文                    │
└──────────────────────────────────────────────────────────────────┘
```

### 2.2 数据流

```
用户滑动 → viewportDidChange (Swift Delegate)
    ↓
EPUBTranslationCoordinator 计算预翻译范围
    ↓
调用 JS: extractParagraphsInRange(startProgression, endProgression)
    ↓
JS 返回: [{id, text, tag, progression}, ...]
    ↓
TranslationService 检查缓存，过滤已翻译段落
    ↓
调用翻译 API (带防抖)
    ↓
翻译完成，缓存结果
    ↓
调用 JS: injectTranslations([{paragraphId, translatedText}], targetLang)
    ↓
JS 插入 DOM: <div class="readium-bilingual">...</div>
```

---

## 3. 文件结构

### 3.1 新增文件

```
Sources/Navigator/EPUB/
├── Translation/                              # 新增目录
│   ├── TranslationSettings.swift             # 用户设置
│   ├── TranslationAPI.swift                  # API 协议 + Mock 实现
│   ├── TranslationCache.swift                # 缓存管理
│   ├── TranslationService.swift              # 翻译服务主类
│   └── EPUBTranslationCoordinator.swift      # 协调器
│
├── Scripts/src/
│   └── translation.js                        # DOM 操作脚本 (新增)

TestApp/Sources/Reader/EPUB/
├── TranslationSettingsView.swift             # 设置 UI (新增)
└── EPUBViewController.swift                  # 集成翻译功能 (修改)
```

### 3.2 修改文件

- `Sources/Navigator/EPUB/Scripts/src/index.js` - 导出翻译模块 API

---

## 4. 核心组件详解

### 4.1 JavaScript 层 (`translation.js`)

#### 导出的 API

| 函数 | 说明 |
|-----|------|
| `extractAllParagraphs()` | 提取文档中所有可翻译段落 |
| `extractParagraphsInRange(start, end)` | 提取指定 progression 范围内的段落 |
| `extractVisibleParagraphs()` | 提取当前屏幕可见的段落 |
| `injectTranslation(paragraphId, text, lang)` | 为单个段落插入翻译 |
| `injectTranslations(translations[], lang)` | 批量插入翻译 |
| `setTranslationVisibility(visible)` | 显示/隐藏所有译文 |
| `clearAllTranslations()` | 清除所有翻译，恢复原文 |
| `getTranslationStats()` | 获取翻译统计 |
| `getPageProgressionSize()` | 获取一屏占文档的比例 |
| `getCurrentProgressionRange()` | 获取当前可视区域的 progression 范围 |

#### 段落 ID 生成策略

使用 CSS 选择器作为段落唯一标识：
```javascript
import { getCssSelector } from "css-selector-generator";

function generateParagraphId(element) {
  return getCssSelector(element, { root: document.body });
}
// 输出示例: "body > div:nth-child(2) > p:nth-child(3)"
```

#### DOM 结构

翻译后的段落结构：
```html
<!-- 原始 -->
<p>This is the original text.</p>

<!-- 翻译后 -->
<div class="readium-bilingual" data-readium-para-id="...">
  <p class="readium-original" data-readium-translated="true">
    This is the original text.
  </p>
  <p class="readium-translation" lang="zh">
    这是原文的翻译。
  </p>
</div>
```

#### 样式

```css
.readium-bilingual {
  margin-bottom: 1em;
}
.readium-translation {
  color: #666;
  font-size: 0.95em;
  border-left: 3px solid #4a90d9;
  padding-left: 10px;
  margin: 6px 0 0 0;
  line-height: 1.6;
}
.readium-translation-hidden {
  display: none !important;
}
```

### 4.2 TranslationSettings

```swift
public struct TranslationSettings: Sendable {
    public var isEnabled: Bool              // 是否启用翻译
    public var targetLanguage: TranslationLanguage  // 目标语言
    public var showTranslations: Bool       // 是否显示译文
    public var preloadPageCount: Int        // 预翻译页数 (默认 3)
    public var debounceDelay: Int           // 防抖延迟 ms (默认 300)
}

public enum TranslationLanguage: String, CaseIterable {
    case chinese = "zh"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case french = "fr"
    case german = "de"
    case spanish = "es"
    case russian = "ru"
}
```

### 4.3 TranslationAPI

```swift
public protocol TranslationAPI: Sendable {
    func translate(text: String, to targetLanguage: TranslationLanguage) async throws -> String
    func translateBatch(paragraphs: [TranslationParagraph], to targetLanguage: TranslationLanguage) async throws -> [TranslationResult]
}

// 内置实现
public final class MockTranslationAPI: TranslationAPI { ... }
public final class OpenAITranslationAPI: TranslationAPI { ... }  // TODO: 实现
```

### 4.4 TranslationCache

```swift
public actor TranslationCache {
    // 缓存 Key
    struct TranslationCacheKey: Hashable {
        let bookId: String
        let chapterHref: String
        let paragraphId: String
        let targetLanguage: TranslationLanguage
    }

    // 双层缓存
    private var memoryCache: [TranslationCacheKey: CachedTranslation]
    private let cacheDirectory: URL  // ~/Library/Caches/ReadiumTranslations/

    // 配置
    private let maxMemoryEntries: Int = 1000
    private let expirationDays: Int = 30
}
```

### 4.5 TranslationService

核心服务类，负责：
- 防抖控制 (debounce)
- 翻译队列管理
- 缓存读写协调
- 委托回调

```swift
public final class TranslationService {
    public weak var delegate: TranslationServiceDelegate?

    private let api: TranslationAPI
    private let cache: TranslationCache
    private var settings: TranslationSettings

    // 主要方法
    func requestTranslation(bookId:, chapterHref:, paragraphs:)
    func filterUntranslatedParagraphs(...) async -> [TranslationParagraph]
    func getCachedTranslations(...) async -> [TranslationResult]
}

public protocol TranslationServiceDelegate: AnyObject {
    func translationService(_:, didTranslate:, forChapter:)
    func translationService(_:, didFailWithError:, forParagraphs:)
    func translationService(_:, didUpdateStatus:)
}
```

### 4.6 EPUBTranslationCoordinator

协调器，桥接 `TranslationService` 和 `EPUBNavigatorViewController`：

```swift
@MainActor
public final class EPUBTranslationCoordinator {
    public typealias ScriptExecutor = (String) async -> Result<Any, Error>

    // 设置脚本执行器
    func setScriptExecutor(_ executor: @escaping ScriptExecutor)

    // 视口变化通知
    func viewportDidChange(chapterHref:, progression:)

    // 章节加载通知
    func chapterDidLoad(href:)

    // 用户控制
    func setEnabled(_ enabled: Bool)
    func setTranslationVisible(_ visible: Bool)
    func setTargetLanguage(_ language: TranslationLanguage)
    func clearTranslations() async
}
```

---

## 5. 集成方式

### 5.1 在 EPUBViewController 中集成

```swift
class EPUBViewController: VisualReaderViewController<EPUBNavigatorViewController> {
    private var translationCoordinator: EPUBTranslationCoordinator?

    init(...) {
        // ... 原有初始化

        // 设置翻译协调器
        translationCoordinator = EPUBTranslationCoordinator(bookId: bookId.rawValue)
        translationCoordinator?.delegate = self
        translationCoordinator?.setScriptExecutor { [weak self] script in
            return await self.navigator.evaluateJavaScript(script)
        }
    }
}

extension EPUBViewController: EPUBNavigatorDelegate {
    func navigator(_ navigator: EPUBNavigatorViewController, viewportDidChange viewport: Viewport?) {
        guard let viewport = viewport,
              let firstHref = viewport.readingOrder.first,
              let progression = viewport.progressions[firstHref]
        else { return }

        translationCoordinator?.viewportDidChange(
            chapterHref: firstHref.string,
            progression: progression
        )
    }
}
```

### 5.2 添加 UI 控制

在导航栏添加翻译按钮，点击弹出 ActionSheet：
- Enable/Disable Translation
- Show/Hide Translations
- Settings (打开设置页)

---

## 6. 待优化事项

### 6.1 性能优化
- [ ] 跨章节预翻译：当接近章节末尾时，预翻译下一章节开头
- [ ] 翻译优先级：优先翻译即将可见的段落
- [ ] 批量翻译优化：合并相邻段落减少 API 调用

### 6.2 功能增强
- [ ] 实现真正的 OpenAI 翻译 API
- [ ] 支持更多翻译服务 (DeepL, Google, 百度等)
- [ ] 翻译质量反馈机制
- [ ] 离线翻译支持 (本地模型)

### 6.3 用户体验
- [ ] 翻译进度指示器
- [ ] 翻译失败重试机制
- [ ] 长按段落单独翻译
- [ ] 自定义译文样式

### 6.4 边界情况
- [ ] 图片 alt 文本翻译
- [ ] 表格内容翻译
- [ ] 识别并跳过已有双语内容
- [ ] 网络断开时的优雅降级

---

## 7. 构建说明

### 7.1 构建 JavaScript

修改 JavaScript 后需要重新打包：

```bash
cd Sources/Navigator/EPUB/Scripts
npm install
npm run format
npm run bundle
```

或使用项目根目录的 Makefile (需要 corepack):

```bash
make scripts
```

### 7.2 构建 TestApp

```bash
cd TestApp
make spm  # 生成 Xcode 项目
# 然后在 Xcode 中打开 TestApp.xcodeproj
```

---

## 8. 测试建议

### 8.1 单元测试
- TranslationCache 的缓存命中/过期逻辑
- TranslationService 的防抖逻辑
- JavaScript 的段落提取逻辑

### 8.2 集成测试
- 滑动触发预翻译的时机
- 翻译结果正确插入 DOM
- 缓存正确工作

### 8.3 手动测试
1. 打开一本 EPUB 书籍
2. 点击翻译按钮，启用翻译
3. 翻页，观察翻译是否自动出现
4. 切换显示/隐藏译文
5. 更改目标语言，验证重新翻译
6. 退出并重新打开，验证缓存有效
