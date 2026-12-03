# SeaReader macOS 与 Windows 246 功能对照

Windows 基线为发布标签 `v0.1.0-native-internal.246`，提交 `ad103f0e354bb8d38baf18bcb4962d4d5cee9574`。Windows 栏按该标签的 README、实现或测试用例核对。macOS 栏按本仓库对应文件核对。**已实现**表示存在完整的基本操作路径，**部分**表示具体差异仍可观察，**缺口**表示未找到相应实现。表中的测试名提供复测入口，运行结果另见[验收记录](验收记录.md)。Windows 真机对照、视觉截图、macOS Intel 真机及下文所列设备交互仍需验收。

## Windows 发布沿革与对标重点

远端 Git 标签和 GitHub Releases 各确认 90 条历史记录，其中 88 条为 Windows 原生版，2 条为早期 Electron 内测版。本表按能力归纳里程碑；每版独立说明见 [Windows 发布沿革](Windows发布沿革.md)。版本号以实际发布标签为准。发布说明里的测试是 Windows 发布方记录；本轮用源码和用例核对行为，没有重跑对应安装包。[GitHub Releases](https://github.com/matthewdailytools/seareader/releases)

| 发布阶段 | 发布内容与本轮对标意义 |
| --- | --- |
| Electron `.1–.2` → 原生 `.1` | Electron 按四端原型布局提供听书及阅读工具。原生 `.1` 建立按内容识别、多格式阅读、扫描 OCR、离线翻译、RSS／OPDS 和收起阅读工具的基线，原生发布说明明确移除听书。Mac 听书为附加能力。 [Electron .2](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-internal.2) · [原生 .1](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.1) |
| `.84`，`.156–.162` | 从纸型、自动单双页、原书起点、原书页码和脚注，迭代到悬停工具、适应窄窗、固定位页脚、进度预览和分区聚焦。 `.157` 确认点浮层外及第一次点页缘只收起， `.160–.162` 确认工具回焦、术语和复习入口、F6 区域切换。 [原生 .84](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.84) · [原生 .157](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.157) · [原生 .162](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.162) |
| `.163–.174`，`.178–.182` | 标题栏、首次双页绘制、实时缩放、全屏、字号、阅读方式、快速连翻和窄窗的浮层位置多次改版。验收要观察首屏、切换帧和原文接缝，不能只检查按钮存在。 `.179` 将横排 RTL 的跳章方向贯穿分页、滚动和混合章节。 [原生 .165](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.165) · [原生 .174](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.174) · [原生 .179](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.179) |
| `.175–.177`、`.197`、`.204–.214` | 书库增加浏览和焦点恢复、宽窄书卡横移、独立阅读窗口回访、读完日期、重读、阅读目标和单书偏好。 `.212` 重读与已读统计分别计量， `.214` 阅读方式和 PDF 视图按书保存。 [原生 .177](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.177) · [原生 .212](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.212) · [原生 .214](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.214) |
| `.183–.192`、`.215–.217`、`.222` | 搜索、原书页码、目录和书签逐步采用可取消定位，成功后才覆盖原位置和历史。 `.215` 加续查按钮， `.216` 支持 F3 已加载命中， `.217` 支持在批次边界自动续查和取消。 `.217` 也新增阅读窗口前台暂缓熄屏。 [原生 .189](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.189) · [原生 .217](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.217) · [原生 .222](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.222) |
| `.191–.196`、`.199–.203` | 竖排与混排以实际字符、原作者的跨页留白及横向滚动位置为基准。首屏、单双页和恢复不能只记录章节。 `.201` 添左侧固定目录， `.202` 添实际章高亮， `.203` 固定目录和查找同时工作且各记焦点。 [原生 .196](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.196) · [原生 .201](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.201) · [原生 .203](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.203) |
| `.206`、`.211`、`.213`、`.223–.224` | 全屏往返保留导航草稿和焦点。固定目录为另一个浮层让出可用区域。 `.223` 将停靠、分离推广到目录和页码导航，串起书库内订阅、下载、目标； `.224` 将停靠种类与宽度按书保存，要求恢复后的第一个纸面帧就使用相应宽度。 [原生 .206](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.206) · [原生 .223](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.223) · [原生 .224](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.224) |
| `.218`、`.220–.221` | 本地 EPUB 元数据识别系列与卷号，统一书库及阅读书籍信息入口。 `.220` 添加无 DRM Kindle、ODT 和 CBZ。 `.221` 独立添加单 PDF 的 AZW4 Print Replica，通过固定版式路径接上原生 PDF 功能。 [原生 .218](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.218) · [原生 .220](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.220) · [原生 .221](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.221) |
| `.225–.232`，`.236`，`.239–.240`，`.244` | `.225–.226` 新增 PDF／AZW4 作者目录及异步等待。 `.227–.230` 将目录和缩略图间切换依次扩展到 PDF、固定版 EPUB、TXT 和可重排 EPUB。 `.228` 保留页码输入、选区和焦点， `.230–.231` 补分离子窗快捷键与屏幕落点， `.232/.236` 补选中态、可访问名称和宽度。 `.239–.244` 继续加 TXT 小节及 AZW4 导航回归。 [原生 .225](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.225) · [原生 .228](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.228) · [原生 .231](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.231) · [原生 .244](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.244) |
| `.220–.221`、`.233–.243` | 下载逐步处理源标题及文件名回退，状态页焦点不丢失，样式与键盘行为统一，再补窄窗、Wi-Fi 保存焦点、格式取消及超时重试。Mac 已有基本下载队列，单测超时之外仍应按实际窗口验证焦点与状态。 [原生 .234](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.234) · [原生 .242](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.242) · [原生 .243](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.243) |
| `.245–.246` | `.245` 完成中英日界面及语言切换中的双页回归。该标签内 `93ce0be` 把纸面捏合从打开缩略图改为实时字号或原稿缩放。 `.246` 的 `ad103f0` 进一步处理前一次原稿重绘中再次捏合，继续显示图像和最终百分比。README 中早期捏合打开缩略图的两段描述未同步，见下方输入对照。 [原生 .245](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.245) · [原生 .246](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246) |

## macOS 0.1.3 安装版验收

2026 年 12 月 3 日实测构建 5。左侧目录可固定、分离和收回，固定时可同时查找。关书重开恢复第二章和调整后的 256 点栏宽。分离窗选第三章会驱动原书翻页，F6 回到正文。目录与页码互切、收回子窗后，未提交的页码和输入焦点均保留。

安装版还走通了本机 RSS 订阅、EPUB 下载入库、PDF 双页内容预览，以及同系列卷序和「下一卷」。两种架构的自动化各通过 70 项，其中 11 个格式样本逐个验证下载字节、预览、入库和重新打开。下列矩阵保留更细的操作条件与待验证场景。见[本机验收记录](验收记录.md)。

## 本轮明确要求

| 项目 | macOS 源码对照 |
| --- | --- |
| 24 小时内首次导入的书排在前面并显示「新导入」 | **已实现**。用首次入库时间计算 24 小时有效期。首页书架和「全部书籍」使用新书优先，新书组按导入时间倒序；网格与列表均显示标签。到期后恢复当前排序；手动排序和搜索范围继续遵守各自规则。重复导入或再次打开不刷新首次导入时间。见 [LibraryStore.swift](Sources/LibraryStore.swift)、[SeaReaderApp.swift](Sources/SeaReaderApp.swift) 和 [SmokeTests.swift](Tests/SmokeTests.swift)。此项按用户要求单独登记。 |
| 默认导入后留在书库 | **已实现**。默认关闭导入后打开偏好。Finder 打开文件走系统打开入口。此项与「新导入」排序、标签独立。对照 Windows README 的启动及导入偏好，见 [SeaReaderApp.swift](Sources/SeaReaderApp.swift) 和 [ReaderSettings.swift](Sources/ReaderSettings.swift)。 |

四端原型的「切端」属于浏览器状态验收。原型复用搜索状态，平台按钮切换时重建阅读界面。当前回焦路径只匹配按钮动作，工具原文及结果编辑未随输入保存，切端后的文本草稿和选区仍需单列验证。 macOS 原生版则以书籍 ID 独立打开窗口，下表分开核对同窗面板切换、前台窗口切换和全屏往返。见[四端原型](../../SeaReader-四端原型.html)。

## 书库、文档和数据

| Windows 246 能力及证据 | macOS 状态与当前依据 |
| --- | --- |
| TXT、EPUB、PDF、FB2、FB2.ZIP、HTML、XHTML、DOCX、ODT、CBZ，按内容识别。README「导入时按内容识别」及 `BookFormats.cs`、`ReaderExtraFormatsSmoke.cs` | **已实现**。由内容检测分派，含 ODT 元数据、层级与空白解析，CBZ 图片自然排序、分页及 OCR 图片来源。见 [Documents.swift](Sources/Documents.swift)、[SmokeTests.swift](Tests/SmokeTests.swift)。 |
| 无 DRM MOBI、AZW、KF8（AZW3）。README「可离线阅读」及 `KindleDocument.cs` | **缺口**。Mac 导入器尚无 Kindle 容器解析路径。KFX 在 Windows 246 也未接入。 |
| 单册 PDF 版 AZW4 Print Replica、从长路径读取原稿。 `KindleDocument.PrintReplica.cs`、`ReaderPrintReplicaSmoke.cs` | **缺口**。PDFKit 可打开普通 PDF；缺 AZW4 提取和长路径样本对照。 |
| 书名、作者和文件名查找，书籍信息入口。Windows README、`MainWindow.Library.cs`、`LibraryBookInfoWindow.xaml` | **已实现**。Mac 即时筛选、可清除，有书卡信息及元数据编辑入口。见 [SeaReaderApp.swift](Sources/SeaReaderApp.swift)。Windows 从每个命名入口关闭后回到原控件的细节待单独验收。 |
| 最近三本继续阅读、精确续读、已读分类、可编辑完成日期和按月时间线。Windows README、`MainWindow.LibraryContinue.cs`、`LibraryFinishedDateWindow.xaml` | **部分**。Mac 已有继续阅读、保存与恢复位置、阅读状态、按月显示完成日期和日期编辑。Windows 特定的进度百分比计算及浏览移焦恢复需逐样本对照。见 [SeaReaderApp.swift](Sources/SeaReaderApp.swift)、[LibraryStore.swift](Sources/LibraryStore.swift)。 |
| 自建收藏、单选及多选、拖到收藏、筛选时保留浏览位置、各书架排序与显示偏好。Windows README、`MainWindow.LibraryDrag.cs`、`MainWindow.LibraryBrowse.cs`、`LibraryReaderReturnSmoke.cs` | **部分**。Mac 有多选、加入收藏、拖放、书架排序和网格/列表偏好；返回原滚动锚点、连续多选后的键盘移焦，以及窄窗抽屉的方向键规则仍需对照。见 [SeaReaderApp.swift](Sources/SeaReaderApp.swift)。 |
| EPUB 书系及书系书架。 `LibraryStore.Series.cs`、`MainWindow.LibrarySeries.cs`、`LibrarySeriesSmoke.cs` | **部分，书系和换卷已在安装版通过**。解析 EPUB 2 Calibre 和 EPUB 3 系列、卷序，后台补索引旧书。书库有「系列」书架和查找，书库及阅读的「书籍详情」显示本卷、同系列本地卷与可确定的下一卷。运行验收覆盖原元数据修改、多个系列、缺卷、相同卷序、旧书及下一卷各自续读。见 [Documents.swift](Sources/Documents.swift)、[LibraryStore.swift](Sources/LibraryStore.swift) 和 [SeaReaderApp.swift](Sources/SeaReaderApp.swift)。 |
| 阅读目标、已完成日期和统计。Windows README、`LibraryStore.ReadingGoals.cs` | **部分**。Mac 有今日与年度目标、完成日期及按月分组。Windows 首页卡片内直接调整目标、完整目标页的回退焦点及重复阅读统计未逐项对照。见 [ReaderSettings.swift](Sources/ReaderSettings.swift)、[SeaReaderApp.swift](Sources/SeaReaderApp.swift)。 |
| 阅读数据传输页、原 SQLite 与旧版 EPUB CFI 定位。Windows README、`LibraryReadingDataExport.cs`、`LibraryReadingDataImport.cs`、`LibraryTransferPageSmoke.cs` | **部分**。Mac 有自有导出/恢复和选择 Windows 副本迁移路径，覆盖可映射的书籍、阅读状态、收藏及阅读数据。Windows 数据传输页的交互与旧 CFI、原文失效后的回退语义需逐项验收。见 [WindowsMigration.swift](Sources/WindowsMigration.swift)、[LibraryStore.swift](Sources/LibraryStore.swift)。 |

## 阅读、排版和导航

| Windows 246 能力及证据 | macOS 状态与当前依据 |
| --- | --- |
| 书内文字、数字页码、原书页码表、PDF OCR 搜索。Windows README、`ReaderPrintedPageSelectionSmoke.cs`、`ReaderSearchContinuationSmoke.cs` | **部分**。Mac 有关键词、全角数字页码、原书标签和 OCR 路径。0.1.2 支持分批追加、F3／Shift+F3、取消待执行续查和保留搜索草稿。异步页面定位取消、重排后的页码作用域与面板焦点仍需对照。见 [ReaderView.swift](Sources/ReaderView.swift)。 |
| TXT 小说章节识别及卷章层级、Markdown 标题、相邻章节和章首章末快捷键。Windows README、`ReaderNovelContentsSmoke.cs` | **部分**。0.1.2 移植 Windows 246 的 TXT 章节规则，后台按需扫描、保留多语言标题、卷章层级和 UTF-16 原文位置，并接入 Option+方向键。两端的同文件逐章落点仍需实测。见 [Documents.swift](Sources/Documents.swift)、[ReaderView.swift](Sources/ReaderView.swift)。 |
| EPUB 阅读起点、目录、原书页码、链接与语义脚注。Windows README、`EpubDocument.Navigation.cs` | **部分**。Mac 读取 EPUB 地标、目录、页码表、锚点、脚注和术语。旧式 HTML 脚注、脚注方向与粗斜体、区分普通注释，以及各版式的焦点恢复尚待对照。见 [Documents.swift](Sources/Documents.swift)、[ReaderView.swift](Sources/ReaderView.swift)。 |
| 可重排分页、单双页自动阈值、长 TXT 后台分页、重排后原文续读。Windows README、`ReaderStartupSpreadSmoke.cs`、`ReaderLiveResizeSmoke.cs` | **部分**。Mac 有分页、连续滚动、自动/单/双页和分页位置模型。Windows 的 97%/95% 阈值、完整行及 2∶3 纸型留白、首组双页等待及窗口临界点等效果需用真实窗口对齐。见 [ReaderView.swift](Sources/ReaderView.swift)。 |
| EPUB 可重排跨页指定左、右、居中；书脊装订方向、独立空白侧和横向章节规则。Windows README、`ReaderMixedFlowRtlSmoke.cs` | **部分**。Mac 读取原书方向和 spread 声明，横排与固定版均有页面展示。未验证章节首叶、空白页和横竖互切时的成对规则。见 [Documents.swift](Sources/Documents.swift)、[ReaderView.swift](Sources/ReaderView.swift)。 |
| 竖排与横竖混排 EPUB 的原 XHTML 样式、ruby 注音、竖排标点、横排数字、原书对齐。Windows `EpubVerticalStyles.cs`、`ReaderVerticalReflowSmoke.cs` | **缺口**。Mac 固定版式由 WebKit 显示；可重排路径仍无法作为完整的竖排和混排阅读器使用。 |
| 竖排 EPUB 真实双页、左右起排、占位空白侧和末页居中。 `MainWindow.VerticalEpubSpread.cs`、`ReaderVerticalBlankPageSmoke.cs` | **缺口**。尚缺可重排竖排双页排版。 |
| 竖排 EPUB 横向滚动、跨章边界、重启还原精确栏位和大图位置。 `MainWindow.VerticalEpubScroll.cs`、`ReaderFlowSwitchSmoke.cs` | **缺口**。Mac 的连续阅读路径无法覆盖上述竖排行为。 |
| 竖排及混排全书累计页码、章内余页、数字搜索和原书标签跳转。 `MainWindow.VerticalBookPagination.cs`、`ReaderVerticalPrintedSearchSmoke.cs` | **缺口**。已存在横排数字/标签搜索；缺竖排的统一分页与落点。 |
| 竖排缩略图、拖动时跨章逐页预览及纸页动效。 `MainWindow.VerticalEpubThumbnails.cs`、`MainWindow.VerticalEpubTransition.cs` | **缺口**。缺适配竖排原文布局的预览和过渡。 |
| 竖排选字、查找、翻译、标注、主题及原文定位。 `MainWindow.VerticalSelection.cs`、`MainWindow.VerticalEpubPalette.cs`、`ReaderVerticalSearchSmoke.cs` | **缺口**。Mac 已有通用阅读工具；缺竖排原文选区与定位集成。 |
| 横排 EPUB 段落与行内文字双向继承、CSS `direction`。Windows README、`ReaderMixedFlowRtlSmoke.cs` | **部分**。已有原书翻阅方向；段落和行内混合方向到原文范围的行为尚无对照证据。 |
| PDF 原稿页、缩放、物理页导航、标题目录、书签及目录尺寸适配。Windows README、`ReaderPdfSearchHistorySmoke.cs` | **部分**。Mac 使用 PDFKit 原稿显示，并有文字、页码和标注路径。双页等比例、首尾单页居中、页内目录位置和缩放/连续滚动时的快捷键仍需按原稿对照。见 [ReaderView.swift](Sources/ReaderView.swift)。 |
| 固定版 EPUB 原稿、跨页、选字、高亮与可键盘访问的锚点。Windows README、`FixedEpubPageBook.cs` | **部分**。Mac 有隔离 WebKit、固定内容与页幅、图片和链接路径；XHTML/SVG 精确选区和已保存标注随重排的行为仍需对照。见 [Documents.swift](Sources/Documents.swift)、[ReaderView.swift](Sources/ReaderView.swift)。 |
| 目录与缩略图互切、独立停靠/分离窗口、分隔线宽度记忆、草稿和导航循焦。 `ReaderNavigatorDockSmoke.cs`、`MainWindow.ReaderNavigator.cs` | **部分**。Mac 本轮有浮层、左侧停靠、子窗、页码草稿和按书宽度路径。安装版已复验固定目录与查找共存、F6 回正文、切换后草稿和输入焦点、关书重开恢复宽度。首帧几何及多屏边界见下方复现矩阵。 |
| 缩略图显式入口、拖动进度条时预览、松开才定位、取消保持位置。Windows README、`MainWindow.ReflowThumbnails.cs` | **部分**。Mac 有菜单和快捷键的缩略图入口。拖动进度时的跨章预览及取消时序需对照。捏合按 .246 发布源码进行缩放，具体见导航复现矩阵。 |
| 页角往返与连续跳转保留最初位置。Windows README、`ReaderPdfSearchHistorySmoke.cs` | **已实现基础路径**。0.1.2 保留首次跳转的来源，新增 Option+Page Up／Page Down 往返。PDF 页内精确位置与取消尚待对照。见 [ReaderView.swift](Sources/ReaderView.swift)。 |
| 页脚附近跳页浮层、实时重排时输入与焦点保留、本章余页。Windows README、`ReaderLiveResizeSmoke.cs` | **部分**。Mac 有页码输入。浮层位置与 Windows 工具显隐时的纸面稳定、本章余页全条件及草稿焦点矩阵需对照。 |
| 独立阅读窗口、全屏、回到书库、按书恢复窗口位置和尺寸。Windows README、`ReaderFullScreenNavigationSmoke.cs` | **部分**。Mac 有独立阅读窗口、F11／Esc 原生全屏和 ⌘L 回书库。多屏可用工作区、缩放和全屏中关闭等边界需设备验收。见 [SeaReaderApp.swift](Sources/SeaReaderApp.swift)。 |
| 自动隐藏页顶/底部工具，F/F6、Shift+F6、Esc 与按钮焦点返回，宽窄标题栏。Windows README、`ReaderTitlebarSmoke.cs` | **部分**。Mac 有沉浸、区域焦点切换与快捷键代码。悬停保持、浮层回焦和窄窗细则尚未逐项对齐。 |
| 纸页翻动、淡入、关闭动效，短滑松手回弹和尊重系统动效偏好。 `ReaderAnimatedTurnSmoke.cs`、`MainWindow.VerticalEpubTransition.cs` | **缺口**。尚缺对应翻页动效选择及手势反馈。 |
| 选择两侧页边均前进、触控板按主方向限一次翻页。Windows README「两侧页边均前进」 | **部分**。0.1.2 分页滚动按主轴限一次翻页，忽略惯性，连续阅读和放大原稿保留原生滚动。两侧页边均前进、滑动预览和实体触控板验收尚待完成。 |
| 经典、舒展、醒目预设独立持久化，字重、对齐、80%–160% 词距、英语断字及单独恢复。 `MainWindow.Appearance.cs`、`ReaderAppearanceControls.xaml` | **部分**。Mac 设置有字体、行距、字号、页边距、皮肤及版式；缺 Windows 同等的可自定义预设、词距、断字及恢复范围。 |
| 逐行辅助、淡化引导与跨页逐行。 `MainWindow.LineGuide.cs`、`ReadingLineGuide.cs` | **缺口**。未找到逐行辅助入口和持久设置。 |
| 书页独立亮度、系统高对比色、阅读时保持显示器唤醒。Windows README、`ReaderDisplayAwakeSmoke.cs` | **缺口**。现有主题切换可用；独立亮度和设备辅助行为需新增并验证。 |

## 标注与工具

| Windows 246 能力及证据 | macOS 状态与当前依据 |
| --- | --- |
| 书签添加/取消、书签列表、按稳定原文位置识别与返回。Windows README、`ReaderSearchContinuationSmoke.cs` | **部分**。Mac 有书签添加与列表；Windows 等待目标页就绪期间取消、关闭后恢复精确焦点及所有版式重排仍需对照。见 [ReaderView.swift](Sources/ReaderView.swift)。 |
| 原位高亮改色、笔记编辑、独立移除、保留草稿、按类型过滤并回到原文。Windows README、`LibraryStore.Highlights.cs` | **部分**。Mac 有高亮、笔记、编辑、筛选和定位路径。点击原文时浮层位置、仅笔记的点线、删除双方的独立语义、临时草稿和 PDF/EPUB 区域定位需逐项对照。 |
| EPUB 插图自然排版、打开清晰版、查找替代文字、键盘与捏合焦点、任意转向时保留图内位置。Windows README、`MainWindow.VerticalIllustrations.cs` | **部分**。Mac 可读 EPUB 图片与链接。替代文字的结果描边、图内位置保留、完整手势和竖排排版缺少等效验收。 |
| 标注与术语复习卡片、卡片返回原文。Windows README、`MainWindow.Glossary.cs`、`StudyCardsWindow.xaml` | **部分**。Mac 有术语、学习卡片及标注导出。卡片排序、翻面、空格换页、Esc 回焦和原文往返需对照。见 [ReaderView.swift](Sources/ReaderView.swift)。 |
| 中、英、日图片 OCR，扫描页保存结果供搜索。Windows README、`OcrEngine.cs` | **已实现**。Mac 通过 Vision，结果可编辑、复制、入页及转翻译。不同系统语言包的精度及固定版/扫描件样本仍待设备验收。见 [ReadingTools.swift](Sources/ReadingTools.swift)。 |
| 中、英、日离线翻译、按方向安装和校验。Windows README、`NativeTranslation.cs` | **已实现**。Mac 有系统翻译及本地工作进程，模型校验后可离线。系统下载 UI、所有语言方向和 Intel 真机另列验收。见 [ReadingTools.swift](Sources/ReadingTools.swift)、[stage-translation.sh](stage-translation.sh)。 |
| 中英日界面本地化及切换中的原文与跨页保持。发布说明 .245、`93ce0be` | **缺口**。Mac 系统组件可跟随系统格式；应用中文命令、错误和阅读状态字符串尚未统一做三语切换。要用同本跨章 EPUB 验收书库、阅读、目录、进度与错误提示随语言同步切换。 |
| RSS 2.0、OPDS、HTTP/HTTPS/FTP 队列、临时预览、入库、失败后重试。Windows README、`native/tests/FormatFeed` | **已实现基础路径**。Mac 有书源、下载状态、队列、取消、重试和预览入库。按 .235/.243 增补 RSS 书名回退与超时诊断。本地 HTTP 失败后重试、持久化、空标题回退、无扩展名 XHTML 和 11 项 RSS 下载回归通过。安装版实测订阅、下载、预览与入库。FTP、真实 Wi-Fi 约束和 OPDS 多级浏览焦点仍待验收。见 [Subscriptions.swift](Sources/Subscriptions.swift)、[SourceViews.swift](Sources/SourceViews.swift)、[SmokeTests.swift](Tests/SmokeTests.swift)。 |
| Windows 246 README 未将原生听书列为发布能力。 | **Mac 附加能力**。听书的语速、续听、系统控制和可用性以 macOS 验收为准。 |

## 全界面与非导航能力核对

按 Windows `MainWindow.xaml` 书库、阅读及页顶「更多」动作入口核对，并补看独立 OCR、翻译、复习卡片、插图与数据传输控件，包含 README 未逐项枚举的行为。下表将仍需迭代的入口与输入输出细节独立登记。

| 入口或能力 | Windows 246 实现证据 | macOS 对照与下一条验收 |
| --- | --- | --- |
| 应用外打开及窗口复用 | `MainWindow.LibraryWorkflow.cs` 和 `MainWindow.ReadingWindows.cs` 分开处理界面导入与指定文件打开。 `.207` 发布说明记录已打开书复用窗口及继续阅读列表更新。 | **已实现基础路径**。Mac 有 Finder 文档类型注册、应用内导入、拖放和基于书籍 ID 的窗口。测试从 Finder 双击、菜单打开和已有阅读窗口再次打开同一文件，检查无重复书库副本、原位续读及焦点交还。见 [SeaReaderApp.swift](Sources/SeaReaderApp.swift)、[Info.plist](Info.plist)。 |
| 首页年度书架与每本书的重读记录 | `MainWindow.ReadingGoals.cs:67–198` 显示当日进度和年度已读、可聚焦书目及后续批次。 `LibraryStore.Reread.cs` 记录每轮，年度独立标题数不因重读膨胀。 | **部分**。Mac 有目标概览、读完日期和已读分月。补足首页就地编辑和回焦、年度书架分页、跨年编辑、开始/中止/完成重读及其持久化。用跨年完成日期和一书两轮重读核对目标。 |
| 活跃阅读时间、历史目标及七日图 | `MainWindow.ReadingGoals.cs:227–267` 在点按、锁屏/连接变化、退出前台时切换累计，支持选择是否计入 PDF。 `ReadingSessionTimer.cs:3–99` 带 5 分钟空闲上限、异常时钟校验和午夜拆分。 `LibraryStore.ReadingGoals.cs` 保存每天时长和当时的目标。 | **部分**。Mac [ReaderView.swift](Sources/ReaderView.swift) 和 [LibraryStore.swift](Sources/LibraryStore.swift) 按前台窗口固定采样并保存每天时长，PDF 有计入开关。补计时器的实际时差、空闲计时、睡眠及重启恢复和七日历史目标。用模拟时钟跨午夜、空闲 6 分钟、系统时钟跳变及锁屏复验。 |
| 单本的阅读方式、PDF 显示与窗口几何 | `.214` 和 `LibraryStore.ReaderPreferences.cs:36–56` 支持每本保存阅读方式、PDF 显示。全局同格式值只作回退。参考 `ReaderFullScreenNavigationSmoke.cs`。 | **本轮已接线路径，运行待验收**。Mac 加入独立的单书显示保存。对两本同格式不同单/双页、缩放和分页/连续设置交替打开、重启和恢复默认，确认状态不串书。窗口位置与跨显示器变化另测。 |
| TXT 自动解码、手选编码与稳定位置 | Windows `BookFormats.cs` 探测文件类型，`MainWindow.xaml` 有 `EncodingPanel` 和编码选择器， `.162` 验收编码下拉展开时的 F6 路径。 | **部分**。Mac [Documents.swift](Sources/Documents.swift) 解码 UTF 和常见旧编码，有长 TXT 与章节路径。用误判编码、GB18030、日文 Shift-JIS、Windows-1252、BOM 及混合换行样本核对文本和位置。Windows 的手选编码、更改后按原逻辑位置恢复及表单焦点仍需比对。 |
| PDF 原生页面和重排电子书各自的语义 | `BookFormats.cs` 区分章节书、普通 PDF、CBZ、AZW4。 `MainWindow.PdfOutline.cs` 使用物理页与可定位点。 `PdfTextPage.cs:164–179` 每页优先可匹配文字原层，OCR 可回退并保连续搜索层。可重排书用章节、原文字段和布局页码，固定版 EPUB 用作者原页。 | **部分**。Mac 的 PDFKit / TextKit / WebKit 路径提供基础显示。验收原稿实际 DPI、双页活动页、页内目的地、PDF 原文字与 OCR 同页时的去重与优先级、两种页码和相邻页高亮，同时分别记录 PDF 与重排书的续读粒度。 |
| 原位文本选区、摘录和系统分享 | Windows 选择卡与已保存标注支持复制摘录、分享给系统和导出。 `MainWindow.AnnotationSharing.cs:11–74`、`ReaderShare.cs:20–87` 传递书名、作者、出处、摘录及笔记。 `ReaderAnnotationExport.cs:13–35,58–64` 转义 Markdown 且按原文顺序导出。 | **部分**。Mac 有普通复制和 Markdown 导出入口，尚缺结构化摘录复制及系统分享动作。用包含 Markdown 标记与换行的摘录和笔记，核对书名、作者、页/章、字面内容和顺序。系统分享只调起选择器，实际外发由用户选择。见 [ReaderView.swift](Sources/ReaderView.swift)。 |
| 图片选择、识别结果文件和扫描页 OCR | Windows 书库与阅读「工具」可打开 `OcrWindow`。 `OcrWindow.xaml.cs:43–187` 支持选图片/当前页、取消识别、复制、导出 TXT、保存页面文字及送翻译。 `OcrEngine.cs` 使用随包中英日模型。 | **部分**。Mac Vision 有选择图、编辑、取消、复制、存为扫描页与送翻译。核对书库单独入口、TXT 导出、所选外部图不得覆盖书页结果、OCR 再编辑且跨重启可搜。系统识别质量与 Windows 模型分别记录。见 [ReadingTools.swift](Sources/ReadingTools.swift)。 |
| 选词翻译与模型工作状态 | Windows `MainWindow.SelectionTools.cs`、`TranslationWindow.xaml.cs:25–90`、`NativeTranslation.cs` 支持来源和目标语言、选择/识别文本入口、安装、取消、复制、离线结果。 | **已实现基础路径**。Mac 15+ 优先系统翻译并有本地模型回退，macOS 14 进本地流程。用空文、超限、不可用语言、首次模型、断网已缓存、取消与两跳方向检查 UI 与缓存。Apple 系统语言下载流程和其他方向不能用已测英译中结果代替。 |
| RSS／OPDS 作者源、导航历史及源操作 | Windows `SubscriptionCatalog.cs` 解析书源和获取链接， `SubscriptionWindow.xaml.cs:171–328` 有返回、下一页、添加、刷新所选或全部、移除、预览和下载入库。 `.235` 确认条目书名优先。 | **部分**。Mac 有添加、浏览、刷新、移除、预览和队列。按 .235 处理条目书名并保留缺标题时的文件名回退。用带多层导航与翻页的 OPDS、空标题 RSS、重命名条目、同 URL 重复任务，验证浏览焦点及入库标题。安装版预览显示 RSS 书名，自动化已验证缺标题回退到文件名。见 [Subscriptions.swift](Sources/Subscriptions.swift)、[SourceViews.swift](Sources/SourceViews.swift)。 |
| 下载格式选项、状态动作和下载清理 | Windows `SubscriptionWindow.xaml:237–259` 手输下载地址可指定自动/格式。 `SubscriptionWindow.xaml.cs:389–512` 保存 Wi-Fi、维持任务焦点、预览/打开/取消/重试/移除，以及二次确认清理已完成。 `DownloadQueue.cs:169–200,435–477` 将临时副本与书库数据独立，区分 Wi-Fi/普通超时、空下载和体积错误。 | **部分**。Mac 有状态选项、Wi-Fi、临时预览、单任务移除，以及本轮 .243 超时提示。尚需验证无扩展名的指定格式、键盘取消格式项、批量清理只清已完成且保留书库正本、清理确认回焦。安排断流、网络恢复、超时与重复 URL 本地实测，同任务重试不重开条目。见 [SourceViews.swift](Sources/SourceViews.swift)、[Subscriptions.swift](Sources/Subscriptions.swift)。 |
| 阅读数据交换及原子恢复 | Windows `LibraryReadingDataExport.cs` 写 `seareader.windows.reading-data` 的版本化 JSON， `LibraryReadingDataImport.cs:10–100` 有大小、字段级校验和书籍引用验证， `LibraryTransferPageSmoke.cs` 覆盖界面取消与恢复。导出含书目与阅读数据。 | **部分**。Mac 有本机备份和 Windows SQLite 副本迁移，Windows JSON 路径待单独实现或复核。用空文件、损坏格式、缺书、重复恢复与既有进度样本核对一次提交、合并决策、迁移摘要和原数据保留。分别核对书架偏好、阅读设置、OCR 与重读轮次。 |
| 本地化、辅助功能及菜单等效 | `.245` 和 `InterfaceLanguage.cs` 处理应用级中英日， `MainWindow.xaml` 及 `ReaderTitlebarSmoke.cs` 核对实际菜单角色与焦点。 `.232/.236` 核对高对比选中态和导航名称。 | **部分**。Mac 有系统外观、部分无障碍标签及键盘区域导航。中英日资源、菜单焦点恢复、现阅读章与键盘选中区分、VoiceOver、增加系统对比和减少动态效果独立验收。用同一书在开放窗口内切语言，阅读位置与已输入内容应保留。 |
| 安装介质、校验与硬件范围 | Windows 246 是 Windows 11 x64 未签名便携包。 `native/package-win.ps1` 与 `native/tests/Test-PortablePackage.ps1` 覆盖提取启动、随包组件、OCR、翻译初始化与真正独立阅读窗。发布页有 ZIP 和 SHA-256。 | **平台交付等效**。Mac 走通用应用包、DMG 和相应架构的本地翻译进程。每次核对全新解包启动、两个架构、签名状态、Finder 打开和包内依赖。Rosetta 可验证 x64 进程，Intel 真机与对外签名/公证分别验收。见 [build-macos.sh](build-macos.sh) 和[验收记录](验收记录.md)。 |

### 非导航优先级

1. **P0 数据完整性**。先验证下载清理只影响临时副本、坏数据恢复原子性、阅读时长空闲与跨日、作者目录跳转确认后再保存续读。
2. **P1 已交付操作**。补原位结构化摘录和系统分享、书库 OCR 与 TXT 导出、手选文本编码、按书视图及系列卷序、阅读目标详页、下载格式和清理。
3. **P1 格式语义**。先独立完成 Kindle 解析与 AZW4 原稿页，再处理重排竖排/横竖混排的书内位置、原样样式和全书分页。PDF 原稿坐标、连续流和 OCR 层覆盖并行验收。
4. **P2 系统和可访问性**。完成中英日切换、VoiceOver、高对比和菜单/快捷键等效，按实际窗口检查。WPF、UI Automation、WebView2、COM 分享及 Windows 便携介质以 macOS 的等效结果为准。KFX 和含 DRM 的 Kindle 没有 246 基线。听书是 Mac 附加项。

## 导航器精确对照与复现矩阵

Windows 行号均取自 `.246` 对应提交。Mac 本轮导航器已有 [ReaderNavigator.swift](Sources/ReaderNavigator.swift)、[ReaderNavigatorDivider.swift](Sources/ReaderNavigatorDivider.swift) 和 [ReaderView.swift](Sources/ReaderView.swift) 的代码路径。**源码已有**、**行为仍有差异**和**待设备检验**应分别记录。

| 行为 | Windows 246 确切基线 | macOS 现状及验收 |
| --- | --- | --- |
| 首次打开与默认几何 | 无该书停靠偏好时导航关闭。首次触发为上部浮层，目录锚定「目录」按钮，页码面板锚定同一按钮或「更多」。在按钮中心下方约 7 DIP，优选宽度分别为 310 和 236 DIP，按窗口及已占用侧栏夹紧。浮层不挤压正文。 `MainWindow.Contents.cs:33–40`、`MainWindow.PdfPageNavigator.cs:57–70`、`MainWindow.ReaderControls.cs:613–638`。 | 初开即默认关闭、普通导航为不参与排版的左侧浮层，见 `ReaderNavigatorModel.init`、`readingLane`。验收同一书在宽窗、窄窗、隐藏工具状态分别开启目录及页码，检查面板与触发按钮的相对坐标、浮层宽度、正文与页码不跳动。固定侧缘而不随按钮定位属于可记录的差异。 |
| 目录和页码入口 | 正文 Ctrl+T、标题「目录」显示作者目录或 TXT 自动目录。PDF 目录读取期间显示等待提示。若加载后没有可导航目录，面板仍拥有焦点时切到页码并把焦点交给页码输入，焦点离开则只提示。PDF 无目录时 Ctrl+T 直接打开页码并选中数字。 `MainWindow.ReaderControls.cs:99–123,676–691`、`MainWindow.Contents.cs:64–88`、`MainWindow.PdfOutline.cs:68–93`、`MainWindow.xaml.cs:1620–1639`。 | Mac 有 ⌘T、TXT 后台识别及普通 PDF 的格式回退。用三章 TXT、含嵌套及页内坐标的 PDF、无目录 PDF 和有效目录延迟四种样本，记录首焦点、等待、Esc 和读完后落点。PDF 异步等待与作者页内坐标需单列。窗口隐藏工具后仍须可用快捷键。 |
| 显式打开缩略图 | Ctrl+Shift+T 在允许的格式/阅读模式打开页码导航、聚焦当前缩略图。重按时若缩略图未获焦先转焦，已在该列表才关闭。PDF 和固定版始终有原稿页，普通重排只在分页时有缩略图，竖排需已测量。 `MainWindow.ReaderControls.cs:99–123`、`MainWindow.ReflowThumbnails.cs:22–37`、`MainWindow.PdfPageNavigator.cs:23–44`。 | Mac 有 ⌘Shift+T 和「页码和缩略图」。在浮层内先聚焦页码输入，按组合键确认转到当前缩略图，再按一次关闭。页码列表按上下才改变选中、按 Enter 才跳转。分页 TXT、连续 TXT、固定 EPUB、PDF 各测一遍，确认入口仅在有效范围启用。 |
| 页脚快速跳页是单独入口 | Ctrl+G 或点击页脚页码打开独立跳页浮层，使用当前页码或原书标签，不带打开整组缩略图的副作用。浮层优选 320 DIP，沿页脚上方锚定，重新触发只恢复焦点，Esc 回原触发控件。 `MainWindow.xaml.cs:1393–1397`、`MainWindow.PageNavigation.cs:156–208`。 | Mac 的 `openQuickJump` 已接独立的底部 320 点浮层。分别通过页脚按钮及 ⌘G 进入，检查页码及原书标签、二次触发后的焦点、Esc 回页脚、停靠栏和原文位置保留。当前按正文阅读栏底部居中，锚定到页脚按钮的精确坐标待对照。 |
| 目录和缩略图在当前面板切换 | 仅在两个内容视图可用时提供切换。浮层沿用原入口焦点，固定后保留同一阅读栏宽度，分离后沿用同一个有主窗口归属的子窗。页码草稿只在原会话和适用页码范围恢复，含选区、焦点和正文位置。 `MainWindow.ReaderNavigator.cs:46–141`。 | Mac 有分段切换和页码草稿绑定。先选目录章，再在缩略图输入「12」并选择第二位，切到目录后再返回。对浮层、停靠和分离三种状态分别检查同一面板、输入选区和焦点。期间切到另一章或页码范围后，旧草稿须失效。 |
| 点正文、页边和 Escape | 浮层外正文点击先收起并回正文，第一次点页边只收起面板不顺带翻页。Esc 收起普通浮层，关闭前可回到启动按钮。固定项在正常翻页时保留，焦点位于固定导航时 Esc 可显式关闭。 `.157` 发布说明、`MainWindow.xaml.cs:1239–1257,1299–1306,1662–1699`、`MainWindow.ReaderControls.cs:71–90`。 | Mac 有 `ReaderNavigatorPopupGuard`。打开浮层后分别点击正文、页边和页控件，检查首次点按没翻页、第二次可翻页。固定后重复，导航应保持可用。Esc 从顶部、正文和固定导航分别核对焦点恢复。 |
| 固定导航与另一临时面板可共存 | 「固定」才为左侧预留真实阅读栏。固定目录时书内搜索仍可单独打开并各记焦点。不同种类的导航快捷键可打开另一浮层，保留原先固定面板；在固定导航内用切换按钮才替换本栏种类。 `MainWindow.ReaderControls.cs:114–122,613–637`、`MainWindow.ReaderNavigator.cs:65–115`、`MainWindow.ReaderFocus.cs:29–85`。 | Mac 已有独立搜索层、左侧停靠和 `extraNavigator` 临时路径。固定目录后开查找并往返两区，验证各自实际焦点；再从正文按 ⌘Shift+T，验收固定目录和临时缩略图共存，关闭临时浮层后固定种类及宽度保持。 |
| 分隔线宽度与提交时点 | 默认宽度约可用区的 27%，最多 272 DIP；实际限 148–360 DIP 并为正文至少留 244 DIP 的逻辑空间。鼠标拖动只移动分隔线，松手才重排，Esc 取消；焦点处左右键按 16 DIP 调整并保持正文原始位置。 `MainWindow.ReaderNavigator.cs:282–355`、`LibraryStore.ReaderPreferences.cs:5–31`。 | Mac 已实现同类宽度模型与分隔线。用 `ReaderNavigatorDockSmoke.cs:39–77` 的 TXT，先从键盘左移 16，再拖动 24，记录拖动过程中的纸面和松手后的来源。窄窗、极限宽度、Esc 与 VoiceOver 宽度通报待设备验收。 |
| 按书持久化与首帧 | 存储 `reader-book:<书籍ID>:navigator-dock` 的目录/页面类型和可选宽度。普通关闭书保留固定。显式关闭、取消固定或改分离清除。恢复在阅读区第一次布局前设置栏宽，焦点保留正文；分离窗永不恢复。 `LibraryStore.ReaderPreferences.cs:5–61`、`MainWindow.ReaderNavigator.cs:236–280,468–495`、`MainWindow.xaml.cs:491–549`。 | Mac 模型已按书保存固定状态，用户默认偏好中无分离恢复。用两本 TXT 和一本 PDF 验证独立宽度、关闭重开、跨进程重开、解除固定再重开。对照 `ReaderNavigatorDockSmoke.cs:79–127,173–225` 采集第一张可见纸面和稳定页宽。 |
| 子窗位置及生命周期 | 分离为当前书独有的子窗口，初始 340 DIP 宽，优先主窗左侧、再尝试右侧、两边不足落在同一屏幕工作区左缘并夹紧纵向；不另占任务栏，关闭所属阅读窗时收起。 `MainWindow.ReaderNavigator.cs:358–429,448–495`。 | Mac 使用从属 `NSPanel` 与同一宿主切换。移主窗至屏幕左侧、右侧和两边不足的三种位置，再试多屏与全屏。收回应回普通浮层，关闭当前书只收它的子窗。安装版已验证分离、收回和复用同一子窗。自动化覆盖每本书独占子窗及随书关闭。屏幕边缘、多屏和全屏放置仍待设备验收。 |
| 子窗快捷键及选择提交 | 分离窗有焦点时 Ctrl+T／Ctrl+Shift+T 切换另一种或关闭同一种。按 F6 或 Shift+F6 直接回所属正文；Esc 关闭子窗回正文。行选择时浮层定位后收起，停靠或分离下继续保持导航可见。 `MainWindow.ReaderControls.cs:114–123`、`MainWindow.ReaderNavigator.cs:432–445`、`MainWindow.PdfPageNavigator.cs:73–110`、`MainWindow.Contents.cs:397–442`。 | Mac 有分离专用快捷键、局部聚焦以及提交时保留固定/分离路径。逐条验收子窗内的上下、Enter、F6 正反、Esc、快捷键同类和异类。保留目录与缩略图各自的焦点身份，选中状态不得取代实际当前章或页。 |
| 缩放手势的版本差异 | `.244` 内收触发缩略图。 `93ce0be` 在 `.245` 用真实字号或原稿缩放替换两条入口， `.246` 保留这一变更。原稿范围 50%–300%，涵盖 PDF、固定 EPUB、CBZ 同类原稿路径。重叠手势在上一幅栅格尚未就绪时继续反馈并排队应用最后比例。 `.244` `MainWindow.PageOverviewGesture.cs:50–53,108–111`， `.246` 同文件 187–269、309–340 及 `MainWindow.PdfPages.cs:16–29`。 | 本轮改为内收和外张均更新倍率或可重排字号，缩略图通过快捷键或菜单进入。Mac 原稿 50%–300%，正文沿用现有 13–38 字号，更新在手势提交时。实时百分比和重叠手势对旧栅格的衔接还未对齐。实体触控板对 PDF、固定 EPUB、CBZ、TXT、滚动与分页的原位缩放另行核对。 |

## 对标迭代清单

按优先级从上到下推进。**P0** 先处理可能跳错页、丢失位置或误触的交互。**P1** 补齐 Windows 已交付的主流程。**P2** 补齐视觉细节及辅助设备交互。Windows 测试名均指基线标签下的 `native/tests`，实现文件在 `native/SeaReader.Native`。macOS 栏记录当前源码中的基础能力及剩余工作，运行验证单独记入验收记录。

### P0 · 搜索、导航和选择状态

| 项目 | Windows 246 规则与证据 | macOS 后续实现及复现验收 |
| --- | --- | --- |
| 搜索键盘连续定位 | `MainWindow.Search.cs` 处理 F3／Shift+F3。 `ReaderSearchContinuationSmoke.cs` 覆盖超过 100 个匹配时跨批次继续、反向返回、原位历史和原查询结果保留。 | 0.1.2 已保留一次查询的命中顺序和已打开命中，接入前后命中快捷键。用含 120 个同词匹配的 TXT、跨章 EPUB 及 PDF，选第 100 条后前进到第 101 条，反向回第 100 条，重新开搜索检查草稿、结果和当前项，最后往返原阅读位。自动化验证跨 100 条的扫描、OCR 顺序及取消，结果选择和焦点需在窗口验收。 |
| 搜索或目录定位期间取消 | `ReaderReflowSearchCancellationSmoke.cs`、`ReaderReflowContentsCancellationSmoke.cs` 区分请求派发与提交。Esc、改选或切面板可以取消旧请求。已取消的目标不得进入画面、进度或跳转历史。 | 为异步加载与重排的定位请求保存代次和原位置，只有最新已提交请求可更新导航状态。用三章 EPUB 延迟加载后先选第二章，等待期间 Esc，再开目录选第三章。确认仍显示并保存第一章，第二章从未进入历史，只有第三章在成功后更新续读。 |
| 同名原书页码与页码范围 | `MainWindow.PageNavigation.cs` 保留布局页、章内页和全书页的作用域。 `ReaderPrintedPageSelectionSmoke.cs` 要求重复标签分列、改选取消、焦点与草稿保持。 | 将数字搜索和页脚跳页的范围、布局版本及目标标识固定到当前请求。用两个章节同标 `iv` 的 EPUB，键盘改选第二条；输入 `１２` 后横向缩窗触发重排，确认输入、焦点、页码范围和落点均正确。作用域改变时需明确提示。Mac 已有原书标签、数字查找及页码输入路径。 |
| 返回和前进的历史 | `MainWindow.xaml.cs` 提供 Alt+Page Up／Page Down， `MainWindow.ReaderControls.cs` 处理页角、进度和来源记忆。 `ReaderPdfSearchHistorySmoke.cs` 验证连续跳转、原点与去向。 | 保留第一次跳转的精确来源，连续跳转只更新去向。用放大 PDF 记录页内横纵位置，先搜索第 4 页再用目录跳第 9 页，返回后应恢复原页及页内位置，前进回第 9 页；顺序翻至返回目标时收起历史入口。Mac 已有基本往返，手势与键盘回退需独立验收。 |
| 同一窗口内的聚焦区域循环 | `MainWindow.ReaderFocus.cs:16–85,111–129` 明确正文 → 顶部工具 → 固定或分离导航 → 当前面板 → 进度，F6 前进、Shift+F6 反向、跳过当前不可用区。临时面板和导航各记实际聚焦控件，忽略按住重复及部分下拉和弹层。分离导航窗口中任一 F6 组合直接回到所属正文，见 `MainWindow.ReaderNavigator.cs`。 | Mac 的 `cycleReaderFocus` 已接区域循环。查找区重新进入当前默认聚焦输入，而 Windows 优先恢复仍可用的上一结果行。用输入、结果、目录列表分别作来源，带未提交草稿正反循环，检查控件焦点、按键重复、输入法和 VoiceOver。 |
| 已打开的多个阅读窗口切换 | `ReaderWindowManager.cs:43–53,113–130,238–242` 按书 ID 复用并激活已打开的窗体，回书库找回对应窗体。 `MainWindow.ReaderFocus.cs:51–74` 单独处理所属书窗和分离导航的激活与焦点。 | Mac 的 `WindowGroup` 按书 ID 创建阅读窗， `ReaderWindowState` 只将按键交给事件所在窗。两本书打开不同查询和未提交草稿，分别将光标留在结果或输入框，经系统切窗、⌘L 回书库再开、分离窗回正文，记录两窗的值、选区、前台及实际焦点；同时确认离开前台取消待完成的续查。关闭重开只按已有持久化规则恢复阅读状态。 |
| 搜索、目录、书签和工具的入口返回 | `ReaderTitlebarSmoke.cs` 覆盖实际键盘焦点、菜单捕获、面板切换。 `MainWindow.ReaderControls.cs` 与 `MainWindow.Appearance.cs` 按上下文恢复来源。 | 同一面板分别从正文快捷键与工具按钮打开。按 Esc 后回到相应正文或按钮。从按钮操作后按 Tab 应继续到相邻按钮。查找字段使用上下键进入和退出结果列表，Enter 定位后回正文。列表中使用 Esc 或输入法合成不得触发翻页。Mac 已有搜索结果方向键和 Enter。 |
| 全屏切换与关闭作用域 | `MainWindow.FullScreen.cs` 延迟冲突中的切换。 `ReaderFullScreenNavigationSmoke.cs` 验证 PDF 页和缩放、缩略图选中、页码草稿、Esc 以及目前导航面板在进出全屏时不丢。 | 采用 macOS 原生全屏快捷键与菜单，保持 Windows 的状态结果。两本书分别打开。放大第一本 PDF 并输入未提交页码，进出全屏后草稿和缩放不变；Esc 先收面板后退出全屏；⌘W 只关闭该书，第二本和书库保持原状态。 |

### P1 · 阅读窗口、定位与手势

| 项目 | Windows 246 规则与证据 | macOS 后续实现及复现验收 |
| --- | --- | --- |
| 点按翻页与阅读顺序 | README 的「两侧页边均前进」、`MainWindow.Gestures.cs`。分页识别横向手势，默认按 LTR／RTL 解释左右边缘，开启两边前进后仍能通过键盘和底栏后退。 | 统一正文页边动作、键盘和工具栏到同一分页器。用 LTR 暂停在第 2 页，分别点击两侧并验证前后方向。用 RTL 重做。切换两边前进后，验证两侧均向书籍顺序下一页，底栏仍可回退。进入连续阅读后关闭页边翻页，选字与书内链接优先获得事件。 |
| 触控板斜滑、惯性与分页冲突 | `MainWindow.Gestures.cs` 通过主轴判定、事件串间隔和阈值，单手势最多翻一页。放大 PDF 能平移时先平移，垂直模式优先滚动。 | 0.1.2 使用原生轮滚事件的方向、阶段和惯性边界做去重。设备上分别测试纯横、斜横、斜竖和短横滑，触控板慢移、加速、松手惯性均只能触发一次对应动作。放大 PDF、选择文本与书末分别重测；进入空白区域不能重复翻页。脚本验证状态机后仍需实体触控板手动验收。 |
| 原稿及正文字号捏合 | `.245` 的 `93ce0be` 取消内收打开缩略图。 `.246` `MainWindow.PageOverviewGesture.cs:187–269,309–340` 按版式缩放；有编辑选区、浮层或异步跳页时不开始手势。 | Mac 已改为双向捏合缩放，保留独立缩略图入口。实时缩放百分比、旧栅格重绘时的最新倍率和纸面精确锚点仍需对照。实体触控板验收两方向、迟滞、倍率边界、取消与关闭浮层时的原位置。 |
| PDF 缩放后的键盘和平移 | README 和 `MainWindow.Gestures.cs` 区分当前页完整显示、可纵向滚动及连续阅读。完整显示时 ↑/↓ 可翻页，放大时先在页内移动。 | 用 3 页宽幅 PDF，适页、150% 和连续三态分别试 ↑/↓、触控板横移、滚轮。放大时先移动图像，只有到达预期边界才可翻页，连续模式的横移应保留当前页。双页两侧分别选字并获取正确的物理页号。 |
| 停靠与分离编排 | `MainWindow.ReaderNavigator.cs`、`ReaderNavigatorDockSmoke.cs` 要求每书记住固定面板类型和宽度。分离面板随所属窗口关闭，并参与快捷键操作。恢复时首个可见帧即使用保存宽度。 | Mac 已有按书保存的固定面板和宽度。用 TXT 固定目录到 260 点，另一本 PDF 固定缩略图到不同宽度，分别关闭重开检查首屏及正文位置。拖宽、键盘左右改宽、分离、收回、切目录/缩略图，关闭当前书后确认所属分离窗口收起，另一书不受影响。 |
| 缩略图、目录和拖动进度 | `ReaderFullScreenNavigationSmoke.cs` 验证真实缩略图焦点、选中状态、缩放、预览标签。 `MainWindow.ReflowThumbnails.cs` 和 `MainWindow.ReaderControls.cs` 支持重排中预览而且松手才提交。 | 暂存滑块预览状态与实际阅读位。分别验证 PDF 原稿、固定 EPUB 与已排版文本缩略图。拖过 3 个页面后按 Esc，随后关书重开，位置须保持；第二次拖动并松手才提交。目录互切、未算完总页数、容量限制和 VoiceOver 标签需独立检查。 |
| TXT 和 EPUB 章节快捷键 | README、`ReaderNovelContentsSmoke.cs`。章节导航可解析作者指定主题层级和 TXT 多语言、Markdown 标题，支持相邻章、章首末和原位回退。 | 保留原文位置与目录锚点，用简繁、英、日和 Markdown 样本，逐项试相邻章与首尾定位；同一内容文件中的两个目录条目应落到各自原文。Mac 已有 Option+方向键路径，应先确认章节层级和边界行为再补缺。 |
| 全屏／普通窗口工具几何 | `ReaderTitlebarSmoke.cs`、README。标题栏正常态保留书名，工具悬停显隐不挤动正文或页码，窄窗工具浮在标题下。键盘焦点或浮层活动时不自动收起。 | 让浮动工具和正文布局分开。在相同书位记录纸面矩形和页码坐标，试上边、下边、离窗、移到系统窗口按钮、从菜单移到正文，以及打开弹层和循环键盘焦点。显隐后纸面矩形与当前位置保持不变。宽、窄、全屏及深色各保存前后截图供核验。 |
| 双页切换、窗口实时重排 | `ReaderLiveResizeSmoke.cs`、`ReaderStartupSpreadSmoke.cs` 观察真实纸面帧，检查快照遮罩、单叶与双叶尺寸、接缝无重复或空白、更改字号后仍保留原文。 | 为重排建立稳定的来源位置和视觉提交时机。用可跨两页的长 TXT 与跨章 EPUB 在自动阈值附近反复拖窗，停留在不同宽度，并改字号、换深色、带输入草稿重排。核对第一行仍与来源对应、无重复漏行、无空白闪帧且页码草稿保留。 |
| 动画、短滑回弹及连续输入 | `ReaderAnimatedTurnSmoke.cs` 运行排版面板里的真实选项，检查连续 8 次翻页按提交顺序完成，最终画面没有旧动画覆盖，也不会在清空队列后多翻。 | 将「纸页翻动」「快速淡入」「无动效」接到同一翻页提交队列，遵守系统减少动态效果。短滑未达阈值时回弹。连续 8 次方向键按下和按住重复分别验收，最后停在真实目的页；进出末页、RTL 与双页同样核对。 |

### P2 · 书库和可访问性细节

| 项目 | Windows 246 规则与证据 | macOS 后续实现及复现验收 |
| --- | --- | --- |
| 书库恢复选中、滚动及快捷菜单 | `LibraryReaderReturnSmoke.cs`、`ReaderLibraryRecentFocusSmoke.cs` 从真实列表、窗口和菜单触发，验证焦点不会因为打开书、隐藏书卡或修改阅读状态后跳回顶部。 | 在继续阅读横列第 3 本，以及列表窗可见区中部各执行打开、关闭、隐藏、编辑完成日期、收藏右键与键盘打开操作，检查选中状态、滚动、下一可用焦点及所有数据不乱。Mac 部分状态已有，需追加等效控制检查。 |
| 重读与年度统计 | `LibraryStore.Reread.cs`、`ReaderLibraryRecentFocusSmoke.cs` 涵盖重读完成次数和年度总数使用不同规则，确保同一书仍按一本统计。 | 核对存储模型和重读入口。用已完成书进入重读，再选继续、退出和完成，检查重读次数、旧完成记录、原阅读位置及年度书数。当前 Mac 阅读状态、目标和完成日期已经可编辑，重读计数的等效能力需单独核对。 |
| 插图、脚注、标注的选区与键盘冲突 | `EpubIllustrationWindow.Touchpad.cs`、`MainWindow.VerticalIllustrations.cs`、Windows README。键盘应可进入和退出原文锚点，触控放大图时仍能平移，关闭浮层回来源。 | 用含图片链接、无链接图、独立脚注、原位高亮、附笔记的样本。试 Tab/Shift+Tab/Enter、Esc、快捷菜单和 VoiceOver。图上放大后横移和调整窗口，原图同一位置继续可见；关闭回书中的原焦点和原页。验证移除高亮与删除笔记分别执行。 |
| 命令与快捷键的等效性 | Windows 246 支持 Ctrl+I、Ctrl+Shift+G、Ctrl+Shift+S、Ctrl+Shift+D、Ctrl++／−／0 与 Shift+F10。具体进入位置见 README、`MainWindow.Glossary.cs` 和 `ReaderTitlebarSmoke.cs`。 | 在 macOS 菜单公布实际组合及可用范围，保持原功能及焦点。逐个从正文和工具栏触发书籍信息、术语、复习卡片、书签列表、字号及上下文菜单。用系统文本编辑、软件与硬件 F 键、VoiceOver 修饰键检查冲突。 |
| 高对比、系统媒体及设备交互 | README 记录主题及对比行为，`ReaderDisplayAwakeSmoke.cs` 核对阅读期间唤醒。Windows 原生版未登记听书。 | 在 macOS 逐项验证浅色、深色、增加对比度、减少动态效果、VoiceOver、输入法和两种实体触控设备。保持显示器唤醒或书页亮度独立调节的新增行为需明确生效范围。听书的系统媒体控制另做 Mac 验收。 |

### 交付顺序与完成条件

1. 先打通书库 24 小时排序回归、搜索和定位事务，再补焦点与导航，最后进入手势、版式和主题。每个行为先检查当前代码是否覆盖对应状态，已有实现直接转入复测。
2. 全格式对照继续按上表排期。Kindle MOBI/AZW/KF8、AZW4、真实竖排/混排 EPUB、原书样式与序列页码是独立的功能缺口，不能凭现有 PDF/WebKit 展示或横排页码能力直接验收。
3. 每条记录保存两端版本号、样本文件、起始位置、操作步骤、观察结果及平台。源码入口、自动化测试通过、真实窗口通过、设备/真机通过分别登记。仅执行 macOS 时，Windows 栏保持待验收。
4. 交付门槛为已列范围逐项有可复现证据。窗口几何、纸面动效、系统手势、VoiceOver、Intel 以及 Windows 11 真机验收仍需独立完成。

## 验收约定

按 Windows 标签固定格式样本、导入时间和 Windows 窗口尺寸，在两端执行同一脚本步骤。至少覆盖 Windows 11 x64 和 Apple Silicon、Intel macOS，另测 macOS 14 的本地翻译回退。标注、焦点和设备手势以实际窗口逐步核对。原生架构差异采用各系统约定的快捷键与控件。最终只为有证据的功能记通过。
