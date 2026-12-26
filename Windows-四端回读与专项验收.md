# Windows 专项验收与四端回读

[Windows R2／R3 候选](release/SeaReader-Windows-R23.zip) 的应用代码和 ZIP 未改动。SHA-256 复核为 `7F14686A58BA2F81E8FBB5FC193532C0DC5911A2058EA60600B8CD2CC14DD0C2`。听书保持冻结。本次增量包含验收工具、测试与记录。

## 四端回读

[一个入口](native/tests/Check-Windows.ps1)运行 [four-platform](native/tests/FourPlatformSmoke.cs)。在 Windows 11 x64 的 PowerShell 7 中，从仓库根目录执行。要求 .NET 10 Windows 桌面 SDK。入口会自动创建和清理临时工作区，无需真实用户书库或其他端设备。

```powershell
pwsh -NoProfile -File native/tests/Check-Windows.ps1 -Modes four-platform
```

同时核对脚注、插图、输入及辅助信息时可用下列命令。默认从源码构建。已有解压后的候选目录可通过 `-PackageDirectory` 指定，SDK 未加入 PATH 时传入 `-Dotnet`。

```powershell
& ./native/tests/Check-Windows.ps1 -Modes four-platform,reader-special
```

| 目标 | 核查方式及边界 |
| --- | --- |
| Windows | 调用真实 LibraryStore、JSON 写入器与恢复器。每组新库导入同一原书、恢复两次、重建 Store 读取记录并再导出。 |
| macOS | 依据 WindowsReadingData.swift、WindowsMigration.swift、LibraryStore.swift 校验本组涉及的 v1 字段、位置和保留原始锚点的回传形式。没有 macOS 新导出样本，没有启动 Swift。 |
| iOS | 按 MobileExchange.swift 模拟流式 EPUB 上下文和固定 EPUB 物理页回传。另用已有 from-ios.json 实测 Windows 导入。 |
| Android | 按 ReadingExchange.kt 模拟上下文、页号回传，使用相同原书的已录制 Android 选区。另用 from-android.json、from-android-annotation.json 实测 Windows 导入。 |

[候选包日志](release/windows-r23-evidence/supplement/four-platform.log)和[源码复验](release/windows-r23-evidence/from-source/results.log)均通过。TXT、流式 EPUB、PDF、固定 EPUB 对应四套口径，16 组 Windows 恢复及再导出均通过。另有 3 份[移动端样本](native/tests/FormatFeed/epub-exchange)通过重复导入，工具拒绝 6 个错误物理页锚点。没有运行 macOS、iOS、Android 客户端。相同表示会复用 Windows 导出，本轮计数不能解释成 16 次独立原生互操作。

- 用 SHA-256 匹配原书。TXT 恢复到偏移 8。流式 EPUB 第二章按唯一原文定位，Android 记录的 UTF-16 区间 23..55 恢复为 Windows 24..56，逐字比对选区。
- PDF 和固定 EPUB 核对原书存在第二页、页号有效。固定版移动端回传第二页，不要求复原跨设备视口比例。
- 重开后检查书签及多语笔记唯一、引用与下划线保留。非法页号、布尔页码、小数页码及越界坐标由工具校验。范围限固定样书和这些字段，未覆盖所有 v1 扩展字段或每个解析器的异常处理。
- Apple 原生复验已留在[下次 Mac 交接](Windows-Mac-回读开发测试交接.md)，不触发 Apple 工作流。

## Windows 专项

| 项目 | 结果与证据 |
| --- | --- |
| 脚注和插图 | [通过](release/windows-r23-evidence/supplement/reader-special.log)。普通链接与脚注分离，阿拉伯语方向、粗体、斜体及返回链接过滤正确。核对插图替代文本、缩放按钮无障碍名称和快捷键。 |
| 输入与显示 | 高分辨率 Ctrl 滚轮、水平平移、模拟 WPF 双触点缩放、兼容事件去重、释放捕获、192 DPI 下缩小窗口并恢复适配均通过。设备有 HID 触摸板，只有一块活动屏幕。尚未完成实体手势、跨屏 DPI、讲述人实际播报。 |
| 翻译 | [首轮](release/windows-r23-evidence/translation-directions.log)通过中英双向、日译中、英译日和中译日，日译英首次模型安装失败。[空目录重试](release/windows-r23-evidence/translation-retry.log)安装和推理均通过，返回 “This is a book.”。六方向均在安装后以 install=false 调用包内组件。未确定首次失败原因，单句结果不代表翻译质量评测。 |
| 真实登录页 | [Windows CI #262](https://github.com/matthewdailytools/seareader/actions/runs/51884702152/job/160412041274) 在临时 Windows Server 2025 上从 b9383956 构建并验证。真实 WPF 入口发起授权，兑换等待返回 HTTP 202，Edge 渲染 WorkOS 测试租户登录表单，取消后无账户、无凭据、同步不可用。 |
| 登录后同步 | CI 的授权完成、指定 TXT 下载及服务器撤销步骤跳过。需 GitHub 手动调度、指定测试 Worker 版本、预置 TXT 的标题、摘要、续读和书签位置，以及测试账户持有人完成授权。此前[本地 Worker 记录](release/windows-r23-evidence/unified/windows-cloud-worker.log)单独保留。 |

四端工具 31e095b7、阅读专项 b9383956、真实原文和页数断言 28000bfa、多模式参数修复 d2afaaa0。PowerShell 直接传多个模式曾被转换为空格拼接的字符串，修复后以数组接收并在转发前统一合并，原失败命令复验通过。候选包和本地日志保留在 release，源码与报告在工作分支备份。

## Windows 辅助功能和输入复验

翻译窗口为源语言和目标语言下拉框显式提供本地化的 UI Automation 名称。翻译恢复探针加载与应用启动相同的界面语言资源，通过 WPF 自动化提供程序核对两个控件的确切名称和错误状态的礼貌级别实时区域。首次探针把标签和选中项合在一个断言中，且未加载界面语言资源。该次失败无法独立定位到应用标签。

应用修订为 `c5e4e35f`。从源码发布应用并覆盖临时解压的候选副本，翻译恢复、脚注和插图、PDF 搜索和触控板缩放、全屏导航四项通过。[复验汇总](release/windows-r23-evidence/accessibility-fixed/results.log) · [辅助功能日志](release/windows-r23-evidence/accessibility-fixed/reader-translation-recovery.log)

已验证软件输入链路与单屏 192 DPI。实体触控板、跨屏 DPI、讲述人播报仍需相应设备或人工操作。线上同步仍需测试账号授权及预置样书。此轮修复随源码交付，已有 R23 ZIP 仍为此前验收版本。听书继续冻结。

## R23 便携包更新

当前 [R23 便携包](release/SeaReader-Windows-R23.zip) 含应用修复 `c5e4e35f`，大小为 184,884,530 字节。SHA-256 为 `4E7525ED56E6E59DB7DCEF936539B60C42B81CEC4827CCEEE26DAB8C15371E5A`。[校验文件](release/SeaReader-Windows-R23.zip.sha256)

从最终 ZIP 解压复验，便携启动、多窗口、退出与冷开回读检查通过。原 34 个模式加上四端回读与阅读专项全部通过，共 36 项。日志中的 36 份 DLL 摘要一致。验证后替换交付归档并重新校验摘要。[便携启动](release/windows-r23-evidence/c5e4e35f/portable.log) · [回归汇总](release/windows-r23-evidence/c5e4e35f/results.log)

本轮再次验证了翻译下拉框的 UI Automation 名称、状态实时区域、模拟触控板和单屏 192 DPI。实体触控板、跨屏 DPI、讲述人播报与线上授权后同步仍待具备实机或测试账号条件。听书保持冻结。

旧 R23 包及其摘要保留为当前版本的一个回退候选。下一次替换 R23 时，发布流程负责核对新归档和回退包，再处理本轮候选。[回退包](release/SeaReader-Windows-R23-rollback-5f848746.zip)

## 中英日辅助功能补测

从已发布的 R23 ZIP 解压复测。翻译弹窗保持打开，依次切换中文、英文和日文。UI Automation 提供程序在三种语言下均返回两个下拉框的准确名称，原选项保留，错误文本可读取并保持礼貌级别实时区域。翻译恢复、OCR、脚注与插图、PDF 搜索、双页缩放和全屏导航共六项通过。本轮只增加验收断言，复测归档摘要与交付包一致。[复验汇总](release/windows-r23-evidence/locale-accessibility/results.log)

## 已安装 R23 生命周期复验

使用当前用户本地应用目录中的 R23 可执行文件，启动独立书库的真实进程。通过命令行打开 TXT，验证首次导入、首屏显示、Page Down 翻至 MARKER-00008、关闭到进程退出码 0。重启并再次打开原书后，可见正文与退出前一致，书库只保存一本原书。正常打开的用户实例仍在运行。

首次探针在阅读窗口就绪前发起导航，并读取整个自动化文档范围。复验在启动时为翻页留出有限重试时间，并直接读取 UI Automation 可见范围。安装版续读、阅读专项、PDF 搜索与模拟触控板、翻译窗口中英日读屏接口共四项通过。本轮增加验收工具，未发现应用代码故障。实体触控板手势与讲述人实际播报仍待人工验证。[结果](release/windows-r23-evidence/installed-final/results.log) · [续读日志](release/windows-r23-evidence/installed-final/installed-resume.log)

## 实体触控板与讲述人实机验收

使用已安装的 Windows R23，在独立测试书库打开 `R23 input acceptance`。用户亲手操作实体触控板，对双指滚动与捏合提示反馈「正常反应」。用户对讲述人实机播报反馈「正常」。本次按用户反馈通过，未采集录音，也未记录逐字播报内容。未报告需修复的问题。听书维持冻结，Apple 原生回读留到下次 Mac 开发。跨显示器 DPI 和真实账号授权后的线上同步待验收。
