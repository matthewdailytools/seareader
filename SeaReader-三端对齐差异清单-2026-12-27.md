# SeaReader 三端功能、视觉与交互对齐

## 对照版本与验收判据

当前产品基准为本机已打包且实际安装的 `release/macos/SeaReader-macOS.dmg` 0.1.6（11），源码 `c9fc8dc5`，SHA-256 `6e7bff84c1ed99494a5a292f5ffc71c5f99eef108d8070430e3820477ab6a205`，包含一键同步、独立同步清单、冲突历史和竞争归档回执对账。初始差异登记使用源码 `4efa7509` 的历史 DMG（SHA-256 `53e02c8dfe1af09b5c8047610c7a69ed95f6d140075f43f41c9f523b030fae81`），工作分支起点 `628e414b`。后续基线变更及实现、真实安装和验收状态见[当前候选验收汇总](#当前候选验收汇总2026-12-28)。直接读取 `native/macos/Sources/SeaReaderApp.swift`、`ReaderView.swift`、`SourceViews.swift`、`ReaderSettings.swift`、`LibraryAppearance.swift`、`MacCloudSync.swift`，以及目标平台分支同位置的实际实现。

设计材料以 [当前设计](SeaReader-发布版设计.md)、[四端交互原型](SeaReader-四端原型.html)、[云同步原型](SeaReader-云同步交互原型.html) 和 [云同步交互规范](SeaReader-云同步原型调研与设计.md) 为准。[迁移指南](SeaReader-跨端迁移指南.md) 中引用历史 Windows 基准的视觉部分仅用于理解已有平台架构，遇到冲突采用当前 Mac 行为。对照 [功能验收](SeaReader-跨端功能验收.md)、[历史发布验收](SeaReader-四端发布验收-2026-12-26.md)、[Mac 验收](native/macos/验收记录.md)、[Windows 专项](Windows-四端回读与专项验收.md)、`native/ios/验收/` 和 `native/android/验收/`；历史证据只证明对应版本与条件。

验收要求：实际安装或从源码构建的原生程序、同一合成书目与原文锚点；同色主题、书架与阅读状态相同、平台点击目标和导航符合手机/平板/桌面惯例；截图以实际窗口或模拟器采集。负向保留小屏辅助字号、超长混合 RTL 书名、同名不同摘要、空且无匹配书架、加载/失败及账号切换。六语正文与三种应用界面语言分别检查，不能把正文语言当作应用已翻译界面。听书冻结。

## 初始差异登记（源码审阅，尚未算本轮验收）

| 页面 / 功能 | macOS 当前行为及视觉 | iOS/iPadOS | Android | Windows | 处理、复验条件 |
|---|---|---|---|---|---|
| 首页、全部书架 | 主题色、封面网格/列表、今日上架、书库上方同步摘要及状态筛选 | 有原生主题、封面/列表、标签与侧栏；缺独立行摘要、状态筛选和缺原件准确状态 | 有原生主题、手机底栏/平板侧栏；云书独立连续行排在本机封面前，缺状态筛选、同步状态行 | 有原生主题、续读卡、云书架；云作品分区，缺云状态筛选 | 原生摘要与状态投影补齐，检查无匹配、只有云书、同名版本、窗口变化；不以复制桌面网格为目标 |
| 继续阅读卡片 | 同一本机/云端书目，显示最近设备、时间、书签数量、进度及状态 | 本机卡缺设备/书签数量；云卡布局及传输操作挤压窄屏 | 云书续读排序与本机区可能分离；局部空状态 | 本机区和云续读独立，按阅读来源需核对顺序 | 统一状态提示，核对四本以上续读、同名版本、窄屏、长标题与布局 |
| 书源、导入 | 订阅/目录/下载主页面，队列失败取消重试，入库后离线可读、支持系统文件和拖放 | `MobileSourceView.swift` 和系统分享/导入已实现，手机标签与宽窗调整；逐页视觉未复验 | `MainActivity.kt` 书源队列、系统导入已实现；逐页视觉未复验 | `MainWindow.LibraryUtilityPages.cs`、下载队列、本机拖放已实现；逐页视觉未复验 | 核对空源、下载中/失败/取消、恢复、入库后返回与截图 |
| 阅读器工具栏 | 独立阅读窗，安静阅读、目录/书签/笔记/排版/查找，书签快捷按钮，次级菜单及云状态 | 单页/宽窗、原生工具浮层；书签经标注面板或快捷键，缺 Mac 的可见快捷书签入口 | 原生工具浮层和快捷键、更多菜单含书签；与 Mac 工具分组不同 | WPF 阅读窗口、工具显隐、键盘返回及目录停靠已有；云状态入口需独立核对 | 手机保留紧凑图标，宽窗保持一眼可达；截图检查工具显隐不漂移，快捷书签不影响笔记 |
| 目录、搜索、翻译、OCR | 目录固定/分离、搜索位置回退、选区/页翻译、OCR 图片/识别页 | SwiftUI 目录临时面板/宽窗固定、输入搜索/返回、MobileOCR/MobileTranslation | Android Views 目录、搜索、OCR/翻译，宽屏停靠 | WPF 目录分离、搜索、翻译与 OCR 既有路径 | 实际核对正文/固定 EPUB/PDF、搜索失败、页跳转/复位、OCR 模型缺失与翻译加载；平台系统能力与真实设备限制独立记录 |
| 书签、标注、页笔记 | 书签和笔记分开，原文位置、稳定 ID 和私有笔记保护 | 统一标注面板、分类及搜索，快捷键可加书签；阅读菜单需补显式书签操作 | 分类标注面板、更多中直接书签、独立页笔记 | 独立标注笔记窗，书签标签及 v1 交换 | 核对添加、移除、改名、搜索、导出和双向读回，真实云书签不含私有笔记 |
| 设置、外观、语言 | 系统/暖纸/清透/墨色、阅读跟随及独立护眼，界面中英日 | 原生设置与系统语言选择、三主题和阅读独立纸色 | 原生设置、三主题和阅读纸色 | 原生设置、主题、跟随系统 | 各端验证运行期切换、重启持久化、辅助字号；简繁中、英文、日韩和阿拉伯文正文，加混排 RTL |
| 云账户、同步冲突 | 首页及工具栏直达，四类状态筛选、实际同步时间、按原件确认、失败及冲突区分 | 已实现真实账户原件和读记同步；书架摘要缺失、缺逐状态筛选 | 已实现同账号云原件/书签/进度；书架连通状态无精简摘要，原件缺失/待处理混用 | 已实现原生 Worker 流程；书架摘要/筛选及续读投影需要对齐 | 采用已存在的协议及状态字段，真实账号测试与隔离测试分开，不自动消除用户已有冲突 |
| 空状态、错误、加载 | 不伪造进度，错误/传输/失败独立可见；登录后自动同步另有手动入口 | 通用空状态和原生提示已有；云书无原件曾误标「待处理」 | 书架空状态已有，云书按「Waiting for original」等表示；筛选后空状态需有正确语义 | 既有空态/提示；过滤云书后空态需核对 | 筛选无匹配与空库不同，无法连接保留缓存，加载禁用冲突操作，逐项截图及负向复测 |

现阶段只登记已从源码确认的差异；未完成实装、尚无截图、历史通过但当前未运行的项目保持待验。下列各平台阶段将附修改点、执行命令、截图和剩余差异。不同平台仅提交本平台的应用、测试和验收证据；共用差异清单独立提交。

## 阶段结果（本轮进行中）

| 平台 | 本轮实现 | 复验范围及证据 | 待验 |
|---|---|---|---|
| iOS/iPadOS | 首页和全部书库原生同步摘要、状态菜单、实际同步时间、待处理与网络提示；续读设备与书签计数；阅读器当前页书签与书签列表入口 | `MobileCloudSyncTests` 在 iPhone SE 模拟器执行成功；`verify_apple_workos.py --integrated-shelf` 在 iPhone SE、iPad 两台独立模拟器通过，确认本机/云端筛选、同名不同摘要、取消零传输、确认下载仅一次且文件字节匹配；阶段提交 `f7131029` | 真实候选的逐页截图、其他专项、线上账号复测、设备签名与真实 iPad |
| Android | 首页与书库云同步摘要和筛选、本机与云端续读统一排序、状态及原书确认、云图标 | `native/android/check.py --package-release` 构建、lint、系统分享入口、16 KiB 原生库对齐均成功；未签名候选 APK `039bae9f5457ad0dd0d258208454be343c5ebd1543ddda8cdafeb2428e21d046`、AAB `ce36aaf9cae36e0016f557f8905ce2cec0553ab3622813735bd90af25f19ad55` | 安装专项、截图、其他回归及真实账号复测进行中 |
| Windows | WPF 书库同步状态、筛选与摘要、本机云状态、续读候选合并排序、原书独立操作；新增实际 WPF 渲染取证 | macOS 上使用 .NET 10.0.404 对 Windows 应用及原生测试探针 Release 交叉构建成功（均 0 警告 0 错误）；阶段提交 `8e322462`；[Windows 原生候选 CI](https://github.com/matthewdailytools/seareader/actions/runs/52046167708) 已启动 | Windows CI 实际运行及截图；本机/云端续读仍分别呈现，需进一步视觉复核；交互式 Windows 设备及真实账号不可用 |

当前 macOS 实际候选的独立样书库截图已采集。目录 `release/device-acceptance/visual-parity-20261227/macos/` 包含 `home-wide.png`、`home-narrow.png`、`reader.png`。窄窗截图显示三张纵向续读卡、阅读目标、书架标题及未登录同步入口。使用独立临时用户目录和禁止网络的进程进行取证，未修改用户当前书库。该证据只覆盖所列界面和所见状态。

### 截图发现及复验

- macOS 实装基准补采全部书籍、阅读工具、目录、搜索、书签、笔记及账户窗口。均在禁网独立应用进程和合成书库中取证。
- iOS/iPadOS 首轮云书架截图发现同名不同摘要的版本标识被截断，英文 Download Original 在 iPhone SE 网格中被省略，云端占位封面与本机封面比例不一致。已将摘要拆为独立文字、允许操作标签完整换行、统一 2:3 封面比例。`verify_apple_workos.py --integrated-shelf --integrated-evidence-dir .../ios-cloud-fixed` 在 iPhone SE 及 iPad 复测通过，真实截图显示两枚不同摘要、完整按钮文案与相同封面比例。前后证据分别在 `ios-cloud/` 和 `ios-cloud-fixed/`。测试库只有选定版本原书，确认请求恰好一次，其他请求均只读。账户切换在共同 TabView 上重置两个筛选，避免非当前标签保留前一个账号筛选。
- 普通书架 `verify_apple_multilingual.py --device both --shelf-layout-only --shelf-evidence-dir .../ios` 退出 0。iPhone 16 Pro、iPad Pro 11 英寸 M4 分别在标准字号和最大辅助字号检查三种主题、暖纸列表/封面转换、收藏管理、系统导入取消和工具触达。每台安装了 12 份原始文件，SHA-256 核对一致。该组 Release 可执行文件 SHA-256 `cc3d607d29e4c7b27b662c9f19a1ff2801d823e6e299060694a0c8e6c1eb9682`；此组取证早于最后阅读器新增入口。相同图像按仓库规则去重，保留各项独立执行结果。
- Windows `f81096b2` 本机/云端续读统一排序与实际 WPF 同一容器，[Windows CI](https://github.com/matthewdailytools/seareader/actions/runs/52047298553) 全部步骤成功，37 项发布回归运行在 Windows Server 2025 私有桌面。实际 WPF 云书架渲染证据已核验（`windows-cloud-mixed-preview/`）；发现本机同名书摘要不可见、云续读缺占位封面、同步筛选控件主题差异。进一步补齐独立摘要、占位封面、主题色以及阅读器云入口。新增阅读器入口的第一轮 CI [52049682873](https://github.com/matthewdailytools/seareader/actions/runs/52049682873) 在 830 DIP 的标题栏 Aa 弹窗锚点验收失败；将云按钮移到左组以恢复原有几何，保持中等窗宽与小窗断言，下一轮 CI 复验。Windows 完整截图任务扩展到宽窄首页、深色书架、书源、下载、阅读器、目录、搜索、标注、设置错误、翻译模型缺失和 OCR。
- Android 首轮安装回归发现 `ListView` 页脚参数类型导致真正运行期崩溃，修复为 `AbsListView.LayoutParams` 并保留页脚滚动位置。第二轮通过安装启动、云筛选以及同名书展示，下载确认后的等待超时。改为原生 AlertDialog 正/负按钮 ID 定位，并对确认后原书状态、会话和刷新进行重新校验及失败提示。最新 APK SHA-256 `53ad075f349d0b4385df3cc87cae16da41cf2879702f25e3344945de525737f8`，AAB SHA-256 `90fa9cf9d130741889d105cfb02b1d011036169db6f3f8f810cfd62bd7c7c696`，打包、lint、系统分享入口和 16 KiB 对齐均成功；阶段提交 `46c42019` 已推送。

### 阅读器云同步与数据保护

真实 Mac 阅读器存在 `reader-cloud-sync` 入口，支持 TXT、EPUB、PDF。三目标平台补充同类原生入口，移动端账户弹层禁止重复打开第二个阅读器，Windows 窄窗将入口保留在阅读工具菜单且宽窗可直接点按。同步仍按既有逐本原书传输规则，进入账户前保存当前原文位置。iOS 复用既有阅读中延迟应用机制；Android 与 Windows 新增本机持久化的待应用进度原始修订，阅读当前书时远端位置暂不覆盖，退出阅读后可接收，若期间本地继续翻页则使用先前观测的修订提交冲突，不能以更新后的服务端修订直接覆盖。新增隔离回归覆盖冷重启读回、阅读中远端更新和本地并发翻页。Windows 相关阶段 `f18b4e02`、Android `46c42019` 已推送；实际复验结果待对应测试完成，不能由交叉编译推断。

### 最新移动候选及真实线上双向同步

- Apple 阶段 `57e03864` 已推送；设备 IPA `abd2dd44dea10e46b79a9d7ad8ede698fba05fb482159ba516f092ede6d84f65`、应用 ZIP `ca08d0e8b2a21e1531eabadf7116c8396b27bb98ccaf0abcd6fd0087429c6e85`。`build-ios.sh` 退出 0，两个归档 20 个文件逐一匹配，主应用与分享扩展的 arm64 iOS 18.0 目标、App Group、十种文档类型、三种界面语言已核对。未签名设备包不能作为 iPhone 真机实装证据。
- 真实账号在 iOS 18.1 的持续 iPhone SE 模拟器覆盖安装后依然登录。实装可执行文件 SHA-256 `986fe8690d54bd684befbc47b12dbf3e5242b0838962e1997bd19572c35c6285`，版本 0.1.0。使用合成样书 `SeaReader QA Native Shelf 20261227`（42060 字节，SHA-256 `83b864459b0e8d25791527ade43f35cf9192f0b82e5987c1372ca0babc682e18`）实际从 iPhone 第 17 页翻到第 18 页，使用更多菜单切换当前页书签，从新阅读器账户入口立即同步；远端修订 7、正文偏移 7266、六个书签、该书待提交操作为零。
- 用户在本机系统授权钥匙串后，已登录的 macOS Debug 应用通过实际账户窗口立即同步，云端卡片显示正文位置 7266、六个书签（含 7266）。通过原生下载操作下载、打开样书，核对本机原书 SHA-256 完全一致。Mac 阅读器从第 11–12 页推进至第 13–14 页，⌘D 加书签并经工具栏「移除书签」状态确认，关闭阅读器再同步，云端显示正文位置 8652。iPhone 退出阅读器后书架显示 Mac 为最近阅读设备、七个书签，打开读到第 21 页 / 98 页（第 6 章）；本机及远端偏移均 8652、远端修订 8、书签七个、该书待提交操作为零。真实账号线上原件下载、进度/书签双向同步在实装 Mac 应用与 iPhone 模拟器通过。已有其他书目的历史冲突保持待处理。此组 Mac 使用具备云入口的已运行 Debug 应用，产品视觉基准仍是上文指定的独立 0.1.6（11）候选。
- Android `53ad075f…` 实际安装手机候选三主题标准字号的书架截图已核对。200% 字号列表的 Search 被强制拆字，已修改紧凑工具栏为独立 48dp 图标按键、保留完整无障碍标签；需最新 APK 再安装取证。新增活动阅读保护回归的第一次运行有私有扩展属性编译错误，已改用既有公开摘要函数，复编测试 APK 成功。
- Windows `1828919d` 已推送。实际 CI 第一次在下载网络设置的第二次 Space 切换超时，已重新运行失败任务；复跑的便携包实际启动与校验已经通过，发布回归仍在执行。

### 逐页原生视觉复验追加记录

- `57e03864` 的 Release 模拟器构建（SHA-256 `272700286b2cd87fc848763f0b80b481a94612e5c5d885f3abd4c25e296d97c9`）通过 iPhone SE 和 iPad Pro 11 原生逐页 XCTest，各一项、零失败。`ios-pages/` 共 28 张实际截图，每端 14 张，包含首页、书库、文件选择器、书源、空下载队列、设置、阅读器、工具、目录、查找、书签/页笔记、翻译、OCR、阅读器内账户。iPad 原生固定目录挤出单页阅读空间，关闭后恢复双页；iPhone 在临时面板打开目录。两平台翻译首屏因原文长度占满半高弹层，尚有视觉差异，已修订为完整展开、可滚动的有限高度原文区及更明确的操作可达性验证，待最新构建截图。
- Windows `1828919d` 在 [CI 52050306763 第 2 次尝试](https://github.com/matthewdailytools/seareader/actions/runs/52050306763) 通过便携包启动及全部 37 项发布回归；`windows-final/results.log` 末行 Exit code: 0，原始证据 ZIP SHA-256 `a5570b14bfc26a8d6941b98b4df646addd63d5ffb8fe52c2a8c9c6a03daa52ee`，已核验并保留 PNG 与日志。新版截图的同名本机和云端摘要分别可见，云端占位封面比例恢复。实际截图仍发现云筛选为旧 WPF 渐变、自动同步复选框未使用书架皮肤；账户、设置和翻译截图的背景因内容根视觉透明而被截图丢失，PNG 首像素 Alpha=0。`5335e9d3` 已共享下载页验证过的 ComboBox 模板和书架复选框模板，修复原生窗口截图捕获窗口背景、根视觉与裁切；两个 .NET Release 交叉构建均零警告、零错误，已推送，[CI 52053451038](https://github.com/matthewdailytools/seareader/actions/runs/52053451038) 待实际验证。`1828919d` 的 Windows 便携候选仍可从 CI 工件下载（工件 `17952629885`），本地下载因 HTTP/2 PROTOCOL_ERROR 中断，未覆盖旧归档。另一包含相同 Windows 源码的 `57e03864` CI 出现 ar-rtl.txt 末页定位不一致，保留该次失败，下一轮需继续独立核对。
- Android 第一轮普通书架截图在标准及 200% 字号三主题全部六项布局验收通过，并已打开首页、设置、书源、空下载、文件选择器、阅读器、云账户、目录、搜索、标注、翻译。OCR 取证前测试一次 Back 只收起已展开工具，未退出阅读器，后续导入无法触达。已按原生层级返回行为增加书架出现断言。200% 的 Search 拆字修复后新设备候选 APK `59fec2d072221b3e689447ac62a1d34c17788f7ffbfbc863549407b5785f67ee`、AAB `44c941cfb1a3e76e2625f596469ed1c1cf8eb85921325446ec611d242070bd07` 构建、lint、系统分享入口、16 KiB ELF 对齐均通过。重跑时第二份样书未入库，修复测试先等待实际新书出现再移除系统文件源；严格要求每份样书实际显示。
- 最新 Android 账户隔离专项编译通过后，较早候选的实测停在 200% 字号的跨账户原书禁用行定位，未完成集成下载或阅读中进度保护验收。已给账户转移列表增加双向无障碍滚动查找、禁用断言，并延长非过期专项的合成会话生存期。最新 APK 回归正在执行。

### 书库混排进一步修订

源码对照确认 Mac 的 `filteredEntries` 将本机和仅云端书目作为同一集合排序、筛选并交给同一个网格或列表。上一阶段 Android 仍通过 ListView 页脚呈现远端，Windows 仍通过独立 StackPanel 呈现远端；iOS 已同网格但仍本机在前、远端在后。现已开始三端混排阶段：

- iOS 提取本机原有卡片构建，使用相同枚举承载本机或远端，最近阅读按日期混排、首页优先今日上架，书名/作者/格式按对应字段稳定排序，手工本机顺序保留。集成测试使用阅读时间晚于本机下载时间的另一云端版本，核对同一网格顺序及两枚摘要。翻译完整展开的第一次回归因 Picker 无障碍标签查询失败，已加稳定的源语言、目标语言和翻译按钮标识，并重新执行逐页回归和六种正文语言。`fbbefe3b` 翻译阶段已推送，新的排序阶段仍待构建及验收。
- Android 原生 ListView 行适配器承载混合本机卡和云端卡，使用独立稳定 ID 保留滚动位置及本机选择范围，按最近阅读、书名、作者或格式排序；远端封面为按同一尺寸约束的书籍占位，保留逐本转移操作。本机同名版本新增独立摘要。跨账号转移的上一轮找到被阻止的行后，发现 Android 的 ArrayAdapter 禁用位置未同步到实际 TextView 的无障碍启用状态；已同步视图状态并保留原来的拒绝点击断言。独立合成账号回归尚未通过，必须再执行。
- Windows `1af1fc66` 将本机 `BookEntry` 和只用于呈现的云端卡片放入同一原生 ListBox，按现有封面／列表模板选择、本机多选和手工排序规则处理。远端卡保留原书操作且禁止加入本机多选，新增 Ctrl+A 选取全部时的远端隔离以及同名版本混排断言，滚动锚点支持仅云端 ID。Release 应用和发布测试探针跨编译均通过，已独立提交并推送，实际 Windows CI 和截图仍待运行验证。
- 真实账号 Android QA 模拟器启用实体键盘并安装 `59fec2d07222…`，用户已完成 WorkOS 浏览器授权；回到应用的 ADB 启动和窗口查询出现 Android 系统/Chrome 无响应。正在保留当前 AVD 数据进行恢复，不能仅凭浏览器授权认定应用收到会话。最新 Android 混排候选仍在构建。

- Windows `5335e9d3` [CI 52053451038](https://github.com/matthewdailytools/seareader/actions/runs/52053451038) 全部 37 项发布回归通过，证据工件 ZIP SHA-256 `7c3b4e52795c3bac4653f92373e015a1c6f69d979871c707b8fbe291eedcf57f`，已核验并提取 `windows-theme-fixed/`。实际截图显示云筛选及自动同步复选框已使用同一书架主题，账户/设置错误/翻译模型缺失窗口背景与内容完整可见。此组证据早于最后的混合书架提交 `1af1fc66`，后者 [CI 52055512723](https://github.com/matthewdailytools/seareader/actions/runs/52055512723) 待验。
- Android `59fec2d07222…` 的 `android-pages-stable/` 已重新实际截图确认 200% 文本的云同步、搜索、视图、导入不再拆字，同一组六项标准／大字号三主题书架布局，收藏和导入取消均通过。后续书源、下载、文件选择截图已生成，运行遇到 Android 15 系统 UI 自动化无根节点，未完成该次全页和第二台平板测试。最新源代码新增混合云书架后仍需完整复测。
- iOS 混排集成专项在 iPhone SE 隔离模拟器已通过（合成账号、同名版本、排序、取消无请求、确认仅一次、原件摘要匹配）；iPad 复验及 Release 逐页与正文多语回归继续。Apple 此组为专用 Debug 夹具编译；实际用户账号线上测试参见上文已经安装的 Release 候选。

### 最新混排版本、安装与回归状态

- Apple `42084f6c`、Android `85d87a0d` 已按平台独立提交并推送。iOS 混排专项在 iPhone SE 和 iPad 的隔离原生应用均通过，同标题不同 SHA-256 的版本按最近时间在同一个书库中排列，选择仅本机后无匹配，取消原书确认无请求，确认只下载一次，原件字节一致。保留 `ios-cloud-ordered/` 两台设备各三张实际截图。本机和仅云端卡片共享封面尺寸、独立摘要，下载后的早期远端阅读记录不因本机导入顺序消失。
- iPhone SE 最新 Release 可执行文件 SHA-256 `c0000019c8304d61be1a31712215bd30fd49f67c8c0ad9672de50c7384b09217`，实际逐页测试 1 项、0 失败，生成 `ios-pages-recheck/iphone-se-*.png` 15 张。对照前一轮翻译截图，原文区不再挤出源语言、目标语言及翻译按钮；按钮实际点击后可见 Apple 系统翻译在模拟器不可用的说明。该 Release 应用已覆盖安装到保留真实账号的 iPhone SE，安装前后可执行文件 SHA-256 相同，阅读器实测仍恢复合成样书第 21／98 页、Chapter 06，阅读器云同步状态显示已同步，账户窗口确认相同真实邮箱。iPad 同一 Release 逐页测试同样 1 项、0 失败，新增 15 张截图；iPad 居中原生翻译面板的原文区、两个语言选择和实际可点击的按钮均可见，点击后显示系统翻译在模拟器不可用。六语正文回归继续；系统翻译的实际译文仍需 Apple 真机。
- Android 最新 Release APK `cc2cb3443f4e5f4d6d7f94af31bbe8404dcd131713144abcde47fb6ababd927c`、AAB `e287a73e4e5cac6be34cae436dcaf43160e53766be4b3923c7027380e11aa8a2`，两者打包、lint、系统分享入口与 16 KiB ZIP 对齐通过。使用签名前后 payload 一致的临时签名 APK 实际安装至独立 API 35 手机，应用原生云账户入口与 WorkOS 浏览器启动成功。前一临时实例用户已完成浏览器授权，但未能确认返回应用，因系统窗口服务失去响应而回收。新版软件渲染实例 Chrome 首次启动期间出现系统 Watchdog、Keystore 超时和多个系统进程崩溃，ADB `service check activity` 一度返回 `not found`，恢复后 application launch 仍失败，已正常关闭该临时实例。已改用独立 API 34 Google APIs 手机并保留硬件键盘，等待安装登录专项；不把已发生的浏览器授权计为新版应用认证。早期候选记录的三端线上验收仍真实有效，但本轮最新混排版 Android 真实账户及数据接力仍待复验。
- 最新 Windows 混排 `1af1fc66` 第一次、重跑及包含同一 Windows 源码的 `85d87a0d` 均在 Windows 实际便携包启动的 90 秒探针中停在书架外观菜单切换步骤（[CI 52055512723](https://github.com/matthewdailytools/seareader/actions/runs/52055512723)、[CI 52056740347](https://github.com/matthewdailytools/seareader/actions/runs/52056740347)）。前序本机书架与下载页测试在日志中已输出通过；最后成功断言是四项主题菜单，未完成本轮发布回归。已恢复纯本机原有直接模板、仅在当前显示的集合包含远端时启用混排模板，并加入过滤切换的断言。应用与探针 Release 交叉编译均成功，0 警告、0 错误；Windows 独立提交 `4625a822`，等待实际 Windows 回归。此处不能沿用 `5335e9d3` 的 37 项通过结论。
- 按统一保留规则执行独立清理，移除 3 个已经被替换的本地 Android 候选及 5 个没有验收证据的空目录，保留最新和回退候选、明确固定的历史线上候选及实际截图、日志；未删除用户书库或共用 SDK。

- 最新 Apple 设备 IPA `b5bf13e847b5b1195725ec9310f0e7bf558b4dc4a8d2e0ec85793f69e8d0eb26`、应用 ZIP `9740960bf886945bb2dc020c7fc6037602f6b8819cc849cda87074d2f77592e2` 已生成。`verify_mobile_handoff.py` 退出 0，验证 20 个 Apple 应用文件、两份最新 Android 包及重新生成的多语／混合分享真机样书清单。
- 操作者发现模拟器再次卡住并要求按端串行验收。主机物理内存 24 GiB，检查时交换空间使用约 17 GiB；此后已关闭本轮两个 Android 临时模拟器，相关 Android 专项明确记录为操作者要求降低并行负载而中断（尚未完成云数据专项）。持续真实账号 iPhone 模拟器已关机、保留本机书库及登录，仅保留正在执行的 iOS 多语回归的隔离设备。后续本机一次只运行一个平台，并尽量一次只运行一个模拟器；Windows 原生回归使用远程 CI。

### 串行验收及新增 Windows 证据

- 最新 Android 源码对应 [CI 52056740354](https://github.com/matthewdailytools/seareader/actions/runs/52056740354) 中 `windows-export` 及 `android-readback` 均实际通过。Windows 从原生程序导出 TXT、EPUB、PDF、固定版 EPUB 四套原件、续读、书签及多语笔记，Android 原生测试运行输出四项 `ANDROID_WINDOWS_NATIVE_ROUNDTRIP_PASS`，日志工件 `17955246327` ZIP SHA-256 `43fa3c3389b47e34765bfcb620c27ac171eddef0e01da94a831297b83017a89b`。Apple 同轮任务被后续提交取消；不可将该组标记成三平台交换全部通过。
- Windows `4625a822` 的本机直接模板新增断言确实通过，但主题阶段仍停在 90 秒探针。`1a08221c` 恢复本机页面原有 UI 刷新先后，并增加诊断，实际 CI 确认暖纸菜单点击返回、动画调色完成，停在随后无限等待 ApplicationIdle 的阶段。`7a0f5318` 将等待改为有界 Render 优先级和实际可见布局断言，三主题调色、导航对比度和布局实测均通过；末次墨色几何与暖纸间的既有小于 2 DIP 判断仍失败，因此 `e4f01a4c` 要求实际封面/书架布局连续 200ms 稳定后才比较，并保留原阈值。该次 [CI 52060116496](https://github.com/matthewdailytools/seareader/actions/runs/52060116496) 提前因 W3C 样书的公共 GitHub REST 端点限流退出，尚未运行主题复测。`0d128dd3` 仅改用相同固定提交的 raw 文件下载，已实际下载核对 SHA-256 `f1bd40293b693a97f36aed36a1074f14d6c600199abffe14bdb5e98364f1b6f9` 完全一致，保留文件哈希断言及完整原生 UI 探针。
- iPhone SE 最新 Release 六语正文完整通过 12 份 TXT/EPUB（每份原件哈希匹配、目录定位、翻页至末尾及冷启动恢复位置一致），`ios-pages-recheck/multilingual/iphone-se-ios-18-1/` 保留每份打开和恢复截图，共 24 张。实际日文竖排、RTL 混排截图已浏览，阅读器正常显示。iPhone QA 实例已回收，iPad 当前依次执行同一组测试；本机无 Android 模拟器并行运行。

- `verify_apple_parity_pages.py --device both --reading` 最终退出 0。iPhone SE 和 iPad Pro 11 的逐页验收各 1 项、0 失败；六语 TXT/EPUB 阅读回归各 12 份、原件摘要匹配、翻页到末页及冷启动读回通过，48 张打开/恢复截图与 30 张实际界面截图保留在 `ios-pages-recheck/`。iPad 原生双页阅读包括中文、英文、韩文、日文竖排及阿拉伯语 RTL 正文。两台隔离设备均已回收，持续真实账号 iPhone 已关机保留会话。
- `0d128dd3` 的远程 Windows CI 已取得相同固定 W3C 夹具并完成实际主题切换；稳定性断言在暖纸主题未能等到连续稳定的书架布局，观测到 Auto 滚动条的 12 DIP 宽度差导致 WrapPanel 和封面几何反馈。`16199c64` 修订原生书架 ScrollViewer 为固定 12 DIP 滚动条空间，无需滚动时不可见，书源/下载等工具页维持 Auto，保留 200ms 实际布局稳定和原来小于 2 DIP 的封面阈值，实际 CI 正在复验。
- Apple 工作完成后才单独启动 Android API 34 软件渲染、实体键盘临时手机。系统服务及 Google 字体服务连续稳定后安装同一最新 APK，临时测试签名 payload 与发布包一致；应用已成功打开 WorkOS 浏览器。当前无其他 Apple、Android 模拟器并行，等待操作者完成真实登录授权。

### 三台实装应用真实账号接力复验

- 串行 Android API 34 手机使用最新 APK `cc2cb3443f4e…` 临时签名实装，操作者完成真线上 WorkOS 授权后浏览器仍停留，重新启动原生应用确认 `dailyonetools@outlook.com`，应用「Sync now」返回 `Sent 0, received 0, conflicts 3, pending 0, rejected 0, unmapped 0`。搜索书库实际显示合成样书云端 20%、原书可下载、7 个书签；用户书目的既有 3 项冲突不处理。
- Android 系统 UI 出现触控输入 ANR（系统 NavigationBar、Gesture Monitor 及 `com.android.systemui`），原生应用已登录并能显示书架。保留当前临时 AVD 数据重启，系统 UI 再次 ANR 后仅重启此 AVD 的 System UI 进程，恢复内置启动器和原生应用，原账号会话仍可用。原书确认窗口实际核对合成书名与账号后确认下载；本机原件 SHA-256 `83b864459b0e8d25791527ade43f35cf9192f0b82e5987c1372ca0babc682e18` 与 Mac/iPhone 完全一致，SQLite 初始正文偏移 8652，七条书签 1323、4058、5416、5979、7040、7266、8652。
- 实装 Android 阅读器打开第 15／72 页，实际翻到第 16／72 页（Chapter 06）并经原生阅读工具更多菜单「Add Bookmark」添加第 8 条书签，读取本机正文偏移 8791、8 个书签。阅读器直接云账户入口实际触发同步，返回 `Sent 2, received 0, conflicts 3, pending 0, rejected 0, unmapped 0`，仅核对指定合成书对应本机同步日志的服务端回执，修订 9、正文偏移 8791、第 8 条书签 8791、该书待发送 0。实际阅读器截图 `android-online-final/reader-page16.png`。随后原生账户页面 Sign out，确认退出，恢复非 root ADB 并正常关闭临时 AVD。
- Android 关闭后，Mac 已授权 Debug 实装账户窗口点击立即同步，实际显示指定书正文 8791、22.2%，书签列表新增正文 8791；对应实际 SQLite 书目原件 SHA-256、正文 8791、书签数 8 完全一致。随后单独启动已覆盖安装最新 iOS Release（可执行文件 `c0000019…`）的 iPhone SE，首页指定续读卡显示 Android 设备 `sdk_gphone64_arm64` 和 8 个书签，打开实测第 21／98 页、Chapter 06、已同步；本机 `library.json` 的真实原文偏移 8791、8 个书签偏移与 Android 完全相同，核对本机原件 SHA-256 一致。iPhone 已关机保留账号及书库。此轮真实三端最新候选的原件、正文位置、书签双向接力通过；Windows 真实账号依赖交互式宿主，iPad 实体登录依赖正式签名。
- Windows `16199c64` [CI 52061385411](https://github.com/matthewdailytools/seareader/actions/runs/52061385411) 原生便携包启动通过；三主题稳定封面宽度分别 138、171、138 DIP，书架 996 DIP，原来的小于 2 DIP 判断通过。完整发布回归中，仅 `multilingual-reader` 失败，日志确认 `ar-rtl.txt` 直接最后一页读取通过，执行阿拉伯数字 ٣١ 的原生输入框跳转后正文末尾标记偶发在可见区域之外。`7cf2ada5` 修订文字阅读器页码跳转后从输入框交还键盘焦点时抑制旧光标带来的 BringIntoView，并在同步布局中保留实际滚动偏移；新增焦点回归断言，保留原来精确可见字形和 RTL 方向断言，等待原生 CI 复验。此处不能将上一轮的完整回归标记为通过。

- Windows `16199c64` 的证据工件 SHA-256 `8c198fb60ea2c885358a80c9fa17ba04fb3cae28bd01576da1f283306ae180ac` 已核验提取 62 个成员，`windows-stable-shelf/`，`results.log` 明确 Exit code 1（仅 RTL 正文专项失败）。截图显示实际同一本机/云端网格按最近阅读排序（远端在前，本机在后），同名摘要分别可见、下载操作完整，暗色宽首页的续读和目标、书架外观稳定。后续 7cf2ada5 尚需实际 Windows 复验。
- Android 最新 `cc2cb3443f4e…` 的 `verify_android_multilingual.py --device tablet --shelf-layout-only --apk …` 退出 0。Android 14 AOSP 平板实装：标准字号三种主题封面列数 5/4/5，200% 字号均为 3 列；收藏加减、列表/封面切换、原生导入取消、缩窄窗口及恢复侧栏均通过。`PARITY PAGE EVIDENCE PASS`，共 20 张实际截图 `android-tablet-final/`，包含首页、书库、三主题大字号、文件选择器、设置、书源、空下载、阅读器云账户、目录、查找、标注、翻译和 PDF OCR。已视觉核对 200% 暗色书架，四个顶部按钮完整可达、侧栏文案正常换行；平板目录原生停靠时保持双页，翻译来源/目标/执行按钮及 OCR 语种/识别按钮均可见。此专项验证界面入口、布局和操作可达性，实际译文及 OCR 识别仍由独立功能验收覆盖。

### Windows 实际截图去重映射

按仓库保留规则，仅删除 SHA-256 完全一致的旧图像，保留各次独立日志和本轮最新图片。下列历史验收步骤可通过对应链接查看原始同字节截图。

| 验收截图 | 同字节历史目录 | 保留文件 |
|---|---|---|
| `fullscreen-navigation-parity-reader-search.png` | `windows-theme-fixed` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-stable-shelf/fullscreen-navigation-parity-reader-search.png) |
| `fullscreen-navigation-parity-reader-settings-error.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/fullscreen-navigation-parity-reader-settings-error.png) |
| `home-reading-goals-parity-home-narrow.png` | `windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/home-reading-goals-parity-home-narrow.png) |
| `home-reading-goals-parity-home-wide.png` | `windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/home-reading-goals-parity-home-wide.png) |
| `library-reading-data-parity-reader-notes.png` | `windows-theme-fixed` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/library-reading-data-parity-reader-notes.png) |
| `library-transfer-parity-all-books-list-dark.png` | `windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/library-transfer-parity-all-books-list-dark.png) |
| `library-transfer-parity-download-preview.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/library-transfer-parity-download-preview.png) |
| `library-transfer-parity-downloads-empty.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/library-transfer-parity-downloads-empty.png) |
| `library-transfer-parity-home-dark.png` | `windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/library-transfer-parity-home-dark.png) |
| `library-transfer-parity-sources-catalog.png` | `windows-theme-fixed` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-stable-shelf/library-transfer-parity-sources-catalog.png) |
| `library-transfer-parity-subscriptions-empty.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/library-transfer-parity-subscriptions-empty.png) |
| `ocr-language-parity-ocr-eng.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/ocr-language-parity-ocr-eng.png) |
| `ocr-language-parity-ocr-jpn.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/ocr-language-parity-ocr-jpn.png) |
| `reader-navigator-dock-parity-reader-cloud-account.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/reader-navigator-dock-parity-reader-cloud-account.png) |
| `reader-navigator-dock-parity-reader-contents-dock.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/reader-navigator-dock-parity-reader-contents-dock.png) |
| `reader-navigator-dock-parity-reader-light.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/reader-navigator-dock-parity-reader-light.png) |
| `startup-spread-parity-home-narrow.png` | `windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/startup-spread-parity-home-narrow.png) |
| `startup-spread-parity-home-wide.png` | `windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/startup-spread-parity-home-wide.png) |
| `translation-recovery-parity-translation-model-missing.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/translation-recovery-parity-translation-model-missing.png) |
| `windows-cloud-worker-parity-reader-bookmarks.png` | `windows-theme-fixed`、`windows-stable-shelf` | [保留截图](release/device-acceptance/visual-parity-20261227/windows-final-7cf2/windows-cloud-worker-parity-reader-bookmarks.png) |

### Windows 最新实装系统回归与跨端数据交换

- `7cf2ada5075f616b4c577f82a8cf8b1fa155d506` 在 [Windows Server 2025 原生 CI 52064228806](https://github.com/matthewdailytools/seareader/actions/runs/52064228806) 完成便携 Release 包启动、37/37 原生回归（实际 WPF 桌面窗口及独立测试桌面），包括此前失败的 RTL 数字跳页、主题和窗口缩放、原书确认及混排、阅读器各种工具与错误状态。结果 `windows-final-7cf2/results.log` Exit code 0；完整证据归档 SHA-256 `d07577f625edb78c4253a667d278f502d93ba61d0492eacfb1a80d4c1f03ccbb`，本地逐项截图已提取。实际混排截图确认同名两书区别可见、云端及本机封面同尺寸、下载操作完整。
- 最新 [Windows 便携候选 ZIP 工件](https://github.com/matthewdailytools/seareader/actions/runs/52064228806/artifacts/17958472836) 已在 GitHub Windows 运行器上生成，工件大小 184037631 字节、外层 ZIP SHA-256 `246cf460a7d4046ec755abcfa29ded7bfdbad3b354e0d8f84907264fb56ee703`。本机工件下载限速中断，旧本地 Windows ZIP 仍保留；此次候选以 GitHub 工件为准。
- [Windows R1 反向数据读回 52064228824](https://github.com/matthewdailytools/seareader/actions/runs/52064228824) 的 Windows 导出、Android 原生读回、Apple 原生读回三个任务均完成且成功，覆盖四种格式。Windows 的隔离 Worker 双向云专项和数据交换已在原生系统验证；真实用户账号的 Windows 客户端登录、原书及阅读数据双向同步需交互式 Windows 主机。

### Android 最后一次封面修复及候选包

- Android 14 AOSP 平板实际安装 `cc2cb3443f4e…` 后逐本通过 `--cold-only` 的 12 份 TXT/EPUB（简中、繁中 Big5、英文、韩文、日文竖排和阿拉伯 RTL）。每本检查末页正文及冷启动恢复，命令退出 0，共 24 张原生打开/恢复截图 `android-multilingual-final/tablet/`。
- `cc2cb3443f4e…` 平板云专项 22 项通过，但 `android-cloud-final/tablet-downloaded.png` 显示本机 240×360 px、云端占位 373×360 px。`03b63d3a` 复用原生 `ShelfCover` 测量逻辑，网格保持 2:3，列表缩略图统一 44×66dp。真实原生回归同时核对两种显示、实际尺寸及同名不同摘要的顺序。
- `03b63d3a` 对应未签名 APK `54da02fc8e2afd5612155596ffcfaa6108d4a7003ab131549b6832092411169b`、AAB `0178912102fdd2ef1ea96e9a96aea8fe234fafdd7fe37a05f206373018f9900b`，`native/android/check.py --package-release` 63 项任务及打包、lint、分享入口、16 KiB ELF 校验成功。最新候选在 Android 14 平板上实际安装 `--cloud-account-switch-only`，22 项隔离账号原生回归通过，其中网格和列表两种视图的实际尺寸断言通过；`android-cloud-portrait-fixed/tablet-downloaded.png` 显示两封面均 240×360 px，`tablet-downloaded-list.png` 均 88×132 px。使用真实账号的三端接力记录仍对应前一份 APK，最新包只改封面呈现；其登录实测状态按下面最终记录为准。
- 首次最新手机回归的原生测试按模糊名称误触 `Search Library`，导致书库排序断言超时，保留该次失败记录。测试定位改用精确可见的原生「Library」导航节点，生产包未改动，需同一 APK 再验。
- `scripts/with-scratch.sh python3 -B native/tests/verify_mobile_handoff.py` 退出 0，核对最新 Apple 20 个归档文件、两份 Android 候选及两套样书与清单。
- 手机 Android 15 同一 APK 使用精确原生导航定位重跑，22/22 项通过，源码仅测试定位阶段 `13f27dd4` 已提交。`android-phone-cloud-portrait-fixed/phone-downloaded.png` 和 `phone-downloaded-list.png` 已人工核对两种封面大小、同名摘要和完整下载文案，实际尺寸断言均通过。

## 本轮平台验收汇总

| 验收项 | iOS/iPadOS | Android | Windows |
|---|---|---|---|
| 功能与交互实现 | 首页/书库云状态、统一续读排序、原书确认、阅读书签与直接云入口、同步保护；翻译面板可滚动修订 | 同一书架网格及列表、同步状态/筛选、统一续读、直接云入口、阅读中延期进度和陈旧修订保护；小屏工具栏及封面修订 | WPF 同一书架、续读排序、同步筛选与主题、阅读云入口、修订保护、稳定缩放和 RTL 跳转焦点修复 |
| UI 实装取证 | SE 与 iPad 最新 Release 各 15 页，另有三主题与辅助字号专项；原生云书架混排与操作确认 | 手机及平板各 20 页，另有三主题与 200% 字号专项；最新 APK 手机、平板各 4 幅云书架专项截图 | 最新 Windows CI 37 项原生回归及 62 成员完整证据归档；真实窗口宽窄、深色、阅读器工具及加载/缺模型状态 |
| 功能回归和数据交换 | 12 份 TXT/EPUB 每端实际阅读与冷恢复，Windows R1 Apple 读回及隔离云专项通过 | 平板 12 份 TXT/EPUB 实际冷恢复，最新 APK 手机和平板各 22 项云专项通过，Windows R1 Android 读回通过 | 37/37 Release 原生回归，四格式交换、隔离 Worker 双向、Windows R1 三任务通过 |
| 账号线上原书及读记 | 实际 iPhone SE Release 与 Mac、Android 接力，真实原文摘要、原文位置 8791、8 条书签一致 | 前一 APK `cc2cb3443f4e…` 实际 Android 14 同账号接力，最新 `54da02fc8e2a…` 实装隔离云回归已通过 | 隔离云 Worker 原生回归通过，真实账号需交互式 Windows 主机 |
| 真机及签名 | 未完成正式签名、iPhone/iPad 实体触控/读屏、Apple 系统翻译实际输出；模拟器翻译不可用状态已实测 | 未完成正式签名 APK/AAB、实体安卓手机/平板触控及设备网络验收；Pixel 模拟器已实装 | Windows Server 2025 真实系统自动化，通过发行版便携启动；个人 Windows 11 交互宿主尚缺 |

平台截图中的 OCR、翻译界面可达性与实际识别或译文输出分别登记。Apple 系统 Translation 在模拟器不可用；Android 最新 APK 的独立翻译与图片 OCR 原生专项均已通过，见下方补验记录；其他历史识别专项仍以实际执行记录为准。设备侧签名、实物辅助交互和 Windows 用户账号仍为发布前验收事项。Mac 实装用户 Debug 云接力与产品 DMG 独立视觉证据分别保留。听书继续冻结。

按串行验收要求，每次仅运行单台本机移动模拟器，Android 编译与模拟器不重叠。24GB 主机曾测得约 18GB 已用交换空间，系统 UI ANR 留证。已清理过期自有候选、空证据目录及字节一致旧截图，保留当前候选、回退候选、显式固定的验收包以及逐次结果；`scripts/with-scratch.py --cleanup --apply` 后复查无可删除的废弃 scratch 或超期滚动候选。

### 主控与 Windows 独立工作端的收口验收

- 2026-12-27 主控分支 `codex/mobile-native-acceptance` 在 `0e3c3ef8` 与上游一致。`git fetch --all` 后未发现 Windows Codex 新推送的独立阶段分支；最新旧 Windows 专项远程分支 `origin/codex/windows-native-preview.cloud-hosted-r23-5f848746` 指向 `b9383956`。先保留当前集成分支上 `7cf2ada5` CI 的确切通过记录，等待新分支的实际 Windows 本机证据。
- 主控负责 macOS、iOS/iPadOS、Android 的剩余发布阻断及统一验收文档。Windows 专属实现由 Windows Codex 维护。收到阶段推送后核对来源分支、基点、变更范围、原生截图、命令结果、实际安装版本及签名/未签名包 SHA-256；共享协议或兼容修订按跨端验收验证。只有确认可合并的阶段才整合，不覆盖任何上游历史。
- Android 最新 APK `54da02fc8e2a…` 在 API 35 手机两次分别实际安装：`--translation-only` 退出 0，未缓存提示、下载、日语下载、禁用 Wi-Fi/移动数据后的缓存与日语缓存翻译五个阶段全部通过；`--image-ocr-files-only` 退出 0，空白与损坏图片均出现错误并禁用复制，正常图片实际识别文本与前台剪贴板读回一致。两项串行执行，均检查签名后 payload 与候选一致。
- 同一最新 APK 已在隔离 API 34 手机两次打开真实 WorkOS 浏览器登录流程。第一次准备完毕后暂未收到授权，关闭并清理模拟器后才执行上述专项。用户稍后表示未看到模拟器，专项完成后单独重新启动可见实例，真实账号最新包读回仍需授权。

#### Windows 独立分支第一次审核

- 已获取 `origin/codex/windows-native-acceptance`，阶段头 `fcdd46db`，与主控分支的共同基点 `0e3c3ef8`。四个新增提交 `e9b32f39`、`a9fd5c92`、`cbd954ae`、`fcdd46db` 共变更 4 个文件，只有三份 Windows 本机诊断/验收文档和 Windows CI 触发条件，没有 Windows 产品源码变更或跨端协议变更。
- 审核了该分支的 `Windows-acceptance-2026-12-27-R23.md`、`Windows-acceptance-2026-12-27-build.md`、`Windows-acceptance-2026-12-27-desktop.md`。历史 R23 归档 184884530 字节，SHA-256 `4e7525ed56e6e59db7dcef936539b60c42b81cec4827cceee26dab8c15371e5a`，2069 个成员及 ZIP 完整性通过；它对应历史 `c5e4e35f`，无法作为本轮 `0e3c3ef8` 候选。缓存 .NET 10.0.404 恢复编译但源码含未提交修改，托管探针停在 CreateDesktop 错误 5，四项功能断言未运行。包 smoke 停在样书 API 超时。没有实际新 UI 截图、签名安装、真实账号或新候选摘要证据。
- 工作流 `fcdd46db` 仅添加独立分支触发条件和同等的完整候选回归及证据上传配置，未降低断言。其 [CI 52072919513](https://github.com/matthewdailytools/seareader/actions/runs/52072919513) 已启动。暂不合并阶段，待最新确切源码、候选及证据可复现后再复核；此前主控的 `7cf2ada5` 原生 CI 37/37 仅对应此前版本。

#### Windows 独立分支 CI 301 复核

- 分支更新至 `fc939174`，新增 `02ef25c9`、`ffc10967`、`fc939174` 三份验收记录。核对 `fcdd46db` 的 [CI 301](https://github.com/matthewdailytools/seareader/actions/runs/52072919513) 真实 Windows Server 2025 CI 日志：准确 37 个不同回归模式 PASS，退出 0。工作流中单独的账号/WorkOS 测试步骤为 skipped；隔离账号由完整包回归中的 `windows-cloud-worker` 覆盖。
- 重新核对 [候选工件 17962510310](https://github.com/matthewdailytools/seareader/actions/runs/52072919513/artifacts/17962510310) 的外层 ZIP SHA-256 `a767f7e02280632789d828349dc2a425e511dd76dedfaa69b9377cce92adf0b1`；CI 实际内部便携包 SHA-256 `d65baf0cb45b73ca3be6294605a23c3f8733cd8e1619742244373baaeb4e537c`、185033953 字节；实装 DLL SHA-256 `f777c1634d2ec04c86c0bbd9dc4ac2e91b866d81e7cae888f00be409856b8748`。以上后两项直接核对日志，完整便携包尚未本机下载。完整证据 ZIP 已实际下载且 SHA-256 `b5ee1d0d365372f06c9f318f63ab2124ed0fd89e3d6c765f6f1ecce07adb9100`、62 个成员通过 ZIP 完整性检查；`windows-independent-fcdd/results.log` 保留独立结果。已目检首页宽窗、深色书库列表、阅读器云账户；本次抽取的 5 张图片（另含设置错误和启动首页宽窗）与 `windows-final-7cf2/` 同名图逐字节相同，按保留规则只留旧同字节文件。此 CI 对应的 Windows 应用树及验收脚本与主控 `7cf2ada5` 无差异。
- Windows Codex 本机并行 `a0c7fa5f` 的未提交修改存在 `MainWindow.CloudShelf.cs` 重叠，旧本机 DLL 与候选不同，固定 EPUB 第 2 页连续打开存在失败记录且无法从另一 DLL 通过推断修复。独立分支当前可审核的阶段仅为工作流和证据，暂不合并这些本机未提交改动；等待 Windows Codex 在主控最新基线收口原生 UI、交互真机及真实账号并提交可复现源码。

#### 移动端产品化最后一处备用封面样式修订

- [发布版设计](SeaReader-发布版设计.md) 与 Mac 实际全部书籍截图要求备用海岸插画叠加书名。原 Android 网格没有书名，原 Apple 64pt 续读封面叠加英文标题导致单词拆分。Apple `221825d1` 将网格备用书名统一置于下方渐变，紧凑缩略图使用纯插画并由相邻标题呈现完整书名，原始封面及辅助字号行为继续由原生控件处理。实际 iPhone SE、iPad Release 可执行文件 SHA-256 `f9e3884b419c3f3b1c2f25b538e6607ae2d73c85f1bc0b3ea1af23ee9d9cb865`，`verify_apple_parity_pages.py --device both` 退出 0，30 张逐页截图 `ios-cover-polish/`。已目检两端首页及书库，原备选插画书名完整可读，紧凑卡片不再拆词，原 PDF 封面保持原图。新设备 IPA `7fef9836a1073771550505e810eeb980dae40c143a0957be95ea77c131afb57c`、应用 ZIP `67f22d18d839a41d0092263d039a8338bdd2acd294affc216e05c806fc1514c5`，设备 Release 包、两目标 App Group、10 文档类型、3 语言及归档 20 文件复核通过。该版本仅改封面呈现，真实账号接力仍保留此前已测试确切版本。
- Android 最新 `54da02fc8e2a…` 再次打开授权时，操作者确认 Chrome 卡住，设备显示 Chrome keeps stopping，重启后 Android 系统进程 `DeadSystemException`、系统未正常启动；单台模拟器也有约 17 GiB 已用交换空间。已关闭并回收隔离 AVD，待稳定系统或签名真机进行最后真实账号补验。之前前一 APK 的真实三端原书及八书签接力已通过；`54da02fc8e2a…` 的隔离云回归/翻译/OCR 实测通过。

#### Windows 真实本机交付与独立跨版本回归审核

- 远端主控分支新增 `17a5d513`（[Windows 本机验收记录](Windows-Native-验收-2026-12-27.md) 和 `ReaderSpecialSmoke.cs` 升级探针），本机检查变更范围后快进，上游与主控保持一致。Windows Codex 报告在 Windows 11 家庭版 26H2 x64 26300.10251 真实系统按 `06e57651` 隔离源码打包，18 项包回归、R23 原书导入/翻页/关闭→新包恢复可见正文并去重通过。用户本机最新归档 `release/SeaReader-Windows-Native-06e57651.zip` 报告 SHA-256 `0ab7ec39c99002f2e5032f09b1ba7a0b24f29e4b811717575888d93af0a09c5f`，184911934 字节；DLL SHA-256 `e2652c40483d4847328ecbb952e750fb6e6aa0a738b2ec510d16f717cbae3182`。此报告及哈希来自 Windows 本机 Codex 记录，关联完整日志和 ZIP 未同步到主控 Mac，本机无法重新计算该 Windows 本地文件的哈希。`06e57651` 至当前主控 Windows 产品源码无差异。
- 独立分支 `4bf4b6ba` 新增 [CI 跨版升级测试](https://github.com/matthewdailytools/seareader/actions/runs/52075591209) 与相应记录；已查询作业实际 success。旧 `5335e9d3` 和新版 `fcdd46db` 按固定包摘要加载，旧版翻页→新版恢复通过，两包 DLL 不同。两分支均修订同一个 `ReaderSpecialSmoke.cs` 方法，独立分支还显式验证新旧 DLL 摘要不同。主控上游保留 `17a5d513` 本机接力逻辑，独立分支不直接合并，待 Windows Codex 将不同构建断言、专用 CI 工作流及真实本机记录统一在单阶段提交后复审。
- 当前 Windows 已有真实 Windows 11 本机测试报告以及完整 Windows CI 的独立可核验证据。主控并未运行 Windows 11 个人主机的测试，其正式 Authenticode、真实线上 WorkOS 同账号四端互操作、旧数据库架构迁移、双屏 DPI 与实体输入仍待对应验收。需要 Windows Codex 提供最终本机包、摘要文件及原始测试日志或可下载工件，以完成主控独立核对。
- Android 补齐备用封面的底部渐变与三行书名（网格标准字号，实际原封面优先，紧凑缩略图及大字体使用外部标题）。新 APK `bc0d9f96f5dd99c90bdfdb81f57188d2c23aeef6d005bc9fd56027bc7a0a9bc7`、AAB `1c6a9f51c9bd3cb2aefbfee75f0fc754262db23ed419f0c2c67233e5b847d669`，Release 63 项任务、lint、系统分享与 16 KiB ELF 对齐通过。第一次手机安装三主题标准/200% 共六项布局及列表/封面、收藏、导入取消均通过，截图 `android-phone-cover-polish-first/` 已人工核对标准字号的中英韩封面标题及 200% 深色无重复装饰标题。新增混合 RTL 文件已成功入库并通过完整标题无障碍断言，之后测试清理带空格文件名未加引号导致退出 1，已修复脚本清理路径，需同一 APK 从头复验。最新正式候选前一 APK `54da02fc8e2a…` 作为回退保留，上一份真实线上接力 `cc2cb3443f4e…` 显式固定为验收证据。
- 当前 Mac 的 `native/macos` 目录与 `4efa7509` 无差异，DMG SHA-256 再次核对为 `53e02c8dfe1af09b5c8047610c7a69ed95f6d140075f43f41c9f523b030fae81`。`security find-identity -v -p codesigning` 当前仍为 0 个有效身份，Xcode 未枚举到 iPhone/iPad 实体设备。`verify_mobile_handoff.py` 已按当前四份最终移动候选及两套样书重跑校验通过。
- Android `d6fb3655` 已独立推送。最新 `bc0d9f96f5dd…` 手机 Android 15 同一 APK 修正脚本路径处理后全流程退出 0，平板 Android 14 同一 APK 全流程退出 0。三主题的标准字号封面列数分别为手机 3/2/3、平板 5/4/5；200% 手机均 2 列、平板均 3 列，收藏、列表/封面、导入取消以及平板 1700px 缩窄与侧栏恢复均通过。两端 `SHELF MIXED RTL COVER PASS`、`PARITY PAGE EVIDENCE PASS`，分别 21 张原生截图 `android-phone-cover-polish/`、`android-tablet-cover-polish/`。实际目检两端 `mixed-rtl-cover`，阿拉伯、英文及日文混合标题覆盖于插画底部三行以内，完整书名无障碍可读。200% 深色无重复装饰文字、实际主要操作仍可达。首轮失败保留两幅代表截图与上文具体清理错误，另外六幅已有完整新轮结果的截图清理。

### 最终 Apple 真实账号覆盖安装读回及服务端回执

- Android 平板关闭后，在之前接力的持续 iPhone SE（iOS 18.1）覆盖安装 `221825d1` 对应 Release 模拟器应用（重建后实装可执行文件 SHA-256 `e72fd980de342959d662a17d5117fcc604c38115add86dd9192468892866e95b`）。初进首页会话恢复暂未完成；实际打开账户面板后恢复 `dailyonetools@outlook.com`，原生点击「刷新云端书架」实际返回「已刷新云端书架」。首页合成样书显示 `sdk_gphone64_arm64`、8 个书签和第 21/98 页；打开显示 Chapter 06、已同步。最新版本翻至第 22/98 页，经更多菜单切换当前页书签，再由阅读器原生账户入口触发立即同步。回到书架显示该 iPhone 为最新阅读设备、9 个书签，原有三项个人阅读冲突保持待处理。
- 指定样书本机文件 42060 字节，SHA-256 与此前真实三端 `83b864459b0e8d25791527ade43f35cf9192f0b82e5987c1372ca0babc682e18` 一致；本机 `library.json` 正文位置 8980、9 个书签。只核对该样书的实际云端日志回执，远端修订 10，UTF-8 正文偏移 8980，iPhone SE 为来源，原书存在，9 个书签含新增 8980，待发送队列 0。截图 `ios-online-cover-final/reader-page22.png` 只保留合成书正文及阅读工具。已关闭 iPhone 模拟器且保留登录会话。
- 随后尝试 Mac 当前已授权 Debug 应用，三次原生应用控制均超时；未结束用户应用进程，实际 SQLite 只读核对仍为上一轮已验证位置 8791、8 个书签，故最新 iPhone 的第 9 个书签在 Mac 本机读回尚未完成。之前 Mac、iPhone 和 Android 实际线上三端 8 个书签的双向接力证据有效。Android `bc0d9f96f5dd…` 的真实账号补验仍待稳定 Android 环境；最终视觉包不含同步协议变更。

## 收口后的发布门槛与交付

| 平台 | 当前候选及完成范围 | 仍需关闭的事项 |
|---|---|---|
| macOS | `4efa7509`，0.1.6（11）DMG；双架构构建、六语、实际两套安装账号及原书/读记双向通过；视觉基准经 SHA-256 复核 | Developer ID、公证及 Gatekeeper 真机验收；当前 Debug 应用控制超时后补读 iPhone 最新第 9 个书签 |
| iOS/iPadOS | `221825d1` IPA/ZIP；最新 iPhone/iPad 各 15 页实装截图，真实 iPhone 最新版本恢复账号、线上刷新与新增进度书签服务端确认；前轮每端 12 本正文冷启动及三主题大字验收通过 | 正式 Apple 签名、App Group、实体 iPhone/iPad 安装升级、VoiceOver/分屏旋转、Apple 系统实际翻译输出 |
| Android | `d6fb3655` APK/AAB；手机/平板各 21 页最新实装截图、3 主题、200% 字号、混合 RTL，前一视觉包双端各 22 项原生云专项、5 个翻译阶段及图片 OCR；更早真实 APK 与 Apple/Mac 双向通过 | 在稳定 Android 设备上重授权最新视觉包并确认原书/位置/书签双向；正式签名、AAB/16KB 实体分发、升级及 TalkBack |
| Windows | 独立 `fcdd46db` CI 301 37/37、实际系统截图；`17a5d513` Windows 本机报告 18 项及 R23→新便携候选升级通过，独立 CI 新旧包升级通过 | Windows Codex 继续处理独立分支同一探针的收敛，提供本机最新 ZIP、SHA 文件及原始日志供主控独立核验；真实账号接力、签名安装与实体输入/DPI |

当前产品范围收口并继续冻结听书。依据 [跨端迁移指南](SeaReader-跨端迁移指南.md) 及 macOS 当前产品设计，三端已登记并处理所发现的主要界面与交互差异，尚未关闭的终验按上表明列。`verify_mobile_handoff.py` 已匹配当前四份移动设备归档及样书清单。已关闭本轮临时模拟器、清理临时项目及过期自有候选，当前/回退及确切真实账号测试证据包保留。

## macOS 一键同步基线更新后的三端迭代（2026-12-27）

本轮唯一产品基线更新为 `d836fb2c` 的 macOS 0.1.6（11），通用 DMG SHA-256 `b71a0e1866ef0e4a7c08160469130fb0f18f3265fcb863da6110eb82b999b84a`，主程序 SHA-256 `34f5de86a5e8461b12417bc498b9f875e03cd5bb6dc26f581d462f75d1c8166f`；真实账号的两套实装原书、位置、书签双向读回和清单对账记录已提交 `b2a698c7`。最新 [云同步规范](SeaReader-云同步原型调研与设计.md) 与 [交互原型](SeaReader-云同步交互原型.html) 替代旧版筛选、逐本确认及同步弹窗。旧版逐页证据仍对应各自候选，须重新核对变更影响；听书继续冻结。

| 项目 | macOS 当前对照 | iOS/iPadOS 差异 | Android 差异 | Windows 差异及责任 |
|---|---|---|---|---|
| 首页、全部书库 | 单同步入口，状态行只查看清单；混排、搜索、封面与阅读状态 | 既有混排；旧账户 sheet、状态筛选、重复同步动作及逐本下载 | 既有混排；旧 CloudAccountPanel、状态行筛选及旧逐本操作 | 既有混排及旧账户窗；须补独立清单及单入口 |
| 继续阅读 | 云书点击封面直接排队下载并打开，显示设备及实际位置 | 需接入直接下载及阅读窗返回，核对平板/手机布局 | 需接入现有 transferIntegratedOriginal 自动打开路径 | 需接入主窗口现有原书传输路径，核对宽窗与续读 |
| 书源、导入 | 保持已有订阅、目录、下载、文件导入及独立失败状态 | 原生实现已在分支；按当前候选检查小屏/平板及失败/恢复 | 原生实现已在分支；同条件复验 | 独立分支已有本机证据，当前同步迭代影响范围需复验 |
| 阅读器工具栏 | 点击同步打开独立清单，阅读器保持存活、原文位置延迟应用 | 旧账户 sheet；改为保留阅读器的独立页，核对快捷入口及返回 | 旧 CloudAccountPanel；原生阅读器保留并验证返回 | WPF 独立阅读窗，需清单导航与跨窗口状态 |
| 目录、查找、翻译、OCR | 原文锚点、工具显隐及原生菜单；已有 Mac 证据 | 保持原生适配，按候选实际功能及截图复验 | 保持现有 Views，按候选实测 OCR、翻译及搜索 | 旧独立分支已测多项，须核对新候选证据 |
| 书签、标注、页笔记 | 书签同步用实际 opId、可读位置、私有笔记保护 | 已有账本及冲突处理；接入真实任务逐行反馈，核对阅读器及跨端交换 | 已有 journal 与回读，需发布真实操作状态 | 已有 CloudLibrarySync，需将真实回执投影至独立清单 |
| 设置、外观、语言 | 账号书库内备份同意和排除，主题跟随原生环境 | 原书仍旧逐本授权；新策略必须在本地库账号账本存储 | 旧 SharedPreferences/账户逻辑核对，避免跨库授权泄漏 | 账号/书库归属持久化及窗口缩放、三语界面验证 |
| 云同步/错误/空状态 | 四类细分清单、待发/回执一致、原书方向和真实字节；未授权不自动上传 | 旧聚合状态，需分类、回执、原书进度、重试及离线队列 | 旧聚合结果，需同等真实任务状态及错误原因 | 旧独立账户窗，需原生 WPF 对齐，真实 Windows 系统验证 |
| 冲突历史 | 当前 Mac 保护打开的阅读器和未处理冲突；原型自动归档及跨设备恢复仍是未完成共享协议门槛 | 保留已有候选及删除版本，不能宣称自动归档完成 | 同左 | 同左 |

Windows 独立分支刷新到 `4bf4b6ba`（2026-12-27 15:34），与当前主控分支有 9 个独立 Windows 侧提交及 15 个主控侧提交差异，既有 Windows CI 301/便携升级证据早于本基线。遵守主控交接范围，暂不覆盖 Windows 独立历史或标记新基线通过，待独立端提交一键同步阶段后复核源码、包摘要、原生截图及真实系统执行。

### iOS/iPadOS 一键同步阶段（61384f68）

- 功能实现：书架顶部同步主入口直接触发同步并打开全屏清单；首页/书库状态行只负责查看清单。云书封面直接下载并打开阅读器，底层阅读视图保留，显式移除继续使用确认。备份原书授权及排除在账号、本地库账本隔离保存，未授权默认只同步读记。
- 清单接入真实操作 UUID、待发保存、服务器回执、入库结果和原书实时字节进度；书目、原书、阅读进度、书签四类分别显示方向、明细与状态。冲突沿用原有处理入口，页笔记本地保护保留。Mac 基线中的完成比例与四项统计在 iPhone 采用两列、iPad 采用横向四列，适应原生尺寸。未声称完成共享冲突档案协议。
- 实际原生模拟器：`python3 -B native/tests/verify_apple_workos.py --integrated-shelf --integrated-device both --integrated-evidence-dir release/device-acceptance/ios-one-button-sync-20261227-final` 退出 0。iPhone SE 3、iPad Pro 11 英寸两台分别安装本次代码，证明同名不同 SHA 的两本云书共存，仅选中版本发生一次 GET，实际入库 SHA-256 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`。原书任务显示 3,383 / 3,383 B、100%，共 6 条完成记录；真实后台请求计数、文件完整性及任务状态由隔离测试服务校验。截图分别保留 `iphone-se-all.png`、`iphone-se-sync-queue.png`、`iphone-se-file-task.png`、`iphone-se-downloaded.png` 及 `ipad-` 对应四页。与 Mac `final-progress.png` 目检后补齐大号百分比及 iPad 四列统计，随后重新生成上述全部证据。
- 自动化：iOS 18.1 iPhone 16 Pro 独立模拟器执行 `native/ios/check.sh -destination <独立设备> -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests -quiet` 退出 0；包括自动备份授权、同账号不同书库隔离、实际已回执任务和原书字节、重复同步 ID 集合稳定及登出清理。两次验收均为模拟器/隔离测试服务。iOS 最终视觉微调后再次通过上述双设备原生 UI 测试，非线上真实 WorkOS 登录证据。
- 未关闭：本阶段最新 Release 归档及线上原账号双向接力、各页全量候选复验、亮暗主题/大字/日文/中韩/RTL 对当前清单的专项截图及实体签名验收。旧版本已通过的证据保留原候选归属，不能迁移标记为本阶段通过。

### Windows CI 301 独立复核

主控重新获取 `origin/codex/windows-native-acceptance`，其最新提交仍为 `4bf4b6ba`；相比共同基线的 9 个独立提交只涉及工作流、探针和验收记录，尚未包含本轮 WPF 一键同步清单改造。GitHub Actions 检索实际运行 52072919513、作业 161011630065，确认成功完成 Windows 便携包构建、私有桌面启动及 37 项候选回归，日志输出内部便携 ZIP SHA-256 `d65baf0cb45b73ca3be6294605a23c3f8733cd8e1619742244373baaeb4e537c`（185,033,953 B）和 `SeaReader.dll` SHA-256 `f777c1634d2ec04c86c0bbd9dc4ac2e91b866d81e7cae888f00be409856b8748`。外层 GitHub Artifact 17962510310 尚未过期，归档摘要 `a767f7e02280632789d828349dc2a425e511dd76dedfaa69b9377cce92adf0b1`，到期 2027-01-03 07:25 UTC；证据 Artifact 17961639566 摘要 `b5ee1d0d365372f06c9f318f63ab2124ed0fd89e3d6c765f6f1ecce07adb9100`。直接读取作业日志验证了跨端格式交换、RTL 页注、高分辨率滚轮/模拟 WPF 触控、96 DPI 缩放和重启回读标记；独立账户/同步入口、实际 WorkOS 登录及在线下载步骤仍为 skipped。主控本机现存 Windows ZIP SHA-256 `a58c142fd24ba6112db7b005a7d2134e2c7257dd304f60adcb64e01fd1cb1b72` 与本机清单相符，但与 CI 301 内部 ZIP 不同，明确保留为旧候选。CI 301 日志确证其当时构建候选，尚未在主控下载解包或真实 Windows 本机运行，亦非 `d836fb2c` 同步新原型候选。当前继续保留两端独立历史，不合并旧验收探针或以其代替新 WPF 阶段。

### Android 新同步候选包构建及复验中

`python3 -B native/android/check.py --package-release` 退出 0（63 项任务实际完成），发布系统分享入口、4 个原生库的 APK/AAB 16 KiB ELF 对齐、APK 对齐及 Release lint 均通过。`release/android/d0e49515e133-3a6fc02fd0f8/` 的 `SHA256SUMS` 两项独立复核通过：APK `d0e49515e1330ce96252a37865e365d30e596073874b5aff3e32f50a2434282a`，AAB `3a6fc02fd0f81be6470c2882bf59f741c48e16ecf0945212e374dea712909270`。此前初版手机 22 组云专项通过；二次视觉截图查出同名任务难区分、分类未展示计数，改正后原生分类菜单已打开，但测试驱动的点击谓词无法操作系统菜单文字子节点，两次复测分别退出 1；平板未执行。现以仓库既有 `chooseVisibleReaderOption` 的原生触摸路径选择可见菜单项，保留筛选后选项标签、版本标识、任务字节及回执断言。上述最终 APK 与上次已构建生产 APK 的 SHA-256 完全一致，新的测试改动仅为触摸选择与结果断言。正在用 `--apk` 指定这份发布候选进行手机和平板实装复验，尚不能宣称最终用户界面、真实账号或实体签名验收通过。

### Android 一键同步阶段（14409f38，双设备实装通过）

- 原生 Android Views 功能：首页和书库单一同步入口，阅读器保留底层页面，清单全页导航及状态行只查看；同名版本以原件摘要前缀区分，点击云书直接排队验证下载并阅读。四类任务从实际待发 UUID、服务器回执、已落地位点和文件传输字节更新。独立账号与书库内备份授权持久化，默认阅读记录同步，授权后自动上传，云原件显式移除持久排除，用户私人笔记继续受保护。失败、离线待发、配额和冲突保留可见状态及重试入口。
- 候选 `release/android/d0e49515e133-3a6fc02fd0f8/` 的 APK/AAB 未签名摘要与上一节一致。运行 `python3 -B native/tests/verify_android_multilingual.py --apk release/android/d0e49515e133-3a6fc02fd0f8/SeaReader-Android-unsigned.apk --cloud-account-switch-only --device both --cloud-shelf-evidence-dir release/device-acceptance/android-one-button-sync-20261227-final` 退出 0，Android 15 手机、Android 14 平板分别安装由同一候选临时签名的副本，各自 22 组通过，共 44 组。两端测试证明确选版本一次 GET、原书完整性、书目/进度/书签实际回执、备份同意后才上传、取消云端原件后不自动恢复及不同账号/库隔离；系统菜单采用实际触摸选择，分类结果和字节断言通过。初轮失败后确切重新运行最终归档，而非刷新摘要。
- 最新两端 10 张实装截图 `android-one-button-sync-20261227-final/`。`phone-file-task.png`、`tablet-file-task.png` 显示选中的原书 `ea4dff42`、TXT、云端至设备、768 / 768 B、100%，且仅原书类别 1 / 1 完成；总体 4 / 4。`*-sync-queue.png` 显示同名另一版本 `95798671`、2 / 2 书目与真实的 3 / 3 总任务，同意原书授权前不会上传。Mac 视觉对照后，两端分别保持两列与四列统计，适配手机和宽平板，实际版本标识、分类计数和原书格式均可见。这组为隔离测试服务的原生安装验证，无真实账户登入或实体设备推断。
- 仍待关闭：当前 APK 的全页面、亮暗及 200% 字号、混合 RTL 回归、线上同一真实账号的最新候选原书/读记往返、签名/真机/AAB 分发与升级验证。全页面验收脚本已更新阅读器云同步入口，区分新清单和账户授权页，当前正在执行手机复验。听书范围未扩张。

### Android 全页回归与未登录状态视觉修正

上一候选 `d0e49515…` 的手机 `--shelf-layout-only` 实际退出 0，完整 22 张实装截图 `android-one-button-sync-parity-phone/`。标准字号及 200% 的三主题列数、收藏变更、列表/封面、系统文件导入取消、混合 RTL 全书名无障碍及首页、设置、书源、下载空态、阅读器、原生账户、目录、搜索、书签笔记、翻译、OCR 等页面取证成功。目检 `phone-home.png`、`phone-ink-dark-large.png` 及 macOS `visual-parity-20261227/macos/home-narrow.png`；主要原生控件尺寸、备用封面、阅读目标和云入口符合相同产品视觉语言，依据设备尺寸适配。`phone-reader-sync-queue-signed-out.png` 查出未登录时错误使用等待同步标题且展示空分类；当前 macOS `MacSyncQueueView` 明确使用「登录后查看同步清单」且未登录隐藏任务分类。已据此修正 Android 的三语标题与未登录分类显示，保留真实账户登录入口。新候选 `release/android/c51ee3afe6dd-be883a7602fe/` 发布构建 63 项、Lint、系统分享和 16 KiB 原生库对齐通过，APK `c51ee3afe6dd85311defc5b0fe976320d7e894d22797e7b8298bf2c760e1f1b6`、AAB `be883a7602fe6b9b281bc7ad71f977fe229f44fbb97e7d9aedc0e2689866d038` 的清单已独立核对。已用该 APK 启动双设备全页复测，旧候选 44 组同步证据仍归属 `d0e49515…`，新包不得直接继承通过标签。

### Windows 独立迁移交接定位（主控只读审核）

以已验收 macOS `d836fb2c`、Apple 原生阶段 `61384f68`、Android 原生阶段 `14409f38` 的产品行为为依据，Windows 专属实现仍由 Windows Codex 在自己的分支处理。当前 WPF 源码逐点定位如下，供独立阶段取证及主控复核使用：

| 页面 / 行为 | Windows 现有入口与差异 | 新版阶段的验收点 |
|---|---|---|
| 首页和全部书籍 | `native/SeaReader.Native/MainWindow.xaml` `LibraryCloudEntry`、`LibraryCloudPanel`、`LibraryCloudFilter`、`LibraryCloudActions`；`MainWindow.LibraryWorkflow.cs` `OnAccountSync` 仍打开 `CloudAccountWindow.ShowDialog()` | 主要同步入口触发一次后台同步并打开主窗口内同步清单；状态摘要点击只查看清单，取消书库上的云端筛选及重复读记同步入口；登录与细部账户管理由清单独立入口进入 |
| 续读/云书 | `MainWindow.CloudShelf.cs` `TransferLibraryOriginalAsync` 与 `MainWindow.Library.cs` 已有混排和版本识别，仍走旧的显式传输流程 | 云书点击直接加入匹配原件的下载任务，通过字节与 SHA 校验后自动打开；显示最新设备和可恢复原文位置；同名版本区分，失败/取消可重试，返回原书架或阅读页位置 |
| 阅读器 | `MainWindow.LibraryWorkflow.cs` `OnReaderAccountSync` 先保存位置和等待读记写入，随后旧账户弹窗 | 保留现有保存/刷新屏障，将目的地切换至独立清单；返回原文不销毁正在阅读的文档；活跃阅读远端定位继续保护 |
| 后台明细 | `CloudLibrarySync.cs` `SyncAsync`、`DrainAsync`、`ApplyRemoteAsync`，现有 journal 持久化 Pending `OpId` 与服务器 receipt；`CloudApiClient.cs` `UploadOriginalAsync` / `DownloadOriginalAsync` 支持原书流和验证 | 向 UI 暴露真实操作 ID、四类明细、待发/进行中/已完成/待处理、服务端回执和实际落地情况；确认保存后再显示完成，失败重试使用原 UUID；原书传输真实字节和摘要、独立上传/下载，不伪造聚合状态 |
| 账户备份/错误 | `CloudLibrarySync.cs` `JournalPath` 已按账号哈希在 `store.DataDirectory` 内区分 journal；`MainWindow.CloudShelf.cs` 旧自动读记偏好 `cloud-automatic-reading-sync` | 新增当前账号、书库内原书备份授权及显式移除排除；未授权只同步读记，授权后自动备份本机可读原书；处理离线、账号切换、配额、缺失或损坏原件、触发重复及已有进度/书签冲突；保留私有页笔记 |
| 视觉与验收 | `MainWindow.xaml` 现有主题资源和原生响应式 WPF 布局；CI 301 旧证据已核查 | 根据 Mac 宽窄窗口、Apple/Android 适配截图与最新原型生成当前 Windows 实际窗口证据；至少清单概览、四类、0/0 未登录、同名版本、文件 100%、错误/冲突、阅读器返回及全页面对照；核对中文英文日文界面、韩文及 RTL 正文、亮暗、DPI/大字号与窗口缩放。必须在最新原生 Windows 候选完成构建、回归与线上账号接力并记录包 SHA、分支提交、实际系统、测试日志与未执行项目。 |

本段是独立端的定位及验收交接，没有修改 Windows 专属代码或历史。新同步清单完成后，请 Windows 端推送独立阶段并给出 GitHub CI/本机日志和候选 ZIP 摘要，主控依据相同基线审核后再合并。

### Android 最终全页面复验及未登录视觉修正（cddfdcfe）

最新 `c51ee3afe6dd85311defc5b0fe976320d7e894d22797e7b8298bf2c760e1f1b6` APK 对应阶段 `cddfdcfe`。`python3 -B native/tests/verify_android_multilingual.py --apk release/android/c51ee3afe6dd-be883a7602fe/SeaReader-Android-unsigned.apk --device both --shelf-layout-only --shelf-evidence-dir release/device-acceptance/android-one-button-sync-parity-final` 实际退出 0，手机 API 35 与平板 API 34 同一候选先后实装。`PARITY PAGE EVIDENCE PASS` 两端、三主题标准/200% 六组布局每端、收藏与列表/封面/系统导入取消、混合 RTL 书名完整可访问、平板 1700px 缩窄及侧栏菜单通过。保留两端各 22 张实际原生页面证据（共 44 张）；目检 `*-reader-sync-queue-signed-out.png`，明确提示 Sign in to view sync tasks、未登录不再显示分类及空任务，保留账号登录按钮；与 macOS 同状态一致。手机两列/平板四列统计，仍保留全页清单。旧候选 `android-one-button-sync-parity-phone/phone-reader-sync-queue-signed-out.png` 作为修复前代表证据保留，其余旧版手机截图由最新全页取证替代后清理。最新候选已通过 APK/AAB 哈希与全页验证；新增 200% 深色混合 RTL 的真实任务清单及云专项正在实装复验，仍待同一真实账号、实际签名真机与发布门槛。


### Android 深色、大字号和混合语言任务清单最终复验（149bb4e3）

- 上一候选在手机 200% 字号深色主题下通过云专项断言，但实际 `phone-large-catalog.png` 出现阿拉伯文与八位版本摘要交错；平板在异步刷新期间点按失效，Instrumentation 退出 1。保留原始异常截图 `release/device-acceptance/android-one-button-sync-accessibility-final/phone-large-catalog.png`，其余六张手机中间截图由下轮实装截图替代。修正标题和版本标识双向文本隔离，平板入口复验等候真实目录刷新结束后再以无障碍动作点击，仍验证实际任务、筛选及回执。
- 最新候选目录 `release/android/0ddb84efadfb-4a57a2e52f24/`。APK SHA-256 `0ddb84efadfb11f0e3f5650f7ecc301dc8765abf0fa611bb9e1d811539c01f12`；AAB SHA-256 `4a57a2e52f24993d803e45436ae8b67e89562f1c49ebabb52734c97245924750`。`python3 -B native/android/check.py --package-release` 成功，63 项构建任务执行，Release lint、系统分享入口、APK/AAB 四个原生库 16 KiB ELF 对齐及独立 SHA-256 复核均通过。
- `python3 -B native/tests/verify_android_multilingual.py --apk release/android/0ddb84efadfb-4a57a2e52f24/SeaReader-Android-unsigned.apk --device both --cloud-account-switch-only --cloud-shelf-evidence-dir release/device-acceptance/android-one-button-sync-bidi-final` 退出 0；手机 Android 15、平板 Android 14 顺序实装同一 APK 的临时签名副本，各 22 组云专项通过。实际原生界面验证包含目录读取、同名书籍区分、原书实际下载/打开、字节总量、冲突/故障/账号隔离、读取位置与逐项书签回执。最大字号新增测试以合成账号、混合中英日韩及阿拉伯文同名双版本验证两条实际书目任务和读取位置，清单筛选、读记授权及没有误发原书请求或读记写入均断言通过。
- `release/device-acceptance/android-one-button-sync-bidi-final/` 两端各 7 张原生截图。目检手机和平板 `large-catalog`、`large-queue` 中版本摘要 `478bb0e6`、`c46193ee` 不再与阿拉伯词交错，原书与读记状态仍可滚动查看。手机端先成功后退出，平板独立复验亦成功，未同时运行模拟器。平板 200% 采用纵向度量布局以保证文本完整。
- 最新 APK 变更局限同步清单的混排文字；上一候选的全页面截图（44 张）仍按其实际 SHA 标记。当前候选真实线上同账号、实体签名及最新全文冷恢复等回归仍需完成，以上为安装候选在原生模拟器及隔离服务场景的证据。


### Apple 原生同步清单、最大字号入口及明细本地化复验

- 对照 macOS 未登录清单，将 iOS 原先直接进入账户表单的路径改为独立同步清单，显示 0 项完成、登录提示及 WorkOS 登录、取消、重开浏览器和恢复登录等操作，账户设置仍独立可达。新增逐页验收断言，当前 Release 全页面复验尚待执行。原书任务明确显示上传或下载方向，同行版本标识按实际摘要区分，并以双向文本隔离保护中英日韩及阿拉伯文混排。
- 首次英文 iPad 截图实际发现书目字段仍显示中文“书名”，且仅作者变更的回执缺少实际作者前后值；已修复双向同步明细字段本地化、作者新增/变更/清空与混排值隔离。增加作者独立变更单元回归，待独立 XCTest 执行。最大 Dynamic Type 初轮手机未显示主页同步按钮（系统工具栏溢出），随后将主操作放在独立固定原生行，各按钮保持至少 44pt 触控目标。中间测试因菜单包装节点的 `isHittable` 判定及系统菜单退出动画失败，修订后直接经实际点击、选择跟随系统、等待菜单关闭，再点击同步。未改变实际任务与服务端断言。
- `python3 -B native/tests/verify_apple_workos.py --integrated-shelf --integrated-device both --integrated-appearance both --integrated-large-text --integrated-evidence-dir release/device-acceptance/ios-one-button-sync-20261227-accessibility-final` 实际退出 0。iOS 18.1 iPhone SE 及 iPad Pro 11-inch (M4) 分别运行亮色、暗色和最大无障碍字号深色（共六次，模拟器顺序运行）。四次标准字号均通过同名版本、书目实际 Title/Author 明细、阅读数据及书签、读记授权、单个原书真实字节下载与打开、服务器 GET 及无额外写入断言。两次最大字号通过主页直接同步、外观菜单、读记授权及实际分类筛选、混合 RTL 版本摘要，服务端无误下载或写入。保留 22 张原生截图，iPad 亮暗及最大字号、手机亮暗均已目检。隔离服务实装用于原生行为检验，真实 WorkOS 同账号待最终 Release 复验。
- 最大字号手机前一轮截图 `iphone-se-large-dark-large-overview.png` 与 `iphone-se-large-dark-large-catalog.png` 发现 100% 及 Completed 在并列标题中断行。已进一步把紧凑窗口最大字号概览、分类标题改为纵向排列，并新增分类标题实拍。该局部视觉修订正以独立 `--integrated-large-text-only` 在两端复验，暂未标记最后视觉通过。修订范围为紧凑窗口的无障碍字号布局；最终 Release 候选、全页面与真实账户仍需复验。

- 最后紧凑窗口最大字号纵向修订完成：第一次专项手机测试本身成功，新增分类标题附件与旧截图名称前缀相同，附件导出退出 1。调整附件名精确匹配后，`python3 -B native/tests/verify_apple_workos.py --integrated-shelf --integrated-device both --integrated-large-text-only --integrated-evidence-dir release/device-acceptance/ios-sync-queue-large-layout-final` 退出 0。iPhone SE 和 iPad Pro 在 iOS 18.1 各自完成最大字号读记授权、分类及混排版本回归，未提交原书或额外写入。最终共导出 8 张截图；iPad `large-catalog-header` 与 `large-catalog` 字节级相同（SHA-256 `d9928ed3ac1bbe64a5ef3ac41a54bb44b6a2e7ee6ef3d1389c50ce322fbd1a07`），两步骤共同引用 `ipad-large-dark-large-catalog-header.png`，保留其余 7 张。实际目检 `iphone-se-large-dark-large-overview.png` 的 100% 在同一行、Completed 完整，`iphone-se-large-dark-large-catalog-header.png` 分类名与 2/2 完成数纵向排布清晰；iPad 保持宽窗并列且中英日韩、RTL 标题和版本摘要清晰。前一轮 22 张原生截图保留常规字号 16 张及手机前后对照 2 张，其余 4 张已由最新取证替代。下一阶段为云同步单测、Release 全页面回归、真实账户及最终签名交接。

- Apple 阶段代码 `c4ee9d17`：以独立临时 iPhone SE 第三代（iOS 18.1）运行 `native/ios/check.sh -destination "platform=iOS Simulator,id=E0287568-2E6A-4878-AD91-F09E0AF0038F" -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- -quiet`，实际退出 0，Xcode 记录测试阶段 202.880 秒，测试类源码定义 45 项（包括新增云端作者独立修改及清空回归；`-quiet` 未输出逐项计数）。隔离模拟器及临时工程清理。实际线上账号补验与 Release 全页面回归继续执行。

- 真实账号 Release 覆盖安装尝试：持续 QA iPhone SE `SeaReader Release Verification`（iOS 18.1，原有书库与设备数据保留）成功实装 `c4ee9d17` 源码的 Release 可执行文件，安装摘要 `efa7e5bbade736dca8945c16929988048def38595e9ea7c46ff919da1cf1c12b`。从实际设置进入账户页，显示 WorkOS 登录或注册，未恢复原授权账号；30 秒身份断言守卫返回 `APPLE_EXISTING_ACCOUNT_AUTH_REQUIRED`，进程退出 1。指定合成样书的原书下载及读记操作都未执行。本次未收到真实在线同步通过证据，已通知用户方便时重新授权 `dailyonetools@outlook.com`，会话开启前暂时关闭该模拟器，顺序推进 Release 全页面、多语言及其余本机验收。

- Apple `c4ee9d17` Release 全页面实装对照：`python3 -B native/tests/verify_apple_parity_pages.py --device both --reading --evidence-dir release/device-acceptance/ios-one-button-sync-parity-final` 的逐页阶段已实际完成。iPhone SE 与 iPad Pro 11-inch (M4) iOS 18.1 分别安装同一 Release 可执行文件 SHA-256 `81141c475a6684a846373ae65a386b1ff3d1d17e94903dd945bec4566528ca5e`、三个实际 SHA 匹配的合成样书，逐页 XCTest 每端 1 项、0 失败，共导出 32 张原生截图。新增的 `reader-sync-queue`（未登录 0/0、明确提示、WorkOS 登录、无空筛选）及 `reader-cloud-account`（实际账户页）两端已人工核对，返回后继续目录、搜索、书签、笔记、翻译和 OCR 等操作；主界面符合小屏及平板原生适配。此轮六语言正文及冷恢复阶段仍在执行。真实账号守卫及合成样书读回工具已独立提交 `dd67d7f0`（安装与身份失败守卫已实测，线上读回成功路径仍待授权）。

- Apple 最新设备交接包：`bash native/ios/build-ios.sh` 退出 0，以 `c4ee9d17` 应用源码构建 iOS 0.1.0（1）未签名 IPA `release/ios/SeaReader-unsigned.ipa`（SHA-256 `f43aabc8278f43ff448602daca126155a629091954770c8e64345b2b3b6d0d53`）、应用 ZIP `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip`（SHA-256 `725909cb65f3a724d4ad6e66b7d1f9ccf4a81ac500836c88b779bb5eb02c82c7`）。两个 Release 设备目标的 App Group 一致，主应用 `com.matthewdailytools.seareader` 与分享扩展 `com.matthewdailytools.seareader.share` 皆 arm64、最低 iOS 18.0；校验 10 种文档类型、iPhone/iPad 三种界面语言及 IPA/ZIP 20 个匹配应用文件。归档及 SHA 独立核对通过。实体 Apple 设备安装仍需实际签名和相应描述文件。

- Latest Apple Release 六语言阅读阶段：上述同一 SHA `81141c475a6684a846373ae65a386b1ff3d1d17e94903dd945bec4566528ca5e` 的 iPhone SE 实际通过全部 12 本 TXT/EPUB（简体中文、英语、韩语、繁体 Big5、日文竖排、阿拉伯 RTL），12/12 原书摘要、章节导航、末页及冷启动恢复全部通过，证据 `release/device-acceptance/ios-one-button-sync-parity-final/multilingual/iphone-se-ios-18-1/` 24 张开篇/恢复截图，已目检日文竖排和阿拉伯 RTL 末页。iPad 原书 12 份完整导入、安装摘要与 iPhone 一致，首本简体中文完成章节导航；但 XCTest 连续 6 次每次约 60 秒记录 `App animations complete notification not received`，实际原生窗口返回原文位置正常。为修复验收环境，主动 SIGINT 本轮 Xcode 测试（Xcode 显示 interrupted，退出非零），关闭并清理该隔离设备、保留 iPhone 全部通过证据和 iPad 一张原文截图及等待日志 `release/device-acceptance/ios-ipad-reading-animation-diagnostic/`。以全新 iPad 模拟器重新执行仓库 `verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --reading-only`，完整 12 本原样断言，正在复验；不能将首次中断认定为 iPad 全文通过。


### iPad Release 多语言阅读独立复验通过（2026-12-28）

全新 iPad Pro 11 英寸（M4）、iOS 18.1 模拟器以 `verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --reading-only` 原样复验，退出 0。实际安装 Release 主程序 SHA-256 `164293c1d85e51410c4b2d324e7517179166e5cd7413df5d5cc00d204df692e9`，12 本 TXT/EPUB 原件摘要一致，12/12 阅读会话通过首末页、章节跳转和冷启动位置恢复。保留 `release/device-acceptance/ios-ipad-reading-retry-final/ipad-ios-18-1/` 的 24 张原生截图；目检日文 EPUB 竖排、双页 RTL 阿拉伯文以及页码和恢复位置。此前 XCTest 动画等待中断的诊断记录仍保留，新隔离设备未复现；iPhone 与 iPad 分别完成各 12/12，未同时启动移动模拟器。真实线上账号重新授权、正式签名与实体设备仍待验。


### Android 最新 APK 全文阅读回归（2026-12-28，手机阶段）

当前 `0ddb84efadfb11f0e3f5650f7ecc301dc8765abf0fa611bb9e1d811539c01f12` APK 实际安装 Android 15 手机首次运行 `--cold-only` 时，系统窗口显示 `System UI isn't responding`，在首本文件导入前退出 1。复用仓库已有 API 35 启动稳定检查与完整安装路径，原阅读和冷恢复断言不变。第二轮手机 12/12 `COLD PASS`（中、英、韩、繁体 Big5、日文竖排、阿拉伯文 RTL 的 TXT/EPUB），包含实际 Files 导入、原书与末页位置冷恢复；其中暂时出现 UIAutomation 空根节点，轮询后成功。手机退出后继续在 Android 14 平板实装，完整命令及截图待平板结果一并登记。真实线上及签名真机状态保持待验。


### Android 最新 APK 多语言全文阅读双设备通过

`verify_android_multilingual.py --apk release/android/0ddb84efadfb-4a57a2e52f24/SeaReader-Android-unsigned.apk --device both --cold-only` 在阶段 `61004410` 的稳定性调整后完整退出 0。手机 Android 15、平板 Android 14 各 12/12，合计 24 次实际原生阅读冷启动恢复；保留 `release/device-acceptance/android-current-multilingual-final/` 的 48 张开启/恢复截图。实际目检平板日文竖排末页及阿拉伯文双页、手机阿拉伯文恢复页，末页标记可见，页码和原书章节正常。平板轮询期间亦有 UIAutomation 空根节点，最终自动恢复并通过所有原断言。候选 APK 摘要与本阶段之前的云专项一致，未变更产品源码。正式签名真机、最新真实 WorkOS 往返仍独立待验。


### Android 当前候选 OCR 双设备实装复验

`verify_android_multilingual.py --apk release/android/0ddb84efadfb-4a57a2e52f24/SeaReader-Android-unsigned.apk --device both --image-ocr-files-only` 退出 0，实际手机 Android 15、平板 Android 14 先后实装同一 APK，测试包构建 43 项执行成功。两端均验证从系统 Files 选图，空白和损坏图片分别显示错误、禁止复制，正常图像实际 OCR 和前台剪贴板读回一致。UIAutomation 期间有暂时空根节点警告，重试后通过全部断言。候选 APK SHA-256 `0ddb84efadfb11f0e3f5650f7ecc301dc8765abf0fa611bb9e1d811539c01f12`，临时签名后的 payload 和 16 KiB ZIP 对齐通过。此为原生模拟器端到端验证，实体摄像头等真机项目仍待验。


### Android 最终候选翻译双设备实装复验

`verify_android_multilingual.py --apk release/android/0ddb84efadfb-4a57a2e52f24/SeaReader-Android-unsigned.apk --device both --translation-only` 退出 0。Android 15 手机、Android 14 平板各 5 阶段，合计 10 个 PASS（未缓存、实际中文模型下载、日文模型下载、断网中文/日文模型缓存）。两端在 `No active default network` 后完成缓存翻译断言。当前候选原 APK SHA-256、临时签名 payload 和 16 KiB ZIP 对齐仍验证通过；测试包 43 项构建成功。此次为原生模拟器实际下载模型及真实离线翻译输出验证。正式签名、实体设备及最新真实账号云同步仍待验。


## 当前候选验收汇总（2026-12-28）

此表以当日实际复核的归档和各自验收阶段为准。产品基线为 macOS `c9fc8dc5`（一键同步、真实归档历史及任务回执对账），听书保持冻结。

| 平台 | 功能与 UI 已完成 | 原生系统/模拟器实际验证 | 自动化或隔离验证 | 剩余差异与发布阻塞 |
|---|---|---|---|---|
| macOS | 一键同步、独立四类清单、实际后台任务、原书、进度、书签、账户内备份授权、冲突历史与竞争归档回执对账 | 最新修复 DMG 两个独立书库同真实账号双向原书、进度及新增/删除书签通过，12 个后台操作 ID 与清单一致；实际冲突历史可见，Mac 分别与 iPhone、Android 的真实双向原书及读记接力通过 | 最新源码完整冒烟通过，竞争回执准确完成 | 特定同一候选的竞争归档回执线上专项三次未复现；正式 Developer ID 签名和公证 |
| iOS/iPadOS | 首页/书架、继续阅读、书源/导入、工具、目录、搜索、标注、设定、单同步入口、原书自动打开、独立清单与回执、冲突历史；书库主题及按钮对比度统一、手机/平板适配及最大字号 | `ab4f0d4d` Release 手机/平板逐页通过（32 张截图）及六组隔离云专项通过（30 张独立截图）；此前同一阅读引擎源码手机/平板各 12 本阅读冷恢复通过（48 张）；最新 iPhone 真实账号已完成 Mac→iPhone 原书和读记回写、iPhone→Mac 新原书上传及读记读回；三种设备照片 OCR、取消后保留结果及剪贴板通过，重复打开 Files 选择空白图仍未通过 | 最新源码 `MobileCloudSyncTests`、`MobileExchangeTests`、`MobileLibraryTests` 同轮退出 0；实际隔离服务下载、分类、历史读取及任务回执验证；最新设备 IPA/ZIP 结构与哈希交接通过 | iPad 真机真实账号验收；Android→Apple 最新完整原生文件交换、重复 Files 图片 OCR、Apple 系统翻译真实输出、正式签名、实体 iPhone/iPad、VoiceOver/分屏及实机升级待验 |
| Android | 同上范围，单同步入口、独立任务分类、实际云书原件下载、账号/库隔离、混排摘要、冲突历史与验证回执对账 | 当前 APK 手机/平板分别 12 本全文冷恢复、48 张截图，当前 OCR 和翻译双设备实装通过；当前 APK 手机/平板逐页 44 张及云清单和历史 18 张独立截图，200% 暗色及中英日韩 RTL 书名实测；最新 APK 同真实账号 Mac↔Android 原书、阅读进度、书签新增/删除及清单任务实际闭环通过 | 当前 APK/AAB 63 项发布构建、Lint、16 KiB 检查；最终实装手机/平板各 23 条隔离云专项 PASS；包交接摘要一致 | 正式 Android 分发签名、AAB 升级、实体设备/TalkBack；模拟器偶发系统 UI 无响应需实体复查 |
| Windows | 旧独立实施及原生回归具备证据 | 独立 Windows 11 本机旧候选 18 项；Windows CI 301 原生 37 项 | 主控已审计 CI 301 实际日志及工件哈希 | 远端 `4bf4b6ba` 尚无当前一键同步 WPF 阶段、真实账号及最新候选，待独立 Windows Codex 提交与审核；未合并 |

### 当前候选归档复核

| 文件 | SHA-256 |
|---|---|
| [macOS DMG](release/macos/SeaReader-macOS.dmg) | `6e7bff84c1ed99494a5a292f5ffc71c5f99eef108d8070430e3820477ab6a205` |
| [iOS IPA](release/ios/SeaReader-unsigned.ipa) | `3a3646e4b781b6fd685b17516f835f823bf90da6f9dd6514b912a1dd25143227` |
| [iOS 应用 ZIP](release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip) | `9a22f5156d1d4c9274cf3846cca4d4a636c4f3a40954fe56415ee5e84cad5207` |
| [Android APK](release/android/cdd3cdfdf9d1-ec17b3a9f030/SeaReader-Android-unsigned.apk) | `cdd3cdfdf9d18dd3d4c291ca6cd5c503ab121ed8d6eb7133943075feca3e0186` |
| [Android AAB](release/android/cdd3cdfdf9d1-ec17b3a9f030/SeaReader-Android-unsigned.aab) | `ec17b3a9f030b2aa07e952ef0b71220d6c985227901c49c93cbc4f70b3a2b818` |

以上五份归档均于 12 月 28 日重新核对，移动端包交接验证退出 0。Windows 独立候选 CI 301 采用前文已审计的哈希及工件 ID。当前 Staging 已部署冲突历史协议，Mac、Apple、Android 已实现相应功能；Windows 独立阶段待提交。历史通过记录按原包保留；最新 Mac 修复版真实双向和任务 ID 对账、最新 iPhone 及 Android 双向真实账号接力已实际通过，特定竞争归档回执线上专项仍待复现。

### 当前逐页差异状态（以 macOS `c9fc8dc5` 为基线）

| 页面 / 功能 | iOS/iPadOS 当前功能与实装证据 | Android 当前功能与实装证据 | Windows 当前待核对 |
|---|---|---|---|
| 首页/全部书籍 | 书架、云摘要、同名版本、本机/云书混排及主题已实现；最新 Release 手机/平板逐页验证，云书实际下载专项通过 | 最终 APK 手机/平板暖纸、清透、墨色、封面/列表、收藏、同名及 RTL 标题实装通过 | 旧 WPF 原生书架证据可用；最新云摘要、同名单一列表及不同窗口宽度待独立提交复验 |
| 继续阅读 | 统一位置、进度与云入口；最新逐页继续阅读卡和先前同阅读引擎 24 次冷恢复证据可用 | 最新 APK 24 次六语种末页与冷恢复通过，原生首页及双页适配实际截图 | 旧原生继续阅读与本机/云端书籍分组仍需按当前 Mac 统一投影复验 |
| 书源/导入 | 原生书源、导入、下载空态实装可达，合成原件摘要匹配；系统 Files 重复选择及真实设备分享待补验 | 当前 APK 书源、下载空态、系统导入取消、正文导入摘要及离线内容实装；实体设备文件交互仍待验 | 当前设计中的书源负向状态、导入与失败/取消恢复需以最新安装包复验 |
| 阅读器工具栏 | 原生紧凑工具、平板阅读、书签与同步入口；当前 Release 实装进入同步清单及账户并返回 | 最终 APK 手机/平板原生工具、云清单进入、阅读与宽窄布局实装 | 旧窗口工具、滚轮/DPI/触控有证据；当前一键同步入口及保留阅读位置的返回待复验 |
| 目录、搜索、翻译、OCR | 目录/搜索/两种翻译状态/图片 OCR 界面已逐页实装；照片识别与剪贴板有实际证据；文件 OCR 重复选图和 Apple 系统翻译实际输出待真实环境验收 | 当前 APK 目录/搜索实装，手机/平板 OCR 空白/损坏/正常、剪贴板及实际翻译模型和断网缓存全部通过 | 最新界面、OCR/翻译输出及缺模型状态需由 Windows 最新候选复验 |
| 书签、标注、页笔记 | 原生书签/标注入口、冲突历史和私有笔记保护有实现；旧完整交换与最新部分原生交换证据分别登记，最新系统 Files 完整接力仍待补验 | 最终 APK 实际 EPUB 系统交换，重复合并、页笔记保护、冲突取消、位置恢复通过；真实同步往返仍待验 | 旧 Windows 四格式交换证据可用；当前候选的书签/历史以及跨端最终接力待验 |
| 设置、外观、语言 | 同一纸色主题、独立阅读外观及原生设置已实现；最新逐页与六组亮暗/大字云专项通过，先前同引擎六语正文通过；实体分屏、VoiceOver、升级待验 | 最终 APK 三主题、200% 字号、缩窄平板、六语正文与 RTL 混排通过；系统状态栏个别裁切需实体复查 | 旧 Windows DPI、宽窄、深色与 RTL 证据可用；当前 WPF 最新实际窗口对齐仍待验 |
| 云账户、同步、冲突 | 一键入口、非弹窗四类清单、回执、历史、账号和备份授权；最新隔离服务任务及实际原书匹配通过；最新 iPhone 同真实账号、双向原书/进度/书签已实际通过 | 当前 APK 同范围实现及手机/平板 23 项隔离云专项通过；最新 APK 与 Mac 同真实账号双向原书、位置、新增/删除书签及清单对账通过 | 独立分支仍缺本轮一键清单、回执、历史及真实账号证据 |
| 空、错误、加载 | 逐页空态、未登录清单、翻译不可用实装；最新云 XCTest 复验错误、历史、加载与回执，重复系统文件选择仍待补验 | 最终 APK 空态、未登录清单、OCR 错误及离线翻译状态实装，前文云专项负向验证通过 | 旧状态页证据保留；当前清单 0/0、失败/冲突、加载与重试待最新安装验收 |

Apple、Android 已按 Mac 当前设计完成已登记的本机产品实现与视觉修订，并保留原生导航差异；完整线上最终接力、实体设备与 Windows 当前版本证据仍未关闭。分项的历史证据继续按对应源码、归档和执行条件归属。

### 需用户或独立 Windows 端协作

- macOS、iPhone 与 Android 最新候选的指定账号均已授权，分别完成 Mac↔iPhone、Mac↔Android 原书及读记闭环，Android 实际清单完成、新增/删除及回执一致。线上测试只使用合成样书；iPad 实体设备与 Windows 最新候选仍待独立验收。
- 本机 `security find-identity -v -p codesigning` 实际 0 个有效签名身份，`xcrun devicectl list devices` 无连接设备并报告 CoreDevice provider 未找到。需要 Apple 签名身份及实体 iPhone/iPad，Android 正式签名及实体设备。
- Windows Codex 提交当前 Mac 一键同步版本的 WPF 修复、候选哈希与本机证据。主控在远端更新后审核差异和结果，再决定正常合并。


### Apple 文件 OCR 专项环境诊断（2026-12-28）

当前产品源码 Release 的 `verify_apple_ocr_files.py` 在 iOS 18.1 iPhone 16 Pro 的缩略图点按验收变体两次实际完成正常图片识别、空白/损坏图错误及独立剪贴板回读 `SILVER LIGHTHOUSE`。iPhone SE 不同 File Picker 布局多轮在实际选择前失败；一次点按落在系统共享标签，一次停留在「我的 iPhone」位置导航。调整点按、滚动及隔离图片目录后，仍有文件选择器未关闭的间歇失败，未得到全部通过结果。保留 `release/device-acceptance/ios-ocr-files-picker-diagnostic/` 记录及各轮失败日志，恢复未被完整验证的临时交互更改；产品源码及候选归档未变。新增验收脚本可选 `--failure-evidence-dir` 已实际导出多轮失败附件及日志，退出仍为 1。iPad 当前源码独立实装 `--device ipad` 也在 `Files did not select QA-OCR-Text` 退出 1，未到识别步骤；小屏及平板 Files 选择器专项仍待稳定环境或实体系统重验。实际 iPhone 16 Pro 两轮通过结果保留。


### 最新 Android → Apple 原生阅读数据接力通过（2026-12-28）

按跨端功能验收中的 `verify_android_multilingual.py --device phone --epub-system-exchange-only --apk <当前 APK> --epub-exchange-output <scratch JSON>` → `verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --epub-exchange-only --epub-exchange-input <scratch JSON>` 同一临时目录串行复验，完整退出 0。Android 15 手机实际安装 APK `0ddb84efadfb11f0e3f5650f7ecc301dc8765abf0fa611bb9e1d811539c01f12`；验证纯文本与二进制类型 JSON 的系统导入、取消、截断/超限拒绝、重复合并不覆盖本机读记、冷重开页 7 偏移 339、连续阅读偏好及冲突计数保护。实际系统导出 Windows v1 JSON SHA-256 `3fc766d1a9a6f02902584695621c1a9613d97b28bd034eee4ce8ea5a448c69b6`。iPhone 16 Pro iOS 18.1 实装 Release 可执行文件 `f1a21cfd76a3bdf61727ef10910d06e394fc02bc206572267fca8b71e3a1a683`，同一原书校验通过；真实系统文件导入、合并/重复合并、冷重开，第一条页笔记和一个书签保留，实际重新导出的 Windows v1 JSON 保存 EPUB 连续滚动偏好、Android 阅读位置和书签所在原文章节。实际冲突预览见 `release/device-acceptance/mobile-current-epub-exchange-final/iphone-conflict-preview.png`（匹配 1 本、无法定位 0 条、跳过冲突笔记 1 条、本机数据不被覆盖）。两端模拟器严格串行并已关闭，交换的合成 JSON 与测试构建按临时目录规则清理；本次是本地文件原生实装跨端验收，线上 WorkOS 最新候选仍独立待验。


### Apple 当前源码系统照片 OCR 三设备通过（2026-12-28）

`verify_apple_ocr_files.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --photos-only` 完整退出 0。iPhone 16 Pro、iPhone SE 第三代、iPad Pro 11 英寸（M4）分别安装当前源码 Release，以实际系统照片选择 5000×3000 JPEG，识别 `SILVER LIGHTHOUSE`；打开系统 Files 后取消，实际剪贴板仍读回一致。三端数据容器扫描均无与源照片逐字节一致的副本。测试依次运行并清理隔离模拟器，原始识别、复制与取消断言全部通过。此前小屏/iPad 系统 Files 直接选图的间歇失败仍登记为待稳定系统或实体设备补验，不能用照片入口的通过替代该路径。


### 共享协议进度冲突历史第一阶段

本地 Worker 新增 `0005_conflict_history.sql`、`progress.archive` 和按书查询冲突历史的接口。现有 `progress.resolve` 在同一事务中保存原已接受位置及所有候选；新客户端可要求保留已接受位置、归档候选，旧客户端继续使用原同步快照和增量。历史保存失败时整个事务回滚，稳定操作 ID 重试不重复归档；其他设备可读取历史，并使用新 `progress.set` 恢复历史位置。云书删除和账号删除清理对应历史，账号导出包含历史。

`scripts/with-scratch.sh node website/workflow.mjs check` 两次完整退出 0，含五份本地 D1 迁移、全部 Worker 单元测试、HTTP 冒烟与部署 dry-run。新增测试覆盖新候选导致拒绝归档、强制历史写入失败后的事务回滚、重试、跨设备历史读取及恢复、账号隔离和删除。当前仅本地共享协议阶段，线上迁移、书签冲突历史及各端历史 UI 尚待实现与验证。现有真实账号与移动候选仍使用此前已验收服务及包。


### 共享书签冲突历史补齐

本地共享 Worker 在同一事务中保存书签的晚到改名、删除冲突历史，保持原有 `record_deleted`、`stale_revision` 回执。已删除的稳定 ID 不会恢复，历史书签可显式以新 ID 新建。`conflict-history` 查询以 `kind` 区分进度和书签；来源设备及原始基础版本保留，账号隔离和账本原有安全保护继续生效。`scripts/with-scratch.sh node website/workflow.mjs check` 完整退出 0，覆盖删除后旧改名、重复重试、以新 ID 恢复、较新改名优先于迟到删除、他账号读空及原回归。当前共享协议已在隔离环境通过，四端历史入口和线上迁移仍待验收。


### macOS 原生同步历史阶段

Mac 账户云端书架与本机书籍详情加入「同步历史」，逐条显示已接受位置、候选位置、来源设备、归档时间、书签删除/改名版本，并提供显式恢复位置和新书签操作。读取接口由 Apple 共用 `SeaReaderCloudClient` 提供，校验书目、分页、账号会话与响应结构。同步器实际读取新服务能力后，使用当前已接受位置修订、候选总数及恢复世代执行 `progress.archive`，待发操作先落盘再提交；历史接口不存在或读取失败时保留既有冲突候选。归档后继续现有读中位置保护流程。显式历史恢复作为新操作持久化提交，书签恢复使用新 ID。

`native/macos/Tests/smoke.sh` 完整退出 0，新增测试实际通过旧服务保留候选、新服务自动归档、历史原位置保留、显式恢复及历史复读。另在隔离 Scratch 中使用正常 Xcode Release 工程构建 arm64 与 x86_64，退出 0 并通过 `lipo -verify_arch`。首轮编译期间修改 UI 文件导致编译器退出 1，独立重新完整构建通过。中英日新增历史入口字符串已加入。Mac 历史界面实际安装截图与线上 Worker 迁移及真实账号回读仍待后续阶段，原已验收 DMG 保留对应源码身份。iOS/Android 的原生历史 UI 与自动归档尚待接入。

### iOS/iPadOS 同步历史实现阶段

云书架和本机书籍详情提供原生 SwiftUI 同步历史入口，读取归档的已接受位置、候选位置、设备及书签版本，可显式恢复位置或以新 ID 恢复书签。新服务能力确认后自动归档进度冲突；旧服务保留原冲突处理。归档及恢复沿用持久化待发操作和同步清单。新增中英日界面字符串。

使用隔离 iPhone SE 第三代（iOS 18.1）执行 `native/ios/check.sh -destination 'platform=iOS Simulator,id=<本次设备>' -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests -quiet`，退出 0。新增测试覆盖旧服务保留候选、新服务自动归档、历史原位置及候选、恢复后云端回读和历史保留。此次为模拟器 XCTest，历史页面手机/平板实际截图及线上新服务验收仍待执行。临时模拟器已由验收脚本删除。

### macOS 冲突历史候选打包及实际安装

`native/macos/build-macos.sh package` 退出 0，生成通用 `release/macos/SeaReader-macOS.dmg`，SHA-256 `8784ae3abc38c137ad0bb5cd04489c1acf8a80ad7a5f8df87ff6999f53315bc2`。从只读挂载的 DMG 复制 A/B 两份独立实际应用，分别执行 `codesign --verify --deep --strict` 成功，主程序 SHA-256 均为 `82edd3a1235de8b066f19e05ee619aefd2a3d139082c0797e77d3609cd6d412d`。A 在独立书库启动，原生首页及非弹窗同步清单均已打开。新增签名触发系统钥匙串授权，实际窗口显示请求读取 `com.matthewdailytools.seareader.cloud.staging.v1` 且等待系统密码；此时清单仍为登录后查看，尚未获得真实账号会话。待用户在系统窗口授权后继续 A/B 原件、进度、书签及后台清单复验。上一修复版 `d836fb2c` 的真实账号双向和对账结果仍对应 `b2a698c7` 的验收记录及原包摘要。新增冲突历史服务尚未线上部署。

### Staging 共享冲突历史部署

使用仓库固定 Wrangler 4.172.0 的现有 OAuth 登录确认目标为 `seareader-sync-staging`，且该 D1 仅剩 `0005_conflict_history.sql`。部署前活动 Worker 版本 `4d24b681-e8a1-4d2a-a89d-b2b6329fab8f`（部署 `edeff70d-bf5e-456c-ba86-4f571804e136`）为 100% 流量，可用于回退。`scripts/with-scratch.sh node website/workflow.mjs deploy-staging --reuse-secrets` 退出 0，远端仅新增历史表迁移成功，复用既有认证绑定；新 Worker 版本 `e7cd890e-e03b-4dcc-962f-251f80fb27f9`、部署 `10adff13-c766-4280-b03e-b5fc645cf924`，再次使用远端 CLI 读取确认 100% 流量、无待应用迁移。域名及 Cron 保持项目配置。

部署后实际 HTTPS 请求：首页及账户页均 HTTP 200，认证可用性确认开放注册且 WorkOS 可用；未登录 `/me`、`/sync/snapshot`、`/sync/conflict-history` 均 HTTP 401 `unauthenticated`。这些为线上基础检查，真实账户鉴权、原书/读记和历史归档还需使用各端实装候选完成。macOS 当前系统钥匙串仍等待新签名授权。

### macOS 新服务真实账号双向原书、读记和冲突验收

用户系统授权后，候选主程序 SHA-256 `82edd3a1235de8b066f19e05ee619aefd2a3d139082c0797e77d3609cd6d412d` 实际恢复 `dailyonetools@outlook.com`；B 的独立安装路径再次触发系统授权，随后使用同一已获系统许可的安装程序启动第二个进程，并以全新 `CFFIXED_USER_HOME` 保证两个实际应用进程的 SQLite 及原书目录独立。B 未授权原书备份时仍实际下载 A 的原书。两个进程为同一真实账号会话，操作只涉及本轮两本合成书。

| 线上原书往返 | 文件校验 | 读记往返 |
|---|---|---|
| A 上传 → B 点续读自动下载 `SeaReader QA History A to B 20261228` | 38,633 B；`d08a93748a43a5c72b59d67d95f426419cc2df5c0fe43f73e04025f7fff45951`；两套实际文件摘要一致 | A 正文 452（第 3–4 页）与书签，B 实际读回后删除旧书签并在正文 883（第 5–6 页）新增书签，A 再读回；云端 rev 3，旧书签墓碑均存在 |
| B 上传 → A 点续读自动下载 `SeaReader QA History B to A 20261228` | 38,633 B；`d0a5a5132d610aaf5ca82a42500ceeaae3063e022109f4d71f9077db0181d2e5`；两套实际文件摘要一致 | B 正文 452 和书签，A 实际读回并删除旧书签、增加正文 883 书签，B 再读回；云端 rev 3，旧书签墓碑均存在 |

两端各有且仅有这两本本机原书，双方位置和书签一致、待发均 0；账号已有的 23 项无云原书书目继续按真实状态显示。同步任务对账实际通过两次上行明细：B 上报进度与书签时，账本 `progress.set`、`bookmark.upsert` 待发共 2 条，界面同一操作 ID 的两条行均进行中；A 上报进度、新增与删除书签时，待发 3 条且对应三行均进行中。服务器回执后同 ID 行变为完成且待发归零，随后云端阅读位置及书签刷新一致。上传、下载任务均实际显示 38,633 / 38,633 B、100%，与两套原文件校验一致。

进一步让两个实际阅读器从同一 rev 3 几乎同时翻到不同位置（B 第 7–8 页、A 第 9–10 页），真实 Staging 自动保留正文 1,315 并归档正文 1,747，最终双方 rev 5 且候选清空；真实同步历史页面正确显示两版本，A 实际点击候选「恢复阅读位置」，B 同步读回正文 1,747、rev 6，双方待发 0 且历史保留。实装截图 [无冲突历史](native/macos/验收/0.1.6/2026-12-28-真实同步历史/history-empty-live.png) 和 [真实冲突历史](native/macos/验收/0.1.6/2026-12-28-真实同步历史/conflict-history-live.png)。

**发现发布清单缺陷**：双方竞争归档时，A 的原冲突 `75dff5c8-ad4d-444a-917d-659b9c314068` 回执为 `progress_conflict`，归档 `48b19208-15d7-40f4-8107-2707f26eee83` 回执为 `stale_revision`，虽然另一同步任务已成功实际归档，A 清单仍将两行列为待处理。功能往返、历史归档与恢复已通过，该清单状态缺陷需修复后重新安装验证，不能将冲突清单最终验收判定为通过。

### macOS 竞争归档任务清单修复

原 `progress_conflict` 操作行仅在从已认证历史接口实际确认该操作 ID 对应的候选被归档后转为完成，并明确标记「已归档」「冲突版本已保存至同步历史」。竞争中的 `progress.archive` 回执仅在确认它原先所包含的全部候选 ID 均已归档后标记「另一同步任务已完成冲突归档」；历史不可读或仅部分候选匹配时保留待处理。清单采用最终远端候选判断，避免将已经归档的旧拉取快照继续标记为冲突。新增中英日文案。

`native/macos/Tests/smoke.sh` 完整退出 0，新增真实逻辑回归模拟在两个设备间先发生陈旧进度提交、再由另一方归档并返回 `stale_revision`，断言历史包含原候选、已接受进度仍保留、原冲突及竞争归档两条清单都以准确说明完成且无该书残余待处理。此处为本地回归通过，修复包实际安装和线上复测待完成。

### iOS/iPadOS 竞争归档清单对齐

与 macOS 同一原则：原始进度冲突操作 ID 或竞争归档任务所包含的候选 ID，须从当前鉴权账号的历史接口核实已归档后，才在清单列为完成，分别显示历史保留与另一同步任务已完成归档。待处理判断使用最终远端候选状态；旧服务或历史读取失败继续保留待处理信息。新增对应中英日文案。

独立 iPhone SE 第三代（iOS 18.1）执行完整 `SeaReaderTests/MobileCloudSyncTests`，退出 0。新增模拟另一同步任务抢先归档后返回 `stale_revision`，实际回归确认历史包含候选、没有残余待处理行且归档行注明真实结果。原生历史页面手机/平板实际取证正在另轮执行，线上真实账号验收与正式签名仍单列。

### macOS 清单修复候选安装

源码 `c9fc8dc5` 的通用 Release DMG 打包退出 0，SHA-256 `6e7bff84c1ed99494a5a292f5ffc71c5f99eef108d8070430e3820477ab6a205`，主程序 SHA-256 `9da539c306cc9cddc471ce8090a24ce46d01f4c9e64699c420037c1e5947ff20`。从只读挂载的 DMG 复制安装，并执行严格深度签名校验通过。使用同一修复版安装程序实际先后启动 A/B 两个进程，分别打开先前真实验收书库，首页及同步清单已可访问。新签名又触发系统钥匙串访问，当前两个进程的真实会话尚待授权；合成原书和实际往返脚本准备完毕。上一候选的真实数据通过记录以及竞态缺陷保留原版本归属，修复候选的线上复验仍待完成。 2026-12-28 10:08 再次核查，两个实装进程仍显示「登录后查看同步清单」；30 分钟的账号等待脚本以授权超时退出，线程采样定位到 `SeaReaderCloudKeychain.activeAccount()` 的 `SecItemCopyMatching` 调用等待。尚未进入新候选的线上原书或读记操作，测试实例保持可继续授权。

### iOS/iPadOS 历史界面最终候选

实际 iPhone SE 和 iPad Pro 11 英寸（iOS/iPadOS 18.1）核对发现历史页面同名版本只有书名，现补显示对应书目摘要，保留原生导航和动态字号。[修复前手机历史页](native/ios/验收/2026-12-28/云同步历史/iphone-se-light-history-before-edition.png)与[修复后手机历史页](native/ios/验收/2026-12-28/云同步历史/iphone-se-light-history.png)。隔离服务注入受控的已归档阅读历史，实际操作账户入口、书目摘要、不同版本记录及恢复入口。`python3 -B native/tests/verify_apple_workos.py --integrated-shelf --integrated-device both --integrated-appearance both --integrated-large-text` 退出 0，iPhone SE/iPad 各亮色、暗色和最大辅助字号暗色共六个实装档案，核实历史 GET，普通字号档案每次原件实际下载恰好一次且逐字节一致，最大字号档案无读记写入或原书下载。[iPad 暗色](native/ios/验收/2026-12-28/云同步历史/ipad-dark-history.png)、[手机最大字号候选](native/ios/验收/2026-12-28/云同步历史/iphone-se-large-dark-large-history-candidate.png)、[iPad 最大字号已接受及候选](native/ios/验收/2026-12-28/云同步历史/ipad-large-dark-large-history-accepted.png)；iPad 大字的两个历史截图及两个分类截图各字节一致，按规定保留一份分别链接，最终 30 张独立截图版本化留档。

`native/ios/build-ios.sh` 完整退出 0，校验主应用和分享扩展 Release arm64 iOS 18.0、同一 App Group、十种文档类型和三种界面语言、iPhone/iPad 支持，两份归档 20 个文件一致；当前 `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip` SHA-256 `fcaace4469ab6a570c060886fa50b1103d5d8330c5add8356ed82ae9d9fe772c`，`release/ios/SeaReader-unsigned.ipa` SHA-256 `74c133184f415a378535189f9c750c5479b54f3826d4807e83946b0eb07b1d79`。以上为最新源码的模拟器实际安装/UI 和设备未签名归档检查，真实 WorkOS 线上接力、正式签名及实体设备仍未补验。


### Android 同步历史与清单最终候选（219131ff）

接入共享历史能力检测、进度与书签冲突自动归档、历史版本查看和恢复；竞争归档根据真实历史中的候选 ID 及原归档任务完整候选集合核实完成，重启及丢失回执保留必要账本信息。缺少证据的旧服务、历史请求失败和未处理冲突仍显示待处理。通过实际安装截图依次修复冗余历史入口、同名版本摘要、手机系统栏遮挡、平板历史正文过宽、API 34 安全边距重复计算；增加实际原生视图区域断言。历史正文居中限宽，阅读位置恢复入口可访问。

`python3 -B native/android/check.py --package-release` 退出 0，63 项、Release lint、分享入口、4 个原生库 16 KiB 检查通过。最终 APK `cdd3cdfdf9d18dd3d4c291ca6cd5c503ab121ed8d6eb7133943075feca3e0186`，AAB `ec17b3a9f030b2aa07e952ef0b71220d6c985227901c49c93cbc4f70b3a2b818`。`python3 -B native/tests/verify_android_multilingual.py --apk release/android/cdd3cdfdf9d1-ec17b3a9f030/SeaReader-Android-unsigned.apk --device both --cloud-account-switch-only --cloud-shelf-evidence-dir release/device-acceptance/android-conflict-history-final-verified` 退出 0，串行实装 Android 15 手机与 Android 14 平板，各 23 条 PASS、`INSTRUMENTATION_CODE: -1`，含隔离原书实际下载、冲突历史恢复、重复/丢失回执、并发候选归档、后台与清单分类和 200% 暗色。两台设备清单及历史页面安全区域断言均通过。按实际截图对照后确认手机状态栏无遮挡、平板没有底层书架露出。20 张终版原生截图两对字节一致，保留 18 张及 6 张修复前证据。

- [手机历史终版](native/android/验收/2026-12-28/云同步历史/phone-history.png)、[手机清单终版](native/android/验收/2026-12-28/云同步历史/phone-sync-queue.png)、[手机大字历史](native/android/验收/2026-12-28/云同步历史/phone-large-history-accepted.png)
- [平板修复前](native/android/验收/2026-12-28/云同步历史/tablet-history-before-safe-area.png)、[平板历史终版](native/android/验收/2026-12-28/云同步历史/tablet-history.png)、[平板大字历史](native/android/验收/2026-12-28/云同步历史/tablet-large-history-accepted.png)、[平板清单终版](native/android/验收/2026-12-28/云同步历史/tablet-sync-queue.png)

`verify_mobile_handoff.py` 退出 0，20 个 Apple 文件、Android 两归档与重新生成的两份跨端样书内容及清单均匹配。上述 Android 最新安装证据使用隔离服务和临时签名模拟器，真实 WorkOS 账号与正式签名实体设备专项尚待补验。ADB 无测试设备运行，阶段截图重复项与三处中间证据目录已按本次留档范围清理。


### 最新实装真实账号接力补验（2026-12-28 10:27）

- macOS 修复 DMG 两个已启动的独立书库仍未恢复线上账户，原生同步清单仍显示登录入口。点击正常 WorkOS 登录入口后未获得账号会话；系统钥匙串查询仍等待。此前真实双向原书和读记及历史恢复的通过证据继续对应前一候选。本轮最新修复版线上待重授权。
- iPhone 已在保留的验收模拟器 `04D8ABD1-8123-4C1F-9C2B-8FFB6A84B3C0` 实际覆盖安装最新源码的 Release（主程序 SHA-256 `e947d2b5d872b29e4da07cc1a000772ca27f283a1bd68003bf4683b9b65ce9a9`），以 `verify_apple_existing_account.py` 启动真实账号守卫，实际退出 1，`APPLE_EXISTING_ACCOUNT_AUTH_REQUIRED`。未执行合成原书或读记写入；模拟器已关机保留原数据。
- Android 串行启动此前保留的 `SeaReader_WorkOS_Android_Chain` 与 `seareader-workos-phone`，读取已有安装 APK 的公开签名证书摘要，分别为 `b5877a81…`、`a79ee995…`，均与当前可用临时测试签名 `1f8942ba…` 不同。覆盖安装会因不同签名失败，故保留原测试数据与登录状态，没有卸载旧包；最新 APK 的手机/平板隔离实装专项已独立通过，真实账号需在匹配签名环境或新安装后授权。两个模拟器先后退出。
- 独立 Windows `codex/windows-native-acceptance` 仍为 `4bf4b6ba655b62abae3b4b93c70d5603d9b50d33`，本轮无新待审核阶段。主控未执行 Windows 当前 WPF 验收。
- 所有现行候选摘要重新校验一致，移动端交接通过；按仓库清理入口移除两个被取代的旧 Android 候选，保留现行、回退及两份显式固定候选。已清理三组中间 Android 截图目录及重复截图，保留修复前后必要证据。Mac 活跃待授权验收安装和两个合成书库继续保留用于复测。


### 当前 Apple Files 图片 OCR 补验（2026-12-28，ab69578b）

根据最新安装候选源码的实际 iPad Files 网格截图与系统可访问性坐标，文件单元格同时包含缩略图、标题、日期和大小，原 `cell.tap()` 中心坐标可能落入标题区域。验收改为实际缩略图中心点按；同时补齐手机 Files 的直接浏览按钮、首次本机文件服务加载等待、独立图片夹具、原生列表视图复查和成功/失败截图导出。测试串行遍历各机型，单设备失败后仍执行其他设备，最终任何失败保留退出 1。增加识别区实际文字断言，原有正常图剪贴板、空白与损坏图错误及无复制入口断言保留。

| 实装环境 | 正常图片 | 空白图/损坏图 | 完整用例 |
|---|---|---|---|
| iPhone 16 Pro / iOS 18.1 | 列表视图实际出现 `SILVER LIGHTHOUSE`，原生复制按钮已点击 | 第二次 Files 选择空白图未回传，损坏图未走到 | 失败 |
| iPhone SE 第三代 / iOS 18.1 | 网格、列表视图实际识别文字且点击复制 | 两种视图均在空白图选择处失败，损坏图未走到 | 失败 |
| iPad Pro 11 英寸 M4 / iPadOS 18.1 | 网格、列表视图实际识别文字且点击复制 | 两种视图均在空白图选择处失败，损坏图未走到 | 失败 |
| iPad Pro 11 英寸 M4 / iPadOS 26.4 | 原先默认单元格点击后未完成选择 | 未执行 | 失败 |

命令 `python3 -B native/tests/verify_apple_ocr_files.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 与 `--files-list-view`、iPad 列表独立复跑均使用真实原生系统 UI 和合成图片，Release 测试构建成功。完整运行退出 1，未到独立系统剪贴板回读，因此上述最新正常图的识别和复制操作有直接截图及 UI 断言证据，完整剪贴板与错误路径仍保留待验。此前 iPhone 完整文件 OCR 通过以及三台模拟器照片 OCR 和系统剪贴板回读通过仍保留其独立证据。

- [iPhone 正常图](native/ios/验收/2026-12-28/文件OCR/iphone-normal-list.png)、[iPhone 列表空白图失败](native/ios/验收/2026-12-28/文件OCR/iphone-blank-list-failure.png)
- [小屏正常图](native/ios/验收/2026-12-28/文件OCR/iphone-se-normal-grid.png)、[小屏网格空白图失败](native/ios/验收/2026-12-28/文件OCR/iphone-se-blank-grid-failure.png)
- [iPad 网格正常图](native/ios/验收/2026-12-28/文件OCR/ipad-normal-grid.png)、[iPad 列表正常图](native/ios/验收/2026-12-28/文件OCR/ipad-normal-list.png)、[网格空白图失败](native/ios/验收/2026-12-28/文件OCR/ipad-blank-grid-failure.png)、[列表空白图失败](native/ios/验收/2026-12-28/文件OCR/ipad-blank-list-failure.png)

实际系统 Files 选取失败有在文件夹索引等待、系统网格和列表点按等不同步骤的证据，不能确认是 SeaReader 产品 OCR 实现故障，需实体设备验证连续选图。当前产品源码及 Apple 设备 IPA/ZIP 未改动，继续使用现行包交接表。仅验收代码和 8 张独立截图版本化；临时模拟器及构建已清理，保留诊断日志与代表截图。听书保持冻结。


### Android 最终 APK 逐页安装回归（2026-12-28，69572955）

`python3 -B native/tests/verify_android_multilingual.py --apk release/android/cdd3cdfdf9d1-ec17b3a9f030/SeaReader-Android-unsigned.apk --device both --shelf-layout-only --shelf-evidence-dir release/device-acceptance/android-final-219131ff-pages` 完整退出 0。输入 APK SHA-256 `cdd3cdfdf9d18dd3d4c291ca6cd5c503ab121ed8d6eb7133943075feca3e0186`，临时签名后 16 KiB ZIP 对齐校验通过，Android 15 手机和 Android 14 平板串行实际安装。两台均 `PARITY PAGE EVIDENCE PASS`，暖纸、清透、墨色三主题和标准、200% 辅助字号实际检查，收藏增加/删除、列表与封面切换、系统导入取消、混合 RTL 标题和可达性均通过；平板压缩宽度至 1700px 后管理菜单可达，恢复原宽度；首页、书源、下载空态、设置、阅读器、未登录同步清单、账户、目录、搜索、标注、翻译及 OCR 界面实际可达。

44 张原生截图已按摘要去重核对，均为独立截图，保留在 [最终逐页](native/android/验收/2026-12-28/最终逐页/)。主要对照：[手机首页](native/android/验收/2026-12-28/最终逐页/phone-home.png)、[手机大字列表](native/android/验收/2026-12-28/最终逐页/phone-warm-paper-list-large.png)、[手机同步清单](native/android/验收/2026-12-28/最终逐页/phone-reader-sync-queue-signed-out.png)、[平板首页](native/android/验收/2026-12-28/最终逐页/tablet-home.png)、[平板双页阅读](native/android/验收/2026-12-28/最终逐页/tablet-reader.png)、[平板深色大字](native/android/验收/2026-12-28/最终逐页/tablet-ink-dark-large.png)、[平板同步清单](native/android/验收/2026-12-28/最终逐页/tablet-reader-sync-queue-signed-out.png)。

实际目检发现手机初始标准字号截图的系统状态栏时钟和系统图标一度被截断（[初始截图](native/android/验收/2026-12-28/最终逐页/phone-warm-paper-standard.png)），切换 200% 后再恢复标准字号，同一书架和同一最终 APK 的系统栏正常（[书架重拍](native/android/验收/2026-12-28/最终逐页/phone-mixed-rtl-cover.png)）。实际窗口转储显示 `com.android.systemui` 的 StatusBar 独立窗口及系统提供的高度，平板 200% 系统时钟也在固定灰色系统栏内部分裁切，应用的书架、工具及底栏无重叠。该系统栏现象记录为模拟器/真实设备复查项，保留前后原生截图。本轮应用源码未改动，云历史和任务回执已由同一 APK 的隔离专项另行通过，真实账号、实体设备与正式签名仍待验。


### Android 最终 APK 六语种冷启动阅读（2026-12-28，06a3da3d）

使用共享 scratch 执行 `verify_android_multilingual.py --apk release/android/cdd3cdfdf9d1-ec17b3a9f030/SeaReader-Android-unsigned.apk --device both --cold-only --reader-evidence-dir <本次scratch>/reading`，实际退出 0；临时签名 APK 16 KiB ZIP 对齐通过。Android 15 手机与 Android 14 平板串行实装同一最新 APK，简中、英文、韩文、Big5 繁体、日文竖排及阿拉伯文 RTL 的 TXT 和 EPUB 分别通过 12/12，合计 24 次实际末页及冷重开恢复。运行出现短暂系统 UIAutomation 空根节点，已有等待恢复，所有原断言通过。手机日文 EPUB 页 14/14、阿拉伯文 EPUB 页 14/14、Big5 TXT 页 15/15；平板日文 EPUB 页 10/10、阿拉伯文 EPUB 页 9–10/10、Big5 TXT 页 13–14/14，与各自实际原文终点一致。

最终原生截图 48 张 SHA-256 全部独立，已从 scratch 发布到 [最终多语冷恢复](native/android/验收/2026-12-28/最终多语冷恢复/)，[手机日文竖排](native/android/验收/2026-12-28/最终多语冷恢复/phone/ja-vertical.epub-restored.png)、[手机阿拉伯文](native/android/验收/2026-12-28/最终多语冷恢复/phone/ar-rtl.epub-restored.png)、[平板日文竖排](native/android/验收/2026-12-28/最终多语冷恢复/tablet/ja-vertical.epub-restored.png)、[平板阿拉伯文双页](native/android/验收/2026-12-28/最终多语冷恢复/tablet/ar-rtl.epub-restored.png)、[平板 Big5](native/android/验收/2026-12-28/最终多语冷恢复/tablet/zh-hant-big5.txt-restored.png)已目检。两台模拟器退出，运行临时目录清理。真实线上账号与实体设备继续独立待验。


### Android 最终 APK 图片 OCR 与翻译专项（2026-12-28）

同一 `cdd3cdfdf9d18dd3d4c291ca6cd5c503ab121ed8d6eb7133943075feca3e0186` APK，执行 `verify_android_multilingual.py --apk release/android/cdd3cdfdf9d1-ec17b3a9f030/SeaReader-Android-unsigned.apk --device both --image-ocr-files-only` 及 `--translation-only`，均完整退出 0。各轮 43 项 Release UI 测试编译、临时签名 APK 16 KiB 对齐校验通过。Android 15 手机与 Android 14 平板按端串行实际安装。

- 图片 OCR 双设备实际系统文件选择：有效图片文字识别，前台剪贴板独立读回匹配；空白和损坏图均展示错误并禁用复制，原生 UI 及 instrumentation 全部通过（`INSTRUMENTATION_CODE: -1`）。
- 翻译双设备均取得 5 项实际结果：`uncached`、`download`、`japanese-download`、`cached`、`japanese-cached`。验证中、日文模型实际下载及关闭网络后的缓存翻译，`No active default network` 后两个离线阶段通过，instrumentation 成功。

产品源码、APK/AAB 摘要未改变；两端模拟器及临时构建已退出和清理。上述为最终 APK 的原生安装专项，真实线上跨端账号、正式签名及实体设备仍独立待验。


### Android 最终 APK → 当前 Apple 阅读数据接力复验（2026-12-28，f3ce0eb3）

使用同一 scratch 串行执行 `verify_android_multilingual.py --apk release/android/cdd3cdfdf9d1-ec17b3a9f030/SeaReader-Android-unsigned.apk --device phone --epub-system-exchange-only --epub-exchange-output <scratch JSON>`，再执行 `verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --epub-exchange-only --epub-exchange-input <同一 JSON>`。Android 最终 APK 两轮均实际通过系统导入/导出、纯文本与二进制 JSON、截断与超限拒绝、本机笔记保护、冲突预览/取消、重复合并、连续版式及第 7 页正文 339 偏移冷恢复；实际导出 Windows v1 JSON SHA-256 分别 `6d9105ad7375d25d657003adab370fa728074080efc5d51ebe934fe5e5bbf844`、`03be14a57455a0d750777c95a735eba62343e4d6ae05100f05ad86e8780e6bc6`。

Apple 当前源码的原生实装首先在系统 Files 的 `StaticText` 查询发生现代/旧版可访问性类型不一致。改用文件名稳定单元格标识、首次本机文件服务索引等待，随后改为系统原生列表视图，并以真实、可点击的合并预览作为完成门槛，避免弹层消失时滞后的系统单元格快照触发额外点按。全部数据内容、冲突、取消、导出、重复合并及冷恢复断言保留。

- 列表复跑真实通过 `APPLE_EPUB_CONFLICT_CANCELLED`、本机合并与再次导出，继续执行笔记合并；冷重开后 XCTest 中断。主程序 SHA-256 `bce03bc24a365e7f26797883226624ee5944c13ecb2123fad85b18ed09e91f45`，崩溃记录 `SeaReader-2026-12-28-125830.ips` 的主线程为 `_platform_strcmp`、`runtime_issue_os_log_fault_callback`、`__LIBTRACE_CLIENT_QUARANTINED_DUE_TO_HIGH_LOGGING_VOLUME__`、`XCElementSnapshot elementType`，`EXC_BAD_ACCESS` 空地址。保留诊断摘要 `release/device-acceptance/ios-final-exchange-picker-diagnostic/list-exchange-crash-summary.txt`。
- 最后一次使用同一 Android 实际导出 JSON 的复跑，iPhone 实装主程序 SHA-256 `f1d1f4213c2d07489fa959130f8fb74f1b59fa196bb05a601efb66e58b5c67b7`，实际冲突取消和导入进入合并阶段；再次打开系统 Files 时 Browse 可访问性快照失效，退出 1。完整最终接力尚未通过，前一候选的完整通过证据仍保留其对应版本。未修改产品源码、未重新打包现行安装候选。

Android 最终候选原生本地文件交换自身通过，Apple 最新源码完整接力仍需稳定系统文件选择及真实设备补验。上述轮次均使用独立合成样书，未触及用户账号或书库；临时模拟器、交换 JSON 和构建目录已清理。

### Apple 最新源逐页实装与视觉复查（2026-12-28）

`verify_apple_parity_pages.py --device both --reading` 的逐页阶段已在 iOS 18.1 iPhone SE 与 iPad Pro 11 英寸 M4 串行实际安装 Release 应用（主程序 SHA-256 `128a9a4f1438916b47e4d032274f3be859c55bd9374c0c4b7966f507d2463fe8`），各导入三本并逐一核对原文件 SHA-256。`ParityPageTests/testNativePageEvidence` 两端各 1/1 通过，分别耗时 92.499 秒及 90.724 秒。保留 32 张不同 SHA-256 的原生截图：[逐页主题修复前](native/ios/验收/2026-12-28/逐页主题修复前/)。多语种阶段仍在进行。

[手机首页](native/ios/验收/2026-12-28/逐页主题修复前/iphone-se-home.png) 使用暖纸与绿色强调色，[平板阅读器同步清单](native/ios/验收/2026-12-28/逐页主题修复前/ipad-reader-sync-queue.png) 仍使用系统蓝色及灰色底，与 macOS 当前主题视觉不一致。已登记为本轮待修复差异，后续重新实装截图验证。

macOS 修复候选两个真实账户验收实例仍处于系统钥匙串等待，未恢复登录；本轮未执行新的原书或读记传输。

### Apple 云页面视觉修订及设备归档（2026-12-28）

同步清单、云账户及同步历史均复用书库 `ShelfTheme`，统一页面背景、强调色和导航栏，继续保留 SwiftUI 原生表单、分组、动态字号及无障碍语义。使用 `native/ios/build-ios.sh` 实际 Release 设备打包，退出 0；主应用和分享扩展均为 arm64、iOS 18.0，App Group 校验通过，20 个归档文件一致。IPA SHA-256 `0dcf21527ac2826dac87b94c3ebc7e2987b1a17bbdd1f843cc9a5be641ef7368`，应用 ZIP SHA-256 `f4b870f9049e8f2e9b7a82dbfe7ed85d5f7f292d2a194f25ee5651f5375c0037`。更新当前候选表后，`scripts/with-scratch.sh python3 -B native/tests/verify_mobile_handoff.py` 退出 0，四份移动归档、20 个 Apple 文件与两组重新生成的样书一致。此阶段仅完成主题代码和设备归档验证；新主题手机、平板实装及亮暗色、大字截图仍待复验。

macOS 实装修复候选的 B 实例正常退出并以原独立测试书库、新进程启动。首页和同步清单可访问，仍显示「登录后查看同步清单」，点按正常 WorkOS 入口后仍未恢复。新进程线程采样再次定位 `SeaReaderCloudKeychain.load()` → `activeAccount()` → `SecItemCopyMatching` 等待，排除仅为原 B 进程未响应。A 独立实例仍保留，未修改账号凭据、正式安装或用户书库。本轮无新的真实线上传输结果。

### Apple iPhone SE 六语种冷恢复（2026-12-28）

`verify_apple_parity_pages.py --device both --reading` 的 iPhone SE（第三代、iOS 18.1）阅读子阶段已实际完成 12/12，安装 Release 主程序 SHA-256 `128a9a4f1438916b47e4d032274f3be859c55bd9374c0c4b7966f507d2463fe8`，与逐页主题修复前的实装构建一致。12 份合成 TXT/EPUB 导入原件 SHA-256 均匹配；简中、英文、韩文、Big5 繁中、日文竖排、阿拉伯文 RTL 各两格式均实际完成目录、末页及冷重开原位置验证。24 张独立截图保留 [手机多语冷恢复](native/ios/验收/2026-12-28/最终多语冷恢复/iphone-se/)，其中 [日文 EPUB](native/ios/验收/2026-12-28/最终多语冷恢复/iphone-se/ja-vertical.epub-restored.png) 16/16、[阿拉伯文 EPUB](native/ios/验收/2026-12-28/最终多语冷恢复/iphone-se/ar-rtl.epub-restored.png) 20/20、[Big5 TXT](native/ios/验收/2026-12-28/最终多语冷恢复/iphone-se/zh-hant-big5.txt-restored.png) 20/20 已目检。iPad 阅读子阶段及主题修订后专项仍继续串行运行。

另以系统窗口枚举及单窗口实际截图核实，macOS 当前 SecurityAgent 存在待输入「登录」钥匙串密码的高层授权窗口，明确请求 SeaReader 云 Staging 服务。窗口未获许可，最新修复候选仍未开始真实线上同步复验，已通知用户直接在系统窗口处理。

### Apple iPad 六语种冷恢复及完整逐页命令收口（2026-12-28）

同一次 `verify_apple_parity_pages.py --device both --reading` 完整执行退出 0；iPad Pro 11 英寸（M4、iOS 18.1）安装相同主程序 SHA-256 `128a9a4f1438916b47e4d032274f3be859c55bd9374c0c4b7966f507d2463fe8`，12 份合成原书摘要全部匹配，12/12 个阅读会话的目录、末页及冷重开位置全部通过。手机与平板合计 24/24，48 张独立截图留档，新增 [iPad 多语冷恢复](native/ios/验收/2026-12-28/最终多语冷恢复/ipad/)。目检 [日文竖排双页](native/ios/验收/2026-12-28/最终多语冷恢复/ipad/ja-vertical.epub-restored.png) 7–8/8、[阿拉伯文 RTL 双页](native/ios/验收/2026-12-28/最终多语冷恢复/ipad/ar-rtl.epub-restored.png) 7–8/8、[Big5 TXT](native/ios/验收/2026-12-28/最终多语冷恢复/ipad/zh-hant-big5.txt-restored.png) 9–10/10，与合成原书终点一致。此次构建对应主题修订前 `e1d19872` 读取引擎；修订后 `01d6278a` 只改云页面主题，其独立逐页与云专项实装仍在执行。临时项目、模拟器及编译输出已由该次命令清理。

### Apple 主题修订后逐页实装（2026-12-28）

`verify_apple_parity_pages.py --device both` 实际退出 0；iPhone SE 与 iPad Pro 11 英寸（M4）各实装 `01d6278a` Release 主程序 SHA-256 `120f43c36409bb13304a6237c07c6dbb124e5b12a9dfe7b90bfde54634896776`，各三份原文件摘要匹配，`ParityPageTests/testNativePageEvidence` 两端通过。32 张新截图已按 SHA-256 核对留档 [最终逐页](native/ios/验收/2026-12-28/最终逐页/)。实际目检 [手机同步清单](native/ios/验收/2026-12-28/最终逐页/iphone-se-reader-sync-queue.png)、[手机账户](native/ios/验收/2026-12-28/最终逐页/iphone-se-reader-cloud-account.png)、[平板同步清单](native/ios/验收/2026-12-28/最终逐页/ipad-reader-sync-queue.png)、[平板账户](native/ios/验收/2026-12-28/最终逐页/ipad-reader-cloud-account.png)，纸色页面、绿色业务按钮和清单概览已与书架视觉统一。导航栏的系统蓝色返回和普通导航链接保留 iOS 原生视觉，信息架构、表单和任务清单位置保持一致。登录后队列、历史、亮暗色及大字的隔离专项正在继续串行复验，真实账号仍待授权。

### Apple 主题修订后的六组实际安装云专项（2026-12-28）

`verify_apple_workos.py --integrated-shelf --integrated-device both --integrated-appearance both --integrated-large-text` 完整退出 0。iPhone SE、iPad Pro 11 英寸（M4）各通过标准亮色、标准暗色、最大辅助字号暗色，共六组实际安装。4 组标准字号通过同名不同 SHA-256 版本区分、书架合并、独立任务清单、进度和书签条目、冲突历史读取、确认下载只发出 1 次原书 GET 及实际 3,383 B 文件字节匹配（选中 SHA-256 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`），其余请求均只读；2 组最大字号通过同名区别与只读筛选、历史 GET 200，无下载或写请求。独立测试服务账号为合成身份，此结果不属于真实 WorkOS 账号线上验收。

32 个截图标签对应 30 张不同 SHA-256 的 PNG，保留 [云主题对比度修复前](native/ios/验收/2026-12-28/云主题对比度修复前/)。`ipad-large-dark-large-catalog.png` 与 `ipad-large-dark-large-catalog-header.png`、`ipad-large-dark-large-history-candidate.png` 与 `ipad-large-dark-large-history-accepted.png` 各自字节一致，仅保留后者。目检 [平板暗色清单](native/ios/验收/2026-12-28/云主题对比度修复前/ipad-dark-sync-queue.png)、[平板原书明细](native/ios/验收/2026-12-28/云主题对比度修复前/ipad-light-file-task.png)、[手机暗色历史](native/ios/验收/2026-12-28/云主题对比度修复前/iphone-se-dark-history.png) 和 [手机最大字号概览](native/ios/验收/2026-12-28/云主题对比度修复前/iphone-se-large-dark-large-overview.png)。主题背景、数据、操作可达性及清单回执一致；进一步目检发现暗色金色填充按钮白字对比度偏低，亮色完成状态绿色文字也偏浅，已登记并进入文字对比度修正复验。临时构建和模拟器已清理。

### Apple 云清单文字对比度修订（2026-12-28）

上述暗色截图中，金色填充的备份授权按钮原先为白字，已改为深色字；亮色高亮按钮仍为白字。完成状态在亮色采用暖纸主题深绿色，暗色保留亮绿色，并复用书库的增强对比度设置，任务语义、无障碍标识及同步业务逻辑未变。`native/ios/build-ios.sh` 退出 0，两个 arm64 iOS 18.0 目标、App Group 和 20 个归档文件检查通过，最新 IPA `3a3646e4b781b6fd685b17516f835f823bf90da6f9dd6514b912a1dd25143227`、ZIP `9a22f5156d1d4c9274cf3846cca4d4a636c4f3a40954fe56415ee5e84cad5207`，更新两份当前候选表后 `verify_mobile_handoff.py` 退出 0。实装视觉及专项复验待完成。

### Apple 最终文字对比度与云专项复验（2026-12-28）

来源 `ab4f0d4d` 的 `verify_apple_workos.py --integrated-shelf --integrated-device both --integrated-appearance both --integrated-large-text` 再次完整退出 0。手机、平板标准亮/暗色及最大字号暗色均通过，四个标准场景分别核对同名两版本、云清单、冲突历史及单次精确下载 SHA-256 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`，实际原书 3,383 B；两个最大字号场景确认只读筛选及历史读取，不产生原书请求。下载前清单 5/5（2 条目录、1 条进度、2 条书签），下载后 6/6（新增唯一原书任务），实际请求、原始字节、版本摘要及展示进度一致。

32 个截图标签经摘要去重保留 [最终云同步主题](native/ios/验收/2026-12-28/最终云同步主题/)。实际目检 [手机暗色备份授权](native/ios/验收/2026-12-28/最终云同步主题/iphone-se-dark-sync-queue.png)、[手机亮色任务](native/ios/验收/2026-12-28/最终云同步主题/iphone-se-light-file-task.png)、[平板暗色备份授权](native/ios/验收/2026-12-28/最终云同步主题/ipad-dark-sync-queue.png)、[平板亮色任务](native/ios/验收/2026-12-28/最终云同步主题/ipad-light-file-task.png)，暗色金色按钮黑字、亮色完成状态深绿色已生效，清单数量、数据、交互和原书字节均未受损。此为隔离服务实际模拟器验收，真实线上账号仍待授权。最新 Release 逐页复验正在继续。

### Apple 最终 Release 逐页及当前验收汇总刷新（2026-12-28）

来源 `ab4f0d4d` 的 `verify_apple_parity_pages.py --device both` 完整退出 0。iPhone SE 第三代、iPad Pro 11 英寸（M4）各在 iOS 18.1 实装同一 Release 主程序 SHA-256 `9f90dfa5e87fddb598e7f49053e972187b93951f73a86da8b9497aed1d769a0a`，各实际导入三份样书并核对 SHA-256，全部原生逐页断言通过。32 张独立截图保留 [最终对比度逐页](native/ios/验收/2026-12-28/最终对比度逐页/)，其中 [手机同步清单](native/ios/验收/2026-12-28/最终对比度逐页/iphone-se-reader-sync-queue.png)、[平板同步清单](native/ios/验收/2026-12-28/最终对比度逐页/ipad-reader-sync-queue.png) 与前轮确认的最终云同步主题一致，亮色正常登录按钮仍为绿色底白字。上一段最终云专项的 `ipad-large-dark-large-catalog.png` 与 `ipad-large-dark-large-catalog-header.png`、`ipad-large-dark-large-history-candidate.png` 与 `ipad-large-dark-large-history-accepted.png` 分别字节一致，已按标签映射保留后者。

已同步更新当前候选归档及逐页差异汇总，复核 Apple 签名身份为 0，`devicectl` 无设备且 CoreDevice provider 未找到，ADB 无设备连接，Windows 独立远端仍为 `4bf4b6ba655b62abae3b4b93c70d5603d9b50d33`，未出现待合并的新 WPF 阶段。macOS 最新真实账号的两个运行实例仍显示「登录后查看同步清单」并等待同一系统钥匙串授权。听书继续冻结。

### Apple 最终源码逻辑回归与待协作发布门槛（2026-12-28）

使用同一最新产品源码 `ab4f0d4d`，在独立 iPhone SE 第三代（iOS 18.1）执行 `native/ios/check.sh -destination 'platform=iOS Simulator,id=<本次独立设备>' -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests -only-testing:SeaReaderTests/MobileExchangeTests -only-testing:SeaReaderTests/MobileLibraryTests CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- -quiet`。实际退出 0，Xcode 测试阶段 235.263 秒；`-quiet` 未输出测试逐项计数。涵盖云快照、竞争归档与回执、读记同步、书库与数据交换逻辑等三个测试类。原生文件选取器和真实线上账号完整接力仍按实际未通过/待验记录，不由该结果替代。独立模拟器已删除，运行 scratch 清理；`python3 -B scripts/with-scratch.py --cleanup` 复查无可删除废弃 scratch 或过期候选，保留两份明确固定的 Android 候选及 Mac 等待授权的活跃样书库。五份当前归档 SHA-256 再次与汇总表一致。

当前发布待协作事项：

- 本轮 macOS 修复 DMG 的系统钥匙串窗口要求用户直接授权；两独立实例仍显示未登录。授权后以合成样书执行 A↔B 实际原件双向、进度、书签新增/删除、竞争归档及实际任务 ID 对账。
- 使用同一真实账号分别授权当前 iOS/iPadOS、Android 候选，从 Mac→各移动端及反向确认原件摘要、原文锚点、书签和清单任务，保留原有独立书库。真实 Android 登录需可正常交互的单台稳定设备。Apple 现有账户恢复需 WorkOS 授权。
- Apple 正式签名、公证及实体 iPhone/iPad，Android 正式分发签名和实体设备，按真机清单完成触控/辅助功能、系统 Files 完整接力、Apple 系统翻译输出、安装及升级验证。当前本机没有可用签名身份和连接设备。
- Windows 独立 Codex 完成当前 WPF 一键同步、逐页及原生窗口验收，提交正常上游阶段、候选哈希和实际最新 Windows 系统证据。主控审核后再决定合并。当前独立分支仍为旧 `4bf4b6ba`，没有新阶段供审核。

因此，本机 Apple/Android 产品修订与当前候选的可执行专项已有实际证据，完整跨端发布仍须关闭上述外部门槛。旧候选真实线上通过记录与最终候选测试明确区分。听书继续冻结，未新增发布范围。

### macOS 最新修复包真实账号双向验收（2026-12-28，重新授权后）

本轮重新启动先前从当前 DMG (`6e7bff84c1ed99494a5a292f5ffc71c5f99eef108d8070430e3820477ab6a205`) 安装的同一应用，主程序 SHA-256 `9da539c306cc9cddc471ce8090a24ce46d01f4c9e64699c420037c1e5947ff20`，`codesign --verify --deep --strict` 成功。两进程使用独立 A/B 书库，实际账户窗口均显示用户指定真实账号；以下仅操作两本合成 TXT 样书。

| 方向 | 原书实际传输与文件校验 | 进度与书签实际双向核对 |
|---|---|---|
| A→B | 24,280 B，SHA-256 `12c33620276f0c7adc320cb2d1e53498dfa71c9054eca2d556f5479985295f8b`，两本机文件逐字节摘要一致；上传、下载清单均 24,280/24,280 B、100% | A 实际翻到正文 445 写入书签（rev 1），B 自动下载并恢复 445，删除该书签，翻至 865 新增书签（rev 2），A 再次真实读回 865、仅剩一个新书签及旧书签墓碑 |
| B→A | 28,980 B，SHA-256 `3a95914d0a84b1df173e92a8f6981028fb2a1acc987b71c03bce3eca3d75ce5b`，两本机文件逐字节摘要一致；上传、下载清单均 28,980/28,980 B、100% | B 实际翻到正文 445 写入书签（rev 1），A 自动下载并恢复 445，删除该书签，翻至 865 新增书签（rev 2），B 再次真实读回 865、仅剩一个新书签及旧书签墓碑 |

四次实际上报分别从 SQLite 后台持久待发操作读取三条真实 ID，并与当前清单的相同 ID、进行中状态、方向、动作及锚点逐项核对；回执后同 ID 变为已完成，待发归零。原书自动下载、云端目录及读记拉取的任务行也实际显示完成，其摘要、字节数和客户端实际读回一致。合成书上报操作 ID：

| 阶段 | 后台任务与实际 UI 共用 ID |
|---|---|
| A 上传书目、进度、书签 | `7b5d8c6e-f501-4617-bf0f-a198ef1b664f` / `79d214e8-1005-40d2-917c-454e2a384a48` / `068b232f-5758-4dae-996b-2e1f9815cf08` |
| B 回写进度、新增、删除书签 | `83cca451-3787-4035-a03c-5dbd0ce6e047` / `8858dfa0-1f05-4e67-83c6-c98b5ef089ec` / `711c47a6-acd6-4a63-abb5-be6c766c459c` |
| B 上传书目、进度、书签 | `9370c0e0-c28c-4112-99bc-d73d7650e7d6` / `d1d97287-bc9b-41e3-9081-24f85f00f84e` / `f7ed3ec3-0cc2-4ecc-83bc-db33d15be5b3` |
| A 回写进度、新增、删除书签 | `1308ab79-0ba0-441a-879b-012bf2b951b7` / `d2ab394a-5cc1-45e0-b2f6-c12e462bf80f` / `57ad0f15-ab49-494c-92c3-c90adef0662b` |

真实双向原书及读记脚本输出 `LATEST BIDIRECTIONAL ORIGINAL AND READ MARKS PASS`。随后原生阅读器三次从同一修订实际产生不同位置（1705/1285、2545/2125、3385/2965），观察到归档候选已完成与「冲突版本已保存至同步历史」实际任务；最终两 SQLite 账本待发均 0，远端 rev 8、正文位置 3385 一致。专项脚本要求同时看到「另一同步任务已完成冲突归档」特定竞争回执，三次未复现该时序、退出 1。该竞争回执线上专项仍需精确复验；普通双向传输、读记及任务对账已在修复包实际通过。

### iPhone 最新版真实 WorkOS 授权与 Mac→iPhone 读回（2026-12-28）

在持续验收 iPhone SE（iOS 18.1、SeaReader Release Verification）实际覆盖安装当前产品源 `ab4f0d4d` 的 Release 应用，主程序 SHA-256 `07de0d95dd9f8f0e7637453e9b735947e5b92278961d80873b2b3bcdae2c2022`。`verify_apple_existing_account.py --interactive-auth` 仅在原会话不可恢复时打开真实 WorkOS 浏览器并等待用户授权，仍严格核对实际账户邮箱。实际身份确认、系统读回及测试执行均通过，输出 `APPLE_EXISTING_ACCOUNT_READBACK_PASS`，退出 0。

Mac 合成书 A→B（24,280 B，SHA-256 `12c33620276f0c7adc320cb2d1e53498dfa71c9054eca2d556f5479985295f8b`）从云端实际自动下载，原始字节摘要与 Mac 一致。iPhone 实际阅读器从正文 865 前进至 873，在当前位置新增书签；远端修订 3、本机与远端位置 873、书签 2、该书待发操作 0。原生清单按「阅读进度」「书签」分别核对本机→云端完成行。证据 [实际阅读器](native/ios/验收/2026-12-28/真实Mac样书读回/reader.png)、[只含合成书的验证结果](native/ios/验收/2026-12-28/真实Mac样书读回/result.json)。本轮已关闭 iPhone 模拟器保留真实会话；iPhone 本机新原书上传及 Mac 读回此次进度/书签继续验收。

### iPhone 本机 TXT 原书实际上传（2026-12-28）

新增独立合成书 `SeaReader QA iPhone to Mac 20261228`（29,208 B，SHA-256 `be24aedaa2c65a94434bbcfb1f63f7d5a32f9d7d436635901510e85195b5042a`）。启用实际 app 文件交接导入，系统 `simctl openurl` 首轮等待超时；关机后只读核对独立库，唯一正确文件已实际导入、位置 0、无书签且云端尚不存在该样本。以同一原文件验证可恢复导入并继续，实际 Release 主程序 SHA-256 `28fbd68082084685de007e2565a7821ba7497d527e31d129ccccfb8fbb35335e`。

原生 XCTest 确实恢复指定真实账号，实际打开本机书、翻至正文 181 新增书签，清单验证进度、书签和 `upload:txt:be24aedaa2c65a94434bbcfb1f63f7d5a32f9d7d436635901510e85195b5042a` 原书上传完成，并输出 `APPLE_EXISTING_ACCOUNT_SYNTHETIC_BOOK_SYNC_PASS`。后置验证脚本原先错误要求本机导入源具有云下载归属，因而退出 1；该后置断言已修正为要求唯一真实确认该合成书的账号账本。对实际保留的书库重新执行修正后的 `readback`，文件字节与 SHA-256 完全匹配，云原书存在、实际位置 181、远端 rev 2、书签 1、待发 0。证据 [实际账本核对](native/ios/验收/2026-12-28/真实iPhone原书上传/result.json)。原生上传与读记已实际通过，首次后置脚本失败及修正如实保留；接下来使用 Mac 独立应用读回新原书与读记。

### Mac 实装读回 iPhone 原书及读记（2026-12-28）

在同一 Mac 修复包与独立 A 书库重开实际应用，确认真实账号窗口，使用首页同步按钮读取 iPhone 回写的第一本样书位置 873、新旧两个书签，本机与云端一致且待发 0；输出 `MAC READBACK IPHONE POSITION 873 BOOKMARKS 2 PASS`。随后首页实际打开 iPhone 新上传的云端书目，自动下载 29,208 B，核对 SHA-256 `be24aedaa2c65a94434bbcfb1f63f7d5a32f9d7d436635901510e85195b5042a`，原生阅读器打开第 1–2 页，SQLite 本机位置 181、一个书签位置 181，输出 `MAC IPHONE ORIGINAL READBACK PASS 29208 B OFFSET 181 BOOKMARK 1`。Mac 与 iPhone 的双向原书和读记真实接力已实际闭环。

使用同一 Mac 实装再次打开竞争归档合成样书，书籍详情的原生同步历史实际显示阅读进度冲突与冲突版本，输出 `MAC ACTUAL ARCHIVED HISTORY VISIBLE`，读回脚本退出 0。修复包普通归档历史可访问、远端两份账本已一致；特定竞争同一归档回执专项仍未复现，不把其标为真实线上通过。Mac 实例正常退出，继续串行 Android 安装验收。

### Android 最新 APK 真实账号授权准备（2026-12-28）

完成 Mac 与 iPhone 后，单独启动 Android 14 Google APIs arm64 手机 `SeaReader_Real_Online_20261228:5584`。最新未签名 APK SHA-256 `cdd3cdfdf9d18dd3d4c291ca6cd5c503ab121ed8d6eb7133943075feca3e0186`，以一次性 QA 签名安装，实际从模拟器取回安装包 SHA-256 `64cff837092dc753238245487fa1675f59391512ccb4333860f4a005e4101410` 与本次签名文件一致，候选 APK payload 和 16 KiB ZIP 对齐校验通过。实体键盘启用。实际启动首页→同步清单→账户→WorkOS 浏览器，完成 Chrome 首次启动引导，确认真实登录页可访问且显示 Email/GitHub 等授权入口。已通知用户以与 Mac/iPhone 相同真实账号授权。至本记录时浏览器仍显示登录页，尚未执行 Android 原书、读记或清单线上数据操作；该专项保持待验，模拟器保留用于当前授权。

### Android 最新 APK 真实授权与 Mac→Android 读回（2026-12-28）

上一登录请求实际已过期，重新打开真实 WorkOS 授权页后浏览器显示成功，立即返回 SeaReader，实际原生账户窗口和同步清单确认同一指定账号。当前 API 34 独立手机实装 APK 摘要 `64cff837092dc753238245487fa1675f59391512ccb4333860f4a005e4101410`，实际安装 payload 与当前未签名候选完全一致。使用真实同步按钮后，Android 实际账本读回 Mac/iPhone 合成书 SHA-256 `12c33620276f0c7adc320cb2d1e53498dfa71c9054eca2d556f5479985295f8b`，远端正文 873、书签 2；首页点按 Download and read 后实际下载 24,280 字节，同一 SHA-256，SQLite 原文锚点 873、书签 865 与 873。原生阅读器翻至第 5/38 页、正文位置 978，新增书签。

后台持久待发实际捕获 `16258b27-604c-4edd-b718-56e190b93ae8`（progress.set）、`3ccf7da1-b829-4399-8ca4-fd065f26414a`（bookmark.upsert），随后已认证实际账本显示远端 rev 4、正文 978、书签位置 865/873/978、待发 0。原生清单总数实际为 102/127 完成、25 条待处理（包含账户原有项目），没有将所有真实账户历史问题宣称通过。系统 UI 反复 ANR，原生清单细项定位自动化超时；已确认 ANR 窗口属于 `System UI isn't responding`，非应用异常退出。保留 [Android 实际阅读器](native/android/验收/2026-12-28/真实Mac样书读回/reader.png)，清单逐行及 Android 新样书上传继续复验。

### Android ↔ macOS 最新真实账号完整接力（2026-12-28）

在前述 Android 实装账号已认证、Mac 样书实际下载并回写的基础上，Android 模拟器出现系统 UI ANR 和 `DeadSystemException`（Android 系统进程，非 SeaReader 应用崩溃）。保留同一隔离 AVD、应用数据及 QA 签名，正常关闭原实例，再以主机 GPU、4 核、3072 MiB 重启同一 AVD，系统稳定启动；应用冷启动约 1.7 秒，实际原生清单确认同一真实账号会话保留。随后通过本机原生文件选取器导入新合成书 `SeaReader QA Android to Mac 20261228`，29,629 B，SHA-256 `1d567c41ed5a941a7a2633d0caf6acc4c53f3c3ba78243fb1ae0cfbed377446a`，实际本机文件一致。通过原生备份授权仅在隔离验收书库启用备份，实际阅读推进至正文 239 并新增一个书签；云原书存在，远端 rev 1、位置 239、一个书签，本机 SQLite 与实际云账本一致，待发 0。

最新实际清单独立筛选见 [新增书目](native/android/验收/2026-12-28/真实Android至Mac双向/book.png)、[原书上传](native/android/验收/2026-12-28/真实Android至Mac双向/original.png) 29,629/29,629 B、[阅读位置](native/android/验收/2026-12-28/真实Android至Mac双向/progress.png) 239 与 [新增书签](native/android/验收/2026-12-28/真实Android至Mac双向/bookmark.png) 239，四项真实任务完成；持久待发捕获进度 `fa27682a-f1a4-49f2-9605-ce5b6ddc405f`、书签 `657080f1-ffba-46f5-9b1a-8b2700d0b20a`。截图仅裁切合成书任务区域，保护真实账号和其他书目隐私。

另在先前 Mac→Android 下载的 24,280 B 合成书中，实际删除正文 978 的书签并翻页至 1223 新增书签。后台捕获 `120cd11c-bb77-4b26-ae99-302b799a3168`（progress.set）、`59895123-923c-4b78-9340-b172749f8c05`（bookmark.upsert）、`41399b8f-4ba1-41c7-aac6-c8eb5c76e7e3`（bookmark.delete），与原生 [位置更新](native/android/验收/2026-12-28/真实Android至Mac双向/replace-progress.png) 978→1223、[书签新增及删除](native/android/验收/2026-12-28/真实Android至Mac双向/replace-bookmark.png) 1223/978 三行的书名、动作、方向、锚点及完成状态一致。远端 rev 5、实际书签 865/873/1223、978 对应墓碑存在、本机读取一致、待发 0。清单总数 7/32 完成，25 条既有待处理项未被伪装完成，测试样书相关任务均完成。两书的原始文件、实际本机与远端账本 [核对结果](native/android/验收/2026-12-28/真实Android至Mac双向/result.json)。

关闭 Android 模拟器及临时运行目录后，以同一已安装 Mac 修复包、同真实账号、独立书库执行原生同步：Mac 已读回 Android 回写的第一本合成书正文 1223、确切三个书签 865/873/1223；随后实际首页打开 Android 新合成书并自动下载，29,629 B 文件 SHA-256 完全匹配，SQLite 原文位置 239、书签位置 239，原生阅读器实际可打开；[Mac 实装截图](native/android/验收/2026-12-28/真实Android至Mac双向/mac-reader.png)。读回脚本输出 `MAC READBACK ANDROID POSITION 1223 BOOKMARKS 865,873,1223 PASS`、`MAC ANDROID ORIGINAL READBACK PASS 29629 B OFFSET 239 BOOKMARK 1` 并退出 0。

因此当前 Mac 与 Android 最新候选在同一真实账号、系统/模拟器两套独立书库的原书双向、阅读进度、书签新增/删除以及清单与后台数据对账已实际通过。模拟器系统无响应通过保留数据和更换渲染/CPU 配置恢复，本轮未发现需更改产品代码的同步缺陷。正式 Android 签名、实体设备及 iPad、Windows 独立验收仍按原发布门槛单列，听书继续冻结。

#### 真实账号既有 25 项待处理专项核对

使用同一 macOS 已安装候选和独立验收书库重新启动应用，核实真实账号并发起原生同步，账户界面返回「同步完成」。逐项提取原生同步清单的 `missing:<bookID>` 标识及状态，与同步后持久化的服务端逻辑账本核对：41 条云书目中恰有 25 条 `hasOriginal=false`（17 TXT、4 PDF、4 EPUB），原生清单 25 个标识与账本集合完全相同，每条均为「待处理 / 缺少原书 / 请在拥有原书的设备同步」。出站操作 0、冲突 0。服务端 `book.upsert` 默认保留既有原书标记或置 false，原书上传须通过内容校验并完成对象及数据库提交才置 true。因此这 25 条是原书可用性缺口，现有证据未显示读记同步失败。

只读检查当前机器的 SeaReader 本地书库、下载目录、Debug 书库及系统 Downloads 下 TXT/PDF/EPUB 文件，按实际文件 SHA-256 确认 11 条（7 TXT、3 EPUB、1 PDF）有完全匹配的本机原书，余 14 条未找到匹配源文件。日常使用书库的自动原书备份授权未设置，当前账本不能还原每条书目具体历史设备的未上传原因；未自动更改用户设置或读记。含私人书名与完整摘要的逐项明细保留在本地发布验收目录，不进入版本库。下一步仅在用户明确授权后补传匹配的原书，再从真实账号独立书库读回核对。

### 正式应用目录更新及候选包复核（2026-12-28）

重新核对 `/Applications/SeaReader.app` 的主程序，发现仍是旧构建 `618830dd464859f99fd0ce93697721b04fb2abceebd71917e3f1ceb6170afcea`。此前的真实账号端到端验收使用当前 DMG 的独立安装副本。本轮从当前 DMG 只读挂载、复制应用，通过严格深度签名及主程序摘要核对后，更新 `/Applications/SeaReader.app`，以隔离空书库实际启动并通过原生书架同步入口可访问性断言（`NATIVE_LIBRARY_LAUNCH_PASS`）。正式应用目录主程序 SHA-256 `9da539c306cc9cddc471ce8090a24ce46d01f4c9e64699c420037c1e5947ff20` 与上述已实装真实账号验收候选一致。未打开或改写日常使用书库、未变更账号及其备份授权；旧应用副本和临时安装书库在通过后由 scratch 回收。

本轮五份候选归档 SHA-256 与当前汇总表完全一致，`scripts/with-scratch.sh python3 -B native/tests/verify_mobile_handoff.py` 实际退出 0（20 个 Apple 文件、两份 Android 包、重新生成的多语言和混合共享真机样书清单完全匹配）。独立清理预览没有过期 scratch 或可移除的候选归档，两份已固定 Android 候选保留。

远端 `origin/codex/windows-native-acceptance` 经 fetch 仍为 `4bf4b6ba`，尚无可审核的新一键同步阶段。本机复查签名身份仍为 0、Apple 和 ADB 均无实体设备连接；继续等待对应独立阶段及实体设备条件。25 项原书缺失明细已核对，11 项原书补传等待用户独立授权，余 14 项须找回匹配文件。

### Apple 小屏连续文件 OCR 再诊断（2026-12-28）

本轮首先尝试把 OCR 的 SwiftUI 文件选择器临时替换为书籍导入使用的 UIKit 文档选择器（只读访问图片），iPhone SE/iOS 18.1 Release 构建成功，但实际系统选择在第一次图片选择之前失败：文件夹单元格已显示，点按其中心后仍停留「我的 iPhone」，未进入 OCR。该试验产品改动已完整撤回，当前发布包不变。

随后依据失败树中真实目录图标及图片缩略图坐标调整验收驱动：网格点按图标中心，文件夹仍在原位置时有限重试，文件选取仍要求系统单元格消失及原有实际识别、错误、复制、独立剪贴板断言。使用当前产品源码执行 `python3 -B native/tests/verify_apple_ocr_files.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`，Release 构建成功，实际点按目录图标打开夹具，第一张图识别和点击复制通过（`APPLE_MULTILINGUAL_OCR_TEXT_COPIED`）；第二次选择空白图时系统 Files 仍未返回。两次实际点按对应同一缩略图中心，最终截图仍显示三项原生文件，测试退出 1，未执行损坏图及独立剪贴板读回。这进一步明确当前失败发生在系统图片选择环节，尚不能确认产品 OCR 回调或识别故障；需实体小屏系统或稳定的系统选择环境重验连续操作。两次独立测试设备及 scratch 均已清理，失败代表截图与日志留在 `release/device-acceptance/ios-ocr-folder-thumbnail-diagnostic-20261228/` 和 `release/device-acceptance/ios-ocr-native-picker-diagnostic-20261228/`。Windows 独立远端再次核对仍为 `4bf4b6ba`。听书保持冻结。
