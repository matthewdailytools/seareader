# SeaReader 跨端迁移指南

适用 [macOS](#macos)、[iOS](#ios)、[iPadOS](#ipados) 和 [Android](#android)。本次对照 Windows 原生提交 [655dcb4](https://github.com/matthewdailytools/seareader/tree/655dcb43f95c6ff6918e9753e23e4c799fd11391)。以下平台设计是开发目标。各端实际完成度以对应构建和测试记录为准。

## 接手现有工程

1. 记录目标工程的分支、提交、可运行构建和支持的设备。若平台代码在另一分支，保留该分支的工作，单独查看本仓库 main 上的指南和样本。无需用 Windows 工程覆盖平台工程。
2. 对照[跨端功能验收](SeaReader-跨端功能验收.md)的每个子项，先盘点已有入口、真实实现、数据保存与失败路径。已有功能先复测，缺项按下文顺序补齐。保留原有编号，平台列单独填写。
3. 行为和数据语义查基线源码与测试。视觉先看下方设计稿，再看实机图如何容纳真实书目和操作。平台控件、返回方式、窗口管理按本指南适配。[交互原型](SeaReader-四端原型.html)用于理解导航，Windows 页仍为 .246。原型缺少的入口也要按清单检查。
4. 如材料冲突，记录具体操作、基线行为和拟采用的平台等效方案。提交时附真实运行结果。没有构建、样本或实测证据的项保持待核对。

**范围**包括本地阅读、书库、书源、目标、标注、OCR、翻译和阅读数据交换。听书、朗读、播放控制、媒体键和语音包安装已移出范围。系统读屏仍需验收。Windows v1 阅读数据交换继续使用 JSON 文件。通过 WorkOS 登录后，用户可在账户界面主动同步 TXT、EPUB 和 PDF 的书目、阅读位置和书签，并逐本传输私有原书。[四端线上账户验收](SeaReader-跨端功能验收.md#workos-public-all-four-native)

若 Mac 或移动端正在独立分支开发，可在同一仓库执行以下命令查看最新交接材料。命令更新远端跟踪信息，保留当前分支和未提交代码。图片可从 [GitHub 实机目录](https://github.com/matthewdailytools/seareader/tree/main/native/design/windows)查看。

```sh
git fetch origin main
git show FETCH_HEAD:SeaReader-跨端迁移指南.md
git show FETCH_HEAD:SeaReader-跨端功能验收.md
```

## 视觉基准与实机对照

三套外观均可选择，另有跟随系统。下表每组包含首页、阅读工具可见和收起后的 Windows 原生画面。使用同一独立样例书库，截图只含客户端。宽窄尺寸是对照条件，移动端依据实际可用宽度、字号和安全区布局。

| 设计稿 | 宽窗 1280 × 820 | 窄窗 400 × 740 |
| --- | --- | --- |
| [暖纸书房原稿](native/design/light.png) | [书库](native/design/windows/light/home-wide.png) · [阅读](native/design/windows/light/reader-wide.png) · [收起工具](native/design/windows/light/reader-wide-quiet.png) | [书库](native/design/windows/light/home-narrow.png) · [阅读](native/design/windows/light/reader-narrow.png) · [收起工具](native/design/windows/light/reader-narrow-quiet.png) |
| [清透浅色原稿](native/design/cool.png) | [书库](native/design/windows/cool/home-wide.png) · [阅读](native/design/windows/cool/reader-wide.png) · [收起工具](native/design/windows/cool/reader-wide-quiet.png) | [书库](native/design/windows/cool/home-narrow.png) · [阅读](native/design/windows/cool/reader-narrow.png) · [收起工具](native/design/windows/cool/reader-narrow-quiet.png) |
| [墨色夜读原稿](native/design/dark.png) | [书库](native/design/windows/dark/home-wide.png) · [阅读](native/design/windows/dark/reader-wide.png) · [收起工具](native/design/windows/dark/reader-wide-quiet.png) | [书库](native/design/windows/dark/home-narrow.png) · [阅读](native/design/windows/dark/reader-narrow.png) · [收起工具](native/design/windows/dark/reader-narrow-quiet.png) |

[缺封面时的实机示例](native/design/windows/fallback.png) · [六幅备用插画](native/SeaReader.Native/Assets/LibraryCovers.png) · [插画选择与裁切](native/SeaReader.Native/LibraryCoverArt.cs)。截图中的样例封面取自 [Standard Ebooks](https://standardebooks.org/) 的书封图，示例书名和进度仅供排版对照。

| 语义颜色 | 暖纸书房 | 清透浅色 | 墨色夜读 |
| --- | --- | --- | --- |
| 书库底色 | `#F3EFE6` | `#EAF1F7` | `#19211E` |
| 导航底色 | `#203C31` | `#D9E8F2` | `#141D19` |
| 导航选中 | `#3A5949` | `#B9DEE5` | `#37453A` |
| 书库强调色 | `#315743` | `#126F76` | `#E7BC82` |
| 阅读窗口底色 | `#EEEAE1` | `#DCE8F0` | `#151E1A` |
| 正文纸色 | `#FFFCF5` | `#FFFFFF` | `#302F29` |
| 正文文字 | `#272E27` | `#192C3A` | `#F3E8D5` |

颜色取自[书库主题](native/SeaReader.Native/MainWindow.LibraryTheme.cs)和[阅读主题](native/SeaReader.Native/MainWindow.ReaderTheme.cs)。系统高对比度优先，选中、失败和进度同时提供文字、形状或读屏状态。

### Windows 三套外观的布局差异

- **暖纸**使用深绿导航和开放的续读区。**清透**使用浅蓝导航、青色选中标记、分开的浅色续读卡和目标卡，宽窗封面更大。**夜读**使用深墨色分区、琥珀色进度、深色书页。相同宽窗示例依次为六、五、六列。窗口收窄时按空间重排，保留封面比例。
- 模块用圆角、间距和浅凹阴影过渡。避免默认网格线、逐项描边和装饰分隔条。滚动指示应低干扰，桌面可拖动。键盘焦点、触控目标与读屏名称保持清楚。
- 书库的 `system` 随系统明暗选择暖纸或夜读，显式选择为 `light`、`cool`、`dark`。阅读器的 `system` 表示跟随书库，另可单选上述三种纸色或 `sepia` 护眼。切换书库后，已打开且跟随的阅读器立即更新，独立纸色保持。重启验证。旧书库值 `paper` 映射到暖纸，勿与翻页效果的同名值混用。
- 书库外观是本机偏好。Windows 新开阅读窗口读取共享阅读偏好，逐书永久保存纸色不在当前契约中。v1 可交换的阅读外观含 `reading-appearance` 内的 `theme`。恢复到另一设备后，跟随模式使用该设备书库主题。对照[恢复校验](native/SeaReader.Native/LibraryReadingDataImport.cs)。

### 移动端设计依据

仓库可以追溯的 Windows 设计材料是三张原稿、原生界面源码和实机图。三张原稿随 Windows 提交 `655dcb4` 落库，另有 `267ce4e` 的跨端交接记录。仓库历史中未发现与这些材料关联的 `SKILL.md`。移动端沿用主题语义、封面规则和阅读行为，导航、操作面板和窗口重排以各系统规范为依据。

| 平台 | 原生设计与验证重点 |
| --- | --- |
| iPhone | SwiftUI 标签栏承载首页、书库、书源。单列首页将续读和目标上下排列。阅读以单页为默认，目录和排版用临时面板，复测安全区、系统大字号和面板关闭后的原文位置。[Apple 布局指南](https://developer.apple.com/design/human-interface-guidelines/layout) · [Apple 标签栏指南](https://developer.apple.com/design/human-interface-guidelines/tab-bars) · [原生截图](native/ios/验收/2026-12-04/对照与实测.md) |
| iPad | 用当前窗口宽度安排书库侧栏和阅读目录。固定目录占用宽度后重新计算单双页，分屏收窄时保留原文位置及目录入口。[Apple 布局指南](https://developer.apple.com/design/human-interface-guidelines/layout) · [原生截图](native/ios/验收/2026-12-04/对照与实测.md) |
| Android | Kotlin 和 Android Views 实现手机底部导航、宽屏侧边导航和固定阅读目录。分屏或折叠按实时可用宽度重排，系统返回按当前面板和页面层级处理。[Android 移动布局与导航](https://developer.android.com/design/ui/mobile/guides/layout-and-content/layout-and-nav-patterns) · [Android Views 自适应导航](https://developer.android.com/develop/ui/views/layout/build-responsive-navigation) · [原生截图](native/android/验收/2026-12-04/对照与实测.md) |

- Apple 的 **SwiftUI Specialist** 随 Xcode 27 提供，可导出供支持 Agent Skills 的工具使用。当前项目以 Xcode 26.4 构建，界面设计依据为表中的 Apple Human Interface Guidelines。[Apple 官方说明](https://developer.apple.com/videos/play/wwdc2026/269/?time=1377)
- Google 发布了 **Android Skills**。其中 **Make app adaptive** 面向 Jetpack Compose 与 Navigation 3。当前 Android 项目采用 Kotlin 和原生 Views，导航和宽窗重排依据表中的 Android Views 指南。[Google 官方目录](https://developer.android.com/tools/agents/android-skills/browse) · [自适应 Skill 源码](https://raw.githubusercontent.com/android/skills/main/jetpack-compose/adaptive/SKILL.md)

## 各端共同的页面与状态

| 页面 | 入口与交互 | 必须保留的状态 |
| --- | --- | --- |
| 首页 | 续读为主要操作，宽窗右侧放年度目标，顶部可进入今日目标。窄窗收起并排卡，目标详情仍可达 | 最多三本续读横向可达，更多进入完整列表。无续读时可推荐最新未打开、未隐藏且未完成的书，显示开始阅读。没有候选时不伪造书或进度 |
| 书架 | 原封面优先，缺图时按书籍身份稳定选择插画并叠加书名。显示格式、阅读状态和可用书目信息，保留单书操作 | 导入和下载正式入库后，前排排序与今日上架标签同时生效满 24 小时。推荐书与标签各自判断。改名重导、预览、重读不刷新入库时间 |
| 书库 | 继续阅读、全部、系列、想读、已读完、收藏、格式筛选、搜索、排序、封面和列表。支持批量组织 | 返回原分类、搜索条件、排序、滚动位置和选中书。重读显示历史完成次数及本轮进度 |
| 书源 | 订阅、目录、下载队列各有页面。订阅条目需要下载链接，缺标题用文件名 | 刷新、取消、失败、重试、临时预览和正式入库分别记状态。返回原来源与条目。清理临时文件后已入库书仍可读 |
| 目标与设置 | 阅读目标是独立页面。今日计时、年度已读、调整目标及完成日期可达。设置容纳语言、启动与导入偏好、图片 OCR、阅读数据导出和恢复。外观保留快捷入口 | 年度按不同书籍统计，重读次数另存。同一本书的重复完成不可虚增年度书数。界面切换中英日后，动态进度、空态和错误一起更新 |
| 阅读 | 默认隐藏工具，唤出后覆盖正文。顶部显示书名和章名，提供返回、目录、书签、笔记、排版、查找和次级操作。底部页码与章节进度可点，保留跳转与回退 | 显隐不重新分页。固定页实时显示缩放比例，松手保留最终倍率。窄窗可缩短章信息，完整内容可通过详情或读屏获取 |

订阅、下载和目标使用主内容页或导航栈。临时筛选、排版和单书操作可用菜单或面板。手机一级入口固定为首页、书库、书源。次级操作按功能归类，避免增加「更多」主标签。

## macOS

- 书库采用可折叠侧栏和内容区。侧栏按书库、收藏、书源归类，工具栏提供导入、搜索、外观、设置。支持文件选择、Finder 拖入、键盘多选和上下文菜单。焦点可见，滚动条按系统偏好显示并可拖动。
- 每本书可独立开窗。保留系统窗口按钮、全屏进出、返回书库和关闭当前书。关闭书库时其它阅读窗可继续使用。多个窗口分别保存书籍位置，避免重复计时。
- 各格式目录支持显示、关闭、固定左侧和分离。分离面板跟随所属书，跨窗口切换不可跳错。窄窗改为临时面板，放宽恢复固定偏好。鼠标移入、键盘和触控板均能唤出工具。区分双指滚动、横向翻页与捏合。
- **验收路径**。拖入两本书 → 分别开窗 → 固定并分离目录 → 切换书库主题 → 阅读排版选护眼并再次切换书库主题 → 第一窗全屏再退出 → 关闭书库后继续翻页 → 重开验证位置、主题和目标计时。护眼是阅读偏好，独立于书库主题。另测键盘独立操作、VoiceOver 与源文件失去访问权限。

## iOS

- iPhone 首页使用纵向内容和可横滑续读，顶部提供导入、搜索、外观和设置。书库内部切分类，书源内部切订阅与下载。三个标签各自保存导航栈和滚动位置。长按提供单书操作，同时给出可发现的按钮。
- 文件选择和系统分享都进入同一导入流程。处理云端文件尚未下载、取消、同书重复和批量部分失败。完成后进入可离线打开的书库副本，避免依赖短期访问权限。
- 阅读默认单页，轻点正文切换浮层，页缘或横滑翻页，连续模式纵向滚动。保留系统返回手势，选字、缩放或拖动进度时暂停翻页识别。目录用可关闭面板或独立页，返回后保留目录滚动和阅读位置。排版在原操作附近或底部调整。
- **验收路径**。从分享导入 → 首页打开 → 搜索跨章命中 → 添加标注 → 返回原文 → 切后台并重新打开 → 回到原书架。另测刘海与底部安全区、放大文字、横屏、VoiceOver、网络中断和单手返回。

## iPadOS

- 宽窗使用侧栏和内容区，窄窗复用手机导航。书库分类和阅读目录分别保存展开偏好。支持文件拖放、指针、外接键盘和触摸。多窗口可用时，阅读位置、返回栈和分离面板归属到各自窗口。
- 按扣除安全区和固定目录后的可用宽度决定单双页。双页保留书脊和适合阅读的行宽。分屏收窄时将固定目录转为临时面板，恢复宽窗后回到原偏好。可分窗时提供独立目录，否则提供保留上下文的独立导航视图并记录等效限制。
- **验收路径**。横屏打开双页 → 固定目录 → 选中章节 → 分屏收窄 → 旋转 → 恢复宽窗 → 回退。逐步比对原文锚点、页码、目录选中项和工具状态。再用外接键盘重复，验证焦点与触摸结果一致。iPhone 的结果单独保存。

## Android

- 手机使用三项底部导航，宽屏切换导航栏或侧栏。平板、折叠屏和多窗口按实际窗口宽度判断。展开后支持双页与固定目录，收窄时保留原文和目录状态。能分窗时验证分离导航，其余形态提供可返回的独立目录页。
- 系统文件选择和分享接收统一处理内容流、缺失文件名、临时授权、取消和重复导入。正式入库保存可持续访问的副本。下载进入后台、网络变化或进程被回收后，重建队列并显示真实状态。无法续传时明确重试方式，禁止把残缺文件当成已完成。
- 系统返回依次处理当前临时面板、子页面、阅读器及来源列表，遵循实际打开顺序。系统边缘返回优先，正文翻页避开冲突。支持 TalkBack、字体放大和外接键盘。系统栏显隐不改变阅读锚点。
- **验收路径**。分享导入 → 订阅下载 → 切后台并中断网络 → 恢复或重试 → 预览并入库 → 展开宽屏固定目录 → 折叠后逐层返回。再测进程重建、仅 Wi-Fi 限制和重复入库。手机与大屏结果分开记录。

## 实施顺序与交付条件

| 顺序 | 对照编号 | 可运行结果 |
| --- | --- | --- |
| 1. 盘点与数据 | LIB-01、SYS-02 | 建立书籍身份、原文件访问、阅读锚点、事务恢复和测试书库。先跑同书改名、缺书、重复恢复和失败回滚 |
| 2. 书库与视觉 | LIB-02 至 LIB-04、VIS-01、VIS-02 | 接真实书目，完成三套外观、推荐与续读、目标、重读、上架到期、宽窄切换和空状态 |
| 3. 阅读内核 | FMT-01 至 FMT-04、RD-01 至 RD-03 | 每个格式都能识别、打开、翻页、定位、退出和续读。覆盖横竖排、单双页、连续滚动、真实手势和字号变化 |
| 4. 阅读工具 | RD-04、SYS-01 | 打通选字、查找、书签、笔记、高亮、OCR 和翻译。验证模型缺失、下载失败、离线使用、三语和读屏 |
| 5. 书源与跨端往返 | SRC-01、SRC-02、SYS-02 | 从订阅走到正式入库和阅读，再做 Windows → 目标端 → Windows 的数据往返。验证冲突、缺失项和重复执行 |
| 6. 分端验收 | 全部子项 | 使用目标端安装构建验证升级、重启、权限与真实设备交互，提交差异和证据 |

### 实现时先约定的边界

- **格式识别**。按文件内容和容器结构识别，扩展名仅作线索。单独验证 TXT、EPUB、PDF、FB2 和压缩 FB2、HTML／XHTML、DOCX、ODT、CBZ、无 DRM 的 MOBI、支持的 AZW／PRC、AZW3 和 AZW4。损坏、受保护或不支持时给出明确提示。参考[格式识别](native/SeaReader.Native/BookFormats.cs)。
- **阅读连续性**。可重排文本持久化原文位置，固定版式保留物理页及页内位置。字号、方向、分屏和目录宽度变化后，从原文锚点重排。后台分页与渲染结果只应用于当前书和当前布局。快速连续翻页、反向退回及连续捏合时，旧任务不得覆盖最新位置和倍率。
- **性能**。大 TXT 先显示可读首屏，再补全目录与总页数。分别记录导入、打开首帧、完整分页耗时和设备条件。字号改变后重新计算 TXT 与 EPUB 页数，不把旧总页数冒充新结果。PDF 默认在空间允许时双页适配，支持放大和缩小。用 AZW4 连续从 100% 放大到 125% 再到约 158%，检查实时比例和松手后画面。
- **数据交换**。先导入相同原书，再恢复阅读数据。核对哈希、格式、原文定位、标注、OCR、收藏、目标和重读。交换文件不含原书。无法解码的位置单独报告，不以近似百分比静默覆盖本机记录。字段、单位、样本和冲突规则见[交换契约](SeaReader-跨端功能验收.md#数据交换契约)。
- **依赖替换**。逐端验证解析器、字体、OCR 和翻译模型的可用性、分发条件、离线能力和体积。Windows 可执行文件、运行时和专用测试程序留在 Windows 参考环境。其它端复用样本、断言和数据语义，用目标端可运行的实现验证。

### 从现有实现定位行为

| 需要查明的问题 | Windows 参考 |
| --- | --- |
| 哪些书会进入续读，何时改为推荐，如何回到原书卡 | [续读选择](native/SeaReader.Native/MainWindow.LibraryContinue.cs) · [首页与返回测试](native/tests/LibraryReaderReturnSmoke.cs) |
| 如何区分重读轮次、年度已读、日时长与恢复位置 | [重读](native/SeaReader.Native/LibraryStore.Reread.cs) · [目标](native/SeaReader.Native/LibraryStore.ReadingGoals.cs) · [续读](native/SeaReader.Native/LibraryStore.Resume.cs) |
| 工具栏如何随宽度变化，章节与页码如何共存 | [标题栏测试](native/tests/ReaderTitlebarSmoke.cs) · [章节进度](native/SeaReader.Native/MainWindow.ChapterProgress.cs) |
| 如何复现大 TXT、竖排跨章和固定页缩放问题 | [首屏与分页](native/tests/ReaderStartupSpreadSmoke.cs) · [竖排](native/tests/ReaderVerticalReflowSmoke.cs) · [AZW4](native/tests/ReaderPrintReplicaSmoke.cs) |
| 如何验证订阅、下载、预览和入库的边界 | [下载队列](native/SeaReader.Native/DownloadQueue.cs) · [链路测试](native/tests/LibraryTransferPageSmoke.cs) · [测试书源](native/tests/FormatFeed/server.py) |

### 每次交付附带的证据

1. 每套外观至少提供首页、阅读工具显示和收起三张实机图，宽窄形态分别记录。固定同一批书、相同阅读位置和目标进度。补测缺封面、长标题、空库、深色、字体放大和中英日切换。对比工具收起前后的正文首尾，记录与设计稿的差异。
2. 用[验收样本与命令](SeaReader-跨端功能验收.md#fixtures)逐格式测试。往返翻页比对每页首尾原文，不能只核对页码。保留失败复现步骤。模拟器通过后，涉及手势、分享、文件授权、后台和读屏的项目补真实设备结果。
3. 按子项记录。平台等效需说明替代入口、能完成的任务、无法覆盖的情形及验证证据。延期或受阻保留在差异列表。不同平台、不同尺寸的结果不可互相代填。

```text
平台 / 设备 / 系统 / 窗口尺寸
目标提交 / 构建 / Windows 对照提交
子项编号 / 样本及 SHA-256 / 前置状态
操作 / 预期 / 实际 / 重启或返回结果
状态 / 截图或日志链接 / 差异与待办
```

后续 Windows 行为变化时，同步更新基线提交、受影响编号、截图或样本，并把受影响平台标为待复测。保留未受影响子项的原有证据。

## 当前云同步与冲突历史对齐（2026-12-28）

此轮云同步以 macOS 当前实现和[云同步最新交互原型](SeaReader-云同步交互原型.html)为产品基准，平台原生导航提供同步清单和书籍详情的历史入口。共同数据契约见 [SYNC-API](website/SYNC-API.md)。Windows 由独立 Windows Codex 完成 WPF 实现及本机证据，主控核对分支、diff、验收记录与候选摘要。

- 新服务历史能力由鉴权 `GET /api/v1/sync/conflict-history` 确认。同步器先提交持久待发操作，再以最新进度修订、恢复世代及完整候选数量发起 `progress.archive`，保留已接受进度并归档候选。旧服务不支持时保留待处理，不能假设自动解决。
- 历史按书目、账号、分页读取，恢复位置提交新的 `progress.set`，恢复历史书签使用新的稳定 ID。实际读取期间仍保护正在阅读的本机位置；账号、书目恢复世代发生变化时重新验证。
- 清单中元数据进度以真实待发操作 ID、回执和持久化状态为依据。原 `progress_conflict` 或竞争归档的回执在历史证实对应候选全部归档后显示明确归档结果；不把未经历史确认的失败行转为完成。原书使用实际字节量与校验，读记回执与随后远端读回分别核对。
- 本地与 Staging 的协议证据、实装版本、真实账号与剩余差异统一登记在[三端对齐差异清单](SeaReader-三端对齐差异清单-2026-12-27.md)。正式签名、真机和未执行的 Windows 最新验收独立登记。
