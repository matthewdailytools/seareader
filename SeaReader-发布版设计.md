# SeaReader 当前设计

Windows 11 x64 已发布 **v0.1.0-native-internal.246**。[下载便携版](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246) · [Windows 验收](https://github.com/matthewdailytools/seareader/actions/runs/46563408378)

[四端交互原型](SeaReader-四端原型.html)的 Windows 标签展示发布版实测画面。macOS、iOS 和 Android 标签以 Windows **0.2.0-beta.1 候选功能**为开发基线，使用示例数据。该候选包含常驻退出全屏按钮和入库后生效 24 小时的「今日上架」。

## 功能归属

| 入口 | 功能 |
| --- | --- |
| 首页 | 继续阅读、书架、今日阅读目标和年度已读。候选版把最近 24 小时入库的书排在首页书架前排。 |
| 书库 | 导入文件、全部书籍、搜索、格式筛选、系列、想读、已读完、收藏、排序和封面／列表视图。 |
| 书源 | RSS / OPDS 订阅、目录和下载队列。下载可临时预览或正式入库。RSS 需提供下载链接，缺少书名时使用文件名。 |
| 设置 | 界面语言、书库主题、下载偏好和阅读数据导出／恢复。移动方案从首页右上角进入。 |
| 阅读器 | 续读、单双页和连续滚动、原书目录与页码、缩略图、书内查找、书签、标注、重读、OCR、翻译和缩放。 |

## 平台交互

- **Windows**。书库与阅读窗口独立。阅读工具默认收起，按页缘、正文操作或快捷键唤出。目录可以固定、关闭或分离。已发布版本可用 F11 或阅读工具退出全屏。
- **macOS**。常驻书库侧栏按书库与书源分组，为导入、拖放和快捷键保留原生入口。宽窗使用双页，窄窗回单页；指针靠近上缘可唤出工具。目录支持固定或分离。
- **iOS 和 Android**。手机底栏统一为「首页 · 书库 · 书源」。书源在同一页切换订阅和下载队列。阅读默认单页，横滑翻页，轻点唤出工具，双指缩放。目录和排版使用底部面板；平板支持书库侧栏、可用宽度下的双页和固定目录。Android 的返回依次关闭面板、收起工具、返回书库。

书库和书源各自保留最近所在的分类或队列。退出阅读器回到来源列表，焦点回到原书卡。改变设备预览、窗口宽度或目录停靠时，当前页保持为阅读锚点。连续滚动时，页码和章节提示随当前可见内容更新。

SeaReader 保留独立配色与界面，以 Apple Books 的续读、书库分类、页顶工具和随窗口调整单双页作为参考。Android 的宽窄布局和返回路径沿用平台习惯。[Apple Books 书库与阅读](https://support.apple.com/guide/iphone/iphc1af7c57/ios) · [Apple Books Mac 排版](https://support.apple.com/guide/books/ibks8923126d/mac) · [Android 自适应布局](https://developer.android.com/develop/adaptive-apps/guides/list-detail)

## 跨端验收

[跨端功能清单与验收流程](SeaReader-跨端功能验收.md)用于 macOS、iOS、iPadOS 和 Android 的逐项交付。

- 可重排内容保存原文锚点，固定版式保存物理页与页内位置。页码由设备按布局计算。调整字号或窗口后仍须接上原文。
- Windows 可重排纸页采用单叶 2∶3、双页展开 4∶3；常规外侧留白为单叶宽的 12.6%，双页书脊每侧为 6.75%。PDF 默认适合双页，可缩放并选字、搜索。
- 支持 TXT、EPUB、PDF、FB2（含 ZIP）、HTML、DOCX、ODT、CBZ，以及无 DRM 的 MOBI、部分 AZW/PRC、AZW3 和 AZW4 Print Replica。OCR 自带中英日模型，翻译模型按需下载。界面支持简体中文、英文和日文。
- 在原生端分别验收大 TXT 打开、横竖排 EPUB 跨章、扫描及可选字 PDF、Kindle 阅读、真实手势、系统分享与无障碍播报。当前跨端浏览器原型仅演示入口和状态转换。
