# Windows R2／R3 实施与验收

本轮按 [对齐计划](Windows-macOS-alignment-plan.md) 的 Windows 11 x64 范围执行。只使用当前格式与新书库。听书冻结，无新增入口、语音组件、状态或交换字段。Apple 原生回读仍按 [Mac 交接记录](Windows-Mac-回读开发测试交接.md) 执行，本轮没有启动 Apple 测试。

最新补充结果见[四端回读与 Windows 专项验收](Windows-四端回读与专项验收.md)。

## 最终统一测试

2026-12-22 在 Windows 11 x64 上完成开发与修复后，从最终 ZIP 重新解压并串行执行 **34 项，34 项通过**。[统一汇总](release/windows-r23-evidence/unified/results.log) 与 [测试探针构建记录](release/windows-r23-evidence/unified/build.log) 保留在本机。逐份确认 34 个独立日志均加载同一个候选 DLL，调度器退出码全部为 0，总流程退出码 0，本次 scratch 已清除。下方分轮失败记录用于保留修复过程。

统一入口为 `native/tests/Check-Windows.ps1`。在 `scripts/with-scratch.py` 包装的 PowerShell 会话内解压候选至 `$env:SEAREADER_SCRATCH/pkg`，以此路径为 `-PackageDirectory`，把 SDK 和该目录加入本次进程 PATH。传入以下 `-Modes` 值即可复现。需要网络下载按摘要校验的 Kindle 样书，Worker 依赖使用 npm 缓存或注册表。

```text
fullscreen-navigation,ocr-language,library-transfer,library-recent-focus,home-reading-goals,epub-series,library-series,reader-navigator-dock,novel-contents,search-continuation,printed-page-selection,vertical-reflow,vertical-blank-page,vertical-printed-search,vertical-search,mixed-flow,pdf-search,extra-formats,kindle-formats,print-replica,deep-txt-resume,horizontal-spread-language,display-awake,animated-turn,spread-resize,library-cloud-account,library-reading-data,multilingual-reader,windows-cloud-worker,large-txt,language-startup,vertical-language-startup,startup-spread,translation-recovery
```

## 开发与覆盖范围

| 范围 | 实施及复核 | 回归入口 |
| --- | --- | --- |
| R2 阅读工具 | 书库、阅读器共用三语设置。OCR 与翻译默认值按库写入同一个偏好项，拒绝相同的显式语言对。关闭后丢弃结果，取消图片加载不替换旧图，模型缺失提示可重新安装。 | fullscreen-navigation、ocr-language、translation-recovery |
| R2 阅读辅助 | 保留脚注正文与链接识别、术语检索、插图缩放和关闭后回到来源的既有实现。 | epub-series、fullscreen-navigation。未逐个实测作者自定义脚注样式及多点缩放。 |
| R3 排版和位置 | 复用横竖混排、空白页、深层续读、PDF 搜索与原页定位、跨章导航及重排。 | multilingual-reader、mixed-flow、vertical 系列、pdf-search、startup-spread、spread-resize、large-txt |
| R3 书库和下载 | 预览翻页失败恢复章节、屏号与正文，导入期间禁止并发翻页，按首段方向显示预览。书架焦点、书系和重读沿用已有实现。 | library-transfer、library-recent-focus、home-reading-goals、library-series、kindle-formats、print-replica、extra-formats |
| R3 窗口和输入 | 阅读工具窗口响应主题与高对比变化，按显示器工作区约束尺寸，Esc 关闭，翻译状态通知读屏。保留分离导航、全屏与精确触控板处理。 | reader-navigator-dock、fullscreen-navigation、language-startup、vertical-language-startup、pdf-search |
| 数据、账号与同步 | 没有改动当前交换协议、同步端点或凭据存储。 | library-reading-data、library-cloud-account、windows-cloud-worker，使用独立书库和本地服务。 |

## 分轮证据

- [首轮汇总](release/windows-r23-evidence/suite/results.log) 使用源码构建及 R1 包内组件，32 项中 29 项直接通过。Kindle 缺少输入文件，两项启动测试在窗口切换时读取了已失效的 UI 自动化元素。已复用便携包校验过的固定版本样书下载流程，窗口失效时在原超时内重新枚举。
- [中间候选](release/windows-r23-evidence/portable/results.log) 通过 Kindle、OCR、全屏和完整启动双页测试。订阅用例一次在回环 RSS 的回车订阅步骤超时，保留失败日志。此后实测空模型目录发现翻译组件返回中文错误，已补齐 Windows 映射及真实进程的取消、关闭专项。
- 使用临时目录生成和解压。首轮长路径 Print Replica 文件导致清理失败，自动审批拒绝手动递归清理，残留目录为系统临时目录下的 `seareader-scratch-b530817f19d826b5.fje089w3`。清理修复 `02b173f3` 已用超过 260 字符路径验证，子进程返回 0、7 时均保留正确退出码并清除新目录。
- Windows 11 家庭中文版，.NET SDK 10.0.404。没有关闭输入法。构建仍有 `LibraryStore.cs:173` 的 CS8604 警告。自动化手势不能确认实体触控板体验，跨屏 DPI、真实读屏、完整线上授权仍需专项验收。其余翻译方向已在补充测试中覆盖。

## 最终候选

[Windows 11 x64 便携压缩包](release/SeaReader-Windows-R23.zip) 共 184,884,389 字节。[SHA-256 文件](release/SeaReader-Windows-R23.zip.sha256) 与重新计算的归档摘要一致。

- 归档 `7F14686A58BA2F81E8FBB5FC193532C0DC5911A2058EA60600B8CD2CC14DD0C2`。
- 应用 `SeaReader.dll` 为 `5174B88308D4AF66362F3ACCCE54B9134E2D9D914AAF7B6235300FFCDE6566C9`，代码与探针对应 `5f848746`。归档、原始日志和 R1 回退包保留在本机 release 目录，Git 仅存代码与记录。
- 使用校验过的原 R1 归档提供运行时、OCR 与本地翻译等组件，在 scratch 内以 win-x64、Release、AppRelative runtime 重新发布应用并覆盖临时副本，重新压缩。四份翻译脚本与当前源码一致。便携包检查通过 x64、三份 OCR 模型、Node 与 ONNX 加载、双开转交、关闭与恢复书库、最后窗口退出和两书重启回读。
- [候选专项](release/windows-r23-evidence/final/results.log) 通过中英日启动、竖排冷开、缺书回退、订阅、Kindle、OCR、全屏。翻译专项首次在 UI 自动化点击执行前检查空状态，随后改为等待非空结果，并同步触发取消和关闭场景。[复测](release/windows-r23-evidence/recheck/results.log) 通过翻译、Print Replica 长路径及订阅。详见 [翻译恢复日志](release/windows-r23-evidence/recheck/reader-translation-recovery.log)。
- 另用归档中的 `local-worker/node.exe` 运行 `native/worker/translate.mjs`，在独立空目录安装 en→zh 模型后以 `install=false` 处理 “This is a book.”，返回“这是一本书”。进程退出码 0。依赖提示 MarianTokenizer 暂无快速分词器支持，结果可能有偏差。该次检查覆盖实际组件和单句，不衡量整体译文质量；临时模型已随运行清除。
