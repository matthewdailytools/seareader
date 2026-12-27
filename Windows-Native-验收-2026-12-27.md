# Windows Native 同步与验收

## 环境与源码

- Windows 11 家庭中文版 26H2 x64，构建号 26300.10251。PowerShell 7.7.0，Python 3.11.9，Node.js 25.1.0。打包使用 .NET SDK 10.0.404、内置 .NET 和 Windows Desktop Runtime 10.0.15，以及本机 Visual C++ x64 运行库。Kindle 组件使用 Visual Studio 2022 MSVC 19.44 和 CMake 4.4.3 构建。
- 工作分支为 `codex/mobile-native-acceptance`，远程为 `git@github.com:matthewdailytools/seareader.git`。预检时工作区 HEAD 为 `a0c7fa5f2024a126ff7c029c20a56f56ccee58aa`，已有暂停的最近同步补丁、项目文件行尾变化和一份未跟踪文档。
- 执行中抓取远端后发现领先 31 个提交。最终候选从 `06e57651f978486269bdc1d8e84ac5a8c2221aa1` 隔离导出构建。该版本已包含 Windows 云书架、传输、状态与阅读焦点更新，与 `7cf2ada5` 的 Windows 应用、翻译组件、Worker 源码相同。旧工作区改动未进入最终应用。本机未运行 Apple 或 Android 客户端。
- Windows 样书由仓库探针生成或按固定摘要取用。OCR LFS 二进制与模型使用本机已物化的相同 Git 内容，锁定的 Node 依赖复用本机缓存。R23 旧归档以 SHA-256 `4E7525ED56E6E59DB7DCEF936539B60C42B81CEC4827CCEEE26DAB8C15371E5A` 核实后用于升级测试。

## 执行命令

以下命令在以 `python -B scripts/with-scratch.py --publish-in release pwsh -NoProfile -EncodedCommand <脚本>` 启动的独立 PowerShell 进程中运行。源码快照用 `git archive 06e57651` 创建，复制与该提交指针相同的本地 OCR LFS 文件后进入快照。临时输出均在 `SEAREADER_SCRATCH`，仅归档和证据日志发布到 release。

```powershell
& native/package-win.ps1 -OutputDirectory $pkg -VcRuntimeDirectory "$env:SystemRoot/System32"
& native/tests/Test-PortablePackage.ps1 -Archive "$pkg.zip"
[IO.Compression.ZipFile]::ExtractToDirectory("$pkg.zip", $check)
$env:SEAREADER_NATIVE_ROUNDTRIP_OUT = Join-Path $env:SEAREADER_SCRATCH 'windows-native-input'
& native/tests/Check-Windows.ps1 -PackageDirectory $check -Modes 'library-cloud-account,library-reading-data,four-platform,native-roundtrip-export,installed-resume,language-startup,vertical-language-startup,multilingual-reader,vertical-reflow,mixed-flow,printed-page-selection,pdf-search,print-replica,extra-formats,kindle-formats,fullscreen-navigation,reader-special,windows-cloud-worker' -EvidenceDirectory $e
# 升级探针在测试源码副本中启用，旧 ZIP 与新 ZIP 分别解压，复用同一临时书库。
$env:SEAREADER_WINDOWS_UPGRADE_FROM = $old
python -B scripts/with-scratch.py pwsh -NoProfile -File native/tests/Check-Windows.ps1 -PackageDirectory $check -Modes installed-resume -EvidenceDirectory "$e/upgrade"
```

对照轮亦运行了 `Check-Windows.ps1 -Modes library-cloud-account,library-reading-data,windows-cloud-worker` 的源码构建模式，以及同一发布与 18 项归档测试流程。对照组使用 a0c7fa5f 加本机暂停的同步补丁，单独留存，不用于判定最终版本。[对照结果](release/windows-native-a0c7fa5f-evidence/results.log)

## 失败与复现记录

| 阶段 | 首次结果与原因 | 复验 |
| --- | --- | --- |
| 源码构建入口的测试断言 | a0c7fa5f 的裸构建通过。账户模式在固定 EPUB 第 2 张连续渲染断言失败，提示「无法显示当前页面」。源码构建目录与完整便携包的组件集合不同，无法从该次日志确认具体缺失组件。 | 调用同一账户模式加载完整便携包后通过。没有修改渲染代码。[原失败](release/windows-cloud-alignment-a0c7fa5f/library-cloud-account.log) |
| 隔离准备 | 首次导出整个 native 目录后，用 Windows tar 解包在非本机平台的历史验收路径报 `Invalid empty pathname`，尚未构建。 | 改为只导出 Windows 所需的源码、夹具和脚本。 |
| 打包 | 第一次受限导出遗漏 `native/kindle/upstream-cmake/CMakeLists.txt`，`package-kindle-win.ps1:71` 复制时找不到路径。 | 补全 `native/kindle` 后同一脚本构建并打包成功。[首次构建日志](release/windows-native-06e57651-evidence/package.log) |
| 升级测试环境 | 首份最新候选便携启动与 18 项回归通过。升级子步骤再次使用同一个 scratch，`Check-Windows.ps1:67` 创建已存在的 `windows-check` 目录失败。升级进程尚未启动，该归档随 scratch 清理。| 最终发布轮将升级测试放到嵌套 scratch，复测不复用原测试目录。[首次最新候选回归](release/windows-native-06e57651-final/results.log) |

## 最终交付结果

候选为 [Windows Native 06e57651 便携包](release/SeaReader-Windows-Native-06e57651.zip)，184,911,934 字节。SHA-256 为 `0AB7EC39C99002F2E5032F09B1BA7A0B24F29E4B811717575888D93AF0A09C5F`，应用 DLL SHA-256 为 `E2652C40483D4847328ECBB952E750FB6E6AA0A738B2EC510D16F717CBAE3182`。[校验文件](release/SeaReader-Windows-Native-06e57651.zip.sha256)

| 项目 | 结果 |
| --- | --- |
| Windows x64 Release 打包与 ZIP | PASS |
| 便携解压、内置运行时、多窗口、退出与冷启 | PASS |
| R23 → 新候选共用隔离书库 | PASS，旧版写入翻页位置，新版恢复相同可见正文且仅有一本书 |
| library-cloud-account | PASS |
| library-reading-data | PASS |
| four-platform | PASS |
| native-roundtrip-export | PASS |
| installed-resume | PASS |
| language-startup | PASS |
| vertical-language-startup | PASS |
| multilingual-reader | PASS |
| vertical-reflow | PASS |
| mixed-flow | PASS |
| printed-page-selection | PASS |
| pdf-search | PASS |
| print-replica | PASS |
| extra-formats | PASS |
| kindle-formats | PASS |
| fullscreen-navigation | PASS |
| reader-special | PASS |
| windows-cloud-worker | PASS |
| Apple／Android 对本轮新生成 Windows 文件的原生回读 | SKIP，本轮范围为 Windows |
| Windows 使用真实托管账号登录后在线同步及线上撤销 | SKIP，本轮使用隔离 Worker 与测试身份 |
| 正式签名安装、覆盖生产安装、不同 DPI 双屏 | SKIP，本轮验证便携解压及隔离书库升级 |
| 听书 | SKIP，继续冻结 |

- **阅读状态与交换**。续读、书签、批注和高亮，TXT、流式 EPUB、PDF 与固定 EPUB 导出通过。实际导入 iOS、Android 留档样本并验证去重和原文锚点。损坏 JSON、非法固定页锚点、缺失原书与 DRM 标记样本的代表性负例通过。四端工具的 macOS、iOS、Android 格式映射与客户端原生执行分开计。[回归总表](release/windows-native-06e57651-delivery/results.log) · [四端格式工具](release/windows-native-06e57651-delivery/four-platform.log) · [原生导出](release/windows-native-06e57651-delivery/native-roundtrip-export.log)
- **同步**。本地 HTTPS Worker 通过两台设备授权并兑换、原书双向传输、阅读进度和书签同步、离线队列重放、冲突与墓碑审查、退出清理。真实网页登录仅有此前阶段证据，未将它计为新包的线上同步。[云同步日志](release/windows-native-06e57651-delivery/windows-cloud-worker.log)
- **安装与升级**。两个独立解压的版本依次访问同一临时书库，未修改已有安装和个人书库。[便携日志](release/windows-native-06e57651-delivery/portable.log) · [升级日志](release/windows-native-06e57651-delivery/upgrade/installed-resume.log)
- **已有原生兼容证据**。已查询 GitHub，`7cf2ada5` 的 Windows 导出、Android 读回、Apple 读回三个任务均成功。此证据与新包的本机日志分别归档。[原生回读 CI](https://github.com/matthewdailytools/seareader/actions/runs/52064228824)
- 保留最终候选、旧 R23 及本轮对照包供诊断。其他临时归档、生成样书和测试书库由 scratch 包装器清除。本轮没有 Windows 产品代码修复进入交付包，升级探针是验收代码。