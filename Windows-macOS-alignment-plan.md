# Windows 对齐 macOS 迭代计划

以当前 macOS 源码为功能基准，结合验收记录，完整梳理 Windows 的现状、差距和依赖，形成有验收标准的分阶段全面对齐方案。正式支持范围为 Windows 11 x64；发布节奏和数据兼容要求仍待确认。

## 已确定范围

- 对照两端当前源码、交互、数据行为、测试与发布流程。
- 全面覆盖能力差异并分阶段交付，具体阶段次序在基线核查后确定。
- 正式支持与验收沿用 Windows 11 x64，项目编译目标不扩展本轮支持承诺。
- 区分功能缺失、行为差异与缺少验收证据，避免把已有能力重复列为开发任务。
- 输出 Windows 迭代顺序、技术方案、风险与完成标准，使用 Markdown 维护。
- 遵守仓库临时目录与交付保留规则；实施工作等待明确开始指令。

## 调研基线

- 起始提交：`6147716c4c50c6b85fcde8d7641fd5283a36be82`。
- 已确定以当前源码结合验收记录为基准；验收空白单独登记，不能视为质量已达标。
- 2026-12-22 已执行 `git fetch origin`：当前工作分支与 GitHub 上游的 macOS 目录一致。远端可见的最近 macOS 修改为 `18b05b25`（2026-12-22 09:02:29 +08:00，修复阅读交互），已包含在本地源码。
- GitHub 默认分支 `main` 仍在 `0f8873de`（2026-12-04），是当前工作分支的祖先。此次以 `codex/mobile-native-acceptance` 为基准；主分支不能代表最新 macOS 开发状态。上述结论仅覆盖本次拉取可见的远端提交，不包含其他机器未推送的改动。
- Windows 工程位于 `native/SeaReader.Native/`，macOS 工程位于 `native/macos/`。
- README 的跨端迁移以 Windows 提交 `655dcb4` 为历史基线；本次需要按当前代码重新核查，不能直接反转旧迁移清单。
- 已完成入口和历史证据初查，正在核查具体行为分支；尚未运行构建、平台测试或实机对照。

## 初查发现

| 领域 | 已发现的依据 | 对迭代方案的影响 |
| --- | --- | --- |
| 实现架构 | Windows 使用 WPF、C# 和 WebView2；macOS 使用 SwiftUI、AppKit 和平台阅读组件。见两端工程。 | 建议对齐用户行为与数据语义，保留平台交互习惯；此项仍为提案。 |
| 多语言阅读 | 两端已有六语 TXT／EPUB、Big5、RTL、竖排和末页冷开历史记录。 | 优先核对当前版本是否保持一致，不能直接列为新增功能。 |
| 复杂版式 | Windows 已有 `EpubDocument.*`、`FixedEpub*` 和竖排模块；macOS 有对应解析与阅读视图。 | 按同书跨章、搜索返回、缩放及重排恢复场景核查；代码存在不代表场景通过。 |
| 数据交换 | macOS 有 `WindowsReadingData.swift`、`WindowsMigration.swift`，Windows 有阅读数据导入导出。 | 先核查现有格式、反向交换和重复导入，再决定是否扩展协议。 |
| 云同步 | 两端已有账号与同步实现；README 的四端接力包含桌面 API 客户端。 | API 互操作证据不能替代 Windows 窗口、凭据持久化和宿主环境验收。 |
| 发布与兼容 | Windows README 声明 Windows 11 x64；项目目标为 `net10.0-windows10.0.19041.0`。 | 编译目标不能作为 Windows 10 支持承诺，需确定实际支持边界。 |

历史 macOS 验收仍列出同书 Windows 双机对照、实体触控板与 Intel 真机等空白。性能与工具记录也存在未完成复测的项目，因此 macOS 行为是否作为预期标准，需要结合源码、验收与产品目标判定。

### 当前源码的差异候选

- 登录恢复：macOS 的 `MacCloudSyncView.swift` 和 `MacCloudSync.swift` 提供恢复失败后重试入口；Windows 的 `CloudAccountWindow.xaml.cs` 在首次加载读取凭据。Windows 窗口内能否在读取失败后恢复，需要故障注入确认，暂不记为已确认缺口。
- 设备撤销：macOS 在执行前检查目标仍属于当前设备列表，Windows 的对应处理检查当前身份与本机标识。两端的目标失效、列表变化及成功反馈需按同一场景核查。
- 已有能力：Windows 的 `MainWindow.InlineSelectionNote.cs` 已有按书与原文位置保存草稿、成功后清理的路径；`WindowsReaderTheme.cs` 已监听系统主题变化。这两项先列回归验证。
- 共同边界：两端桌面原书下载入口均直接执行下载，不能把移动端的新增确认流程直接归为 Windows 对齐 macOS 的差异。若要扩展为跨端共同改进，应另行确认范围。

## 全面核查矩阵

本表覆盖本轮核查领域，表示源码入口与计划验证的行为，不表示全项已经实测通过。差异候选经验证后才转为开发任务。

| 领域 | macOS 主要入口 | Windows 主要入口 | 需要核查的行为与完成证据 |
| --- | --- | --- | --- |
| 首页与书库 | `SeaReaderApp.swift`、`LibraryStore.swift` | `MainWindow.Library*`、`LibraryStore.*` | 多本续读、新书排序、搜索筛选、收藏、手动排序和返回滚动位置；核对显示、焦点与冷开状态。 |
| 书系与阅读统计 | `Documents.swift`、`LibraryStore.swift` | `LibraryStore.Series.cs`、`LibraryStore.Reread.cs`、`ReadingSessionTimer.cs` | 缺卷／同卷序、下一卷、完成日期、重读与年度去重；核对持久化与计数。 |
| 导入与格式识别 | `Documents.swift`、`KindleFormat.swift` | `BookFormats.cs`、`KindleDocument.*`、`ReflowBooks.*` | 内容识别、改名副本去重、坏书混入、多格式预览；验证原件不变及失败不污染书库。 |
| TXT 与横排重排 | `ReaderView.swift`、`ReadingProgress.swift` | `TextPagination*`、`MainWindow.ReflowContinuous.cs`、`MainWindow.PageLayout.cs` | 六语、组合字符、Big5、单双页与连续模式、字号和窗口变化；核对原文连续性与续读。 |
| 竖排与混排 EPUB | `ReaderVerticalSurface.swift`、`ReaderView.swift` | `MainWindow.Vertical*`、`VerticalEpub*` | 作者方向、跨章、双页、空白叶、选字、原位标注和链接；核对起止原文与显示顺序。 |
| PDF 与固定 EPUB | `FixedViewport.swift`、`ReaderView.swift` | `PdfBook*`、`FixedEpub*`、`MainWindow.Pdf*` | 物理页与重复印刷页标、矩形标注、缩放、页内偏移、双页；核对原稿与冷开位置。 |
| 查找与导航 | `ReaderView.swift`、`ReaderNavigator.swift` | `MainWindow.Search*`、`MainWindow.Contents.cs`、`MainWindow.ReaderNavigator.cs` | 页码与正文查找、分批续查、取消、原文落点、往返历史和分离导航；晚到结果不得覆盖新状态。 |
| 书签、标注与笔记 | `LibraryStore.swift`、`ReaderView.swift` | `LibraryStore.Highlights.cs`、`MainWindow.Annotations.cs`、`MainWindow.InlineSelectionNote.cs` | 跨段／跨页、无高亮笔记、写入失败草稿、删除与重开；检查原文定位和数据回读。 |
| 脚注、插图与术语 | `Documents.swift`、`ReaderView.swift` | `EpubDocument.Footnotes.cs`、`MainWindow.Footnotes.cs`、`MainWindow.Illustrations.cs`、`MainWindow.Glossary.cs` | 作者样式、方向、纯文本复制、普通章节链接与注释区分；关闭浮层恢复来源。 |
| OCR 与翻译 | `ReadingTools.swift`、翻译 worker | `OcrEngine.cs`、`NativeTranslation.cs`、`TranslationWindow.xaml.cs` | 选图／扫描页、语言选择、模型获取、取消、离线结果及错误恢复；平台引擎输出不要求逐字相同。 |
| 听书 | `ReadingTools.swift` 的 `ReadingNarration` 与播放控件 | 当前原生工程未发现对应播放入口或状态管理 | 新增能力候选；需验证真实语音、暂停续播、倍速、跳节、拖动、停止、缺失语音和窗口生命周期。 |
| 数据交换与迁移 | `WindowsReadingData.swift`、`WindowsMigration.swift` | `LibraryReadingDataImport.cs`、`LibraryReadingDataExport.cs` | 双向交换、重复导入、旧定位回退、未知字段与部分失败；核对原书哈希及阅读数据语义。 |
| 账号与同步 | `MacCloudSync*`、`SeaReaderCloudClient.swift` | `CloudAccountWindow*`、`CloudSessionStore.cs`、`CloudLibrarySync*` | 恢复重试、设备确认、离线退出、账户切换、进度与书签冲突、原书传输；API 与 Windows 原生窗口分别验收。 |
| 书源与下载 | `Subscriptions.swift`、`SourceViews.swift` | `SubscriptionCatalog.cs`、`DownloadQueue.cs`、`DownloadPreviewWindow*` | RSS／OPDS、多格式、超时、取消、重试、预览后入库；清除下载记录后仍可读已入库原书。 |
| 主题、窗口与输入 | `LibraryAppearance.swift`、`SeaReaderApp.swift`、`ReaderNavigator*` | `WindowsReaderTheme.cs`、`ReaderWindowManager*`、`MainWindow.ReaderFocus.cs`、`PrecisionTouchpad*` | 三套外观、独立纸色、多窗归属、全屏、F6、输入法、Narrator、高对比与触控板；验证焦点和纸面位置。 |
| 发布与升级 | `build-macos.sh`、macOS 验收记录 | `package-win.ps1`、`Test-PortablePackage.ps1` | 包完整性、运行时、旧库升级、离线开读和回滚；Windows 11 x64 实际运行证据独立登记。 |

## 技术方案提案

**沿用 WPF、C# 与 WebView2 的现有实现。** 按用户行为和数据结果对齐 macOS；操作系统特有的快捷键、分享、凭据和无障碍入口采用 Windows 约定。现有 Windows 优势能力也要纳入回归，全面对齐不应导致格式或交互退化。

**复用现有定位与交换机制。** 页面编号只作显示，续读和标注比较优先使用原文位置、章节和物理页；具体沿用各格式当前契约。先验证现有 Windows v1 交换，不预先引入新格式或重写书库。

**异步操作明确归属。** 查找、重排、下载和同步结果需要绑定所属书、窗口与账号；取消、换书或切换账号后，过时结果不能提交。只有成功提交的操作才更新已保存阅读位置或清除草稿。

**听书先进行 Windows 平台验证。** 候选使用 Windows 系统语音合成与音频播放组件，验证 WPF 接入、语音可用性、真实音频和可定位的播放进度，再确定最终组件。阅读位置与听书位置的联动及持久化方式仍需结合 macOS 代码核查，不能默认复用页码。

**保持工具生命周期受控。** OCR、翻译和听书要有可取消任务、明确失败反馈及窗口关闭后的清理。模型缓存与用户数据长期保留，临时音频、下载分片和测试输入按任务结束清理。

## 分阶段迭代提案

以下是建议顺序，尚未承诺工期。各阶段均可拆成独立验证、提交与备份的任务；未证实的功能差异先进入验证任务。

| 阶段 | 交付后可以做到什么 | 主要工作与依赖 | 完成标准 |
| --- | --- | --- | --- |
| P0 基线与差距确认 | 用同一组场景判断差异来自功能、行为还是环境。 | 固定两端提交、Windows 11 版本、WebView2／DPI、样书和初始数据；将本表展开为逐项清单；核查 `18b05b25` 的交互变更。 | 每项有源码入口、样书、步骤、预期、证据状态和优先级；当前两端实测未做的项目明确待验。 |
| P1 数据与账号可靠性 | 既有书库可继续使用，失败后能够恢复。 | 依赖 P0；优先核查登录恢复、设备撤销、笔记拒写、交换重入、账号切换与同步冲突，按确认差异修复。 | 冷开回读及故障重试无丢失或重复；原书字节不变；旧账号结果不写入新账号。 |
| P2 阅读与定位一致性 | 横排、竖排、固定版和 PDF 在导航及重排后仍定位到正确原文。 | 依赖 P0 定位契约和 P1 数据保障；核查六语、双页、跨章、页标、查找取消、往返与缩放。 | 同书同动作核对实际正文、物理页和页内位置；重排不依赖旧总页数；冷开与连续操作通过。 |
| P3 工具与听书 | 使用 OCR、翻译、脚注与插图，并获得完整的听书操作闭环。 | 听书平台验证可在 P0 后先做；功能集成依赖 P2 的文本与位置契约；工具已有能力按差异修复。 | 真实音频播放、暂停、跳节、倍速、拖动和取消有效；模型及语音缺失可恢复；工具退出保留阅读位置。 |
| P4 书库、书源与原生交互 | 多窗阅读、书库返回、下载和键盘操作保持连续。 | 依赖 P1／P2；核查首页、书系、统计、下载队列、导航归属、全屏、主题、DPI、无障碍与触控板。 | 宽窄窗、不同缩放比例、多书同时打开及系统主题切换无状态串扰；实体输入专项有证据。 |
| P5 候选发布与升级验收 | 在 Windows 11 x64 上安装使用候选包并安全替换旧版。 | 前序阶段通过；使用现有发布与便携包验收入口，完成旧库升级、离线运行与回滚演练。 | 记录版本、提交和包校验值；范围内各项通过或由用户明确接受例外；当前与回滚候选可验证。 |

P0 → P1 → P2 构成主依赖。P3 的平台验证、P4 的场景整理可以提早开展，最终集成和验收仍依赖相应数据与定位契约稳定。

### 验证与交付约定

- 证据分为源码确认、自动化通过、实际窗口通过、实体设备通过；旧日志仅证明对应旧版本，不能直接给当前版本记通过。
- 最小样书组覆盖六语 TXT／EPUB、Big5、竖横混排、固定 EPUB、重复页标 PDF、扫描页、长 TXT、损坏文件及现有扩展格式。只读使用用户样本，需要改动时复制到 scratch。
- 每个确认差异记录两端基线、样书标识、起始位置、操作、预期、观察与通过标准。排版不同允许总页数不同，但不能丢失或重复原文、破坏位置语义。
- Windows 优先复用 `ReaderMultilingualSmoke.cs`、`LibraryReadingDataSmoke.cs`、`LibraryCloudAccountSmoke.cs`、`WindowsCloudWorker.ps1` 及专项阅读测试；测试参数与可运行环境在实施时核对，不直接把源码测试当成已执行。
- 便携包使用 `Test-PortablePackage.ps1` 已有的多语言、阅读数据、云账户及 Worker 等开关；真实托管登录与模拟服务结果分别登记。
- 本轮规划只做源码与文档核查，不运行项目构建或平台验收。实施阶段按仓库约定使用自清理入口或 `python -B scripts/with-scratch.py`，仅保留交付包及必要验收证据。
- 每个独立阶段完成相应检查后，只提交本任务文件并正常推送现有上游，记录提交 SHA；保护其他未完成改动。

## 风险与处理

| 风险 | 对方案的影响 | 处理方式 |
| --- | --- | --- |
| macOS 存在源码已实现但尚未实测的能力 | 直接照搬可能复制故障。 | 预期行为与观测结果分开；共同问题单列为候选改进，未确认不扩大实现范围。 |
| Windows 听书缺少现有原生闭环 | 工具阶段工期不确定。 | 提前完成语音、播放和进度的平台验证；通过后再承诺集成规模。 |
| 升级或交换改变原文锚点 | 旧续读和标注可能错位。 | 先定义兼容要求，保留旧版数据副本并复验；失败不覆盖有效记录。 |
| DPI、WebView2、窗口和实体触控板差异 | 自动化通过仍可能有显示和手势问题。 | 实际 Windows 窗口与设备验收独立设门槛，记录环境。 |
| API 接力替代了原生账号流程的证明 | 凭据与界面异常可能遗漏。 | 独立验收 Windows 恢复、退出、浏览器回调及设备操作。 |
| 工作分支继续变化 | 比较基准漂移，已完成项失效。 | 按阶段固定提交；新增 macOS 改动先评估影响，再更新清单。 |

## 待确认问题

- 发布节奏：是否有明确截止日期，还是按阶段验收后逐步交付？
- 数据兼容：既有 Windows 书库、旧版导出和双向交换需要兼容哪些版本？建议默认保留现有用户数据，但尚待确认。
- 听书位置与阅读位置如何联动，需要先完成 macOS 行为核查；会影响用户体验的差异再提交选择。

## 调研入口

- [仓库说明](README.md)
- [macOS 源码与验收](native/macos/)
- [Windows 原生工程](native/SeaReader.Native/)
- [跨端功能验收](SeaReader-跨端功能验收.md)
