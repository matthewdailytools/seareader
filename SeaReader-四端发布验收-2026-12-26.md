# SeaReader 四端发布验收（2026-12-26）

本轮以 `55f96411` 为起点，应用源码包含 `b466e0bc` 的固定版 EPUB 物理页映射修复和 Windows `c5e4e35f` 的辅助功能修复。沿用现有版本号，以应用源码、具体测试构建和归档 SHA-256 标识各候选。听书继续冻结。

## 发布门槛与当前结果

| 平台 | 候选及包校验 | 功能回归 | 当前发布状态 |
| --- | --- | --- | --- |
| Windows 11 x64 | [R23 既有验收](Windows-四端回读与专项验收.md)，本轮新候选由 CI 构建 | [完整候选回归 #263](https://github.com/matthewdailytools/seareader/actions/runs/51920605659)，与安装生命周期、专项及本地 Worker 探针同一归档 | 待本轮汇总及正式签名 |
| macOS 14+ | [0.1.6 (11) DMG](release/macos/SeaReader-macOS.dmg)，内含 arm64、x86_64，临时签名及镜像校验通过 | 本机 `native/macos/Tests/smoke.sh` 的 arm64 和 Rosetta x86_64 全格式回归均通过，39 个样本摘要校验通过。真实 Windows 四格式导出在 macOS 导入、重复导入、重开和再导出通过。 | 最终候选六语原生窗口回归 12/12 通过，待正式签名 |
| iOS/iPadOS 18+ | [0.1.0 (1) IPA](release/ios/SeaReader-unsigned.ipa) 与 [应用 ZIP](release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip) 均通过归档校验 | 更新后的 [Apple 原生回读](https://github.com/matthewdailytools/seareader/actions/runs/51921446122) 和 [Release XCTest 及六语界面](https://github.com/matthewdailytools/seareader/actions/runs/51921645120) | 待本轮汇总、签名及真机 |
| Android 8+ | [0.1.0 (1) APK](release/android/ba9eb9da93c3-7b11dce6b22b/SeaReader-Android-unsigned.apk) 与 [AAB](release/android/ba9eb9da93c3-7b11dce6b22b/SeaReader-Android-unsigned.aab) 通过 Release lint、16 KB ZIP 与 ELF 对齐 | [真实 Windows 四格式导出回读](https://github.com/matthewdailytools/seareader/actions/runs/51920605595) 已通过。手机与平板 [Release 回归](https://github.com/matthewdailytools/seareader/actions/runs/51921645120) 正在 CI 进行。 | 待本轮汇总、分发签名及真机 |
| 云同步 | 线上 Staging、独立本地 Worker/D1/R2 | 服务端全套测试、HTTP 冒烟和部署预检通过。线上账户页 200，未登录快照 401；四端授权启动、WorkOS 跳转、等待兑换、相互独立的取消均通过。 | 待真实账号授权后四端最终互操作验收 |

## 归档校验

- macOS DMG SHA-256 `fb57c1de351e2f6f4bacaeedd6aa41b7c4023ab829801c0505982566888a85c7`；主程序 `4db5252f7e58ee93b8e9588558e652ea01b08bb997002611853f8f1dbc1bf803`。构建、`codesign --verify --deep --strict`、`lipo -archs` 和 `hdiutil verify` 退出 0。
- [移动候选 SHA-256 表及实体设备流程](SeaReader-跨端功能验收.md#真机验收所用的本地候选包) 已更新。`verify_mobile_handoff.py` 实际匹配四份归档、Apple 20 个文件和两套重新生成的样书清单，辅助单测 4/4 通过。Android 上一候选保留为回退包。
- 当前移动包使用未签名发行产物。macOS 使用临时 ad hoc 签名。正式分发所需的身份、配置描述文件、密钥和真机尚待提供。

arm64 和 Rosetta x86_64 全格式回归均使用同一组新生成的补充样书和包内 Kindle 工具。首次 x86_64 直接使用旧留档样书时缺少新增 Big5 文件，随后在 scratch 内复制旧样本并运行最新生成器，两架构分别完整通过。macOS 最终候选原生窗口六语言十二份 TXT/EPUB 逐本验证原件摘要、开篇、前后翻页、第二章、末段和进程重开，12/12 通过。

## 修复及负向回归

- `201cf9d8` 移除 macOS 测试中与共享 `ReaderEnvironment.swift` 重复的旧环境定义，原冒烟入口从编译失败恢复为完整通过。GitHub 已运行 Windows 原生导出与客户端回读，并启动从实际归档运行 Windows 37 项专项流程。
- `a83bbac0` 增加同书名不同 SHA-256 版本与两个账号之间的离线待发进度、书签和重复请求回归。错误账号提交另一版本的记录被拒绝，独立合法记录写入并保持隔离，重复请求返回同一回执，服务端完整检查通过。范围为服务端合约测试，客户端切换账号的测试由各端原生套件覆盖。
- `ba9ac454` 用明确的 1200 秒值修复 Apple 测试夹具的 Xcode 26.3 编译失败，原有断言与时间值保留。
- `33ad37fe`、`ba9ac454`、`a6b3e6a9` 配置手机和平板的完整 Release 回归，Android CI 环境曾缺少 PATH 中的 SDK 管理工具，改用运行器已安装的 SDK 管理器。现已越过 SDK 准备和候选构建阶段，正在运行 Android Release 仪器测试。
- 固定版 EPUB 对非法页、布尔或小数页码、超出 0–1 的视口坐标必须拒绝。四端回读使用 Windows 实际生成的 TXT、流式 EPUB、PDF、固定 EPUB 原书与 JSON。

## 需要用户配合的验收与签名

| 事项 | 需要提供或执行 | 验收判据 |
| --- | --- | --- |
| macOS Developer ID | 可用的 Developer ID Application 签名身份与 notarization 授权 | 双架构 DMG 正式签名、公证，Gatekeeper 实际安装与运行 |
| iOS/iPadOS | Apple Developer 团队，主程序及分享扩展的签名配置，登记 iPhone 与 iPad | 正式签名 IPA 安装，App Group 分享交接、升级保留书库、VoiceOver 和旋转分屏 |
| Android | 发布密钥或 Play App Signing 渠道，连接手机和平板 | 分发签名 APK/AAB 安装与覆盖升级、系统分享、TalkBack 及 16 KB 设备运行 |
| Windows | 正式 Authenticode 分发签名；如采用已安装版本，提供实际安装测试环境 | 签名校验、升级保留书库、真实双屏 DPI 变化 |
| 云同步 | 专用 WorkOS QA 账号，操作系统浏览器实际授权四端，确认测试原书传输及数据删除 | 同一账号四个独立设备会话，原书摘要、进度与书签双向一致，冲突选择与撤销失效，冷启动恢复，结束后清理测试账号及原书 |

## 临时文件清理

构建和测试均使用项目既有 scratch 入口，自动删除本轮生成的中间产物。独立清理 `python3 -B scripts/with-scratch.py --cleanup --apply` 回报没有符合清理条件的旧 scratch 或超出保留规则的 Android 候选。当前包、必要回退包、测试样书、验收证据按原规则保留。
