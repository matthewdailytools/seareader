# SeaReader 发布版设计

发布基线为 **Windows 原生内测 v0.1.0-native-internal.246**，源码提交为 `ad103f0`。设计沿用 SeaReader 自己的窗口、配色和控件。Apple Books 是单双页、正文优先、书内导航与书库组织的交互参考。[发布版](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246) · [对应源码](https://github.com/matthewdailytools/seareader/tree/ad103f0e354bb8d38baf18bcb4962d4d5cee9574)

## Windows 发布基线

| 场景 | 已发布行为 |
| --- | --- |
| 书库 | 首页提供继续阅读、书架和阅读目标，侧栏提供全部书籍、系列、想读、已读完、格式与收藏入口。书库支持封面和列表、阅读进度与重读记录、主题选择。订阅、下载与阅读目标在书库内切换。 |
| 导入与下载 | 导入时识别格式。RSS 与 OPDS 提供目录和下载，临时预览与正式入库是两个操作。RSS 需要下载链接，书名缺失时采用文件名。 |
| 阅读布局 | 可重排内容支持单双页和滚动。单叶宽高比为 2∶3，双页展开为 4∶3。外侧留白常规取单叶宽的 12.6%，双页书脊每侧为 6.75%。PDF 默认双页并适合跨页，提供缩放与其他显示方式。 |
| 阅读工具 | 工具默认收起，通过页缘、正文操作或快捷键唤出，工具浮在纸面上。顶部显示书名、可用章名及窗口操作，底部显示页码和可用的章节进度。全屏退出可使用 F11 或通过阅读工具。 |
| 定位与连续性 | 原文位置或物理页是续读锚点。字号、窗口宽度与单双页变化后重新排版并保留阅读位置。目录可固定在左侧、关闭或分离，支持浏览缩略图、书内搜索、跳页、书签和标注。TXT 可识别常见小说章节。 |
| 格式 | 支持 TXT、EPUB、PDF、FB2（含 ZIP）、HTML、DOCX、ODT、CBZ，以及无 DRM 的 MOBI、部分 AZW/PRC、AZW3 和 AZW4 Print Replica。 |
| 辅助功能 | PDF 支持选字、搜索及扫描文字 OCR。OCR 自带中英日模型，翻译模型按需下载。界面支持简体中文、英文和日文。连续捏合可实时更新固定版式的缩放画面及百分比。 |

[发布版交互原型](SeaReader-四端原型.html) 使用本机同源构建的首页、双页及浮动工具截图。现场触控板和讲述人播报仍待验证。阶段候选分支中的常驻「退出全屏」按钮和「今日上架」属于候选功能，待正式发布后再更新此基线。

## macOS、iOS 和 Android 原型

跨端方案以 Windows 第一阶段候选 [`3e11869`](https://github.com/matthewdailytools/seareader/commit/3e11869d12c3e9c3184353bbac5b231838cd8836) 为功能基线，包括 24 小时「今日上架」和桌面常驻的退出全屏入口。Windows 原型标签仍展示已发布 `.246` 的实测画面。macOS、iOS 和 Android 标签均为待开发方案。

| 交互 | macOS | iOS | Android |
| --- | --- | --- | --- |
| 书库 | 左侧常驻栏连接首页、书架、收藏、订阅与阅读目标。系统文件导入和拖放作为原生入口。 | 手机用底部主导航，书库分类在内容区；iPad 使用侧栏和内容双栏。通过系统文件选择或分享导入。 | 手机底部导航统一为首页、书库、书源，子页与阅读器提供返回；平板切换侧栏。通过系统文件选择或分享导入。 |
| 沉浸与阅读工具 | 宽窗双页与较窄的单页布局，指针靠近顶部或点击「显示工具」访问目录、查找、排版和书签。提供键盘翻页和独立的全屏退出。 | 手机默认单页，横滑翻页、轻点正文唤出工具。目录和排版用底部面板。iPad 测试双页和固定目录。 | 手机默认单页，横滑、轻点工具和双指缩放；系统返回优先关闭当前面板，再回书库。平板按宽度展开双页。 |
| 阅读定位 | 目录、原书页码和缩略图可切换；目录支持固定、关闭和分离。 | 手机面板关闭即可回到正文；平板允许固定目录。分离导航使用独立全屏路线。 | 手机通过面板或独立路线展示导航，使用系统返回恢复原位置；平板支持固定目录。 |
| 选区和工具 | 原文定位、查找、高亮、笔记、书签、OCR 和翻译入口保持一致。 | 使用系统选区和触控适配，同样提供复制、标注、查找、OCR 和翻译。 | 使用系统选区和触控适配，保留同样的书内定位和处理入口。 |

视觉与交互参考 Apple Books 的首页续读、正文优先、页顶工具与单双页适配。原型延续 SeaReader 的薄荷绿配色、图书导航与窗口结构。[Apple Books Mac 阅读](https://support.apple.com/guide/books/ibks5f526382/mac) · [Apple Books Mac 排版](https://support.apple.com/guide/books/ibks8923126d/mac) · [Apple Books iPad 阅读](https://support.apple.com/guide/ipad/ipadc8494b6b/ipados)

### 调研结论与改版取舍

- **macOS**。Apple Books 通过侧栏定位藏书，页顶提供外观控制，并按阅读窗口宽度决定单双页。旧原型把书架、目标和继续阅读都做成相同的边框卡片，窗口与手机的内容层级也接近。新方案用稳定侧栏、较宽的封面书架和示例阅读窗口，阅读中仅在需要时出现工具。[Apple Books 外观与单双页](https://support.apple.com/en-lb/guide/books/ibks8923126d/mac) · [Apple 侧栏指南](https://developer.apple.com/design/human-interface-guidelines/sidebars)
- **iOS**。把底栏留给少量顶级页面，导入是当前页面的动作；手机沿着继续阅读、书架、目标纵向浏览。阅读单独呈现，纸面工具由轻点唤出。iPad 的主要区域切换到侧栏，给书库及跨页留出空间。[Apple Books iPad 阅读](https://support.apple.com/en-is/guide/ipad/ipadc8494b6b/ipados) · [Apple 标签栏指南](https://developer.apple.com/design/human-interface-guidelines/tab-bars)
- **Android**。紧凑窗口使用带返回入口的应用栏和固定的主导航，下载优先做成可达的独立页面。宽屏用导航栏位与内容区并列。阅读内的返回按当前面板、浮动工具、书库三个层级处理，方便后续接入系统返回手势。[Android 自适应布局](https://developer.android.com/develop/adaptive-apps/guides/list-detail)

### 移动端导航归属评审

当前原型在 iOS 把阅读目标放在底栏且把订阅、下载和设置放进「更多」，Android 则把下载放在底栏、订阅放进「更多」。同一条取书流程由此跨越多个入口，书库分类也在两个位置出现。下一轮建议统一两端的功能归属，保留各自的界面组件。

Apple Books 把续读与阅读目标放在首页，系列和收藏归书库。它也有独立的搜索和商店入口，对应自身的内容发现能力。Kindle 把找书、筛选和按最近排序放在书库，同步则在「更多」。Kobo Android 把收藏放在书库内部；Kobo iOS 确实有「更多」，其官方操作指引用它进入账户、帮助或设置。Kobo 的阅读外观仍从书内工具进入。SeaReader 没有商店和账户流程，订阅书源及下载队列属于同一条获取图书的流程。[Apple Books 首页与书库](https://support.apple.com/guide/iphone/iphc1af7c57/ios) · [Apple Books 阅读目标](https://support.apple.com/guide/iphone/iph6013e96f4/ios) · [Kindle 书库查找与同步](https://digprjsurvey.amazon.com/csad/help/node/TsdpGRrbNmNohmj2Q9?theme=light) · [Kobo Android 收藏](https://help.kobo.com/hc/en-us/articles/360017707814-Organize-your-eBooks-and-audiobooks-on-your-Kobo-Books-app-for-Android) · [Kobo iOS 设置与下载管理](https://help.kobo.com/hc/en-us/articles/360017708034-Remove-items-from-the-Kobo-Books-with-the-Manage-Download-menu-on-iOS) · [Kobo 书内排版](https://help.kobo.com/hc/en-us/articles/360017865293-Adjust-page-margins-line-spacing-and-more-on-the-Kobo-Books-app-iOS-Android)

| 归属 | 具体功能 |
| --- | --- |
| 首页 | 继续阅读、今日阅读目标、年度已读；目标卡进入统计及调整。 |
| 书库 | 全部书籍、书库搜索、格式筛选、系列、想读、已读完和自建收藏；导入文件放在书库顶栏，排序与封面／列表属于当前列表。 |
| 书源 | RSS/OPDS 订阅、查看源书目、下载队列。支持从任务进入临时预览或正式入库。任务完成后可打开书库，书库继续承载正式入库的书。 |
| 全局设置 | 从首页右上角进入。管理界面语言、书库主题、下载偏好与阅读数据导出／恢复。 |
| 阅读器 | 排版、阅读背景、目录、页码、书内查找、书签、笔记、OCR 和翻译从对应阅读场景进入。 |

建议手机底栏使用 **首页 · 书库 · 书源**。下载队列在书源页内保持可见，进行中的任务可在「书源」上显示状态。macOS 和平板侧栏可展开同样的分组，下载队列也可作为书源下的直达项。这套归属已应用到原型。手机的书源页保留「订阅」和「下载队列」两个入口，macOS 和平板侧栏也按书库和书源分组。

### 功能一致性的验收口径

- 在每端覆盖 Windows 基线中的导入与格式自动识别、继续阅读、书库分类、排序、收藏、重读、阅读目标、主题和三语，以及 RSS/OPDS 下载、临时预览与书库入库。今日上架以真实入库时刻计算 24 小时。
- 可重排内容使用稳定的原文锚点；固定版式记录物理页及页内位置。设备各自生成页码。以同一组大 TXT、横竖排 EPUB、扫描和可选字 PDF、CBZ、无 DRM Kindle 样本核对跨章、改字号、缩放与续读。
- 原型可验证界面入口和示例状态。真实解析、翻译模型、OCR、下载、系统分享、系统返回和无障碍播报需要原生端验收。手机与平板采用同一功能范围，布局和入口随设备调整。

发布时更新本文件和原型中的版本号、截图与交互描述，统一指向同一个已发布 Windows 基线。
