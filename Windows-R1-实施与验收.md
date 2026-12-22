# Windows R1 实施与验收

本轮按[已批准方案](Windows-macOS-alignment-plan.md)交付 Windows 11 x64 核心阅读与数据可靠性候选。使用独立新书库，兼容其他端当前格式，不承担旧 Windows 数据迁移；听书在后续迭代补齐。

## 实施基线

- 开始实施的提交：`10d36e93`；macOS 最近功能修改为 `18b05b25`。
- 本机：Windows 11 家庭版中文，系统版本 `10.0.26300`，x64。
- 构建：缓存 .NET SDK `10.0.404`，桌面运行时 `10.0.15`，Visual Studio 2022 Build Tools、MSVC 19.44、Windows SDK 10.0.26100。
- 当前文件交换契约：`seareader.windows.reading-data`、`version: 1`；云端使用现有 `/api/v1/`。兼容性按当前字段与位置语义验证。

## 已实现变更

- 默认书库改为 `%APPDATA%\SeaReader-Windows`，不会自动读取旧 `%APPDATA%\seareader`；保留 `SEAREADER_DATA_DIR` 显式覆盖入口。
- 账户恢复失败后提供「重试恢复登录」。重试沿用已有会话，恢复完成前隐藏部分云端记录和同步入口，避免误以为已完整恢复；凭据不被重写。
- 撤销设备前复核账户与选中行，成功后移除该行并显示结果，不依赖第二次列表请求才能反馈成功。
- 新增 `native/tests/Check-Windows.ps1`，自动通过 scratch 入口构建、生成样书并运行原生窗口回归。支持检查现有便携包；日志仅在显式指定证据目录时保留。
- 发布与源码检查在临时源码副本编译，禁用后台 .NET 编译服务。Kindle 组件在共享 scratch 下使用短目录，避免 MSVC 跟踪文件超过路径限制。

## 验证记录

初始源码 Release 构建通过，仍有一项原有 `LibraryStore.cs` 可空性警告。以下结果针对同一候选应用 DLL，SHA-256 为 `4FFC0B8153F7A9EC01076706447431CF53503DC08FFD736EBD58FBD00446DE74`。

| 检查 | 结果与边界 | 证据 |
| --- | --- | --- |
| 原生账户与凭据 | 通过恢复重试、重复网络失败、文件锁定、撤销、离线退出、账号隔离和固定 EPUB 同步位置检查。 | [账户日志](release/windows-r1-evidence/core/library-cloud-account.log) |
| 当前跨端数据 | 通过 iOS／Android TXT 与 EPUB 样本导入、同原文去重、偏移重定位、重复导入，以及 Windows 文件面板导出。 | [交换日志](release/windows-r1-evidence/core/library-reading-data.log) |
| 六语阅读 | 通过六语 TXT／EPUB、Big5、RTL、竖排、末页恢复和竖横混排检查。 | [六语日志](release/windows-r1-evidence/core/reader-multilingual.log) |
| PDF 搜索与返回 | 通过原文定位、搜索取消与页内视口恢复等专项。 | [PDF 日志](release/windows-r1-evidence/core/reader-pdf-search-history.log) |
| 竖排、原书页码、混排、全屏和扩展格式 | 原始五项在探针关闭输入法时通过；修复探针退出流程后，五项已全部在输入法开启时复验通过。 | [原始版式结果](release/windows-r1-evidence/layout/results.log)、[开启输入法回归](release/windows-r1-evidence/ime-regression/results.log)、[混排与扩展格式](release/windows-r1-evidence/ime-layout-remaining/results.log) |
| 隔离探针开启输入法 | 两次竖排搜索都完成断言、记录 dispatcher 退出 0，随后进程返回 `-1073740791`（`0xC0000409`），仍判失败；原始失败保留；后续原生栈与修复复验见下节。 | [首次结果](release/windows-r1-evidence/core/results.log)、[独立复验](release/windows-r1-evidence/vertical-ime/results.log) |
| 真实应用竖排生命周期 | 不设置关闭输入法标志，直接启动便携包；通过开书、重复文件转发、最小化恢复、分窗关闭及重启，应用进程正常退出。 | [应用生命周期](release/windows-r1-evidence/vertical-app-lifecycle.log) |
| 包与窗口 | x64、OCR 模型、打包运行时、Node／ONNX 加载、双实例转发和标题栏专项通过；组合脚本的云服务安装被中断，不将整次运行记通过。 | [便携包记录](release/windows-r1-evidence/portable-package.log) |
| Windows 与本地云服务 | 独立复验通过两套原生会话的授权回调、D1／R2、原书传输、进度与书签双向同步、冲突处理和退出；不使用线上账号。 | [云服务结果](release/windows-r1-evidence/worker/results.log)、[完整日志](release/windows-r1-evidence/worker/windows-cloud-worker.log) |

独立新库的账号测试不访问真实线上账号。文件交换测试验证 Windows 一侧的当前样本与导出，尚未在本机执行 macOS／iOS／Android 原生反向回读。

新检查入口已验证无效模式失败退出后的 scratch 清理。源码副本构建及失败测试也已清理。Kindle 短路径与关闭 MSBuild 节点复用的独立复验成功，运行结束后没有留下本轮目录或 MSBuild 节点。窗口测试也已改为用 Job 对象管理 WebView2 子进程，防止失败清理与浏览器退出竞争；最早几次诊断残留见下文。

云服务功能通过后，包装器曾因一个探针 DLL 的短暂共享锁而清理失败，功能结果与整轮退出结果分别记录。共享包装器现对 Windows 的 `PermissionError` 进行有上限的清理重试，持续失败仍抛出异常；POSIX 行为不变。`scripts/test_with_scratch.py` 的 Windows 真实文件锁用例通过，测试总计 5 项、3 项因平台跳过；两项实际执行均通过。

修正后已再跑完整 Windows／本地 Worker 联测：功能通过、顶层包装器退出码为 0，最后一次运行目录 `seareader-scratch-b530817f19d826b5.th2akuq5` 随运行清理。早先清理失败的运行不据此改记通过。

云服务首次安装依赖受 `workerd` 下载阻塞，已中断原尝试。随后从镜像获取锁定版本 `@cloudflare/workerd-windows-64@1.20261207.1`，按 `website/package-lock.json` 的完整性字段校验后加入 npm 缓存，最终以离线依赖安装完成上述联测。没有更改依赖版本、跳过完整性校验或访问真实授权服务；测试入口增加了缓存优先、下载超时与重试限制。

## 候选交付

- [Windows R1 便携候选](release/SeaReader-Windows-R1.zip)，184,882,138 字节，解压后运行 `SeaReader.exe`。这是内测候选，不代表所有对齐项目已验收。
- [归档 SHA-256](release/SeaReader-Windows-R1.zip.sha256)：`3876e1cb789cf17ab0c4790de856354bcd1b196d4fe1007e1078fab6ef72b2dd`。
- 归档包含 2,083 项，已检查不含用户书库、书籍目录或云端凭据。候选应用源码对应 `f59a2573`；之后的测试入口修正不改变归档内应用代码。
- 已备份阶段：账户修复 `e3fe9eb0`、构建隔离与独立书库 `f59a2573`、探针归属与清理重试 `c309af19`。源码与本 Markdown 在工作分支备份，归档和 `release/` 中的日志保留在本机，未作为 Git 大文件上传。

## 复验入口

```powershell
pwsh -NoProfile -File native/tests/Check-Windows.ps1
```

使用缓存 SDK 时传入 `-Dotnet <SDK目录中的dotnet.exe>`。针对已解压候选传入 `-PackageDirectory <目录>`，避免重新构建应用；`-Modes` 可指定账号、数据交换、六语、PDF 搜索和竖排等专项。

早期版式复验曾使用 `SEAREADER_VERIFY_WITHOUT_IME=1`，只影响探针自己的 UI 线程。修复后的验收不设置此变量；输入法开启的原始失败与后续正常退出结果分别保留。真实应用生命周期复验没有设置此变量，使用原书元数据标题「港の縦書き日誌」定位窗口，避免文件名在异步读取元数据后变化造成误判。

需要保存证据时显式指定 `-EvidenceDirectory release/windows-r1-evidence/<检查组>`。该目录保存当前 R1 的诊断与验收日志，由本验收文档维护；候选被后续已验证版本替换时，连同交付候选一起复核保留必要证据。临时书库、样书、解包和编译输出不保留。

MSBuild 节点复用参数的含义见 [Microsoft 命令行参考](https://learn.microsoft.com/en-us/visualstudio/msbuild/msbuild-command-line-reference#switches)。本轮使用禁用复用的参数并实际复验清理结果。

## 本轮边界

当前 Windows 单机测试不能替代其他端实际导入 Windows 导出文件的原生回读，也不能替代实体触控板、多屏 DPI 和真实托管账号登录。对应证据须分别登记，未执行的场景保持待验收。

输入法开启的隔离探针退出异常已通过独立 STA 线程清理修复，证据见下节。真实应用生命周期此前已通过；实体设备上的输入法候选窗、触控板和多屏 DPI 仍属于单独的设备验证。

首轮打包曾遇到 MSVC 路径过长及编译服务占用 scratch；已调整构建流程。自动审批拒绝删除最早失败运行的目录，理由仅为 `blocked by policy`：`release/seareader-scratch-b530817f19d826b5.5n2orv8b`。其内容为编译器临时加载缓存，不属于交付包，尚需清理；没有删除共享 SDK 或依赖缓存。

早期诊断还曾在 `%TEMP%` 下留下 `seareader-scratch-b530817f19d826b5.v7iyi7jh` 的 MSBuild 临时目录、`seareader-scratch-b530817f19d826b5.kjexgszd` 的 WebView2 临时数据，以及 `seareader-scratch-b530817f19d826b5._r6hgist` 的被占用探针 DLL。后续已关闭本轮创建的复用编译节点，给探针增加子进程归属，并增加 Windows 清理重试；这些早期残留不属于交付内容，需后续按确切路径复核清理。

## R1 收尾：输入法退出与原生反向回读

原始 `0xC0000409` 转储显示 `FAST_FAIL_FATAL_APP_EXIT`，栈经过 `wetype_tip`（本机微信输入法 3.0.3.11）、`msctf!TF_CanUninitialize`、WebView2 和 `LdrShutdownProcess`。这将失败定位到进程卸载阶段的输入法／WebView2 清理链路，不能仅凭此栈认定某个组件存在独立缺陷。[原生栈](release/windows-r1-evidence/ime-diagnostic/native-stack.log)保留供复现。

探针改为在独立 STA 线程创建并运行 WPF，等待该线程结束后再退出宿主进程，让线程清理发生在进程 DLL 卸载前。探针采用 Windows GUI 输出类型；应用包代码和输入法设置未更改。可选 ProcDump 诊断入口始终报告非验收结果，不能借调试器将失败记成通过。`AnalyzeWindowsDump.cpp` 使用 Windows SDK 与系统 DbgEng 只读查看转储。

输入法开启、未设置 `SEAREADER_VERIFY_WITHOUT_IME` 的验证：

- 竖排搜索连续三个冷进程均通过，进程退出码为 0：[第 1 次](release/windows-r1-evidence/ime-owned-sta-1/results.log)、[第 2 次](release/windows-r1-evidence/ime-owned-sta-2/results.log)、[第 3 次](release/windows-r1-evidence/ime-owned-sta-3/results.log)。
- 原书页码搜索、PDF 搜索与全屏导航均通过，顶层 scratch 包装器退出 0：[结果](release/windows-r1-evidence/ime-regression/results.log)。
- 混排与扩展格式通过：[结果](release/windows-r1-evidence/ime-layout-remaining/results.log)。上述三轮运行目录均已核对清理。修复提交 `3c891d19` 已正常推送并核对远端。

其他端原生反向回读已加入专用 CI：Windows 原生库生成 TXT、流式 EPUB、PDF、固定 EPUB 的原书与 JSON；macOS、iOS、Android 分别通过实际库执行导入、重复导入、重开与再次导出，检查原书身份、位置映射、书签及多语言标注。Windows 导出已通过；Android 已有原生通过结果，Apple 保持待验收。用例入口提交为 `f2bd51b3` 与 `2a103b24`。

第一轮原生 CI 的 Windows 导出通过；Android 实际执行到固定 EPUB 时报告无法映射位置，macOS 因共享环境定义与动画数值类型编译失败，iOS 因前置失败未执行。修正提交 `b466e0bc`：提取 macOS 共享环境定义、统一动画数值类型；Apple 与 Android 的固定 EPUB 导入器将合法 `native-page-view` 视口锚点映射到同一原书页，拒绝越界页、布尔／小数页码及非法坐标。跨设备只承诺原书页相同，不承诺复制 Windows 的窗口滚动比例。其他端需要包含此修正的版本；旧版本的固定 EPUB 视口映射缺口不能记为兼容通过。

原生回读增强为重开后检查实际续读位置：TXT 原文偏移 8、EPUB 第二章唯一原文、PDF／固定 EPUB 第二页。Android 已通过重复导入、实际续读位置与书签／标注再导出；Apple 未完成。见[该轮流水线](https://github.com/matthewdailytools/seareader/actions/runs/50997867314)及[Android 摘录](release/windows-r1-evidence/android-native-roundtrip.log)。

用户随后要求先完成 Windows 全面对齐开发（包含听书及 R2／R3）再统一测试。针对 Xcode 选择的后续运行 `51000523979` 已取消，专用流水线改为手动触发；不再继续本轮 Apple 验收。平台信息、实际样本、未验收项和重跑方式见[下次 Mac 开发测试交接](Windows-Mac-回读开发测试交接.md)。原 R1 便携候选保持不变，不代表新扩展范围已完成或通过。
