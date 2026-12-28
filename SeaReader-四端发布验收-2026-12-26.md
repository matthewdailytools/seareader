# SeaReader 四端发布验收（2026-12-26）

本轮以 `55f96411` 为起点，应用源码包含 `b466e0bc` 的固定版 EPUB 物理页映射修复和 Windows `c5e4e35f` 的辅助功能修复；本轮另修正 Windows 续读卡模板实现时序（`fbec0964`）。沿用现有版本号，以应用源码、具体测试构建和归档 SHA-256 标识各候选。听书继续冻结。

> **2026-12-27 更新**：macOS 云同步交互候选已经迭代，最新本地 DMG 为 0.1.6（11），SHA-256 `b71a0e1866ef0e4a7c08160469130fb0f18f3265fcb863da6110eb82b999b84a`，修复源码 `d836fb2c`。同一真实账号两套独立安装已完成原书与阅读数据双向验收，最终源码 arm64 与 Rosetta x86_64 完整冒烟均通过；详情见[macOS 云同步最新验收](SeaReader-跨端功能验收.md#macos-cloud-shelf-final-20261227)。下文保留 12 月 26 日四端历史证据，macOS 的本地下载路径已指向新候选；其他端待新版对齐、正式签名与真机复验。

> **2026-12-27 跨端收口更新**：以 macOS `d836fb2c` 的修复实装候选及当前一键同步原型为准，三端逐页差异、修复、截图、真实账号接力、最新候选摘要及 Windows 独立审核见 [最新三端对齐验收清单](SeaReader-三端对齐差异清单-2026-12-27.md)。最新 Apple/Android 设备包路径及 SHA-256 以 [跨端功能验收](SeaReader-跨端功能验收.md) 的当前交接表为准。Windows 独立 CI 301 候选 [下载](https://github.com/matthewdailytools/seareader/actions/runs/52072919513/artifacts/17962510310)，原生 37 项通过；Windows 11 本机候选、18 项专项及 R23 升级由 [Windows 本机验收记录](Windows-Native-验收-2026-12-27.md) 单独登记。正式签名、移动实体设备、Windows 同真实账号线上接力及最新视觉候选的最终补验仍为公开发布门槛。以下表格保留 12 月 26 日历史证据。

> **2026-12-28 最新候选状态**：Staging 新增冲突历史迁移与 Worker 已部署。macOS 前一候选 `82edd3a1…` 使用真实账号完成两本原书双向传输、读记往返、实际冲突归档及恢复，但发现竞争归档清单仍有过期待处理。源码 `c9fc8dc5` 已修复并通过完整冒烟，当前 DMG SHA-256 `6e7bff84c1ed99494a5a292f5ffc71c5f99eef108d8070430e3820477ab6a205` 已实装，新的签名等待钥匙串授权以完成同真实账号复测。Apple/Android 正在对齐和验证同一清单修复，已有阶段证据及发布风险见[当前跨端差异清单](SeaReader-三端对齐差异清单-2026-12-27.md)。Windows 独立远端仍为 `4bf4b6ba`，当前 WPF 一键同步阶段待交付。四端尚不满足公开发布全部门槛。

## 发布结论

本轮四端候选已生成，Windows 最新候选 37/37；macOS arm64/x86_64 全格式与六语界面通过；iPhone/iPad Release XCTest 零失败且各 12/12 六语界面通过；Android 手机和平板同一 CI 候选通用仪器及各 12/12 冷启动通过。四端真实 Windows 导出回读全部通过。服务端本地回归与线上未授权及登录起止流程通过。正式分发签名、实体机安装升级、真实 WorkOS 账号授权后的四端云同步与生产服务验收仍为公开发布门槛。

## 发布门槛与当前结果

| 平台 | 候选及包校验 | 功能回归 | 当前发布状态 |
| --- | --- | --- | --- |
| Windows 11 x64 | [最新 Windows 候选（fbec0964）](https://github.com/matthewdailytools/seareader/actions/runs/51923104904/artifacts/17903425390) | [首轮 #263](https://github.com/matthewdailytools/seareader/actions/runs/51920605659) 36/37 通过；保存路径探针修复后 [#265](https://github.com/matthewdailytools/seareader/actions/runs/51922811954) 37/37 通过；包含续读卡产品修复的最终候选 [#266](https://github.com/matthewdailytools/seareader/actions/runs/51923104904) 37/37 通过 | 便携启动与完整功能回归通过，待正式签名 |
| macOS 14+ | [0.1.6 (11) DMG](release/macos/SeaReader-macOS.dmg)，内含 arm64、x86_64，临时签名及镜像校验通过 | 本机 `native/macos/Tests/smoke.sh` 的 arm64 和 Rosetta x86_64 全格式回归均通过，39 个样本摘要校验通过。最新 Windows `fbec0964` 四格式实际导出在本机 macOS 导入、重复导入、重开、再导出与非法页拒绝均通过。 | 最终候选六语原生窗口回归 12/12 通过，待正式签名 |
| iOS/iPadOS 18+ | [0.1.0 (1) IPA](release/ios/SeaReader-unsigned.ipa) 与 [应用 ZIP](release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip) 均通过归档校验 | [Apple 原生四格式回读](https://github.com/matthewdailytools/seareader/actions/runs/51924371581) 通过；[iPhone](https://github.com/matthewdailytools/seareader/actions/runs/51921645120) Release XCTest 272 通过、6 跳过、零失败，六语 TXT/EPUB 界面和冷启动 12/12；[iPad](https://github.com/matthewdailytools/seareader/actions/runs/51923105021) Release XCTest 271 通过、7 跳过、零失败，六语双页阅读和冷启动 12/12 通过。 | 完整原生及六语界面通过，待签名、真机及列明的补充输入 |
| Android 8+ | [0.1.0 (1) APK](release/android/ba9eb9da93c3-7b11dce6b22b/SeaReader-Android-unsigned.apk) 与 [AAB](release/android/ba9eb9da93c3-7b11dce6b22b/SeaReader-Android-unsigned.aab) 通过 Release lint、16 KB ZIP 与 ELF 对齐 | 本地 Release 单元测试通过；[最新 Windows 四格式回读](https://github.com/matthewdailytools/seareader/actions/runs/51923105001) Android 已通过。平板 [Release 通用仪器和六语冷启动](https://github.com/matthewdailytools/seareader/actions/runs/51921645120) 通过；手机 [回归 #6](https://github.com/matthewdailytools/seareader/actions/runs/51924371668) 通用仪器（含原日文完整 OCR 断言）及六语冷启动 12/12 通过；平板同轮通用仪器通过，冷启动曾出现日文竖排 EPUB 正文可访问树缺失；[同一 APK 独立精确复验](https://github.com/matthewdailytools/seareader/actions/runs/51928561798) 12/12 通过。 | 手机、平板同包完整回归通过；平板间歇性失败后独立复验 12/12 通过，待分发签名及真机 |
| 云同步 | 线上 Staging、独立本地 Worker/D1/R2 | 服务端全套测试、HTTP 冒烟和部署预检通过。线上账户页 200，未登录快照 401；四端授权启动、WorkOS 跳转、等待兑换、相互独立的取消均通过。 | 待真实账号授权后四端最终互操作验收 |

## 归档校验

- Windows 最新 R23 后续候选由 CI 以 `fbec0964` 构建并通过 37 项回归。[归档及校验文件](https://github.com/matthewdailytools/seareader/actions/runs/51923104904/artifacts/17903425390) 的外层 GitHub artifact ZIP 摘要为 `e3738ada30670042791295420616f663d3f70e1561c2927b64e5bb2015d18508`，包内实际应用 DLL SHA-256 `c4e55450a0b2dc1c96ebc98c7eff68db651a0be099d67f351656671e000d8ac7`。[37 项日志](https://github.com/matthewdailytools/seareader/actions/runs/51923104904/artifacts/17902847356)。归档保留期 7 天，包含原 Windows ZIP 与其独立 SHA-256 文件。

- macOS DMG SHA-256 `fb57c1de351e2f6f4bacaeedd6aa41b7c4023ab829801c0505982566888a85c7`；主程序 `4db5252f7e58ee93b8e9588558e652ea01b08bb997002611853f8f1dbc1bf803`。构建、`codesign --verify --deep --strict`、`lipo -archs` 和 `hdiutil verify` 退出 0。
- [移动候选 SHA-256 表及实体设备流程](SeaReader-跨端功能验收.md#真机验收所用的本地候选包) 已更新。`verify_mobile_handoff.py` 实际匹配四份归档、Apple 20 个文件和两套重新生成的样书清单，辅助单测 4/4 通过。Android 上一候选保留为回退包。CI 手机 [已验收归档](https://github.com/matthewdailytools/seareader/actions/runs/51924371668/artifacts/17903073721) 与 CI 平板通过的 [独立 Linux 构建归档](https://github.com/matthewdailytools/seareader/actions/runs/51921645120/artifacts/17903180604) 内含 APK/AAB 摘要一致，APK 为 `6144016963176ac4fabf2126c93117224690bfbc1020d810f1ae62f8bc97bbda`，AAB 为 `c1916bb185402f353f5b9025665336777809138fe14f192218979fd1ef4f938b`；与本机同源码构建的归档摘要不同。
- 本地保留用于复验的 [实际 Windows 导出输入](release/device-acceptance/windows-native-input-fbec0964.zip)，来源于第 9 次回读 CI，ZIP SHA-256 `3d56ee6c7228437faf682cbe2dcfe561cbc0acfe073ee6ba80198717e06471f4`，作为本报告复现证据保留。
- 当前移动包使用未签名发行产物。macOS 使用临时 ad hoc 签名。正式分发所需的身份、配置描述文件、密钥和真机尚待提供。

arm64 和 Rosetta x86_64 全格式回归均使用同一组新生成的补充样书和包内 Kindle 工具。首次 x86_64 直接使用旧留档样书时缺少新增 Big5 文件，随后在 scratch 内复制旧样本并运行最新生成器，两架构分别完整通过。macOS 最终候选原生窗口六语言十二份 TXT/EPUB 逐本验证原件摘要、开篇、前后翻页、第二章、末段和进程重开，12/12 通过。

## 修复及负向回归

- `201cf9d8` 移除 macOS 测试中与共享 `ReaderEnvironment.swift` 重复的旧环境定义，原冒烟入口从编译失败恢复为完整通过。GitHub 已运行 Windows 原生导出与客户端回读，并启动从实际归档运行 Windows 37 项专项流程。
- `a83bbac0` 增加同书名不同 SHA-256 版本与两个账号之间的离线待发进度、书签和重复请求回归。错误账号提交另一版本的记录被拒绝，独立合法记录写入并保持隔离，重复请求返回同一回执，服务端完整检查通过。范围为服务端合约测试，客户端切换账号的测试由各端原生套件覆盖。
- `ba9ac454` 用明确的 1200 秒值修复 Apple 测试夹具的 Xcode 26.3 编译失败，原有断言与时间值保留。
- `33ad37fe`、`ba9ac454`、`a6b3e6a9` 配置手机和平板的完整 Release 回归，Android CI 环境曾缺少 PATH 中的 SDK 管理工具，改用运行器已安装的 SDK 管理器。SDK 管理器路径问题已解除。Android 14 平板完成候选构建、通用仪器、六语冷启动三阶段。
- 固定版 EPUB 对非法页、布尔或小数页码、超出 0–1 的视口坐标必须拒绝。第 10 次 [四端回读 CI](https://github.com/matthewdailytools/seareader/actions/runs/51924371581) 全部作业通过。四端回读使用同次 Windows 实际生成的 TXT、流式 EPUB、PDF、固定 EPUB 原书与 JSON，macOS、iOS、Android 各 4/4。

- `d924189a` 修复 Windows Save 探针对 scratch 路径的字符串比较，保留目标目录限制。`fbec0964` 修复续读卡在模板未应用时的控件查找，限定实际可见容器和相同卡片的数据上下文。回归继续验证布局、焦点、导航和原文位置。
- `259458d8` 为 OCR 合成 PDF 指定中日文各自的字形语言，增加字形存在断言，保持原日文完整识别断言。修改前 Android 15 手机两次识别结果均为「日本語のを読みます」，缺失「本」。Android Release 仪器构建及新夹具的手机、平板运行均通过，原断言完整保留。最新平板以同一 APK 复验日文竖排 EPUB 时显示第二章 10/10 页，但正文可访问节点缺失，模拟器记录 `Failed to bind to texture: invalid color buffer` 等错误；之前三轮平板完整回归成功。失败原因及实体设备表现待确认，GitHub 当前运行仍进行时拒绝单独重跑，新增独立候选冷启动 [复验工作流](https://github.com/matthewdailytools/seareader/actions/runs/51928561798)，从手机实际通过的原始 CI artifact 直接取包，核对 APK 与 AAB 摘要，完整保留 12 本样书断言及失败证据。复验完成，12/12 通过，日文竖排 EPUB 核对真实末段「日本語の読み終わり。」和第 10/10 页。工作流核对手机已通过的 APK 和 AAB 哈希。尚不能确定首轮模拟器颜色缓冲区异常原因，实体设备仍应复验。DeepSeek 提供独立边界用例及模板控件审查，固定版坐标越界采用本项目严格拒绝契约，并已通过实际 Windows 导出回读验证。
- 本机 iPad 18.1 的独立 Release XCTest 已进入云同步测试，多个书签冲突和账号隔离用例通过；本机剩余空间降至 129 MiB 时主动中止，未作完整套件通过的结论。专用 iPad 模拟器、日志及 scratch 已删除。

iPhone Release XCTest 枚举 278 项，6 项跳过涉及 4 项可选 KindleGen 样本、Android 跨页 TXT 原生输入和 Windows 原生回读输入。iPad 同样枚举 278 项，另有 1 项手机专用布局测试跳过。Windows 原生回读已在独立四端 CI 补验；可选样本及 Android 跨页 TXT 仍按实际证据登记。

## 需要用户配合的验收与签名

| 事项 | 需要提供或执行 | 验收判据 |
| --- | --- | --- |
| macOS Developer ID | 可用的 Developer ID Application 签名身份与 notarization 授权 | 双架构 DMG 正式签名、公证，Gatekeeper 实际安装与运行 |
| iOS/iPadOS | Apple Developer 团队，主程序及分享扩展的签名配置，登记 iPhone 与 iPad | 正式签名 IPA 安装，App Group 分享交接、升级保留书库、VoiceOver 和旋转分屏 |
| Android | 发布密钥或 Play App Signing 渠道，连接手机和平板 | 分发签名 APK/AAB 安装与覆盖升级、系统分享、TalkBack 及 16 KB 设备分包运行（最新包已完成静态对齐，冻结旧包已有模拟器升级实测） |
| Windows | 正式 Authenticode 分发签名；如采用已安装版本，提供实际安装测试环境 | 签名校验、升级保留书库、真实双屏 DPI 变化 |
| 云同步 | 专用 WorkOS QA 账号，操作系统浏览器实际授权四端，确认测试原书传输及数据删除 | 同一账号四个独立设备会话，原书摘要、进度与书签双向一致，冲突选择与撤销失效，冷启动恢复，结束后清理测试账号及原书 |

## 临时文件清理

构建和测试均使用项目既有 scratch 入口，自动删除本轮生成的中间产物。独立清理 `python3 -B scripts/with-scratch.py --cleanup --apply` 回报没有符合清理条件的旧 scratch 或超出保留规则的 Android 候选。当前包、必要回退包、测试样书、验收证据按原规则保留。
