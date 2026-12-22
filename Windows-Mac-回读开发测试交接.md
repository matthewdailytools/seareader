# Windows 导出与下次 Mac 开发测试交接

2026-12-22 用户要求先完成 Windows 全面对齐开发，包括听书及 R2／R3，再统一测试。本文留给下次 Mac 开发测试；Apple 项保持待验收，本轮不继续扩展 Apple 修复。

## 当前结论

- 交换格式仍是 `seareader.windows.reading-data`、`version: 1`，不新增私有协议，不兼容旧 Windows 书库。
- Windows TXT、流式 EPUB、PDF、固定 EPUB 的生产库导出已执行通过。Android 原生完成导入、重复导入、重开后的实际位置检查与再导出，四格式均通过。
- macOS／iOS 尚未完成本轮原生回读。第一轮遇到编译问题，第二轮遇到运行器默认 SDK 过旧；后续更换 SDK 的运行按用户最新要求取消，不能记通过。
- Windows R1 包代码未因此改变：应用源码 `f59a2573`，应用 DLL SHA-256 `4FFC0B8153F7A9EC01076706447431CF53503DC08FFD736EBD58FBD00446DE74`。此包不包含接下来 Windows R2／R3 的开发。

## 源码与环境

| 提交 | 内容 | 后续需确认 |
| --- | --- | --- |
| `f2bd51b3`、`2a103b24` | Windows 实际导出与三端原生回读入口 | 使用同一次 Windows 导出产物，不能手工改 JSON 后宣称兼容。 |
| `3c891d19` | Windows 探针独立 STA 线程清理 | 输入法开启下连续三次冷进程与版式回归已通过；是探针修正，不是关闭输入法。 |
| `b466e0bc` | 固定 EPUB 页锚点映射；macOS 共享环境定义与动画类型修正；精确续读位置检查 | Android 通过，Apple 待验收。 |
| `d55e0766` | 选择 Xcode 26.3，补入 `ReaderEnvironment.swift` 的 Xcode 编译引用，并记录编译器版本 | SDK 修正后的 Apple 运行未完成。 |

macOS 运行器为 Apple Silicon、macOS 15.8.3。其默认 Xcode 16.4 无法编译现有 `TranslationSession.cancel` 与 `TranslationError.alreadyCancelled`，即便源码有运行时可用性判断。专用工作流已固定 `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer`；下次在 Mac 上先核对本机安装的 Xcode 与 SDK，不再为旧 SDK 修改翻译产品逻辑。

运行器安装信息：[对应镜像清单](https://github.com/actions/runner-images/blob/macos-15-arm64/20261215.0602/images/macos/macos-15-arm64-Readme.md)。

## 实际样本与位置契约

本机保留该次 CI 实际使用的[四格式原书与 JSON](release/windows-r1-evidence/native-input-ci/)，来源 artifact `17521576490`，下载归档 SHA-256 `da30a4d8ed76f0f7f570ebf55a9facff2cd9ec62bb2ea27b41ccd30adaf88a59`。归档经核验后在 scratch 解包，仅保留验收输入；由本文维护，与本次候选证据一起复核保留。GitHub artifact 只保留 7 天，换机时须重新生成或明确转交这些输入。

| 样本 | 应恢复的位置 | 标注 |
| --- | --- | --- |
| TXT | UTF-8 原文偏移 8 | `Opening`、下划线、多语言笔记 |
| 流式 EPUB | 第二章唯一原文 `The lantern chapter begins here.` | 同一原文选区、下划线、多语言笔记 |
| PDF | 原书第 2 页 | 页笔记 |
| 固定 EPUB | 原书第 2 页 | 页书签与页笔记 |

Windows 固定 EPUB 的本地续读可能为 `native-page-view:{"page":2,"x":0,"y":0.25}`。Apple／Android 应解析并落到同一原书物理页，不将 Windows 窗口滚动比例当作其他端必须复刻的版式。拒绝越界页、布尔／小数页码、非法坐标和不支持的字段。不能通过删除位置或放宽“未映射”断言掩盖缺口。

## 下次 Mac 执行顺序

1. 完成 Windows 全面对齐开发后，固定新的 Windows 源码与候选，重新生成生产库导出。保留原书 SHA、实际 JSON 和版本来源。
2. 在合适的 Xcode 下运行 `bash native/macos/Tests/native-roundtrip.sh <输入目录>`。入口自动使用共享 scratch，检查四格式导入、重复导入、重开实际位置及再导出。
3. 设置 `SEAREADER_WINDOWS_ROUNDTRIP_INPUT=<输入目录>`，使用 `native/ios/check.sh -destination '<实际模拟器目标>' -only-testing:SeaReaderTests/WindowsNativeRoundtripTests`。模拟器由该轮调用者明确创建与清理。
4. 分别取得四条 `MACOS_WINDOWS_NATIVE_ROUNDTRIP_PASS` 和四条 `IOS_WINDOWS_NATIVE_ROUNDTRIP_PASS`，记录原生进程／XCTest 退出结果；跳过、编译失败或只有 JSON 字段存在都不算通过。
5. 补充原生阅读器实际打开后的正文、书签落点与物理页观察。实体输入法、触控板、多屏 DPI、真实账号仍单独列出，不能用库级回读替代。

专用 [GitHub 工作流](.github/workflows/windows-native-roundtrip.yml) 改为手动触发。已有 [Android 通过与 Apple SDK 失败记录](https://github.com/matthewdailytools/seareader/actions/runs/50997867314)保留；[后续取消的运行](https://github.com/matthewdailytools/seareader/actions/runs/51000523979)不作通过证据。

## macOS 听书基准

`ReadingTools.swift` 的 `ReadingNarration` 与 `ReadingNarrationBar` 已实现播放、暂停／继续、前后节、0.75～2 倍速、拖动、按书保存独立续听位置、完成后重播和系统媒体控制。应用入口已有注入与播放条。Windows 听书冻结，不新增播放入口或交换字段。

这不等于最新版本已完整实测通过。`native/macos/验收记录.md` 明确写明本轮未重测听书从文本冷起播；原跨端清单也将听书排除在旧对齐判定之外。下次 Mac 开发测试需补真实音频、冷起播、缺失语音、暂停续播、跳节、速率、拖动、多窗及退出清理，与格式回读分开登记。

继续核对调用链发现：当前 macOS `ReadingNarration.play(bookID:...)` 有定义，但应用源码没有找到实际调用。`SeaReaderApp.swift` 注入对象并放置仅在 `isLoaded` 时显示的控制条，设置页可以调整语速；这不足以证明用户能启动听书。因此 macOS 状态应为“保留引擎与控件，启动链路待确认”，不能写“听书已完成”。iOS／Android 当前应用源码未发现听书实现，旧跨端清单也明确排除此项。下次 Mac 开发测试优先核对启动入口，再进行真实音频验收。
