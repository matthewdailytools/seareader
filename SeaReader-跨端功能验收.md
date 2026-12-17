# SeaReader 跨端功能基线与验收

功能与视觉基线锁定 [Windows 原生候选提交 655dcb4](https://github.com/matthewdailytools/seareader/tree/655dcb43f95c6ff6918e9753e23e4c799fd11391)。该提交已实现三套书库外观、阅读器跟随书库、首页续读与年度目标布局、合并页章进度。公开便携版 .246 和浏览器原型可能仍显示旧入口。遇到差异，按上述提交的代码、测试和本文规则验证，再把平台差异写入记录。

先读[跨端迁移指南](SeaReader-跨端迁移指南.md)安排实现，再按本清单验收。[当前设计](SeaReader-发布版设计.md)与[四端原型](SeaReader-四端原型.html)用于理解页面归属和平台操作。听书、应用内朗读及其语音包入口已移出范围。系统读屏辅助仍属于 SYS-01。

## 2026-12-17 翻页控件外观修复后的本地设备包

[设备包校验表](#mobile-packages-dec16)已更新为 Apple `1c447a50` 和 Android `a213291d`。本机运行 `bash native/ios/build-ios.sh` 和 `python3 -B native/android/check.py --package-release`。IPA 与应用 ZIP 解压后的相对路径、内容校验值共 20 项一致。Android 最低 API 26、目标 API 35，APK 和 AAB 的压缩数据完整，APK 经 16 KiB 对齐检查。当前及回退版 `6628e6d55236-accdd7359953` 的 SHA-256 清单通过。多语言和混合分享样书包内 12 项和 17 项哈希相符。

这四份本地包均未使用正式分发签名。Android 外观回归使用临时签名的安装副本，Apple 外观回归使用 Release 模拟器构建，真机待验。

## 2026-12-17 Apple 阅读控件的禁用外观与设置选择器

iPhone 16 Pro 的 iOS 18.1 首屏在修改前使用相同的黑色绘制上一页和下一页。现在 SwiftUI 控件标签跟随系统可用状态调整不透明度，常规禁用为 60%，系统增强对比度下为 78%。保留原来可用条件、键盘快捷键和点击区域。

`python3 -B native/tests/verify_apple_multilingual.py --device both --appearance-only` 首轮在设置中未能选中暖纸。首页工具栏与设置有同名入口，设置选择器增加独立标识，等可操作后点按，同时核对切换后和冷启动后的选中值。重跑时模拟器文件交接出现中断，重试后两台设备各导入两份源文件，SHA-256 逐本匹配。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 均使用 18.1 模拟器，安装的 Release 可执行文件 SHA-256 为 `78966ae32562fb5c222f98342a7749ad7c794848fb281cda1fbf49371d028739`。每台按三种外观分别读取阿拉伯文 TXT 和日文竖排 EPUB，12 组开篇原文、纸色、控件状态和实际前景色差均通过。取按钮截图内 RGB 三通道总和极差，按可用、禁用排列，暖纸 711、426，清透 724、434，夜读 676、405。覆盖手机图标与平板文字按钮，系统增强对比度和真机未实测。

## 2026-12-17 Android 翻页与读完操作的禁用外观

阅读器底部的文字和紧凑图标现在都使用原生可用状态切换颜色。正常文字颜色不变，禁用时使用 60% 不透明度，开启系统高对比度时增加至约 78%。切换章节、重新分页或标为读完后随控件更新。未修改翻页顺序或完成条件。

用旧 APK 录下的按钮区域和无障碍树回放，新增断言发现两按钮与背景的颜色差均为 509。安装修复版 `release/android/1b538809aefc-283fbfdc2599/SeaReader-Android-unsigned.apk` 的临时签名副本，运行 `verify_android_multilingual.py --device both --appearance-only`。Pixel 6（Android 15）及 Pixel Tablet（Android 14）均通过。每个按钮取屏幕区域内最亮与最暗像素的 RGB 三通道总和之差，以下各列按可用、禁用排列。

| 持久化后重开的书库外观 | 阿拉伯文 TXT | 日文竖排 EPUB |
| --- | --- | --- |
| 暖纸书房 | 509、306 | 509、306 |
| 清透浅色 | 475、284 | 475、284 |
| 墨色夜读 | 461、277 | 461、277 |

合计 12 组开篇原文和纸色通过。另在夜读模式下跳转末页并实际标为读完，手机 200% 字号紧凑图标、平板文字按钮都验证了首屏上一页禁用与完成后已读完禁用，两次均为 461、277。共 16 组控件检查。未单独切换系统高对比度，本表不涵盖真机和其余阅读场景。Release 构建和 Lint 通过，校验当前与回退版 SHA-256、APK 和 AAB 完整性及当前 APK 的 16 KiB 对齐后，清理工具仅移除 `f36322f94278-093988838f78`，固定包保留。

## 2026-12-17 Android 六种语言的开篇与末页画面对照

在 `6628e6d55236-accdd7359953` 对应的 Android Release APK 上运行 `verify_android_multilingual.py --device both --cold-only --apk release/android/6628e6d55236-accdd7359953/SeaReader-Android-unsigned.apk`，另传 `--reader-evidence-dir "$SEAREADER_SCRATCH/pages"`。通过系统文件选择器导入，核对开篇，跳转末页，停止进程、删除下载原件，再打开私有副本。24 次均确认进程变化、页码一致且原文结束语正确。逐一查看 48 张截图，哈希互不相同，检查结束后已清理。表中每格依次是 TXT 与 EPUB 恢复时显示的页码。

| 样书 | Android 15 Pixel 6 | Android 14 Pixel Tablet |
| --- | --- | --- |
| 简中 | 15、12 | 13–14、9–10 |
| 英文 | 18、14 | 17–18、13–14 |
| 韩文 | 15、12 | 13–14、9–10 |
| 繁中 | 15、12 | 13–14、9–10 |
| 日文 | 15、14 | 13–14、10 |
| 阿拉伯文 | 18、14 | 13–14、9–10 |

Big5 仅用于繁中 TXT，繁中 EPUB 是 UTF-8。日文 TXT 横排，竖排 EPUB 从右向左分列，注音和横置的 2026 可见，平板从右页开始。阿拉伯文正文右对齐，夹排 SeaReader B12 的字母顺序保持，TXT 无书脊声明，平板先左页。声明 RTL 的 EPUB 先右页。Pixel 6 顶栏系统时钟的下缘在应用与系统文件选择器均有裁切，系统状态栏窗口仅 63 px，未判为应用正文遮挡。部分 UIAutomator 快照返回空根节点，既有重试后正常，所有原文检查通过。

发现首屏禁用的上一页与可用的下一页颜色相同。对照旧包的无障碍树与原始屏幕像素，分别为不可用和可用，前景却均是 `#315743`，背景为 `#F3EFE6`。该项需要单独修复、复验。

## 2026-12-17 SYS-02b Android 与 iPad 跨页 TXT 实际往返

按 [README](README.md) 的跨页 TXT 交换流程，在一次 `scripts/with-scratch.sh` 内用 Android 15 手机模拟器和 iPad Pro 11 英寸 M4 模拟器（iPadOS 18.1）传递真实导出文件。Android 使用 `6628e6d55236-accdd7359953` 下的 APK，Apple 使用 `40b24edd` 的源码。

1. Android 用 `--device phone --cross-page-txt-exchange-dir` 导出 3,200 字节 Windows-1252 原文和 1,955 字节 JSON。原文 SHA-256 为 `09e8412524dbf2d084ab41d3619cb1a327c7cb9e6f1fa4f6c2f60411d13eec97`。
2. iPad 通过 `SEAREADER_ANDROID_EXCHANGE_DIR` 使用这两份文件。完整 MobileExchangeTests 28 项、书库导入 4 项、账号与原书归属 2 项均通过，无跳过。覆盖 EUC-KR 韩文、Windows-1256 阿拉伯文、UTF-32 阅读位置与标注、EPUB 章节及固定版式、PDF 和 AZW4 区域。核对 iPad 重新导出的 2,062 字节 JSON，跨页高亮起止仍为 1296、1306，独立页笔记在 1288，带书签的页笔记在 1312。
3. Android 用 `--cross-page-txt-return` 读回 iPad 的输出，清空测试书原有标注后连续导入两次。两段高亮对应一条标注，页笔记两条、书签一个，无重复。

本次为原生文件交换与位置回归，不包含旧编码正文的全量视觉验收或线上同步。日志可定位的十个临时目录均已移除，清理预览无待清项。

## 2026-12-17 原书修复后的移动端设备包与 WorkOS 回归

已更新[四份设备包校验表](#mobile-packages-dec16)。Apple `40b24edd` 的 IPA 与应用 ZIP 内 20 个文件逐一匹配，Android `8c3eb9c9` 的 APK 与 AAB 通过压缩完整性检查，APK 复核 16 KiB 对齐。已核对当前版及回退版 `f36322f94278-093988838f78` 的 SHA-256 清单，清理脚本仅移除被替代的 `8fa0eacc3441-ccb9580dc936`，八份固定候选保留。两套真机样书包分别核对 12、17 项哈希。本机没有有效 Apple 签名身份或连接的移动实体设备，设备包未签名，Android 模拟器使用临时签名。

使用 `scripts/with-scratch.sh node website/workflow.mjs preview` 加载本地配置。账户页 200，开放注册、WorkOS 可用、旧邮箱验证码关闭。用 iOS、Windows、macOS、Android 四份不同的 S256 挑战，启动 200、跳转 WorkOS 302、本机 HTTPS 回调均正确，兑换初始均为 202。模拟依次拒绝 Android、iOS、macOS、Windows，每次回调 303，每步核对全部请求，只有已拒绝的变为 410。退出后 8787 已释放。

`scripts/with-scratch.sh node website/workflow.mjs check` 通过 34／34，无跳过。覆盖四端书库、TXT 进度与书签、EPUB 锚点、远程撤销和原书权限，HTTP 冒烟及部署预演通过。成功授权使用模拟 WorkOS 响应，本轮没有创建真实账号或部署。[四端线上内测](#workos-public-all-four-native)使用此前版本。

## 2026-12-17 LIB-01b / SYS-02b Android 原书修复与恢复确认

旧 APK `f36322f94278-093988838f78` 在等长损坏的 TXT 并发重导时保留了错误内容。现在按原书 ID 分块校验 SHA-256，在私有目录内原子替换损坏的普通文件，先前的账号归属检查继续生效。恢复预览按内容区分正常、缺失和损坏，确认时重新核对文件状态。Android 8.0 的时间精度只有秒，确认时额外重算摘要。预览失效先中止，避免修改书籍、阅读目标和偏好。已补充中文、英文、日文提示。

- `python3 -B native/android/check.py --package-release` 通过 Release 构建、Lint、系统分享入口和四个原生库的 16 KiB 对齐检查。
- `python3 -B native/tests/verify_android_multilingual.py --device both --import-integrity-only --include-api26 --apk release/android/6628e6d55236-accdd7359953/SeaReader-Android-unsigned.apk` 共用一次测试构建，在 Android 8.0 手机、15 手机、14 平板模拟器均通过。核对缺失、同长度损坏和截断修复、并发导入、完好文件 inode、目录和符号链接保护、重新打开后的全文、重读、页笔记和高亮。
- 三书混合恢复只向通过校验的书写入。预览后等长修改会中止，书库未发生部分合并。重导正确原书、重复应用后仍只有一份记录。此项为原生仪器测试，未执行实体设备操作。

## 2026-12-17 LIB-01b / SYS-02b Apple 原书修复与恢复确认

iPhone 16 Pro 模拟器（iOS 18.1）复现同一份 EPUB 重导后仍保留等长损坏内容和 10 字节截断副本。现在重复导入会分块核对本地副本的 SHA-256，仅替换损坏的普通文件。两个并发导入使用不同文件名，最终仍有一本书，重新打开成功，阅读进度、收藏、笔记、已完成及进行中的重读和书库索引不变。再次导入完好文件时 inode 不变，目录及符号链接受到保护。

恢复阅读数据的预览按原书内容匹配，分开列出缺失和校验失败，后者最多显示三个书名。用三本书混合验证，预览后再更改已匹配文件会拒绝整次写入。重新预览仅合并有效书目，补回正确原书后可重复合并。中英日均提供提示。

通过 `native/ios/check.sh` 运行 13 项 XCTest，书库 4、交换 7、账号与原书归属 2，零失败。新增并发测试最初在 Swift 回收子任务时崩溃，换用任务组等待两次导入，保留并发及原断言后重跑通过。此处验证本地数据与账号隔离，不含线上授权或实体设备。

## 2026-12-17 年度书目验收后的本地候选包

基于 Apple `e63f9e97` 运行 `bash native/ios/build-ios.sh`，已更新[四份设备候选的校验表](#mobile-packages-dec16)。IPA 和应用 ZIP 内 20 个文件的相对路径、内容哈希一致。Android 本轮仅增加验收脚本，沿用 `f36322f94278-093988838f78` 的应用包，已复核当前 APK、AAB 和回退版本的 SHA-256 清单、当前包的压缩完整性及 APK 16 KiB 对齐。多语言和混合分享样书包分别核对 12、17 项哈希。可从日志定位的八个临时目录均已移除，清理预览无待清项，保留八个固定候选。

本轮未检测到有效 Apple 签名身份或已连接的移动实体设备。Apple 设备包未签名，Android 验收安装的是当前 APK 的临时签名副本。模拟器年度明细结果不覆盖签名真机验收或全量正文排版。

## 2026-12-17 LIB-03d iPhone 与 iPad 七本书跨年改期

iOS 首页和目标明细统一在 1 至 59 秒内显示整秒，支持中英日文案。完成日期改用原生滚轮，可直接选择年份，面板可拉高，辅助字号下使用大面板。原型和 Android 的记录见下方。

- 运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --annual-goals-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。iPhone 16 Pro 与 iPad Pro 11 英寸 M4 分别在 18.1 和 26.4 上通过，四组均安装同一 Release 模拟器可执行文件 `ff690520e03de17211ac70080b8f3a50758198533db25b64f17a4807710d26df`。18.1 仍沿用旧版 XCTest 的日志兼容设置，26.4 保留默认日志。
- 在隔离书库预置与 Android 相同的七份样书及一轮已完成的重读，文件 SHA-256 与输入逐本一致。首页显示 37 秒，年度 7／4，明细显示 100%。关闭计时与 PDF 统计，展开、收起、再展开，选择最早完成的书，年份向前调整一年。明细变为 6／4、100%。冷启动核对首页与展开列表，再读取偏好文件和书库，确认两个开关关闭、37 秒保留、七本书仍在、仅所选日期改变、原重读记录不变。此处验证预置书库的交互，未重复执行系统导入。
- 首次在安装后用旧目录读取偏好文件失败，改为从系统重新查询容器。iPad 首次切换计时后立即读取仍为开，改为点击开关中部并等待状态变化，再断言关闭。保留冷启动及文件复核，两版系统均完成全程重测。
- `native/ios/check.sh` 运行 MobileGoalsTests、跨午夜时长及阅读目标交换测试，9 项通过。新用例检查 0、999、1000、59999、60000 毫秒的单位切换。三份语言资源通过 `plutil -lint`。

## 2026-12-17 LIB-03d Android 七本书跨年改期

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --annual-goals-only --apk release/android/f36322f94278-093988838f78/SeaReader-Android-unsigned.apk`。Android 15 手机和 Android 14 平板模拟器均安装当前候选 APK 的临时签名副本，输出 `PASS: annual-goals 7/4 to 6/4` 和 `INSTRUMENTATION_CODE: -1`。首次尝试引用了本模式未生成的 EPUB，改为直接使用多语言样书后重跑两台设备。两端样书清单统一为英文 TXT 和 EPUB、日文竖排 EPUB、繁体 Big5 TXT、阿拉伯文 TXT、简体中文 TXT 和韩文 TXT。此项检查年度统计，正文布局另验。

七本中一本完成过一轮重读。首页和明细核对 7／4，进度控件最大值与当前值均为 4，列表依次显示 5、7、5、7 本。关闭计时和 PDF 统计，点最早完成的一本，在系统日期对话框内通过 DatePicker 控件设置上年 1 月 1 日并确认，明细及首页变为 6／4。重建 Activity 后再次展开，重新打开数据库，逐本核对完成日期及同一轮重读记录。两个开关均关闭，37 秒及当日目标保留。此项未模拟进程被系统终止。

## 2026-12-17 LIB-03d 原型年度统计与完成日期

iOS、Android 与 macOS 原型按本地日历筛选今年读完的书，首页和目标页使用同一口径。年度进度条最多显示 100%，文字保留实际本数。目标页默认列出最近五本，支持展开、收起和修改完成日期。也可从已读完书的阅读工具中改回日期。取消不会改动原值，完成重读后更新日期。

在临时 Chrome 配置中为原型副本准备七条已读完的记录，含重读记录。逐端核对超过目标、展开与收起、取消、拒绝空日期和未来日期、改到上年以及首页返回。三个页面共享本次原型会话，首次 7／4，依次改期后为 6／4、5／4 和 4／4。复测目标数字输入与重新进入均通过。

## 2026-12-17 移动阅读目标复测与本地候选包

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --reading-goals-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 连续运行 iPhone 16 Pro、iPad Pro 11 英寸 M4 在 18.1 和 26.4 两个系统版本上的四组测试。四组均通过，退出码 0。26.4 使用默认日志设置，与 18.1 安装同一份模拟器可执行文件，核对相同的输入、取消、重开、冷启动和持久化结果。Android 15 手机和 14 平板的两组结果见本页下方。没有更改四端按最近一次完成日期统计年度书目的规则。

已按 Apple `329a374f` 和 Android `b8d31a79` 更新[本地候选清单](#mobile-packages-dec16)。Apple 主应用、分享扩展均为 arm64、最低 iOS 18.0，10 类文档与三种界面语言检查通过。IPA 和 ZIP 内 20 个文件内容相同。Android Release lint、系统分享、16 KiB 对齐、APK 和 AAB 压缩包校验通过，最低 API 26、目标 API 35。两份验收材料分别核对 12 和 17 项哈希。未连接实体设备，Apple 签名身份为 0，未将模拟器结果计作签名真机验收。

核对当前版 `f36322f94278-093988838f78` 与回退版 `8fa0eacc3441-ccb9580dc936` 后，使用清理入口预览并移除已替换的 `f488c7d22bd9-27e8cc1513a9`。保留八份固定候选。复查十个从日志可定位的临时目录均已清除，清理预览无可移除项。

## 2026-12-17 iOS 与 iPadOS 直接编辑阅读目标

首页进入阅读目标，点击数值使用原生数字输入框，或保留加减按钮逐项调整。每日 1–1440 分钟，年度 1–9999 本。输入为空或越界时禁用保存，取消不写入。支持中、英、日界面和 Unicode 十进制数字。与 Android 共用相同的编辑规则，单独修改年度目标或重新保存相同的每日目标，不改写当天导入的目标或历史时长。

- 经 `native/ios/check.sh` 运行 MobileGoalsTests、跨午夜计时与阅读目标交换用例，8 项通过。核对全角、阿拉伯文数字、非整数、溢出、边界、跨年、闰日、夏令时和逐日记录。
- `python3 -B native/tests/verify_apple_multilingual.py --device both --reading-goals-only` 的 iOS 18.1 运行时，iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 Release 模拟器可执行文件 SHA-256 为 `52a91ce997728146b42e736e78598d857a6009e0dea9a28469fd7c4e3c8389eb`。加减按钮、最近七天、两项连续达标统计、拒绝 0／1441／10000、取消 1440 后立即重开、保存 135 分钟和 365 本均通过。冷启动读回两值，再恢复 20 分钟并冷启动，界面、偏好文件均为 20／365。仅保留 2024-02-29 的 180000 毫秒及 35 分钟目标。
- 早期两次 iPhone 运行在高日志量下崩溃，堆栈分别经过系统键盘和 XCTest 快照，均落在 `runtime_issue_os_log_fault_callback`。编辑器改为手动聚焦，退出时释放焦点。沿用现有测试的兼容处理，只对 18.2 之前的 UI 测试进程设置 `OS_ACTIVITY_MODE=disable`。另一次界面通过后偏好文件合并断言失败，未能区分字段。已将历史记录改为独立的即时断言，增加最后一次冷启动，并为系统异步写回两项目标保留最多 15 秒，超时报告实值。以上结果来自完整复测。

## 2026-12-17 Android 阅读目标保留导入日期的原值

Android 目标对话框原先在只改年度本数时也会重写当天导入的分钟目标。现在按打开时的值判断改动，保留未编辑的设置，错误提示跟随出错的输入框并定位焦点。复用页码输入的十进制数字转换逻辑，保留数字键盘，检查整段文本，防止粘贴时静默去除符号。

使用 `python3 -B native/tests/verify_android_multilingual.py --device both --reading-goals-only --apk release/android/f36322f94278-093988838f78/SeaReader-Android-unsigned.apk`，Android 15 手机和 Android 14 平板的 Release 临时签名副本均返回 `INSTRUMENTATION_CODE: -1`。原生输入拒绝 `1.5`、`1441`、`-2` 和 `10000`，并核对焦点、错误内容与原数据。跨时区后只把年度目标改成 `３６５`，全部历史记录不变。再把每日目标改成 `١٣٥`，从存储重读确认仅新本地日期的目标改变，各日时长不变。七天明细、较早记录、连续达标、夏令时、年度边界与交换回归通过。

## 2026-12-17 原型阅读目标的数值边界

在独立 Chrome 临时配置中加载四端原型，分别操作 iOS、Android、macOS 的阅读目标页。每日 1–1440 分钟、每年 1–9999 本。验证上限可保存，清空、0、负号、小数、指数、加号及超过上限均保留原值。输入全角和阿拉伯文数字后回到首页再进入，三种页面均保留 135 分钟和 365 本。此处只验证当前页面会话。

## 2026-12-17 本轮重读功能的本地候选包与清理

基于 Apple `49079e9e` 和 Android `7c59acce` 的应用代码运行 `bash native/ios/build-ios.sh` 和 `python3 -B native/android/check.py --package-release`。Apple 主应用和分享扩展均为 arm64、最低 iOS 18.0，共享 App Group 配置正确。IPA 与应用 ZIP 中 20 个文件内容一致。Android Release lint、系统分享入口、ZIP 及原生库的 16 KiB 对齐通过，APK 最低 API 26、目标 API 35。下方四份候选包的 SHA-256、12 份多语言样书和 17 份混合分享材料的哈希已核对。

Android `8fa0eacc…` 候选 APK 的临时签名副本用于竖排回归。Apple 界面结果来自 Release 模拟器，未签名 IPA、应用 ZIP 和 AAB 未做真机安装。本机未检测到有效 Apple 签名身份和已连接的移动实体设备。

回退候选 `f488c7d22bd9-27e8cc1513a9` 两份校验和通过。预览后用 `python3 -B scripts/with-scratch.py --cleanup --apply` 清除已被替代的 `7db58b76bcc4-758a38971de2`（约 202 MiB），保留 8 份固定候选。7 个可追踪的构建和测试临时目录均已回收，再次预览无可清理项。

## 2026-12-17 竖排 EPUB 最后一列重新开始本轮

重读中的长末章只有一个原文分段，需要横向滚动多屏。测试从末列的「更多」重开，要求仍为同一轮、开始时间更新、未增加完成次数、首列和原文位置都回到开篇。再次进入末章，保留原有的末列、回滑、旋转和完成次数检查。

- `python3 -B native/tests/verify_apple_multilingual.py --device both --vertical-finish-only` 退出 0。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 模拟器 18.1，Release 可执行文件 SHA-256 `998d5e7dbabb6740881460bacb7a580d5a82bdcbeb609d9988d79ba84c68549b`。两端正确显示第一章开篇日文，原文位置恢复到 0／0，完成按钮消失。左起竖排重读最终保存的章节／偏移分别为 1／626、1／428，重开后仍只完成 1 轮。右起竖排短末章首读分别保存 0／637、0／439，不新增重读。
- `python3 -B native/tests/verify_android_multilingual.py --device both --vertical-finish-only --apk release/android/8fa0eacc3441-ccb9580dc936/SeaReader-Android-unsigned.apk` 退出 0。Pixel 6（API 35）和 Pixel Tablet（API 34）模拟器，从页面实际滚动距离确认首列，左起竖排长末章重读最终保存分段／偏移 2／542、2／554，各完成 1 轮。手选连续滚动与原书逐章滚动两种右起竖排各为 0 轮。

## 2026-12-17 Android 重新开始当前重读轮次

书库图书操作和阅读器「更多」增加「重新开始本轮」，提供简中、英语和日语。SQLite 事务仅更新当前轮的开始时间，保留原轮次 ID 和取消时需要的原页与视口。重开从首屏显示，清除本轮跳转和查找定位。已隐藏的书开始重读后恢复为在读。

`python3 -B native/tests/verify_android_multilingual.py --device both --reread-restart-only` 在 Pixel 6（API 35）和 Pixel Tablet（API 34）模拟器均通过。首次编译发现查找高亮列表不能赋空值，改用空列表后从头构建并实测 Release。TXT 验证活动轮次重开后恢复原偏移和滚动行，重复结束只计一次。PDF 用印刷页码相同的两页，分别从阅读器和重开书库后的操作菜单重开，核对每次均从第 1 页开始、轮次 ID 不变、开始时间更新。取消后恢复第 2 页，共 2 页。初次读完日期未变化。此处 Android 重开书库指重新创建 Activity 和数据库连接。

## 2026-12-17 iPhone 和 iPad 重新开始当前重读轮次

书库图书操作和阅读器「更多」增加「重新开始本轮」，支持简中、英语和日语。重开保留本轮 ID 和原有回退位置，清除本轮跳转、缩放与页内进度。恢复原书时也恢复原有总页数。未开始或已完成的重读无法重开。完成后移除临时视口记录。

- iPhone 16 Pro 模拟器 18.1 通过 `native/ios/check.sh` 跑重读、跨午夜目标、桌面目标交换和 3 种预览视口测试，共 6／6。验证重新排版后从新总数 23 恢复原有 9 页，保留原锚点与行内位置，重复完成只计一次。三套本地化文件通过 `plutil -lint`。
- `python3 -B native/tests/verify_apple_multilingual.py --device both --reread-restart-only` 退出 0。iPhone 16 Pro 与 iPad Pro 11 英寸 M4 模拟器 18.1 的 Release 可执行文件为 `8b4bf001531427a48c26cb14c9d2574bf51ebad88aa1d934884b7d0e6f0c0d6d`。实际从书库开始重读，翻至第 2 页，阅读器重开回第 1 页。再次翻到第 2 页并退出，冷启动后从书库重开仍为第 1 页。两次均核对 ID 相同、开始时间更新、无新增完成轮次。取消回到原第 2 页，共 2 页。原书逐字节一致，首次完成时间和原文位置保留。

## 2026-12-17 移动原型的重读计数与取消恢复

按 macOS `LibraryStore.beginReread` 的轮次规则更新[四端原型](SeaReader-四端原型.html)中的移动阅读器。旧原型点「重读」立即增加次数并移出年度已读。现在「更多」区分「从头重读」「重新开始本轮」「取消本轮重读」「结束本轮重读」，首页续读卡显示已完成轮次。开始和重开保留已读状态，只有结束本轮才计入次数。

通过 `scripts/with-scratch.sh` 启动本地无头 Chromium，iOS 和 Android 分别验证 390×844 手机及 1024×850 平板，共 4 组通过。实际点击《潮汐手记》第 2 页标为读完、开始重读、翻页、重开回书首，回到首页检查完成 0 轮。重新进入并取消后恢复第 2 页，再开一轮并结束，确认已重读 1 轮。此项只验证 HTML 交互。

## 2026-12-17 Android 续读卡候选的六语种阅读复测

<a id="android-f488-multilingual"></a>

`python3 -B native/tests/verify_android_multilingual.py --device both --apk release/android/f488c7d22bd9-27e8cc1513a9/SeaReader-Android-unsigned.apk` 完整复跑退出 0。首轮手机在两个短文本编码检查后找不到 Big5-HKSCS 选项，未计通过。测试改为核对「文本编码」窗口标题、初始「自动」选中状态后再滚动选择，应用 APK 未更换。两台模拟器各 12／12，逐本验证翻页、重开、读到末段和跳回原文。下表为重开时的页序／总数。

| 语种 | Pixel 6 TXT | Pixel 6 EPUB | Pixel Tablet TXT | Pixel Tablet EPUB |
| --- | --- | --- | --- | --- |
| 简体中文 | 8/15 | 7/12 | 5/9 | 4/6 |
| 英语 | 9/18 | 8/14 | 5/9 | 4/6 |
| 韩文 | 8/15 | 7/12 | 5/9 | 4/6 |
| 繁体中文 | 8/15 | 7/12 | 5/9 | 4/6 |
| 日文 | 8/15 | 8/14 | 5/9 | 3/4 |
| 阿拉伯文 | 9/18 | 8/14 | 5/9 | 4/6 |

- API 35 手机和 API 34 平板各 5／5 通过短文 Big5、GB18030 自动识别和 Big5-HKSCS、EUC-KR、Windows-1256 手动选择后重开。繁体样书的 TXT 从 GB18030 切回 Big5 均保留原文偏移 1712。六份 EPUB 均核对对应阅读语言。
- 日文 TXT 横排，EPUB 右起竖排含注音和直排数字。两端搜索命中 3:624，返回 2:0。日文 EPUB 与阿拉伯文 TXT、EPUB 的搜索标记和两个返回点通过旋转恢复。阿拉伯文含拉丁文字，两端使用阿拉伯数字和波斯数字分别从进度与查找跳页。平板另通过 RTL 固定版封面、跨页、缩略图跳转和旋转后选中页。
- 使用临时签名的 Release APK 和隔离模拟器。官网、桌面端和实体设备不在这轮复测范围。

## 2026-12-17 Android 大字号账户页与原书传输复验

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/f488c7d22bd9-27e8cc1513a9/SeaReader-Android-unsigned.apk` 首轮在手机 200% 字号下未找到「传输原书」节点，未计通过。修订测试操作，等宿主窗口获得焦点并核对当前账号，按钮未在可见范围内时滚动查找。仍要求其他账号原书不可点击、本账号原书可进入确认页、账号与书名匹配、取消后无传输。

用原 APK、相同参数从头复跑，退出 0。Pixel 6（API 35）与 Pixel Tablet（API 34）各 20 条 PASS，包含账号切换、书目及原书可见范围、错误重试、冷重开、离线书签、进度选择、分页和百分比。本轮使用隔离账号、本地模拟传输和真实 Android 界面，没有修改线上 WorkOS。

## 2026-12-17 Android 续读卡修复的候选归档

`python3 -B native/android/check.py --package-release` 构建 `f8ecbb1d` 对应的 Android 代码，63 项 Gradle 任务成功。APK 与 AAB 分别为 `f488c7d2…` 和 `27e8cc15…`。Release lint、系统分享入口、APK 的 16 KiB ZIP 对齐、两份归档各 4 个原生库的 16 KiB ELF 对齐、压缩完整性和校验和通过。最低 API 26，目标 API 35。此次首页实测临时签名 APK，未安装 AAB。

下方四份候选包的哈希与本机一致，两套验收样书分别核对 12 和 17 项。回退包 `7db58b76bcc4-758a38971de2` 两份校验和通过。用 `python3 -B scripts/with-scratch.py --cleanup` 预览后加 `--apply` 清除旧候选 `964e3e687f53-39c40a9ad1f7`。8 份固定验收候选保留，复核没有可清理的旧包或遗留目录。

## 2026-12-17 Android 预览入库与桌面交换后的首页续读卡

在 Pixel 6（Android 15）模拟器上用旧候选 `7db58b76…` 复现 6 种格式各 2 条路径的问题。PDF、固定版 EPUB、CBZ、AZW4 入库后只显示第 2 页，缺总页数和进度条。TXT 与可重排 EPUB 把原文分段误报为第 2 页。

Android 现在在原书仍打开时读取固定页数，随预览或交换位置一起存入书库。未分页的 TXT 和可重排 EPUB 只保留原文位置。首页、全部在读和书库共用同一显示规则。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --home-resume-cards-only --apk release/android/f488c7d22bd9-27e8cc1513a9/SeaReader-Android-unsigned.apk`，退出 0。用临时签名的同一 Release APK 在 Pixel 6（API 35）和 Pixel Tablet（API 34）模拟器分别核对 12 组预览和桌面交换结果。检查重开书库、可见文字、读屏标签、进度条、重复交换和已有本地进度保护。印刷页码重复的 PDF、固定版 EPUB 和 AZW4 均为 2／2，CBZ 为 2／3，TXT 与可重排 EPUB 首次打开前未显示误导页码。交换使用 Android 生成和读回的 Windows v1 数据，未操作 Windows 桌面。

两端还通过同名书、重读、横滑、列表与键盘返回。云端 TXT 原文偏移 1820 首次打开前无页码，打开后手机为 4／7，平板为 5／9，返回首页和列表保持一致。

## 2026-12-17 iOS 续读修复后的未签名归档核验

基于 `fbaf3df7` 和 `a812bea7` 运行 `bash native/ios/build-ios.sh`。主应用和分享扩展均为 arm64、最低 iOS 18.0，核对共享 App Group 配置、10 种文档和三种界面语言。IPA（`aa0a8bb6…`）与应用 ZIP（`98d54eef…`）通过完整性校验，去除路径前缀后 20 个文件逐一匹配。下方候选表已更新。上述界面与单元测试使用模拟器构建。未发现可用的 Apple 签名身份或已接入的 Apple、Android 实机，设备签名、安装和实体操作待验。

复核 Android 当前 APK、AAB 的 SHA-256 及压缩完整性、APK 的 16 KiB 对齐与 SDK 26／35、回退包哈希以及两套设备样书 12／12 和 17／17 的哈希。本轮跟踪的 9 个临时目录均已删除，独立清理预览无可清理目录或旧包，保留 8 个已固定的 Android 验收候选。

## 2026-12-17 预览入库和桌面交换的续读页数与跨页批注往返

iOS 在预览入库、导入 Windows 交换位置时，按本地文件记录 PDF、固定版 EPUB、CBZ、AZW4 的页码与总数。桌面传来的 TXT 和可重排 EPUB 只记原文位置，避免把内部文本分段显示为屏幕页码。若导出时章节顺序不兼容，未分页的位置也计入遗漏数。

- iPad Pro 11 英寸 M4 模拟器 18.1 上，修复前 6 个预览和交换用例共 9 处断言失败，包括页数缺失和 TXT 误报页码。修复后通过 `native/ios/check.sh` 运行 `MobileCloudSyncTests` 36 项、`MobileExchangeTests` 27 项、`MobileLibraryTests` 中的 3 项固定页预览与 2 项 TXT 连续阅读预览，共 68 项全部通过，无跳过。核对重开后的页数、缩放、原文位置、重复导入和导出遗漏数。
- 按 README 的跨页 TXT 往返流程，用 Pixel 6 模拟器上的 `7db58b76…` 候选 APK 导出 TXT 与 JSON，随 `SEAREADER_ANDROID_EXCHANGE_DIR` 交给 iPad。输出 `APPLE_CROSS_PAGE_TXT_PASS highlight=1296 pageNotes=[1288, 1312] bookmarks=1`。再用 `--cross-page-txt-return` 回传。Android 从清空后的隔离书库重复导入，确认高亮覆盖两段、只保留一条批注，另有两条页注和一个书签。
- `python3 -B native/tests/verify_apple_workos.py --fixed-resume --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 退出 0。英文 iPhone SE 和日文 iPad Pro M4 上重复验证 PDF 与固定版 EPUB 的首页进度和打开页，共四组通过。与 18.1 相同，使用本地隔离服务。往返数据、临时工程与模拟器均已清理。

## 2026-12-17 iPhone 与 iPad 从云端下载后首次续读的实际页数

云端只提供位置时，iOS 原来能跳到 PDF 或固定版 EPUB 的正确页面，但首页未显示总页数。现在根据已下载原书的物理页数恢复进度。再次收到相同位置时也会补齐旧记录的页数，保留页内锚点和缩放。可重排内容仍等本机分页。

- iPhone 16 Pro 模拟器 18.1 通过 `native/ios/check.sh` 运行 `MobileCloudSyncTests`。旧实现的 36 项中出现 5 处断言失败，修复后 36 项全通过。检查首次打开前的落盘结果、再次同步时不重复写回、同页视口和跨页恢复。
- `python3 -B native/tests/verify_apple_workos.py --fixed-resume` 在英文 iPhone SE 第三代及日文 iPad Pro 11 英寸 M4 模拟器 18.1 通过。修正用例对小屏可见区域的假设后，按文件哈希定位并确认书名。印刷页码重复的 PDF 与固定版 EPUB 分别下载，在首次打开正文前退出并重启。四次首页卡片和进入阅读器后的进度均为第 2 页，共 2 页。原书逐字节一致，每本只下载一次，所有请求均为 GET 且状态为 200。
- 界面使用 Debug 模拟器、隔离会话和本地服务，未重新登录线上 WorkOS。临时目录和测试模拟器已回收。

## 2026-12-17 Android 百分比同步修复后手机、平板多语言回归

<a id="android-7db5-multilingual"></a>

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --apk release/android/7db58b76bcc4-758a38971de2/SeaReader-Android-unsigned.apk` 退出 0，核对原包 SHA-256 `7db58b76bcc4026d89b2c3b2fb9f0a06f4baccb9923423c7dd90f83389e6b91f`。临时签名后通过 16 KB ZIP 对齐检查。各设备实测简中、英文、韩文、繁中、日文、阿拉伯文各一本 TXT 和一本 EPUB。每本都核对翻页、重开、末段与返回原文。每端六份 EPUB 均传递书籍语言。

| 模拟器 | 阅读会话 | 旧编码 | Big5 TXT 重开 | 日文竖排 EPUB 重开 | 阿拉伯文 TXT／EPUB 在进度与查找中跳页 |
| --- | --- | --- | --- | --- | --- |
| Pixel 6 API 35 | 12／12 | 5／5 | 7／14 | 8／14 | ١٧、۱۴ |
| Pixel Tablet API 34 | 12／12 | 5／5 | 5／9 | 3／4 | ٩、۶ |

短 Big5、GB18030 逐字显示，Big5-HKSCS、EUC-KR、Windows-1256 手选后重开正确。两端繁中 TXT 从 GB18030 切回 Big5 后均保留偏移 1712。日文 EPUB 验证竖排、注音、直排数字和左右页缘。另与阿拉伯文 TXT 和 EPUB 一起验证旋转后原文查找标记与两次返回。阿拉伯文检查从右向左段落与拉丁字母混排。平板追加通过原书指定 RTL 的封面、左右页位、单页居中、缩略图跳转和旋转后保留选页。页数按本次设备排版记录。[上版实测](#android-964e-multilingual)保留作对照。

## 2026-12-17 Android 百分比同步修复后的候选包与清理

运行 `python3 -B native/android/check.py --package-release`，63 项 Gradle 任务成功。Release lint、系统分享入口、APK 的 16 KB ZIP 对齐和 APK、AAB 各 4 个原生库的 16 KB ELF 对齐检查通过。新版本 `7db58b76bcc4-758a38971de2` 的校验和、压缩包完整性、最低 API 26 和目标 API 35 通过，未签名原件保留在本机，APK 临时签名副本已用于账户与接力测试。AAB 本轮未安装。

候选表已更新。此前 Apple 的两份归档内 20 个文件相同，多语言和混合分享测试包各 12 项和 17 项哈希匹配。确认回退候选 `964e3e687f53-39c40a9ad1f7` 的两份校验和后，运行 `python3 -B scripts/with-scratch.py --cleanup` 预览并用 `--apply` 清除已被替代的 `3e076eecd56b-3f8872f6cb73`（约 202 MiB）。8 份固定候选保留，再次预览没有可清除的过期候选和遗留临时目录。

## 2026-12-17 重复原书标签的 PDF 在 Android 和 iPhone 间接力

`python3 -B native/tests/verify_mobile_bookmark_relay.py --apk release/android/7db58b76bcc4-758a38971de2/SeaReader-Android-unsigned.apk` 退出 0，出现双方 PDF 通过标记及 `MOBILE_BOOKMARK_RELAY_PASS`，iOS XCTest 0 失败。iPhone 16 Pro（iOS 18.1）和 Pixel 6（API 35，临时签名 Release APK）模拟器采用同一测试账号、独立设备会话和原生同步引擎，通过本地 HTTPS Worker、D1 和 R2 交换数据。WorkOS 使用测试身份。首轮 Android 测试遗漏解析原书标签需要的临时目录，现沿用阅读器的打开参数。旧 APK 复现回传百分比为空，换用 `16f953a7` 的修订版重跑。

1. iPhone 上传两页均印「1」的 PDF。Android 下载并核对原件字节、两页标签以及两条书签的实际页序和名称。进度为第 2 页、100%，本地总页数 2。首次同步无回写。
2. Android 将第二条改成「항구 · الميناء」，仅发送 1 条操作。iPhone 核对第二页、100%，重开书库后仍保留 230% 缩放和页内视口。Android 没有收到 iPhone 私人笔记。
3. iPhone 移除云端原件，Android 保留本机副本。Android 删除第一条书签并移到第 1 页，共 2 条写入。重复同步 0 写入。云端书架和 iPhone 快照均读到第 1 页、50%。iPhone 重开书库后旧视口已清除，两页笔记、第二条书签和本机原件仍在。
4. 同轮通过 UTF-8 书签重建及冲突确认、Big5 TXT 原书往返、竖排 EPUB 两条相近引文定位。PDF 部分使用原生数据接口验证页序、视口持久化与传输，未模拟双指操作。

## 2026-12-17 Android 新位置同步附带可核实的阅读百分比

对照 Windows `CloudLibrarySync.cs` 与 macOS、iOS 的位置写入，Android 过去只发送原文锚点。用 `964e3e687f53-39c40a9ad1f7` 对两页同标签 PDF 运行接力，在第 2 页返回第 1 页时，Android 云端书架读到 `Pdf(page=1), percent=null`，iPhone 独立读取服务端也得到 nil，预期为 50，双方均失败。

Android 现在对 PDF 与固定版 EPUB 直接读取实际页数。可重排 TXT 和 EPUB 复用书架的已完成分页缓存，核对原文位置、字段数和页码范围。换页才按已有同步规则写入，单独重新排版不发送额外进度。缺少可靠页码时只发送锚点。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/7db58b76bcc4-758a38971de2/SeaReader-Android-unsigned.apk` 退出 0。Pixel 6（API 35）与 Pixel Tablet（API 34）各输出 20 条 PASS。临时签名 Release APK，原生界面、SQLite 和隔离模拟传输。新增用例在隔离偏好中提供已知分页记录，核对发送请求。

- TXT 第 3／8 页为 37.5%，可重排 EPUB 第 1／4 页为 25%。固定版 EPUB 两页依次为 50% 和 100%，忽略无关的重排缓存。
- TXT 偏移不匹配、EPUB 同偏移跨块、非数字字段、页码越界与无分页记录均省略百分比。仅更换分页值和最后一次重复同步均无写入。
- 两端同时通过同名版本传输、网络失败恢复、位置和书签冲突、首次合并、重建、私人笔记、离线返回、切换账号、云端书架与本地首页进度展示。真机及线上认证单独验收。

## 2026-12-17 云书架定位修复后复核移动端候选包

用 `bash native/ios/build-ios.sh` 对 `34751d9f` 的 Apple 源码生成未签名设备包 0.1.0（1）。主应用与分享扩展的 App Group 和 arm64 目标检查通过，IPA 和 ZIP 解压校验通过，归一化路径后 20 个文件逐一同哈希。已更新下方候选表。

Android 只改动测试，沿用 `964e3e687f53-39c40a9ad1f7`。当前 APK 和 AAB 校验和与压缩包完整性检查通过，APK 通过 16 KB 对齐检查，最低 API 26、目标 API 35。回退 APK 和 AAB 校验和一致。真机多语言及混合分享样本分别核对 12 项和 17 项。复查本轮日志中的 11 个临时运行目录均已回收，清理预览未发现可移除的废弃目录和过期候选。未签名包仅留在本地发布目录。

## 2026-12-17 iPhone 与 iPad 下载云端原书后定位到所选版本

在 26 本书的列表中，iPad 下载同名版本后曾点按移除却未弹出确认。复查时发现 44 点高的按钮只有 1 点在列表内。首次定位调整后，短书架的 iPhone SE 末行还超出 5 点。现由原生表单在下载完成、核对账号和本地副本后按书目 ID 定位一次，等待新行布局再滚动，账号变化时取消待处理的定位。XCTest 在下载完成后不补滚动，必须同时满足「打开书籍」和「移除云端原书」两个按钮完整落在列表内且可点按。

- `python3 -B native/tests/verify_apple_workos.py --browse-original` 在 iOS 和 iPadOS 18.1 退出 0。首次同步前浏览空书架和两本同名书，下载最后一本。iPhone SE 列表下沿为 631，操作下沿从 636 回到 600。iPad 下沿为 889，操作下沿为 858。两端同步游标仍为 0，只落库所选版本。模拟空间不足和同书传输占用后，手动重试成功。
- `python3 -B native/tests/verify_apple_workos.py --original-download --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 在 iOS 和 iPadOS 26.4 退出 0。将同名版本放在 24 本其他书之间，要求从屏外滚动到目标。两端均滑动 5 次，下载后直接显示两项操作（iPad 两个按钮范围为 580–624 和 630–674，列表下沿为 889），移除确认可取消和重试。
- 四组均为临时回环服务与原生 Debug UI 测试。iPhone SE 第三代使用英文并切换前后台，iPad Pro 11 英寸 M4 使用日文并切换横竖屏。取消 `e0898ccd`，只取 `e744e6d1`，核对原件、网络请求顺序、移除云端副本后本机阅读、重传、第二章续读和两次返回所选版本。未向线上账户写入。

## 2026-12-17 Android 上传竖排 EPUB，iPhone 接回两条相近书签

运行 `python3 -B native/tests/verify_mobile_bookmark_relay.py --apk release/android/964e3e687f53-39c40a9ad1f7/SeaReader-Android-unsigned.apk`，补齐 Android 接力测试包缺失的竖排样书后整轮退出 0。Pixel 6（API 35，临时签名候选 APK）与 iPhone 16 Pro（iOS 18.1 XCTest）使用模拟 WorkOS 身份和两个独立设备会话，走本地 HTTPS Worker、临时 D1 与 R2。测试连接只在接力模式将 Android 指定来源的 PUT 和 DELETE 一同映射至回环服务。UTF-8 书签冲突、私人笔记及 Big5 原件往返均再次通过。

- Android 解析日文竖排 EPUB，取两段各 240 个 UTF-16 码元的引文。两段都含跨第 96、97 个码元的 🐋，仅末字「甲」「乙」不同。创建两条书签、定位到乙，核对 4 条写入后上传原件。
- iPhone 从云端书架下载，原件逐字节相同，首章为从右向左排列的竖排文本。两条书签分别命中偏移 629 和 870，进度为 870。将「港・甲」改为「帰港・甲」，进度移到 629 后同步。
- Android 核对两条完整引文、名称与本机位置，接收时 0 回写、0 冲突。移除云端原书后本机原件不变，iPhone 核对乙的书签标识、重开书库的两条书签、进度和原件。两端专用断言及 `MOBILE_BOOKMARK_RELAY_PASS` 通过。此项覆盖解析与同步，竖排画面另由阅读器用例验收。

## 2026-12-17 iPhone 与 Android 接力同步 Big5 原书、位置和多语言书签

运行 `python3 -B native/tests/verify_mobile_bookmark_relay.py --apk release/android/964e3e687f53-39c40a9ad1f7/SeaReader-Android-unsigned.apk`，退出 0。iPhone 16 Pro（iOS 18.1 XCTest）与 Pixel 6（API 35，临时签名 Release APK）通过本地 HTTPS Worker、临时 D1 和 R2 交换实际数据。模拟 WorkOS 身份，经原生授权和兑换流程签发同一账号的两个不同设备会话。未连接生产服务。

1. 原有 UTF-8 两轮删除重建、同位置离线改名冲突确认、私人笔记隔离全部通过。
2. iPhone 自动识别 `cloud-big5.txt`，同步「海港」偏移 6，核对未上传状态，再上传私有原书。Android 从云端书架下载，逐字节和逐字符核对 105 字正文，自动识别 Big5。首次接收位置为 6，无回写。
3. Android 移到第四处「燈塔」偏移 72，发送进度及书签「燈塔 · 항구 · الميناء」，共 2 条写入。iPhone 直接核对云端快照，再从原生同步引擎接收，移除云端原书并重开本机书库，确认进度、书签位置及名称一致，没有 Android 私人笔记。
4. Android 再读云端书架，原书已移除，位置和书签仍在。再次同步 0 写入，原件字节未变，私人笔记、名称、进度均保留。两端专用通过标记和 `MOBILE_BOOKMARK_RELAY_PASS` 均已输出。

## 2026-12-17 Android 云书架返回修复后两种屏幕多语言实测

<a id="android-964e-multilingual"></a>

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --apk release/android/964e3e687f53-39c40a9ad1f7/SeaReader-Android-unsigned.apk`，退出 0。临时签名安装的候选 APK 原件 SHA-256 为 `964e3e687f536a8e21c48e1674d980c9cbf794f1cd333647019a9e00ac8980ba`，签名后仍满足 16 KB ZIP 对齐。两台模拟器分别跑完简中、英文、韩文、繁中、日文、阿拉伯文各 1 份 TXT 和 1 份 EPUB。逐本检查开篇和翻页、重开位置、末段与返回原文。六份 EPUB 的书籍语种均传到阅读界面。

| 设备 | 阅读 | 旧编码 | Big5 TXT 重开 | 日文竖排 EPUB 重开 | 阿拉伯文 TXT／EPUB 页码输入 |
| --- | --- | --- | --- | --- | --- |
| Pixel 6，API 35 | 12／12 | 5／5 | 8／15 | 8／14 | ١٨、۱۴ |
| Pixel Tablet，API 34 | 12／12 | 5／5 | 5／9 | 3／4 | ٩、۶ |

短 Big5、GB18030 解码显示正确，手选 Big5-HKSCS、EUC-KR 和 Windows-1256 后重开正确。繁中 TXT 手动从 GB18030 切回 Big5 均保留偏移 1712。竖排 EPUB 检查注音、直排数字、英文引文语种和右起翻页。日文竖排 EPUB、阿拉伯文 TXT 和 EPUB 在旋转后恢复原文字形的查找标记和两次返回位置。阿拉伯文两种数字均在进度与查找中实际跳页，正文检查 RTL 与拉丁混排。平板另通过固定版 RTL 封面、左右页位、居中单页、缩略图跳页和旋转后选中页。

## 2026-12-17 移动阅读位置修复后的设备包校验

用 `bash native/ios/build-ios.sh` 生成包含 `d0eecdea` 和 `1e5c4394` 的未签名 0.1.0（1）归档，更新下方候选表中的两个 Apple SHA-256。主应用与分享扩展均为 arm64、最低 iOS 18.0，App Group 一致。核对 iPhone 和 iPad 设备支持、10 类文档与 3 种界面语言，IPA 与应用 ZIP 中的 20 个文件逐一匹配。Apple 真机签名安装仍待验证。

重复校验当前 Android APK 和 AAB 的 SHA-256 与压缩包完整性、APK 的 16 KB ZIP 对齐和 SDK 26／35，以及回退候选的两个 SHA-256。多语言与混合分享样书包分别通过 12 项和 17 项哈希核对。清理预览没有待清理的遗留工作目录或被替代候选，保留 8 份已固定的 Android 候选。

## 2026-12-17 iPadOS 26.4 手动滚动时保留段内位置

在 iPad Pro 11 英寸 M4 从同步位置打开 TXT 后，向上慢拖约 375 点，T000245 却从 y=81 移到 2098。单独重跑再次失败。临时副本记录显示，手势开始后滚动位置又指向了整个正文块。仅移除顶部对齐会让 TXT 移动 2100 点、EPUB 移动约 1770 点，原先只要求向上移动超过 90 点的测试没有发现这一点，未采用该方案。

可重排正文保留应用发出的定位指令，手动滚动按可见正文与滚动阶段记录，避免将系统回报的可见块 ID 当作新的整块对齐请求。固定版与漫画保持原有双向绑定。保留原先的方向、行内偏移、可见行和冷启动检查，另要求慢拖并停稳后实际移动距离与手势相符，允许误差取 55 点与拖动距离 25% 中较大者。

运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --continuous-source-sync-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。表中单位为 UTF-16 偏移。每次先验证未滚动时保留原始行内位置，再滚动、退出、删除本机页码及视口数据、冷启动，核对显示行及最终存盘值。使用 Release 模拟器与隔离书库，直接提供同步原文位置。

| 模拟器 | TXT 接收 → 续读 | EPUB 接收 → 续读 | 结果 |
| --- | --- | --- | --- |
| iPhone 16 Pro，18.1、26.4 | 1963 → 2024 | 563 → 624 | 两个版本均通过 |
| iPad Pro 11 英寸 M4，18.1、26.4 | 1963 → 2048 | 563 → 648 | 两个版本均通过，26.4 另单独复验通过 |

同一修复用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --chapter-reading-order-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 在 iPadOS 26.4 复验三章 EPUB。双页 9 页共 5 屏，核对 208 个标记。连续滚动向前再向后跨过只有一行的中间章，前后章界共 4 次同时可见相邻正文，返回第一页。

## 2026-12-17 Android 发布候选的连续阅读位置与书签复验

用 `python3 -B native/tests/verify_android_multilingual.py --device both --continuous-source-sync-only --apk release/android/964e3e687f53-39c40a9ad1f7/SeaReader-Android-unsigned.apk` 在隔离模拟器上复验。第一次手机在 EPUB 书库页等待宿主窗口焦点超时，下一轮手机通过，平板的 TXT 可见行对应 2016，库中仍是 1720。首轮未捕获哪个窗口持有焦点，后两次手机没有复现。现于失败并关闭活动前记录窗口焦点、附着和销毁状态。

原测试从输入队列空闲起固定等待 450 毫秒，惯性滚动可能尚未结束。现按实际顶部条目和像素坐标连续稳定 450 毫秒判定停稳，总等待上限 5 秒，取样时再次检查坐标。等候条件不读取数据库，仍逐项核对独立测量的原文行、存盘偏移、账号和书签，并在本机重开和清除本机视口后用同步锚点重开。未改应用或候选包。

| 模拟器 | TXT 接收 → 滚动 | EPUB 接收 → 滚动 | 结果 |
| --- | --- | --- | --- |
| Pixel 6 API 35 | 1720 → 1988 | 432 → 560 | 两项通过 |
| 平板 API 34 | 1720 → 1834 | 432 → 546 | 两项通过 |

旧版视口与 TXT 切回翻页后的行定位也通过。此轮直接测试本机云端位置转换及原生界面，没有调用线上 WorkOS。

## 2026-12-17 iPad 横竖屏重排保留重传原书的指定段落

iPad Pro 11 英寸 M4（iPadOS 18.1）回归发现，移除云端原书、重传、再续读并转回竖屏后，第二章的 “The harbor signal was restored.” 离开了当前页。复现时原文偏移为 2262，横屏实测页覆盖 UTF-16 区间 [1947, 2318)。旧的长文本视图仍参与取样，提供了 1411.5 点的滚动距离和页外偏移 2589。重排采用了这条记录，导致错误位置写回书库。

现在按原章节和完整分页匹配仍在窗口内的正文视图。插图前后的正文子区间保留归属页，恢复滚动距离也使用同一页。重排或读取已存分页位置时拒绝跨章和越界记录。验收脚本在返回书架后要求存盘偏移恰好等于第二章起点 2262。

用 `python3 -B native/tests/verify_apple_workos.py --original-download` 复验 18.1，再以 `--browse-original --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复验 26.4。两个版本的英文 iPhone SE 第三代与日文 iPad M4 共四组均通过。手机切后台、平板双向旋转后均核对正文、选中版本、书架按钮和最终存盘位置。26.4 另核对首次同步前浏览空书架与非空书架，游标仍为 0。使用 Debug 模拟器、预置会话与本地回环服务。

完整布局套件首轮 85/86 通过。失效的连续滚动测试用重复 260 次的段落构造 EPUB，未提供解析器核实的章节顺序，按 `88257ad9` 的规则没有安全锚点。保留滚动、UTF-16 位置和接收端恢复断言，增加三种情况：引文重复且章节顺序未核实时拒绝收发纯偏移，唯一引文能定位，已核实的章节顺序允许纯偏移。未改云端定位规则。通过 `native/ios/check.sh` 在 iPadOS 18.1 Release 模拟器启用测试访问，重跑 `MobileLayoutTests` 86 项及 `MobileCloudSyncTests` 35 项，121 项全部通过。新增 UIKit 用例覆盖旧长页与实测页重叠、子区间、脱窗视图、越界偏移与跨章记录。

## 2026-12-17 WorkOS 本地预览的多语言返回页和四端授权隔离

运行 `scripts/with-scratch.sh node website/workflow.mjs preview`，本地 HTTPS 账户页可访问，注册和 WorkOS 可用，邮件验证码关闭。为 Windows（zh-Hans-CN）、iOS（ja-JP）、macOS（en_GB）、Android（en-US）分别生成独立的授权请求。有效期均为 600 秒，浏览器入口均返回 302 至 WorkOS，S256 和本地 HTTPS 回调匹配。依次在本地回调模拟拒绝，四次 303 后分别打开中文、日文、英文、英文返回页，核对实际 HTML 语言。每次核对四端兑换状态，共 16 项符合预期，已取消返回 410，其余返回 202。预览停止后确认 8787 端口释放。

`scripts/with-scratch.sh node website/workflow.mjs check` 共 34 项通过，0 失败、0 跳过。包含四端共享书库、退出和撤销设备、EPUB 原书权限和移动端位置保留。本地 HTTP 冒烟与 staging 部署预演通过。使用临时数据库和测试身份，未提交真实账号、修改 WorkOS 控制台或部署。

## 2026-12-17 云端书架返回修复的 Android 设备归档及退出回归

用 `python3 -B native/android/check.py --package-release` 构建 `964e3e687f53-39c40a9ad1f7`。用同一 APK 执行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only --apk release/android/964e3e687f53-39c40a9ad1f7/SeaReader-Android-unsigned.apk`，Android 15 手机与 Android 14 平板原生测试均退出成功。覆盖离线退出先清本机加密凭据、同步记录损坏后恢复、401 和 409 后的本地清理及新会话保护、同名设备按登录时间撤销、当前设备保护、待兑换期间重开浏览器及取消、登录和同步操作的无障碍焦点。使用隔离接口和模拟会话。

[设备归档表](#mobile-packages-dec16)已更新。Android APK、AAB 通过 ZIP 和 SHA-256 检查，各 4 个原生库通过 16 KB ELF 对齐。APK 通过 16 KB ZIP 对齐，最低 API 26，目标 API 35。Apple 现有归档的 20 个文件一致，两份设备样书包的 12 和 17 项哈希均匹配。已核对回退候选 `3e076eecd56b-3f8872f6cb73`。清理预览只列出 `4a36b4352409-314555db8626`，执行后释放约 202 MiB，保留 8 份固定候选。复查未发现可清理的过期候选。

## 2026-12-17 Android 阅读器重建后返回云端书架

旧 APK `3e076eecd56b-3f8872f6cb73` 在 Android 15 手机上复现。隔离书架共有 24 本 TXT，从第 11 行打开本机原书，窗口重建前后均读到第二章，系统返回后无法找到原书的「打开书籍」。此前入口只由旧 Activity 的回调持有。现通过同一进程的配置变更机制保留书架数据、所选版本、列表首行与相对偏移，以及会话令牌的摘要。没有将书架、窗口对象或令牌写入系统保存状态。返回前读取加密会话、核对摘要与拒绝状态，重新检查本机文件可用性。若会话不再匹配，关闭账户窗口。应用进程被系统终止后不保留该临时书架。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/964e3e687f53-39c40a9ad1f7/SeaReader-Android-unsigned.apk` 在 Android 15 手机、Android 14 平板临时签名运行，各 19 项通过。先进行同尺寸重建，返回后首行仍是第 11 行，顶部像素与打开前一致。再把该书放到列表靠下的位置，重新打开、切换横竖屏并返回，直接从可见按钮第三次打开。旋转回初始方向后切换测试账号，返回时验证账户窗口已关闭、旧身份不再出现。每次重建前后均读到第二章指定原文。测试服务只收到账号 A 最初的一次书架请求，无写入，账号 B 没有请求。原有同名书、下载与移除、冲突处理及多语锚点检查均通过。

## 2026-12-17 Apple 云端书架在后台切换和旋转后返回同一版本

运行 `python3 -B native/tests/verify_apple_workos.py --browse-original --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，用预置测试会话和回环服务驱动 Debug 原生界面。英文 iPhone SE 第三代在阅读中两次回主屏幕、激活应用。日文 iPad Pro 11 英寸 M4 第一次阅读从竖屏转横屏，重传后续读从横屏转回竖屏，逐次核对应用窗口宽高确已变化。两端均在切换前后读到第二章原文。每次关闭阅读器后无需滑动，所选版本的「打开书籍」按钮在屏幕内、标签匹配、可点击，同名未下载版本没有阅读入口。

两端还验证首次同步前的空书架和非空书架、多语书签、取消和确认同名不同版下载、移除云端原书、空间不足和传输占用后重试。服务请求逐项匹配，无额外同步或传输。持久化检查确认只导入 `e744e6d1` 对应的原书、字节不变、保留第二章位置和同步游标 0。此次只改测试和验收脚本，沿用已有 Apple 设备归档。

## 2026-12-17 iPhone 与 iPad 系列卷册冷启动返回（LIB-02）

扩展原生 UI 验收书库。48 个匹配系列之外，另一个系列包含 52 本英语 EPUB。搜索 `part`，确认首卷被排除且目标卷起初在屏幕外。滚动并打开目标卷，核对书名与英文正文，回到主屏幕、终止应用并重新启动，再核对同一卷和正文。返回书库后先验证目标书卡在屏幕内且可点击，再找回搜索栏核对 `part`。该检查要求目标卷可见，未要求像素级对齐。保留原有总览与卷内独立搜索、纯空格与首尾空格查询、详情打开第 2 卷及下一卷 1.5、再次冷启动与总览返回检查。

| Release 模拟器 | 长列表目标 | 总览首行与打开系列 | 冷启动检查点 |
| --- | --- | --- | --- |
| iPhone 16 Pro，iOS 18.1 | 第 23 卷 | 14 → 17 | `qa-series-15` |
| iPad Pro 11 英寸 M4，iPadOS 26.4 | 第 45 卷 | 19 → 22 | `qa-series-20` |

两端均通过，返回总览后首行与原先相差不超过一行，持久化的总览查询仍为 ` h `。复跑命令为 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --series-overview-only` 和 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --series-overview-only`。

iPhone 初测从列表深处下拉一次未能露出搜索栏，改为核实目标卷后按需连续下拉。后续一次在读取总览快照时触发 iOS 18.1 的 `XCTAutomationSupport.runtime_issue_os_log_fault_callback` 崩溃，堆栈显示高日志量隔离。仅本测试在 iOS 18.2 以前关闭活动日志，应用源码未变。另一次模拟器启动失去响应已中止并清理，新建临时模拟器后全流程通过。

## 2026-12-17 系列卷册修复后的设备候选包与清理

用 `python3 -B native/android/check.py --package-release` 生成未签名 APK、AAB，更新[设备归档表](#mobile-packages-dec16)。两份 Android 归档的 SHA-256、ZIP 完整性和各 4 个原生库的 16 KB ELF 对齐均通过，APK 另验 16 KB ZIP 对齐、最低 API 26 和目标 API 35。Apple 应用源码未改，沿用现有未签名 IPA 和应用 ZIP，重新逐项比对 20 个文件。设备样书包分别核对 12 和 17 个文件哈希。

新候选 `3e076eecd56b-3f8872f6cb73` 与回退候选 `4a36b4352409-314555db8626` 均通过清单检查。预览后用 `python3 -B scripts/with-scratch.py --cleanup --apply` 清理唯一符合规则的旧目录 `b5a95fffc509-ce6d7ae6a781`（约 202 MiB）。8 份固定候选保留，复查无待清理的过期候选。

## 2026-12-17 Android 新候选包的账户切换与同步回归

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/3e076eecd56b-3f8872f6cb73/SeaReader-Android-unsigned.apk`。Android 15 手机与 Android 14 平板各输出 18 条 PASS，两次原生测试正常结束。覆盖 SQLite v30 迁移、账号 A → B → A 隔离、从云端书架打开本地版本与离线返回、同名版本区分、原书删除与重新上传、上传配额失败重试、单本传输、进度及书签冲突选择和过期确认。重建的书签使用新标识，旧离线编辑仍须确认。

两台模拟器均通过 Big5、UTF-16 代理对及竖排 EPUB 位置和书签检查，竖排样本核对第 0 页、偏移 870。另验固定版 EPUB 物理页和书签上传、同页视口保留及 SQLite 冷读。此轮运行原生应用及隔离测试数据，未向线上提交身份或传输用户书籍。[四端真实授权与同步](#workos-public-all-four-native)另有内测版本和环境记录。

## 2026-12-17 Android 系列最后一卷移除后返回总览（LIB-02）

用 `57dcb5d1` 对应的 Release APK `3e076eecd56b-3f8872f6cb73` 重跑 `--device both --series-overview-viewport-only`。在隔离书库中将总览滚到第 11 个系列，从第 13 个系列内搜索 `Volume`，直接从临时数据库移除其唯一书目，再重建 Activity。Android 15 手机和 Android 14 平板均回到筛选后的 47 个系列，首行第 11 个系列、顶部 −11 px，前两行内容与坐标不变，第三行由第 13 个变为第 14 个。此项模拟书目在窗口重建前消失，未操作用户书库。第 16 个系列内的卷册返回与第 18 个系列的跨卷导航也再次通过。

## 2026-12-17 Android 系列卷册与总览分别恢复（LIB-02）

Android 15 手机在旧 APK `4a36b4352409-314555db8626` 上稳定到达第 16 个系列的第 15 卷（顶部 −17 px）。重建 Activity 后首行回到列表头（书名为空，偏移 0）。EPUB 元数据尚未返回时，书库过早绘制总览，丢失了卷册列表位置。现在索引期间保留卷册位置并允许返回，加载完成后按书籍 ID 和像素偏移还原。索引完成后若系列已经不存在，则回到原总览。系列消失的独立实测见同日「Android 系列最后一卷移除后返回总览」。

使用 `python3 -B native/tests/verify_android_multilingual.py --device both --series-overview-viewport-only --apk release/android/3e076eecd56b-3f8872f6cb73/SeaReader-Android-unsigned.apk` 对临时签名的 Release 包回归。49 个系列中有 48 个匹配总览关键词，第 16 个系列有 53 本。筛选 `Part` 后，Android 15 手机首行第 15 卷、Android 14 平板首行第 23 卷，重建 Activity 及打开该书、结束并重新启动 Activity、读到英文正文再返回后，两者的首行书名和 −17 px 偏移均完全一致。再返回核对总览的全部可见行和位置，并检查阅读检查点分别保留两层搜索词。

原第 18 个系列的工具栏返回、系统返回、详情打开第 2 卷和下一卷 1.5、续读返回、纯空白与首尾有空白的查询均通过。总览首行是第 16 个系列（−11 px），手机 14 行、平板 13 行逐行一致。平板首轮在返回总览时超时，测试改为等标题完成布局、窗口获得焦点且输入法隐藏再操作，保留两条返回路径和全部位置断言，两种模拟器全程重跑通过。

## 2026-12-17 WorkOS 四端重开登录页与旧回调隔离

用 `scripts/with-scratch.sh node website/workflow.mjs preview` 读取本地配置。HTTPS 账户页返回 200，注册开放，WorkOS 可用，旧邮件验证码关闭。以 iOS、Android、macOS、Windows 为设备名各发起一个原生授权请求，均为 200、有效期 600 秒。每个入口连续打开两次，八次均返回 302，目标为 WorkOS AuthKit，采用 S256，回调指向 `https://localhost:8787/auth/callback`。逐对核对两次打开的浏览器 Cookie 与 state 均有变化。

携带旧页面的 Cookie 和 state 模拟拒绝，四次回调均返回 303，各自的授权兑换仍为 202。改用新页面依次取消 macOS、iOS、Windows、Android，每次重新检查全部四个请求，只有已取消的设备返回 410，其余仍为 202。预览停止后 8787 已释放。范围为临时数据库上的本地协议验证，没有提交真实身份或修改线上配置。[四端原生客户端真实授权与同步记录](#workos-public-all-four-native)使用此前的内测构建。

## 2026-12-17 查找与旋转修复后的移动端交互验收及归档

Android 15 Pixel 6 和 Android 14 Pixel Tablet 分别通过 `--reader-interactions-only` 的全部阅读交互组。可用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-interactions-only --apk release/android/4a36b4352409-314555db8626/SeaReader-Android-unsigned.apk` 复跑。手机在双设备运行中全部通过，平板遇到下文所述转屏点按问题，最终用 `--device tablet` 从头复跑通过。两次安装同一 APK。详见下文查找与 PDF 记录。

- 书签及页笔记覆盖 v29 迁移、键盘和触摸、重命名、重试、窗口重建、拒绝过期写入、删除笔记保留书签。两端 TXT、EPUB、PDF 各冷启动检索笔记并跳转。选字查找、普通复制和复制来源均覆盖 TXT、横排及竖排 EPUB、PDF，核对原位置与选区。已存摘录覆盖简中、英文和日文界面的五种来源。
- Apple 最终四次界面验收与 Android 两种尺寸的通过范围见各节。设备版 `bash native/ios/build-ios.sh` 重新构建，主应用及扩展通过 arm64、iOS 18.0、App Group、十种文档类型与三套语言检查。IPA 和应用 ZIP 共 20 个文件逐项相同。Android `python3 -B native/android/check.py --package-release` 通过 Release lint、分享入口和 APK、AAB 各四个原生库 16 KB ELF 对齐检查，另验 APK 16 KB ZIP 对齐、最低 API 26 与目标 API 35。
- [归档表](#mobile-packages-dec16) 已更新四份未签名设备包。Android 当前及回退包的 SHA-256 清单通过，真机样书包分别核对 12 和 17 项。先预览后执行 `python3 -B scripts/with-scratch.py --cleanup --apply`，分两次移除 `735765ff0417-3dde6f7ce8f4` 和 `38c6b607c4a9-6c0ebe3df9bd`，合计 437,396 KiB。保留八份固定候选。实体设备及发布签名待验。

## 2026-12-17 iOS 与 iPadOS 查找定位及手动浏览

- iPad Pro 11 英寸 M4 iPadOS 26.4 首轮 PDF 查找从 251 切回上一批 250，重新打开列表后未见选中行，界面快照只显示到第 248 条。初次改为列表内容大小变化时重新定位，iPad 通过，但 iPhone 16 Pro iOS 18.1 的 TXT 用例连续滑动后仍停在 271 附近，无法到达 291。
- 现在仅在打开列表或切换选中行后的前 500 毫秒内校正估算行高。收到触摸跟踪或拖动事件即停止，未上报拖动阶段时也会结束校正。保留整行可见、选中、批次及正文检查。新增重选 PDF 第 251 条后仍能沿原路径前进 252 的界面断言。
- 最终用同一次 Release 模拟器构建，分别在上面两台设备的全新隔离模拟器执行 PDF 和 TXT，四项全部通过。安装可执行文件 SHA-256 均为 `2be12289cf583ebda21e11640b0e4f191c61be7323a37568a8e63a560a0441d2`。两端都能自动显示 PDF 第 250 条，250、251 跨批往返，重选 251 后进到 252，连续返回开篇，清空再查，核对渲染选区与原件哈希。TXT 重新打开时 271 已选并可见，手动滑至 291，重选 271 后仍能到 291，改选 281 后替换旧分支。
- 可用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --pdf-find-step-only` 复跑。TXT 改用 `--reader-find-continuity-only`，平板设备参数改为 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。

## 2026-12-17 Android 旋转后继续查找 TXT 和 EPUB

旧 APK `b5a95fffc509-ce6d7ae6a781` 在 Android 15 手机模拟器上重现。打开第二批第 251 条，再到第 252 条并返回，转屏后第 251 条仍有下划线，但查找框已丢失关键词。原先只有 PDF 在配置变化时保留结果。

- 查找现通过 Activity 的进程内保留对象传递草稿、结果批次、当前行、列表位置、实际命中和跳转历史。重新打开同一本书才绑定新窗口回调，检查书目或预览标识、格式、编码、原文分块数、固定排版模式与 OCR 数据。清空后单独保留未提交的草稿。未把新查找缓存写入书库，不承诺进程终止后恢复查询。
- 大 TXT 从开篇重建时，若还有已完成的查找，先按原分块数重新建立索引，以便前进到第六块之后。无查找的普通开篇仍按原来的六块启动。
- 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 模拟器上运行 `--reader-interactions-only`，安装同一 APK `4a36b4352409-314555db8626`。带中英文及补充平面字符的 TXT 和 EPUB 分别经过两次转屏，恢复第二批关键词和选中行、精确下划线、重选后的前进记录及从开篇到 251 再切回上一批 250。清空后只输入草稿，重建后草稿保留，无旧结果入口。两台设备同时复验 PDF、OCR、缩放后平移返回及分页和连续 TXT。
- 手机首轮在同屏第 252 和 253 条切换时读到错误的原文偏移。测试现等待窗口焦点、目标文字和精确偏移同时成立。平板首次在 EPUB 第二次旋转后仍停留在第 1 页，前进按钮仍在。改为等分页完成、界面稳定后再取坐标真实点按，原有高亮断言不变。用同一生产包复跑，两次失败点均已通过。

## 2026-12-17 Android PDF 重选、缩放及窗口恢复

Android 15 手机模拟器用上一版 APK `38c6b607c4a9-6c0ebe3df9bd` 复现。第 250 条进入下一批第 251 条，点上一条回到 250，返回 251 并重建 Activity。重开列表仍显示 251 已选，但点击它后「回到跳转位置」消失。Android 现核对当前搜索、所选行、实际绘制的区域和可见视口。完整可见的相同命中不再增加返回记录。OCR 没有文字矩形，检查整页。已经平移到屏幕外的命中则重新定位，并保存平移后的视口。

`python3 -B native/tests/verify_android_multilingual.py --device both --pdf-find-step-only --apk release/android/b5a95fffc509-ce6d7ae6a781/SeaReader-Android-unsigned.apk` 通过。Android 15 Pixel 6 和 Android 14 Pixel Tablet 均完成以下操作。

- 重建后重选 251 仍能前进到 250，在 OCR 页回退并重选 256 后仍能前进到 255。检查原生矩形实际绘制、OCR 页无多余高亮、上一批和下一批、F3／Shift+F3、草稿、清空和换词。
- 点击第 1 条，缩放至 230%，通过系统无障碍操作平移到搜索着色完全离开视口。重选第 1 条恢复着色，返回后确认无可见着色、比例仍为 230%，两个方向的归一化中心误差各小于 0.015。再前进恢复第 1 条的精确着色和已选行。原 PDF、已保存 OCR 和用户高亮均未被修改。

## 2026-12-17 iPhone 与 iPad 重选查找结果及改选分支

iPhone 16 Pro iOS 18.1 与 iPad Pro 11 英寸 M4 iPadOS 26.4 均在全新的 Release 模拟器上完成界面复验。使用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --reader-find-continuity-only`，平板改用 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。分别核对 TXT 样书 SHA-256，最终安装的模拟器可执行文件 SHA-256 为 `e63cfb94fca9fc3f59fd7be95377a65bc51fc70a33c97b80d3e6302d2bb1abe4`、`80613f4455e29ec62d7f9e6c95788f7b0a21af33500fae034fa0b9e171c1c7a1`。

- 在 520 次命中的第二批选择第 271 条，再打开第 291 条，返回后确认 271 仍选中。重选 271 后面板关闭，仍能前进 291、返回 271、再返回开篇。重新前进到 291 并返回 271 后，改选 281 清除原前进分支，271 和 281 仍能往返。两台设备均核对可见正文，验收脚本同时要求重选、分支替换和原位恢复三项通过。
- iPhone 首跑在查询第 281 条正文时中断。系统报告显示日志限流后注入的 `XCTAutomationSupport` 日志回调发生 SIGSEGV。仅为此用例在 iOS 18.2 之前启动被测应用时设置 `OS_ACTIVITY_MODE=disable`。第二次未崩溃，但点击第 281 条后没有读到正文标记。自动化滚动现要求列表行完整显示并避开底部边缘，点击后另验面板关闭。保留所有正文和历史断言，在两种设备按相同条件重新跑完，退出码均为 0。只改测试，未更改 iOS 生产代码或设备包。已清理本次崩溃报告、临时模拟器和构建目录。

## 2026-12-17 本地 WorkOS 预览与四端并发取消

运行 `scripts/with-scratch.sh node website/workflow.mjs preview`，使用被 Git 忽略的本机配置及临时数据库。HTTPS 账户页 200，可用性接口报告注册开放、WorkOS 启用、旧邮件验证码停用。以 iOS、Android、macOS 和 Windows 设备名各发起独立的原生协议请求，四次启动均为 200，同源浏览器入口 302 到 WorkOS AuthKit，应用 ID 与本机配置相同，S256、四个不同的 state 及 `https://localhost:8787/auth/callback` 均符合预期。四次兑换均为 202 等待授权。

携带对应的浏览器 Cookie 和 state 模拟 Android 拒绝授权，回调 303，兑换 410，其他三份请求仍为 202。再依次取消 Windows、iOS、macOS，三次各为 303 和 410，全程没有签发设备会话。退出预览后确认 8787 已释放。本次验证限本机协议，未向 WorkOS 提交身份、变更线上配置或创建用户。此前四个原生客户端真实授权与同步结果见[线上内测](#workos-public-all-four-native)。

## 2026-12-17 重选查找结果修复后的 Android 候选包

`55c8e43f` 的 Android 生产代码通过 `python3 -B native/android/check.py --package-release`，Release lint 和系统分享入口通过。下方归档表已更新 APK 和 AAB 的路径及 SHA-256，二者各四个原生库通过 16 KB ELF 对齐，APK 通过 16 KB ZIP 对齐，最低 API 26、目标 API 35。上轮 Apple 设备包未改，IPA 和应用 ZIP 的 20 个文件逐一匹配。两份真机样书包分别通过 12 和 17 项哈希核对。

当前版 `38c6b607c4a9-6c0ebe3df9bd` 和回退版 `735765ff0417-3dde6f7ce8f4` 的校验清单均通过。运行清理预览后用 `python3 -B scripts/with-scratch.py --cleanup --apply` 移除已替换的 `4ed3c76256a0-46d2354c72da`（218,808 KiB）。保留八份固定候选，复查无可清理的过期候选或遗留临时目录。未签名，未验收真机。

## 2026-12-17 Android 重选当前查找结果保留前进记录

旧包 `735765ff0417-3dde6f7ce8f4` 在 Android 15 手机模拟器复现。TXT 查找第 252 条、打开第 253 条、返回第 252 条，从第二批列表再点已选行，原来的「回到跳转位置」消失。问题在于分页和连续滚动都传了定位偏移，旧逻辑直接认定为新跳转。

分页现核对原文锚点及页内偏移，连续滚动额外核对实时可见位置，仍需同一次查找、同一命中和相同高亮。不同位置、不同命中继续按新跳转处理。真实滚动位置可单独返回。

- Android 15 Pixel 6 和 Android 14 Pixel Tablet 两台隔离模拟器安装同一候选 APK `38c6b607c4a9-6c0ebe3df9bd`，运行 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-find-continuity-only --apk release/android/38c6b607c4a9-6c0ebe3df9bd/SeaReader-Android-unsigned.apk` 通过。入口分别要求单页 TXT、连续 TXT、流式 EPUB 的重选结果。
- 两种 TXT 布局重选 252 后均能前进 253、返回 252、再返回开头，开头无多余返回记录。连续布局另滚动半屏，待原文偏移改变后再选 252，确认旧前进记录消失，返回准确恢复滚动后的偏移。单页另验 32 条容量、改编码、未提交草稿和换书隔离。
- 流式 EPUB 跨批次跳过 OCR，返回正文第 251 条后重选对应的列表第 252 行，仍能前进到正文第 250 条。核对原文偏移、下划线范围、触摸与 Alt+PageUp／Down，主动跳到 OCR 后旧前进记录清除。

## 2026-12-17 离线改名冲突的 iPad 复验与移动端归档

- iPad Pro 11 英寸 M4 iPadOS 26.4 临时模拟器通过 `native/ios/check.sh` 运行 35 项 MobileCloudSyncTests、5 项 MobileBookmarkPreviewTests 和 1 项页笔记独立及过期写入测试。41／41 通过，含重新选择当前书签、保留私人笔记。iPhone 和 iPad 共 82／82，Android 两种模拟器共 36 组通过。另见下方双向接力。
- `bash native/ios/build-ios.sh` 通过，主应用和分享扩展均为 arm64、最低 iOS 18.0，核对 App Group、10 种文档类型和三套本地化。IPA 和应用 ZIP 内 20 个文件逐一匹配。`python3 -B native/android/check.py --package-release` 通过，APK 和 AAB 各四个原生库通过 16 KB 对齐，另验 APK 的 ZIP 对齐和最低 API 26、目标 API 35。
- 更新下方四份未签名候选包的路径及 SHA-256。两份样书包分别核对 12 和 17 项哈希。确认 Android 当前版 `735765ff0417-3dde6f7ce8f4` 和回退版 `4ed3c76256a0-46d2354c72da` 后运行清理预览与 `--apply`。仅移除旧候选 `0505ada84d63-8bba8a84cafa` 约 213 MiB，保留八个固定版本。

## 2026-12-17 iPhone 与 Android 双向重建书签接力

运行 `python3 -B native/tests/verify_mobile_bookmark_relay.py --apk release/android/735765ff0417-3dde6f7ce8f4/SeaReader-Android-unsigned.apk` 退出 0。使用 Pixel 6 API 35 的临时签名 Release APK、iPhone 16 Pro iOS 18.1 XCTest 和同一个本地 HTTPS Worker。使用模拟 WorkOS 身份签发两个独立设备会话。两端通过各自原生同步代码读写临时 D1。

1. Android 删除并重加原文偏移 8 的书签，iPhone 一次同步接回韩文名称。互相改名后由 iPhone 删除，Android 同步两次，核对笔记保留和没有额外写入。
2. Android 重加「第二轮」，iPhone 接收、删除并重建。Android 在拉取这两个变化之前将本机名称改为「离线编辑」。同步后收到新标识的冲突，发送数为 0。直接读取服务端快照，名称仍是 iPhone 设置的「重建」。Android 明确选择保留本机名称后只写一次，iPhone 收到并核对「离线编辑」。再次删除后，两边分别保留原来的私人笔记。

核对两端输出和 `MOBILE_BOOKMARK_RELAY_PASS`。测试完成后两个临时模拟器均已回收。未连接线上账号，未操作实体设备。

## 2026-12-17 iOS 离线改名与重建时展示当前版本

在 iPhone 16 Pro iOS 18.1 模拟器新增 `testOfflineNameChangesReviewTheReplacementAndRejectStaleChoices`。修复前两处冲突仍引用被删除的原标识，无法按当前的云端名称作选择。修复后仅当原记录已被删除，且同书同原文位置有唯一可匹配的新书签时，才把本地观察记录和待处理冲突关联到新标识。旧版本号和旧确认不会转给新记录。

用 `native/ios/check.sh` 运行 MobileCloudSyncTests 35 项、MobileBookmarkPreviewTests 5 项和页笔记独立及过期写入 1 项，共 41／41 通过。用例核对改名和明确清空两种离线操作。重新加载后保留一条本机名称，另一条在确认前被重建。旧确认失效，重新选择云端后核对两条笔记、位置和实际写入，只有选定的本机改名被提交。使用本机隔离服务。

## 2026-12-17 Android 离线改名不能自动覆盖同一位置的新书签

修复前用 `4ed3c76256a0-46d2354c72da` 在 Pixel 6 模拟器复现。安卓离线改名和清空名称时，另一端删除原书签并在原位置重加。两代记录的版本号均为 1，旧版错误地向两条新记录各写入一次。

修复后同时核对书签标识和版本。针对原记录的改名与清空都留待确认，未编辑的第三条书签直接接收新名称。关闭并重开 SQLite 书库，第一条选本机，写入新标识一次。另一条在确认前被第三端再次重建，旧选择失效，重看后选云端。核对三条笔记、位置和所属行，重复同步无写入。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/735765ff0417-3dde6f7ce8f4/SeaReader-Android-unsigned.apk` 退出 0。Pixel 6 API 35 和 Pixel Tablet API 34 两台模拟器各 18 组通过，包含现有的删除冲突、书目换代、旧离线队列及账号隔离。使用临时签名 Release APK 和隔离服务。

## 2026-12-17 iPad 离线重加书签复验与 Apple 设备归档

iPad Pro 11 英寸 M4、iPadOS 26.4 模拟器在 `native/ios/check.sh` 运行 MobileCloudSyncTests 34 项、MobileBookmarkPreviewTests 5 项、MobileLibraryTests 页笔记独立与过期写入 1 项。共 40／40 通过，包含一次同步接回新书签与原笔记的用例。与 iPhone 合计 80／80。两台模拟器的独立测试使用隔离服务，另一次 iPhone 和 Android 共享 Worker 的接力测试见下文。

`bash native/ios/build-ios.sh` 重新生成包含 `20c15f3e` 的未签名 IPA 与应用 ZIP。主应用和分享扩展均通过 App Group、arm64 与最低系统版本 iOS 18.0 检查。核对 10 种文档类型、三套本地化，归档中 20 个文件逐个匹配。更新设备包表。Android 本轮仅增加仪器测试，继续使用已测试的 `4ed3c76256a0-46d2354c72da`。复核当前包和回退包清单、APK 16 KB 对齐与两份样书包共 29 个文件的哈希。

## 2026-12-17 iPhone 和 Pixel 6 共用本地 HTTPS Worker 的书签接力

运行 `python3 -B native/tests/verify_mobile_bookmark_relay.py --apk release/android/4ed3c76256a0-46d2354c72da/SeaReader-Android-unsigned.apk` 退出 0，输出 `MOBILE_BOOKMARK_RELAY_PASS`。iPhone 16 Pro iOS 18.1 XCTest 使用 `20c15f3e`，Pixel 6 API 35 模拟器使用临时签名的 Release APK。测试启动器通过模拟的 WorkOS 提供方和真实本地 Worker 的原生授权、回调及兑换接口，准备同一临时账号的两个不同设备会话。两个原生同步引擎使用各自的会话和书库，实际读写同一份临时 D1。测试不读取官网密钥，不操作线上账号，不覆盖托管登录页面或实体设备。

1. iPhone 发布 TXT 偏移 8 的「出发」书签，Android 在相同原文位置另存一条私人笔记并接收书签。
2. Android 删除并同步，重新添加后改为「항구」。iPhone 在此期间仅单独轮询服务端快照，原生同步记录不前移。恢复同步一次即保留原笔记 UUID 并接收新书签。
3. iPhone 改为「灯台」，Android 收到后改为「الميناء」。两端逐次核对原文位置、新记录标识和名称。iPhone 删除，Android 同步后再同步一次没有新写入。两端最终只保留各自笔记。

运行结束核对测试目录、反向端口映射所用的 Android 模拟器和 Apple 临时模拟器均已回收。另在测试服务兑换两个会话后注入退出码 72，核对退出码原样返回，临时运行目录已删除。

## 2026-12-17 iOS 离线期间另一端删除又重加书签

使用本机隔离服务和带私人笔记的 TXT 书签，先由另一端删除旧书签，再在原文偏移 8 新增不同 ID 的书签。此时 iPhone 只执行一次同步。修复前提示完成，但重开书库后只剩笔记，直接改名触发记录已变更。修复后，移除旧书签前仍然检查记录是否被编辑，仅对本轮已验证并保留下来的笔记更新比对值，使同批新增的书签能接回原笔记。

iPhone 16 Pro iOS 18.1 模拟器经 `native/ios/check.sh` 验证。新增 `testOfflineBookmarkReplacementKeepsThePrivateNoteInOneSync` 从失败转为通过，核对本地 UUID、笔记、远端新名称和重开后的记录。接着改名再删除，确认两次操作都指向新 ID，私人笔记保留且未进入请求。MobileCloudSyncTests 34 项、MobileBookmarkPreviewTests 5 项、页笔记独立与过期写入 1 项共 40／40 通过。

## 2026-12-17 重新添加书签修复后的移动端候选归档

- `bash native/ios/build-ios.sh` 生成未签名 IPA 与应用 ZIP。主应用和分享扩展均为 arm64、iOS 18.0，核对 App Group、10 种文档类型、三套本地化和两种设备支持。两份归档内容的 20 个文件逐一核对 SHA-256。
- `python3 -B native/android/check.py --package-release` 生成候选 `4ed3c76256a0-46d2354c72da`。核对 APK 和 AAB 的清单哈希、ZIP 完整性、每包四个原生库的 16 KB 对齐、APK 的 ZIP 对齐和最低 API 26、目标 API 35。两份真机样书包的 12 和 17 项哈希均匹配。
- 确认当前包及 Android 回退版 `0505ada84d63-8bba8a84cafa` 的校验清单后，运行清理预览和 `--apply`。仅移除被替代的 `7c0843622ba9-2998582ba548`，约 202 MiB。保留八个固定版本。已更新下方设备包表。
- 本轮在移动模拟器和本机服务分别验证了匹配的标识与行为，未做两部实体设备的线上接力。

## 2026-12-17 iOS 与 iPadOS 删除后重新添加普通书签

修复前，在 iPhone 16 Pro iOS 18.1 模拟器上同步远端删除、重开书库并用原生编辑接口在原位置重新添加无笔记书签后，返回待处理冲突，云端书签数为 0。修复后普通和带笔记的书签共用新标识规则。仅跨过上一次同步已经知道的删除，本轮收到的删除继续由冲突逻辑处理。

新增 `testPlainBookmarkCanBeRecreatedAfterSyncedRemovalWithoutResurrectingDeletedIDs`。先由远端删除，再由本机删除。原文偏移 8 两轮重新添加后都只有一条书签，生成的两个新 ID 分别与 Android 及官网用例一致。改名保留对应 ID，重复同步不增加游标，旧标识未复用。

用 `native/ios/check.sh` 在 iPhone 16 Pro iOS 18.1 与 iPad Pro 11 英寸 M4 iPadOS 26.4 临时模拟器复测。每台通过 33 项 MobileCloudSyncTests、5 项 MobileBookmarkPreviewTests 和 1 项页笔记独立及过期写入测试，合计 78／78。使用隔离服务，含既有的删除冲突、带笔记的重新添加、离线恢复、WorkOS 会话与账号隔离。

## 2026-12-17 Android 在已同步删除的位置重新添加书签

修复前用 Pixel 6 API 35 模拟器和候选 `0505ada84d63-8bba8a84cafa` 复现。同步另一端的删除并重开书库，重新添加一条普通书签和一条带私人笔记的书签，发送数为 0，旧删除仍被当成冲突。

修复后为已确认删除且上次同步时已无书签的位置生成新 ID。另一端刚删除、本机同时编辑的记录仍需要确认。新增用例先由另一端删除，再由本机删除，两次都重开 SQLite 书库并在原文偏移 0、8 重加。核对新旧标识不重叠、改名只更新新记录、两次实际上传都不带笔记、重复同步收发为零。偏移 8 的两代标识与 `7f2ebf13` 的服务端测试一致。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/4ed3c76256a0-46d2354c72da/SeaReader-Android-unsigned.apk` 退出 0。使用临时签名的 Release APK 与隔离服务，Pixel 6 API 35 和 Pixel Tablet API 34 模拟器各通过 17 组检查，包含既有的离线队列、删除冲突、书目恢复与账号隔离。

## 2026-12-17 移动端重新添加书签的并发写入验证

在临时 D1 运行网站同步服务，使用与移动端测试相同的 UTF-8 TXT，偏移为 8。两个独立设备同时重加书签，第一轮同名，第二轮分别为「港」和「항구」。分别得到一次写入和一次内容相同、一次写入和一次版本冲突。每轮仅返回一条增量，快照中仅有一个书签，迟到的旧记录写入均被 `record_deleted` 拒绝。移动端标识计算规则记录在 [同步接口](website/SYNC-API.md)。

`scripts/with-scratch.sh node website/workflow.mjs check` 退出 0。34 项通过，失败、取消、跳过均为零。HTTP 冒烟和内测部署预演通过。未修改 Worker 生产代码或部署。

## 2026-12-17 同位置书签名称合并后的移动设备包与登录入口

- Android `f2949568` 使用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only --apk release/android/0505ada84d63-8bba8a84cafa/SeaReader-Android-unsigned.apk` 退出 0。Pixel 6 API 35 和 Pixel Tablet API 34 模拟器上，TXT、EPUB、PDF 的名称编辑和清空全部通过，保留私人笔记、账号归属和阅读位置。两台模拟器的三种格式均在冷启动后完成笔记搜索和跳转。另验证文本与 EPUB 同页两条相似书签独立定位及删除、筛选和旧数据库迁移。
- Apple `a069faf6` 运行 `bash native/ios/build-ios.sh`，主应用与分享扩展均通过 App Group、arm64 和 iOS 18.0 检查，IPA 与应用 ZIP 内 20 个文件逐个匹配。Android APK 和 AAB 通过校验清单与 ZIP 完整性检查，APK 再验 16 KB 对齐、最低 API 26 与目标 API 35。两份设备样书包分别核对 12、17 项哈希。已更新下方候选表。
- 核对当前版本及 Android 回退版 `7c0843622ba9-2998582ba548` 后运行清理预览和 `--apply`，仅移除 `574201168e0a-bf43b14b86a1` 约 202 MiB，保留八个固定版本。
- `scripts/with-scratch.sh node website/workflow.mjs preview` 读取本机配置。HTTPS 账户页 200，注册开放、WorkOS 可用、旧邮件验证码关闭。四个独立的原生协议请求使用 iOS、Android、macOS 和 Windows 设备名及不同 S256 挑战，均为启动 200、跳转 WorkOS 302、本机回调地址正确、兑换 202 等待授权。预览退出后 8787 端口已释放。本轮未执行线上注册、Windows 客户端或真机测试。以往线上结果见[四端原生登录和同步](#workos-public-all-four-native)。

## 2026-12-17 iOS 与 iPadOS 首次相遇的书签名称和私人笔记

修复前，首次同步会覆盖本机已命名书签，还会把另一条普通书签的云端名称写到笔记栏。移动端现采用 `2073309b` 的按书签判断规则。对没有共同版本的两条不同名称保留选择，空白书签接收名称。新名称写入独立字段，旧版以非空笔记作为名称的记录保留兼容处理。

新增 `testFirstSyncAndLaterBookmarkEncountersPreserveNamesAndPrivateNotes`，用隔离服务依次覆盖新书和已同步书目上同时新增的同位置 TXT 书签。重开后选本机名称，第二次冲突选云端名称。核对六处书签及私人笔记，只有本机独有和确认保留的两条名称写回，重复同步没有多写。

最终代码用 `native/ios/check.sh` 运行 MobileCloudSyncTests 32 项、MobileBookmarkPreviewTests 5 项和 MobileLibraryTests 的页笔记独立及过期写入用例。iPhone 16 Pro iOS 18.1 与 iPad Pro 11 英寸 M4 iPadOS 26.4 模拟器各 38／38，零失败。未用实体设备。

## 2026-12-17 Android 同位置书签接收名称与账号隔离

旧候选 `7c0843622ba9-2998582ba548` 在 Pixel 6 复现问题。首次同步时，偏移 8 的本机书签没有接收同位置的云端名称，账号归属也仍为空。修复后允许未绑定账号的本机书签接收名称。事务内重新检查书签位置、名称和归属，只更新名称与所属账号，不改私人笔记。已有不同名称时保留冲突选择。

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/0505ada84d63-8bba8a84cafa/SeaReader-Android-unsigned.apk` 退出 0。Pixel 6 API 35 和 Pixel Tablet API 34 模拟器各 16 组检查通过。新增用例在同页四个位置验证冲突、自动补名、过期编辑拒绝、关闭书库后重开并选择云端名称、另一条已上传的书签接收韩文改名和清空。逐条核对笔记与位置，重复同步收发均为零，切换到第二个账号后没有写入。原有 Big5、日文竖排 EPUB、进度与书签冲突界面、下载和账号切换回归通过。使用隔离服务与临时签名的 Release APK。

## 2026-12-17 macOS 保留移动端在同一位置新建的书签名称

用隔离书库和测试服务先同步没有书签的 TXT，再让 Mac 和另一端分别在三个相同位置添加书签。修复前，已同步的书目会让 Mac 直接使用新发现的云端版本号写回本机名称，新增的保护断言失败。

修复后，Apple 客户端的共用规则逐个判断书签是否有同步基准。首次相遇的空名称可直接补齐，已有不同名称的书签留待选择。关闭并重建同步模型，分别保留一条本机名称和一条云端名称。核对三条原书签的标识和名称、日文与阿拉伯文内容，重复同步后只写回所选的本机名称一次。

独立运行 MacCloudSyncTests 通过 59 项检查，随后 `native/macos/Tests/smoke.sh` 退出 0，共 208 项通过。使用本机测试服务，无线上账号写入。

## 2026-12-17 Apple 书签名称编辑设备包核对

`bash native/ios/build-ios.sh` 通过，更新[设备归档及 SHA-256](#mobile-sync-packages-dec14)。主应用和分享扩展的设备平台、arm64、最低 iOS 18.0、App Group、10 种文档类型及三语资源声明通过检查。独立校验未签名 IPA 与应用 ZIP 的全部 20 个文件，逐项一致。再次核对 Android 当前及回退包摘要和两份设备样书清单（12／12、17／17）。实体设备安装仍待签名和连接设备。

## 2026-12-17 RD-04 Apple 书签名称独立编辑及同步

iPhone 和 iPad 的标注面板可点左上角铅笔修改当前书签名称，也可长按保存行选择「编辑书签名称」。可清空、取消或保存。名称和页笔记沿用两个独立字段，清空名称使用显式空值，保留本机笔记和原始书签 ID。名称去除首尾空白后超过 240 个 UTF-16 单元时会提示，保存失败保留草稿。编辑前的书签若已变化，拒绝覆盖。

运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --bookmark-previews-only` 及相同参数的 `iOS-26-4`。分别用两本书验证工具栏改名、关闭后换字号重开、长按清空并取消、再次清空并保存。检查名称和页笔记能同时显示、列表 ID 不变、原有同页书签跳转及删除、模拟写入失败回滚、重试和筛选。冷启动后读回书架文件，核对两条书签的 ID、偏移 8 的笔记和续读位置、另一页的独立笔记及原书全部字节。

| Release 模拟器 | TXT | EPUB | 安装的可执行文件 SHA-256 前 12 位 |
| --- | --- | --- | --- |
| iPhone 16 Pro，18.1 | 通过 | 通过 | `8fdb8eda4b95` |
| iPad Pro 11 英寸 M4，18.1 | 复跑通过 | 复跑通过 | `1a790ae9465f` |
| iPhone 16 Pro，26.4 | 通过 | 通过 | `1930f4c2a3b5` |
| iPad Pro 11 英寸 M4，26.4 | 通过 | 通过 | `1930f4c2a3b5` |

18.1 首轮手机通过，平板在测试用书架路径尚未返回时读取 `page-note-T.txt` 失败。平板使用 `--device ipad` 单独复跑，保留原来的 15 秒等待和数据断言，通过。26.4 手机模拟器首次启动超时，脚本重启后手机和平板均通过。界面流程使用简体中文。18.1 平板复跑及设备归档包含日文「しおり」用词统一，其余界面流程在这次日文资源修订前启动。

iOS 18.1 临时模拟器用 `native/ios/check.sh` 运行 `MobileBookmarkPreviewTests` 5 项、`MobileCloudSyncTests` 全部 31 项和 `MobileLibraryTests/testPageNoteIsIndependentOfBookmarkAndSurvivesFailedOrStaleWrites`，共 37／37 通过。核对三语资源、名称长度 240／241 的边界、拒绝覆盖过期记录和保存失败后恢复。隔离服务确认含日文、韩文、阿拉伯文的新名称及空名称依次写入同一个云端书签，私人笔记未进入请求或同步记录。本次不含线上 WorkOS 注册、真机或实际 VoiceOver 朗读。

## 2026-12-17 Android 书签改名发布包及日文用词核对

`python3 -B native/android/check.py --package-release` 生成[最终 APK／AAB](#mobile-sync-packages-dec14)。Release lint、分享入口、每包四个原生库的 16 KB ELF 对齐、APK 的 ZIP 对齐和双包完整性通过。两台模拟器都使用最终 APK 的临时签名副本。AAB 本轮只验归档。

回退版 `574201168e0a-bf43b14b86a1` 已通过两台模拟器书签操作。最终版统一沿用日文菜单中的「しおり」。逐项比对两个 APK 的 645 个文件和两个 AAB 的 655 个文件，只有 `resources.arsc` 与 `base/resources.pb` 各自不同，每包 10 个 DEX 和原生库文件均一致。核对当前及回退包 SHA-256 后，使用 `python3 -B scripts/with-scratch.py --cleanup` 预检并加 `--apply` 删除两份旧候选，保留 8 份固定版本。

## 2026-12-17 RD-04 Android 书签名称与本机笔记分开编辑

阅读器的「标注」列表中，点选已保存的书签后可用「编辑书签名称」。独立的单行输入框只显示名称，留空可清除。笔记筛选下保留笔记操作。名称去除首尾空白后限 240 个 UTF-16 单元，与同步服务一致。超长或写入失败时保留草稿。SQLite 事务核对所选书签的完整旧记录，只更新名称列。

在 Pixel 6（API 35）及 Pixel Tablet（API 34）模拟器安装同一 APK 的临时签名副本。两条命令分别运行，安装前核对未签名来源 SHA-256。

- `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only --apk release/android/7c0843622ba9-2998582ba548/SeaReader-Android-unsigned.apk`
- `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/7c0843622ba9-2998582ba548/SeaReader-Android-unsigned.apk`

| 项目 | Pixel 6 | Pixel Tablet |
| --- | --- | --- |
| 书签名称取消、改名及清空 | TXT、EPUB、PDF 3／3 | TXT、EPUB、PDF 3／3 |
| 阅读位置、笔记、账号归属与过期编辑保护 | 3／3 | 3／3 |
| 冷启动搜索笔记并跳转 | 3／3 | 3／3 |
| 隔离同步及账号切换 | 15 组通过 | 15 组通过 |

核对中英日三套资源。通过英文界面录入日文、韩文和阿拉伯文混排名称，确认 239 个汉字加一个双单元表情被拒绝且草稿完整。TXT 注入 SQLite 名称列写入失败后恢复重试。隔离服务确认同一个书签收到新名称及空名称，独立页笔记仍在原处。另核对冲突选择、远端删除、两账号隔离与旧版本迁移。未连接线上 WorkOS。

初跑在错误弹窗关闭时过早读取输入框，随后名为 Cancel 的草稿被误当成取消按钮。修正测试，等待原草稿可编辑并选择系统按钮。平板一次在 Escape 后无法操作「更多」，列表节点出现和窗口取得焦点有时间差。改为等焦点从阅读器移走后发送 Escape，再检查焦点返回和后续操作。最终两组命令均退出 0。

## 2026-12-17 移动原型的书签命名和页笔记

[四端原型](SeaReader-四端原型.html)的 iOS 和 Android「书签与标注」新增编辑名称、按名称搜索与留空清除。移除书签后保留本页笔记，重新添加时不会把旧名称或笔记自动填作书签名。名称编辑过程中阅读快捷键不操作底层正文。

本机 Chrome 无头模式在临时副本中按页面按钮和表单操作，390×844 和 1024×768 两种视口分别选择 iOS、Android，4／4 组合通过。用带有韩文、阿拉伯文和字面量 HTML 标签的名称，检查转义显示、搜索、取消、清空后焦点、移除再添加及私人笔记保留。原型只模拟会话内交互，不访问云服务。

## 2026-12-17 Apple 同页书签设备归档及验收样书复核

`bash native/ios/build-ios.sh` 生成[未签名设备归档](#mobile-sync-packages-dec14)。主应用和分享扩展均为 arm64，最低 iOS 18.0，App Group 一致。10 种文档类型、3 种本地化及手机和平板设备声明通过检查。独立解压校验 IPA 与应用 ZIP，20 个文件的 SHA-256 全部一致。

另复核 Android 当前包与回退包摘要、当前 APK 与 AAB 的 ZIP 完整性和 APK 16 KB 对齐。多语言设备样书 12／12、混合分享设备样书 17／17 与各自清单一致。本次只核对归档和样书完整性，未将其计入真机阅读验收。

## 2026-12-17 RD-04 iPhone 与 iPad 同页相同摘录的书签

标注面板先按当前分页、书签名和正文区分条目，再应用搜索与筛选。相同页码下两条摘录相同时，右侧显示从 1 起算的原文位置。空间不足时位置换行。原文位置沿用 TXT 全文、EPUB 章内的 UTF-16 偏移。删除一条或改字号使它们分到不同页后，唯一条目恢复简短标题。提示只用于显示。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --bookmark-previews-only` 及同参数的 `iOS-26-4` 分别实跑 Release 模拟器。每台各测《Scroll Ledger》TXT 和《Scroll Harbor》EPUB，初始偏移为 0、7、8，换行符与下一行首字产生相同的预览。

| 模拟器 | TXT 页数（18→30→18 pt） | EPUB 页数 | 位置 8／9 区分、跳转和删除 | 写入失败重试、冷启动及数据核对 |
| --- | --- | --- | --- | --- |
| iPhone 16 Pro，18.1 | 17→25→17 | 12→17→12 | 2／2 | 2／2 |
| iPhone 16 Pro，26.4 | 17→25→17 | 12→17→12 | 2／2 | 2／2 |
| iPad Pro 11 英寸 M4，18.1 | 11→15→11 | 8→11→8 | 2／2 | 2／2 |
| iPad Pro 11 英寸 M4，26.4 | 11→15→11 | 8→11→8 | 2／2 | 2／2 |

每次点选偏移 7，从阅读器移除该书签，确认偏移 8 行仍在且位置提示消失。搜索并跳转到保留行，再检查重排、独立页笔记、取消书签后搜索笔记与重新添加。最终读回 `library.json`，核对偏移 0 和 8 的原始 ID、偏移 8 的笔记与续读位置、另一页独立笔记及原书全部字节。

初次在 26.4 查看紧凑行时发现系统自动隐藏了页码，改用显式页码文本并增加两行页码断言。18.1 平板曾在冷启动后只检查第二行可点，第三行未进入辅助功能树，导致计数失败。测试改为按需滚到末条笔记，同时验证末条内容和行数。18.1 两台均已用更新后的测试复跑通过。26.4 两台使用相同应用源码，在滚动断言调整前已启动，原计数、筛选、数据断言全部通过。两组命令均退出 0。

在 iOS 18.1 临时模拟器运行 `native/ios/check.sh` 的 `-only-testing:SeaReaderTests/MobileBookmarkPreviewTests`，4／4 通过。覆盖截断后相同的长摘录、重排到不同页、命名书签、不同章节、组合字符、方向控制符和长 TXT 的 UTF-16 位置。以上验证不含实体设备或实际 VoiceOver 朗读。

## 2026-12-17 Android 同页书签发布包与留存核对

`python3 -B native/android/check.py --package-release` 生成[未签名 APK／AAB](#mobile-sync-packages-dec14)。Release lint、分享入口、各四个原生库的 16 KB ELF 对齐、APK 的 ZIP 对齐和双包 ZIP 完整性均通过。APK 验收使用临时签名副本，AAB 本轮只验归档，未安装拆分包。

校验回退版 `447a88b8df22-da1852b16746` 的两份摘要后，以 `python3 -B scripts/with-scratch.py --cleanup` 预检，再加 `--apply` 移除已被替代的 `703e43d88932-bfe8ce8d78ec`，保留回退版及 8 个固定保留的版本。

## 2026-12-17 RD-04 Android 同页相同摘录的书签跳转及删除

原生「标注」面板现在只给页码、标题和笔记相同的 TXT 或流式 EPUB 行附加「原文位置」。位置以 1 起算，TXT 使用全文偏移，EPUB 使用本章内偏移。先按完整列表判断，再应用搜索和类型筛选。操作弹窗沿用该行的位置提示。删除其中一条后，剩余的唯一行恢复简短标题。书签和笔记的数据格式不变。

Pixel 6 旧 APK `447a88b8df22-da1852b16746` 在新增的读屏节点检查处失败，找不到可单独识别的 `Page 1 · Source position 9 · T000001`。修复后运行 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only --apk release/android/9baa1512c45b-dcd818567417/SeaReader-Android-unsigned.apk` 退出 0。Pixel 6（API 35）及 Pixel Tablet（API 34）模拟器分别安装同一发布 APK 的临时签名副本，核对安装来源 SHA-256。

| 检查 | Pixel 6 | Pixel Tablet |
| --- | --- | --- |
| TXT 与 EPUB 同页同摘录 | 2／2，先跳到偏移 7，删除后再跳到 8 | 2／2，偏移 7、8 |
| 书签筛选、移除保留笔记、单独删笔记 | TXT、EPUB、PDF 均通过 | TXT、EPUB、PDF 均通过 |
| 冷启动笔记搜索与跳转 | TXT 518，EPUB 首块 582，PDF 第 2 页 | TXT 1044，EPUB 第 2 块 460，PDF 第 2 页 |

换行符和紧随的行首产生同样的摘录。先核对列表及操作弹窗，跳转后读回 SQLite 的原文位置。再从列表移除较早一条，检查两条原始书签完整保留，搜索唯一摘录并跳转，再核对落点和书签记录。另通过 v29 迁移、写入重试、界面重建及过期编辑保护。

## 2026-12-17 竖排 EPUB 双书签平板复验及移动端设备归档

| 环境 | 本轮实测 |
| --- | --- |
| iPad Pro 11 英寸 M4，iPadOS 26.4 临时模拟器 | `native/ios/check.sh` 运行 `MobileCloudSyncTests` 中的 `testLocalVerticalBookmarksWithIdenticalPrefixesSyncIndependently`、`testCloudUsesEntireVerticalQuoteAcrossOffsetChangesAndRestart`、`testPortableAnchorsWithOriginalTXTAndEPUBAndPDF`，3／3。偏移 629、870 与 iPhone 相同。 |
| Pixel Tablet，Android 14 API 34 模拟器 | `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/447a88b8df22-da1852b16746/SeaReader-Android-unsigned.apk` 退出 0。与 API 35 手机共用发布 APK，各 15 条 PASS、仪器码 −1。两者均验证双书签的创建、单独删除、重开和旧版偏移书签。 |

保留的第二条书签在两种 Apple 和两种 Android 设备配置均为 `a5c1210ebf29fc3062ca7e3cf64d2c71`，与官网导入回归的 ID 一致。本次验证采用相同样本、原生测试客户端及独立的本地同步服务测试，未重新进行线上授权或 Windows 客户端实测。

`bash native/ios/build-ios.sh` 与 `python3 -B native/android/check.py --package-release` 均成功。IPA 和应用 ZIP 的 20 个文件逐一相同。Android Release lint、APK ZIP 对齐、APK 和 AAB 各四份原生库的 16 KB ELF 对齐检查通过。AAB 仅验证归档。核对[全部四份未签名候选](#mobile-sync-packages-dec14)的 SHA-256，两份设备样书包共 29 个文件及回退 APK／AAB 的摘要均正确。预检后使用 `python3 -B scripts/with-scratch.py --cleanup --apply` 删除已被替代的 `ae9f6ed98b80-4442baa1f9bf`，保留 `703e43d88932-bfe8ce8d78ec` 和 8 个固定保留版本。复查无可清理的候选或过期临时目录。本机未连接移动真机，也没有可用 Apple 签名身份。

## 2026-12-17 Android 为重复开头的本机书签上传可重定位引文

`703e43d88932-bfe8ce8d78ec` 上的 Pixel 6 基线先通过“两次发送、没有接收”，随后在核对第一条完整引文的书签 ID 时失败。原版遇到短引文不唯一时只给出数字偏移，其他解析器无法按正文重新定位。

现在云端先保留原本唯一的短引文，必要时尝试完整的 96 及 240 个 UTF-16 单元，避开代理对中间。文件交换仍遵守原有 96 单元上限。同步时保留已有书签按偏移生成的 ID，以免升级后把旧书签误判成一次新增和一次删除。

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/447a88b8df22-da1852b16746/SeaReader-Android-unsigned.apk` 在 Android 15 Pixel 6 模拟器返回仪器码 −1，15 条 PASS。使用发布 APK 的临时签名副本和隔离账户。对竖排 EPUB 的两处位置分别通过书库接口添加书签，模拟服务收到两条不同 ID 及完整长引文。核对文件交换不把短引文误当成唯一定位。只删除第一条，重开数据库重复同步零收发，剩余书签位置正确。再接收仅有偏移的旧版记录，下一次同步不产生写入，删除该记录时沿用旧 ID，另一条书签保留。

## 2026-12-17 Apple 修复正文开头相同导致的书签合并

iOS 和 macOS 生成 EPUB 云端位置时，共用一个引文选择方法。原有 96 个 UTF-16 单元范围内的引文唯一时保留短键。重复时延长到最多 240 个单元，两个上限均避开代理对中间。仍不能唯一定位时，仅在章节顺序可共享的文档中退回章内偏移。固定版页码和文件迁移规则保持不变。

在 iOS 18.1 临时 iPhone 16 Pro 上通过 `native/ios/check.sh` 运行 `-only-testing:SeaReaderTests/MobileCloudSyncTests`，31／31 通过。此前同一测试从两条书签只收到一条。修复后两条记录分别指向第 1 章偏移 629 和 870，核对各自引文、书签 ID 及标签。将收到的偏移改为 1 后仍能按引文还原各位置。删除第一条，重复同步云端快照不变，重开本机书库仅保留第二条。其 ID 为 `a5c1210ebf29fc3062ca7e3cf64d2c71`，与网页导入测试一致。

`native/macos/Tests/smoke.sh` 返回 0，共 206 条 PASS。新增同前缀长引文、完全重复及重叠的引文、保留短键与代理对边界测试。这里核验的是共用方法和现有 Mac 回归，双书签完整同步流程本次跑在移动模拟器与测试服务。

## 2026-12-17 同步服务验证同章长引文书签独立性

在 iOS 18.1 iPhone 16 Pro 模拟器给 `cloud-vertical.epub` 两段正文分别加书签。两段的前 239 个 UTF-16 单元相同，第 240 个分别是甲、乙。修复前 `testLocalVerticalBookmarksWithIdenticalPrefixesSyncIndependently` 观察到客户端只上传了一条，预期两条。

独立检验网站导入和服务端存储。新增 `website/test/sync.test.mjs` 用例以同一本 EPUB 的 SHA-256 和两条原始引文模拟 Windows v1 位置，两者都携带旧偏移 1。官网导入预览得到两条、跳过零条。临时 Worker 和本地 D1 接受两条写入，第二台设备取回的每条引文与原文逐字匹配。第二条 ID 为 `a5c1210ebf29fc3062ca7e3cf64d2c71`。删除第一条后，第一台设备只收到对应 ID 的删除增量，第二条实体不变。

`scripts/with-scratch.sh node website/workflow.mjs check` 通过 33／33，无跳过。HTTP 检查和部署预检通过。仅使用本地测试会话，未执行部署。

## 2026-12-17 Android 发布包双设备云端回归与归档校验

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/703e43d88932-bfe8ce8d78ec/SeaReader-Android-unsigned.apk` 退出 0，Pixel 6（API 35）与 Pixel Tablet（API 34）各 15 条 PASS、仪器码均为 −1。两端使用相同的未签名 APK 制作临时签名副本。平板同样在第 1 章偏移 870 恢复进度与书签，书签 ID 与手机和 Apple 两种尺寸一致，改名、删除、移回旧偏移及再次同步零收发均通过。

`python3 -B native/android/check.py --package-release` 构建与 Release lint 通过，APK 和 AAB 各四个库符合 16 KB ELF 对齐，APK 另过 ZIP 对齐检查。核对[当前四份候选](#mobile-sync-packages-dec14)与表格的 SHA-256、两份设备样书包的 12 和 17 个文件，以及 Android 上一版的双包摘要。AAB 本轮只验构建和归档，未安装分包。

用 `python3 -B scripts/with-scratch.py --cleanup` 预检后加 `--apply` 移除已被替代的 `6e6d9c38ae62-1171a6bb12cb`，保留回退版与 8 个固定保留版本。二次检查无可清理候选或到期临时目录。本次临时模拟器、测试书库和工作目录已回收。本机无有效 Apple 签名身份，未连实体移动设备。

## 2026-12-17 Android 长引文定位和书签双向同步

在 Android 15 Pixel 6 模拟器上，上一版 APK `ae9f6ed98b80-4442baa1f9bf` 复现 `Unique 240-unit cloud quote lost at UTF-16 offset 870`。云端允许 240 个 UTF-16 单元，原实现按文件交换的 96 单元上限先找唯一前缀，导致两段前缀相同时丢失目标。现在仅在给定位置不匹配时按完整引文寻找唯一匹配，保留原有文件交换格式。账户同步记录保留对端的书签引文和本机解析到的偏移，避免原样回传和重复应用，偏移数字相同时也核对引文是否相容。TXT 导入及导出位置均拒绝落在代理对中间。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/703e43d88932-bfe8ce8d78ec/SeaReader-Android-unsigned.apk`，手机返回仪器码 −1，共 15 条 PASS。该命令使用候选包的临时签名副本和隔离账户测试服务。

- 与 Apple 共用竖排 EPUB。重定位到第 1 章偏移 870，书签 ID `a5c1210ebf29fc3062ca7e3cf64d2c71` 一致。进度和书签各接收一次，再同步无写入。关闭重开 SQLite，远端改名只更新原书签。本机删除该书签并把进度移回数字恰好等于旧偏移的另一处。仅发出版本 2 的原 ID 删除与新进度各一次，再次同步零收发。
- Big5、BIG-5、CP950、Windows-950 在指定 Big5 的繁体 TXT 中均往返到「海港」偏移 6，拒绝 Big5-HKSCS。UTF-8 的 `A🐋` 在偏移 2 拒绝同步，在 3 成功恢复。
- 另覆盖固定版 EPUB 本地视口、原书上传下载与失败恢复、账户切换隔离、进度和书签冲突选择。

## 2026-12-17 iPadOS 26.4 云端定位复验与 Apple 设备归档

iPad Pro 11 英寸 M4 临时模拟器运行 `native/ios/check.sh`，指定 `MobileCloudSyncTests` 中的 `testPortableAnchorsWithOriginalTXTAndEPUBAndPDF` 和 `testCloudUsesEntireVerticalQuoteAcrossOffsetChangesAndRestart`，2／2 通过。恢复的 UTF-16 偏移 870、书签 ID `a5c1210ebf29fc3062ca7e3cf64d2c71` 与 iOS 18.1 相同。已回收模拟器。

`bash native/ios/build-ios.sh` 生成[未签名 Apple 候选](#mobile-sync-packages-dec14)。主应用和分享扩展的 App Group 一致，均为 arm64、最低 iOS 18.0，文档注册与本地化资源核对通过。分别解压校验 IPA 和应用 ZIP，20 个文件逐一匹配。

## 2026-12-17 WorkOS 本地预览与四端登录入口复验

使用本机已忽略的 `website/.dev.vars` 运行 `scripts/with-scratch.sh node website/workflow.mjs preview`。本地 HTTPS 账户页返回 200，能力接口报告 WorkOS 可用、注册开放、旧邮件验证码关闭。对 iOS、Android、macOS、Windows 四种设备名分别使用独立的随机验证器和 SHA-256 挑战值。四次原生登录启动均返回 200，访问同源浏览器链接均返回 302，目标为 `api.workos.com`，回调均指向 `https://localhost:8787/auth/callback`。流转至用户授权前，兑换均返回 202 和 pending。停止预览后核对 8787 端口已释放。

`scripts/with-scratch.sh node website/workflow.mjs check` 通过 32／32，无跳过、取消或失败，Wrangler HTTP 检查和部署预检通过。此次只测本地协议及自动化用例，未创建账号、修改 WorkOS 项目或发布 Worker。四端原生客户端（含移动模拟器）登录与线上同步的历史结果见[四端线上验收](#workos-public-all-four-native)。

## 2026-12-17 Apple 固定版 EPUB 拒绝正文引文及多语言云端定位

修复前，iPhone 16 Pro（iOS 18.1）在固定版 EPUB 收到第 2 页、偏移 0、带正文引文的云端记录时会误跳到第 2 页。现 iOS 和 macOS 只接受无引文且偏移为 0 的固定版页码。macOS 另验证不适用的进度会报告不可定位，保留原阅读位置。

`native/ios/check.sh` 指定该模拟器、关闭并行、运行 `-only-testing:SeaReaderTests/MobileCloudSyncTests` 通过 30／30。另运行 `native/macos/Tests/smoke.sh` 退出 0，共 203 条 PASS。新增的移动端样本由 `mobile_fixtures.py` 在临时目录生成，逐一核对 Apple 和 Android 的 EPUB、JSON 与 Big5 TXT 字节摘要相同。

- 竖排 EPUB 的 SHA-256 为 `7b3919da88b720cb4cc8f86ee7eaf61379b7bec10251cdbba27c1c2a19f586c7`。两段混排引文的前 239 个 UTF-16 单元相同，第 96、97 单元是同一个字符，末字不同。模拟服务发来的偏移为 1。iOS 从整段引文恢复到 870，书签 ID 为 `a5c1210ebf29fc3062ca7e3cf64d2c71`。相同前缀在偏移失效时不能定位，偏移准确时可以定位。错误尾字不命中。重复同步不改服务端快照，重开书库后进度、唯一书签和标签正确。
- 在指定 Big5 解码的繁体 TXT 中，Big5、BIG-5、CP950、Windows-950 都恢复到「海港」的偏移 6，拒绝混用 Big5-HKSCS。本轮账户与同步使用测试服务，未操作线上账号。

## 2026-12-17 LIB-02b 管理页删除恢复跨系统复验及 Apple 设备归档

`python3 -B native/tests/verify_apple_multilingual.py --manage-shelf-only --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 退出 0。iPhone 16 Pro、iPad Pro 11 英寸 M4 在 18.1 和 26.4 共 4／4 通过。四次实装的 Release 可执行文件均为 `978bd83040b6eccb5bcf786aa9ce5d76e09bc9146887e42959c8f9d28b749e13`。26.4 手机和平板也验证了当前书架改名、重名修正、确认删除时模拟索引不可写、原地重试成功及冷启动后原书内容完整。

`native/ios/check.sh` 在 18.1 临时模拟器通过 3／3 项。扩展 `MobileLibraryTests/testCollectionNameRetryDoesNotPublishPartialNamesOrOrder`，索引不可写时删除必须抛错，不能改动书架或排序，也不能把错误遗留给底层书库页面。另通过 `testCollectionMembershipKeepsSelectionOrderAcrossRemovalReentryAndRestart` 和 `MobileExchangeTests/testValidatedDesktopExchangeMapsPDFAndTextAndKeepsLocalChanges`。

`bash native/ios/build-ios.sh` 构建通过。主应用与分享扩展 App Group 一致，arm64、最低 iOS 18.0，十种文档及三套语言资源检查通过。IPA 和应用 ZIP 的 20 个文件内容一致，逐一核对[四份未签名候选归档](#mobile-sync-packages-dec14)与表格摘要一致。临时模拟器和工作目录已回收。当前没有可用 Apple 签名身份或连接的实体设备。

## 2026-12-17 LIB-02b Android 发布包管理书架完整回归

`python3 -B native/tests/verify_android_multilingual.py --device both --manage-shelf-only --apk release/android/ae9f6ed98b80-4442baa1f9bf/SeaReader-Android-unsigned.apk` 退出 0。使用发布目录里 APK 的临时签名副本，Android 15 Pixel 6 和 Android 14 Pixel Tablet 均返回仪器码 −1。首次扩展运行在手机填写新名称后没找到“Save”。在自动化中等待界面空闲并核对名称输入框可见、完整文本匹配，再点保存。两台均重跑全部步骤。

| 设备 | 操作前可见行数 | 首行位置 | 创建、改名及编辑和删除另一书架后 | 当前书架删除 |
| --- | ---: | ---: | --- | --- |
| Pixel 6 | 9 | 158 px | 逐行书名、格式、纵坐标一致 | 回滚、重试、32 份原书核对通过 |
| Pixel Tablet | 9 | −11 px | 逐行书名、格式、纵坐标一致 | 回滚、重试、32 份原书核对通过 |

手机从顶部书架菜单操作，平板在列表中段使用侧栏。两端均完成新建空架、重名改正、给另一个空架加书后删除该架、检查当前架 ID 及顺序未变。在当前架删除事务已执行排序删除时通过临时触发器中止，逐一核对失败提示、31 个成员及手工排序。解除故障并重试，检查全部 32 行恢复、重开数据库后旧架及排序清除、另建空架保留、每份原书文本一致。触发器和测试书目在仪器退出前清理，模拟器与临时文件随专项回收。

## 2026-12-17 LIB-02b iPhone 和 iPad 管理页重命名与删除失败恢复

iOS 的书架删除现在把写入失败传回管理页，在当前页面显示书架名和重试、取消按钮。书库保存仍为原子写入，只有写入成功才更新书架和手工顺序。简中、英文、日文资源均通过 `plutil -lint`。

`python3 -B native/tests/verify_apple_multilingual.py --manage-shelf-only --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 对应的 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 流程通过。本次运行还指定了 26.4，其结果单列。两台 18.1 模拟器实装 Release 可执行文件均为 `978bd83040b6eccb5bcf786aa9ce5d76e09bc9146887e42959c8f9d28b749e13`。

从含 ko、en 的 Port 进入管理页，新建空架 Port II。把当前书架改成同名时原名称与草稿均保留，补字改为 Port III，核对原 ID、成员、手工顺序及书架标题。iPhone 左滑操作首次测试时只在单元格内查找按钮，界面层级显示删除按钮与单元格同级。修订查找范围并核对行中心偏差不超过 2 点。iPad 使用行内删除按钮。两端在确认时用临时目录挡住测试索引，核对管理页失败提示包含 Port III，恢复原文件后点重试。返回全部书籍可见 zh-hans，终止重开后只剩 Port II 空架，原书架排序清除，三份原书内容逐字节不变。

## 2026-12-17 Android 书架管理修订后的候选包

`python3 -B native/android/check.py --package-release` 完成 Release lint 和系统分享入口检查，生成 [APK 与 AAB](#mobile-sync-packages-dec14)。APK 摘要与第一轮管理书架专项实装前的构建一致。两包的 SHA-256 清单、压缩完整性、各四个原生库的 16 KB ELF 对齐及 APK 的 16 KB ZIP 对齐通过。另复核回退候选及两套设备样书的 12 和 17 个文件摘要。清理预览后执行 `python3 -B scripts/with-scratch.py --cleanup --apply`，清除约 202 MiB 的过期候选 `a1514ac4b7df-a2b71fe1d9da`，保留回退版 `6e6d9c38ae62-1171a6bb12cb` 及八份固定候选。

## 2026-12-17 LIB-02b Android 管理书架保留列表位置，删除失败可重试

在 Pixel Tablet（Android 14）用原 APK `6e6d9c38…` 进入 31 本书的自定义书架，把列表滚至第 14 行，顶部 −11 px。另建空架后第一本可见书从样书 17 跳到 30，顶部变为 120 px。现在创建、改名、编辑成员及删除其他书架时，先记录可见书籍 ID 和位置，再按变更后的列表恢复。删除当前书架成功时才退出该书架，SQLite 写入失败时提供重试和取消。

第一轮 Release APK `ae9f6ed98b8044409460ef059cb2cbfeb322a3f33ef6f79097502383e96248cc` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 均通过。新建、重名失败后修正名称，并比对操作前后全部可见书目及纵坐标。手机为 9 行，首行 158 px，平板为 9 行，首行 −11 px。用隔离数据库触发器在清除手工排序后中止书架删除，检查整笔事务回滚，原 ID、名称、31 个成员及顺序不变。撤除触发器后在原界面重试，回到全部书籍，重开数据库检查原架及其排序已移除，另建空架仍在，32 份原书内容均与导入时一致。两次仪器码均为 −1。扩展用例及复跑记录单列。

## 2026-12-17 LIB-02 四种 Apple 模拟器配置的批量书架重试验收

`python3 -B native/tests/verify_apple_multilingual.py --batch-shelf-only --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 退出 0。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 在 18.1、26.4 各一次，共 4／4 通过，四次实装的可执行文件均为 `95bf2e9dedf45564a0d7f98f880d221715acb114eefdae5a1343cbb1280fb20d`。26.4 手机与平板均完成移出、冷启动、重加后的手工顺序核对，再验证重名保留草稿、取消不写入、原地改名后按显示顺序保存。每台均返回 `BATCH_READD_PASS`、`BATCH_NAME_RETRY_PASS`、`BATCH_SHELF_PASS` 三个标记。临时模拟器和本轮构建目录已回收。

## 2026-12-17 iOS 书架命名修订后的设备归档

`bash native/ios/build-ios.sh` 通过。主应用与分享扩展最低系统 18.0，均为 arm64，App Group 匹配。验证 iPhone 和 iPad 的十种文档类型及三套语言资源。独立解包比对 IPA 与 ZIP 中 20 个文件的摘要，内容一致。按[设备候选表](#mobile-sync-packages-dec14)逐一读取四个归档，SHA-256 与表格一致。均为本地未签名候选。本机没有可用的 Apple 签名身份，未连接 iPhone、iPad 或 Android 真机。

## 2026-12-17 Android 书架命名修订后的设备候选

`python3 -B native/android/check.py --package-release` 通过 Release lint、系统分享入口、APK 和 AAB 各四个原生库的 16 KB ELF 对齐检查。[候选表](#mobile-sync-packages-dec14)中的 APK 与本轮通过手机、平板批量整理测试的构建摘要相同。另验 APK 的 ZIP 对齐、两包完整性与 SHA-256 清单、回退候选清单及两套真机样书 12 和 17 个文件的摘要。

通用清理预览后执行 `python3 -B scripts/with-scratch.py --cleanup --apply`，删除此前的 `e6ad7b9177b3-80e127c0ca03` 约 202 MiB。保留新候选、回退版 `a1514ac4b7df-a2b71fe1d9da` 和八份固定候选。历史覆盖安装结论仅适用于当时版本。

## 2026-12-17 LIB-02 iPhone 与 iPad 书架名称草稿、取消和重试

批量新建、管理页新建和重命名共用 SwiftUI 表单。旧弹窗按保存即关闭，失败后需要重新输入。新表单在保存成功后关闭，失败时保留名称、显示并播报错误，重新编辑时清除旧提示。批量新建按进入表单时的可见顺序固定所选 ID。纯空白不可提交。

`python3 -B native/tests/verify_apple_multilingual.py --batch-shelf-only --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 对应的两项 Release UI 流程通过。本次运行另含 26.4，单独记录。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 两台 18.1 模拟器实装可执行文件 SHA-256 均为 `95bf2e9dedf45564a0d7f98f880d221715acb114eefdae5a1343cbb1280fb20d`。三份 TXT 样书 `en`、`ko`、`zh-hans` 通过摘要核对。封面多选、收藏、列表加入、移出、冷启动、重加及手工顺序均通过。在重名提示出现后核对输入原文，取消后两本仍勾选且索引逐字节相同。再次重名，原地补上后缀并保存。原架为 en、zh-hans、ko，新架仅有 zh-hans、ko，顺序与界面一致。

另在 18.1 隔离模拟器用 `native/ios/check.sh` 跑 32 项 XCTest，全部通过。包括 `MobileCloudSyncTests` 29 项（模拟服务）、`MobileExchangeTests/testValidatedDesktopExchangeMapsPDFAndTextAndKeepsLocalChanges`、`MobileLibraryTests/testCollectionMembershipKeepsSelectionOrderAcrossRemovalReentryAndRestart` 和 `MobileLibraryTests/testCollectionNameRetryDoesNotPublishPartialNamesOrOrder`。最后一项验证大小写及首尾空格重名、保留名、索引路径不可写时新建和重命名失败，恢复路径重试后按原 ID、成员及顺序重载。管理页重命名验证到存储层，界面重试走批量新建。

## 2026-12-17 LIB-02 Android 书架重名修正与取消

用旧候选 `a1514ac4…` 在 Android 15 Pixel 6 模拟器复现，重名后改成可用名称，保存前仍显示原错误。新建和重命名共用的原生对话框现在随文字变更清除过期提示。未修改重名判定。

`python3 -B native/tests/verify_android_multilingual.py --device both --shelf-batch-actions-only` 退出 0，Android 15 Pixel 6 与 Android 14 Pixel Tablet 两次仪器结果均为 −1。Release APK 的 SHA-256 为 `6e6d9c38ae628009b80528c6afdf1f1e592d8691ea174d3442b97e45f0b6a3a1`，安装临时签名副本。两端均验证重名保留草稿、取消仍勾选原两本、没有增加书架、重新改名时旧错误消失且保存成功。按 B、A 点选，新书架顺序为 A、B。原书架从 G、A、B 移出 G 再加回，重开仍为 A、B、G。核对两架成员、收藏和未选书，测试结束清理临时设备。

## 2026-12-17 WorkOS 取消后重新发起与四端同时首次登录

在本地 Worker 测试中同时创建 Windows、macOS、iOS 和 Android 四个授权请求。取消 Android，核对原请求兑换为 410，再发起一个使用新流程 ID 和新 state 的 Android 请求。四个有效回调并发完成，逐个检查没有向浏览器签发应用会话。四端同时兑换后得到同一账号和四个不同的设备 ID，每份设备列表都恰有四个名称、仅自己的 ID 标为当前设备。已取消请求仍为 410。

`scripts/with-scratch.sh node website/workflow.mjs check` 连续两次退出 0，复跑记录 32／32 通过，跳过 0，包含原有四端书目、阅读进度、书签与撤销设备测试。HTTP 冒烟和内测部署预演通过。使用模拟 WorkOS 授权及临时 D1，无线上部署、真实注册或实体设备操作。

## 2026-12-17 LIB-02 iOS 26.4 手机和平板系列搜索与返回

`python3 -B native/tests/verify_apple_multilingual.py --series-overview-only --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 退出 0。iPhone 16 Pro 与 iPad Pro 11 英寸 M4 在 18.1、26.4 各完成一次原生 Release 界面流程。四次安装后核对的可执行文件 SHA-256 均为 `e6575f10da341d4078d82b34468f89c8c894a0bd91c2f3b25004016b549120ad`。18.1 结果见下方同日记录。

26.4 两端均通过仅空格、带空格的系列名及卷名筛选、详情跨卷、冷启动、返回两层列表和原查询文字检查。iPhone 第一个可点系列为 21，打开 24，保存锚点为 21。iPad 第一个可点系列为 18，打开 21，保存锚点为 20。锚点按至少半行可见计算，可点行与锚点分开记录。两次返回都验证目标可点、首个可点行与进入前相差不超过一行，至少两个原有可见行仍然可见。iPad 切卷时 XCTest 曾报告暂时无法读取远端界面层级，随后正文、书名和返回断言均通过，未跳过用例。四台临时模拟器及本轮构建目录已回收。

## 2026-12-17 iOS 系列与卷册搜索修订后的设备候选

`bash native/ios/build-ios.sh` 重新构建[未签名 IPA 与应用 ZIP](#mobile-sync-packages-dec14)，已更新二者的 SHA-256。主应用与分享扩展的 App Group 相同，均为 arm64、最低 iOS 18.0。检查 iPhone、iPad 的十类文档和三种语言资源，另独立逐文件比对两个归档中的 20 个文件，内容一致。复核 Android 现有 APK 与 AAB 的摘要及压缩包完整性、APK 的 16 KB ZIP 对齐。

## 2026-12-17 LIB-02 iOS 输入、卷册筛选与冷启动后返回系列

`python3 -B native/tests/verify_apple_multilingual.py --series-overview-only --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 对应的两项 Release UI 测试通过。实际运行还指定了 26.4，后者单独记录。第一次修订后，iPhone 16 Pro 的 `eb5abc7f…` 能匹配 48 个系列，但在卷内一次输入前后带空格的 `dock` 时，实际值只剩前后带空格的 `ck`，完整输入断言失败。改为用 SwiftUI 页面状态直接接收键入，场景存储负责保存和恢复。保留原来的输入方式与完整文本断言。

两台 18.1 模拟器均实际安装 `e6575f10da341d4078d82b34468f89c8c894a0bd91c2f3b25004016b549120ad`。只输入空格时 Bay Series 和 Harbor 系列同时可见，补上字母 `h` 及尾部空格后对照系列消失。进入系列后另搜 `dock`，首尾各加一个空格，核对完整字段、保留 Dock 且排除 Interlude。返回总览并再次进入，打开第 1 卷，通过详情打开第 2 卷及下一卷 1.5。结束进程后重开，核对续读、返回列表的首行误差不超过一行、目标仍能点按、原始关键词及磁盘记录。

| 设备 | 浏览时首个可点系列 | 打开系列 | 保存的顶部锚点 |
| --- | --- | --- | --- |
| iPhone 16 Pro | 14 | 17 | qa-series-15 |
| iPad Pro 11 英寸 M4 | 19 | 22 | qa-series-20 |

## 2026-12-17 LIB-02 Android 系列搜索及跨卷返回

`python3 -B native/tests/verify_android_multilingual.py --device both --series-overview-viewport-only --apk release/android/a1514ac4b7df-a2b71fe1d9da/SeaReader-Android-unsigned.apk`，Android 15 Pixel 6 和 Android 14 Pixel Tablet 临时模拟器均返回 `INSTRUMENTATION_CODE: -1`。使用当前 Release APK，临时签名前 SHA-256 为 `a1514ac4b7dfe86112778c5c0438820100cc4126010bcb94502e6857161d8672`。

空格、全角空格和不换行空格混合输入时仍显示 49 个系列。搜索两端带空白的 `Viewport Series` 后剩 48 个。首行设在第 16 个系列的 −11 px 处，打开第 18 个系列。分别使用工具栏和系统返回，在书籍详情中打开第 2 卷、下一卷 1.5，检查保存的系列关键词和卷内空查询。重建 Activity 后恢复到 1.5 卷。逐层返回后，手机 14 个可见行、平板 13 个可见行的名称及纵坐标逐一一致。

初次手机测试因英文控件前缀匹配将「Library Appearance」当作「Library」，未到达目标页面。导航操作现要求精确匹配标签。修正测试后重新运行两端，没有改动 APK。

## 2026-12-17 LIB-02 iOS 书库和系列搜索的首尾空白

对照 Windows 的 `FilterLibrary`、macOS 的 `matchingSeries` 与 `filteredBooks`、移动原型的 `searchBooks`。在 iPhone 16 Pro 模拟器 18.1 上，用旧版 Release 可执行文件 `34856017b066a4dcf422d258ae3bfb2c550855d2a7e28effb862a6eb22b35474` 和加强后的输入检查复现。系列页输入字母 `h`，前后各加一个普通空格，输入框值正确，48 个 Harbor 系列却都没有出现。原生测试在 `Padding must not hide matching series` 失败。

将首页、书库、系列与自定义书架成员搜索统一为同一匹配规则。仅对匹配词去掉首尾空白，保留搜索框与恢复记录里的原始输入。只增减首尾空白不会重置书库顶部书籍。使用 `native/ios/check.sh -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileExchangeTests/testBookMetadataExchangesWithoutReadingPosition -only-testing:SeaReaderTests/MobileLibraryTests/testSeriesGroupsOrderAndBackfillsExistingEPUBs` 在同型号、同系统隔离模拟器通过 2／2，覆盖全角空格、不换行空格、换行、仅空白、词内双空格、原书名、作者、重音字符和日文清浊音区分。

## 2026-12-17 Android 8.0 云端原书提示修订后覆盖升级

<a id="api26-upload-recovery-upgrade"></a>

`python3 -B native/tests/verify_android_multilingual.py --device api26 --apk release/android/a1514ac4b7df-a2b71fe1d9da/SeaReader-Android-unsigned.apk --upgrade-from release/android/e6ad7b9177b3-80e127c0ca03/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations` 在 Pixel 2 API 26 模拟器退出 0。临时签名后安装的新版 APK SHA-256 为 `accaaa1ad6616107e1dec1fb6f00136db8345a28d113993a4bd7f36cff587967`。从回退包覆盖升级，预置的隔离账号会话和文字标注验证恢复，未发起真实 WorkOS 登录。

升级前后均保留繁体 Big5 TXT 第 20／20 页「繁體中文舊編碼終點。」、日文竖排 EPUB 第 18／18 页「日本語の読み終わり。」、阿拉伯文 RTL TXT 第 25／25 页「خاتمة سجل الميناء.」。逐本从旧书签回到第 1 页，再从末页独立搜索笔记并定位到第 1 页。此轮覆盖三本升级样书，表中完整十二份样书的数据来自此前所列构建。

## 2026-12-17 移动端原书传输修订后的候选包

运行 `bash native/ios/build-ios.sh` 与 `python3 -B native/android/check.py --package-release`，更新[四个本地未签名归档及校验值](#mobile-sync-packages-dec14)。IPA 与应用 ZIP 的 20 个文件内容逐一相同，主应用和分享扩展均为 arm64、最低 iOS 18.0，App Group 一致。Android Release lint、系统分享入口、APK 和 AAB 各四个库的 16 KB ELF 对齐通过。另验 APK 的 16 KB ZIP 对齐。APK 与 Pixel 6 和 Pixel Tablet 实测包在临时签名前的 SHA-256 相同。两份真机样书包的 12 和 17 项摘要均核对通过。

核对上一版 Android APK、AAB 的校验清单后，使用 `python3 -B scripts/with-scratch.py --cleanup` 预览，再加 `--apply` 清除更早的一份非固定归档。固定的八份验收与升级候选保留。

## 2026-12-17 Android 原书空间不足及并发传输提示

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only` 在 Pixel 6 API 35 与 Pixel Tablet API 34 隔离模拟器均通过，分别返回 14 条 PASS 与 `INSTRUMENTATION_CODE: -1`。临时签名前 Release APK SHA-256 为 `a1514ac4b7dfe86112778c5c0438820100cc4126010bcb94502e6857161d8672`。

原生面板使用预置会话与模拟 HTTP 响应。在两本同名书中下载所选版本，移除云端原书后重传。依次返回空间不足、同书传输占用，核对账户页具体提示和每次失败后的本地文件字节、书目、位置与书签。重新打开书架均可阅读并再次确认上传，第三次成功。随后切换账号，旧确认未发出移除请求。原书请求只有所选版本的一次下载、一次移除和三次上传，没有推送阅读数据。

## 2026-12-17 iOS 原书传输失败后的重试与阅读数据保护

iPhone SE 三代英文和 iPad Pro 11 英寸 M4 日文模拟器（18.1）运行 `python3 -B native/tests/verify_apple_workos.py --browse-original` 退出 0。预置会话，从空书架开始，下载指定同名版本、移除云端原书并在本机读到第二章。回环服务对重传依次返回 409 `quota_exceeded`、409 `upload_in_progress`、200。三次确认均核对账号及版本。两种提示均完整可见，上传与阅读仍可用。核对请求顺序、原文内容、第二章续读位置与单书同步记录，未消费全局游标。

iPhone 16 Pro 模拟器（18.1）运行 `native/ios/check.sh -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests`，29／29 通过。保留一笔离线书签，分别模拟配额、并发、书目变更、上传取消、哈希不符、文件超限、服务不可用及限流，八次失败后本地同步记录逐字节不变。移除时遇到传输占用也保留原书，重试成功。

## 2026-12-17 原书上传空间不足与并发传输的服务端验收

`scripts/with-scratch.sh node website/workflow.mjs check` 通过 31／31，Wrangler HTTP 冒烟与部署预演通过。用本地 Miniflare 的 D1 预留十笔 25 MiB 上传，避免创建大体积文件。另一设备上传同一账号的目标书，先收到 409 `quota_exceeded`，释放等量空间并预留目标书后收到 409 `upload_in_progress`。两次拒绝后另一设备读取的完整快照未变，R2 无对象。释放目标书预留后再次上传，账号恰好达到 250 MiB，另一设备只收到一次书目变化，进度与书签不变，下载字节一致。未部署。

## 2026-12-17 iOS 26.4 首次同步前浏览与下载复验

`python3 -B native/tests/verify_apple_workos.py --browse-original --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 退出 0。英文 iPhone SE 三代和日文 iPad Pro 11 英寸 M4 模拟器均通过，使用预置会话和回环服务。先刷新空书架，再刷新两本同名书，核对进度与书签。取消第一本下载并选取第二本，移除云端原书后仍可打开本机副本，重传后续读到第二章。两端都只保存了选中版本的基准，游标为 0。退出后本轮临时模拟器及构建目录均已回收。

## 2026-12-17 本机 WorkOS 预览与四端授权逆序取消

通过 `scripts/with-scratch.sh node website/workflow.mjs preview` 使用本机临时数据库。简体中文、英语、日语账户页均为 200，注册开放，WorkOS 可用，旧邮件验证码关闭。网页和四个原生授权地址均指向本地配置对应的 WorkOS 应用，使用 AuthKit、S256 和 `https://localhost:8787/auth/callback`，五个 state 互不相同。

按 iOS、Android、Windows、macOS 发起四个独立请求，每个有效期 600 秒，浏览器入口 302，授权前兑换为 202。分别保留四个浏览器的独立 Cookie，逆序模拟取消，均为 303，取消后各自兑换均为 410。开始及结束时匿名身份均为 401。检查范围为本地 HTTPS 接口，未跟随外部跳转或提交真实身份。测试后已停止预览，8787 端口释放。

## 2026-12-17 iOS 云端书架更新后的设备候选与同步路径复验

`python3 -B native/tests/verify_apple_workos.py --original-download` 在 iOS 18.1 英文 iPhone SE 三代和日文 iPad Pro 11 英寸 M4 模拟器通过。沿用先同步再下载的路径，取消一本同名书，确认下载另一本，移除云端原书，打开本机副本，重传后续读到第二章。使用预置会话和本地回环服务。

`bash native/ios/build-ios.sh` 重新构建含 `deedfe0d` 的[未签名设备包](#mobile-sync-packages-dec14)，主应用和分享扩展通过 App Group、arm64、iOS 18.0 目标检查，核对十种文档类型及三种界面语言。独立解包校验 IPA 和 ZIP 的全部 20 个文件内容一致，已更新两份 SHA-256。另复核现有 Android APK 和 AAB 的摘要、压缩包完整性及 APK 的 16 KB ZIP 对齐，均通过。尚未在签名真机上复验。

## 2026-12-17 iOS 首次同步前刷新云端书架及逐本操作

iPhone 16 Pro 模拟器 iOS 18.1 使用隔离设备运行 `native/ios/check.sh -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests`，29／29 通过。刷新仅在内存中展示账号快照，不入账、不上传本机书目、位置或书签。断网排队后再刷新，磁盘同步记录逐字节一致，未重试排队操作。先下载一本书，重启后只保留这本书的基准。把位置 25 改为 31 再同步，版本从 1 升到 2，另一本本地书也仅在这时上传。401 后清除账号和书架。初测 1 项失败，测试服务把进度写入一律当成首次创建。现校验实际已有版本，并断言变更后的版本。

`python3 -B native/tests/verify_apple_workos.py --browse-original` 在 18.1 英文 iPhone SE 三代和日文 iPad Pro 11 英寸 M4 模拟器退出 0。两次刷新依次显示空书架、两本同名 TXT。检查旧版的位置 46、37.5% 和书签顺序。取消旧版下载，确认另一版，移除云端原书后打开本地副本跳到第二章，重传并重开。回环服务核对每次请求，未发起全量同步或提交阅读数据。核对本机文件字节、第二章锚点和同步记录，只有所选书籍，游标仍为 0。使用预置会话。

小屏初测在取消下载后找不到刷新结果。曾尝试底部覆盖提示，暴露出按文案定位失败和点击书签后未打开列表。现将短反馈和表单分开布局，辅助字号沿用滚动表单。测试检查书签按钮完全位于表单内，取消后结果文案位于屏幕内且可命中，下载按钮仍可用。

## 2026-12-17 iOS 原型在首次同步前查看云端书架

用隔离 Chrome 分别在 390×844 手机与 1194×834 平板布局验证。iOS 模拟登录后先点「刷新云端书架」，查看两本书的进度和书签，下载前核对 PDF 没有阅读入口。取消移除后再确认，重传并阅读返回。随后单独点「立即同步」核对状态变化，退出后书目和刷新入口都消失。两次运行同时复验 Android 原有书架弹窗与逐本操作。

## 2026-12-17 iPad Pro 11 英寸 M4 云端书架改动后双页阅读复验

<a id="ipad26-cloud-shelf-multilingual"></a>

`python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 整轮退出 0。与[同轮 iPhone](#iphone26-cloud-shelf-multilingual) 安装的模拟器 Release 可执行文件 SHA-256 相同，均为 `df5d2407037f4f68b38e46d725fd0c90583924fc09056c1208e7f45f75880539`。iPadOS 26.4 模拟器核验 12 个文件的入库哈希，三种书架外观在标准和辅助字号下通过。简中、英语、韩文、繁中 Big5、日文、阿拉伯文 TXT 与 EPUB 共 12／12，逐本检查第二章、末段、重开恢复与返回开篇。日语界面的 TXT 薄荷绿与 EPUB 下划线从选字、保存、重开到删除后再打开均通过。两台设备共 24 次阅读、4 次高亮通过。

| 冷启动后 | TXT | EPUB |
| --- | --- | --- |
| 韩文 | 9–10／10 | 7–8／8 |
| 繁中 Big5 | 9–10／10 | 7–8／8 |
| 日文 | 9–10／10 | 竖排 7–8／8，原书 23 |
| 阿拉伯文 | 9–10／10 | 7–8／8 |

本次检查本机阅读。两种屏幕的日文竖排 EPUB 都恢复到原书 23，未在此用例中交换账号数据。

## 2026-12-17 iPhone 16 Pro 云端书架改动后多语言与跳页复验

<a id="iphone26-cloud-shelf-multilingual"></a>

首轮 iOS 26.4 模拟器在韩文 TXT 的末页冷重开后输入页码 1，输入值已匹配，但「前往」可用且可点击的联合断言失败。初次测试未分别记录两项状态。现在首次未就绪时记录按钮状态，在原界面最多等 5 秒，随后仍核对输入值、可用性和可点击性，只点一次并检查面板关闭、目标页码及实际正文。不会额外键入、收起键盘或跳过书目。此次只改 XCTest。复测期间未观察到该等待分支的日志，首次失败原因尚未确定。

`python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 的 iPhone 阶段重新导入并核对 12 本书的哈希，安装的模拟器可执行文件 SHA-256 为 `df5d2407037f4f68b38e46d725fd0c90583924fc09056c1208e7f45f75880539`。三种书架外观均核对标准与辅助字号。六语 TXT／EPUB 阅读 12／12，含章节、末段、冷重开和跳回开篇。韩文与繁中 Big5 TXT 均恢复至 16／16，日文竖排 EPUB 为 14／14、原书 23，阿拉伯文 TXT 为 20／20、EPUB 为 16／16。英文界面另验 TXT 薄荷绿和 EPUB 下划线的选字、保存、重开、删除与再次重开，2／2。

## 2026-12-17 Android 云端书架传输候选在 16 KB 环境覆盖升级

<a id="shelf-transfer-16kb"></a>

`python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/e6ad7b9177b3-80e127c0ca03/SeaReader-Android-unsigned.aab --upgrade-from release/android/84fda71a6690-9a57a888ec3e/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations`，用 `--bundletool` 指定本机 Gradle 缓存中的 1.17.2 工具，退出 0。Android 15 模拟器实测页大小 16384 字节。按 SDK 清单校验 r05 arm64 镜像的文件大小和 SHA-1。初次生成的临时登记文件缺 XML 命名空间，修正后先解析清单再启动。ADB 增量安装受限，流式安装成功。自动化期间曾返回空界面树，后续正文、位置、书签和笔记断言全部完成。

旧版 APK 预置隔离账号会话和标注，升级为新版 AAB 的 base、arm64 和 xxhdpi 三个分包，验证签名、16 KB 对齐与已安装分包的字节哈希。升级后会话和标注恢复，繁中 Big5 TXT 15／15、日文竖排 EPUB 14／14、阿拉伯文 TXT 18／18。逐本校验末句、首屏书签和笔记定位。此次验证使用临时签名和测试会话，没有发起真实 WorkOS 登录。

## 2026-12-17 Android 云端书架传输候选与归档复核

`python3 -B native/android/check.py --package-release` 通过 Release lint、分享入口、APK 和 AAB 各 4 个原生库的 16 KB ELF 对齐。APK 与本轮书架测试的临时签名前哈希一致。另用 zipalign 复核 APK 的 16 KB ZIP 对齐，读取清单确认版本 0.1.0（1）、最低 API 26 和目标 API 35。四份移动端候选归档的 ZIP 完整性通过。两份真机样书包分别核对 12、17 个文件哈希。执行独立清理只删除了旧候选 `4b5b71588730-f7c786f4673a`，保留新候选、回退版和 8 个有固定标记的候选。

## 2026-12-17 Android 云端书架直接下载、移除和重传原书

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only` 在 Pixel 6 API 35 和 Pixel Tablet API 34 模拟器通过。临时签名前 Release APK 的 SHA-256 均为 `e6ad7b9177b352b6a0cedd36cb887a8c7cf2e95a309ea3ae81122f0d2e308bbf`。书架和原有传输列表共用操作判断和确认提示，成功后重新读取云端版本并定位书目。取消留在原列表。

隔离服务提供两份同名 TXT。逐项检查版本、账号、提示内容、取消、下载、移除和重传，本机属于另一账号的版本无阅读或传输入口。下载后出现阅读按钮，移除后仍可读，重传后再次确认移除时切换会话。两端均只传输选中版本，按顺序收到 GET、DELETE、PUT，未发生额外写入。两个本地文件逐字节一致，选中版本保留位置 20 和书签 24，另一账号无请求。复验此前入口的阅读返回、进度与书签冲突。首轮测试代码访问了文件私有字段导致编译失败，改为直接核对样书完整 SHA-256 后重新构建并通过。

## 2026-12-17 iOS 云端书架候选包

`bash native/ios/build-ios.sh` 成功，更新下方签名前交接表。核对主程序和分享扩展的 App Group、arm64、iOS 18.0 最低版本、十种文档类型及三种界面语言。再独立解压核对 IPA 与应用 ZIP，两份归档的 20 个应用文件哈希全部一致。设备归档未签名，模拟器测试使用单独的 Release 构建。

## 2026-12-17 Android 原型在云端书架逐本传输

独立 Chrome 配置分别以 390×844 手机和 1194×834 平板布局验证。Android 在「云端书架」下载 PDF、上传 EPUB，分别取消并确认移除、再上传。逐项核对账号、书名、格式、取消前后书目状态、打开书籍、阅读返回及底层传输列表。首次取消后焦点偏离原按钮，现打开确认窗前记录触发焦点，取消回原处，下载后聚焦「打开书籍」。两次复跑均通过，含 iOS 原有逐本传输与阅读返回。

## 2026-12-17 Android 云端书架与 TXT 分页改动后的六语回归

在独立临时目录复用分页专项的签名 Release APK 和测试包，逐字节核对两个 APK 及测试包内的 12 本样书。签名后应用 SHA-256 为 `38315decd4979947b99bcfc57c69a666faa486f59ec6227343c31799ef0a404b`。使用 `native/tests/verify_android_multilingual.py` 的 `verify_profile` 默认阅读流程顺序运行手机和平板，退出 0。常规重建复验命令为 `python3 -B native/tests/verify_android_multilingual.py --device both`。

| 临时模拟器 | TXT | EPUB | 续读位置举例 |
| --- | --- | --- | --- |
| Pixel 6 API 35 | 6／6 | 6／6 | 繁中 Big5 TXT 7／14、日文 EPUB 8／14、阿拉伯文 EPUB 8／14 |
| Pixel Tablet API 34 | 6／6 | 6／6 | 繁中 Big5 TXT 5／9、日文 EPUB 3／4、阿拉伯文 EPUB 4／6 |

简中、英文、韩文、繁中 Big5、日文和阿拉伯文逐本验证翻页、重开、末段和返回。日文 TXT 横排，EPUB 竖排含注音和直立字。阿拉伯文两种格式均包含拉丁文字，另验平板 RTL 固定版式封面、左右页、居中页、缩略图跳转和旋转保留选页。短 Big5 与 GB18030 TXT 解码，以及手选 Big5-HKSCS、EUC-KR、Windows-1256 后重开均通过。未替换发布归档。

## 2026-12-17 Android 从云端书架阅读本机原书

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only` 在 Pixel 6 API 35 和 Pixel Tablet API 34 临时模拟器退出 0。临时签名前 Release APK SHA-256 为 `d9e2bbf4f3fbc83f1b31c2f44084c1c24fa8b0715890895bcdf95743ffb9a868`，签名后 16 KB ZIP 对齐通过。两端均从原生云端书架两次打开同名 TXT 中的本地版本。另一版没有阅读按钮。本机进度在第二章，云端偏移 7。两次均在同一页正文中查到第二章标题和完整首句。首次返回原列表，第二次阅读期间切换会话再返回，旧账号窗口关闭。隔离服务只收到一次书架查询，原件字节不变，无额外传输或写入。另验撤销原书、重传、进度和书签冲突。

平板初测在前一用例恢复 200% 系统字号后没有找到云端书架入口。现等待字号配置到达应用、窗口获得焦点和账号显示。复测一度显示第 7–8 页及第二章进度，找不到第二章完整首句。应用 `9f41c9ef` 的 TXT 分页修复并加强同页断言后，手机和平板完整流程都通过。

## 2026-12-17 Android TXT 分页保留章节开头

`python3 -B native/tests/verify_android_multilingual.py --device both --measured-txt-only` 在 Pixel 6 API 35 与 Pixel Tablet API 34 模拟器通过。新增中、英、阿拉伯文用例先找到恰好把标题与首段分开的页高，再用章节原文位置重排，核对标题与首段同页、逐页拼接与源文一致。极小页高也必须完成分页。后台书目索引完成后用新标题位置重新测量。此调整仅用于 TXT 屏幕分页。

同轮验证阿拉伯文 TXT 与 EPUB 段落跨页方向、字号变化后保留 UTF-16 位置、跨页标注、跳页及返回。手机由 52 页变为 140 页，平板由 20 页变为 60 页。14 MiB 长文两端均为 25,311 页，首批页面分别用时 11、12 毫秒。测试构建同时包含云端书架阅读入口，书架流程单独验收。

## 2026-12-17 iOS 从云端书架阅读本机原书

英文 iPhone SE 3 和日文 iPad Pro 11 英寸 M4 在 iOS／iPadOS 18.1 和 26.4 模拟器各运行 `python3 -B native/tests/verify_apple_workos.py --original-download`，26.4 加 `--runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。四组均通过。两本同名 TXT 下载前都不能直接打开。仅下载选定版本，移除云端文件后仍可阅读，核对第一章正文，使用目录跳到第二章并返回原账号页。重传后再打开核对第二章正文与存盘锚点。隔离服务逐项核对请求序列，阅读和返回没有额外同步或文件传输。本轮使用预置测试会话。

## 2026-12-17 移动原型从云端书架进入阅读

在独立 Chrome 配置中使用 390×844 手机和 1194×834 平板窗口，分别切换 iOS 和 Android，平板显式选择「平板」布局。EPUB 直接打开，PDF 下载前没有本地阅读入口，下载后可打开。核对书名、翻页、返回原书按钮焦点、再次打开沿用本地页码。Android 返回时重新显示云端书架弹窗。同步检查书签列表、移除确认取消及重传。初次脚本沿用旧的按钮父节点读取进度，改为按所在书目查询后两次完整运行均退出 0。

## 2026-12-17 Android 只读云端书架与账号窗口清理

Pixel 6 API 35 和 Pixel Tablet API 34 临时模拟器分别通过以下两组验收。两次构建的临时签名前 Release APK SHA-256 均为 `540614a0ca996949137d119a59d29fde27f96d869363af350dacf5a3e00c55fd`，临时签名后均通过 16 KB ZIP 对齐检查。两条命令都退出 0。

- `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only` 在隔离服务上验证空书架、同名同格式的两个版本、尚无原书的图书、作者、EPUB 第 2 章位置 46 和 37.5%、混合文字与未命名书签的先后顺序、返回列表。模型检查 PDF 第 6 页、读取过程中切换账号拒绝旧结果。查看前后本机书库、书签、同步记录和待发队列不变，未请求原书或写入云端。原书移除和重传、位置与书签冲突也通过。
- `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only` 首轮手机在已脱离窗口的 Dialog 上重复执行 dismiss，主线程抛出 IllegalArgumentException。修订后只关闭仍附着的窗口，始终清除账号引用和待处理回调。新增用例先由窗口管理器移除视图，再两次关闭面板，双端通过。另验离线退出、同步文件损坏恢复、401 和 409 处理、同名设备撤销及 WorkOS 焦点回归。

中途曾复用离线退出的测试 APK 跑书架复测，因该测试包不带 `harbor-notes.pdf` 中断。已通过上面的标准入口重建带样书的测试包，检查资源后完整复跑，不计入通过次数。未替换发布归档。

## 2026-12-17 iOS 云端书架的进度与书签

iPhone 16 Pro 模拟器 iOS 18.1 的 MobileCloudSyncTests 28/28 通过，含下载后更新当前书、移除原书后保留记录、未发送的位置和书签不混入云端列表、冷启动保留、退出登录清空。通过 `python3 -B native/tests/verify_apple_workos.py --original-download` 在英文 iPhone SE 3 和日文 iPad Pro 11 英寸 M4 的 18.1 模拟器双端复验。两本同名 TXT 都没有下载时，旧版显示位置 46、37.5% 和两条书签，另一本未串入旧版书签。混合文字书签排在未命名书签之前，原文位置依次为 23、83。关闭列表后继续验证取消、下载、移除与重传。隔离服务核对请求序列，查看书签未发生额外读写。

## 2026-12-17 移动端云端书架与书签原型

在独立 Chrome 配置下分别以 390×844、1194×834 窗口实测 iOS 和 Android。iOS 从云端书架的书目打开书签，Android 从独立「云端书架」进入。检查 EPUB 的章内位置和百分比、PDF 页码、命名和未命名书签的顺序、关闭后焦点回到原按钮。分别在原书传输前和确认重传后复查，模拟退出后回到登录入口。两次运行均退出 0。

## 2026-12-17 Android 移除云端原书与 WorkOS 入口复验

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only`。Pixel 6 API 35 与 Pixel Tablet API 34 临时模拟器共用 Release APK `4a238eba85b8b2b5c770e73f2a25935052761a43d6b8be73e62bf6c7912c194a`，签名后 16 KB ZIP 对齐通过。两端均在隔离账号服务验证同名书版本、取消、切换账号、本地内容损坏、旧确认保护、移除和重传。本地 TXT、未发送书签、位置及同步队列保留。进度与书签冲突、跨账号隔离回归通过。测试包随临时目录清理，本轮没有替换发布归档。

使用 `scripts/with-scratch.sh node website/workflow.mjs preview` 复查本地注册开放状态。简中、英文、日文入口均使用本地配置的 WorkOS Client ID、HTTPS 回调和 PKCE S256，真实托管页均返回 HTTP 200。未提交注册、兑换会话或发布新版 Worker。

## 2026-12-17 iOS 移除云端原书

iOS 18.1 临时模拟器 MobileCloudSyncTests 28/28 通过。增加了账号不符、本地文件损坏、旧版确认被拒绝、冷启动重传，以及书签、阅读位置、待发队列和游标不受影响的断言。运行 `python3 -B native/tests/verify_apple_workos.py --original-download`，英文 iPhone SE 3 和日文 iPad Pro 11 英寸 M4 在隔离服务通过。两本同名 TXT 中仅下载选定版本，移除确认显示账号与版本，取消未请求删除，确认只发送一次带版本的 DELETE，重新上传及本地留存的文件均与原文逐字节相同。共用的 Apple 客户端保留旧路径供现有桌面调用，本轮未重测 macOS。

## 2026-12-17 移动端原书管理原型

在独立 Chrome 配置下以 390×844 和 1194×834 窗口分别切换 iOS、Android 原型，使用示例账号同步。EPUB 上传与 PDF 下载后均核对确认文案中的版本、账号和保留范围，确认键盘焦点落在取消，取消、移除、重新上传和退出均通过。大窗口首次运行在 Chrome 退出时超时，改用新的临时配置复跑退出码为 0。这里只验证原型交互。

## 2026-12-17 云端原书按版本移除

本地 Worker 和模拟 AuthKit 四会话用同一英文 EPUB 验证了 iOS 移除、四端下载均失效、进度与书签不变、Android 重传、旧确认被拒绝、已撤销设备无法移除。官网 check 通过 30/30，HTTP 冒烟和部署预演通过。移动端使用独立版本路径，旧服务无法执行该操作。本轮未发布 Worker，未操作真实账号原书。

## 2026-12-17 移动端搜索候选包与 16 KB 分包升级

[四份归档与哈希](#mobile-packages-dec16)已更新。Android `075d2445` 的 Release lint、APK 与 AAB 完整性、各四个原生库 16 KB ELF 对齐和 APK 16 KB ZIP 对齐通过。APK 与手机、平板术语检索实测版本临时签名前的哈希相同。Apple `a39ee43d` 的设备构建通过应用组、设备架构、十种文档类型和三种语言检查，IPA 和 ZIP 共 20 个归档文件逐一匹配。均为本地未签名候选。

运行 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/84fda71a6690-9a57a888ec3e/SeaReader-Android-unsigned.aab --upgrade-from release/android/4b5b71588730-f7c786f4673a/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations` 并在 `--bundletool` 指定临时封装的本机 Gradle 缓存工具 1.17.2，退出 0。临时 SDK 使用按清单核验过的 Android 35 arm64 16 KB r05 镜像。第一次 avdmanager 解析双标签失败，改用 SDK 的 sys-img2-3 清单在临时 SDK 登记镜像，保留两个标签。ADB 增量安装受限后流式安装成功。

Android 15 实测页大小 16384，base、arm64、xxhdpi 三个分包签名、对齐及安装后字节核验通过。预置测试会话和批注恢复，繁中 Big5 TXT 15／15、日文竖排 EPUB 14／14、阿拉伯文 RTL TXT 18／18，原书末句和三组首屏书签与笔记跳转通过。此项未提交真实账号。

两次临时 SDK、模拟器及测试书库随运行清理。重新校验当前包与回退包后，`python3 -B scripts/with-scratch.py --cleanup --apply` 清除已被替代的 `87b2a168467b-a53217bf25e6`。复查没有符合规则的待清理目录，保留八份固定候选。

## 2026-12-17 iPad 术语表键盘事件核对与四组复测

<a id="ipad-glossary-keyboard-recheck"></a>

**复现与定位**　iPadOS 18.1 的临时诊断版记录应用收到的按键和第一响应者。XCTest 同一进程首轮 ⌘L 收到 Command 按下（HID 227）和 L（HID 15，flags 为 1048576）。重启后即使 KeyView 已取得焦点，第一次合成 ⌘L 时应用只收到 flags 为 0 的 L。重新激活或等待 12 秒仍可复现。临时诊断代码随测次清除。

**修订**　仅在 iPad 模拟器上，启动后在书库单独按下并释放一次 ⌘，再打开书。诊断确认此后应用收到带 Command 的 L。阅读器只发一次 ⌘L，必须打开列表。关闭后单按 L 必须保持关闭。XCTest 和外层脚本逐本检查结果，任一本失败则整项失败。应用未增加对裸字母的响应。未初始化模拟键盘的原路径仍可复现，真机不执行这一步，实物键盘待验。

| Release 模拟器 | 竖排与固定版学习卡片 | 冷启动清除、筛选、跳转和返回 | 同进程快捷键开关 | 重启后首次 ⌘L 与普通 L 对照 |
| --- | --- | --- | --- | --- |
| iPad Pro 11 英寸 M4，18.1 和 26.4 | 4／4 | 4／4 | 4／4 | 4／4 |
| iPhone 16 Pro，18.1 和 26.4 | 4／4 | 4／4 | 未测 | 未测 |

`python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --study-cards-only` 和相同参数的 `--device iphone` 均退出 0。iPad 18.1 首次竖排书文件交接中断后重试成功。四组均核对两份导入文件哈希。安装的模拟器可执行文件 SHA-256，iPad 为 `2b2636cf8bc5d44335ebbe9975232e41e75177d22c4b1c72031a3a25398ac421`，iPhone 为 `e8c48088c2c8a61088629249a25f838895ecf590c5f5a2a096144a9fafba44d9`。

## 2026-12-17 Apple 术语表清除与多语言检索

术语和释义在建立搜索列表时统一空白并转换为 NFC，展示和定位仍使用原始词条。搜索框关闭自动纠错，输入后提供 44 pt 的清除按钮。重名词条保留各自位置，选词匹配到多个同名词条时保留列表。

iOS 18.1 模拟器运行 `native/ios/check.sh` 的四项 XCTest，均通过。新增 `MobileExchangeTests/testGlossarySearchRetainsOriginalSpellingAndDistinctLocations` 验证分解韩文、繁中同名词条、全角空格、跨行英文、阿拉伯语释义、原文 UTF-8 和固定页片段。另测 EPUB 术语锚点、正文键盘命令和列表焦点释放。

iPhone 16 Pro 18.1 Release 模拟器在 `--study-cards-only` 下实测竖排及固定版 EPUB。无匹配时跳转按钮为零，点击清除后按钮恢复为三个，清除图标消失。再次筛选结果为一条，可前往原文并返回。固定版核对 `chapter = 1` 和 `fixedFragment = sounding`。

## 2026-12-17 Android 术语表清除搜索与焦点恢复

Android 15 手机和 Android 14 平板模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device both --selected-text-find-only`，退出 0。临时签名前 Release APK 的 SHA-256 为 `84fda71a669031ca2e1f706cf266c2f36cb71fefdfbdd72ef1d3773a449c1339`。

横排和竖排 EPUB 各实测两种查询。通过无障碍节点输入无结果的文字，点击输入框旁的 48 dp 清除按钮，核对词条重新出现、字段为空且获得输入焦点、按钮消失。再分别按多空格的英文术语和分解韩文释义检索，清除与重新检索合计 8／8。选词释义、快捷键开关、前往原文及返回共 4／4，另复验 TXT、横排和竖排 EPUB、PDF 的选词查找及返回共 8／8。

## 2026-12-17 iPad 术语表入口与冷启动快捷键初测

此处保留首轮失败结果。模拟器复测见[键盘事件核对](#ipad-glossary-keyboard-recheck)。

iPhone 保留目录入口，iPad 宽屏为有术语表的 EPUB 增加顶栏按钮。正文的 ⌘L 打开术语表，列表内同键关闭。术语表与书签列表各自注册关闭命令，保持原有的 ⌘⇧D 书签操作。iOS 18.1 的 `MobileLayoutTests/testBookmarkPanelOnlyRoutesCloseAndReleasesResponder`、`testReaderBodyRespondersRouteFindEscapeAndPaging` 及 `MobileExchangeTests/testEPUBGlossaryTermsPointToTheBookText` 通过 3／3。

| Release 模拟器 | 学习卡片与回跳 | 冷启动触屏筛选与定位 | 同次运行键盘开、关、再开 | 重启后首次 ⌘L |
| --- | --- | --- | --- | --- |
| iPhone 16 Pro，18.1 和 26.4 | 4／4 | 4／4 | 未测 | 未测 |
| iPad Pro 11 英寸 M4，18.1 和 26.4 | 4／4 | 4／4 | 4／4 | 0／4，失败 |

每个系统各用竖排与固定版两本书。竖排按词条筛选，固定版按释义筛选，检查结果唯一、跳到第 2 页、返回第 1 页。固定版同时从书库 JSON 核对 chapter 为 1、fixedFragment 为 sounding。iPhone 签名模拟器可执行文件哈希为 `30222a3661f25dc2186eb08e50946eab5da49d0a1d177dfa802eaa10090dfb58`，最终 iPad 模拟器构建为 `627215eaa3ac77e0cd00c873a5b2b80c78a5d9ff9420c6c5a952c9e89fd423f4`。

**未通过的步骤**　运行 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --study-cards-only` 可复现。单一系统可只保留对应的 runtime 参数。本轮按系统分别运行同一套检查，均返回失败。用键盘打开两本书的术语表后终止应用，重新进入书库，打开任一本书，确认第 1 页和术语表按钮可点。首次 ⌘L 后 10 秒未出现搜索框。测试保留 `APPLE_GLOSSARY_COLD_KEY_MISSING` 及最终断言，继续核对两本书的触屏操作。点顶栏图标可打开列表。

原先 ⌘⇧G 的临时诊断构建中，有一次模拟器合成按键后窗口没有收到对应按键事件。改为 ⌘L、先回主屏再退出及单独按住修饰键均未消除复现。尚未确认系统与应用各自的原因，实物键盘待验。

## 2026-12-17 iPhone 真实 WorkOS 托管表单回程

iPhone 16 Pro 模拟器 iOS 26.4 使用模拟器签名的 Release，安装后核对可执行文件 SHA-256 `30222a3661f25dc2186eb08e50946eab5da49d0a1d177dfa802eaa10090dfb58`。首次打开、返回应用、重新打开 Safari 中的真实托管表单及取消均通过。取消后注册登录按钮可用，保留同步范围说明，不显示重开或立即同步。未向表单提交账号。

本轮与阅读回归共用一次编译，分别核对各用例标记与退出结果。托管表单用例 `testHostedWorkOSPageCanBeReopenedAndCancelled` 通过，独立复验入口为 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --cloud-browser-only`。同批的 iPad 冷启动键盘检查失败，另行记录。

## 2026-12-17 Apple 临时模拟器启动与回收

多语言、WorkOS 等验收脚本共用的 `booted_simulator` 为每次等待系统启动设置 300 秒上限。第一次等待超时只重启本轮创建的设备，第二次超时则报错。退出时仍关机、删除本轮模拟器和对应主机日志并还原信号处理器。

在 `scripts/with-scratch.sh` 内模拟正常启动、超时一次后成功、连续两次超时三种结果，按调用顺序断言每次启动、关机和最后一次删除。三种路径的临时日志已清除，SIGTERM 处理器已恢复。另经 iOS 18.1 的 iPhone 与 iPad 实测正常启动和销毁。

## 2026-12-17 WorkOS 设备撤销与 EPUB 原书访问

`scripts/with-scratch.sh node website/workflow.mjs check` 通过 30／30，无跳过，Wrangler HTTP 冒烟与部署预演通过。新增回归使用模拟 WorkOS 身份和四个不同的设备会话。原书接口在本地 Workers 运行时访问临时 R2，与授权及同步接口共用临时 D1。读取 `native/tests/FormatFeed/epub-exchange/` 下的 en.epub 与 iOS、Android 导出记录，核对各自 bookId 与原书 SHA-256。

Windows 会话上传，iOS 会话下载并写入位置，Android 会话写入带繁中、韩语、阿拉伯语标签的书签，macOS 会话核对两条记录的章序、偏移及原文引文后撤销 iOS。旧会话 GET、PUT、DELETE 原书均为 401。iOS 再次登录得到新设备 ID，旧会话仍为 401。四个有效会话均能下载字节一致的 EPUB，快照保持一致。这一项为协议测试。

另运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --apk release/android/4b5b71588730-f7c786f4673a/SeaReader-Android-unsigned.apk --cloud-browser-only`，Android 15 手机模拟器退出 0。从原生同步界面验证 Chrome 不可用时保留登录请求，恢复后两次打开真实 AuthKit 表单，取消后登录按钮重新可用。一次界面树为空后重读成功。未提交账号。

## 2026-12-17 Apple 术语表筛选与固定版式原文位置

共用 EPUB 解析器优先取词条的有效锚点，缺少时取第一条释义的有效锚点。固定版保留片段标识，流式排版照常使用章内偏移。iOS 学习卡片和术语表共享定位路径，筛选时折叠连续空白，显示书中原文。

`MobileExchangeTests/testEPUBGlossaryTermsPointToTheBookText` 在 iOS 18.1 模拟器通过，覆盖横排、竖排与固定版，以及无标识的第二个词条。iPhone 16 Pro 18.1 和 26.4、iPad Pro 11 英寸 M4 18.1 模拟器实测两本 EPUB，按词条或释义搜索、返回原位均通过。固定版搜索 `measurement   of` 后只剩 Sounding，跳转到第 2 页，核对书库记录的 chapter 为 1、fixedFragment 为 sounding。本项未覆盖 macOS 窗口操作和实物键盘。

## 2026-12-17 Android 候选分包与 16 KB 系统升级

`python3 -B native/android/check.py --package-release` 产出 `release/android/4b5b71588730-f7c786f4673a`。Release lint、APK 与 AAB 的 SHA-256 和 ZIP 完整性、各四个原生库的 16 KB ELF 对齐、APK 的 16 KB ZIP 对齐通过。最低 API 26，目标 API 35。`python3 -B native/tests/verify_android_multilingual.py --device phone --apk release/android/4b5b71588730-f7c786f4673a/SeaReader-Android-unsigned.apk --native-only` 退出 0，含 EPUB 术语表的横排、竖排和固定页解析。

bundletool 1.17.2 配合 `python3 -B native/tests/verify_android_multilingual.py --device both --bundle release/android/4b5b71588730-f7c786f4673a/SeaReader-Android-unsigned.aab --study-cards-only` 验证临时签名分包。Android 15 手机和 Android 14 平板各安装三份已验证签名和 ZIP 对齐的分包，竖排和固定版 EPUB 共 4／4。复习三张学习卡片，跳到第 2 页并返回第 1 页。

`python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/4b5b71588730-f7c786f4673a/SeaReader-Android-unsigned.aab --upgrade-from release/android/87b2a168467b-a53217bf25e6/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations` 退出 0。Android 15 模拟器实测页大小 16384。ADB 增量安装受限后自动以流式安装成功，三份新分包完成覆盖。预置测试会话、批注恢复，Big5 TXT 15／15、日文竖排 EPUB 14／14、阿拉伯文 RTL TXT 18／18，均保留末页、结尾文字和第 1 页的书签及笔记跳转。模拟器偶尔返回空界面树，重读成功。未使用真实 WorkOS 身份。

单独核对并移除本轮未通过竖排测试的中间包，释放 211,839,219 字节。新包通过完整性检查后，经 `python3 -B scripts/with-scratch.py --cleanup` 预览并加 `--apply` 清除已被替代的 81f58e8e4d4f 候选。当前版、上个已验版本和八份固定包保留。

## 2026-12-17 Android 术语表快捷键和原文定位

首次竖排网页接收 Ctrl+Shift+G 后没有打开术语表，改在 Activity 的 dispatchKeyEvent 中分派，限定含术语表的 EPUB 和非输入焦点。长按产生的重复事件不反复开关。搜索按 NFC 与折叠空白匹配术语和释义，保留书内原文。横排保留页内偏移，固定版优先用词条锚点，再用释义锚点。

Android 15 手机、Android 14 平板模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device both --selected-text-find-only`，退出 0。中间一轮 TXT 原生选区菜单未派发查找，原断言复跑通过。两端 TXT、横排 EPUB、竖排 EPUB、PDF 查找与返回共 8／8。两种 EPUB 的原生选词释义、快捷键开关、多空格及分解韩文检索、跳转和返回共 4／4。

`python3 -B native/tests/verify_android_multilingual.py --device both --fixed-epub-fragments-only` 退出 0。单页与连续滚动均从术语表进入第 2 页，230% 下检查右下目标色块可见、视口中心两轴大于 0.68，并返回原视口，共 4／4。另复验原书链接、目录和印刷页码。实测 APK 临时签名前 SHA-256 为 `4b5b7158873020964e8834eb673f4213449489f1910754164fedecd317429ed6`。键盘事件来自模拟器输入注入，实物外接键盘待验。

## 2026-12-17 WorkOS 同时发起四个授权后取消单端

在 Chrome 切换到 SeaReader Staging，复核注册已开启、候补名单已关闭。应用标识末六位与本地一致。默认回调为 `https://seareader-staging.onlinefreetools.org/auth/callback`，另一个回调为 `https://localhost:8787/auth/callback`。未改动控制台设置。

运行 `scripts/with-scratch.sh node website/workflow.mjs preview`，临时 D1 应用四项迁移。网页和四个设备名均核对 AuthKit、S256、本地应用标识和回调。iOS、Android、macOS、Windows 四个请求的 state 均不同。按逆序模拟取消，分别得到 303、对应中英日文返回页及兑换 410。其余设备每轮仍为 202，未签发会话，匿名用户仍为 401。预览结束，端口已释放。

新增隔离回归，同时发起四个请求，取消 Android，其余三端逆序完成，核对同一账号、三个独立设备、已取消请求仍为 410。`scripts/with-scratch.sh node website/workflow.mjs check` 通过 29／29，HTTP 冒烟和部署预演通过。成功兑换使用模拟 WorkOS 响应。本轮未提交真实身份或部署，[曾在内测版本完成四端真实授权](#workos-public-all-four-native)。

## 2026-12-17 Apple 从工具栏重开标注恢复完整列表

按移动原型打开「书签与标注」的行为，iPhone 和 iPad 点按阅读工具栏标注按钮时清空查询并显示全部。书签快捷键仍选择「书签」。不改页笔记草稿和原文位置。升级回归里的搜索步骤也改为直接断言旧查询已清空，移除代替用户清空旧词的操作。

运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --bookmark-previews-only`。首轮 iPhone 通过，iPad 移除书签后自动化未找到第二行。界面树显示第一行始于 y=874、第三行始于 y=1026，第二行位置超出面板可视区域。测试改为等待添加书签按钮恢复后滚至已保存区域，继续核对同一 ID 和笔记文本。搜索提交后也核对键盘收起。最终分别指定 `--device ipad` 和 `--device iphone` 完整重跑均退出 0。

iPhone 16 Pro、iPad Pro 11 英寸 M4 各测 TXT、EPUB，共 4／4。18 和 30 pt 两种字号核对同页两个原文位置，搜索后跳转再打开，完整书签列表恢复。切换笔记筛选、关闭、翻页再打开后能看到独立书签、选中行和独立页笔记。另验写入失败后重试、删除书签保留笔记、冷启动和重新添加书签。核对原书字节、两份书签 ID、原文偏移 8 和另一页笔记。此项未执行旧包覆盖安装。

## 2026-12-16 Android 16 KB 系统覆盖升级及多语言恢复

Android 15 Pixel 6 隔离模拟器，`getconf PAGE_SIZE` 为 16384。使用 bundletool 1.17.2、临时签名和装在临时 SDK 目录中的 `google_apis_ps16k` arm64 镜像。执行 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/87b2a168467b-a53217bf25e6/SeaReader-Android-unsigned.aab --upgrade-from release/android/81f58e8e4d4f-80cf1dc4d497/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations`。

首次在旧 APK 81f58e8e4d4f 上进入日文竖排 EPUB，页码为 14／14，UIAutomator 未读到预期末句，在安装替换版本前超时。未确认具体原因。新建同配置模拟器并启用失败时的界面取证，未改应用和验收断言。增量安装受系统限制，ADB 自动改用流式安装。完整复跑退出 0，拆分包 base、arm64、xxhdpi 的签名、16 KB ZIP 对齐和实装字节一致。

升级为 a53217bf25e6 后恢复预置会话和批注。Big5 繁体 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 的末页和末句分别保持 15／15「繁體中文舊編碼終點。」、14／14「日本語の読み終わり。」、18／18「خاتمة سجل الميناء.」。三本分别通过旧书签和搜索笔记返回第 1 页。该项未走商店分发或在线认证。临时镜像已清理，另按通用规则移除已被替代的 54320f4d34e9 候选约 202 MiB。

## 2026-12-16 Android 标注搜索支持韩文及重音字符的等价写法

对照移动原型 `annotationRows`。Android 15 手机模拟器使用旧 APK 81f58e8e4d4f，运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --selected-text-note-only --apk release/android/81f58e8e4d4f-80cf1dc4d497/SeaReader-Android-unsigned.apk`。按原引文筛选能找到笔记，输入无匹配词后改用等价写法，目标行未恢复，测试退出 1。标注面板改为在生成各行时预先对搜索字段做 NFC 规范化，每次输入只处理搜索词，展示、原文位置及保存数据均保留原值。

新 APK 运行 `python3 -B native/tests/verify_android_multilingual.py --device both --selected-text-note-only --apk release/android/87b2a168467b-a53217bf25e6/SeaReader-Android-unsigned.apk` 退出 0。Android 15 手机和 Android 14 平板模拟器分别用 Windows-1252 TXT 和 EPUB，4／4 通过。测试笔记含合成音节「한글」和分解形式的 Café，用分解韩文字母及大写「CAFÉ」分别搜索，每次均先确认无结果状态。核对重新着色、原文跳转、跨段选区换编码、重复导入、原笔记逐字符导出和原书字节。

## 2026-12-16 双重筛选候选包及 Android 分包复验

[当前四份归档及 SHA-256](#mobile-packages-dec16) 已更新。运行 `python3 -B native/tests/verify_android_multilingual.py --device both --bundle release/android/81f58e8e4d4f-80cf1dc4d497/SeaReader-Android-unsigned.aab --selected-text-note-only`，退出 0。bundletool 1.17.2 使用临时签名，Android 15 手机实装 base、arm64、xxhdpi，Android 14 平板实装 base、arm64、xhdpi。六份分包完成证书、ZIP 对齐和安装后字节校验。TXT、EPUB 共 4／4，通过双重筛选、清除和重设样式、原文跳转、重复导入和单条再导出。SDK XML 版本警告未中断分包或安装。PDF 使用相同源码的 APK 验证，未在分包中重跑。

按通用清理命令预览后执行 `python3 -B scripts/with-scratch.py --cleanup --apply`，释放约 618 MiB。当前版、回退版及八份固定候选保留。复查无可清理候选或过期临时目录。

## 2026-12-16 iPhone 和 iPad 带笔记高亮的双重筛选

原生标注列表对文字选区和原稿页选区分别检查是否有高亮样式、是否有非空笔记。着色笔记可通过任一筛选查到，全部列表仍只有一条。选区笔记清除颜色后只保留在笔记筛选。

在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 模拟器运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --selection-note-retry-only` 和 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --pdf-selection-note-only`，均退出 0，三种格式共 6／6。TXT、EPUB 冷启动核对两种筛选，保存失败后重试，清除颜色后确认高亮筛选无结果，再从笔记重新打开并着色。PDF 先保存无色笔记，从第 1 页定位第 2 页原文，选薄荷绿后确认两种筛选都能查到，编辑后保留颜色。双指缩放至 131% 和 144% 后点按原文，另在 300% 和 295% 核对边缘裁切时的笔记入口。

## 2026-12-16 本机 WorkOS 配置与四端取消授权复核

`scripts/with-scratch.sh node website/workflow.mjs check` 通过 28／28，无跳过，Wrangler HTTP 冒烟和部署预演通过。另运行 `scripts/with-scratch.sh node website/workflow.mjs preview` 在临时 D1 应用四项迁移，使用本地开发证书。账户页 200，匿名身份 401，允许注册，WorkOS 启用，旧邮件验证码关闭。

网页和四个原生协议请求使用本地应用标识、AuthKit、S256 及 `https://localhost:8787/auth/callback`。iOS、Android、macOS、Windows 分别取得独立的 600 秒请求，浏览器入口均为 302。授权前兑换为 202 且无会话，模拟取消后回调为 303，再次兑换为 410，最终匿名身份仍为 401。预览已退出，8787 端口释放。本轮没有提交真实身份或部署。上次四端用同一真实账号联调时[显式指定了内测 Worker 版本](#workos-public-all-four-native)。

## 2026-12-16 Android 分包升级后恢复原书、书签与笔记

使用 bundletool 1.17.2 和临时签名运行 `python3 -B native/tests/verify_android_multilingual.py --device both --bundle release/android/54320f4d34e9-241e64ad29e8/SeaReader-Android-unsigned.aab --upgrade-from release/android/2690daf9975a-d129dab5c8b5/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations`，退出码 0。两台模拟器的测试会话均由测试程序预置。Big5 繁体 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 在 Android 15 手机保持第 15、14、18 页，在 Android 14 平板保持第 13–14、10、13–14 页。逐一核对末行、从旧书签和笔记搜索结果跳回第 1 页所在页组，6／6 通过。UiAutomator 偶发空节点，重读后完成全部断言。本组针对双重筛选修复前的构建，旧 APK 路径随候选轮换过期。

## 2026-12-16 Android 带笔记高亮的双重筛选

对照 Windows MainWindow.Annotations.cs 的 MatchesType。Android 以前只要选区带笔记就不再显示在高亮筛选下，现按样式独立判断是否有高亮，摘要仍优先显示笔记。书签筛选与全部列表不增加重复行。

Android 15 手机、Android 14 平板模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device both --selected-text-note-only` 和 `python3 -B native/tests/verify_android_multilingual.py --device both --pdf-selection-note-only` 均退出 0。TXT 与 EPUB 搜索引文，在高亮与笔记筛选均能打开同条数据，清除颜色后高亮筛选出现空结果，笔记筛选仍能找到并重新着色。PDF 冷启动按引文筛选着色笔记，从第 1 页跳回第 2 页原区域。三种格式共 6／6。

## 2026-12-16 Android 241e64ad29e8 分包实装与标注搜索

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --bundle release/android/54320f4d34e9-241e64ad29e8/SeaReader-Android-unsigned.aab --large-page-note-only`，退出码 0。bundletool 1.17.2 生成临时签名包，Android 15 手机实装 base、arm64、xxhdpi，Android 14 平板实装 base、arm64、xhdpi，各三份签名、ZIP 对齐和安装后字节校验通过。两端 200% 字号 TXT、EPUB、PDF 保存页笔记、冷启动搜索、提交后收键盘和原文跳转 6／6 通过。本项未使用 16 KB 系统镜像，也不包含随后新增的双重筛选修复。

## 2026-12-16 Android 8.0 大字号页笔记遮挡修复和最终 APK 复验

Pixel 2 模拟器原 APK d2e13a5a26d3 在 200% 字号下，TXT 页笔记保存按钮下缘为 817 px，键盘从 792 px 起，重叠 25 px。最小宽度低于 600 dp、字号倍率至少 1.5 时改用靠上对话框，输入框最多显示两行并可滚动，不限制笔记长度。其他布局保持原设置。

最终 APK 运行 `python3 -B native/tests/verify_android_multilingual.py --device both --large-page-note-only --apk release/android/54320f4d34e9-241e64ad29e8/SeaReader-Android-unsigned.apk`，另将 both 换为 api26。Android 15 手机、Android 14 平板、Android 8.0 手机的 TXT、EPUB、PDF 共 9／9 通过。键盘打开时连续核对保存按钮完整可见并点按，强停后重新搜索，API 26 注入普通 Enter，较新系统使用 IME 提交动作。确认键盘消失、搜索词保留、笔记可跳回第 2 页，原书哈希及位置一致。未使用实体键盘。归档哈希、ZIP 完整性、Release lint、16 KB 对齐通过。

## 2026-12-16 Android 标注搜索提交与 200% 字号

旧 APK 2690daf9975a 在手机 TXT 上复现提交搜索后输入法仍占用结果区域。标注面板复用原生实时搜索键盘设置，支持输入法搜索、普通回车及数字键盘回车，忽略组合键与取消事件。保留当前搜索词和筛选内容。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --large-page-note-only`，Android 15 手机及 Android 14 平板模拟器共 6／6，退出 0。每端用 TXT、EPUB 和 PDF 在 200% 字号保存页笔记，移除书签，强停重开后检查空结果，点按搜索框并确认输入法窗口出现，输入关键词后触发系统 IME 提交动作，确认键盘消失且关键词保留，点按匹配行跳转第 2 页。核对原书哈希与笔记位置。

## 2026-12-16 Android 解除固定后的候选清理

移除旧包 .keep 后，目录时间变新，旧逻辑预览误列当前和回退包，未执行错误删除。改按 SHA256SUMS 的时间排序，重新发布相同包时在验证后刷新。新增隔离测试先复现再通过，`scripts/with-scratch.sh python3 -B -m unittest scripts.test_with_scratch` 共 3／3。重新预览确认范围后执行独立清理，保留 8 个原有固定版本。当前与回退的 APK、AAB 共四个文件在清理后重新校验通过。

## 2026-12-16 Android 15 当前 AAB 在 16 KB 模拟器上覆盖安装

运行 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/2690daf9975a-d129dab5c8b5/SeaReader-Android-unsigned.aab --upgrade-from release/android/19a50ebb7c76-7c60363664ee/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations`。SDK 管理器曾报镜像压缩包错误，改按官方镜像清单校验 arm64-v8a-ps16k-35_r05.zip（1778788352 字节，SHA-1 9d834fe640beff22d25025a8028b98ab4366be4d），按清单包名安装在临时 SDK。模拟器实测 PAGE_SIZE 16384。首轮旧 APK 准备时日文 14／14 页未读到末段，未安装新包。增加失败截图参数完整重跑，退出 0，期间日文笔记一次 UIAutomator 根节点为空，后续取得节点并通过原断言。

临时签名拆分包 base、arm64、xxhdpi 均验证签名与 16 KB ZIP 对齐。Big5 TXT、日文 EPUB、阿拉伯文 TXT 末页保持 15、14、18，末句一致，旧书签和搜索笔记分别回到第 1 页，预置会话与批注恢复。未覆盖商店实际分发。

## 2026-12-16 Android 16 KB 回退版本的升级基线

`python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/19a50ebb7c76-7c60363664ee/SeaReader-Android-unsigned.aab --upgrade-from release/android/d77941b00d82-6136ed0cab23/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations` 退出 0。Android 15 模拟器运行时页大小 16384，bundletool 1.17.2 生成的三份拆分 APK 逐份校验签名与 16 KB ZIP 对齐。预置会话和批注恢复，繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 保持第 15、14、18 页末段，书签和搜索笔记均可跳回第 1 页。该轮验证的是 7c60363664ee 回退 AAB。

## 2026-12-16 Android 2690daf9975a 候选与最低版本升级

首轮 lint 提示 AppCompatCustomView，编辑器使用平台 Material 控件，按阅读器现有约定仅在原生 EditText 声明处标注例外。完整重跑 `python3 -B native/android/check.py --package-release` 成功，校验两份归档 SHA-256、完整性、16 KB ELF 及 APK ZIP 对齐，最低 API 26、目标 35。

- `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk release/android/2690daf9975a-d129dab5c8b5/SeaReader-Android-unsigned.apk --upgrade-from release/android/19a50ebb7c76-7c60363664ee/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations` 退出 0，三本原书核对末页与末段、书签和搜索笔记返回首页，批注、预置会话恢复。
- `python3 -B native/tests/verify_android_multilingual.py --device tablet --inline-selection-note-only --apk release/android/2690daf9975a-d129dab5c8b5/SeaReader-Android-unsigned.apk` 退出 0，平板六本样书共 18 次编辑后通过窗口遮挡检查及原文点按，冷启动和连续滚动重开通过。

## 2026-12-16 Android 简体中文和韩文原文选区、编辑器浮窗

新增简体 TXT「雾」[5,6) 和韩文 TXT「새벽」[4,6)。在 19a50ebb7c76 候选平板上，第一次修改「雾」后，原文坐标 (270,235) 被浮窗 (32,186)–(520,282) 遮挡，阅读窗口未收到事件，系统出现分享「irst」的界面，未选择目标。仅在对话框跟踪操作模式仍不足。改为在编辑框启动浮动操作模式时跟踪，拒绝窗口关闭中或已分离时的启动请求，关闭时清除选择及焦点并结束浮动模式。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --inline-selection-note-only`，Android 15 手机和 Android 14 平板各 6／6，退出 0。除新增样书外覆盖 Big5、阿拉伯文、英文 TXT 与英文 EPUB。点击前检查目标位置最上层应用窗口属于正文，随后实际点按，核对笔记和引文。每书三次重建编辑器后保存，共 36 次。冷启动及连续滚动均可点按重开。保留异常窗口诊断，尚未真机验证。

## 2026-12-16 Apple 简体中文与韩文选区笔记

运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --direct-selection-note-only`，退出 0。iPhone 16 Pro 与 iPad Pro 11 M4 各 7／7。新增简体中文和韩文 TXT，连同英文 TXT、英文 EPUB、Big5 TXT、阿拉伯文 TXT 和日文竖排 EPUB，逐本实测长按原文、取消不写入、索引拒写后保留草稿、重试及冷启动原位点按，标注列表均保持无高亮。

## 2026-12-16 Android 8.0 选区笔记编辑器 4／4

Pixel 2 模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device api26 --inline-selection-note-only --apk release/android/19a50ebb7c76-7c60363664ee/SeaReader-Android-unsigned.apk` 退出 0。英文 TXT 与 EPUB、Big5 TXT 和阿拉伯文 TXT 各连续三次编辑后保持选区与页码，强停前后进程 3927→4794，四本均可从原文打开笔记、返回、通过无障碍动作重开，再切至连续滚动重开。

## 2026-12-16 Android 8.0 当前候选升级复验

运行 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk release/android/19a50ebb7c76-7c60363664ee/SeaReader-Android-unsigned.apk --upgrade-from release/android/d77941b00d82-6136ed0cab23/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations`，Pixel 2 模拟器退出码 0。由 d77941b00d82 覆盖至 19a50ebb7c76，使用临时签名。Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 末页分别保持 20／20、18／18、25／25。三本均核对末段文字，旧书签和搜索笔记分别跳回第 1 页，选区及高亮内容通过。预置会话可恢复并进入账号界面，本次不含在线认证。

## 2026-12-16 Android 本地候选 APK 平板复验

`python3 -B native/android/check.py --package-release` 通过。使用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --inline-selection-note-only --apk release/android/19a50ebb7c76-7c60363664ee/SeaReader-Android-unsigned.apk` 在 Android 14 Pixel Tablet 模拟器上以临时签名安装，退出 0。四本样书各连续修改同一笔记三次，冷启动与连续滚动重开均通过。APK 和 AAB 的 SHA-256、压缩包完整性和四个原生库的 16 KB 对齐通过，APK 另验 zipalign、最低 API 26 和目标 API 35。新 AAB 未做商店分发验证。

## 2026-12-16 Android 选区编辑关闭与返回复验

Android 14 平板在连续编辑 Big5 标题的「霧」后，原文坐标 (270,235) 的点击未送达阅读窗口，系统分享面板显示了编辑框中选过的「econ」（Second BIG5 revision 的 [1,5)）。没有选择收件人或发送内容。关闭编辑器时主动隐藏并结束该窗口的浮动操作模式，收起选区并清除焦点。窗口重建仍从快照恢复选区。另一次返回键提前退到首页，测试现确认笔记详情拥有焦点后才发送 Back。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --inline-selection-note-only`，Android 15 手机与 Android 14 平板返回 0。英文 TXT、英文 EPUB、Big5 和阿拉伯文 TXT 每本连续编辑三次，24 次保存逐次核对唯一记录、选区及阅读位置。强停重开、原文点按、返回键及连续滚动均通过。排查中曾见点击未到达且仍在阅读页，未证实所有漏点均来自分享工具栏，保留窗口诊断。

## 2026-12-16 Android 原文选区笔记与连续滚动 8／8

执行 `python3 -B native/tests/verify_android_multilingual.py --device both --inline-selection-note-only`，Android 15 Pixel 6 与 Android 14 Pixel Tablet 模拟器退出码 0。英文 TXT、英文横排 EPUB、繁体 Big5 TXT、阿拉伯文 RTL TXT 各自实测原生长按、取消、拒写后恢复草稿、保存和点按原文编辑。强停后手机进程 2548→4997、平板 2272→2791，逐本核对无高亮、笔记提示点、无障碍动作、原文范围、导出与重复导入，切换连续滚动后再次点按并检查引文和笔记。

Big5 在「晨霧」处系统实际选择「霧」，按标题锁定 UTF-16 范围 [5,6)。阿拉伯文选用唯一的「الأول」[6,11)，提示点从右向左核对。平板早期在编辑后点击英文 TXT 或 Big5 原文时曾停留在阅读页。记录触点稳定性、窗口事件及失败时的可见文字后，平板单跑和两端联合复跑均通过。未确认间歇性漏点根因，本次仅改动测试，未认定产品故障已修复。

## 2026-12-16 iPhone 与 iPad 实际长按创建选区笔记 10／10

执行 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --direct-selection-note-only`，退出码 0。iPhone 16 Pro、iPad Pro 11 M4 模拟器的英文 TXT、英文横排 EPUB、日文竖排 EPUB、繁体 Big5 TXT、阿拉伯文 RTL TXT 各 5／5。书架以样书预置，逐本长按选字，验证空白不可保存、取消不落库、索引拒写后草稿保留、重试成功、冷启动点按原文可打开原笔记、标注列表显示无高亮。日文另测长按及双击，英文 TXT 另测同一选区编辑后的标识、样式和锚点。

修复前 iPhone 繁体和阿拉伯文均在冷启动原文点按处失败。保留原长按及点击坐标，修复后两台均通过。此项测试同版本重启，跨版本升级仍使用单独的预置选区测试。重新执行 `bash native/ios/build-ios.sh`，未签名 IPA 和 ZIP 20 个文件一致。

## 2026-12-16 Apple 正文选区笔记触点修复

iPhone 16 Pro iOS 26.4 模拟器冷启动后，繁体 TXT 的「第一」和阿拉伯文 TXT 的「الفصل」笔记已入库，原位点按却未打开。UIKit 按实际字符矩形的四分之一、中点、四分之三位置复现。直接使用 characterRange 在行首可能为空，也可能对应相邻字符。现从最近插入点两侧取完整组合字符，逐一核对实际矩形，原书链接优先。

运行 `native/ios/check.sh` 指定隔离模拟器和 `SeaReaderTests/MobileLayoutTests` 中的 `testSavedNoteAcrossChineseAndArabicGlyphs`、`testSavedNoteRespectsOriginalTextAndAuthoredLink`。初次修正仍漏掉行首四处，最终两项通过，覆盖 27 个触点（含选区外相邻字符）、链接、空白、重叠笔记和活动选区。Release 手势操作另验。

## 2026-12-16 Apple 选区笔记升级与搜索键盘 6／6

`python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --replace-from-ref edffc3ab` 退出 0。iPhone 16 Pro 与 iPad Pro 11 M4 逐本验证 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT。旧版导入后停进程，在测试库中预置第二章无高亮选区笔记。旧版保存首页书签和页笔记、覆盖安装、新版完成跳转后均核对选区 ID、原文、笔记、位置与无高亮状态。未覆盖手势创建选区或真机升级。

排查时发现再次搜索需替换旧词，键盘占用结果区，初始夹具也误把 TXT 目录章号用作存储章号。TXT 现按原编码解码、计算全文 UTF-16 偏移，EPUB 按第二章起点定位。原生搜索框关闭自动纠错，提交搜索收起键盘。复测逐本确认键盘消失、命中原文与笔记、状态为无高亮，点按进入第二章开篇并返回原末页。重建本地未签名 IPA 和 ZIP，20 个文件匹配，校验值已更新。

## 2026-12-16 iPhone 与 iPad 旧版页笔记搜索和返回原文 6／6

运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --replace-from-ref edffc3ab`，退出码 0。旧版在各书首页添加书签并保存各自的英文测试笔记，读取书库核对内容。覆盖安装后核对原书 SHA-256、锚点与书签完整记录。冷开恢复末页，经旧书签回到开篇再跳末页。另打开标注面板，输入 AbsentMemo 核对空结果，改搜对应笔记，点击命中行并核对首页原文，再返回末页核对末句与页章。

按繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 的顺序，iPhone 16 Pro 末页为 16、14、20，iPad Pro 11 M4 为 9–10、7–8、9–10，日文原书均为 23。此项覆盖带书签的页笔记，未覆盖独立选区笔记或签名真机升级。

## 2026-12-16 Android 14 平板升级复验

Pixel Tablet 使用同一组 APK 和最低版本覆盖命令，指定 `--device tablet`，复跑增加 `--cold-failure-evidence-dir` 指向临时目录。首轮旧包准备日文竖排 EPUB 时进度为 10／10，UIAutomator 一次抓取超时，最终节点列表没有末段文字。复跑未修改应用或放宽断言，旧包与新包均读取日文末句「日本語の読み終わり。」并保持 10／10，另外两本 TXT 保持 13–14／14。三本的书签与搜索笔记跳转均返回 1–2 跨页，退出码 0。未再次触发现场采集，首轮超时原因未定。

## 2026-12-16 Android 升级后从笔记搜索返回原文

沿用下方最低版本 APK 覆盖命令，分别指定 `--device api26` 和 `--device tablet35`。启用 `--verify-upgrade-annotations` 后，逐本打开标注面板搜索 Upgrade，按书名核对笔记及详情，从末页点击跳转并检查原文页码。书签测试后先跳回末页，避免书签已定位首页造成误判。

Pixel 2 Android 8.0 与 Pixel Tablet Android 15 模拟器共 6／6 通过，进程均退出 0。手机返回第 1 页，平板依次从 13／13、7–8／8、13／13 返回 1–2 跨页。另一次 Android 14 平板在旧包准备阶段未读到日文末段，单独排查，不计入以上结果。

## 2026-12-16 Android 8.0 最低版本 APK 覆盖安装

<a id="api26-upgrade-dec16"></a>

Pixel 2 模拟器执行 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk release/android/d77941b00d82-6136ed0cab23/SeaReader-Android-unsigned.apk --upgrade-from release/android/3c94594a8ef7-99fab4c33572/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations`，退出码 0。旧版强停后覆盖安装，繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 的末页分别保持 20／20、18／18、25／25，逐本确认末段文字并通过旧书签返回第 1 页。程序核对选区、高亮样式和纯笔记内容，账号页显示预置测试身份及可用的同步按钮。此次未走在线认证，笔记详情的界面跳转单独验收。

## 2026-12-16 Android 15 16 KB 模拟器覆盖升级 3／3

旧 APK 3c94594a8ef7 → 新 AAB 6136ed0cab23。临时 SDK 内独立复制命令行工具，避免 avdmanager 沿软链接查找常用 SDK。bundletool 1.17.2 生成三个拆分包，通过签名和 16 KB ZIP 对齐检查。首轮查找纯页码未命中带章节的书签，改为同时接受页码与样书首章组成的完整标签，排除同页高亮和笔记。

复测 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/d77941b00d82-6136ed0cab23/SeaReader-Android-unsigned.aab --upgrade-from release/android/3c94594a8ef7-99fab4c33572/SeaReader-Android-unsigned.apk --cold-only --verify-upgrade-session --verify-upgrade-bookmarks --verify-upgrade-annotations` 退出码 0。测试会话及批注恢复，繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 末页分别保持 15、14、18 页，逐本核对末尾文字并点击旧书签回到第 1 页。会话由测试程序预置，本轮未执行在线 WorkOS 认证或商店签名升级。

## 2026-12-16 iPhone 与 iPad 覆盖安装恢复 6／6

运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --replace-from-ref edffc3ab`，退出码 0。首轮旧版添加书签后显示“保存笔记”，测试错误等待新版“移除书签”。现根据旧版编辑器源码传递预期按钮文案。两台模拟器均验证替换可执行文件、原书 SHA-256、阅读锚点及完整书签记录，重开核对末页，点旧书签返回首页再跳末页。

依次为繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT。iPhone 16 Pro 前后均为 16、14、20 页，iPad Pro 11 M4 均为 9–10、7–8、9–10 页，日文原书页码均为 23。使用模拟器 Release 构建，不覆盖签名 IPA 真机升级。

## 2026-12-16 Android 页笔记软键盘和 200% 字号

页笔记编辑框明确请求按键盘可用高度调整窗口。运行 `python3 -B native/tests/verify_android_multilingual.py --device both --large-page-note-only`，Android 15 手机和 Android 14 平板模拟器的 TXT、EPUB、PDF 共 6／6 通过。验证实际字号、打开书签编辑框、触控调出软键盘，通过无障碍输入笔记。连续三次确认保存按钮位置稳定且不与输入法窗口重叠，按屏幕坐标点按并核对整条记录。移除书签后强停，重开搜索笔记，检查空结果与匹配结果，跳回第 2 页。前后核对原书 SHA-256、偏移、槽位及笔记。TXT 和 EPUB 偏移在手机为 217、214，平板为 554、562，PDF 为物理页索引 1。

首轮按占位文本查找空控件失败，改查编辑节点并核对提示。键盘动画期间旧坐标点按曾未写入，另一次立即读库过早，现等待位置稳定和完整写入。大字号记录位于列表下方，测试滚动查找。修正测试上下文引用和 API 34 初始化，改用系统输入法窗口检测。最终两端同一命令退出码 0。

同一 Release APK SHA-256 `d77941b00d82b7cdcd4453c011b92ba99d9ad3c538d08591b227073882e74cc9` 另运行 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only` 通过。覆盖常规字号三格式冷启动、键盘和触控书签、独立删除笔记、v29 迁移、写入失败重试、草稿重建和过期编辑拒绝。

## 2026-12-16 最大辅助字号下保存页笔记并单独移除书签

扩展书签专项，输入 HarborMemo 后保存。首轮 iPad 通过，iPhone SE 在键盘弹出后连续滚动仍无法点按保存。首版顶部按钮依赖焦点，两个模拟器均未找到。改为有草稿就显示，iPad 通过，iPhone SE 保存后仍有键盘遮挡。现有顶部和行内入口共用保存动作，写入成功时主动收起键盘。

分别执行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --large-bookmark-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 和同命令的 `--device ipad`，退出码均为 0。第三代 iPhone SE 英文界面和 iPad Pro 11 英寸 M4 日文界面均验证顶部入口名称、可点按且未被键盘遮住、保存后键盘关闭、未离开标注面板、重开后书签和笔记存在、移除书签再重启后只有笔记保留。Release 可执行文件 SHA-256 分别为 `f51544ca7a30b566a6fd42123ce8bd7c5008a24a340168923c01d9c0b3819f98`、`e895a460ac30a12172ab8b3169fb702c6d2358356b7cf9c17a33c2953de712ab`。

## 2026-12-16 iOS 最大辅助字号书签操作

在 `7b7e9079` 的应用源码上新增 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --large-bookmark-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，平板替换为 `--device ipad`。两次退出码均为 0。每次读回模拟器系统字号为 accessibility-extra-extra-extra-large，核对 en.txt 入库 SHA-256。英文 iPhone SE 第三代与日文 iPad Pro 11 英寸 M4 均从书库打开正文，进入标注，添加书签、终止后重开、移除书签、再次终止后重开。三次进入均验证书签按钮可点按，未编辑时保存笔记禁用，两按钮互不重叠、未横向越界、宽度大于 100 点且高度至少 44 点。未测试实际编辑笔记。

Release 模拟器可执行文件 SHA-256 分别为 `a41de45b9af35eddd97be07dfd30dee1fd64e586f06325e9994a8cb48a2e1867` 与 `d6f69543ec8d2e8064251ad0881ddf2f7afdc3830446fc64d9091a865964b985`。

## 2026-12-16 iPad 标注修复后完整复验

`python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 退出码 0。iPad Pro 11 英寸 M4 模拟器 Release 可执行文件 SHA-256 为 `b9610b3486644ff7f5089773481dd691f1c0ee0a4cadebfb050f35c262e65e49`。12 份原书入库哈希匹配，六种语言 TXT 和 EPUB 均通过双页阅读、翻页、第二章、末段和冷重开。繁中 Big5 及阿拉伯文的 TXT 均恢复第 9–10／10 页，EPUB 均恢复第 7–8／8 页，日文竖排 EPUB 恢复第 7–8／8 页及原书页标 23。标准和辅助字号书架检查通过。日文界面 TXT、EPUB 两项均通过按钮尺寸、选字标注、重开、左滑删除和再次重开。

## 2026-12-16 iPhone SE 标注修复后完整复验

`python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 退出码 0。第三代 iPhone SE 模拟器的 Release 可执行文件 SHA-256 为 `7c52e8f5972ad29e7c7c3e4cd69b7a64bcbf8c946ab207f660df6de45ff86681`。系统入库哈希、六种语言 TXT 与 EPUB 的翻页、第二章、末段和冷重开 12／12。繁中 Big5 TXT 与 EPUB 恢复第 20／20、16／16 页，日文竖排 EPUB 恢复第 16／16 页及原书页标 23，阿拉伯文 TXT 与 EPUB 恢复第 25／25、20／20 页。标准和辅助字号三种书架外观、英文 TXT 与 EPUB 触屏标注和按钮尺寸检查均通过。

## 2026-12-16 iOS 标注面板窄屏修复

首轮 iOS 26.4 的 iPhone SE 第三代和 iPad Pro 11 英寸 M4 各通过 12 份多语言阅读及冷重开，但完整命令均因后续标注失败而非零退出。iPhone SE 英文 Add Bookmark 按钮挤成 40 × 240.5 点，Save Note 为 40 × 174.5 点，TXT 和 EPUB 首次打开标注均找不到引文。iPad 日文两项均在重开后因引文无可见区域无法左滑。原构建 SHA-256 分别为 `2fb9bb61ead3bc4fd3b9856d7c791382d5acce485ce09347c8da5f19d3257673` 和 `3f46c0f347565de2beab3d6cd312e4f12745d7b4b709c9054fe2b2dc2aca7779`。

改用明确的图标和文字组合，按内容宽度决定并排或纵向排列，保留 44 点最小点击高度。标准字号回归在每次打开面板检查两个按钮高度为 44 至 60 点且宽大于高。分别运行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --highlights-only` 与同命令的 `--device ipad`。两端均通过 TXT 薄荷色、EPUB 下划线，验证长按选词、四个样式选项、保存、重开、左滑删除、再次重开。专项构建 SHA-256 分别为 `9e4167a993ec3a54d5ad83821b7ff798f6a7e732a9ee989ae07e7247f1bf7fdb` 和 `0a98470a777fecf3dfc19de1edf83e307cf0445f33ed811e24b3a9c015c70f1b`。

## 2026-12-16 Android 手机与平板强停续读 24／24

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cold-only` 退出码 0，Release APK SHA-256 为 `7ddc2c30ef8231a818061790cbe9b7bb851457831c2800b0300e09b628356f5a`。Android 15 手机和 Android 14 平板模拟器分别由系统文件入口打开六种语言的 TXT 和 EPUB 各 12 份，逐本核对进程 ID 已改变、重开页与强停前一致、末句可读。系统自动化偶发空根节点，重试恢复后所有样书均通过。

| 重开末页 | 手机 | 平板 |
| --- | --- | --- |
| 繁中 Big5 TXT／EPUB | 15／15、12／12 | 13–14／14、9–10／10 |
| 日文竖排 EPUB | 14／14 | 10／10 |
| 阿拉伯文 RTL TXT／EPUB | 18／18、14／14 | 13–14／14、9–10／10 |

## 2026-12-16 Android 原生阅读回归 24／24

源码 `4c5a60ae`，Release APK SHA-256 `7ddc2c30ef8231a818061790cbe9b7bb851457831c2800b0300e09b628356f5a`。运行 `python3 -B native/tests/verify_android_multilingual.py --device both` 退出码 0。Android 15 手机、Android 14 平板模拟器各通过简中、英语、韩文、繁中、日文、阿拉伯文的 TXT 和 EPUB 共 12 份。两端另通过手动选择 Big5-HKSCS、EUC-KR、Windows-1256 后重开。

| 样书 | 手机重开页 | 平板重开页 |
| --- | --- | --- |
| 繁中 Big5 TXT | 8／15 | 5／9 |
| 日文竖排 EPUB | 8／14 | 3／4 |
| 阿拉伯文 RTL TXT | 9／18 | 5／9 |
| 阿拉伯文 RTL EPUB | 8／14 | 4／6 |

各项均到达末段并返回。日文 TXT 横排，EPUB 竖排含注音与直立字符。日文竖排 EPUB 及两份阿拉伯文样书核对旋转后原文搜索标记和两次返回。平板另通过固定版右起封面、跨页位置、居中单页、缩略图跳转与旋转。表中数据为常规重开，强停续读单独验收。

## 2026-12-16 iOS 同名设备登录时间

同名时在列表、撤销按钮的无障碍值和确认框显示登录时间及上次活动时间。回环服务提供三台同名设备，前两台上次活动时间相同。前两轮 iPad 测试分别因整段文本和固定换行匹配失败。系统无障碍标签将时间之间的换行呈现为空格，调整为按空白分隔后逐项比对完整日文提示、名称及两个时间。

`python3 -B native/tests/verify_apple_workos.py --session-recovery --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑通过。iPad 日文界面取消第一台后仍有三台，确认第二台后服务仅收到针对第二台 ID 的一次 DELETE，保留第一和第三台原时间。iPhone SE 英文界面持续离线退出、两端重开与原书 SHA-256 均通过。未连接真实 WorkOS。

## 2026-12-16 移动原型同名同活动时间

两台示例 macOS 设备均显示今天 09:30 活动，登录时间分别为今天 08:15 和昨天 18:45。隔离 Chrome 在 iOS 和 Android 的 360 辅助字号、430 手机、1024 平板共 6 组通过。按钮无障碍名称及确认提示均包含两项时间。验证平台切换清除待确认状态、取消返回、逐行撤销及另一行仍可操作。

## 2026-12-16 Android 同名设备登录时间

同名设备的列表和退出确认框同时显示上次活动和登录时间，使用系统日期及时间格式。名称唯一时只显示上次活动。两台同名远端设备的上次活动完全相同，登录时间不同。用系统无障碍节点选择第一台并取消，选择第二台确认，模拟服务只接受目标 ID 的一次 DELETE。重新载入后仅保留一台同名远端设备，登录凭据未变。

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only` 在 Android 15 手机和 Android 14 平板模拟器通过。核对本机行保护、关闭确认框、401 和 409 处理、离线退出及登录焦点。Release APK SHA-256 为 `7ddc2c30ef8231a818061790cbe9b7bb851457831c2800b0300e09b628356f5a`。未访问真实 WorkOS。

## 2026-12-16 移动原型同名设备确认

登录示例账户后，在已登录设备页展示本机和两台上次活动时间不同的 macOS。按钮无障碍名称、确认提示均带目标时间。选择后默认聚焦取消，取消后回到原设备，确认后聚焦该行的状态。切换平台清空未完成的确认操作。

隔离 Chrome 实测 iOS 和 Android 各 360 辅助字号、430 手机、1024 平板，6 组均通过。核对切换平台再返回不会残留确认、两项独立取消与确认、第一项撤销后第二项仍可操作，并复验离线恢复和会话失效。原型使用示例时间。

## 2026-12-16 iOS 撤销同名设备

撤销按钮的无障碍值与确认框复用列表的上次活动时间，身份变化时清空待确认设备。`python3 -B native/tests/verify_apple_workos.py --session-recovery --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 通过。回环服务模拟 iPad 恢复成功，日文界面列出本机和两台同名远端设备。核对本机无撤销按钮、两个远端按钮的无障碍时间不同、弹窗时间与选中项相同。取消后仍有两台，确认后仅向目标 ID 发送一次 DELETE，列表保留另一台及其原时间。

iPhone SE 英文界面覆盖持续不可用。两台模拟器另核对退出、重启和本地原书 SHA-256。未连接真实 WorkOS，未验证实体设备 VoiceOver 播报。

## 2026-12-16 Android 已登录设备与退出确认

Android 的设备列表与退出确认框使用系统日期和时间偏好显示上次活动，提供中英日文案。本机行不可操作，关闭账户面板同步关闭设备弹窗，选择和确认时再次检查会话、面板及操作状态。

`python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only` 在 Android 15 手机与 Android 14 平板模拟器通过，Release APK SHA-256 为 `cf9a9314096dc6ccc9dcfd23430cb74182c17f286900d4bc2ba0be324d52371f`。模拟接口提供不同时间。实际点按本机后仍能选择另一台，核对列表和确认框时间。确认前关闭面板、重新打开再取消均未撤销设备，确认后仅删除目标。401 清除本机会话，409 凭据保护、离线退出、重新打开授权页及无障碍焦点回归通过。未调用真实 WorkOS。

## 2026-12-16 移动原型离线恢复和会话失效

在 iOS 或 Android 原型中进入设置的云同步页，完成示例登录后展开「模拟登录异常」。模拟离线重启时隐藏账号、同步及原书操作，取消待确认的传输，可选择重试恢复登录或退出。重试成功后焦点回到立即同步。模拟会话失效后清除示例会话并聚焦登录入口。

首轮 Chrome 在 360 CSS 像素视口测得容器宽 340、内容宽 342，修正移动外框的边线计宽。隔离 Chrome 复测 360 辅助字号、430 标准字号手机和 1024 标准字号平板，两个平台共 6 组通过。覆盖返回与重开、示例登录、同步、待确认时离线、跨平台状态隔离、恢复、会话失效、重新登录及离线退出。核对焦点、外框无横向溢出，以及异常入口 iOS 至少 44、Android 至少 48 CSS 像素高。本轮仅验证交互原型，未请求真实 WorkOS 服务。

## 2026-12-16 Android 阅读数据导出范围

中英日对话框说明文件包含私人笔记与书签位置，不含原书和单独设置的书签名称。手机模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --epub-system-exchange-only`，首轮安装后 ADB 连接关闭。仅对此错误在同一模拟器上重连一次，仍检查 UID。单独模拟重连成功、权限拒绝和非 root 三项结果符合预期。实际复跑无需重试，检查原生提示、导入取消、错误文件拒绝、重复合并、冷启动、位置与书签和 Windows v1 导出均通过。Release APK SHA-256 为 `50caff9bf6b14fcc8be390cb039a667ec310f240efbf94dd7d307338c091e63b`。

## 2026-12-16 iOS 阅读数据导出范围

中英日界面说明 JSON 会包含私人笔记、保留书签位置，不含原书和独立书签名称。Windows v1 的书签行只包含 ID、书籍 ID、位置和创建时间，未改变文件协议。三份资源通过 plutil。iPhone 16 Pro 模拟器运行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --epub-exchange-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 通过。中文原生界面进入交换页时核对私人笔记与书签名称提示，取消导入、重复合并、重开和导出均通过。可执行文件 SHA-256 为 `ed97e4c9d2c8a44164ecc1135b69ee5043f605512d870570c0fb0b295d547bc0`。

## 2026-12-16 Android 15 平板系统交换与冲突合并

`python3 -B native/tests/verify_android_multilingual.py --device tablet35 --epub-system-exchange-only` 在 API 35 ARM64 平板模拟器退出码为 0。Release APK SHA-256 为 `db941acc7c7cb6fd459c5a5f24129a5387ed2dc4f9b5644c44dc5d6cd89540c8`，与手机验收一致。

系统文件入口导入 iOS 数据，首次合并定位到页索引 7、偏移 339。纯文本预览取消、截断文件及超过 64 MiB 的文件拒绝、二进制类型重复合并均通过。Windows v1 导出保留本机位置、书签与连续滚动布局，强停重开和相反布局导入后仍保持该布局。冲突预览显示无法定位 0 条、跳过 1 条，取消后书签无笔记。首次合并和后续不同内容的合并均仅保留 First harbor note 与原书签。三次操作后逐次核对 SQLite 中的阅读记录和书签、原书 SHA-256。启动阶段 UiTestAutomationBridge 曾返回空根节点，随后正常读取界面并完成全部检查。

## 2026-12-16 iPhone 与 iPad 合并冲突笔记及重启

`python3 -B native/tests/verify_apple_multilingual.py --device both --epub-exchange-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 模拟器均通过。两端可执行文件 SHA-256 为 `0ba16ecf91f49ca655a18be1a252c38030d7a1f8236ec517fdbfb1839bd94a24`，原书导入哈希一致。

首轮两端点击文件图标后仍停在选择器，改用文件名和单元格并确认条目消失。随后 iPhone 书库比对发现测试误用 Android 的偏移 0。核对原书第二章末尾 English closing marker. 和同一原书的分享导入用例后，两项测试共用 Apple 渲染位置（章索引 1，UTF-16 偏移 4124）。

复跑从系统文件选择器取消冲突导入，导出未含取消的笔记。此后两次导入不同的冲突文件，每次均核对匹配 1 本、无法定位 0 条、跳过 1 条，确认合并后重启。最终读取 library.json，只有一条书签，定位准确，仍保留第一次导入的 First harbor note。滑动、重开、单页切换与 Windows v1 连续滚动布局导出通过。

## 2026-12-16 iOS 同位置页笔记导入实测

`python3 -B native/tests/verify_apple_multilingual.py --device iphone --epub-exchange-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 在 iPhone 16 Pro 模拟器通过。可执行文件 SHA-256 为 `ea0a7ee659f5bba0699a5aa64e6753612df1f5d8e400b6e0dbbdb805179209be`。前两轮系统文件选择器未关闭，测试增加对可用“打开”按钮的处理并确认文件条目消失。复跑验证原书哈希、匹配 1 本、无法定位 0 条、跳过 1 条和本机笔记保护提示。取消后继续导入布局、重启并导出，Windows v1 文件保留连续滚动且不含两条取消的笔记。滑动、重开与单页布局通过。此轮没有在 iOS 界面确认合并冲突笔记。

## 2026-12-16 Android 同位置页笔记导入实测

`python3 -B native/tests/verify_android_multilingual.py --device phone --epub-system-exchange-only` 在手机模拟器通过。Release APK SHA-256 为 `db941acc7c7cb6fd459c5a5f24129a5387ed2dc4f9b5644c44dc5d6cd89540c8`。通过系统文件选择器导入两种 JSON 写法指向同一 EPUB 位置的不同笔记，预览显示无法定位 0 条、跳过 1 条。首轮跨阅读器重开比较含最近打开时间的记录失败，改为重开后先核对页码、偏移和书签，再以预览前的完整记录作比较。复跑确认取消未写入笔记，合并仅保留第一条，另一个文件未覆盖本机笔记。三次均核对 SQLite 和原书 SHA-256。

## 2026-12-16 移动端跨页 TXT 交换与同位置笔记

iOS 导入预览将文件内同一位置的页笔记冲突与无法定位分开计数。不同 JSON 表示指向同一个 TXT 偏移时，相同笔记合并，不同笔记保留第一条并计一次冲突。已有本机笔记优先。中英日资源通过 plutil 校验。

- iPhone 16 Pro、iOS 18.1 常规 MobileExchangeTests 通过 25 项，缺 Android 跨页输入跳过 1 项。隔离模拟器另两次安装发生系统安装资源错误，未进入断言。
- 按 README 的跨页 TXT 方法从 Android 15 Pixel 6 模拟器导出，使用 `SEAREADER_ANDROID_EXCHANGE_DIR` 将原书和 JSON 放入临时 XCTest 包。在 iPhone 16 Pro、iOS 26.4 隔离模拟器上复跑 MobileExchangeTests，26 项全部通过。高亮起点 1296，两条私人笔记偏移 1288、1312，书签 1 个。
- Android 读回 iOS 导出，清空测试书原有标注后重复导入两次。保留跨页高亮的两个片段和一条标注、两条页笔记及一个书签。Android 导出和读回均使用 Release APK SHA-256 `db941acc7c7cb6fd459c5a5f24129a5387ed2dc4f9b5644c44dc5d6cd89540c8`。输入缺失时临时工程入口报错退出，样本和模拟器均随运行回收。

Android 原先会静默忽略不同位置字符串解析到同一处的第二条不同笔记。现在导入预览单独说明文件内笔记冲突和跳过数。Pixel 6 Android 15 模拟器使用同一 APK 运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --reader-bookmark-controls-only` 通过。TXT、EPUB 变更位置 JSON 的空格，PDF 使用带前导零的页码，分别覆盖有书签和无书签、笔记相同和不同共 12 种组合。核对第一条内容和书签状态不变、无法定位数不增加、相同内容冲突数为零、不同内容冲突数为一。两端本轮验证导入计划，未逐语言截屏核对弹窗。

## 2026-12-16 本地删除私人笔记，另一台设备同时修改书签名

使用带独立私人笔记的云端书签。本地仅删除笔记，模拟另一端在下次同步之前修改同一书签名。同步后新名称保留，私人笔记为空，没有新增冲突。使用改名前的记录移除书签时，存储层拒绝过期操作。重新写入私人笔记并同步，书签名称和位置不变。两次同步均未产生额外的书签上传或删除。

- iPhone 16 Pro、iOS 18.1 模拟器运行 `native/ios/check.sh -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.1' -only-testing:SeaReaderTests/MobileCloudSyncTests`，28 项通过。使用 TXT 偏移 32，重新加载书库核对标注 ID、名称及偏移 40 的另一条笔记。
- Android 15 Pixel 6 模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-account-switch-only` 通过。Release APK SHA-256 为 `23eedbcfede9e6d22028ad3ea178432e3bcb0aa50145f4f1281ca6c393d6aa42`。核对 TXT 偏移 17 的完整记录及模拟服务写入次数，随后通过原生冲突界面选择删除云端书签，私人笔记仍保留。

两端均使用隔离书库与模拟服务。此次未修改真实账户数据，未在两台实体设备间联调。

## 2026-12-16 Android 分开删除页笔记与书签

原先「全部标注」和「笔记」的删除操作直接删除整个页标注，连带移除同一位置的书签。现与 iOS 对齐，「全部标注」中分别提供「删除笔记」与「移除书签」，各分类只显示对应操作。删除前在数据库事务中核对当前记录与用户看到的版本，记录已变化时拒绝操作并提示重新打开。新增中、英、日文案。

Android 15 Pixel 6 和 Pixel Tablet 模拟器分别运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --reader-bookmark-controls-only` 和 `--device tablet35 --reader-bookmark-controls-only`，同一 Release APK SHA-256 为 `23eedbcfede9e6d22028ad3ea178432e3bcb0aa50145f4f1281ca6c393d6aa42`。两端 TXT、EPUB、PDF 共六组均通过。

- 实际从「全部标注」和「笔记」删除笔记，逐字段检查书签仍在。TXT 含模拟云端归属及繁体中文、阿拉伯文标签。
- 从「书签」移除书签，确认私人笔记、位置和槽位保持。检查两个筛选菜单没有另一种删除操作。
- 直接以旧记录调用存储接口，两种删除均被拒绝。另复跑移除书签后的冷启动笔记搜索与跳转。未进行真实云端删除。

## 2026-12-16 Android 移除书签后冷启动搜索笔记

运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --reader-bookmark-controls-only` 和 `--device tablet35 --reader-bookmark-controls-only`。Android 15 模拟器，Release APK SHA-256 为 `6fef50c77a6d750ae1fe04765b64e0feb03fc1b88d1b69c88e0922093563a591`。六组均通过，以下为本次保存与重新定位的源页索引（从 0 起）和偏移量。

| 设备 | TXT | EPUB | PDF |
| --- | --- | --- | --- |
| Pixel 6 | 0，518 | 0，582 | 第 2 页 |
| Pixel Tablet | 0，1045 | 1，575 | 第 2 页 |

每组在阅读器第 2 页用快捷键添加书签，通过本地书库接口写入测试笔记，再用快捷键移除书签。结束阅读活动后强制停止应用，另启测试进程核对笔记、书签状态和续读位置。回到第 1 页，打开原生标注面板，先查无匹配词，再搜 `cold note`，点中结果并跳到第 2 页。重启前后原书 SHA-256、源页、偏移和槽位均一致。每份样书独立生成，随隔离模拟器回收。本项覆盖正常关闭后的冷启动，未模拟写入中断电。

## iOS 移除书签后冷启动搜索笔记

运行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --bookmark-previews-only`，平板改为 `--device ipad`。iOS 18.1 模拟器，Release 应用，四组均通过。

| 设备 | Scroll Ledger.txt 页数（18 → 30） | scroll-harbor.epub 页数（18 → 30） | 可执行文件 SHA-256 |
| --- | --- | --- | --- |
| iPhone 16 Pro | 17 → 25 | 12 → 17 | `aaecf4c760cb54e08437f902770c7c98ee4dc19118b90bdcd7b7f1bbd95ba087` |
| iPad Pro 11 英寸 M4 | 11 → 15 | 8 → 11 | `78b34747ab8d66f1eb67e97fba460f314599ffbea1186f1345a75ae656411da8` |

在同页第二个书签保存笔记，模拟写入失败并重试，另在下一页保存一条同前缀笔记。移除第二个书签后关闭两本书、终止并重新启动应用。书签筛选仅保留第一项，笔记筛选有两项。翻页后搜索笔记，按原 ID 选中并返回，核对阅读进度及编辑器内容。重新添加书签后从磁盘核对两条书签 ID、原文偏移 8、独立笔记及原书字节。此轮没有发现需要修改原生存储逻辑的问题。

## 移动原型的书签、摘录搜索与返回

Chrome 中打开四端原型，iOS 和 Android 分别选择手机 320 × 568、平板 820 × 1024，标准字号和辅助字号共八组通过。打开《潮汐手记》第 2 页，用 iOS ⌘D 或 Android Ctrl+D 添加书签，加 Shift 打开书签列表，再按一次关闭。核对添加反馈、打开面板后清除反馈、编辑笔记时不拦截组合键。

在同页录入 `Harbor <Memo>`，全部标注只显示一项。用 `harbor` 和摘录中的「石碑」均命中，未命中时显示空结果。移除书签后书签列表为空，笔记仍可见。第 3 页通过笔记跳到第 2 页，点「返回原位」回到第 3 页。面板无横向溢出。另复跑下方八组账户原型测试通过。原型使用内存示例数据，未验证原生持久化。

## iOS 账户页的 VoiceOver 焦点

登录和恢复状态切换时，账户页向 VoiceOver 请求聚焦对应操作。等待浏览器启动时可取消，已有授权网址时可重开，取消后返回登录入口，登录成功后转至立即同步。保留设备凭据时优先重试恢复，凭据已被拒绝时提供退出操作。Safari 在前台期间延后请求，回到应用时重新核对当前状态。

- iPhone 16 Pro 18.1 模拟器运行 `native/ios/check.sh -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.1' -only-testing:SeaReaderTests/MobileCloudSyncTests`，28 项通过。测试从模拟授权、取消、恢复成功和失败等状态核对六种目标选择。
- `python3 -B native/tests/verify_apple_workos.py --session-recovery` 通过。iPhone SE 第三代模拟器覆盖持续不可用，iPad Pro 11 英寸 M4 模拟器覆盖重试恢复。两端通过原生账户页退出、重启并核对原书 SHA-256。使用回环服务，未发起真实注册。
- 以上只验证状态对应的目标和原生操作流程。VoiceOver 实际落点、播报顺序及 Safari 返回时机待真机验收。

## Android 账户页的读屏焦点

Android 15 Pixel 6 与 Pixel Tablet 模拟器分别运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-offline-sign-out-only` 和 `--device tablet35 --cloud-offline-sign-out-only`。两次 Release APK SHA-256 均为 `6fef50c77a6d750ae1fe04765b64e0feb03fc1b88d1b69c88e0922093563a591`。

原生账户面板重建控件时保留已聚焦的操作。通过 UiAutomation 启用触摸探索并检查系统无障碍节点。聚焦取消并执行后，焦点回到 WorkOS 登录入口。在授权兑换期间请求重开，重开暂时禁用，焦点移到可用的取消按钮。模拟授权成功并保存设备会话后，焦点移到立即同步。两端均通过，另测离线退出、撤销和过期凭据。手机通过后增加独立焦点结果标记和无响应事件检查，平板复跑包含这两项。测试使用模拟服务，实体设备 TalkBack 播报待验。

## 移动原型的 WorkOS 返回与重开

在 Chrome 中打开 `SeaReader-四端原型.html`，分别选择 iOS、Android，手机视口 320 × 568、平板视口 820 × 1024，各测标准字号与辅助字号。八组均验证设备和字号选择生效，登录演示弹窗未横向溢出。点「返回 SeaReader」后焦点回到「重新打开登录网页」，重开再按 Escape 仍可继续。取消后焦点回到登录入口，无同步按钮。重新开始并模拟授权完成后，焦点落在「立即同步」，执行同步显示示例结果，退出后回到登录入口。仅验证原型交互，未连接认证服务。

## 2026-12-15 平板 WorkOS 浏览器重开与取消

iOS 修订 `c054f526` 限制同一时间只能发起一次重开。iPhone 16 Pro 18.1 模拟器用 `native/ios/check.sh -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.1' -only-testing:SeaReaderTests/MobileCloudSyncTests` 通过 28 项。模拟浏览器回调延迟，核对重复点击只请求一次，失败后使用原 URL 重试，取消后的延迟失败不再修改状态。测试增加等待上限后单独复跑该项通过。

iPad Pro 11 英寸 M4、iOS 18.1 模拟器运行 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --cloud-browser-only --maximum-text-size`，修订前后两次通过。修订后 Release 可执行文件 SHA-256 为 `8107b6175f58983b205e9f7f7122b9d152f6bfe65c9b11232ba4e9938bfc7e7f`。最大辅助字号下检查英文同步说明，经原生按钮打开 Safari 托管表单，返回应用后重开，再取消。登录按钮恢复可用、说明仍在，未出现立即同步操作。未提交账号。

Android 15 Pixel Tablet 隔离模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --cloud-browser-only`。第一轮系统界面无响应，第二轮点设置后仍停在首页。接入完整安装与桌面、字体服务稳定检查后，第三轮在并行运行 iPad 模拟器时出现 SeaReader 启动焦点事件超时（5263 ms）。第四轮独立运行通过。相同 Release APK SHA-256 为 `875a3eba3c4583d48fd07525536509308ddff626dc14c85ac26aed858790d8b1`。禁用 Chrome 后仍可重开，恢复 Chrome 后两次检查 AuthKit 域名及邮箱登录按钮，通过取消返回可用的登录入口，登录前后均核对原书传输说明。未提交账号。启动检查单测 4 项通过。并行负载下的启动无响应原因未确定，独立运行通过不能证明已消除该风险。

**平板并行复验与无响应诊断。** Android 托管登录验收在通过前读取系统事件缓冲区，发现 SeaReader 的 am_anr 事件就失败，即使界面已恢复。失败时尝试从系统最近一次无响应报告中提取 SeaReader 主线程，其他进程的堆栈不写入测试输出。运行 `scripts/with-scratch.sh python3 -B native/tests/test_android_launcher.py`，6 项通过，含模拟事件与多进程堆栈筛选。

- iPad 同时运行 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --cloud-account-only --maximum-text-size`。iOS 18.1、iPad Pro 11 英寸 M4 的英文、简体中文、日文原生账户页均通过，Release 可执行文件 SHA-256 为 `6d8f6410096bd149e17c5263f5569acce3fa6d0c0385d6e61415de6ed5c65772`。
- 同时运行上述 Android 平板命令，启动前遇到系统界面无响应，恢复后成功进入账户页并验证浏览器不可用时保留授权，随后 Chrome 无响应，托管表单检查失败。主机一分钟平均负载一度超过 400。未取得上次 SeaReader 焦点超时的主线程堆栈，原因仍待定位。
- 独立复跑同一 Android 命令，APK 摘要与上文相同，Chrome 两次显示表单，取消后恢复登录入口，事件检查通过。未提交账号。此结果只覆盖该次运行及保留在设备事件缓冲区的记录。

## 2026-12-15 移动端登录前的同步说明

iOS 和 Android 原型在 375 × 667 的 Chrome 视口进入设置和账户页，在首次进入及取消模拟登录后核对同步说明与原书传输提示，均无横向溢出。

Android 15 Pixel 6 模拟器运行 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-offline-sign-out-only` 通过。Release APK SHA-256 为 `875a3eba3c4583d48fd07525536509308ddff626dc14c85ac26aed858790d8b1`。原生面板在离线退出时恢复登录按钮及同步范围说明，设备凭据在远程请求前清除。另测恢复、撤销、登录页重开和取消。此组使用测试会话，未发起真实注册。

iPhone SE 第三代模拟器 iOS 18.1 运行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --cloud-account-only --maximum-text-size`。第一轮英文设置页在最大辅助字号下未滚动到首屏外的账户入口，测试失败。改为实际滚动并核对可触达性，英文、简体中文、日文三轮均通过。验证了账户页标题、WorkOS 按钮文案及可用性、包含 TXT／EPUB／PDF 和原书说明的本地化文本、无原生登录输入框。Release 可执行文件 SHA-256 为 `f44445c90dd38e68ab90496fc7d7ec68df02cacee75f31cf0669cc0e746a1f30`。此项未打开托管表单。

## 2026-12-15 iPad 阅读器书签快捷键

运行 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --hardware-keyboard-only`。iPad Pro 11 英寸 M4 模拟器，iOS 18.1，Release 可执行文件 SHA-256 为 `c4714d8aac33436dafe673420d303a22fffc72dcda869e9fc4a17fac1bc87910`，导入样书与源文件摘要一致。

首轮隐藏按钮未打开面板，改用 UIKit 键盘命令后 XCTest 通过。⌘D 添加书签，⇧⌘D 打开面板并核对移除按钮。保存页笔记 HarborMemo 后用 ⌘D 移除书签，再次打开面板核对添加按钮和原笔记。两次关闭面板后进度均未变。⌘F 查找、点按下一页和上一页、再次查找均通过。按键由 XCTest 注入，实体键盘待验。

**同日复验。** 对齐 Android 书签列表的快捷键关闭操作。首轮 SwiftUI 工具栏快捷键未能关闭面板。改用面板独立的 UIKit 响应器，与「完成」共用保存草稿和退出逻辑。上述命令复跑通过，Release 可执行文件 SHA-256 为 `682506726e0de2f0c86c366a79c242edc18960a13865fc7663b48d85146e6074`。第一次点「完成」，第二次在书签筛选下按 ⇧⌘D，均核对按钮消失和进度保持，再验证查找、前后翻页和再次查找。

同一机型及系统运行 `native/ios/check.sh -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M4),OS=18.1' -only-testing:SeaReaderTests/MobileLayoutTests` 通过。可选文字、PDF、竖排 EPUB、固定版 EPUB、漫画五个视图均用 UIKit 命令分派测试，另测禁用书签后保留查找，以及面板仅接收关闭命令和卸载。五种视图的命令分派结果不代表逐格式实体键盘验收。

## 防止迁移遗漏

1. **按完整任务核对。** 从入口追踪到解析、存储、失败、取消和重启。只看到下载按钮或队列样式，还要验证真实网络请求、入库和返回。
2. **按子项核对。** 例如 EPUB 分别记录竖排、阅读方向、固定版式、原书页码、脚注和跨章退回。可从 [Windows 测试入口](native/tests/Test-PortablePackage.ps1)定位样本。
3. **按设备留证。** 每个平台绑定实际构建和提交。共享代码的 iPhone 与 iPad 分别验证，Android 手机与平板分别留证。设计稿只说明预期，需附原生截图或操作记录。现有清单不推断其它工作区的完成程度。

逐字节相同的验收截图共用一个文件，各测试步骤、设备和验收结果分别记录。

## 功能清单

macOS 列对应 2026-12-03 本机安装的 0.1.5（10）。[本轮续读和阅读交互实测](native/macos/验收/0.1.5/对照与实测.md)更新相应子项，其余沿用[上版逐项结果、截图与未通过条件](native/macos/验收/0.1.4/对照与实测.md)按子项记录。父项中仍有未验条件时保留「部分」。

每端状态独立填。**待核对**表示尚无当前构建及测试证据。验收期拆分更细的子项时，保留父编号，在同一份清单补子编号。

| 编号 | 功能与最低验收条件 | macOS | iOS | iPadOS | Android |
| --- | --- | --- | --- | --- | --- |
| VIS-01 | 三套书库外观及跟随系统、首页层次、封面、滚动和窄窗适配。按同一数据逐套对照原稿和实机。 | 部分 | 部分 | 部分 | 部分 |
| VIS-02 | 阅读器跟随书库及独立纸色、双页书脊、工具显隐和可操作页章进度。 | 部分 | 部分 | 部分 | 部分 |
| LIB-01 | 文件选择、批量导入、元数据及格式识别；重导同书不重复计入。按平台测试拖放或系统分享。 | 部分 | 部分 | 部分 | 部分 |
| LIB-02 | 全部书籍、系列、想读、已读完和收藏；验证搜索、筛选、排序、封面／列表、收藏增删及返回定位。 | 部分 | 部分 | 部分 | 部分 |
| LIB-03 | 继续阅读、阅读进度、重读次数与本轮进度。每日目标、年度已读和目标调整见 [Apple 七天与历史记录](#apple-local-reading-goals-dec14) 和 [Android 七天与历史记录](#android-goals-history-dec14)。 | 部分 | 部分 | 部分 | 部分 |
| LIB-04 | 导入或下载入库后按实际入库时间置前并显示「今日上架」；满 24 小时自动取消两者。 | 通过 | [通过（模拟器）](#apple-arrival-dec15) | [通过（模拟器）](#apple-arrival-dec15) | [通过（模拟器）](#android-arrival-dec15) |
| SRC-01 | RSS / OPDS 订阅及目录；RSS 缺下载链接的处理、无书名时使用文件名；返回后保留来源及列表位置。 | 部分 | 部分 | 部分 | 部分 |
| SRC-02 | 下载排队、失败、取消、重试、清理、网络偏好；临时预览与正式入库分别验证。 | 部分 | 部分 | 部分 | 部分 |
| FMT-01 | 大 TXT 快速显示、常见文本编码与自动目录；首屏出现和后台分页分别记录。 | 部分 | 部分 | 部分 | 部分 |
| FMT-02 | EPUB 横排、竖排及阅读方向、固定版式、原书页码；验证跨章、链接、脚注和原文定位。 | 部分 | 部分 | 部分 | 部分 |
| FMT-03 | PDF 原稿页、适合页幅、缩放及连续滚动；文字 PDF 选字和搜索，扫描 PDF OCR 后保存与搜索。 | 部分 | 部分 | 部分 | 部分 |
| FMT-04 | 分别用 FB2／ZIP、HTML、DOCX、ODT、CBZ 和无 DRM 的 MOBI、AZW／PRC、AZW3、AZW4 样本验收，还要检查不支持文件的可读错误。 | 部分 | 部分 | 部分 | 部分 |
| RD-01 | 单双页和连续滚动、页码及章进度、页缘或手势翻页；跨章往返内容无重复、无遗漏。 | 部分 | 部分 | 部分 | 部分 |
| RD-02 | 从目录、缩略图、进度、页码及搜索结果跳转并返回；重新打开、改字号、旋转或改变窗口，续读锚点保持。 | 部分 | 部分 | 部分 | 部分 |
| RD-03 | 默认收起阅读工具，唤出时正文不位移；测试排版、主题、实时缩放比例及连续手势。宽屏验证固定目录。 | 部分 | 部分 | 部分 | 部分 |
| RD-04 | 选字复制、书签、高亮、笔记、定位原文、OCR 和按需下载翻译模型；验证断网可用范围。 | 部分 | 部分 | 部分 | 部分 |
| SYS-01 | 中英日静态和动态文案、错误消息、键盘或触屏焦点、系统读屏。桌面测试全屏进出和窗口管理；移动端测试系统返回及平板分屏。 | 部分 | 部分 | 部分 | 部分。[TalkBack 英文播报及触摸](#android-talkback-english-audio) · [阿拉伯文正文播报](#android-talkback-arabic-audio) · [固定 SVG 正文播报](#android-fixed-svg-talkback-audio) |
| SYS-02 | 设置持久化；阅读数据可导出和恢复，失败可提示且保护已有数据；重启后恢复书库与阅读位置。 | 部分 | 部分 | 部分 | 部分 |

### 四端十二份多语言样书验收汇总（更新于 2026-12-17）

四端实际运行原生阅读器，使用同一脚本生成简体中文、英语、韩文、繁体中文、日文和阿拉伯文各一份 TXT 和一份 EPUB。繁体中文旧编码用 Big5 TXT 验证，同语种 EPUB 内文为 UTF-8。日文 TXT 验证横排，日文 EPUB 验证右起竖排、注音及直排数字。阿拉伯文样书包含从右往左的正文、拉丁字母和数字，EPUB 另声明右起翻页方向。[样书生成脚本](native/tests/FormatFeed/multilingual_fixtures.py)

| 平台与实际环境 | 十二份样书结果 | 构建及证据 |
| --- | --- | --- |
| Windows Server 2025 x64 托管原生桌面 | 12／12。核对开篇、第二章、末段和重开续读，另通过 Big5 编码恢复、日文竖排双向翻页、阿拉伯文 RTL 及两组本地数字跳页。 | `c7c9e6ea` Release 便携包。[最新 Windows 回归](#windows-dec15-current-multilingual) |
| macOS 26.4.1 Apple Silicon 本机窗口 | 12／12。经系统入口导入，核对原件哈希、正文、正反翻页、第二章及末段。移除导入副本后，从原生书库冷重开恢复末页。 | `6d3a6efd` arm64 Release。[最新 macOS 回归](#macos-dec15-multilingual) · [排版方向复验](#macos-dec14-direction) · [此前 Universal 打包实测](#macos-final-package-multilingual) |
| iOS 18.1 iPhone 16 Pro 原生 Release 模拟器 | 12／12。导入时校验哈希，验证章节、末段及冷启动续读，另验两种高亮与筛选后的混合导入。 | 合并目录与复制摘录 `01348311…`。[最新 iPhone 回归](#iphone-dec15-multilingual) |
| iOS 26.4 iPhone 16 Pro 原生 Release 模拟器 | 12／12。逐本核对系统文件交接、入库哈希、章节跳转、末段和冷启动续读。 | 实测 Release `df5d2407…`。[云端书架改动后复验](#iphone26-cloud-shelf-multilingual) · [此前 26.4 回归](#iphone26-dec13-complete-multilingual) · [18.1 实测](#apple-18-1-current-full-regression) |
| iPadOS 26.4 iPad Pro 11 英寸 M4 原生 Release 模拟器 | 双页阅读 12／12，核对入库哈希、章节、末段及冷启动续读。在最大辅助字号下通过系统分屏 4／4。 | 实测 Release `df5d2407…`。[云端书架改动后复验](#ipad26-cloud-shelf-multilingual) · [此前 26.4 回归](#ipad26-dec14-complete-multilingual) · [此前最大辅助字号多语言回归](#ipad-current-dec13-multilingual) · [26.4 分屏实测](#ipad-current-split-dec13-language) · [18.1 实测](#apple-18-1-current-full-regression) · [18.1 最大辅助字号翻页](#ipad18-dec14-direction) |
| Android 15 Pixel 6／Pixel Tablet 原生 Release 模拟器 | [f488c7d2 的 Pixel 6 回归](#android-f488-multilingual) 通过 12／12、旧编码 5／5 和六份 EPUB 语种。[7db58b76 回归](#android-7db5-multilingual)结果相同。此前横排段内语种专项通过。实测 AAB 在 16 KB 环境通过覆盖安装及十二份样书冷启动。实测 APK 在 Android 15 平板通过系统分屏 4／4。 | [实测 APK](#android-dec14-current-phone-and-tablet-multilingual) · [实测 AAB 覆盖安装](#android16kb-accessible-links-upgrade-dec14) · [实测 AAB 冷启动](#android16kb-accessible-links-cold-dec14) · [平板系统分屏](#android-tablet-split-accessible-epub-dec14) |
| Android 8.0 Pixel 2 原生 Release 模拟器 | 实测 APK 完整多语言 12／12、旧编码 5／5，日文竖排英文引文独立节点通过。此前候选冷启动 12／12。12 月 17 日候选覆盖安装续读、书签和笔记各 3／3。 | [当前升级](#api26-upload-recovery-upgrade) · [此前升级](#api26-upgrade-dec16) · [实测 APK](#android-api26-accessible-epub-links-dec14) · [此前最低系统复验](#android-epub-reading-language-api26) · [此前候选](#android-workos-current-api26) · [回退候选](#android-current-api26-full-multilingual) · [覆盖安装](#android-fragment-upgrade) · [选区验收](#android-fragment-selection) |
| Android 14 Pixel Tablet 原生 Release 模拟器 | f488c7d2 通过 12／12、旧编码 5／5、六份 EPUB 语种和 RTL 固定版旋转。 | [f488c7d2 平板回归](#android-f488-multilingual) · [7db58b76 平板回归](#android-7db5-multilingual) · [964e3e68 实测](#android-964e-multilingual) · [此前平板回归](#android-tablet-dec15-multilingual) · [此前 APK](#android-dec14-current-phone-and-tablet-multilingual) · [此前片段定位实测](#android-tablet-fragment-return) |

12 月 15 日分别复验了 Windows、macOS、iPhone 和 Android 平板的 12 本样书，共 48 次原生阅读。表中逐项列出实测环境和构建。下方[设备候选包](#mobile-sync-packages-dec14)的签名、版本和设备验收单独记录。

Windows 分别验证损坏 ZIP 失败退出和十二份样书正常通过，两种退出均清除了便携包解压目录、样书与测试数据。另一套完整冒烟连续两次在阅读器「更多」菜单的滚轮消息探针超时。[完整冒烟复跑](https://github.com/matthewdailytools/seareader/actions/runs/48306307060/job/148313567892)

Windows 阅读窗口现在用已初始化的 HWND 注册原生滚轮钩子，覆盖先创建窗口句柄、后显示界面的顺序。源码 `ab9c9351` 在 Windows Server 2025 两次实测通过原读窗 HWND 向「更多」菜单转发滚轮，菜单保持打开，书名、纸面与两侧原文位置保持。两轮完整冒烟均在独立的首页宽窗书架布局探针超时。包含修复的便携包 `d38ee8366af38871d5f739917b76cd2450dbbdd1b7afd74c39c6b15a89971b7c` 的十二份多语言样书和临时目录清理通过。[完整冒烟复跑](https://github.com/matthewdailytools/seareader/actions/runs/48309208249/job/148324311701) · [多语言通过记录](https://github.com/matthewdailytools/seareader/actions/runs/48310993768/job/148327798303)

Windows `53bcf79b` 的完整原生桌面冒烟通过。托管桌面在 100% DPI 下默认限制窗口跟踪宽度为 1044 px，测试通过真实 HWND 将首页设为 1280 DIP，测得书架宽 1008 DIP，三套外观和三列断言通过。两组宽屏续读场景都测得窗口 1280 DIP、续读列表 702 DIP。阅读首屏相关的 20 个探针均以 0 退出。便携包 SHA-256 为 `f3fe50cc766f93691ef621abadb9e75d388e47ccbda6a633f2784bb7fdd82d9b`。[Windows 完整冒烟通过记录](https://github.com/matthewdailytools/seareader/actions/runs/48327591538/job/148386852562)

Windows `0555d202` 的 PDF 交换专项导入 Android 实际导出的琥珀、薄荷、淡紫和下划线标注。每份重复导入后保留一条标注，打开原 PDF 后两处区域的绘制和命中均通过，再导出核对五个关键字段。第一轮把 PDF 与流式阅读验证合在同一进程时，断言通过后进程异常退出。分开运行后，PDF 四组与多语言十二份均通过，两组退出码为 0，临时目录清理通过。便携包 SHA-256 为 `c6c270f00a5c53aec771492881674640956f045802c3dbfa8a3a8402fc805d1e`。[首次联合运行](https://github.com/matthewdailytools/seareader/actions/runs/48347317815/job/148457886274) · [隔离复验](https://github.com/matthewdailytools/seareader/actions/runs/48348450268/job/148461987393)

Windows `3312b595` 在托管原生桌面从真实 Android 琥珀交换文件临时派生一份 `highlight: "none"`。同一文件导入两次保留一条笔记，两段原选区均可命中，渲染层仅绘制圆点笔记提示。原样回写书籍 ID、选区位置、引文、笔记和无高亮字段。原有四种样式和十二份多语言样书一并通过。便携包 SHA-256 为 `65b2ef68f2f357aa60dbfc6208db150019718bd0e222ab75fdaf8c9258763be8`，两轮临时目录已清理。[Windows 原生运行](https://github.com/matthewdailytools/seareader/actions/runs/48615403005/job/149398785761)

Windows 等价 PDF 选区专项使用同一真实 Android 原稿和两段选区，一份保留原始浮点坐标，另一份交换矩形次序、JSON 字段顺序并采用 Windows 的五位小数。旧生产版导入后实际留下两条。`7a085edd` 按物理页、引文和五位小数的矩形组识别同一选区，保留原位置、笔记和无高亮样式。空库首次导入和重导均保留邻近选区与另一物理页的不同笔记。原有四种着色样式、无高亮命中以及十二份多语言样书通过，发布便携包 SHA-256 为 `6e1179ef71b465127f9d13828fca97109a338c4a158cb5ea1e5c93a753dc2192`。运行结束后确认临时目录已清理。[旧版复现](https://github.com/matthewdailytools/seareader/actions/runs/48624895385/job/149432828315) · [修订验收](https://github.com/matthewdailytools/seareader/actions/runs/48625451820/job/149434806259)

<a id="apple-26-4-illustration-note-multilingual"></a>

### FMT-01／FMT-02 Apple 26.4 插图查看和 PDF 选区笔记候选的十二份样书（2026-12-11）

iPhone 16 Pro 26.4 隔离模拟器的 Release 可执行文件 SHA-256 为 `92793ee9adee2ab8bd65ca30cfa3f0e995a47490b5dfbcf76ad54fe4c6c9c27f`，与 `fea05632` 发布候选使用同一生产源码。实际通过系统文件入口导入 **12／12**，核对入库文件哈希。首件阿拉伯文 EPUB 的系统交接中断一次，由同一验收入口自动恢复。逐本完成第二章跳转及开篇、末段和冷启动原文 **12／12**。繁体 Big5 TXT 冷启动恢复第 16／16 页，日文竖排 EPUB 恢复第 16／16 页与原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 20／20、16／16 页。标准和最大辅助字号下的三套书库外观 **6／6**，TXT 薄荷绿和 EPUB 下划线 **2／2**。本机 XCTest 执行通过，夹具专用的六项按默认参数跳过。

iPad Pro 11 英寸 M4 的 iPadOS 26.4 独立 Release 构建基于 `589fca96`，与该候选的 Apple 生产源码一致，可执行文件 SHA-256 为 `affd35890a76ecfd2ce616d2276fa56302941f560e3d64d771783b623b9ea608`。经系统文件交接、逐本校验哈希和双页阅读 **12／12**，均核对前后翻页、第二章、末段和冷启动续读。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 分别恢复第 9–10／10、7–8／8、9–10／10 和 7–8／8 页。日文同时读回原书页标 23。书库外观 **6／6**，两项触屏标注均通过保存、冷重开、删除和再次重开。复跑入口为 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，命令以 0 退出。iPhone 的原生 XCTest 完成后受控取消了同一命令中重复的 iPad 引导，两个独立运行创建的设备、构建及日志均已清理。

macOS 从本轮源码在独立临时目录生成样书，arm64 和 Rosetta x86_64 各通过 162 项冒烟检查，确认两轮临时目录均已清除。[macOS 清理复验](native/macos/验收/0.1.5/对照与实测.md#复测)

2026-12-10 复验单次运行的中断清理。向管理临时目录的脚本发出 SIGINT，延迟清理的子进程成功完成关停工作。iOS 18.1 的独立 iPhone 16 Pro 模拟器也在脚本返回 130 前从 CoreSimulator 移除，单次临时目录同步清除。

2026-12-11 发现 CoreSimulator 删除设备后会留下主机端的独立设备日志。Apple 共用验收入口现按本次创建的设备 UUID 回收这些日志。实测三台独立 iOS 18.1 模拟器，分别正常退出（0）、主动失败（37）和向通用包装器发送 SIGTERM（143）。三轮均核对 CoreSimulator 注册、设备数据和对应主机日志已清除。

**实体设备与分发缺口。** 2026-12-14 复查未发现已连接的 iPhone、iPad 或 Android 实体设备，本机也没有有效的 Apple 代码签名身份。实体设备验收需使用正式签名候选包，记录系统版本、应用版本与构建号、安装来源及实测结果。移动端父项仍按本清单逐项跟踪。

| 待验条件 | 实体设备验收操作 |
| --- | --- |
| 正式签名安装与系统交接 | 在 iPhone、iPad 安装包含 App Group 配置的正式候选包，在 Android 安装正式签名的分发包。用系统文件入口或分享面板批量导入有效、改名重复及损坏附件，核对有效文件字节、去重、错误提示及续读。 |
| 触屏、读屏与大小变化 | 用日文竖排 EPUB、阿拉伯文 TXT／EPUB 和繁体 Big5 TXT 验证页缘与反向翻页、原文搜索、系统大字号、结束进程后续读。启用 VoiceOver／TalkBack 后切换系统深浅色和独立纸色，检查正文可读及焦点恢复。iPad 和 Android 平板进入及退出系统分屏，核对原文锚点。 |
| 平台网络能力 | Android 在 Wi-Fi 与蜂窝间切换时验证下载继续及仅 Wi-Fi 限制。Apple 在支持的实体设备上复验翻译模型下载、实际译文和断网缓存。 |
| WorkOS 与跨端同步 | 从签名后的 iPhone、iPad 与 Android 原生账户界面打开系统浏览器，完成同一内测账号的授权，回应用兑换各自设备会话。用 Windows 或 macOS 先同步一份测试原书、进度与书签。移动端下载并核对原书 SHA-256、正文位置和书签，再从移动端改写进度和书签，由桌面端读回。冷启动核对会话恢复及阅读位置。逐端退出并核对该设备会话撤销。记录授权和同步各阶段，复用[四端线上验收](#workos-public-all-four-native)的测试数据口径。 |

当前候选已有下列复测结果，可供签名后的实体设备逐项对照。

| 交接项目 | 已验证的操作 |
| --- | --- |
| 系统交接 | iPhone、iPad 和 Android 手机／平板均从各自系统分享面板两次交付同一批五个附件。损坏附件有文件名提示，改名副本去重，最终三份有效原件与输入一致。[iPhone 和 iPad](#apple-dec14-mixed-share-sheet) · [Android 手机和平板](#android-dec14-mixed-share-sheet) |
| 触屏和窗口变化 | iPadOS 18.1 最大辅助字号下双页翻页 7／7。Android 平板系统分屏 4／4，缩窄及恢复后保留正文锚点。[iPad 翻页](#ipad18-dec14-direction) · [Android 平板分屏](#android-tablet-split-accessible-epub-dec14) |
| 网络条件 | Android 手机和平板模拟器使用本机 HTTP 服务，蜂窝网络下受限下载等待，切到 Wi-Fi 后完成。[仅 Wi-Fi 下载](#android-dec14-wifi-download) |
| 注册登录与同步 | 同一真实 WorkOS 内测账号已在四个原生客户端完成授权、会话、原书和阅读数据核对。该次请求固定到测试 Worker 版本，默认内测入口的托管表单另有复验。[四端线上联调](#workos-public-all-four-native) · [默认内测入口](#workos-dec14-default-preview) · [本地授权复核](#workos-mobile-preview-recheck-dec14) · [iPhone 传给 iPad](#mobile-single-original-dec14) · [Android 位置冲突](#android-progress-review-dec14) · [Apple 位置冲突](#apple-progress-review-dec14) |

<a id="mobile-sync-packages-dec14"></a>
### 真机验收所用的本地候选包

2026-12-13 核对当时的四份候选归档及两份真机样书包。当前候选包和下表的 SHA-256 已于 2026-12-17 更新。Android APK 再次通过 16 KB ZIP 对齐。Apple 包包含[窄屏辅助字号工具图标修订](#apple-compact-shelf-tools)和[系列筛选位置修订](#apple-series-filtered-viewport-fix)，Android 包包含[重新打开 WorkOS 登录页的修订](#android-workos-reopen)。本机未枚举到 Apple 或 Android 实体设备，Apple 有效签名身份为零。

四份本地未签名候选包均为 0.1.0（1），路径相对于仓库根目录。两平台已纳入 WorkOS 和账号隔离。Apple 主应用及分享扩展的二十个归档文件逐一匹配，最低 iOS 为 18.0，支持 iPhone 和 iPad。Android APK 的 ZIP 对齐支持 16 KB，清单声明最低 API 26、目标 API 35。[Apple 构建与校验](#apple-reader-adjacent-find-matches) · [Android 构建与校验](#android-fixed-epub-direct-highlight-release)

当前 Apple 归档包含翻页控件禁用外观（`1c447a50`）、原书修复和恢复校验（`40b24edd`）、首页秒数与完成日期滚轮（`e63f9e97`）、阅读目标数字输入（`329a374f`）、重新开始本轮重读（`49079e9e`）、云端、预览和桌面恢复续读页数（`a812bea7`）、云端下载后显示两个操作（`34751d9f`）、连续滚动保留段内位置（`1e5c4394`）、旋转重排保留原文位置（`d0eecdea`）、查找列表行高变化后恢复选中位置（`c36a16fb`）、离线改名与重建冲突确认（`9fee2126`）、离线后一次同步接回重建书签（`20c15f3e`）、删除后重新添加书签（`a9d225d8`）、同位置书签名称合并（`a069faf6`）、书签名称编辑与清空（`ffc2bcce`）、同页书签原文位置提示（`4e66fae5`）、重复开头的 EPUB 书签独立同步（`88257ad9`）、固定版 EPUB 云端页码校验（`e9a793da`）、管理书架的删除失败恢复（`b7ac9ae6`）、书架名称草稿与重试修订（`50480812`）、书库搜索与返回修订（`99c21aa8`、`1e445fd7`）及原书传输失败提示（`a9a76124`），支持在首次同步前刷新云端书架并按需下载（`deedfe0d`），同时保留逐本传输、查看进度和书签、直接打开本机副本及阅读后回到账户页（`4f86e9f1`），以及[EPUB 段内语种修订](#apple-epub-inline-language)、[连续竖排章节语种修订](#apple-joined-vertical-chapter-languages)、[EPUB 正文语种修订](#apple-epub-reading-language)、[WorkOS 浏览器重试状态修订](#apple-workos-browser-reopen)、[最大辅助字号下的 iPad 精确跳页修订](#ipad-accessibility-precise-page-fix)，以及[窄屏辅助字号下的流式 EPUB 翻页修订](#apple-stable-accessibility-epub-footer)，以及 EPUB 选字精确匹配后直达术语释义、固定版 EPUB 同页云同步保留片段和视口、原稿页书签交换、Big5 HTTP 书源、选区翻译、相邻搜索命中、预览高亮恢复，以及同步状态恢复可读后的 WorkOS 登录重试。IPA 和应用 ZIP 的 20 个应用文件逐一匹配，两份 ZIP 结构均通过完整性校验。打包核对十种文档类型、三种界面语言，以及主应用和分享扩展的 arm64 iOS 18.0 设备目标。[同页云同步实测](#apple-cloud-fixed-epub-local-fragment) · [Big5 书源实测](#apple-catalog-http-big5) · [原稿页书签交换实测](#apple-fixed-epub-fragment-bookmark-exchange) · [选区翻译实测](#apple-fixed-epub-translation-selection) · [相邻命中实测](#apple-reader-adjacent-find-matches) · [下载预览实测](#apple-fixed-epub-preview-search-checkpoint) · [WorkOS 登录恢复](#apple-workos-local-storage-retry) · [本机退出实测](#apple-cloud-offline-signout) · [设备管理实测](#apple-cloud-signed-in-devices) · [大字号页脚实测](#apple-compact-reader-footer) · [书签冲突实测](#apple-cloud-bookmark-conflicts) · [键盘焦点实测](#ipad-reading-tools-full-keyboard-escape)

当前 Android APK 和 AAB 包含翻页控件禁用外观（`a213291d`）、原书修复和恢复校验（`8c3eb9c9`）、阅读目标分项保存与数字校验（`b8d31a79`）、重新开始本轮重读（`7c59acce`）、预览和桌面交换后的续读页数（`f8ecbb1d`）、阅读进度百分比同步（`16f953a7`）、云端书架阅读后旋转返回（`b103d503`）、系列卷册列表恢复（`57dcb5d1`）、旋转恢复查找记录（`2dc38740`）、PDF 重选及平移后重定位（`4b60630d`）、重选查找结果保留前进记录（`55c8e43f`）、离线改名与重建冲突确认（`865d9bd5`）、删除后重新添加书签（`7b35fc6e`）、同位置书签名称合并（`f2949568`）、书签名称编辑与清空（`a52cab5a`）、同页书签原文位置提示（`881f10ba`）、相似引文的双书签上传与旧 ID 保留（`0498e926`）、长引文定位、书签重命名和重复同步修复（`a569bf30`）、管理书架的滚动恢复与删除重试（`bb2059d3`）、书架名称错误提示修订（`50a85908`）、原书传输失败提示（`9df32414`）、云端书架的进度及书签列表、打开本机副本、直接传输原书和 TXT 章节分页修订（`aff73203`），以及 [EPUB 无障碍链接修订](#android-accessible-epub-links-dec14)、[竖排 EPUB 无障碍焦点修订](#android-vertical-epub-accessibility-focus)、[竖排 EPUB 段内语种修订](#android-vertical-epub-inline-language)、[横排 EPUB 段内语种修订](#android-epub-inline-language)、[EPUB 正文语种修订](#android-epub-reading-language)、[主题切换中的 TalkBack 正文焦点修订](#android-talkback-same-reader-window)、[WorkOS 浏览器启动失败后的授权重试](#android-workos-browser-failure-release)、旧版 MOBI 原书粗斜体和[自动目录标题样式修订](#android-kindle-generated-headings-release)。Release lint、APK 的 16 KB ZIP 对齐和两份归档完整性校验均通过。此前 WorkOS 浏览器修订候选 `0ff4c74ff4e3-6675a66393e4` 已在 Android 15 的 16 KB 环境通过覆盖安装。[上一 AAB 的 16 KB 分包实装及十二份样书冷启动](#android-focus-aab-16kb-dec13)已通过。

<a id="mobile-packages-dec16"></a>

2026-12-17 Android `075d2445` 和 Apple `a39ee43d` 均包含术语表的多语言搜索、清除按钮和固定版式锚点定位。带笔记的高亮同时出现在「高亮」和「笔记」中，去掉颜色后只保留在「笔记」中。Android `293bf941` 支持等价 Unicode 写法的标注搜索。Apple `8c97c365` 从工具栏重开标注时显示全部内容，书签快捷键仍只显示书签。两端均保留标注搜索键盘修复、同名设备识别、阅读数据冲突提示、大字号页笔记保存、[单本原书传输](#mobile-single-original-dec14)、[阅读目标](#apple-local-reading-goals-dec14)和回执丢失时的进度恢复（[Apple](#apple-progress-receipt-dec14) · [Android](#android-progress-receipt-dec14)）。下表 APK 与手机、平板模拟器术语表实测包在临时签名前的哈希相同。Apple UI 测试使用模拟器 Release 构建。[iPad 冷启动键盘复测](#ipad-glossary-keyboard-recheck)已通过，实物外接键盘待验。四份归档均待正式签名和真机验收。

运行 `bash native/ios/build-ios.sh` 和 `python3 -B native/android/check.py --package-release` 均成功。主应用和扩展通过 App Group、arm64 和 iOS 18.0 目标检查，设备归档中 20 个文件逐一匹配。Android Release lint 通过，APK 和 AAB 各四个原生库通过 16 KB ELF 对齐，另验 APK ZIP 对齐、最低 API 26 与目标 API 35。四份归档和两份设备样书包的 ZIP 完整性均通过，两份样书清单核对 12 和 17 个文件哈希。Android 回退候选为 `3e076eecd56b-3f8872f6cb73`，已核对 APK 和 AAB 的校验清单。更早的 `4a36b4352409-314555db8626`、`b5a95fffc509-ce6d7ae6a781`、`38c6b607c4a9-6c0ebe3df9bd`、`735765ff0417-3dde6f7ce8f4`、`4ed3c76256a0-46d2354c72da`、`0505ada84d63-8bba8a84cafa`、`7c0843622ba9-2998582ba548`、`574201168e0a-bf43b14b86a1`、`9baa1512c45b-dcd818567417`、`447a88b8df22-da1852b16746`、`703e43d88932-bfe8ce8d78ec`、`ae9f6ed98b80-4442baa1f9bf`、`6e6d9c38ae62-1171a6bb12cb`、`a1514ac4b7df-a2b71fe1d9da`、 `e6ad7b9177b3-80e127c0ca03` 和 `84fda71a6690-9a57a888ec3e` 已按保留规则清理，[从该 APK 升级到上一版 AAB 分包](#shelf-transfer-16kb)的记录只对应当次构建。

| 用途 | 本地文件 | SHA-256 |
| --- | --- | --- |
| Apple 设备 IPA | `release/ios/SeaReader-unsigned.ipa` | `70017c7714e68b097b53454f8db8a8fe229cf0ac28e8808cae1ffd55bcc73d5f` |
| Apple 应用 ZIP | `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip` | `2bb0b89de8b079cdd082ab8eb7ee41504e4b6da6e246a534718654077b7c1579` |
| Android 直接安装候选 | `release/android/1b538809aefc-283fbfdc2599/SeaReader-Android-unsigned.apk` | `1b538809aefca91ee7f8053cd377a8ded23f7577cf4a1c83b7b4775630171c3a` |
| Android 分发候选 | `release/android/1b538809aefc-283fbfdc2599/SeaReader-Android-unsigned.aab` | `283fbfdc25996f4ead6a0291a2dbaf770db696b8515684f0229ca01a0cef9e1f` |

Apple 设备签名需让主应用 `com.matthewdailytools.seareader` 和分享扩展 `com.matthewdailytools.seareader.share` 同时获准使用 App Group `group.com.matthewdailytools.seareader`。Android 真机直接安装使用签名 APK，分发用 AAB 需由分发流程生成签名拆分包。安装后按上表的设备操作记录实际签名构建及结果。设备侧留证同时记录实际安装的签名包 SHA-256 和应用版本，方便与本表的未签名候选对应。

**Apple 工程签名设置复核（2026-12-14）。** 在临时工程生成后，分别用 `xcodebuild -target SeaReader` 和 `-target SeaReaderShare`，追加 `-configuration Release -sdk iphoneos -showBuildSettings -json`。主应用和扩展的生效 Bundle ID 分别为 `com.matthewdailytools.seareader` 与 `com.matthewdailytools.seareader.share`，两目标实际使用同一份 `Shared/AppGroup.entitlements`，都声明 `group.com.matthewdailytools.seareader`。临时工程和输出已清理。此检查覆盖工程声明，Apple 签名证书及设备描述文件仍待配置。

**打包校验。** `native/ios/build-ios.sh` 现在于编译前检查两个 Release 设备目标的 Bundle ID 及 App Group。隔离工程使用错误的 App Group 复现校验失败，未发布归档。正常配置重新打包成功，上表的 IPA 和应用 ZIP 已更新；两份归档包含相同的 20 个应用文件并通过完整性检查。临时工程、失败样本及编译中间产物已清理。

**签名前交接复核（2026-12-14）。** 读取当前本地文件，上表四份归档及两份真机样书包的 SHA-256 和 ZIP 完整性均通过。两份样书包分别按包内清单核对了 12 项和 17 项内容哈希。Apple 双归档的 20 个应用文件逐一匹配，主应用与分享扩展均为 arm64 iOS 设备目标，最低系统为 18.0，均支持 iPhone 和 iPad。两者没有包签名和嵌入描述文件。Android APK 通过 16 KB ZIP 对齐。当前机器未枚举到移动实体设备，Apple 有效签名身份为零。归档复核仅在临时目录提取可执行文件，退出后已清理。

12 月 14 日及此前候选的模拟器证据包括 [iPadOS 18.1 覆盖安装](#ipad-original-account-upgrade)、[iOS 26.4 覆盖安装](#iphone-original-account-upgrade)及[AAB 在 16 KB 环境覆盖安装](#android-original-account-aab-16kb)。真机交接时仍需执行上方四项验收，记录候选签名、实体触控和读屏、设备网络能力、真实 WorkOS 与跨端同步。

| 真机验收项 | 每台设备需记录的证据 |
| --- | --- |
| 签名安装 | 机型与系统版本、应用版本与构建号、安装来源和安装包 SHA-256。Apple 同时核对主应用与分享扩展的描述文件和实际签名权限。Android 若由 AAB 分发，记录对应 AAB 及实际安装的 APK 或拆分包。 |
| 文件与阅读 | 记录十二份样书的入库哈希、关键正文和冷启动位置。混合分享包单独记录两轮分享结果、三条有效书目、改名副本去重和损坏附件提示。日文验证双向翻页与竖排正文，阿拉伯文验证方向和数字，繁体中文验证 Big5 原文。 |
| 系统交互 | 逐台记录读屏实际播报和焦点归属、主题切换和大字号；平板另记录分屏进出前后的原文锚点。Android 记录 Wi-Fi 与蜂窝切换前后的下载任务状态，Apple 记录模型下载及断网后翻译结果。 |
| WorkOS 与同步 | 记录托管授权后的原生回调、冷启动会话、同一测试书的原件哈希、桌面至移动与移动至桌面的进度及书签，以及逐台退出后的撤销结果。记录账号使用测试别名并省略凭据、会话令牌及授权码。 |

分别为 iPhone、iPad、Android 手机、Android 平板留证，无法执行的项目写明环境条件。2026-12-14 重新流式核对四个候选和两个真机样书 ZIP，六份哈希和 ZIP 完整性均通过。两份样书的包内校验分别通过 12 项和 17 项。设备枚举仅返回本机 Mac，ADB 无设备，Apple 有效签名身份仍为零。

真机样书包已生成到本地 `release/device-acceptance/SeaReader-multilingual-device-samples.zip`，SHA-256 为 `d955eb7d2577b1b3eabe132d36493dd63160776866779dad837431ab88ed68b7`。它含同一生成器的十二份原始 TXT／EPUB、`manifest.json` 中的标题与正文标记，以及逐本 `SHA256SUMS`。两次独立生成的样书逐字节相同。设备解压后可经系统文件选择器导入十二份书。仅保留 19 KB 样书包，生成及比对目录已清理。复核当前 Apple IPA 和 ZIP 内的 20 个应用文件一致，Android APK 和 AAB 校验和与发布清单一致。

可在其他检出目录生成同一真机样书包。生成器使用临时目录，仅保留指定 ZIP，已存在的目标会被保留。普通目录模式仍支持额外的日文阅读方向样本。

```sh
scripts/with-scratch.sh python3 -B native/tests/FormatFeed/multilingual_fixtures.py release/device-acceptance/SeaReader-multilingual-device-samples.zip --device-archive
```

真机混合分享包位于 `release/device-acceptance/SeaReader-mixed-share-device-samples.zip`，SHA-256 为 `0f8f6a3703dd81b56f9744b7f5f0220eda6cb45e5160a0052c6d923af9ac57f9`。用同一生成命令指定新 ZIP 路径并追加 `--mixed-share` 可重建。解压后从系统文件管理器同时分享 `mixed-share/` 的五个附件到空书库。期望导入 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL EPUB 共三条书目，改名 Big5 副本不新增书目，截断的 `truncated.epub` 单独报错。重复分享核对书目数量及已有阅读位置。用根目录的 `SHA256SUMS` 核对三个入库原件。两次生成的混合 ZIP 逐字节一致，17 个附件条目全部匹配清单；两个 Big5 文件逐字节一致，截断 EPUB 无法解压。临时生成和比对目录已清理，真机系统交接尚待实测。 2026-12-14 在隔离目录重新生成两份 ZIP，分别与交接包逐字节一致。用相同路径再次执行均拒绝覆盖，原 ZIP 字节未变。复验目录已清理。

**SYS-02 Android 覆盖安装后续读。** Android 15 Pixel 6 和 Android 14 Pixel Tablet 的隔离模拟器先安装 `2343a7e` Release，通过系统文件选择器导入繁体 Big5 TXT、阿拉伯文 TXT 和日文竖排 EPUB，分别读到末页。结束旧版进程并删除下载目录里的原件后，用同一测试签名覆盖安装 `234e4ed` Release，核对设备上的 APK 哈希。两种设备均从原书库恢复三本书的末页和对应原句，合计六组通过。两次构建的包版本均为 0.1.0（1）。可用 `--cold-only --upgrade-from <旧APK> --apk <新APK>` 复跑。[覆盖安装实测](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)

**SYS-02 iOS／iPadOS 覆盖安装后续读。** iPhone 16 Pro 和 iPad Pro M4 的 18.1 Release 模拟器先安装 `e922a87`，经系统文件入口导入繁体 Big5 TXT、阿拉伯文 TXT 和日文竖排 EPUB，核对入库哈希并逐本保存末页。覆盖安装当前 Release 后核对设备中的可执行文件哈希及原书库三个原文锚点，再打开书目核对末页和原句。两台设备共六组通过。两次构建的版本均为 0.1.0（1）。可用 `--replace-from-ref e922a87` 复跑。[覆盖安装实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### Android 日文竖排 EPUB 页缘翻页（2026-12-07）

- 旧版 Android 15 在竖排 EPUB 点左缘未翻页。改动后，无需横向滚动的竖排分页可按书内方向用页缘翻页。Android 8.0、15 手机与 Android 14 平板模拟器的单页模式均使用系统触摸点按，日文竖排和阿拉伯文 EPUB 都能左缘前进、右缘返回，返回后核对开篇正文。各通过十二份多语言样书。[实测记录](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)
- Release APK SHA-256 `19ac109bb6e501b31d898c8c752212b1d4132d6d500846f0d22df92489b25905`，AAB SHA-256 `8334d782d6878fac1312341f45cedfc42c1bb2d14aca56b2d35c06d12e049b82`。两份归档完整性和 APK 16 KB 打包对齐通过。Release lint 为 0 错误、113 项警告。真机仍待验收。

- Android 15 补测竖排页缘交互。书内长竖排列点按左右页缘后原文位置和横向偏移均保持，随后手势仍能滚列并保存新位置。分页中真实长按选字后，第一次点左缘关闭选区并留在原页，第二次才翻页。[交互实测](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)

### 移动端韩文及阿拉伯文 TXT 卷首目录（2026-12-07）

- 旧版 Android 对含「목차」的样书同时列出卷首与正文中的两组章节。Apple 与 Android 如今识别「목차」「جدول المحتويات」和「فهرس المحتويات」，在存在同名正文章节时定位正文。局部空白也纳入目录标签匹配。
- iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 26.4 Release，从系统文件入口导入三份 TXT，校验原件 SHA-256 后点选章节，均进入正文并返回卷首。iOS 18.1 XCTest 另验证韩文、带重复空格的阿拉伯文目录标签和阿拉伯数字章节的原文锚点。macOS 共享解析器通过 127 项冒烟检查。Android 8.0 和 15 的 Release 均从阅读器点选韩文、阿拉伯文目录项，核对正文、返回原位及 UTF-16 偏移，并通过十二份多语言样书。
- 本地 iOS/iPadOS 未签名应用 ZIP SHA-256 `5ddf87d1a9fa184383c5370bc4984dfa39ec3785fe277b79ce99f904e14be53f`，未签名 IPA SHA-256 `c93ae7adfdf1242ea2f267195d3f360059b544469eb7d818130dcb291083fd22`。归档内 18 个应用文件逐字节一致，主应用与分享扩展均为 arm64、最低系统 18.0。
- 本地 Android APK SHA-256 `ac87fcaa51f3e296daa78336422d326981720f9bd37bb975ad56e5362d716036`，AAB SHA-256 `e83bf8f095cc5e4ed22552fe7f3ad74a7d210325b57576436dc2b4f95fe194da`。两份归档的完整性与 APK 16 KB 打包对齐通过。Release lint 为 0 错误、113 项警告。真机及正式签名安装待验收。

- Windows 原生阅读器也补齐韩文及阿拉伯文 TXT 卷首目录。两份样书均从书库打开，验证目录只含正文章节，点选后读区显示 Markdown 标题，返回后再次看到卷首标签。十二份共享多语言样书一并复跑通过。[Windows 桌面实测](https://github.com/matthewdailytools/seareader/actions/runs/47677112429/job/146169367349)

- macOS 26.4.1 原生窗口使用隔离书库分别导入韩文、阿拉伯文样书，核对入库字节。两个样本都通过目录到正文 Markdown 标题，再通过「返回原位置」回到卷首标签。[macOS 窗口实测](native/macos/验收/2026-12-06/multilingual-current-macos.log)

### Android 英文 TXT 目录数字与正文过滤（2026-12-07）

- 对照 Windows/macOS 规则核对数字及标题后缀。旧版把 `Chapter IIV`、`Chapter 8 describes the crossing.` 和 `Epilogue starts here in the original.` 列入目录。修复后排除这三行，保留全角数字 `Book ２`、小写罗马数字 `Chapter ix` 以及 `Section IV`。同一 TXT 样本核对卷、章、节的层级、六个原文 UTF-16 偏移和从卷首目录跳到正文再返回。 Android 8.0 和 15 在测试签名的 Release 上均通过专项、通用原生回归和十二份多语言样书。
- Release APK SHA-256 `392fb59982f9b121c362da43df8f6014c720b0b4bf2014888fb8b1f748761feb`，AAB SHA-256 `a9b1728262718f81fe78e682b6c3b47c64128990242cac394909034815067c20`。两份归档完整性和 APK 16 KB 打包对齐检查通过。Release lint 为 0 错误、113 项警告。

- 同一 APK 和 AAB 拆分包在 Android 15 ARM64 16 KB 模拟器通过实际安装、PDF／CBZ／AZW4 OCR 和断网后英译中。拆分包另通过 12 份多语言读书测试。x86‑64 做了 ELF 对齐检查，实体设备待验收。[16 KB 实测](native/tests/android-16kb-release-2026-12-06.log)

### Android TXT 卷首目录与 Markdown 章标题（2026-12-07）

- 旧版在同一 TXT 中同时列出卷首目录和正文，误收带点线页码或网址的行，并漏掉用 Markdown 标记的正文首章。修复后只在卷首有目录标签、至少两条目录项且正文出现匹配标题时移除卷首目录项。正文中重复的章名保留，Markdown 标记从目录标题移除，跳转仍定位原文行。
- Android 8.0 使用测试签名的 Release 在实际阅读器点选第一章，确认跳过卷首目录，进入正文显示的 Markdown 标题，再返回卷首页。原生回归另核对四条正文章节的 UTF-16 位置、`Section IV` 的层级和正常重复标题。 Android 8.0 和 15 均通过通用原生回归及 12 份多语言 TXT／EPUB。
- Release APK SHA-256 `d663427103654b72e91fda7c40214b6e854ab76a19c3ede3be6dabca34af8b95`，AAB SHA-256 `2514dba0687f94a6cf93f06d0dcf79e887cbbc82f8967efc2083e2036d53d57d`。两份归档完整性及 APK 16 KB 打包对齐检查通过。Release lint 为 0 错误、113 项警告。

- iOS/iPadOS 26.4 Release 用同内容 TXT 验证平台目录入口。从 iPhone 独立目录和 iPad 固定目录点选第一章，均跳至正文里的 Markdown 标题，再正确返回卷首「目次」。入库副本与源文件的 SHA-256 一致。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### Android TXT 目录修订候选（2026-12-07）

- Release APK SHA-256 `6f8dfe34ec0f3ec7814f8eac617bc18ce8252f6a437b2aed83c5fad7dfcec7c2`，AAB SHA-256 `f7d226010e8432653589f88b810b777c9f7af9106be0f26dff6400628181c5db`。Release lint 为 0 错误、113 项警告。
- Android 8.0 旧版 Release 目录只找出两条，漏掉「第２話 潮騒」和「第貳編帰港」等标题，并把「第３章 主要介紹潮水。」列为目录项。修复后从含 CRLF、表情符号和缩进的样本提取全部七条目录，核对卷、章、节缩进及原文 UTF-16 偏移。在阅读器打开目录，点选「第２話 潮騒」，核对读区原文并返回第 1 页。两条正文对照均未进入目录。 Android 8.0 和 15 的测试签名 Release 均通过该目录用例、通用原生回归及 12 份多语言样书。APK 和 AAB 归档完整性通过，APK 通过 16 KB 文件对齐检查。

### Android 并发导入修复候选（2026-12-06）

- Release APK SHA-256 `17daeba6cd5d0d6f6a641868c75bcaa982645e114aa46506958775d8e90bdadb`，AAB SHA-256 `1ba563776fc94d08759f9134ade206607b2e71278f6048ebfad36c5313ec7180`。两份归档通过完整性检查，APK 通过 16 KB 打包对齐检查。Release lint 为 0 错误、113 项警告。下节保留前一候选包的验证记录。
- 同一 APK 在 Android 8.0 和 15 手机以及 Android 14 平板模拟器各通过 12 份样书的系统文件导入与冷启动续读，覆盖 Android 8.0 的旧版文件选择器和 WebView 58。逐份从书库启动文件选择器、跳到末页、确认进程终止并移除下载目录的测试源文件，再从书库重开核对末页及末段。可用 `--cold-only` 复跑。[实测记录](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)
- 以一次性证书从修复后的 AAB 生成拆分包，在 Android 8.0 手机和 Android 14 平板模拟器安装后通过并发导入回归和全部十二份多语言 TXT／EPUB。两台设备安装包哈希均与生成结果匹配，平板另通过固定版右起跨页和旋转。真机及商店分发待验收。[拆分实测](native/tests/mobile-release-android-aab-2026-12-06.log)

### 当前移动端发布候选包（2026-12-06）

- 移动端候选包基于 `89e899e848357e03200cd34651df907e3b845648`，包含 Windows 与移动端交换 EPUB 进度和书签的修复。当前 iOS／iPadOS 候选包另包含选区高亮菜单本地化修复，Android 候选包另包含页码跳转及下载队列清理修复。包文件存放在本地构建路径，构建和校验记录随源码提交。当前候选包已通过静态校验。当前 Android AAB 已完成拆分安装及手机、平板模拟器回归。iOS／iPadOS 签名安装、Google Play 分发及真机验收待完成。[发布候选校验](native/tests/mobile-release-epub-context-2026-12-06.log) · [EPUB 交换实测](native/tests/epub-exchange-roundtrip-2026-12-06.log)
- 当轮 iOS/iPadOS 0.1.0（1）的未签名应用 ZIP 和 IPA 均含 18 个逐字节一致的应用文件。主应用和系统分享扩展均为 arm64、最低 iOS 18.0，支持 iPhone 和 iPad，包含简中、英语和日语资源。主应用声明 EPUB、PDF 和 TXT 等十种文件关联。ZIP SHA-256 为 `fd3541f9dc976b527ddac2e6ba92fa6c0d6ccbb0220c13272a2a150990a26660`，IPA SHA-256 为 `c069fecbd7aabc8742fb564e2123bf1b70ebffff80b3a67fc7b68827a5de906b`。[当前设备归档](#真机验收所用的本地候选包)
- 当前 Apple 源码的 Release 模拟器构建在 iPhone 16 Pro（iOS 18.1，单页）和 iPad Pro 11 英寸 M4（iPadOS 18.1，双页）的 Release 模拟器构建分别通过十二份多语言 TXT／EPUB。逐份验证系统文件打开、入库 SHA-256、首末段、翻页、返回原位以及终止进程后重开。同一用例现可从仓库一键复跑，复跑结果为 iPhone 和 iPad 各十二份全部通过。强化用例在 18.1 的两台模拟器上逐本从末页结束进程，重开后均恢复同一末页及末段原文。iPad Pro 11 英寸 M4 的 iPadOS 26.4 另以同一 Release 入口通过双页十二份及日语界面两项触屏高亮。设备 IPA 的签名安装待验收。[复跑脚本](native/tests/verify_apple_multilingual.py) · [Release 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 当前源码 `d3c0ae3` 在本机可用的最早运行时 iOS/iPadOS 18.1 重建 Release。iPhone 16 Pro 单页与 iPad Pro M4 双页各通过十二份样书的系统导入和哈希校验、目录、翻页、末页和结束进程后重开。英文 iPhone 与日语 iPad 各通过 TXT／EPUB 选字、高亮、重开及删除。Apple 最低部署目标为 18.0，本轮未连接实体设备。[当前 Release 复跑](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 当前 iOS/iPadOS 18.1 Release 原生通用回归使用同一构建。iPhone 145 项通过、2 项跳过，iPad 144 项通过、3 项跳过，均零失败。书源实测由本地 HTTP 服务提供样书及下载故障，服务端记录 4 次 HTTP 206。跳过项为未注入的 Android 跨页交换与 KindleGen 样本，以及 iPad 上仅适用于手机的竖排版面检查。[原生套件记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 已补跑上一轮跳过的 Android 跨页 TXT 交换。当前 Android 15 Release 导出的 Windows-1252 文件，在 iPhone 与 iPad 18.1 Release 各导入两次、重开并回导。Android 8.0 回读 iPhone 文件，Android 15 回读 iPad 文件，均恢复两个分段、只保留一条高亮和笔记。书籍哈希、UTF-16 范围 1296–1306、摘录和颜色一致。[跨页往返实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 上轮未注入的真实 KindleGen 混合样本已补跑。iPhone、iPad 18.1 Release 和当前 Android 8.0 Release 从本地 HTTP 读取同一份经 SHA-256 校验的 MOBI，核对 KF8 书名、正文、目录，以及 KF8 与旧版 MOBI 的原始 JPEG。Android 通用仪器套件同轮通过。[Apple 记录](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 记录](native/tests/mobile-release-android-runtime-2026-12-06.log)
- iOS/iPadOS 26.4 Release 模拟器补验目录跳转。iPhone 的独立目录和 iPad 的宽屏固定目录分别用十二份 TXT／EPUB 跳到第二章，核对读区和章名，再返回原位。韩文和阿拉伯文 TXT 的自动目录均通过。真机待验收。[目录实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- Android 0.1.0（1）提供 Release APK `native/android/app/build/outputs/apk/release/app-release-unsigned.apk` 和 Release AAB `native/android/app/build/outputs/bundle/release/app-release.aab`。入口为 MainActivity，最低 API 26、目标 API 35。APK 和 AAB 通过归档完整性检查，APK 另通过 16 KB 对齐检查。Release Lint 无错误、111 项警告。APK SHA-256 为 `1014ce35ba2bc43cebf34e174ddbf9c1f6ae375f588ea3eb4e66bad0614f2b9d`，AAB SHA-256 为 `c1e398605ae8cb88aed9cc68d019636f039ef8e1d5969f8fab3e36e327cfbc95`。正式签名和真机验收待完成。
- 当前 Android Release APK 的多语言测试可从仓库复跑。Android 15 Pixel 6 和 Android 14 Pixel Tablet 模拟器分别通过十二份 TXT／EPUB，平板另通过固定版右起跨页。默认从源码构建的 APK 与本地候选包 SHA-256 相同，安装到平板复跑亦通过。另用临时界面脚本在同一候选 APK 上实测真实进程退出。两种设备经系统文件选择器打开 Big5 TXT、日文竖排 EPUB 和阿拉伯文 EPUB，跳到末页、强制停进程、重开，均恢复原页码和末段正文。[复跑脚本](native/tests/verify_android_multilingual.py) · [实测记录](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)
- 当前 Android Release APK 在最低支持的 Android 8.0（API 26）ARM64 手机模拟器另通过十二份多语言样书。核对开篇、正反翻页、目录、重开及末段。Big5 改码保留原文偏移，日文 EPUB 的竖排、注音和直排数字以及阿拉伯文 EPUB 的右滑前进均通过。可用 `--device api26` 复跑。[实测记录](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)
- Android Release 的目录专项在 API 26 与 35 手机以及 API 34 平板模拟器各通过十二份样书。六种文字的 TXT 逐一比对自动目录的第二章原文偏移，全部 TXT／EPUB 均实测从目录跳到第二章、重开阅读页面及从末页返回原位。[目录实测](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)
- 当前 Android AAB（含下载队列修复）经 bundletool 拆分安装。Android 15 手机和 Android 14 平板模拟器各通过十二份多语言样书，平板另通过固定 EPUB 右起跨页和队列故障恢复。两台设备安装的拆分 APK 校验值均与生成结果相同。[当前 AAB 实测](native/tests/mobile-release-android-aab-2026-12-06.log)
- Android Release APK（`89e899e`）在 Android 14 平板模拟器上通过 12 份多语言 TXT／EPUB 实跑和固定版右起 EPUB 跨页回归。另导入 iOS 导出的 EPUB 阅读数据，确认原文进度与书签都落在同一位置，重复导入保留一条书签，再导出保留章节上下文。[该 APK 实跑](native/tests/mobile-release-android-runtime-2026-12-06.log)
- Android 页码修复候选 AAB（`fe0fdcf`）通过 bundletool 拆分安装。Android 14 平板和带系统 WebView 的 Android 8.0 手机模拟器各通过 12 份多语言样书，平板另通过固定版右起 EPUB 跨页。修复 Android 8.0 跳页时键盘改变页数的问题。日文竖排第 9／16 页重开后打开数字键盘，跳到第 16 页，核对末页原文并返回原位。无 WebView 镜像的日文原文和跨章回退已在修复前的拆分包实测。[修复及复测](native/tests/mobile-release-android-folio-2026-12-06.log) · [修复前的 AAB 实测](native/tests/mobile-release-android-aab-2026-12-06.log)
- 当前 Android 修复移除任务后的后台清理重试。Android 14 Debug 模拟器模拟最后一条移除记录的清理提交失败，任务保持隐藏，下一轮重试清除标记。取消、重试和非零 HTTP Range 续传回归通过。新的 Release APK／AAB 通过静态校验。同一 Release APK 经测试签名后在独立 Android 14 平板模拟器通过队列清理、取消、重试和从第 512 字节续传，完成文件与原件逐字节一致。Android 15 手机模拟器另从书源界面三次实测不限网络的任务在后台从 Wi-Fi 切到蜂窝，在约 3、68、54 秒收到从第 131,072 字节发起的续传请求。第三次从队列原生预览核对原件字节，书库没有新增。真机及运营商环境仍待验收。[SRC-02 复测](native/tests/android-download-cleanup-2026-12-06.log)
- 上一候选包（`44a699b`）经测试签名后安装到 Android 14 Pixel Tablet 隔离模拟器，固定版右起 EPUB 跨页和十二份多语言样书全部通过。平板目录收起前后比较原文锚点，再以相同正文宽度核对续读页码。模拟器的 Google 字体服务首轮退出，隔离副本停用该服务后完成离线阅读复测。[Release 实跑日志](native/tests/mobile-release-2026-12-06.log)

### 横排 TXT 原生动态分页（2026-12-06）

- **FMT-01a／RD-01a／RD-02a**。单页、双页模式按实际正文区域、字号、字体、行距和边距计算页数。分页期间显示已生成的内容和待计算的总页数。阅读记录、目录和标注使用 UTF-16 原文锚点，页码跳转使用当前排版。连续滚动沿用对应的原文定位。
- iPhone SE（iOS 18.1）与 iPhone 17 Pro（iOS 26.4）各通过两项原生 XCTest。以 `UITextView` 实测单页、双页、横屏和大字号下正文的实际占高，核对中英文、组合字符、表情符号和 LF／CRLF 混合换行，按页拼接与原文一致。页首、章末、空章及缺失章节的原文位置查找均通过。
- iPhone 16 Pro（iOS 18.1）通过独立 XCUITest。把正文从 21 pt 调到 30 pt 后，阅读进度由第 7／24 页变为第 12／42 页，两张截图均可见同一原文段落。结束进程再打开，仍在原文锚点和 42 页排版。通过页码跳到第 42 页，核对尾部原文实际可见。[21 pt 实测](native/ios/验收/2026-12-06/iPhone/txt-pagination-21pt.png) · [30 pt 实测](native/ios/验收/2026-12-06/iPhone/txt-pagination-30pt.png)
- 同一 iPhone 模拟器另通过约 14 MiB 分行和单段 TXT 的界面测试。自动化分别约 2.3／1.8 秒看到首段与「正在分页」，约 14.6／32.1 秒取得最终 24,659／21,919 页。两份均通过页码跳到尾页并核对末段。单轮时间含自动化点击和查询开销。
- iPad Pro 11 英寸（M4，iPadOS 18.1）双页 XCUITest 由竖屏的第 3–4／13 页重排到横屏的第 5–6／17 页，两张截图均可见同一原文段落。单页 XCUITest 把正文从 21 pt 调到 30 pt，阅读进度由第 3／9 页变为第 5／17 页，结束进程再打开后保留原文位置并能跳到第 17 页。另以 21 pt 单页分别冷开约 14 MiB 的分行 TXT 与单段 TXT，截图核对开头原文和最终 10,412／8,181 页。首屏性能仍待按统一规程采样。
- Android 14 的原生界面测试在 21 sp 和 36 sp 下分别得到 122 页和 285 页，核对原文锚点、尾页跳转、返回原位和跨原分段标注。另执行 TXT 查找及 EPUB 脚注、链接、竖排续读回归。14 MiB 合成 TXT 两次引擎测试约 30–36 ms 发布首批页面，29.6–67.6 秒完成 25,311 页。该计时始于分页任务，未计入文件导入和界面绘制。
- Android 8.0 原生界面在相同字号变化下由 76 页变为 196 页，核对末页最后一个原文字符、返回原位及跨分段高亮。该模拟器的一次 14 MiB 引擎采样约 9 ms 发布首批页面，约 3.1 秒完成同样的 25,311 页。各次运行的总时间差异较大，真机性能仍待测量。

### 横排流式 EPUB 原生动态分页（2026-12-06）

- **FMT-02a／FMT-02c／RD-01a／RD-02a**。按章节、实际阅读区域、正文样式和插图尺寸计算设备页。原书页码按 EPUB `page-list` 在正文中定位，两个相同标签仍可按章节选择。字号或窗口变化后用原文章节和 UTF-16 位置恢复阅读。[EPUB 3.3 原书页码规则](https://www.w3.org/TR/epub-33/#sec-nav-pagelist)
- iPhone SE（iOS 18.1）与 iPhone 17 Pro（iOS 26.4）各通过 8 项原生 XCTest，覆盖插图占高与方向、粗斜体正文、横竖混排的章节范围、脚注和链接、重名原书页码、原文标注以及 Windows EPUB 阅读数据交换。TXT 原生分页复测通过。
- iPhone 16 Pro（iOS 18.1）用同一份带插图和两个原书标签「2」的 EPUB 对照旧版与本轮构建。旧版在 21→30 pt 后仍为 10 页，本轮由 24 页重算为 40 页。书内链接、字号调整后返回原位、从原书页码再跳转和冷重开均通过。结尾的斜体原文与原书页码同时可见。[30 pt 实测](native/ios/验收/2026-12-06/iPhone/epub-pagination-30pt.png)
- iPad Pro 11 英寸（M4，iPadOS 18.1）在双页状态用书内链接定位账本，旋转后由第 13–14／14 页重排至第 17／17 页，账本原文仍在且能返回起点。用含 `linear="no"` 的样本从第 1 页打开，核对首个可读章节为原书第二章。
- iPhone 16 Pro 在 21 pt 下验证插图及图后首行、脚注关闭、正文链接往返，以及两个原书标签「2」分别到设备第 1 和第 23 页。iPad 用含约 8 MiB 正文的 EPUB 打开进度面板，后台分页期间显示计算状态，目录和原书页码仍可操作，数字页列表等待当前布局的索引完成。[插图和图后原文](native/ios/验收/2026-12-06/iPhone/epub-pagination-illustration.png)
- iPhone 16 Pro 另用三章 EPUB 顺翻和反翻，核对第 14 页章末、第 15 页短章和第 16 页下章首段依次可见。
- Android 8.0 与 14 使用同一份带插图的 EPUB 样本。将正文从 21 sp 调到 33 sp 后，分别由 29 页重算为 68 页、由 41 页重算为 109 页。原生界面用例核对插图、粗斜体、主阅读顺序之外的脚注、重复的原书页码、返回原位、跨原分段高亮与交换位置，并从旧版页内滚动记录续读。
- Android 8.0 与 14 分别将原生窗口高度临时收至 158 dp。在正文一行放不下时使用可滚动正文，恢复窗口高度后分别显示设备第 68／68、108／109 页。收窄前后读取的原始页内 UTF-16 位置均为 180，账本目标再次可见。

### Android 横排正文缩略图（2026-12-06）

- **RD-02**。TXT 和横排流式 EPUB 在设备分页完成后，可从阅读进度打开「页面缩略图」。网格按当前字号、页宽和页高缩绘原生正文，保留 EPUB 的插图和样式。点按缩略图定位到对应设备页，并可用「返回原位」恢复原文位置。连续滚动和采用原书混合滚动章的 EPUB 仍使用各自的阅读定位入口。
- Android 8.0 和 15 用 TXT 与带插图的横排 EPUB 样书，核对第 2 页缩略图区域有实际绘制的正文或插图像素，通过系统触摸点按，再检查设备页码和返回位置。同轮复跑了字号重排、书内链接、脚注和原书页码。[Android 原生验收](native/android/验收/2026-12-06/text-thumbnails/)

### Android 日文竖排 EPUB 缩略图（2026-12-06）

- **RD-02**。可完成设备分页的竖排与横竖混排 EPUB 共用正文缩略图网格。竖排缩略图沿用阅读器的 WebView 版式，按当前字号和页尺寸绘制。网格回收项目时销毁其 WebView，点按后按设备页对应的原文位置跳转。
- 日文样书包含左右两种竖排方向、横排章节、图版、脚注及原书页码。带 WebView 的 Android 8.0 和 Android 15 模拟器分别运行两种翻页方向样书。实测核对第 2 页缩略图像素，注入系统触摸跳到第 2 页，核对实际正文与原文范围，并用「返回原位」恢复第 1 页的原文锚点。[Android 验收日志与截图](native/android/验收/2026-12-06/vertical-thumbnails/)

<a id="android-epub-illustration-inspection"></a>

### FMT-02／RD-03 Android EPUB 正文插图查看（2026-12-11）

旧 Release APK `7f3218cca6e3…` 在 Android 15 Pixel 6 中显示真实横排插图，但用系统触摸点按图面后，未打开插图查看器。修订版从横排排版和竖排 WebView 的实际插图打开独立原生窗口，可缩放、平移、适合页面和关闭。收起后继续读原位置。分页测量和缩略图中的插图仍由原有入口处理。

Android 15 Pixel 6 与 Android 14 Pixel Tablet 在 Release APK `fe932730e5692fd4dd82c68a145af4740fc51c68b87f717ee69440198534fad1` 上各通过 **3／3**，覆盖横排单页、横排连续滚动和日文竖排单页。测试以实际触摸打开图片，从适合页幅的 100% 逐档放大到 400%，执行原生无障碍左右平移，再复位。用关闭按钮或系统返回退出，逐项核对插图在正文中的坐标和入库阅读位置均一致。两端仪器结果码为 −1，整轮退出码为 0。

共享样书 `mobile-epub-illustration-horizontal.epub` 的 SHA-256 为 `42684c384f0e87a8feb3c363f055456f30694a8130b4a511b760153fc0eec4dd`，竖排 `mobile-epub-illustration-vertical.epub` 为 `aabc5383ce07690e7fa80222c513fb5666dadc0c18cefe2bade13270b4ca3d94`。用 `python3 -B native/tests/verify_android_multilingual.py --device both --epub-illustration-viewer-only` 复跑。临时构建、样书和隔离模拟器已清理。

从 `3a40fe46` 的源码快照发布带快捷书签和插图查看的 Android 候选。APK 与两台设备的插图专项逐字节一致，AAB SHA-256 为 `db87572c799adfa7bbd18f2bc14f63fa62063864f3fef595d94ecccb83c54b53`。两份归档、SHA-256 清单、Release lint 和 APK 16 KB ZIP 对齐均通过。通用清理回收一个 202 MiB 的旧候选，此轮回退包为 `7f3218cca6e3-3532dd62a1d0`。

同一 APK 复跑已有竖排重排专项，Android 14 平板和 Android 15 手机各通过左右两种翻页方向，核对了两张实际插图、原书标签、宽窄窗口重排、缩略图跳转与原文位置返回。平板复验保持原验收入口；Android 15 首次出现窗口失焦，第二次等待后台分页超时。手机复跑采用验收程序既有的隔离模拟器蓝牙规避措施，并将此专项的冷启动分页等待增至约 30 秒，两种方向均以 −1 完成。产品 APK 哈希一致，临时产物均已清理。

用随后发布的合并 APK `52758433e171…` 复跑同一专项。Android 15 Pixel 6 和 Android 14 Pixel Tablet 分别通过右起与左起两份竖排 EPUB，共 **4／4**。手机重排页数为 25 → 52 → 79，原文锚点保持 `9:442`。平板为 11 → 18 → 23，原文锚点保持 `9:607`。两端均验证两幅插图、原书页标、竖排缩略图及原位返回。四次仪器结果码均为 −1，`python3 -B native/tests/verify_android_multilingual.py --device both --vertical-reflow-only --apk <当前 APK>` 以 0 退出，临时构建及隔离模拟器随运行清理。[合并 APK](#android-pdf-selection-note)

### Android 固定版 EPUB 的 WebView 缺失处理（2026-12-06）

- **FMT-02／RD-02**。Android 缺少 WebView 时，固定版 EPUB 使用原生正文组件展示页面中可提取的内容，并提示原书版式需要 WebView。仍可按原书页码浏览与前后翻页。原版式缩放和缩略图入口只在 WebView 可用时显示。[模拟器验收](native/android/验收/2026-12-06/fixed-epub-webview.log)

### iOS/iPadOS 横排正文缩略图（2026-12-06）

- **RD-02**。TXT 和横排流式 EPUB 完成原生分页后，可从「阅读进度」打开「页面缩略图」。网格缩绘当前字号、纸色和页尺寸下的实际正文及 EPUB 插图。「返回原位」恢复跳转前的原文锚点。连续滚动和采用原书混合滚动章的 EPUB 仍使用各自的阅读定位入口。
- 在 iPhone 16 Pro（iOS 18.1）及 iPad Pro 11 英寸 M4（iPadOS 18.1）模拟器中，用中英混排 TXT 与含插图的横排 EPUB 执行原生界面测试。iPhone 从第 1 页跳到第 3 页并返回，iPad 从第 1–2 页跳到第 3–4 页并返回。[iPhone 验收记录](native/ios/验收/2026-12-06/iPhone/flow-text-thumbnails.log) · [iPad 验收记录](native/ios/验收/2026-12-06/iPad/flow-text-thumbnails.log) · [iPad EPUB 缩略图](native/ios/验收/2026-12-06/iPad/flow-epub-thumbnails.png)

### iOS/iPadOS 日文竖排 EPUB 缩略图（2026-12-06）

- **RD-02**。当 EPUB 的正文都已按设备尺寸分页时，包含横排和竖排章节的书共用同一缩略图网格。竖排缩略图按正文 WebKit 版面绘制，只在可见范围内加载，点按后通过设备页对应的原文锚点跳转。
- iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 模拟器用右起翻页的日文 EPUB 样书验证，截图确认网格绘制了实际竖排字列。iPhone 从第 1 页跳到第 3 页，再恢复第 1 页。iPad 从第 1–2 页跳到第 3–4 页，再恢复第 1–2 页。混排分页与固定版 EPUB 缩略图等五项原生回归通过。[验收日志](native/ios/验收/2026-12-06/vertical-thumbnails.log) · [iPhone 缩略图](native/ios/验收/2026-12-06/iPhone/vertical-epub-thumbnails.png) · [iPad 缩略图](native/ios/验收/2026-12-06/iPad/vertical-epub-thumbnails.png)

<a id="apple-epub-illustration-inspection"></a>

### FMT-02／RD-03 iPhone 和 iPad 的 EPUB 正文插图查看（2026-12-11）

旧源码 `57e6bd9c` 在 iPhone 16 Pro 的 18.1 模拟器安装 Release 可执行文件 `b8eeb9b9b9ef33c1ab876a01efe1a7ae5d45fec9352b184b840dcebd5d1e5f7a`。两份与 Android 共用的 EPUB 样书均核对了入库哈希。实际点按横排和日文竖排的可见插图，两次均未出现插图查看界面。

修订版用独立原生面板展示插图，支持缩放按钮、双指缩放、拖动和平移后恢复适配窗口。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 均运行 18.1，安装的同一 Release 可执行文件 SHA-256 为 `ad18cac29b44e5c393a80a02bb25944910853284c1b1955cf955a4f7f8ead7b1`。实际点按横排和竖排插图，两端共 **4／4**。截图像素随缩放和平移变化，关闭后正文页码、原文进度与工具栏状态保持一致。横排缩略图没有单独的插图操作。复跑用 `python3 -B native/tests/verify_apple_illustration.py`。整轮退出码为 0，临时工程、样书、截图和隔离模拟器已清理。

从 `fea05632` 发布包含直接 PDF 选区笔记和 EPUB 插图查看的未签名候选。IPA SHA-256 为 `c738b16416fda45d4a3b552cac19ddfc760645a5a6c00dfeac6e002a1a765417`，应用 ZIP 为 `030a9113362594565620850fb3df87c6171ba78ccd5db925f95fba999d71ddbc`。两份归档通过完整性检查，主应用及分享扩展的 18 个文件逐字节一致。arm64、最低 iOS 18.0、10 种文档类型及三套本地化通过校验。

### iPadOS 固定版 EPUB 原书跨页（2026-12-06）

- **FMT-02／RD-01／RD-02**。双页阅读按 EPUB 书脊安排自动封面、明确指定的左页和右页、居中单页及仅横向可配对的页面。页脚、翻页和缩略图跳转使用同一组跨页，设备旋转后保留选中的原书页。
- iPad Pro 11 英寸 M4（iPadOS 18.1）用六页右起固定版 EPUB 样书实测。横屏依次显示封面第 1 页、左第 3 页右第 2 页的跨页和居中第 4 页。点缩略图第 6 页显示第 5–6 页，转为竖屏时保留第 6 页，恢复横屏后回到第 5–6 页，点「返回原位」回到第 4 页。iPhone 16 Pro 上五项原生回归通过，覆盖左右书脊规则、固定版缩略图和缩放视口。[验收日志](native/ios/验收/2026-12-06/fixed-authored-spread.log) · [iPad 双页截图](native/ios/验收/2026-12-06/iPad/fixed-authored-rtl-pair.png)

### Android 固定版 EPUB 原书跨页（2026-12-06）

- **FMT-02／RD-01／RD-02**。双页模式按原书规则摆放自动封面、明确指定的左右页与居中单页。声明仅横向配对的页在竖屏各自显示。页脚、翻页与缩略图定位共用同一组跨页。
- Pixel Tablet（Android 14）用六页右起固定版 EPUB 样书实测。截图的实际色块确认第 3 页在左、第 2 页在右。点第 6 页缩略图显示第 5–6 页，竖屏保留第 6 页，恢复横屏后回到第 5–6 页，再用「返回原位」回到第 4 页。[验收日志](native/android/验收/2026-12-06/fixed-authored-spread.log) · [实际双页](native/android/验收/2026-12-06/fixed-authored-rtl-pair.png)

### 竖排与混排 EPUB 设备分页（2026-12-06）

- 两份共用 EPUB 分别声明右向左和左向右翻页，包含右起竖排、横排、纯图和左起竖排四个主阅读章节。右起长段含 65 个不同的标记、组合字符、家庭表情、注音和直排数字。另有非线性脚注、跨章往返链接、宽插图和同名原书页码「8」。生成器产出相同字节供 macOS、iOS/iPadOS 和 Android 使用。[共用测试书生成器](native/tests/FormatFeed/fixtures.py)
- macOS 26.4.1 原生 WebKit 参考通过。两份书均核对主章序、非线性脚注、跨章锚点、图像占位和两个原书页码「8」。在同一双页视口把字号从 20 调到 30，右起章节由 15 页增至 29 页，保持章内 UTF-16 偏移 3983。左起章节由 3 页增至 5 页，保持偏移 626。两次布局均遍历实绘页，核对每个字符按原序出现一次，以及最后一个跨页只显示剩余页。macOS 参考视图以原文占位符显示插图，移动端另核对图片实际渲染与断页。[参考测试](native/macos/Tests/FormatFixtureTests.swift)
- iPhone 17 Pro（iOS 26.4）使用最终源码通过原生界面回归。21 pt 为 25 页，实际向右滑可从第 1 页前进。通过第二个原书页码「8」打开可见的横排原文，再通过「返回原位」回到第 2 页。跳到原书页码「23」后，以 30 pt 结束进程重开，末段显示为第 45／45 页。隔离书库的记录为第四章、UTF-16 偏移 626，与 macOS 同一样书的章内锚点一致。[iPhone 冷启动续读](native/ios/验收/2026-12-06/iPhone/epub-mixed-measured-resume.png)
- iPad Pro 11 英寸（M4，iPadOS 18.1）原生界面验证两种书脊方向的双页往返、横竖章节衔接和图库页。最终源码重跑左至右翻页样书，以 30 pt 冷启动后恢复到显示实际插图的第 24／28 页。修复了 WebKit 页面冷启动超时后持续白屏的问题。测量改在当前阅读窗口进行，超时会重试并保留原文锚点，连续滚动可按原文位置继续读。iOS 18.1 最终布局套件 56 项首轮通过，另 1 项固定版 EPUB 缩略图因超时在同源码下单独重跑通过。[iPad 纯图页冷启动](native/ios/验收/2026-12-06/iPad/epub-mixed-measured-beacon.png)
- Android 8（WebView 58）和 Android 14 各验证了 RTL、LTR，两台设备均从 21 sp 放大到 33 sp，再把窗口收窄约两成。Android 14 的全书页数依次为 45、95、163，三次保存的原文锚点均为分段 9、段内 UTF-16 偏移 573。Android 8 全书页数依次为 31、67、101，原文锚点保持分段 9、段内偏移 442。两端用系统触摸验证正反翻按书脊方向，逐页核对竖排可见正文及实际图片，并验证章内双页分组、原书页码、脚注、精确跳转与返回。Android 8 另修正旧系统在布局遍历期间移除测量视图引起的崩溃。Android 15 通过横排测量分页、EPUB 读屏、旧注音位置恢复及原生核心回归。[Android 逐端结果](native/android/验收/2026-12-06/vertical-pagination/)
- 本轮保留两张移动端实测截图、可再生样书和已校验的移动候选包。已清理当轮隔离应用与临时构建缓存。移动实测使用模拟器，正式签名和真机验收待完成。

### EPUB 原书阅读方式（2026-12-06）

- **FMT-02b／RD-01a／RD-02a**。原书可以要求设备分页、逐章独立滚动或连续滚动。章节级设置覆盖全书设置，`flow-auto` 恢复阅读器默认行为。只有相邻且书写方向一致的连续滚动章节在同一滚动区域衔接。竖排沿字列方向滚动，固定版保留原稿页。Windows 对照用例另验证每本书可以保存独立的用户选择。[EPUB 规范](https://www.w3.org/TR/epub-33/#flow) · [阅读系统规范](https://www.w3.org/TR/epub-rs-33/#flow) · [Windows 对照用例](native/tests/ReaderMixedFlowRtlSmoke.cs)
- 横排和日文竖排两本共用样书包含相同的六个主章和一份非线性脚注。macOS arm64 共用解析器核对全书声明、章节覆盖、`flow-auto`、六个原书页码和双向跨章链接。横排第二、三章的原文锚点分别为 UTF-16 偏移 1560、1540，日文对应位置均为 767。固定版样书带有全书及章节级滚动声明，解析后仍有两张原稿页。macOS 原生冒烟套件另有 127 项通过。[样书生成器](native/tests/FormatFeed/fixtures.py) · [共用解析测试](native/macos/Tests/FormatFixtureTests.swift)
- iPhone 17 Pro（iOS 26.4）用原生 XCUITest 验证横排实际向上滚入第二章，独立滚动章在反复滚动后仍保留边界，经「下一章」进入分页章并能反向返回。日文样书通过实际向右滑滚入第二章，从原书页码「29」跳到独立滚动章，结束进程后重开仍显示同一列原文。隔离书库核对第三章、UTF-16 偏移 767。[日文原书第 29 页冷启动](native/ios/验收/2026-12-06/iPhone/epub-authored-vertical-resume.png)
- iPhone 17 Pro 的最终源码复测修复刚跳转再切换排版时原文位置被页首覆盖的问题。进入横排样书原书页码「29」，切到单页并结束进程重开，核对第 14／32 页确实显示目标段落。切回自动后回到独立滚动。两次均在隔离书库确认第三章、UTF-16 偏移 1540。[横排单页冷启动](native/ios/验收/2026-12-06/iPhone/epub-authored-single-page-resume.png)
- 最终源码另在 iPhone 16 Pro（iOS 18.1）通过 57 项原生布局回归，在 iPad Pro 11 英寸（M4，iPadOS 18.1）通过 3 项针对性测试，覆盖原书设置与书籍设置优先级、日文连续列的实际 WebKit 可见位置、不同阅读区宽度重开，以及下载预览入库保留手动选择、另一册独立使用自己的设置。
- Android 8.0、14 与 15 的日文样书均在原生应用中以系统触摸跨入第二章，核对目标字形实际出现在屏幕上，再通过书内链接进入独立滚动章并返回。覆盖原书分页章节、`flow-auto`、单册切换单页及重开，保留第三章的本地分段 4、UTF-16 偏移 767。Android 8.0 的 WebView 58 已修复竖排跳转白页，竖排字列在正文内横向滚动，窗口保持水平。修复版结束进程后直接启动，截图可见原书第 29 页和同一竖排原文。[Android 8 冷启动](native/android/验收/2026-12-06/epub-authored-vertical-android8-resume.png) · [修复前白页](native/android/验收/2026-12-06/authored-flow/api26-vertical-cold-blank.png) · [CSS 书写模式规范](https://www.w3.org/TR/css-writing-modes-3/#principal-writing-mode)
- Android 8.0 另将同一样书改为左起竖排和左至右书脊。实测向左滑跨章，原书页码、链接往返、切换布局和重开均保留分段 4、段内 UTF-16 偏移 767。[左起竖排复测](native/android/验收/2026-12-06/authored-flow/api26-vertical-left-fixed.log)
- Android 8.0 与 Android 14 的横排样书通过连续跨章、独立章节边界、书内链接、布局覆盖和重开，核对本地分段 7、UTF-16 偏移 338。一台缺少系统 WebView 的 Android 8.0 模拟器验证能显示可选中的日文原文，并可按章前进。使用 Android 测试运行器的 `-e authored_epub_flow horizontal` 或 `-e authored_epub_flow vertical` 可复跑。Android 14 的既有横排和竖排设备分页用例复验通过，Android 15 原生核心回归通过。[Android 验收结果](native/android/验收/2026-12-06/authored-flow/)
- iOS/iPadOS 和 Android 的未签名候选包已更新并校验归档。移动端实测使用模拟器，真机验收仍待完成。隔离测试应用和临时构建目录已清理，保留测试记录和画面。

### iOS/iPadOS 流式正文双指缩放（2026-12-06）

- **RD-03b**。TXT 和流式 EPUB 可在正文双指捏合。双指移动时以手势起点为基准预览大小，松手后提交字号并按原文锚点重排。固定版仍使用原稿缩放。测试覆盖单页、双页及原书分章滚动。
- iPhone 16 Pro（iOS 18.1）的 TXT 实际双指放大由 21 pt 变为 29 pt，阅读位置由第 20／32 页变为第 32／51 页。结束进程再打开后核对持久化字号，并保留第一章 UTF-16 偏移 8866。同一源码通过 58 项原生布局测试。
- iPad Pro 11 英寸（M4，iPadOS 18.1）在日文竖排双页中实际双指放大再缩小，字号依次为 21、28、20 pt，设备页数依次为 17、26、16。画面始终显示原书第 23 页的原文，书库保存第四章 UTF-16 偏移 626。[iPad 双页放大](native/ios/验收/2026-12-06/iPad/epub-body-pinch-28pt.png)
- iPhone 17 Pro（iOS 26.4）横排 EPUB 独立滚动章的 3 项界面测试通过。双指放大从 21 pt 到 28 pt，再缩小至 20 pt。修复缩小后返回书库的布局卡住问题，缩小后可返回并结束进程、重开原章。最终设置仍为 20 pt，书库保持第三章 UTF-16 偏移 1540，画面可见原书第 29 页和该处正文。[iPhone 分章滚动冷启动](native/ios/验收/2026-12-06/iPhone/epub-authored-horizontal-pinch-resume.png)

### Android 流式正文双指缩放（2026-12-06）

- **RD-03b**。TXT 和流式 EPUB 在正文接收 Android 原生双指手势。手势期间预览 12–44 sp 的正文字号，最后一指抬起后提交字号并按原文位置重排。系统取消手势会还原预览。实测修复了系统检测器在双指过近时提前停止回调、字号停在 33 sp 的问题。[Android 手势检测源码](https://raw.githubusercontent.com/aosp-mirror/platform_frameworks_base/android-8.0.0_r1/core/java/android/view/ScaleGestureDetector.java)
- Android 8.0 的 WebView 58 修复日文独立滚动章内的横滑误翻章。真实触摸从原书第 29 页滑动后，留在同一章和同一 WebView，滚动坐标从 935 变为 766，分段 4 的 UTF-16 偏移从 767 更新为 779。点按「下一章」仍可进入后续分页章。[修复前记录](native/android/验收/2026-12-06/authored-flow/api26-isolated-vertical-swipe-before.log) · [修复后记录](native/android/验收/2026-12-06/authored-flow/api26-isolated-vertical-swipe-fixed.log)
- Android 8.0、14 和 15 分别用系统双指事件验证 TXT、横排 EPUB 和日文竖排 EPUB，三种正文均从 21 sp 放大到 44 sp，再缩小到 12 sp。每次核对实际绘制的文字和保存的原文锚点。横排保留分段 7、UTF-16 偏移 338，竖排保留分段 4、偏移 767。每轮都验证了第二指先抬起时设置保持、取消手势后的恢复，以及竖排目标字形的屏幕像素。[Android 双指验收日志](native/android/验收/2026-12-06/body-pinch/) · [Android 14 竖排 44 sp](native/android/验收/2026-12-06/android14-epub-vertical-body-pinch-44sp.png)
- Android 8.0 对缩到 12 sp 的日文 EPUB 结束进程并重新启动。原生窗口显示原书第 29 页和目标原文，重启前后隔离书库均为分段 4、UTF-16 偏移 767。Android 15 另通过固定页缩放、书内链接及原生核心回归。[冷启动日志](native/android/验收/2026-12-06/body-pinch/api26-process-relaunch.log) · [Android 8.0 冷启动画面](native/android/验收/2026-12-06/android8-epub-vertical-body-pinch-resume.png)

### 多语言 TXT 与 EPUB 原生验收（2026-12-06）

- Windows 原生阅读器用五份横排 EPUB 核对 SQLite 续读记录，简中、英文、韩文、繁体和阿拉伯文均在对应 UTF-16 偏移保存唯一原文。后续用同一份英文 EPUB 原文件和 Windows 实际导出 JSON，修复了 Windows 分页书签漏写原句，以及 iOS/iPadOS、Android 和 macOS 共用解析器拒绝附带 Windows 分页坐标的问题。移动端按指定章节中的唯一原句恢复位置。两台 Apple 模拟器均恢复到第二章 UTF-16 偏移 4124，Android 15 模拟器恢复到分段 7、偏移 339。重复导入各保留一条书签，再导出时保留同一原句。[Windows 源导出](https://github.com/matthewdailytools/seareader/actions/runs/47636482057/job/146040738519) · [实测记录](native/tests/epub-exchange-roundtrip-2026-12-06.log)

六种正文各制作一份 TXT 和 EPUB，共十二份。用 `python3 native/tests/FormatFeed/multilingual_fixtures.py <输出目录>` 生成样书和首段、第二章、末段的对照清单。[样书生成器](native/tests/FormatFeed/multilingual_fixtures.py)

本轮 Release 复跑覆盖 Windows 原生托管桌面、Android 15 Pixel 6 模拟器，以及 iOS／iPadOS 26.4 的 iPhone 16 Pro 和 iPad Pro M4。每个环境均通过十二份样书的可见末段与重开。Windows 与两台 Apple 模拟器另核对第二章，Windows 另通过两份日文混合横竖排样书。Android 从系统文件选择器导入，删除 Downloads 源文件并结束进程后重开同一末页。macOS 当前源码通过 127 项冒烟检查，十二份样书的可见窗口实测见本节既有记录。移动真机仍待测。[Windows 复跑](https://github.com/matthewdailytools/seareader/actions/runs/47747851614/job/146393666587) · [Android 日志](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log) · [iOS／iPadOS 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

同一 EPUB 的 iOS 和 Android 实际再导出文件已由 Windows 原生读取器导入。两份均重开显示英文末段，书签都解析到 Windows 第二章 UTF-16 偏移 4162，分别导入两次仍只有一条书签。同一源码的首次 Windows 回归在阿拉伯文 TXT 等待正文时超时，重跑通过十二份样书和往返。[Windows 回读](https://github.com/matthewdailytools/seareader/actions/runs/47637398407/job/146044700036)

Windows 的 TXT 末页回归改用完成分页后与页码控件共用的跳转路径。托管桌面实测六份 TXT 均到达最后一个索引页，阿拉伯文第 31 页可见末段、字形排列从右向左，重开后仍见同一末段。同轮十二份共享样书全部通过。[Windows 回归](https://github.com/matthewdailytools/seareader/actions/runs/47759081993/job/146429091911)。

| 正文语言 | TXT 样书 | EPUB 样书 |
| --- | --- | --- |
| 简体中文 | UTF-8 中文正文 | 横排中文、章节目录和原书页码 |
| 英语 | UTF-8 英文正文 | 横排英文、章节目录和原书页码 |
| 韩文 | UTF-8 韩文正文 | 横排韩文、章节目录和原书页码 |
| 繁体中文 | 无 BOM 的 Big5 正文 | UTF-8 繁体正文、章节目录和原书页码 |
| 日文 | UTF-8 横排日文 | 右起竖排，含注音、直排数字和跨章 |
| 阿拉伯文 | UTF-8 阿拉伯文，混排拉丁字母及数字 | 阿拉伯文段落从右向左，书脊声明 `rtl`，用左侧前进 |

- Windows Server 2025 托管桌面的原生 WPF 应用使用快照 `393919076caa6efa467061fb1201ae94b3b2172d`，通过十二份样书，逐本核对开篇、第二章、末段和重开续读。Big5 验证自动识别、手动改码并重开。日文 EPUB 核对实际 WebView2 竖排、注音和直排数字，左侧前进、右侧返回，在第二章第 11 页重开时保持字面和滚动位置。阿拉伯文核对 TXT 字形坐标及 EPUB 左侧前进、右侧返回。[Windows 原生运行](https://github.com/matthewdailytools/seareader/actions/runs/47604040757/job/145938488744)
- Windows 当前应用源码在 Windows Server 2025 重新打包，十二份样书均通过原生窗口开篇、第二章、末段和重开续读。Big5 保留手动改码，日文 EPUB 重开保持第二章第 11 页与 WebView2 滚动位置，阿拉伯文 EPUB 左缘前进、右缘返回通过。这轮覆盖合入 EPUB 交换和书签改动后的阅读流程。交换文件的专项往返另行验收。[Windows 原生复跑](https://github.com/matthewdailytools/seareader/actions/runs/47632753443/job/146028818563) · [验收摘录](native/tests/windows-multilingual-2026-12-06.log)
- Windows 在移动验收分支的当前原生源码重新打包。首轮韩文 TXT 已解码末段，但等待末段进入读区时超时。相同提交重跑后 12 份样书均通过开篇、第二章、末段和重开，首轮超时原因尚未确认。[首轮](https://github.com/matthewdailytools/seareader/actions/runs/47673385609/job/146157522410) · [通过的复跑](https://github.com/matthewdailytools/seareader/actions/runs/47673385609/job/146158760653)
- macOS 26.4.1 在本机原生窗口和隔离书库通过十二份样书。核对实际正文、顺翻和反翻、重开续读、第二章和末段。Big5 从自动识别和手动选码两个入口复测，强制选 GB18030 时重现乱码，改回 Big5 后恢复正确正文并在重开时保留。日文 EPUB 验证同一列字形从上到下，截图核对注音和直排数字，从左侧前进。阿拉伯文 TXT 与 EPUB 均核对行内字形从右到左，EPUB 另验证从左侧前进、返回。简中两份和日文 EPUB 的首次窗口自动化有超时，调整焦点与页面等待后在同一构建重跑通过。[日文竖排](native/macos/验收/2026-12-06/ja-vertical-epub.png) · [阿拉伯文](native/macos/验收/2026-12-06/ar-rtl-epub.png)
- 同一台 Mac 的 arm64 格式和阅读冒烟套件另有 151 条通过记录，涵盖精确 CRLF 解码、两个 14 MiB TXT、PDF、EPUB、WebKit 竖排与跨章定位。
- macOS 26.4.1 使用当前源码的 arm64 Debug 原生应用与隔离书库复跑十二份样书。每本通过可访问性树核对开篇、前后翻页、第二章、末段和重启后的同一末页。日文 EPUB 复跑在切入第二章后等待 WebKit 刷新可访问正文，再核对第二章首段与第 8 页末段。[macOS 当前源码实测](native/macos/验收/2026-12-06/multilingual-current-macos.log)
- iPhone 16 Pro（iOS 18.1）原生 XCUITest 的十二份样书全部通过，逐本检查实际可见的正文、翻页后的新原文、结束进程后相同的正文与页码。日文 EPUB 核对可见竖排和注音，实际滑动从第 1 页到第 2 页。阿拉伯文 EPUB 的左侧前进、右侧返回均通过。
- iPhone 16 Pro（iOS 18.1）在流式双指缩放合入后重新验证十二份样书的开篇、第二章、末页和冷启动续读。阿拉伯文 TXT 与 EPUB 分别重开到第 20／20、16／16 页。EPUB 实际点按左缘前进、右缘返回，并核对 `SeaReader B12` 和 `٤٢`。无 BOM 的 Big5 TXT 自动打开后可直接阅读，手动切换至 GB18030 再改回 Big5 后，冷启动保持第 2／16 页和保存的 `big5` 编码。韩文和阿拉伯文 TXT 通过翻页查看第二章，当时的自动目录规则尚未覆盖这两份 TXT 的标题格式。[iOS/iPadOS 当轮日志](native/ios/验收/2026-12-06/iPhone/multilingual-current-ios18.log)
- iPhone 17 Pro（iOS 26.4）在实际排版面板把 Big5 TXT 改为 GB18030，验证正确繁体正文消失，再手选 Big5 验证正文恢复。翻到第 2 页后结束进程，重开保持原文和页码。隔离书库内保存 `big5`、页序号 1 和原文 UTF-16 偏移 178。
- iPhone 16 Pro 和 iPad Pro 11 英寸 M4 在 26.4 Release 模拟器中，将无 BOM 的 Big5 TXT 从末页手动改为 GB18030，再改回 Big5。两端均恢复正确末段，冷启动后保留同一页码与书库中的 `big5` 和 UTF-16 位置。iPad 双页恢复到第 9–10／10 页。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- iOS/iPadOS 26.4 Release 实际点按日文竖排 EPUB 和阿拉伯文 EPUB 页缘。两份样书都从左侧前进、右侧返回，核对 iPhone 单页由第 1 页到第 2 页、iPad 双页由第 1–2 页到第 3–4 页，以及返回后的开篇正文。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- iOS/iPadOS 修复竖排选字时点页缘导致误翻页。iPhone 和 iPad 的 26.4 Release 模拟器实际长按日文 EPUB 正文，确认出现高亮操作后点左缘，两端均留在原页。退出选区后左缘前进、右缘返回恢复正常，阿拉伯文 EPUB 也通过页缘回归。[选字实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 已重建含竖排选字修复的 iOS/iPadOS 未签名 ZIP 和 IPA，SHA-256 分别为 `76da1cc9c1bcbf1bee280d1bc295acbafdf39313c2b5c8b1863ae30c3a0d4611` 和 `04d67dc8f49f0c103f8d8c01e9fb0aab21d8384e6d2da93eeee5e74261201f2b`。归档内 18 个文件字节一致。主应用与分享扩展为 arm64、最低系统 18.0，真机签名安装待验收。
- iPhone 和 iPad 的 26.4 Release 横排英文 TXT、阿拉伯文 EPUB 补验实际长按选字。选区菜单出现后点前进页缘，均留在原页。选区关闭后按原读向前进及返回，日文竖排一并回归。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- iPad Pro 11 英寸（M4，iPadOS 18.1）完成十二份样书的双页翻阅和重开。日文 EPUB 从第 1–2 页滑动到第 3–4 页，两个 WebKit 页面分别完成渲染后核对原文，重开保持章号 1、章内偏移 0、页序号 2 和相同双页正文。阿拉伯文 EPUB 核对右侧为书脊首叶、左侧前进、右侧返回。
- 固定版跨页改动合入后，iPhone 16 Pro 与 iPad Pro M4 的 18.1 模拟器重新打开十二份样书，核对开篇、正反翻页、实际末段、返回原位及结束进程后重开末页。EPUB 与韩文、Big5 繁体和阿拉伯文 TXT 同时验证了第二章定位。日文 EPUB 首轮复测发现「阅读进度」中同一章名同时标记了章节入口和设备页入口，导致辅助功能无法按名称区分。设备页入口现在同时显示页码。iPhone SE 上另复验八项原生布局用例，竖排行首绘制测试按模拟器屏幕尺寸限制视口，避免在较窄设备上裁掉装有字列的区域。[iPhone 与 iPad 当轮日志](native/ios/验收/2026-12-06/multilingual-ending-matrix.log)
- iPad 日文双页截图另发现 WebKit 按每页内容宽度自动缩小。在同样的 21 px 字号下，两页网页实际缩放为 0.9256 和 0.3477。关闭自动适配后两页都为 1，长页在 417 px 的视口中保留约 1068 px 的可滚动列宽。最终构建在 iPhone 单页和 iPad 双页重测注音、直排数字、滑动翻页和重开。iPad 翻至第 3–4 页的截图与重开后逐字节一致。[iPad 日文竖排双页](native/ios/验收/2026-12-06/iPad/japanese-vertical-spread.png)
- iPhone 16 Pro 的 iOS 18.1 WebKit 另出现日文列首裁切，且划分为横排行内盒的 `2026` 在画面中落到「年」后。旧版列首字框从 24 pt 开始，实际绘制却从阅读区顶边开始。完整数字组改用 WebKit 原生竖中横并提供可读标签。需要保留部分高亮或链接的数字组保留原文节点，将内部横排定位在同一竖排字位。从 TXT 返回书库再打开该 EPUB 时，临时正文切换至正式分页仍会留下错误的绘制状态。切换时重建竖排阅读视图，并保留原文位置。对照实测将列首墨迹恢复到距顶边约 25 pt，画面显示 `と2026年` 的正确顺序。在实际窗口内运行的 WebKit 回归分别覆盖普通数字、部分高亮，以及带原文链接的部分高亮。[原生绘制回归](native/ios/Tests/MobileVerticalPaginationTests.swift)
- iPadOS 18.1 的日文双页使用横排 HTML 根节点和固定尺寸的竖排正文区，并等首次测量就绪后再显示竖排。空间不足时仍可打开可滚动正文。iPhone 最终源码复跑从 TXT 返回后打开 EPUB，首字像素行从 330 移至约 405，即时与等待后的画面均完整。iPad M4 最终源码打开第 1–2／8 页，横滑到第 3–4／8 页，跳至原书第 23 页的第 5–6／8 页，结束进程后重开同一跨页，保留第二章 UTF-16 偏移 0。iPad 首字像素行由 144 移至约 194。[iPhone 修复画面](native/ios/验收/2026-12-06/iPhone/multilingual-japanese-vertical-fixed.png) · [iPad 双页原书第 23 页](native/ios/验收/2026-12-06/iPad/multilingual-japanese-spread-original-23.png)
- iOS 在中文界面旧版会把阿拉伯文短段落靠左显示。本轮从完整原文段落确定方向，并让原生分页和 `UITextView` 使用相同设置，右起段落贴齐右页边。4 项原生回归通过，包括相邻英文段落保持左对齐，以及阿拉伯文分页从句中 `SeaReader B12` 开始时延续原段落方向。修复后在 iPhone 16 Pro 与 iPad M4 分别重跑阿拉伯文 TXT、EPUB，核对对齐、`SeaReader B12` 与 `٤٢`、翻页、反向返回和重开。[iPad 阿拉伯文双页](native/ios/验收/2026-12-06/iPad/arabic-epub-spread.png)
- Android 14 原生界面通过十二份样书，检查可见正文、翻页、章节及重开。日文 EPUB 核对竖排、注音和直排数字。阿拉伯文保留段内从左至右排列的拉丁文本，EPUB 实际向右滑从第 1 页前进至第 2 页。Big5 自动识别通过，手动从 GB18030 切换至 Big5 后也能恢复正文。TXT 目录原先仅保存原文分段的起点，本轮改为保存章标题在分段中的 UTF-16 偏移。Big5 样书跳转和重开均在原文偏移 1712，重开后可见第 16／31 页的「第二章 歸帆」。
- Android 8.0 补跑同组样书，旧版 WebView 58 核对日文竖排、注音、直排数字、目录和重开。Big5 手选后仍在偏移 1712，重开显示第 10／20 页。阿拉伯文 TXT 与 EPUB 的首行均贴齐 896 px 正文区的右缘，内嵌拉丁文本仍按从左至右排列。首次命令行注入滑动停在首页，改用屏幕坐标注入完整系统触摸事件后，应用接收了按下、四次移动与抬起，EPUB 由第 1 页前进至第 2 页，目录后重开显示第 11／20 页。
- 流式双指缩放合入后，Android 8.0 和 15 各在一轮内通过十二份样书。两端均验证 Big5 手选后保留 UTF-16 偏移 1712、日文竖排列的注音和直排数字，以及阿拉伯文 EPUB 的原生触摸从第 1 页翻到第 2 页。[Android 8.0 复跑](native/android/验收/2026-12-06/multilingual/api26-final-matrix.log) · [Android 15 复跑](native/android/验收/2026-12-06/multilingual/api35-final-matrix.log)
- 固定版跨页改动合入后，Android 8.0 与 15 再次各跑十二份原生样书。每本从书库重开后通过页码输入跳到末页，核对实际正文中的末段标记，再点「返回原位」，比较返回前后的原书页与 UTF-16 偏移。韩文、Big5 繁体和阿拉伯文 TXT 同时通过第二章目录与续读校验。[Android 8.0 末页实测](native/android/验收/2026-12-06/multilingual/api26-ending-matrix.log) · [Android 15 末页实测](native/android/验收/2026-12-06/multilingual/api35-ending-matrix.log)
- macOS、iPhone 和 Android 旧版实际打开 Big5 样书时把它识别为 GB18030，导致正文乱码。本轮增加 Big5 手选，并在确有乱码特征且 Big5 解码得到正常中文时切换自动识别。短文本或编码歧义时可手动选择。
- Windows 纯文本段落按开头的强方向文字决定基础方向，使阿拉伯文段落向右对齐，段内拉丁字母仍按原来的方向排列。阿拉伯文 EPUB 的翻页方向取自原书书脊。
- 另编译 Apple 共用的解码及阅读数据交换代码，逐字节比对十项结果。Big5、GB18030 自动和手选均通过，Shift_JIS、Windows-1252 手选通过。Windows v1 的 `big5`、`Big-5`、`CP950` 和 `Windows-950` 均恢复到同一原文位置，导出使用 `big5`。
- Android 15 手机和 Android 14 平板使用当前源码重建的 Release APK，各通过十二份样书。核对首末段、章节、前进及返回、结束进程后重开。Big5 保留 UTF-16 位置 1712，日文竖排和阿拉伯文 EPUB 从左缘前进、右缘返回。平板另通过固定版 RTL 封面与跨页测试。[本轮实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 Release 模拟器通过系统文件入口各导入十二份样书，核对 SHA-256。24 组阅读测试通过，覆盖开篇、前后翻页、第二章、末段、返回原位和冷启动续读。英语界面的 iPhone 和日语界面的 iPad 另通过 TXT 与 EPUB 的四组实际选字高亮、冷重开、删除和再次冷重开。[本轮实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

- Android 最低支持版本 8.0（API 26）使用与 Android 14／15 复跑一致的 Release APK，十二份样书全部通过。旧系统仍能显示日文竖排注音及直排数字，日文和阿拉伯文 EPUB 均通过左右页缘往返。Big5 从 GB18030 切回后恢复正确繁体正文并保留 UTF-16 位置 1712。[最低版本实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- Android 15 手机模拟器使用 200% 系统字号，经系统文件选择器导入英文、Big5 繁体和阿拉伯文的 TXT／EPUB 共六份。逐本通过页码输入跳至末页、删除 Downloads 原文件、结束进程并从书库重开，核对新进程和同一末页。Big5 TXT 末句跨第 34、35 页，按实际分页核对两部分，重开仍在第 35 页。[大字号实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 26.4 模拟器在系统最大辅助字号下各导入英文、繁体中文及阿拉伯文 TXT／EPUB 六份。12 组均通过前后翻页、第二章和按页码跳转、返回原位及结束进程后恢复末页。繁体 TXT 为旧 Big5 编码。iPhone 单页与 iPad 双页分别核对实际正文。[Apple 大字号实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 当前 Release 再次通过大字号专项。iPhone、iPad 和 Android 15 各用六份英文、Big5 繁体与阿拉伯文 TXT／EPUB 实际重开末页。阿拉伯文 EPUB 分别恢复 iPhone 第 20／20 页、iPad 第 7–8／8 页和 Android 第 34／34 页。Android 首轮文件选择器界面树读取超时，第二轮因磁盘空间不足未启动模拟器。改进界面树读超时重试，并在 Apple 临时设备清理后串行通过。
- 大字号自动化已扩至全部十二份样书。iPhone 16 Pro、iPad Pro M4 的 26.4 Release 模拟器在系统最大辅助字号下各通过十二份导入、第二章、按页码跳转、返回原位及冷启动续读。Android 15 在 200% 系统字号下通过十二份系统文件导入及末页重开。日文竖排 EPUB 重开分别显示 iPhone 第 16／16 页、iPad 第 7–8／8 页和 Android 第 45／45 页，三台均核对可见末段。
- Android 14 Pixel Tablet 的当前 Release APK 在 200% 系统字号下通过十二份样书的系统导入、末页跳转、删除下载原件及结束进程后重开。首次阿拉伯文 EPUB 检查误从同屏另一叶匹配句号。验收脚本改为在可见页面优先匹配最完整的末句后，阿拉伯文 EPUB 在第 27–28／28 页显示完整末句，重开保持同一跨页。日文竖排 EPUB 重开恢复第 34／34 页。[平板大字号实测](native/tests/mobile-release-android-runtime-2026-12-06.log)


- iPhone 单页、iPad 双页的 26.4 模拟器补测两种日文竖排列方向与从左到右的书脊。两份 EPUB 均右缘前进、左缘返回，选字时点前进页缘保持原页。原日文右至左 EPUB、阿拉伯文 EPUB 与英文 TXT 一并复跑，两台合计十组通过。[页缘实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

- Android 8.0、14 和 15 也测了这两份从左到右翻页的日文竖排 EPUB。六组通过，原生界面均右缘前进、左缘返回，并核对注音、直排数字、第二章、末段和续读。Android 15 首轮在页缘前进及末页返回入口各超时一次，同一构建单独复跑通过，超时原因待确认。 测试超时时现可记录实际触点、网页范围、可横滚状态、窗口焦点及可见控件。使用同一 APK 在 Android 8.0 和 15 并行补跑四组通过，两处超时均未复现。 Android 8.0、14 和 15 另对同两份 EPUB 各实测长按选字。第一次点右缘时关闭选区并留在第 1 页，第二次才到第 2 页。平板首轮未能激活选区，改为等待 WebView 可用并长按命中测试确认的字形后复跑通过。[Android 页缘实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- Android 修复横排正文选字时点页缘误翻页。旧 APK 的阿拉伯文 EPUB 选字后点左缘直接前进。修复后 Android 8.0、14 和 15 用英文 TXT 与阿拉伯文 EPUB 实测长按、首次点前进页缘关闭选区并留在原页、第二次前进及反向返回，六组通过。Android 15 十二份多语言样书回归通过。Release APK、AAB 已重建，APK 通过 16 KB 对齐，Release lint 为 0 错误、113 项警告。[修复实测及候选包校验](native/tests/mobile-release-android-runtime-2026-12-06.log)
- 含横排选字修复的 Release AAB 用 Bundletool 拆分，在 Android 8.0、14、15 模拟器各安装主包、arm64 和屏幕密度分包。九个已安装文件与生成拆分包 SHA-256 一致，全部通过 16 KB 文件对齐校验，并确认应用不可调试。六组选字、页缘关闭选区与翻页往返均通过。 同一 AAB 在 Android 8.0、14、15 拆分安装后通过通用原生回归。Android 8.0 与 14 另通过本地 HTTP 下载、取消、异常响应和断流续传，服务器均返回 206，续传文件与原始 EPUB 字节一致。[拆分安装实测](native/tests/mobile-release-android-aab-2026-12-06.log)

- 修复 iOS/iPadOS 18.1 原生横排选字时点页缘误翻页。阿拉伯文 EPUB 实测由选字后误到第 2 页改为先关闭选区、留在原页。26.4 通过系统菜单回调区分已关闭菜单但仍保留的范围，避免拦住下一次正常翻页。iPhone 和 iPad 在 18.1、26.4 各完成日文竖排三种样书、阿拉伯文 EPUB 和英文 TXT，合计二十组通过。已更新未签名 ZIP 与 IPA，二者的 18 个应用文件逐字节相同。[Apple 实测与归档校验](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 选区修复后，使用同一 Release 构建依次在 18.1 和 26.4 的 iPhone 和 iPad 模拟器复验高亮，共八组通过。iPhone 为英语界面，iPad 为日语界面。两种文件均通过长按选字、从系统菜单保存高亮、冷启动重开读取、删除及再次冷重开。[高亮回归](native/tests/mobile-release-apple-runtime-2026-12-06.log)

- 修复 iOS/iPadOS 混合排版 EPUB 未声明书脊方向时的页缘翻页。旧版在横排第一章后的右起竖排第二章点左缘，由第 7 页退到第一章第 6 页。修复后 iPhone 左缘前进到第 8 页、右缘回第 7 页，iPad 双页由第 5–6 页到第 7–8 页再返回。两端从目录进入第二章后验证选字时保持原页，另复验书脊指定方向的日文、阿拉伯文 EPUB 和英文 TXT，合计 12 组通过。已更新未签名候选包。[实测与包校验](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- iPhone 和 iPad 的 18.1 模拟器各补跑六份样书。混合 EPUB 从目录到第二章后，iPhone 第 7 页左缘前进到第 8 页，iPad 第 5–6 页到第 7–8 页，均从右缘返回。选字期间保持原页。iPad 首轮长按未触发选区，经重新获取可见文字位置后复跑通过。合计十二组通过。[18.1 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- iOS/iPadOS 18.1 和 26.4 用同一 Release 构建补验混合样书的横排第一章。右缘前进、左缘返回，iPhone 从第 1 页到第 2 页再返回，iPad 从第 1–2 页到第 3–4 页再返回。随后从目录进入右起竖排第二章，核对相反的页缘方向及选字期间保持原页。四种运行配置各通过六份样书，共 24 组。[Apple 逐章实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- Android 8.0、14、15 在单页模式用同一份混合排版 EPUB，从目录进入右起竖排第二章，左缘前进、右缘返回，并核对第二章开篇正文。另复跑两份明确声明从左到右的日文竖排 EPUB 的翻页与选字，共九组通过。随后用相同 Release 在三种模拟器配置补验同书的横排第一章，右缘从第 1 页到第 2 页、左缘返回第 1 页并重新显示开篇，再由目录进入第二章验证相反方向，三种配置均通过。[Android 实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- macOS 与 iOS/iPadOS 共用 EPUB 翻页方向规则。书脊声明优先，未声明时按当前章节的排列方向翻页。macOS 原生窗口用三份日文 EPUB 实测方向键往返，两个明确 LTR 的竖排样本用右键前进，RTL 样本用左键前进。macOS 冒烟 158 项及双页、连续滚动窗口回归通过，iOS/iPadOS 26.4 各六组通过，未签名 iOS 通用设备构建通过。[Apple 共用规则实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

- Android 修复未声明书脊方向的 EPUB 从右起竖排切到横排后仍沿用第一章方向的问题。Android 15 旧版从横排第 8 页点右缘退回竖排第 7 页。修复后实际到第 9 页，点左缘回第 8 页并核对开篇。Android 8.0、14、15 均实测两个混合章序和两份明确 LTR 的竖排书，合计十二组通过。Android 15 首轮修复版测试进程崩溃，同一 APK 隔离复跑通过。混合样书实测使用单页。[Android 修复实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- Android 14 平板用同一 Release APK 补验两种混合章序的双页模式。横排章开篇在左页，右缘前进；右起竖排章开篇在右页，左缘前进。两份样书的第一章均在第 1–2 页和第 3–4 页之间往返，第二章均在第 6–7 页和第 8–9 页之间往返。返回后再次核对开篇所在页及正文，另通过四组单页对照。[Android 平板实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- iPhone 与 iPad 的 26.4 Release 模拟器复验两种混合章序。先竖排后横排的样书，第一章左缘前进，第二章右缘前进。第二章 iPhone 由第 9 页翻到第 10 页再返回，iPad 由第 5–6 页到第 7–8 页再返回。iPad 核对两份混合样书竖排开篇在右页、横排开篇在左页。十四组方向与选字测试通过。18.1 并行测试在系统启动和文件交接阶段停止。随后单独运行 18.1，iPhone 和 iPad 各通过七份样书，两个混合章序均核对两章的页缘方向及选字。先竖排后横排的样书，第二章仍为 iPhone 第 9→10→9 页、iPad 第 5–6→7–8→5–6 页；iPad 再次核对竖排开篇在右页、横排开篇在左页。[Apple 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

- Windows 用同一组混合样书在 Windows Server 2025 的原生便携版窗口实测。两种章序共四章均通过，横排右缘前进、右起竖排左缘前进，并核对回到开篇原文。两份竖排章还核对了 WebView2 实际列位移与恢复。原十二份多语言样书也通过。[Windows 实测](native/tests/windows-multilingual-2026-12-06.log) · [GitHub Actions](https://github.com/matthewdailytools/seareader/actions/runs/47720388935)

- macOS 26.4.1 用同一组混合样书验证实际方向键。两种章序共四章均通过章内第 1→2→1 页往返。横排用右键、右起竖排用左键前进，第一章末页可用当前章的前进键进入第二章第 1 页。验收脚本调整为先向测试应用发送打开文件事件，再等原生阅读窗口出现，解决此前等待书库窗口超时的问题。原双页与连续滚动窗口回归也通过。[macOS 实测](native/macos/验收/2026-12-06/multilingual-current-macos.log)

- 从当前源码重建移动端未签名候选包。iOS ZIP 与 IPA 的 18 个应用文件逐字节一致，主应用和分享扩展均为 arm64、最低 18.0。Android APK、AAB 完整性与 APK 16 KB 对齐通过，Release Lint 为 0 错误、113 警告。同一 AAB 在 Android 15 手机与 Android 14 平板各安装三个拆分包，逐个核对设备端哈希与对齐，共通过十组翻页与选字相关用例。Android 15 首轮有一组竖排长按超时，隔离复跑通过。[候选包与拆包实测](native/tests/mobile-release-2026-12-06.log)

- Android 竖排选字自动化改为在可见且命中检测通过的日文字形中央长按，并在点页缘前确认 WebView 选中了非空原文范围。Android 8.0、14、15 各通过两份日文竖排样书，首次点页缘只关闭选区，第二次才前进。另通过八组混合排版单页和双页对照。[Android 原文选区实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- 当前 Android Release APK 在 Android 8.0、14、15 各复跑十二份 TXT／EPUB。36 组核对开篇、翻页、第二章、阅读活动重开及末段，Big5 三端均核对换码后保留 UTF-16 偏移 1712。平板另通过固定版右起跨页。Android 8.0 另通过十二份样书的系统文件选择、结束进程、删除下载目录原文件和末页冷重开。修正了测试脚本在旧文件选择器仍停留时的点按处理。同一候选包随后在 Android 15 手机和 Android 14 平板分别补跑十二份样书的系统文件选择与冷启动续读，全部通过。平板日文竖排 EPUB 恢复第 10／10 页，阿拉伯文 EPUB 恢复第 9–10／10 页，均确认末段可见。[完整多语言实测](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)

- iPadOS 修复双页冷启动续读后正文移出视口的问题。旧版韩文 EPUB 页脚恢复第 7–8 页，但末句超出屏幕顶部。修复后根据当前正文高度校验保存的像素位置，超出时按原文锚点恢复，并在正文缩短时校正滚动范围。iPadOS 26.4 原断言复跑通过，十二份样书及两组高亮回归全部通过。 iPadOS 18.1 单独复跑也通过十二份样书及两组高亮。韩文 EPUB 冷启动仍恢复第 7–8 页，并确认末句在屏幕内。同一修复版模拟器构建在 iPhone 最大辅助字号通过六份样书续读，未签名设备 ZIP 与 IPA 已重建并核对 18 个文件一致。[Apple 实测及候选包](native/tests/mobile-release-apple-runtime-2026-12-06.log)

- Android 8.0、14、15 用同一候选 APK 补测两种混合章序的系统触摸滑动。横排章左滑前进、右滑返回，右起竖排章右滑前进、左滑返回，核对和点页缘到达同一页、返回后开篇正文可见。单页及 Android 14 平板双页共八组混合样书通过，另有六组明确 LTR 的竖排对照通过。Android 15 首轮的一项对照分页等待超时，隔离重跑通过。[Android 手势实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

- iOS/iPadOS 18.1 与 26.4 以同一 Release 模拟器构建补测两种混合章序的实际触屏滑动。iPhone 单页与 iPad 双页中，横排左滑前进，右起竖排右滑前进，反滑恢复原页及开篇正文。两章均核对与页缘点按相同的目标页。八组混合样书及二十组方向与选字对照通过。[Apple 手势实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

- 本轮已清理隔离书库、模拟器验收应用和测试用户、生成的临时样书及构建缓存。移动端以模拟器验收，保留样书生成器、关键实测截图和已校验的候选包。移动真机与正式签名待验收。

### 韩文与阿拉伯文 TXT 自动目录（2026-12-06）

- iOS/iPadOS 与 macOS 的共享识别器，以及 Android 原生识别器，支持韩文「제2장 …」和阿拉伯文「الفصل الثاني: …」「الفصل ٢: …」式章标题，目录仍使用 UTF-16 原文位置。iPhone 16 Pro 的两项原生 XCTest 覆盖缩进、CRLF、全角和阿拉伯数字、正文误识别防护及分页映射。macOS 的 127 项冒烟检查通过。[iPhone 原生测试](native/ios/验收/2026-12-06/iPhone/localized-txt-contents.log)
- Android 8.0 和 15 从阅读器的目录选中两份样书的第二章，验证标题可见与重新打开的位置。Android 8.0 的韩文和阿文分别回到第 10／20 和 13／25 页，Android 15 分别回到第 10／19 和 12／24 页。Android 15 另验证 Big5 手选编码后保留 UTF-16 偏移 1712。[Android 原生界面记录](native/android/验收/2026-12-06/localized-txt-contents/)

### 书库格式筛选与 EPUB 作者段落方向（2026-12-06）

- **LIB-02a／LIB-02b 书库格式筛选。** 在书库原生工具区选择全部格式或库内已有的格式，可叠加分类、收藏、搜索和排序。系列总览只显示有匹配卷册的系列，并按匹配卷册计数。普通标签切换保留选择，首页「查看书库」进入全部格式。iPhone SE 和 iPad M4 分别验证混合格式系列的两卷、PDF 无匹配系列、TXT 一卷及首页重置。Android 8 的隔离测试应用及 Android 14 的原生应用均通过收藏、标题排序、搜索、普通标签切换、阅读返回和冷启动续读后的书库定位。[iPad 原生格式筛选](native/ios/验收/2026-12-06/iPad/library-format-filter.png)
- iPhone SE 与 iPad M4 实测叠加自定义书架、TXT 筛选、书名排序和搜索，从第 8 本打开阅读后返回，冷启动续读再退出仍定位到该书和原搜索。iPhone 通过手势展开搜索栏后核对保存的搜索词。两端切到 EPUB 显示空结果，切回全部格式恢复条目。
- **FMT-02a／FMT-02b iOS/iPadOS 横排 EPUB。** 读取正文容器和各段落的 HTML `dir`，内联与书内 CSS 的 `direction` 通过现有样式优先级处理。分页与原生正文使用同一段落方向，段落在页中间截开时仍按原文方向排版。iPhone 16 Pro（18.1）用 EPUB 夹具核对七段实际 TextKit 行边界与对应原文锚点，覆盖从根节点继承、`ltr`、`rtl`、`auto`、嵌套及 CSS `!important` 覆盖。重新分页后逐页拼回原文，并从末段锚点找到对应设备页。整套原生布局回归 54 项通过，包含 TXT 夹排续页、横排 EPUB、固定版原稿和 WebKit 竖排。[共用夹具生成](native/tests/FormatFeed/mobile_fixtures.py)
- macOS 共用文档解析器改动后，arm64 格式与阅读冒烟套件的 151 项检查全部通过。两个 14 MiB TXT 均先显示首屏，随后验证完整分页和末段连续性。并行构建和模拟器运行期间的单轮完整分页约为 308.5 秒和 123.5 秒，另按统一规程测量性能。
- **FMT-02b 后续验收。** 双页与窄窗口重排见上文「竖排与混排 EPUB 设备分页」。作者声明的跨章方式与 Android 8 白页修复见「EPUB 原书阅读方式」。真机旋转和系统分屏仍需复验。
- 候选包重新构建并核对 SHA-256 与归档完整性。已清理本轮隔离测试应用、用户及临时构建缓存，保留原生截图和验收结果。移动界面结果来自模拟器。

### 12 月 6 日移动端完整回归

- iPhone 16 Pro、iPad Pro 11 英寸（M4，18.1）及 iPhone 17 Pro、iPad Pro 11 英寸（M5，26.4）各通过 124 项 XCTest，零失败、零跳过。普通 HTTP 书源、断流与异常响应、真实 KindleGen 混合书和 Android 跨页 TXT 交换均启用。核对四份重新导出的 TXT 标注与 Android 原始交换文件的引文、笔记、颜色和定位一致。
- Android 8.0 与 15 使用匹配 Release 覆盖的仪器测试 APK。主应用和测试 APK 均采用本机测试签名。两端通过原生回归与本地下载故障用例，结束后恢复 Debug 主应用及测试 APK。README 已记录匹配构建命令。
- 关闭本地夹具服务，恢复模拟器原有交换缓存与 iPadOS 26.4 的关机状态，并清理临时签名和构建缓存。正式签名及真机验收待完成。

### 移动端原生整套回归（2026-12-06）

- 当前源码在 iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）各执行 124 项 XCTest，122 项通过、零失败。两端各跳过需单独提供的 Android 跨页 TXT 导出和真实 KindleGen 混合书样本。本地书源正常下载、入库，以及下载中断、恢复和异常响应测试均启用并通过。
- Android 8.0 和 15 使用当前 Debug APK 与仓库原生仪器测试运行器，执行书库、格式、阅读与数据交换回归，并通过本地普通下载、中断及恢复用例。测试结束后关闭两项本地夹具服务并清除临时目录。

- 补跑上述两项外部夹具。iPhone 16 Pro、iPad Pro 11 英寸（18.1）和 iPhone 17 Pro（26.4）各通过两项，零失败、零跳过。KindleGen 使用下文已记录 SHA-256 的真实混合书。三端重新导出的引文、笔记、颜色和 Windows-1252 字符范围均与 Android 原导出一致。Android API 26、34、35 分别回读三份文件，均通过跨页标注合并及单条保留校验。恢复模拟器原有夹具，关闭测试服务并清理本轮临时目录。

### 移动端干净检出复验（2026-12-06）

- 从当前 Git 已跟踪和未忽略的源码复制到独立目录，重新生成测试书与 Xcode 工程。修复 Xcode 测试构建对可选 KindleGen 文件的硬依赖，并将 Android 导出的 PDF 高亮夹具纳入 iOS 测试资源。iPhone 16 Pro（18.1）执行 122 项，109 项通过，13 项因外部样本或本地 HTTP 服务未配置而跳过。PDF 原稿、高亮区域、附注及四种颜色交换通过。
- 将已有真实 KindleGen 样本放入 Android 测试目录并重新生成夹具后，iPad Pro 11 英寸（18.1）书库测试 42 项通过，独立混合书样本用例跳过。共享 KF8 样本、NCX 样本及 HUFF/CDIC 与未压缩样本对照均通过。
- 干净目录中的 Android Debug APK 与仪器测试 APK 构建通过，安装到 Android 15 模拟器后默认原生回归通过。

### Android 回归临时数据清理

- 仪器测试退出时先等待异步偏好写入，再删除本轮专用偏好。阅读目标用例在断言失败时也执行清理。Android 8.0 和 15 模拟器均通过原生回归和本地 HTTP 下载队列故障用例。比对前后目录，两端没有新增临时偏好残留。
- 两个模拟器共清理 399 个历史测试偏好文件。清理前后逐字节核对正式阅读偏好文件和书库数据库。
- 发布复验后清理 5 台 Apple 模拟器上遗留的 14 个 SeaReader XCTest 运行器及 4 个旧 Android 测试签名 APK 和伴随文件，合计约 729 MiB。逐台核对 Apple 主应用仍安装，且书库索引 SHA-256 保持一致，当前三个移动发布归档的 SHA-256 也与发布复验记录一致。

### iOS/iPadOS 竖排 EPUB 续读回归（2026-12-05）

- 续读测试通过原生滚动视图滚动，确认 WebKit 视口已进入后续正文列后采样原文锚点。用例继续核对缩窄视口、保存书库和用另一宽度重新打开后的可见原文位置。iPhone 16 Pro（iOS 18.1）的 42 项布局测试全部通过，同一续读用例在 iPhone 16 Pro 和 iPad Pro 11 英寸（iPadOS 18.1）各连续通过 5 次。

### Android App Bundle 分包安装（2026-12-05）

- APK 和 AAB 不再带入 Windows 专用的 `SeaReader.ico`。共享备用封面图 `LibraryCovers.png` 在 APK、AAB 和基础分包中与原件逐字节一致。
- 新 AAB 通过 Bundletool 验证。针对 Android 8.0 和 15 的 ARM64 模拟器分别生成 base、arm64 和 xxhdpi 分包，每个 APK 均通过 16 KB 打包对齐检查。两组分包均使用测试签名安装，冷启动后可见原生导航。测试后恢复各设备的 Debug 安装。Release Lint 为 0 错误、108 警告。正式签名与商店分发待验收。

### 移动端完整回归与固定版缩略图

- 修复 iOS 26.4 固定版 EPUB 缩略图首次打开停留在第 1 页的问题。网格定位当前页，优先启动当前页的 WebKit 缩略图，并错峰启动其余可见页。120 页样书在 iPhone 16 Pro、iPad Pro 11 英寸（18.1）与 iPhone 17 Pro（26.4）验证第 91 页和第 1 页均显示原书颜色，可见区域外保持惰性加载。
- 两代 iPhone 与 iPad 模拟器各通过 116 项完整测试。两项依赖外部样本的跨页 TXT 交换及真实 KindleGen 混合书用例本轮跳过。本地书源与断流、异常响应、超限及重试用例具备相应夹具并通过。
- 两项外部样本已单独补验。三台 Apple 模拟器均通过 Android 跨页 TXT 导入和真实 KindleGen 混合书测试。各自导出的引文、笔记、高亮色以及 Windows-1252 下的 UTF-16 范围 1296–1306 一致，Android API 26、34、35 分别读回三份导出，通过去重并保持一条标注。Android API 35 另用同一本真实书核对两版正文和插图。样本按 [libmobi 固定版本](https://github.com/bfabiszewski/libmobi/blob/906274205c11944b628da1c553b255acb1af7c55/tests/samples/sample-multimedia.mobi) 下载并比对已有 SHA-256。
- Android API 26、34、35 以测试签名安装 Release APK 与匹配的仪器测试，三端完整回归通过。API 35 额外通过真实阅读界面竖排旧书迁移、链接与高亮用例，以及本地下载队列故障回归。测试后已恢复 Debug 安装。APK 通过 16 KB 文件对齐检查，AAB 压缩包完整性通过。 iOS 通用设备版 Release 已更新未签名候选包，主应用与分享扩展均为 arm64、最低 18.0，三语资源和 ZIP 完整性通过。

### 当前 iOS/iPadOS Release 通用回归（2026-12-07）

- 选字页缘修复后的源码用同一 Release 测试构建依次跑完 iPhone 18.1 和 iPad 26.4 原生 XCTest。各运行 144 项，分别通过 142 和 141 项，均零失败。两端跳过可选 KindleGen 实样和 Android 跨页 TXT 导出，iPad 另跳过仅适用于手机尺寸的竖排绘制用例。已修订高亮菜单断言，按当前语言检查菜单及保留的复制操作。
- 本地书源在两端均记录到 131072 字节的 HTTP 206 续传，测试还核对服务器错报 131073 时拒绝续写。书库、阅读、数据交换和 OCR 随同一套件通过。[Release 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 已补验上一轮跳过的 Android 跨页 TXT。Android 15 Release 实际导出，iPhone 18.1 与 iPad 26.4 各重复导入并再导出，保留同一原件标识、Windows-1252 的 UTF-16 范围 1296–1306、摘录、笔记和琥珀色。Android 15 回读 iPhone 导出，Android 8.0 回读 iPad 导出，两端均恢复两个原文分段并保持一条标注。[往返记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)
- 另补验真实 KindleGen 混合样本。iPhone 18.1、iPad 26.4 和 Android 15 使用同一份经 SHA-256 验证的文件，均通过 KF8 书名、正文与目录，以及 KF8 和旧版 MOBI 的原始插图检查。Apple 两端核对同一 JPEG 的哈希，Android 核对解码尺寸及像素。[实样回归](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### 当前 iOS/iPadOS 完整回归（2026-12-06）

- 当前源码在 iPhone 16 Pro、iPad Pro 11 英寸（M4）的 18.1，以及 iPhone 17 Pro、iPad Pro 11 英寸（M5）的 26.4 模拟器各通过 120 项，零跳过。提供本地 HTTP 书源、断流与异常响应、真实 KindleGen 混合书及 Android 跨页 TXT 导出夹具。
- iPadOS 26.4 首轮测试中，竖排续读用例在 UIKit 移动后过早读取 WebKit 坐标。诊断确认正文已滚动。用例改为等待 WebKit 报告位移，再断言原文锚点、缩窗和重开恢复。固定版 CSS 用例等待冷启动的 WebKit，继续核对实际渲染颜色。四台模拟器均用调整后的测试重新跑完。
- 四份 TXT 交换导出的书籍标识、Windows-1252 下的 UTF-16 范围 1296–1306、摘录、笔记和高亮色一致。Android API 26、34、35 读回来自两个 iPhone 和 iPadOS 18.1 的导出，API 35 也读回 iPadOS 26.4 的导出。每次重复导入保持一条高亮。正式签名及真机操作待验收。

### 书籍信息编辑版全量模拟器回归（2026-12-06）

- 当前源码在 iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1，以及 iPhone 17 Pro 与 iPad Pro 11 英寸（M5）的 26.4 模拟器各通过 124 项 XCTest，零失败、零跳过。使用本地 HTTP 书源和异常下载夹具、真实 KindleGen 混合书与 Android 实际导出的跨页 TXT。
- Android 8.0、14、15 原生套件均通过，覆盖真实 KindleGen、下载失败、取消、重试和写入失败恢复。Android 15 在断流后从第 512 字节请求 HTTP 206，核对完成文件与原件逐字节一致。
- 四个 Apple 导出均保留同一原书标识、引文、笔记、颜色及 Windows-1252 的 UTF-16 范围 1296–1306。Android 15 回读本轮 iPhone 导出，按原文分页恢复两段高亮，重导仍是一条标注。
- 本地服务器和生成的夹具目录随测试清理，恢复已有交换缓存和 iPadOS 26.4 模拟器关机状态。当前三个发布归档的校验值保持一致，正式签名及真机操作待验收。

### 书籍信息编辑版发布包复验（2026-12-06）

- Android 当前 APK（SHA-256 前缀 `ec809e71f8d3b747`）与 AAB（`dee97578aa5e49e5`）以测试证书安装。Android 14 使用单 APK，Android 8.0 与 15 安装从该 AAB 生成的基础、ARM64 和密度分包。三端实测冷启动、不可调试及完整原生仪器回归，含编辑书籍信息后重复导入的本机保护。测试后恢复三端原 Debug APK，并核对安装文件 SHA-256。分包 DEX、原生库和共享封面与 AAB 相应内容逐字节一致，APK 与分包通过 16 KB ZIP 对齐校验。
- Apple 当前未签名归档（SHA-256 前缀 `ee46ed4c1d71afe6`）通过完整性检查，主程序与分享扩展均为 arm64、最低 iOS/iPadOS 18.0，包含简体中文、英语和日语。当前没有可用的 Apple 签名身份，Apple 和 Android 均未连接真机。商店签名及真机交互仍待验收。
- 当前源码另以 Release 构建模拟器包，在独立 iPad Pro 11 英寸（M4，18.1）通过系统文件 URL 打开改名的 TXT。应用恢复已入库书籍的显示书名、作者和第 2 页，原件字节一致。现有 Apple 单元测试依赖可测试模块，未能直接链接未启用可测试性的 Release 模块，本次 Apple Release 运行证据为系统打开与续读冒烟测试。

### 当前 Android 发布分包（2026-12-06）

- 当前 AAB 经 Bundletool 验证并提取已签测试包，基础、ARM64、密度分包均通过签名和 16 KB ZIP 对齐检查。基础分包 DEX 和 ARM64 分包 JNI 与当前 AAB 字节一致。原 APK 和 AAB 内的两种 64 位 ABI 均通过 ELF 段对齐检查。
- Android 8.0 和 Android 15 16 KB ARM64 模拟器安装分包后，确认正式构建不可调试，并通过冷启动、原生查找与跨页 Unicode 标记、完整仪器回归和 OCR。Android 15 的 `getconf PAGE_SIZE` 返回 16384。Android 8.0 验收后恢复原 Debug 安装。
- Android 15 16 KB 模拟器从同一套 Release 分包下载翻译模型并完成英译中。无活动默认网络时，冷启动后仍能使用该模型并通过回归。商店签名与真机仍待验收。

### 当前 Android 候选包 16 KB 复验（2026-12-06）

- APK 和 AAB 的 ARM64、x86‑64 OCR 与翻译原生库通过 16 KB ELF 段对齐和字节比对。Android 15 ARM64 模拟器确认内存页大小为 16384。测试签名的原 APK 和 AAB 拆分包均通过安装、原生格式、PDF／CBZ／AZW4 OCR 和翻译测试。飞行模式下结束进程，确认无默认网络后仍能使用缓存模型英译中。x86‑64 记录为静态校验，真机待验收。[本轮记录](native/tests/android-16kb-release-2026-12-06.log)

### Android 16 KB 内存页（2026-12-05）

- Release APK 通过 Build Tools 35 的 `zipalign -v -c -P 16 4`。AAB 配置请求 `PAGE_ALIGNMENT_16K`。APK 中 arm64-v8a 和 x86_64 的 ML Kit OCR 与翻译动态库均为 16 KB ELF LOAD 段对齐。[Android 16 KB 检查依据](https://developer.android.com/guide/practices/page-sizes)
- Android 15 ARM64 独立模拟器通过 `getconf PAGE_SIZE` 确认 16384。以测试签名安装 Release APK，冷启动进入原生导航。编译匹配 Release 变体的仪器测试，覆盖 EPUB 与固定页阅读、PDF／CBZ／AZW4 OCR、数据交换等场景。调试变体先下载模型并完成英译中，随后 Release 在无活动默认网络的状态下使用缓存模型通过同一回归。两变体的 arm64 OCR 和翻译库字节一致。
- x86_64 仅检查包与 ELF 对齐，实体设备与正式签名安装待验收。

### 移动端外部夹具补验（2026-12-05）

- 上轮跳过的两项在 iPhone 16 Pro 和 iPad Pro 11 英寸 18.1 模拟器分别补跑并通过。由 Android 导出的跨页 TXT 标注经 Apple 两端各自重新导出，引文、笔记、高亮色及 UTF-16 位置 1296–1306 均一致。Android 8.0 回读 iPhone 导出，Android 15 回读 iPad 导出，均核对两个分页片段合为同一条标注。
- 真实 KindleGen 混合样本使用 libmobi 固定提交中的 `sample-multimedia.mobi`，本次文件 SHA-256 为 `a301cce8187f1f1ea9562196c46328ca75585da280d4b742827cebd4698697c9`。iPhone、iPad 和 Android 14 核对书名、正文、目录以及两种 rendition 内嵌图片。测试服务和本轮临时文件已清理。

### 移动端集成回归与候选包（2026-12-05 21:46）

- 当前源码在 iPhone 16 Pro 和 iPad Pro 11 英寸 18.1 模拟器分别通过 114 项原生测试，零失败。每台各跳过真实 KindleGen 混合样本和 Android 导出的跨页 TXT 两项，本轮未配置这些外部夹具。本地 HTTP 书源和下载故障用例均已运行。
- Android 8.0 和 15 通过原生套件与本地 HTTP 下载、队列写入失败和故障恢复验证。Android 15 另验证中断的 EPUB 发起非零 Range 请求，服务端答复 HTTP 206，续传文件与原件逐字节一致。
- 已更新含最新 KF8 样式修订的 iOS/iPadOS 未签名候选包 `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip`。主程序和系统分享扩展均为 arm64、最低系统 18.0，简中、英语和日语资源及 ZIP 完整性通过。正式签名安装和真机交互仍待验收。

### 移动端发布候选包复核（2026-12-05 21:13）

- 已用包含 iPad 书架对齐及封面文字修订的源码更新本机 iOS/iPadOS 未签名候选包 `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip`。解包核对主程序和系统分享扩展均为 arm64、最低 18.0，含简中、英语和日语。主程序声明 iPhone 与 iPad，扩展点为系统分享。ZIP CRC 通过。
- 复核含书架主题滚动修复的 Android APK 与 AAB，ZIP CRC、清单、DEX、四种 ABI 和共享封面资源通过。APK 最低 API 26、目标 API 35，APK 16 KB 打包对齐和两个 64 位 ABI 的 OCR 与翻译库 ELF 对齐通过。本次检查为包级检查。
- Xcode 未检测到 Apple 实体设备，本地代码签名身份为零。ADB 仅列出模拟器。正式签名、实体设备安装及真机交互仍待验收。

### 移动端发布候选包（2026-12-05 19:42）

- iOS/iPadOS 从当前源码完成通用设备 Release 构建。主应用和系统分享扩展均为 arm64，最低系统 18.0。已核对分享扩展标识、简中／英／日资源和压缩包完整性。本机候选包为 `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip`，尚未签名。
- Android 重新生成 Release APK 和 AAB。两包均通过 ZIP CRC、清单、DEX 和四种 ABI 校验。APK 的最低 API 为 26，目标 API 为 35。测试签名 APK 在 Android 8.0 和 15 模拟器冷启动并显示原生导航，两端随后恢复 Debug 安装。Release Lint 为 0 错误、109 警告。本机 JDK 17.0.7 首轮发生虚拟机崩溃，关闭 Gradle JVM 的分层编译后复跑成功。
- 本轮未检测到实体 iOS/iPadOS 或 Android 设备，正式签名安装和设备验收待完成。

### 移动端发布包复核（2026-12-05 17:45）

- 加入原生阅读器快捷键和顶栏查找后的 iOS/iPadOS 通用设备 Release 构建通过。主程序和系统分享扩展均为 arm64，最低 18.0，包含简中、英语和日语资源。扩展点为系统分享。此次为未签名构建。
- 已有 Android Release APK 与 AAB 均通过 ZIP CRC 检查，包含清单和 DEX。APK 最低 API 26、目标 API 35，含四种 ABI。两端当前均未检测到实体设备，正式签名安装与真机验收待完成。

### 移动端集成回归（2026-12-05 17:12）

- iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器使用同一工作区串行运行原生套件，各通过 112 项 XCTest，零失败、零跳过。覆盖本地 HTTP 书源和故障下载、真实 KindleGen 混合 MOBI，以及 Android 导出的跨页 TXT 标注。
- Android 8.0、14 和 15 从当前源码构建原生测试 APK，三端 Instrumentation 均通过，覆盖本地下载、队列写入故障和混合 MOBI。Android 15 的下载从 512 字节发起 Range 请求，服务端返回 HTTP 206，完成文件与原件逐字节一致。
- 当前 Android Release APK、AAB、Release lint 和包完整性校验通过。最低 API 26、目标 API 35。以测试密钥安装同一 Release APK，在 Android 8.0 模拟器通过系统选择器导入 PDF，核对缩略图跳转、返回原位和冷启动恢复第 2 页，随后恢复 Debug 安装。iOS/iPadOS 通用 Release 构建通过，确认 arm64 主程序及分享扩展、最低系统 18.0 和简中／英／日资源。实体设备和正式签名仍待验收。

### 移动端集成回归（2026-12-05 14:53）

- iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器串行执行当前原生套件，各通过 112 项 XCTest，零失败、零跳过。使用真实 KindleGen 混合 MOBI、Android 跨页 TXT 标注交换文件及本地 HTTP 下载故障夹具。早期并行跑测出现固定版 EPUB 缩略图加载超时和竖排续读位置未推进。竖排用例现等待 WebKit 更新视口并核对实际发生滚动，再读取已保存的原文位置，串行全量两端均通过。
- Android 8.0、14 和 15 模拟器使用当前 APK 通过原生 Instrumentation。三端实测混合 MOBI、下载失败、取消、重试和队列写入错误恢复。Android 15 的续传从 512 字节继续，服务端返回 HTTP 206，下载文件与参考文件逐字节一致。
- iOS/iPadOS Release 主程序和分享扩展均通过未签名设备构建，产物为 arm64，最低系统 18.0。Android Release APK、AAB、包完整性和 Release lint 均通过。Android 8.0 模拟器另以本机测试签名验证不可调试 Release APK 的系统 PDF 导入、缩略图跳转、返回及冷启动续读，测试后恢复 Debug 安装。真机验收仍待完成。

### 移动端发布构建与回归复验（2026-12-05 13:04）

- iPhone 16 Pro 和 iPad Pro 11 英寸 18.1 模拟器各通过 112 项独立 XCTest，零失败。常规回归各通过 107 项，另用带故障的本地 HTTP 服务补跑 5 项。覆盖实际 KindleGen 混合 MOBI 样本、Android 跨页 TXT 高亮交换及书源下载，补跑覆盖断流、取消、错误范围、超限和续传。
- Android 8.0、14 和 15 模拟器均通过完整原生 Instrumentation，并接入本地 HTTP 下载与实际 KindleGen 样本。Android 15 另通过断流、重试、取消、错误响应、超限和非零 HTTP Range 续传，续传文件与原件逐字节一致。
- iOS/iPadOS 设备 Release 编译通过，主程序与内嵌分享扩展均为 arm64、最低系统 18.0，含简中、英语和日语。Android Release APK、AAB 和 Release lint 通过，两个包的 ZIP 完整性通过，APK 最低 API 26、目标 API 35。构建为本地未签名发布产物，未连接真机。

**本轮 Release 运行复验。** iPhone SE 18.1 独立模拟器安装标准项目的 Release 模拟器构建，通过系统文件入口导入 PDF，入库副本的 SHA-256 与原件一致。界面测试从第 1 页翻到第 2 页，终止进程并冷启动后，屏幕仍显示第 2／2 页。Android 8.0 模拟器安装本机测试签名的不可调试 Release APK，从系统文件选择器导入同一样本，经缩略图跳到第 2 页并返回第 1 页，再翻到第 2 页、结束进程和冷启动，确认续读到第 2 页。测试后恢复 Android 的 Debug 安装和原设置。

### 当前移动原生回归（2026-12-05）

iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器各运行 101 项 XCTest，零失败、零跳过。测试使用本地 HTTP 书源、实际 KindleGen 混合样本及 Android 的跨页 TXT 高亮导出文件。下载用例覆盖恢复后校验完整文件、错误 Range 响应重下及取消后清理临时文件。

Android 14 和 15 模拟器复跑原生 Instrumentation，覆盖混合 KindleGen、原生阅读器、阅读数据交换、本地书源，以及下载失败、取消、重试和异常清理。Android 15 的断流夹具从 512 字节继续请求，服务端返回 HTTP 206，完成文件与原件逐字节一致。

### 移动原生回归（2026-12-04）

当前工作区复跑后，iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器各通过 100 项 XCTest，零失败、零跳过。Android 8.0、14、15 的原生 Instrumentation 全套通过。两端均接入本地 HTTP 书源与真实 KindleGen 混合样本，iOS/iPadOS 另用 Android 导出的文件验证跨页 TXT 高亮。Android 15 实测非零 HTTP Range 续传，回读文件与原件逐字节一致，并验证日文竖排 OCR 查找。当前未连接移动真机。

iPhone 16 Pro 与 iPad Pro 11 英寸（M4）在 iOS 与 iPadOS 18.1 各通过 86 项独立原生 XCTest，零失败、零跳过。使用 Android 导出的跨页 TXT 高亮、混合 KindleGen 样本及本地多格式 HTTP 书源，并验证 PDF 标注保存失败后的重试。Android 8.0、14 和 15 原生 Instrumentation 全套通过，包含混合 KindleGen、下载失败、取消、重试、断流恢复、网页误响应和超限。本轮 iOS 的 EPUB 下载测试改为按文件名选取夹具，适用于 TXT 排在首位的混合订阅。此前 macOS 共享代码冒烟回归 127 项通过。逐项验收条件和真机缺口见下文。

加入 iOS 下载续传、完整响应回退、错误范围拒绝及主动取消清理后，iPhone 与 iPad 的当前原生工程各通过 89 项 XCTest，零失败、零跳过。

### iOS 与 iPadOS 26.4 回归（2026-12-04）

当前原生工程在 iPhone 17 Pro 和 iPad Pro 11 英寸（M5）模拟器各通过 82 个独立 XCTest 用例。每台设备的默认测试通过 77 项，其余 5 项在提供夹具后补跑通过，覆盖 Android 实际导出的跨页 TXT 高亮、混合版 KindleGen 样本、本地 HTTP 书源下载和入库、失败和取消以及重启后重试。两端另通过 XCUITest 从书库打开 PDF，确认缩略图默认选中第 1 页，点按第 2 页后用「返回」回到第 1 页。部署最低版本为 iOS/iPadOS 18.0，本机可用的最旧模拟器为 18.1。真机仍待验收。

### 移动原生构建实测（2026-12-03）

测试对象是当前工作区新增原生工程的 Debug 构建，未发布。复跑命令见[移动原生工程](README.md#移动原生工程)。

- **iPhone 16 Pro 和 iPad Pro 11-inch (M4)，iOS/iPadOS 18.1 模拟器，各 21 项 XCTest 通过。** 分别验证导入同书改名去重、从私有副本重新打开、续读与收藏写回、长文本页序和字符完整性、书签笔记按原文锚点保存和删改，以及 Windows 共用 TXT、EPUB、PDF、FB2、FB2 ZIP、HTML、DOCX、ODT、CBZ、AZW4 样本解析。新增书源用例覆盖 RSS 缺标题回退和相对地址、OPDS 分页与目录、订阅去重与重开，以及本地 HTTP 下载、使用阅读器加载预览正文、独立入库和移除下载后保留书籍。预览阶段核对书库无新增。另测 HTTP 404、失败后重试、取消重试，重开后仍可查看取消状态且无完成文件。iOS 预览界面的手势与返回尚未验收。两个模拟器均启动原生首页。固定版 EPUB、竖排原稿、平板分屏、系统文件分享和真机手势尚未验收。
- **Android 14 手机模拟器。** Instrumentation 通过 TXT 完整分页、内容去重、持久化、损坏输入、PDF 双页原稿栅格、EPUB 正文顺序和页书签笔记的持久化及删改。使用系统文件选择器导入 Harbor Notes EPUB，在阅读器从第 1 页翻到第 2 页，强制结束进程并重开，从首页续读回到第 2 页。通过阅读工具记录第 2 页笔记，强制结束并重开，从第 1 页点击该笔记跳到第 2 页，再删除。原生书源页从本地 HTTP RSS 下载 EPUB，点击「加入书库」后重启核对订阅和下载记录。用另一本 TXT 样书验证预览翻页、关闭工具并返回下载队列，确认预览期间书库无记录，主动入库后删除下载仍保留书籍。另有 RSS／OPDS 解析断言，以及本地 HTTP 404、取消后重开保留队列记录、取消文件不可打开、重新下载成功的 Instrumentation 结果。Android 平板、系统分享、PDF 文本搜索和其余格式未验收。
- **macOS 共享代码回归。** `native/macos/Tests/smoke.sh` 本轮输出 127 条 PASS，覆盖原有本地书源、分页、搜索、固定页定位和导航窗口等断言。

Android 可将新任务限制在 Wi-Fi，iOS 可关闭新任务的蜂窝数据。两端更改偏好后对新下载和重试生效。Android 15 模拟器通过新增的 `wifi_queue_fixture` 仪器用例核对实际默认网络。仅 Wi-Fi 的 EPUB 任务在蜂窝网络下保持等待且不可打开；关闭限制后新建的同源任务可通过蜂窝下载，已排队任务仍等待。系统切到 Wi-Fi 后，原任务完成并可读取。扩展后的原生仪器用例在 Android 14 和 15 上分别验证取消后重试的两种策略。放开蜂窝限制后，旧 Wi-Fi 专用任务的重试可在蜂窝网络完成。改为仅 Wi-Fi 后，旧不限网络任务的重试与仍在等待的原 Wi-Fi 专用任务一起等到 Wi-Fi 可用。重开队列核对两次替换均只保留一条记录，文件名、下载地址和排序位置保持，网络限制采用重试时的设置。 Android 队列按系统原因区分等待 Wi-Fi、等待网络连接及等待系统重试；尚未调度的仅 Wi-Fi 任务显示独立的排队文案。Android 15 英语界面在蜂窝网络下实测受限任务显示 Queued (Wi-Fi only)，改为允许新任务使用蜂窝后旧任务仍保留原策略，切到 Wi-Fi 后完成。Android 8.0 下载队列回归通过。 Android 14（简中、英语）和 Android 15（日语）逐语实测本地 EPUB 断流后的「等待系统重试」提示。保持书源页面打开且不手动重试，三次请求均从第 512 字节续传，列表自行更新为已下载，预览可见 EPUB 原文。Android 8.0、14、15 模拟器使用 `resumable_queue_fixture` 验证 HTTP 断点续传。服务器在发送 512 字节后提前关闭响应，带 ETag 并只接受非零位置续传。三端系统 DownloadManager 均自动从第 512 字节发起 Range 请求，收到 HTTP 206 后，完整文件与原始 EPUB 逐字节一致并可预览。iOS/iPadOS 在响应具备强 ETag 且明确整体长度时保存有效前缀。重试带 Range 和 If-Range；验证 206 的位置、长度和 ETag 后续写。收到完整响应则重新写入，取消会清理暂存。重试遇到 HTTP 408、429 或 5xx 时保留有效前缀。iPhone 与 iPad 的 XCTest 用请求拦截验证 HTTP 503 后任务保留同一编号和前缀，切换蜂窝访问许可后重试沿用新设置，带原 Range 与 If-Range 续传并恢复完整文件。两端各通过 13 项书源测试，实际蜂窝限制仍待真机验收。iPhone 和 iPad 18.1 模拟器在首个响应中断后重建下载队列并重试，从 128 KiB 续传，另验证 ETag 变化时替换旧前缀。两端逐字节比对，并预览完整 EPUB。独立的 iPhone 16 Pro 和 iPad Pro 11 英寸 XCUITest 另在服务器发送前 128 KiB 后保持连接时终止应用进程。重开界面显示下载中断，点击原任务的重试后两台模拟器均从 128 KiB 发出 Range 请求并正常预览。主机比对完整文件、确认续传暂存已移除及书目未自动入库。 iPhone 和 iPad 另通过 XCTest 验证错误 206 与主动取消。服务器将请求的 131072 错报成 131073 时，任务失败且清理前缀，未留下可预览文件。收到部分字节后主动取消也会清理暂存，重开队列仍保留取消状态。Android 15 另用 `network_change_queue_fixture` 在接收前 128 KiB 后关闭 Wi-Fi 和蜂窝数据，确认没有默认网络。仅恢复 Wi-Fi 后，原任务从 128 KiB 续传，完整 EPUB 字节一致且可预览。完全断网后仅恢复蜂窝数据的试验在观察窗口内未续传。另测保持蜂窝数据开启并从 Wi-Fi 切到蜂窝：系统确认蜂窝为可验证的默认网络，也能访问本地书源；后台等待 45 秒未收到续传请求。将 SeaReader 切回前台后，系统从 128 KiB 恢复原任务，完整 EPUB 字节一致并可预览。后续 Android 15 已三次实测不限网络的任务在后台从 Wi-Fi 切到蜂窝自动续传。仅 Wi-Fi 的在途任务也已实测在计费蜂窝期间保留部分内容，恢复 Wi-Fi 后自动续传。真机断网续传、仅 Wi-Fi／蜂窝限制和其他网络切换边界仍待验收。Android 下载状态由系统 DownloadManager 提供，通过书源页「刷新」查看。[不限网络后台续传](native/tests/android-download-cleanup-2026-12-06.log) · [仅 Wi-Fi 在途任务验收](#android-wifi-only-inflight-handoff)

**SYS-01b／RD-02 iPadOS 分屏。** iPad Pro 11 英寸（M4）、iPadOS 18.1 模拟器通过系统多任务菜单与 Safari 建立分屏。全屏自动双页缩窄为单页时仍显示测试 PDF 第 2 页，退出分屏恢复自动双页。另读取书库记录核对原文锚点仍为第 2 页。同一模拟器另以 EPUB 验证打开固定目录后横竖屏切换时保留当前章节及返回历史，并以单页 PDF 验证旋转时保留第 2 页和相对缩放值。真机分屏、旋转与其他尺寸待验收。

**RD-02 iPadOS 连续滚动 TXT 系统分屏。** iPad Pro 11 英寸（M4，18.1）用含编号行的 TXT 在第 1 页内滚动，滚动前的对照区域读到第 1 行，滚动后读到第 6 行。通过系统多任务菜单与 Safari 并排，阅读窗口从 834 pt 缩到 504 pt，再恢复到 834 pt。三次截图的同一归一化取样区域均读到第 6 行。分屏时保存的阅读位置为第 1 页、UTF-16 偏移 304。实体设备待验收。 [分屏前](native/ios/验收/2026-12-05/iPad/txt-flow-system-split-before.png)／[分屏中](native/ios/验收/2026-12-05/iPad/txt-flow-system-split-during.png)／[恢复全屏](native/ios/验收/2026-12-05/iPad/txt-flow-system-split-after.png)。

**RD-02 Android 连续滚动 TXT 系统分屏。** Android 15 模拟器使用 1920 × 1280 px、200 dpi 的平板视口。打开同一份带编号行的 TXT，在第 1 页内滚动后与系统「设置」进入真正的 Android 分屏。SeaReader 任务宽度由 1920 px 缩至 947 px，再恢复至 1920 px。系统任务状态确认分屏，三张截图的正文顶部取样均读到第 9 行。测试后恢复模拟器原分辨率、密度与应用偏好。实体设备待验收。 [分屏前](native/android/验收/2026-12-05/平板/txt-flow-system-split-before.png)／[分屏中](native/android/验收/2026-12-05/平板/txt-flow-system-split-during.png)／[恢复全屏](native/android/验收/2026-12-05/平板/txt-flow-system-split-after.png)。

**SYS-01b Android 系统返回。** 阅读器的系统返回先关闭目录弹层或宽屏停靠目录，再收起阅读工具，最后回到打开图书时所在的书库。Android 14 手机模拟器和 Android 15 模拟器的 900 × 1200 dp 宽屏视口，用带目录的 PDF 在第 2 页分别按三次系统返回，核对每一步的可见界面及从书库重新打开后仍在第 2 页。同一手机和宽屏视口开启系统手势导航，依次从左、右、左边缘向内滑动，实测同样的分层返回和续读位置。Android 8.0 同版原生仪器回归通过。实体设备上的边缘返回手势待验收。

**VIS-01a 移动端外观冷启动。** iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器通过隔离应用副本，从原生设置依次选择暖纸、清透、夜读和跟随系统。每次终止应用再启动，在原生设置核对选项仍被选中，两个设备各通过 1 项界面测试。Android 15 手机模拟器通过同一流程核对四项设置及首页冷启动像素，暖纸为 `#F3EFE6`、清透为 `#EAF1F7`、夜读为 `#19211E`。跟随系统在应用前台切换深浅时随系统变化，手选清透后切到系统深色仍保持清透。Android 原本的阅读偏好和系统外观已恢复。实体设备待验收。[暖纸冷启动](native/android/验收/2026-12-06/手机/theme-cold-start-warm.png) · [清透冷启动](native/android/验收/2026-12-06/手机/theme-cold-start-cool.png) · [夜读冷启动](native/android/验收/2026-12-06/手机/theme-cold-start-dark.png)

**VIS-01／LIB-03 移动端首页续读进度。** iOS/iPadOS 和 Android 续读卡显示上次已保存的页码。正文完成分页后保存总页数，原生进度条与页码同时显示；旧记录缺总页数时先显示页码。Android 常规字号底栏加入原生导航图标，大辅助字号保留宽松的文字入口。Android 15 模拟器从首页打开 EPUB 再退出，验证首页显示第 2 页、共 2 页和三个导航图标。API 26、34、35 完整仪器回归、发布构建和 lint 通过。iPhone 和 iPad 模拟器各通过 84 项书库及布局测试，各跳过 1 项。用临时进度记录核对两种屏宽的首页视觉效果后恢复原书库。已更新并验证 iOS 未签名候选包。

**VIS-01／LIB-03 Android 续读卡点击区域。** Android 15 手机模拟器在 200% 系统字号下点按续读卡左下留白，修复前停在首页，修复后打开 Harbor Notes EPUB 第 2 页。默认字号点按卡片留白同样可用，两种字号下返回首页仍显示第 2 页。原生界面树核对整卡是一个可聚焦按钮，合并书名、格式、页码与续读动作，卡内操作文字不再单独响应点按。Android 8.0、14、15 原生仪器回归及 Release APK、AAB、lint 通过。测试后恢复阅读数据和系统字号，实体设备与 TalkBack 真机播报仍待验收。

**VIS-01 Android 手机续读标题与操作。** 续读区的隐藏操作使用原生图标按钮，保留本地化无障碍名称和 48 × 48 dp 触控区域。Android 14 模拟器在 360 dp 核对英文标准字号标题、在读入口和隐藏同排，200% 字号标题与操作分行且触控区域互不重叠。点按隐藏只变更当前测试书目，另一册继续显示。Android 8.0 和 15 原生回归通过。发布 APK、AAB 完整性及 APK 16 KB 对齐检查通过，Lint 零错误、105 警告。[标准字号](native/android/验收/2026-12-06/手机/continue-heading-standard.png) · [200% 字号](native/android/验收/2026-12-06/手机/continue-heading-large.png)

**VIS-01／SRC-01 Android 手机书源切换。** 订阅和下载入口按本地化标签的实际宽度选择横排或纵排。Android 14 模拟器在 360 dp、英文标准字号时两项横排，200% 字号时纵排，Subscriptions 完整显示在一行。两种字号均实际切换到下载、核对仅 Wi-Fi 下载选项并返回订阅。Android 8.0 与 15 原生回归通过，Release APK/AAB 完整性及 16 KB APK 对齐检查通过。[200% 字号截图](native/android/验收/2026-12-06/手机/source-sections-large.png)

**VIS-01 Android 大字号书架封面。** 系统字号达 180% 时减少封面列数，书名最多三行。Android 14 的 360 dp 暖纸书库以同一组测试书目核对标准字号首行三列、200% 首行两列，书卡宽度由 216 px 增至 324 px。两种字号下搜索、显示和导入工具可见。在 200% 下打开书卡并用系统返回，原书卡仍可见。Android 8.0 和 15 原生回归通过，Release APK 和 AAB 完整性通过，Lint 零错误、105 警告。平板宽窗及尺寸变化另见下项。[标准字号](native/android/验收/2026-12-06/手机/bookshelf-grid-standard.png) · [200% 字号](native/android/验收/2026-12-06/手机/bookshelf-grid-large.png)

**VIS-01 Android 平板书架随窗口重排。** Android 14 模拟器调整到 960 dp 宽窗，暖纸书库标准字号五列、200% 字号三列。保持书库前台，从 960 dp 缩到 768 dp，修复前保留旧导航栏和三列，修复后按剩余宽度显示两列。恢复 960 dp 后三列重新出现，两次尺寸变化均保留收藏筛选和查询结果。Android 8.0 和 15 原生回归通过，Release APK／AAB 完整性和 APK 16 KB 对齐检查通过。[宽窗三列](native/android/验收/2026-12-06/宽屏/bookshelf-tablet-200-rail.png) · [缩窄两列](native/android/验收/2026-12-06/宽屏/bookshelf-tablet-200-narrow.png)

**VIS-01 iOS/iPadOS 辅助字号书架。** SwiftUI 封面随辅助字号加宽，书名在封面下方最多显示三行，备用封面保留插画。iPad 辅助字号通过原生菜单选择书架。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）原生界面测试以同一组样书验证标准字号三列／五列、最大辅助字号两列／四列，以及书架菜单可见。iPhone 原生布局测试 46 项通过。iOS/iPadOS 未签名候选包已重建并核对分享扩展，SHA-256 为 `c2a20b0d666b529f54504484bae7598e1bf4ae60fe1f0c3d2fa71439710749ff`。[iPhone](native/ios/验收/2026-12-06/iPhone/bookshelf-accessibility-grid.png) · [iPad](native/ios/验收/2026-12-06/iPad/bookshelf-accessibility-grid.png)

**VIS-01 Android 首页和书源随窗口重排。** Android 14 在 200% 字号、960 dp 窗口保持应用前台，缩到 768 dp 时旧版首页及下载页均保留侧边导航。修复后两个页面均改用底部导航，下载分区和仅 Wi-Fi 选项仍可见。拉回 960 dp 后恢复侧边导航并仍停在下载，可正常切回订阅。Android 8.0 和 15 原生回归通过，Release APK／AAB 完整性与 APK 16 KB 对齐检查通过。

**VIS-01／SYS-01a Android 续读卡键盘焦点与读屏。** Android 15 手机模拟器通过 Tab 选中首页续读卡，Enter 打开 Harbor Notes EPUB 第 2 页。修复前返回首页时键盘焦点丢失，修复后返回时焦点回到同一本书的续读卡，直接按 Enter 可再次进入阅读。另开启 TalkBack 15 与开发者语音输出面板，确认绿色焦点框围住整张卡，输出包含书名、EPUB 格式、第 2 页共 2 页和续读动作。核对的是 TalkBack 输出文本，实体设备语音和双击手势仍待验收。Android 8.0、14、15 原生仪器回归、Release APK、AAB 和 lint 通过。测试后恢复阅读数据和 TalkBack 设置。[TalkBack 输出截图](native/android/验收/2026-12-06/手机/resume-card-talkback-speech.png)

**SYS-01a Android 续读卡 TalkBack 返回焦点。** Android 15 模拟器启用 TalkBack 15 和触摸探索，原生仪器用例将无障碍焦点移到续读卡并打开样本 EPUB 第 2 页，通过阅读器的返回按钮回到首页。修复前系统焦点落在同一本书的书架封面，修复后焦点回到首页续读卡，再次通过无障碍动作激活后仍打开第 2 页。Android 15 的同一用例补测在末页点「标记为已读完」后返回首页。原续读卡消失，系统无障碍焦点回到同一本书仍可见的书架卡。用例等待 TalkBack 完成进入首页时的初始焦点分配，可用 `-e resume_accessibility_only true` 单独复跑。Android 8.0、14、15 原生通用回归、Release APK、AAB 和 lint 通过。模拟器读屏设置和原阅读数据已恢复，真机语音和触摸双击待验收。

**VIS-01／LIB-03 Android 手机阅读目标。** 首页原生目标卡分别显示今日时长与年度已读，今日进度条随实际时长更新。宽屏与续读并排，并保留年度进度条。Android 15 模拟器核对标准字号和 200% 字号下的两项数据、打开目标设置和返回首页；临时宽屏配置核对两卡并排后恢复原分辨率。API 26、34、35 完整仪器回归、发布构建和 lint 通过。

**VIS-01／LIB-02 首页直达书库。** iOS/iPadOS 和 Android 首页书架提供「查看书库」，明确进入全部书籍并清除上一轮的筛选或搜索。Android 15 模拟器在标准与 200% 字号下先开启收藏筛选，再从首页入口进入全部书籍，核对书籍可见及返回首页后的浏览位置。Android API 26、34、35 完整仪器回归及发布构建、lint 通过。iPhone 和 iPad 核对首页入口的显示，各通过 85 项书库和布局测试、各跳过 1 项。另用独立 QA 实例与 22 本测试书完成 iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）、iPhone 17 Pro（26.4）在标准与最大辅助字号下的点按测试，共 6 项通过。先进入收藏，再从首页动作打开全部书籍，确认非收藏书籍恢复可见，返回首页后入口仍在视口。真机待验证。

**VIS-01／LIB-02 iPadOS 宽屏书库侧栏。** 常规宽度显示全部书籍、系列、收藏、想读、已读完和自定义书架，并提供管理入口。iPad Pro 11 英寸模拟器验证侧栏与书目并排、收藏和自定义书架筛选；与 Safari 分屏缩窄后保持所选书架，改用工具栏筛选菜单也能返回全部书籍。真机仍待验收。

**VIS-01 iPadOS 标签栏分屏。** iPad Pro 11 英寸 18.1 模拟器用 SwiftUI 原生标签栏从书库收藏切换到书源的下载页，与 Safari 进入系统分屏。在收窄至少 100 pt 的窗口中，首页、书库、书源三个标签均可点按，书库保留收藏筛选，返回书源保留下载子页。恢复全屏后下载子页与收藏筛选仍可恢复。原生界面测试 1 项通过，真机待验收。

**VIS-01a iOS/iPadOS 三语辅助字号标签栏。** iPhone SE（第三代）与 iPad Pro 11 英寸 18.1 模拟器在最大辅助功能字号下分别测试简中、英语和日语。界面树逐个核对三个原生标签可点按且互不重叠，实际切换书库、书源和首页，并从书源的大字号选择菜单进入下载页。截图识别核对 iPhone 底部和 iPad 顶部标签栏的九个本地化标签均完整显示。两机各 1 项界面测试通过，真机待验收。

**VIS-01a iPadOS 最大辅助字号分屏。** iPad Pro 11 英寸 18.1 模拟器以日语和最大辅助功能字号与 Safari 分屏，SeaReader 窗口宽 504 pt。截图核对原生底部标签栏的首页、书库、书源三个日语标签完整可见。界面测试确认触控区域互不重叠，切换书库和书源后仍保留下载子页；在窄窗使用菜单切到订阅再切回下载，恢复全屏后仍停在下载页。1 项界面测试通过，真机待验收。

**VIS-01 Android 宽窗主导航。** Kotlin／Android Views 按窗口尺寸布置主导航。宽至少 840 dp 且高至少 480 dp 时，三个目的地以图标和文字置于起始侧导航栏，书库内的筛选仍在书库侧栏；窄窗使用底部导航，阅读器采用独立全幅界面。书架列数使用扣除导航和筛选侧栏后的宽度。Android 15 模拟器在 1080 dp 与 540 dp 宽度间切换，实测三项导航、所选书库和书源状态、从书库打开阅读器，以及返回后重新选中书库。Android 8.0 和 15 原生回归、Release APK、AAB 与 lint 通过。真机待验收。[Android 自适应导航指南](https://developer.android.com/design/ui/mobile/guides/layout-and-content/layout-and-nav-patterns)

**VIS-01a Android 三语大字号主导航。** 系统字号放大到 1.5 倍及以上时，宽窗导航栏从 96 dp 增至 152 dp；窄窗底部按钮保持至少 56 dp 高并允许随标签换行增高。Android 15 模拟器在 200% 系统字号下以简中、英语和日语测试 1080 dp 宽窗及 360 dp 窄窗。截图识别核对九个本地化标签在两种窗口均完整显示，日语窄窗长标签可换行。逐个点按三个目的地并检查原生选中状态，按钮触控区域均超过 48 × 48 dp。Android 8.0 和 15 原生回归、Release APK、AAB 和 lint 通过。真机待验收。

**VIS-01／LIB-02 Android 宽屏书库侧栏。** 720 dp 起在书库旁显示全部书籍、系列、收藏、阅读状态和自定义书架，封面列数按扣除侧栏后的宽度计算。Android 14 Pixel Tablet 模拟器验证收藏与自定义书架筛选、选中状态，以及系统分屏缩窄后仍保持所选书架并可通过原生筛选菜单切回全部书籍。真机待验收。

**VIS-01 手机大字号首页。** iPhone 16 Pro 的最大辅助功能字号及 Android 14 手机的 1.8 倍系统字号下，续读标题与「全部在读」和隐藏操作分行。iPhone 界面测试打开在读列表并滚动进入阅读目标。Android 实测阅读目标、长标题样本续读、PDF 翻页、排版面板及返回书库。Android 窄屏大字号下使用独立书名行和顶栏、页脚图标，图标保留本地化辅助功能名称。1.8 倍字号模拟器核对 48 × 48 dp 触控区域、完整的页码和倍率、缩放面板、页码跳转及返回原位。Android 15 原生仪器回归及 Release Lint 通过。Android 15 模拟器在 1.8 倍字号启用 TalkBack，用 Tab 遍历英语 PDF 阅读器。核对焦点及「显示语音输出」包含返回、返回原位、阅读工具、上一页、下一页、标为已读、页码和倍率。音频可懂度、其他语言的 TalkBack 和真机视觉仍待验收。

**RD-03 移动端阅读器中央轻点。** 未放大且没有选区时，轻点正文中央可显示或收起工具，保持原页及页码控件位置。iPhone 模拟器以固定页 PDF 和流式 TXT 验证；PDF 页缘轻点及 TXT 横向滑动均继续翻到第 2 页。Android 14 手机模拟器另以单页 PDF 和 TXT 验证中央轻点显隐、原页和页码控件位置，以及 PDF 页缘翻页与 TXT 横滑。iPhone 和 Android 手机模拟器另用流式 EPUB 验证了中央区域内的书内链接。直接轻点可跳到指定段落、返回原页或查看独立文件中的脚注，操作后工具栏保持收起。iPhone 也验证了轻点无链接的中央区域仍能打开工具栏。无链接的流式单页或双页 EPUB 即时响应阅读手势。iPhone 单页布局中快速轻点右页缘两次，从第 1 页到达第 3 页。iPad Pro 11 英寸（M4，iPadOS 18.1）模拟器在单页布局通过两项界面测试。PDF 和 TXT 中央轻点显隐工具时，页码与页脚垂直位置保持不变，随后分别通过右页缘轻点与横滑进入第 2 页。流式 EPUB 实测中央区域链接跳转、返回原页及脚注显示，且普通中央轻点仍能打开工具栏。真机手势待验收。

**LIB-02／RD-02 平板书架阅读往返。** iPad Pro 11 英寸与 Android 14 Pixel Tablet 模拟器，以约 30 本书的自定义书架、列表显示和书名排序验证滚动至第 24 本、打开 PDF、返回后保持同一书架和书目的可见位置。iOS/iPadOS 另在作者、格式和手工排序下验证长列表返回，按顺序对照返回前后顶部可点选的三条书目。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器均通过三种排序。Android 14 手机与 Android 15 宽屏模拟器也通过这三种排序。用 36 本 PDF／TXT 样本筛选出长列表，从顶部可见书目进入阅读器，返回后前三条书目与屏幕纵坐标一致。Android 8.0 原生回归通过。Android 15 开启 TalkBack 后从阅读器返回，按作者排序时焦点框回到刚读的书，按最近阅读排序且刚读的书移出当前视口时，焦点框回到保留的书库锚点。iOS/iPadOS 接入原生 VoiceOver 焦点状态。iPhone 和 iPad 模拟器在模拟读屏返回请求下核对焦点目标与刚读的可见书目一致，原列表位置保持。书库回归核对书目移出视口时改选可见锚点，以及两者都不可见时不请求焦点。实际 VoiceOver 朗读及真机仍待验收。

**VIS-01／LIB-02 Android 主导航返回滚动位置。** 首页和书库分别保存可见书卡及顶部偏移，切换主导航或用系统返回回到首页时恢复各自位置。窗口重建时也保留离开栏目时记录的位置。Android 15 模拟器用 43 本合成书验证：从书库切到书源再返回，首页和书库的首张可见书卡与偏移保持一致；停在书源时切换窄窗和宽窗，再打开书库，原书卡仍可见。Android 8.0 与 15 原生仪器回归、Release APK、AAB 及 lint 通过。真机待验收。

**VIS-01／VIS-02／RD-02 Android 平板。** API 34 Pixel Tablet 模拟器（最小宽度 800 dp）以 6 本测试 PDF 验证书库五列布局。竖屏打开 PDF 为自动双页，展开固定目录后正文变为单页；翻到第 2 页，横屏恢复双页，再转回竖屏仍显示第 2 页。强制结束应用后从首页续读，重新展开目录核对第 2 页。同一模拟器另通过系统分屏与设置并排，在 635 dp 单页查看第 2 页，拖动分隔线至 838 dp 自动双页，再缩至 432 dp 回到第 2 页并保留原书章节。退出分屏恢复双页，切换单页仍显示第 2 页。Android 平板真机仍待验收。

**SRC-02 iOS/iPadOS 队列恢复。** 重开队列时，只有暂存内容的进行中任务和文件已丢失的已下载任务恢复为可重试状态。若完整文件已移到最终位置，但应用在写入「已下载」状态前结束，重开后直接恢复为可预览。iPhone 与 iPad 模拟器用该中断边界的持久化夹具验证任务编号不变，打开可读取的 EPUB 并比对原文件，书库无新增。下载开始前须成功写入「下载中」状态。索引暂时不可写时，重试保持原状态并提示写入错误。若传输结束后才遇到写入错误，当前界面显示实际结果，已完整保存的文件可继续预览。iPhone 与 iPad 模拟器通过索引写入故障夹具验证恢复写入后可重试、结束状态取值和重开预览。当前两端各通过 16 项书源专项测试。iPhone 和 iPad 模拟器使用持久化队列夹具和本地 HTTP EPUB，验证重试后保留任务标识及文件名、重新获得预览文件，再次重开仍显示已下载。两端各 4 项书源专项测试通过。两端另用本地 HTTP 服务器发送部分正文后暂停，在界面显示下载中时强制退出。冷启动显示下载中断，同一任务重试后可预览完整正文。核对每端只保留一条该下载记录，书库未新增书目。真机网络切换仍待专项验收。

**SRC-01 / SRC-02 iOS/iPadOS OPDS 目录与入库。** iPhone 16 Pro 和 iPad Pro 11 英寸（iOS/iPadOS 18.1）模拟器的界面测试通过本地 HTTP Atom 书源订阅、子目录、下一页和逐级返回。下载 TXT 后核对原生预览正文，返回书库确认该书尚未入库，再使用「加入书库」并确认书目出现。

**SRC-01 / SRC-02 Android OPDS 目录与入库。** Android 14 模拟器通过本地 HTTP Atom 书源订阅、进入子目录、打开下一页并逐级返回订阅列表。下载 TXT 后在原生阅读器核对正文，退出预览后书库数量保持不变，手动加入书库后增加一本。

**SRC-01／SRC-02 iOS/iPadOS 书源分区。** 原生书源页可在「订阅」与「下载」之间切换，两份列表各自保留滚动位置。默认字号使用分段控件，辅助字号使用菜单并纵排下载操作。iPhone 16 Pro 和 iPad Pro 11 英寸模拟器分别在默认字号和最大辅助字号下，以 25 条订阅及 25 条下载验证切换后保留原来可见的列表项、预览关闭后回到同一下载项，以及切到首页再回来时继续显示原队列位置。

**SRC-01 Android RSS 同址附件。** RSS 条目同时把同一地址用于网页和附件时，按桌面端规则优先保留下载操作。解析测试覆盖两种元素顺序、独立网页链接及无标题书目使用文件名。Android 15 修复前失败，修复后 Android 8.0 和 15 原生回归通过。Android 14 原生书源实测点按同址条目的「下载」，本地服务收到 EPUB 请求并返回 HTTP 200。原生预览时书库没有新增书目，显式加入后只有一条记录且与服务端文件逐字节一致。移除下载记录后入库书目仍保留；验收后清除测试书目、订阅和本地服务。Release APK、AAB 完整性及 APK 16 KB 对齐检查通过。

**SRC-01 Android 无效 XML 基址。** RSS／OPDS 中无效的 `xml:base` 只影响该节点及其后代的链接，保持桌面端逐条过滤。回归覆盖非法方案、无效 URI、有效同级附件及合法相对基址。旧版 Android 15 无法加载混合 RSS；修复后 Android 8.0 和 15 原生回归通过。Android 14 从原生书源加载本地混合 RSS，核对两个条目均可见且只有有效附件提供「下载」。Release APK 和 AAB 完整性、APK 16 KB 对齐检查通过。测试服务和缓存已清理。

**SRC-01 移动端 OPDS 忽略无效的下一页地址。** 目录含多个 `next` 时跳过无效链接，按原顺序采用首个可用地址。Android 15 旧版回归复现下一页丢失；修复后 Android 8.0 和 15 原生回归、iPhone 与 iPad 18.1 目录解析专项均通过。Android 14 从真实本地书源点按「下一页」，服务端仅收到首个有效地址对应的第二页请求，返回恢复第一页。 iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）各通过一项原生界面测试，从订阅入口打开目录、跳过第一个无效地址、进入第 2 页并返回。服务日志核对两端均请求同一有效地址和编码游标。Android APK／AAB 与 Apple 未签名候选包已重建并核对完整性，Apple 候选包 SHA-256 为 `09bf1fc7d6497a2bf69dfc0304e20c52bedbc8edaa86a49fd0492d823f0b6d08`。

**SRC-01 移动端 OPDS 查询参数分页。** Android 14 原生书源以含转义空格的目录路径打开第一页，实际点按「下一页」。HTTP 日志确认同一路径收到第二页请求并保留编码后的游标，返回动作重新显示第一页。Android 15 原生测试与 iPhone、iPad（18.1）目录解析专项均覆盖这一地址边界。现有解析已满足预期，保留回归测试。测试服务和临时构建已清理。

**SRC-01／SRC-02 Android 书源分区。** 原生书源页提供「订阅」与「下载」切换，两份列表分别保存滚动位置。大字号下下载操作纵向排列。Android 14 两倍字号和 Android 15 默认字号下，以 22 条订阅、24 条既有任务和一条本地 RSS 下载任务验证切换位置。打开真实 PDF 并关闭原生预览后，同一任务的预览按钮回到原位置，切到首页再回书源后位置仍保留。Android 8.0 原生回归和 Release lint 通过。真机待验收。

**SRC-01／SRC-02 Android 窄屏书源工具栏。** 窄屏默认字号使用带无障碍名称的返回、刷新和新增图标；大字号将文字操作放到标题下方。标题最多三行，完整标题仍可在无障碍树中获取。Android 14（360 dp，英语）以本地 RSS 长目录名验证，200% 字号下标题可用宽度从 283 px 增至 680 px。默认与 200% 字号均实测新增订阅入口及取消、打开目录、真正发出刷新请求、返回订阅和刷新下载列表。已恢复模拟器字号和原书源，Android 15 原生仪器回归通过。Android APK、AAB 已重建并通过归档检查。真机待验收。[修复前目录](native/android/验收/2026-12-06/手机/sources-catalog-large-type-before.png) · [默认字号目录](native/android/验收/2026-12-06/手机/sources-catalog-compact.png) · [大字号订阅](native/android/验收/2026-12-06/手机/sources-subscriptions-large-type.png) · [大字号目录](native/android/验收/2026-12-06/手机/sources-catalog-large-type.png)

**SRC-01a 全部书源刷新。** iPhone 和 iPad 的书源页提供顶部按钮和下拉刷新，仍可逐个刷新。Android 的书源页「刷新」更新已订阅的书源，并重新读取下载列表。Android 14、iOS/iPadOS 18.1 模拟器使用本地 HTTP 服务验证「成功、HTTP 503、成功」三条订阅，确认刷新留在订阅列表、失败条目保留、后续书源继续更新，冷启动后结果一致。iPhone 和 iPad 另核对更新后的目录正文，书源单元测试验证显式刷新使用了新的响应。Android 8.0 和 15 原生回归、Release lint 及 macOS 共享代码的 127 项冒烟检查通过。真机待验收。

**SRC-01a 移动端目录内刷新。** iOS/iPadOS 在订阅目录、子目录和分页页提供刷新按钮及下拉刷新，首次加载失败时提供重试。Android 在目录顶部提供刷新按钮，从子目录或分页页返回时恢复父列表的滚动位置。iPhone 16 Pro、iPad Pro 11 英寸和 Android 14 模拟器通过本地 OPDS 验证刷新遇到 HTTP 503 时保留现有条目，服务恢复后可取得新内容。iPhone 和 iPad 另验证首次加载失败后重试及重启后保留最新订阅标题。Android 核对返回父目录时目标条目的屏幕位置一致，刷新订阅目录后返回可看到更新标题。真机待验收。

**SRC-01a iOS/iPadOS 刷新目录条目。** 刷新订阅目录和子目录时，条目标题与链接集合一致的条目沿用原来的列表标识。链接重排或标签更新时，同地址、同操作的链接继续沿用原标识，重复条目各自保留独立标识。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器验证 OPDS 条目和链接重排、重复条目、新条目及重新读取订阅后的标识，并通过本地 HTTP 下载中断和重试回归。两台模拟器另用原生界面打开 52 条目的 OPDS 目录，滚动后刷新，确认收到新目录标题、屏幕中央可见条目及其纵向位置与刷新前一致（容差 2 pt）。切到首页再切回书源，复测同一组条目与位置。此界面测试使用顺序不变的订阅目录。

**SRC-01a iOS/iPadOS 书源目录进程恢复。** SwiftUI 导航保存订阅、子目录和分页路径，并可在系统场景状态尚未写入时使用本地恢复记录。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器从本地 OPDS 进入子目录第二页，将应用退到后台并结束进程。重启后显示原第二页，依次返回子目录、订阅根目录和订阅列表，退出目录后再次启动不重开旧分页。iPhone SE 18.1 和 iPhone 17 Pro 26.4 各通过 19 项书源回归，零失败、零跳过。通用设备 Release 已重建并核对主程序与分享扩展均为 arm64、最低 iOS 18.0，未签名候选包 SHA-256 为 `053eb3bfe0ad77e248156bd815f361d83873d897012bccd3b76ca7c24e370917`。真机待验收。

**SRC-01a iOS/iPadOS 恢复目录可见条目。** 在原生列表中记录浏览条目的标题和链接。进程重建后匹配同一条目，并将该条目定位到列表中部，附近条目的屏幕坐标可随重排而变化。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器滚动 52 条目的子目录，再退到后台并结束进程。重启时服务在原列表前插入 9 条新条目，两台模拟器均重新加载目录并回到原浏览区域，列表中部至少两条来自重启前的可见条目，仍可返回父目录。iPhone SE 18.1 和 iPhone 17 Pro 26.4 各通过 19 项书源 XCTest。通用设备未签名 Release 已重建并校验，SHA-256 为 `15e28f119cf5c066a6d8e3dcdef43cf3642fa9b359610400fb27710e0f9ea2a8`。真机待验收。

**SRC-01a Android 切换栏目后恢复目录位置。** Android 14 模拟器用本地 OPDS 验证，旧版滚动后切到首页再回书源会回到目录顶部。新版对父目录和子目录分别比对切回书源前后的可见条目及其顶部偏移，并核对返回父目录时恢复原位置。Android 8.0 和 15 原生导入、去重、重新打开、损坏文件和 PDF 渲染回归通过。真机待验收。

**SRC-01a Android 旋转时保留书源目录。** Android 14 模拟器在隔离用户中打开各 44 条目的两层本地 OPDS。旧版横屏旋转后退回订阅列表。新版横屏仍显示原子目录和原先可见的条目，转回竖屏后核对条目顶部坐标与旋转前一致（容差 2 px），再按返回并核对父目录的同一组条目和位置。样本包含会随宽度换行的长标题。服务日志只记录首次打开父、子目录的两个请求。Android 8.0 和 15 原生回归通过，Release APK、AAB 完整性及 APK 16 KB 对齐通过。真机待验收。

**SRC-01a Android 书源目录进程恢复。** 系统保存书源场景后，重建进程会重新请求已打开的目录，并按条目标题和偏移恢复浏览位置。Android 14 模拟器通过 Home 和系统进程回收复现旧版退回订阅列表；新版使用新进程打开原子目录，即使刷新在顶部插入新条目，原条目与顶部位置仍一致，按返回也恢复父目录位置。子目录 HTTP 503 时显示错误并留在成功加载的父目录原位置。恢复依赖系统保存的场景和书源可达性，最多恢复 16 层。Android 8.0 和 15 原生回归通过，Release APK、AAB 完整性和 APK 16 KB 对齐通过。真机待验收。

**SRC-01a Android 单个订阅刷新。** 在订阅条目的更多菜单选择「刷新」，更新该条标题并留在订阅列表。Android 14 模拟器用三个本地 RSS 核对成功时只请求选中的地址，HTTP 503 时保留订阅并显示错误，冷启动保留此前成功更新的标题。「刷新全部」仍在一条失败后继续更新后续订阅。Android 8.0 和 15 原生回归通过。Release lint 为 0 错误、107 条警告，APK 与 AAB 完整性和 APK 16 KB 对齐检查通过。真机待验收。

**SRC-01a Android 订阅操作。** 每个订阅旁有原生更多操作按钮，辅助名称包含书源标题，简体中文、英语和日语均有资源。更多菜单和长按均可打开移除确认。Android 14 模拟器以英语界面验证取消后订阅保留、确认后写回移除，以及滚动列表中前一条订阅的位置保持。Android 15 原生 Instrumentation 回归及 Release lint 通过。真机读屏待验收。

**SRC-01a 取消订阅确认及加载竞态。** iPhone 16 Pro 和 iPad Pro 11 英寸模拟器验证长按和滑动入口均打开带书源标题的移除确认。取消后保留订阅，确认移除后重启仍保留原下载记录。Android 14 模拟器使用受控本地 HTTP 服务，在响应返回前确认移除该订阅，服务返回 200 后仍停留在书源列表，其他订阅保留。iOS 书源专项 11 项及 Android Release lint 通过。真机待验收。

**SRC-02 Android 取消与重试。** 重试时一次保存新记录并替换旧记录。Android 14 仪器测试覆盖本地 HTTP 404、取消后重新加载仍保留状态、取消项不能读、重试后只保留新记录、拒绝重复操作、预览临时文件及主动入库去重。取消和移除先写入应用队列，再删除系统任务。队列写入失败时恢复原记录，并保留可读文件。Android 8.0、14 和 15 模拟器通过故障注入验证两项操作写入失败后文件逐字节不变，恢复写入后再次操作可清理对应的系统任务。取消、移除与重试替换均记录待清理的系统任务，重新读取队列会补做清理。Android 8.0、14 和 15 模拟器在记录已写入且系统任务仍存在时注入中断，重建队列后确认旧系统任务移除，取消项仍显示已取消，移除项不再显示，重试保留新任务、原排序及可读文件。真机强制结束进程仍待专项验收。

**SYS-01a iOS/iPadOS 三语导航。** 首页、书库、书源、续读入口、启动导入设置、主要阅读工具及阅读进度切换至简体中文、英语或日语。设置页「界面语言」打开系统的应用设置。iPhone 与 iPad 模拟器逐个语言验证主页与标签栏、书源下载区、启动与导入设置、阅读工具及可访问页码，书名保留原文。剩余功能面板、动态反馈、错误消息及 VoiceOver 实机读屏仍待验收。

**SYS-01a Android 三语导航。** 「设置 → 界面语言」支持跟随系统、简体中文、英语和日语。Android 13 及以上使用系统应用语言设置，旧版使用原生资源配置。Android 14 模拟器从应用内逐个切换三种语言，核对语言状态、首页与书库入口、书源下载区、启动设置、阅读工具及可访问页码，书名保留原文。Android 8.0（API 26）模拟器从应用内切换英语、日语、简体中文，并在每次冷启动后核对书库和书源标签。Android 14 全量仪器回归通过，剩余面板、部分状态和错误及 TalkBack 真机仍待验收。

**SYS-01a iOS/iPadOS 书架三语。** iPhone、iPad 模拟器逐语验证书架管理入口、新建名称、空书架计数和大小写不同的重名提示。自定义名称保留原文。两端逐语通过改名、删除确认及原书保留测试。宽屏书架管理列表显示独立删除按钮，窄屏可滑动删除。iPhone 另逐语验证图书加入和移出，自定义书架删除后书库中仍有原书。iPad 宽屏书库为图书增加可直接点按的归属菜单，三语验证加入、按书架筛选及移出。移出后检查书架成员清空，原书保存的第 2 页仍在。两端逐语验证手工排序原生拖动、保存及冷启动后重新打开排序页时顺序保持。真机待测。

**SYS-01a iOS/iPadOS 书库搜索三语。** iPhone、iPad 模拟器分别验证简体中文、英语和日语下的搜索输入提示、无匹配提示、按书名片段筛选和清除查询后恢复书目。两端另逐语使用带系列元数据的书库夹具验证按系列名片段筛选、原文系列名、无匹配提示、本数和卷号。另逐语用隔离空库构建验证导入按钮可调出系统选择器，取消后仍显示空书库。

**SYS-01a／RD-04 Android 书签编辑三语。** 书签新增标题、页笔记提示、编辑标题和保存错误均使用简体中文、英语和日语的原生资源。Android 14 模拟器逐语打开新增及编辑对话框，保存后核对每本书只保留一条书签、原文位置有效、输入的笔记保持原文。英语另注入一次写入失败，核对本地化提示后移除故障并成功保存。Android 8.0 原生回归及 Release lint 通过。[简体中文](native/android/验收/2026-12-05/手机/bookmark-zh-Hans-edit.png)／[英语](native/android/验收/2026-12-05/手机/bookmark-en-add.png)／[日语](native/android/验收/2026-12-05/手机/bookmark-ja-edit.png)／[英语保存失败](native/android/验收/2026-12-05/手机/bookmark-en-failed.png)。

**SYS-01a Android 书库三语。** 空书库和无匹配提示、收藏筛选按钮、搜索对话框、显示与排序选项使用原生语言资源。Android 14 模拟器逐语验证搜索输入提示、无匹配结果、清除查询、显示菜单和排序选项。另逐语验证新建、改名、零本计数、删除确认和删除后的数据库状态，测试书架名称保留原文。三语验证大小写不同的重名提示、将原书加入书架后按书架筛出、移出后书架成员记录清除，并从书库重新打开原书。手工排序三语实测移动按钮的无障碍名称、末项下移禁用、保存换序和冷启动后保持新顺序。系列页使用带卷号的两本 EPUB，逐语核对原系列名称、本数、无匹配提示、卷 1 和卷 10、以及返回系列列表。另使用隔离系统用户逐语清空测试安装数据，验证首次打开书库、导入按钮打开系统选择器、取消后回到空书库。真机仍待逐语验收。

**LIB-03／SYS-01a 移动端重读状态三语。** iPhone、iPad、Android 14 模拟器使用各端持久化的重读记录，逐语核对首页续读推荐的进行中状态，以及书库中进行中与已完成的状态。样本已完成 1 轮，并验证进行中的重读未计入已完成轮次。iPhone 与 Android 14 另逐语验证菜单的继续、结束和取消重读标签，点击取消后重新打开同一本 PDF，恢复上一轮第 2 页。iPad 宽屏书库将归属按钮扩展为可点按的图书操作菜单，包含书架归属与重读操作。iPad 模拟器逐语验证重读标签、归属入口、取消后重新打开原书，并核对书库保存的第 2 页和取消后的轮次状态。真机待验收。

**LIB-02／LIB-03 移动端阅读器「更多」。** 已入库书籍可在原生阅读工具菜单加入或移出收藏与想读、标为读完，并从头开始下一轮重读。收藏、想读和标记读完保留当前页。从头重读回到第 1 页，并清空上一轮的跳转历史。iPhone 16 Pro、iPad Pro 11 英寸和 Android 14 模拟器以第 2 页打开同一 PDF，从阅读器操作后核对原页、重读第 1 页和持久化的单条完成记录。iPhone 的 43 项布局和重读回归、两端 Release 构建及 Android Release lint 通过。

**LIB-03a iOS/iPadOS 重读冷启动与轮次。** iPhone 17 Pro（iOS 26.4）与 iPad Pro 11 英寸（iPadOS 18.1）各从书架将一本已读完的四页 PDF 从头重读。验证第 1 页起读，翻至第 2 页后退出并冷启动，首页显示进行中及已完成 0 轮，续读恢复第 2 页。到第 4 页用英文「Finish This Reread」完成，冷启动并重新打开末页后仍只有 1 条已完成重读记录，年度已读维持 1 本。末页完成按钮复用书架菜单的本地化文案。两端各通过 1 项原生界面测试，已核对书库中的第 4 页及单条完成记录。另从带有进行中重读记录的两页 PDF 进入末页。iPhone 16 Pro（iOS 18.1）与 iPad Pro 11 英寸（iPadOS 18.1）各通过 1 项日语原生界面测试，实际点按「今回の再読を完了」后变为不可点按的「読了」，并在两端书库核对第 2 页和唯一一条完成记录。实体设备待验收。[iPhone 日文末页](native/ios/验收/2026-12-06/iPhone/japanese-finish-reread.png) · [iPad 日文末页](native/ios/验收/2026-12-06/iPad/japanese-finish-reread.png) · [iPhone 冷启动续读](native/ios/验收/2026-12-06/iPhone/reread-cold-home.png) · [iPad 完读后的首页](native/ios/验收/2026-12-06/iPad/reread-completed.png)

**LIB-03a Android 重读冷启动与轮次。** Android 14 手机模拟器用三页 PDF 从首页书架长按已读完的书，从第 1 页开始重读。到第 2 页后结束应用并冷启动，首页显示已完成 0 轮，点续读回到第 2 页。在第 3 页点英文「Finish Reread」后返回首页，原书不再作为续读推荐，年度进度仍为 2／12 本。再次冷启动并从书架打开，仍在第 3 页且完读按钮不可点按。书库只保存一条完成记录，重新打开未改变完成时间。临时图书与测试文件已清理，真机待验收。[冷启动续读](native/android/验收/2026-12-06/手机/reread-cold-home.png) · [末页完成状态](native/android/验收/2026-12-06/手机/reread-finished.png)

**LIB-03a 移动端末页翻页完成。** 保留末页按钮，并让分页阅读中已处于末页的主动向前翻页复用完成操作。滑到末页、跳页和冷启动恢复本身均不会写入完读。iPhone 16 Pro（iOS 18.1）与 iPad Pro 11 英寸（iPadOS 18.1）用两页固定版 EPUB，Android 14 手机模拟器用两页 PDF，分别验证从第 1 页滑到第 2 页仍可完成、再滑一次后显示已读完、重复滑动和冷启动重开不再计数。三个设备都核对了第 2 页位置和唯一一条已完成重读。Android 15 原生仪器回归通过。iOS 通用设备 Release 和 Android Release APK、AAB 均重新构建并通过压缩文件完整性检查。真机、外置键盘以及未纳入此次实测的格式和布局待验收。[iPhone](native/ios/验收/2026-12-06/iPhone/swipe-finished.png) · [iPad](native/ios/验收/2026-12-06/iPad/swipe-finished.png) · [Android 滑到末页](native/android/验收/2026-12-06/手机/android-before-end-turn.png) · [Android 再滑完成](native/android/验收/2026-12-06/手机/android-after-end-turn.png)

**LIB-03a／SYS-01b 移动端末页键盘与连续滚动。** Page Down 保持导航用途。Android 14 的两页 PDF 单页测试用按键从第 1 页到第 2 页，重复按三次 Page Down 都只保留进行中的重读。再做一次向前触控翻页后，书库只有一条已完成记录。连续布局则实测纵向滚动到第 2 页后继续滚动、横划及重复按 Page Down，均保持进行中，点末页按钮后完成一次。iPadOS 18.1 的固定版 EPUB 测试中，XCTest 注入 Page Down 在第 1 页未推进，故实体键盘导航仍待验收。点按到末页后注入三次按键均保持按钮可用，向前划动后核对书库只有一条完成记录。iPhone 17 Pro（iOS 26.4）另通过两页 PDF 连续滚动用例，滑至第 2 页后继续纵向划动仍保持进行中，点完成按钮后在书库核对第 2 页和唯一的完成记录。本轮 iOS 通用设备未签名包与 Android Release APK、AAB 重新构建并通过归档检查。[iPhone 连续布局完成状态](native/ios/验收/2026-12-06/iPhone/continuous-finish-button.png) · [Android 连续布局完成状态](native/android/验收/2026-12-06/手机/continuous-finish-button.png)

**LIB-03 移动端取消重读恢复页内位置。** 开始重读时暂存上一轮的页内位置，取消后恢复，完成后释放暂存。旧记录仍可恢复原页和原文锚点。iPhone 与 iPad 模拟器测试核对重开书库后取消能恢复 TXT 页内比例和 PDF 原稿视口，iPad 另通过 TXT 换码回归。Android 14 模拟器在旧版书库升级后，从第 2 页 246% 的 PDF 开始重读，再取消并重开，核对页码和显示倍率及原稿平移中心的持久化记录一致。Android 8.0 和 15 原生回归通过，含旧版数据库迁移及取消后恢复 TXT 页内位置。两端 Release 构建及 Android Release lint 通过。

**LIB-03 从移动端阅读器取消本轮重读。** 「更多」增加取消操作，直接在当前阅读器回到上一轮的原页和视口，并清除本轮跳转历史。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器通过原生界面取消，核对从 PDF 第 1 页回到第 2 页及 230% 倍率。Android 14 模拟器从第 2 页 246% 开始重读，再从阅读器取消，核对原页、倍率和持久化记录。iPhone 43 项原生回归、Android 8.0 原生回归、两端 Release 构建及 Android Release lint 通过。

**LIB-03／SYS-01a iOS/iPadOS 阅读目标三语。** iPhone 和 iPad 模拟器逐语验证每日、年度目标控件、计时和 PDF 开关名称，以及闰日样本的本地化日期和 3／35 分钟历史记录。使用原生步进按钮分别增加两个目标，冷启动后核对新值。真机读屏待验收。

**LIB-03d iOS/iPadOS 年度阅读书目。** 阅读目标详情新增当年读完书目与目标进度，默认显示 5 本，可展开全部，并可从书目直接编辑完成日期。iPhone 与 iPad 模拟器以当年 7 本、上年 1 本、其中 1 本含重读的样本验证实际计数 7／2、进度封顶 100%、展开和收起。将第 7 本改为上一年后，列表移除该书且计数变为 6／2。iPad 宽屏首页将年度进度与续读并排，测试核对两者横向位置及 6／2 的真实计数。系统分屏缩窄和 iPhone 窄屏改为纵向，仍可打开阅读目标详情。两端另在简体中文与日语环境验证展开、用系统日期选择器改到上一年、原书从当年明细移除并即时重算。真机待验收。

**LIB-03d Android 年度阅读书目。** 阅读目标详情新增当年已读书目、真实计数及封顶进度条，默认显示最近的 5 本，可展开全部并从书目直接改完成日期。Android 14 模拟器用当年 7 本（含同年重读 1 本）、上年 1 本验证显示 7／2、进度填满和展开。使用系统日期选择器把一本书改到上一年后，列表移除该书，计数变为 6／2。Pixel Tablet 模拟器验证宽屏首页年度进度与续读并排，系统分屏缩至约 635 dp 后转为纵向；两种布局均可打开阅读目标详情。Android 手机模拟器复验紧凑首页入口。书目详情另以简体中文和日语复测展开及修改完成日期，计数均从 7／2 更新为 6／2。真机仍待验收。

**LIB-03d 移动端英文年度进度。** 首页及阅读目标详情的英文进度适用于目标为 1 本的情形。Android 14 模拟器在 200% 系统字号下核对首页和详情均完整显示 2／1。iOS/iPadOS Release 内的英文资源对 0／1、1／1、2／1 逐项格式化核对，覆盖紧凑首页和宽屏首页及详情所用样式。iPhone 和 iPad 模拟器各通过 42 项书库测试，各跳过 1 项可选用例。Android Release Lint 为 0 错误、105 警告。

**LIB-03／SYS-01a Android 阅读目标三语。** Android 14 模拟器在隔离系统用户中逐语验证每日与年度目标字段、阅读计时与 PDF 开关名称、按界面语言显示的历史日期及每日目标为零时的校验提示。保存 25 分钟和 17 本后，冷启动核对两项数值及历史列表的目标分钟。弹窗随数字键盘缩小。三语均核对键盘开启时保存按钮位于键盘上方，直接提交错误值显示提示，修正后直接保存并重启保留。真机读屏仍待验收。

**SYS-01a 书源错误三语。** iPhone、iPad 和 Android 14 模拟器分别验证简体中文、英语和日语下的新增书源入口、地址提示与无效地址错误。Android 另从本地服务收到 HTTP 404，三种语言均显示原状态码。三端模拟器另逐语从本地 RSS 点击无标题的下载链接，验证操作按钮、首次 HTTP 404 后的失败状态、重试成功及打开下载文件的正文预览。Android 核对入队反馈，各端核对预览未新增书目。其余队列异常和真机仍待验收。

**SYS-01a 书内查找与文档错误三语。** Android 14 模拟器逐语实测 PDF 查找结果、命中页码和系统文件选择器导入加密 PDF 的提示，失败后不新增书目。iPhone 与 iPad 模拟器逐语核对 PDF 查找、结果页码和返回原位，保留原文引文。英语环境的 iOS XCTest 另验证阅读密码错误与失败后的临时文件清理。macOS 共享文档代码通过 127 项冒烟回归。其余错误类型和真机读屏仍待验收。

**SYS-01a 阅读工具状态与 EPUB 脚注。** iPhone 和 iPad 在 iOS/iPadOS 18.1 的 XCUITest 使用简体中文、英文和日文检查阅读工具按钮的无障碍值，确认从收起到展开再回到收起。Android 15 从原生无障碍节点读取三语状态，验证同一转换。Android 8.0 使用英文界面验证旧版节点的文字描述会随状态更新。 Android 14 在三种语言下均从阅读进度面板打开同一 EPUB 的脚注，核对标题本地化、正文使用原书文字及关闭后保留原页。iPhone 和 iPad 各通过 34 项阅读布局 XCTest，Android 15 原生回归和 Release lint 通过。真机 VoiceOver、TalkBack 的播报及焦点顺序仍待验收。

**SYS-01a／SYS-01b Android 阅读工具返回焦点。** 收起阅读工具时，工具栏内的键盘或无障碍焦点回到「阅读工具」按钮，已在工具栏外的焦点保留。Android 15 和 Android 8.0 模拟器从原生无障碍节点核对焦点，通过系统返回键验证先关闭排版面板、再收起工具、最后回到书库。收起工具后继续停在原页，页码内容保持。两版本均用原生输入焦点验证硬件键盘路径。真机 TalkBack 的播报与手势仍待验收。

**SYS-01b Android 阅读器硬件键盘。** Page Up／Page Down 按设备页序翻页，Ctrl+F 可在工具栏收起时打开书内查找，Escape 在阅读器内优先收起工具或固定目录。Android 14 和 15 模拟器以系统按键事件从两页 PDF 第 1 页翻到第 2 页，确认末页再次按 Page Down 不改变读完状态，关闭查找后仍在第 2 页，Page Up 返回第 1 页，Escape 收起工具。Android 8.0 原生回归、Release 构建与 lint 通过。实体键盘待验收。

**SYS-01b Android 竖排与 RTL 键盘翻页。** Android 15 Pixel 6 和 Android 14 Pixel Tablet 的 Release 模拟器在日文竖排 EPUB、阿拉伯文 RTL TXT 和阿拉伯文 RTL EPUB 中发送系统 Page Down／Page Up，核对设备页序 1→2→1，并重新确认开篇原文可见。六组键盘操作及两端各十二份样书均通过。实体键盘待验收。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

**SYS-01b iOS/iPadOS 阅读器键盘快捷键。** 原生上一页和下一页按钮绑定 Page Up／Page Down，沿用当前布局和末页限制。Escape 先关闭可见的固定目录，否则收起已展开的工具栏，并沿用原有的焦点恢复。阅读面板打开时取消这些正文快捷键。iPadOS 18.1 模拟器当前构建的 XCTest 共 112 项，其中 102 项通过，10 项因未配置外部夹具而跳过，零失败。实体键盘的翻页与 Escape 仍待验收。iOS/iPadOS 原生阅读器收起工具时在顶栏提供「查找」，展开时沿用工具栏中的同一操作，两处按各自显示状态绑定 ⌘F。iPadOS 18.1 界面测试点按收起态的查找入口、输入关键词并关闭面板，核对阅读进度保持。XCUITest 注入的 ⌘F 未打开面板。iPadOS 18.1 模拟器经 Mac 窗口发送普通按键，「查找」输入框能接收字符，但正文中的 ⌘F 仍未打开面板。独立 UIKit 响应器试验可以在初次打开阅读器时接收 ⌘F，翻页后重复测试仍失败，试验实现已撤回。另用独立构建测试 SwiftUI 场景命令与阅读器焦点值，在同一 iPadOS 18.1 模拟器开启键盘捕获，从正文发送 ⌘F 仍未打开查找面板。该试验未并入应用。另在 iPad Pro 11 英寸 18.1 模拟器对查找面板试验 SwiftUI 取消快捷键及输入框的 Escape 处理。两种试验均可触控翻到 PDF 第 2 页、打开查找并输入文字；XCUITest 注入的正文 ⌘F 未打开面板，输入框中的 Escape 也未关闭面板。点关闭后页码保持，两种试验均未并入。保留原生触控查找，实体键盘和快捷键稳定性待验收。375 pt 宽的 iPhone SE（第 3 代，iOS 18.1）模拟器在最大辅助功能字号下打开长书名 PDF。界面测试核对书名在辅助功能树中完整可读，返回、查找、阅读工具和阅读进度按钮可点按且各至少 44 × 44 pt。顶栏按钮无重叠，打开查找并输入关键词后关闭，页码不变，返回书库后仍可定位原书。最终代码的 iPhone 16 Pro 18.1 原生套件 102 项通过、10 项外部夹具用例跳过，零失败。

**SYS-01b iOS/iPadOS 正文 UIKit 响应器。** PDF、可选文字和竖排 WebKit 正文提供阅读器自己的 ⌘F 与 Escape 命令。查找打开现有面板，Escape 优先关闭固定目录，其次收起阅读工具。阅读面板打开后移除正文命令。iPhone 16 Pro 和 iPad Pro 11 英寸各通过 45 项布局测试，固定版 EPUB 和 CBZ 正文也已接入。新增用例调用五个 UIKit 响应器的命令验证路由和卸载，并验证无阅读器上下文的缩略图 WebView 不注册阅读器命令。另用独立 XCUITest 在 iPadOS 18.1 发送按键事件。首次打开两页 PDF 处于第 1 页时 ⌘F 未打开查找；点按翻到第 2 页后，注入 ⌘F 可打开查找。Escape 未收起已展开的阅读工具。独立构建让 PDF 显式请求第一响应者，结果相同，未合入。两种构建的触控对照均通过，查找输入及关闭后保留第 2 页。后续用同一份两页 PDF 在 iPadOS 18.1 和 26.4 发送相同按键。首次打开后未点正文时，26.4 的 ⌘F 可以打开查找，18.1 未打开。两个版本的 Escape 均未收起已展开的工具栏。触控打开及关闭查找均保留第 1 页。独立构建在阅读宿主控制器注册命令后，26.4 的首次 ⌘F 回退，试验改动已移除。实体键盘仍待验收。 iOS 通用设备版 Release 已构建并更新未签名候选包。

**SYS-01b iOS／iPadOS 正文翻页命令。** UIKit 正文响应器接入 Page Up／Page Down，与底部按钮共用上一页、下一页及分章滚动章的翻章规则。iPhone 18.1 和 iPad 26.4 模拟器各通过 60 项布局 XCTest，覆盖文字、PDF、竖排 WebKit、固定 EPUB 和漫画正文。另在 iPad 26.4 Release 以 XCUITest 向刚打开英文 TXT 的阅读器发送 Page Down，页脚仍停在第 1 页。实体键盘和应用级键盘事件仍待验收。

**SYS-01b iPadOS Page Up／Page Down 复验。** 在隔离构建中为 PDFKit、可选文字、竖排与固定版 EPUB WebKit、漫画视图接入同一翻页命令。46 项原生布局测试通过，包含向上述五类响应器直接发送命令并确认方向，以及缩略图、未提供翻页操作或移除阅读上下文时没有应用自身注册的翻页命令。在 iPad Pro 11 英寸（M4，18.1）和 iPad Pro 11 英寸（M5，26.4）打开两页 PDF，XCTest 注入 Page Down 后均停在第 1 页。点触控按钮可到第 2 页，继续注入 Page Up 均停在第 2 页。26.4 上另试验由 SwiftUI 正文取得焦点并处理按键，界面结果相同。已撤回两种试验，恢复后的 iPhone 16 Pro（18.1）原生布局套件 46 项通过，零失败。实体键盘的系统事件分发与正文焦点仍待实机验证。

**SYS-01b iPadOS 26.4 模拟器硬件键盘通道。** 在模拟器窗口已连接硬件键盘时，经 macOS 键盘事件向 iPad 发送 Page Down／Page Up，英文 EPUB 由第 1 页到第 2 页再返回。Escape 收起已展开的阅读工具并停在第 1 页。三键均通过应用级按键事件核对。实体 iPad 外接键盘仍待验收。[本轮按键事件与 EPUB 核对](#ipad-26-4-simulator-hardware-keyboard)

**SYS-01a iOS/iPadOS VoiceOver 续读卡返回目标。** 首页续读卡与同一本书的书架卡片使用独立焦点目标。从续读卡打开阅读器后，VoiceOver 开启且同一本书的续读卡仍可见时，返回焦点指向原卡片。卡片换书或已不可见时，使用可见的原书架卡片或回退书目。普通触控沿用原有的滚动恢复。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器各通过 86 项书库和排版测试，各跳过 1 项可选实样；iPhone 17 Pro 的 iOS 26.4 模拟器通过焦点目标专项。专项覆盖续读卡仍可见、卡片换书、从书库返回以及没有可见目标。实际 VoiceOver 播报、焦点跳转和实体键盘操作仍待验收。

**SYS-01a iPadOS 首页续读键盘焦点验证缺口。** 在 iPad Pro 11 英寸（M4，18.1）与 iPad Pro 11 英寸（M5，26.4）的隔离应用副本中，开启「全键盘控制」并核对开关已开启。系统无障碍树能够读到续读卡的书名、格式、页码和续读动作。两端各通过 XCTest 发送 14 次 Tab，续读卡的焦点属性未变，也没有可见焦点高亮。18.1 另通过 Simulator 捕获主机键盘发送 Tab，界面同样没有焦点变化。18.1 的系统设置对照能收到按键并进入搜索输入框。此次无法验证从卡片按空格进入、返回和再次激活的焦点链路。已恢复两台模拟器的全键盘控制设置，实体键盘待验收。[Apple 全键盘控制说明](https://support.apple.com/guide/ipad/control-ipad-with-an-external-keyboard-ipad5f765d6f/ipados)

**SYS-01a iPadOS 26.4 首页续读焦点复验。** 系统开启全键盘控制后，Tab 进入首页内容组，方向键可聚焦真实续读卡。三次空格分别打开英文 EPUB、从阅读器返回同一卡片，以及再次打开同一原文。核对焦点高亮和两次打开的页码。[全键盘控制复验](#ipad-26-4-full-keyboard-resume)

**SYS-01a iOS/iPadOS 阅读工具返回焦点。** SwiftUI 记录阅读工具按钮与工具栏内各操作的键盘及无障碍焦点。关闭工具时，如果焦点来自工具栏，将焦点交回阅读工具按钮。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）模拟器验证关闭排版面板、收起和重新展开阅读工具，正文和页码保持原位。独立模拟器开启全键盘控制后，XCTest 未观察到 Tab 将焦点移至排版按钮。全键盘控制及 VoiceOver 的实际焦点回退仍需真机验收。

**SYS-01a iPadOS 26.4 全键盘控制下的阅读工具焦点修订。** 焦点在「更多」时按 Escape，顶部「阅读工具」重新获得焦点，空格可直接重开工具栏。iPadOS 18.1 和 26.4 的普通键盘与触控复验也通过。[修订实测](#ipad-reading-tools-full-keyboard-escape)

**SYS-01a iPadOS 无障碍退出顺序。** 阅读工具按钮上的 SwiftUI 无障碍退出动作现在优先关闭可见的固定目录，再收起阅读工具。固定目录也提供关闭自身的无障碍退出动作。iPad Pro 11 英寸的 iPadOS 18.1 模拟器通过 42 项原生阅读布局回归。VoiceOver 双指擦除手势和实际焦点路径待设备验收。

**SYS-01a 阅读数据交换三语。** iPhone、iPad 和 Android 14 模拟器逐个语言从系统选择器导入有效与不支持版本的 JSON。核对预览分别显示匹配 1 本、缺少原书 1 本、无法定位 1 条与 0 天阅读统计，并验证版本错误以当前语言提示。三端模拟器均在简体中文、英语和日语环境下通过系统选择器保存文件，并显示对应语言的成功提示。逐份解析 9 个导出文件，确认 Windows v1 格式、测试书目的 SHA-256 标识以及第 2 页阅读进度。Android 14 另逐语验证取消有效文件的合并预览及拒绝截断 JSON，重启后原第 2 页和原有书签数量保持。确认合并同一有效文件后新增 1 条书签，仍保留本机第 2 页。iPhone 和 iPad 模拟器也逐语验证取消合并、截断 JSON 提示和重启后书库数据不变；两端确认合并后均在第 1 页新增 1 条书签，保留第 2 页进度。其余错误和真机仍待验收。

**SYS-01c Android 启动与导入偏好。** 设置中可开启「启动时继续上次阅读」和「单文件导入后立即打开」。Android 14 模拟器从系统文件选择器导入一份 PDF 后进入第 1 页，翻到第 2 页后冷启动并恢复该页。启用同一偏好时，在文件选择器多选两份 TXT 后返回书库，两份文件各入库一次。两个偏好默认关闭，系统「打开方式」仍可直接打开文件。

**SYS-01c iOS/iPadOS 启动与导入偏好。** 设置新增「启动时继续上次阅读」和「单文件导入后立即打开」，默认关闭。启动时优先恢复已有阅读场景，偏好开启时也可从书库继续最近打开且仍可续读的书。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器使用允许测试夹具出现在系统「文件」中的隔离构建，验证导入单份 PDF 自动打开、翻到第 2 页并退出后冷启动恢复、批量导入两份 TXT 后返回书库。真机仍待验收。

**SYS-01c／SYS-02 手机大字号设置返回。** Android 设置列表保留在子面板和系统文件选择器下方，并提供关闭操作。Android 14 的 360 dp 窗口在 200% 字号下，复现修复前取消启动设置会回首页。修复后逐项核对取消、保存单文件自动打开偏好、切换清透外观、系统导入与导出选择器取消、取消语言选择都可返回同一设置列表，关闭后返回首页。iPhone SE（第三代，iOS 18.1）最大辅助字号下实测保存单文件自动打开偏好、取消阅读数据导入文件选择器、返回设置并关闭；偏好已写入本机。Android 15 原生回归通过，Android APK、AAB 已更新并通过归档检查。真机待验收。[Android 启动设置](native/android/验收/2026-12-06/手机/settings-startup-large.png) · [Android 返回设置](native/android/验收/2026-12-06/手机/settings-return-large.png) · [iPhone SE 从文件选择器返回](native/ios/验收/2026-12-06/iPhone/se-settings-transfer-return-large.png)

**LIB-03c iOS/iPadOS 继续阅读可见性。** 首页推荐可直接隐藏，书库的图书菜单可恢复显示。隐藏后跳过首页推荐与启动续读候选，从书库主动重开后恢复推荐资格。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器实测隐藏当前推荐、换为另一本、重启后仍隐藏，再从书库打开原来的第 2 页并恢复推荐。Windows v1 交换回归验证只带隐藏标记的记录可导入，较早的未隐藏文件不会清除本机隐藏状态。Windows 应用及真机仍待验收。

**LIB-03c／SYS-02 移动端恢复显示后的合并。** 用户从书库主动重开隐藏的书，或用菜单恢复显示后，移动端保存这个本机选择。再次导入仅含旧隐藏标记的 Windows v1 文件时，保留本机恢复显示状态。没有本机选择的书仍可接受导入的隐藏标记，不含隐藏标记的旧文件仍不会覆盖本机的隐藏操作。iPhone 与 iPad 模拟器各通过 13 项数据交换测试，各跳过 1 项外部 TXT 夹具用例。Android 8.0 和 15 原生回归通过，覆盖 24 版书库升级、主动重开与菜单恢复、重开书库后重复导入。

**LIB-03c Android 继续阅读可见性。** 首页推荐可直接隐藏，书库菜单可恢复显示。隐藏的书仍保留原页，并跳过首页推荐与启动续读候选。Android 14 模拟器实测隐藏后切换推荐、重启保留隐藏状态，从书库打开原来的第 2 页后恢复推荐。仪器回归覆盖旧书库表升级、仅带隐藏标记的 Windows v1 记录导入导出，以及较早文件未隐藏时保留本机隐藏状态。Windows 应用及真机仍待验收。

**LIB-03c iOS/iPadOS 完读后的首页与续读位置。** iPhone 17 Pro（iOS 26.4）和 iPad Pro 11 英寸（iPadOS 18.1）各用隔离应用副本从首页续读 Harbor Notes EPUB 第 2 页，点「标为读完」后返回。原续读卡消失，书目仍可从首页书架打开，年度已读显示 1 本。结束应用并冷启动后结果保持，重新打开书目仍在第 2 页，完读按钮保持已读完，返回后年度统计仍为 1 本。两端各通过 1 项原生界面测试，保存的完读时间和第 2 页进度均已核对。真机及实际 VoiceOver 返回焦点待验收。[iPhone 冷启动首页](native/ios/验收/2026-12-06/iPhone/finished-book-home-cold.png) · [iPad 冷启动首页](native/ios/验收/2026-12-06/iPad/finished-book-home-cold.png)

**LIB-03c 移动端「全部在读」。** 早期构建的首页只展示一本主要推荐，存在多本已打开且可续读的书时可从「全部在读」按最近打开时间浏览。列表过滤已隐藏、已读完且未重读、尚未打开的书，固定页显示已存页码。iPhone、iPad 和 Android 14 模拟器界面验证同一组四本在读、隐藏、读完和未打开样本，从列表点第四本直接恢复第 2 页。真机仍待验收。

**LIB-03c iOS/iPadOS 首页多书续读。** 原生首页最多提供三本可横滑续读书，第四本及后续书目从「全部在读」进入。窄窗将阅读目标放在续读下方，宽窗放在旁边。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）用四本在读 PDF 和一本未读书验证第三本横滑可达、续读第 2 页、返回时重排后仍显示同一张书卡、隐藏后第四本补位、在读书清空后推荐未读书且目标入口可达。iPhone 修复前确实停留在旧水平偏移，修复后原书卡恢复可见。iPhone SE 18.1 和 iPhone 17 Pro 26.4 各通过 43 项书库回归、各跳过 1 项可选 KindleGen 实样，另通过续读选择与无障碍目标专项。iOS/iPadOS 未签名 Release ZIP 和 IPA 已重建并核对内容一致。实际 VoiceOver 与真机待验收。[iPhone 返回续读卡](native/ios/验收/2026-12-06/iPhone/home-multiple-resume.png) · [iPad 宽屏首页](native/ios/验收/2026-12-06/iPad/home-multiple-resume.png)

**LIB-03c Android 首页多书续读。** 最近三本可续读图书在首页横向排列，其余可从「全部在读」打开。四本样书的 Android 14 隔离界面测试确认首页横滑可达第三本，从书库切回首页保留横滑位置，按 Enter 进入第三本第 2 页，按返回后键盘焦点回到该书的卡片。第四本从完整列表打开并恢复第 2 页。Android 8.0 和 15 原生回归、Release APK 和 AAB 完整性及 APK 16 KB 对齐检查通过。真机及实际 TalkBack 仍待验收。[Android 首页](native/android/验收/2026-12-06/手机/home-multiple-resume.png)

**四端原型移动首页。** iOS 和 Android 原型同步续读条、完整在读列表和目标入口。浏览器验证手机上下排列、宽平板并排、四本样书的入口、第三本打开后返回焦点，以及目标明细入口。

**LIB-01 移动端从系统文件打开。** iOS/iPadOS 注册 EPUB、PDF、纯文本、HTML、DOCX 和 ODT。接到系统文件时保存本地副本并直接打开，已入库的同内容文件沿用原书和阅读位置。iPhone/iPad 各通过 43 项 XCTest。两台模拟器均以系统文件 URL 打开 TXT，iPad 另验证同内容改名去重及阅读中接收另一本书。Android API 34 模拟器从 Files 的「Open with」直接打开 TXT，并从系统分享面板批量发送同内容两份文件，最终书库中只有一条记录。Android 14 又从系统「文件」分享两本不同的 EPUB、一个同内容改名副本及一个损坏 EPUB。最终两本有效书各一条记录，副本与原件逐字节一致，损坏文件未入库。英文提示显示文件名及损坏原因。Android Instrumentation 回归通过。独立的 iOS 18.1 iPhone 模拟器另经系统文件 URL 分别打开 DOCX、ODT、EPUB、PDF、CBZ 和 HTML，核对实际格式、打开记录及入库副本的 SHA-256 值。已打开的 EPUB 再以同内容改名文件交接，库内保留唯一书目。损坏 EPUB 按文件名报告错误且未入库。iPhone 与 iPad 的新增批量导入回归验证混合坏文件、改错扩展名和重复文件仍能保存并重开成功项。独立 iPhone 16 Pro 模拟器另从「文件」App 快速查看中打开原生分享面板，选择 SeaReader 后进入 EPUB 正文。翻到第 2 页、返回首页再续读，核对页码、唯一书目及原书字节。iPhone 模拟器从「文件」App 同时选择两本内容不同且从未入库的 EPUB，分享面板显示两个文稿，点 SeaReader 后只保存其中一本。UIKit 场景 URL 回调试验复测仍漏一本，本轮保留原有单文件入口。应用内多选导入已通过独立回归。原生分享扩展随后通过相同的 iPhone 多选路径接收两本 EPUB。分享完成后打开 SeaReader，书库显示两本书，副本逐字节匹配，待导入目录已清空。分享扩展对无法读取的附件按文件名提示，同时保留已成功复制的文件。iPhone 与 iPad 回归模拟三份附件中间一份传输失败，核对两个成功项均入库、残件未进入队列，并验证全批失败时无待导入记录。iPadOS 18.1 模拟器随后从系统分享面板实测两本有效 EPUB 与一份损坏 EPUB，两本入库并保留原字节。书库提示损坏文件名和原因，可关闭提示。带 App Groups 签名的真机待验收。

**LIB-01b Android 并发导入。** 两个书库实例同时导入同一份 TXT。旧版在 Android 8.0 模拟器报 `UNIQUE constraint failed: books.id`，失败路径可能删除先完成入库的原件。修复后以同一 SQLite 事务复核是否已入库、移动原件及写入书目，文件解析在事务之外。Android 8.0 测试签名 Release 原生回归验证两次调用返回同一书目，数据库只有一条记录，原件字节完整，改名重导仍复用记录。从书库重新读取页码和标注也通过。 Android 15 另用同一测试签名 APK 通过通用原生回归和全部十二份多语言 TXT／EPUB。两台模拟器上的仪器测试均返回 `INSTRUMENTATION_CODE: -1`。

**LIB-01b iOS/iPadOS 重导与原件恢复。** 复制和计算内容哈希后先查书库，已存在的书目复用原记录；若私有原件缺失，则将核对过的副本用原文件名恢复。只解析新内容，解析结束后再次检查书库以处理并发导入。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器各通过 41 项书库测试，另各跳过 1 项可选 KindleGen 样本。新增原生回归同时导入原 EPUB 和扩展名改为 `.pdf` 的副本，书库只保留一条记录。删除本地原件后并发重导，核对原件字节、导入时间、页码、原文锚点、书签笔记及重开后的唯一记录。iPhone 17 Pro（iOS 26.4）另用隔离应用通过系统文件 URL 打开改名 EPUB，恢复缺失原件并直接打开第 2 页，核对相同 SHA-256、原书名、日期、收藏和书签。已重建并校验 iOS 通用设备未签名包。真机待验收。[iPhone 系统重新打开原页](native/ios/验收/2026-12-06/iPhone/system-reimport-restored-page.png)

**LIB-01b Android 重导与原件恢复。** 新增原生回归，在已有第 2 页位置和笔记的书库中删除 EPUB 私有副本，从扩展名改为 `.pdf` 的同内容副本恢复，核对书目及原件字节、保存日期、页码、笔记和临时导入文件。Android 8.0 和 15 仪器回归通过。首台 Android 8.0 模拟器缺少可用 WebView 提供程序，改用有提供程序的同版本模拟器。Android 14 和 15 手机模拟器从系统 Downloads 内容 URI 以 `ACTION_VIEW` 打开同内容 EPUB，均恢复缺失原件并进入原第 2 页，核对章节原文、唯一本书目、原导入日期、收藏和笔记。已清除测试下载及书目。真机待验收。[Android 14](native/android/验收/2026-12-06/手机/reimport-restored-api34.png) · [Android 15](native/android/验收/2026-12-06/手机/reimport-restored-api35.png)

**LIB-01a iOS/iPadOS 书库拖放。** 原生书库接收拖放文件，在系统回调允许访问时启动读取，并暂存本地副本。复用文件内容识别和哈希去重，损坏项显示文件名，其他有效书继续入库。iPhone 16 Pro 的书库回归 37 项通过，1 项可选 KindleGen 样本跳过，覆盖文件 URL、PDF 文件提供者、改名副本与损坏 EPUB。iPadOS 18.1 独立界面构建从测试拖放源向空书库拖入 PDF，再重复拖入一次。XCUITest 验证书库可见且仅列出一条书目，索引和原文件校验确认副本逐字节一致。同一 iPadOS 18.1 模拟器还在系统「文件」App 与 SeaReader 的左右分屏中，从「我的 iPad」拖入独立 PDF。用原生 XCUITest 完成长按拖放，确认书库索引只有一条记录且副本逐字节匹配。翻到第 2 页、移除来源文件后退出阅读并重新打开，另一次 XCUITest 核对「阅读进度」仍为第 2 页。真机拖放待验收。已重建未签名 iOS/iPadOS 发布候选包。

**LIB-01a Android 书库拖放。** 原生书库接收系统拖放传来的内容 URI，导入结束后释放临时读取授权。Android 15 模拟器通过原生拖放测试从测试拖放源一次拖入 PDF、TXT、改名副本和损坏 EPUB。手机视口和约 820 dp 宽屏视口均验证 PDF、TXT 各建立一条书目、保存的副本与原件逐字节一致，损坏项的反馈包含文件名。宽屏测试后恢复模拟器原密度。Android 8.0 原生仪器回归通过。同一 Android 15 模拟器以两个并排的系统自由窗口进行跨应用拖放。独立测试发送方通过非公开内容提供者传递 PDF 和 TXT。系统在拖放时向 SeaReader 授予临时读取权限，导入后两项授权均消失，书库副本与发送方原件逐字节一致。卸载发送方并断开默认网络后，SeaReader 仍能打开 PDF 第 1 页并显示 TXT 正文。另在 Android 15 使用系统最近任务建立「文件」App 与 SeaReader 的上下分屏，从内置存储 Download 中选中测试 PDF，再拖到 SeaReader 书库。系统报告拖放成功，入库副本逐字节匹配。移除 Download 原件后，仍可打开 PDF、翻到第 2 页，并退出阅读后重新打开恢复第 2 页。真机仍待验收。

**LIB-01 Android 分享文件的元数据回退。** 文件来源仅授权读取内容、拒绝查询显示名时，应用继续读取文件，并在可用时从 URI 取得文件名。Android 14、15 模拟器通过独立发送应用交付四个带系统读取授权的附件，验证元数据查询失败的有效文件与普通文件均原样入库，同内容副本去重，损坏文件单独提示文件名。Android 8.0 原生回归通过。 Android 14、15 另通过五附件分享复测，提供方报告超过 512 MiB 时，应用在打开文件流前按文件名拒绝该项；不提供大小或不支持该字段时仍尝试读取，复制过程继续执行同一上限。其余有效文件逐字节入库，损坏项单独提示。

**LIB-01 系统打开的格式验证。** iOS/iPadOS 增加 FB2、CBZ 和 Kindle 文件类型声明。iPhone/iPad 模拟器各 43 项 XCTest 通过，系统文件 URL 实测均直接打开 EPUB、PDF；iPad 还验证了 HTML、DOCX、ODT、FB2、CBZ 和 AZW4。iPad 从第 2 页退出后打开改名的同内容 EPUB，回到第 2 页且只有一条书目。Android API 34 模拟器从 Files 直接打开固定版 EPUB 和两页 PDF，并在重开 EPUB 时恢复第 2 页。Kindle 的其余扩展名、FB2 ZIP 的系统入口及真机待专项验收。

**LIB-01／FMT-04 旧版 Kindle 与压缩 FB2。** iOS/iPadOS 原生读取无 DRM 的未压缩和 PalmDOC 压缩 MOBI 正文，使用书内编码和可用元数据，并按正文标题分章。两台模拟器各通过 44 项 XCTest，覆盖 Windows-1252 字符、两条压缩记录、章节顺序和拒绝 DRM。iPad 从系统文件入口实测打开 MOBI、AZW 与 PRC 样本。Android API 34 从 Files 分享 FB2 ZIP，书库识别为 FB2，并打开阅读第一章，Instrumentation 回归通过。iOS/iPadOS 的 FB2 ZIP 系统入口见下项。

**LIB-01／FMT-04 Android 压缩 FB2 系统打开。** Android 新增 `application/zip` 和 `application/x-zip-compressed` 的系统打开声明，并接受后者的分享类型。修复前 Android 14 查询 ZIP 打开方式无 SeaReader；修复后系统通过两种 MIME 类型和 MediaStore 的内容 URI 打开书籍。普通 `.zip` 与改名 `.fb2.zip` 最终保留同一条 FB2 书目，原件字节一致。普通文本 ZIP 的失败提示包含文件名，未新增书目。系统打开入口通过 intent 分发验证。另在 Android 14 系统「文件」实测同时选中三个 ZIP，从原生分享按钮发送，两个同内容的 FB2 归为一本，普通文本 ZIP 保留具名错误提示，原件字节一致。第三方文件管理器的「打开方式」菜单及真机待验收。Android 8.0 和 15 原生回归、Release APK／AAB 完整性及 16 KB APK 对齐检查通过。

**LIB-01／FMT-04 iOS/iPadOS 从系统打开压缩 FB2。** SeaReader 注册为 ZIP 的备选查看器，并按归档内容识别图书。iPhone 和 iPad 模拟器均通过系统文件 URL 打开 `.fb2.zip`，把同一文件改名为普通 `.zip` 后仍只保留一条记录，并恢复预置的第 2 章位置。书库 XCTest 每端 24 项通过，另有 1 项混合 Kindle 样本跳过。含普通文本文件的有效 ZIP 被拒绝，未留下书目或临时导入文件。Files 分享面板和真机仍待验收。

**FMT-04 Android 文本书格式。** Kotlin 阅读器可导入 FB2／FB2 ZIP、HTML、DOCX 和 ODT，提取可用书名、作者和章节标题，复用正文分页与目录跳转。API 34 Instrumentation 用 Windows 共用样本从正常书库入口导入，重开本地副本，核对格式、元数据、两个章节、正文标记及其顺序。HTML、DOCX 和 ODT 当前按正文重排，原始版式与插图尚待验收。Android 的 CBZ 和无 DRM 的 AZW4 Print Replica 已实现原稿页读取。旧版 MOBI／AZW／PRC 已可按正文重排。AZW3／KF8 已可重组并重排正文。

**FMT-04a Android DOCX 章节和修订正文。** Kotlin 阅读器补齐 Strict 与 Transitional WordprocessingML 的正文识别，从样式表读取自定义标题名称和大纲级别，保留插入内容并跳过删除修订。Android 8.0 和 15 原生仪器回归使用两种命名空间的夹具，逐项核对两个自定义章节、目录顺序、正文、制表符及换行。Android 14 从 Downloads 的 DOCX 内容 URI 通过系统打开 Strict 样本，核对第一章内容、向前翻页、冷启动从首页续读回第二章、唯一书目及原文件字节。APK、AAB 已重新构建并通过归档检查。真机待验收。[Strict DOCX 冷启动续读](native/android/验收/2026-12-06/手机/strict-docx-cold-page-2.png)

**FMT-04a 移动端 ODT 可见正文。** iOS/iPadOS 和 Android 对照桌面规则，保留 ODT 正文中的脚注编号与空格，略过批注、修订记录、脚注正文及绘图中的文字。Android 在没有当前作者时读取原始作者字段。共用 ODT 夹具从书库导入后核对两章目录、可见文字、双空格、四类隐藏标记和作者。iPhone 16 Pro 与 iPad Pro 11 英寸各通过 42 项书库测试，各跳过 1 项可选 KindleGen 用例；Android 8.0 和 15 原生回归、macOS 127 项冒烟检查通过。Android 14 经系统内容 URI 导入、翻页、冷启动并从系统重开原第 2 页，iPhone 17 Pro（iOS 26.4）通过系统文件 URL 打开原第 2 页并显示脚注编号，两端核对原件字节。iOS 未签名包与 Android APK、AAB 已重新构建并通过归档检查。真机待验收。[iPhone ODT 第 2 页](native/ios/验收/2026-12-06/iPhone/odt-system-page-2.png) · [Android ODT 冷启动第 2 页](native/android/验收/2026-12-06/手机/odt-cold-page-2.png)

**FMT-04a 移动端旧版 ODT 高亮。** 打开原书时，iOS/iPadOS 在原章节内、Android 在全文分页中用唯一匹配的摘录恢复失效坐标，保留高亮的附注。iPhone 16 Pro 和 iPad Pro 11 英寸各通过 42 项书库测试，各跳过 1 项可选 KindleGen 样本。Android 8.0 和 15 原生回归通过。Android 14 从启动器冷启动续读第 2 页，显示原文，并将旧第 3 页的高亮持久化到第 2 页，附注保持原样。多处匹配的摘录保留原记录。旧版页书签、无法唯一匹配的高亮及真机仍待验收。

**LIB-01／FMT-04 Kindle 导入错误三语。** iOS/iPadOS 将 Kindle DRM、记录损坏、不支持的压缩与编码等读取错误接入简中、英语和日语资源。Android 对 DRM、压缩、编码、版本和记录目录使用系统资源，保留具体失败原因。iPhone 和 iPad 18.1 用日语测试配置各通过 39 项书库测试，各跳过 1 项可选夹具用例，另核对英语和日语 DRM 文案。Android 8.0、14、15 核对受保护的 MOBI 与 AZW4 导入失败的错误资源及三语 DRM 文案，通用原生回归、Release APK、AAB 和 lint 通过。已更新 iOS/iPadOS 未签名设备候选包，并在归档内核对英语与日语 DRM 文案。Android 14 模拟器另在简中、英语、日语界面从应用书库进入系统文件选择器，逐语选中同一份受保护 MOBI，核对弹窗标题、文件名和对应 DRM 原因。每次失败后检查书目 ID 列表与测试前一致，临时导入目录无新增。iPhone 16 Pro 和 iPad Pro 11 英寸 18.1 使用独立测试构建，通过原生书库的系统文件选择器逐语导入同一受保护 MOBI。六次均在弹窗显示文件名和对应 DRM 原因，测试书库无索引或暂存文件，原样本字节不变。测试构建仅为夹具提供独立文件共享目录和隔离 App Group。真机仍待验收。

**FMT-04 Android 固定页。** CBZ 按文件名自然顺序显示图片页，读取可用的 ComicInfo 元数据。AZW4 Print Replica 从未压缩、无 DRM 的记录中提取唯一主 PDF，使用 PdfRenderer 渲染。API 34 Instrumentation 用 Windows 共用样本验证了漫画 1／2／10 页顺序和像素、AZW4 两页的尺寸与不同内容、拒绝带 DRM 的样本变体及临时文件清理。两种格式均验证 Windows v1 页码导出和再导入定位。压缩或带附加记录的 AZW4、实际软件往返及真机手势仍待验证。

**FMT-04 Android 旧版 Kindle 文本书。** 支持无 DRM、未压缩或 PalmDOC 压缩的旧版 MOBI／AZW／PRC，读取 UTF-8／Windows-1252 正文及可用书名、作者，优先使用原书 NCX 目录，缺少可用索引时按正文标题生成目录。API 34 Instrumentation 使用合成样本验证两条文本记录、字面量、重复回溯、空格短码及 Windows-1252 字符，并用本机已有且校验过 SHA-256 的 Windows 共用 MOBI／AZW／PRC 样本验证真实压缩文件的导入、重开和标题。原始版式尚未实现。

**FMT-04 Android AZW3／KF8。** Kotlin 阅读器可从单独的无 DRM KF8 文件恢复索引中的正文骨架和片段，排除 CSS 等资源流，再按正文分页和生成标题目录。API 34 Instrumentation 验证含两个正文部分、UTF-8 片段和独立资源流的合成样本，拒绝错误的片段索引；也验证 Windows 共用 PalmDOC 压缩 AZW3 样本的书名和实际正文。完整原书 CSS、嵌入字体和固定版式仍待实现。内嵌位图见下项。[KF8 索引参考](https://github.com/kevinhendricks/KindleUnpack/blob/master/lib/mobi_index.py)

**FMT-04 Android Kindle 正文粗斜体。** MOBI 与 KF8 的原生横排正文保留书内粗体和斜体标记。样式作为独立区间随文本分页，正文字符不变，交由原生 TextView 与查找高亮、选字和插图共用。Android 8.0、14、15 模拟器从书库导入并重开带粗体和斜体的 KF8 样本，核对相应区间、插图、正文位置及目录。iPhone 16 Pro（18.1）用同一夹具通过导入、图文及目录回归。Android Release APK、AAB 和 lint 通过。原书 CSS、字体和固定版式仍待实现。

**FMT-04 iOS/iPadOS Kindle 正文粗斜体。** MOBI 和 KF8 保留标记的粗体和斜体，UIKit 使用当前阅读字体和字号叠加原书字形属性。分页及插图前后的文本块只取各自相交的样式区间，UTF-16 正文偏移沿用原值。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器书库套件各通过 37 项，另各跳过 1 项可选夹具用例。测试从书库打开与 Android 共用的 KF8 样本，核对三种排版预设下的粗斜体字形属性、正文、插图和目录。macOS 冒烟回归通过。含此改动的 iOS/iPadOS 通用设备 Release 已构建，主程序和分享扩展为 arm64，更新了本机未签名候选包。原书 CSS、嵌入字体、固定版式和真机仍待验收。

**FMT-04 Android KF8 内嵌 CSS 字重与斜体。** 原生阅读器读取 FDST 中由书内链接引用的样式流，并解析文档样式表和行内声明的粗斜体。复用现有标签、类、ID 选择器和原生正文样式区间，支持段内继承与局部重置。Android 8.0、14、15 从书库导入并重开与 iPhone、iPad 共用的 AZW3 测试样本，核对粗斜体范围、恢复普通字形、正文及目录，并确认越界样式链接不阻断阅读。Release APK、AAB 和 lint 通过。另用同一份共用夹具将第二条目录的跳转目标设在带粗斜体的段落中间。Android 8.0、14、15 核对目录页从目标词组开始，前后仍为粗斜体，下一段恢复普通字形。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）专项核对章节内 UTF-16 偏移和相同样式，均通过。复杂 CSS、嵌入字体、固定版式和真机仍待验收。

**FMT-04 Android KF8 复合选择器。** 粗斜体支持组合标签、类和 ID，以及直接子元素和后代选择器。共用 AZW3 夹具在目录目标之后放置同类名的直接子元素和间接后代，验证两者字形不同，并核对低优先级的较晚规则不会覆盖高优先级规则。Android 8.0、14、15 通用仪器套件、Release APK、AAB 和 lint 通过，iPhone 与 iPad 专项回归通过。完整 CSS、嵌入字体和固定版式仍待实现。

**FMT-04 iOS/iPadOS KF8 内嵌 CSS 字重与斜体。** 原生阅读器从 FDST 读取书内 `kindle:flow` 样式表，也识别文档内 `style` 和行内声明中用于粗斜体的字重和斜体规则。样式可从正文父元素继承，局部 `normal` 可取消对应属性。样式表仅在书内解析，越界流引用跳过。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器分别从书库打开含有效和无效样式流引用的测试 AZW3，核对粗斜体范围、子元素重置、原有正文和目录。两端各通过 38 项，另各跳过 1 项可选夹具用例。macOS 冒烟回归通过。完整 CSS 级联、字体资源和固定版式仍待实现。

**FMT-04 移动端 KF8 粗斜体声明优先级。** 对受支持的字重与斜体属性，两端识别 `!important`，再按选择器优先级和源顺序解析冲突。共用 AZW3 夹具验证书内重要声明覆盖普通行内声明，行内重要声明胜过书内重要声明，以及同一行内样式中后写的普通声明不覆盖重要声明。 对字重和斜体，`inherit`、`unset` 按父元素应用，`initial` 恢复普通字形。共用样书验证单独保留粗体或斜体、显式继承覆盖粗斜体标签的默认样式，以及重要继承声明的优先级。Android 8.0、14、15 原生回归、Release APK、AAB 和 lint 通过。iPhone 和 iPad 18.1 书库套件各通过 39 项，各跳过 1 项可选夹具用例。macOS 冒烟回归通过。

**FMT-04 移动端 KF8 嵌套选择器。** 共用 AZW3 样本在两个同名嵌套容器内验证混合使用子元素和后代选择器的规则。iOS 修复前未保留内层段落的粗体，修复后选中正确的外层祖先。直接子元素按后写规则显示斜体，容器外的对照仍用普通字形。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）各通过 86 项书库与排版测试，另各跳过 1 项需外部 KindleGen 样本的用例。Android 8.0、14、15 模拟器的通用原生仪器回归通过，macOS 共享解析器冒烟测试通过 127 项。

**FMT-04 移动端 KF8 正文样式继承。** iOS/iPadOS 和 Android 修复按目录拆分正文时丢失外层样式的问题。两端用同一 AZW3 样本复现并验证书根的粗体、正文容器的斜体、分节容器取消粗体、段落局部恢复普通字形。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器各通过 86 项书库和排版测试，各有 1 项可选外部 KindleGen 实样用例跳过。Android 8.0、14、15 模拟器原生回归通过，Release APK、AAB 和 lint 通过。macOS 共享解析器冒烟测试通过 127 项。

**FMT-04 移动端 KF8 选择器优先级。** Swift 解析器分别比较 ID、类和标签计数，Android 解析器保留同一选择器中重复限定符的计数。两端共用的 AZW3 测试样本验证一条 ID 规则的粗体优先于后写的十一个重复类限定符，以及两个重复类限定符的斜体优先于后写的单类规则。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器各通过 86 项，另各跳过 1 项可选实样用例。Android 8.0、14、15 模拟器原生回归、Release APK、AAB 和 lint 通过。macOS 共享解析器通过 127 项冒烟测试。

**FMT-04 移动端 KF8 屏幕样式。** 原生解析按样式块处理基本媒体类型。共用 AZW3 样本验证屏幕粗体、后写的印刷规则及印刷区块后的普通斜体规则。修复前两端均漏掉目标粗体，修复后均保留屏幕粗体及随后定义的斜体。带视口宽度等条件的媒体查询仍待实现。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器各通过 86 项书库和排版测试，各跳过 1 项可选实样测试。Android 8.0、14、15 原生仪器回归、Release APK、AAB 和 lint 通过。macOS 共享解析器通过 127 项冒烟测试。[CSS 媒体类型定义](https://www.w3.org/TR/mediaqueries-4/#media-types)

**FMT-04 移动端 KF8 样式表媒体属性。** iOS/iPadOS 和 Android 在处理书内 `style` 和 `link` 时先检查 `media`。共用 AZW3 样本验证印刷专用内嵌样式及独立样式流均不会改变屏幕字形，包含屏幕类型的媒体列表生效。同一 flow 先由印刷链接引用，再用于屏幕时仍可读取。iPhone 和 iPad 的 18.1 模拟器各通过 86 项书库和排版测试。iPhone 17 Pro 的 26.4 模拟器通过相同样式专项及本机的 KindleGen 混合实样，后者在两台 18.1 的专项构建中各跳过一次。Android 8.0、14、15 原生仪器回归及 Release APK、AAB、lint 通过。macOS 共享解析器通过 127 项冒烟测试。

**FMT-04 移动端 KF8 样式表引用顺序。** iOS/iPadOS 和 Android 保留每次样式表引用的位置。共用 AZW3 样本先链接粗体规则、用内嵌规则恢复普通字形，再次链接原样式表。两端修复前漏掉最后的粗体，修复后按最后一次引用显示。Android 按独立样式表解析，共用样本同时核对上一份样式表的媒体区块缺少结尾时，后续样式仍能显示斜体。iPhone 和 iPad 的 18.1 模拟器各通过 86 项书库与排版测试，各跳过 1 项可选 KindleGen 实样用例。Android 8.0、14、15 模拟器原生回归和 Release APK、AAB、lint 通过。macOS 共享解析器通过 127 项冒烟测试。

**FMT-04 移动端 KF8 样式声明边界。** 原生解析在识别声明分隔符时保留引号与函数括号内的分号。两端共用的 AZW3 样本验证行内 URL 里的分号不会让正文误加粗，样式表字体名里的分号不会让正文误加斜体，真正的粗斜体声明仍生效。iPhone 和 iPad 的 18.1 模拟器各通过 86 项书库与排版测试，各跳过 1 项可选实样用例。Android 8.0、14、15 模拟器原生回归，Release APK、AAB 及 lint 通过。macOS 共享解析器通过 127 项冒烟测试。

**FMT-04 移动端 KF8 样式表 UTF-8 BOM。** 在解析书内样式表前识别开头的字节顺序标记，保留首条规则及其在层叠中的位置。共用 AZW3 夹具让首条规则决定 `Priority` 的粗体。Android 15 修复前该文本无样式，修复后 Android 8.0 和 15 原生回归通过，iPhone 与 iPad 18.1 的样式优先级专项均通过。macOS 共用解析器通过冒烟测试。Android Release APK 与 AAB 完整性通过，APK 通过 16 KB 对齐检查，Lint 为零错误、105 警告。iOS/iPadOS 未签名候选包已重建并解包核对，SHA-256 为 `89aee9d955ac160b48f0d3fab0216fa64d991477fa4e6bb10eb5e05eb8be814b`。

**FMT-04 移动端 KF8 样式函数边界。** 内嵌书样的 CSS `url(...)` 参数包含花括号，解析时保留所属规则，继续应用后写的粗体声明。Android 15 修复前 `QuotedStyle` 无粗体，修复后 Android 8.0 和 15 原生回归通过。iPhone 与 iPad 18.1 的样式优先级专项及 macOS 共用解析器冒烟测试通过。Android APK、AAB 与 16 KB 对齐检查通过，Lint 零错误、105 警告。iOS/iPadOS 未签名候选包已重建并核对主程序和分享扩展，SHA-256 为 `223e13f7bf915c532ee89101abb95b60f36fae56c88e1e3fd0eb6a2680538e58`。

**FMT-04 Android Kindle 正文插图。** 原生阅读器按 MOBI `recindex` 和 KF8 `kindle:embed` 引用读取内嵌位图，并在对应正文位置显示图片及可访问描述。Android 14 Instrumentation 用含插图的 MOBI 和 AZW3 样本验证图片像素、前后正文以及目录保留。模拟器界面也核对了两种格式的图片描述和显示像素。KF8 同时识别 SVG 容器内的位图引用。Android 8.0、14 和 15 原生仪器回归从正常书库入口导入与 Apple 移动端相同的 AZW3 夹具，重新打开后核对 SVG 内嵌位图的参考像素、图像在前后正文间的字符位置、可访问名称及原书目录。SVG 矢量绘制、外部资源、真实 Kindle 出版物及真机仍待验收。

**FMT-04 iOS/iPadOS HUFF/CDIC。** 原生 Swift 读取旧版 MOBI 的 Huffman 表和多记录 CDIC 词典。iPhone/iPad 模拟器各通过 46 项 XCTest，覆盖递归短语、多段词典及拒绝循环引用；从书库正常导入 KindleGen 的 HUFF/CDIC 与未压缩两份样本，逐章正文一致。iPad 另从系统文件入口打开压缩样本。macOS 共享阅读器冒烟测试 127 项通过。真机仍待验收。

**FMT-04 Android HUFF/CDIC。** Kotlin Kindle 读取器支持 Huffman 码表与多记录 CDIC 词典。API 34 Instrumentation 验证两个词典记录、递归短语解压、循环拒绝，并把 libmobi 测试库的 KindleGen HUFF/CDIC 样本与未压缩对照文件分别经正常书库入口打开，逐页比较正文一致。该实样验收覆盖旧版 MOBI 正文，HUFF/CDIC 压缩的 KF8 组合样本仍待验证。[KindleUnpack 格式参考](https://github.com/kevinhendricks/KindleUnpack/blob/master/lib/mobi_uncompress.py) [libmobi 样本库](https://github.com/bfabiszewski/libmobi/tree/public/tests/samples)

**FMT-04 Android 旧版 Kindle NCX。** 原生目录读取旧版 MOBI／AZW／PRC 的原书条目、层级和正文目标。API 34 Instrumentation 验证使用不同于正文标题的 Windows-1252 目录名，并核对 Windows 共用 AZW／PRC 样本的四个分级条目及第二章的正文目标。无可用索引时仍可使用正文标题。Android 8.0 和 14 模拟器从书库打开三种扩展名的样本并点按原生目录。MOBI 样本点选缩进的「Retour au port」，核对第二页正文「Final entry.」。AZW 和 PRC 样本均显示四条原书目录，其中两条为子条目，点选「Test chapter 2」后正文显示「Test page 2」。三个用例均通过「返回原位」恢复原页与正文。AZW 和 PRC 使用同一份字节内容，分别验收两个扩展名。Android 8.0 和 15 原生仪器回归通过。真机触控待验收。[NCX 格式参考](https://github.com/kevinhendricks/KindleUnpack/blob/master/lib/mobi_ncx.py)

**FMT-04 iOS/iPadOS AZW3／KF8。** Swift 阅读器对独立的无 DRM KF8 文件按索引重组正文骨架和片段，排除 CSS 等非正文流，按正文标题生成章节。iPhone/iPad 模拟器各通过 48 项 XCTest，覆盖 UTF-8、两个正文部分、有无 HUFF/CDIC 压缩的合成对照、损坏片段索引及共享的真实 KindleGen AZW3 正文。iPad 另从系统文件入口打开该真实样本。macOS 共享阅读器冒烟测试 127 项通过。原样式及资源和真机待进一步验收。

**FMT-04 iOS/iPadOS Kindle 正文插图。** 原生 Swift 阅读器按 MOBI `recindex` 和 KF8 `kindle:embed` 显示内嵌位图，保留原有 UTF-16 正文位置和目录锚点。iPhone 与 iPad 模拟器分别打开与 Android 共用的 MOBI、AZW3 样本，核对书名和实际插图像素。两端书库 XCTest 各 25 项通过，另有 1 项混合 Kindle 实样因缺少可选夹具跳过。macOS 冒烟测试 127 项通过。另用独立 AZW3 夹具从书库导入 SVG 容器引用的内嵌位图，核对可解码图像、正文偏移、可访问名称和原有目录。iPhone 16 Pro（iOS 18.1）、iPad Pro（iPadOS 18.1）与 iPhone 17 Pro（iOS 26.4）模拟器书库套件各通过 37 项，另各跳过 1 项可选夹具用例，零失败。macOS 冒烟回归通过。SVG 矢量绘制、外部资源、真实出版物和真机仍待验收。

**FMT-04 KindleGen 混合实样插图。** 用 libmobi 已固定哈希的 `sample-multimedia.mobi` 核对实际 KindleGen 文件。iPhone 与 iPad 各通过 26 项书库 XCTest，旧版 MOBI 和 KF8 读取同一张 JPEG，字节的 SHA-256 与 libmobi 提取结果一致。Android 14 对两种正文分别核对图片数量、420×420 解码尺寸和参考像素。iPhone 与 iPad 也分别从系统文件入口打开拆分出的 MOBI 与 AZW3。商业出版物、SVG、字体和真机仍待验收。

**FMT-04 iOS/iPadOS Kindle 原书 NCX。** 读取 MOBI 与 AZW3 的标题、层级和段落目标；KF8 的目标在正文片段重组后映射到阅读位置。目录索引损坏时仍可按正文标题浏览。iPhone/iPad 模拟器各通过 49 项 XCTest，包含真实 KindleGen 旧版 MOBI 的四个分级条目，以及含多字节字符和章内偏移的 AZW3 合成样本。iPad 原生界面点选第二条 AZW3 目录后进入第 2 页，书库记录指向第二章的 UTF-16 偏移 28，点「返回原位」恢复第 1 页与原锚点。macOS 共享阅读器冒烟测试 127 项通过。独立 AZW3 文件的真实 NCX 样本与真机操作待验收；真实混合 Kindle 样本另见下项。

**FMT-04 移动端混合 Kindle。** 识别有效的版本边界后，iOS/iPadOS 和 Android 优先读取无 DRM 的 KF8 正文。正文、压缩词典与目录记录按 KF8 头的相对索引读取。两端用合成样本核对两版正文的区别、压缩正文和目录、拒绝受保护的 KF8 头，以及边界损坏时读取可用的旧版正文。用 libmobi 的真实 KindleGen 混合样本核对书名、正文及目录，iPad 另从系统直接打开扩展名为 MOBI 的样本。iPhone/iPad 模拟器各通过 51 项 XCTest，Android API 34 Instrumentation 回归通过。旧版正文锚点如何对应 KF8 段落、样式及插图、真机待验收。[libmobi 混合样本](https://github.com/bfabiszewski/libmobi/blob/public/tests/samples/sample-multimedia.mobi)

**LIB-03／FMT-04 混合 Kindle 老书续读。** 已按 MOBI 入库的混合书继续使用旧版正文，保留原有页码、原文位置和标注；新入库的同类书仍优先读取 KF8。改名后重复导入仍使用已有书目与入库版本。iPhone/iPad 模拟器回归验证旧书第 2 页、笔记和高亮仍对应旧版正文，Android 用持久化书目复测去重、页码和页笔记，并从模拟器首页点「继续阅读」，恢复旧版第 2 页并打开升级前的笔记。真机与跨版本段落转换待验收。

**FMT-04 Android KF8 NCX。** 阅读器将目录项的片段编号和片段内字节偏移映射到重组后的正文，显示原书名称和层级。API 34 Instrumentation 验证 UTF-8 标签、非零偏移、损坏索引的正文标题回退及 Windows 共用 AZW3 样本回归。模拟器原生目录实测选择第二个分级条目，跳到第三页的对应正文片段。真实含 NCX 的 KF8 文件及真机手势待验收。

**VIS-01 移动端 PDF／AZW4 原稿首页封面。** iOS/iPadOS 和 Android 在书架显示时后台从第 1 页渲染最长边 256 像素的封面，存盘后重开复用。已入库书籍可后台补齐。iPhone/iPad 模拟器各通过 53 项 XCTest，Android Instrumentation 回归通过；两端检查 PDF、AZW4 封面与首页像素一致、与第 2 页不同。iPad 书库截图确认显示测试 PDF 的洋红首页，Android 原生书架在已入库书卡像素中确认同色并落盘。真机书架滚动、其他格式封面待验收。

**VIS-01 移动端 FB2／FB2 ZIP 封面。** iOS/iPadOS 和 Android 根据书内的封面引用提取嵌入图片，支持压缩包；引用失效时沿用书架插画，正文可读。已有书目缺封面时在书架后台补齐。iPhone/iPad 模拟器各通过 54 项 XCTest，Android Instrumentation 通过，覆盖普通和压缩样本、前置干扰图片、无效引用和缓存复用。iPad 书架实测显示指定封面，Android API 34 在已有 FB2 ZIP 书卡上核对青绿色封面像素并确认缓存落盘。真机滚动表现与其他格式的嵌入封面继续验收。

**VIS-01 移动端 Kindle 原书封面。** iOS/iPadOS 和 Android 按 MOBI／AZW3 的书内封面索引取图，兼容混合 Kindle 共用资源区，已有书可在书架补齐。iPhone/iPad 模拟器各通过 55 项 XCTest，Android Instrumentation 与 macOS 127 项冒烟测试通过。真实 KindleGen 混合样本提取的 JPEG 与桌面 mobitool 输出 SHA-256 一致，iPad 书架实测显示该封面。Android API 34 对已入库混合样本核对指定图片的屏幕像素和缓存落盘。越界封面索引回到默认插画，正文仍可打开。真机书架滚动仍待验收。[libmobi 封面索引实现](https://github.com/bfabiszewski/libmobi/blob/public/tools/mobitool.c)

**FMT-04 移动端 FB2 正文插图。** iOS/iPadOS 与 Android 在原生阅读页按正文位置显示 FB2 和 FB2 ZIP 的书内嵌图，并将原书替代文字提供给辅助功能。iPhone/iPad 模拟器各通过 56 项 XCTest，Android API 34 Instrumentation 通过。两端用有图和无图样本核对正文、章节及插图位置，并验证外链图片不会成为书内插图。Android 模拟器从「继续阅读」打开 FB2 ZIP，确认插图的辅助功能描述和屏幕像素。移动端真机与插图前后的实际选字操作待验收。

**VIS-01 Android 原书封面。** 书库读取 EPUB 3 的 cover-image、EPUB 2 的封面元数据及 CBZ 的第一页，按原图比例生成最长边 256 像素的缩略图。后台读取封面，缺图使用稳定插画。API 34 自动化核对两种 EPUB 声明、漫画第一页、缺图处理、尺寸与原色及重开复用。模拟器界面截屏还核对了 EPUB 封面在上下滚动和重启后的实际显示。其他格式封面与真机表现仍待验收。

**SRC-02 iOS/iPadOS 下载预览恢复。** 场景保存书源标签、下载任务 ID、页码、原文锚点、跳转历史和工具栏。恢复时重新打开队列里的下载，缺失文件提示不可用；退出清除场景中的预览恢复状态。iPhone/iPad 模拟器 XCTest 用本地 RSS 下载 EPUB，验证场景数据往返、重开队列、原文锚点优先、失效任务及预览不入库。iPad 模拟器界面实测终止后重新启动，恢复同一份 EPUB 预览及工具栏，并返回下载队列。iPhone 16 Pro 模拟器另从本地 RSS 实际下载多页 TXT，从下载队列预览并翻到第 2 页，进后台后终止旧进程。重新启动直接恢复同一预览、第 2 页和阅读工具栏，退出返回包含该文件的下载队列，书库中无该书。移动端真机仍待验收。 手动选择的 TXT 编码也随场景保存，旧场景记录沿用自动选码。iPhone 和 iPad 在 iOS/iPadOS 18.1 模拟器从本地 RSS 下载 Windows-1252 样本，切换为手动编码后进入后台并终止进程，重新启动核对正确解码的正文和原页。退出回到下载列表，书库未新增书目。

**SRC-02 iOS/iPadOS 下载预览的连续滚动恢复。** 下载预览保存任务 ID、原文锚点、页内比例和跳转历史中的页内比例。系统场景未恢复时，本地最近一次预览记录仍可打开同一下载。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）模拟器通过本地 RSS 下载多页 TXT，在第 1 页内滚动、退到后台并结束进程，重新启动后的正文截图通过对照。iPhone 另验证正常关闭预览后再次重启停留在下载列表。书源与定位专项 12 项通过，含旧版场景数据兼容和历史比例往返。多窗口和真机仍待验收。

**SRC-02 Android 下载入队中断恢复。** 提交新下载或重试前记录系统已有任务。若系统已接收新任务而应用尚未来得及提交队列，恢复时清理该次新增且未入队的传输，原任务仍在原排序位置，可再次重试。Android 8.0 和 15 模拟器用真实 DownloadManager 及本地 HTTP 服务模拟入队前后两种中断时序，验证原任务保留、孤立传输被移除，以及完成入队后的新任务不会被误清理。

**SRC-02 iOS/iPadOS 下载取消跨进程恢复。** 点「取消」时先保存取消请求，随后停止传输。若应用在清理前退出，重开后队列恢复为「已取消」，清理残片并允许从头重试。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器各通过四项原生测试。测试在传输任务写入最终状态前复制磁盘队列，验证恢复、清理、复用同一任务重试以及下载文件逐字节一致。真实本地 HTTP 另验证取消正在接收的 128 KiB 前缀，并覆盖普通中断与成品丢失后的重试。

**SRC-02 iOS/iPadOS 移除下载的重启清理。** 从队列移除任务时先保存待清理的任务 ID。若进程在删除文件前退出，下次打开时继续清理该任务的下载文件和残片。iPhone 和 iPad 模拟器通过全部书源专项测试，无跳过。用磁盘状态复现清理中断，核对任务不再显示、残留目录被删除，另一个下载仍可预览。原有 HTTP 下载与入库测试确认移除下载后，正式书库内的副本仍可用。

**SRC-02 iOS/iPadOS 下载预览跨进程回退。** 返回请求会重新测量连续列表中的目标页，并将待恢复的页内比例随预览检查点保存。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）模拟器打开本地 RSS 下载的多页 TXT，在第 1 页内滚动，通过页码输入前往第 7 页，退到后台并结束进程。重开恢复第 7 页，点「返回原位」后第 1 页正文截图与跳转前的位置通过对照。正常关闭再重启停留在下载列表。布局和预览专项 35 项通过。

**SRC-02 iOS/iPadOS 下载预览改排版后续读。** 下载预览和跳转历史可选保存可见原文位置及其排版，旧记录继续按页内比例恢复。预览入库时，新书目也保存该原文位置。iPhone 16 Pro 用 TXT、iPad Pro 11 英寸（M4）用带插图的可重排 EPUB，从本地 RSS 下载，在第 1 页内滚动并跳页，背景结束进程，把字号从 21 pt 调至 30 pt、行距从 8 pt 调至 14 pt 后重开。两端重新显示结束进程前的同段正文，点「返回原位」回到第 1 页原段落。预览入库后，iPhone 和 iPad 的书库索引分别保留原文 UTF-16 偏移 100 和 194；两端从书库点开后视觉位置通过对照。iPhone 另验证入库后结束进程再冷启动，已关闭的预览不会盖住书库。93 项 iOS 原生回归通过，零跳过。当时 iPhone 的跨进程验收使用手势后实际停留的第 2 页。后续补测见「iOS/iPadOS 连续滚动按页码跳转」。真机待验收。[iPhone 重开前](native/ios/验收/2026-12-05/iPhone/txt-preview-text-target-before.png)／[重开后](native/ios/验收/2026-12-05/iPhone/txt-preview-text-target-reopened.png)／[从书库打开](native/ios/验收/2026-12-05/iPhone/txt-preview-text-origin-imported.png)，[iPad 返回第 1 页](native/ios/验收/2026-12-05/iPad/epub-preview-text-origin-returned.png)／[从书库打开](native/ios/验收/2026-12-05/iPad/epub-preview-text-origin-imported.png)。 [iPhone 跳转前](native/ios/验收/2026-12-05/iPhone/txt-preview-text-origin-before.png) · [iPhone 返回第 1 页](native/ios/验收/2026-12-05/iPhone/txt-preview-text-origin-returned.png)

**SRC-02 iOS/iPadOS 固定版 PDF 预览跨进程回退。** 下载预览的本地恢复记录包含原稿视口、当前搜索选区、缩放倍率和历史视口。PDFKit 完成初始布局后应用恢复位置，回到历史位置时按保存的原稿坐标定位。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）模拟器从本地 RSS 下载两页文字 PDF，在第 1 页内滚动，查找并点选第 2 页命中，退到后台并结束进程。重开后的搜索画面及点「返回原位」后的第 1 页正文均通过截图对照，正常关闭后重启仍停在下载列表。原生布局和恢复专项 35 项通过，含非默认缩放倍率的记录往返。真机待专项验收。

**SRC-02 iOS/iPadOS PDF 预览恢复缩放。** 历史位置既保存原稿视口，也保存跳转前的倍率。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）模拟器在约 150% 时斜向拖动第 1 页，跳到第 2 页的搜索结果后再次放大。结束进程并重开，iPhone 恢复 181%，iPad 恢复 182%，搜索画面通过截图对照。点「返回原位」后，两端分别恢复跳转前的倍率和正文区域。35 项原生布局和预览测试通过。真机仍待验收。

**SRC-02 iOS/iPadOS AZW4 Print Replica 下载预览。** iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）模拟器从本地 RSS 下载两页 `.azw4` 样本，在第 1 页以约 150% 斜向移动原稿，跳到第 2 页并再次放大。退到后台、结束进程后重开，恢复第 2 页的倍率和原稿区域。点「返回原位」恢复第 1 页、跳转前的倍率及原稿区域，两次正文截图对照均通过。正常关闭并重启后停留在下载列表。通用 iOS 设备目标的未签名 Release 构建通过。真机待专项验收。

**SRC-02 iOS/iPadOS 固定版 EPUB 下载预览跨进程回退。** 预览在放大和平移结束后保存当前原稿中心、倍率和跳转历史。旧版记录仍可解码，超范围的历史视口会被忽略。iPhone 16 Pro 18.1 模拟器从本地 RSS 下载固定版 EPUB，在第 1 页以 237% 放大并平移，点按原稿链接跳到第 2 页，改为 129% 并平移。退到后台并结束旧进程后重开，核对第 2 页及 129% 倍率，再用「返回原位」恢复第 1 页及 237% 倍率。两次恢复前后的阅读区中央截图取样均无显著像素变化。iPad Pro 11 英寸 18.1 模拟器串行复跑 38 项阅读布局 XCTest 全部通过。 [第 2 页退出前](native/ios/验收/2026-12-05/iPhone/fixed-epub-preview-target-before.png)／[重开后](native/ios/验收/2026-12-05/iPhone/fixed-epub-preview-target-after.png)，[第 1 页跳转前](native/ios/验收/2026-12-05/iPhone/fixed-epub-preview-source-before.png)／[返回后](native/ios/验收/2026-12-05/iPhone/fixed-epub-preview-source-after.png)。

**SRC-02 iOS/iPadOS CBZ 下载预览跨进程回退。** 漫画按原图比例保存视口中心和缩放倍率，下载预览和跳转历史均可恢复。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）模拟器通过本地 RSS 下载多页 CBZ，以单页布局放大并拖动第 1 页，跳到第 2 页后改用不同倍率，再退到后台并结束进程。重开后的第 2 页及「返回原位」后的第 1 页均通过倍率检查和截图对照。正常关闭后再次重启仍停留在下载列表。35 项布局和预览回归通过，另通过漫画视口编解码与延迟布局恢复测试。两台模拟器也通过连续滚动用例。漫画解码前按书内图片尺寸固定每页比例，避免跳页时前后页高度变化影响定位。界面测试先在原倍率滚动列表，再分别放大及拖动第 1、2 页。结束进程重开后核对第 2 页的实际画面和倍率，点「返回原位」后核对第 1 页在连续列表里的滚动位置、漫画画面和倍率。正常退出并重启后仍停留在下载列表。真机仍待验收。

**RD-02 iOS/iPadOS 连续滚动漫画旋转。** 更改阅读宽度前保存原图中的视口中心，新尺寸下恢复放大位置，外层列表按原页和页内比例重新定位。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）模拟器在 CBZ 第 2 页分别保持 181% 和 182% 滚动预览，横屏截图确认仍显示第 2 页的原稿。转回竖屏后，正文区域通过旋转前后截图对照，点「返回原位」后第 1 页也通过对照。35 项原生布局回归通过，包含宽高改变前后的视口中心和倍率校验。真机及 iPad 系统分屏仍待验收。

**SRC-02 Android 下载预览恢复。** 旋转重建时用下载任务 ID 打开新的临时副本，恢复页面、可用原文锚点、阅读工具及返回队列的位置，已移除任务提示不可用。API 34 模拟器从本地 HTTP RSS 下载 TXT，实际打开预览第 2 页，横竖屏往返后核对页码和工具，退出回下载队列、库内书目数不变且未遗留预览临时文件。另在按 Home 进入后台后用 Android Activity Manager 终止旧进程，确认从同一任务恢复到新进程、第 2 页和原工具栏；旧临时副本在新进程启动时清理，退出后书库数量不变且临时副本清理完毕。真机仍待专项验收。 下载预览选择的 TXT 编码随场景保存。Android 14 使用 Windows-1252 样本验证横竖屏往返及后台进程被系统终止后的恢复，均保留第 2 页及正确解码的正文，且预览未添加书目。

**SRC-02 移动端从预览加入书库。** iOS/iPadOS 与 Android 在下载预览顶部提供「加入书库」。首次导入保存原文件副本、预览页码、原文锚点及手动选择的 TXT 编码，加入后回到首页；重复导入保留已有书目及阅读进度。下载队列中的导入入口继续支持直接入库。iPhone、iPad（系统 18.1）及 Android 14 模拟器从 Windows-1252 下载预览加入书库，再从首页续读，核对原页和正确解码的正文。Android 14 另核对新增书目。Android 8.0、Android 14 及 iOS/iPadOS 18.1 原生回归验证去重及进度保留。

**SRC-02 移动端已入库状态。** 下载任务通过队列或预览入库后，记录对应书目。队列在该书及原文件仍在书库时显示「已入库」和「打开书籍」，仍可预览和移除下载。删除书目后，只要下载文件仍在，就可重新入库。Android 14 界面验证了重启后状态、直接打开并续读、删除测试书目后重新入库，以及移除下载后书库原文件仍可读。iPhone 和 iPad 的 18.1 模拟器验证从预览导入、进程重启后显示「已入库」，以及从队列打开原页并用原编码显示正文。两端原生回归验证关联持久化和移除下载保留原书。

**SRC-02 Android 下载预览跨进程回退。** Android 14 模拟器通过本地 RSS 下载多页 TXT，在第 1 页内滚动，按页码跳到第 3 页并继续页内滚动，退到后台后由 Activity Manager 结束旧进程。从历史任务恢复时，新进程打开同一个下载任务的临时副本。第 3 页恢复后的正文截图与退出前逐像素一致，点「返回原位」后第 1 页正文区域也与跳转前逐像素一致。返回键依次收起工具、退出预览，原下载仍可访问，库内书目数不变，临时副本清理完成。Android 15 原生 Instrumentation 回归通过。真机待专项验收。

**SRC-02 Android 可重排 EPUB 预览改排版后续读。** Android 14 模拟器从本地 RSS 下载带插图的 EPUB，在连续滚动第 1 页内滚动，按页码跳到第 3 页并继续滚动，然后退到后台并结束进程。把字号从 21 sp 改为 30 sp、行距从 7 dp 改为 14 dp 后重开。第 3 页仍定位到原文 UTF-16 偏移 100，「返回原位」回到第 1 页偏移 77。将预览加入书库后核对新书目仍保存偏移 77，且在明确入库前书库未新增记录。Android 15 原生回归和 Release lint 通过，含预览入库保存原文位置与固定版视口。[第 3 页关闭前](native/android/验收/2026-12-05/手机/epub-preview-text-target-before.png)／[重开后](native/android/验收/2026-12-05/手机/epub-preview-text-target-reopened.png)，[第 1 页跳转前](native/android/验收/2026-12-05/手机/epub-preview-text-origin-before.png)／[返回后](native/android/验收/2026-12-05/手机/epub-preview-text-origin-returned.png)。

**SRC-02 Android 固定版 PDF 预览跨进程回退。** Android 14 模拟器由本地 RSS 下载两页文字 PDF。在原生连续滚动中将第 1 页停在页内位置，搜索第 2 页的标记词并点选命中。退到后台结束旧进程，从历史任务恢复时仍打开第 2 页，正文区域与结束进程前逐像素一致。「返回原位」回到第 1 页原先的页内位置，正文截图同样逐像素一致。退出后队列仍保留下载、书库数量不变、预览临时副本已清理。真机与其他固定版格式的跨进程场景待专项验收。

**SRC-02 Android PDF 下载预览恢复缩放。** Android 14 模拟器从本地 RSS 下载两页文字 PDF，连续滚动时将第 1 页放大到 147% 并斜向移动，再通过搜索跳到第 2 页、调整到 181%。退到后台并由 Activity Manager 终止旧进程后，从历史任务恢复第 2 页和 181%，画面正文区域与结束进程前逐像素一致。点「返回原位」后恢复第 1 页和 147%，正文区域与跳转前也逐像素一致。退出后下载保留，书库数量不变，预览副本清理完成。真机仍待验收。

**SRC-02 Android 固定版 EPUB 下载预览跨进程回退。** 连续滚动可同时保存多张原稿页的视口，检查点写入与读取采用同一页数上限。Android 14 模拟器从本地 RSS 下载七页固定版 EPUB，以连续滚动在第 1 页部分下滚、放大至 237% 并横向平移，从「本页链接」跳到第 2 页，改为 155% 并平移。第 2 页及跳转历史各记录四张原稿的中心。退到后台后用 Activity Manager 结束进程，从冷启动恢复第 2 页，再通过「返回原位」恢复第 1 页。两页恢复前后在同一块 630×855 像素取样区分别仅有 408 和 254 个 RGBA 通道值变化。Android 8.0 通用原生回归通过，含五页当前视口与跳转历史的 JSON 往返。 [第 2 页退出前](native/android/验收/2026-12-05/手机/fixed-epub-preview-target-before.png)／[重开后](native/android/验收/2026-12-05/手机/fixed-epub-preview-target-after.png)，[第 1 页跳转前](native/android/验收/2026-12-05/手机/fixed-epub-preview-source-before.png)／[返回后](native/android/验收/2026-12-05/手机/fixed-epub-preview-source-after.png)。

**SRC-02 Android CBZ 与 AZW4 下载预览跨进程回退。** Android 书源保留书籍地址中明确的 MOBI、AZW、PRC、AZW3、AZW4 后缀，与桌面端统一支持的书籍文件名规则。Android 14 用本地 RSS 测 CBZ，Android 15 测以 `.azw4` 下载的 Print Replica 样本。两端在第 1 页以 147% 移动原稿，跳至第 2 页后改为 181%，退到后台并结束进程。重开的第 2 页正文逐像素一致，「返回原位」均恢复第 1 页和 147%。CBZ 返回截图逐像素一致。AZW4 返回截图的裁切区域约 0.052% 色彩分量不同，在本次比较容差内。两端退出均保留下载、书库数量不变且临时副本清理。Android 8.0 和 14 原生回归及 Release lint 通过，含 RSS 文件名测试。真机待专项验收。

**SRC-02 移动端直接下载书籍。** 从下载区的「添加下载」粘贴 HTTP 或 HTTPS 书籍链接。自动模式按支持的扩展名识别格式，没有可识别扩展名时可手动选择。直接下载继续使用队列的网络设置、预览和手动入库流程。Android 14 模拟器验证错误地址提示、从 .txt 链接推断格式、实际下载、核对预览正文并移除任务。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器验证无扩展名链接需要选择格式，选 TXT 后实际下载、打开预览并手动入库，下载和入库文件均与服务端逐字节一致。Android 8.0 和 15 原生回归通过，Release APK 与 AAB 完整性及 APK 16 KB 对齐通过。真机待验收。

**SRC-02 移动端下载去重。** 直接粘贴地址和从书源点附件共用下载队列。同一地址已有排队中、下载中或已完成任务时沿用该任务，失败或取消后可重新发起。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器在本地 EPUB 尚在下载及队列从磁盘重新加载后重复提交，核对只保留原任务。Android 8.0 和 15 仪器测试对同一地址重复提交，确认进行中和完成后均返回原任务编号，取消后仍可重试。Android 15 另通过蜂窝网络至 Wi-Fi 的等待、续接和重试设置回归。Release APK 和 AAB 完整性及 APK 16 KB 对齐检查通过。

**SRC-02 移动端清除已完成的下载。** 原生下载区提供批量清除和确认。确认只处理打开提示时已经完成的任务，保留失败和仍在下载的任务及已入库副本。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器实际下载并入库 TXT，验证取消后任务保留、确认后队列为空且首页仍显示已入库图书。两端各 19 项书源 XCTest 通过，另核对清除两个 EPUB 后失败任务和已入库文件仍在。Android 14 模拟器在隔离用户中从原生界面下载两份 TXT 并将其中一份入库，再发起一个 HTTP 404 任务。取消时三条任务均保留，确认后冷启动核对只剩失败任务，已入库图书仍可打开并显示原文。Android 8.0 和 15 原生仪器测试也验证两个下载同时清除、失败任务保留、原下载无法打开、已入库文件仍在。Android Release APK、AAB 完整性及 APK 16 KB 对齐通过。iOS/iPadOS 通用设备未签名 Release 已重建，主程序与系统分享扩展均为 arm64、最低 iOS 18.0，包内核对中英日操作文案与 ZIP 完整性。候选包 SHA-256 为 `b86d9e7a316a93d9b4db142f6db66106e7f8a6c684a32a749297540078e5b663`。正式签名和真机待验收。

**SRC-02 移动端返回下载队列。** 从「已入库」任务打开正式书目时，以下载任务标识保存返回位置。iPhone 和 iPad 的 18.1 模拟器用 31 条任务的队列核对，关闭阅读器后同一任务立即可见。阅读时终止后台进程，重开后恢复正式书目，再关闭阅读器仍返回同一任务。Android 14 界面验证从长队列打开已入库书目并返回，及阅读中旋转横屏后返回。任务标题和操作按钮均可见，无需再滚动查找。Android 临时预览也按任务编号恢复队列位置。Android 15 模拟器实际开启 TalkBack，验证从临时预览返回后焦点回到同一任务的「预览」，从已入库书籍返回后回到同一任务的「打开书籍」。两次均核对焦点框和按钮坐标。Android 8.0 书源队列原生回归通过。iOS/iPadOS 临时预览也按任务编号恢复队列位置，并接入原生 VoiceOver 焦点状态。iPhone 16 Pro 和 iPad Pro 11 英寸模拟器用 28 条任务的队列，在模拟读屏请求下核对两种阅读入口关闭后的焦点目标分别是同一任务的「预览」和「打开书籍」。iOS 26.4 的 16 项书源回归通过。Android 增加下载预览本地检查点，在系统未提供原界面状态时恢复下载编号、页码、原文偏移、编码、工具状态及队列锚点。Android 15 模拟器在第 2 页退出到后台、结束旧进程并清空原任务启动，新进程恢复同一预览的第 2 页。开启 TalkBack 后返回队列，焦点框与原「预览」按钮坐标一致，预览检查点已清除。本地检查点也保存 PDF 搜索高亮、跳转历史、缩放和平移位置。Android 15 使用两页 PDF 验证连续滚动时从第 1 页跳到第 2 页搜索命中，清空原任务并启动新进程后恢复命中画面，「返回原位」恢复第 1 页原位置。两处阅读区截图与退出前逐像素一致。Android 8.0 原生回归覆盖缩放倍率和平移中心的检查点往返。从下载队列打开已入库书籍时，本地检查点也保留该任务与正式书目的关联。Android 15 模拟器验证第 2 页退出到后台、结束旧进程并清空任务启动后恢复原书第 2 页。返回后 TalkBack 焦点框与原「打开书籍」按钮坐标一致，检查点已清除。实际 VoiceOver 朗读和移动真机仍待验收。

**SRC-02 下载队列操作后的定位。** Android 重试任务时保留原队列顺序。取消后仍定位该任务，移除后定位相邻任务。Android 14 用长队列和本地慢速 HTTP 响应实测重试、取消和移除，三个操作后相应任务与按钮保持可见。iPhone 和 iPad 的 18.1 模拟器在长队列中移除一项后，无需滚动即可看到下一项。

**SRC-02 移动端断流及异常响应。** 本地格式书源可用 `--download-faults` 提供断流、HTML 误响应和声明超限的样本。iPhone、iPad、Android 8.0 和 14 验证 EPUB 只收到部分字节时标记失败且不可预览。恢复服务后重试，同一任务可打开完整 EPUB。两端均拒绝以 EPUB 名义返回的 HTML，明确的 HTML 下载可完成。Android 主动检查进行中的任务，系统报告文件超过 512 MiB 或确认附件为误返回的 HTML 时，先保存拒绝原因与待清理标记，再移除系统下载。写入失败时仍禁止预览，监控继续检查。Android 8.0、14 和 15 模拟器用 HTML 误响应注入队列写入失败和清理中断，核对重开后保留拒绝原因且系统文件已移除。三端同时通过常规超限和断流恢复用例。Android 14 界面实测超限、服务器返回网页和普通下载失败三种提示，重启后原因及重试按钮仍可见。iPhone 和 iPad 改为分块写入临时文件，读取到超限响应头时取消，未声明总大小时按实际接收字节取消。18.1 模拟器用声明 513 MiB 和分块响应样本验证两条路径均在服务端关闭连接前失败，保留重试且无可预览文件。iOS 26.4 的 iPhone 17 Pro 模拟器另通过断流恢复及超限专项用例。Android 另用带通知的原生前台服务检查后台的系统下载。Android 8.0、14 和 15 模拟器在应用退到桌面后才收到超限响应头，重开应用前已取消下载、记录原因并结束监控服务。Android 15 独立模拟器另把系统数据同步前台服务时限临时缩至 3 秒，实测超时后监控先于延迟响应停止，应用进程仍存活，测试后恢复系统配置。另用延迟发送 EPUB 正文和超限响应头的本地夹具，在确认任务已保存后强行停止应用。Android 8.0、14 和 15 模拟器重开后均可预览完整 EPUB，且预览不会将书目加入书架。超限任务均可重试。Android 14 和 15 在首次重开时已显示具体超限原因，Android 8.0 在重试后显示。真机断网仍待验收。

**VIS-01 Android 大书库滚动。** 首页和书库用原生可回收列表复用可见书卡。封面仅在卡片附着时加载，回收时取消待处理任务，并核对异步结果对应当前书籍。阅读器返回时用可见书籍和纵向偏移恢复书架，即使读过的书按最近阅读移到前面也保留浏览落点。API 34 模拟器用 360 本合成书实测滚动、打开原生 TXT 阅读器和返回同一视口。 另用 240 本合成书实测横竖屏切换，保留命名书架、搜索、可见书籍、TXT 第 2 页和阅读工具栏，返回后恢复书架。真机内存和持续快速滚动仍待专项验收。

**FMT-02a 移动端横排 EPUB 粗体与斜体。** 原生正文保留书内 b、strong、i、em 标签声明的样式。共用样书包含跨页粗体段、斜体短语和相邻普通文字。Android API 26、34、35 的 Instrumentation 逐页核对粗体片段可拼回完整原文，并验证斜体、普通文字和章节定位。iPhone、iPad 模拟器各通过 40 项书库测试，各跳过 1 项，验证样式对应正确的 UTF-16 区间及目录解析。macOS 冒烟测试通过。同一本样书还覆盖包内样式表、行内 CSS、父子选择器、以 !important 取消粗体，以及跳到取消粗体片段的内部链接。上述 CSS 和链接断言在两台 iOS/iPadOS 模拟器与三个 Android API 版本通过。 内嵌和链接样式表交错时，同等优先级的声明按文档顺序应用。样书分别验证后置链接样式表和后置内嵌样式表生效，iPhone、iPad 及 Android API 26、34、35 通过。 Android Release APK、AAB 和 lint 通过。iOS 用当前源码更新未签名候选包，主程序和分享扩展均为 arm64、最低系统 18.0，三语资源和 ZIP 完整性通过。 同一书内链接同时包含粗体、斜体和阅读高亮时，Android API 26、34、35 从书库续读后核对原生文本视图中的三种叠加样式与链接范围。iPhone 和 iPad 核对各排版预设生成的原生富文本属性，粗斜体、背景高亮和链接均保留。 带插图的样书将高亮链接放在图后的独立正文块。iPhone 和 iPad 写入高亮、从磁盘重开书库并核对章节偏移到正文块的映射。Android API 26、34、35 续读后核对图后 TextView 的高亮和链接范围，链接仍能解析到图前原文位置。

**FMT-02b iOS/iPadOS EPUB 竖排。** 阅读器按章节书内声明显示右起或左起竖排。原生界面嵌入系统 WebKit 排版正文，显示注音、横排组合数字、包内插图和已有高亮。原生前后页按钮继续按书籍顺序切页，页内横滑浏览竖列。定位使用现有 UTF-16 正文锚点。iPhone/iPad 模拟器各通过 60 项 XCTest，包含系统 WebKit 的两个排版方向、注音、组合数字、插图加载及目标原文进入视口。单页和双页模式已接入跨页滑动，测试覆盖右起、左起、边缘和斜向手势的判定。同页滚动停止后保存当前视口的正文锚点，重开时按原文定位。iPhone 和 iPad 使用完整阅读器从书库滚动并写入锚点，然后从磁盘重读书库、以不同视口宽度打开，核对同一锚点进入视口。选字时出现原生「高亮所选文字」按钮。iPhone 和 iPad 的 WebKit 测试验证跨注音和横排数字选区的原文映射、保存和重开绘制。实际按住选字后点按按钮、跨页拖动和真机仍待验收。

**FMT-02b Android EPUB 章节方向与复合选择器。** 复用正文样式的选择器匹配，识别 `html > body.类名` 和唯一外层容器的方向规则。正文有多个直接子元素时，不把其中一个区块的方向提升为整章方向。横排组合数字也可使用复合类选择器。共用 EPUB 三章验证右起竖排、左起竖排、含局部竖排区块的横排章节，以及竖排中横排的「12」。Android 15 旧版复现首章方向丢失，新版 Android 8.0、14、15 原生回归通过；iPhone 16 Pro 和 iPad Pro 11 英寸 18.1 各通过 47 项布局回归，并补跑组合数字断言。Android Release APK、AAB 完整性及 APK 16 KB 对齐通过。真机待验收。

**FMT-02b EPUB 写字方向与组合数字样式优先级。** iOS/iPadOS、Android 和 macOS 共享解析规则按 `!important`、选择器优先级和声明顺序确定写字方向和横排组合数字。共用 EPUB 验证外部高优先级样式覆盖普通行内样式，高优先级行内样式仍优先于样式表，后写的普通声明及无效值不会覆盖有效声明。右起竖排中的「12」保留横排组合，而「34」遵循高优先级的禁用组合规则。Android 15 旧版复现写字方向错误，新版 Android 8.0、14、15 原生回归通过。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器各通过 89 项书库和阅读布局测试，各跳过 1 项未配置的可选 KindleGen 实样。macOS 共享解析器通过 127 项冒烟测试。Android Release APK、AAB 完整性及 16 KB 对齐检查通过。iOS/iPadOS 未签名 Release 候选包 SHA-256 为 `b4079e0b8f7d232c343b17dc4d836c28b44159fe5cb38c5ac5c3ff7b6a27bbc9`。真机待验收。

**FMT-02b Android 竖排组合数字的父级选择器。** 计算行内纯文本组合规则时保留元素的父级路径，区分直接子元素与普通后代，沿用已有优先级和原文偏移。共用 EPUB 中，「12」通过直接父级规则组合，「56」通过跨层后代规则组合，「34」遵循禁用组合规则，「78」因隔着一层而不匹配直接父级规则。旧版 Android 15 复现只组合「34」，新版 Android 8.0、14、15 原生回归通过。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）各通过 47 项布局测试，包括同一本书的组合结果、两种竖排方向和普通横排章节。Android Release APK、AAB 完整性及 APK 16 KB 对齐通过，Lint 为 0 错误、107 条警告。真机待验收。

**FMT-02b iOS/iPadOS 竖排分页。** 注音和横排组合数字跨越分页边界时，整段排在同一页，章节的 UTF-16 原文偏移保持一致。样例在两种书写方向验证所有页拼接后等于原文、两端字符定位到同一页，以及对应的注音和组合数字生成正确的 WebKit 正文标记。iPhone 和 iPad 模拟器各通过 84 项书库与布局测试，各跳过 1 项。 通用设备 Release 构建通过，已更新未签名候选包并核对 arm64、最低 iOS 18.0、分享扩展和 ZIP 完整性。Android 同类分页边界仍需处理，现有页码与批注依赖原分页。

**FMT-02b 移动端竖排数字的局部高亮。** 两位组合数字只高亮其中一位时仍并排显示，两个字符保有各自的原文偏移。iPhone 和 iPad 用系统 WebKit 核对字符几何位置与高亮覆盖，各通过 44 项布局测试。Android API 26、34、35 的仪器回归核对两位数字的 HTML 分组与单字高亮，Release 构建和 lint 通过。Android 跨页边界的兼容迁移待完成。

**FMT-02b Android 竖排分页及旧书兼容。** 新直接入库的 EPUB 在数据库保存分页模式，将跨边界的注音与组合数字完整排到同一页，拼接正文与原文一致。v22 升级到 v23 后，已有书继续采用原分页，回归验证保存的续读页、书签和高亮仍对应旧版原文。新打开的下载预览使用新分页，预览状态保存分页模式，旧版预览状态缺少字段时沿用原分页。从两种预览入库并重开书库后，回归核对第 2 页起始原文与保存的偏移和滚动比例。从书库打开或启动时继续阅读遇到跨页注音的旧书，会先比对新旧分页的全文，再以同一事务迁移续读、视口文字锚点、书签、高亮和重读记录。模拟器验证旧第 2 页开头的引文迁到新第 2 页的正确偏移、取消重读回到原文，以及高亮原文不匹配时保留旧记录。App 恢复已有阅读界面时先使用原分页，下一次从书库开书时迁移。Android API 26、34、35 完整仪器回归、Release 构建和 lint 通过。iOS 局部高亮修订已加入未签名候选包，主应用、分享扩展和 ZIP 完整性通过。

**FMT-02b Android 旧书实际续读。** 从书库启动续读旧版样书，经正常阅读入口迁移后，系统 WebView 渲染页首完整注音，旧高亮仍只覆盖原来的单字。API 26（WebView 58）、34、35 均验证了实际页面、选区返回的 UTF-16 范围及续读定位脚本。API 26 使用窗口视口回退，并修正旧 WebView 无法解析的语法。三套完整仪器回归、Release APK、AAB 及 lint 通过。

**FMT-02b Android EPUB 竖排。** Kotlin 阅读器按章节内联样式或 EPUB 包内样式表选择右起、左起和横排。原生阅读界面嵌入系统 WebView 排版竖排正文，使用书内资源显示插图和注音，支持组合数字。Android API 34 Instrumentation 核对包内 CSS 导入、两种方向、注音、组合数字、插图及链接目标；用同份样本在 iPhone 与 iPad 模拟器复跑竖排用例通过。Android 模拟器画面确认从右侧或左侧起读，实测页内横滑、原生按钮切页及重启后恢复页码。Android 模拟器单页模式实测右起页向右滑、左起页向左滑，两次手势先在页内滚动，再由边缘新发起的手势翻页。重启后恢复到手势翻达的第 3 页。同页滚动停止后保存视口内的正文 UTF-16 偏移。右起和左起章节分别核对 SQLite 写盘、重启后偏移一致及恢复后的正文列。精确位置当前用于本机续读，Windows v1 交换仍仅覆盖可确认的 EPUB 章节起点。Android 模拟器实测长按正文、从系统浮动菜单点按「高亮」、核对 SQLite 选区和原文，再重启核对高亮颜色。真机仍待验收。

**FMT-02b／LIB-03a 竖排 EPUB 的书脊翻页方向。** 书内明确声明 `page-progression-direction` 时，iOS/iPadOS 和 Android 的竖排正文在跨页手势中使用该方向，列的排版、页内滚动和起读位置仍使用 CSS 书写方向。无明确声明时沿用该章的竖排列方向。用两份日文 EPUB 交叉测试 `vertical-rl` 配 `ltr`（向左滑）与 `vertical-lr` 配 `rtl`（向右滑）。iPhone 17 Pro（iOS 26.4）、iPad Pro 11 英寸（iPadOS 18.1）及 Android 14 手机模拟器均核对两章原文、滑到第 2 页时仍在重读、再沿同方向滑动才完成，书库每份仅有一条完成记录。iOS 原生布局套件 46 项、Android 15 原生仪器回归及 macOS 冒烟测试 127 项通过。iOS 通用设备未签名包与 Android Release APK、AAB 已重新构建并通过归档检查。真机待验收。[iPhone 向左滑](native/ios/验收/2026-12-06/iPhone/vertical-ltr.png) · [iPad 向右滑](native/ios/验收/2026-12-06/iPad/vertical-rtl.png) · [Android 向左滑](native/android/验收/2026-12-06/手机/android-vertical-ltr.png) · [Android 向右滑](native/android/验收/2026-12-06/手机/android-vertical-rtl.png)

**FMT-02b／LIB-03a 方向冲突时的竖排页内滚动。** 增补 `vertical-rl` 配 `ltr` 且正文宽于视口的双章样本。Android 14 修复前在第 1 章首列向左滑会直接跳到第 2 章。修复后，方向冲突且可横向滚动时，正文滑动用于页内浏览，原生翻页按钮负责跨章，末页可用按钮完成重读。iPhone 17 Pro（iOS 26.4）、iPad Pro 11 英寸（iPadOS 18.1）及 Android 14 均核对向左滑保持第 1 页，向右滑后仍在第 1 页并能浏览后续列；用按钮进入第 2 页，再滑动保持重读进行中，点完成后书库只有一条完成记录。iPad 默认字号下 22 列可完整显示，向左滑可以跨页；用 45 列样本补测溢出，在中途读取书库确认第 1 页正文偏移推进到 16。iOS 46 项布局测试及 Android 15 原生回归通过。iOS 未签名包和 Android APK、AAB 重新构建并通过归档检查。真机待验收。[iPhone](native/ios/验收/2026-12-06/iPhone/vertical-overflow-panned.png) · [iPad](native/ios/验收/2026-12-06/iPad/vertical-overflow-panned.png) · [Android](native/android/验收/2026-12-06/手机/vertical-overflow-panned.png)

**RD-02 iOS/iPadOS 竖排 EPUB 旋转与跨页返回。** WebKit 视图实际完成尺寸布局后，按原文锚点定位到重新排版的竖列。连续改变窗口大小时取消上一次待执行的定位。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器分别测试左起和右起竖排，先横滑到页内位置，再横竖屏往返，从进度面板跳页并在横屏点「返回原位」。四项界面测试通过。iPhone 横屏前后正文取样无显著像素差异，iPad 截图对照回到同一组文字列。iPad 的右起锚点为 55，左起用增加文字列的日文段落夹具验证锚点 220，两者在旋转和回退中均保持。38 项阅读布局 XCTest 通过，含原生 WebKit 就地改宽后原文仍在可视区域。真机待验收。[iPhone 右起横屏](native/ios/验收/2026-12-05/iPhone/vertical-right-rotation-landscape.png)／[返回后](native/ios/验收/2026-12-05/iPhone/vertical-right-rotation-returned.png)，[iPhone 左起横屏](native/ios/验收/2026-12-05/iPhone/vertical-left-rotation-landscape.png)／[返回后](native/ios/验收/2026-12-05/iPhone/vertical-left-rotation-returned.png)，[iPad 左起横屏](native/ios/验收/2026-12-05/iPad/vertical-left-rotation-landscape.png)／[返回后](native/ios/验收/2026-12-05/iPad/vertical-left-rotation-returned.png)。

**RD-02 Android 竖排 EPUB 旋转与跨页返回。** Android 14 模拟器用包含右起和左起章节的 EPUB，在连续滚动模式分别横滑正文、横竖屏往返，再跳到另一页并在横屏点「返回原位」。每个检查点读取书库保存的正文位置，右起第 1 页始终为 UTF-16 偏移 230，左起第 2 页始终为 214。首次横屏和返回时的正文取样都无显著像素差异。[右起横屏](native/android/验收/2026-12-05/手机/vertical-right-rotation-landscape.png)／[返回后](native/android/验收/2026-12-05/手机/vertical-right-rotation-returned.png)，[左起横屏](native/android/验收/2026-12-05/手机/vertical-left-rotation-landscape.png)／[返回后](native/android/验收/2026-12-05/手机/vertical-left-rotation-returned.png)。

**RD-02 移动端竖排 EPUB 原文定位。** iOS/iPadOS 与 Android 的书内查找携带首个匹配词在该页的正文锚点。Android 高亮列表和书内片段链接也可跳到目标列。Android API 34 模拟器实测高亮与查找分别跳到同页 UTF-16 偏移 396，截图核对目标列中的高亮，两条路径均可返回原位。Android 书内查找对正文和 OCR 结果显示页码与命中摘录。Android 14 界面复测在同一列表读到四页结果及不同摘录，点按第 1 页的另一条精确查找结果后定位到 UTF-16 偏移 396，核对原文列出现在视口并返回原位。Android 自动化另核对跨章链接与搜索命中同一原文偏移，以及 OCR 结果摘录。Android 8.0 与 15 原生回归通过，Android 15 另覆盖日文竖排 OCR 栏序及按原稿页查找。iPhone 和 iPad 模拟器各通过 60 项 XCTest，包含竖排搜索锚点和目标原文进入视口。iOS/iPadOS 原生查找列表显示命中摘录、页码及无匹配提示。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器分别点按竖排 EPUB 的查找结果，核对目标原文出现在阅读器中，并用「返回原位」恢复起始页。iOS 26.4 的排版与 OCR 专项共 37 项 XCTest 通过。两端真机仍待验收。

**RD-02 EPUB 书内目录。** Android 原生目录读取 EPUB 3 toc 与 EPUB 2 NCX navMap 的章和小节层级。竖排条目跳到正文片段所在列，页脚标题跟随当前原文位置。Android API 34 自动化覆盖两种目录格式；模拟器实测点按嵌套的同页小节和跨章小节，看到对应标题与目标高亮，并逐次返回两处原位。iOS/iPadOS 已有书内目录跳转，竖排当前小节提示也按原文位置更新，iPhone/iPad 各通过 60 项 XCTest。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）模拟器实测 EPUB 3 toc 和 EPUB 2 NCX。两端从原生目录点按同页的「The top landing」和跨章的「The ledger target」，核对小节标题及正文画面，并逐次返回原位，通过截图对照。iPad 使用固定目录，书页宽度变化时保留选中的原文锚点。iPhone 另通过手指横滑后结束进程重开，核对恢复到滑动后的正文区域。35 项原生布局回归通过。两端真机仍待验收。

**FMT-02c 移动端 EPUB 原书页码。** iOS/iPadOS 和 Android 读 EPUB 3 的 page-list 和 EPUB 2 的 NCX pageList。阅读进度分别展示设备页码和当前范围内的原书标签。原书页码入口允许搜索，精确匹配优先，同名条目按章节区分并各自可跳转。iPhone/iPad 各 37 项 XCTest、Android Instrumentation 通过；Android 界面实测按「2」搜索、区分同名条目、跳到第二章片段所在页并返回第一章。真机待验收。 Android 14（简体中文、英语）和 Android 15（日语）模拟器从进度面板实测本页链接，查看阅读顺序外的脚注，跳转到指定账簿段落并返回原页。重复的原书页码 2 按本地化章号分别列出两个原文章节，选第 2 章能跳到目标段落并返回。书内链接、章节名称和脚注正文保留原文。 Android 原书页码搜索使用键盘「搜索」键收起键盘并保留查询。Android 14 竖屏模拟器以 200% 字号验证无匹配提示、两个精确页标 2 排在部分匹配 12 之前、打开第 2 章正确原文及返回原阅读位置。 iOS/iPadOS 在原书页码列表内提供原生搜索框，键盘「搜索」键收起键盘并保留查询和结果。iPhone 16 Pro 与 iPad Pro 11 英寸 18.1 模拟器以最大辅助字号验证两个同名 EPUB 页标、跳到第 2 章并返回原位。 默认字号通过同一流程。

**FMT-02c Android 竖排 EPUB 原书页码定位。** 原书页码入口保留 EPUB 3 page-list 与 EPUB 2 NCX 的书内片段位置，按正文偏移定位到对应列。共享样本用两个同名「2」覆盖第一章同页目标与第二章跨页目标。Android API 34 自动化验证两种格式；模拟器实测分别点选两条记录，核对第一章目标列中的高亮，并逐次返回两个原位置。iPhone 和 iPad 模拟器各通过 60 项 XCTest，复核同一 EPUB 3 样本的原书页码锚点。当前环境未检测到已连接的移动真机。

**FMT-02c 竖排 EPUB 原书页码提示。** iOS/iPadOS 与 Android 的阅读进度区同时显示设备页码及当前位置最近经过的书内页码标记。两端模拟器自动化验证标记前后的提示与跨章边界，iPhone/iPad 各通过 60 项 XCTest，Android API 34 Instrumentation 通过。Android 模拟器在同一设备页内横滑，原书提示从 1 更新为 2；跳回原书第 1 页后选择「返回原位」，提示和正文锚点均恢复到原书第 2 页。iOS 手势实操与真机仍待验收。

**FMT-02c 移动端固定版 EPUB。** iOS/iPadOS 以 WKWebView、Android 以 WebView 在原生阅读器中显示原稿，保持书内页序、页幅和原稿样式，按书内设置安排双页。样式及资源从 EPUB 包内加载。iPhone 16 Pro 与 iPad Pro 11 英寸 (M4) 模拟器各通过 39 项 XCTest，包含固定页几何及原样式加载。Android API 34 模拟器通过画面像素核对原稿底色和定位图形，并实测两张原稿页、通过「本页链接」跳转及返回原位。真机专项验收待完成。

**FMT-02c 移动端固定版 EPUB 缩略图。** 从阅读进度打开原生网格，标记当前页，缩略图使用 EPUB 包内资源与原稿比例。选页沿用书内跳转历史。iPhone/iPad 模拟器各通过 40 项 XCTest，网格测试确认两张原稿分别加载且应用同一份包内样式。Android API 34 模拟器用实际像素确认两张缩略图已绘制，并从第 1 页点选第 2 页后返回原位。Android API 34 另用 120 页样本连续快滑七次，像素核对第 39–42 页与页码匹配，点选第 40 页后返回第 1 页。Android 缩略图在卡片进入窗口后启动绘制，离开窗口后释放。iOS/iPadOS 按网格可见区域创建固定版预览，并定位到当前页；120 页样本分别从第 91 页和第 1 页打开，核对两处原稿颜色及活跃预览数低于总页数一半。更新后 iPhone/iPad 模拟器各通过 41 项 XCTest。iPhone 和 iPad 模拟器使用同一份 120 页 EPUB，从第 54 页打开网格确认当前页已选中并在视区，滑动到第 72 页点选，再返回第 54 页。模拟器帧率、真机滚动性能和交互待专项验收。

**RD-03b 移动端固定版 EPUB 缩放。** iOS/iPadOS 与 Android 使用原生手势和缩放控件，提供 50%–300% 倍率和适合页面。iPhone/iPad 模拟器在实际加载原稿的视图上验证缩放回调、缩小居中、恢复适页和原稿 URL 保持。Android Instrumentation 注入两次连续捏合并验证变换及下限；API 34 模拟器界面用倍率选择器缩小原稿，核对实际像素和页码，恢复适页后继续验证书内链接和返回原位。真机手势待专项验收。

**RD-03b 固定版 EPUB 连续阅读。** 页内放大后优先平移原稿。iOS/iPadOS 在页内可移动的方向接收拖动，在上下边缘将下一次同方向拖动交给书页滚动。iPhone/iPad 模拟器各通过 42 项 XCTest，新用例检查适页、放大后页内移动、上下边缘及恢复适页。Android 将超出页内边缘的拖动交给书页列表，并让末页可滚到视口起点。API 34 模拟器界面实测第 1 页放大、页内拖动、继续滚到第 2 页、恢复适页后滚回第 1 页。真机手势待验收。

**RD-01 固定版 EPUB 横扫翻页。** iOS/iPadOS 在单页和双页布局中按原书翻页方向响应横扫，放大后保持页内拖动，连续布局保持纵向滚动。iPhone/iPad 模拟器各通过 43 项 XCTest，覆盖左起和右起、原书跨页边界与放大时的手势条件。iPad 模拟器原生界面实测横扫从第 1 页到第 2 页，再反向横扫回第 1 页。120 页缩略图用例一并通过，同一网格内的各页复用该书专用的临时网页数据存储。当前设备列表只有模拟器，真机操作待验收。

**FMT-02c 移动端流式 EPUB 书内链接与脚注。** iOS/iPadOS 与 Android 解析书内路径和片段，跨章定位到片段所在页，并沿用返回原位。脚注使用可选字的原生面板，支持正文顺序之外的注释文档；外部与缺失链接保留文字。相同样本覆盖百分号编码片段、长章后段目标和独立脚注文档，iPhone/iPad 各 36 项 XCTest、Android Instrumentation 通过。Android 通过「本页链接」实测脚注打开关闭、片段定位和返回原位。iPhone 16 Pro、iPad Pro 11 英寸和 Android 14 模拟器另在正文直接点按两个链接，均能打开独立脚注文档的释文，关闭后保持起始页；跨章链接命中含目标片段的正文，使用返回原位回到第 1 页。真机待验收。 Android 原生脚注面板提供整条脚注复制，原文仍可选字。Android 14 竖屏模拟器以 200% 字号验证书序之外的长脚注可滚动，关闭后仍在原页。Android 14 与 15 模拟器分别以 200% 和标准字号将复制内容粘贴回输入框，核对全部 876 个字符。 iOS/iPadOS 脚注面板提供复制整条脚注和选字复制，辅助字号下使用全高面板。iPhone 16 Pro 与 iPad Pro 11 英寸 18.1 模拟器以最大辅助字号验证长脚注滚动、关闭后保持原页，以及粘贴核对全部 876 个字符。 两台模拟器也以默认字号通过整条复制、粘贴核对及关闭后保持原页测试。

**FMT-02c iOS/iPadOS 横排 EPUB 链接外观与辅助功能。** 原生可选正文中的链接使用当前阅读主题的强调色和下划线，并响应系统增强对比度。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）18.1 模拟器在增强对比度下测试墨色夜读，通过原生链接节点打开脚注、关闭后保持原页，跨章跳到目标片段并返回。外部和缺失目标仍作为正文文字。截图在脚注链接的实际范围内核对增强琥珀色像素。35 项阅读布局回归通过，真机 VoiceOver 操作待验收。[iPhone 实测](native/ios/验收/2026-12-04/iPhone/night-epub-links-increased-contrast.png) · [iPad 实测](native/ios/验收/2026-12-04/iPad/night-epub-links-increased-contrast.png)

**FMT-02c Android 流式 EPUB 链接辅助功能。** 横排正文用 Android 原生链接跨度公开脚注和书内片段链接。Android 8.0 与 Android 15 的原生仪器测试从辅助功能树定位链接并触发，验证正文以外的脚注能打开关闭、跨章准确到达目标文字，并可返回原位。Android 15 另用屏幕坐标直接点按相同类型的正文链接，核对脚注关闭后保持原页、跨章目标及返回原位，均未误唤出阅读工具。可运行 `adb shell am instrument -w -e epub_link_accessibility_only true com.matthewdailytools.seareader.test/com.matthewdailytools.seareader.LibraryTestRunner` 复跑。真机 TalkBack 操作待验收。

**FMT-02b 移动端竖排 EPUB 链接外观。** 两端竖排正文的链接使用阅读主题强调色和下划线，并响应系统增强对比度。iPhone、iPad 和 Android 15 模拟器在增强对比度的墨色夜读下用同一夹具验证脚注关闭后保持原页、从右起章节跳到左起章节的目标段落，以及返回第 1 页重新定位原链接。Android 另读取库内锚点，确认回到第 1 页偏移 0。三端截图对链接区域核对亮琥珀色，iOS 阅读布局 35 项和 Android 8.0 原生回归通过。实体设备读屏仍待验收。[iPhone](native/ios/验收/2026-12-04/iPhone/vertical-epub-links-increased-contrast.png) · [iPad](native/ios/验收/2026-12-04/iPad/vertical-epub-links-increased-contrast.png) · [Android](native/android/验收/2026-12-04/手机/vertical-epub-links-increased-contrast.png)

**FMT-02c 移动端流式 EPUB 正文插图。** iOS/iPadOS 和 Android 在原生阅读页解码 EPUB 清单声明的包内位图，保留原图比例和替代文字。共享样本在跨章链接和脚注引用之间放置插图，核对含百分号编码的图像路径、图片解码和两侧的链接定位。iPhone/iPad 模拟器各通过 56 项 XCTest，Android API 34 Instrumentation 通过。Android 模拟器核对了原图像素和屏幕阅读器描述，实测直接点按图下脚注、关闭、跨章跳转和返回原位。真机待验收。

**FMT-01a／RD-04 移动端 TXT 换码后的标注。** TXT 换码时，书签、页笔记、高亮和返回锚点与阅读进度一起按字节位置重建；重读前的本机位置同步映射。若已有高亮无法确认，新编码与旧标注的变更不写入。Android 同页的不同书签有独立存储位置，重复导入保留原笔记。iPhone/iPad 各 35 项 XCTest 通过；Android 自动化覆盖两书签落到同页、半字符边界高亮、取消重读的位置及同页标注交换，界面实测换码后查看两条笔记、高亮及返回原位。真机验收待完成。

**FMT-01a 移动端 TXT 选码。** TXT 原生排版提供自动识别及 UTF-8、UTF-16／32 双字节序、GB18030、Windows-1252 和 Shift_JIS。显式选码按书保存，解码失败保留现有正文和进度；成功后重建分页与章节，并以原编码字节长度尽量映射当前原文锚点。iPhone/iPad 各 34 项 XCTest 通过，覆盖双编码样本、确切位置、失败及持久化。Android API 34 界面以简体中文、英文和日文逐语实测编码菜单及 UTF-8 解码错误详情，失败保留第 2 页，改用 Windows-1252 后正文正常显示，重启续读保留编码和页码。更新后全量仪器回归通过。iPhone 16 Pro 和 iPad Pro 11 英寸模拟器分别以简体中文、英文和日文界面实测，尝试将 Windows-1252 样本切换为 UTF-8 后显示错误并保留原页，随后显式选择 Windows-1252，核对正文、进度与重启后的设置。编码选项、当前编码和切换错误补齐英日文，真机待验收。

**FMT-01a Apple 端短篇 Big5 自动识别。** 一句繁体旧编码样本「臺灣圖書館舊藏書目。」此前会自动按 GB18030 解码并显示乱码。现对仅有一个中文标点的短文增加繁体字符证据检查，再结合 GB18030 解码产生的私用区字形判定。iPhone 18.1 和 iPad 26.4 模拟器原生书库测试均确认，导入后重开书库可读回该 Big5 样本和简体 GB18030 对照的准确原文及编码。macOS 通过 158 项冒烟检查，其中格式套件核对十二条编码路径。 Windows 原生参考阅读器也复现并修复同一误判。Windows Server 2025 托管桌面、Android 8.0 和 15 的 Release 模拟器均打开同一对短样本，核对自动编码、逐字正文及屏幕上的原文字形。这三种环境同轮通过十二份共享样书。[Windows 窗口日志](https://github.com/matthewdailytools/seareader/actions/runs/47755119820/job/146416595798) · [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)。 iPhone 和 iPad 的 26.4 Release 界面也通过三份原文件的哈希校验。两份短样本冷启动从书库打开，原文位于可见读区。长 Big5 样本从末页切到 GB18030 再改回 Big5，结束进程重开后，iPhone 保持第 16／16 页，iPad 保持第 9–10／10 页。

**FMT-01a 移动端香港繁体旧编码。** iOS/iPadOS 与支持该解码器的 Android 设备可在原生排版菜单手动选择 Big5-HKSCS。iPhone 和 iPad 的 26.4 Release 实际选码并结束进程重开，均显示「香港𨋢內可見邨字。」。Android 8.0 和 15 Release 模拟器通过原生排版菜单实际选码，关闭阅读窗口后重新打开，核对同一句正文和保存的编码。同轮各通过十二份共享 TXT／EPUB；原生回归另覆盖解码和原文位置。Android 14 Pixel Tablet 模拟器安装当前 Release AAB 分包，校验已安装分包哈希，通过同一选码和重开用例及十二份共享样书。另核对固定版 EPUB 右起封面、原稿双页位置、缩略图跳转与旋转后的选中页。[平板分包实测](native/tests/mobile-release-android-aab-2026-12-06.log)。macOS 共享格式套件通过 158 项检查，包括十三条编码路径。依赖 HKSCS 解码的原文位置保存在本机，Windows v1 导出会计入跳过数量。

**FMT-01a 移动端韩文和阿拉伯文 TXT 旧编码。** 原生排版可手动选择 EUC-KR 韩文和 Windows-1256 阿拉伯文。iPhone 16 Pro 与 iPad Pro M4 的 26.4 Release 模拟器均从系统文件入口导入并核对原件哈希，手动选码后结束进程重开，核对原文与持久化选码。Android 8.0 和 15 Release 模拟器均实际选码并重开，核对阿拉伯文右对齐及行内拉丁文字，另各通过十二份共享样书。后续交换验收已允许导出这两种编码的阅读位置和标注。macOS 共享解析通过 158 项冒烟检查，包括十五条编码路径。[Apple 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

**SYS-02 韩文及阿拉伯文旧编码阅读数据。** 对同一原文件显式选择对应编码后，Windows v1 锚点可使用 `euc-kr` 和 `windows-1256`。iPhone 18.1 Release 测试覆盖续读、书签及带笔记的高亮导入、重复导入去重、重开及再导出。Android 15 Release 校验实际菜单选码后导出的编码和原文偏移，并通过十二份共享样书。macOS 共享解析器验证两种编码的带摘录锚点往返。Windows Server 2025 托管原生窗口使用两份 Windows v1 样本，各导入两次并核对只保留一条书签和带笔记高亮，续读分别恢复至 UTF-16 偏移 8 和 10。重开后绘制原文，阿拉伯文字形坐标从右向左。同轮十二份共享 TXT／EPUB 全部通过。Big5-HKSCS 在 .NET 中会落到普通 Big5，不能准确解码样本，仍保留本机锚点。[Apple 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 实测](native/tests/mobile-release-android-runtime-2026-12-06.log) · [Windows 桌面实测](https://github.com/matthewdailytools/seareader/actions/runs/47784345907/job/146510712425)

**移动端旧编码 Release 候选包。** iOS/iPadOS 未签名应用 ZIP 和 IPA 的 18 个文件逐字节一致，主应用和系统分享扩展均为 arm64、最低系统 18.0。Android APK 和 AAB 通过完整性检查，APK 通过 16 KB 打包对齐，与在 Android 8.0 和 15 实测的 APK 字节一致。Android 14 Pixel Tablet 模拟器安装新 AAB 生成的分包，校验分包哈希，三种旧编码的原生选码与重开及十二份样书均通过。真机和正式签名安装待验收。[Apple 归档校验](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 归档校验](native/tests/mobile-release-android-runtime-2026-12-06.log) · [平板分包实测](native/tests/mobile-release-android-aab-2026-12-06.log)

**FMT-01a 移动端大 TXT 分页。** 从书首打开大 TXT 时，完整解码后先交付前六页，再在后台完成分页及章节索引。分页中不把已生成的尾页当作全书末页；已有非书首原文位置优先等待完整索引。iOS/iPadOS 定位沿用共享 UTF-16 章节规则，Android 保存页边界并按需截取正文，避免单行文本反复扫描整个前缀。iPhone/iPad 各 33 项 XCTest 通过，另在 Android API 34 验证约 14 MiB 分行及单行样本。Android 测试记录打开到首批页可用分别为 83／86 ms，完整分页和章节索引可发布分别为 346／295 ms；计时不含界面首次绘制。Android 界面实测用目录跳到末章后返回第 1 页。iPhone 16 Pro 和 iPad Pro 11 英寸模拟器分别用约 14 MiB 分行、超长单行正文实测打开书首、从目录跳到末章及返回第 1 页。XCUITest 从开始点击书目到首次确认首段正文、随后读取阅读进度的观察时间分别为 1.87／1.81 秒（iPhone）和 1.86／1.86 秒（iPad）。该值包含自动化调度与查询时间。Android 8.0（API 26，48 MiB 应用堆）另通过同规格 ASCII 样本的分行、单行分页及页末原文位置回归。Android 大 TXT 通过分块读取计算 UTF-16 长度，再填充正文缓冲，避免在堆中保留整份编码字节。Android 8.0 和 14 另通过约 14 MiB 的 UTF-8、GB18030 及带 BOM 的 UTF-16LE 回归，核对编码识别、首批页、混合中日文本与补充平面字符、末章目录和精确 UTF-16 原文位置。Android 8.0 另从系统文件选择器导入同规格 UTF-8 样本，从第 1 页点选末章跳到第 4715 页，再返回第 1 页。切换文本编码时按原文件字节位置映射 UTF-16 锚点，使用固定大小的缓冲区处理前缀。Android 8.0 和 14 实测约 7 MiB TXT 在 Windows-1252 和 GB18030 之间双向定位末尾，验证跨字节边界的起止取整，以及 UTF-8 BOM 在两种解码方式下所占位置不同的情况。书签、笔记、高亮和重读位置的迁移回归同样通过。Android 8.0 界面另从约 7 MiB 样本的第 5645 页切到 GB18030 的第 2823 页，冷启动后续读同一位置，核对书签位置和高亮笔记，再切回 Windows-1252 第 5645 页。Android 8.0 另在切换期间旋转屏幕，新窗口等待同一书目的编码转换结束后再打开，载入 GB18030 第 2823 页，并通过「返回原位」到转换后的第 2817 页，避免同时解码正文。真机首帧计时待验收。

**SYS-02 移动端阅读外观交换。** iOS/iPadOS、Android 的 Windows v1 JSON 支持纸色、自动／单页／双页、亮度、辅助线、翻页动效、两侧页缘和排版预设名称。导入逐项补缺，本机明确设置及重复导入均受保护；旧版动效开关仍可读取。全局连续布局和未列出的排版自定义值留在本机。Android 可交换当前预设的通用衬线、无衬线及加粗，按预设保存并保留已有同项设置。Windows 系统字体映射为 Android 无衬线，Android 等宽字体没有 Windows v1 对应项。Android 8.0 和 15 原生回归验证按预设导入、冲突保留及重新导出，已重建 APK 与 AAB。iPhone/iPad 各 32 项 XCTest 通过，Android 回归和往返通过，macOS 共用解码器读取 Android 导出样本并保留上述七项。Windows GUI 往返及真机文件操作待验收。

**SYS-02 单本 EPUB 阅读方式交换。** iOS/iPadOS 与 Android 通过 Windows v1 的 `reader-book:<书籍哈希>:reading-mode` 读写已有书目的阅读方式。可重排 EPUB 支持跟随原书、连续滚动和分页；桌面分页导入为移动单页，移动端单双页均按分页导出。原生阅读器打开书目时读取该设置，可在排版中调整。本机已有单本书选择时优先保留，固定版 EPUB 继续按原稿。iPhone 与 iPad 18.1 Release 各通过一项原生 XCTest，Android 15 Release 通用仪器回归通过。覆盖普通 EPUB、冲突保留、重新导出和固定版对照。设备候选包已重建。[Apple 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

**SYS-02 Android 导入阅读方式后的原生窗口。** Android 15 Pixel 6 Release 模拟器用普通多页 EPUB 验证。全局布局设为自动，通过 Windows v1 数据合并该书的连续滚动设置。打开后确认是原生滚动列表，注入系统向上滑动并观测正文位移，关闭并重开阅读器后仍为连续滚动。从实际排版菜单改为单页后，书目设置更新为单页，全局设置仍为自动。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

**SYS-02 iPadOS 已保存阅读方式的原生窗口。** iPad Pro M4 18.1 Release 模拟器经系统文件入口导入英语 EPUB，核对入库哈希，在隔离书库写入与交换导入结果相同的连续滚动状态。全局布局仍设为双页。原生界面测试滑动正文并核对进度改变，终止进程再打开后确认排版菜单仍显示连续滚动。改成单页后核对页码与书库中的单本设置。此项验证阅读器与保存状态的衔接，交换解析的复测见上一节。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**SYS-02 移动端左右边距交换。** iOS/iPadOS 与 Android 支持 Windows v1 阅读外观的 `margin`，按排版预设保存并导出。导入有限范围内的数值时取整，超出移动端上限的 49～52 折到 48。已设定的目标预设值保留。Android 排版菜单会显示导入的非预设档位。iPhone 16 Pro 与 iPad Pro M4 18.1 Release 的原生 XCTest 各通过一项，Android 15 Pixel 6 Release 的通用仪器套件通过，核对 36 往返、52 调整为 48、重复导入、保留本机设置及拒绝非法值。Android 当前 APK 与 AAB 通过归档检查，APK 通过 16 KB 对齐检查。Release lint 为 0 错误、113 项警告。[iOS 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

**SYS-02 窄边距导出兼容。** Windows 与 macOS 的 v1 阅读外观验证要求 `margin` 在 12～52 之间。移动端将本机 8～11 的边距导出为 12，本机原值和其他导出字段保留。iPhone 与 iPad 18.1 Release 各通过一项 XCTest，确认共享的桌面验证器接受完整外观对象，字号 26 和边距 12 均可读取，本机边距仍为 8。Android 15 Release 通用仪器回归核对同一规则和字号保留。两端本地设备候选包均已重建。正式签名与真机安装待验收。[Apple 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

**iOS／iPadOS 设备候选包。** 从 `fa60b4b` 的生产源码重建 0.1.0（1），含阅读页边距交换。主应用与系统分享扩展均为 arm64，最低系统版本 iOS 18.0，版本号一致。APP ZIP 与 IPA 各 18 个业务文件，逐文件 SHA-256 一致，并通过 ZIP 完整性检查。可用 `bash native/ios/build-ios.sh` 复建。当前为未签名包，真机安装待验收。[构建记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**SYS-02 iOS／iPadOS 字体与加粗交换。** Windows v1 的通用衬线、无衬线及加粗导入文件指定的排版预设，旧文件省略预设时使用经典。系统字体映射为无衬线，已有本机预设覆盖整体保留。导出当前预设的通用字体与加粗。iPhone 16 Pro（iOS 18.1）和 iPad Pro 11 英寸 M5（iPadOS 26.4）各通过 14 项阅读数据交换 XCTest，各有 1 项依赖 Android 跨页样本的回归跳过。已重建并核对未签名安装包。Windows 应用界面往返及真机待验收。

**SYS-02 Windows 回读移动端排版。** 原生阅读器将 Windows v1 文件中明确给出的通用字体和加粗用于当前预设，已有 Windows 完整预设优先，未提供的字段沿用该预设默认值。Windows Release 与原生桌面测试程序已在 macOS 交叉编译通过，六项设置加载用例覆盖加粗开关、缺省字段、完整预设优先与旧版文件。Windows Server 2025 托管原生桌面已用 v1 JSON 样本从生产导入路径恢复无衬线和常规字重，并在阅读器内检查设置及后续预设保存。两轮均通过排版导入及预设保存检查。两轮整套桌面回归均在后续的 1280 DIP 安静阅读布局检查超时，读区实测为 1044 × 720 DIP。[首轮日志](https://github.com/matthewdailytools/seareader/actions/runs/47742459990/job/146376578929) · [复跑日志](https://github.com/matthewdailytools/seareader/actions/runs/47742459990/job/146378165731)。

**Windows 托管桌面读区验证。** 测试窗口在 WPF 读取跟踪尺寸时提高测试所需的最大跟踪尺寸，保留 1280 DIP 的读区断言。Windows Server 2025 原生复跑通过移动排版导入和 1280 × 720、1120 × 650、400 × 370 DIP 的读区检查。任务随后在窄窗「更多」菜单的原生滚轮转发检查超时。[桌面复跑](https://github.com/matthewdailytools/seareader/actions/runs/47744828147/job/146384122712)。

**Windows 窄窗更多菜单滚轮。** 托管桌面上向阅读窗口同步发送和异步投递同一坐标的滚轮消息均未滚动。失败后对同一窗口和坐标调用阅读器消息钩子，菜单偏移由 0 增至 48 DIP，再调用菜单转发可增至 96 DIP。已保留失败诊断，原生消息从窗口到钩子的路径待验收。[Windows 复跑日志](https://github.com/matthewdailytools/seareader/actions/runs/47746877728/job/146390586253)。

**SYS-02 Android Big5 阅读数据交换。** Windows v1 中的 `big5`、`Big-5`、`CP950` 和 `Windows-950` 均按 Big5 恢复 TXT 的续读、书签和高亮，保存原文 UTF-16 偏移。Android 8.0 和 15 的原生 Release 回归核对四种名称对应同一个原文锚点和「圖書館」摘录，并验证标为 GB18030 的记录不会按 Big5 恢复。 Windows 原生参考阅读器也接受这三个 Big5 别名。托管桌面从 Windows v1 JSON 恢复三个独立书库的 UTF-16 位置，并从保存位置用 Big5 打开正确原文。首轮阿拉伯文 TXT 已正确解码但绘制末段超时，同一提交复跑通过十二份共享样书及别名用例。[Windows 复跑](https://github.com/matthewdailytools/seareader/actions/runs/47757958556/job/146427185397)。

**SYS-02 Android UTF-16／UTF-32 TXT 交换。** Android 读取 Windows v1 的 `unicode`、`utf-16`、`unicodefffe` 和 `utf-32` 别名时核对本机解码的字节序。UTF-32LE 重新导出为 `utf-32`。Android 8.0 和 15 的原生 Release 回归覆盖 UTF-16 两种字节序与 UTF-32LE，逐项验证 emoji 后的续读、书签和高亮位置、拒绝相反字节序、保存后再次导出。 Windows 原生托管桌面另以 Android 15 Release 实际导出的 UTF-32LE JSON 连续导入两次，续读、唯一书签和高亮起点均为 UTF-16 偏移 4，高亮终点为 7，保留「圖書館」引文、附注与琥珀色。原生阅读器按该位置打开，逐字校验原文并核对可见字形。同轮十二份共享样书通过。[Windows 实测](https://github.com/matthewdailytools/seareader/actions/runs/47760530965/job/146433677889)。 同一份 Android UTF-32LE 导出也由 iPhone 18.1 与 iPad 26.4 的原生书库导入、重复合并并重开。两端均保留偏移 4、唯一书签与唯一高亮，再导出使用 `utf-32`。两端各通过 15 项交换测试，另有 1 项需要 Android 跨页 TXT 外部夹具的检查跳过。

**LIB-02／SYS-02 已读完书架排序。** iOS/iPadOS 和 Android 为「已读完」保存独立排序，尚未设置时按读完日期从近到远。「全部书籍」和其他书架使用原有排序设置。Windows v1 的 `library-finished-sort-order` 支持导入和导出，导入补齐缺项并保留已有选择。iPhone 和 iPad 18.1 模拟器各通过 14 项排序与阅读数据交换回归。Android 8.0 和 15 原生仪器回归通过。Android 14 模拟器从默认「最近读完」改为「书名」，核对「全部书籍」仍为手工排序，冷启动后「已读完」仍按书名。macOS 共享解码器读回 Android 导出的两项独立排序。真机和 Windows 应用界面往返待验收。

**SYS-02 正文字号交换。** iOS/iPadOS 和 Android 支持 Windows v1 阅读外观中的 `size`。原生字号控件可选择 12 至 44，导入范围内的小数取最近整数，目标设备已设置字号时保留本机值。iPhone 和 iPad 18.1 与 Android 仪器测试覆盖 27.5 导入为 28、重复导入、保留已有字号、跳过无效值及导出。Android 14 模拟器通过文件选择器导入后冷启动，原生字号面板选中 28 sp。Android 8.0 和 15 仪器回归通过，macOS 共享解码器读回 Android 导出的 28。真机及 Windows 应用界面往返待验收。

**SYS-02 启动与导入偏好交换。** iOS/iPadOS 和 Android 支持通过 Windows v1 的 `library-startup-mode` 和 `library-after-single-import` 恢复启动续读和单文件导入后立即打开。未设置项可从文件补齐，目标设备已明确启用或关闭的选项保留。iPhone 和 iPad 18.1 模拟器各通过 13 项阅读数据交换测试，Android 8.0 和 15 通过原生回归。macOS 共享解码器回读 Android 实际导出文件并保留两项设置。Android 14 模拟器通过原生文件选择器合并仅含偏好的样本。冷启动恢复原在读书籍，随后从文件选择器导入单份 TXT 时立即打开，下一次冷启动继续阅读该书。真机及 Windows 应用界面往返待验收。

**RD-01b 移动端阅读辅助线。** 流式正文提供关闭、柔和和强化三种选项，采用可拖动的视口阅读带，带外降低文字对比度，固定版继续显示原稿。手柄提供读屏调整操作，位置在同次阅读的翻页中保持，模式写入本机。iPhone/iPad 各 30 项 XCTest 通过，覆盖位置边界与两种遮罩强度。Android API 34 界面验证斜向拖动不误翻页、手柄位置随翻页保持、重启保留模式及关闭后移除手柄。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器以英语界面和柔和模式打开多页 TXT。XCUITest 斜向拖动手柄后核对辅助线位置百分比改变、正文仍在第 1 页，再点下一页确认第 2 页保留移动后的位置。两台模拟器另从排版面板依次选择柔和、强化，冷启动后核对手柄仍可见且面板仍显示强化，再切到关闭并核对手柄消失。真机读屏仍待验收。

**RD-01b iOS/iPadOS 阅读辅助线操作。** 手柄以原生滑杆向辅助功能公开百分比和调节操作，焦点区域与 44 × 44 pt 触控区域一致。拖动以阅读区域为坐标系。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器通过 XCUITest 核对滑杆类型、触控尺寸及初始 40% 数值。斜向向上拖动后百分比下降且保留第 1 页，点下一页后位置保持。真机 VoiceOver 操作仍待验收。[iPhone 实测](native/ios/验收/2026-12-04/iPhone/reading-guide-adjustable.png) · [iPad 实测](native/ios/验收/2026-12-04/iPad/reading-guide-adjustable.png)

**RD-01b Android 阅读辅助线操作。** 手柄触控区域扩大为 48 dp。原生无障碍节点提供滑杆范围、直接设置进度及增减操作，焦点在手柄时可用方向键逐步调节。Android 8.0 与 Android 15 原生仪器测试打开 TXT，实际验证设为 68%、忽略无效位置、增减和端点状态、键盘上下键及拖动。可运行 `adb shell am instrument -w -e reading_guide_only true com.matthewdailytools.seareader.test/com.matthewdailytools.seareader.LibraryTestRunner` 复跑专项。实体设备的 TalkBack 朗读仍待验收。

**RD-01b 移动端翻页动效。** 原生分页提供无动效、快速淡入及短距离纸页滑动，默认关闭。动效只应用于页序翻动，阅读锚点在动效开始前更新，连续滚动与目录跳转直接定位。iPhone/iPad 各 29 项 XCTest 通过，包含减少动态效果与连续布局门控。Android API 34 界面实测三种设置下连续前进、后退、前进，页序正确，重启保留所选动效。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器通过排版面板逐一选择三种动效。在每种模式下快速双击下一页，核对前进两页，再反向和正向翻页逐步核对页序。冷启动后仍保留纸页翻动及原阅读位置。真机逐帧及系统关闭动效实操待验收。

**RD-01b 移动端阅读亮度与页缘。** 两端阅读画面可在 70%–100% 调暗，亮度仅作用于阅读内容。分页模式默认按阅读方向解释左右页缘，可开启两侧都前进；缩放后的拖动、连续滚动和正文中间的点击保留原行为。iPhone/iPad 模拟器各 28 项 XCTest 通过，iPad EPUB 单页实测两侧均可前进。Android API 34 界面实测默认双向、两侧前进、纸面调暗像素及重启恢复偏好和原页。真机与高对比度实操待验收。

**RD-01b／SYS-01a Android 阅读亮度滑杆。** 系统无障碍节点使用实际的 70%–100% 范围。Android 8.0 的节点名称携带本地化百分比，Android 15 的节点状态使用百分比。两版模拟器均从 PDF 的原生排版面板打开滑杆，通过无障碍设置进度动作调整亮度，核对节点数值，取消后再次打开确认原值恢复。实体设备 TalkBack 播报待验收。

**RD-03b／SYS-01a Android 固定页缩放滑杆。** 原生无障碍节点报告 50%–300% 的实际范围，和亮度滑杆共用旧版 Android 的范围兼容处理。Android 8.0 和 15 模拟器的 PDF 与固定版 EPUB 仪器用例都核对从 100% 调为 230% 时，滑杆节点、应用后页脚和原页均正确。固定版 EPUB 用例继续核对链接往返、旋转、纸色与双页切换。Android Release APK、AAB 已纳入缩放和亮度修改，两个包均通过 CRC 检查，Release Lint 为 0 错误、108 警告。真机读屏播报待验收。

**RD-01b／RD-03b／SYS-01a iOS/iPadOS 百分比控件。** 固定页缩放的滑杆与步进控件、阅读亮度滑杆均以实际百分比为无障碍值，亮度只由可操作的滑杆报告。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器使用独立测试包打开 PDF，XCUITest 核对缩放滑杆从 100% 调整后与应用后的页脚倍率一致，亮度从 80% 调整后报告更新后的实际百分比，且原显示行不再独立报告 80%。iPhone 原生阅读布局 42 项通过。当前未签名 iOS/iPadOS Release 已重建并校验 arm64 主应用、分享扩展和最低系统 18.0。真机 VoiceOver 播报待验收。

**RD-01b 移动端排版预设。** iOS/iPadOS 与 Android 实现与桌面同名的经典、舒展和醒目，使用适合各自原生布局单位的行距与边距。字体、加粗、行距和边距按预设保存并支持单独重置，字号为共同偏好。iPad EPUB 实测在经典 10 pt 和舒展 16 pt 间切换后仍在原跨页；Android API 34 实测默认值、醒目的字体、预设自定义值独立、重启续读和单套重置。iPhone/iPad 各 27 项 XCTest、Android Instrumentation 通过。

**RD-01b 移动端正文排版。** iOS/iPadOS 与 Android 的流式正文可分别设置衬线／无衬线／等宽字体、字号、额外行距和左右边距。旧用户沿用原有默认值，固定版保留原稿和专用缩放。iPhone/iPad 各 27 项 XCTest 通过；iPad 通过 EPUB 双页的行距和边距即时调整、重开设置面板及原跨页保持检查。Android API 34 回归通过，并用屏幕像素验证行距和边距变化、选择等宽字体及重启续读。真机验收仍待完成。

**SYS-01a／RD-01b 排版面板三语。** iOS/iPadOS 和 Android 将原生排版面板的纸色、翻页动效、辅助线、字体、预设、字号、行距和边距接入简体中文、英文和日文资源。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器分别用英文、日文实测选择纸色、辅助线、预设和等宽字体，确认辅助线无障碍标签及重新打开排版面板后的选择。Android 14 模拟器逐语验证纸色、辅助线标签、预设与重启后的状态，仪器回归通过。真机读屏待验收。

**RD-03b iOS/iPadOS 固定版缩放。** PDF 与 AZW4 通过 PDFKit 支持以适合页面为 100% 的 50%–300% 缩放，页脚显示实时比例，缩放面板支持滑杆、步进和恢复 100%。iPhone/iPad 各通过 26 项 XCTest，专项比较两种样本的倍率限制、连续修改、旧命令幂等及原页保留。iPad 模拟器实测 PDF 从 100% 改至 125% 再恢复 100%，跨页进度保持。真机双指手势待验收。

**RD-03b iOS/iPadOS CBZ 缩放。** 原生漫画页与 PDF 共用 50%–300% 操作面板，漫画原图保留在原生滚动视图中，可捏合和拖动。模拟器各通过 27 项 XCTest，新增漫画样本验证倍率上下限、重复命令及新页沿用最新倍率。iPad 界面实测从第 1–2 页放大到 125%，翻到第 3 页倍率保持，随后在原页恢复 100%。真机手势待专项验收。[连续滚动页边拖动实测](#ipad-26-4-cbz-edge-pan)

<a id="ipad-26-4-cbz-edge-pan"></a>

**iPadOS 26.4 连续滚动 CBZ 页边拖动（2026-12-11）。** iPad Pro 11 英寸 M4（23E244）隔离模拟器运行 `243a6908` 的 Release 可执行文件 `22e209c7c0947aa5ef13055306925f5defd6f5dc8a6c1a5f6514023fa160003c`。书库中的三页合成 CBZ 与原件 SHA-256 `2669008a85eba3e41ceacd97c61880811406a5c209288d5b0fbf0f4cc9cae829` 一致。用原生缩放面板设为 167% 后，XCTest 的实际触摸在第 1 页内拖动，截图中色块移动 106 pt，原稿视图保持 `(0, 80, 834, 1155)` pt。到达放大图像底边后继续向上拖到第 2 页，再向下拖到图像顶边后返回第 1 页。全程为 167%，未跳过页面，截取两张原图的不同底色验证与页码一致。原生测试 **1／1** 通过，耗时 57.5 秒，临时构建、样书、报告、模拟器及其主机日志已清理。

**RD-03b Android 固定版缩放。** PDF、AZW4 和 CBZ 通过原生图像视图支持 50%–300% 缩放，默认 100%。捏合即时预览并更新页脚百分比，松手后请求更清晰的图像，替换时沿用实时倍率与偏移。API 34 Instrumentation 模拟连续两次捏合、较早的高清结果后到及倍率上下限。PDF、AZW4 界面实测通过滑杆调整、保持原页和恢复适合页面。PDF、AZW4 的连续模式页边拖动和真机双指手势待专项验收。[CBZ 连续滚动页边拖动实测](#android-15-cbz-edge-pan)。固定版缩放面板的滑杆、应用和适合页面接入简体中文、英语和日语。滑杆用实际 50–300 的百分比范围。Android 11 起提供当前倍率的辅助功能状态，旧版将倍率写入控件名称。Android 14（简中、英语）及 Android 15（日语）界面实测应用约 236%–237% 并恢复 100%，始终保留 PDF 第 2 页。Android 8.0 英语界面验证旧版控件名称、应用 186% 和恢复 100%。Android 15 模拟器以英语和 1.8 倍系统字号启用 TalkBack，用 Tab 聚焦滑杆，核对辅助功能高亮及「显示语音输出」中的 Zoom Level 标签和调整后的 225% 倍率。音频可懂度、其他语言及真机仍待验收。

<a id="android-15-cbz-edge-pan"></a>

**Android 15 连续滚动 CBZ 页边拖动（2026-12-11）。** Pixel 6 ARM64 隔离模拟器为 API 35、4,096 字节内存页、1080 × 2400 px。原发布 APK SHA-256 `cb2d185edfc2a65f199646940988e85bf8f54cadfb73e116c37f5883d337e70e`，临时签名安装后的设备 SHA-256 `a413658d170ed56d565a422fcbc5f400cdcdb60f7a4a51b2dc972db9f18a3e6c`。从系统文件入口导入与 iPad 复跑相同的三页 CBZ（SHA-256 `2669008a85eba3e41ceacd97c61880811406a5c209288d5b0fbf0f4cc9cae829`）。在原生缩放面板应用 167% 后，页内触摸拖动让第 1 页原图色块移动 140 px，视图边界保持 `(26, 254)–(1054, 1677)` px。两次向上拖动均从第 1 页可见原稿开始，到达页底后进入第 2 页。随后从第 2 页向下拖动，触及页顶后返回第 1 页。全程倍率为 167%，两次切换分别采样到 19,015 和 16,555 个原图底色像素。此前一次仅余 3 px 的页间分隔线时，页脚仍显示第 1 页，正式复跑未再出现。发布包触摸验收通过，各轮隔离模拟器、临时签名、样书与日志已清理。

**RD-03b Android 原稿页无障碍平移。** PDF、AZW4 和 CBZ 的原生图像视图在放大后向辅助功能公开可移动方向。到达边界后，对应方向从操作列表移除，平移保持当前页和倍率。Android 8.0 和 Android 15 模拟器以两页 PDF 从原生缩放面板应用 230%，按四个方向执行无障碍操作，核对系统回报的视口坐标及第 1 页和 230% 倍率。Android 8.0 通用原生回归另验证适合页面时无平移动作、放大后的边界及连续捏合。复跑参数为 `-e fixed_page_accessibility_only true`。真机 TalkBack 操作待验收。

**RD-03b Android 固定版 EPUB 无障碍平移与返回。** 原稿放大后，阅读页通过与 PDF 共用的原生无障碍滚动操作平移。跳转历史保存页面、倍率与归一化的视口中心，返回时在原稿尺寸就绪后应用。Android 8.0 与 Android 15 模拟器在 230% 下向左与向下平移，分别从阅读进度的「本页链接」和直接点按原稿链接进入第 2 页，再返回第 1 页，两条路径均核对原倍率、归一化中心和实际画面偏移。直接点按用实际渲染像素定位测试链接。Android 8.0 通用原生回归及 PDF 无障碍平移专项通过。复跑参数为 `-e fixed_publication_accessibility_only true`。真机 TalkBack 仍待验收。

**RD-02a／RD-03b Android 固定版 EPUB 旋转恢复。** 横屏暂时容不下原稿的横向偏移时，阅读器保留该轴的原文中心，竖屏有空间后重新应用。Android 8.0 和 15 模拟器以固定版 EPUB 第 1 页、230% 倍率实测。先平移并打开正文链接，返回第 1 页后执行竖屏→横屏→竖屏，核对页码、倍率、原稿中心与实际渲染偏移，并确认位于原视口边缘的测试链接重新可见。改动前同一样本转回竖屏会从横向中心 0.217 回到 0.5。可用 `fixed_publication_accessibility_only` 仪器参数复跑。真机旋转仍待验收。

**RD-02a／RD-03b Android 原稿双页收窄恢复。** 当窗口收窄使同一跨页临时只显示单页时，保留另一页的原稿中心。Android 8.0 和 15 模拟器用允许双页的固定版 EPUB，在横屏双页以 230% 平移第 2 页，切至竖屏单页再转回横屏，核对第 2 页的归一化原稿中心、WebView 渲染偏移和共用倍率。Android 15 的修复前对照中，第 2 页纵向中心由 0.783 跳回 0.500。使用 `-e fixed_publication_accessibility_only true` 复跑。实体平板分屏仍待验收。

**RD-02a／RD-03b Android 纸色和单双页切换。** 纸色重绘与手动布局切换沿用固定版阅读器的原稿视口。专项以 230% 双页平移第 2 页，通过排版菜单切换纸色，再依次切换单页和双页，核对第 2 页原稿中心、WebView 渲染偏移与倍率。Android 15 修复前切换纸色会将第 2 页纵向中心从 0.783 重置为 0.500。Android 8.0 和 15 均通过专项，Android 8.0 另通过通用原生回归。可用 `-e fixed_publication_accessibility_only true` 复跑。

**RD-02a／RD-03b iOS/iPadOS 固定版 EPUB 尺寸变化后保留视口。** 原生滚动视图重排前记录原稿视口中心，按新的版面比例恢复原文位置和当前倍率。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）18.1 模拟器各通过 37 项阅读布局 XCTest。新增用例在 230% 放大并平移后切换竖屏、横屏和竖屏的容器尺寸，核对 WKWebView 中的原稿坐标及最终滚动偏移。另用独立的 XCUITest 界面构建打开实书第 1 页，滑杆放大后拖动画面，通过 XCUIDevice 在相同两款模拟器上执行竖屏→横屏→竖屏，核对窗口朝向、页码与倍率。对首次竖屏与转回后的竖屏截图，取中间 80% 宽、60% 高的区域，以 RGB 任一通道相差大于 10 为像素变化。拖动前后变化分别为 iPhone 37.0%、iPad 38.0%，转回竖屏后与拖动完成时相比，两端均为 0%。实体设备的系统旋转和 iPad 分屏手势仍待验收。 [iPhone 旋转前](native/ios/验收/2026-12-05/iPhone/fixed-epub-rotation-before.png)／[旋转后](native/ios/验收/2026-12-05/iPhone/fixed-epub-rotation-after.png)，[iPad 旋转前](native/ios/验收/2026-12-05/iPad/fixed-epub-rotation-before.png)／[旋转后](native/ios/验收/2026-12-05/iPad/fixed-epub-rotation-after.png)。

**RD-02a／RD-03b iPadOS 固定版 EPUB 双页收窄恢复。** 双页收窄为单页时卸下另一页的 WebKit 视图，按页保存原稿中心与倍率，重新展开双页时恢复。iPad mini（A17 Pro）18.1 模拟器实际旋转，在自动布局下用放大的固定版 EPUB 验证横屏双页→竖屏单页→横屏双页。竖屏时辅助功能树中不可见第 2 页的章节标题，横屏恢复双页后原稿内色块的像素边界完全一致。比较拖动完成和转回横屏后的阅读区中央像素，旧版有 19.32% 的像素显著变化，且原稿色块回到拖动前的位置。修复版的变化为 0.30%。实体平板分屏仍待验收。 [横屏平移后](native/ios/验收/2026-12-05/iPad-mini/fixed-epub-spread-wide-panned.png)／[竖屏单页](native/ios/验收/2026-12-05/iPad-mini/fixed-epub-spread-narrow.png)／[恢复双页](native/ios/验收/2026-12-05/iPad-mini/fixed-epub-spread-wide-restored.png)。

**FMT-02c.3／RD-02a iOS/iPadOS 固定版 EPUB 原稿链接返回。** 原稿内含百分号编码的锚点按解码后的书内标识定位。单页与双页阅读时，跳转历史为当前原稿记录倍率和各页视口中心。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器均在单页模式放大并平移第 1 页，直接点按原稿链接进入含空格锚点的第 2 页，改变倍率后点「返回原位」，恢复第 1 页原倍率和链接所在位置。对比返回前后截图，原稿标记的像素边界一致，阅读区中央取样无显著像素变化。iPhone 和 iPad Pro 模拟器各通过 37 项阅读布局 XCTest。 [点按链接前](native/ios/验收/2026-12-05/iPhone/fixed-epub-link-panned.png)／[返回后](native/ios/验收/2026-12-05/iPhone/fixed-epub-link-restored.png)，[iPad 点按前](native/ios/验收/2026-12-05/iPad/fixed-epub-link-panned.png)／[返回后](native/ios/验收/2026-12-05/iPad/fixed-epub-link-restored.png)。

**RD-02a 移动端连续滚动 TXT／可重排 EPUB 书库续读。** 同一书目和原文锚点保存页内滚动位置，新入库预览也可带入该位置。Android 同宽重开时优先使用实际像素偏移，解决插图异步载入期间的页高变化。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器，以及 Android 14 模拟器用带编号段落的 TXT 及带本地插图的可重排 EPUB，在第 1 页内滚动后退回书库、结束进程，从冷启动重开同一本书。iPhone 的 EPUB 阅读区取样一致，TXT 有 4 个物理像素的纵向差，对齐后取样一致。iPad 和 Android 的两种格式阅读区取样均一致。Android 8.0 通用回归通过，iPadOS 同时通过预览入库滚动位置专项。 [iPhone TXT 重开前](native/ios/验收/2026-12-05/iPhone/txt-flow-shelf-before.png)／[重开后](native/ios/验收/2026-12-05/iPhone/txt-flow-shelf-after.png)，[Android 带图 EPUB 重开前](native/android/验收/2026-12-05/手机/reflow-epub-flow-shelf-before.png)／[重开后](native/android/验收/2026-12-05/手机/reflow-epub-flow-shelf-after.png)。

**RD-02a iOS/iPadOS 连续滚动变更排版后续读。** 书库保存页内比例及实际可见正文的 UTF-16 位置。同一排版用页内比例恢复，字号、行距、字重、边距或读区宽度变化时，按原文位置查找新排版中的文本行。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器均关闭 TXT 与带插图的流式 EPUB 后，把字号从 21 pt 改为 30 pt、行距从 8 pt 改为 14 pt。冷启动后从书库重开。iPhone 的 TXT 顶部仍显示原来一行的 “observation.”，起始 UTF-16 位置为 136。EPUB 原位置 158 落在新排版从 154 开始的文本行，原段落保持可见。iPad 的 TXT 和 EPUB 截图核对了字号变化前后原段落仍在阅读区顶部。iPadOS 书库和阅读布局回归 74 项通过，1 项可选 KindleGen 样本缺失而跳过。 [iPhone TXT 改前](native/ios/验收/2026-12-05/iPhone/txt-typography-resume-before.png)／[改后](native/ios/验收/2026-12-05/iPhone/txt-typography-resume-after.png)，[iPhone EPUB 改前](native/ios/验收/2026-12-05/iPhone/epub-typography-resume-before.png)／[改后](native/ios/验收/2026-12-05/iPhone/epub-typography-resume-after.png)，[iPad EPUB 改前](native/ios/验收/2026-12-05/iPad/epub-typography-resume-before.png)／[改后](native/ios/验收/2026-12-05/iPad/epub-typography-resume-after.png)。

**RD-02a iOS/iPadOS 阅读中变更排版保留原文。** 在连续滚动中打开原生「排版」面板时记下当前页内的原文位置。调整排版并关闭面板后，按同一位置在新排版中定位。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器各用 TXT 和带插图的可重排 EPUB，从书库打开并滚到第 1 页内，再在同一次阅读中把字号调大 4 pt、行距加大 6 pt。4 项界面测试均通过，截图中原有段落仍在读区顶部附近，新排版的折行会带入少量前文。iPad 书库和布局回归 74 项通过，1 项可选 KindleGen 样本缺失而跳过。[iPhone EPUB 调整前](native/ios/验收/2026-12-05/iPhone/epub-live-font-before.png)／[调整后](native/ios/验收/2026-12-05/iPhone/epub-live-font-after.png)，[iPad TXT 调整前](native/ios/验收/2026-12-05/iPad/txt-live-font-before.png)／[调整后](native/ios/验收/2026-12-05/iPad/txt-live-font-after.png)。

**RD-02a Android 阅读中变更排版保留原文。** 在连续滚动阅读时，通过排版菜单调整字号、行距、字体、字重、边距或选择排版预设，会在新布局定位到修改前的顶部正文。Android 14 模拟器对 TXT 和带插图的可重排 EPUB 实测，在同一次阅读里先用「正文字号」从 21 sp 改到 30 sp，再用「额外行距」从 7 dp 改到 14 dp。TXT 顶部正文的 UTF-16 位置始终为 150。EPUB 原位置 133 在重新折行后位于从 120 开始的文本行，仅改行距后仍为 120。Android 8.0 通用原生回归通过。 [TXT 调整前](native/android/验收/2026-12-05/手机/txt-live-typography-before.png)／[调整后](native/android/验收/2026-12-05/手机/txt-live-typography-after.png)，[EPUB 调整前](native/android/验收/2026-12-05/手机/epub-live-typography-before.png)／[调整后](native/android/验收/2026-12-05/手机/epub-live-typography-after.png)。

**RD-02a Android 连续滚动变更排版后续读。** 书库记录保存正文首个可见文本行的 UTF-16 位置、页内比例和版面信息。实际读区宽度、字体、字号、字重、行距、边距或系统字体缩放变化时，以新排版中包含该原文位置的行定位。缺少正文行位置的旧记录或非文字视口仍可按页内比例定位。Android 14 模拟器以 TXT 和带正文插图的可重排 EPUB 验证，关闭原书、结束进程后将字号从 21 sp 改为 30 sp、行距从 7 dp 改为 14 dp，并从书库重开。TXT 的首个可见行仍从 UTF-16 位置 150 开始，像素偏移由 448 调整到 958。EPUB 仍从位置 104 开始，像素偏移由 440 调整到 760。Android 8.0 通用回归通过，包括相同排版继续使用原像素偏移、宽度和排版变更时停用该偏移的检查。 [TXT 改前](native/android/验收/2026-12-05/手机/txt-typography-resume-before.png)／[改后](native/android/验收/2026-12-05/手机/txt-typography-resume-after.png)，[EPUB 改前](native/android/验收/2026-12-05/手机/epub-typography-resume-before.png)／[改后](native/android/验收/2026-12-05/手机/epub-typography-resume-after.png)。

**FMT-04／RD-02a 移动端书库 CBZ 重开。** 漫画书保存倍率和原图中心，连续滚动时另保存当前图页的外层滚动位置。从下载预览新入库可带入该位置。iPhone 16 Pro 18.1 和 Android 14 模拟器在单页模式以 237% 放大并平移，返回书库并结束进程，冷启动后重开同一本书，核对页码、倍率和画面位置。iPhone 阅读区中央取样有 0.29% 的像素显著变化，Android 阅读区取样完全一致。iPad Pro 18.1 与 Android 14 另测连续滚动，先在第 1 页纵向滚动再放大平移，重开后分别恢复 233% 与 237%，两端阅读区取样均一致。iPadOS 阅读布局与书库套件 73 项通过，1 项可选 KindleGen 样本缺失而跳过。Android 8.0 通用回归通过。 [iPhone 重开前](native/ios/验收/2026-12-05/iPhone/cbz-shelf-before.png)／[重开后](native/ios/验收/2026-12-05/iPhone/cbz-shelf-after.png)，[Android 重开前](native/android/验收/2026-12-05/手机/cbz-shelf-before.png)／[重开后](native/android/验收/2026-12-05/手机/cbz-shelf-before.png)，[iPad 连续滚动重开前](native/ios/验收/2026-12-05/iPad/cbz-continuous-shelf-before.png)／[重开后](native/ios/验收/2026-12-05/iPad/cbz-continuous-shelf-after.png)。

**FMT-03a／RD-02a 移动端书库 PDF 与 AZW4 重开。** PDFKit 和 Android 原稿视图沿用各自的原稿坐标保存倍率和阅读位置，从下载预览新入库时也会带入。iPhone 16 Pro、iPad Pro 11 英寸和 Android 14 模拟器分别测试 PDF 与 AZW4 单页放大平移、返回书库、结束进程、从书库冷启动重开。三个设备均恢复原倍率，六次比较中的阅读区截图取样均无显著像素变化，Android 两种格式均恢复 237%。iPadOS 的书库与布局测试 72 项通过，另有 1 项可选 KindleGen 样本缺失而跳过。 [iPhone PDF 重开前](native/ios/验收/2026-12-05/iPhone/pdf-shelf-panned.png)／[重开后](native/ios/验收/2026-12-05/iPhone/pdf-shelf-reopened.png)，[iPad AZW4 重开前](native/ios/验收/2026-12-05/iPad/azw4-shelf-panned.png)／[重开后](native/ios/验收/2026-12-05/iPad/azw4-shelf-reopened.png)，[Android PDF 重开前](native/android/验收/2026-12-05/手机/pdf-shelf-before.png)／[重开后](native/android/验收/2026-12-05/手机/pdf-shelf-after.png)。

**RD-02a Android 书库固定版 EPUB 重开。** 退出阅读器或进入后台时，将倍率和原稿位置按书目及原文锚点写入书库。从下载预览新入库可一并保存原稿视口。Android 14 模拟器从旧版书库数据库升级后，在单页模式以 237% 放大并斜向平移，返回书库、结束进程后从书库重开，确认倍率和画面位置恢复。630×855 阅读区取样仅有 114 个 RGBA 通道值变化。 Android 8.0 专项及通用回归通过，涵盖书库重开、预览转入书库和数据库升级。 [重开前](native/android/验收/2026-12-05/手机/fixed-epub-shelf-before.png)／[重开后](native/android/验收/2026-12-05/手机/fixed-epub-shelf-after.png)。

**RD-02a iOS/iPadOS 书库固定版 EPUB 重开。** 正式书目将视口与原文锚点一起保存，包含倍率、归一化原稿中心和连续滚动比例。从下载预览新入库时可带入同一记录。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器均在单页模式放大、平移，退出到书库并结束进程，重新启动并打开同一书目。两端恢复原倍率，阅读区中央取样均无显著像素变化。iPhone 连续滚动另验证先把书页纵向滚动再放大和平移，重开后原稿标记的像素边界一致，中央取样的显著像素变化为 0.29%。iPad Pro 模拟器完成书库导入和重新加载的检查点测试。 [iPhone 重开前](native/ios/验收/2026-12-05/iPhone/fixed-epub-shelf-panned.png)／[重开后](native/ios/验收/2026-12-05/iPhone/fixed-epub-shelf-reopened.png)，[iPad 重开前](native/ios/验收/2026-12-05/iPad/fixed-epub-shelf-panned.png)／[重开后](native/ios/验收/2026-12-05/iPad/fixed-epub-shelf-reopened.png)，[iPhone 连续滚动重开前](native/ios/验收/2026-12-05/iPhone/fixed-epub-continuous-shelf-panned.png)／[重开后](native/ios/验收/2026-12-05/iPhone/fixed-epub-continuous-shelf-reopened.png)。

**FMT-02c.3／RD-02a iOS/iPadOS 固定版 EPUB 连续滚动返回。** 连续滚动共用按页记录纵向进度的机制，跳转历史同时保留页内放大倍率和原稿中心。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器均先纵向滚动第 1 页，再放大、平移并点按原稿链接跳往第 2 页。在目标页改倍率后返回第 1 页，核对原倍率、标记位置及阅读区中央像素。两端跳转前后取样均无显著像素变化，各通过 37 项阅读布局 XCTest。 [iPhone 跳转前](native/ios/验收/2026-12-05/iPhone/fixed-epub-continuous-link-panned.png)／[返回后](native/ios/验收/2026-12-05/iPhone/fixed-epub-continuous-link-restored.png)，[iPad 跳转前](native/ios/验收/2026-12-05/iPad/fixed-epub-continuous-link-panned.png)／[返回后](native/ios/验收/2026-12-05/iPad/fixed-epub-continuous-link-panned.png)。

**RD-03b iOS/iPadOS 原稿页无障碍平移。** 单页 PDF、AZW4、漫画页和固定版 EPUB 在放大后通过 UIKit 的无障碍滚动操作移动视口，并以中英日文报告横向或纵向位置。单页 PDF 和 AZW4 的平移限制在当前原稿页。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器 XCTest 核对四向位移、PDF 和 AZW4 页码、倍率保持和漫画页边界。iPhone 阅读布局 36 项通过。iPad 并行首次运行时大文档缩略图超时，串行复跑 36 项全部通过。实体设备 VoiceOver 手势仍待验收。

**FMT-03a／RD-03b iOS/iPadOS 适合页宽。** PDF、AZW4 内嵌 PDF 和固定版 EPUB 的缩放面板新增「适合页宽」，点「应用」后按当前页或双页区域的可用宽度放大，沿用 300% 上限。iPhone 和 iPad 18.1 模拟器各通过 34 项阅读布局测试，验证 PDF 原稿缩放后的宽度与视口一致，应用倍率和恢复 100% 均保留第 2 页。固定版 EPUB 测试核对了双页分栏宽度与连续滚动的适宽基准。iPhone 16 Pro 和 iPad Pro 11 英寸的独立英语 XCUITest 构建分别实际打开双页 PDF 和固定版 EPUB，在第 2 页点「适合页宽」并应用，再恢复 100%，核对原稿页与页脚比例。iPhone 16 Pro、iPad Pro 11 英寸以及临时调试签名的 Android 14 Release 另以同一双页 AZW4 验证第 2 页适宽、恢复 100% 和页码保持。iOS 26.4 的 iPhone 17 Pro 也通过 PDF、固定版 EPUB 和 AZW4 三项适宽界面测试。实体设备仍待专项验收。

**FMT-03a／RD-03b Android 适合页宽。** 固定版原稿的缩放面板新增「适合页宽」。它以当前原稿页的可用宽度计算倍率，在现有 50%–300% 范围内更新滑杆，点「应用」后生效。Android 8.0 和 15 仪器用例验证位图和固定版 EPUB 视图的横向缩放与倍率上限。 Android 14 模拟器通过原生界面验证 PDF 和固定版 EPUB 在第 2 页应用 218%，再恢复适合页面 100%，两次操作均保持第 2 页。真机测试仍待完成。

**RD-03a iPad 阅读目录。** 原生宽屏阅读器可打开固定目录、跳章、返回原位和关闭目录。正文以目录打开后的剩余宽度决定单／双页，窄屏沿用目录面板。iPad 模拟器使用 Harbor Notes EPUB 实测打开目录、跳到第 2 章并保留目录、返回第 1 章，以及关闭目录恢复双页；iPhone/iPad 各通过 25 项 XCTest，含宽度阈值和布局切换。iPadOS 18.1 另与 Safari 建立系统分屏，固定目录暂时收起，单页仍在第 2 章。窄窗以目录面板跳到第 1 章，再返回第 2 章。退出分屏时固定目录恢复并选中第 2 章，关闭目录后恢复双页。书库保存的 EPUB 原文锚点为第 2 章起点。窄窗目录随后移除与章节重复的逐页列表，iPhone 界面测试核对每章只出现一次，页码入口仍可打开。真机待验收。

**SYS-01 iPad 多任务资格。** iPad 构建声明四种界面方向。iPadOS 18.1 模拟器重新安装后可见系统多任务按钮，横屏保留第 2 章及固定目录。iPad 阅读布局 XCTest 通过，覆盖目录打开后的剩余宽度和原文锚点。iPad Pro 11 英寸（M4）18.1 模拟器使用系统「分屏浏览」与日历并排。Harbor Notes EPUB 从全屏停靠目录进入第 2 章，分屏收窄后页脚仍为 2／2，窄窗目录改用底部面板并勾选当前章。通过面板跳到第 1 章，再点「返回原位」回到第 2 章。用系统菜单恢复全屏，原停靠目录、当前章勾选和正文同时恢复，书库保存的原文位置为第 2 章起点。测试以独立标识安装，验收后移除。iPad 真机待验收。

**SYS-01 iPadOS 26 窗口阅读。** iPad Pro 11 英寸（M5）26.4 模拟器用系统缩放手柄将 EPUB 阅读窗口收窄至 375 pt，原第 2 章继续显示，停靠目录切换为可打开的底部面板。测试在窄窗跳到第 1 章、返回原位，再点顶部「返回」回到书库。原版截图中系统窗口按钮遮挡「返回」，修复后阅读栏与停靠目录标题栏跟随 UIKit 窗口边距指南预留空间。iPadOS 18.1 书库和布局回归通过 85 项、跳过 1 项。26.4 模拟器另由 834 pt 全屏收窄至 375 pt，再点系统绿色窗口按钮恢复到 834 pt。停靠目录重新出现，第 2 章仍被选中，页脚和书库保存的原文位置均维持在第 2 章。真机待验收。[窄窗阅读截图](native/ios/验收/2026-12-06/iPad/windowed-reader-header.png) · [恢复全屏截图](native/ios/验收/2026-12-06/iPad/windowed-reader-restored.png)

**RD-03a Android 阅读目录。** 可用宽度达到 720 dp 时，目录在正文旁固定显示，当前章随原文位置更新。剩余宽度决定单页或双页，手机沿用目录弹窗。Android 15 模拟器以 800 dp 平板尺寸验证打开目录后由双页切为单页、跳到第 2 章并保留目录、返回第 1 章及关闭目录恢复双页。Android 14 书库回归通过，覆盖窄屏目录阈值和宽屏剩余宽度规则。Android 15 另以模拟器宽度从 800 dp 缩到 550 dp 再恢复，验证窄屏目录弹窗、宽屏目录恢复、第 2 章续读及返回第 1 章。另在 Android 15 平板模拟器中用系统分屏并排运行 SeaReader 和设置。实测 960 dp 整窗切为约 475 dp 窄窗时仍在第 2 章，可用目录弹窗。退出分屏恢复目录侧栏，点「返回原位」回到第 1 章。分屏以系统窗口边界和原生界面状态核对，真机仍待验收。

**RD-02 移动端固定版缩略图导航。** PDF、AZW4 和 CBZ 从阅读进度进入原生缩略图网格，标记当前页，按需生成预览并限制缓存。选页沿用阅读跳转历史，可返回原位。iPhone/iPad 各 31 项 XCTest 通过，覆盖三种格式的多页预览及非法页码。Android API 34 实测 PDF／CBZ 缩略图跳转与返回原位，并检查 CBZ 网格中的实际画面像素。iPhone 与 iPad 模拟器另从阅读进度打开 PDF、CBZ、AZW4 缩略图，核对第 1 页选中态、点第 2 页和返回第 1 页。大册真机滚动待验收。

**VIS-01a／SYS-01 iPadOS 26.4 最大辅助字号窄窗。** iPad Pro 11 英寸（M5）模拟器从首页点按续读卡打开 PDF。修复前点按卡片中央留白没有反应，修复后整个卡片矩形响应点按。用修复后的隔离构建从第 2 页开始，经系统手柄将阅读窗由 834 pt 缩至 375 pt，返回、阅读工具与阅读进度的触控区域均达到 44 pt 且互不重叠。实测打开并关闭查找与排版，再拖回 834 pt，页码保持第 2 页，最后点返回回到首页。1 项原生界面测试通过。通用 iOS Release 构建已更新未签名候选包。真机待验收。[最大字号窄窗](native/ios/验收/2026-12-06/iPad/largest-type-window-narrow.png) · [恢复全宽](native/ios/验收/2026-12-06/iPad/largest-type-window-restored.png)

**VIS-02b／RD-02 移动端阅读进度。** 原生阅读器底部合并页码（双页显示范围）和可用章节，辅助功能描述保留完整页码与章节。进入进度面板可输入页码或选择章节，无可用章节时保留页码入口。iPhone 和 iPad 模拟器分别通过 24 项 XCTest；Android API 34 回归及界面实测覆盖章节显示、取消保留原页、按章节跳转、输入页码和返回原位。移动端真机读屏待验收。

<a id="apple-compact-reader-footer"></a>

**VIS-02b／RD-02 iPhone SE 大字号阅读页脚（2026-12-11）。** 在 iPhone SE 第三代 iOS 26.4（23E244、375 × 667 pt）隔离模拟器，以同一英文 EPUB `Harbor Reading Log`（SHA-256 `35619a367e55d71a8a74f36b0eb44a06380e3822491955003ed279c9919d67ba`）复现最大辅助字号下页脚只显示 `Original 12...`。修订让紧凑窗口的辅助字号页脚最多换三行。Release 可执行文件 `cbe3e128c1ca1e4df69a473f4bac222225bb556df9fc76d402bfe3bd7dd3e0e4` 实测最大字号和标准字号 **2／2** 通过。工具栏展开与收起的截图均读回完整原书页码 `Original 12` 和章节 `Chapter 1: Low Tide`，标准字号为单行。十二个阅读操作目标均有唯一辅助功能名称且触控区域至少 44 × 44 pt。下一页再返回、从目录选回原章及工具栏显隐均核对阅读位置。XCTest 自动审计仍报告可能裁切及字体缩放提示，正文支持阅读器内字号，数字页码设有字号上限。实体 VoiceOver 待验收。本轮模拟器、样书与临时报告已清理。

**VIS-02b 移动端双页书脊。** iOS/iPadOS 与 Android 在宽屏双页正文中央绘制轻量阴影，单页、连续模式和固定版原稿保持各自布局。书脊不占用排版宽度和辅助焦点。Android 宽屏模拟器用屏幕像素确认工具显隐前后均有书脊且页码保持，另验证翻到下一跨页、缩回手机宽度以及重启续读。iPhone/iPad 原有 23 项回归均通过。对照 iPad Pro 11 英寸的暖纸、清透、夜读和跟随系统浅色原生截图（1668 × 2420），工具显隐引起的像素变化仅位于工具栏所在的第 2126–2233 行（从 0 计），正文、书脊和页脚逐像素一致。沿四个正文高度取样，中央阴影向左右两侧减弱。实体设备待验收。

**VIS-01a／VIS-02a Android 对比度切换。** Android 15 模拟器在应用保持前台时切换标准和增强对比度，暖纸、清透和夜读三套主题的首页阅读目标均随系统变化。Android 14 模拟器在暖纸 TXT 的单页中滚动后切换对比度，系统重建窗口，页码和可见段落恢复。增强对比度期间取消阅读调暗，恢复标准对比度后回到原先的 80% 亮度。

**RD-02 Android 单页续读。** 保存单页或双页中当前页的原文锚点，以及与排版宽度和字体绑定的滚动偏移。Android 14 模拟器用单页 TXT 切换系统对比度再恢复，并结束进程后重开，两次标准对比度下采样的正文区域均与起始画面逐像素一致。将窗口从 720 缩至 600 像素，截图核对正文重新换行并恢复原文行。Android 8.0 回归验证新旧存档兼容，以及宽度、字体匹配时才复用像素偏移。

**RD-02 iOS/iPadOS 单页续读。** 普通横排正文保存页内可见原文锚点，关闭、后台结束后重开可恢复该段。 iPhone 16 Pro 和 iPad Pro 11 英寸模拟器在单页 TXT 手动滚动，后台结束应用后重开，核对页码及恢复前后的正文截图。iPhone SE 模拟器通过 42 项布局回归。 同一排版宽度与字体下也保留实际页内偏移，换排版时按原文锚点恢复。二次冷启动复验中，iPhone 16 Pro 采样的正文区域逐像素一致，iPad 前后首个完整可见行一致。

**VIS-02a 移动端阅读纸色。** iOS/iPadOS 与 Android 的原生「排版」提供跟随书库、暖纸、清透、护眼和夜读，手选纸色独立保存。固定版页面继续显示原稿。iPhone 与 iPad 模拟器各通过 23 项 XCTest，新增用例覆盖跟随及显式纸色覆盖。Android API 34 原生构建和 Instrumentation 通过；界面像素验证从清透切换护眼时仍在第 2 页，切换书库至夜读并重启后保留护眼，重新跟随书库后阅读纸色切为夜读。真机及固定版的逐图对照待验收。

**LIB-02 iOS/iPadOS 系列。** SwiftUI 书库的「系列」入口可搜索系列名、书名或作者，点入后按卷次显示。复用桌面端 EPUB 3 与 Calibre 系列解析，旧书库后台补录系列字段。iPhone 16 Pro 和 iPad Pro 11 英寸模拟器各通过 22 项测试。系列专项覆盖第 1／2／10 卷顺序、同名异作者、独立作品及旧书库补录后重新载入。真机交互待验收。

**VIS-02a iOS/iPadOS 书库外观与阅读纸色冷启动。** iPhone 17 Pro（iOS 26.4）与 iPad Pro 11 英寸（iPadOS 18.1）用隔离应用副本从首页续读同一 Harbor Notes EPUB。书库清透时跟随得到清透纸色，手选护眼后返回书库并切成夜读。终止应用再启动，首页续读仍在第 2 页，排版选项仍为护眼。改回跟随书库后纸色切成夜读，仍在第 2 页。两台模拟器各通过 1 项界面测试，正文空白边缘采样分别为清透 `#EBF2F7`、重启前后护眼 `#EDDEBF`、回到跟随后夜读 `#19211F`。实体设备待验收。[iPhone 冷启动护眼](native/ios/验收/2026-12-06/iPhone/paper-sepia-cold.png) · [iPad 冷启动护眼](native/ios/验收/2026-12-06/iPad/paper-sepia-cold.png) [iPhone 清透](native/ios/验收/2026-12-06/iPhone/paper-cool-follow.png) · [iPhone 夜读](native/ios/验收/2026-12-06/iPhone/paper-dark-follow.png) · [iPad 清透](native/ios/验收/2026-12-06/iPad/paper-cool-follow.png) · [iPad 夜读](native/ios/验收/2026-12-06/iPad/paper-dark-follow.png)

**VIS-02a iOS/iPadOS 阅读中切换系统外观。** 书库和阅读纸色均设为跟随时，已打开的阅读器和下载预览保留系统主题选择，由阅读器按实际明暗解析纸色。iPhone SE（第三代）与 iPad Pro 11 英寸的 18.1 模拟器从第 2 章打开 Harbor Notes EPUB，保持阅读器前台，切换浅色、深色、浅色。截图确认纸色从暖纸到夜读再返回，正文识别始终为第 2 章。手选护眼后再切换系统明暗，纸色一致，保存的原文位置仍在第 2 章。iPhone 16 Pro 与 iPad 阅读布局套件各 42 项通过。下载预览另在 iPhone SE 和 iPad Pro 11 英寸的 18.1 模拟器用隔离的 Release 构建验证。从已下载队列和持久化预览位置恢复同一 EPUB 的第 2 章，保持阅读器前台切换浅色→深色→浅色，截图确认暖纸→夜读→暖纸。冷启动后预览仍在第 2 章，队列任务保持已下载，书库没有新增条目。真机仍待验收。

**VIS-02a iOS/iPadOS 固定版 EPUB 原稿颜色。** iPhone 17 Pro（iOS 26.4）与 iPad Pro 11 英寸（iPadOS 18.1）用隔离应用副本从首页打开带原书样式表的固定版 EPUB 第 2 页。依次验证跟随清透书库、手选护眼、切换书库夜读后冷启动续读、重新跟随夜读书库。各步通过原生界面核对页码及第 2 页的原文标记。八张截图逐图核对，阅读区外围响应纸色，原稿背景 `#EEE7D8` 和原书色块 `#A33754` 均保持，色块在每台设备的像素数量也一致。两台模拟器各通过 1 项界面测试，真机仍待验收。[iPhone 护眼重开](native/ios/验收/2026-12-06/iPhone/fixed-paper-sepia-cold.png) · [iPhone 跟随夜读](native/ios/验收/2026-12-06/iPhone/fixed-paper-dark-follow.png) · [iPad 护眼重开](native/ios/验收/2026-12-06/iPad/fixed-paper-sepia-cold.png) · [iPad 跟随夜读](native/ios/验收/2026-12-06/iPad/fixed-paper-dark-follow.png) [iPhone 固定版清透](native/ios/验收/2026-12-06/iPhone/fixed-paper-cool-follow.png) · [iPad 固定版清透](native/ios/验收/2026-12-06/iPad/fixed-paper-cool-follow.png)

**VIS-02a Android 阅读中切换系统外观。** Android 15 手机模拟器打开 Harbor Notes 的流式与固定版 EPUB，第 2 页保持前台时切换系统浅色→深色→浅色。流式正文背景像素从暖纸变为夜读后复原，手选护眼时系统切换前后纸色一致。固定版正文在两种跟随设置及手选护眼下均保留 EPUB 样式表指定的原稿背景，阅读器界面仍响应配色。两种文档均通过原生界面树核对切换前后的页码和第 2 章正文。真机待验收。

**LIB-02 Android 系列。** 原生书架提供「系列」入口，按需从本机 EPUB 读取 EPUB 3 或 Calibre 系列字段。可按系列名、书名或作者搜索，进入系列后保留卷次顺序。API 34 模拟器自动化覆盖重新打开旧书库、第 1／2／10 卷、同名异作者和独立作品。界面实测从书架选择系列、查看卷次、进入阅读及返回原系列，再用系统返回回到系列列表。真机待验收。

**LIB-02b 自定义书架批量整理。** iPhone、iPad 和 Android 的「管理书架」提供成员编辑，显示当前归属，可在一次保存中加入或移出多本书。两端均可按书名或作者筛选候选书，切换筛选词会保留之前的勾选。iPhone、iPad 和 Android 14 模拟器验证无匹配提示、按书名与作者切换筛选、跨筛选勾选和冷启动后恢复成员。iPhone 和 iPad 另验证筛选键盘仍打开时可直接保存。iOS/iPadOS 18.1 与 Android 14 模拟器使用三本书验证退出编辑时放弃草稿、一次移出一本并加入两本、冷启动后恢复成员，三本书仍保留在书库。Android 8.0（含系统 WebView 的镜像）和 15 通过原生仪器回归，Release lint 通过。真机待验收。

**LIB-02 iOS/iPadOS 浏览恢复。** 场景保存书架筛选、搜索词、首页与书库各自的可见书籍及当前正式入库书。重建时通过书籍 ID 恢复阅读，原文锚点沿用书库记录；已删书架回到全部书籍，原书缺失时回到书库。XCTest 验证命名书架筛选值往返、缺失回退和打开最近阅读导致重新排序时使用相邻书籍作为返回锚点。iPad 模拟器界面实测将 EPUB 加入书库、打开、终止进程后恢复同一本书并返回书库。启用「启动时继续上次阅读」后，从书库打开的最近一本书还保存来源筛选、搜索、系列和返回锚点，供场景状态丢失后的冷启动续读使用。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器各用 50 本样本，在搜索结果中滚动后打开一本 TXT，翻页、进入后台、结束进程并重新启动。两端均恢复同一本书和相同页码，关闭阅读器后立即可点到原书，并核对搜索词仍在。iPad 书库回归 36 项通过，1 项因缺少真实 KindleGen 夹具跳过。通用设备 Release 构建通过，真机待专项验收。

**LIB-02 Android 冷启动续读返回书库。** 启用「启动时继续上次阅读」后，应用按最近书目保存书库搜索、筛选、系列及可见书卡和偏移。冷启动只恢复与续读书籍匹配的来源记录，从阅读器返回时恢复对应书架位置。Android 15 手机模拟器从 30 本合成 PDF 的搜索结果滚动打开一本，翻到第 2 页，强制停止后从系统主入口重开，核对仍在同一本书第 2 页。系统返回后原书卡立即可见，重新打开搜索确认原搜索词保留。Android 8.0 与 15 原生仪器回归通过，Release APK、AAB 和 lint 通过。真机待验收。

**LIB-02／SYS-01b 续读时原书缺失。** 启用启动续读并让最近一本书缺少原文件，iPhone SE、iPad Pro 11 英寸和 Android 15 模拟器冷启动均跳过该书，打开下一本可读书的第 2 页。iPhone 和 iPad 在两本原文件均缺失时启动回到首页，两个书目及页码仍在索引中。Android 修复了配置重建路径：在阅读中移走当前 PDF，再旋转屏幕，直接回到首页，原有书目和进度均保留。Android 8.0 和 15 仪器回归、Release APK、AAB 和 lint 通过。实体设备待验收。

**LIB-03c 首页续读跳过缺失原书。** iOS/iPadOS 和 Android 首页的续读卡片及完整在读列表只使用仍有原文件的在读书。没有可续读书时推荐仍有原文件的未读书；两者都没有时收起推荐。iPhone SE、iPad Pro 11 英寸和 Android 15 模拟器分别用缺失的最近在读、可读的较早在读和可读的未读三本样本，逐步移走文件验证「继续阅读」「开始阅读」和无推荐三种状态。原书目保留。iOS 书库回归 36 项通过，另 1 项因缺少 KindleGen 夹具跳过。Android 8.0 和 15 仪器回归、Release APK、AAB 及 lint 通过。真机待验收。

**LIB-02 书库显示。** iOS/iPadOS 和 Android 原生书库支持封面与列表切换，可按最近阅读、书名、作者或格式排序，选择保存在本机。过滤后的书籍沿用书库设置；首页仍按「今日上架」与最近活动展示。两端自动化验证四种排序。Android 模拟器界面实测切换列表、按书名排序、重启后保留设置并在收藏筛选下验证顺序。Windows v1 已可交换这两项显示偏好，按字段补缺并保留本机已有选择；两端自动化覆盖旧文件的列表别名、重复导入和导出，macOS 共用解码器读取了 Android 的显示偏好导出样本。iOS/iPadOS 可在独立编辑列表拖动排序，全部、想读、已读完、星标及各自定义书架分别保存；搜索仅筛选该顺序。Android 提供原生上移／下移控件，按书架独立保存手工顺序，搜索沿用当前书架的顺序。Android 模拟器界面实测在收藏中上移书籍、保存及重启恢复。 Android 14 模拟器逐语验证简体中文、英语和日语的书卡长按菜单。加入收藏后冷启动保留收藏状态，再移出收藏时原书仍出现在书库，数据库中的收藏状态同步更新。

**LIB-02 阅读状态。** iOS/iPadOS 和 Android 书库新增「想读」「已读完」筛选。书籍菜单可加入或移出想读；标为读完会移出想读。Windows v1 交换支持 `wantToRead`，导入合并保护已有阅读进度、已读完状态和本机明确移出的书籍。两端模拟器自动化验证导入、重导保护、导出和转为已读完；macOS 共用解码器读取 Android 的想读状态导出样本。Android 模拟器界面实测加入想读、重启后筛出同一本书，以及读完后从想读移至已读完。

**LIB-04 今日上架。** iOS/iPadOS 和 Android 首页将 24 小时内入库的新书按入库时间置前，首页和全部书籍显示「今日上架」，到期按原阅读顺序显示。普通导入和下载后加入书库共用入库时间；重复导入保留首次时间。模拟器自动化覆盖精确的 24 小时边界、未来时间、置顶退出以及实际 HTTP 下载后入库和重导。Android 模拟器用距到期约 22 秒的样本实测，停在首页即可看到标签消失、书籍回到普通排序。 iPhone 16 Pro 和 iPad Pro 11 英寸（iOS/iPadOS 18.1）另以距到期约 38 秒的样本实测。打开首页后不导航、不刷新，确认「今日上架」标签自动消失，新书从最近阅读书目前方移到其后，原书目仍可访问。 Android 14 在简中、英语、日语界面核对了全部书籍中的可见新书标签及书卡的辅助功能名称。英语首页跨过到期点后，标签同时从画面及辅助功能名称移除，书卡恢复原顺序。Android 15 模拟器启用 TalkBack 15，使用 Tab 将焦点移到英语首页新书书卡，TalkBack 的「显示语音输出」显示书名、PDF 和 Added Today。音频可懂度、其他语言及真机读屏仍待验收。

**LIB-04 前台系统时钟调整。** iOS/iPadOS 与 Android 在系统时钟变化后重新判断标签、顺序和到期计时。Android 15 模拟器保持首页在前台，将时钟向前调三分钟越过样本的 24 小时到期点，核对原书仍可见且标签消失，将时钟恢复后标签重新出现。已恢复时钟并删除测试书目。Android 8.0 与 15 原生仪器回归通过。iPhone 16 Pro 的书库套件 36 项通过，1 项可选 KindleGen 样本跳过，零失败。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器另以独立测试构建注入时钟偏移，向应用发送 UIKit 系统时间变化通知。保持首页在前台，核对跨过到期点后标签消失且书卡回到普通排序，回拨后标签和前排位置恢复。随后将时钟调到到期前约 7 秒，核对自动到期时再次移除标签且恢复普通排序。该测试覆盖应用内通知和计时路径，实体设备发送通知的场景待验收。

**LIB-03 阅读目标。** 移动端首页展示今日时长和年度已读，可调整每日分钟数与年度本数，可关闭计时或排除 PDF。时长统计在真实书籍的前台阅读中采样，预览不计入；读完由读者确认，按书籍和本地完成年份计数。两端模拟器测试覆盖跨午夜拆分、后台间隔不计、目标与时长持久化及年度计数。Android 模拟器界面另验证前台累计、切入后台停止累计、标为读完后重启仍计入本年，以及取消已读完。书架菜单提供修改完成日期、从头重读、继续读、结束和取消。新轮次从书首开始，取消恢复前一轮位置，重复标为完成不会增加轮次。iPhone/iPad 模拟器与 Android Instrumentation 验证重开、取消、完成防重复及改日期。 Android 模拟器使用 EPUB 实测从头重读、重启续读、取消后回到原页，以及完成后书架显示已重读 1 轮。年度已读按书籍计数，iOS/iPadOS 和 Android 已支持阅读目标与重读历史交换。

**RD-01 阅读布局。** iOS/iPadOS 阅读器「排版 → 阅读布局」提供自动、单页、双页和连续滚动。自动布局在可用宽度达到 760 pt 时显示双页；显式双页在低于 680 pt 时退回单页。模拟器测试核对了单双页配对、末页和窄屏选择，以及 PDFKit 切换三种布局保持原稿页、连续模式上报当前页。正文仍按原文区段保存页级位置，章内滚动像素、实际 iPad 分屏和真机手势待专项验收。 Android 提供同四种布局，自动双页阈值为 720 dp，显式双页在低于 640 dp 时退回单页。Android Instrumentation 覆盖单双页配对、末页与窄宽判断，手机模拟器用四页 TXT 验证连续滚动、切回单页保持当前位置、加宽后双页前进至第 3–4 页、收窄退回第 3 页，以及强制结束应用后续读到第 3 页。使用模拟器窗口尺寸覆盖验证宽屏，Android 真平板仍待专项验收。另用本地书源下载的两页 PDF 验证原生连续滚动至第 2 页、通过页码跳到第 1 页、返回第 2 页，以及重启后续读。 Android 分页模式支持横向滑动，滚动模式保留垂直手势。方向测试覆盖从左至右、从右至左、斜向和短距离手势。

**RD-02 跳转回退。** Android 与 iOS/iPadOS 提供「返回原位」。目录、页码列表和适用的查找结果、书签跳转记录来源；正常翻页和连续滚动不记录。Android 手机模拟器用 EPUB 验证左右滑动翻页、从目录跳到第二章和一键返回第一章。iOS/iPadOS 模拟器新增测试确认回退保留原 UTF-16 锚点。页面内滚动像素与 iOS 交互实测仍待验收。

**RD-04 正文高亮。** iOS/iPadOS 与 Android 可用原生选字菜单添加高亮，在「标注」中查看、跳转和删除。iPhone/iPad 模拟器用组合字符验证选区对齐、原文范围校验、重开重建标记及删除持久化，并检查高亮动作保留系统复制。Android 手机模拟器在 EPUB 正文实际选字、点击高亮、重启后在标注列表找到并删除。Android Instrumentation 另测同一范围去重及正文不匹配时跳过标记。iPhone 16 Pro 的英语界面及 iPad Pro 11 英寸 M4 的日语界面已补测原生触屏。两端分别长按 TXT 和横排 EPUB 选词，用本地化的系统高亮菜单保存，冷重开核对并删除，再次重开确认删除持久化。Debug 与 Release 模拟器均通过。触屏高亮已加入多语言脚本，18.1 的两台设备各通过十二份阅读样本和两项高亮测试。iPhone 16 Pro 的 iOS 26.4 Release 另通过十二份阅读样本，适配系统选字菜单的辅助功能按钮后通过 TXT 和 EPUB 的高亮专项。设备 Release 已重建并通过归档校验，真机待验收。[触屏及归档记录](native/tests/apple-touch-highlight-2026-12-06.log)

**RD-04 iOS/iPadOS 正文高亮附注。** 在标注列表打开高亮的独立笔记编辑页，可保存、修改或清空附注。搜索、系统共享、Markdown 导出和学习卡片沿用同一条高亮与附注。iPhone 和 iPad 模拟器实际编辑 TXT 高亮，重启后从标注列表及学习卡片背面读取同一附注。Windows v1 专项回归验证 TXT 和 EPUB 高亮附注导入与导出，重复导入保留已编辑的本机附注。真机待验收。

**RD-04 Android 正文高亮附注。** 可从标注详情编辑附注。搜索、学习卡片、共享和 Markdown 导出读取同一条高亮附注。Android 14 模拟器实测旧库升级、保存 TXT 高亮附注、重启保留及学习卡片翻面。仪器测试覆盖 TXT 换码、Windows v1 导入导出、跨页 EPUB 的单条附注，以及重复导入保留本机修改。真机待验收。

**FMT-03a／RD-04 iOS/iPadOS PDF 原稿高亮。** 使用 PDFKit 选区按原稿页、逐行记录高亮边界。可从「标注」定位到高亮区域并删除，高亮保存于书库记录，原 PDF 字节保持不变。未旋转页的高亮边界可通过 Windows v1 JSON 导入和导出。iPhone/iPad 模拟器各通过 62 项 XCTest，使用共用文字 PDF 样本核对选区原文、重开后的高亮像素、删除、保留原稿已有批注及交换去重。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）模拟器另在同一原稿页长按选中「Upper」，保存为淡紫色高亮，结束进程并重开后从「标注」确认引文，再滑动删除。删除后原有的两条高亮仍在，PDF 文件与测试前逐字节一致。Windows 应用往返及真机仍待验收。

**RD-02 iOS/iPadOS PDF 高亮定位。** 「标注」可定位同一原稿页上的不同高亮，使用现有缩放比例。「返回原位」恢复跳转前的 PDF 可见区域。iPhone/iPad 模拟器各通过 63 项 XCTest，使用同一页上下两处原文验证了目标区域进入视口、原区域离开视口、返回及缩放比例。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）模拟器用原生「标注」列表实际点选同一页上下两处高亮。在 300% 倍率下，截图确认视口从上方的琥珀色高亮移到下方的薄荷绿高亮，再经「返回原位」恢复上方的正文区域。两端全程保持原页和倍率。当前构建的选区持久化及同页高亮定位 XCTest 通过。真机待验收。

**FMT-03a／RD-02 iOS/iPadOS PDF 查找。** 文字 PDF 用 PDFKit 查找原稿文字，分别列出同页的多处命中和前后文。点选后定位原稿选区并临时着色；「返回原位」沿用 PDF 视口记录。同一页没有原稿文字命中时可使用已保存的 OCR 文字，结果按原稿页跳转。iPhone/iPad 模拟器均通过同页两处命中的范围、临时着色与 OCR 按页退回测试。修复后的仓库原生套件在 iPhone 16 Pro 与 iPad Pro 11 英寸的 iOS 18.1 模拟器各通过 68 项，含本地书源下载入库、失败与取消恢复、真实 KindleGen 混合书验证，无跳过。修复查找结果行重建时加载无法结束的问题。iPhone 16 Pro 与 iPad Pro 11 英寸的 iOS 18.1 模拟器通过独立 XCUITest，实际输入关键词、点选第 3 页唯一命中，并用「返回原位」分别恢复首页与首页双页视图。真机仍待验收。 iOS 书内查找支持用软键盘「搜索」收起键盘，保留即时结果。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器通过 XCUITest 在 TXT 中输入搜索词、用软键盘提交并点选命中，再用「返回原位」恢复原单页页码或原双页页码范围；iPhone 与 iPad 均复跑 PDF/OCR 结果与正文偏移测试。 iOS/iPadOS 原生查找面板在辅助字号下使用全高，PDF 和正文结果的引文可按内容换行。iPhone 16 Pro 模拟器使用最大辅助字号复验 TXT 的引文显示、点选跳转和返回原位；iPad 模拟器通过正文偏移及 PDF/OCR 结果回归。 查找面板提供独立的「关闭」按钮。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器均在最大辅助字号、单页模式下，从文字 PDF 第 1 页查找到第 2 页并返回，再重新打开并用「关闭」退出，确认仍停在第 1 页。 iOS/iPadOS 正文查找在后台执行，输入变化或关闭面板会取消旧查询，TXT 完成分页后使用完整页表。iPhone 16 Pro 模拟器用 19.5 MiB TXT 复测更换查询、命中文末并返回第 1 页。iPad 模拟器通过正文 UTF-16 定位、PDF/OCR 查找和实际 OCR 测试。

**FMT-03a／RD-02 Android PDF 查找。** 在支持系统 PDF 文本 API 的设备上，每处原稿文字命中独立列出，可跳转到原稿并临时着色。没有原稿命中的页面可回退到已保存的 OCR 文字。「返回原位」恢复查找前的页码、缩放、原稿可见区域及已有查找命中。 Android 14 模拟器先后查找第 1、2 页，转横屏及转回竖屏后均核对了第 2 页着色像素，随后「返回原位」恢复第 1 页已有命中的着色像素。Android 15 模拟器回归覆盖同页两处命中、命中坐标和扫描页 OCR 回退，并通过界面点按验证查找跳转、命中着色和返回原位。Android 14 模拟器的 S 扩展版本低于 13，回归验证了 OCR 路径。Android 15（S 扩展 13）仪器测试直接调用扩展渲染器，验证同页两个命中、坐标、跨行选字和扫描页 OCR 回退。Android 12–14 上的自动分派和真机仍待验收。 Android 14 模拟器在横屏、200% 系统字号下，用软键盘的搜索键提交文字 PDF 查询，从第 1 页点选命中到达第 2 页，再用「返回原位」回到第 1 页。 Android 原生结果列表将页码、匹配编号与引文分行显示。Android 14 模拟器以 200% 系统字号验证 PDF 和 EPUB 引文换行、点选跳转与返回原页。 Android 正文查找也在后台执行，支持取消；TXT 后台分页完成后按完整页表查找。Android 14 模拟器以 19.5 MiB 的 TXT 验证取消查询后不弹出旧结果，另验证命中末尾第 16001 页并返回第 1 页。Android 15 大 TXT 与原生应用回归通过。 Android 大字号下将批次导航放入结果列表，命中摘录可换行，底部保留关闭按钮。Android 14 竖屏模拟器以 200% 系统字号，用 600 处原稿命中验证三批往返、中间批次同时可用的导航操作，以及跳到第 4 页后返回第 1 页。Android 15 模拟器以标准字号通过相同流程。

**LIB-01 iOS/iPadOS 分享附件大小限制。** 系统分享扩展与主应用共用 512 MiB 文件复制上限。分享阶段检查文件大小和实际复制字节，拒绝超限附件并报告文件名，同批其他附件仍可暂存后导入。iPhone 和 iPad 模拟器通过混合分享批次测试，两个有效 EPUB 入库副本原样保留，超限 PDF 与读取失败附件均有独立提示。arm64 Release 分享扩展已核对简中、英语和日语超限文案。iPadOS 18.1 用独立发送应用打开系统分享面板，实际同时分享一个 EPUB 和超过 512 MiB 一字节的 PDF。扩展先显示超限提示，打开 SeaReader 后仅有效 EPUB 入库，逐字节核对原件并确认待导入目录清空。带 App Groups 签名的真机仍待验收。

**LIB-01 iOS/iPadOS 分享入库中断恢复。** 取消处理或遇到本机存储写入失败时，已发布的分享批次保留在收件箱，重开后可重试。已入库的附件按内容去重，损坏附件仍单独报告。iPhone 和 iPad 18.1 模拟器用不可写的书库索引复现失败，随后恢复索引并重开书库。核对两份有效文件逐字节保留、已入库条目没有重复、损坏文件有提示且处理完成后收件箱清空。两端各通过 33 项书库测试，包括单独补跑的真实 KindleGen 混合样本。

**LIB-01 iOS Release 系统「文件」分享与续读。** iOS 18.1 的独立文件交接模拟器使用 Release 构建及隔离 App Group。从「文件」长按 PDF，经系统分享面板点选本轮扩展，确认完成提示，打开 SeaReader 后仅有一本 Harbor Notes。核对入库 PDF 与原件逐字节相同，App Group 待导入目录已经清空。翻到第 2 页，结束应用并用启动续读冷启动，再次显示第 2 页。标准项目的通用设备 Release 构建另通过，正式 App Group 签名和实体设备仍待验收。

**SYS-01b Android 系统返回顺序。** 在 Android 8.0 和 Android 15 的手机模拟器上，从「书库」分别打开测试 PDF 和 Harbor Notes EPUB，展开阅读工具并打开目录。通过系统返回键依次关闭目录、收起工具、回到原书库、返回首页。每一步均读取原生界面树确认目标界面；Android 15 另核对关闭目录和收起工具后仍在原页。此测试覆盖旧版返回回调和 Android 13 以上系统返回回调的实际入口。Android 15 另在系统手势导航模式下，从目录跳到 EPUB 第 2 页并重新打开目录，交替从屏幕左右两侧发出四次边缘返回手势。原生界面树确认相同的退出顺序，关闭目录和收起工具后均停在第 2 页。实体设备待验收。

**LIB-01／FMT-04 iOS/iPadOS Release 分享压缩 FB2。** iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）在隔离 App Group 中用系统分享面板发送同一压缩 FB2 的两份文件，后缀分别为 `.fb2.zip` 与 `.zip`。分享结束后打开原生书库，两端各只有一本 Harbor Notes，可点开阅读。核对书目格式、SHA-256、入库文件字节及已清空的分享收件箱，各通过 1 项原生界面测试。另用 iPadOS 18.1 系统「文件」实际选取普通 `.zip`，经分享面板入库后，再分享改名的同内容 `.fb2.zip`。两轮界面测试均通过，复查书库只有一本 FB2，文件字节和 SHA-256 与原件一致，App Group 收件箱为空。iPhone 16 Pro（18.1）的系统「文件」入口也通过相同两轮，确认改名后的 `.fb2.zip` 不新增书目，保留同一文件哈希，收件箱为空。实体设备待验收。

**LIB-01 iPadOS Release 混合附件分享。** iPadOS 18.1 模拟器以独立测试应用打开系统分享面板，向 Release 分享扩展一次发送有效 PDF、改名后的相同 PDF、损坏的 PDF 和有效 EPUB。打开 SeaReader 后出现损坏文件名提示，界面和索引均只保留一本 PDF 和一本 EPUB。两份入库文件与原样本逐字节相同，隔离 App Group 收件箱处理后为空。系统界面测试 1 项通过，正式签名的实体设备待验收。

**LIB-01／SYS-01 iOS/iPadOS 文件导入大小限制。** 文件选择器、系统文件交接及分享后入库共用同一导入函数。导入复制前先核对文件大小，流式计算 SHA-256 时复核 512 MiB 上限，失败后清理暂存。空文件、无法识别的文件和缺少必需资源的 EPUB 各报告对应文件名和原因；有效文件仍能在同一批次入库。iPhone 和 iPad 18.1 通过书库测试，iPhone 17 Pro 的 iOS 26.4 模拟器通过 90 项完整原生回归，零失败、零跳过。未签名通用真机 Release 构建通过。iPhone 16 Pro 与 iPad Pro 11 英寸分别通过英语和日语界面测试，从系统文件选择器一次提交空 TXT、未知格式、资源缺失的 EPUB 及 512 MiB 加 1 字节的 PDF。逐项核对文件名及原因，验后原有书目和暂存目录检查通过。真机待验收。

**LIB-01／SYS-01 Android 文件导入错误。** 原生导入使用当前界面语言提示空文档、无法识别的格式、文本超过 64 MiB、导入超过 512 MiB，以及压缩包缺少必需资源或超限。Android 8.0 和 15 原生回归验证空文件、空白文件、未知二进制、文本超限和失败后清理暂存文件，书库原书仍可重开。Android 14（简中、英语）和 Android 15（日语）通过系统文件选择器一次选取空 TXT、伪装成 TXT 的二进制文件和缺少包内资源的 EPUB，核对三条本地化提示及书库数量。真机待验收。

**LIB-01／FMT-03 移动端加密 PDF 导入。** Android 对需要密码或使用暂不支持加密方式的 PDF，以及内容损坏的 PDF，分别显示中文提示。Android 14 从系统选择器导入需要密码的夹具，核对提示和书库无新增；仪器测试同时验证损坏 PDF、失败后的临时文件清理及仅有所有者密码的 PDF 可正常入库和渲染。iPhone 和 iPad 模拟器 XCTest 验证需要阅读密码时拒绝入库并清理临时文件，同时确认无需阅读密码的加密 PDF 可读取两页。同一份仅有所有者密码的加密样本，在 Android 14、iPhone 16 Pro 和 iPad Pro 模拟器通过界面点选命名目录，从第 1 页跳到第 2 页再返回。三端另通过原生目录回归。Android 8.0（API 26）在系统渲染器误报密码错误时，使用 PdfBox-Android 打开可读取的原稿。仪器测试验证仅设所有者密码的 PDF 可入库，保留加密原文件，读取命名目录，并在第二页渲染出正文。截断 PDF 与需要阅读密码的 PDF 分别提示，导入失败后书库和导入目录为空。Android 8.0 另从系统文件选择器导入这份加密样本，从原稿第 1 页点选命名目录到第 2 页后返回。带可用系统 WebView 的 Android 8.0 Google APIs 镜像和 Android 14 均通过完整原生仪器回归。需要输入阅读密码时沿用导入提示，真机仍待专项验收。

**RD-02 移动端 TXT 与 EPUB 跨页查找。** 短语跨同一章的两个原生分页时，按原文连续匹配，并定位短语起点所在页。结果摘要包含命中后的同章上下文。匹配和摘要都以 EPUB 章界为限。 iOS/iPadOS 的查找会读完页边界后的组合字符。同一份 TXT 和 EPUB 样本在两台模拟器均验证：带重音的查询命中原文的组合重音，普通字母查询不会误命中。跨页标记仍使用原文 UTF-16 位置。 Android 对同一 Unicode 字符的组合写法和预组字符使用同一查询语义，结果摘要及标记取自原文。API 26、34、35 界面输入预组的 Beacón 后，核对第一页高亮 Beac，第二页高亮由原文三个 UTF-16 单元组成的 「ón」中的字母组合，继续翻页和返回原位后标记清除。iPhone、iPad 与 Android 回归覆盖带表情符号的短语、UTF-16 起点、同章后文及章节边界。iPhone 和 iPad 模拟器在原生界面凭摘要区分同词的两条结果，并点选跨页命中。Android API 26、34、35 模拟器使用跨页后的完整短语定位结果行并核对翻页标记。iPhone 模拟器另从 TXT 第 2 页搜索跨页短语，点选结果到第 1 页，再返回第 2 页。

**RD-02 Android 同页多处正文查找。** 原生结果逐条显示词句、页码及匹配编号，每批 250 条，后续可用「更多结果」继续。Android 14 模拟器用单页 TXT 从两处命中中打开第二处，截图确认已滚到对应原文，数据库偏移由 0 变为 1033，「返回原位」恢复到 0。Android 8.0 和 15 仪器回归验证同页 255 条结果分批返回，偏移无重复或遗漏。

**RD-02 iOS/iPadOS 同页多处正文查找。** 原生查找逐条列出同页命中及编号，每批 250 条并可继续加载。iPhone 和 iPad 模拟器验证单页 255 条中的两批偏移无重复、无遗漏。iPhone 界面测试从单页 TXT 的两处结果中点选第二处，截图核对命中行完整可见，返回后恢复第一页起始位置。

**RD-02 移动端分批查找切换。** iOS/iPadOS 在查找导航栏固定显示可用的上一批和更多结果操作，Android 在原生结果对话框中提供对应按钮。iPhone 和 Android 14 模拟器均用 255 条 TXT 命中实测从第 1 条切到第 251 条并返回第 1 条；iPhone 另验证改关键词后不保留旧查询的翻批入口。

**FMT-03a iOS/iPadOS PDF 查找分批。** PDFKit 保留各处命中的原稿范围及页码，超过 250 条后可用导航栏切换批次。iPhone 和 iPad XCTest 用同页 255 条 PDF 原稿命中及第 2 页 OCR 验证批次连续、无重复、OCR 保持物理页定位。iPhone 界面测试从第 1 条切到第 251 条并返回第 1 条，改关键词后旧批次入口消失。

**FMT-03a Android PDF 查找分批。** Android 15 系统 PDF 接口、S Extension 13 与 PDFBox 均支持通过「更多结果」和「上一批结果」浏览各批。Android 8.0 和 15 仪器回归核对同页 255 条命中，以及次页 OCR 的页码和原稿命中范围。Android 14 模拟器通过界面从第 1 条切到第 251 条，再返回首批。

**FMT-03a Android 旧版系统 PDF 文字查找。** 系统缺少 PDF 文本查找接口时，使用现有 PdfBox-Android 提取原稿文字。水平原稿文字可在命中处着色，支持 PDF 页面旋转 90°、180° 和 270°。无法稳定映射文字区域时保留页码和引文，扫描页仍可查询已保存的 OCR。Android 14 回归覆盖大小写、同页多处命中、区域坐标和 OCR 回退。模拟器实测输入关键词、跳到第 2 页、着色并返回第 1 页。旧版系统的选字见「Android 旧版系统 PDF 选字」。

**FMT-04／RD-02 Android AZW4 原稿文字查找。** 无 DRM 固定版 AZW4 使用内嵌 PDF 的原稿文字和坐标。原稿无匹配时仍可查询已保存的 OCR。Android 14 仪器测试核对第 2 页命中范围、第 1 页 OCR 回退及关闭阅读器后临时原稿清理。界面实测输入关键词，点选结果跳到第 2 页并着色，然后返回第 1 页并正常退出。Android 15 仪器回归也通过原稿查找及 OCR 回退。Android 14 同时实测长按 AZW4 原稿选词、复制并粘贴到书内查找，普通 PDF 的复制和高亮保存界面回归通过。Android 15 仪器回归通过 AZW4 原稿选词。Android 15 的界面交互、其他 AZW4 出版物及真机仍待专项验收。

**FMT-03a／RD-02 Android PDF 原书页码。** 普通 PDF 与 AZW4 内嵌 PDF 可将原书标签与实际第几页一起显示，并从进度面板搜索原书标签。重复标签按物理页分别列出。Android 14 仪器回归验证罗马数字、带前缀页码、重复标签和普通 PDF 无自定义标签。界面实测搜索 `iv` 显示第 1、3 页，点选第 3 页，再返回第 1 页。标签展开上限为 20,000 页。AZW4 实样标签和真机待验收。 Android 14 模拟器逐语验证简体中文、英语和日语。输入 0 后表单保持打开并可直接修正为 3，从第 3 页返回第 1 页。原书页码搜索逐语验证无匹配提示、重复标签分别显示对应物理页，以及点选第 3 页并返回。EPUB 本页链接和原书页码章节名称同步接入三语资源。当前构建通过 Android 15 原生仪器回归及 Release Lint。 Android 15 标准字号再次验证重复标签 iv 的两条结果，从第 1 页跳到第 3 页并返回；Android 8.0 原生回归通过。

**FMT-03a／RD-02 iOS/iPadOS PDF 重复原书页码。** 文档有自定义页码时，保留同名标签的所有原稿页，包括标签恰好等于物理页码的记录。普通 PDF 沿用物理页码。iPhone 和 iPad 模拟器验证原书标签 `1` 同时对应第 1、2 页，进度面板分别列出两个目标，点选第 2 页后可返回第 1 页。macOS 共用文档读取代码通过冒烟回归，真机仍待验收。 PDF 结果中的物理页码使用界面语言，原书标签保留文档中的拼写。iPhone 16 Pro 与 iPad Pro 11 英寸 18.1 模拟器以英文界面和最大辅助字号验证重复标签 iv 的 Page 1、Page 3，并从第 3 页返回第 1 页。 默认字号通过同一流程。

**FMT-03a／RD-02 移动端 PDF 原书目录。** Android 用 PdfBox-Android 读取书内目录，优先用系统 PdfRenderer 渲染原稿。系统误报密码错误时，由 PdfBox-Android 渲染可读取的原稿。无可用目录时沿用页码和缩略图。Android 14 仪器及点按测试验证目录层级、从命名目标跳到第 2 页、跳回第 1 页，以及忽略外部链接条目。iPhone 与 iPad 的 PDFKit 测试用同一份 PDF 核对层级、直接和命名目标的原稿页码。 iPhone 16 Pro 使用目录面板，iPad Pro 11 英寸使用侧边目录。两台 iOS 18.1 模拟器的界面测试均从第 1 页点击命名目标跳到第 2 页，再返回第 1 页。iPad 目录还核对了当前条目随跳转更新。另将带直接目标、命名目标及外部链接的 PDF 装入无 DRM 的合成 AZW4。iPhone、iPad 和 Android 14 均通过原生目录断言和界面点选，从第 1 页跳到第 2 页再返回。带目录的真实 AZW4 出版物及真机仍待验收。加密 PDF 目录见「移动端加密 PDF 导入」。

**RD-02 Android 连续滚动的页内返回。** 流式阅读在原有页级原文锚点之外记录页内滚动比例。旋转重建时恢复当前视口和跳转历史，返回时按当前排版的页高恢复比例。Android 14 模拟器用 23 页 TXT 从第 1 页页内滚动位置横竖屏往返，再跳到第 3 页、横竖屏往返并返回原位。两次回到竖屏后，裁取的正文区域与起始位置逐像素一致。Android 8.0 和 15 原生回归及 Release lint 通过。真机仍待验收。

**RD-02 Android 横排 EPUB 目录与原书页码定位。** EPUB 3 导航和 EPUB 2 NCX 的片段保存页内原文位置，连续滚动用该位置定位到横排正文。Android 14 模拟器在第 1 页内先滚动，再分别点选原书页码 77 与目录条目，核对第 2 页第 105 段、第 4 页第 125 段出现在读区顶部，页内 UTF-16 位置分别为 150、750。两次「返回原位」均恢复第 1 页内的原文位置与滚动偏移。Android 8.0 与 15 原生回归通过，包含 EPUB 2 和 EPUB 3 原书页码及书内片段链接。真机待验收。[阅读起点](native/android/验收/2026-12-05/手机/epub-horizontal-target-before.png)／[原书页码](native/android/验收/2026-12-05/手机/epub-horizontal-target-printed.png)／[目录目标](native/android/验收/2026-12-05/手机/epub-horizontal-target-directory.png)／[返回原位](native/android/验收/2026-12-05/手机/epub-horizontal-target-returned.png)。

**RD-02／RD-04 Android 横排高亮定位。** 标注列表和学习卡片共用正文定位，在连续滚动时根据高亮的起始位置定位所在文字行。Android 14 模拟器在第 1 页下滚后，分别从 TXT 标注列表和 EPUB 学习卡片点按「前往原文」。两项均在第 4 页读区顶部显示目标高亮，分别为第 027 段与第 125 段；记录的页内 UTF-16 偏移为 302 与 750。两项「返回原位」均恢复原页内像素偏移。Android 8.0 和 15 原生回归通过。真机待验收。[TXT 跳转前](native/android/验收/2026-12-05/手机/txt-continuous-highlight-before.png)／[高亮](native/android/验收/2026-12-05/手机/txt-continuous-highlight-highlight.png)／[返回后](native/android/验收/2026-12-05/手机/txt-continuous-highlight-returned.png)，[EPUB 跳转前](native/android/验收/2026-12-05/手机/epub-continuous-highlight-before.png)／[高亮](native/android/验收/2026-12-05/手机/epub-continuous-highlight-highlight.png)／[返回后](native/android/验收/2026-12-05/手机/epub-continuous-highlight-returned.png)。

**RD-02 iOS/iPadOS 日文竖排和阿拉伯文书内查找。** iPhone 16 Pro 单页和 iPad Pro M4 双页的 26.4 Release 模拟器各从系统文件入口导入日文竖排 EPUB、阿拉伯文 TXT 和 EPUB，核对原件哈希。在原生查找框粘贴各自末句，点选结果后核对目标页正文，再返回原页并确认开篇仍可见。扩展用例在命中后转横屏，核对重排后仍见末句，在横屏返回，再转回竖屏核对原页和开篇。两端各三份样书均通过。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**RD-02 Android 日文竖排和阿拉伯文书内查找。** Android 8.0 和 15 Release 模拟器用原生查找输入框输入日文竖排 EPUB 及阿拉伯文 TXT／EPUB 各自的原文末句，点开命中并核对读区文字。点「返回原位」恢复原章内容、页码及保存的原文偏移。扩展用例在查找命中后旋转，核对末句仍可读，在新方向返回原章，再旋回初始方向检查同一页码和原文偏移。两台各通过三份样书的旋转用例及十二份共享样书回归。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

**RD-02 Android 正文搜索结果标记。** TXT 和流式 EPUB 从查找结果跳转时，用临时着色和下划线标出匹配文字。跨页命中保留每页准确范围。单页翻到同一命中的下一页时保留标记，翻离命中范围时清除。竖排 EPUB 将搜索标记与用户保存的高亮分别渲染。返回原位清除新命中，若原位置已有搜索标记则一并恢复。临时状态在本次阅读内有效。API 26、34、35 通过跨页 Unicode 片段、竖排合排与高亮并存测试，并实际打开 TXT 查找、选择命中、核对原生 TextView 分别标记第一页的 Beac 和第二页的 on，翻到第三页清除，返回原位后保持清除。Release 构建和 lint 通过。

**RD-02 Android 正文搜索标记随旋转恢复。** Android 在阅读窗口重建时恢复当前命中及返回历史中的临时匹配。Android 8.0 和 15 Release 模拟器在旋转前后核对阿拉伯文 TXT／EPUB 原生下划线范围和日文竖排 EPUB 正文中的命中标记。点「返回原位」恢复原章、页码及保存的原文偏移。两种系统各通过十二份共享样书。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

**RD-02 Android 多级搜索返回历史。** Android 15 Pixel 6 与 Android 14 Pixel Tablet Release 模拟器用日文竖排 EPUB、阿拉伯文 TXT／EPUB 各执行原文查找、旋转、跳第 1 页及旋回初始方向。第一次「返回原位」恢复末句及搜索标记，第二次恢复查找前的章节、页码和原文偏移。两种设备同轮各通过十二份共享样书。重建的 APK 与手机实测哈希一致，AAB 分包在平板校验安装，APK 通过 16 KB 对齐。[手机与归档](native/tests/mobile-release-android-runtime-2026-12-06.log) · [平板分包](native/tests/mobile-release-android-aab-2026-12-06.log)

**Android 8.0 当前 Release 回归。** 与 Android 15 手机实测 APK 哈希一致。十二份样书及日文竖排、阿拉伯文两级搜索返回均通过。通用原生仪器套件覆盖导入、格式解析、书源、标注、阅读数据交换及 OCR 等。下载首轮未到达测试服务器，同一 APK 改用固定 ADB 转发端口后复跑通过，服务端记录 EPUB 续传 HTTP 206。[最低 API 实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

**RD-02 iOS/iPadOS 正文搜索标记随旋转保留。** iPhone 16 Pro 和 iPad Pro M4 的 26.4 Release 模拟器各用日文竖排 EPUB、阿拉伯文 TXT／EPUB，在暖纸主题下取样实际正文截图。三份样书均在旋转前后检测到命中颜色，点「返回原位」后均为零。六组原文查找和旋转、四组原文数字跳页复跑通过。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**RD-02 iOS/iPadOS 多级搜索返回历史。** iPhone 16 Pro 和 iPad Pro M4 的 26.4 Release 模拟器各用日文竖排 EPUB、阿拉伯文 TXT／EPUB，查找末句后转横屏、跳第 1 页并转回竖屏。第一次返回恢复末句和命中颜色，第二次恢复原页码和开篇，命中颜色像素为零。六组通过，阿拉伯-印度数字和波斯数字跳页另复跑四组通过。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**RD-02 iOS/iPadOS 正文搜索结果标记。** TXT 和流式 EPUB 的书内查找保留匹配的章节和 UTF-16 范围。选中一条结果后，原生可选文本与竖排 WebKit 都标出已选命中，按当前页或插图后的正文块裁剪。 从书库重开无内嵌书名的 TXT 时，查找结果的章标题沿用书库保存的书名。 iPhone 与 iPad 模拟器点按重开并查找，确认结果行显示书名。单页翻到同一命中的下一页时保留标记，翻离命中范围时清除。搜索标记不写入书库。返回原位恢复上一条临时标记。iPhone 和 iPad 各通过 85 项书库及布局测试、各跳过 1 项，核对跨页 Unicode 范围、原生富文本属性、竖排与已保存高亮并存和历史记录。iPhone 16 Pro 与 iPad Pro 的 iOS 18.1 模拟器均通过 XCUITest 点按查找结果、逐页翻阅及返回原位。测试构建通过可访问性读取 UITextView 的实际下划线范围，验证两页分别标记 Beac 和 on，第三页与返回原位后均无标记。真机待验证。

**RD-02 Android 横排书内查找定位。** 查找结果保留命中词在所在页的 UTF-16 位置，连续滚动时用它定位到包含命中的一行。Android 14 模拟器从第 1 页内滚动位置查找 TXT 的第 027 段及可重排 EPUB 的第 125 段，点选后两段均出现在第 4 页读区顶部。读区记录的命中偏移分别为 302 和 750。两次「返回原位」均恢复第 1 页的原文位置及页内像素偏移。Android 8.0 与 15 原生回归通过，含横排、竖排命中与 OCR 回退。真机待验收。[TXT 命中](native/android/验收/2026-12-05/手机/txt-continuous-find-hit.png)／[跳转前](native/android/验收/2026-12-05/手机/txt-continuous-find-before.png)／[返回后](native/android/验收/2026-12-05/手机/txt-continuous-find-returned.png)，[EPUB 命中](native/android/验收/2026-12-05/手机/epub-continuous-find-hit.png)／[跳转前](native/android/验收/2026-12-05/手机/epub-continuous-find-before.png)／[返回后](native/android/验收/2026-12-05/手机/epub-continuous-find-returned.png)。

**RD-02 Android 连续滚动变宽及跳转返回。** 当前阅读位置和跳转历史保存原文 UTF-16 位置。同宽同排版时按像素恢复，宽度变化时定位到包含该位置的文本行。反复折行仍保留行内的原始位置。Android 14 用 TXT、Android 15 用带插图的可重排 EPUB 在第 1 页内滚动，竖屏转横屏后再转回竖屏，从进度面板跳到第 3 页，转横屏并点「返回原位」。保存后的 TXT 全程保持原文位置 150，读区宽度为 680 或 1144 px。EPUB 全程保持原文位置 104，读区宽度为 680 或 1240 px。Android 8.0 和 15 的原生回归及 Release lint 通过。[TXT 起始](native/android/验收/2026-12-05/手机/txt-rotation-anchor-before.png)／[返回](native/android/验收/2026-12-05/手机/txt-rotation-anchor-returned.png)，[EPUB 起始](native/android/验收/2026-12-05/手机/epub-rotation-anchor-before.png)／[返回](native/android/验收/2026-12-05/手机/epub-rotation-anchor-returned.png)。

**RD-02 iOS/iPadOS 连续滚动的页内返回未通过。** 在 iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）模拟器打开多页 TXT，从第 4 页页首向上拖动一段距离，确认阅读进度仍为第 4 页。打开阅读进度，前往第 7 页，再点「返回原位」。iPad 返回后显示第 4 页，但正文截图与原位置不一致。iPhone 从书库打开保存于第 4 页的样本时显示第 5 页，未进入后续跳转步骤。试行的页内定位改动在书中间仍无法通过截图对照，已撤回。现有 34 项 iOS 布局回归通过，此界面场景仍待修复。

**RD-02 iOS/iPadOS 连续滚动的页级定位。** 原生阅读器区分程序定位与手势滚动，打开书籍或跳转时按目标页定位，手势滚动时按正文顶部经过的页面更新进度。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）模拟器验证打开保存于第 4 页的 TXT、前往第 7 页、返回第 4 页并对照页首截图，随后手势跨页，阅读进度正常更新。iOS 布局专项 34 项通过。返回时仍定位页首，页内偏移、变宽及真机待专项验收。

**RD-02 iOS/iPadOS 连续滚动页内返回。** 原生阅读器在打开跳转面板前记录当前页和页内比例，返回时先按原文锚点识别页面，待懒加载列表定位后再恢复页内偏移。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）模拟器打开保存于第 4 页的多页 TXT，页内滚动后通过带键盘的进度面板前往第 7 页，再返回第 4 页。两端正文截图对照通过，随后手势跨页正常。iOS 布局专项 34 项通过。此结果覆盖同一视口内的 TXT，变宽、其他格式的界面验证和真机仍待专项验收。

**RD-02 iOS/iPadOS 流式 EPUB 页内返回。** iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）模拟器用带逐行标记的多页横排 EPUB 补测连续滚动。在第 4 页内滚动，通过页码输入跳至第 7 页，再返回第 4 页，正文截图与跳转前的位置对照通过，随后手势跨页仍更新页码。iPad 再在第 7 页切换横屏并转回竖屏，两次切换均保留第 7 页。恢复竖屏后点「返回原位」，正文截图仍通过对照。真机仍待专项验收。

**RD-01／RD-02 Android 平板宽屏 PDF 阅读。** Android 15 模拟器以 900×1200 dp 的平板视口运行，选择自动布局。竖屏显示双页，打开侧边目录后按剩余宽度切换单页。点选命名目录跳到第 2 页，转为横屏时恢复双页并保留当前目录条目，转回竖屏后仍定位第 2 页。「返回原位」回到第 1 页，关闭目录恢复双页。同一模拟器还通过系统概览与「设置」组成左右分屏，系统报告阅读器处在 595 dp 的多窗口模式。阅读器切为单页并保留第 2 页、当前目录条目及跳转历史。拖动系统分隔条退出分屏后重新显示双页和侧边目录，点「返回原位」回到第 1 页。平板真机仍待验收。

**RD-02 iOS/iPadOS 连续滚动按页码跳转。** 数字键盘所在的页码面板关闭后，再更新目标页和滚动位置。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器分别从书库及下载队列打开同一份编号 TXT。每次输入页码后同时检查页脚和正文中目标首段的位置。第 3、7、2 页分别显示段落 019、055、010，逐次返回第 7、3、1 页。iPhone 与 iPad 两条入口回到第 1 页后的正文取样均与跳转前相符。iPhone 17 Pro 的 iOS 26.4 模拟器复验书库 TXT，iPhone 16 Pro 另复验可重排 EPUB，同样核对第 3、7、2 页对应章节的首段及逐次返回。93 项原生回归通过，零跳过。真机待验收。[iPhone 书库第 3 页](native/ios/验收/2026-12-05/iPhone/continuous-library-jump-page-3.png)／[预览第 3 页](native/ios/验收/2026-12-05/iPhone/continuous-preview-jump-page-3.png)，[iPad 预览第 7 页](native/ios/验收/2026-12-05/iPad/continuous-preview-jump-page-7.png)，[EPUB 第 3 页](native/ios/验收/2026-12-05/iPhone/continuous-epubpage-jump-page-3.png)，[跳转前正文](native/ios/验收/2026-12-05/iPhone/continuous-library-jump-original.png)／[返回后](native/ios/验收/2026-12-05/iPhone/continuous-library-jump-original.png)。 iOS/iPadOS 的进度面板在辅助字号下纵排页码输入及前往按钮，输入非空的无效页码时显示范围。iPhone 16 Pro 和 iPad Pro 11 英寸 18.1 模拟器以最大辅助字号验证页码 0、数字键盘仍打开时修正到第 2 页、关闭键盘、返回第 1 页及取消后留在原页。 两台模拟器在默认字号通过相同流程。

**RD-02 Android 数字键盘按页码跳转。** 原生进度面板在键盘打开时保留底部操作，键盘「前往」与面板「前往」共用范围校验。Android 14 竖屏模拟器以 200% 字号和 EPUB 验证页码 0 的内联提示、修正为第 2 页后从数字键盘提交、返回第 1 页及取消。Android 15 标准字号用 PDF 通过面板按钮复测相同流程。

**RD-02 iOS/iPadOS 连续滚动的书内查找与原书页码。** 页码、查找、原书页码和目录的面板关闭后再提交跳转。横排文本查找新增命中词的 UTF-16 位置，连续滚动时按该位置滚到页内的对应文字。iPhone 16 Pro 18.1 模拟器从 TXT 第 1 页下滚后查找第 3 页中段的 025，正文顶部显示命中段，点「返回原位」恢复第 1 页页内位置。iPad Pro 11 英寸 18.1 模拟器从可重排 EPUB 选择原书页码 12，核对潮汐记录章节的正文并返回。两项返回前后正文截图取样均无显著差异。39 项阅读布局 XCTest 通过，含带组合字符的横排查找锚点校验。真机待验收。[iPhone 查找命中](native/ios/验收/2026-12-05/iPhone/continuous-find-hit.png)／[跳转前](native/ios/验收/2026-12-05/iPhone/continuous-find-before.png)／[返回后](native/ios/验收/2026-12-05/iPhone/continuous-find-returned.png)，[iPad 原书页码命中](native/ios/验收/2026-12-05/iPad/continuous-printed-hit.png)／[跳转前](native/ios/验收/2026-12-05/iPad/continuous-printed-before.png)／[返回后](native/ios/验收/2026-12-05/iPad/continuous-printed-before.png)。

**RD-02 移动端查找页码。** 原生书内查找接受关键词和设备页码。输入普通或全角数字时，存在相应设备页就提供「前往第几页」，越界时显示提示，数字正文查询仍可使用。iPhone 16 Pro、iPad Pro 11 英寸和 Android 14 模拟器用同一 PDF 验证输入 2 后能跳到第 2 页、返回第 1 页，也可把数字作为正文关键词，输入 9 时显示越界提示。Android 并行构建期间有一次模拟器响应超时，复跑通过。iPhone 42 项阅读布局回归、两端 Release 构建及 Android Release lint 通过。

**RD-02 Windows 原文数字跳页。** 原生跳页面板和书内查找共用 Unicode 十进制数字识别。Windows Server 2025 托管桌面用「٣١」及「۳۱」从第 1 页跳至阿拉伯文 TXT 第 31 页并核对实际末句。另用同样两个输入核对查找解析目标页。首轮在原有末页测试中停在第 28 页，尚未进入新增用例。同一构建复跑通过两种数字及全部十二份共享样书。[首轮日志](https://github.com/matthewdailytools/seareader/actions/runs/47795404724/job/146547791167) · [复跑日志](https://github.com/matthewdailytools/seareader/actions/runs/47795404724/job/146550440185)

**RD-02 Windows 窄窗 TXT 索引跳页。** 首次定位若未到达索引目标，等待布局队列并核对会话和索引，再以目标原文重建排版窗口。Windows Server 2025 托管原生桌面复测 `60a98f6`，阿拉伯文 TXT 在实际阅读区 248.29 × 324、322.05 × 468 和 298.57 × 432 DIP 均可往返首页与末页并显示对应原句。默认布局仍通过阿拉伯及波斯数字跳到第 31 页，十二份共享 TXT／EPUB 均通过。该轮通过日志记录的是最终页面和原文，未单独记录是否触发恢复分支。[Windows 原生回归](https://github.com/matthewdailytools/seareader/actions/runs/47820761599/job/146634360723)

**RD-02 macOS 原文数字跳页。** 原生书内查找和阅读位置面板接受 Unicode 十进制数字。arm64 Release 原生窗口打开共享阿拉伯文 TXT，用波斯数字「۱۹」在查找中选择「前往第 19 页」，再用阿拉伯-印度数字「١٩」从阅读位置面板跳到同一页，两个入口均核对实际末句，返回后恢复第 1 页和开篇。127 项原生冒烟检查通过。

**RD-02 iOS/iPadOS 原文数字跳页。** 阅读进度和书内查找接受 Unicode 十进制数字。iPhone 16 Pro 和 iPad Pro M4 的 26.4 Release 模拟器各在阿拉伯文 TXT 输入阿拉伯-印度数字，在阿拉伯文 EPUB 输入波斯数字，核对两个入口均可跳到末页，末句可见，返回可恢复原页。原文查找与旋转复跑六组通过。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**RD-02 Android 原文数字跳页。** 书内查找和阅读进度面板识别 Unicode 十进制数字，进度面板仍请求系统数字键盘。Android 8.0 和 15 Release 模拟器分别在阿拉伯文 TXT 和 EPUB 用阿拉伯-印度数字、波斯数字跳到末页，两个入口均显示实际末句，返回后显示先前章节及页码。两台各通过十二份共享样书。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

**原文数字跳页 Release 候选包。** APK 与 Android 8.0 和 15 实测文件哈希一致，APK 和 AAB 通过完整性检查，APK 通过 16 KB 对齐。Android 14 Pixel Tablet 分包安装后，十二份样书、两种原文数字的查找及进度跳页、查找后旋转返回均通过。iOS/iPadOS 未签名 ZIP 和 IPA 的 18 个应用文件逐字节一致，主应用与分享扩展均为 arm64、最低系统 18.0。真机签名安装仍待验收。[Android 平板实测](native/tests/mobile-release-android-aab-2026-12-06.log) · [Apple 归档](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**RD-02 移动端分页期间的页码面板。** 首屏可读后，页码面板和查找入口区分当前已生成页面与最终页数。Android 在后台分页完成时刷新已打开的页码面板和查找提示，并保留输入。两端的查找与页码面板共用普通及全角数字规则。Android 14 模拟器用约 53 MiB TXT 在分页结束前打开页码面板，核对同一面板更新为 43,385 页，随后跳到第 200 页并返回第 1 页。 iPhone 42 项阅读布局回归、Android 8.0 原生回归、两端 Release 构建及 Android Release lint 通过。

**RD-02 iOS/iPadOS 连续滚动变宽及跳转返回。** 横排正文在稳定滚动位置记录页内比例、读区宽度、排版与可见原文位置。旋转改变宽度时按原文位置定位，返回到相同宽度和排版时按页内比例恢复。跳转历史保留该记录。iPhone 16 Pro、iPad Pro 11 英寸（M4）的 18.1 模拟器各用 TXT 和带插图的横排 EPUB，在第 1 页内下滚，横竖屏往返，通过进度面板跳到第 3 页，保持横屏点「返回原位」。4 项界面测试通过。各项在竖屏往返及横屏跳转前后分别对照正文截图，取样区域无显著像素差异。iPad 书库和布局回归 74 项通过，1 项可选 KindleGen 样本缺失而跳过。另通过原文跳转历史专项 XCTest。[iPhone 竖屏 EPUB](native/ios/验收/2026-12-05/iPhone/epub-rotation-anchor-portrait.png)／[横屏跳转前](native/ios/验收/2026-12-05/iPhone/epub-rotation-anchor-before.png)／[返回后](native/ios/验收/2026-12-05/iPhone/epub-rotation-anchor-returned.png)，[iPad 竖屏 TXT](native/ios/验收/2026-12-05/iPad/txt-rotation-anchor-portrait.png)／[横屏跳转前](native/ios/验收/2026-12-05/iPad/txt-rotation-anchor-before.png)／[返回后](native/ios/验收/2026-12-05/iPad/txt-rotation-anchor-before.png)。

**RD-02 Android 固定页跳转视口。** 固定页阅读器按原稿归一化坐标记录视口中心和缩放倍率，回跳时还原。Android 14 回归验证重建页面和替换清晰位图时的中心点一致。Android 15 模拟器以 246% 放大、平移第 1 页，查找到第 2 页再返回，截图比对核对了原可见区域。固定页当前视口与跳转历史可随 Activity 状态保存。Android 14 另通过状态序列化回归。Android 15 在查找到第 2 页后横竖屏切换，保留页码及 246% 缩放，再返回第 1 页并用截图核对原先平移的区域。连续滚动按首个可见页的页内比例保存位置，较短的末页也可对齐到视口顶部。Android 15 模拟器在第 1 页内滚动后搜索到末页第 2 页，横竖屏切换后仍在末页，返回后用截图比对核对原滚动区域。真机仍待专项验收。

**FMT-03a Android PDF 选字与复制。** 支持系统 PDF 文本 API 时，长按原稿可选词，长按后拖动可扩大选区。选区按原稿坐标着色，可从确认窗口复制原文。Android 15 模拟器回归验证单词边界、跨行范围和扫描页无文字选区，并通过界面长按文字和点按「复制」。Android 14 模拟器回归验证无系统选区 API 时的兼容路径。Android 15 英语界面实测长按原稿选中 marker，复制后粘贴到书内查找框，并确认原稿高亮保存了相同引文。页图的辅助功能名称和缩略图页码改用现有三语资源，英语界面实测缩略图标出当前页，点选第 2 页后进度同步更新。Android 15（S 扩展 13）仪器测试直接调用扩展选区 API，验证单词边界、跨行选字和扫描页无文字选区。Android 12–14 上的自动分派和真机仍待验收。

**FMT-03a Android 旧版系统 PDF 选字。** 系统选区接口不可用时，对水平原稿文字使用字形坐标支持长按选词及拖选。Android 14 回归验证选词、跨行正反向拖选及空白区域与扫描页不产生选区。模拟器实际长按选字，复制并粘贴到书内查找，再保存原稿高亮。Android 8.0 和 14 仪器测试覆盖带 90°、180° 和 270° 页面旋转的原稿，验证查找、选词及选区与渲染文字重合。同一模拟器在三个旋转角度逐一实测长按选词、复制粘贴到书内查找及保存琥珀色原稿高亮，并核对书库中的原文引文。三个角度也通过界面长按后跨行正向及反向拖选，两个方向均返回相同的原文范围。另用页面保持正向、正文文字分别旋转 90°、180° 和 270° 的 PDF，验证查找定位、点选单词、反向拖选及选区覆盖原稿像素。Android 8.0 和 14 全套原生仪器回归通过。另用采用竖排 Type 0 字体编码的两列日文 PDF，核对按从右到左、每列从上到下查找，反向拖选跨列文本，以及四个选中字形的坐标均覆盖实际渲染像素。Android 14 另通过界面长按选中「東京」、复制并粘贴到书内查找，打开匹配页。混合横竖排、更多实际出版物及真机仍待验收。

**FMT-03a／RD-04 Android PDF 原稿高亮。** 从原生 PDF 选区保存原稿页和边界，可在「标注」中查看、跳转和删除。高亮保存在书库中，原 PDF 字节保持不变。Android 15 模拟器通过长按选字、保存、重启后恢复高亮像素、从第 2 页跳回第 1 页及删除后的像素和记录检查。Android 14 和 15 的回归覆盖书库升级、去重、保存与删除。Android 通过 Windows v1 JSON 导入与导出琥珀色 PDF 高亮，按同一原书及原稿页还原多个矩形边界。回归用 Windows 格式样本验证越界检查、再导出、重复导入去重及原书字节不变。用同一份两页 PDF 在 Android 14 模拟器与 macOS 原生书库代码之间交换实际导出文件。两端均重复导入并核对去重、页码、原文和两个矩形，Android 另核对原书字节不变。此次通过 Android Instrumentation 和 macOS 命令行测试执行。iPhone 与 iPad 模拟器也读入 Android 实际导出的样本并通过书库重开、去重和 PDFKit 坐标校验。两种设备导出的原书摘要、引文和位置相同，Android 14 回读 iPhone 导出文件后核对两个高亮区域及去重。Windows 应用往返、真实移动设备、特殊裁切或旋转页、带笔记或其他颜色的 PDF 标注仍待验收。

**RD-04 Android PDF 选区笔记。** 可在「标注」中为已保存的 PDF 高亮添加或修改笔记，同时保留原稿选区。Android 14 回归验证旧版高亮升级、笔记持久化、Windows v1 JSON 导入与导出，以及重复导入时保留本地已有笔记。Android 15 模拟器通过长按原稿、保存高亮、编辑笔记、重启后查看引文与笔记，并从第 2 页跳回第 1 页选区。Android 14 还读入了 iPhone 模拟器实际导出的带笔记文件，核对笔记、原文、两处坐标及去重。

**RD-04 iOS/iPadOS PDF 选区笔记。** 在「标注」中点原稿高亮右侧的编辑按钮即可填写笔记。标注面板使用较大的原生呈现尺寸，并隐藏空的已保存分组。旧记录缺少笔记字段时照常读取，重复导入时补齐空笔记并保留已有内容。iPhone 与 iPad 模拟器各通过 7 项选区及迁移测试，覆盖恢复、去重、原稿区域和 JSON 导出。iPhone 与 iPad 均读入 Android 实际导出的带笔记文件，核对笔记、引文和两个高亮区域，并验证重复导入保留本地编辑。Android 14 已回读 iPhone 的带笔记导出文件。iPad 模拟器通过点按编辑、输入、保存、在引文下显示笔记，并核对书库落盘。iPhone 模拟器通过独立编辑按钮输入并保存笔记，核对书库落盘，从第 2 页点选标注跳到第 1 页原稿，再用「返回原位」恢复第 2 页。Windows 应用往返及真机仍待验收。 保存失败时编辑区显示本地化提示并保留样式及笔记草稿。iPhone 和 iPad 18.1 模拟器的 XCTest 分别阻断书库索引写入，核对原标注在内存及磁盘均保留，恢复写入后重试并重开确认新笔记、样式及原稿范围。独立的 iPhone 16 Pro 和 iPad Pro 11 英寸英语 XCUITest 构建在首次保存时阻断索引写入，实测错误提示、同一表单保留笔记草稿、再次保存成功，以及重启后显示已保存的笔记。故障注入代码仅用于隔离构建。

**RD-04 iOS/iPadOS PDF 标注样式。** 选中文字后可选择琥珀色、薄荷绿、淡紫色或下划线，已保存的标注也可在编辑区调整样式。旧高亮默认显示琥珀色。iPhone 和 iPad 模拟器各通过 7 项选区及交换测试，覆盖 PDFKit 颜色和下划线、四种样式的 Windows v1 JSON 导出和回读、重复导入和笔记恢复。iPhone 和 iPad 读入 Android 实际导出的四种样式文件，逐项核对样式、笔记、引文、两个原稿区域及重复导入去重。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器通过界面测试：长按选词，在原生样式面板选择薄荷绿，在「标注」中改为下划线，重启后核对样式。两端书库均保存相同引文与原稿坐标。Windows 应用往返及真机仍待验收。

**RD-04 Android PDF 标注样式。** PDF 选区可标记为琥珀色、薄荷绿、淡紫色或下划线，可在「标注」中编辑样式及笔记。旧记录升级后默认琥珀色。Android 14 回归通过四种样式的持久化、Windows v1 JSON 导入导出及重复导入去重。Android 15 模拟器实际选择薄荷绿，重启后核对高亮像素，再改为下划线并核对渲染。Android 14 回读 iPhone 实际导出的四种样式文件，保存样式、笔记、引文和坐标，重导后每份仍只有一条标注。四种样式名称、编辑表单和保存失败提示使用三语资源。Android 15 模拟器逐语核对简体中文、英语、日语的四种样式，均可从薄荷绿改为下划线并保存笔记，原稿引文保留。Android 15 英语界面通过 SQLite 触发器拒绝单条测试标注的更新，实测保存失败提示、原标注不变，以及关闭错误提示后保留编辑中的样式和笔记。解除限制后在同一表单重试成功。当前构建通过 Android 14 原生仪器回归。Windows 应用往返及真机仍待验收。 Android 的 PDF 与正文高亮详情使用可滚动的原生面板，底部保留关闭；PDF 样式选择器可换行。Android 14 在 200% 字号下核对详情操作，修改 PDF 笔记及下划线样式，跳到第 2 页并返回第 1 页，再删除标注。Android 15 以标准字号验证 TXT 高亮笔记编辑、定位和删除。

**SYS-02 PDF 标注跨端补验。** iPhone 16 Pro 与 iPad Pro 11 英寸模拟器的数据交换套件各通过 12 项，各跳过 1 项需额外 Android TXT 样本的用例。iPhone 普通回归前后逐字节核对既有 PDF 交换缓存，显式开启保留后重新取得四种样式的导出。Android 8.0 与 15 模拟器均回读这批实际导出，核对四种样式、附注、引文和两块原稿坐标，连续导入两次后每种仍仅一条，原 PDF 字节与输入一致。临时交换文件在验收后清理。

**RD-04 Android AZW4 原稿标注。** 可从无 DRM 的 AZW4 原稿选区保存高亮、修改样式及笔记，并从「标注」回到原稿位置。Android 14 仪器回归验证薄荷绿样式和笔记重开后保留，且原书字节不变。界面实测保存琥珀色高亮、重启后恢复高亮像素、从第 2 页跳回第 1 页，再删除记录和高亮。Android 支持以 Windows v1 JSON 导入和导出 AZW4 原稿标注。iPhone 与 iPad 模拟器实际导入 Android 导出的样本并重新导出，Android 14 回读 iPhone 文件。三端核对了原稿页、多个矩形、引文、笔记、薄荷绿样式、重复导入去重及原书字节。 macOS 使用当前工作区的原生书库代码两次导入 Android 文件，再导出由 Android 14 回读。核对了相同页码、全部选区矩形、引文、笔记和样式，重复导入仅保留一条标注。Windows 应用实机往返仍待验收。Android 15 的界面、真实 AZW4 出版物及真机仍待验收。

**RD-04 扫描页 OCR。** iOS/iPadOS 阅读工具提供 Apple Vision 识别，可编辑、保存或清除当前原稿页的识别文字，书内查找会标注来自 OCR 的命中。iPhone/iPad 模拟器用纯图像 PDF 运行实际英文识别，核对第二页命中、重开、清除、空白页无结果与不存在的页报错，以及 Windows v1 交换使用从 1 开始的物理页码并保留已有本机文字。iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器另以英文界面验证原生清除确认框：取消保留已保存文字，确认从书库移除该页 OCR 记录，原 OCR 关键词无命中，PDF 原稿文字仍可找到。Android 阅读器对 PDF、CBZ 和 AZW4 原稿页提供随包 ML Kit 拉丁字母、中文和日文模型。API 34 模拟器在飞行模式且无默认网络时，从纯图像 PDF 分别识别英文与中文，另验证空页、无效页、按物理页保存与搜索、清除、重新导入及保留本机识别文字。还从 Android 阅读器界面实际识别并保存第 2 页，使用书内查找命中 OCR 文字后跳回该页。Android 另用 Windows 共用 CBZ 与 AZW4 样本实际识别、保存、重开搜索，验证页码交换和保留本机校对。iPhone 和 iPad 模拟器也用相同固定页样本验证 Vision 英文识别、重开和页码交换。Android OCR 面板的语言入口、识别结果和错误提示接入三语资源。Android 14 在无默认网络时用随包日文模型识别仅含图像的日文 PDF，保存并按物理页检索；Android 8.0 原生回归也通过。Android 15 日文界面实测选择日语、识别保存、翻到空页后仍保留选项并显示无结果提示。iPhone 和 iPad 的 Vision XCTest 实际识别日文扫描页，重开书库后按已保存文字找到目标页。Android 对日文识别结果仅在全部块及行都呈竖向时按从右到左重排。Android 15 的 `verify_vertical_japanese_ocr` 两列图像 PDF 样本验证列序，并用识别正确的「の便り」按原稿页检索。样本仍有错字；Android 14 的同一竖排样本漏列，iPhone 和 iPad 18.1 的 Vision 未识别到文字。Android 14 常规 OCR 回归及 iOS 两端横排日文专项通过。复杂竖排、Android 其他语言的 OCR 面板和真机仍待验收。 Android 14 模拟器另验证横屏、200% 系统字号下的原生 OCR 对话框。正文区域可滚动，文字可在软键盘中编辑，保存按钮保持可见，关闭后返回阅读器。 iOS/iPadOS 的 OCR 操作、保存状态及识别错误已加入简中、英语和日语资源。已检查应用构建产物中的三语资源，iPhone 和 iPad 模拟器各通过两项 OCR XCTest，覆盖扫描 PDF、CBZ 和 Kindle Print Replica。 iOS/iPadOS 将保存移到 OCR 面板顶部，编辑时可直接保存并收起键盘。iPhone 和 iPad 模拟器通过界面测试，实际识别文字 PDF 第 2 页、编辑并保存独有词，从第 1 页搜索该词得到 OCR 命中，跳到第 2 页后返回第 1 页。 两台模拟器均在独立冷启动后重新打开同一本 PDF，从第 1 页搜索同一新增词。点选 OCR 命中后，在第 2 页的识别面板核对原编辑文字仍在，关闭后返回第 1 页。 Android 14 模拟器通过对应冷启动验收。从原生 OCR 面板识别并编辑 PDF 第 2 页，保存并结束进程。重开后从第 1 页搜索仅存在于 OCR 中的新增词，点选结果跳到第 2 页，再返回第 1 页，同时核对数据库保有编辑内容。 Android 14 竖屏模拟器以 200% 系统字号验证原生 OCR 语言选择器可完整换行，底部「关闭」与「保存」完整可见，清除确认取消后可关闭面板并停留在原页。Android 识别期间可在原生面板取消。Android 15 模拟器验证取消后保留编辑框及两页已存文字，已取消的结果不会覆盖编辑框，随后可以重新识别并保存第 1 页。Android 原生 OCR 面板提供当前页清除和确认。Android 15 模拟器核对取消保留两页记录，确认仅删除第 2 页的识别文字；原 OCR 关键词无结果，PDF 第 2 页的两个原稿命中仍会列出。Android 8.0 原生回归通过。

**RD-04 翻译。** 移动端支持选区翻译和从阅读工具载入当前页正文或已保存 OCR，输入可以编辑。iOS/iPadOS 接入 Apple Translation 的语言可用性检查及系统下载提示，模拟器验收选区菜单、复制共存和输入边界。Apple 翻译模型下载、译文和断网使用需在真机验收。Android 使用 Google ML Kit，通过单独的「下载并翻译」按钮获取模型。Android 模拟器已验证未缓存时提示下载，并成功下载英语到中文所需的模型生成译文。在飞行模式且无默认网络时，Instrumentation 使用已缓存模型生成中文；原生阅读器界面也用缓存模型翻译 EPUB 正文，关闭译文后仍处在同一页。Android 15 模拟器已下载日语模型，验证英译日和日译英，并在飞行模式、无默认网络时通过同一组双向用例。 翻译面板已本地化为中文、英文和日文。Android 14 模拟器核对了英语和日语界面的语言选择及同语种提示，关闭后仍处在原阅读页。 两端的原生翻译面板在修改原文或切换翻译语言后清除已有译文和状态。Android 14 模拟器验证了简中、英语和日语界面均可清除同语种错误并返回原页，简中界面另验证生成译文后切换语言会清除译文。iPhone 和 iPad 的选区菜单与输入边界 XCTest 通过。 iOS/iPadOS 翻译面板和原生选字菜单也接入简中、英语、日语资源，包括输入上限、模型检查及下载提示。三语资源在设备构建产物中核对，iPhone 和 iPad 模拟器复跑选区菜单和输入边界通过。 iOS/iPadOS 的翻译与 OCR 面板均有可直接点按的「关闭」按钮，并在辅助字号下使用全高。iPhone 16 Pro 和 iPad Pro 11 英寸模拟器以最大辅助字号，在文字 PDF 第 2 页分别打开并关闭两个面板，核对仍停在第 2 页。 Android 原生翻译面板的语言选择器和操作文字可换行，底部固定保留「关闭」。Android 14 竖屏模拟器以 200% 系统字号验证两种翻译操作均可触发同语种提示，关闭后停留在原页；另以已下载模型完成英译中。Android 15 模拟器另验证未安装中文模型时给出下载提示，使用「下载并翻译」获取模型、显示中文译文并返回原页。

**RD-04 当前 Android Release 翻译复验。** Android 15 独立手机模拟器确认未下载中文模型时提示，首次获取日语模型后通过英日双向翻译。开启飞行模式并确认无活动默认网络，结束进程后仍通过两种方向。另经系统文件选择器导入 TXT，在原生翻译面板实际生成「灯台は海岸にあります。」并返回阅读位置。Apple 模型仍待真机验收。[Release 实测](native/tests/android-translation-release-2026-12-06.log)

**RD-04 移动端竖排 EPUB 选区翻译。** iOS/iPadOS 的竖排选区显示原生翻译按钮，Android 通过系统选区菜单打开应用翻译面板。两端按正文偏移取值。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器从含注音及组合数字的 WebKit 选区核对正文为「潮汐 12」，并验证已有高亮仍可恢复。Android 14 模拟器长按竖排 EPUB 中的 Chapter，核对翻译面板输入仅为该词，关闭后原页仍可读，未新增高亮。Android 8.0 原生回归、两端 Release 构建和 Android Release lint 通过。该专项未发起模型下载。

**RD-04 Android 竖排选字菜单三语。** Android 15 手机模拟器以当前测试签名的 Release APK，分别用简中、英语、日语界面长按竖排 EPUB 的「Chapter」。三语均使用对应语言的菜单动作，日语经系统溢出菜单进入，翻译框和保存的高亮只包含被选词。[三语 Release 实测](native/tests/android-vertical-selection-locale-2026-12-06.log)

**RD-04 移动端 PDF 选区翻译。** PDF 和使用 PDF 原稿的 AZW4 共用选区操作，已入库和临时预览均可将选中原文交给翻译面板。iPhone 16 Pro 与 iPad Pro 11 英寸模拟器的 PDFKit 测试核对第 2 页所选句子、清除选区及原始文档保持不变，iPhone 共通过 42 项阅读布局回归。Android 14 和 15 模拟器分别用旧版 PDF 文本回退和系统 PDF 文本 API 从原稿选中 marker，核对翻译面板只收到该词，关闭后同一页可继续复制到查找框并保存高亮。Android 8.0 原生回归及 Release lint 通过。本轮验证选区交接，未运行翻译模型。

**RD-04 移动端翻译当前 PDF 页。** 从阅读工具打开翻译时，PDF 和采用 PDF 原稿的 AZW4 优先载入当前页的文字层。扫描页沿用该页保存的 OCR。Android 后台读取当前页，完成时保留用户已经输入的内容。iPhone 和 iPad 模拟器测试核对 PDF 第 2 页原文、排除第 1 页及已有 OCR 干扰。Android 14 和 15 模拟器通过原生翻译面板核对第 2 页只载入本页原文，以及扫描件只载入已保存的 OCR。Android 8.0 和 15 通过原生回归，覆盖有文字、无文字和无效页索引。两端 Release 构建及 Android Release lint 通过。本轮未发起模型翻译。

**RD-04 iPhone 翻译面板原生交互（2026-12-11）。** iPhone 16 Pro（iOS 18.1，22B81）从 PDF 第 2 页打开翻译面板，原文显示「Final signal at the dock.」。英语译英语提示需选择不同的源语言和目标语言。将目标改为简体中文后，原提示清除。再次点按「翻译」显示「Apple Translation is unavailable in Simulator. Try on a device.」。关闭和重开面板均保留阅读位置 `Page 2 of 2，Original A5`，重开后仍载入同一页原文，前次反馈已清除。

本轮使用 `7742c5b8` 的 Release 模拟器构建，安装的可执行文件 SHA-256 为 `5fefdc44cd6d78de518865fcad47003084f4d92a2cc46c981ab5312184ce3857`。PDF 样书 SHA-256 为 `3eed0bbe0ea7fa5666f01d0956be6aca4ad7cc02adaaadfec9b900783df337a2`，验收前后书库副本字节一致。测试退出码为 0，隔离模拟器、主机设备日志、临时构建、样书及结果包均已清理。Apple 模型下载、实际译文和断网使用仍待真机验收。

**RD-02／RD-04 Android 连续滚动书签。** 从标注面板记录当前位置时保存可见原文行，编辑笔记沿用原书签位置。Android 14 模拟器在 TXT 和可重排 EPUB 第 1 页内下滚并添加书签，编辑笔记后各保留一条记录，原文 UTF-16 偏移分别为 150 和 133。跳至第 3 页后结束进程，从书库重开并从标注列表点「前往原文」，两种格式均恢复第 1 页同一行，再点「返回原位」回到第 3 页。Android 8.0 和 15 原生回归通过，真机待验收。[TXT 保存前](native/android/验收/2026-12-05/手机/txt-continuous-bookmark-before.png)／[冷启动定位](native/android/验收/2026-12-05/手机/txt-continuous-bookmark-bookmark.png)／[返回](native/android/验收/2026-12-05/手机/txt-continuous-bookmark-returned.png)，[EPUB 保存前](native/android/验收/2026-12-05/手机/epub-continuous-bookmark-before.png)／[冷启动定位](native/android/验收/2026-12-05/手机/epub-continuous-bookmark-bookmark.png)／[返回](native/android/验收/2026-12-05/手机/epub-continuous-bookmark-returned.png)。

**RD-02／RD-04 iOS/iPadOS 连续滚动书签。** 打开标注面板时记录可见的原文位置，新建书签使用该位置，编辑已有页笔记时保留书签位置。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器在 TXT 第 1 页内下滚后添加书签并再次保存，确认书库仍只有一个书签，原文 UTF-16 偏移分别为 150 和 219。跳到第 3 页并结束进程后，重开图书，从标注列表点书签回到第 1 页原段落，再点「返回原位」回到第 3 页。75 项书库与布局回归通过，1 项可选 KindleGen 样本本轮跳过。真机待验收。[iPhone 保存前](native/ios/验收/2026-12-05/iPhone/continuous-bookmark-before.png)／[冷启动定位](native/ios/验收/2026-12-05/iPhone/continuous-bookmark-hit.png)／[返回](native/ios/验收/2026-12-05/iPhone/continuous-bookmark-returned.png)，[iPad 保存前](native/ios/验收/2026-12-05/iPad/continuous-bookmark-before.png)／[冷启动定位](native/ios/验收/2026-12-05/iPad/continuous-bookmark-hit.png)／[返回](native/ios/验收/2026-12-05/iPad/continuous-bookmark-returned.png)。

**RD-02／RD-04 iOS/iPadOS 横排高亮定位。** 在连续滚动中，从标注列表或学习卡片选择高亮时，面板关闭后按原文位置定位到所在行。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器打开带已有高亮的 TXT，在第 1 页内下滚后，分别通过标注列表和学习卡片跳到第 3 页第 025 段。iPad 以 30 pt 字号和 14 pt 额外行距复测。两端读区顶部均显示目标高亮，点「返回原位」后正文取样与跳转前一致。书库及阅读布局 76 项 XCTest 均通过，含提供 KindleGen 样本后单独补跑的 1 项。真机待验收。[iPhone 跳转前](native/ios/验收/2026-12-05/iPhone/continuous-highlights-before.png)／[高亮](native/ios/验收/2026-12-05/iPhone/continuous-highlights-hit.png)／[返回后](native/ios/验收/2026-12-05/iPhone/continuous-highlights-returned.png)，[iPad 跳转前](native/ios/验收/2026-12-05/iPad/continuous-study-highlight-before.png)／[高亮](native/ios/验收/2026-12-05/iPad/continuous-study-highlight-hit.png)／[返回后](native/ios/验收/2026-12-05/iPad/continuous-study-highlight-before.png)。

**RD-04 移动端查找标注。** iOS/iPadOS 和 Android 在原生标注面板按摘录或笔记搜索，并可同时按全部、书签、高亮和笔记筛选。原稿选区笔记可按摘录或附注查找，整本书导出保持完整。iPhone、iPad 和 Android 14 模拟器通过英文界面实测无匹配提示、大小写不同的词、同词不同标注类型筛选、跳到结果及返回原位。Android 仪器回归和 iOS 阅读数据交换回归通过。另用 PDFKit 从 PDF 夹具提取第 2 页真实摘录区域，在 iPhone、iPad 和 Android 模拟器分别用摘录词和附注词命中同一条原稿标注，验证跳到第 2 页和返回第 1 页。三端均从系统文件选择器保存并回读 Markdown，确认原稿页码、摘录和附注完整。真机待验收。

**RD-04 移动端学习卡片。** iOS/iPadOS 和 Android 可从原生标注面板按阅读顺序复习本书的页笔记、正文高亮和原稿标注。含摘录和附注的卡片可翻面，翻到另一张时回到其首面。卡片可回到原文，并沿用阅读器返回原位。iPhone、iPad 和 Android 14 模拟器以英文界面验证页笔记、PDF 摘录及附注、前后翻卡、跳到第 2 页、返回第 1 页。iOS 阅读数据交换和 Android 仪器回归通过。另验证无个人标注的流式 EPUB 也能从该入口打开书内术语卡片。共用夹具包含 `epub:type="glossary"`、`role="doc-glossary"`、同义术语、多段释义及普通定义列表。三端均显示三张语义词表卡片，可翻看释义、跳到第 2 页并返回第 1 页。竖排和固定版词表通过解析级回归，核对术语、释义与目标页；Android 竖排夹具另核对词条和释义锚点对应原文。移动端真机待专项验收。Android 15 手机和 Android 14 平板模拟器也通过系统文件选取完成竖排右起与固定版 EPUB 的四组学习卡片实测，验证三张卡片、同义词、多段释义、双向切卡、切卡后恢复术语面，以及跳到第 2 页并返回第 1 页。平板通过原生排版菜单选择单页。 最低支持版本 Android 8.0 也通过两组。竖排样书的第二章位于设备第 3／4 页，固定版在第 2／2 页，两本均回到开篇。竖排回归按目标章和实际页码核验，Android 14、15 复跑通过。[Android 实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 模拟器以单页模式，通过系统文件入口分别导入竖排和固定版 EPUB 并核对 SHA-256。从标注面板进入学习卡片，三张术语卡片顺序、同义词条、多段释义及双向切卡均正确。切卡恢复术语面，点「前往原文」到第 2 页，点「返回原位」回第 1 页。四组界面测试全部通过。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log) Android 大字号布局将切卡、翻面、原文入口和卡片内容放在同一滚动区，底部保留关闭。Android 14 竖屏模拟器以 200% 系统字号验证翻面、双向切卡、切卡后回到首面、跳到 PDF 第 2 页并返回第 1 页，以及关闭面板后保持当前页。Android 15 模拟器以标准字号通过同样的操作。 iOS/iPadOS 使用原生 Dynamic Type 辅助字号时，前后切卡、原文定位、翻面和正文在同一纵向滚动区。iPhone 16 Pro 与 iPad Pro 11 英寸 18.1 模拟器在默认字号和最大辅助字号均通过翻面、双向切卡、恢复首面、跳到 PDF 第 2 页及返回第 1 页。

**FMT-02／RD-02 移动端 EPUB 术语表。** iOS/iPadOS 和 Android 从目录提供书内术语表，可按术语或释义查找、查看完整释义并回到书中位置。iPhone、iPad 和 Android 14 模拟器以流式 EPUB 实测目录入口、无匹配提示、按释义搜索、查看结果及跳转返回。iPad 使用停靠目录入口。Android 仪器回归和 iOS XCTest 通过。三端模拟器另用竖排右起及固定版共用夹具，通过目录进入术语表，核对无匹配提示、按释义命中、打开完整释义、跳到第 2 页并返回第 1 页。真机待验收。 iOS/iPadOS 术语表可用键盘「搜索」键收起键盘，辅助字号下将原文入口放在释义之前。iPhone 16 Pro 与 iPad Pro 11 英寸的 18.1 模拟器以最大辅助字号使用固定版 EPUB 验证按长释义检索、无匹配提示、提交后收起键盘，以及跳到第 2 页并返回第 1 页。 两台模拟器以默认字号通过相同流程，并核对原文入口仍位于释义之后。 Android 原生术语表的键盘「搜索」键收起键盘并保留筛选。Android 14 竖屏模拟器以 200% 系统字号验证从长释义筛选、无匹配提示、原文入口先于释义、详情关闭后保留筛选，以及跳到第 2 页并返回第 1 页。Android 15 标准字号通过长释义筛选及跳转返回。

**RD-04 移动端共享与导出标注。** iOS/iPadOS 和 Android 在原生标注面板接入系统共享及 Markdown 文件导出。文件包含书名、作者、位置、摘录与笔记，涵盖页笔记、正文高亮和原稿选区笔记，跳过没有笔记的书签。Android 14 模拟器实际打开系统分享面板并用文件选择器保存，核对多行摘录、原文反引号、页笔记和书签排除，仪器回归通过。iPhone 与 iPad 模拟器长按页笔记打开系统共享面板，并用「文件」保存后回读，核对书名、作者、位置、页笔记和书签排除；格式专项测试覆盖标题转义、UTF-8 和多行摘录。真机待验收。 Android 大字号下「导出本书标注」与「学习卡片」位于标注列表顶部，底部保留关闭。Android 14 竖屏模拟器以 200% 系统字号使用系统文件选择器保存并回读 Markdown，核对 PDF 第 2 页、原稿引文和笔记，另打开学习卡片核对引文，并从标注列表跳到第 2 页。 Android 15 模拟器以标准字号通过同一流程。

**RD-04 跨页标注共享。** iOS/iPadOS 的纯文本共享、Markdown 和学习卡片沿用章号及原文位置，并显示跨页页码范围。Android 三个入口共用同一条选区记录的页码范围、完整摘录和附注。iPhone、iPad 原生专项及 Android 8.0、15 原生回归验证一条跨两页的 EPUB 高亮在共享文本和 Markdown 中保留页码范围、完整摘录及附注。

**SYS-02 阅读数据交换。** iOS/iPadOS 设置新增 Windows v1 JSON 导入和导出，共用 macOS 的格式校验与定位转换器。模拟器测试用合成交换文件恢复 PDF 第 2 页、TXT UTF-16 位置和页笔记，再导出并用共用校验器重读。测试还覆盖缺少原书、坏 JSON、重复恢复、已有本机进度和笔记。当前应用可定位的进度、书签、无选区的页笔记和符合下述范围的 TXT 高亮。iOS/iPadOS 与 Android 支持 PDF、CBZ 和 AZW4 固定页的 OCR 文字交换。iOS/iPadOS 已支持每日时长与当天目标、每日和年度目标设置、计时与 PDF 开关，以及匹配书籍的读完日期交换。模拟器覆盖闰日、重复导入、保留本机已设置的目标和已记录的同日时长，并用共用 Windows v1 解码器验回导出数据。Android 同样支持阅读目标和匹配书籍的读完日期交换。API 34 Instrumentation 覆盖闰日、重复导入、重复日期拒绝、保留本机目标及修改后的读完日期，macOS 的 Windows v1 解码器接受了 Android 导出样本。两端可导入、导出已完成的重读轮次，并按轮次 ID 去重。对于带读完日期且没有本机阅读进度的书，导入可恢复进行中的轮次和支持定位的本轮进度。本机已有进度时保留本机状态。Windows v1 文件没有上一轮的阅读位置，从交换文件恢复的轮次取消后回到书首。iPhone/iPad 模拟器和 Android Instrumentation 验证了活动轮次、完成日期、重复导入与取消后再次导入。macOS 共用的 Windows v1 解码器接受包含已完成和进行中轮次的 Android 导出文件。移动端的星标可通过名为「收藏」的 Windows v1 书架交换。导入只给匹配的本机书籍加星，保留本机已有星标；iOS/iPadOS 和 Android 可在原生书库筛选、新建、重命名和删除命名书架，并从书籍菜单增删成员。Windows v1 交换按规范化名称合并同名书架，合并成员并保留空书架；缺少原书的成员不恢复，文件内 ID 不用作本地主键。iPhone 和 iPad 模拟器 XCTest 验证旧书库升级、合并与重复导入、空书架和缺书、重命名保留成员、删除书架保留原书及重新导出。Android 模拟器界面验证新建、加入 EPUB、按书架筛选、重启后重新选择书架、删除书架后原书仍在。Android Instrumentation 覆盖同名合并、保留已有成员、忽略缺书、空书架、重开、改名、移出和删除；macOS 共用解码器读取了含星标、普通和空书架的 Android 导出文件。iOS/iPadOS 可交换全部、想读、已读完和收藏书架的手工顺序，保留本机已排条目并按导入顺序补充。测试覆盖缺书、同名收藏 ID 重映射、重开、重复导入、筛选和导出后的秩次。Android 也支持交换上述书架顺序。Instrumentation 验证同名书架 ID 映射、缺书、重复合并、保留本机名次、重开恢复和删除书架清理顺序。macOS 共用解码器读取包含全部书籍和自定义书架排序的 Android 文件。其他桌面偏好仍待迁移。Android 使用同一 Windows v1 交换结构，已在 API 34 模拟器完成系统选择器保存、打开及确认合并。Instrumentation 另测 PDF 页码、带组合字符的 TXT UTF-16 锚点、缺书、重复键拒绝和保留本机进度及笔记。将 Android 测试导出的 4 本书、2 条位置和 1 条书签交给 macOS 使用的 Windows v1 解码器，解析成功。Android 新增可确认章序的 EPUB 章节起点交换。模拟器用首章跨多页的样本将第二章起点恢复为正确正文页，往返进度和书签，并核对章内非零偏移和含非线性条目的文件被计入无法定位。macOS 的实际文档解析器与交换定位器读取 Android 导出的同一 EPUB 样本，进度和书签均解析为第二章第 0 个 UTF-16 单元。iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 模拟器通过系统文件选择器导入 Android 实际导出的 Windows v1 JSON，确认合并后各自保存第二章第 27 个 UTF-16 单元的续读位置及一条章首书签。再经系统选择器导出，两个文件都通过 macOS 共用解码器校验，并核对书籍 SHA-256、章节内原文锚点及书签。Windows 实际应用往返与移动真机仍待验收。

iOS/iPadOS 和 Android 都能导入导出 Windows v1 的 TXT 琥珀色高亮。导入校验原文 UTF-16 范围和摘录，选区跨移动端分页时按页绘制并保留一条高亮和附注。iPhone、iPad 和 Android 模拟器回归验证跨两页、重复导入去重及单条导出。Android 另验证换码改变分页边界后附注仍随原选区。实际文件往返使用同一份 Windows-1252 原书，并在两端指定相同编码。Android 模拟器导出跨页高亮，iOS 模拟器两次导入保留一条及同一附注并重新导出，Android 读回并核对原两页选区与附注。两端模拟器验证了 emoji 选区、同一位置重复导入去重、摘录不一致时跳过，以及重新导出。Android 导出的高亮样本另经 macOS 共用解码器校验，并按导出的 UTF-16 起止偏移从原书提取，结果与摘录一致。

**SYS-02 iOS/iPadOS EPUB 章节起点交换。** 只有能够确认与桌面章序一致的流式 EPUB 才交换章首续读和书签。包含非线性章节、混合版式或无法解析的书脊项时，原书仍可在本机阅读，相关定位在交换时计入无法定位或省略。iPhone 16 Pro 和 iPad Pro 模拟器用普通 EPUB 和含非线性章节的 EPUB 实测导入与导出，验证普通章首位置往返、章序不明的定位跳过，以及本机记录保留。

**SYS-02 移动端 EPUB 续读位置回退。** 当 Windows v1 文件含原生 EPUB 位置及另一条可定位的章首记录时，优先采用可定位的原生位置。原生位置含不支持的章内偏移、竖排布局坐标、重复 JSON 字段或缺少章号时，可使用另一条有效章首记录，并在导入摘要中计入无法还原的位置。旧表中的普通 JSON 章首位置也可读取。iPhone、iPad 和 Android 15 回归验证优先级、回退和非线性 EPUB 的保护。iPad 与 Android 14 模拟器通过系统文件选择器导入同一份含不可定位原生位置及旧章首记录的文件。iPad 书库保存第 2 章的原文锚点，Android 从书库重开后显示第 2 章正文。macOS 共享代码的 127 项冒烟检查通过。旧版文件中缺少可移植文字锚点时，精确章内恢复仍有待完善。

**SYS-02b 移动端恢复写入失败。** iPhone 16 Pro 和 iPad Pro 11 英寸的 18.1 模拟器在导入已解析的 Windows v1 交换文件时阻断书库索引写入，核对书目、书架和手工排序均未在内存中变更，原索引字节不变，恢复索引后重开读取原状。同一计划重试后成功恢复标注、进度、书架和排序。Android 8.0 与 15 原生仪器回归在合并已开始后故意拒绝 SQLite 书架排序写入，核对前面的书目与书架变更一起回滚，移除故障后重复合并，无重复记录。

**SYS-02b 移动端确认时重新检查原书。** 预览后到确认前移走原书时，iOS/iPadOS 与 Android 在提交时重新检查本机文件，跳过该书的进度、标注、新书架成员及排序项，保留已有记录。iPhone 与 iPad 18.1、Android 8.0 与 15 的测试在解析计划后移走 PDF，验证该书原索引和标注未被改变，恢复 PDF 后验证正常合并。iOS/iPadOS 交换套件各 13 项通过，零跳过。用当前 Android 15 原生包导出的 Windows-1252 跨页 TXT 原书及 JSON 完成往返。iPhone 和 iPad 各合并两次仍只有一条高亮，重新导出后核对书籍 SHA-256、UTF-16 范围、摘录、附注和颜色完全一致。Android 15 读回 iPad 文件，仍是同一条标注，并在原有两页绘制对应分段。Android 8.0 与 15 原生仪器回归通过，Release APK、AAB 和 lint 通过。iOS/iPadOS 未签名的通用设备 Release 构建通过。

**SYS-02b 保存本机在读状态。** 移动端按 Windows 的合并原则，在已有本机打开记录、页码或原文位置时保留在读状态及原位置。旧交换文件的读完日期和活动重读不会覆盖该状态，已完成的重读历史仍可合并。iPhone 和 iPad 模拟器各通过 13 项交换测试，各跳过 1 项外部 TXT 夹具用例。Android 8.0 和 15 原生回归通过。两端均覆盖只有本机原文位置的旧记录、重复导入，以及空白书库中恢复读完日期和活动重读。

**SYS-02 移动端书名与作者交换。** 通过书籍哈希匹配原件后，移动端可导入 Windows v1 中的自定义书名和本机缺少的作者。再次交换时保留本机已保存的标题与作者，原书名、文件字节和续读位置保持原样。导出同时包含原书名和显示书名。iPhone 与 iPad 模拟器各通过 56 项书库和交换测试，各跳过 2 项外部夹具用例。Android 8.0 与 15 原生回归通过，覆盖重复导入、重开恢复、重新导出及旧版数据库迁移。真机和 Windows 应用界面往返待验收。

**LIB-01／SYS-02 系统打开沿用书库显示书名。** 用已保存自定义书名和作者的同字节 TXT 复测系统入口。Android 14 通过 Downloads 提供者的内容 URI 和系统打开动作，阅读器显示书库书名并恢复第 2 页。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）使用仅安装当前候选构建的独立模拟器，通过系统文件 URL 打开后，借助实际界面截图核对阅读器标题。三端均核对只保留一条书目、作者仍在、原件字节一致。系统文件测试与临时模拟器已清理。

**LIB-02／SYS-02 按原书名查找。** 对照 Windows，iOS/iPadOS 与 Android 的书库、系列搜索可匹配原书名、显示书名或作者，书名排序使用显示书名。Android 14 原生书库界面用两本原书名和显示书名顺序相反的 TXT，分别核对忽略大小写的原书名查询、作者查询，以及同时命中时的显示书名顺序。Android 8.0 和 15 原生回归通过，iPhone 与 iPad 各通过 56 项书库和交换测试，各跳过 2 项外部夹具用例。

**LIB-02 iOS/iPadOS 系列名称筛选。** 原生系列页的系列名沿用书名字母大小写和重音匹配规则，继续支持用成员书的书名或作者查找。iPhone 16 Pro 和 iPad Pro 11 英寸（18.1）各通过 1 项书库 XCTest，覆盖搜索 `CAFE` 匹配 `Café Stories`、按成员作者匹配、排除无关词，以及旧 EPUB 书库索引恢复和卷次 1／2／10 排序。 同型号模拟器使用独立构建各通过 1 项原生界面测试。输入 `cafe` 后显示 `Café Stories`，排除另一个系列，点入后核对三卷的屏幕顺序为 1／2／10。测试应用和临时构建已清除。

**LIB-02 iOS/iPadOS 书架成员按原书名筛选。** 书架成员编辑沿用书库、系列的书目匹配规则，同时保留对大小写和重音字符的宽容匹配。iPhone 16 Pro 和 iPad Pro 11 英寸（M4，18.1）各通过 1 项界面测试，输入 `CAFE original` 找到原书名含 `Café Original` 的改名图书，排除无关书目并完成保存。落盘后核对该书为唯一新增成员且原件哈希一致。每台另通过 14 项交换测试，各跳过 1 项外部 TXT 夹具用例。Apple 未签名发布包已更新。

**LIB-02 Android 系列名称筛选。** Android 14 原生书库使用包含第 1／2／10 卷的 EPUB 3 与 Calibre 样本。输入不带重音的 `CAFE Stories` 加样本后缀，找到 `Café Stories` 并过滤另一系列。点入后核对三卷按 1／2／10 显示，返回后恢复完整系列列表。测试书目、临时文件和应用语言设置已恢复。

**LIB-02 移动端从卷次返回系列搜索。** iOS/iPadOS 和 Android 分别保存系列列表及卷次详情的查询。iPhone 16 Pro（18.1）原生界面测试验证输入 `harbor`、打开系列后卷次可见、返回后仍过滤无关系列。iPad Pro 11 英寸（M4，18.1）从宽屏书库侧栏进入系列，筛选后打开卷次，旋转到横屏确认卷次仍可见，再返回并核对原系列筛选。Android 14 原生界面测试另外在卷次详情输入无结果的查询，返回列表后打开搜索确认恢复 `Harbor Stories`。新版 APK 与 AAB 通过完整性检查，APK 通过 16 KB 对齐检查；iOS/iPadOS 未签名候选包已更新并解包核对主程序与分享扩展，SHA-256 为 `b548cbff8a7e7fbcb565a3071e1dcc409e8b0ff2e23c4b30bf83cd9f72668d41`。

**LIB-02 Android 书架成员按原书名筛选。** 书库、系列和书架成员编辑支持忽略拉丁字母重音，保留日文清音与浊音的区别。Android 14 在原生书架成员编辑中输入 `CAFE Origin`，找到原书名为 `Café Origin` 的改名图书，排除无关书目并保存。落盘核对仅新增该成员，原件字节一致。Android 8.0 和 15 原生回归通过，覆盖分解形式的拉丁重音和日文浊音。Release APK 和 AAB 通过完整性检查，Lint 为 0 错误、105 警告。

**LIB-02／SYS-02 移动端编辑书籍信息。** 对照 macOS，iOS/iPadOS 与 Android 可从书库书籍菜单修改显示书名和作者。空白书名无法保存，作者可主动清空。改名保留原书名和原件，主动清空的作者受到本机冲突保护。Android 14 实测长按书目、打开原生对话框、改名并清空作者，核对书库立即显示新标题和原件字节。Android 8.0 与 15 原生回归通过。iPhone 与 iPad 模拟器各通过 56 项书库和交换测试，各跳过 2 项外部夹具用例，覆盖重开后保留编辑、原文件和交换冲突。真机仍待验收。

**LIB-02 iPhone／iPad 编辑书籍信息界面验收。** iPhone 16 Pro（18.1）长按书卡，iPad Pro 11 英寸（M4，18.1）点书卡操作菜单。两端 XCUITest 均通过编辑表单、清空书名后保存不可用、取消后原标题保留、改名并清空作者、重启后重新打开编辑表单。读取落盘书库核对新书名、空作者、原书名、原件 SHA-256 和已存原文位置。测试使用单独标识安装，验收后已移除。

**SYS-02 旧版移动端 TXT 位置。** 只有页码的旧 TXT 续读按当前分页导出为对应页首的 UTF-16 位置。Android 的旧页书签也使用页首位置，导入同一页首时复用原记录并保留已有笔记，导入同页其他原文位置时单独保存。Android 8.0 与 15 的原生回归验证本机第 3 页续读、旧页首笔记与同页精确位置，重复导入保持两条标注，重新导出后可还原各自位置。iPhone 与 iPad 的数据交换套件各通过 12 项，各跳过 1 项可选外部夹具，验证第 2 页页首和超出书末的旧页码。

**SYS-02 iOS/iPadOS 旧版续读页码。** PDF、CBZ 和 AZW4 只有页码的旧续读记录按原稿物理页写入 Windows v1，章序可确认的流式 EPUB 按当前分页查找对应章和原文位置。无法确认章序的 EPUB 继续计入省略。iPhone 16 Pro 与 iPad Pro 11 英寸（18.1）各通过 13 项交换回归，各跳过 1 项外部 TXT 夹具用例。覆盖 PDF 第 2 页、CBZ 和 AZW4 末页、可确认 EPUB 第二章及非线性 EPUB 的省略。

**SYS-02 同位置的书签与笔记合并。** 桌面交换文件可独立携带书签与页笔记。iOS/iPadOS 和 Android 在导入时给同一位置的空白书签补上页笔记，保留原书签身份及已有本机笔记。iPhone、iPad 的 18.1 原生交换用例以及 Android 8.0、15 的原生全套回归均通过，核对补写、原记录复用、重复导入及本地修改后再导出。

**SYS-02 EPUB 章内续读和书签。** iOS/iPadOS、Android 和 macOS 在可确认章序的流式 EPUB 中，可把最多 96 个 UTF-16 单元的原文写入 v1 EPUB 位置的 `context` 字段。导出和恢复均要求原文在指定章节内唯一匹配，书籍仍按原文件哈希匹配。原生章节位置中保留章首偏移，供只理解旧位置字段的读取器使用。没有唯一匹配时可尝试同一文件中的独立备用记录。iPhone、iPad 与 Android 15 回归覆盖章内位置往返及不匹配保护。Android 15 实际导出第 2 章的原文锚点，iPad 通过系统文件选择器导入后保存该章第 27 个 UTF-16 单元，macOS 也核对同一句的原文偏移并按原样重新导出。Windows 横排流式 EPUB 的续读和书签已接入该字段，保留原有 Windows 数字坐标。Windows 只有在指定章节找到唯一原句时才采用原文定位。iPhone、iPad 各 13 项交换测试及 Android 15 原生回归验证了带 Windows 数字坐标的原文锚点。C# 定位器也从 Android 实际导出的文件读取原句，并在原 EPUB 的第二章匹配到原文，另外验证了重复文本和无效锚点。Windows WPF 工程在 macOS 上交叉编译通过，零警告、零错误。完整 EPUB 解析器运行依赖 WindowsBase，Windows 界面往返及移动真机待验收。

**SYS-02 Android EPUB 旧页书签合并。** 对章序可确认的流式 EPUB，原有页书签与精确定位到同一页首的导入条目合并为一条，并保留本机笔记。当前页的其他原文位置单独保存。Android 8.0 和 15 回归使用章首、含页首原文的等价定位和同页后段定位，连续导入两次后仅保留两条书签，重新导出并解析后锚点和笔记一致。Release APK 和 AAB 构建与归档校验通过，Lint 为 0 错误、105 警告。

**SYS-02 导入 Windows v1 EPUB 高亮。** iOS/iPadOS 与 Android 可从 Windows v1 文件导入 EPUB 琥珀色高亮，并保留附注。正文必须在可确认章序的流式 EPUB 指定章节中唯一匹配。跨设备页的摘录在 Android 按页绘制，以单条高亮定位和删除；iOS/iPadOS 保存完整摘录并在各页绘制交集。合成 Windows 竖排选区样本覆盖跨设备页的唯一摘录、重复摘录、错误章节，以及重复导入后重开。Android API 34 Instrumentation 通过，iPhone/iPad 模拟器各通过 61 项 XCTest，macOS 共用文档解析与交换回归通过 127 项冒烟检查。章内续读位置交换和 Windows 实际应用往返仍待完成或验收。 iOS/iPadOS 与 Android 也拒绝负起点和倒序范围，即使摘录在指定章内唯一也计入无法定位。同一批次的有效高亮仍可导入，错误附注不会写入。iPhone、iPad 及 Android 8.0、15 原生测试通过，Android 15 另读回 macOS 实际导出的 EPUB 高亮。

**SYS-02 导出 Windows v1 EPUB 高亮。** iOS/iPadOS 和 Android 将章序一致、摘录能在原章唯一定位的流式 EPUB 琥珀色高亮导出为同一条章号、UTF-16 起止区间及原文摘录。跨设备页的高亮仍导出为一条。iPhone、iPad 和 Android 14 模拟器均用单页及跨页高亮完成导出和重新导入。iOS 测试另以 macOS 共用位置转换器从导出记录定位原文。另将 Android 14 模拟器实际导出的三条高亮文件导入 macOS 书库，核对各条原文、重复导入去重和原位置重新导出，再把 macOS 文件导回 Android，确认三条标注及跨页分段一致。macOS 本轮通过 130 项冒烟检查，Android 仪器回归通过。Windows 原生应用中的跳转及横排、竖排标注显示仍待验证。

**RD-04 Android 跨页高亮管理。** 新导入的跨页 EPUB 高亮在「标注」中显示一条记录及涵盖的页码范围，跳转到选区起点，删除会清除整条选区。Android API 34 自动化验证旧库升级、重复导入、重开和已有重叠高亮保留。模拟器另用预置跨页记录实测列表、跳转与整条删除，并核对独立高亮仍在。旧版已按页保存的记录保留原有条目。

**移动端启动图标。** iOS/iPadOS 与 Android 沿用 SeaReader 的打开书本标识。iOS 真机 Release 产物包含 iPhone 与 iPad 图标配置，iPhone SE 模拟器主屏确认系统加载了图标。Android 8.0 与 15 模拟器的系统应用详情页均确认加载自适应图标，API 33 及以上资源单独提供主题用的单色图层。Android 15 Pixel Launcher 实际开启及关闭主题图标，确认开启时保留书本轮廓并采用壁纸配色，关闭后恢复 SeaReader 原配色。[默认图标](native/android/验收/2026-12-04/手机/launcher-icon-default.png) · [主题图标](native/android/验收/2026-12-04/手机/launcher-icon-themed.png)Android APK、AAB 和 Release Lint 通过，Lint 为 0 错误、107 警告。

**当前移动端 Release 复验。** 12 月 5 日从当前工作区重新构建 iOS/iPadOS 通用设备与模拟器 Release。设备产物的主程序和系统分享扩展均为 arm64，最低 18.0，均包含简体中文、英语和日语资源。独立 iPhone SE 18.1 模拟器从系统文件入口打开 PDF，入库副本与原件逐字节一致，冷启动恢复预设的第 2 页并显示原文和 2／2 页脚。[iPhone Release 续读画面](native/ios/验收/2026-12-04/iPhone/release-system-pdf-resume.png) Android APK 与 AAB 构建、ZIP 完整性检查和 Release Lint 通过。加入可访问的阅读辅助线手柄后重新打包，Lint 为 0 错误、107 警告。直接解析 AAB 配置确认语言资源随基础模块交付。用本机调试证书临时签署不可调试的 Release APK。Android 8.0 模拟器从 PDF 缩略图跳到第 2 页并返回第 1 页。Android 15 模拟器在阅读器内切换系统对比度，搜索结果区域逐像素一致，保留 244% 倍率和高亮，并返回第 1 页跳转前的视口。两个 Android 模拟器均恢复了调试构建。正式签名、商店分发和真机安装仍待验收。

本次构建纳入阅读辅助线和横竖排 EPUB 链接改动，重新生成 iOS 设备及模拟器 Release、Android APK 和 AAB 构建。Android 两包完整性检查通过，Release Lint 为 0 错误、107 警告。iPhone SE 模拟器从系统入口打开竖排 EPUB，入库副本与原件一致，夜读正文链接显示琥珀色。临时签署的 Android Release APK 在 Android 8.0 复验 PDF 缩略图跳转和返回，在 Android 15 复验竖排 EPUB 增强对比度、脚注、跨章跳转和返回第 1 页。Android 模拟器复验后恢复调试构建。[iPhone Release 竖排截图](native/ios/验收/2026-12-04/iPhone/release-system-vertical-epub.png) · [Android Release 竖排截图](native/android/验收/2026-12-04/手机/release-vertical-epub-links.png)

**移动端 Release 构建核对。** iOS/iPadOS 用通用真机目标编译 Release，核对 arm64 主程序、内嵌系统分享扩展、文档类型及简中／英／日资源。另用 iPhone 模拟器运行 Release，验证从原生阅读器打开 PDF 缩略图、跳到第 2 页并返回。Android 用 Temurin 17.0.9 完成 Release APK 和 AAB 构建，保留发行版 Lint，核对入口、系统分享与打开声明、应用语言配置，并验证 AAB 完整性。另以本机调试证书签署临时 APK，在 Android 14 模拟器启动并核对首页、书库和书源入口，随后恢复模拟器中的调试构建。大 TXT 换编码修复后重建 Android Release APK 和 AAB，两包通过 ZIP 完整性检查。临时调试签名 APK 另在 Android 8.0 验证首页、书库和书源，随后恢复调试构建。加入下载失败原因提示及前台队列检查后，又重建了未签名的 Android Release APK 和 AAB，两包通过 ZIP 完整性检查。加入后台下载监控后重建 Android APK 和 AAB，并核对完整性及 APK 中的 dataSync 服务声明。用当前工作区重新编译了 iOS/iPadOS 通用真机 Release，核对主程序和分享扩展均为 arm64，最低系统为 18.0，简中／英／日资源已打包。工作区构建产物均未使用发行证书签名。 本轮以最新工作区重建两端 Release。iOS 未签名真机包核对 arm64 主程序与分享扩展、最低 iOS 18.0 和三语资源，18.1 模拟器 Release 实测进入原生首页。Android 修正 S 扩展 13 的 PDF API 静态条件、Android 8.0 的窗口边距处理和编码标签声明。完整 lintRelease 为 0 错误、101 警告，APK 和 AAB 通过 ZIP 校验。临时调试签名的 Release APK 在 Android 8.0 和 15 模拟器均启动并显示首页、书库及书源入口，随后恢复调试构建并通过两版原生仪器回归。S 扩展 13 渲染器已在 Android 15 仪器回归中直接验证。现有 Android 14 镜像的 S 扩展为 7，无法在该镜像验证扩展 13 的自动分派。 最后使用包含下载续传及队列等待原因的源码重建两端发行包。iOS 未签名真机 Release 再次核对 arm64 主程序、分享扩展、最低 iOS 18.0 和三语资源。Android Release Lint 为 0 错误、99 警告，APK 与 AAB 通过 ZIP 校验。临时调试签名 APK 在 Android 8.0 和 15 模拟器打开首页和书源，确认仅 Wi-Fi 下载开关可见，随后恢复调试构建。

本轮适合页宽和设置交换更改已进入最新 Release。iOS/iPadOS 通用真机包的 arm64 主程序与分享扩展最低均为 18.0。补齐分享扩展独立英文名称和操作提示后重建，包内主程序与扩展各具备简中、英语和日语资源。iPhone 和 iPad 18.1 各通过 90 项应用原生 XCTest，零失败、零跳过。Android APK 与 AAB 均通过 ZIP 完整性检查，最低 API 26，目标 API 35，Release Lint 为 0 错误、99 警告。Android 14 的综合原生回归从第 512 字节自动续传并逐字节比对成功。Android 15 组合回归中后台等待 90 秒未收到 Range 请求；另一次复测中保持后台约 49 秒后将应用切到前台，系统立即从第 512 字节续传，逐字节比对、实际预览、日语双向翻译和日文 OCR 列序用例通过。Android 15 另从书源界面发起 264,589 字节 EPUB 下载，收到前 131,072 字节后切到已验证的蜂窝网络，启动器保持前台。系统显示任务具备运行条件，SeaReader 下载监控服务仍在运行。后台观察 194.8 秒未收到 Range 请求。切回 SeaReader 后，同一任务从 131,072 字节请求续传并收到 HTTP 206。预览的 EPUB 与样本逐字节一致，书库数量不变。该轮未验证后台会自行恢复，也未设置系统调度时限。

**SRC-02 Android 15 后台下载入口复验。** 此前仪器测试直接入队，未经过书源按钮启动应用下载监控。补测从原生书源界面发起下载，看见「等待系统重试」后按 Home，核对启动器在前台且 SeaReader 下载监控服务继续运行。约 48 秒后服务端收到从 512 字节开始的 Range 请求，返回 HTTP 206；回到应用时任务已完成，原生预览打开原文。Android 14 使用仓库新增的断流 RSS 复测，约 71 秒后在后台从 512 字节续传，回到应用后成功预览。另用同一书源入口，在服务端送出 128 KiB 后按 Home 并从 Wi-Fi 切换到已验证的蜂窝网络。下载监控仍在运行，后台观察 100 秒未收到续传；切回 SeaReader 后立即从 128 KiB 返回 HTTP 206，预览文件 SHA-256 与原件一致。后续 Android 15 用不限网络的任务三次完成后台 Wi-Fi 转蜂窝续传，约 3、68、54 秒收到从第 131,072 字节发起的 HTTP Range 请求。以上为模拟器观察值，真机、不同运营商和系统调度时效仍待验收。可通过 README 中的两种故障 RSS 复跑。[后续后台续传记录](native/tests/android-download-cleanup-2026-12-06.log)

## 执行方式

1. **定位各端构建。** 在目标项目记录 `git rev-parse HEAD`、运行目标和该提交对应的可运行构建。按表逐项标为「缺失／部分／待验收／通过／平台等效」。只有能指向实现、构建和实际操作结果时才填「通过」。未拿到证据保持「待核对」。
2. **按功能编号交付完整链路。** 每项任务写出入口、成功结果、失败处理、返回或重启后的状态、测试样本和适用终端。以 `SRC-02` 为例，从订阅发起下载，在队列取消或重试，再预览、正式入库、检查首页新书状态。各端可以采用自己的原生界面。
3. **共用样本和期望，分端验收。** 从 Windows 测试提取可复用的样本和断言，例如 [RSS / 多格式样本](native/tests/FormatFeed/fixtures.py)、[书库和下载闭环](native/tests/LibraryTransferPageSmoke.cs)、[竖排 EPUB](native/tests/ReaderVerticalReflowSmoke.cs)、[AZW4](native/tests/ReaderPrintReplicaSmoke.cs)。macOS 测宽窄窗、鼠标与键盘；iOS 测手机触屏与系统分享；iPadOS 单独测双页、横竖屏和分屏；Android 测手机、宽屏及系统返回。涉及系统集成和手势的条目保留设备实测记录。
4. **以表驱动发布决策。** 里程碑注明目标功能和端。每次验收给出「编号、平台、提交或构建、样本、结果、证据」。平台等效项写清原生入口和等效结果，例如手机用独立目录页完成桌面分离目录的定位任务。延期项写明影响与计划，按实际范围描述版本；「通过」或已验证的「平台等效」之后才可标为功能对齐。
5. **Windows 新增行为同步更新基线。** 功能变更的提交附上清单编号和新的验收场景。其它平台按自己的实际状态跟进，原型负责检查入口与交互，平台测试负责证明功能。以后可让 CI 校验目标平台所需的功能编号和证据链接是否齐全。

清单记录格式示例：`RD-02 | iPadOS | 提交／构建 | 横排 EPUB | 待验收 | 目录跳转→分屏→恢复→回到原文`。

## 开发与验收细则

下面的每条子项单独记录平台状态。未明确给出平台差异时，沿用父项所指的 Windows 行为。文中的百分比和容量是 Windows 候选的对照值；其它端若有差异，在证据中写明该端规则及验证结果。

### 三套外观与视觉验收

[iPhone 与 iPad 视觉实测](native/ios/验收/2026-12-04/对照与实测.md)保存暖纸、清透、夜读及跟随系统的原生画面，并记录窄屏图标工具栏和宽屏文字工具栏的差异。

[Android 视觉实测](native/android/验收/2026-12-04/对照与实测.md)保存手机单页和 800 dp 宽屏双页在五种外观下的原生截图。

**VIS-01a／VIS-02a iOS/iPadOS 多语言正文跟随外观。** iPhone 16 Pro 和 iPad Pro M4 的 26.4 Release 模拟器从原生设置依次选择暖纸、清透和夜读，每次结束进程并重开后核对同一选择。分别打开阿拉伯文 TXT 与日文竖排 EPUB，验证开篇原文，并从实际阅读区截图采样对应纸色。两台设备合计十二组通过。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**VIS-01a／VIS-02a iOS/iPadOS 系统外观实时切换和独立纸色。** iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 26.4 Release 模拟器从文件 URL 导入阿拉伯文 TXT 和日文竖排 EPUB，并核对哈希。阅读时切换系统深浅色，核对暖纸及夜读。选择护眼后切回系统浅色，纸色仍为护眼，改回「跟随书库」后恢复暖纸。二十项检查均核对开篇原文和实际纸色。iPad 并行首轮的 WebKit 无障碍快照超时，改为匹配包含原文的阅读页后单独复跑通过。真机待验收。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

**VIS-01a／VIS-02a Android 多语言正文跟随外观。** Pixel 6（Android 15）和 Pixel Tablet（Android 14）Release 模拟器使用系统文件选择器导入阿拉伯文 TXT 与日文竖排 EPUB。每次选择暖纸、清透或墨色夜读后退出设置，结束应用进程并重开，核对外观选项仍被选中。两本书的开篇原文与阅读区纸色均通过检查，两台设备合计十二组。可用 `verify_android_multilingual.py --appearance-only --device both` 复跑。真机待验收。[实测记录](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)

**VIS-01a／VIS-02a Android 系统外观实时切换和独立纸色。** Android 15 Pixel 6 与 Android 14 Pixel Tablet 的 Release 模拟器分别经系统文件选择器导入阿拉伯文 TXT 和日文竖排 EPUB。阅读中把系统从浅色切到深色，纸色从暖纸切到夜读；在原生排版中选择护眼后，系统切回浅色仍保留护眼纸色，再切回「跟随书库」后恢复暖纸。五个阶段均核对开篇原文和实际纸色，共二十组通过。平板复跑脚本按需展开阅读工具。真机待验收。[实测记录](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)

**VIS-01b 移动端清透宽屏书架。** SwiftUI 常规宽度下，清透使用更宽的自适应封面列。Android 扣除导航栏和书库侧栏后仍有 600 dp 时，清透用四列大封面，暖纸和夜读用五列。窄窗和列表沿用原有尺寸。Android 切换外观时按首张可见书目恢复滚动位置。iPhone 16 Pro 和 iPad Pro 的 18.1 模拟器串行运行布局套件，各 43 项通过。并行运行时两端固定 EPUB CSS 用例首次超时，单项重跑及整套串行重跑均通过。Android 14 和 15 通用仪器回归、Release APK、AAB 和 lint 通过。Android 14 使用同一套测试书库和默认字号，960 × 700 dp 下暖纸和夜读首行各五本，清透首行四本，首张书卡由 257 px 增至 322 px。360 × 640 dp 下三套主题首行均为三本，首张书卡均为 216 px。iPad Pro 11 英寸（M4，18.1）同一套八本样书界面测试核对清透四列，书卡宽 138 pt，暖纸和夜读各五列，书卡宽 107.5 pt。复测同一书库时，三套外观首行书卡顶边对齐，缺封面书名在插画底部，避开右上角操作菜单。界面测试逐套点开实际菜单并确认收藏操作可用。Android 14 在 960 × 700 dp 的首页书架放入 48 条测试书目，滚动后从设置连续切换暖纸、清透、夜读再回暖纸。五列与四列重排时，同一书目保持在顶部可见行；用户继续滚动后再切换，恢复新位置。此次修订另通过 Android 8.0 和 15 的通用原生回归、Release APK、AAB 和 lint。已清除测试书目并恢复模拟器设置。真机待专项验收。[iPad 暖纸](native/ios/验收/2026-12-05/iPad/library-grid-warm.png) · [iPad 清透](native/ios/验收/2026-12-05/iPad/library-grid-cool.png) · [iPad 夜读](native/ios/验收/2026-12-05/iPad/library-grid-night.png) [暖纸宽屏](native/android/验收/2026-12-05/宽屏/library-grid-warm.png) · [清透宽屏](native/android/验收/2026-12-05/宽屏/library-grid-cool.png) · [夜读宽屏](native/android/验收/2026-12-05/宽屏/library-grid-night.png) · [清透手机](native/android/验收/2026-12-05/手机/library-grid-cool.png)

**VIS-01b／VIS-01c 手机清透大封面与 Android 书库工具栏。** 对照移动端原型的两列清透书架，SwiftUI 和 Android Views 均在手机窄窗放大清透封面。iOS 仍按可用宽度自适应；Android 可用宽度低于 440 dp 时清透两列，520 dp 实测三列。标题排序下同一组八本书，iPhone 16 Pro（402 pt）和 iPhone SE（375 pt）均为暖纸三列、清透两列、夜读三列、列表一列。清透书卡分别约 174 pt、161 pt，暖纸分别约 111 pt、103 pt。Android 14（360 dp）和 Android 15（约 411 dp）手机也核对 3／2／3 列及列表。360 dp 下修复前书库标题被文字操作挤断。修复后默认字号完整显示书库标题，用有本地化名称的三个图标操作，实际打开搜索与视图面板；200% 系统字号实测标题单独占一行，第二行三个文字操作完整可见且互不重叠。iPadOS 46 项原生布局测试和 Android 15 原生仪器回归通过。iOS 未签名包与 Android APK、AAB 已重建并通过归档检查。实体设备待验收。[iPhone 暖纸](native/ios/验收/2026-12-06/iPhone/warm-compact-shelf.png) · [iPhone 清透](native/ios/验收/2026-12-06/iPhone/cool-compact-shelf.png) · [iPhone 夜读](native/ios/验收/2026-12-06/iPhone/night-compact-shelf.png) · [iPhone SE 清透](native/ios/验收/2026-12-06/iPhone/se-cool-compact-shelf.png) · [Android 暖纸](native/android/验收/2026-12-06/手机/warm-compact-shelf.png) · [Android 清透](native/android/验收/2026-12-06/手机/cool-compact-shelf.png) · [Android 夜读](native/android/验收/2026-12-06/手机/night-compact-shelf.png) · [Android 大字号](native/android/验收/2026-12-06/手机/large-type-compact-header.png)

**VIS-01a 移动端增强对比度。** iOS/iPadOS 响应 SwiftUI 的系统增强对比度，强化续读按钮、阅读器控件及当前章节的强调色，iPad 书库侧栏的选中项增加描边。Android 14 起读取系统对比度，强化书架侧栏和底部导航选中项的描边，以及阅读目标进度条的填充与轨道。从系统设置返回时，如果跨过增强对比度阈值，Android 在当前页面刷新样式。Android 15 模拟器验证 PDF 第 2 页保持 244% 倍率和搜索高亮，搜索结果的正文截图逐像素一致，点「返回原位」恢复第 1 页跳转前的缩放和拖动位置。暖纸、清透和夜读各自保留原有配色方向。

原稿分别为[暖纸书房](native/design/light.png)、[清透浅色](native/design/cool.png)、[墨色夜读](native/design/dark.png)。Windows [书库配色](native/SeaReader.Native/MainWindow.LibraryTheme.cs)、[书架尺寸](native/SeaReader.Native/LibraryBookList.cs)、[阅读配色](native/SeaReader.Native/MainWindow.ReaderTheme.cs)和[窗口布局](native/SeaReader.Native/MainWindow.xaml)提供实现参照。按平台使用原生窗口、字体、安全区和触控尺寸。保留下面可观察的区别。

| 子项 | 开发规则 | 通过条件 |
| --- | --- | --- |
| VIS-01a 外观选择 | 书库提供跟随系统、暖纸书房、清透浅色、墨色夜读。跟随系统时浅色用暖纸，深色用夜读。系统高对比度或增强对比度下保证文字、选中和焦点清晰。 | 每种选择切换后重启。切换系统明暗，核对跟随和手选的区别。检查侧栏、列表、目标、设置、图标、选中行、进度、错误及不可用状态。 |
| VIS-01b 视觉差异 | 暖纸用深绿导航、暖白底和开放式续读区。清透用浅蓝导航、青色选中标记和浅色卡片，宽窗封面更大。夜读用墨色底和琥珀色进度。通过留白、圆角和轻微凹影分区，保留必要的焦点提示。 | 同尺寸同书架切换。Windows 1280 × 820 样例中暖纸和夜读每行六本，清透五本。其它端按实际宽度调整，核对宽窗密度差异。手机无侧栏时观察导航选中态、续读区和背景。 |
| VIS-01c 封面与滚动 | 原封面保留比例和原色，缺图时以稳定插画和书名补位，可参考[六幅插画](native/SeaReader.Native/Assets/LibraryCovers.png)及[选图规则](native/SeaReader.Native/LibraryCoverArt.cs)。桌面滚动条安静且可拖动，触屏使用原生滚动。 | 混入缺封面、长书名、横幅封面和新书。切换外观、搜索、重启后检查书名、格式、状态和上架标签。长列表验证侧栏和内容各自滚动、拖动定位与返回。 |
| VIS-02a 纸色联动 | 阅读器提供跟随书库、暖纸、清透、护眼、夜读。切换书库外观立即更新处于跟随状态的阅读窗口，手选纸色的窗口保持选择。Windows 将阅读纸色保存为共享阅读偏好，新开窗口读取该偏好。 | 先从冷启动恢复阅读，再在书库切换三次。手选护眼后再切书库，重启验证覆盖仍生效，再切回跟随。检查横排、竖排、浮动控件和选择高亮。固定版原稿与封面保留内容颜色。 |
| VIS-02b 阅读界面 | 宽窗双页有轻微书脊层次。工具显示时可辨书名和适用章节，宽窗图标有文字提示，窄窗保留可识别的图标与辅助名称。分页底部把页码及可用章信息合并为可点入口。 | 唤出、收起工具时对比首尾原文、纸面边界和页码。点击进度可跳页，取消后仍在原位。窄窗文本可缩短，辅助技术仍能获取完整进度。无章节时不虚构章号。 |

每个平台、每套外观分别保存首页、工具展开阅读、工具隐藏阅读三张原生图。使用相同样本，至少八本书，含缺封面、近期入库、进行中、已完成和目标进度。桌面建议宽窄各一组，Windows 对照窗口为 1280 × 820 和 400 × 740。平板补横屏与分屏，手机补长标题和系统大字号。附窗口尺寸、缩放、系统版本、书库与阅读外观选择。逐图说明与原稿差异和平台理由。用[首页回归](native/tests/LibraryReaderReturnSmoke.cs)和[阅读标题栏回归](native/tests/ReaderTitlebarSmoke.cs)核对切换、持久化和控制可达性。

### 书库与书源

| 子项 | 开发规则 | 通过条件 |
| --- | --- | --- |
| LIB-01a 导入入口 | 支持单选、批量；桌面验证拖放，移动端验证系统文件选择和分享。逐个识别文件，失败时指出文件及原因，成功项仍可见。 | 混入一个损坏文件、一个改错扩展名的受支持文件和一个正常文件。核对最终入库清单及提示。 |
| LIB-01b 同书与书目信息 | 相同文件内容共用书库身份。元数据存在时展示书名及可用作者，缺书名时使用文件名。重复导入保留续读和标注。 | 同一文件改名后再次导入。检查只有一本，进度、标注及首次入库时间保持。 |
| LIB-02a 浏览与组织 | 筛选、排序、封面／列表属于书库；收藏增删不等同于移除书籍。返回保留来源分类、选择与滚动位置。 | 导入跨格式样本，搜索、筛选、排序、切换视图；把书加入收藏后删除收藏，原书仍在全部书籍。 |
| LIB-02b 系列与排序 | 保留系列归属、卷次、独立作品和同名系列的区分。支持多选整理、手动排序和藏书分类，按平台提供拖放或等效调整顺序操作。 | 用[系列样本](native/tests/LibrarySeriesSmoke.cs)核对同名不同作者、1／2／10 卷顺序和独立作品。搜索、重排、切换分类及重启后核对结果。 |
| LIB-03a 进度与重读 | 已读完的书可从头开始重读。书架分开显示已完成的重读次数与本轮进度，续读进入当前轮保存位置。首次读完和仅打开书都不增加重读次数。 | 重读到中途，重启并核对位置和历史。分别测试手动完成本轮与读到末尾完成。每轮只增加一次，反复重开末页也不得重复计数。 |
| LIB-03b 目标 | 区分今日阅读时间与年度读完书目。修改目标后重新计算达成情况并保留历史记录。 | 调整日报与年目标，验证当前统计及已有历史，重启后设置仍生效。 |
| LIB-03c 首页续读与空态 | 优先显示已打开、未隐藏且未完成或正在重读的书。Windows 首页横向最多三本，更多从完整续读列表进入。无可续读书时推荐最近入库、未打开、未隐藏且未完成的一本，显示「最新上架」「开始阅读」。均无时收起推荐。 | 分别测空库、全读完、仅有未读、打开第一本、四本在读、隐藏及重读。未读推荐不显示虚假进度。推荐可早于 24 小时，今日标签另按 LIB-04a 判定。 |
| LIB-03d 目标明细 | 首页保留每日目标快捷入口，宽窗在续读旁展示年度完成数与进度，窄窗仍可进入详情。沿用年度口径。支持时长统计开关、是否计入 PDF、修改完成日期和展开更多书目。 | 用七本书验证展开、超额进度条封顶且数量真实，同书重读不重复增加年度书目。把完成日期改到上年，核对列表及计数。关闭计时或改今日目标后保留历史。 |
| LIB-04a 今日上架 | 从首次成功入库时刻按连续 24 小时计算。首页新书按入库时间新到旧，超时后回到原排序。重复导入不重置时钟；仅下载或预览尚未入库时不计入。 | 模拟 23:59:59.999 和满 24 小时两个时刻。窗口保持打开并跨过到期点，标签和前排排序一起消失。另测跨午夜及重启。 |
| SRC-01a 订阅解析 | 逐条处理合法下载链接。区分目录跳转、网页及可下载附件；无书名的下载项用文件名。 | 用含合法、无链接、无标题项的 RSS 和至少一份 OPDS 数据源。验证标题、跳转、刷新失败提示及返回来源列表。 |
| SRC-02a 下载状态 | 区分等待、运行、完成、取消、失败。取消或失败不产生正式书目，可重试。Windows 下载上限 512 MiB，支持 HTTP、HTTPS、FTP 及仅 Wi-Fi 偏好。 | 用本地测试服务覆盖慢速、断流、超限、返回网页和重试。按平台记录后台切换、断网及仅 Wi-Fi 的结果。 |
| SRC-02b 预览与入库 | 临时预览仅用下载文件；正式导入后书才进入书库。移除下载记录或临时文件不删除已入库的原书。 | 跑完整链路，逐步核对书架数量、返回后队列焦点、标题与今日上架状态。重复从同一任务入库仍只有一本。 |

[Windows 入库](native/SeaReader.Native/LibraryStore.cs) · [24 小时计时](native/SeaReader.Native/MainWindow.Library.cs) · [下载队列](native/SeaReader.Native/DownloadQueue.cs) · [RSS 与下载闭环测试](native/tests/LibraryTransferPageSmoke.cs) · [首页到期测试](native/tests/LibraryReaderReturnSmoke.cs)

### 格式、阅读和定位

| 子项 | 开发规则 | 通过条件 |
| --- | --- | --- |
| FMT-01a 大 TXT 与目录 | 先显示可读首屏，后台索引分页；自动目录应尽量利用章标题。编码切换后重新渲染并尽量保留原文位置。 | 用约 14 MiB 的普通分行及整篇单行 TXT，分别记录打开至首屏与页数稳定时间。再用多编码和含章标题样本验证选码与目录跳转。 |
| FMT-02a 横排与跨章 | 按书内顺序显示内容。遇到短章或下一章首行时，单双页与滚动仍按同一原文顺序前进。 | 用正文带独立标记的三章 EPUB，逐次翻页收集标记，检查顺序、重复和遗漏；反向翻回原跨页。 |
| FMT-02b 竖排及方向 | 读书内写字方向和翻页方向；保留竖排文字、注音及横排数字。 | 分别测试右起和左起的竖排 EPUB，验证前进键或手势、跨章、书内查找和旋转／缩窗后的续读。 |
| FMT-02c 固定版式与原书位置 | 保留原稿页幅及书内链接。原书页码和设备生成页码分别展示；同名原书页码可通过章节选择。 | 用含固定版式页面、重名原书页码、内部链接和脚注的样本，验证各入口到达指定原文并可返回。 |
| FMT-03a PDF 文字与图像 | 无已存偏好时，宽窗默认适合双页，100% 表示当前适配方式的基准倍率。窄屏可单页适配。可选字 PDF 的复制和查找使用正确页面的文本。扫描页经 OCR 后可按原稿页保存和搜索。 | 分别打开数字 PDF 与图片扫描 PDF。验证宽窗整页可见、单双页和适宽切换、连续滚动、放大缩小、返回适配、复制、搜索和重启。清除 OCR 后复查搜索。另测 CBZ，Windows 默认适合单页。 |
| FMT-04a 其他格式逐项验收 | FB2、FB2 ZIP、HTML、DOCX、ODT、CBZ、MOBI、AZW／PRC、AZW3、AZW4 都要独立填证据。受 DRM 保护、损坏及不支持的输入给出可理解的反馈。 | 每种使用合法样本测试自动识别、首屏、翻页和重启续读。AZW4 Print Replica 核对真实原稿页，CBZ 核对图片顺序。 |
| RD-01a 分页与进度 | 支持自动、单页、双页、连续滚动等适用布局；页码来自当前排版，章进度来自书内结构。索引中不能将估计总页数当成最终值。 | 大 TXT 与跨章 EPUB 分别验证首次打开、改字号后页数更新、滚动进度和末页；平板横竖屏与分屏分别留证。 |
| RD-01b 排版与翻页偏好 | 验证字号、字体、行距、边距、排版预设及单独调整、亮度、阅读辅助线、翻页动效和两侧均前进的选项。仅对适用格式启用，遵循系统减少动态效果设置。 | 逐项修改并重开，切换预设检查自定义值。用纸张、淡入淡出和关闭动效连续快速翻页、反向、取消，核对相同原文序列。 |
| RD-02a 跳转与返回 | 目录、缩略图、查找、页码及进度使用同类原文或物理页锚点。「返回原位置」恢复跳转前的锚点。 | 在连续滚动和分页各测一次跳转、回退、调整宽度及重启。比对原文标记或物理页与页内位置。 |
| RD-03a 浮动工具与目录 | 工具默认收起，唤出时原纸面尺寸和正文位置不跳动。目录可关闭；macOS 测停靠与分离，iPad 测宽屏固定与窄屏面板。 | 对比工具显隐前后的阅读锚点及纸面位置。导航切换后验证焦点和输入保留。分别用 TXT、EPUB、PDF 及其它格式检查，缺目录时仍可用页码或可用的缩略图定位。 |
| RD-03b 固定版缩放 | Windows 默认倍率 100%，范围 50%–300%。捏合时即时预览与更新百分比，放手后提交最终倍率。新一轮手势可在前一轮渲染等待中生效，替换图像时不得回弹或跳页。 | 用 PDF 与 AZW4 模拟慢速替换图像，依次验证 125%→158%→228% 的百分比、画面和原页。另用真机验证相邻两次捏合及最小、最大限制。连续滚动 CBZ 已在 [iPad](#ipad-26-4-cbz-edge-pan) 和 [Android](#android-15-cbz-edge-pan) 分别实测。 |
| RD-04a 选区和标注 | 保存原文定位及用户数据，定位时适配当前排版。打开 OCR 或翻译后返回原页，模型不可用时提供明确状态。 | 建立书签、高亮与笔记，切字号，重启后从列表跳回。翻译覆盖模型未下载、首次获取和已缓存后断网，OCR 覆盖成功、无结果和失败。 |

[多格式样本生成](native/tests/FormatFeed/fixtures.py) · [大 TXT 与跨页测试](native/tests/ReaderStartupSpreadSmoke.cs) · [竖排 EPUB 回归](native/tests/ReaderVerticalReflowSmoke.cs) · [PDF 搜索](native/tests/ReaderPdfSearchHistorySmoke.cs) · [AZW4 逐帧缩放](native/tests/ReaderPrintReplicaSmoke.cs)

### 系统集成与数据恢复

| 子项 | 开发规则 | 通过条件 |
| --- | --- | --- |
| SYS-01a 本地化与可访问性 | 中英日覆盖标签、动态进度和应用错误。按钮和状态有可朗读名称，关闭工具后焦点有明确去向。正文及书名使用原始内容。 | 切换语言时分别敞开阅读器、队列和设置验证同步。不同端使用各自读屏程序检查焦点顺序、名称和状态。 |
| SYS-01b 窗口与系统返回 | 桌面常规窗口有关闭和最小化入口，全屏时工具隐藏仍能退出。iPad 分屏和旋转重排应保留原文位置。Android 返回先退出面板，再收起工具，最后回到来源页面。 | 桌面同时开两本书。关闭书库后继续阅读，重开书库，再关闭其中一个阅读窗口，核对另一个窗口和各书进度。记录全屏往返及关闭时的阅读位置。手机和平板分别测试原生返回、触控及适用的键盘操作。 |
| SYS-01c 设置与页面归属 | 书库外观可直接切换。设置可达界面语言、图片 OCR、阅读数据导出与恢复、启动时打开书库或上次阅读、单文件导入后返回书库或立即打开。订阅、下载和目标使用应用内页面。 | 宽窄布局和三种语言逐个打开，验证关闭后仍在来源页面。改变启动与导入偏好，分别测试重启、单文件和批量导入。移动端用原生导航提供同一任务。 |
| SYS-02a 导出契约 | 导出按版本定义的阅读数据。开发需要对照实际结构，至少检查书籍身份、位置、书签、标注、OCR、收藏、重读与目标等字段。记录跨端可恢复范围和文件的隐私边界。 | 用有完整记录的书库导出，逐节核对内容及格式版本。复测取消、写入失败和重复导出。 |
| SYS-02b 恢复及冲突 | 先校验再预览匹配和缺失数量，确认后原子写入。Windows 按书籍 ID、格式及本地原书存在匹配。保留已有记录，补充缺少的数据；保护本地活动中的重读位置。 | 用匹配书、缺少原书、同 ID 已有不同进度和已有标注的库恢复。核对冲突取值和报告；重复恢复无重复，取消、损坏或写入中断不破坏原库。 |

[Windows 读取与校验](native/SeaReader.Native/LibraryReadingDataImport.cs) · [恢复事务与匹配](native/SeaReader.Native/LibraryStore.Import.cs) · [导出数据结构](native/SeaReader.Native/LibraryStore.Export.cs) · [全屏与导航回归](native/tests/ReaderFullScreenNavigationSmoke.cs)

验收记录使用 `子项编号 | 平台 | 构建 | 样本 | 操作 | 预期 | 实际 | 证据`。例如，`RD-03b | iPadOS | 构建号 | AZW4 | 延迟渲染时做两轮捏合 | 228% 原页且不回弹 | 待实测 | 录像或帧日志`。测试示例用于解释通过条件，任何端的通过状态以该端记录为准。

## 可执行的跨端交接要求

### 数据交换契约

现有 Windows 交换入口读取 UTF-8 JSON，`schema` 为 `seareader.windows.reading-data`，`version` 为整数 `1`。Windows v1 拒绝空文件、超过 64 MiB 的文件、版本不符或结构无效的文件。使用 Windows 兼容模式时，保留下列键名与类型。本地数据库结构由各端自行实现。[Windows 导出结构](native/SeaReader.Native/LibraryStore.Export.cs) · [Windows 格式校验](native/SeaReader.Native/LibraryReadingDataImport.cs)

| 数据 | 字段及单位 | Windows v1 导入语义 |
| --- | --- | --- |
| 书籍 | `id` 是原文件内容 SHA-256 的小写 64 位十六进制字符串。`format` 是识别后的格式标识。`importedAt`、`openedAt` 为 Unix 毫秒时间戳，未打开时后者为空。 | 按 ID 和格式匹配，格式比较忽略大小写，并确认本地原文件存在。报告缺失书籍，待原书导入后可再次恢复。 |
| 阅读位置 | `readingPositions`、`nativeEpubPositions` 的 `bookId` 为字符串，`position` 为原生位置字符串，`percent` 可省略，存在时为 0–100 的整数。 | 已有本机位置或进行中的本机重读受保护。没有可靠解码的原生锚点时，保留原值并报告该位置无法跨端恢复。 |
| 书签与标注 | 整型 `id` 是导出记录标识。`createdAt`、`updatedAt` 为 Unix 毫秒。`highlight` 可为 `none`、`amber`、`mint`、`lavender` 或 `underline`。 | Windows 先按书籍匹配。TXT 标注识别解码方式、UTF-16 起止偏移和引文相同的完整选区。横排 EPUB 的共有线性书脊支持按原文核对换行偏移，并以 Windows 正文偏移保存可精确定位的新标注。其余锚点沿用位置字符串去重。已有记录的笔记及样式优先，新标注恢复导入样式。 |
| OCR | `recognizedPages` 的 `page` 是从 1 开始的物理页整数，`text` 是已识别文字。 | 只恢复到匹配的固定页面书籍，按 `(bookId, page)` 补缺，本地同页文字优先。 |
| 收藏与排序 | `collections` 中的整型 ID 与本次文件内的成员记录关联。`manualOrder` 记录书架、书籍、序位和可空收藏 ID。 | 导入时先映射本地收藏，再恢复成员与顺序。以恢复代码和往返测试确认冲突，禁止把导出中的 ID 直接当作本地数据库主键。 |
| 目标、重读与偏好 | `dayNumber` 和可空 `finishedDay` 从公历 0001-01-01 起按天计数，当天为 0。`milliseconds` 为阅读时长，`targetMinutes` 为目标分钟数。`preferences` 的键和值均为字符串。`rereads` 可省略。 | 默认补缺，现有同日统计及偏好优先。仅接受支持的偏好键和值。 |

**外观交换边界**。Windows 本地 `library-theme` 使用 `system`、`light`、`cool`、`dark`，旧值 `paper` 归到暖纸。该键不在 v1 导出白名单内，恢复时保留目标设备书库主题。可交换的 `preferences["reading-appearance"]` 是内嵌 JSON 字符串，内部 `theme` 的 `system` 表示跟随书库，`light`、`cool`、`sepia`、`dark` 分别表示暖纸、清透、护眼、夜读。验证清透及跟随两种往返，并覆盖目标设备已有偏好优先的情况。v1 文件不携带原书、下载队列或模型，可能包含私人笔记及 OCR 正文，跨端留证使用合成数据。

**最小交换样例**。源书为仅含三个 ASCII 字节 `abc`、无换行的 `sample.txt`。用于验证 JSON 结构、身份匹配、缺失原书报告和幂等性。带阅读位置的样本通过 Windows 打开该书并实际导出生成，避免手写未验证的锚点。

```json
{
  "schema": "seareader.windows.reading-data",
  "version": 1,
  "exportedAt": "2026-12-03T00:00:00+00:00",
  "books": [
    {
      "id": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
      "originalTitle": "sample",
      "title": "sample",
      "author": "",
      "format": "txt",
      "importedAt": 1796256000000,
      "openedAt": null,
      "readingState": "none",
      "continueHidden": false
    }
  ],
  "readingPositions": [],
  "nativeEpubPositions": [],
  "bookmarks": [],
  "annotations": [],
  "recognizedPages": [],
  "collections": [],
  "collectionMemberships": [],
  "manualOrder": [],
  "readingGoals": {"days": [], "finishes": []},
  "preferences": {}
}
```

跨端**开发约定**。可重排内容的对照数据至少包括原文部件标识、文本偏移和用于确认的摘录。固定版至少包括物理页号及页内相对位置。Windows v1 位置字符串仍按原格式读写，其中部分 EPUB 位置带 `native-epub:` 前缀，部分旧版位置是不可直接解释的字符串。新端只在拥有转换代码并通过往返样本时声明兼容。需要新增独立交换版本时，应先定义字段、坐标系、编码和兼容策略，再单独发布该版本规范。禁止从生成的页码反推原文位置。

<a id="fixtures"></a>

### 样本、命令与判定

在仓库根目录通过共享临时目录包装器运行 `python -B native/tests/FormatFeed/fixtures.py <临时目录>`，在同一次运行中生成并使用 `harbor-notes.*` 和 `kindle-print-replica.azw4` 等样本。部分 Kindle 样本需要网络以下载并校验固定来源。若该步骤失败，记录受阻格式，仍可使用已生成的本地样本。运行证据记录样本名和 SHA-256。该生成命令用于准备样本，各端使用自己的测试入口。

| 验收编号 | 样本与断言 |
| --- | --- |
| VIS-01a/b/c，VIS-02a/b | 按三套外观与视觉验收一节逐图记录。另附主题切换、返回和重启的结果。 |
| LIB-02b，LIB-03c/d，SYS-01c | 使用系列、首页和[最近阅读回归](native/tests/ReaderLibraryRecentFocusSmoke.cs)中的多书、重读、设置场景。检查窄窗入口和返回焦点。 |
| RD-01b | 使用[阅读标题栏测试](native/tests/ReaderTitlebarSmoke.cs)的预设与字号操作，配合有唯一段落标记的长 TXT 检查手势和翻页。 |
| LIB-01a/b，LIB-02a，LIB-04a | 使用 `harbor-notes.txt`、`harbor-notes.epub`、`harbor-notes.pdf`，再复制 TXT 并改名或改扩展名。总书目按不同内容计数；同内容只保留一份。用受控时钟核对满 24 小时前后。 |
| LIB-03a/b，SYS-01a/b | 使用同一三章 EPUB 验证首次读完和重读。用固定日期及已记录日时长复测目标，分别记录三语和系统语音辅助。不同设备列出实际键盘、触控及返回操作。 |
| SRC-01a，SRC-02a/b | 以 [本机格式书源](native/tests/FormatFeed/server.py) 提供 RSS，另用 [库内下载探针](native/tests/LibraryTransferPageSmoke.cs) 的本地 HTTP 场景复测错误和返回焦点。断流、超限、取消之后书库数量不变。入库前后数量差为一。OPDS 使用单独的目录样本记录通过结果。 |
| FMT-01a，RD-01a | 复用 [大 TXT 探针](native/tests/ReaderStartupSpreadSmoke.cs) 的 14 MiB 普通分行和整篇单行样本。另用 [TXT 目录探针](native/tests/ReaderNovelContentsSmoke.cs) 的章名样本比对跳转原文。 |
| FMT-02a/b | 用 `harbor-notes.epub` 检查章节入口，跨章顺序使用 [混合布局 EPUB](native/tests/ReaderMixedFlowRtlSmoke.cs)。竖排分别运行 [竖排文本](native/tests/ReaderVerticalReflowSmoke.cs) 和 [竖排搜索](native/tests/ReaderVerticalSearchSmoke.cs) 对应样本，记录方向、起止标记和搜索命中原文。 |
| FMT-02c.1–4 | 分四条记录通过/未通过。**.1 固定版式**按原稿顺序验证页幅；**.2 原书页码**验证重名条目到不同章节；**.3 内部链接**验证目标及原位返回；**.4 脚注**验证展开、可复制和关闭后回到标记。原书页码可从 [页码选择探针](native/tests/ReaderPrintedPageSelectionSmoke.cs) 和 [竖排原书页码探针](native/tests/ReaderVerticalPrintedSearchSmoke.cs) 取样。缺任一类样本不得合并判通过。 |
| FMT-03a，RD-02a，RD-03a/b，RD-04a | 用 `harbor-notes.pdf` 核对可选文字，用独立扫描 PDF 核对 OCR；用 [PDF 搜索](native/tests/ReaderPdfSearchHistorySmoke.cs) 与 [全屏导航](native/tests/ReaderFullScreenNavigationSmoke.cs) 的样本验证跳转回退、窗口及焦点。另用 `kindle-print-replica.azw4` 验证固定页缩放，按 [逐帧探针](native/tests/ReaderPrintReplicaSmoke.cs) 延迟前一轮渲染，核对最后倍率与原页。 |
| FMT-04a | 将以下样本分别记为一行：`harbor-notes.fb2`、`harbor-notes.fb2.zip`、`harbor-notes.html`、`harbor-notes.xhtml`、`harbor-notes.docx`、`harbor-notes.odt`、`harbor-notes.cbz`，以及生成器输出的各 Kindle 格式。样本不存在的格式单独标记。 |
| SYS-02a/b | 用上面的最小 JSON 做匹配和缺失测试；从 Windows 另导出含进度、重读、书签、笔记、高亮和收藏的合成书库，保存当次导出与恢复前后的结果。校验重复恢复无新增，错误格式不写库。 |

复现 Windows 综合验收可执行 `./native/tests/Test-PortablePackage.ps1 -Archive <Windows便携包路径> -VerifyReaderTitlebar -VerifyStartupSpread`。上述样本关系仅作为各端测试设计依据，Windows 探针的成功不计入其它端的通过项。

### 平台等效与发布记录

| 场景 | macOS | iOS | iPadOS | Android |
| --- | --- | --- | --- | --- |
| 书库、格式、阅读记录、搜索、标注、书源、数据恢复 | 同等功能 | 同等功能 | 同等功能 | 同等功能 |
| 系统导入 | 文件选择与拖放 | 文件选择或分享入口，验证可读性与失败提示 | 文件选择或分享入口，验证分屏内的回跳 | 系统文件选择及共享入口，验证返回与授权 |
| 阅读布局与目录 | 单双页、停靠和分离 | 手机单页为默认；用独立目录面板完成跳转与返回 | 单双页、宽屏固定、分屏收窄后目录可达 | 手机单页，适用宽度验证双页；系统返回逐层退出 |
| 窗口与沉浸 | 验证最小化、全屏与退出后恢复 | 验证从阅读回书库及恢复状态 | 验证窗口／分屏变化后的续读 | 验证系统返回及宽窄屏变化后的续读 |

**判定规则**。同等功能依子项验收。用等效交互替代时，证明同一任务能够完成，并验证失败、返回、恢复路径。延期需要在发布说明交代用户影响；发布宣称完整对齐前，目标范围内的子项均应通过或有经验证的等效结果。每个子项仍保留四端独立状态。滚动、宽窄屏、手势、文件授权和读屏以实际平台证据为准。

**大 TXT 性能门槛**。同一设备、同一系统、同一份文件和相同布局下，分别比较冷启动首屏、已打开应用内首次导入首屏、重开首屏及完整分页。冷启动每轮结束进程，首次导入使用新书库或等效干净数据。每种模式至少跑 5 次，记录中位数、最慢值、设备和构建。建议候选门槛为同端同设备较上一个已验收构建的首屏中位数回退不得超过 **20% 或 200 ms 中较大者**，并且首屏必须先于完整分页可阅读。该数值是后续验收建议，尚无四端实测数据支持统一的绝对时限。首版应先测并记录该端基线，批准目标设备上的首屏及分页时限后再声明性能通过。

### 大 TXT 移动端引擎基线（2026-12-04）

在 macOS 26.4.1 本机用原生 Debug 0.1.0（1）构建。分行样本约 14 MiB，首尾两章各有标题。单行样本约 14 MiB，无目录。每台模拟设备对每份样本用新应用或测试进程各测 5 轮，文件在计时开始前已写入本机。以下为累计用时的 **中位数／最慢值**，单位 ms。

| 模拟设备 | 样本 | 解码与读取前六页 | 完整分页 | 完整分页与目录 |
| --- | --- | ---: | ---: | ---: |
| iPhone 16 Pro，iOS 18.1 | 分行 | 47／50 | 56／62 | 311／432 |
| iPhone 16 Pro，iOS 18.1 | 单行 | 43／174 | 80／243 | 102／283 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 分行 | 44／57 | 51／65 | 269／309 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 单行 | 40／43 | 75／78 | 95／99 |
| SeaReader_API26_Google_QA，Android 8.0 | 分行 | 74／124 | 合并测量 | 126／181 |
| SeaReader_API26_Google_QA，Android 8.0 | 单行 | 65／91 | 合并测量 | 86／115 |
| Small_Phone_Edited_API_34_MT，Android 14 | 分行 | 99／597 | 合并测量 | 356／853 |
| Small_Phone_Edited_API_34_MT，Android 14 | 单行 | 110／468 | 合并测量 | 316／707 |
| SeaReader_API35_Download_QA，Android 15 | 分行 | 98／153 | 合并测量 | 311／366 |
| SeaReader_API35_Download_QA，Android 15 | 单行 | 89／114 | 合并测量 | 287／294 |

所有 50 个样本轮次均验证前六页与完整分页一致、末页保留原文末尾，分行样本同时验证末章可定位。iOS/iPadOS 在完整分页后单独计算目录。Android 在同一任务中计算并发布页数和目录。数据用于同构建、同设备的引擎比较。下节另记录冷启动、首次导入和重新打开的界面观察，设备缓存未在本基线中人为清除。

复跑用 iOS 的 `MobileLayoutTests/testLargeTXTPremiereMatchesCompletedPaginationAndChapterOffsets`，设置 `-test-iterations 5 -test-repetition-relaunch-enabled YES`，毫秒数见 XCTest 附件。Android 各设备独立执行五次下列命令，取输出中的 `prefix` 和 `stable index`。

```sh
adb shell am instrument -w -r -e large_txt_only true \
  com.matthewdailytools.seareader.test/com.matthewdailytools.seareader.LibraryTestRunner
```

### 大 TXT 移动端界面计时（2026-12-04）

使用约 14 MiB 的分行和单行样本，阅读器固定为单页。冷启动续读每轮先结束应用进程。重新打开在同一应用进程内返回书库后再打开同一本书。首次导入从已打开应用的系统文件选择器选取文件，每轮使用内容不同、此前未入库的文件，并启用单文件导入后打开。依次记录自动化首次识别第 1 页原文与首次读取完整页数的时间。计时包括系统启动或文件选择交接，以及自动化点击、等待和查询开销。两个观察值的差包含串行查询延迟。

| 模拟设备 | 样本 | 路径 | 正文可见中位数／最慢值（ms） | 页数稳定中位数／最慢值（ms） |
| --- | --- | --- | ---: | ---: |
| iPhone 16 Pro，iOS 18.1 | 分行 | 冷启动续读 | 3503／3557 | 4644／4669 |
| iPhone 16 Pro，iOS 18.1 | 分行 | 重新打开 | 1784／1792 | 2897／2920 |
| iPhone 16 Pro，iOS 18.1 | 分行 | 首次导入 | 3355／3908 | 4468／5051 |
| iPhone 16 Pro，iOS 18.1 | 单行 | 冷启动续读 | 3522／3542 | 4657／4701 |
| iPhone 16 Pro，iOS 18.1 | 单行 | 重新打开 | 1789／1981 | 2895／3081 |
| iPhone 16 Pro，iOS 18.1 | 单行 | 首次导入 | 3485／3942 | 4630／5076 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 分行 | 冷启动续读 | 3452／3684 | 4582／4839 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 分行 | 重新打开 | 1780／1791 | 2903／2915 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 分行 | 首次导入 | 3443／3499 | 4566／4608 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 单行 | 冷启动续读 | 3662／5733 | 4770／6843 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 单行 | 重新打开 | 1782／1838 | 2881／2948 |
| iPad Pro 11 英寸（M4），iPadOS 18.1 | 单行 | 首次导入 | 3479／4459 | 4587／5588 |
| Android 14（Small_Phone_Edited_API_34_MT） | 分行 | 冷启动续读 | 908／955 | 1220／1301 |
| Android 14（Small_Phone_Edited_API_34_MT） | 分行 | 重新打开 | 202／487 | 425／737 |
| Android 14（Small_Phone_Edited_API_34_MT） | 分行 | 首次导入 | 1151／1352 | 1349／1597 |
| Android 14（Small_Phone_Edited_API_34_MT） | 单行 | 冷启动续读 | 1742／1852 | 2065／2115 |
| Android 14（Small_Phone_Edited_API_34_MT） | 单行 | 重新打开 | 166／378 | 468／674 |
| Android 14（Small_Phone_Edited_API_34_MT） | 单行 | 首次导入 | 1010／1280 | 1336／1567 |

每行 5 轮，共 90 轮计入基线。iOS/iPadOS 使用 XCTest 界面查询，Android 14 使用系统无障碍节点查询，计时用于同端复测。iPhone 首次导入使用独立的本地测试文件来源，分别核对两组各五份文件。导入后按 SHA-256 确认 10 本书分别入库。界面测试未使用逐帧录制，真机首帧、设备存储差异和目标设备性能门槛仍待验收。

### 大 TXT 首次导入复测（2026-12-04）

iOS/iPadOS 在单文件导入后立即打开新 TXT 时，把导入校验已解码的正文交给阅读器。阅读器一次性接收正文，后续选码从已入库文件读取。重导相同文件仍按现有书目打开，保留已保存的选码和进度。Android 的导入阶段保留格式、编码和正文校验，大 TXT 只生成第一页用于读取书目信息，完整分页交由阅读器按原流程完成。

沿用上节系统文件选择器和两种约 14 MiB 样本，各 5 次首次导入。以下是 Debug 模拟器的观察时延，中位数／最慢值，单位 ms。单行样本的观察时延波动较大。

| 模拟设备 | 样本 | 正文可见基线 | 正文可见复测 | 页数稳定基线 | 页数稳定复测 |
| --- | --- | ---: | ---: | ---: | ---: |
| iPhone 16 Pro，iOS 18.1 | 分行 | 3355／3908 | 3376／3903 | 4468／5051 | 4518／5049 |
| iPhone 16 Pro，iOS 18.1 | 单行 | 3485／3942 | 3887／3957 | 4630／5076 | 5010／5088 |
| Android 14（Small_Phone_Edited_API_34_MT） | 分行 | 1151／1352 | 514／629 | 1349／1597 | 781／932 |
| Android 14（Small_Phone_Edited_API_34_MT） | 单行 | 1010／1280 | 1121／2175 | 1336／1567 | 1422／2493 |

本轮 Android 分行样本的正文可见中位数缩短 637 ms。Android 单行样本及 iPhone 两份样本的中位数均高于各自上一轮。两端新路径通过系统文件选择器真实入库，计时含界面自动化等待。真机表现待测。

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）各通过 77 项书库、排版和阅读数据交换 XCTest。补充 KindleGen 样本后，两台模拟器分别通过剩余的混合版 Kindle 用例。macOS 共享代码通过 127 项冒烟检查，Android 8.0 和 15 原生仪器回归与 Release lint 通过。

### Android 大 TXT 目录修订后 Release 引擎复测（2026-12-07）

在 Android 8.0 Pixel 2 和 Android 15 Pixel 6 ARM64 模拟器，各用同一独立设备交替安装修订前 `5b7ee3d` 与当前 `775cba3` 的测试签名 Release APK。每次结束测试目标进程，再用 `-e large_txt_only true` 跑相同的分行及单行 14 MiB 样本。每台设备每个版本各六轮，首轮作为预热，后五轮均计入；交替先测旧版和新版。核对前六页与完整索引一致、末段完整、分行样本末章可定位。

下表单位为 ms，记录中位数／最慢值。完整索引耗时包含首批页面耗时。计时范围为引擎，另见上文系统文件选择与首屏界面计时。

| 模拟器 | 样本 | 修改前前六页 | 当前前六页 | 修改前完整索引 | 当前完整索引 |
| --- | --- | ---: | ---: | ---: | ---: |
| Android 8.0 | 分行 | 81／97 | 72／112 | 126／144 | 122／181 |
| Android 8.0 | 单行 | 61／63 | 69／73 | 80／87 | 89／97 |
| Android 15 | 分行 | 112／245 | 119／541 | 161／330 | 176／724 |
| Android 15 | 单行 | 80／139 | 81／153 | 126／188 | 125／230 |

Android 15 分行样本完整索引中位数由 161 ms 增至 176 ms，单轮最慢 724 ms。Android 8.0 完整索引中位数分别变化 −4 ms 和 +9 ms。模拟器单轮波动较大，实体设备界面性能仍待验收。

### Android 平板日文 EPUB 与阿拉伯文 TXT 系统分屏（2026-12-07）

在 Android 14 Pixel Tablet 模拟器安装测试签名 Release APK，经系统文件选择器导入样书。通过系统最近任务将 SeaReader 与设置并排，再拖动系统分隔线恢复全屏。系统窗口记录确认窄窗宽 1270 px（635 dp），全屏宽 2560 px（1280 dp）。

| 样书 | 分屏中 | 恢复全屏后 |
| --- | --- | --- |
| 日文竖排 EPUB | 单页可见第二章开篇「第二章の最初の行。」，显示原书第 23 页 | 双页仍可见同一开篇，显示原书第 23 页 |
| 阿拉伯文 RTL TXT | 第 7／14 页可见第二章锚句「هنا يبدأ الفصل الثاني.」 | 回到第 7–8／14 页，同一锚句可见，和分屏前一致 |

这轮核对正文锚点与单双页切换。实体 Android 平板分屏仍待验收。[复测记录](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)

### RD-03 Android 阅读时暂缓熄屏（2026-12-08）

原生排版面板新增「暂缓熄屏（最多 10 分钟）」，默认关闭。阅读窗口在前台且有焦点时使用 Android 的窗口标记。回到阅读器、触摸或翻页会重新开始限时，打开独立对话框、退到后台或返回书库时会释放标记。Android 15 Pixel 6 和 Android 14 Pixel Tablet 的 Release 模拟器均通过默认关闭、开启、打开和关闭对话框、返回书库、重开后保留设置及手动关闭。真实屏幕熄灭时间、实体设备和 iOS／iPadOS 对应入口仍待验收。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

### RD-03 iOS／iPadOS 阅读时暂缓熄屏（2026-12-08）

原生排版面板顶部提供「暂缓熄屏（最多 10 分钟）」，默认关闭。开启后，返回前台阅读、翻页或开始正文滚动会续期；离开正文、打开面板或退到后台时释放该阅读窗口的请求。iPhone 16 Pro 和 iPad Pro M4 的 iOS／iPadOS 18.1 Release 模拟器均通过默认关闭、开启、冷启动保留设置及手动关闭。UIKit XCTest 用缩短的计时验证到期恢复自动锁屏，以及两个阅读窗口分别释放、最后一个释放后恢复系统计时。实体设备的实际锁屏时间和前后台切换仍待验收。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SYS-02 Android EPUB 默认阅读模式交换（2026-12-08）

Android 通过 Windows v1 的 `epub-reading-mode` 交换流式 EPUB 的默认阅读模式。单书设置优先于 EPUB 默认值，后者优先于通用布局。固定版 EPUB 和其他格式沿用各自的布局选择。Android 15 的隔离 Release 应用导入连续滚动默认值，重导分页设置时保留本机值，再导出确认为连续滚动。原生阅读器打开样书后实际显示连续正文，在排版面板切换该书为单页，两级全局设置均保持。iOS／iPadOS 的复验见下方「EPUB 格式默认布局和 Windows v1 偏好往返」。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SYS-02 iOS／iPadOS EPUB 默认阅读模式交换（2026-12-08）

流式 EPUB 使用单书覆盖、EPUB 默认值和通用布局的依次回退。iPhone 16 Pro 和 iPad Pro M4 的 18.1 Release 模拟器以连续滚动默认值打开同一 EPUB，验证实际滚动、冷启动恢复该模式，以及将当前书改为单页并保存。Windows v1 交换 XCTest 验证 `epub-reading-mode` 的导入与导出、无效值，以及重复导入保留本机已设置的 EPUB 默认值。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SYS-02 移动端 TXT 默认阅读模式交换（2026-12-08）

Android 和 iOS／iPadOS 读取 Windows v1 的 `txt-reading-mode`。TXT 使用已保存的格式级模式，无设置时沿用通用布局。用户可以从 TXT 排版面板修改已存在的 TXT 模式，通用布局与 EPUB 设置保持各自的值。Android 15 Release 仪器测试核对导入后实际显示连续正文、修改为单页及重新导出。iPhone 16 Pro 与 iPad Pro M4 的 18.1 Release 界面测试用同一英文 TXT 样书核对连续滚动、重开及单页。iOS Windows v1 交换 XCTest 另验证导入、无效值、本机设置优先及重新导出。[Android 实测](native/tests/mobile-release-android-runtime-2026-12-06.log) · [Apple 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### RD-02 iPadOS 日文竖排 EPUB 与阿拉伯文 TXT 系统分屏（2026-12-08）

iPad Pro 11 英寸（M4）、iPadOS 18.1 Release 模拟器通过原生多任务菜单与 Safari 并排，再恢复全屏。窗口宽度为 834→504→834 pt。日文竖排 EPUB 三个阶段均可见第二章开篇。阿拉伯文 RTL TXT 在窄窗重新分页，第二章标题仍在正文页尾，开篇句移至后页。恢复全屏后同一开篇句再次可见。验收比对正文节点和阅读进度栏，实体设备仍待实测。[复测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### RD-02 iOS／iPadOS 原文查找与本地数字跳页（2026-12-08）

原生查找栏新增可读屏的「清除」按钮，便于从原文词句切换到页码。iPhone 16 Pro 与 iPad Pro M4 的 18.1 Release 模拟器用日文竖排 EPUB、阿拉伯文 TXT 和 EPUB 实测，共六组通过。旋转后命中仍在原文位置，返回历史可恢复标记，再返回开篇时标记消失。阿拉伯文样书另在阅读进度和查找入口输入阿拉伯数字及波斯数字，各自跳至最后一页。设备候选 ZIP 与 IPA 已重建，实体设备仍待验收。[实测记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### RD-02 Android 清除查找内容与本地数字跳页（2026-12-08）

Android 原生查找框新增带辅助功能名称的清除按钮，输入框有内容时显示，清除后焦点回到输入框。Android 15 手机与 Android 14 平板 Release 模拟器用阿拉伯文 TXT 和 EPUB 验证清除旧查询并输入本地数字，经原生跳页入口到达末段，再返回原文。日文竖排搜索与旋转后定位也通过。两端各十二份样书回归全通过。APK 和 AAB 已重建，本轮模拟器使用 APK 测试签名包。[实测记录](native/tests/mobile-release-android-runtime-2026-12-06.log)

### 当前移动端通用原生回归与本地故障书源（2026-12-08）

从 `94071d6` 复跑。iPhone 16 Pro（18.1）XCTest 共 150 项，140 项通过，10 项跳过，零失败。iPad Pro M4（18.1）接入本地正常与故障书源后，147 项通过，3 项跳过，零失败，书源套件 19 项全通过。iPad 跳过的三项分别需要 Android 导出的跨页 TXT 文件、可选 KindleGen 实样或由 iPhone 测试负责的竖排列测量。

Android 15 手机与 Android 14 平板的 Release 原生仪器回归通过，覆盖书库、文档解析、原稿缩放、OCR、标注和数据交换。平板接入本地故障书源，另验证下载失败、取消、重试、队列恢复、错误 HTML 响应、体积上限，以及 EPUB 断流后通过非零 HTTP Range 续传并与原文件逐字节一致。[Apple 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SYS-02 当前移动端跨页 TXT 标注往返（2026-12-08）

以 `4ff621e` 检出的当前移动端源码实测。Android 15 Release 从 Windows-1252 TXT 导出跨两页的一条高亮及笔记。iPhone 16 Pro 与 iPad Pro M4 的 18.1 模拟器各导入两次，重开书库后均保留一条标注，摘录与笔记一致，并分别导出 Windows v1。两份 Apple 输出的书籍标识、原文位置、摘录、笔记和高亮样式相同，更新时间来自各自的入库时间。iPhone 文件回传到 Android 15 手机，iPad 文件回传到 Android 14 平板，两端均恢复两段正文和一条标注，重复合并未产生副本。[Apple 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SYS-02 Android PDF 标注经 Windows 往返移动端（2026-12-10）

从 Windows 原生阅读器验证任务取回四份实际导出的 Windows v1 JSON，原 PDF SHA-256 为 `99a15d89b8e9721b95ec57f2716f9a6f92438c49f9bb8505f2003010d8ae038a`。每份标注均含两处选区、摘录「Upper passage」和笔记「Android region note」。[实际导出日志](https://github.com/matthewdailytools/seareader/actions/runs/48347317815/job/148457886274)

| 样式 | Windows 导出 JSON SHA-256 |
| --- | --- |
| 琥珀 | `755441616995df7ddabf7938b224a431ab4db6be662433c5878fd35aac3e1add` |
| 薄荷 | `e701cf1b6f0afce3818e1df85f3f4b46ac87820adc9e4d3cce7ea0d626ff899a` |
| 淡紫 | `66b50b0f02a8d66b889b4c7e5ffc5da6ba06df35e9294ec078f72d78a846953f` |
| 下划线 | `88054b552c45ce5cb9bceae7bb77be7f468fb5fc805e83db996d745a0f60fa0c` |

Android 15 Pixel 6 安装测试签名的 `60625f8c…` Release，逐个核对写入设备的 JSON 和原书哈希。原生仪器测试把每份合并两次，均只保留一条标注，两处选区、原文、笔记和样式一致，原 PDF 字节一致，**4／4**，命令退出码为 0。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）以同一原生 Release 测试构建分别在 18.1 模拟器验证 `testAndroidPDFHighlightExchangePreservesRegions`，直接使用这四份 Windows JSON，各通过 **4／4** 的 PDFKit 区域、样式、笔记及重复合并检查。Apple 两条单设备测试命令均以 0 退出。

### Android 当前候选 16 KB 内存页验收（2026-12-08）

在 Android 15 Google APIs 16 KB ARM64 模拟器运行 `94071d6` 生产源码的 Release 候选包，系统报告页大小 16384。测试签名 APK 通过英译中模型下载及 PDF、CBZ、AZW4 OCR。确认系统无默认网络并重启应用后，缓存翻译与 OCR 通过。同证书覆盖安装 AAB 的三个设备拆分包后，断网复验仍通过。APK、AAB 内 ARM64 和 x86_64 的 OCR／翻译原生库通过 ELF 16 KB 对齐检查。x86_64 记录为静态检查，实体设备仍待实测。[复测日志](native/tests/android-16kb-release-2026-12-06.log)

### FMT-04 当前移动端 KindleGen 混合版实样（2026-12-08）

从 `58cbb2e` 复测。iPhone 16 Pro、iPad Pro M4（18.1）和 Android 8.0 Pixel 2 Release 模拟器从本地 HTTP 服务读取同一份经 SHA-256 校验的 KindleGen 实样。三端核对 KF8 书名、正文、目录及内嵌图像，并验证旧版 MOBI rendition 的图像。Apple 测试校验两份原始 JPEG 的哈希及解码，Android 核对解码图像和参考像素。Android 通用原生仪器回归同轮通过。[Apple 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### VIS-01 / VIS-02 当前移动端阅读外观（2026-12-08）

iPhone 16 Pro、iPad Pro M4（iOS 18.1）、Pixel 6（Android 15）、Pixel Tablet（Android 14）和 Pixel 2（Android 8.0）在 Release 模拟器中各通过六项。用系统文件选择器导入日文竖排 EPUB 和阿拉伯文 TXT，逐一设置暖纸书房、清透浅色、墨色夜读。每次结束进程并重新启动，核对所选书库外观已保存，再打开两本书核对开篇原文和跟随书库外观的纸色。Apple 还核对日文竖排正文的可访问性节点。两端纸色均按各自的主题色值采样实测截图。

Android 首轮在系统文件选择器停留。测试改为优先点按文件整行，并对旧版选择器提供文件名回退。Android 15、14 和 8.0 均复测通过。Apple 可执行文件对应生产源码 `aebed02`，Android APK 对应生产源码 `94071d6`。五种运行环境合计 30 项。结果见 [Apple 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) 和 [Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)。实体设备待测。

### VIS-02a 当前 iOS／iPadOS 系统外观与独立纸色（2026-12-08）

从 `1b21648` 构建 Release 候选，安装至 iOS 26.4（23E244）的 iPhone 16 Pro 和 iPad Pro M4。两端导入阿拉伯文 TXT 和日文竖排 EPUB 并核对样书与安装可执行文件的 SHA-256。两本书各核对五个阶段。系统浅色时显示暖纸，在阅读器前台切到系统深色显示夜读，手动选护眼后恢复系统浅色仍保留护眼，选择跟随书库后恢复暖纸。两端共 20 项通过，每项均核对开篇原文和实际截图纸色。实体设备待测。[Release 实测](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### VIS-02a 当前 Android AAB 系统外观与独立纸色（2026-12-08）

用 bundletool 1.17.2 从生产源码 `94071d6` 对应的 Release AAB 生成拆分包，以临时证书安装到 Android 15 Pixel 6 和 Android 14 Pixel Tablet。阿拉伯文 TXT 在两种设备均通过五个阶段。日文竖排 EPUB 的首次暖纸通过。手机多次复跑中，正文节点在系统切到深色或选护眼后缺失。平板通过深色、护眼及回到系统浅色时保留护眼三项，恢复跟随书库后正文节点缺失。

手机深色阶段的截图采样有 9,174／10,200 点命中预期纸色。平板恢复跟随后有 13,597／16,000 点命中预期暖纸。按同一坐标与已核对开篇的浅色截图比较，非纸色采样点分别完全重合（1,026／1,026、2,403／2,403）。这两步的视觉证据支持正文仍在原位，但未来仍需用持续连接的无障碍客户端辨别 WebView 暴露问题与单次 UI dump 问题。原文节点检查保留，Android 专项按部分通过记录。Android 自动化新增 bundletool 前置检查及失败截图采样诊断。[AAB 实测](native/tests/mobile-release-android-aab-2026-12-06.log)

### VIS-02a / SYS-01 Android 竖排正文无障碍持续连接复验（2026-12-08）

新增 `--theme-accessibility-only`，在同一原生仪器测试内保持 Android UiAutomation 连接，同时遍历可见正文节点并采样截图。以生产源码 `94071d6` 的 Release APK 实测，Android 15 手机通过 7／10 项，Android 14 平板通过 9／10 项，两端阿拉伯文 TXT 均通过五个阶段。日文竖排 EPUB 在手机选择护眼后、平板恢复跟随书库后，截图显示预期纸色，WebView 都有可见的容器节点，但 WebView 虚拟根节点子节点数为零。Android 15 的 Release AAB 拆分安装也在护眼阶段复现，说明单次 UI dump 的连接方式无法解释该现象。

尝试为重建的竖排 WebView 在画面就绪时发出正文子树变化通知。试验 Release 在手机切入夜读后仍丢失正文节点，因此撤回试验改动。专项仍为部分通过。实体设备 TalkBack 待验收。[持续连接实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

### VIS-02a / SYS-01 Android 竖排换纸色后保留正文节点（2026-12-08）

手动换纸色时，Android 保留与当前分页原文范围匹配的竖排正文 WebView，更新纸面、正文、链接、高亮和查询标记的颜色。Android 15 Pixel 6 与 Android 14 Pixel Tablet 安装此次新构建的 Release AAB 拆分包。在持续连接的 UiAutomation 中，对日文竖排 EPUB 和阿拉伯文 TXT 各核对浅色、深色、护眼、护眼随系统切浅色保持，以及恢复跟随书库五个阶段。两种设备共 20 项通过，先前缺失的日文开篇节点可读且纸色像素符合预期。[AAB 实测](native/tests/mobile-release-android-aab-2026-12-06.log)

Android 8.0 Pixel 2 的 Release APK 另通过四份原文方向回归，覆盖双向竖排、注音与直排数字、触摸选字和翻页，以及横竖混排章节的正反手势。实体设备 TalkBack 仍待验收。[API 26 实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01／FMT-02 Android 15 最新多语言全矩阵（2026-12-08）

从 `a26616d` 构建 Release APK，在 Pixel 6 模拟器原生仪器测试中复测同一批六语种十二份样书，12／12 通过。逐本验证入库、翻到次页、恢复阅读位置、末段及返回原文。繁体 Big5 手动切换保留原文偏移，另通过 Big5-HKSCS、EUC-KR 和 Windows-1256 的原生设置选择与重开。日文竖排及阿拉伯文继续通过原文搜索、旋转和原位返回。阿拉伯文 TXT／EPUB 通过当地数字输入跳页，EPUB 另通过右起边缘及系统触摸滑动。此轮使用仪器测试入库，系统文件入口和进程终止后的续读由独立用例验收。[Release 实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

### LIB-01／SYS-02 Android 14 平板最新系统文件导入与冷启动（2026-12-08）

从 `a26616d` 构建 Release APK。Pixel Tablet（Android 14）经系统文件选择器逐本导入六语种十二份 TXT／EPUB，12／12 通过。逐本核对开篇，使用原生进度跳到末页，核对末段。随后强制结束进程，验证进程已停止并删除下载目录原件。冷启动书库后确认进程 ID 已变，每本书恢复测试前的末页页码及末段原文。日文竖排 EPUB 恢复单页第 10／10 页，阿拉伯文 EPUB 恢复第 9–10／10 页。[Release 实测](native/tests/mobile-release-android-runtime-2026-12-06.log)

### Android 15 当前原生通用回归（2026-12-08）

使用含竖排换纸色修复的 Release APK，在 Pixel 6 模拟器运行通用仪器测试。首轮竖排链接色断言仍查找旧的内联值。更新后同时检查 CSS 颜色变量及链接规则。复跑通过，覆盖书库文件识别与去重、垂直排版和书内链接、固定页缩放、原文锚点、阅读设置、标注、PDF／CBZ／AZW4 OCR、RSS／OPDS 解析以及阅读目标和重读轮次。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01／FMT-02／RD-04 Apple 当前 Release 多语言全矩阵（2026-12-08）

iPhone 16 Pro 与 iPad Pro M4 在 iOS 18.1 模拟器运行当前 SwiftUI Release，生产源码最近变更为 `aebed02`。依次用系统文件 URL 导入六语种十二份 TXT／EPUB，逐本核对入库文件 SHA-256、开篇、跳到第二章、末段以及结束进程后恢复的末页。两种设备各 12／12 通过。另在 iPhone 英语界面与 iPad 日语界面各运行 TXT 和 EPUB 高亮用例，四项均通过触屏选字、保存、重开、删除和再次重开。

首轮双设备运行中，iPhone 全部通过，iPad 在 XCTest 开始前遇到 CoreSimulator 的 POSIX 57 文件交接中断。加入有限重试后，单独复跑 iPad 全部通过，每本书仍校验实际入库字节。实体设备使用 Files、系统分享和读屏的测试继续待验收。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### LIB-01 Apple 当前 Release 批量导入与分享暂存（2026-12-08）

在 iOS 18.1 的 iPhone 16 Pro 和 iPad Pro M4 隔离模拟器运行当前原生 Release XCTest。每台枚举 150 项，iPhone 140 通过、10 跳过，iPad 139 通过、11 跳过，均零失败。两端验证重复附件去重、损坏文件提示、超过 512 MiB 的附件拒绝、同名不同内容入库，以及存储写入失败后重试并清空已处理收件箱。本轮直接验收应用导入与分享暂存组件。默认跳过需外部样本或故障服务的用例，iPad 另跳过仅适用于手机的竖排绘制用例。正式 App Group 签名及实体设备分享仍待验收。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SRC-01／SRC-02 Apple 当前 Release 书源与实际 HTTP 下载（2026-12-08）

在 iOS 18.1 的 iPhone 16 Pro 和 iPad Pro M4 隔离模拟器接入普通 RSS 与故障服务。两端原生 Release 书源测试各 19／19 通过，零跳过。验证订阅、实际 HTTP 下载与入库、断流后重试、重开队列后以 HTTP Range 续传、无效 Range 清理、超限停止、取消后删除残片，以及队列索引写入失败后的恢复。此前通用 XCTest 中需本地服务的八项在此轮均通过。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SRC-01／SRC-02 Android 当前 Release 下载故障与续传（2026-12-08）

从 `8b2194e` 构建的同一 Release APK 在 Android 15 Pixel 6、Android 14 Pixel Tablet 和 Android 8.0 Pixel 2 模拟器通过本地 HTTP 下载回归。覆盖正常下载入库、取消与重试、队列写入失败后的恢复、断流后恢复、拒绝伪装成 EPUB 的 HTML，以及大小上限。三个环境的服务端记录均确认断流 EPUB 以非零 Range 取得 HTTP 206，Android 8.0 日志记录起点为 512 字节。三端均校验续传结果与完整原件逐字节相同，并打开 EPUB 预览。实体设备在 Wi-Fi 与蜂窝切换下的行为继续待验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### RD-02／SYS-01 Android 15 当前 Release 200% 字号续读（2026-12-08）

在 Pixel 6 模拟器以系统 200% 字号，经文件选择器导入六语种十二份 TXT／EPUB，逐本使用原生进度跳到末页、删除导入原件、结束进程并重开，12／12 通过。日文竖排 EPUB 恢复第 45／45 页，阿拉伯文 TXT 与 EPUB 分别恢复第 40／40 页和第 34／34 页，均核对末段。繁体 Big5 TXT 的末句跨两页，核对前页句首和末页「點。」，重开恢复同一末页第 35／35 页及末句尾部。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-02b／RD-01 Android 14 平板当前 Release 日文横竖混排（2026-12-08）

Pixel Tablet Release 实测六项通过。两本书脊从左到右的竖排 EPUB 分别使用左右两种竖排列序，均核对注音、直排数字、触屏选字后首次点页缘关闭选区及后续翻页。另用横排开篇和竖排开篇的两本混排 EPUB，在单页和双页各验证页面左右边缘及相反手势按当前章节方向前进和返回，原跨页恢复正确。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### RD-02／SYS-01 iPhone 当前 Release 最大辅助字号续读（2026-12-08）

iPhone 16 Pro 在 iOS 18.1 模拟器开启系统最大辅助字号，系统文件 URL 导入六语种十二份 TXT／EPUB，逐本核对 SHA-256、开篇、第二章、末段及结束进程后恢复同一末页，12／12 通过。繁体 Big5 TXT 恢复第 19／19 页，日文竖排 EPUB 恢复第 16／16 页并显示原书第 23 页标记，阿拉伯文 TXT／EPUB 分别恢复第 24／24 和第 20／20 页。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### 当前移动端 Release 候选归档与 Android 16 KB 运行（2026-12-08）

从 `398dd88` 隔离构建。iOS 真机 ZIP 与 IPA 的 18 个应用文件逐字节一致。主应用和分享扩展均为 arm64、最低 iOS 18.0，均包含简中、英语和日语资源。分享扩展的本地化显示名、激活规则和主应用的文档类型声明均在归档内。该归档为未签名构建，正式签名安装与实体设备分享仍待验收。[Apple 归档记录](native/tests/mobile-release-apple-runtime-2026-12-06.log)

Android APK 与 AAB 通过归档完整性校验。APK 和从 AAB 安装的三个拆分包通过 16 KB ZIP 对齐，安装后哈希与生成的拆分包一致。新验收选项 `--device phone16k` 在运行 Android 15 的模拟器上实测页大小为 16,384 字节。日文竖排 EPUB 与阿拉伯文 TXT 的系统外观、独立纸色和无障碍正文检查 10／10 通过。测试 APK 从增量安装自动回退为流式安装后成功。Release lint 为 0 错误、114 项警告。[Android 运行记录](native/tests/mobile-release-android-aab-2026-12-06.log)

### FMT-01／FMT-02 Android 最低支持版本最新多语言验收（2026-12-08）

从 `cab1389` 构建 Release APK，在 Android 8.0 Pixel 2 模拟器通过十二份 TXT／EPUB。核对开篇、第二章、末段、页缘和续读。繁体 Big5 切换编码后保留原文位置。日文竖排 EPUB 通过注音、直排数字及左缘前进和右缘返回。日文和阿拉伯文书目通过旋转后的原文搜索及返回，阿拉伯文 TXT 与 EPUB 另通过当地数字的进度及查找跳页。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SYS-02 当前 Android Release 覆盖安装续读（2026-12-08）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 各从 `2343a7e` 旧版经系统文件选择器导入繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 TXT。逐本保存末页并删除下载原件，用同一测试密钥覆盖安装生产源码 `a26616d` 的当前 Release。核对安装哈希和进程变化，六项均恢复同一末页和对应末段。两个 APK 的版本均为 0.1.0（1）。复现脚本可自行隔离构建当前 APK，仅需提供旧版包。[实测日志](native/tests/mobile-release-android-multilingual-repro-2026-12-06.log)

### SYS-02 当前 iPadOS Release 覆盖安装（2026-12-08）

iPad Pro M4 的 18.1 模拟器从 `e922a87` 旧版经系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB 与阿拉伯文 TXT，确认入库哈希并保存末页。覆盖安装当前 Release 后确认安装可执行文件哈希及三个原文锚点，重开逐本核对末段和原页码，3／3 通过。同一轮的 iPhone 18.1 在旧版系统文件交接阶段超时，未进入覆盖安装测试。[实测日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SYS-02 当前 iPhone Release 覆盖安装与文件交接（2026-12-08）

iPhone 16 Pro 改在 iOS 26.4 隔离模拟器单独复跑 `e922a87` 到当前 Release。旧版通过系统文件 URL 导入繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 TXT。覆盖安装后确认新版可执行文件哈希及原文锚点，三份均恢复原末页及末段，分别为第 16／16、16／16 和 20／20 页。验收脚本在等待文件交接回执时同步核对入库索引和文件哈希，收到实际入库证据后可结束仍在等待的 simctl 客户端。iPhone 18.1 本轮的文件交接超时另有记录。实体设备正式签名安装仍待验收。[实测日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SYS-02 iPhone 18.1 当前 Release 覆盖安装复验（2026-12-08）

合入文件交接回执处理后，在 iOS 18.1 的 iPhone 16 Pro 隔离模拟器单独复跑。从 `e922a87` 旧版经系统文件入口导入三本书并核对哈希，覆盖安装当前 Release 后核对安装可执行文件、原书库锚点、末页和末段。繁体 Big5 TXT、日文竖排 EPUB 与阿拉伯文 TXT 分别恢复第 16／16、16／16、20／20 页，3／3 通过。补齐上一轮 iPhone 18.1 因文件交接超时而缺失的结果。[实测日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### RD-02／SYS-01 iPadOS 当前 Release 系统分屏复验（2026-12-08）

从 `20e6cb0` 构建 Release。在 iPad Pro M4 的 iPadOS 18.1 模拟器从系统多任务菜单与 Safari 并排，再恢复全屏。宽度为 834→504→834 pt。日文竖排 EPUB 和阿拉伯文 TXT 均通过第二章正文定位和恢复全屏后的原文锚点核对，共 2／2 项。通过系统文件入口导入并复核两份样书哈希。此轮复验 iPadOS，Android 平板的系统分屏证据见此前对应条目。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### FMT-02b／RD-02 Android 当前 Release 竖排 EPUB 窗口重排（2026-12-08）

Android 14 Pixel Tablet 和 Android 8.0 Pixel 2 的 Release 模拟器各用两种书脊方向实测。逐页核对正文与原文范围、两种竖排列序、插图、同名原书页码、可见缩略图、脚注和回到原位。将阅读字号从 21 sp 增至 33 sp，再把应用窗口宽度缩到原正文宽度的 80%。平板两份样书均从 11→18→23 页，Android 8.0 从 31→67→101 页。放大和收窄后均保留原文锚点并渲染对应正文，4／4 通过。新增 `--vertical-reflow-only` 可隔离复跑。本轮使用应用窗口缩窄用例，系统分屏另见对应记录。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-02b／RD-02 Android 竖排窗口过窄时回退到原文章节（2026-12-08）

在 Android 14 Pixel Tablet 和 Android 8.0 Pixel 2 的 Release 模拟器，用左右两种书脊方向将应用窗口收窄至 48 dp。宽度不足以正常分页时，阅读器显示原文分段而非设备页码。测试核对了竖排 WebView 的原文分段全文、排版方向和书库保存的原文位置。恢复窗口后重新计算页数，并核对原锚点对应的整页正文，4／4 通过。此宽度由仪器测试注入，用于验证降级边界；未做该宽度下的字形像素或实际分屏验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-02b Android 竖排极窄窗口的截图渲染复验（2026-12-08）

在前一轮 48 dp 原文分段降级用例中补充实际截图采样。Android 14 平板和 Android 8.0 手机模拟器各用两种书脊方向，读取当前正文颜色，并在屏幕截图的可见 WebView 区域核对该颜色的像素。四组都有正文颜色的实际绘制，原文分段、锚点和恢复宽度后的重新分页断言也均通过。该检查证明窄窗内有实际正文像素，逐字形质量和实体设备分屏仍待另验。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01a Android 当前 Release 大 TXT 索引复验（2026-12-08）

Android 8.0 Pixel 2 和 Android 14 Pixel Tablet 模拟器各跑一份约 14 MiB 的分行 TXT 和单行 TXT。四组均先交付六页，完整索引发布后前六页正文保持一致，末页原文偏移可准确反查到末页，末段均读到预设结束标记。两份分行用例也核对了首末章标题和末章跳转正文。Android 8.0 分行／单行首批页分别为 87／68 ms，完整索引为 148／94 ms。Android 14 首批页为 102／81 ms，完整索引为 218／122 ms。以上是单轮文档引擎耗时，首屏绘制和实体设备性能另待复验。可用 `--large-txt-index-only` 单独运行。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01a／RD-02 Android 当前 Release 原生 TXT 字号重排与导航（2026-12-08）

Android 8.0 Pixel 2 和 Android 14 Pixel Tablet 模拟器用中英混排、繁体中文及补充平面字符样书复测。字号从 21 sp 增至 36 sp 时，手机由 76 页重排为 196 页，平板由 20 页重排为 60 页。两台设备都通过缩略图跳转、字号变化后保留原文锚点、页码输入跳到末页、末字符可见、返回原位及跨原分段高亮检查。另用约 14 MiB 合成文本单独运行实际行高分页引擎，两台设备均生成 25,311 页，完整索引耗时分别为 908 ms 和 1,627 ms。该合成样本在引擎内测量，首屏绘制和真机性能另行验收。用 `--measured-txt-only` 可复跑。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01a Android 8.0 当前 Release 大 TXT 系统导入（2026-12-08）

在 Android 8.0 Pixel 2 模拟器，通过系统文件选择器导入 14,680,085 字节的 UTF‑8 样书，含英文与繁体中文正文。从原生书库打开，确认第 1 页及完整页数，通过阅读工具的目录跳到末章，核对末页正文标记，再返回原位。进度为第 1／25,755 页 → 第 25,755／25,755 页 → 第 1／25,755 页。使用 `--device api26 --large-txt-import-only` 可复跑。首屏时间本轮未采样，实体设备复验仍待进行。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01a Android 15 大 TXT 空白正文修复与冷启动续读（2026-12-08）

Android 15 Pixel 6 模拟器通过系统文件选择器导入约 14 MiB 的中英混排 TXT 后，页码已经稳定，正文区域仍为空白。截图确认故障，系统无障碍日志显示正文控件宽度为零。大 TXT 的后台索引发布时会重建阅读区，原来的视口测量结果可能赶在新阅读区布局之前回调。现在等新阅读区获得有效尺寸后再放入正文页。

修复后的 Release 在 Android 15 Pixel 6 和 Android 8.0 Pixel 2 模拟器均通过繁体中文开篇正文、目录跳到末章、返回第 1 页和删除下载原件后的冷启动续读。两台设备分别用新进程恢复到原来的第 17,560／17,560 页和第 25,755／25,755 页，末段标记仍可见。首屏耗时和真机表现另行验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

同一修复版还在 Android 14 Pixel Tablet 复验两种书脊方向的竖排 EPUB，两组均通过字号和宽度重排、原文位置恢复以及极窄窗口回退和截图正文绘制检查。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### VIS-02a Android 15 当前 Release 持续无障碍连接回归（2026-12-08）

在含大 TXT 空白正文修复的 Android 15 Pixel 6 Release 模拟器上，保持同一 Android UiAutomation 无障碍连接。阿拉伯文 TXT 和日文竖排 EPUB 各核对五次状态下的可见开篇正文和截图纸色。系统浅色、系统深色、手动护眼、系统切回浅色而保留护眼、恢复跟随书库，共 10／10 通过。实体设备 TalkBack 朗读仍待实测。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01／SYS-02 Android 15 修复版多语言系统导入及冷启动（2026-12-08）

Android 15 Pixel 6 模拟器用 `444619c` 的 Release 复跑简体中文、英语、韩文、繁体中文、日文及阿拉伯文六组 TXT 和 EPUB。繁体 TXT 使用 Big5，日文竖排和阿拉伯文从右往左的格式声明见样书。12 份均通过系统文件选择器导入，打开后输入最终页码并核对末段原文；再结束应用、删除下载原件，并确认从书库打开时由新进程恢复原末页及末段。竖排重排和纸色无障碍另见对应专项。实体设备仍待验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### Android 当前 Release 候选包与清理流程（2026-12-08）

从含大 TXT 正文修复的 `12bc1e9` 构建 Android 0.1.0 的未签名 APK 和 AAB。Release lint 通过。两个归档均通过 ZIP 完整性和 SHA-256 核对，APK 哈希与 Android 15 多语言冷启动测试使用的包一致。新增 `python3 -B native/android/check.py --package-release`，在隔离的临时工程里构建，只保留校验后的两个候选包和 SHA-256 清单。当前候选目录为 `release/android/81859e1d4990-5d9c040f9182/`，候选包留在本地工作区。正式签名和分发另行验收。

Android 15 Pixel 6 模拟器另用 bundletool 1.17.2 验证该 AAB，安装临时签名的基础、ARM64 和 xxhdpi 三个拆分包。三个设备侧哈希均与生成的拆分包相同。约 14 MiB 的中英混排 TXT 从系统文件选择器导入后，开篇繁体正文可见，经目录跳到第 17,560 页并返回第 1 页。删除下载原件并结束应用后，新进程仍能从书库恢复第 17,560 页和末段正文。[AAB 实测日志](native/tests/mobile-release-android-aab-2026-12-06.log)

### VIS-03／SYS-02 iPadOS 18.1 最大辅助字号多语言复验（2026-12-08）

iPad Pro 11 英寸（M4）Release 模拟器设为系统最大辅助字号，通过系统文件 URL 导入 12 份样书，逐份比对入库文件 SHA-256。简体中文、英语、韩文、繁体中文、日文和阿拉伯文的 TXT、EPUB 全部通过界面章节跳转及冷启动复验。繁体 Big5 TXT 恢复第 11／11 页，日文竖排 EPUB 恢复第 7–8／8 页及原书页码 23，阿拉伯文 TXT 和 EPUB 分别恢复第 11／11 和第 7–8／8 页，末段正文均可见。这补齐了最低支持版本 iPad 在最大辅助字号下的样书覆盖。实体设备签名和验收仍待进行。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### FMT-01a Android Release 单行大 TXT 界面实测（2026-12-08）

Android 15 Pixel 6 和 Android 8.0 Pixel 2 模拟器复跑 `--large-txt-import-only`，在原分行样书之外新增 14,680,011 字节的单行 UTF-8 中英混排 TXT。两台设备各通过系统文件选择器导入两本书，开篇繁体中文可见。分行版本用目录跳到末章，单行版本输入最后一页页码，核对末字并返回第 1 页。删除下载原件并结束应用后，新进程从书库分别恢复到 Android 15 的第 17,560 页和 Android 8.0 的第 25,755 页。四组均通过。单行样书在临时目录生成。首屏耗时和实体设备另待验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SYS-02 iOS／iPadOS 分享导入取消与重试（2026-12-08）

在复制最后一个附件后取消任务，旧实现仍发布了两个文件。修复后，暂存批次会检查取消状态，清除未发布文件；重新分享时两个附件均可正常发布。书库消费者会在复制或解析结束后再次检查取消状态，再决定是否写入书库。已发布批次遇书库写入失败时继续保留，可在存储恢复后重试，已入库书目按内容哈希去重。

iOS 18.1 的 iPhone 16 Pro 和 iPadOS 26.4 的 iPad Pro 11 英寸 M5 模拟器分别执行 46 项书库 Release XCTest，各通过 45 项，跳过 1 项可选样本，零失败。本轮覆盖共享暂存和书库消费逻辑，外部应用系统分享面板与真机 App Group 验收仍待进行。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SYS-02 分享取消修复后的 Apple 设备候选包（2026-12-08）

从含分享取消修复的 `c672400` 构建。未签名 ZIP 和 IPA 各含相同的 18 个应用文件，逐文件核对一致。主应用及分享扩展均为 arm64，最低系统为 iOS 18.0，版本为 0.1.0（1）。构建临时目录已清理。正式签名、真机安装和系统分享验收仍待进行。[Apple 归档日志](native/tests/mobile-release-apple-runtime-2026-12-06.log) · [当前设备归档](#真机验收所用的本地候选包)

### SYS-02 修复版 iPhone／iPad 外部应用系统分享（2026-12-08）

从 `0c7a9c8` 构建含分享取消修复的 Release，在 iPhone 16 Pro（iOS 18.1）和 iPad Pro 11 英寸 M5（iPadOS 26.4）模拟器使用本地临时签名。独立 UIKit 发送应用在系统分享面板中一次发送繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL EPUB，选择 SeaReader 并确认扩展完成提示。打开主应用后，两端各入库三本书，六份入库文件与原件逐字节相同，App Group 收件箱均已清空。临时发送应用、样书副本、构建目录和模拟器已清理。实体设备正式签名和系统分享另待验收。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### LIB-01／SYS-02 当前 Android Release 外部系统分享及重复入库（2026-12-08）

Android 15 Pixel 6 和 Android 8.0 Pixel 2 模拟器使用含大 TXT 修复的 Release APK。独立发送应用以带读取授权的内容 URI 从系统分享选择器发送四个附件，分别为繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL EPUB 和改名后的同内容 Big5 TXT。两台设备均从系统分享面板选中 SeaReader，原生书库可见三本书。逐份核对入库字节与原件一致，重放整批后仍只有三本。两个版本各通过两次分享。临时发送者、测试证书、构建目录和模拟器已清理。实体设备验收仍待进行。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### LIB-01b Android 当前 Release 并发导入与缺失原件恢复（2026-12-08）

Android 8.0 Pixel 2 和 Android 15 Pixel 6 模拟器在当前 Release APK 上各执行两阶段原生测试。先让两个独立书库实例同时读完同一份 TXT，核对只建立一条记录，再保存阅读位置、收藏、带注书签和高亮。移除书库中的私有原件后，通过两个实例并发重导改名后的相同文件。两端均恢复逐字节一致的原件，两个调用返回同一条书目记录，阅读数据保留，重开书库仍可读取。损坏输入也验证不会遗留部分文件。可通过 `--import-integrity-only` 单独复跑。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### RD-02／SYS-01 iPadOS 26.4 系统并排窗口与全屏往返（2026-12-08）

当前 Release 在 iPad Pro 11 英寸 M4 模拟器的窗口化 App 模式下，从程序坞调出 Safari，并使用系统左右排列。SeaReader 从 834 pt 缩到 412 pt，再恢复到 834 pt。日文竖排 EPUB 和阿拉伯文 RTL TXT 均保持第二章位置，通过可见正文及进度核对。测试使用阅读器窗口的实际边界，适配其位于屏幕右侧时的正文坐标。iPadOS 18.1 的同两份样书另复验原生分屏，宽度为 834→504→834 pt。真机多任务操作仍待验收。[Apple 系统操作说明](https://support.apple.com/zh-cn/125309) · [Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### RD-02／SYS-01 当前 Android Release 原生系统分屏（2026-12-08）

在 Android 14 Pixel Tablet 模拟器通过系统「文件」导入日文竖排 EPUB 和阿拉伯文 RTL TXT，从目录进入第二章。通过系统最近任务与「设置」并排，再拖动系统分隔线恢复全屏。两组的实际窗口宽度均为 2560→1270→2560 px。日文竖排 EPUB 在窄窗可见第二章开篇，宽窗前后均显示原书第 23 页并保留同一编号原文段落。阿拉伯文 TXT 在三个阶段都可见第二章开篇。新增 `--device tablet --system-split-only` 复跑入口。真机分屏仍待验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01a iOS／iPadOS 当前 Release 大 TXT 系统导入及末页续读（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 Release 模拟器各从系统文件入口导入两份约 14 MiB 的 UTF-8 样书，分别为分行和整篇单行。四份入库副本均通过 SHA-256 核对。原生界面确认开篇繁体原文，待完整页数可用后按页码跳到末页并核对末字「終」。结束应用再从书库打开，四组均恢复同一末页及末字。iPhone 分行／单行分别为 28,617／21,463 页，iPad 两份均为 9,062 页；此轮使用单页阅读。新增 `--large-txt-import-only` 可复跑，首屏耗时和实体设备另行验收。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### FMT-01a 当前 Android Release 大 TXT 首屏绘制观察（2026-12-08）

从原生书库点按约 14 MiB 的 UTF‑8 样书后，分别记录看到开篇原文节点且截图检测到正文颜色，以及首次看到完整页码的时间。两项独立观测，包含 ADB 事件、界面查询和截图开销，计时从书目点按开始。每组采样一次，以下单位为 ms。

| 模拟器 | 样书 | 观测到正文绘制 | 观测到完整页码 |
| --- | --- | ---: | ---: |
| Android 15 Pixel 6 | 分行 | 3,946 | 6,378 |
| Android 15 Pixel 6 | 单行 | 2,629 | 4,625 |
| Android 8.0 Pixel 2 | 分行 | 2,684 | 2,011 |
| Android 8.0 Pixel 2 | 单行 | 2,634 | 1,899 |

四组正文区域均检测到逾 13,000 个正文颜色采样点，目录或页码跳转、返回原位与冷启动续读亦均通过。截图通过内存采样，构建、样书和临时设备数据已清理。逐帧首绘与真机性能另行验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### FMT-01a 当前 Apple Release 大 TXT 首屏绘制观察（2026-12-08）

在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 模拟器，以暖纸单页打开约 14 MiB 的分行及单行 UTF-8 样书。每组采样一次。从书目点按开始计时，待开篇原文节点可见后在正文区域截取像素，核对浅色纸面和深色正文，再观察完整页数。结果包含 XCUITest 界面查询和截图开销。下表单位为 ms。

| 模拟器 | 样书 | 观测到正文绘制 | 观测到完整页码 |
| --- | --- | ---: | ---: |
| iPhone 16 Pro | 分行 | 2,019 | 11,094 |
| iPhone 16 Pro | 单行 | 1,966 | 13,082 |
| iPad Pro 11 英寸 M4 | 分行 | 2,035 | 6,072 |
| iPad Pro 11 英寸 M4 | 单行 | 2,054 | 7,176 |

四组均通过正文像素检查、末页跳转和冷启动续读。截图只在内存中采样，临时样书、构建和模拟器已清理。逐帧首绘与真机性能另行验收。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### RD-02／SYS-02 Apple EPUB 格式默认布局和 Windows v1 偏好往返（2026-12-08）

从 `3f2e3d2` 构建 Release。在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 模拟器通过系统文件入口导入同一份英文 EPUB，两份入库副本均通过 SHA-256 核对。全局布局为双页、EPUB 默认布局为连续滚动时，上滑改变实际阅读进度。冷重开后仍为连续滚动，再从原生排版面板改为单页，核对页脚和该书保存的单页设置。

iPadOS 18.1 Release XCTest 另使用 Windows v1 偏好文件，通过生产交换逻辑导入 `epub-reading-mode=scroll`。再次合并 `page` 时保留本机连续滚动，导出后重新解码仍为 `scroll`，同时核对通用双页布局和 TXT 单页默认值。界面复验以启动参数设置默认值，系统文件选择器中的偏好 JSON 导入与导出仍待端到端复验。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

#### Apple 系统文件选择器的 JSON 交接诊断（2026-12-08）

新增独立复跑入口 `python3 -B native/tests/verify_apple_multilingual.py --epub-exchange-only`。临时原生应用在自身文档目录发布两份 Windows v1 JSON，并通过系统「文件」提供给 SeaReader。iOS/iPadOS 18.1 模拟器可从该目录定位并点选第一份 JSON。系统日志确认文件类型为 `public.json`，点选后本地文件提供器返回 `NSFileProviderErrorDomain -1005`，系统未向 SeaReader 返回文件 URL。iOS 26.4 的单独本地签名复验也记录了相同的系统错误。延长等待、扩大选择器类型范围以及改由临时应用在模拟器内发布文件均未改变结果。正式选择器的 JSON 类型过滤未更改。此诊断只在专用入口执行，合并确认、导出和真机上的完整往返仍待验收。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

#### Apple 系统选择器独立导出 EPUB 默认布局（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 Release 模拟器均在「阅读数据交换」中导出设置，从系统面板选择独立临时应用的文档目录，以「移动」写出文件，然后确认 SeaReader 的导出提示。两份实际写出的 JSON 均为 Windows v1，`epub-reading-mode` 均为 `scroll`。测试启动时为 EPUB 指定连续滚动，独立验证导出路径。含原设置文件导入在内的完整往返仍待验收。[Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

#### Apple 自导文件回读与 Android 读入实测（2026-12-08）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 Release 模拟器各通过系统面板写出有效的 Windows v1 文件。重开 SeaReader、去掉范围仅限本次进程的布局启动参数，再从系统选择器点选刚导出的文件，两个模拟器的本地文件提供器均返回 `-1005`，未交付 URL。系统原生写出的文件也可复现，Apple 侧完整往返仍待验收。可用 `--epub-roundtrip-only` 复跑。[Apple 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

Android 15 Pixel 6 的 Release 仪器测试使用 iPhone 实际导出的原始文件，经生产 Windows v1 解析和偏好合并，启动 EPUB 后显示连续滚动。再次合并分页默认值时保留本机连续滚动，从原生排版面板改为单页时只修改当前书；再导出核对格式默认值仍为连续滚动。同轮通过 TXT 的独立布局回归。此步骤由仪器测试把文件交给生产导入组件。[Android 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

#### Windows 原生读入 iPhone 导出的 EPUB 默认布局（2026-12-08）

Windows Server 2025 托管桌面用 `31a3f96` 的原生便携包导入 iPhone 经系统文件面板导出的 Windows v1 JSON。原书 SHA-256 匹配后，Windows EPUB 默认变为连续滚动，原生阅读器按此布局打开并绘制英文开篇原文。随后把 Windows 本机默认设为单页，再次合并原文件，单页设置保留。同轮共享的 12 份 TXT／EPUB 全部通过开篇、第二章、末段及重开检查。[Windows 原生日志](https://github.com/matthewdailytools/seareader/actions/runs/47967089457/job/147143532140)

首轮 Windows 现生成的英文 EPUB 和 iPhone 原书解压后内容相同，但 ZIP 字节哈希不同。回归改用与导出记录配对的原始 EPUB 保留书籍身份校验。[首轮日志](https://github.com/matthewdailytools/seareader/actions/runs/47966523523/job/147141616654)

#### macOS 读入并转出同一份 iPhone EPUB 设置（2026-12-08）

macOS 原生冒烟测试用同一对 iPhone 系统导出的 Windows v1 JSON 和原始 EPUB，按 SHA-256 匹配书目，恢复第一章的原文偏移 0，重导时保留原始 EPUB 锚点和 `epub-reading-mode=scroll`。macOS 当前把该格式级偏好作为转发数据保存，并报告一项本机未应用的偏好，已经配置的本机单页呈现保持有效。此轮验证书库交换组件和输出文件，未对 macOS 阅读窗口执行点按测试。[交换日志](native/tests/epub-exchange-roundtrip-2026-12-06.log)

### RD-02／SYS-01 Android 14 平板 200% 系统字号续读（2026-12-08）

Pixel Tablet 的 Release 模拟器确认系统字号为 200%，通过系统文件选择器逐本导入简体中文、英语、韩文、繁体 Big5、日文和阿拉伯文的 12 份 TXT／EPUB。每本核对开篇，跳到末页后删除下载原件、结束进程，再从书库核对同一末页和末段，12／12 通过。繁体 Big5 TXT 恢复第 27／27 页，日文竖排 EPUB 恢复第 34／34 页；阿拉伯文 TXT 与 EPUB 分别恢复第 33–34／34 页和第 27–28／28 页。实体设备仍待验收。[Android Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### RD-02／SYS-01 Apple 26.4 最大辅助字号续读（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 Release 模拟器确认已启用系统最大辅助字号。通过系统文件入口导入六语种的 12 份 TXT／EPUB，每台设备逐份核对 SHA-256、开篇、第二章、末段和冷启动恢复位置，合计 24／24 通过。繁体 Big5 TXT 在 iPhone／iPad 分别恢复第 19／19 和 11／11 页；日文竖排 EPUB 恢复第 16／16 和 7–8／8 页，均显示原书第 23 页。阿拉伯文 TXT 恢复第 24／24 和 11／11 页，阿拉伯文 EPUB 恢复第 20／20 和 7–8／8 页。实体设备仍待验收。[Apple Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SYS-02 Android 8.0 覆盖安装保留多语言续读位置（2026-12-08）

Pixel 2 的 Android 8.0 隔离模拟器先安装旧 Release。在系统文件选择器导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 后分别定位到末页，结束旧进程并删除下载原件。用相同临时测试签名覆盖安装当前 Release，核对已安装 APK 的哈希，再从书库逐本打开。三组末段原文仍可见，页码分别保持 20／20、16／16、25／25。两个包均为 0.1.0（1），本轮验证同版本替换时的数据保留。真机仍待验收。[Android Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SYS-02 iPadOS 26.4 覆盖安装保留多语言锚点（2026-12-08）

iPad Pro 11 英寸 M4 的 26.4 模拟器先安装 `e922a87` 的 Release，从系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT，核对入库 SHA-256 并逐本读至末页。覆盖安装由 `33450d3` 构建的 Release 后，核对已安装可执行文件哈希及原书库中的三个原文锚点，再从新版书库打开。三本均恢复原末段。Big5 和阿拉伯文 TXT 保持第 9–10／10 页，日文竖排 EPUB 保持第 7–8／8 页，并继续显示原书第 23 页。正式签名真机升级仍待验收。[Apple Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

### SYS-02 Android 14 平板从整包 APK 覆盖到 AAB 拆分包（2026-12-08）

Pixel Tablet 的 Android 14 Release 模拟器先安装旧整包 APK，从系统文件选择器导入并保存三本样书的末页，再删除下载原件并结束进程。使用同一临时签名覆盖安装新版 AAB 生成的基础、ARM64、xhdpi 三个拆分包，逐一核对设备侧哈希和 16 KB 对齐。重开书库后，繁体 Big5 TXT 和阿拉伯文 RTL TXT 均保持第 13–14／14 页，日文竖排 EPUB 保持第 10／10 页，三组末段原文均可见。Android 8.0 的整包覆盖安装回归也通过。两轮使用同版本 Release 候选，Google Play 正式签名分发和真实设备升级仍待验收。[AAB 实测日志](native/tests/mobile-release-android-aab-2026-12-06.log)

### SYS-02／FMT-01 Android 15 ARM64 16 KB 拆分包多语言冷启动（2026-12-08）

Pixel 6 隔离模拟器的实际内存页大小为 16,384 字节。当前 Release AAB 经 bundletool 生成基础、ARM64 和 xxhdpi 三个拆分包，安装后逐个核对设备侧 SHA-256。简体中文、英语、韩文、繁体 Big5、日文和阿拉伯文的 12 份 TXT／EPUB 全部通过系统导入、开篇、跳末页、移除下载原件、结束进程及从书库恢复末段。繁体 Big5 TXT 和日文竖排 EPUB 均恢复第 14／14 页；阿拉伯文 TXT 恢复第 17／17 页，EPUB 恢复第 14／14 页。APK 和 AAB 中 ARM64 与 x86-64 的 OCR／翻译库逐字节一致，ELF 装载段通过 16 KB 对齐检查，x86-64 本轮只做静态检查。实体设备仍待验收。[16 KB 实测日志](native/tests/android-16kb-release-2026-12-06.log)

### SYS-02 Apple 分享扩展 ODT 类型和候选包校验（2026-12-08）

主应用的系统打开声明已使用 ODT 的系统类型 `org.oasis-open.opendocument.text`，分享扩展此前漏写 `-open`。修正后，用 Foundation 执行原规则和新规则，仅提供 ODT 类型的附件由拒绝变为匹配，文件 URL 继续匹配，PNG 类型仍被拒绝。未签名 arm64 Release ZIP 和 IPA 已重建，18 个应用文件逐字节一致。候选包脚本同时核对 iPhone／iPad 支持、主应用的 10 种文档类型均被分享规则覆盖，以及两端简中、英语、日语字符串和本地化分享名称。此次验证规则和归档，实体设备的签名安装及 ODT 分享面板仍待验收。当前机器未检测到 Apple 设备和可用代码签名身份，ADB 只检测到模拟器。Android 当前未签名 APK／AAB 的发布校验清单、ZIP 完整性与 APK 的 16 KB 对齐复核通过。[候选包日志](native/tests/mobile-release-2026-12-06.log)

#### Apple ODT 系统分享面板实测（2026-12-08）

用含 ODT 类型修复的 `bdade64` Release，在 iPhone 16 Pro（iOS 18.1）和 iPad Pro 11 英寸 M4（iPadOS 26.4）模拟器上，从独立 UIKit 发送应用调用系统分享面板。发送端仅声明 `org.oasis-open.opendocument.text`。提供字节表征时，两端均显示 SeaReader 分享目标，扩展确认完成，主应用导入一册 ODT 并显示英文开篇，入库文件与原件逐字节一致。仅提供文件表征时，两端也都显示并启动扩展，但系统提供器返回无法载入 ODT 表征。将源文件移到发送端可写目录及在临时构建中尝试回退到字节读取，仍复现。此轮已验收字节表征，文件表征和正式签名真机仍待核验。[Apple Release 日志](native/tests/mobile-release-apple-runtime-2026-12-06.log)

后续在 iPhone 16 Pro 的 iOS 18.1 模拟器运行 Release 配置的应用内 XCTest。测试提供器只注册 ODT 文件表征，暂存内容和入库副本均与原件一致，导入后待处理批次已清空，1／1 通过。此用例可由 `native/ios/check.sh` 加 `-configuration Release ENABLE_TESTABILITY=YES` 和 `-only-testing:SeaReaderTests/MobileLibraryTests/testODTFileRepresentationStagesOriginalBytes` 复跑。此前跨进程系统分享的文件表征失败仍待复验。

独立 UIKit 发送应用在 iPhone 16 Pro（iOS 18.1）模拟器用同一份 ODT 比较两种系统分享入口。将普通文档 URL 交给系统分享面板时，SeaReader 扩展完成接收，主应用入库并显示英文开篇，私有副本 SHA-256 为 `3e0f24b157b84ca959de4d5578044cb28f22b3162eba9c132964b573e3d4140b`，与发送原件一致。仅注册 ODT 文件表征时，发送端日志确认系统调用了加载处理器，且处理器可以读取源文件；即使异步提交文件 URL 并返回已完成的进度，扩展仍报无法载入 ODT 表征，书库没有留下副本。本轮确认普通文档 URL 可正常分享，类型专用的文件表征问题仍待修复。

同一 iPhone 模拟器使用临时 Release 候选，通过 `loadInPlaceFileRepresentation` 重跑仅提供 ODT 文件表征的系统分享。系统回调返回 `Harbor.odt`，标记 `isInPlace=true` 且没有回调错误。扩展随后通过 `NSFileCoordinator` 读取时收到文件不存在错误，书库未留下副本。发送应用在回调前仍可读取其临时目录中的文件。此次原位读取尝试未解决跨进程交付问题，候选改动未进入发布代码。

#### Android ODT 系统分享及发送端移除后冷启动（2026-12-08）

Android 8.0 Pixel 2 和 Android 14 Pixel Tablet 的 Release 模拟器由独立应用以 `application/vnd.oasis.opendocument.text` 发送只读授权的内容 URI，经系统分享入口交给 SeaReader。两台设备均生成一份私有 ODT 副本，SHA-256 和发送原件一致。停止 SeaReader 并卸载发送应用后，从书库打开仍显示英文开篇。本轮复用与 Apple ODT 分享相同的样书，验收通过的是 Android 的内容 URI 路径。Android 实体设备仍待测。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SRC-02／FMT-01 Android RSS 书源的 Big5 下载与离线续读（2026-12-08）

Android 8.0 Pixel 2 和 Android 14 Pixel Tablet 的 Release 模拟器在原生「书源」添加本地 RSS，通过条目的下载动作接收不带字符集提示的 `text/plain` Big5 样书，再从下载队列加入书库。两端均自动显示繁体开篇及末段。随后清除已完成下载、断开测试书源、结束应用，再用 RSS 条目书名从书库打开。Android 8.0 恢复第 20／20 页，Android 14 平板恢复第 13–14／14 页，末段仍可见。此次走原生 RSS 下载及书库入口，真实网络与真机仍待验收。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SRC-02／FMT-01 Apple RSS 书源的 Big5 下载与续读（2026-12-08）

iOS 18.1 的 iPad Pro 11 英寸（M4）模拟器运行 Release 版。原生书源订阅本地 RSS，下载没有字符集提示的 `text/plain` Big5 样书。入库后清除已完成下载，按 RSS 条目书名打开，核对自动解码的繁体开篇和末段。结束进程后从书库重开，恢复第 8／8 页及末段。应用数据目录中仅留下书库的 TXT 副本，SHA-256 为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`，与服务器原件一致。

在 iPhone 16 Pro 上复现订阅成功后键盘遮住底部书库标签的问题。修复后在 iOS 18.1 的两台模拟器复跑同一套 Release 测试，iPhone 恢复第 16／16 页，iPad 恢复第 8／8 页，均显示正确的繁体末段，且书库中仅保留一份与服务器原件相同的 TXT。复跑命令为 `scripts/with-scratch.sh python3 -B native/tests/verify_apple_big5_rss.py`。本轮使用本地 HTTP 服务，Apple 真机仍待验收。

### Android 14 平板当前 Release 十二份样书完整复验（2026-12-08）

Pixel Tablet 隔离模拟器使用本地发布候选 `81859e1d…`，六语种 TXT／EPUB 共 12／12 通过原生阅读器检查，均核对开篇、翻页、重开、末段与返回原位。繁体 Big5 样书切换回 Big5 后保留原文偏移 1712。另通过 Big5-HKSCS、EUC-KR 和 Windows-1256 的手动解码及重开。日文竖排 EPUB、阿拉伯文 TXT／EPUB 在旋转后均恢复原文搜索标记及两处返回点；阿拉伯文样书还通过两种数字字形的页码跳转。右起固定版的封面、跨页摆放、缩略图及旋转复验也通过。[Release 日志](native/tests/mobile-release-android-runtime-2026-12-06.log)

### SYS-02 Apple 阅读设置 JSON 复制导入（2026-12-08）

阅读数据导入改用原生文件选择器的复制模式。iPhone 16 Pro（iOS 18.1）从独立应用的「文件」目录选取两份 Windows v1 JSON，均进入合并确认。首次导入设置了 EPUB 连续滚动，第二次合并保留本机设置；系统导出文件仍为 `scroll`，实际阅读器可滚动、重开并独立设为单页。

在 iPad Pro M4（iPadOS 18.1）选取独立文件时，本地文件提供器仍返回 `-1005`。两台模拟器在系统导出、重启和选取刚导出的 JSON 后均未到达合并；iPhone 系统日志复现同一提供器错误。Apple 的完整导出重导与实体设备验收仍待完成。

同轮另用临时 Release 候选，把导出从 SwiftUI 文件导出器改为 UIKit 文档选择器的复制模式。iOS 18.1 的 iPhone 16 Pro 和 iPad Pro M4 均通过系统面板写出文件并显示导出成功。结束进程后再次选取该文件，两端仍未出现合并确认，iPhone 的本地文件提供器再次返回 `NSFileProviderErrorDomain -1005`。此候选未进入发布代码。

使用正式复制导入入口在 iPadOS 26.4 的 iPad Pro M4 选取独立应用提供的 `QA-EPUB-Scroll.json`，系统选择器显示并接受点选，随后本地文件提供器同样返回 `-1005`，未交付可导入 URL。该环境的独立 JSON 导入和 Apple 自导出文件重导继续待验收。

### LIB-04 iOS 26.4 首页新书标签到期（2026-12-08）

从 `0914cdc` 构建原生 Release，在 iPhone 16 Pro（英语）和 iPad Pro M4（日语）的 26.4 隔离模拟器通过系统文件入口各导入两份 TXT，核对入库文件字节。测试把其中一本的入库时间设置到距 24 小时边界约 115 秒，另一本已过期且最近阅读时间更晚。首页保持前台，前一本的书卡最初位于前排，辅助功能名称分别包含 Added Today 和 本日追加。到期后两端均自动移除标签，书卡回到最近阅读顺序，书目仍可见。此次核对的是系统辅助功能名称，VoiceOver 实际朗读及实体设备仍待验收。

### RD-03a 当前 Apple 多语言正文的工具显隐（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 模拟器由 `0c130dd` 构建原生 Release，安装可执行文件 SHA-256 为 `daa048323cbf2e2d162d7051601474bb69e3caf54d97b6cf03b40b611fa8f792`。经系统文件入口导入阿拉伯文 RTL TXT 和日文竖排 EPUB，核对入库原件。iPhone 使用单页，iPad 使用双页。两端各反复轻点正文中央，实测工具展开、收起、再次展开及收起。四组均核对每次的阅读进度、开篇原文辅助功能边界和页脚边界，坐标及尺寸误差不超过 1 pt。实体触屏仍待验收。

Android 14 Pixel Tablet 用同一对样书进行中央轻点专项，未观察到预期的工具展开状态，正文位置检查未进入。此轮不计为 Android 通过。

### RD-03a Android 日文竖排正文的中央轻点（2026-12-08）

修复日文竖排 EPUB 的正文中央轻点未进入工具显隐处理的问题。触点使用与系统事件一致的屏幕坐标。竖排页面在确认触点不在链接中、也没有活动选区后才切换工具。

Android 8.0 Pixel 2 和 Android 14 Pixel Tablet 模拟器均用 Release 版实测日文竖排 EPUB 和阿拉伯文 RTL TXT。每份样书四次独立轻点，核对工具展开及收起、正文视口、页码和可见开篇均保持。两种环境各通过十二份样书；平板另通过右起固定版跨页专项。早先的阿拉伯文失败在诊断中证实与连续注入触摸的时间间隔有关，独立轻点复验通过。真机仍待验收。

### RD-03a／FMT-02 Android 15 中央轻点及 EPUB 链接（2026-12-08）

Android 15 Pixel 6 模拟器用含竖排修复的 Release APK `19f554a7…` 完成十二份样书。日文竖排 EPUB 和阿拉伯文 RTL TXT 各四次轻点，工具正常显隐，正文视口均保持在 `Rect(26, 189 - 1054, 2200)`，页码和原文不变。

读屏链接用例在新旧 APK 上都曾因固定翻页次数和重排等待过短而失败。修正用例后，在同一新版 APK 核对了从辅助功能树打开正文链接、返回原页、打开脚注、保留带样式链接的高亮，以及竖排 EPUB 迁移续读和正文搜索标记。此轮使用系统辅助功能节点，实体读屏待验收。

### VIS-01／LIB-02 Apple 最大辅助字号下的长书名与操作入口（2026-12-08）

从 `61a5005` 构建原生 Release，在 iPhone SE 第三代和 iPad Pro M4 的 26.4 隔离模拟器打开最大辅助字号。经系统文件入口导入阿拉伯文 TXT 和日文竖排 EPUB 后，测试为书目设置对应语言的长标题。两端分别验证封面书卡和列表，辅助功能标签都能获取完整书名及格式。iPhone 长按书卡，iPad 点按各书的 44 × 44 pt「操作」按钮，均可进入书籍信息编辑页，核对完整书名并取消返回而不改变数据。共 8／8 组通过。

iPhone 封面书卡约 160.5 pt 宽、列表 335 pt；iPad 分别为 188 pt 和 794 pt。长标题可以按布局省略显示，辅助功能及编辑页均保留全名。iPad 的阿拉伯文菜单标签包含系统生成的双向文本隔离符，测试按书名和动作名称定位。实体设备及 VoiceOver 朗读仍待验收。

### VIS-01／LIB-02 Android 200% 字号下的长书名与操作入口（2026-12-08）

使用含竖排中央轻点修复的 Release APK `19f554a7…`，在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器设为 200% 系统字号。以阿拉伯文 RTL TXT 和日文竖排 EPUB 为原书，在测试书库设置对应语言的长标题。封面书卡和列表的辅助功能名称均含完整书名及文件格式。向实际书卡注入系统触摸长按，打开书籍信息编辑，逐字核对原书名，取消后原书卡仍可读取。合计 8／8 组通过。

手机封面书卡测得约 493 px 宽、列表 986 px；平板分别为 605 px 和 1816 px。此次覆盖可操作性及辅助功能名称。实体设备的渲染细节和 TalkBack 实际朗读仍待验收。

### SYS-01 Android 200% 字号书卡 TalkBack 焦点（2026-12-08）

Android 15 Pixel 6 隔离模拟器运行含竖排轻点修复的 Release APK `19f554a7…`，启用 TalkBack 15.0.0.639625893、触摸探索和 200% 系统字号。列表中的阿拉伯文 TXT 和日文 EPUB 两个长标题书卡均取得实际系统无障碍焦点。焦点节点返回完整标题和正确的 TXT／EPUB 格式。截图未捕获可确认的 TalkBack 语音输出字幕，因此本轮通过的是焦点和节点内容检查。语音输出及真机操作继续待验收。

### SYS-02 iPhone 原生复制导入拒绝截断的阅读数据（2026-12-08）

在 `0acf4e8` 的 iPhone 16 Pro iOS 18.1 Release 模拟器经系统入口入库繁体 Big5 TXT，再从独立应用的「文件」目录选取截断的 Windows v1 JSON。原生复制选择器交付文件后，SeaReader 显示「阅读数据无效：JSON 结构。」且无合并确认。结束应用后重新定位测试安装的当前数据容器，书库索引内容与导入前相同，Big5 原书的 SHA-256 仍为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`。本轮验证了当前入口拒绝损坏文件时的数据保护，iPad 本地文件提供器问题及完整导出重导仍待验收。

### LIB-01／FMT-04 Apple 系统分享接收 Documents 中的 ODT 文件表征（2026-12-08）

独立 UIKit 发送应用将原件放在系统「文件」可见的 Documents 目录，仅注册 `org.oasis-open.opendocument.text` 文件表征，声明可原位打开和协调读取。在 iOS 18.1 的 iPhone 16 Pro 与 iPad Pro M4 模拟器，从系统分享面板选中 SeaReader。两端均使用 `2406cbc` 的正式 Release 源码，仅为模拟器签署 App Group；扩展确认接收，主应用各入库一本并显示英文开篇。两个书库副本均与原件逐字节一致，SHA-256 为 `3e0f24b157b84ca959de4d5578044cb28f22b3162eba9c132964b573e3d4140b`。

这补齐了发送应用从可公开给「文件」的目录提供 ODT 文件表征的场景。此前发送应用仅从私有临时目录提供的文件表征仍有失败记录，实体签名设备仍待验收。

### SYS-02 iPad 阅读数据的原生合并确认面板（2026-12-08）

在 iPadOS 26.4 的一轮测试中，独立应用通过系统文件协调写入 Windows v1 JSON，SeaReader 的选择器收到文件并显示确认，但点旧弹出菜单的「合并到本机」后未写入设置。合并预览改为独立原生面板，保留原匹配摘要、取消和确认动作；文件选择器关闭后再预览，确认面板关闭后再显示合并结果。

在 iPad Pro M4 的 Release 模拟器，用仅限临时测试构建的应用内 JSON 入口分别点按取消和确认。取消未出现合并提示；确认弹出成功提示，结束进程后读取到已保存的 EPUB 连续滚动设置。使用独立文件提供器重跑真实选择器时，iPadOS 26.4 再次收到 `-1005`，没有进入新版确认面板。本轮覆盖导入文件已交付后的原生确认与保存，完整系统文件导入仍待复验。

补测使用 `6e2518b` 的 Release 模拟器源码。iOS 18.1 iPhone 16 Pro 与 iPadOS 26.4 iPad Pro 11 英寸 M4 均从系统打开同一份 [英文 EPUB](native/tests/FormatFeed/epub-exchange/en.epub)，校验入库文件 SHA-256 `0365bbe91b0154f1b0bf8337405c1ef7f055311d792dacee1fbf8bdf3423a735`，并在隔离书库清空打开原书时产生的初始阅读状态。临时构建从应用内将 [Android 导出的 Windows v1 JSON](native/tests/FormatFeed/epub-exchange/from-android.json) 交给正式解析入口，增加 EPUB 连续滚动偏好后逐端点按原生面板。

- 两端取消后，结束进程再检查书库索引，内容与测试前一致，也未写入 EPUB 默认布局。确认后均显示合并成功，阅读位置和唯一书签保存到第二章原文「English closing marker.」对应的 UTF-16 偏移 4124，两端入库原书字节均保持一致。
- iPad 确认后重新启动主应用，书签、阅读位置和 EPUB 连续滚动偏好均保留。iPhone 在关闭成功提示后立即由测试结束进程，书签与阅读位置已写入，但读取磁盘偏好时缺少 EPUB 默认布局，未达到同一重启验收条件。需要区分正常退出与立即强制结束进程时的偏好持久化表现。
- 此次使用临时 JSON 交付入口，系统文档选择器的完整往返仍待复验。

iOS 18.1 iPhone 16 Pro 随后以同一产品代码补跑仅含 EPUB 连续滚动偏好的 Windows v1 JSON。临时诊断从正式合并面板确认后，在当前进程读取到「连续滚动」；按系统主屏幕键切到后台后返回，结束进程并冷启动，再次从应用读到同值，磁盘偏好也一致。常规后台和重启路径通过。此前确认后被立即终止时的落盘缺口仍保留，完整系统文件往返仍待复验。

再次使用 iOS 18.1 iPhone 16 Pro 原生 Release 和独立文件提供应用。发送应用通过系统文件协调器写入 Documents，测试核对该 JSON 与归档样本逐字节一致。系统选择器显示了正确文件名、类型和 380 字节大小，但点按文件名后仍停留在「文件」界面，25 秒内未进入合并确认。本轮系统日志没有捕获此前的本地提供器 `-1005`，因此只记录文件名点按未完成交接。临时测试和模拟器已清理。

### SYS-02 Android 经系统文件选择器合并 iOS 导出的 EPUB 阅读数据（2026-12-08）

在隔离的 Android 15 Pixel 6 模拟器安装 Release APK `19f554a719fb28278081928a040520984591d9a85950768a48863afd42be8e8f`，测试签名不改变包内文件。经系统文件选择器导入[英文 EPUB](native/tests/FormatFeed/epub-exchange/en.epub)，保留尚未打开的初始状态，再从「设置 → 阅读数据交换」打开系统文件选择器并选中 [iOS 导出的 Windows v1 JSON](native/tests/FormatFeed/epub-exchange/from-ios.json)。

两次预览都匹配 1 本，缺少原书及无法定位均为 0。第一次取消，书库中的阅读位置、书签和原书 SHA-256 与导入前一致。第二次确认，在显示成功提示后强制停止应用，SQLite 已保留阅读位置与唯一书签，均为应用内部页索引 7、原文偏移 339。冷启动从书库打开原书，原生读区显示第二章的「English closing marker.」。原书 SHA-256 始终为 `0365bbe91b0154f1b0bf8337405c1ef7f055311d792dacee1fbf8bdf3423a735`。临时设备、签名和数据库副本随测试清理。

自动复验在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 上均通过，书库中保存的页索引和原文偏移一致。将 `SEAREADER_RELEASE_APK` 指向待测未签名 APK 即可复跑。脚本用模拟器的测试权限只读核对 Release 书库。

```bash
scripts/with-scratch.sh python3 -B native/tests/verify_android_multilingual.py --epub-system-exchange-only --device both --apk "$SEAREADER_RELEASE_APK"
```

### Apple Release 十二份样书复测（2026-12-08）

iOS／iPadOS 18.1 的 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 均以生产源码 `b84d1cf` 构建原生 Release。两台设备安装的可执行文件 SHA-256 均为 `53d7a4dd7c4ee9a5513ef8770acfab9c89bf78e074e450e56a76c4691567ad41`。两端各经系统文件入口导入 12 本并核对原件哈希。每本均通过开篇、章节跳转和返回原位、末页原文及进程终止后恢复末页。

| 专项样书 | iPhone 冷启动恢复 | iPad 冷启动恢复 |
| --- | --- | --- |
| 繁体 Big5 TXT | 第 16 页，第二章「歸帆」 | 第 9–10 页，第二章「歸帆」 |
| 日文竖排 EPUB | 第 16 页，原书第 23 页 | 第 7–8 页，原书第 23 页 |
| 阿拉伯文 RTL TXT | 第 20 页，阿拉伯文第二章原文 | 第 9–10 页，阿拉伯文第二章原文 |
| 阿拉伯文 RTL EPUB | 第 16 页，阿拉伯文第二章原文 | 第 7–8 页，阿拉伯文第二章原文 |

两端各通过 TXT／EPUB 选字、保存高亮、重开、删除和再次重开。iPhone 使用英文界面，iPad 使用日文界面。复跑命令为 `scripts/with-scratch.sh python3 -B native/tests/verify_apple_multilingual.py --device both`。本轮为模拟器实测，实体设备与正式签名安装仍待验收。

### RD-02／SYS-01 iPadOS 26.4 系统平铺复测（2026-12-08）

iPad Pro 11 英寸 M4 的 iPadOS 26.4 模拟器使用 `4073312` 源码构建原生 Release，安装的可执行文件 SHA-256 为 `a6fc4ce9437d9eb195dde6c30887aae7d456f7ee7df039ce5f0ead7b5d9d3bd4`。经系统文件入口导入日文竖排 EPUB 和阿拉伯文 RTL TXT，并校验两份入库样书的 SHA-256。通过系统 Dock 和窗口控件与 Safari 并排，再恢复全屏。两组窗口宽度都为 834→412→834 pt。

日文竖排 EPUB 在全屏、窄窗及恢复全屏后均显示第二章同一段原文。阿拉伯文 TXT 在窄窗重新分页后，正文仍显示第二章标题，恢复全屏后重新显示原开篇句。两组均通过进度与正文检查，实体平板待验收。复跑命令为 `scripts/with-scratch.sh python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only`。

### SYS-02 Android 损坏阅读数据文件拒绝（2026-12-08）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 模拟器均用 Release APK `19f554a7…` 经系统文件选择器导入一份截断的 Windows v1 JSON。两端均显示「无法导入阅读数据」对应的英文错误对话框，以及选择有效 SeaReader JSON 的提示。确认提示后强制停止应用，核对刚导入的 iOS 书签、阅读位置和 EPUB 原件哈希均保持一致。随后冷启动并从书库打开原书，两端仍恢复到第二章的「English closing marker.」。该失败路径已加入 `--epub-system-exchange-only`。临时模拟器和输出已清理。

同一回归在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 上增加重复合并验证。先从合并恢复的第二章目标句通过阅读进度跳到第一页，确认正文显示「English opening marker.」，再通过系统文件选择器重新合并同一份 iOS JSON。两端的 SQLite 均保留新保存的本机位置与原来唯一的第二章书签，原书 SHA-256 保持一致。再次冷启动仍显示第一页的原句，两台隔离模拟器均通过。

### SYS-01c iOS 设置中的独立图片文字识别（2026-12-08）

在 iOS 设置新增「图片文字识别」，通过系统文件选择器选图，沿用 Vision 的语言选择和后台识别。识别文字可编辑和复制。图片按方向信息转换后再识别，长边最多 2200 像素，结果留在当前工具面板。支持简中、英语和日语界面。

iPhone 16 Pro 的 iOS 18.1 模拟器通过 Release OCR XCTest。独立 PNG 正文、空白图片和截断 PNG 均得到对应结果，原有扫描 PDF／CBZ／AZW4 的 OCR 和书内持久化回归通过。系统选图到复制的完整界面路径以及 Android 设置入口仍待补验。

补跑 `089581d` 的 iOS 原生 Release 界面。独立送样应用通过系统「文件」发布三张 PNG。iPadOS 26.4 的 iPad Pro M4 从设置依次选取三张图，正常图显示可编辑的「SILVER LIGHTHOUSE」并可点按复制；空白和截断图片分别显示对应提示，两者均未提供复制按钮。iOS 18.1 的 iPhone 16 Pro 同样从系统选中正常图并点按复制。第二次选取空白图，系统选择器仍停留在「文件」界面，保留上一次识别结果，该轮未触发空白图片识别，后续截断图片用例也未执行。iPhone 的两个错误分支已有独立 OCR XCTest 覆盖，系统交接路径仍待复验。两端均未回读剪贴板，临时构建、送样应用及模拟器已清理。

同一设置入口在 iPadOS 26.4 iPad Pro M4 上补验复制。使用 `f6e64ee` 的 Release 模拟器构建，从系统「文件」选中测试 PNG，看到 OCR 文本后点按「复制」。将模拟器剪贴板预先置入不同的测试文字，点按后用 `simctl pbpaste` 确认内容精确替换为「SILVER LIGHTHOUSE」。测试未使用设备上已有的内容。

### SYS-01c Android 设置中的独立图片文字识别（2026-12-08）

Android 设置新增「图片文字识别」，选择识别语言后通过系统文件选择器打开图片。应用用现有的 ML Kit 在后台识别，将结果放入可编辑文字框并提供复制操作。关闭结果面板会忽略尚未完成的结果。Android 9 及以上按图片方向解码，长边最多 2200 像素。Android 8 使用 ML Kit 的兼容文件解码。三套界面文案随应用语言切换。

Android 15 Pixel 6 和 Android 8.0 Pixel 2 的隔离模拟器用同一 Release APK `822bdea461e5f876533114227848328ae7f162693d8e9c794d48fe8189ab23d4` 经原生设置和系统文件选择器各跑三组。两端都从正常 PNG 识别出「SILVER LIGHTHOUSE」，显示可编辑结果并可点按复制。空白 PNG 显示未识别到文字，截断 PNG 显示识别失败，两者的复制按钮均禁用。未从剪贴板回读内容。临时构建、签名、样图和模拟器已清理。

### 含图片文字识别的移动端发布候选（2026-12-08）

基于 `48bccbd` 重建 0.1.0（1）未签名归档。

| 产物 | SHA-256 |
| --- | --- |
| iOS 应用 ZIP | `c887ac94a76599ebd422a03e6fd929177bd8f559f40ff0ad30fe19c42f16e5fc` |
| iOS IPA | `2068707a61d1a428fba939f47d62078864c52b395266c4b2b8a18459a8557e90` |
| Android APK | `822bdea461e5f876533114227848328ae7f162693d8e9c794d48fe8189ab23d4` |
| Android AAB | `98ce6e4f8ab871def72d4ccaf78daef5e9748bec6497a27ad648901570853c7d` |

iOS 两个归档的 18 个应用文件逐字节一致，主应用与分享扩展均为 arm64，最低系统版本 18.0。核对了 10 类文档声明和简中、英语、日语资源，另从 IPA 确认三种语言的图片 OCR 文案。Android 两份归档通过 ZIP 完整性及 SHA-256 校验，APK 通过 16 KB 打包对齐，且与 Android 8.0／15 图片 OCR 实测所用的 APK 哈希一致。

Android Studio 自带的 JBR 17.0.7 在本机运行 lint 时于 ARM64 JVM 的 OSR 编译路径中崩溃。此次仅对打包命令设置 `JAVA_TOOL_OPTIONS=-XX:-UseOnStackReplacement`，成功运行完整 Release lint，结果为 0 错误、115 项警告。iOS 实体安装和 Android AAB 的正式签名分发仍待验收。

### Android 图片 OCR 发布候选的阅读回归（2026-12-08）

用重建的 Release APK `822bdea461e5f876533114227848328ae7f162693d8e9c794d48fe8189ab23d4`，在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 上各跑 12 份 TXT／EPUB，合计 24／24 通过。每本通过系统文件选择器导入，核对开篇和末段，删除下载原件并结束进程，再从书库核对同一末页及末段。

| 样书 | Pixel 6 冷启动 | Pixel Tablet 冷启动 |
| --- | --- | --- |
| 繁体 Big5 TXT | 14／14 | 13–14／14 |
| 日文竖排 EPUB | 14／14 | 10／10 |
| 阿拉伯文 RTL TXT | 17／17 | 13–14／14 |
| 阿拉伯文 RTL EPUB | 14／14 | 9–10／10 |

同一 APK 的 Android 8.0 Pixel 2 通用原生仪器回归通过，覆盖书库、阅读交换、编码、竖排及 PDF／CBZ／AZW4 页内 OCR。首次运行在测试包缺少 `epub-default-from-ios.json` 时中止，补齐 `--native-only` 的样本准备逻辑后重跑通过。此次未在 16 KB 运行时重测新版 APK，本机缺少该系统镜像。临时构建、签名和模拟器已清理。

### SYS-01c iPhone 从系统照片选择并复制识别结果（2026-12-08）

iOS 设置的「图片文字识别」同时提供系统文件与照片选择器。照片选择只交付用户选中的项目，采用与文件入口相同的缩图、方向处理和 Vision 识别。识别任务取消时清除待处理照片。

在 iOS 18.1 的 iPhone 16 Pro Release 模拟器向系统照片库注入测试 PNG，从设置进入照片选择器，选中这张图后看到可编辑的「SILVER LIGHTHOUSE」，点按复制并用 `simctl pbpaste` 回读，内容与识别结果一致。本轮覆盖 iPhone 的系统照片入口，系统「文件」重复交接和实体设备仍待验收。临时样图、构建与模拟器已清理。

从 `ed7bccc` 重新构建含照片入口的 iOS 0.1.0（1）未签名包。ZIP SHA-256 为 `fb4ad950364464674e1a76f886e3790a62be0b6eda507a0f102338b537f82b46`，IPA 为 `df3ae62d78ee4e3b39af6dbfa231fb4caa149cc63699b8c42f9efd77dd948bc4`。两份归档的 18 个应用文件一致，三种语言的照片入口文案均已打包。主程序与分享扩展均为 arm64、最低 iOS 18.0，10 类文档声明通过核对。同期 iOS 18.1 iPhone Release 的 `MobileOCRTests` 重跑通过，覆盖文件图片、空白和截断图片以及书内扫描 PDF／CBZ／AZW4。此轮未连接实体设备，签名身份检查为 0。

### SYS-01c Android 8 大图取样和方向（2026-12-08）

旧系统的图片 OCR 改为先读取图片尺寸，再按比例取样解码，将送入识别的图片长边限制在 2200 像素以内。沿用 CBZ 的 EXIF 方向处理，覆盖旋转与镜像。Android 8.0 Pixel 2 的 Release 仪器回归用一张 3000×4600 的旋转 JPEG，核对解码后的尺寸与方向、识别出「SILVER LIGHTHOUSE」，并复跑原有 CBZ 和 PDF／CBZ／AZW4 页内 OCR。测试构建使用单次 Gradle JVM，退出后随临时工程清理。

该 Release APK SHA-256 为 `648a39ab3c7af5013f6c330b1cc6a36c45ec9eaa62093cb4cac2e9134d22d897`，与 Android 8.0 实测包一致。AAB SHA-256 为 `33eeedcf786f0e87b4da6cdd749d07bd46ba5826bbf595e1c11638576c357d70`。两份归档完整性和 APK 16 KB 打包对齐已核对，Release lint 为 0 错误、115 项警告。

同一 APK 在 Android 15 Pixel 6 模拟器也通过 `--native-only` 回归。大图用例实测 Android 15 的 ImageDecoder 路径，确认解码结果长边不超过 2200 像素、应用 EXIF 方向后为正确横向，并识别出目标句。原生回归同时通过阅读交换、竖排、旧编码、固定页缩放及书内 OCR。临时设备和构建已清理。

### Android 最新 AAB 拆分安装与阅读数据交换（2026-12-08）

AAB `33eeedcf786f0e87b4da6cdd749d07bd46ba5826bbf595e1c11638576c357d70` 通过 bundletool 1.17.2 校验。在 Android 15 Pixel 6 隔离模拟器以临时证书安装基础、ARM64 和 xxhdpi 三个拆分包，并逐个核对安装后的 SHA-256。通过系统文件选择器导入英文 EPUB 和 iOS 阅读数据，取消、确认、拒绝截断 JSON、重复合并和冷启动均通过。首次确认后的书签与阅读位置均指向应用页索引 7、原文偏移 339，重复合并保留后来选择的本机位置。

从该 AAB 提取 ARM64 与 x86_64 的 ML Kit OCR 和翻译库，四个 ELF 文件的全部 LOAD 段通过 16 KB 对齐检查。此轮为静态对齐和标准 Android 15 拆分安装实测，未运行最新包的 16 KB 模拟器。临时拆分包、签名、样书副本和模拟器已清理。

### Android 最新 AAB 的 16 KB 运行回归（2026-12-08）

在临时 SDK 安装 Google APIs ARM64 16 KB 镜像 revision 5，Android 15 Pixel 6 模拟器实际报告页大小 16,384 字节。AAB `33eeedcf786f0e87b4da6cdd749d07bd46ba5826bbf595e1c11638576c357d70` 经 bundletool 1.17.2 生成并安装基础、ARM64、xxhdpi 三个拆分包，设备侧哈希均与生成包一致。测试仪器 APK 的增量安装被镜像拒绝，ADB 自动回退到流式安装后继续。

`--native-only` 在该运行环境通过，覆盖阅读数据交换、TXT 旧编码和标注锚点、日文竖排 EPUB、固定页缩放、旋转大图文字识别、PDF／CBZ／AZW4 页内 OCR 等。此次是 16 KB 拆分包的原生回归，十二份样书的逐本系统导入和冷启动记录见对应旧版 AAB 与新版 APK 条目。临时 SDK、系统镜像、拆分包、签名和模拟器均已清理，正式签名和实体设备仍待验收。

同一 AAB 在 16 KB 镜像上另以 `--cold-only` 通过十二份多语言样书。逐本从系统「文件」导入并核对开篇、末页与末段，删除下载原件并结束进程后，从书库冷启动恢复同一末页和末段。繁体 Big5 TXT 为第 15／15 页，日文竖排 EPUB 为第 14／14 页，阿拉伯文 RTL TXT 和 EPUB 分别为第 18／18 页和第 14／14 页。三份拆分包再次通过安装侧 SHA-256 核对，本轮临时 SDK 和模拟器已清理。

### RD-01 iOS／iPadOS 26.4 页缘翻页和横竖混排复测（2026-12-08）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 模拟器用 `88023f5` 源码构建 Release。两端经系统文件入口各导入 7 份样书并核对 SHA-256，安装可执行文件哈希均为 `696486bd688d38d5a96f764def153c3a7f672b9b398b7f198ee88047c397f45c`。iPhone 以单页、iPad 以双页验证三份日文竖排 EPUB、两份横竖混排 EPUB、阿拉伯文 RTL EPUB 和英文 TXT。

两端各 7／7 通过。分别核对页缘前进和返回、选字后首次点页缘关闭选区，以及混排 EPUB 两章的滑动方向和返回原文。日文右起竖排与阿拉伯文 EPUB 在 iPhone 上均由第 1 页前进到第 2 页，在 iPad 上由第 1–2 页前进到第 3–4 页，两端均返回开篇。临时构建和设备已清理，实体触控仍待验收。复跑命令为 `scripts/with-scratch.sh python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --direction-only`。

### SYS-01c iOS 相册大图文件传输（2026-12-08）

原生照片选择器改用 Core Transferable 文件表征，在系统交付文件期间生成长边最多 2200 像素的缩图，再交给 Vision。相册与文件入口共用方向处理和缩图代码，应用无须另存原图。

在 iOS 18.1 iPhone 16 Pro Release 模拟器，从系统照片选择器识别 5000×3000 JPEG。结果与系统剪贴板均为「SILVER LIGHTHOUSE」，在应用数据容器按大小和 SHA-256 检查未发现与原图逐字节一致的副本。临时构建、样图和模拟器已清理。

同一源码重建未签名 iOS 0.1.0（1），两份归档的 18 个应用文件一致，主应用与分享扩展均为 arm64、最低 iOS 18.0。ZIP SHA-256 为 `023db1a6d0594a4c432f6106aff93ba741332d61446ae5eba941cedc05214bf8`，IPA 为 `0eaf6b6064b45a116312db7701db4f0d23befb0fda6a485eed8667b26b43b7e3`。真机及正式签名仍待验收。

### SYS-02 iPhone Safari 下载作为阅读数据来源（2026-12-08）

用 `6135556` 的未修改 Release 源码，在 iOS 18.1 隔离模拟器用 Safari 从本机 HTTP 服务请求有效的 Windows v1 JSON 附件。服务端收到附件请求，但 SeaReader 的系统选择器在「我的 iPhone」显示为空，本轮没有可选取的下载文件，也未进入合并预览。此结果只确认下载来源尚未准备成功，不能归因于 SeaReader 解析或合并。临时服务、构建及模拟器已清理。

### RD-02 iOS／iPadOS 26.4 原文查找和本地数字回归（2026-12-08）

用 `56144f2` 源码在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 模拟器运行 Release，两台安装的可执行文件 SHA-256 均为 `45eea58a667110aed431b799913917aa3a799a222c308f27c4c2dce55667c936`。各从系统文件入口导入日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB，逐本核对原件哈希。

六组原文查找均通过。匹配文字和截图中的查找标记在旋转及返回命中位置时仍可见，回到开篇后取样未检出查找标记。两台设备均在阿拉伯文 TXT 验证阿拉伯-印度数字，在阿拉伯文 EPUB 验证波斯数字，跳至末页后可返回原页。复跑命令为 `scripts/with-scratch.sh python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --search-only`。临时构建和设备已清理，真机仍待验收。

同一 iOS 18.1 模拟器流程的单文件诊断核对了测试提供应用中文件原件，发现系统选择器从「最近项目」启动时，测试可能在「浏览」标签出现前就查找本机位置。修正自动化等待并重跑正式 `--epub-exchange-only` 后，测试进入提供应用目录并点选有效 JSON，但系统选择器仍未关闭。模拟器日志确认 `fileproviderd` 在从 LocalStorage 获取文件 URL 时返回 `NSFileProviderErrorDomain -1005`。本轮未进入合并面板，iPhone 系统导入仍待真机或其他文件提供器验证。临时构建和设备已清理。

### VIS-02 iOS／iPadOS 26.4 系统深浅外观与独立纸色复测（2026-12-08）

从 `f08068a` 构建 Release，在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 模拟器各导入日文竖排 EPUB 与阿拉伯文 RTL TXT，核对原书哈希。两端安装的可执行文件 SHA-256 均为 `fc17aac57f5c5f85588642d48f57f0a4f0819c4061ffd3a904ab96b2aa415b4f`。

四组样书均通过浅色、系统深色、手动护眼、系统切回浅色后保留护眼、恢复跟随五个阶段。每阶段采样实际读区纸色，核对原文和阅读位置。复跑命令为 `scripts/with-scratch.sh python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-theme-only`。临时设备和构建已清理，实体设备待验收。

### VIS-02／SYS-01 当前 Android Release 换纸色与正文无障碍复测（2026-12-08）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 的隔离模拟器使用 Release APK `648a39ab3c7af5013f6c330b1cc6a36c45ec9eaa62093cb4cac2e9134d22d897` 运行 `--theme-accessibility-only`。两端针对日文竖排 EPUB 和阿拉伯文 RTL TXT，各通过浅色、系统深色、手动护眼、系统切回浅色仍保持护眼及恢复跟随，共 20／20 个阶段。持续连接 UiAutomation，同时核对可见原文节点、阅读位置和实际纸色像素。该结果覆盖自动化无障碍节点，TalkBack 播报和实体设备仍待验收。临时设备、签名和构建文件已清理。

### SYS-02 当前 iPhone／iPad 系统导出与 macOS 解析回读（2026-12-08）

iOS／iPadOS 18.1 的 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 以 `51a02d0` 源码构建 Release，各导入一份英文 EPUB，再通过系统导出面板将阅读数据保存到临时应用的 Documents。iPhone 首轮测试在选择文件夹前查找保存按钮超时。将测试步骤改为先选目录、再点按保存后，iPhone 重跑通过。

两份实际写出的文件都通过 macOS 共用的 Windows v1 解析器验证。导出的书籍标识与原 EPUB SHA-256 相同，默认 EPUB 布局均为 `scroll`。iPad JSON SHA-256 为 `a564891fafe89c52a9edf55eaafe3cb0213deabdc04bab37001183b334e42b27`，iPhone JSON 为 `cdc6fea81433c0a1ff1256582d4e098f67a862ca51f478e4846600d2949b8d09`。两端均通过阅读器切到单页后重开的回归。本轮覆盖系统导出和桌面解析，iOS 系统导入仍有文件提供器交接缺口。临时文件和设备已清理。

### iOS／iPadOS 从分享面板接收阅读数据（2026-12-08）

系统分享扩展识别 JSON 类型或带 `.json` 文件扩展名的附件，将其暂存在独立的阅读数据收件箱。系统文件选择器仍可使用。SeaReader 的「设置 → 阅读数据交换」列出共享文件，经现有 Windows v1 校验和匹配书目确认后，才会合并到本机。取消保留共享文件，成功合并清除已处理的单份副本。

iPhone 16 Pro 的 iOS 18.1 Release 模拟器运行 `MobileLibraryTests` 中的 `testSharedReadingDataCanBeParsedAndRemovedIndividually` 和 `testSharePublishesReadableFilesAndRejectsUnreadableOrOversizedAttachments`，2／2 通过。测试用 JSON 类型的 `NSItemProvider` 提供真实文件，验证共享暂存、Windows v1 解析、截断 JSON 拒绝及逐份删除。普通 EPUB 分享回归验证暂存、入库，以及拒绝无法访问和超限的文件。arm64 未签名构建通过主应用和扩展结构、JSON 分享类型、三种界面语言及两个归档内文件一致性校验。IPA SHA-256 为 `e8a18ef407bb70cc0ab61ab6e5cf22980abc8e033a4250966e781b084e901e25`。系统分享面板到 App Group 的交接、应用内实际点按确认及签名真机仍待端到端验收。本次临时模拟器、构建和测试结果包已清理。

#### 系统分享面板端到端复测（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器各通过一次 Release 端到端流程。独立 UIKit 发送应用从自己的 Documents 目录，仅以 `public.json` 文件表征打开系统分享面板。两端均选择 SeaReader，看到扩展的接收成功提示，在主应用中打开已共享文件。取消后仍可重新打开，确认合并后共享副本移除。随后打开英文 EPUB，排版面板显示连续滚动；按 Home 切到后台，主机从两台设备的偏好文件读出同一 EPUB 布局。首次用立即终止进程替代后台操作时，主机读盘验证失败。正式签名实体设备和立即强制终止后的持久化仍待验收。

复跑命令为 `python3 -B native/tests/verify_apple_multilingual.py --shared-exchange-only`。两端安装的 Release 可执行文件 SHA-256 均为 `7406a6b5d93493062a753706be26c71d05fd1763ad6cb1c93cdbe059bfb4c08b`，模拟器使用临时 App Group 签名。发送应用、模拟器、构建中间文件及 XCTest 结果包已自动清理。

#### 合并确认后立即结束进程（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 Release 模拟器各通过一次。XCUITest 从系统分享面板导入 Windows v1 JSON，等「已合并阅读数据」出现后，不点「好」也不先切后台，立即结束 SeaReader 进程并重新启动。两端重开后共享副本已移除，打开英文 EPUB 时排版面板仍显示「连续滚动」。随后正常进入后台，主机也从两个偏好文件读出该设置。此前只在终止后读取偏好文件的尝试未通过，本次直接验证了应用重开后的结果。模拟器可执行文件 SHA-256 均为 `03322a67832f8b5d4b4224cf51bd7d8ed535940a8c2138d5f146ad9f92a7c2cd`。

可用 `python3 -B native/tests/verify_apple_multilingual.py --shared-exchange-cold-only` 复跑。临时模拟器、发送应用及构建和测试结果包已自动清理。正式签名真机与确认消息出现前的强制终止仍待验证。

#### 系统分享收到损坏的阅读数据（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 iOS／iPadOS 18.1 Release 模拟器先通过系统分享合并有效 Windows v1 JSON，再用同一个发送应用分享截断的 JSON。两端打开坏文件均看到 JSON 错误，未进入合并页。关闭提示后该文件仍可在收件箱中单独删除。打开英文 EPUB 验证先前导入的连续滚动设置仍生效。主机另核对书库只有原书，原件与样书逐字节一致，后台偏好文件仍保留该布局。两端各通过一次，安装的 Release 可执行文件 SHA-256 均为 `bcde4c6738bafa5da93c5a4691582c8654f5056c0187cc526b713a04c6cc99c6`。

可用 `python3 -B native/tests/verify_apple_multilingual.py --shared-exchange-invalid-only` 复跑。临时模拟器、发送应用及测试产物已自动清理。

### Android 14 平板当前 APK 十二份样书复测（2026-12-08）

Android 14 Pixel Tablet 使用 Release APK `648a39ab3c7af5013f6c330b1cc6a36c45ec9eaa62093cb4cac2e9134d22d897`。十二份样书全通过系统文件导入及冷启动复测。逐本核对开篇和末段，删除下载原件并结束进程后，从书库恢复同一末页和末段。繁体 Big5 TXT 恢复到第 13–14／14 页，日文竖排 EPUB 恢复到第 10／10 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复到第 13–14／14 页和 9–10／10 页。[运行记录](native/tests/mobile-current-tablet-2026-12-08.log)


### 当前 Windows 便携包十二份样书实测（2026-12-08）

Windows Server 2025 x64 托管桌面从 `bc63f9f` 构建 Release 便携包，使用当前临时中间文件规则。归档 SHA-256 为 `2af38312be467a174851e1d735ecfb9eccf8310492ee1326e6f1352ed7125f0c`。原生窗口实测十二份共享样书全部通过开篇、第二章、末段及冷重开末段。包含繁体 Big5 TXT、日文右起竖排 EPUB、阿拉伯文 TXT 与 RTL EPUB。作业的打包和多语言步骤均成功。[Windows 原生运行日志](https://github.com/matthewdailytools/seareader/actions/runs/48060638103/job/147457498024)


### 当前 iPhone／iPad Release 十二份样书复测（2026-12-08）

iPhone 16 Pro 与 iPad Pro 11 英寸（M4）均运行 iOS／iPadOS 18.1。以 `ac4fc3a` 构建的两个已安装 Release 可执行文件 SHA-256 均为 `34ae89a3ec318ae83eaed6535876a5e60a209472e056a620008a768d0ddf1f94`。系统入口导入后，逐本比对原件 SHA-256，验证开篇、章节跳转、返回原位、末段及进程终止后同页恢复。每台设备 12／12。两端各另通过 TXT 和 EPUB 触屏选字、高亮保存、重开、删除及再次重开。日文右起竖排 EPUB 两端冷重开均显示原书第 23 页。繁体 Big5 TXT 和阿拉伯文 TXT／EPUB 的末页见逐本日志。临时模拟器、样书和构建产物已清理。[本轮运行记录](native/tests/mobile-current-apple-2026-12-08.log)

### SYS-01 iPadOS 阅读器 ⌘F 焦点修复（2026-12-08）

在 iPad Pro 11 英寸（M4）的 iPadOS 18.1 Release 模拟器上，XCUITest 注入 ⌘F，复现打开英文 EPUB 后无法调出查找的问题。SwiftUI 焦点试验未通过并已撤回。修复在 iPad 阅读器给 UIKit 键盘命令保留一个响应器，分页重建正文时仍可接收命令，关闭阅读面板后重新取得键盘焦点。

最终测试通过 ⌘F 打开查找，触控关闭并核对原页，触控向前翻页、返回原页，再次用 ⌘F 打开查找。Release 可执行文件 SHA-256 为 `c9d578da0d6a554462bb02462bd5dca01eb7c1176ffe0ae29544aecb71abe9fa`。可用 `python3 -B native/tests/verify_apple_multilingual.py --hardware-keyboard-only --device ipad` 复跑。模拟器注入 Escape 和 Page Down 的试验仍未通过，未计入通过结果。实体键盘仍待实测。临时模拟器、样书和构建文件已自动清理。

### SYS-01／SYS-02 iOS 阅读数据校验错误本地化（2026-12-08）

Windows v1 文件的 JSON 语法可正确解析时，重复书目或无效书籍引用可能在英语、日语界面显示中文详情。补齐语义校验的英文和日文资源，包括书目、阅读位置、重读、收藏、排序及偏好字段。iPhone 16 Pro 的 iOS 18.1 Release XCTest 跑完阅读数据交换测试集，新增用例用两份语法有效的 JSON 触发重复书目和缺失书籍引用，从实际应用的英语与日语资源包核对完整错误文案。此次验证解析及文案生成，未在两语系统弹窗中重新点按。

arm64 未签名候选包已重建，校验主应用和扩展、10 种文档类型、三种界面语言及两个归档内的 18 个文件。IPA SHA-256 为 `8b115a93b149ca7ad8f6ac01e27339d1a2577e7a61d364d56152e7819da2e0e4`。临时模拟器和构建文件已清理。

iPadOS 18.1 另复查 Page Down。UIKit 试验直接处理硬件键码，XCUITest 注入 Page Down 后页码仍未变化，试验改动已撤回。该结果仍无法区分模拟器事件传递和实体键盘行为，Page Down 与 Escape 保留待验收。

### SYS-02 Apple 分享仅提供文件 URL（2026-12-08）

发送应用只注册 `public.file-url` 且没有建议文件名时，原扩展会把 JSON 附件送入书籍收件箱。扩展现在先在临时目录复制附件，再用提供方类型、建议文件名和实际复制后的文件扩展名决定收件箱。混合分享保留分流，单次分享结束后清除临时副本。

iPhone 16 Pro 的 iOS 18.1 Release XCTest 通过三组分享回归。新增用例用两个只注册文件 URL 的附件分享 `Reading.JSON` 和 TXT，验证分别进入阅读数据和图书收件箱，JSON 可被 Windows v1 解析器读取，TXT 原件字节一致。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 Release 模拟器另从独立发送应用的系统分享面板接收只注册文件 URL 的 JSON。两端均通过取消、重新打开、确认合并、清除暂存及立即结束进程后的 EPUB 布局恢复。可复跑 `python3 -B native/tests/verify_apple_multilingual.py --shared-exchange-cold-only`。两端安装的可执行文件 SHA-256 均为 `dfe99d5f9638170eda8dd5338fd5a59bd46f423f476c6f395137a8dcd62dd17c`。

arm64 未签名 IPA 已重建，SHA-256 为 `2731ea054334310cf4598338a6ef76db45da7545b4bbc56f72657d942cd76b04`。主应用、扩展与两个归档内的 18 个文件通过校验。临时模拟器、发送应用和构建产物已清理，正式签名真机仍待验收。

### SYS-02 Apple 分享阅读数据大小上限（2026-12-08）

分享扩展在复制附件时对已识别的阅读数据 JSON 执行 64 MiB 上限，与 iOS 的 Windows v1 解析器共用该值。明确声明 JSON 类型、建议文件名为 JSON 和只提供实际文件 URL 的附件均受限。超限附件不进入收件箱，同一批仍可接收有效 JSON 与书籍。图书仍使用 512 MiB 的上限。超限提示提供简中、英语和日语。

iPhone 16 Pro 的 iOS 18.1 Release XCTest 通过三项分享回归。混合夹具同时提供有效 JSON、64 MiB 加 1 字节的 JSON 和有效 TXT，经核对只发布有效附件。iPhone 和 iPad Pro M4 的 18.1 Release 系统分享端到端测试均先合并有效文件，再仅通过文件 URL 发送超限的 `.JSON`。两端都显示 64 MiB 错误，收件箱无超限副本，原书字节和此前合并的 EPUB 布局均保存。复跑命令为 `python3 -B native/tests/verify_apple_multilingual.py --shared-exchange-oversized-only`。

已重新构建 arm64 未签名 IPA，SHA-256 为 `8f68680cef90f6dad81bdc667ec5eb88d6dbfac3b15c6fe5e4f34180fb411367`。两个归档的 18 个文件、文档类型与三语资源校验通过。临时模拟器和构建文件已清理，正式签名真机仍待验收。

### SYS-02 Android 阅读数据导入的大小预检（2026-12-08）

文件提供方通过系统文件选择器报告的附件大小超过 64 MiB 时，Android 在打开输入流前提示超限。未报告可用大小时，读取器仍按同一上限检查实际字节。文件通过校验后才进入合并确认。

Android 15 Pixel 6 和 Android 14 Pixel Tablet 的隔离模拟器均通过 `--epub-system-exchange-only`。两端从系统文件选择器打开 64 MiB 加 1 字节的 JSON，看到大小提示。另复测截断文件、取消、有效合并、重复合并和冷重开。拒绝两个无效文件后，原 EPUB 哈希、书签和续读位置均保持。原合并书签仍对应页索引 7、原文偏移 339。

Release APK、AAB、lint 与归档校验通过。模拟器所用未签名 APK 的 SHA-256 与新归档一致，为 `c6091ed50a2d37f92ba130c584c002685650cc7a5c803afc19e4e028965b1cc1`。新 AAB 的 SHA-256 为 `1fd7d1be8a62d2598162a3268a8db78c0da8d5cc219990617fdbaa5b42c750af`，其 16 KB 模拟器拆分安装见下节。本轮临时模拟器、证书、样书和中间产物已清理。

#### 当前 Android AAB 的 16 KB 拆分安装与交换复验（2026-12-08）

Android 15 Pixel 6 模拟器使用临时 SDK 中的 Google APIs ARM64 16 KB 镜像，设备报告页大小为 16,384 字节。AAB `1fd7d1be8a62d2598162a3268a8db78c0da8d5cc219990617fdbaa5b42c750af` 经本机 Android 构建缓存中的 Bundletool 1.17.2 校验、签名及拆分。三个设备拆分包通过 16 KB ZIP 对齐检查，安装后逐包比对 SHA-256。

| 拆分包 | SHA-256 |
| --- | --- |
| 基础包 | `642d14491a12557a1f4253489088e6ddc69e40dca23fa921d1dd96a5aefe82f8` |
| ARM64 | `088387e97b485c32258f82bfec3db6753acdce5c7e3d5342b562bcb2e9c1b63d` |
| xxhdpi | `bf40690e3a5398ee7b6045df68d4a873d7ceb4d079212d39887ee9579dde7b90` |

测试仪器 APK 被拒绝增量安装后由 ADB 回退为流式安装。拆分安装的应用通过 `--epub-system-exchange-only`。从系统文件入口导入英文 EPUB 和 iOS 数据，取消、确认、拒绝截断 JSON 与超限 JSON、重复合并和冷重开均通过。拒绝无效文件后原书、书签和本机进度不变，有效书签的页索引为 7，原文偏移为 339。临时 SDK、镜像、拆分包、签名、样书和模拟器已清理。此轮覆盖阅读交换，十二份样书的旧版 AAB 记录见上文，正式签名和实体设备仍待验收。

### SYS-02 Android 通用 MIME 阅读数据文件（2026-12-08）

原生文件选择器现在允许选择提供方标为 JSON、纯文本或通用二进制类型的阅读数据。选择后仍按实际 Windows v1 JSON 内容校验，大小上限为 64 MiB，须确认后才合并。导出仍生成 JSON。

Android 15 Pixel 6 和 Android 14 Pixel Tablet 的 Release 模拟器各用系统文件选择器打开同一份内容的 `.txt`、`.json` 和 `.bin` 附件。两端都能从 `.txt` 进入预览并取消，通过 `.json` 合并，再通过 `.bin` 重复合并。重复合并保留后来选择的本机位置和原书签，冷重开恢复正确正文。另验证拒绝截断与超限附件，原 EPUB 字节不变。可复跑 `python3 -B native/tests/verify_android_multilingual.py --device both --epub-system-exchange-only`。

Release lint 和归档校验通过。模拟器所用未签名 APK 与本地候选包 SHA-256 一致，为 `5385f1499bf4a7747a4938673ff6d2cc8d825ad66ee011ff93b478cfcd0e44b2`。新 AAB SHA-256 为 `bdd3a89a50211e308ac050c1c1f424a9d3109dc6789bdb6d2b16497fff7f9a82`。临时模拟器、样书、签名和中间产物已清理。该 AAB 的 16 KB 拆分运行见下节。正式签名真机仍待验收。

### 当前 Android AAB 的 16 KB 分包、多语言续读与通用 MIME（2026-12-08）

源码 `e97afff` 的 AAB SHA-256 为 `bdd3a89a50211e308ac050c1c1f424a9d3109dc6789bdb6d2b16497fff7f9a82`。两轮均使用 Android 15 Pixel 6 隔离模拟器，实际页大小 16,384 字节。每轮从同一 AAB 生成基础、ARM64 和 xxhdpi 拆分包，验证 16 KB ZIP 对齐和安装后的 SHA-256。

第一轮通过系统文件选择器核对 `.txt` 预览取消、`.json` 合并、`.bin` 重复合并和冷重开。拒绝截断或超过 64 MiB 的附件后，原书、书签和阅读位置均保留。第二轮从系统文件入口逐本导入十二份样书，核对开篇、末页与末段。删除下载原件并结束进程后均恢复同一末页及末段。繁体 Big5 TXT 为第 14／14 页，日文竖排 EPUB 为第 14／14 页，阿拉伯文 TXT 与 EPUB 分别为第 17／17 页和第 14／14 页。

两轮分别用 `--epub-system-exchange-only` 与 `--cold-only` 运行，逐包哈希和逐本结果见[运行记录](native/tests/android-current-aab-16kb-2026-12-08.log)。临时 SDK、镜像、证书、拆分包和模拟器已清理。正式签名与实体设备仍待验收。

### 当前 Apple 26.4 横竖混排、页缘及选字复测（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 Release 模拟器各通过七份定向样书。包含日文混排的两种章序、竖排左右栏方向与不同翻页方向、阿拉伯文 RTL EPUB、英文 TXT。两端按原文检查触摸页缘、选字时首次点按、翻页后返回及两种混排的跨章节手势方向。iPhone 使用单页，iPad 使用双页。

iPad 首轮测试把关闭固定目录后的「正在分页」当成原页码，导致稳定页码出现时误报翻页。测试现等待稳定页码，继续核对选区关闭后页码、章节和原文。修正后 iPad 七组均通过。生产代码无需改动。[逐本记录](native/tests/apple-26-4-current-direction-2026-12-08.log)

### 当前 Apple 26.4 日文与阿拉伯文查找复测（2026-12-08）

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）均从系统文件入口导入日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB，核对原件哈希。六组书内查找、旋转、两级返回和正文命中颜色检查通过。返回开篇后，三种样书在两端的命中颜色采样均归零。阿拉伯文 TXT 使用阿拉伯-印度数字，EPUB 使用波斯数字，四组跳至末页及返回原页通过。[逐本运行记录](native/tests/apple-26-4-current-search-2026-12-08.log)

本轮曾并行启动 26.4 十二份全量回归，因可用磁盘降至约 163 MiB 而中止，未计入通过结果。18.1 的十二份全量记录见上文。两项专项所建临时设备和构建均已清理。

### 当前 Apple 26.4 十二份共享样书串行复测（2026-12-08）

源码 `11f4209` 的 Release 构建在 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 模拟器各通过 12／12。逐本核对系统导入哈希、开篇、章节跳转、返回原位、末段以及结束进程后同页恢复。繁体 Big5 TXT 在 iPhone 恢复第 16／16 页，在 iPad 恢复第 9–10／10 页，两端均显示第二章「歸帆」。日文竖排 EPUB 两端均恢复原书第 23 页。阿拉伯文 RTL TXT 与 EPUB 的续读原句及末页见逐本结果。

iPhone 英语、iPad 日语界面各通过 TXT／EPUB 的触屏选字、高亮保存、重开、删除及再次重开。两台模拟器串行运行，各自结束后清理，解决了此前并行运行的磁盘耗尽。临时设备、样书和构建文件已清理。[运行记录](native/tests/apple-26-4-current-multilingual-2026-12-08.log)

### SRC-01／FMT-04 移动端书源无扩展名下载链接（2026-12-08）

iOS/iPadOS、macOS 共用书源解析器与 Android 原生解析器补齐 Windows 基线已识别的 MIME 声明。RSS 和 OPDS 中没有文件扩展名的链接可凭对应声明识别 MOBI、AZW3、FB2 或 CBZ。原本带有效扩展名的链接继续沿用文件名，例如标为 PDF 的 `.AZW4` 原稿保留 AZW4。

iPhone 16 Pro 的 iOS 18.1 Release 书源 XCTest 通过。新增用例从 OPDS 取得无后缀的 MOBI 和 AZW3 链接，测试 URL 提供器以通用二进制发送实际样书。两本书均经下载队列完成下载，预览读出正文，正式入库后重开与预览正文一致。CBZ 和两种 FB2 MIME 别名另在解析层核对。Android 15 Pixel 6 的原生 Release 仪器套件通过。从 RSS 解析无后缀 Kindle 链接，用生成的文件名打开 MOBI 与 AZW3 样书并读出正文，同时核对 FB2、CBZ、AZW4 类型；此次 Android 专项未从 HTTP 下载这两份 Kindle。macOS 共用解析器冒烟通过。

iOS 未签名 IPA SHA-256 为 `9e0f396929a05c8d356cf294b86dae9ef195fe84cad4165477f0fe0aa4c08778`。Android Release lint、APK 与 AAB 归档校验通过。APK SHA-256 为 `f69c157dbbfdd5f0345b738e0f199f590e0b459ea54c5c2b6c38f0669ea75299`，与模拟器测试所用构建一致。AAB SHA-256 为 `2122b3dd5becb67b7553b05a341108459ea7a1a408aff3bfdb804e1bfc72c207`。临时模拟器、样书、签名及构建产物已清理。正式签名真机仍待复测。

### Android 无扩展名 Kindle 书源实际下载（2026-12-09）

用上述 Release APK 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 的原生书源界面各复跑两份样书。RSS enclosure 声明 MOBI，OPDS acquisition 声明 AZW3。服务器只在无扩展名的 URL 上返回 `application/octet-stream`，两端均生成正确的文件名和入库格式。四组均通过 HTTP 下载、预览正文、加入书库、移除下载记录和冷启动后从书库再次打开。用 SHA-256 核对书库副本与 HTTP 响应的书籍原件一致。

较早一轮 Pixel 6 在点 AZW3 的「加入书库」后出现一次系统无响应提示。随后同一 APK 在两次独立手机运行和一次平板运行通过，未取得首次无响应的堆栈，原因待查。新增的复跑脚本会在失败时输出隔离模拟器里可用的应用主线程 ANR 堆栈。

同一 Release APK 另在两台模拟器上验证目录的系统返回入口。首次订阅并打开 RSS 或 OPDS 目录后，发送 Android 系统返回键，核对「订阅」列表重新显示以及刚添加的书源可从列表打开。两端各两组通过，重新打开后的四组下载、预览、入库和冷启动也通过。此次系统返回验证用系统按键，下载入队提示后的返回仍使用目录内的返回控件。

复跑命令为 `python3 -B native/tests/verify_android_multilingual.py --catalog-download-formats-only --apk <未签名APK>`。服务器、样书、测试签名、数据库快照和模拟器均随运行清理。

### Android 书源修复版 AAB 的 16 KB 多语言回归（2026-12-09）

用 bundletool 1.17.2 校验并拆分 AAB `2122b3dd5becb67b7553b05a341108459ea7a1a408aff3bfdb804e1bfc72c207`。Android 15 Pixel 6 隔离模拟器实际报告页大小为 16,384 字节。基础、ARM64 和 xxhdpi 拆分包均通过 16 KB 对齐检查，设备上已安装的三个 APK 与主机生成的拆分文件 SHA-256 一致。测试仪器 APK 增量安装被系统拒绝后，ADB 回退至流式安装。

十二份样书 **12／12** 通过。每本均通过系统文件选择器导入并核对开篇，跳至末页核对末段，结束进程并删除下载目录中的原件，再从书库重开并核对同一页和同一末段。

| 样书 | TXT 冷启动页码 | EPUB 冷启动页码 |
| --- | --- | --- |
| 简体中文 | 14／14 | 11／11 |
| 英语 | 17／17 | 14／14 |
| 韩文 | 14／14 | 11／11 |
| 繁体中文 | 14／14（Big5） | 11／11 |
| 日文 | 14／14 | 14／14（右起竖排） |
| 阿拉伯文 | 17／17（RTL） | 14／14（RTL） |

复跑命令为 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle <AAB> --cold-only`。临时 SDK、镜像、拆分包、签名、样书及模拟器已清理。正式签名安装和实体设备仍待验收。

### Apple 书源修复版六语种阅读回归（2026-12-09）

在 `cadebcf` 工作副本构建 Release，Apple 生产源码与书源修复提交 `d09d0f6` 一致。在 26.4 的 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）上，各 12／12 通过。两台设备均逐本用系统文件入口导入并校验 SHA-256，核对开篇、第二章、返回原位、末页及结束进程后的续读。安装的模拟器可执行文件 SHA-256 均为 `57b14840c43dde179fb783caed571ead2ded776fb44cf0ccdd7e8865b658b577`。

| 专项 | iPhone 冷启动页码 | iPad 冷启动页码 |
| --- | --- | --- |
| 繁体 Big5 TXT | 16／16，歸帆 | 9–10／10，歸帆 |
| 日文右起竖排 EPUB | 16／16，原书第 23 页 | 7–8／8，原书第 23 页 |
| 阿拉伯文 RTL TXT | 20／20 | 9–10／10 |
| 阿拉伯文 RTL EPUB | 16／16 | 7–8／8 |

iPhone 英语和 iPad 日语界面还各通过 TXT／EPUB 的触屏选字、高亮保存、重开、删除及再次重开，共 4／4。临时模拟器、样书与构建已清理。复跑命令为 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。

### Apple 26.4 原生书源下载繁体 Big5（2026-12-09）

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 Release 模拟器通过原生书源向本地 HTTP 服务请求 RSS 与 Big5 TXT。两端均加入书库、清除已完成下载、打开正文并跳至末页。结束进程后，iPhone 恢复第 16／16 页，iPad 恢复第 8／8 页，均显示第二章「歸帆」和繁体中文末段。两端只保留一份与服务端原件字节一致的书库 TXT，SHA-256 为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`。

书源与多语言脚本现在逐台启动并清理临时模拟器。本轮书源实测确认切换到 iPad 时 iPhone 已删除，结束时两台设备和临时构建均已清理。复跑命令为 `python3 -B native/tests/verify_apple_big5_rss.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。正式签名真机验收仍待完成。

### SRC-01／FMT-04 通过 HTML 路径下载电子书（2026-12-09）

目录的下载链接以 `.html` 或 `.xhtml` 结尾、且声明了可识别的书籍媒体类型时，iOS/iPadOS、Android 和 macOS 共享解析器用声明决定文件扩展名。实际链接及查询参数照常发送。下载没有可识别声明时继续使用文件名，已有明确书籍扩展名的链接继续用原格式。

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 Release XCTest 用实际 Kindle 字节、通过测试 URL 提供器验证上述路径，以及无扩展名的 MOBI／AZW3。三本样书均完成下载、预览、入库和重开，重开的章节与预览一致。iPad 书源套件 20 项中 12 项通过、8 项依赖外部 HTTP 样本而跳过，零失败。macOS 共享书源与阅读冒烟通过。

Android 15 Pixel 6 和 Android 14 Pixel Tablet 使用下列 Release APK 各通过三组原生书源流程，共 6／6。两端实际请求 `/download.html?edition=legacy`，服务以通用二进制类型返回 MOBI。应用生成 `Huffman Fixture.mobi`，预览并入库后移除下载，冷启动仍能打开正文。入库字节与响应一致，SHA-256 为 `bb1409ecaccee634d795dbe3e4eff4ebf0591ab94e06e52b377ae30b740b52e4`。无扩展名的 MOBI 和 AZW3 同轮通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --catalog-download-formats-only --apk <未签名APK>`。运行产生的服务、样书、模拟器和构建中间文件已清理。

Android APK SHA-256 为 `c46480480fba9f9703a68866cac62b7ca6082e5161c65f4b56250075d640b899`，AAB 为 `fc6060336a586324639a8a0368ae80659e1373b71a2f831dc972be353e1a8c8d`，Release lint 和归档校验通过。iOS 未签名 IPA SHA-256 为 `6ee58685eee4105a8a298d02c652afee0ae187d525e31a3b7be5f2239f74d5fc`，主应用、分享扩展及 ZIP／IPA 内的 18 个文件通过打包校验。

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 Release 另通过原生界面实际订阅 RSS。目录声明 `text/plain`，两端均请求 `/download.html?edition=big5` 并收到通用二进制响应。加入书库并清除下载后，冷启动分别恢复第 16／16 页和第 8／8 页，两端均显示「歸帆」。每台设备的书库仅保留一份与 HTTP 原件字节一致的 Big5 TXT，SHA-256 为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`。复跑使用 `python3 -B native/tests/verify_apple_big5_rss.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --html-endpoint`。临时设备、样书和构建已清理。

### Android HTML 书源修复版六语种冷启动回归（2026-12-09）

上述 Release APK `c4648048…` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 各通过 12／12 份 TXT／EPUB。逐本经系统文件选择器导入，核对开篇和末段，结束进程并删除下载原件，再从书库冷启动恢复同一页和末段。

| 专项 | 手机页码 | 平板页码 |
| --- | --- | --- |
| 繁体 Big5 TXT | 14／14 | 13–14／14 |
| 日文右起竖排 EPUB | 14／14 | 10／10 |
| 阿拉伯文 RTL TXT | 17／17 | 13–14／14 |
| 阿拉伯文 RTL EPUB | 14／14 | 9–10／10 |

复跑用 `python3 -B native/tests/verify_android_multilingual.py --apk <未签名APK> --cold-only`。普通冷启动验收省去测试 APK，平板实测确认只安装应用 APK。两台临时模拟器、样书和签名已清理。

### Android 下载预览入库偶发无响应（2026-12-09）

在实际页大小为 16,384 字节的 Android 15 模拟器上，AAB `fc606033…` 的前两份书源样书通过，第三份 MOBI 点「加入书库」后出现系统无响应。主线程堆栈停在 `addPreviewToLibrary → Dialog.dismiss → HardwareRenderer.destroy → RenderProxy::destroy`，等待系统渲染线程。此前 Pixel 6 的 AZW3 曾出现相同阶段的无响应，但当时未取得堆栈。

入库进度改为当前阅读窗口内的遮罩，仍在后台保存书籍。处理中拦截返回、键盘及触屏操作，并暂时从无障碍树隐藏背后的阅读控件。完成后移除遮罩并回到首页，失败时恢复阅读器焦点并显示错误。

修复版 AAB `dd0c55edb7319754964529127acf7e334053d4f99e550781c57cb7967366cf2d` 用 bundletool 1.17.2 拆分，在实际 16 KB 的 Android 15 Pixel 6 上核对基础、ARM64 与 xxhdpi 三个拆分包的对齐及设备侧 SHA-256。AAB 中 arm64-v8a 和 x86_64 的本机库均核对了 ELF 加载段 16 KB 对齐。Android 14 Pixel Tablet 使用同源码 Release APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22`。两台设备的三份 Kindle 样书均通过系统返回、实际 HTTP 下载、预览入库、移除下载和冷启动重开，合计 6／6。第三份从 `/download.html?edition=legacy` 下载的原件与入库副本哈希一致，两端本轮均未出现无响应。

Release lint 和归档校验通过。临时 SDK、镜像、签名、样书和模拟器已清理。16 KB 复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle <AAB> --catalog-download-formats-only`。

同一修复版 Release APK 在最低支持版本 Android 8.0（API 26、Pixel 2 模拟器）补验。三份 MOBI／AZW3 样书均通过系统返回、真实 HTTP 下载、预览入库、清除下载及冷启动重开，入库文件哈希与原件一致，未出现无响应。原生仪器套件也通过，覆盖 TXT 编码与标注、EPUB 竖排及原书页码、Kindle 解码、固定版、阅读数据交换、OCR 和阅读目标。复跑时用 `--device api26 --apk <未签名APK>`，分别加 `--catalog-download-formats-only` 与 `--native-only`。临时模拟器和测试产物已清理。

### iOS／iPadOS 18.1 书源下载异常回归（2026-12-09）

在 `6b0c099` 工作副本用 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器运行 Release `MobileSourceTests`。启用本地 HTTP 样本和故障服务后，两端各通过 20／20，零跳过。覆盖普通订阅和入库、断流重试、队列重建后的 HTTP Range 续传、ETag 变化后重下、错误 206 拒绝、取消后清除前缀，以及拒绝超限响应且不留下可预览文件。iPad 服务日志确认中断恢复后收到 206，ETag 变化时服务器重新返回完整的 200 响应，正常 EPUB 下载和故障拒绝均通过。

复跑把 `TEST_RUNNER_SEAREADER_SOURCE_FIXTURE_URL` 和 `TEST_RUNNER_SEAREADER_QUEUE_FAULTS` 指向本机启用 `--download-faults` 的服务，再用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileSourceTests` 指定 18.1 设备。两端临时模拟器、测试构建和服务已清理。实体设备网络切换仍待验收。

### iOS／iPadOS 26.4 书源下载异常回归（2026-12-09）

在 `04d8f38` 工作副本逐台运行 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 Release `MobileSourceTests`。同一个本地 HTTP 服务提供普通 RSS 与故障样本，两端各 20／20、零跳过，补齐此前 26.4 中依赖 HTTP 样本的 8 项。服务先发送 131,072 字节的 EPUB 前缀。正确的 206 可续传并恢复原文件，错误的 206 会被拒绝并清除前缀，ETag 变化时以完整的 200 响应替换旧前缀。

两台设备各自结束后删除，测试构建、样书和服务已清理。复跑用该节的 `MobileSourceTests` 命令。[书源故障样本](README.md#书源故障样本)

### RD-03 iOS／iPadOS 26.4 暂缓熄屏设置（2026-12-09）

在 `c764e97` 工作副本构建 Release，使用 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 模拟器。经系统文件入口导入英文 EPUB，核对样书 SHA-256。两端从原生阅读器的「排版」面板核对「暂缓熄屏（最多 10 分钟）」默认关闭，开启后退出进程，冷启动重开读取到开启状态，再实际关闭，共 2／2。设备上的可执行文件 SHA-256 均为 `db9cbc520a64a71ffe465de340de5dd2f716965a560e75d53cedf9863194f63d`。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --reading-display-only`。临时构建和模拟器已清理。实体设备的实际熄屏时间及前后台切换仍待验收。

### SYS-01 iPadOS 26.4 键盘事件诊断（2026-12-09）

在 `4904b30` 的临时 Release 构建中，从 `UIApplication.sendEvent` 记录传入阅读应用的 `UIPressesEvent`。iPad Pro 11 英寸（M4）的 26.4 模拟器使用系统文件入口导入英文 EPUB。XCUITest 两次注入 ⌘F，应用均收到 Command 和 F 的键码并打开查找。另注入 Page Down、Page Up 和 Escape，探针未观察到这三个键的应用级按键事件，阅读页和工具栏状态均无变化。

此次确认该 XCUITest 注入路径无法验证三个键在应用内的真实行为。实体键盘的翻页和关闭工具栏仍待验收。探针仅加入临时构建，已随模拟器、样书和日志清理。

<a id="ipad-26-4-simulator-hardware-keyboard"></a>

### SYS-01b iPadOS 26.4 模拟器键盘翻页与 Escape（2026-12-11）

在 iPad Pro 11 英寸 M4 隔离模拟器（iPadOS 26.4，23E244）运行 `7742c5b8` 的 arm64 Release，临时探针记录 `UIApplication.sendEvent` 收到的 `UIPressesEvent`。探针版可执行文件 SHA-256 为 `b790ef59214b5e394b453e8450f598dc034c1b9f60fb8564531a5cc7456728b0`。从系统文件入口导入英文 `en.epub`，核对入库字节与样书一致，SHA-256 为 `35619a367e55d71a8a74f36b0eb44a06380e3822491955003ed279c9919d67ba`。

确认模拟器的「连接硬件键盘」已开启，聚焦本轮隔离设备窗口后用 macOS 键盘事件发送按键。Page Down（HID 78）从第 1／6 页到第 2／6 页，Page Up（HID 75）返回第 1／6 页，Escape（HID 41）收起已展开的阅读工具并保留当前页。三个按键均记录到按下与释放，界面测试以退出码 0 结束。同一应用内，XCUITest 注入的 ⌘F 收到 Command 与 F 并打开查找；XCUITest 直接注入的 Page Down、Page Up 和 Escape 没有传入应用，页码和工具状态均未改变。

续读卡的 Tab／空格复验停在系统「全键盘控制」设置。点按系统开关后仍读到关闭状态，未进入应用内焦点检查。实体 iPad 外接键盘仍待验收。临时探针、构建、样书及隔离模拟器已清理。[Apple 模拟器硬件键盘说明](https://developer.apple.com/library/archive/documentation/IDEs/Conceptual/simulator_help_topics/Chapter/Chapter.html)

<a id="ipad-26-4-full-keyboard-resume"></a>

### SYS-01a iPadOS 26.4 全键盘控制下的续读卡（2026-12-11）

在 iPad Pro 11 英寸 M4（iPadOS 26.4，23E244）的隔离模拟器安装 `0920c091` Release 探针版，可执行文件 SHA-256 为 `8d7207511fa580d6c1b13f21a0c9f5eceb1e937b69a3de62481fc7e06d4f7d25`。点按系统设置中开关本身，核对绿色开关与列表中的启用状态。用连接硬件键盘的 Simulator 窗口发送 Tab 与空格，系统设置中焦点移到返回按钮并打开上一层。「文件」应用也显示 Tab 焦点高亮。

通过系统文件入口导入 `Harbor Reading Log` 英文 EPUB，原件与书库副本的 SHA-256 均为 `35619a367e55d71a8a74f36b0eb44a06380e3822491955003ed279c9919d67ba`。首页按两次 Tab 进入主内容组，按两次左方向键，焦点从阅读目标经隐藏按钮移到续读卡。空格打开原书第 1–2／8 页并显示开篇。再次按空格在已聚焦的「返回」按钮执行返回，首页焦点回到同一续读卡。第三次空格重开同一页和同一原文。[Apple 焦点组与方向键说明](https://developer.apple.com/design/human-interface-guidelines/focus-and-selection/)

同轮观察到，右方向键可将焦点移到「阅读工具」，空格展开后下方向键可聚焦「更多」。Escape 收起工具栏且保持页码，但焦点框停在原「更多」位置，随后按空格未重开工具。[工具栏焦点修订与复验](#ipad-reading-tools-full-keyboard-escape)

应用侧探针进一步核对了焦点。首页的 UIKit 焦点报告显示续读卡含书名、格式、页码和续读动作。工具栏收起时，应用收到 Escape 的 HID 41 按下和释放，但 `UIFocusSystem` 在收起前后都报告「更多」，SwiftUI 的键盘与无障碍焦点绑定均为空。试验在收起后显式设置两个 SwiftUI 焦点绑定，焦点仍停在消失的位置。另一次用同一隔离设备复现时，UIKit 焦点项没有通过公开的 `UIAccessibilityIdentification` 提供已设置的 SwiftUI 按钮标识，试验无法安全指定返回目标。该轮试验后，工具栏的焦点回退尚未修复。探针构建、截图、样书、隔离模拟器和主机日志均已清理。

<a id="ipad-reading-tools-full-keyboard-escape"></a>

### SYS-01a iPadOS 阅读工具 Escape 后的焦点回退（2026-12-11）

在 iPad Pro 11 英寸 M4 的 iPadOS 26.4（23E244）隔离模拟器，从系统文件入口导入并核对同一份 `Harbor Reading Log` 英文 EPUB 的原件和入库字节。未修改的 `243a6908` Release 用虚拟硬件键盘复现第 1–2／8 页的故障。Escape 收起工具栏后，焦点框仍停在原「更多」位置，空格未重开工具栏。

修订版在 iPad 使用单个 UIKit 阅读工具按钮。阅读器在活动窗口中确认当前焦点位于即将关闭的工具栏后，从包含该焦点的阅读器环境请求转移到顶部按钮。隔离模拟器开启全键盘控制并重启后，经 Simulator 虚拟硬件键盘实测，方向键聚焦「更多」，Escape 关闭工具栏并让可见焦点回到顶部，随后的空格重开工具栏，保持原书第 1–2／8 页及开篇正文。焦点已在顶部时，Escape 收起工具栏后仍停在同一按钮。Page Down 和 Page Up 实际翻到第 3–4／8 页并返回开篇。[UIKit 焦点环境 API](https://developer.apple.com/documentation/uikit/uifocussystem/requestfocusupdate%28to%3A%29)

同一个 arm64 Release 可执行文件在 iPadOS 26.4 和 18.1（22B81）安装校验一致，SHA-256 为 `78597318b199b3f3c08458f89f0c5bba95dff3ce4f34b732ce26d53d3576f7b0`。以 `243a6908` 为构建基线叠加阅读器修订，`SeaReaderApp.swift` 的 SHA-256 为 `48203dcb09be6a6003ed80356b7e05e056fc7d3657dfc9e97536db47c77a041a`。两端在普通模式均通过查找快捷键和阅读显示设置两项 XCTest。⌘F 在触控翻页前后均可打开查找，关闭查找后仍在原页。无障碍树中各有一个「阅读工具」按钮，收起与展开的值正确。通过工具进入排版面板，暂缓熄屏设置在冷启动后保持，随后可关闭。

本轮清理了三台隔离模拟器、主机日志、样书、构建、截图和测试报告。实体 iPad 外接键盘与实际 VoiceOver 播报仍待设备验收。

### RD-01 iOS／iPadOS 26.4 EPUB 与 TXT 格式默认布局（2026-12-09）

在 `edd8259` 工作副本构建 Release。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 26.4 模拟器分别从系统文件入口导入英文 EPUB 和 TXT，并逐本核对 SHA-256。测试配置通用布局为双页，当前格式默认布局为连续滚动。四组均核对实际上滑改变阅读进度、结束进程重开仍用连续滚动，以及从原生排版面板切换成单页。EPUB 两组另从书库索引确认单书布局覆盖已保存。四组安装的可执行文件 SHA-256 均为 `db5f45dbf68526a570295c482ba155b6ca7bbc1cbe60af9f73ce4da92489c4c3`。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，分别加 `--epub-default-only` 和 `--txt-default-only`。临时设备、样书和构建已清理。

### SYS-02 iOS／iPadOS 阅读数据系统导出重导（2026-12-09）

iPadOS 26.4 再次出现选中文件后没有合并确认。这次系统已将 SeaReader 导出的 JSON 复制到应用的临时 Inbox。探针记录 SwiftUI 的选择器关闭回调先运行，当时没有 URL，UIKit 的选中文件回调随后才交付 URL。修改为等待「选择器已关闭」和「收到文件」两个条件，条件齐备即处理一次。

修复版 Release 在 26.4 的 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）通过完整系统往返，共 2／2。两端从系统面板导出 Windows v1 JSON，结束进程并移除临时 EPUB 布局启动参数，再从系统文件选择器导回刚导出的同一文件，确认合并。英文 EPUB 以导回的连续滚动默认值打开，切换到单页后单书设置保存。主机复核导出文件的 `epub-reading-mode` 为 `scroll`。两台设备的 Release 可执行文件 SHA-256 均为 `234b45956f337e249f80dafc6d1b809f6255f5b5cc3acd0f51e89539b4c5a03d`。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --epub-roundtrip-only`。临时探针、模拟器、样书和构建已清理。未签名 IPA 已重建，SHA-256 为 `940b3de29102cbc726178f7721bb9c5025750b353bb93e39410cc03fa4b9eb90`。此前文件提供器返回 `-1005` 且未交付 URL 的情形，与本次已交付 URL 的时序问题需分别核验。

同一修复 `f310bd7` 在 iOS／iPadOS 18.1 的 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）Release 模拟器补验系统往返，各 1／1。两端从系统面板导出 Windows v1 JSON，结束应用并清除临时布局启动参数，再用系统文件选择器重导同一文件并确认合并。随后核对 EPUB 默认连续滚动、实际滚动、重开保持布局以及改为单页后单书设置保存。两端均成功交付 URL，未复现之前未交付文件的现象。模拟器上的可执行文件 SHA-256 均为 `6c05cc03b58b2c93576470e33c93034121ba3af3345398edd9167f00c968a1da`。复跑将上面的运行时改成 `com.apple.CoreSimulator.SimRuntime.iOS-18-1`。临时模拟器、样书和构建已清理。

### SYS-02 iOS／iPadOS 26.4 导入独立应用提供的两份阅读数据（2026-12-09）

在 `5f4d2e8` 工作副本构建 Release，iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 26.4 模拟器均从系统文件选择器导入独立 UIKit 应用提供的两份 Windows v1 JSON，并实际确认合并。先导入 EPUB 连续滚动偏好，再导入分页偏好。两端重新导出后仍为 `epub-reading-mode: scroll`，原生 EPUB 阅读器可连续滚动且冷启动仍用该布局，改为单页后存为单书设置。两端 2／2，安装的可执行文件 SHA-256 均为 `d504d77cb571fbf373cdc26885a9a0802ea005ff6d05b6624823173d241a38cb`。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --epub-exchange-only`。临时发送应用、模拟器、样书和构建均已清理。

<a name="android-16kb-current-multilingual"></a>

### Android 入库修复版 16 KB 拆分包六语种回归（2026-12-09）

最新 AAB `dd0c55edb7319754964529127acf7e334053d4f99e550781c57cb7967366cf2d` 用 bundletool 1.17.2 校验并拆分。Android 15 Pixel 6 隔离模拟器实际页大小为 16,384 字节。基础、ARM64 与 xxhdpi 拆分包通过 16 KB 对齐检查，设备侧 SHA-256 与生成的拆分包一致。整轮只安装应用拆分包。

六语种 TXT／EPUB 共 12／12 通过。每本经系统文件选择器导入并核对开篇和末段，删除原件并强制结束进程后，从书库冷启动恢复同一末页及末段。繁体 Big5 TXT 恢复第 14／14 页，日文竖排 EPUB 为第 14／14 页，阿拉伯文 RTL TXT／EPUB 分别为第 17／17 和 14／14 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle <AAB> --cold-only`。临时 SDK、镜像、拆分包、签名、样书与模拟器已清理。正式签名和实体设备仍待验收。

### Android 8.0／15 最新 Release 下载异常与续传（2026-12-09）

使用入库修复版 APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22`，在 Android 8.0 Pixel 2 和 Android 15 Pixel 6 的隔离模拟器通过原生仪器套件和真实 HTTP 下载故障用例。两端均验证取消和重试、队列写入失败及中断清理恢复、拒绝用 EPUB 名称返回的 HTML 和拒绝超限文件。服务端记录两端在断流后收到非零 Range 请求并返回 206，恢复后的 EPUB 与原件逐字节一致。

启动带 `--download-faults` 的本机服务，再用 `python3 -B native/tests/verify_android_multilingual.py --apk <未签名APK> --native-only --download-fixture-port 17831` 分别指定 `--device api26` 和 `--device phone`。临时服务、模拟器、样书和构建均已清理。实体 Wi-Fi／蜂窝切换仍待验收。

### SRC-02 Android 14／15 仅 Wi-Fi 下载及重试策略（2026-12-09）

用同一 Release APK `0a8d878b…` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器运行。主机核对已验证的默认网络先为蜂窝，再切到 Wi-Fi。两端的无限制新任务和放开限制后重试的任务在蜂窝完成，原有仅 Wi-Fi 任务在设置改动后仍等待。改为仅 Wi-Fi 后重试的任务也在蜂窝等待，两份受限任务均在切到 Wi-Fi 后完成并可读取。重试替换保留原下载地址、文件名和排序，队列中仅保留替换后的记录。

复跑在原生仪器命令上加 `--wifi-download-policy`。首轮把普通断流续传也放在蜂窝上执行，Android 14 的系统续传在 90 秒窗口内未完成，未到达 Wi-Fi 策略用例。分开复测后，两台设备的 Wi-Fi 策略均通过。实体蜂窝断流续传仍待验收。临时系统镜像、服务及测试产物已清理。

<a id="android-wifi-only-inflight-handoff"></a>

### SRC-02 Android 仅 Wi-Fi 在途下载跨网络续传（2026-12-11）

在 Android 15（API 35）Google APIs ARM64 Pixel 6 隔离模拟器 `SeaReader_SRC02_QA_f9ug6d_0` 安装本地测试签名 Release。发布 APK SHA-256 为 `3bebe60f17f70eedf3a23a12eb8087fa34cc2616f13516e743b2f7d94806ff6e`，安装的测试签名 APK SHA-256 为 `1b44c918095f1a8b428fa9dd5f943de0381314eeaa5e563d5aff540eb94f0cd1`。从原生书源打开本地 OPDS，开启「仅在 Wi-Fi 下载新任务」，下载 264,816 字节 EPUB。测试 EPUB 由仓库英文样书添加一项 256 KiB 的未压缩填充数据生成。服务器送出前 131,072 字节后按 Home，启动器保持前台。[英文 EPUB 样书](native/tests/FormatFeed/epub-exchange/en.epub)

默认网络从已验证的非计费 Wi-Fi（netId 100）切到已验证的计费蜂窝（netId 101）。独立 HTTP 探测确认蜂窝可访问同一书源。随后观察 91.9 秒，书源没有收到新的 EPUB GET 或 Range 请求。系统 DownloadManager 任务 11 保留原编号、Wi-Fi 限制和 131,072 字节，JobScheduler 显示非计费网络的连接约束尚未满足。

恢复后的默认网络为已验证的非计费 Wi-Fi（netId 102）。SeaReader 仍在后台。打开 Wi-Fi 6.8 秒后，同一任务带匹配的 ETag 发起 `Range: bytes=131072-`，收到 HTTP 206，期间未手动重试。回到原生下载队列点预览，读到 `English opening marker.`。完整预览文件 SHA-256 为 `21b65c45551d81c1d2a438f796b4a102de41819e43a6f09b32fed0748a89e02c`，与原始 EPUB 一致，书库仍为 0 本。

本地服务、生成的样书、测试签名包和隔离模拟器均已清理。实体设备和运营商网络仍待验收。

### Android 14 蜂窝断流续传复查（2026-12-09）

用 APK `0a8d878b…` 在 Android 14 Pixel Tablet 隔离模拟器单独跑断流续传，系统已验证的默认网络为蜂窝。服务器关闭初次响应后，约 39 秒收到从字节 512 开始的 Range 请求并返回 HTTP 206。测试核对恢复的 EPUB 与原件逐字节一致且可预览。此次未复现此前的 90 秒超时，原超时原因仍待定位。

仪器测试超时报告现在包含系统状态、原因和字节数。一次临时探针未能使新模拟器进入已验证的蜂窝网络，因此另在 Wi-Fi 上用 10 秒短期限实际触发并核对诊断，系统报告 `status=4 reason=1 bytes=512/2341`，表示已有部分内容并等待系统重试。短期限仅用于临时探针。临时服务、模拟器及产物已清理。

### SYS-01c iOS／iPadOS 系统「文件」图片识别与剪贴板（2026-12-09）

在 `2e80106` 的生产源码上构建 Release。iPhone 16 Pro（18.1）和 iPad Pro 11 英寸 M4（26.4）从设置进入图片文字识别，依次在系统「文件」读取独立应用提供的正常 PNG、空白 PNG 和截断 PNG，合计 6／6。正常图显示可编辑的 `SILVER LIGHTHOUSE`，点按复制后从模拟器剪贴板逐字回读一致。空白图显示「图片中未识别到文字」，截断图显示「无法读取所选图片」，两种失败均不显示复制按钮。

首轮探针点按文件名文字后未打开图片。复跑使用文件单元格的缩略图区域，三次选择均完成。新增 `python3 -B native/tests/verify_apple_ocr_files.py` 可复跑。样图、临时文件提供应用、构建与模拟器均已清理。

### SYS-01c Android 8.0／15 系统选图 OCR 与剪贴板回读（2026-12-09）

在 Android 8.0 Pixel 2 和 Android 15 Pixel 6 的隔离模拟器安装 Release APK `0a8d878b…`。两端从原生设置打开系统「文件」，各验证带字 PNG、空白 PNG 和截断 PNG，共 6／6。正常结果包含英文 `HARBOR PAGE`，点按原生「复制」后，由获得窗口焦点的仪器测试进程读取系统剪贴板，逐字核对与应用显示的识别结果一致。空白和损坏图片均显示对应提示，「复制」保持禁用。

验收脚本兼容系统文件网格把文件名和大小合并为同一辅助功能标签的情况。复跑用 `python3 -B native/tests/verify_android_multilingual.py --apk <未签名APK> --image-ocr-files-only`，分别指定 `--device phone` 和 `--device api26`。临时模拟器、测试签名、样图和构建已清理。

### SYS-02 iOS／iPadOS 26.4 拒绝损坏及超限的系统分享阅读数据（2026-12-09）

iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 26.4 Release 模拟器各通过两组。独立发送应用经系统分享面板先交付有效 Windows v1 JSON，SeaReader 确认合并。随后分享截断的 JSON，两端均显示 JSON 错误、无合并入口，坏文件可单独删除。仅以文件 URL 分享 64 MiB 加 1 字节的 JSON 时，分享扩展显示上限提示。结束进程、重新进入阅读数据交换页后，收件箱中无超限副本。四组测试均核对原书字节、书库书目数量及先前导入的 EPUB 连续滚动设置。

首次超限测试在确认拒绝后，因恢复前台时原设置面板状态变化而中止后续断言。复跑脚本改为冷启动后进入阅读数据交换页，两端完整通过。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，分别加 `--shared-exchange-invalid-only` 和 `--shared-exchange-oversized-only`。临时发送端、测试签名、模拟器、样书和构建已清理。

### iOS／iPadOS 26.4 Release 原生 XCTest 全套（2026-12-09）

以 `4e88cd8` 的应用源码运行 `SeaReaderTests`。新建 iPhone 16 Pro 与 iPad Pro 11 英寸（M4）模拟器，使用 Release 配置及本机 HTTP RSS 和下载故障样书服务。两端的 20 项书源测试均通过，覆盖断流续传、失败处理及预览入库。

iPad 首轮共 157 项，154 项通过、3 项跳过。iPhone 首轮共 157 项，154 项通过、2 项跳过、1 项失败。唯一失败是固定版 EPUB 用例未在限时内观测到包内 CSS 的预期颜色。iPad 同项通过。为该断言补充页面 URL、加载状态、实际颜色和 WebKit 错误，便于区分资源未加载和样式错误。两端均跳过需额外样书的 Android 跨页 TXT 交换及 KindleGen hybrid 用例。iPad 另跳过仅适用于手机窄列的竖排绘制用例。

iPhone 单独复跑全套，157 项中 155 项通过、2 项跳过、0 失败。固定版 EPUB 用例在 6.235 秒内核对 CSS 颜色，并验证缩放、居中及页面 URL。首轮现象未复现，原因尚未确认。复跑使用 README 本机 HTTP 测试命令，将范围改为 `-only-testing:SeaReaderTests`。三台临时模拟器、HTTP 服务、样书和构建目录均已清理。

### RD-02／SYS-01 Android 14 最新 Release 四份样书系统分屏（2026-12-09）

在隔离的 Pixel Tablet 模拟器安装未签名 APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22` 的本地测试签名副本。通过系统「文件」逐本导入日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 和繁体 Big5 TXT。每本从目录进入第二章，在系统最近任务中与「设置」并排，再拖分隔线恢复全屏。四本的实际窗口宽度均为 2560→1270→2560 px。分屏中均可见第二章开篇，恢复后核对对应原文。日文样书宽屏前后另核对原书第 23 页及相同编号的原文段落。四组通过。

并行执行的旧两样书复验有一轮未能从分屏窗口的辅助功能树取得日文正文节点，当时进度仍显示原书第 23 页。扩大后的四样书流程通过，节点缺失原因尚未确认。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --system-split-only --apk <未签名APK>`，此模式直接操作系统界面，提供 APK 时可跳过仪器包构建。临时模拟器、样书、签名及构建目录已清理。实体平板分屏仍待验收。

### RD-02／SYS-01 iPadOS 18.1 和 26.4 四份样书系统分屏（2026-12-09）

使用 iPad Pro 11 英寸 M4 隔离模拟器与同一原生 Release 可执行文件，SHA-256 为 `d3320758d0886737cb6122f41b4ed6c0c1945712ce0b8e48bbf79b214c81c334`。两端逐本经系统文件入口导入日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 和繁体 Big5 TXT，入库文件与原件 SHA-256 一致。从目录进入第二章后，通过系统界面与 Safari 并排。18.1 的宽度为 834→504→834 pt，26.4 窗口化 App 模式为 834→412→834 pt。分屏中核对第二章和可见正文，恢复全屏后再次核对第二章开篇。两端各 4／4，总计 8／8。

18.1 首轮在第四份样书退出分屏时中断。主机崩溃报告显示，无障碍日志量触发系统日志隔离，随后注入的 `XCTAutomationSupport` 日志回调发生 SIGSEGV。测试现逐本重启 SeaReader，隔离各书的 WebView 和无障碍日志，复跑通过。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --system-split-only`，可用 `--runtime` 选择系统版本。临时模拟器、样书、构建和测试结果包已清理，实体 iPad 待验收。

<a name="android-8-current-multilingual"></a>

### FMT-01／FMT-02／SYS-02 最新 Android APK 在 Android 8.0 的十二样书冷重开（2026-12-09）

在隔离的 Pixel 2 模拟器使用 Release APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22` 的本地测试签名副本。六种语言的 TXT／EPUB 共 12／12 通过。逐本从系统文件入口导入并核对开篇，按页码跳到末页，结束进程、删除下载目录中的原件，再从书库冷重开。测试核对新进程、同一末页及末段可见正文。繁体 Big5 TXT 和日文竖排 EPUB 分别恢复至第 20／20 页和第 16／16 页，阿拉伯文 RTL TXT／EPUB 分别恢复至第 25／25 页和第 20／20 页。

首轮通过四份后，在下一份冷重开的进程查询中收到 ADB 退出码 255。完整复跑未复现，原因尚未确认。失败报告现包含书名、当时页码及模拟器进程事件。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cold-only --apk <未签名APK>`。临时模拟器、签名和样书已清理。

<a name="iphone-current-multilingual"></a>

### FMT-01／FMT-02／RD-04 iPhone 26.4 最新 Release 十二样书（2026-12-09）

在 `6680a7f` 工作副本构建，生产源码包含 `f310bd7` 的文件选择器修复。iPhone 16 Pro 的 26.4 隔离模拟器安装的 Release 可执行文件 SHA-256 为 `02a8f4208f71686aa0df9afe213506284437fba69f7d227f149f60fc669e3f82`。六种语言的 TXT／EPUB 共 12／12。每本均核对系统文件入口导入的 SHA-256、开篇、第二章、返回原位、末段和结束进程后的同页恢复。

繁体 Big5 TXT 冷重开为第 16／16 页，日文竖排 EPUB 恢复原书第 23 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 20／20 页和第 16／16 页。英语界面另通过 TXT 和 EPUB 的触屏选字、高亮保存、重开、删除和再次重开，共 2／2。可用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑。

<a name="android-tablet-current-multilingual"></a>

### FMT-01／FMT-02／SYS-02 最新 Android APK 在 Android 14 平板的十二样书冷重开（2026-12-09）

隔离的 Pixel Tablet 模拟器安装 Release APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22` 的本地测试签名副本。六种语言的 TXT／EPUB 共 12／12。每本经系统文件选择器导入，核对开篇，跳到末页后结束进程并删除下载目录里的原件。从书库打开时核对新进程、原末页及末段正文。繁体 Big5 TXT 恢复第 13–14／14 页，日文竖排 EPUB 恢复第 10／10 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 13–14／14 页和第 9–10／10 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --cold-only --apk <未签名APK>`。临时模拟器、样书和测试签名已清理。

<a name="ipad-current-multilingual"></a>

### FMT-01／FMT-02／RD-04 iPadOS 26.4 最新 Release 十二样书（2026-12-09）

iPad Pro 11 英寸 M4 的 26.4 隔离模拟器使用与本轮 iPhone 完全相同的 Release 可执行文件，SHA-256 为 `02a8f4208f71686aa0df9afe213506284437fba69f7d227f149f60fc669e3f82`。六种语言的 TXT／EPUB 共 12／12。逐本核对系统文件入口导入的 SHA-256、开篇、第二章、返回原位、末段和结束进程后的同页恢复。

繁体 Big5 TXT 冷重开为第 9–10／10 页，日文竖排 EPUB 恢复原书第 23 页。阿拉伯文 RTL TXT／EPUB 分别恢复第 9–10／10 页和第 7–8／8 页。日语界面另通过 TXT 和 EPUB 的触屏选字、高亮保存、重开、删除和再次重开，共 2／2。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。两台临时 Apple 模拟器、样书、构建和结果包已清理。

<a name="macos-current-multilingual"></a>

### macOS 26.4.1 当前 Release 十二样书（2026-12-09）

从 `81c0f81` 构建 arm64 Release，在 macOS 26.4.1（25E253）本机用临时库执行 `native/macos/Tests/Window/reader_window.py --case multilingual`。临时签名的可执行文件 SHA-256 为 `e1493048acc68e3c354ded8d9390333e78cb8b7d557e5f5f71de54c0ae4660d2`。十二份均通过系统打开文件，核对开篇、正反翻页、第二章正文、末段及退出重开原位。繁体 Big5 TXT 恢复第 22／22 页，日文竖排 EPUB 恢复第二章第 10／10 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 27／27 页和第 20／20 页。

同源码通过 macOS 默认冒烟套件，覆盖本机 HTTP 书源、阅读位置、固定页缩放和 EPUB 阅读设置交换。窗口复验与冒烟使用临时产物，测试结束后已清理。

### RD-04 Android 15 最新 Release 中、日文模型下载和冷启动离线翻译（2026-12-09）

在隔离的 Pixel 6 模拟器用 Release APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22` 的本地测试签名副本运行应用的翻译组件。未下载时，请求英译中报告需要模型。允许下载后，实际英译中产生汉字译文，英译日包含「灯台」和假名，日译英包含 lighthouse 和 coast。关闭移动数据和 Wi-Fi，确认系统没有活动默认网络。每次强制结束应用再启动仪器用例，缓存模型仍完成同样的三种方向翻译，每阶段结束后再次检查默认网络。

五个阶段均通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --translation-only --apk <未签名APK>`。测试覆盖翻译组件的实际译文和缓存，原生翻译面板的操作见前文。临时模拟器、模型、样书、签名和仪器包已清理。Apple 设备端模型下载、实际译文和缓存验收仍需要受支持的实体设备。

### SYS-01 Android 15 TalkBack 正文焦点与纸色变化（2026-12-09）

在隔离的 Pixel 6 模拟器用 Release APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22` 的本地测试签名副本运行。确认系统 TalkBack 服务绑定且触摸探索启用，测试连接持续保留该服务。阿拉伯文 RTL TXT 和日文竖排 EPUB 分别验证系统浅色、系统深色、手动护眼、系统切回浅色仍保留护眼、恢复跟随书库。每阶段核对截图纸色和可见开篇原文，向正文节点发出无障碍聚焦操作，再从系统焦点回读同一原文。十个阶段全部通过。

首轮的测试进程在 TalkBack 完成启动前开始，触摸探索检查失败。增加等待系统绑定和触摸探索就绪后复跑通过。此轮验证正文可以重新取得系统无障碍焦点。持续朗读、焦点自动恢复及实体设备仍待验收。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-theme-only --apk <未签名APK>`，需使用预装 TalkBack 的模拟器镜像。

原有无读屏服务的纸色与无障碍树用例同步复跑，仍为 10／10。临时模拟器、签名和仪器包已清理。

### RD-02／SYS-01 Android 8.0 最新 Release 200% 字号十二样书（2026-12-09）

在隔离的 Pixel 2 模拟器确认系统字号为 200%，使用 Release APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22` 的本地测试签名副本。六种语言的 TXT／EPUB 共 12／12。逐本通过系统「文件」导入并核对开篇，跳到末页后删除下载目录原件、结束进程，再从书库冷启动核对新进程、同一末页和末段原文。繁体 Big5 TXT 和日文竖排 EPUB 均恢复第 74／74 页，阿拉伯文 TXT／EPUB 分别恢复第 84／84 页和第 74／74 页。

英文 EPUB 的末句分在第 84、85 页，测试核对前页「English closing」和末页「marker.」，冷重开于第 85／85 页。首次探针暴露两个验收断言问题，分页边界的尾随空格不应影响前页比对，旧版 WebView 原文也可能在无障碍描述字段。修正后完整复跑通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --large-text-only --apk <未签名APK>`。使用现有 APK 时此模式可跳过仪器包构建。临时模拟器、签名和样书已清理。

### SYS-01c iPadOS 26.4 从系统照片选择大图并复制识别结果（2026-12-09）

在 `d6bc245` 的生产源码上构建 Release，使用 iPad Pro 11 英寸（M4）的 26.4 隔离模拟器。将一张 5000×3000 JPEG 放入系统照片库，从「设置 → 图片文字识别 → 从照片选择」选中该照片。Vision 返回可编辑的「SILVER LIGHTHOUSE」，点按复制后从系统剪贴板逐字回读一致。应用数据容器检查未发现与原图逐字节一致的副本。

早期探针误选了底层列表或聚合照片标签。改为按单张照片的日期标签定位，并在其缩略图中心点按后，完成系统交接与识别。复跑用 `python3 -B native/tests/verify_apple_ocr_files.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --photos-only`。临时模拟器、照片和构建已清理。实体 iPad 待验收。

### SYS-01 Android 原生 TXT 随系统主题变化自动恢复 TalkBack 焦点（2026-12-09）

在 Android 15 Pixel 6 隔离模拟器启用 TalkBack。修复前，阿拉伯文 RTL TXT 的开篇正文已聚焦，切换系统深色后纸色和原文正确，系统无障碍焦点变为空。修复后，Activity 在系统深浅色切换重建时，仅对切换前已聚焦的原生正文控件恢复焦点，并核对同一本书及同一段正文。

修复版通过浅色、深色、护眼、系统浅色下保持护眼、恢复跟随五个阶段。其中两次系统主题切换后无需再次聚焦，均从系统焦点读回原正文。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-text-focus-only --apk <未签名APK>`。日文竖排 EPUB 在另一次试验的深色阶段一度无法从 WebView 无障碍树读取原文，原生 TXT 修复的通过范围独立记录。WebView 焦点恢复和实体设备仍待验收。

Release APK 为 `db430bdb3fa2a230fe1ecbed765146843ab73b45482163d251b1e7621af7350e`，AAB 为 `1ea126f483e2813831e2f1f7bcd7d27a2cf0198ee1121c8b5955e3ec0bc4814c`。Release lint、归档校验和 Android 8.0 通用原生套件通过。临时模拟器、签名、样书和测试构建已清理。

### FMT-01／FMT-02／SYS-01 Android 15 焦点修复版多语言冷重开及纸色（2026-12-09）

Android 15 Pixel 6 隔离模拟器安装 Release APK `db430bdb3fa2a230fe1ecbed765146843ab73b45482163d251b1e7621af7350e` 的本地测试签名副本。启用 TalkBack 后，阿拉伯文 RTL TXT 和日文竖排 EPUB 的五种主题与纸色阶段各通过，10／10。每阶段核对实际纸色和可见原文，再从无障碍焦点回读正文。日文 WebView 先前的正文节点缺失未复现，自动焦点恢复仍待验证。

另在新建隔离模拟器经系统「文件」逐本导入六语种十二份 TXT／EPUB。核对开篇，跳到末页后结束进程并删除下载原件，再从书库核对新进程、相同末页及末段，12／12。繁体 Big5 TXT 与日文竖排 EPUB 均恢复第 14／14 页。阿拉伯文 RTL TXT 和 EPUB 分别恢复第 17／17 页及第 14／14 页。

首轮冷重开测试停在系统下载目录，界面尚未列出推送的样书。验收脚本推送后通知系统媒体索引，再次执行完整流程通过。可用 `--device phone --cold-only --apk <未签名APK>` 及 `--device phone --talkback-theme-only --apk <未签名APK>` 分别复跑。临时模拟器和测试产物已清理。

### Android 焦点修复版 AAB 的 16 KB 分包与十二样书冷重开（2026-12-09）

使用 AAB `1ea126f483e2813831e2f1f7bcd7d27a2cf0198ee1121c8b5955e3ec0bc4814c`，由 bundletool 1.17.2 验证并生成设备分包。Android 15 Pixel 6 ARM64 隔离模拟器确认实际页大小为 16,384 字节。基础、ARM64、xxhdpi 三个分包通过 16 KB 对齐，安装后逐个校验设备侧 SHA-256，与主机生成的文件一致。配套 APK 也通过 `zipalign -c -P 16 4`。AAB 和 APK 的 ARM64／x86-64 OCR、翻译库字节与上一候选一致，ELF LOAD 对齐均达到 16 KB。x86-64 为静态检查。

只安装应用分包，经系统文件入口逐本导入六语种 TXT／EPUB，核对开篇，跳到末页后结束进程并删除下载原件。冷重开均确认新进程、同一末页及末段，12／12 通过。繁体 Big5 TXT 和日文竖排 EPUB 均恢复第 14／14 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 17／17 页和第 14／14 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <AAB> --bundletool <可执行文件>`。临时 SDK、系统镜像、模拟器、证书和分包已清理。正式签名及实体设备仍待验收。

### RD-04／SYS-01c Android 最新 16 KB 分包翻译与系统选图 OCR（2026-12-09）

AAB `1ea126f483e2813831e2f1f7bcd7d27a2cf0198ee1121c8b5955e3ec0bc4814c` 用 bundletool 1.17.2 在两台独立的 Android 15 ARM64 Pixel 6 模拟器拆分安装。两台均报告实际页大小为 16,384 字节。每轮的基础、ARM64、xxhdpi 分包均通过 16 KB 对齐和设备侧哈希校验。

翻译五阶段通过。首次无模型时正确提示，实际下载中文和日文模型后可英译中、英译日和日译英。关闭移动数据和 Wi-Fi，确认无活动默认网络，强制结束应用后再启动测试进程，三种方向仍能用缓存模型完成翻译。每个离线阶段结束后再次核对默认网络。

系统「文件」图片 OCR 通过三组。正常图识别为 `HARBOR PAGE`，点复制后从前台进程读取系统剪贴板一致。空白 PNG 和截断 PNG 分别显示错误提示并禁用复制。两轮仪器包的增量安装均被模拟器拒绝，ADB 自动回退到流式安装后成功。复跑用 `--device phone16k --bundle <AAB> --bundletool <可执行文件>`，分别加 `--translation-only` 和 `--image-ocr-files-only`。临时 SDK、系统镜像、模拟器、模型、签名和分包已清理。

### VIS-01 iPhone／iPad 26.4 三套书架外观与辅助字号工具行（2026-12-09）

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的隔离 Release 模拟器各导入六语种十二份样书，入库 SHA-256 与原件一致。两端依次验证系统标准字号和最大辅助字号，再分别检查暖纸、清透、墨色三套书架，共 12／12 组。iPhone 标准字号为 3／2／3 列，清透首排书卡宽 174 pt，暖纸和墨色为 111.3 pt。最大辅助字号三套均为两列、每卡 174 pt。iPad 标准字号为 5／4／5 列，最大辅助字号三套均为四列、每卡 188 pt。

首轮 iPhone 的原生「书库显示」宽 41.3 pt。调整显示和导入图标的原生标签后，两项宽度均至少 44 pt。iPad 最大辅助字号下，导航栏会让书库操作失去可点性，现将书架、格式、显示和导入移到书架上方的固定工具行。复测两端各状态下首排书卡互不重叠，显示与导入按钮可点且区域互不重叠，实测打开了原生显示菜单。标准字号仍使用系统导航栏。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --shelf-layout-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。

本地未签名 IPA SHA-256 为 `fa25b0b8b43d43f51fbb0cb5f0082e22118665d6e2c0ebfd8c5070e700016999`。主应用与分享扩展均为 arm64、最低 iOS 18.0。ZIP 和 IPA 内 18 个文件一致，三语资源与 10 类文档声明通过校验。临时模拟器、样书和测试构建已清理，正式签名和实体设备待验收。

### VIS-01 Android 手机与平板三套原生书架布局（2026-12-09）

在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 Release APK `db430bdb3fa2a230fe1ecbed765146843ab73b45482163d251b1e7621af7350e` 的本地测试签名副本。两端以同一组简体中文、英语和韩文 TXT／EPUB 经系统文件入口导入，依次检查暖纸、清透、墨色。在标准及 200% 系统字号下核对首排卡片、搜索／显示／导入三个操作的触控区域，并实际打开显示菜单。12／12 组布局与入口检查通过。

手机标准字号为 3／2／3 列，清透单卡宽 493 px，其余约 329 px；200% 字号均为两列。平板标准字号为 5／4／5 列，200% 字号均为三列。平板截图另发现 200% 字号下部分封面被横向裁切为接近横幅，下一步需验证纵向封面比例。上述通过范围覆盖卡片列数和操作入口。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-layout-only --apk <未签名APK>`。临时模拟器、截图、样书和签名已清理。

### VIS-01 Android 封面网格保留纵向比例（2026-12-09）

Android 14 Pixel Tablet 在 200% 系统字号下，原先三列书卡宽约 605 px，封面被撑成约 593×360 px 的横幅。原生封面控件现按可用宽度保持 2:3，并限制封面高度，书卡仍保留整列触控范围。修复后在同一平板的暖纸书架截图中核对首排封面约 288×432 px，书脊方向和原图构图可见。

修复版在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 复验三套外观、标准与 200% 字号、工具触控区域及实际打开显示菜单，共 12／12。平板复验首轮的 ADB 样书推送失败，脚本确保隔离设备的下载目录已创建后单独复跑通过。APK SHA-256 为 `8d7eb1f3255cbb33a127aeecaf9ff52950bbcd8a652ec1554f5981f1fdd9473a`，AAB 为 `17e66720b2bedc3dbf074153b514dc6b474fd371f0938388db67cf6f4140fb94`。Release lint 和归档校验通过。临时模拟器、截图和样书已清理。

### VIS-01 Android 平板辅助字号书架侧栏（2026-12-09）

Android 14 Pixel Tablet 的英语界面在 200% 系统字号下，旧版把「Manage Bookshelves」的最后一个字母挤到第三行。现在依据原生按钮字体测量内置标签的最长词来决定侧栏宽度，剩余读区不足时使用原生书架菜单。修复版全宽截图中，「Manage」和「Bookshelves」分别完整显示在两行。

安装同一 Release APK，导入六份中英韩 TXT／EPUB，验证标准与 200% 字号的三套书架及显示菜单，共 6／6。保持 200% 字号把模拟器视口缩至 850 dp，从「Bookshelf」打开选择菜单并核对管理入口。恢复原宽后，同一管理入口回到侧栏原位置。此次通过模拟器视口尺寸切换复验，系统最近任务的真实分屏另见对应专项。

APK SHA-256 为 `0c4354fca5acb3ca48c512c136beb4b024e46256498cda1b1ece1b629e18cba2`，AAB 为 `28708fa6d62715cc85a8147ea91e60374555bf2c057995101d1859ffb84d9efc`。Release lint 和归档校验通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --shelf-layout-only --apk <未签名APK>`。临时模拟器、截图和签名已清理。

### VIS-01／LIB-01 Apple 18.1 与 26.4 书架工具及取消导入（2026-12-09）

同一 Release 构建在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 上分别运行 18.1 与 26.4。每台隔离模拟器通过系统文件入口导入英语、繁体 Big5 和日文六份 TXT／EPUB，逐本校验 SHA-256。四个设备与系统组合在标准及最大辅助字号下复测暖纸、清透和墨色书架，共 24／24 组。每组核对首排列数、卡片不重叠、显示与导入的可见操作区域，并点开原生显示菜单。

四个组合分别在两种字号下从暖纸书架打开系统文件选择器，再点取消。八组均回到原书架并核对原来可见的书卡。18.1 的 XCTest 有时把菜单外层标为不可命中，测试在核对元素存在、可用、在窗口内及尺寸后，改用其可见区域中心的实际点按，仍断言菜单确实打开。此次保留既有生产控件。复跑用 `--shelf-layout-only`，可重复传入 `--runtime` 同时验证两个系统。

本地重建未签名 IPA，SHA-256 为 `3b0927956c5071935763c9d60185e4e71752d2d6383bae029bf64688d1505087`。ZIP 和 IPA 内 18 个应用文件一致。临时模拟器、样书、构建和测试结果包已清理。正式签名和实体设备仍待验收。

### VIS-01／LIB-01 Android 原生书架切换列表与取消导入（2026-12-09）

使用 APK `0c4354fca5acb3ca48c512c136beb4b024e46256498cda1b1ece1b629e18cba2`，在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 的隔离模拟器各导入同一组六份中英韩 TXT／EPUB。两台设备在标准和 200% 字号下，共通过 12／12 组三套外观、首排卡片、触控区域及显示菜单核对。

暖纸外观下，两台设备各在两种字号实际切换封面到列表，核对同一本书仍在首位且成为单列全宽书卡，再切回封面核对原首排和边界。从导入入口打开系统文件选择器，使用系统返回取消后再次核对同一批书卡和位置。组合共 4／4。平板 200% 字号的 850 dp 窄视口菜单和恢复全宽侧栏也通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-layout-only --apk <未签名APK>`。临时模拟器、签名和样书已清理。

### RD-02／SYS-02 Android 从单体 APK 覆盖更新至 AAB 分包（2026-12-09）

旧版使用 APK `0a8d878b137e5d76f90377d384e96bdbe6082c5813ad33fd0c0c075b74175b22`，更新至 AAB `28708fa6d62715cc85a8147ea91e60374555bf2c057995101d1859ffb84d9efc` 经 bundletool 1.17.2 生成的分包。旧 APK 与新分包使用同一临时测试密钥。先经系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT，逐本核对开篇、跳转末页、强制停止进程并删除导入原件。保留书库覆盖安装后逐本从书库重开，验证新进程、仍位于末页及同一段可见原文。测试允许新版重新分页。

Android 15 Pixel 6 隔离模拟器使用 16 KB 系统镜像，三份样书通过。复跑以 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --upgrade-from <旧 APK> --bundle <新 AAB> --bundletool <可执行文件>` 执行。

Android 14 Pixel Tablet 隔离模拟器复跑同一流程，覆盖安装后系统列出基础、ARM64 和 xhdpi 三个分包。繁体 Big5 TXT 更新前后均为第 13–14／14 页，日文竖排 EPUB 均为第 10／10 页，阿拉伯文 RTL TXT 均为第 13–14／14 页。三份均核对到同一末段原文。手机和平板合计 6／6。复跑平板时将设备参数改为 `--device tablet`。两轮临时模拟器、测试签名和分包已清理。正式签名与实体设备的覆盖安装仍待验收。

<a id="android-current-release-cold-reopen"></a>

### FMT-01／FMT-02 当前 Android 发布候选多语言续读（2026-12-09）

Android 15 Pixel 6 隔离模拟器安装当前 Release APK `0c4354fca5acb3ca48c512c136beb4b024e46256498cda1b1ece1b629e18cba2` 的本地测试签名副本。简体中文、英语、韩文、繁体中文、日文和阿拉伯文的 TXT／EPUB 共 12／12 通过。逐本用系统文件入口导入并核对开篇，跳到末页再结束进程及删除下载原件。从书库冷重开后核对新进程、原末页与原末段正文。

繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL EPUB 都恢复至第 14／14 页，阿拉伯文 RTL TXT 恢复至第 17／17 页。复跑使用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cold-only --apk <当前未签名 APK>`。

同一 APK 在 Android 14 Pixel Tablet 隔离模拟器上完成相同流程，12／12 通过。繁体 Big5 TXT 和阿拉伯文 RTL TXT 均恢复第 13–14／14 页，日文竖排 EPUB 恢复第 10／10 页，阿拉伯文 RTL EPUB 恢复第 9–10／10 页。手机与平板合计 24／24，复跑可使用 `--device both`。临时模拟器、签名和样书已清理。

<a id="apple-18-1-current-full-regression"></a>

### FMT-01／FMT-02／VIS-01 iPhone 与 iPad 18.1 当前 Release 复测（2026-12-09）

iPhone 16 Pro 隔离模拟器通过系统文件入口导入六种语言的 12 份 TXT／EPUB，并核对入库文件 SHA-256。12／12 均通过开篇、第二章跳转、返回原位、末段及强制结束应用后续读。繁体 Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复应用第 16／16 页和原书第 23 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 20／20 页和第 16／16 页。英语 TXT 和 EPUB 的实际触屏选字、保存、重开、删除与再次重开也都通过。此轮可执行文件 SHA-256 为 `d53cde19c0d601d58366da13b70226057690861267e56b46671a9819ebf85f17`。

首轮综合测试还报告一项书架测试失败。检查发现综合入口原先在同一系统字号下执行标准和辅助字号两套断言。现将书架测试按系统字号分别运行，随后恢复标准字号，再执行一般阅读用例。书架专项改用完整的 12 份样书。iPhone 专项复跑在两档字号下均通过三套主题、原生显示菜单和取消系统导入，6／6 组。专项可执行文件 SHA-256 为 `aed950d9f4c627c74afbc14518f9095ef26a8b1ce888fb51a0743f4640d5a12e`。复跑可用 `--device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --shelf-layout-only`。

同一书架专项构建在 iPad Pro 11 英寸 M4 的 18.1 模拟器上也通过。系统导入的 12 份样书均匹配 SHA-256，标准字号下暖纸、清透、墨色分别为 5／4／5 列，最大辅助字号下均为 4 列。两档字号均可打开显示菜单，取消系统导入后保留原书架和可见书卡。iPhone 与 iPad 合计 12／12 组书架检查、4／4 组取消导入。组合复跑用 `--device both --shelf-layout-only`；专项临时设备与构建已清理。

iPad Pro 11 英寸 M4（iPadOS 18.1）的综合入口以 Release 可执行文件 `4b8ffc79c0db76390437cc72f9b6662aa5f7c96ffd3db34fc4f06693400f591e` 运行并正常退出。先通过两档字号的六组书架检查和两次取消导入，再恢复标准字号完成 12／12 份 TXT／EPUB 的目录导航及冷启动续读。繁体 Big5 TXT 与阿拉伯文 RTL TXT 均恢复第 9–10／10 页。日文竖排 EPUB 恢复第 7–8／8 页及原书第 23 页，阿拉伯文 RTL EPUB 恢复第 7–8／8 页。日语界面的 TXT 和 EPUB 触屏高亮保存、重开、删除和再次重开均通过。临时模拟器和构建已清理。复跑使用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`。

iPhone 16 Pro 使用修正后的同一综合入口再次运行并正常退出。Release 可执行文件 SHA-256 为 `74d75f6ebcb9c6eb1ff5c8b8e6a2159ceaa123b880a70fb3226da9f587f86667`。书架阶段 6／6、取消导入 2／2、阅读 12／12、高亮 2／2，覆盖重点样书的页码与上述 iPhone 首轮结果一致。两种设备的综合复跑用 `--device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`。临时模拟器、样书及构建已清理。正式签名安装和实体设备验收仍待完成。

### VIS-01 Android 当前书架原生画面（2026-12-09）

用 Release APK `0c4354fca5acb3ca48c512c136beb4b024e46256498cda1b1ece1b629e18cba2` 在 Android 15 Pixel 6 与 Android 14 Pixel Tablet 导入同一组中、英、韩 TXT／EPUB。两端通过 12／12 组书架主题与字号检查、4／4 组列表／封面切换和取消导入。平板 200% 字号下，「Manage Bookshelves」完整分成两行，清透外观首排为三张纵向封面。手机标准字号下的暖纸书架首排为三张纵向封面，收藏、书架及格式控件分占三行，已作为下一轮收紧布局的对照。

保留[手机暖纸标准字号](native/android/验收/2026-12-09/phone-warm-paper-standard.png)和[平板清透 200% 字号](native/android/验收/2026-12-09/tablet-cool-light-large.png)两张原生截图。可在 `--shelf-layout-only` 命令上加 `--shelf-evidence-dir <新目录>` 采集原图，其余逐轮截图随临时目录清理。

### VIS-01 Android 窄屏书架筛选布局（2026-12-09）

窄窗的原生收藏、书架和格式控件按当前字体实际测量宽度，在同一行放得下的按钮并排，超宽时换行。Android 15 Pixel 6 的标准字号三套书架均通过收藏与书架同排、触控高度至少 48 dp 的检查。手机暖纸截图里三个筛选控件由三行缩为一行；墨色 200% 字号下收藏与书架在首行、格式在次行，文字完整。对照[调整前暖纸](native/android/验收/2026-12-09/phone-warm-paper-standard.png)、[调整后暖纸](native/android/验收/2026-12-09/phone-warm-paper-standard-compact.png)和[调整后墨色 200%](native/android/验收/2026-12-09/phone-ink-dark-large-compact.png)。

本地 Release APK SHA-256 为 `0c796e7000d00f01e0294eb1c46b2a99f77a3a3341e9c6dc4f1b092df48a1e95`，AAB 为 `0dc105bd71c9b30f513edf82fc2615c3c743e4ae50bc9cf9c10f6988ae19bcb8`。Release lint 和归档校验通过。

修复包在 Android 15 Pixel 6 与 Android 14 Pixel Tablet 通过三套外观和两档字号，共 12／12 组。列表与封面互换及取消导入 4／4 组通过。平板 200% 字号下缩到 850 dp 时，书架选择菜单仍能打开并显示管理入口，恢复全宽后管理入口回到侧栏原位。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-layout-only --apk <修复版 APK>`。临时模拟器、签名和未留档截图已清理。

### VIS-01／LIB-02 Apple 原生书架筛选触控（2026-12-09）

iPhone 和窄窗的书架选择、格式筛选使用带无障碍名称的原生菜单。菜单标签的最小触控区域为 44 × 44 点，宽窗格式筛选显示当前格式。18.1 模拟器上的 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 各经系统文件入口导入 12 份样书，每份入库哈希与原件一致。标准字号及最大辅助字号通过 12／12 组布局，核对筛选、显示和导入控件的范围及相互间隔。无侧栏的组合从书架菜单进入收藏再恢复全部书籍。两个设备在两档字号下都实际筛选 TXT，确认 EPUB 消失并在恢复全部格式后重新出现，4／4 通过。取消系统导入 4／4 通过。模拟器可执行文件 SHA-256 为 `005bbb2d3bb3fdabf68fdc40a50e37bbc81c893e5db6c50a466b1601ea772692`。

已重建 iOS/iPadOS 0.1.0（1）未签名 IPA，SHA-256 为 `27dc11634c08101583e84e5ae3954ef5b6fe2219d92c075a210a41b36ac90d6f`。主应用和分享扩展均为 arm64，最低 iOS 18.0。ZIP 与 IPA 的 18 个应用文件逐字节一致，校验覆盖三语资源和 10 种文档声明。

<a id="android-filter-release-multilingual"></a>

### FMT-01／FMT-02 Android 筛选布局更新后的多语言冷启动（2026-12-09）

使用筛选布局更新后的 Release APK `0c796e7000d00f01e0294eb1c46b2a99f77a3a3341e9c6dc4f1b092df48a1e95`，Android 15 Pixel 6 的六语言 TXT／EPUB 系统导入和冷启动续读通过 12／12。繁体 Big5 TXT 恢复第 14／14 页，日文竖排 EPUB 第 14／14 页，阿拉伯文 RTL TXT 第 17／17 页、EPUB 第 14／14 页。

Android 14 Pixel Tablet 首轮通过前九份样书。日文竖排 EPUB 已显示第 10／10 页及第二章，但测试在跳到末页后未从辅助功能树读到预期末段，未进入该书的冷启动步骤。用同一 APK 和独立平板模拟器仅复测日文的两份书，TXT 恢复第 13–14／14 页，竖排 EPUB 恢复第 10／10 页，均读到末段原文。首轮失败未在专项复测中重现，尚不能确认原因。完整平板矩阵另行复跑。

同一 APK 在独立 Android 14 Pixel Tablet 模拟器完整复跑 12／12 通过。繁体 Big5 TXT 和阿拉伯文 RTL TXT 恢复第 13–14／14 页，日文竖排 EPUB 恢复第 10／10 页，阿拉伯文 RTL EPUB 恢复第 9–10／10 页。逐本核对新进程、末段文字和结束进程前相同的页码。首次未从辅助功能树读到的日文末段在完整复跑中可读。新版 APK 的手机与平板合计 24／24，临时模拟器、签名及样书已清理。

同一新版 APK 在最低支持的 Android 8.0 Pixel 2 隔离模拟器上复跑 12／12 通过。通过系统文件逐本导入六种语言的 TXT／EPUB，核对开篇，经页码跳转末页，结束进程并删除原件，从书库冷启动核对新进程、原末页和末段。繁体 Big5 TXT 恢复第 20／20 页，日文竖排 EPUB 恢复第 16／16 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 25／25 页和第 20／20 页。新版 APK 在 Android 8.0、15 手机和 14 平板合计 36／36。复跑最低支持版本使用 `--device api26 --cold-only --apk <当前未签名 APK>`。临时设备、样书及签名已清理。

### VIS-01／LIB-02 iPad 宽窗格式筛选（2026-12-09）

同轮 iPhone 16 Pro 在 26.4 通过两档字号的 6／6 组书架、2／2 组筛选及取消导入。iPadOS 26.4 初轮发现系统导航栏压缩标准字号的格式菜单触控宽度。将宽窗的有标签格式菜单移到书库内容顶部，窄窗继续使用原生工具栏菜单。修复后 iPad Pro 11 英寸 M4 在 26.4 和 18.1 各导入 12 份样书，核对 SHA-256，合计通过 12／12 组书架、4／4 组格式切换及 4／4 组取消导入。四组均实际选 TXT 并恢复全部格式。修复后的模拟器可执行文件 SHA-256 为 `96f60e8062b0d156c87713d705be8c08a2e42ff3440f4c29c956e21fe3a99b93`。

本地未签名 IPA 更新为 SHA-256 `644414646eb0514f07b9e637efd7f76bb28ef6be70162a99410cb31a753222a1`。ZIP／IPA 的 18 个应用文件、主应用和分享扩展的架构及最低系统、三语资源、10 种文档声明均通过核对。临时模拟器与构建已清理。

### RD-02／SYS-02 iOS 与 iPadOS 26.4 覆盖安装续读（2026-12-09）

以 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器，从旧源码 `e922a87698b9c20c511672aede42161b4d9ff8eb` 安装 Release。通过系统文件入口各导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT，核对入库 SHA-256，读到末页并结束进程。保留原书库覆盖安装当前 Release，可执行文件 SHA-256 为 `36ab9875a7b6688c1937d0e16ad23ae6fb7de4a28cc2e8acb596666d78d6aba9`。安装后先核对书库中的原文锚点，再逐本重开核对末页正文，合计 6／6。

iPhone 三份样书分别恢复第 16／16、16／16、20／20 页。iPad 分别恢复第 9–10／10、7–8／8、9–10／10 页。两端日文样书均恢复原书第 23 页。两个构建的版本均为 0.1.0（1）。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --replace-from-ref e922a87`。临时模拟器、构建和样书已清理；正式签名与实体设备安装仍待验收。

### RD-02／RD-03 Android 平板系统分屏中的停靠目录（2026-12-09）

Android 14 Pixel Tablet 隔离模拟器安装 Release APK `0c796e7000d00f01e0294eb1c46b2a99f77a3a3341e9c6dc4f1b092df48a1e95` 的本地测试签名副本。用日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 和繁体 Big5 TXT，从宽屏停靠目录进入第二章，保持目录停靠后通过系统最近任务与「设置」并排。窗口从 2560 px 缩到 1270 px 时，改用临时目录，找到同一章节，关闭目录后仍读到第二章开篇。恢复 2560 px 后，通过重新可见的「关闭目录」按钮关闭已恢复的停靠目录，再核对原文。日文样书额外比对原书第 23 页的可见段落编号。完整复跑 4／4。

首轮日文样书在进入分屏前仍显示「正在分页」，辅助功能树未出现开篇，未进入目录验证。独立模拟器的完整复跑通过。复跑命令为 `python3 -B native/tests/verify_android_multilingual.py --device tablet --system-split-only --apk <当前未签名 APK>`。临时模拟器、样书与签名已清理。实体平板待验收。

### RD-02／RD-03 iPad 停靠目录随系统分屏恢复（2026-12-09）

iPad Pro 11 英寸 M4 使用当前 Release，模拟器可执行文件 SHA-256 为 `7080c8d5ba3786d847ebf07a69eec637d8abd666cb7bcc61fb3fe142df023c22`。iPadOS 18.1 与 26.4 各通过系统文件导入 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB，入库哈希逐本匹配。用停靠目录进入第二章，确认目录中章节选中，再与 Safari 系统分屏。18.1 的宽度为 834→504→834 pt，26.4 为 834→412→834 pt。

收窄时先核对章节及可见正文，再打开临时目录，确认同一章仍为选中项并从目录返回正文。恢复全宽后，停靠目录重新出现，原章节仍为选中项。关闭目录后核对同一开篇原文。两代系统合计 8／8。26.4 首轮点按目录时窗口尚未响应，测试增加了目录面板出现检查，并在面板尚未出现时再次点按；生产代码未改动。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --system-split-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`。模拟器、样书及测试结果包已清理，实体 iPad 待验收。

### FMT-02／RD-02 Android 竖排 EPUB 分页测量（2026-12-09）

竖排分页的透明 WebView 在生成的文档加载完成后直接读取 DOM 范围几何，取消测量前等候绘制回调。显示正文的 WebView 渲染流程继续沿用原有路径。Release APK `43e1a4dc31fed1db38f77c149b4d5ae04612730c8cfd2a5a1c56b219edaa9105` 和 AAB `9b7acde7a536140e7ff61de13744220173cc5dffc05c262388cd4fa6481cab7a` 通过 Release lint 和归档校验。

Android 8.0 Pixel 2、Android 15 Pixel 6、Android 14 Pixel Tablet 各实测右起和左起两份竖排 EPUB，合计 6／6。核对原书页码、两幅图片、缩略图跳转、字体放大、窄窗及极窄窗回退，恢复全宽后仍读取同一原文锚点。复跑用 `python3 -B native/tests/verify_android_multilingual.py --vertical-reflow-only --apk <本轮未签名 APK>`，设备分别选 `api26`、`phone`、`tablet`。

新版平板第一轮系统分屏仍有一次拿不到日文正文辅助功能节点，页码已生成并显示原书第 23 页。这一现象与上一轮停在「正在分页」的观测不同，首轮分页卡顿的原因仍未确认。

专门复跑时同时读取了失败画面及系统辅助功能树。Android 14 平板与「设置」分屏后，右侧 SeaReader 画面仍显示第 6／10 页、原书第 23 页和「第二章の最初の行。」竖排正文。同期 UIAutomator 树包含两个 WebView 节点和原书页码，未包含这句正文。由此确认本次失败表现为画面可读、辅助功能测试无法读回正文。此结果仅证明 UIAutomator 下的表现，TalkBack 真机表现和节点缺失原因仍待验收。保留一张[同轮分屏画面](native/android/验收/2026-12-09/tablet-split-vertical-missing-ax.png)，临时诊断目录已清理。

分屏证据采集后的对照用同一 APK 在 Android 14 Pixel Tablet 保持 UiAutomation 持续连接。日文竖排 EPUB 与阿拉伯文 RTL TXT 分别在浅色、系统深色、手动护眼、系统切回浅色仍保留护眼、恢复跟随书库五个阶段检测可见开篇节点并核对纸色，10／10 通过。该对照没有进入分屏，分屏中的节点缺失仍单独跟踪。

### FMT-02 Android 竖排 EPUB 行内横排数字（2026-12-09）

分屏截图中的横排「2026」超出所在的竖排字格。现在按照运行时渲染宽度横向缩放整段，保留原字号高度、字符偏移和局部高亮。禁用 JavaScript 的缩略图使用预设缩放。首轮方向回归发现，异步整形完成时阅读 WebView 可能已销毁。加入窗口附着检查后重新构建，已销毁的页面不再请求后续绘制回调。

Android 8.0 Pixel 2、Android 15 Pixel 6 和 Android 14 Pixel Tablet 的本地测试签名 Release 各通过四份日文 EPUB，合计 12／12。核对左右起竖排、注音、四位数字横排边界、选字关闭后翻页、末段、冷重开和跨章手势。平板另通过两份混排样书的双页方向检查。复跑使用 `--direction-only --apk <本轮未签名 APK>`。APK SHA-256 为 `b0db29ead09e68731ff4dd2b6aa109bf4e921c0fab9067810e2c06344f43f92c`，AAB 为 `fe1e63c06acd75934319767d2a11eaa4aa61f93eb4d807094ba9df88f7b53db4`。Release lint 和归档校验通过。已清理试验失败候选及临时测试产物。

### SYS-01 Android 竖排分屏辅助功能节点独立复核（2026-12-09）

Android 14 Pixel Tablet 用含行内数字字格修复的 Release APK `b0db29ead09e68731ff4dd2b6aa109bf4e921c0fab9067810e2c06344f43f92c` 再次进入系统分屏。「设置」与 SeaReader 并排，SeaReader 的窗口仍持有焦点，进度显示第 6／10 页、原书第 23 页及第二章标题。单次 UIAutomator 抓取未读到正文「第二章の最初の行。」。

保持窗口与阅读位置，改由独立测试包建立 UiAutomation 连接，连续检查焦点窗口的可见节点，仍只发现两个 WebView 容器，未读到该原句。观察期间没有重启 SeaReader、跳页或变更窗口。该次分屏的无障碍正文检查仍未通过，已排除仅靠延长单次抓取就能恢复的情况。TalkBack 实际朗读与实体设备表现仍缺少验收证据。一次性测试包、临时签名和模拟器已清理。

同一 APK 在另一台独立 Android 14 Pixel Tablet 模拟器完整复跑 4／4，日文竖排及其余三份样书均在分屏中读到原文，退出后恢复停靠目录。结合前一次失败，分屏节点缺失仍可偶发，原因未确认。

### FMT-01／FMT-02 最新 Android AAB 的 16 KB 分包续读（2026-12-09）

使用 Release AAB `fe1e63c06acd75934319767d2a11eaa4aa61f93eb4d807094ba9df88f7b53db4`，以 bundletool 1.17.2 生成分包并使用临时测试密钥。Android 15 Pixel 6 隔离模拟器报告运行时页大小 16384 字节。基础、ARM64 和 xxhdpi 三个分包逐一校验 16 KB 对齐，设备侧 SHA-256 与主机生成的分包一致。

六种语言的 TXT／EPUB 共 12／12。逐本通过系统文件入口导入，核对开篇并跳转末页，随后终止应用并删除导入原件。从书库冷重开时核对新进程、原末页和末段文字。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL EPUB 均恢复第 14／14 页，阿拉伯文 RTL TXT 恢复第 17／17 页。复跑使用 `--device phone16k --cold-only --bundle <当前未签名 AAB> --bundletool <可执行文件>`。临时系统镜像、SDK 副本、模拟器、分包、签名和样书已清理，正式分发签名及实体设备待验收。

### SYS-01 Android 分屏手势与 TalkBack 启动复核（2026-12-09）

平板分屏试验出现过系统分隔线停在中间位置，阅读窗口宽度变为 1676 px。验证脚本现在按两侧应用的实时窗口边界重新定位分隔线，最多拖动三次，仍要求恢复原来宽度后核对停靠目录和原文。使用 Release APK `b0db29ead09e68731ff4dd2b6aa109bf4e921c0fab9067810e2c06344f43f92c` 在 Android 14 Pixel Tablet 模拟器进行两轮完整测试。常规轮 4／4，故意缩短首个拖动手势的轮次确实触发重新定位及重试，最终也通过 4／4。两轮实际窗口宽度均为 2560→1270→2560 px。

同一 Release APK 在 Android 15 Pixel 6 模拟器启用 TalkBack，并核对系统服务已绑定、触摸探索已开启。阿拉伯文 RTL TXT 和日文竖排 EPUB 各通过五个纸色阶段，10／10。每阶段采样纸色像素并核对实际可见文字，从 TalkBack 焦点回读同一原文。首次运行在 TalkBack 绑定阶段超时，验证脚本把服务冷启动等待从 20 秒延长到 45 秒，并保留绑定与触摸探索就绪条件。

主动预初始化正文树及为空节点补齐页原文的两种试验均未通过全部 TalkBack 纸色回归，相关应用改动已撤回。分屏中的正文节点偶发缺失仍待定位。两份失败候选及临时模拟器、样书和签名已清理。

### SYS-01 iPadOS 当前 Release 的键盘查找（2026-12-09）

iPad Pro 11 英寸 M4 在 18.1 和 26.4 隔离模拟器各通过系统文件入口导入英文 EPUB，逐本核对入库 SHA-256，设备内可执行文件 SHA-256 为 `7c990cf6260506334b487dbf2a1a384f37e4850222073c25d4988fed6de08f3c`。XCUITest 向阅读器发送 ⌘F，两端均打开查找，关闭后保持原页。实际点按前进与返回后再次发送 ⌘F，查找仍能打开。两组通过。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --hardware-keyboard-only`，可重复传入 `--runtime`。本轮用原生按钮验证前后翻页。实体键盘的 Page Up、Page Down 和 Escape 仍待验证。临时模拟器、样书和构建已清理。

### SYS-02 Android 8.0／14／15 当前 Release 阅读数据交换（2026-12-09）

使用 Release APK `b0db29ead09e68731ff4dd2b6aa109bf4e921c0fab9067810e2c06344f43f92c`，在 Android 8.0 Pixel 2、Android 14 Pixel Tablet、Android 15 Pixel 6 隔离模拟器上经系统文件选择器导入同一份英文原书和 iOS 导出的 Windows v1 阅读数据。三端均通过纯文本预览取消、JSON 合并、拒绝截断及超过 64 MiB 的文件、二进制附件重复合并，以及冷启动重开。合并的书签均为零基页索引 7、正文偏移 339。移回开篇后重复合并保留本机位置和原书签，原 EPUB 的 SHA-256 一致。

Android 8.0 的旧文件选择器首屏只展示部分下载项，现沿可滚动列表寻找指定文件名。读取系统界面快照遭遇 ADB 传输中断时重新抓取，原有匹配条件和等待期限保留。分别验证了模拟中断后的重新抓取和 Android 8.0 的实际滚动复跑。复跑用 `python3 -B native/tests/verify_android_multilingual.py --epub-system-exchange-only --apk <当前未签名 APK>`，设备分别选 `api26`、`phone`、`tablet`。临时模拟器、数据库、样书和签名已清理。

### SYS-02 通过 Apple 系统分享恢复 Android 导出的原文位置（2026-12-09）

iOS／iPadOS 26.4 的 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 使用当前模拟器 Release，可执行文件 SHA-256 为 `de0904435396d22f4ea47b14ddc00aeaf7bbf99301c990cab60d508e5af6e56a`。从独立发送应用经系统分享面板先交付英文 EPUB 到未读书库，再以文件 URL 分享 Android 导出的 Windows v1 阅读数据。测试附件另外带有 EPUB 默认连续滚动偏好。

两端均在原生预览中验证取消后附件仍可再打开，确认合并成功后立即结束应用。冷启动后共享副本均清理，原书哈希一致，书库保存一条书签，落在第二章 UTF-16 偏移 4124。打开书目时可见「English closing marker.」，排版仍显示连续滚动，冷启动 2／2 通过。复跑使用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shared-exchange-cold-only`。测试使用模拟器临时签名，正式签名与实体设备待验收。

同一 26.4 Release 在另一组 iPhone 与 iPad 隔离模拟器先完成上述有效数据的合并，再从系统分享面板发送截断的 JSON。两端都显示 JSON 错误且没有合并入口，损坏附件可单独删除。两次拒绝后，原 EPUB 哈希、第二章末段、一条原文书签和连续滚动设置均保留。2／2 通过。复跑参数为 `--shared-exchange-invalid-only`。四轮测试的隔离模拟器、发送应用、签名、样书和测试结果包已清理。

### FMT-01／FMT-02 最新 Android APK 在 Android 8.0 的多语言续读（2026-12-09）

包含竖排数字字格修复的 Release APK `b0db29ead09e68731ff4dd2b6aa109bf4e921c0fab9067810e2c06344f43f92c`，以本地测试签名在 Android 8.0 Pixel 2 隔离模拟器上通过 12／12。六种语言的 TXT／EPUB 均从系统文件选择器导入，核对开篇，跳到末页后结束应用并删除导入原件。从书库冷重开时核对新进程、同一末页及对应末段。繁体 Big5 TXT 恢复第 20／20 页，日文竖排 EPUB 恢复第 16／16 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 25／25 页和第 20／20 页。复跑使用 `--device api26 --cold-only --apk <当前未签名 APK>`。临时模拟器、样书与签名已清理。

### SYS-02 Apple 重复系统分享保留本机阅读位置（2026-12-09）

在 iOS／iPadOS 26.4 的 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 上，从系统分享导入未读原书和 Android 导出的 Windows v1 数据。确认合并后先检查第二章末段，再从目录回到第一章开篇并结束应用。重新打开后从系统分享面板再次发送同一份数据、确认合并并冷启动。两端均读到第一章原文，书库仍只有一条第二章原文书签，UTF-16 偏移 4124，原书文件哈希和连续滚动设置保持一致。重复合并测试 2／2 通过。

两种模拟器的 Release 可执行文件 SHA-256 为 `646d1030ea572292b75a87e6043682a8f28626196f972464d19abc7afc7e2199`。复跑使用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shared-exchange-only`。临时模拟器、发送应用、样书与构建已清理。

### VIS-01 Apple 当前原生书架截图复核（2026-12-09）

iOS／iPadOS 26.4 的 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 各从系统文件入口导入六语种的十二份样书，逐本校验 SHA-256。Release 可执行文件 SHA-256 为 `7db39dd6211719f1ab864c69504315f91c7b877c37ae43e1e1f32074fa93fc08`。标准及最大辅助字号下，三套外观共 12／12 组通过首排网格、可点工具和显示菜单检查。暖纸书架在四种设备与字号组合均通过取消导入与格式筛选。

[标准字号的 iPad 清透书架](native/ios/验收/2026-12-09/ipad-ios-26-4-standard-baseline.jpg)保留左侧书架导航及四列竖向封面。[最大辅助字号的 iPhone 墨色书架](native/ios/验收/2026-12-09/iphone-ios-26-4-large-before-title.jpg)显示两列完整封面、放大的搜索框和独立工具行，搜索框上方有大段留白，书架标题未显示。此问题由实际截图发现，标题调整另外复测。

截图由 XCUITest 在打开显示菜单之前采集。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-layout-only --shelf-evidence-dir <新目录>`。保留两张压缩后的代表图，原图、模拟器、样书和构建临时目录已清理。

### SYS-01 当前 Android 发布包系统分屏回归（2026-12-09）

使用 APK `037865d62bbfb16d07cf5a8ba32ae0828d69f2a40aef71bf9eb9b962ad07aa68` 的本地测试签名副本，在 Android 14 Pixel Tablet 隔离模拟器与系统「设置」并排。日文竖排 EPUB、阿拉伯文 TXT 和 EPUB、繁体 Big5 TXT 共 4／4 通过。实际窗口宽度均为 2560→1270→2560 px。四本均在分屏读取第二章原文，打开目录核对对应章节，再恢复全宽并核对原文位置。日文 EPUB 还核对了恢复前后的可见原文段落交集。

运行中有一次 UIAutomator 返回空根节点，后续抓取成功。日文用例退出分屏时触发重新定位分隔线，重试后恢复全宽。此次未出现此前日文正文节点缺失的现象，仍需诊断其偶发条件。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --system-split-only --apk <当前未签名 APK>`。临时设备、签名和样书已清理。

同一 APK 换用 Android 14 Google APIs ARM64 的 Pixel Tablet 隔离镜像再运行一轮。设备报告 WebView 为 `com.google.android.webview` 113.0.5672.136。四份样书仍为 4／4，窗口宽度和原文回读结果一致。此镜像开跑时出现多次 UIAutomator 空根节点，日文用例退出分屏时两次重新定位分隔线后恢复。两种镜像均已实际复测，日文正文节点偶发缺失仍未定位。隔离设备和临时文件已清理。

### VIS-01 iPhone 最大辅助字号显示原生书架标题（2026-12-09）

书架在紧凑宽度且开启辅助字号时使用系统行内标题。「书库」出现在搜索框上方，屏幕顶部留白缩短，首排仍为两列竖向封面。初次将行内标题应用到全宽 iPad 时，原生导航栏未提供预期的标题节点，最终改动限定于紧凑宽度。对照[改前画面](native/ios/验收/2026-12-09/iphone-ios-26-4-large-before-title.jpg)与[修复后的 iPhone 墨色书架](native/ios/验收/2026-12-09/iphone-ios-26-4-large-ink-dark.jpg)。

iPhone 16 Pro 在 iOS 18.1 与 26.4、iPad Pro 11 英寸 M4 在 iPadOS 26.4，共 18／18 组通过。各环境均导入十二份样书并核对 SHA-256，检查三套书库外观、两种字号、格式筛选、取消导入及工具行。两套 iPhone 系统另在最大辅助字号下确认导航栏标题存在且位于窗口内。全宽 iPad 在标准字号仍为 5／4／5 列，在最大辅助字号下三套均为四列。[iPad 最大辅助字号截图](native/ios/验收/2026-12-09/ipad-ios-26-4-large-warm-paper.jpg)显示书卡菜单的省略号超出圆形底板，该视觉问题单独跟踪。

26.4 Release 可执行文件 SHA-256 为 `dc6652b4690086d54a4e525a9cf3cbf5bf043c06b6fa127cba5d5e6c6411d5be`，18.1 为 `28a0cb5a92f79384954ba5b886b4483d5cd4d635d477a04a3d2fda9da1fbf425`。本轮设备版未签名 IPA SHA-256 为 `baf2017b1514a67e429e4875f0ef9cd5a1c7c633c561e0a6fa8620f4fb910899`，ZIP 为 `4062b97cdaae7e3683a3db51a962bd1910714453b6cc144bfeec8a3fe607ae67`，两份归档内 18 个文件一致。临时模拟器、构建、原始截图和打包暂存已清理。正式签名及真机仍待验收。

### SYS-01 当前 Android 发布包 TalkBack 焦点回归（2026-12-09）

在 Android 15 Pixel 6 隔离模拟器安装 APK `037865d62bbfb16d07cf5a8ba32ae0828d69f2a40aef71bf9eb9b962ad07aa68` 的本地测试签名副本。系统 TalkBack 已绑定，触摸探索已启用。阿拉伯文 RTL TXT 和日文竖排 EPUB 在系统浅色、深色、手动护眼、系统切回浅色后保留护眼、恢复跟随书库五个阶段，逐一核对截图纸色及当前可见原文，向正文节点发出聚焦动作并从无障碍焦点读回原文。10／10 通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-theme-only --apk <当前未签名 APK>`。本轮覆盖全屏纸色切换和节点焦点。分屏偶发缺失、实体设备和听到的实际播报仍待验收。隔离模拟器、样书、仪器包和测试签名已清理。

### VIS-01／LIB-02 iPad 书卡菜单在最大辅助字号下保持清晰（2026-12-09）

iPad 书卡菜单原先继承系统辅助字号，省略号的两端会伸出圆形底板。修复后菜单符号保持 16 pt，操作区域仍至少 44×44 pt。iPadOS 26.4 的 iPad Pro 11 英寸 M4 在标准及最大辅助字号均点开暖纸书架的单书菜单，确认「编辑书籍信息」存在，关闭菜单后继续核对书架布局。三种外观两种字号共 6／6 通过。两张同尺寸画面可直接比较[修复前](native/ios/验收/2026-12-09/ipad-ios-26-4-large-warm-paper.jpg)和[修复后](native/ios/验收/2026-12-09/ipad-ios-26-4-large-warm-paper-menu.jpg)。

Release 可执行文件 SHA-256 为 `f20f7b40a7235b19f2aa8b7df344004f335f1eb2546d3c56795dd69f006e6967`。十二份样书入库均核对原件哈希。临时模拟器、样书、构建和其余截图已清理，保留最大辅助字号的对照图。

### SYS-01 Android 15 平板复现竖排正文无障碍节点缺失（2026-12-09）

使用 APK `037865d62bbfb16d07cf5a8ba32ae0828d69f2a40aef71bf9eb9b962ad07aa68` 的本地测试签名副本，在 Android 15 Google APIs Pixel Tablet 隔离模拟器开启 TalkBack。两轮中，阿拉伯文 RTL TXT 均通过全部五项纸色与焦点检查。日文竖排 EPUB 首轮在系统切为深色时失败，第二轮在手动护眼状态下系统切回浅色时失败。两次前台 WebView 均有文档子节点，预期原文匹配失败，同时截图纸色符合该阶段。两轮失败的 WebView 屏幕区域分别是 2520×1288 px 和 1560×2248 px。

新增 `tablet35` 测试配置，可用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-theme-only --apk <当前未签名 APK>` 复跑。这个用例覆盖全屏系统主题切换，另有独立的系统分屏验收。临时模拟器、样书和签名已清理。

<a id="apple-final-device-candidates"></a>

### VIS-01／LIB-02 iPhone 书架显示单书操作入口（2026-12-09）

iPhone 的原生书卡右上角新增可见的更多按钮，菜单复用现有单书操作，仍可长按书卡打开。封面上的合成书名移至底部，避免挡住操作图标。标准字号的暖纸和墨色书架各三列、清透两列，最大辅助字号三套均两列。保留[标准暖纸](native/ios/验收/2026-12-09/iphone-ios-26-4-standard-warm-paper-menu.jpg)和[最大辅助字号墨色](native/ios/验收/2026-12-09/iphone-ios-26-4-large-ink-dark-menu.jpg)两张代表图。

iPhone 16 Pro 在 iOS 18.1 与 26.4 下各导入同样的十二份样书并校验 SHA-256。每台检查三套外观、标准和最大辅助字号，共 12／12 通过。暖纸书架在四个系统和字号组合均检查至少 44×44 pt 的操作区域，实际点开菜单、确认「编辑书籍信息」可见，再点空白处关闭。首次 XCTest 的 44 pt 宽度读数因小数坐标报告为 43.999999999999986 pt，复跑断言采用 0.01 pt 测量容差。

Release 模拟器可执行文件 SHA-256 为 `e610a194031b2fb55a669b4bdc02109558ab6875abcec33f074486bd7cde5f50`。本地未签名 IPA SHA-256 为 `3b1e2fae1a9e3d509df0defec4307fafe4ca06fa0cfd7d4015c814e53197037c`，ZIP 为 `835f57e95bd2531fa4387237900f0e519beda8fe6883f6aa2209ae212953c159`，两包的 18 个应用文件一致。临时模拟器、样书、构建与原始截图已清理。列表模式菜单和真机留待专项验收。

### SYS-01 Android 系统切换深浅色时保留竖排正文节点（2026-12-09）

Android 15 平板原发布包在全屏切换系统深浅色时，两轮均出现过日文竖排 EPUB 无法从无障碍树回读正文。修复版在已有测量结果且竖排阅读叶可复用时保留 WebView，更新纸色和界面。其他阅读视图仍走原有 Activity 恢复路径。

同一 Pixel Tablet Google APIs 配置用临时构建及最后的发布 APK 各复测一轮，均通过 10／10。阿拉伯文 RTL TXT 与日文竖排 EPUB 在五个主题阶段逐一核对纸色、可见原文和 TalkBack 焦点回读。回读包含之前失败的日文系统深色和护眼状态切回浅色两项。测试使用 `--device tablet35 --talkback-theme-only`。分屏偶发缺失仍单独跟踪。

发布 APK SHA-256 为 `8ef09f44dba4b3cef75931d9b4f7e6a3756a16cc68b563d0f5f637a8270ec5bd`，AAB 为 `dcef8fed3e44b3d291af6cdbcc320b105b2ef1437499116f5788de845424c70d`。Release lint、归档完整性及两包哈希核对通过。平板测试的临时设备、样书、签名和构建已清理。

<a id="android-final-tablet-split"></a>

### SYS-01 Android 最终候选的手机焦点与平板分屏回归（2026-12-09）

发布 APK `8ef09f44dba4b3cef75931d9b4f7e6a3756a16cc68b563d0f5f637a8270ec5bd` 在 Android 15 Pixel 6 隔离模拟器同时检查原生阿拉伯文 RTL TXT 的焦点和纸色。TalkBack 启用后，五阶段 5／5。系统切入深色和护眼下切回浅色时，测试等待原文焦点自动回到相同正文，两个阶段均通过。复跑用 `--device phone --talkback-text-focus-only --apk <当前未签名 APK>`。

同一 APK 在 Android 14 Pixel Tablet 与系统「设置」分屏，日文竖排 EPUB、阿拉伯文 TXT、阿拉伯文 EPUB 和繁体 Big5 TXT 共 4／4。实际窗口宽度均为 2560→1270→2560 px。分屏中读到同一第二章，退出分屏后再次核对原文位置。日文样本另外核对进入与退出分屏前后的可见原文段落交集。阿拉伯文 TXT 与 EPUB 之间曾遇到一次 UIAutomator 空根节点，后续抓取成功。此前偶发的日文分屏正文节点缺失在本轮未出现，仍独立跟踪。复跑用 `--device tablet --system-split-only --apk <当前未签名 APK>`。测试模拟器、样书、签名和中间文件已清理。

<a id="android-final-apk-api26"></a>

### FMT-01／FMT-02 最终 Android APK 在 Android 8.0 的多语言冷启动（2026-12-09）

发布 APK `8ef09f44dba4b3cef75931d9b4f7e6a3756a16cc68b563d0f5f637a8270ec5bd` 用本地测试签名安装在 Android 8.0 Pixel 2 隔离模拟器。六语种 TXT／EPUB 经系统文件选择器导入，读到末页后结束进程、删除导入原件，再从本地书库打开并检查末页原文。十二份均通过。繁体 Big5 TXT 恢复第 20／20 页，日文竖排 EPUB 恢复第 16／16 页，阿拉伯文 RTL TXT 与 EPUB 分别恢复第 25／25 页和第 20／20 页。复跑参数为 `--device api26 --cold-only --apk <当前未签名 APK>`。隔离设备、测试签名和样书已清理。

同一 APK 在另一台 Android 8.0 Pixel 2 隔离模拟器完成四份日文 EPUB 的方向专项，4／4 通过。两份显式声明从左向右翻页的样书分别采用左起和右起竖排，均核对注音与行内横排数字、右缘前进及左缘返回。两份横竖混排样书核对章节各自的页缘与滑动方向、返回同一页及原文。前两份还通过系统 Page Down／Page Up 和关闭选区后翻页。复跑用 `--device api26 --direction-only --apk <当前未签名 APK>`。隔离设备、样书、测试签名和构建均已清理。

### VIS-01／LIB-02 iPhone 列表和封面之间的单书菜单（2026-12-09）

iOS 26.4 的 iPhone 16 Pro Release 在标准和最大辅助字号下各通过一次全流程。暖纸书架先从封面切到全宽单列，确认首本书保持一致、单书操作区至少 44×44 pt。分别在封面和列表点开原生菜单，实际进入「编辑书籍信息」后取消。再切回封面，检查同一本书的卡片宽度恢复。两种字号及三套外观共 6／6 通过。

最初测试用固定空白坐标关闭菜单，最大辅助字号下未能可靠关闭。复跑改用菜单打开原生编辑页并点取消。Release 模拟器可执行文件 SHA-256 为 `0b3584b1032da1c7bdb405c6306ae669b769bbfffe733197642130d3cc7e1823`，十二份样书入库均核对哈希。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-layout-only`。临时模拟器、样书和测试构建已清理。

### RD-02／RD-03 当前 iPadOS 26.4 书架构建的系统分屏复验

当前 Release 在 iPad Pro 11 英寸 M4 模拟器重新执行 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only`，可执行文件 SHA-256 为 `17019951a7309483b836217642aac109ade28f94f2628ea004255738f266c044`。经系统入口导入四份样书并核对 SHA-256。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 均通过 834→412→834 pt 的系统分屏，保留第二章原文位置。窄窗可打开临时目录，恢复全宽后停靠目录重新出现并仍选中同一章，**4／4**。临时模拟器、样书、构建和报告已清理。

### SYS-02 当前 iPhone 与 iPad 的阅读数据分享后冷启动

iOS／iPadOS 26.4 的 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 使用当前原生 Release 与临时模拟器签名，执行 `--shared-exchange-cold-only`。两端通过系统分享接收 Windows v1 JSON，取消后仍能再打开，确认合并后立即结束进程，从原书库冷启动恢复 EPUB 第二章位置、一条共享书签以及导入的默认 EPUB 布局，**2／2**。iPhone 首跑通过，可执行文件 SHA-256 为 `1c280717a1a3501265b09b7e64639863192d4aae68807146cec94bee77252461`。同轮 iPad 在扩展的完成按钮出现前中断，发送端模拟器日志记录 XPC fault。iPad 用同源码在新的隔离模拟器单独复跑通过，可执行文件 SHA-256 为 `7f47d4435735da94cecb2493d6ede19add3bd97faa5404fcbf227ab512af959a`。没有改动原生分享实现，首轮中断原因未确认。临时签名、样书、构建及模拟器已清理。

<a id="apple-compact-large-text-contents"></a>

### RD-02 iPhone SE 最大辅助字号目录使用全高面板

在 iOS 26.4 的 375 pt iPhone SE 第三代模拟器以最大辅助字号打开简体 TXT。原构建点开阅读工具的目录之后，辅助功能树未找到第二章。目录此前仍默认使用半高面板，现与阅读进度、搜索和脚注相同，在辅助字号下采用全高面板。修订版可点选第二章，继续跳到第 25／25 页并冷启动恢复同页。章节样本和阅读测试入口保持一致。

修订版 arm64 设备候选已用 `native/ios/build-ios.sh` 重建。IPA SHA-256 为 `f814367a87821b8f2a03bdf1770945e8db79e3520cd08cc3f79da46201a848d4`，应用 ZIP 为 `ebd70b9aad36176ce26991dc0d0c4cb7181ba3c5ace6617ff028dc97e37a7dde`。两包的 18 个文件逐一一致，核对主应用及分享扩展最低 iOS 18.0、10 个文档类型与三种界面语言。临时打包文件已清理。

修订后的 iPhone SE Release 在 iOS 26.4 最大辅助字号完成六种语言十二份样书的完整回归，**12／12**。入库逐本核对哈希，通过正反翻页、目录进入第二章、跳末页、结束进程与冷启动重开。繁体 Big5 TXT 恢复第 25／25 页，日文竖排 EPUB 恢复第 23／23 页及原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 31／31 和 26／26 页并读回末段。模拟器可执行文件 SHA-256 为 `63f28889ef26b7af2bbbcdad4dccf16878abca570605352ac8020649dec47eee`。可用 `--device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --large-text-only` 复跑。临时模拟器、样书、构建和报告已清理。

iPadOS 26.4 的 iPad Pro 11 英寸 (M4) 用修订源码在默认与最大辅助字号各复跑系统分屏。两轮均验证繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 的导入字节、第二章正文，以及 834→412→834 pt 宽度变化时的章节保持。窄窗临时目录可操作，复原后停靠目录仍选中同一章，**8／8**。两轮 Release 模拟器可执行文件 SHA-256 分别为 `e36658f737842c9e5269bce1a51ab6566d897aa2c5538dee0ac6a12a517e3d60` 和 `fb496d4fd2cc9de5dca7c1464e13b344f2b16dd6e774360541bf11273954c197`。在 `--device ipad --system-split-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 后加 `--maximum-text-size` 可复跑最大字号。临时文件已清理。

iOS 18.1 的 iPhone SE 第三代也以最大辅助字号完成 **12／12**。系统导入的十二份样书逐本校验，均从全高目录进入第二章，随后跳末页、结束进程并冷重开，核对同一页和原末句。繁体 Big5 TXT 恢复第 25／25 页，日文竖排 EPUB 恢复第 23／23 页和原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 31／31 和 26／26 页。Release 模拟器二进制 SHA-256 为 `cc724a1062cde17e7065388c1075435b84e8f87d54c24e718d0f48ae888a2af4`。复跑将 iPhone SE 的系统参数换成 `com.apple.CoreSimulator.SimRuntime.iOS-18-1`。临时文件和模拟器已清理。

<a id="apple-shelf-list-menu-ipad"></a>

### VIS-01／LIB-02 iPhone 与 iPad 列表单书菜单（2026-12-09）

iOS／iPadOS 26.4 的 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 各通过系统入口导入 12 份样书，文件哈希全部相符。标准及最大辅助字号下，在暖纸书架切换封面至列表，确认首本书不变，使用同一本书的原生操作菜单进入编辑页并取消，再切回封面核对原书与卡片宽度。**4／4** 组通过，操作入口均核对至少 44×44 pt。三套书架外观和两个字号共 **12／12**，取消系统导入回到书架 **4／4**。

Release 模拟器可执行文件 SHA-256 为 `57db4c8fb32ef8e5e56fae9b170475f38f1ac0a45c5ea7a4958e15ba6d57cadb`。改动在验收测试中，原生布局代码沿用当前实现。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-layout-only`。临时模拟器、样书、构建和测试报告已清理。

将运行时换为 `com.apple.CoreSimulator.SimRuntime.iOS-18-1` 完成旧系统复验。iPhone 和 iPad 各校验 12 份导入样书，列表菜单与首本位置保持 **4／4**、书架外观 **12／12**、取消系统导入 **4／4**。首轮 iPhone 在最大辅助字号下打开墨色书架显示菜单时，模拟器崩溃栈指向 XCTest 的辅助功能查询与日志回调。测试改用事先测得的显示按钮中心点按，仍检查实际菜单内容。在新的隔离设备上完整复跑通过，Release 可执行文件 SHA-256 为 `1085564f5a949c96b86ce7fa6ad211cd6b15d561ab1c718b3bfa3801dc1a7c33`。临时构建、样书和模拟器已清理。

在 iOS／iPadOS 26.4 的同两种设备上扩充列表收藏验收。标准和最大辅助字号下，通过同一本书的列表菜单执行「加入收藏」与「移出收藏」，再次打开菜单核对操作恢复为「加入收藏」，切回封面核对该书仍在首位。四组收藏往返 **4／4**，三套外观 **12／12**。本轮核对列表菜单状态和首本位置。Release 模拟器可执行文件 SHA-256 为 `85298e0cf4f4522a0bc0e1d7c235b74f5f5c0aa2e6464d83b72a7a7d87b67f96`。仍用 `--shelf-layout-only` 入口，临时构建、样书和模拟器已清理。

**VIS-01 iPhone SE 窄屏。** iOS 26.4 的 iPhone SE 第三代（375 pt）隔离模拟器导入 12 份书并核对哈希。标准、最大辅助字号均通过同一本书的列表菜单、收藏往返及切回封面后的首位核对，**2／2**。三套外观 **6／6**，标准字号为 3／2／3 列，最大辅助字号均为两列、卡片宽约 160.5 pt。两档字号的取消系统导入及格式筛选也通过。Release 可执行文件 SHA-256 为 `917d67d51301a0b3364f6197e471c84eb7eac818fcfdbb93a1ced408d402d92d`。可用 `--device iphone-se --shelf-layout-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑。临时模拟器、样书、构建和结果已清理。

<a id="android-shelf-list-favorite"></a>

### LIB-02 Android 列表收藏操作（2026-12-09）

修订 APK `b76903bb8a5a19f6a106184034423febda64ac0479f43dfadcbb85db6d94700c` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器通过列表收藏专项。标准和 200% 字号下，在暖纸书架从封面切至列表，长按同一本首位书目，依次加入及移出收藏。重新长按核对菜单恢复「加入收藏」，再切回封面核对原首排及位置。**4／4** 组通过。同轮三套书架外观 **12／12**，取消系统导入并回到原书架 **4／4**，平板 200% 字号的窄视口菜单与恢复全宽侧栏也通过。复跑用 `--device both --shelf-layout-only --apk <修订 APK>`。临时模拟器、样书和测试签名已清理。

Android 原生书架列表新增可见的单书操作按钮，使用 48×48 dp 操作区和中、英、日书名标签。在相同手机和平板配置、标准及 200% 字号下，均点按该按钮对同一本书加入及移出收藏，再用长按验证同一菜单仍可打开。切回封面后核对原首排及位置，**4／4**。三套外观复验 **12／12**。候选 APK 和 AAB 位于本地 `release/android/d5ca15e41c5d-4398d828cb3e/`，分别为 SHA-256 `d5ca15e41c5dafa476230f16c1ebc6c7bede16c2c5b022b643ae8ef5baaedbc0` 和 `4398d828cb3e2205b6fc05b1fda44fbe4f50fd5dc514de9a96b7b38e36703aa2`。Release lint 和包校验通过，分包安装验收仍跟踪实际构建哈希。

同一列表按钮候选 APK 在 Android 15 Pixel 6 原生仪器回归 **12／12**。繁体 Big5 往返编码仍保持原文偏移，日文竖排及阿拉伯文 RTL 通过翻页、跳到末页、搜索返回和旋转后原文高亮。临时测试产物已清理。

同目录 AAB 用 bundletool 1.17.2 分包安装至 Android 15 Pixel 6 ARM64 模拟器，系统内存页为 16,384 字节。三个分包通过 16 KB ZIP 对齐校验及设备读回哈希比对。六种语言的 TXT／EPUB 冷启动续读 **12／12**。关闭进程并移除导入原件后，繁体 Big5 TXT 与日文竖排 EPUB 均恢复第 14／14 页，阿拉伯文 TXT／EPUB 分别恢复第 17／17 页与第 14／14 页，辅助功能树均读回末句。未生成失败证据，临时镜像、模拟器、测试签名、分包及样书均已清理。

**SYS-02 覆盖安装。** Android 8.0 Pixel 2 与 Android 14 Pixel Tablet 模拟器先装 `b76903bb…`，逐本导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT，跳到末页并移除系统导入原件。以同一临时证书覆盖安装 `d5ca15e4…`，设备端核对签名后的替换包哈希。两台均从原书库冷启动重开三本，恢复同一末页和末句，**6／6**。手机三份分别为第 20／20、16／16、25／25 页，平板分别为第 13–14／14、10／10、13–14／14 页。复跑用 `--cold-only --upgrade-from <旧 APK> --apk <新 APK>`。临时模拟器、签名和样书已清理。

**SYS-01 列表按钮 TalkBack 焦点。** 同一 `d5ca15e4…` APK 在 Android 15 Pixel 6 和 Pixel Tablet 模拟器各开启 TalkBack、触摸探索及 200% 系统字号。长书名阿拉伯文 TXT 与日文竖排 EPUB 的操作按钮均能独立取得系统无障碍焦点，读回节点的完整书名标签，激活后核对菜单标题。加入和移出收藏后检查书库中仅目标书目的状态变化，两个设备共 **4／4**。用 `--device phone` 或 `--device tablet35` 加 `--talkback-shelf-actions-only --apk <当前 APK>` 复跑。模拟器、测试签名与测试书目已清理，实际语音播报仍待真机验收。

**SYS-02 APK 覆盖到 16 KB AAB 分包。** Android 15 Pixel 6 ARM64 模拟器确认运行时页大小为 16,384 字节。先装 `b76903bb…` APK，经系统文件入口导入三份样书并读到末页，停止进程并移除导入原件。用同一临时证书签署 `4398d828…` AAB 的基础、ARM64、xxhdpi 分包并覆盖安装，三个分包均完成 16 KB 对齐校验和设备读回哈希比对。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 分别恢复第 14／14、14／14、17／17 页及原末句，**3／3**。模拟器对初始 APK 不支持增量安装，ADB 回退流式安装成功。复跑用 `--device phone16k --cold-only --upgrade-from <旧 APK> --bundle <当前 AAB> --bundletool <可执行文件>`。临时 SDK、镜像、模拟器、样书和签名均已清理。

**VIS-01 列表大字画面。** 用同一 APK 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 重跑标准及 200% 字号的书架测试。收藏和列表切换 **4／4**、三套外观 **12／12**。逐张核对暖纸 200% 字号列表图，书名、格式和行尾更多按钮均可辨认，截图保留手机底部导航与平板双侧栏差异。复跑可给 `--shelf-layout-only` 加 `--shelf-evidence-dir <新目录>`。仅保留两张压缩截图，原图及其他临时文件已清理。[手机](native/android/验收/2026-12-09/phone-warm-paper-list-large.jpg) · [平板](native/android/验收/2026-12-09/tablet-warm-paper-list-large.jpg)

**VIS-01 320 dp 手机窄窗。** Android 15 Pixel 6 隔离模拟器安装同一 APK，按显示密度将实际窗口宽度缩至 840 px（320 dp），并核对系统字号为 200%。暖纸书架的搜索、显示和导入三个操作区均在窗口内，宽高至少 48 dp，且横向不重叠。通过显示菜单切到列表，从同一本英文 EPUB 的独立操作按钮加入收藏、移出收藏，再切回封面并确认书卡依旧可访问。窄窗验证通过，临时模拟器、样书和测试签名已清理。

**FMT-02c Android EPUB 脚注及书内链接回归。** 当前 APK `d5ca15e4…` 在 Android 8.0 Pixel 2 与 Android 15 Pixel 6 隔离模拟器均通过。通过系统辅助功能节点打开脚注及书内链接，核对跳转到目标原文、返回原位、带样式链接上的高亮、竖排 EPUB 旧分页位置迁移和搜索标记。新增 `--epub-link-accessibility-only` 可用当前 APK 在独立模拟器复跑，样书、仪器包与测试签名随测试自动清理。本轮实测系统辅助功能动作，实体设备用 TalkBack 实际操作仍待验收。

<a id="apple-book-details-retry"></a>

### LIB-01／SYS-01 iOS 与 iPadOS 书目信息保存重试（2026-12-09）

编辑书目信息时，保存失败会在原表单显示本地化提示，保留书名和作者草稿，可在原处修改或重试。书库单元测试验证空白书名、含空字符和超长输入均保留原索引字节，也验证合法编辑继续兼容阅读数据交换。

iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 18.1 Release 模拟器在中、英、日三种界面分别阻断真实索引写入，核对原表单仍显示两项草稿，失败前的书目仍完整。恢复写入后在同一表单保存，书名和作者成功落盘，书目 ID 和原书名保持，**6／6**。复跑用 `--book-details-only`。两个模拟器与暂存目录均已清理。

已重建供 iPhone／iPad 使用的未签名 arm64 Release。IPA SHA-256 为 `da3571402b6acfa846cd151624d57cced1392bad086acc74383556e43eff331f`，ZIP 为 `7ba96e89e812ed436542a0bc78f630ba871e0d5abe2131c727dfe7065f40714d`。两份归档各有 18 个对应文件逐一一致，最低 iOS 18.0，主应用和分享扩展的三语资源及 10 种文档声明通过核对。真机签名安装待验收。

<a id="apple-share-representation-fallback"></a>

### LIB-01 iOS／iPadOS 分享和拖放附件回退（2026-12-09）

系统附件提供方给出失效的本地文件地址时，导入会继续尝试提供方声明的可用文件副本。原地址的 `.json` 后缀会保留阅读数据路径和 64 MiB 限制。可用副本在系统回调返回前复制，以免系统清理临时文件。目标不可写、附件超限或用户取消时停止处理该附件。

iPhone 16 Pro 的 iOS 18.1 Release 模拟器通过原生 XCTest **4／4**。逐项核对失效地址及首种文件表示读取失败后采用 EPUB 副本，原书字节和导入队列保持正确。另验证 `.JSON` 回退及超限拒绝、既有多文件拖放去重与损坏提示、ODT 文件原样复制。主应用和嵌入的分享扩展通过 Release 构建，临时模拟器及编译目录已清理。

2026-12-10 在 iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 18.1 模拟器打开真实系统分享面板，由独立发送应用声明失效的文件 URL 与可用的 EPUB 表示。只替换为旧复制实现的 iPhone 对照构建在分享扩展的成功提示断言处失败。修复后的两台设备均收到完成提示，核对发送端 EPUB 表示确实被读取，入库副本与原文件逐字节一致，并在原生阅读器显示开篇原文。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --shared-exchange-fallback-only`。正式签名真机复验仍待完成。

从 `f566d7c9` 的生产源码重建的设备版 arm64 Release，IPA SHA-256 为 `ec58fbd34dbcd362bee66ac8abc138311898f3e17e6d226e0dbda63d94db0715`，应用 ZIP 为 `fdb8af8d371139059cd61e15d2bf93a468120644c5464e7079c5169e7ef6abb9`。两份归档的 18 个文件逐一一致。

<a id="apple-files-mixed-batch"></a>

### LIB-01 iOS／iPadOS「文件」混合批量导入（2026-12-09 至 12-10）

由宿主写入模拟器的辅助应用文档目录时，iPadOS 26.4 的「文件」选择器显示六份 TXT 和六份 EPUB 均已选中，应用继续运行 45 秒后书库仍只有六份 EPUB。独立 UIKit 探针在打开原件模式复现了回调只返回六个 EPUB 地址，复制模式返回十二个地址，逐本 SHA-256 一致。调整允许的文件类型未稳定消除遗漏。正式候选包沿用原有选择器和书库复制流程。

新验收让独立辅助应用在模拟器内从自己的应用包发布同一组样书。同一个 Release 构建在 iPhone 16 Pro 与 iPad Pro 11 英寸（M4）的 26.4 模拟器各通过 12／12，入库哈希逐一一致。iPad 的另一轮独立运行也通过十二份。实体设备上的外部文件提供方交接仍待验收。

用 `python3 -B native/tests/verify_apple_multilingual.py --files-import-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复验。测试核对选择器选中状态，应用仍在运行时检查十二份书目均落盘，再逐本核对入库字节和每份样书的书目数量。


<a id="apple-empty-download"></a>

### SRC-02 iOS／iPadOS 空下载与重试（2026-12-10）

旧版在 iPhone 16 Pro 的 iOS 18.1 Release 上把无正文的 HTTP 200 和 HTTP 204 标为已下载并允许预览，旧索引中已下载和中断中的空文件也会恢复为已下载。两项回归用例在旧版均失败。修复后空响应进入失败状态，未发布空书。重试取得有效 EPUB 后可预览，文件字节与原件一致。重启会把旧的空下载记录恢复为失败并提供重试入口。

iPhone 与 iPad 的 18.1 Release 模拟器各通过 22 项书源和下载队列 XCTest，包含两项新增的确定性空下载用例及本地 HTTP 故障书源用例。手机用例全部通过后，双设备命令停在 Xcode 的收尾阶段。使用同一构建单独运行的 iPad 命令以 0 退出。

更新后的 arm64 IPA SHA-256 为 `cdbae122daac24ca8a7b67045e68d58b69883eb9752a71d725ee7849902bc46d`，应用 ZIP 为 `a709e375838d39d94fba406767ca28413100cd634b0f5528342fe3347be6f34a`。两份归档逐一校验主应用与分享扩展的 18 个文件、10 种文档类型和三语资源，最低 iOS 18.0。

<a id="android-empty-download"></a>

### SRC-02 Android 空下载与原队列位置重试（2026-12-10）

同一 HTTP 夹具先以 HTTP 200 返回零字节 EPUB，恢复后在原地址返回完整 EPUB。旧 APK `b10c8fe4…` 在 Android 15 Pixel 6 把空响应标为系统状态 8（成功）。修复版 Release APK `ef87c50f0838459b58d6813b6e57ea2476146494c889097bba0523ba7cadf434` 在 Android 14 Pixel Tablet 判定失败并持久保存空文件原因。下载页显示对应提示，仅提供重试和移除，直接打开和复制预览均被拒绝。

在测试服务器恢复原文件后，从实际下载页点重试。记录保留原地址、文件名及队列顺序，下载所得 EPUB 与服务器原件逐字节一致，原生解析可以打开分页。中断后重试、网页误回及文件超限亦通过，专项退出码为 0。Android 15 修复版的尝试在模拟器进程中断前未进入上述断言。使用 [本地故障书源](README.md#书源故障样本) 与 `--download-faults-only` 可复跑。临时签名、样书和隔离模拟器已清理。

### SYS-01a Android 预览恢复提示语言（2026-12-09）

将下载预览恢复、正文显示失败、保存书目和保存批注的提示改用系统语言资源。Android 8.0 Pixel 2 和 Android 15 Pixel 6 隔离模拟器安装 Release APK，分别设置简体中文、英语和日语，恢复一份指向缺失下载项的预览记录。六组均核对系统对话框的标题和正文，点击确认后验证旧预览记录清除并显示对应语言的下载页。可用 `--localized-preview-only` 在这两个设备配置复跑。Release 构建与 lint 通过，临时模拟器、样书和测试签名随运行清理。

<a id="android-catalog-refresh-position"></a>

### SRC-01 Android 刷新 OPDS 时保留当前条目（2026-12-10）

在一个隔离的 Android 15 Pixel 6 上，用同一个原生仪器测试比较旧版 `60625f8c…` 与修复版 `b10c8fe4…` Release APK。两版分别通过真实本地 HTTP 获取 OPDS 目录两次，第二次在当前视口上方新增九个同名条目。旧版可见条目从第 20–28 卷变为第 11–20 卷，第 20 卷由 y=390 移到 y=2016。修复版按条目标题与链接识别同名书目，刷新后仍显示第 20–28 卷，九个条目的像素坐标逐一一致。刷新后的地址沿用本次请求解析出的地址。

Android 14 Pixel Tablet 安装同一发布 APK，使用宽屏布局另测两次真实 OPDS 请求。新增九个同名条目后，目录仍显示第 18–26 卷，九行顶边保持在 180、322、464、606、748、890、1032、1174 和 1316 px。仪器测试定位包含书目操作的滚动区，并以 0 退出。

用 `python3 -B native/tests/verify_android_multilingual.py --device phone --catalog-refresh-position-only` 复验。临时构建、测试签名、HTTP 夹具和隔离模拟器均已清除。

从 `05914c61` 的生产源码重建未签名候选包，Release lint、归档完整性及 APK 的 16 KB ZIP 对齐检查通过。发布 APK SHA-256 为 `b10c8fe48ccac8bec8c681ea44a4777588ea11fc07241d7bbdbfe38c982f8e45`，与专项实测 APK 字节一致。AAB 为 `ac9ae9d22ea7acebf0c214b9a4cd118cefc14ee2fff71af79fb1be5b2c1816b8`。

<a id="android-shelf-position-regression"></a>

### LIB-02a Android 书架列表操作保留滚动位置（2026-12-09）

在两台隔离的 Android 15 Pixel 6 模拟器分别安装修复前后的 Release APK。每轮从系统「文件」导入十二份多语言 TXT／EPUB，切到列表并向下滑过首条书目。修复前从可见行添加收藏后，日文书目从 y=298 跳到 y=999。修复版 APK `81c63d69d4d544a90b289c3fcc9c1f34e8817cb983be8c754421cd1afc4e9acc` 添加和移出收藏后，当前可见书目顺序及行坐标均保持一致。最后重新打开同一本书的菜单，确认可以再次添加收藏。可用 `--device phone --shelf-favorite-viewport-only --apk <未签名 APK>` 复跑。

书目资料保存、分组调整、读完日期修改和封面／列表切换也复用原有视口恢复。该轮界面回归覆盖列表收藏动作。Release lint 与归档完整性检查通过，修复版 AAB 为 `78246069ed10abd3902884026da9930a4227ed151d8c438606be1daeb381047e`。模拟器、测试签名、样书和修复前临时包已清理。

同一修复版 APK 在新的 Android 15 Pixel 6 隔离模拟器完成六种语言 TXT／EPUB 原生阅读器回归，**12／12**。短篇 Big5 和 GB18030 自动识别、Big5-HKSCS／EUC-KR／Windows-1256 选码及重开、日文竖排注音和直立字形、阿拉伯文 RTL 混排及系统滑动均通过。旋转后的原文搜索返回、阿拉伯及波斯数字页码也通过。APK 的 16 KB ZIP 对齐和两个未签名安装包的校验和已核对。[同版 AAB 分包实测](#android-viewport-aab16k)

Android 14 Pixel Tablet 用同一修复版 APK 经系统「文件」导入 12 份样书。滑过列表首行后，对可见的繁体 EPUB《港灣閱讀紀錄》添加和移出收藏。两次操作后可见书目顺序和行坐标保持，目标行维持在 y=212，最终菜单显示可再次添加收藏。

**SYS-02 Android 8.0 覆盖安装。** 在最低支持版本的 Pixel 2 隔离模拟器上选用 `d5ca15e4…` APK 作为旧版，以同一临时测试签名覆盖安装 `81c63d69…`。安装后从原书库分别重开三份已删除导入原件的样书，繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 恢复原第 20／20、16／16、25／25 页，逐本读回同一末段，**3／3**。平板和最低版本试验结束后均确认临时模拟器已移除。

**RD-02／RD-03 Android 14 平板分屏。** 同一 `81c63d69…` APK 在 Pixel Tablet 隔离模拟器与系统「设置」并排，窗口宽度均为 2560→1270→2560 px。日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 和繁体 Big5 TXT 逐本核对临时目录、恢复的停靠目录与第二章原文，**4／4**。用 `--device tablet --system-split-only --apk <未签名 APK>` 复跑。模拟器配置及调制解调器状态写入单次临时目录，退出后已清除，宿主同端口原有配置时间戳未变。并发试验中的 Android 15 平板未在 180 秒内完成系统启动，未进入应用验收。

<a id="android-pending-reader-back"></a>

### LIB-02／SYS-01 Android 后台开书期间的系统返回（2026-12-09）

在隔离的 Android 15 Pixel 6 模拟器，用原 APK `81c63d69…` 点首页续读卡片，在后台解析完成前按系统返回。系统焦点转到了桌面，随后无法在 SeaReader 内打开书库。测试固定后台任务的时序，并经系统返回键复现。

修复版 Release APK `60625f8c3abee741a89f828a0858dade5beaeb98fd7f867e8857b318e2d186e9` 在 Android 8.0 Pixel 2 与 Android 15 Pixel 6 各通过一次，**2／2**。从首页续读和书库分别取消尚未完成的打开，确认被取消的书未更新打开时间。再在相同书库点另一份 TXT，释放后台任务后读到该书正文，按返回仍落回原书库。Android 15 另外通过前台窗口焦点复核。成功和失败两轮的临时目录均已清除。以 `python3 -B native/tests/verify_android_multilingual.py --pending-reader-back-only` 复跑。

从 `0887b969` 的生产源码重建未签名 APK 和 AAB，Release Lint 通过。发布 APK 与专项实测 APK 的 SHA-256 一致。发布 AAB 的 SHA-256 为 `18e9bf6f55b152219a0d98a71e759f3442650f305a274879ac4c0e454b92f9ca`。

在独立 Android 15 Pixel 6 模拟器安装 `60625f8c…` 的同一发布 APK，经系统「文件」逐本导入六语种 TXT／EPUB，核对正文、跳至末页、结束进程、删除原件后重新从书库打开，十二份均恢复原末页和末段，**12／12**。繁体 Big5 TXT 和日文竖排 EPUB 均恢复第 14／14 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 17／17 页与第 14／14 页。复跑用 `--device phone --cold-only --apk <未签名 APK>`，分包验收记录对应上一版 AAB。

<a id="android-opds-aab16k"></a>

### FMT-01／FMT-02 OPDS 刷新修订版 Android 分发包 16 KB 冷启动续读（2026-12-10）

OPDS 刷新修订版 AAB `ac9ae9d22ea7acebf0c214b9a4cd118cefc14ee2fff71af79fb1be5b2c1816b8` 由 bundletool 1.17.2 分包后安装到 Android 15 ARM64 Pixel 6 隔离模拟器，实际内存页为 16,384 字节。三份测试签名包均通过 16 KB ZIP 对齐，设备端 SHA-256 与本机逐一匹配。

| 分包 | 设备端 SHA-256 |
| --- | --- |
| `base-master_2.apk` | `1f48446a53d9179b6a0dd14563a3a3781729e74d2512155b5c1db578326a934a` |
| `base-arm64_v8a.apk` | `18a56fbe9a6c91034a92bbc6b4348d71565633a963a5f41d3a512dcbbe979900` |
| `base-xxhdpi.apk` | `ae72209acbb2e4b62df5f1e3db8f83d4e4b0171e2dd237e434c78e4771254ed1` |

上一候选 `18e9bf6f…` 已完成同一运行时的分包安装，脚本曾停在首份样书的系统文件选择页。验收入口现在重新读取选择器并重试可见的同一文件行，应用重获前台即停止点击。OPDS 刷新修订版完整跑通十二份六语种样书，**12／12**。逐本检查开篇、跳至末页、强制停止进程、删除导入原件，再从书库核对原末页与末段。繁体 Big5 TXT 和日文竖排 EPUB 均为 14／14 页，阿拉伯文 RTL TXT 和 EPUB 分别为 17／17 与 14／14 页。命令以 0 退出。使用 `--device phone16k --cold-only --bundle <AAB> --bundletool <可执行文件>` 可复跑。

<a id="android-viewport-aab16k"></a>

### FMT-01／FMT-02 书架位置修订版 Android AAB 实测（2026-12-09）

Release AAB `78246069ed10abd3902884026da9930a4227ed151d8c438606be1daeb381047e` 用 bundletool 1.17.2 在 Android 15 Pixel 6 ARM64 隔离模拟器分包安装，系统报告实际内存页为 16,384 字节。临时签名的三个分包均通过 `zipalign -c -P 16 4`，并从设备读回 SHA-256 与本地匹配。

| 分包 | 设备端 SHA-256 |
| --- | --- |
| `base-master_2.apk` | `6695f615355825028b787b2b0e1b5d7f60109d14d43f067952878dcf9659aed9` |
| `base-arm64_v8a.apk` | `023e7cb6b7deb968eee2300ae2e0be5171a64bcc5310bb62544fa7f356a75095` |
| `base-xxhdpi.apk` | `bc9556a6ddee7df689ae1196cd9d093c0e1cd3bdd4646b65917629edf936ade6` |

首次使用此 AAB 在简中 TXT 的页码输入时触发系统无响应，系统事件记录指出主窗口键位输入分发超时，未进入首次冷启动续读。独立模拟器的复测通过同一简中 TXT 原页及末段检查。首次超时的触发原因仍未确认。

复测完整通过 **12／12**。逐本从系统「文件」导入、核对开篇、跳至末页、结束进程并删除导入原件，再从书库核对新进程、原页码和末段。繁体 Big5 TXT 与日文竖排 EPUB 都恢复第 14／14 页，阿拉伯文 TXT 和 EPUB 分别恢复第 17／17 页和第 14／14 页。复跑用 `--device phone16k --cold-only --bundle <未签名 AAB> --bundletool <可执行文件>`。两轮临时模拟器、SDK 副本、签名、分包与样书已清除。正式签名和实体设备验收待完成。

<a id="android-final-aab16k"></a>

### SYS-01／FMT-01／FMT-02 最终 Android AAB 的 16 KB 分包安装与续读（2026-12-09）

AAB `dcef8fed3e44b3d291af6cdbcc320b105b2ef1437499116f5788de845424c70d` 在 Android 15 Pixel 6 隔离模拟器分包安装，设备报告运行时页大小为 16,384 字节。使用本机 Gradle 缓存的 bundletool 1.17.2 和临时测试密钥提取基础、ARM64、xxhdpi 三个分包。三份均通过 Build Tools 35.0.0 的 `zipalign -c -P 16 4`，安装后从设备读回的 SHA-256 与生成文件逐一一致。

| 安装文件 | SHA-256 |
| --- | --- |
| `base-master_2.apk` | `6ad1e12edf2e9c26fa25a306c6002a7a42b81fd42503601e02a62008320d2111` |
| `base-arm64_v8a.apk` | `4478eecade0099bdd4e6c13058ca9d0ada334ea87d4959a98097894af115c6dc` |
| `base-xxhdpi.apk` | `68b8043300e54237182c3faf77784730210f6039707da0f7ffc3461737505d83` |

运行参数为 `--device phone16k --cold-only --bundle <当前未签名 AAB> --bundletool <可执行文件>`。镜像和签名位于一次性 SDK 和测试目录内。

首次用同一次分包安装执行六语种冷启动续读，前九份通过，其中繁体 Big5 TXT 恢复第 14／14 页和末段。第十份日文竖排 EPUB 经页码入口跳到第 14／14 页，辅助功能树读到页码和第二章，45 秒内未读到预期末段原文。读屏节点检查未通过，剩余两份阿拉伯文样书未执行。该轮没有保留同一时刻的截图，暂无法判定正文显示与节点缺失的关系。临时 SDK、模拟器、拆分包和签名已清理。

同一 AAB 在新的 16 KB Pixel 6 隔离模拟器完成专项复测。日文 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 共 4／4，经系统文件选择器导入并跳到末页，确认原文后终止进程、移走导入原件，从书库重开时恢复同一末页及末段。日文竖排 EPUB 恢复第 14／14 页，阿拉伯文 TXT 与 EPUB 分别恢复第 17／17 页和第 14／14 页。日文 EPUB 过程中一次 UIAutomator 返回空根节点，后续抓取读到正文。专项模拟器、拆分包与签名已清理。

原顺序完整复跑 **12／12 通过**，六语种 TXT／EPUB 逐本核对系统导入、末段、结束进程、删除导入原件及冷启动续读。繁体 Big5 TXT 与日文竖排 EPUB 恢复第 14／14 页，阿拉伯文 RTL TXT 恢复第 17／17 页，RTL EPUB 恢复第 14／14 页。日文 EPUB 测试时有三次 UIAutomator 空根节点，随后读回末段，首轮持续缺失本次未复现，问题原因仍未确认。完整复跑的 16 KB SDK 副本、模拟器、拆分包、签名和样书均已清理。

同一 SHA-256 的 AAB 重新分包并安装到 Android 15 Pixel 6 的 16 KB ARM64 隔离模拟器。去掉 `--cold-only` 运行签名匹配的原生仪器测试，**12／12 通过**。逐本验证翻页、章节续读、末段显示和返回原文位置。繁体 Big5 经 GB18030 切回 Big5 后保留原文偏移 1712，另验证 Big5-HKSCS、EUC-KR 和 Windows-1256 手动选择后重新打开。日文竖排 EPUB 显示第 14 页末段、注音和直立字形，左缘前进、右缘返回。阿拉伯文 TXT／EPUB 均核对混排 RTL 正文和页码，EPUB 另通过系统注入的右滑翻页。日文 EPUB 和两份阿拉伯文样书均通过原文搜索、旋转屏幕后的高亮及返回点校验。首次冷启动读屏节点缺失的原因仍未确认。

本轮从设备读回的分包 SHA-256 为基础包 `cbcdf9e870a2c925350ef7172301e80e2dca9731bf24cd06967e3c5b31a0cead`、ARM64 `1a5fdcb838dd4a66424bfe69b5fb148f217cfee1dbe3e7ee5bb846913bcdd908`、xxhdpi `99c663019e3a198a37e6215efd3ed4c5fb67890182aba477266dd6b654ebd37d`。临时 SDK、模拟器、签名、样书和构建输出已随测试清理。

后续冷启动复跑可加 `--cold-failure-evidence-dir <诊断目录>`。只有失败时才在关闭模拟器前保留屏幕截图及 UIAutomator 最近一次写到设备的 XML，用于区分正文未显示与辅助功能节点缺失。截图反映失败后的画面，XML 可能来自稍早的一次抓取。

用当前 Release APK `8ef09f44…` 在 Android 15 Pixel 6 ARM64 隔离模拟器实测取证。分别对日文 TXT 和日文竖排 EPUB 将临时清单里的预期末句改为不存在的文字，触发真实等待超时。两轮均在退出模拟器前保存 PNG 和可解析 XML，XML 均显示第 14／14 页，EPUB 的 XML 还包含实际末句「日本語の読み終わり。」。EPUB 过程中出现一次 UIAutomator 空根节点，后续抓取读到正文。这两次超时由测试注入，首轮 16 KB 分包的持续缺失原因仍待确认。证据与样书均放在单次临时目录，验完后已清理。

开启取证后，用原始样书和同一 AAB 在 16 KB Android 15 Pixel 6 上再跑，前九份通过。第十份日文竖排 EPUB 再次停在跳到第 14／14 页后的正文检查。截图清楚显示「日本語の読み終わり。」和上方几列竖排正文，最近一次 XML 只暴露页码、第二章及工具栏，正文区域的两个 WebView 及其子节点均无文字。两份阿拉伯文样书在这轮尚未执行。本次证据将问题定位到 WebView 正文的辅助功能暴露，具体触发机制仍待确认。仅保留这一次自然失败的 PNG 和 XML，存于本地 `release/android/diagnostics/cold16k.acVBudlY/`，其余测试文件已自动清理。

竖排正文在 WebView 提交可绘制状态后通知 Android 刷新辅助功能子树，从原有 WebView 继续暴露正文与链接。用更新源码构建临时 Release AAB `984a67374bb4a7c98407d4c272744d89d500142574b636a3a187d0e3aea62db8`，在同型号 16 KB 隔离模拟器执行同顺序的 `--cold-only` 完整复跑，**12／12 通过**。日文竖排 EPUB 跳到第 14／14 页后，系统辅助功能树读回「日本語の読み終わり。」。结束应用进程、删除导入原件并从书库重开后，仍读回同页同句。阿拉伯文 TXT／EPUB 分别通过第 17／17 页和第 14／14 页续读。成功退出未创建失败证据，临时包和模拟器均已清理。这是更新源码后的首次完整通过，偶发问题仍需跨轮及实体设备复验。

<a id="android-vertical-accessibility-candidate"></a>

### Android 竖排辅助功能修订候选（2026-12-09）

从 `054a3ca` 打包至本地 `release/android/b76903bb8a5a-ec0e85b6415e/`。Release lint、两个归档的完整性与 SHA-256 校验以及 APK 的 16 KB ZIP 对齐检查均通过。未签名 APK 为 `b76903bb8a5a19f6a106184034423febda64ac0479f43dfadcbb85db6d94700c`，未签名 AAB 为 `ec0e85b6415ed751c88fc47cf15bafb293aed1c9e49a63c861681f58af3e7781`。

安装该 APK 后，Android 15 Pixel 6 隔离模拟器原生仪器回归 **12／12**。六种语言逐本验证正文、翻页、末段及返回原文位置。日文竖排 EPUB 的注音、直立字形、边缘翻页和旋转后搜索返回通过。阿拉伯文 TXT／EPUB 验证混排 RTL、当地数字跳页和搜索返回，EPUB 另通过右滑翻页。另以 `--talkback-theme-only` 验证阿拉伯文 TXT 和日文竖排 EPUB 在浅色、深色、暖色、固定纸色及恢复跟随时的正文焦点和纸色采样，**10／10**。这是 TalkBack 焦点实测，实体设备上的语音播报仍待验收。临时测试签名、仪器包和模拟器已清理。

同目录的 AAB 通过 bundletool 1.17.2 分包安装到另一台 Android 15 Pixel 6 隔离模拟器，确认运行时内存页为 16,384 字节，基础、ARM64 和 xxhdpi 三个分包的设备端哈希与主机相符。按原样本顺序执行完整冷启动续读，**12／12**。日文竖排 EPUB 再次从辅助功能树读回第 14／14 页原句，并在强制停止、移除导入原件后恢复同页同句。阿拉伯文 TXT／EPUB 恢复第 17／17 页和第 14／14 页。全程未生成失败证据，临时 SDK、模拟器、签名、分包和样书已清理。

同一修订 APK 以临时测试签名安装到 Android 8.0 Pixel 2 ARM64 隔离模拟器。系统文件入口导入、跳到末页、强制停止、移除原件与冷启动续读 **12／12**。繁体 Big5 TXT 恢复第 20／20 页、日文竖排 EPUB 第 16／16 页、阿拉伯文 TXT／EPUB 分别第 25／25 和 20／20 页，均从辅助功能树读回对应末句。首次并发启动曾撞到同一个控制台端口，导致 ADB 断开。修正后手机与平板实际使用不同端口，手机从新模拟器重新完成全套。临时包、模拟器和样书已清理。

同一修订 APK 在 Android 14 Pixel Tablet ARM64 模拟器完成系统导入与冷启动续读 **12／12**。繁体 Big5 TXT 和阿拉伯文 TXT 恢复第 13–14／14 页、日文竖排 EPUB 恢复第 10／10 页、阿拉伯文 EPUB 恢复第 9–10／10 页，四份均读回末句。另用新的平板模拟器与系统「设置」实际分屏，窗口宽度 2560→1270→2560 px，日文竖排 EPUB、阿拉伯文 TXT／EPUB、繁体 Big5 TXT 的第二章原文回读 **4／4**。模拟器、测试签名和样书已清理。正式签名与实体设备验收仍待完成。

修订 APK 在曾复现竖排正文缺失的 Android 15 Pixel Tablet Google APIs ARM64 配置上，也通过全屏 TalkBack 专项 **10／10**。阿拉伯文 RTL TXT 和日文竖排 EPUB 在五个纸色阶段均核对实际画面纸色，并从 TalkBack 焦点读回原文。曾失败的日文系统深色和护眼状态切回浅色均通过。复跑参数为 `--device tablet35 --talkback-theme-only`，测试签名、仪器包和隔离模拟器随运行清理。

另在 Android 15 Pixel Tablet 使用同一修订 APK 验证系统分屏。首次因设备处于竖屏，脚本在准备并排分屏时停止。脚本明确锁定横屏后，用新模拟器进入并退出与系统「设置」的左右分屏，四份样书的原文位置均保持，**4／4**。日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 和繁体 Big5 TXT 的实际窗口宽度均为 2560→1270→2560 px，第二章原文均可回读。日文 EPUB 过程中 UIAutomator 两次返回空根节点，后续抓取成功。本轮分屏通过，长期稳定性及实体设备语音播报仍待验收。临时文件已清理。

<a id="iphone-final-multilingual"></a>

### FMT-01／FMT-02 iPhone 当前书架构建的多语言续读（2026-12-09）

iOS 26.4 的 iPhone 16 Pro 隔离模拟器安装当前 Release，可执行文件 SHA-256 为 `9c08e9e31d5a36d18a5f1a8864613045f15638a17eda0f7b5907feb8ac3374f2`。通过系统文件入口导入同一组六语种十二份 TXT／EPUB，逐本核对原件哈希。包含最近加入的原生单书菜单和封面／列表操作验收。三套外观在两种字号下通过 6／6 组书架检查。

十二份均从书架进入阅读，核对开篇、从目录跳转第二章及返回原位，再核对末段原文。终止进程后均从书库恢复同一末页。繁体 Big5 TXT 恢复第 16／16 页，日文右起竖排 EPUB 恢复第 16／16 页及原书第 23 页，阿拉伯文 RTL TXT 与 EPUB 分别恢复第 20／20 页和第 16／16 页。该项 12／12 通过。随后在英语界面各用 TXT、EPUB 实际选字，保存后重开验证高亮，删除后再重开确认不再显示，共 2／2。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。

<a id="android-final-phone-native"></a>

### FMT-01／FMT-02／RD-02 当前 Android 15 APK 的方向、编码与定位（2026-12-09）

Android 15 Pixel 6 隔离模拟器运行 APK `8ef09f44dba4b3cef75931d9b4f7e6a3756a16cc68b563d0f5f637a8270ec5bd` 的本地测试签名副本，并安装同构建类型的仪器测试包。六语种 TXT／EPUB 共 12／12，逐本验证实际阅读、翻页、末段和返回原位置。另通过短篇繁体 Big5 与简体 GB18030 自动识别，以及 Big5-HKSCS、EUC-KR 和 Windows-1256 的手动选择与重开。繁体 TXT 从错误选择的 GB18030 切回 Big5 后保持原文偏移 1712。

日文竖排 EPUB 核对注音、行内横排数字、左缘前进和右缘返回。阿拉伯文 TXT／EPUB 检查正文从右往左并夹排拉丁文字，EPUB 另检查读向对应的边缘翻页及系统注入滑动。三份均在旋转后恢复同一原文的查找标记和两处返回点，并用系统 Page Down／Page Up 核对页序及返回开篇。阿拉伯文 TXT 和 EPUB 分别用阿拉伯-印度数字和波斯数字经进度、查找入口跳到末页。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --apk <当前未签名 APK>`。隔离设备、样书、仪器包和签名已清理。

<a id="android-final-tablet-cold"></a>

### FMT-01／FMT-02 当前 Android 14 平板 APK 的多语言续读（2026-12-09）

Android 14 Pixel Tablet 隔离模拟器运行 APK `8ef09f44dba4b3cef75931d9b4f7e6a3756a16cc68b563d0f5f637a8270ec5bd` 的本地测试签名副本。六语种十二份 TXT／EPUB 均从系统文件选择器导入并阅读到末页，结束进程并删除下载原件后，从书库冷启动重开，逐本确认新进程、原末页及末段。12／12 通过。

繁体 Big5 TXT 恢复第 13–14／14 页，日文右起竖排 EPUB 恢复第 10／10 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 13–14／14 页与第 9–10／10 页。繁体 TXT 测试中的一次 UIAutomator 空根节点由后续抓取恢复。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --cold-only --apk <当前未签名 APK>`。隔离模拟器、样书和签名已清理。

<a id="ipad-final-multilingual"></a>

### FMT-01／FMT-02／VIS-01 iPad 当前书架构建的多语言双页续读（2026-12-09）

iPadOS 26.4 的 iPad Pro 11 英寸 M4 与 iPhone 使用同一模拟器 Release，可执行文件 SHA-256 为 `9c08e9e31d5a36d18a5f1a8864613045f15638a17eda0f7b5907feb8ac3374f2`。系统文件入口导入十二份样书后逐本核对 SHA-256。标准及最大辅助字号下的三套外观共 6／6，核对格式筛选、书卡操作和取消系统导入。双页阅读阶段 12／12，覆盖开篇、第二章目录跳转与原位返回，末段和终止进程后从书库恢复同一页。

繁体 Big5 TXT 与阿拉伯文 RTL TXT 均恢复第 9–10／10 页，日文竖排 EPUB 与阿拉伯文 RTL EPUB 均恢复第 7–8／8 页，日文样本另核对原书第 23 页。日语界面的 TXT、EPUB 实际选字高亮各通过保存、重开、删除和再次重开，共 2／2。双设备完整入口以状态 0 退出，临时模拟器、构建、结果包和样书均已清理。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。正式签名安装和实体设备验收仍待完成。

### FMT-02／RD-02 iPhone 与 iPad 当前构建的翻页方向与选区（2026-12-09）

iOS 26.4 iPhone 16 Pro 隔离模拟器的 Release 可执行文件 SHA-256 为 `78f66136500952d225b23b830b5e2e57790fea931c3037b89130da1c4406fe19`。经系统文件入口导入七份样书，逐本核对入库哈希。日文竖排 EPUB、阿拉伯文 RTL EPUB 与横排英文 TXT 等共 7／7 通过页缘前进、返回及选区关闭后翻页。日文右起竖排和阿拉伯文 EPUB 都从第 1 页左缘前进到第 2 页，再从右缘返回原文。

两份日文横竖混排 EPUB 还分别验证第一章的读向，以及第二章按当前写作方向做系统滑动前进、反向返回。

同一 Release 在 iPadOS 26.4 的 iPad Pro 11 英寸 M4 隔离模拟器也通过 7／7。日文右起竖排 EPUB 和阿拉伯文 RTL EPUB 均从第 1–2 页向前翻至第 3–4 页，再返回第 1–2 页；两份横竖混排 EPUB 在第二章按当前读向从第 5–6 页滑到第 7–8 页，反向滑动恢复原位。七份样书均通过页缘和选区处理，入库文件 SHA-256 与原件一致。iPhone 与 iPad 的双端专项共 14／14。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --direction-only`。临时模拟器、构建、测试结果及样书已清理。

<a id="macos-final-package-multilingual"></a>

### FMT-01／FMT-02 macOS 当前打包构建的十二份样书（2026-12-09）

从 `cfbf48c` 用 `native/macos/build-macos.sh package` 构建 arm64、x86_64 Universal Release，输出到独立临时发布目录。应用以临时签名通过 `codesign --verify --deep --strict`，DMG 通过 `hdiutil verify`。可执行文件 SHA-256 为 `7393c3ff595c5920f782770debe0a509d435e560b61af5347d6c48704b426086`，DMG 为 `480018e9479ab685e45978ae30b50df29e9bf5fd1decdf0d56ba79109b2701c6`。

在 macOS 26.4.1（25E253）Apple Silicon 本机，使用这次打包产出的应用，以隔离书库执行 `native/macos/Tests/Window/reader_window.py --case multilingual`。六语种十二份 TXT／EPUB 经系统打开文件，均通过开篇、正反翻页、第二章、末段和退出重开原位核对。繁体 Big5 TXT 恢复第 22／22 页，日文竖排 EPUB 恢复第二章第 10／10 页，阿拉伯文 RTL TXT 与 EPUB 分别恢复第 27／27 页和第 20／20 页。

打包后检查发布目录里的编译暂存已删除。另在独立目录注入构建失败，确认退出码 37 按原值传递，失败构建的暂存目录清除且发布目录为空。完整运行结束后已清理本轮临时包、构建及样书。

<a id="macos-present-source-multilingual"></a>

### FMT-01／FMT-02 macOS 本机旧版与当前源码复验（2026-12-11）

本机已安装 0.1.6 的可执行文件 SHA-256 为 `4ab5d5d4df5b995dfa513d18fd9712a594184e3e663846f8211d30deff61149c`。先通过简中、英语及韩文的六份样书。繁体 Big5 TXT 在第 1／13 页未读出首句 `繁體中文舊編碼起點。`。用相同 6,209 字节的样书直接核对系统解码，旧版接受的 GB18030 结果含 1,449 个私用区字符，Big5 解码得到原句。现有 `41ddbf19` 已补齐长篇 Big5 自动识别。

在同一台 Mac 上从当前源码 `f7749567` 隔离构建 arm64 Release，可执行文件 SHA-256 为 `be6a100fc4ed7eaaa7629ddf454c77960f59f1bdd2ab9b69ecbdbab7a672922e`。通过原生窗口复验六语种 **12／12**，繁体 Big5 TXT 读出首句并重开到第 13／13 页，日文竖排 EPUB 重开到第二章第 7／7 页，阿拉伯文 RTL TXT 与 EPUB 分别重开到第 13／13 页和第 8／8 页。`native/macos/Tests/Window/reader_window.py --case multilingual` 以 0 退出，隔离书库、构建和样书均随运行清理。本机已安装包保持原版本。

清理修订 `049ec1fd` 复验 macOS 翻译打包。两种架构的实际依赖暂存、解包失败后的退出清理、跨 APFS 卷发布和同名目录保护通过。隔离的 `XDG_CACHE_HOME` 中，通用清理只回收属于当前检出的过龄临时目录。随后以原发布入口完成 Universal Release，两个架构的翻译工作进程、应用临时签名和 DMG 完整性均校验通过，DMG SHA-256 为 `4aea89d49611412140bd1185b11e6f3f798b9ce9872965ad61c7a90316ad18ed`。包装器以 0 退出，确认本轮包、解包与安装依赖的暂存目录均已清理。

<a id="android-rtl-page-continuation"></a>

### FMT-01／FMT-02 Android 阿拉伯文跨页续段（2026-12-10）

阿拉伯文段落跨页时，阅读器按完整段落决定基本方向。续页即使从拉丁词开始，也沿用原段的右起布局。显示用的方向标记在选字和复制时映射回原文的 UTF-16 位置。

在 Android 14 Pixel Tablet 隔离模拟器安装 Release APK `ef87c50f0838459b58d6813b6e57ea2476146494c889097bba0523ba7cadf434`。TXT 和 EPUB 各验证一段由拉丁词起头的阿拉伯文续页，**2／2**。两份续段均贴齐 2420 px 读区右缘，段内拉丁文字仍从左到右，系统剪贴板与原文逐字一致，后续独立英文段保持左对齐。同次核对改字号前后从 20 到 60 页、原文定位、缩略图跳转和返回。14 MiB TXT 本轮首个分页结果 15 ms，完整索引 25,311 页用时 4,584 ms。用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --measured-txt-only` 复跑。测试进程以 0 退出，隔离模拟器和中间产物已清理。

Android 15 Pixel 6 使用同一测试程序先安装旧 APK `b10c8fe4…`，再覆盖为上述修复版并清除测试应用的数据，分别重跑同一流程。旧版 TXT 的第 2 页从左缘开始，段落方向为 LTR，宽 896 px 的行覆盖 `0–879 px`。修复后 TXT 和 EPUB 均通过，RTL 行覆盖 `17–896 px`。同轮通过剪贴板原文、后续英文段、字号调整、UTF-16 定位、缩略图跳转、返回和高亮验证。隔离模拟器、两版测试签名和临时包已清理。

<a id="android-native-page-scrubber"></a>

### RD-02 Android 阅读进度原生滑杆（2026-12-10）

阅读进度面板用原生滑杆选择设备页码，并与精确页码输入同步。滑动期间保留原阅读位置，确认时经已有页码入口跳转。取消后可以继续阅读。

Android 15 Pixel 6 隔离模拟器安装 Release APK `ef87c50f0838459b58d6813b6e57ea2476146494c889097bba0523ba7cadf434`。英文 TXT、日文竖排 EPUB、阿拉伯文 RTL EPUB 均实际发出触摸拖动，点取消并核对原页。重新打开进度面板，分别用 Android 无障碍调节动作设为末页，确认跳转、显示末段原文并返回原页和原文偏移，**3／3**。随后用页码输入重复跳转；阿拉伯文 EPUB 以波斯数字输入，日文 EPUB 另通过竖排及书内查找的原文定位。共用多语言仪器测试 **12／12** 通过。可用 `python3 -B native/tests/verify_android_multilingual.py --device phone` 复跑。

<a id="apple-native-page-scrubber"></a>

### RD-02 iOS／iPadOS 阅读进度原生滑杆（2026-12-10）

原生进度面板增加可访问的滑杆，与精确页码字段共用目标页。拖动后可取消或确认跳转。确认后，沿用按原文保存的返回位置。

iPhone 16 Pro 和 iPad Pro 11 英寸（M4）使用 iOS／iPadOS 18.1 Release，模拟器可执行文件 SHA-256 为 `c1794629735065c98331b1edf29392eaa31d762f6ef9d1be2a8c71582a7b938b`。隔离书库预置经 SHA-256 核对的样书。繁体 Big5 TXT 的原生 UI 用例在两端均通过拖动及取消、确认后显示末段、一次返回原位和精确页码输入，**2／2**。iPhone 从第 1／16 页跳到第 16／16 页，iPad 从第 1–2／10 页跳到第 9–10／10 页。系统交接和导入见独立验收。用 `python3 -B native/tests/verify_apple_multilingual.py --progress-scrubber-only` 复跑。首轮 iPhone 日文 EPUB 在打开进度面板前，XCTest 查询正文的辅助功能快照超时。

iPad 同轮完成四份样书的原生用例并以状态 0 退出。繁体 Big5 TXT 和阿拉伯文 RTL TXT 从第 1–2／10 页跳到第 9–10／10 页。日文竖排 EPUB 和阿拉伯文 RTL EPUB 从第 1–2／8 页跳到第 7–8／8 页，日文的原书页码由 12 到 23。四份均核对取消、末段原文、单次返回和精确页码，**4／4**。

同一 iPad 另安装改动前的 Release `9a11a6ccc5cba9e42e668f0774a6fe65cd2068e1dba2e521ca2335dab3a7fc74`，同一测试在繁体 Big5 TXT 进度面板找不到原生滑杆。随后在新隔离的 iPhone 16 Pro 上用修复版重跑，繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 及 EPUB 均通过取消、到末页、原文、一次返回和精确页码，**4／4**，退出码为 0。四份分别抵达第 16／16、16／16、20／20 和 16／16 页，日文原书页码由 12 到 23。两端本轮各四份通过。

设备候选包用 `native/ios/build-ios.sh` 构建。arm64 未签名 IPA SHA-256 为 `22652a28dcfe48485a699fc0de44f23d668ed1ba86f8203590277f44cfc540b2`，未签名应用 ZIP 为 `ba7ed1cf4f0c4e910c066a6b0750d28c7e6d60ddf27534e95ebe6976d5319e14`。主应用及分享扩展最低 iOS 18.0，两份归档的 18 个文件逐项一致，并通过 10 种文档类型及三套界面语言校验。

<a id="windows-reading-data-native-dialogs"></a>

### SYS-02 Windows 设置中的系统恢复和导出对话框（2026-12-10）

Windows Server 2025 托管隔离桌面使用 `64a2ed16` 的 x64 Release 便携包，SHA-256 为 `9b45fee3593bfcbae4d57e3b3ecfd9159ee5c4c016d89e43506cd2fbe355af64`。从实际设置菜单打开系统文件选择器，验证取消、缺书提示、匹配确认及取消后偏好保持。导入已经匹配原书的 iPhone EPUB 阅读数据后，默认 EPUB 连续滚动生效，本机单页偏好仍可读。重复接受同一文件补入零条记录。选择截断 JSON 时出现错误并保留已恢复设置。

同轮通过系统另存为对话框的取消及有效保存。测试向文件名控件发送按键，读回本次临时目录的完整目标路径，再触发实际保存按钮。解析写到指定路径的 Windows v1 JSON，逐项核对书籍 SHA-256、原 EPUB 文本锚点、连续滚动及单页偏好。JSON SHA-256 为 `4650f97d898d15ae297cdb0e3c104139ea66b715ad1c8bbaa4cc01fc5a7d52f3`。验证进程退出码为 0。[Windows 原生对话框验收](https://github.com/matthewdailytools/seareader/actions/runs/48358749034/job/148499114857)

<a id="android-progress-release-candidate"></a>

### FMT-01／FMT-02／RD-02 更新后的 Android 多语言回归和候选包（2026-12-10）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器使用 Release APK `ef87c50f0838459b58d6813b6e57ea2476146494c889097bba0523ba7cadf434`。两端各通过六种语言的十二份 TXT／EPUB 阅读用例，合计 **24／24**。英文 TXT、日文竖排 EPUB、阿拉伯文 RTL EPUB 的进度滑杆额外检查共 **6／6**。`python3 -B native/tests/verify_android_multilingual.py --device both` 完整退出码为 0。

发布检查对读取正文的原生 `TextView` 单独声明 AppCompat lint 例外，该控件使用系统 Material 主题和系统选字行为。用 `python3 -B native/android/check.py --package-release` 重新构建后，完整 `lintRelease`、APK 和 AAB 的 SHA-256 清单及压缩包完整性检查通过。候选目录为 `release/android/268fcb4687c4-0d708400993a/`。APK SHA-256 为 `268fcb4687c4b8d3c8ddab0d01aaaf14cae0a1ec59d3cd542a8c70fd705bf1ac`，AAB 为 `0d708400993a525272087ad93cd538a0802767e5954ad8887c2376c56be1b529`。失败打包和成功打包均清除了各自的临时编译和 lint 输出。

上述最终 APK 在 Android 14 Pixel Tablet 隔离模拟器经系统「文件」导入后，逐本跳到末段、结束进程、移除导入原件，再从书库重开。六语种的 TXT 和 EPUB 共 **12／12**，全部读回相同末页及末段原文。繁体 Big5 TXT 和阿拉伯文 RTL TXT 恢复第 13–14／14 页，日文竖排 EPUB 恢复第 10／10 页，阿拉伯文 RTL EPUB 恢复第 9–10／10 页。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --cold-only --apk <未签名 APK>`。退出码为 0。

最终 APK 通过 `zipalign -c -P 16 4`。AAB 中八份本机动态库与[此前实际 16 KB 运行时复验](#android-opds-aab16k)的候选逐字节一致，其中 ARM64 和 x86_64 的四份库的 ELF 加载段对齐均至少为 16 KB。本次冷启动运行的签名、样书和隔离模拟器已清理。

### 维护 Android 临时编译清理（2026-12-10）

一次中断的 Android 验收编译留下 Kotlin 的 `dirty-sources.txt`。临时打包和原生验收入口改用 Gradle 进程内 Kotlin 编译，避免独立编译进程在包装器退出后重新写入临时目录。Release APK、AAB、完整 lint 和 Release 仪器 APK 均重新编译通过，输出随运行清理。

在 Android 多语言验收入口已经写入 Kotlin 编译目录时发送 `SIGINT`。包装器返回 130，退出后持续检查 18 秒未发现目录重建。此次清除上次遗留的编译标记和一个约 201 MiB 的过期 Android 候选。再次执行通用清理后，系统临时目录及 Android、iOS 发布目录均无本仓库的临时运行目录。

单独复验共享包装器。子命令成功退出、返回 17 和收到 `SIGTERM` 时，单次目录都随运行清除。中断用例还核对了子命令完成清理期间仍可读取该目录，包装器最终返回 143。

### SYS-01 Android 竖排 EPUB 退出系统分屏后的正文回读（2026-12-10）

Android 14 Pixel Tablet 隔离模拟器安装当前 Release APK `268fcb4687c4b8d3c8ddab0d01aaaf14cae0a1ec59d3cd542a8c70fd705bf1ac`。日文竖排 EPUB 与系统「设置」并排期间，两次从辅助功能树读到第二章正文。恢复全宽并关掉停靠目录后，原生页脚仍显示第 6–7／10 页、原书第 23 页和「第二章 夜の灯」，等待 45 秒仍未从辅助功能树读到当页正文。专项在首份样书停止。

复跑使用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --system-split-only --apk <当前未签名 APK>`。随后独立复跑在系统文件入口导入前，模拟器的 `/sdcard/Download` 出现 `Transport endpoint is not connected`，未进入正文检查。两次的测试签名、样书和隔离模拟器均已清理。首次的分屏回读仍待修复并复验。

同一 APK 在 Android 14 Pixel Tablet 的两个新隔离实例上复核日文样书，使用 AOSP WebView 113.0.5672.136。一轮在进入系统分屏后，原书页码和章标题仍在，45 秒内未取得正文节点。另一轮在进入分屏前关闭停靠目录时，两侧画面均绘有正文，但右侧 WebView 的文档根节点有 0 个子节点，左侧有 37 个文字节点。相同画面的首轮对照可取得右侧 33 个文字节点。

第二轮完成了 2560→1270→2560 px 的系统分屏。缩窄时和恢复全宽后都读到第二章开篇，关闭恢复的停靠目录后读回全部 17 个编号段落，全程保持原书第 23 页。说明正文节点缺失可在系统分屏前或分屏中出现，复现具有间歇性。两轮的临时截图、节点导出和隔离实例均已清理。

另在 Android 15 Pixel Tablet 隔离模拟器安装同一 APK，使用 Google WebView 124.0.6367.219 及 TalkBack 15.0.0.639625893。经系统文件导入并打开日文 EPUB 后启用 TalkBack，确认服务绑定及触摸探索开启。独立观察程序保持 TalkBack 运行，并从全宽阅读窗口的系统无障碍树读回第二章编号段落和原书第 23 页。系统「设置」未成功进入并排窗口，本轮只验证了分屏前的正文节点。正文焦点、实际播报及分屏期间的回读仍待验收。测试程序、端口转发和临时模拟器均已清理。

后续用系列表头修订版 APK `e0147de974d991e3a3e7ad731e86c79c0a6b03ec0aacaa4cba400b8515ee4fe5`，在 Android 14 Pixel Tablet／AOSP WebView 113.0.5672.136 上分别保持和延后连接无障碍客户端。一次对照的 12 个竖排阅读 WebView 有 2 个复现，分别出现在延后连接及持续连接条件。系统树与应用进程内直接读取的 WebView 都得到 0 个文字节点。相应页面仍显示正文，DOM 报告加载完成并分别含 490 和 531 个字符。

补发系统子树事件、刷新网页无障碍属性、切换 WebView 可见性及等到画面提交后开放节点均未稳定恢复。另轮在实际失效的 WebView 上做两次单页重载试验，一次恢复 33 个原生文字节点，一次等待 6 秒仍为 0。修复仍待完成。本阶段记录的是正文节点，TalkBack 的焦点与播报需另行验证。隔离设备和临时试验改动随运行清理。

可用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --vertical-dock-accessibility-diagnostic --apk <APK>` 复跑。诊断在三个独立进程测试早接入、晚接入和持续接入，每次关闭停靠目录后比对两页的系统树、WebView 自身节点和 DOM。每页输出 JSON。任一就绪页缺少系统或 WebView 正文节点时命令退出非零。Android 15 平板用 `--device tablet35`。

同一 `e0147de…` APK 及仪器包在 Android 14 AOSP WebView 113.0.5672.136 和 Android 15 Google WebView 124.0.6367.219 各测 6 页，命令均以 0 退出。Android 14 的两页 DOM 分别有 531／490 个字符，两种树均读到 37／33 个文字节点。Android 15 为 590／490 个字符及 41／33 个节点。Android 15 晚接入时首轮系统快照为空，之后读回两页。本轮未复现已记录的持续缺失，仍需验证故障修复、TalkBack 正文焦点及播报。临时模拟器、样书和签名均已清理。

Android 14 AOSP WebView 上进一步对照停靠目录调整触发的原生容器重建。临时构建 `3b100dcac3fabd82ddfe448edbc941429c79b03e7d3d34a21745bd064f824ca4` 的八次调整都保持同一阅读根容器，16 页中有 2 页仍出现本地和系统正文节点同时为 0，页面 DOM 可见且加载完成。匹配的旧候选 `e0147de…` 用同一仪器在 10 个页面样本中复现 2 次。两组常规六页诊断都通过，重复调整才暴露缺失。连续接入和窗口重排后早接入各出现过一次，故单独保留阅读根容器的改动未通过修复验收。样本数量及轮次不同，仍需独立验证故障触发条件及 TalkBack 播报。

同一 Android 14 环境使用测试 APK `0edef863c84c1d34cc95d5fd3643430be2921685d91cb473fb7f648efeff031a` 对照透明分页测量 WebView。原路径在 14 个页面样本中出现 3 次正文缺失，观察到 5 次测量 WebView 无障碍提供器查询和 3 次子树通知。试验路径在测量 WebView 的 6 次查询中均返回空提供器，且没有发出测量子树通知。20 个页面样本仍有 2 次正文缺失，均在关闭目录后的右侧阅读页，两种树同时为 0，DOM 中 490 个字符仍可见。对应左页仍读到 37 个文字节点。关闭测量 WebView 的节点和通知尚不足以修复问题，需继续验证新建可见 WebView 的正文树初始化。

另一轮在 Android 14 使用测试 APK `c8b5415964cad0acbe30b455c8f4af96287ad0f918d7037baa809a38b7edb474`，关闭目录引发重新分页时保留实际可见 WebView 和 Chromium 渲染进程。切换前两个页面可读，8 个合格页面转换均复用同一实例并核对新的原文范围。一次调整中的两页分别从 29、25 个节点降为连续两次读到 0，新的 DOM 正文有 531 和 490 个字符，仍可读到第二章开篇。对照组有 4 次相同起始条件的页面转换，均可读。样本数量有限，复用实例和渲染进程的试验仍无法通过修复验收。仪器输出用于记录诊断，临时构建和隔离设备已清理。

Android 14 AOSP WebView 113.0.5672.136 的同一临时测试 APK `26d34c4aca54b44216df2b8e41a0346fac334c2c5009f80a2c3bb0aac8f73214` 进一步对照 Chromium 文档生命周期。两组都复用可见 WebView 和渲染进程，核对停靠目录关闭后重新分页的正文。重新导航文档的对照组在 12 次合格单页读数中发生 2 次正文节点缺失，原节点数 29 和 26，各连续三次读到 0。保留同一 `Document` 和 `body`、在原文档内替换正文的试验组在 12 轮中通过全部 20 次合格单页读数。首个合格左页的原文范围从 2219–2582 改为 2323–2790，DOM 从 413 增至 531 个字符，无障碍文字节点从 29 增至 37，三次采样一致。两组仪器均以 0 退出，正文读数单独判定。结论限于目录关闭后的正文树，退出系统分屏及 TalkBack 焦点和语音尚待复验。试验未合入产品，临时构建和隔离设备已清理。

<a id="android-vertical-dock-document-update"></a>

关闭宽屏停靠目录后，修订版在符合条件的两个竖排 WebView 原文档内更新正文。页面重排不兼容、窗口再次改变或更新失败时仍走原加载流程。诊断核对重排后的每页完整原文、WebView 与 Chromium 文档标识，再采样系统和本地无障碍树。Android 14 AOSP 对照旧包 `268fcb4687c4…` 的十二次系统树读数中有四次为空，其中三次切换前已有可读正文。

最终 Release APK `a0411de4165421111a144aa3f451fea59d49c31bc470f9974cb54d2ca32eb147` 在 Android 14 Pixel Tablet 通过早接入、晚接入、持续接入三组，共 **16／16** 页。切换前均有正文，切换后同一 WebView 和文档包含新的完整原文，十六次系统读数与六次本地读数均有正文。附加脚注样本实测点按重排后的链接，打开预期原书脚注。原生长按选字、第一次点页缘收起选区、第二次点页缘翻页通过。复跑 `python3 -B native/tests/verify_android_multilingual.py --device tablet --vertical-dock-accessibility-diagnostic --apk <APK>`，Android 15 用 `--device tablet35`。

加入零尺寸窗口保护前的候选 `9b68c1217a5ae99c80b29bebb718051450ec9a8f190a1919584f4f9b590ec691` 在 Android 14 和 15 的同一诊断均通过 **16／16**，双方向竖排、重排后原书位置、图片、脚注及缩略图回归通过。Android 15 通过 Launcher 与系统「设置」实际分屏，日文竖排 EPUB 和阿拉伯文 TXT 从 2560 缩至 1270 px，恢复 2560 px 后读出同章原文。阿拉伯文 EPUB 的分隔条拖动未能恢复全宽，繁体 Big5 TXT 未执行。实际绑定 TalkBack 后，日文 EPUB 和阿拉伯文 TXT 的主题切换焦点专项 **10／10**，分屏期间的 TalkBack 焦点与语音待测。临时构建和隔离设备均已清理。

Android 15 Pixel Tablet 的独立 Google APIs 模拟器以发布 APK `52758433e171…` 和系统 TalkBack `15.0.0.639625893` 复验。本轮已开启触摸探索。两次在全宽真实聚焦日文竖排 EPUB 第二章原句「第二章の最初の行。」，对应原书页标 23，源偏移均为 0。第一次相邻一叶的 DOM 已显示 552 字，系统树中该叶无正文节点，另一叶有 36 个。第二次两叶分别有 37 和 36 个正文节点。两次 Launcher 选择器未建立系统分屏，另一次在开书前遇到 System UI 无响应。分屏时及恢复全宽后的正文焦点继续待验。三轮隔离模拟器和临时数据已回收。

用源码 `e797e1cd` 发布 `release/android/a0411de41654-f63feae4765c/`。未签名 APK 和 Android 14 专项测试的安装源字节相同。AAB SHA-256 为 `f63feae4765c6302be3bada96aa3d05512916afa871bd45d996b54ebb78f4206`。Release lint、SHA-256 清单、AAB 压缩完整性和 APK 16 KB ZIP 对齐通过，AAB 的八份本机库与实际 16 KB 安装验收包 `ef7c059e…` 一致。

从该发布目录安装同一 APK 的测试签名副本，在 Android 15 Pixel Tablet Google WebView 124.0.6367.219 上复验。六种语言的十二份 TXT／EPUB **12／12**，五项旧编码检查通过。繁体 Big5 TXT 改选 GB18030 再切回仍保留原文偏移 1712。日文竖排核对注音、直排数字、页缘与系统键翻页，日文和阿拉伯文均通过旋转后查找和两级返回；阿拉伯文还通过 RTL 混排、系统滑动与本地数字页码。固定版右起跨页、缩略图和旋转位置另通过。清空本轮应用数据后，三种读屏接入时序的目录关闭检查 **16／16**。全部页在同一文档内显示完整重排原文，十六次系统读数和六次本地采样均读到正文，五个仪器进程结果码均为 −1。本轮以 0 退出，临时目录和隔离设备已清理。

同一 APK 在另一台 Android 15 隔离模拟器补验阿拉伯文 RTL EPUB 与繁体 Big5 TXT。按实际 Launcher 的「Choose another app to use split screen」提示选中可见的系统「设置」卡片，从系统输入窗口确认分隔条的触摸范围，再实际拖动到左边缘。两个样本的阅读窗宽均为 2560→1270→2560 px，分屏前、分屏中、恢复全宽并关闭目录后分别读到同一第二章原文「هنا يبدأ الفصل الثاني.」和「第二章的鐘聲響了。」。两份样书 **2／2**，退出码为 0，临时截图、样书和隔离设备已清理。

2026-12-10 用发布 APK `6c1f6601684e…` 在 Android 15 Pixel Tablet 开启 TalkBack 15.0.0.639625893 和开发者语音浮层。关闭目录后，日文第二章右页保留同一 WebView，范围从 1889–2249 扩至 1889–2353，宽度从 1011 变为 1260 px，原文「第二章の最初の行。」可见。浮层显示当前英文工具栏的播报内容。测试接口按文字查询时未返回指定正文节点，本轮未能核对该句的焦点和朗读。系统为英语界面，Google 语音引擎语言设为日语，TalkBack 自身语音语言待确认。两次系统日语示例录制都含音轨，未捕获可辨识语音。阿拉伯文流程在打开目录前被系统权限或无响应弹窗打断。隔离设备、录制和临时目录均已清理。实体设备上的正文朗读仍待验收。

<a id="android-authored-vertical-scroll-touch"></a>

### RD-02／FMT-02 Android 独立竖排滚动章的触摸定位（2026-12-10）

Android 14 Pixel Tablet 用原版目录样书核实跨章位置。系统保留 `6:null`，同时可见的左侧续页从偏移 5082 起，右页从偏移 4661 起并可见外港章首。验收现在检查每个可见页，也按实际可滚动距离判断原书第 29 页两侧是否还有滚动余量。

同一设备在旧 Release `e84a301d…` 和 `a0411de4…` 都复现独立的触摸故障。打开海图章原书第 29 页后，无输入时一再稳定在 `4:767`，网页滚动为 501 px。轻点未命中链接的左页缘会跳到 `6:null`。同一 WebView 的屏幕可见区域为 `(20,144)–(2540,1376)`，局部可见矩形含 1002 px 的视图滚动横偏移，原来的触摸转换遗漏该偏移，所以将落在可见正文内的左缘和拖动起点判为页外。

修订版在将局部矩形换算到屏幕坐标时扣除视图的横纵滚动偏移。Release APK `6c1f6601684e34530b2a60502eea879e7687e2057da3c8fec805523f19ed0ae8` 在同型平板实测，两个页缘触点和横拖起止点均命中实际 WebView。左右轻点保持 `4:767` 和 501 px。横拖在同一海图章 WebView 内将滚动位置从 501 px 移至 0，并把原文位置保存为 `4:710`。四次原生拖动可在允许连续衔接的章节间移动，独立滚动章和分页章之间的原书链接、返回、默认布局及冷重开恢复 `4:767` 均通过。另通过长按日文原文、第一次页缘点按收起选区、第二次点按翻页。原生仪器参数为 `-e authored_epub_flow vertical`，运行结果 −1，宿主退出 0。临时构建、样书和隔离设备均已清理。

Android 15 Pixel 6 用同一 APK 通过四份日文 EPUB 的正常翻页专项，**4／4**。两份左起翻页竖排样书核对页缘、系统键与选字后翻页，另两份横竖混排核对章节方向、左右页缘和相反方向的真实滑动。`python3 -B native/tests/verify_android_multilingual.py --device phone --direction-only` 以 0 退出。

用源码 `6f1e877e` 发布 `release/android/6c1f6601684e-b39199a35fbe/`。未签名 APK 与以上两台设备使用的构建字节相同，AAB SHA-256 为 `b39199a35fbe5251c45c0d73cb2c0e11d3ecfc342a8d8ae1d4805116eda9908c`。Release lint、SHA-256 清单、AAB 压缩完整性及 APK 16 KB ZIP 对齐通过，八份本机库仍与实际 16 KB 安装验收包一致。

本轮通用规则回收四个已被后续候选替换的 Android 包，实测约 **828 MiB**。保留当前候选、回退候选 `a0411de41654-f63feae4765c` 和已固定的验收包。再执行清理预览，系统临时目录和默认发布目录均无本轮临时运行目录，也无符合条件的旧候选。`release/` 目前约 4.8 GiB，主要为现有交付包及留档。

### SYS-01／RD-02 Android 折叠姿态及目录恢复（2026-12-10）

在 Android 15 的独立 7.6 英寸折叠配置模拟器安装发布 APK `6c1f6601684e34530b2a60502eea879e7687e2057da3c8fec805523f19ed0ae8` 的测试签名副本。用系统文件选择器一次导入三份样书，在宽屏书架打开原书，并通过固定目录跳到第二章。

逐本通过模拟器控制台触发实际折叠、展开，系统状态为 `OPENED → CLOSED → OPENED`。展开横屏、折叠竖屏、恢复横屏的窗口宽度为 841→674→841 dp（2208→1768→2208 px）。折叠后通过窄窗目录核对第二章仍可达。展开后固定目录恢复，关闭目录后同章原文仍可读。三份通过，日文竖排 EPUB 读回「第二章の最初の行。」及原书页码 23，阿拉伯文 RTL EPUB 读回「هنا يبدأ الفصل الثاني.」，繁体 Big5 TXT 读回「第二章的鐘聲響了。」。此配置只报告同一内置显示器，实体外屏接力仍待验收。[Android 模拟器姿态命令](https://developer.android.com/studio/run/emulator-console)

自动化首次在系统文件选择器取树时中断，第二轮在折叠前的正文节点等待中止。正式结果在处理模拟器的系统界面无响应提示后，经实际文件选择、目录点按及系统窗口回读完成。三轮隔离模拟器、临时文件和截图已清理。

<a id="android-reader-find-continuity"></a>

### RD-03 Android 书内查找恢复搜索词、结果批次与命中项（2026-12-10）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 在已发布 APK `6c1f6601684e…` 上用 255 处匹配的 TXT 样书复现。进入第二批并点第 252 条，读到原文且书库偏移为 15775。再次展开查找只见空输入框的提示。

修订版在同一次开书会话中保存编辑中的查找词、最近的结果批次和所选命中项。再次打开查找，可以继续改词、清除，或用「搜索结果」回到当前批次。换书或重新解码后按新的正文开始查找。

同一 Release APK `9a437ad1af46165fa6f396794716aa370d30ef3a794c61c7cd244dd2581a3b02` 在两台隔离模拟器均通过。重新打开搜索结果时显示第 251–255 条，第 252 条维持选中。再点第 253 条后，原文偏移为 15838，两次「返回原位」依次回到第 252 条和开篇。还验证了未提交草稿、清除、切换 UTF-8 解码及换书的独立状态。通过 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-find-continuity-only` 复跑。专用 TXT 样书、签名和模拟器均已清理。

用源码 `a33e2dde` 发布 `release/android/9a437ad1af46-3468f92fab59/`。APK 与上述原生验收的安装源字节相同，AAB SHA-256 为 `3468f92fab5999b4796c9ec1410ede49ffddbc2fb8c0d822f665af9595ea3326`。Release lint、两包 SHA-256 清单、AAB 压缩完整性和 APK 16 KB ZIP 对齐通过。AAB 八份本机库与上一个发布 APK 同批 AAB 的库逐字节一致。

从新发布目录安装实际 APK 的测试签名副本，在 Android 15 Pixel 6 复跑六语种十二份 TXT／EPUB，**12／12**。五项旧编码验证通过。繁体 Big5 TXT 改选再切回仍在原文偏移 1712，日文竖排及阿拉伯文 RTL 样书通过查找、旋转和原位返回，阿拉伯文 EPUB 还通过系统注入滑动。复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --apk <未签名 APK>` 以 0 退出。运行临时文件随隔离模拟器清理。

通用清理回收约 **201 MiB** 的旧候选 `a0411de41654-f63feae4765c`。保留当前候选、上一版 `6c1f6601684e-b39199a35fbe` 回退包和已固定的验收包。

<a id="android-find-release-aab16k"></a>

### FMT-01／FMT-02 Android 查找续读版 AAB 的 16 KB 安装和阅读（2026-12-10）

用 bundletool 1.17.2 将查找续读版发布 AAB `3468f92fab5999b4796c9ec1410ede49ffddbc2fb8c0d822f665af9595ea3326` 拆分并临时签名。在 Android 15 Pixel 6 ARM64 的 Google APIs 16 KB 系统镜像第 5 版上安装，`getconf PAGE_SIZE` 为 `16384`。三个实际分包均通过 `zipalign -c -P 16 4`，设备和主机 SHA-256 一致。

| 实际安装的分包 | SHA-256 |
| --- | --- |
| `base-master_2.apk` | `9ee83263aabf5e6f83fc43f4678406a9bf4d96cbd64a3e56ce1378da311b4751` |
| `base-arm64_v8a.apk` | `015ca24421f52310e960451746bd1c674d2f00f0811f59c4c28b4a10c212fb1d` |
| `base-xxhdpi.apk` | `b355e4234ed8134ef538a3ff7ca48e19fc2e3b1b8b6deead471215e0a6d012a4` |

六语种十二份样书的原生阅读 **12／12**。繁体 Big5 TXT 切到 GB18030 再切回，保留原文偏移 1712。Big5、GB18030、Big5-HKSCS、EUC-KR 和 Windows-1256 短篇验证通过。日文 EPUB 通过右起竖排、注音、直排数字、翻页以及旋转后的查找和两次原位返回。阿拉伯文 TXT／EPUB 均通过 RTL 混排、搜索返回及阿拉伯和波斯数字页码，EPUB 另通过系统注入的 RTL 滑动。仪器结果码为 −1。

保留同一套已校验的分包，清空本次应用数据后，经 Android 系统「文件」逐本导入。每本跳到末页、删除 Downloads 中的原件并结束应用。从书库在新进程打开，十二份均恢复原末页并显示对应语种的同一末句，**12／12**。

| 样书语言 | TXT 恢复末页 | EPUB 恢复末页 |
| --- | --- | --- |
| 繁体中文，TXT 为 Big5 | 14／14 | 11／11 |
| 日文，EPUB 为右起竖排 | 14／14 | 14／14 |
| 阿拉伯文 RTL | 17／17 | 14／14 |
| 简体中文 | 14／14 | 11／11 |
| 英语 | 17／17 | 14／14 |
| 韩语 | 14／14 | 11／11 |

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle <AAB> --bundletool <bundletool 1.17.2>`，加 `--cold-only` 单独跑系统文件和冷启动。此轮在单次临时测试副本上将引导等待放宽至 360 秒，两组在同一安装串行完成，全程退出码为 0。UIAutomator 偶发空根节点，经原有重试恢复。临时 SDK、系统镜像、签名、分包、样书、报告和隔离模拟器均已清理。

查找续读版 AAB 可从 `a33e2dde` 构建并按上方 SHA-256 核对。完成分包安装后，通用清理按候选保留规则回收其本地发布目录，约 **213 MiB**。当前 `06aa0842434b-8ce0837b8314` 与回退候选 `82c4b659e356-8c54a723f786` 已保留。

<a id="android-ocr-find-invalidation"></a>

### FMT-03a／RD-04 Android 修改或清除 OCR 后的书内查找（2026-12-10）

在同一台 Android 15 Pixel 6 隔离模拟器先后安装旧版和修订版 Release。样本 PDF 的第一页有原生文字，第二、三页为图像并各有已保存的 OCR。旧发布 APK `9a437ad1af46165fa6f396794716aa370d30ef3a794c61c7cd244dd2581a3b02` 经原生界面确认清除第二页 OCR 后，数据库已移除对应文字，查找界面仍提供先前的命中结果，仪器结果码为 0。

修订版在当前书目实际写入新 OCR 或删除旧文字后刷新查找结果，保留可编辑的搜索词及阅读位置历史。Release APK `82c4b659e35626591dbc999b870ecbfe9082a05a1355bb1fb6022c51ff8df2ad` 实测取消清除或保存原文字时仍可重开原结果。确认清除和改写后，旧结果入口消失，重新搜索旧词无匹配。新词定位第二页，返回原位可回第一页，第三页 OCR 和第一页的原生文字仍可独立查找。PDF 入库原件逐字节一致，仪器结果码为 −1。用 `python3 -B native/tests/verify_android_multilingual.py --device phone --ocr-find-invalidation-only --apk <未签名 APK>` 复跑。

同一个修订 APK 另通过 255 处匹配的 TXT 查找回归，验证结果批次和命中项恢复、连续返回原位及换书后的状态隔离。A/B 全程退出码为 0，测试签名、PDF 样本和隔离模拟器均已清理。

用 `python3 -B native/android/check.py --package-release` 发布 `release/android/82c4b659e356-8c54a723f786/`。APK 与回归安装源的字节相同，AAB SHA-256 为 `8c54a723f7860454d21f9c0a420f2858772ba7087e9a7a004e0b0495776f3649`。Release lint、发布校验和、ZIP 完整性与 APK 16 KB ZIP 对齐均通过。AAB 的八份本机库与查找续读版逐字节一致。

通用清理按候选保留规则回收旧版 `6c1f6601684e-b39199a35fbe`，实测约 **201 MiB**。当前候选和查找续读版回退包仍保留。

<a id="android-reflowable-note-retry"></a>

### RD-04 Android 的 TXT／流式 EPUB 高亮笔记保存重试（2026-12-10）

Android 15 Pixel 6 隔离模拟器在系统读页打开高亮笔记，临时用仅匹配该标注的 SQLite 触发器拒绝写入。旧发布 APK `9a437ad1af46165fa6f396794716aa370d30ef3a794c61c7cd244dd2581a3b02` 保存跨页 TXT 笔记时，主线程收到 `SQLITE_CONSTRAINT_TRIGGER` 后应用进程退出，仪器结果码为 0。

修订 APK `06aa0842434b700f8e0ac6c25185a71e4c2cae8a766a634c42a512d315474f5d` 在同一设备实测跨两段的 TXT 标注和单段流式 EPUB 标注，**2／2**。数据库拒写时，显示本地化错误，关闭提示后保留同一编辑表单和输入。原笔记、标注范围及阅读位置保持。移除触发器后在同一表单重试，只有笔记更新，两本入库原件逐字节一致。仪器结果码为 −1，A/B 命令退出码为 0。用 `python3 -B native/tests/verify_android_multilingual.py --device phone --reflowable-note-retry-only --apk <未签名 APK>` 复跑，临时样书、签名与隔离模拟器均已清理。

用 `python3 -B native/android/check.py --package-release` 发布 `release/android/06aa0842434b-8ce0837b8314/`。APK 与上述验收安装源同一 SHA-256。AAB SHA-256 为 `8ce0837b8314de9cb098235cbfa581d755e8eb189b093fc18c0b6b53ce81c491`。Release lint、发布校验和、ZIP 完整性与 APK 的 16 KB ZIP 对齐均通过。AAB 八份本机库与 `3468f92fab59…` 分发候选逐字节一致。

用发布目录中的实际 APK 在 Android 15 Pixel 6 复跑六语种十二份样书，**12／12**。五项旧编码检查通过，Big5 TXT 切换到 GB18030 后再切回仍保留偏移 1712。日文 EPUB 实测右起竖排、注音及直排数字。阿拉伯文两份样书通过 RTL 混排及本地数字页码，EPUB 另通过实际系统滑动。日文和阿拉伯文的搜索及旋转后两级原位返回通过。`python3 -B native/tests/verify_android_multilingual.py --device phone --apk <未签名 APK>` 以 0 退出，样书、测试包、签名和隔离模拟器随运行清理。

<a id="android-reflowable-annotation-styles"></a>

### RD-04 Android 的 TXT／流式 EPUB 标注样式（2026-12-10）

Android 15 Pixel 6 安装旧发布 APK `06aa0842434b700f8e0ac6c25185a71e4c2cae8a766a634c42a512d315474f5d`。在 Windows v1 兼容的五条 TXT 标注中，四条非琥珀色记录未能匹配。修订版在 Android 15 Pixel Tablet 的 TXT、横排 EPUB 和日文竖排 EPUB 中各核对琥珀、薄荷绿、淡紫和下划线。重复导入保留本机样式及笔记。横排原生 TextView 核对三种独立背景与下划线，竖排核对 WebView 的可见元素和计算样式。

TXT 通过原生长按选字创建下划线。一条跨两个原文段的薄荷绿标注通过原生笔记编辑改色并改回，范围、引文、笔记与分组保持。Windows-1252→GB18030→Windows-1252 往返还原标注范围，横排及竖排 EPUB 切换到连续布局后保持原记录。数据库从 v28 升级到 v29 后保留旧高亮、原笔记和分组，旧样式默认为琥珀色。

强制结束应用后，第二个原生进程再次核对三种阅读面四种样式和 Windows v1 导出。运行 PID 从 2361 变为 4211，两轮仪器结果码均为 −1。未签名 APK SHA-256 为 `84b4b2387a9521a3360e4f0a9bb7efadd7bf19e5a785c2180b265c121142ae8d`，签名后主机和设备的 APK SHA-256 一致。用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --reflowable-annotation-styles-only` 复跑。签名、样书、测试数据库和隔离模拟器均随运行清理。

用 `python3 -B native/android/check.py --package-release` 发布 `release/android/84b4b2387a95-6a8562358c5b/`。APK 与上述安装源的 SHA-256 一致，AAB SHA-256 为 `6a8562358c5b2494727e461744347e223c87972da2551f8a8cf428ea2a0e57ad`。Release lint、发布校验和、ZIP 完整性和 APK 的 16 KB ZIP 对齐均通过。AAB 八份本机库与上一候选逐字节一致。通用清理回收上一轮的过期候选约 **201 MiB**，保留当前候选和 `06aa0842434b-8ce0837b8314` 回退包。

同一发布 APK 在 Android 15 Pixel 6 的六语种 TXT／EPUB 原生阅读通过 **12／12**。五项旧编码通过，繁体 Big5 换码后保留原文偏移 1712，日文竖排验证注音与直排数字，阿拉伯文两种格式验证 RTL 混排、翻页及本地数字页码，日文和阿拉伯文还验证旋转后的搜索及返回。清除本轮隔离应用数据后，同一模拟器上的 TXT／EPUB 笔记保存故障重试通过 **2／2**。两轮仪器结果码均为 −1，临时数据均已清理。

<a id="android-note-only-selection"></a>

### RD-04 Android 清除选区高亮并保留笔记（2026-12-10）

Android 15 Pixel 6 实测旧发布 APK `84b4b2387a9521a3360e4f0a9bb7efadd7bf19e5a785c2180b265c121142ae8d` 跳过了两条带引文的 Windows v1 `highlight: "none"` TXT 笔记。修订 APK `a28b0ee33db4c7512415447f0327d9e40b0ca59a244754f5b5a0d2615b608dd1` 通过 TXT 与横排 EPUB 的导入、重复导入、原文定位、清除高亮、重新选色及导出。清除后引文、范围和笔记保持，无笔记的高亮则移除。原生 TextView 实测纯笔记范围没有绘制样式。

同一选区一键高亮可从纯笔记恢复琥珀色，已有薄荷绿仍保留。TXT 跨两段的纯笔记通过 Windows-1252 和 GB18030 往返后回到原范围。一次 TXT 的真实长按选择后，无障碍窗口未暴露浮动菜单项，测试调用同一个已启用的原生 ActionMode 入口。EPUB 两次均经原生菜单点按。清除本轮应用数据后，TXT、横排 EPUB、竖排 EPUB 的四种样式绘制及 v28 迁移回归也通过。最终两个仪器阶段结果码均为 −1，隔离设备、签名和样书已清理。

复跑选区笔记用 `python3 -B native/tests/verify_android_multilingual.py --device phone --selected-text-note-only --apk <未签名 APK>`。

用 `python3 -B native/android/check.py --package-release` 发布 `release/android/a28b0ee33db4-da1fe5cd1e71/`。APK 与实测安装源 SHA-256 一致。AAB SHA-256 为 `da1fe5cd1e71942c429cf7630ff8434c9a1ccaefefa31dcb0a210801750bac3e`，Release lint、发布清单、ZIP 完整性和 APK 16 KB ZIP 对齐均通过。AAB 八份本机库与上一候选逐字节一致。通用清理回收过期笔记重试版约 **201 MiB**，保留当前候选和 `84b4b2387a95-6a8562358c5b` 回退包。

同一发布 APK 在 Android 15 Pixel 6 原生阅读六语种 TXT／EPUB **12／12**。五项旧编码通过，繁体 Big5 换码后保持偏移 1712。日文 EPUB 通过竖排注音、直排数字和页缘翻页。阿拉伯文 TXT／EPUB 通过 RTL 混排、本地数字页码，EPUB 另通过系统 RTL 滑动。日文及阿拉伯文均通过旋转后的原文查找和两级返回。仪器结果码为 −1，`python3 -B native/tests/verify_android_multilingual.py --device phone --apk <未签名 APK>` 以 0 退出。临时样书、签名和设备均已清理。

<a id="android-15-tablet-system-split"></a>

### RD-02／RD-03 Android 15 平板的系统分屏与第二章原文（2026-12-10）

Android 15 Pixel Tablet Google APIs 隔离模拟器安装笔记重试版 APK `06aa0842434b700f8e0ac6c25185a71e4c2cae8a766a634c42a512d315474f5d` 的测试签名副本。从系统「文件」逐本导入，经 Launcher 与系统「设置」并排，再从实际可触摸区域拖动系统分隔条恢复全屏。四本窗口宽度均为 **2560→1270→2560 px**，窄窗能打开临时目录并回到同一章，恢复后停靠目录和原文仍可用。

| 样书 | 第二章原文及结果 |
| --- | --- |
| 繁体 Big5 TXT | 「第二章的鐘聲響了。」通过 |
| 日文竖排 EPUB | 「第二章の最初の行。」通过，原书第 23 页和同一编号段落保持 |
| 阿拉伯文 RTL TXT | 「هنا يبدأ الفصل الثاني.」通过 |
| 阿拉伯文 RTL EPUB | 「هنا يبدأ الفصل الثاني.」通过 |

首次运行在文件导入时遭遇模拟器蓝牙控制器崩溃。另一轮已验证三本，Big5 的 0.65 秒拖动未能退出分屏。验收入口现识别 Launcher 的两种分屏提示，优先使用原生「设置」任务卡片，并依据系统输入窗口给出的实际可触摸区域拖动。在该次 Android 15 临时设备关闭蓝牙及其后台扫描。最后一轮四本均以 1.8 秒的真实系统拖动恢复，**4／4**，命令退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk <未签名 APK>`。应用测试签名、样书和隔离模拟器均已清理。[Launcher 系统提示源码](https://android.googlesource.com/platform/packages/apps/Launcher3/+/f53e369650/quickstep/res/values/strings.xml)

<a id="apple-series-overview-restore"></a>

### LIB-02 iPhone 与 iPad 系列书架的返回位置（2026-12-10）

在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 iOS／iPadOS 18.1 模拟器中，用 48 个匹配系列和一个不匹配的系列复现。输入筛选词 `h`、滚动到列表中段、打开一个 EPUB 分卷的所在系列再返回。旧 Release 的手机可见范围从第 14–25 个系列跳回第 1–9 个，平板从第 18–36 个跳回第 1–17 个。

修订版分别记录系列列表和分卷列表的位置，并把系列筛选与滚动位置写入继续阅读的检查点。两台设备均完成两条原生界面路径。直接从分卷列表返回后，原系列仍可点开，再打开 EPUB 分卷、返回系统桌面、结束应用、冷启动续读，最后返回原系列及列表中段，筛选词保持 `h`。手机打开分卷 15，平板打开分卷 22，读取对应 EPUB 正文后通过冷返回。验收按可见首行与其相邻一行、原系列仍可操作来判定列表恢复。

两端使用同一生产源码，iPhone Release 模拟器可执行文件 SHA-256 为 `96ea764a1346edff8fe677b828c093cf575671f7dda48f29ed7cc2d8757da1ac`，iPad 为 `994e0489ff6a690abf4350a66d085719ca4c5f2d0cff45914e6e3ac810312d34`。可用 `python3 -B native/tests/verify_apple_multilingual.py --series-overview-only --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 复跑。临时 EPUB、报告和隔离设备已清理。

用 `native/ios/build-ios.sh` 打包同一修订。未签名 IPA SHA-256 为 `04d5470b024812117e96dc7f3ac45332c5c93dfe594def8920398d9502d9ab1f`，应用 ZIP 为 `7378dbc597fba4663c5df8e21404e1cb30b934d6bf7c1e5076b74cab440eb526`。主应用和分享扩展均为 arm64，最低 iOS 18.0。两包 18 个对应文件逐字节一致，10 种文档类型与三套本地化通过打包检查。

<a id="apple-selection-note-retry"></a>

### RD-04 iPhone 与 iPad 的 TXT／流式 EPUB 高亮笔记保存重试（2026-12-10）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器各测试 TXT 和流式 EPUB。逐本打开已有高亮笔记并修改，再将书库索引路径暂时设为无法写入的非空目录。旧 Release 可执行文件 `2ad69ac600d16062b9b27562f4deb175d8458fa24a1478e024c299ce52576ca2` 四次均关闭原生编辑器，导致草稿丢失。

修订版 Release 可执行文件 `8e30c8a31622d183093dcbd557c795bba268d3d75ce283f36190ebab8695d39a` 在同两种设备通过 **4／4**。写入失败时，原编辑器显示本地化错误，保留编辑中的完整草稿。书库原索引中的笔记和标注 UUID、章节、偏移、引文保持一致。移除阻断后，在同一表单直接重试并保存，终止应用再启动仍可从原高亮读回新笔记。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --selection-note-retry-only` 复跑。四台隔离模拟器、样书、报告与构建目录均已清理。

`native/ios/build-ios.sh` 用同一源码发布未签名设备候选。IPA SHA-256 为 `5f3cbc73287bad587480da241fc847d9b7a6d407484760e6be8901f815624538`，应用 ZIP 为 `93b6adbbfa0a3c7a06042699342820a3a434eaddd065c5ceea59f28b7e1cbbb4`。主应用和分享扩展均为 arm64、最低 iOS 18.0，两包中的 18 个应用文件逐字节一致。10 种文档类型及三套本地化通过检查，临时发布目录已清理。

<a id="apple-reflowable-annotation-styles"></a>

### RD-04 iPhone 与 iPad 的 TXT／流式 EPUB 标注样式（2026-12-10）

用 Windows v1 结构构造 TXT 和竖排 EPUB 各四条标注。旧版在 iOS 18.1 的 iPhone 16 Pro 上漏掉 **6／8** 条，只能往返两条琥珀色标注。修订版在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器各往返 **8／8** 条，核对琥珀、薄荷绿、淡紫和下划线，以及原章节、UTF-16 偏移、引文和笔记。重复导入维持原数量，导入旧交换文件时保留已在本机改过的样式和笔记。跨移动页面 TXT 标注和按章节唯一引文定位 EPUB 的回归通过。

两端在原生长按选字菜单实测样式表。TXT 点选薄荷绿，EPUB 点选下划线，共 **4／4** 组核对标注列表、冷启动读回、删除和再次冷启动。该轮 Release 模拟器可执行文件 SHA-256 为 `4571e9add8072267ce38521797d37a08b52a7f5d995a2f7907e647296f525e09`。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --highlights-only` 复跑。

iOS 18.1 的 WebKit 绘制专项发现竖排下划线的 CSS 简写没有生效。拆开线型和颜色声明后，最终源码在两端的 UIKit 富文本和 WebKit 实测中通过四种样式的明暗纸色绘制。竖中横局部标记保持原文范围。用 `native/ios/check.sh` 指定 18.1 模拟器并选择 `SeaReaderTests/MobileLayoutTests/testTextHighlightStylesPaintInUIKitAndVerticalWebKit` 复跑绘制，选择 `SeaReaderTests/MobileExchangeTests/testDesktopTextHighlightStylesRoundTripAcrossTXTAndEPUB` 复跑交换。

最终源码两端各通过五项原生专项。iPhone 的旧竖排选区用例曾等待 WebKit 就绪超时，独立复跑通过。临时报告、构建、样书和隔离模拟器均已清理。

用 `native/ios/build-ios.sh` 发布同一修订的未签名设备候选。IPA SHA-256 为 `010bc6332e1ee4c0bcaaacc9a07ebc150c5bb235102826772a7209e60f688c07`，应用 ZIP 为 `682f27b38ca8626e6ca2587c856816e55d551058527ee595e6f99b5e44eba2c8`。两包 18 个应用文件逐字节一致，主应用和分享扩展均为 arm64、最低 iOS 18.0，10 种文档类型和三套本地化通过检查。

<a id="apple-26-4-annotation-release"></a>

### FMT-01／FMT-02 Apple 标注样式版的 26.4 多语言回归（2026-12-10）

源码 `79c3b4de` 的 Release 模拟器可执行文件 SHA-256 为 `677803008ddb786bef274ab61dcf36dcbe7c4df44f8bf69e9a002ad60dac593e`。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 均运行 26.4（23E244）。经系统文件入口逐本导入，核对原始 SHA-256，再核对开篇、第二章、末页和结束应用进程后的续读，两端各通过 **12／12**。

| 重点样书 | iPhone 恢复到 | iPad 双页恢复到 |
| --- | --- | --- |
| 繁体 Big5 TXT | 16／16 | 9–10／10 |
| 日文右起竖排 EPUB | 16／16，原书第 23 页 | 7–8／8，原书第 23 页 |
| 阿拉伯文 RTL TXT | 20／20 | 9–10／10 |
| 阿拉伯文 RTL EPUB | 16／16 | 7–8／8 |

两端另通过三种书架外观在标准及最大辅助字号下的六组检查。iPhone 英语界面与 iPad 日语界面分别通过 TXT 薄荷绿、EPUB 下划线的新建、冷启动读回、删除和再次冷启动，合计 **4／4**。RSS Big5 下载、文件 OCR 和照片 OCR 按入口默认跳过这三个需要独立夹具的用例。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，全程退出码为 0。样书、构建、报告及隔离模拟器均已清理。

<a id="apple-26-4-direct-note-multilingual"></a>

### FMT-01／FMT-02 直接添加笔记版的 Apple 26.4 多语言回归（2026-12-11）

从源码 `33e464f6` 的独立快照构建 Release，iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装的可执行文件 SHA-256 均为 `1cf85ca496efa138e71745ab08cdeb5b8c84afdb6dda80f2a3907543b1bcfe65`。经系统文件交接分别导入六语种的十二份 TXT／EPUB，逐本核对入库原件哈希。两端各通过 **12／12**，实际核对开篇、第二章、末段以及结束进程后恢复原文。

| 样书 | iPhone 冷启动续读 | iPad 冷启动续读 |
| --- | --- | --- |
| 繁体 Big5 TXT | 第 16／16 页 | 第 9–10／10 页 |
| 日文右起竖排 EPUB | 第 16／16 页，原书第 23 页 | 第 7–8／8 页，原书第 23 页 |
| 阿拉伯文 RTL TXT | 第 20／20 页 | 第 9–10／10 页 |
| 阿拉伯文 RTL EPUB | 第 16／16 页 | 第 7–8／8 页 |

iPhone 英语界面与 iPad 日语界面各通过 TXT 薄荷绿和 EPUB 下划线的新增、重开、删除和再次重开。标准与最大辅助字号各验证三种书架外观及系统导入取消、格式筛选和单书操作。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。整轮退出码为 0，临时工程、模拟器、样书及报告均已清理。

<a id="apple-note-only-selection"></a>

### RD-04 iPhone 和 iPad 清除选区高亮并保留笔记（2026-12-10）

TXT 和流式 EPUB 的笔记编辑器可选择「无高亮」。保存后引文、原文位置、笔记和标注 ID 保留，原选区的色块或下划线清除。选区标注列表仍可打开笔记并跳回原文。重选样式可恢复同一条标注的高亮。清除无笔记的标注会移除记录。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 Release 隔离模拟器实际操作 TXT 和 EPUB。四组均通过存储拒写后的草稿保留和重试，再通过「无高亮」保存、重启应用读回笔记、重新选薄荷绿。全程核对原标注 ID、章节、偏移和引文。模拟器可执行文件 SHA-256 为 `5090cbd25c1f5064197f6c0972f275efda1f35939e0aa857adf7491d9b67b760`。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --selection-note-retry-only` 复跑。

iPhone 18.1 的原生交换专项另验证 TXT 和 EPUB 带引文的 `highlight: "none"` 在干净书库中的导入、重复导入和重开，核对范围精确且未生成绘制区间。该用例也验证了对同一条笔记重新标色和清除空标注。临时书库、样书、构建与隔离模拟器均已清理。

同一源码的未签名 IPA SHA-256 为 `3f9050e7ff71fa86286768cad6e8fe851c62544d3cf271d9a0d9b196eb20594a`，应用 ZIP 为 `9a71de2a1701b74ff1dd612fbe7b34ea1796ae8059fce8fb04736a0d7752ff1a`。用 `native/ios/build-ios.sh` 构建，核对 18 个对应文件、arm64 设备构建、最低 iOS 18.0、10 种文档类型和三套本地化。

### RD-04 macOS 原生书库的选区笔记交换对照（2026-12-10）

用真实 macOS 原生书库接口验收 TXT 和横排 EPUB **2／2**。TXT 引文含 emoji，EPUB 使用第二章选区并将已有淡紫标注改为纯笔记。Windows v1 导出均为带引文的 `highlight: "none"`，保留笔记及 UTF-16 范围。干净书库重复导入共匹配两本，无法定位为零。每本仍只有一条原选区笔记，重新启动验证进程后，位置、引文和笔记一致。EPUB 清除高亮时保留原标注 ID。临时样书、书库和验证程序已清理。[macOS 原生书库实现](native/macos/Sources/LibraryStore.swift)

移动端清除选区高亮及干净书库往返已按上文验证。已有 Windows 标注时的 TXT 和横排 EPUB 导入见下文。

### RD-04 Windows 已有 TXT 标注的跨端导入（2026-12-10）

Windows Server 2025 的原生便携包测试使用同一份含 emoji 的 TXT，并按 Windows、Android 和 Apple 的序列化格式生成选区。旧版在恢复 Android 格式时多存一条相同的选区。修订版 `189c0a8a` 对相同的解码方式、UTF-16 起止偏移和引文保留本地标注 ID、笔记及下划线。相邻的重叠选区和另一处相同引文仍分别保存。缺少结束位置及使用不同解码方式的旧锚点也仍保留。[旧包复现](https://github.com/matthewdailytools/seareader/actions/runs/48569675444/job/149233934439) · [修订包实测](https://github.com/matthewdailytools/seareader/actions/runs/48570094757/job/149235443901)

重复导入两种移动端格式后仍只有五条独立记录。干净书库在一次导入中收到同选区的两种序列化时，保留首条的引文、笔记和薄荷绿样式。原有 Windows 设置页的打开、预览、取消、导出及重复导入回归也通过。Windows 专项可用 `native/tests/Test-PortablePackage.ps1 -Archive <便携包> -VerifyReadingData` 复跑。

### RD-04 Windows 已有横排 EPUB 标注的回导（2026-12-10）

Android 15 Pixel 6 的发布 APK `f7a147012039…` 经系统文件选择器两次导入同一份 `en.epub` 笔记，再由原生设置实际导出一条无高亮笔记。Windows Server 2025 从同一原书加载排版正文，核对第二章的唯一引文，Android 范围为 `23..55`，Windows 为 `24..56`。[Android 原始导出](native/tests/FormatFeed/epub-exchange/from-android-annotation.json)

旧 Windows 便携包第一次回导后已有库出现两条。修订包 `742fa2a5` 连续两次导入后均保留同一个本地 ID、原始位置、引文、笔记和下划线。短重叠选区、另一章、未知定位字段、超出章节的偏移和同章重复引文均保持独立。原有 Windows 阅读数据对话框回归通过。[旧包实测](https://github.com/matthewdailytools/seareader/actions/runs/48576413780/job/149258015041) · [修订包实测](https://github.com/matthewdailytools/seareader/actions/runs/48576289382/job/149257568856)

### RD-04 Windows 空书库首次导入横排 EPUB 标注（2026-12-10）

早期便携包首次导入同一份 Android 实际文件时保存了 `23..55`。修订包 `284324c9` 在 Windows Server 2025 原生书库保存为第二章 `24..56`，保留原引文、笔记和无高亮样式。重复导入沿用同一记录。原生 WPF 阅读窗口从第一章打开标注列表，点「跳转到标注」后到第二章原文偏移 24。短选区保留独立记录和薄荷绿样式，定位为 `24..55`。另一章、未知定位字段、越界偏移和重复引文的原始定位均保留。[旧包实测](https://github.com/matthewdailytools/seareader/actions/runs/48577202544/job/149260816614) · [修订包实测](https://github.com/matthewdailytools/seareader/actions/runs/48577605388/job/149262254331)

同一源码树重新构建的 Windows 便携包在原生桌面通过六语种 TXT／EPUB **12／12** 和 Android PDF 四种标注样式交换。繁体 Big5 TXT 自动选码及重开、日文竖排、阿拉伯文 RTL 和重开读窗恢复原位均通过。临时目录清理通过。[Windows 多语言复验](https://github.com/matthewdailytools/seareader/actions/runs/48578635757/job/149265904316)

### RD-02／RD-03 iPhone 和 iPad 的查找结果位置（2026-12-10）

在含 520 处命中的 TXT 中进入第二批结果，点第 271 条跳到正文。旧版 iPhone 重新打开查找后，该条目未回到可见区域。修订版在同一查找词和结果批次中保留选中条目。换词、重新分页或成功写入 OCR 后，按当前内容更新查找结果。

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 Release 模拟器通过 **2／2**。两端重新打开查找后，第 271 条均在可见区域并被无障碍标记为已选。再点第 291 条，连续两次「返回原位」依次读回第 271 条和开篇。两端安装的 Release 可执行文件 SHA-256 均为 `322d5ca3d93f46c4eb7b077bea449885ff584ff64ed0b04585846d31d898cbe7`。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --reader-find-continuity-only` 复跑。专项临时工程、样书和模拟器已清理。

同一 Release 可执行文件在两种设备各通过原文查找 **3／3**。日文竖排 EPUB 和阿拉伯文 RTL TXT／EPUB 均实测原文命中、旋转后可见的命中标记，以及依次返回命中处和开篇。两份阿拉伯文样书均通过本地数字页码跳转。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --search-only` 复跑。两台隔离模拟器及本轮产物已清理。

<a id="apple-direct-selection-note"></a>

### RD-04 iPhone 和 iPad 直接从选区添加笔记（2026-12-10）

旧 Release `c233d355` 在 iPhone 18.1 的原生选字菜单只提供已有的高亮等操作，找不到「添加选区笔记」。修订版在 TXT 和流式 EPUB 的选字操作中提供该入口。新笔记保存为无高亮，同范围的已有标注保留 ID 和样式。连续竖排 EPUB 对能定位到同一章的选区显示这项操作。

iPhone 16 Pro iOS 18.1 与 iPad Pro 11 英寸 M4 iPadOS 26.4 的原生 Release 各通过 **3／3**，覆盖英语 TXT、横排英语 EPUB、日文竖排 EPUB。每份样书都用实际选字验证空白或取消时无记录、写入失败时保留草稿、重试后保存、冷启动读回以及无高亮状态。TXT 另实测同选区编辑后保留原 UUID、章节、UTF-16 位置、引文和薄荷绿。iPhone 同一可执行文件还通过原有 TXT／EPUB 清除高亮和笔记重试 **2／2**。两端安装的 Release 可执行文件 SHA-256 为 `835f1d3f380f90c03522e7bae48318abb9761140a9f2898f36bfb670733bf4f4`。用 `python3 -B native/tests/verify_apple_multilingual.py --direct-selection-note-only` 并指定设备与运行时复跑。临时样书、工程、报告和模拟器已清理。

同一生产源码用 `native/ios/build-ios.sh` 构建设备候选。未签名 IPA SHA-256 为 `65ad709ff3401fa3504b9cdc959f913a670b6f0a9b93ea814b92243d1bae877b`，应用 ZIP 为 `438134b77a45f70f28af1c6a8a3438da44a390a6bc3a371d63c81ef9692bc59b`。两份归档均完整，18 个文件逐字节一致。主应用与分享扩展均为 arm64，最低 iOS 18.0，覆盖 iPhone、iPad、10 种文档类型和三套本地化。

<a id="apple-selection-find"></a>

### RD-02／RD-04 iPhone 和 iPad 从选区查找所选文字（2026-12-11）

旧源码 `33e464f6` 的 iPhone 16 Pro（iOS 18.1）Release 可执行文件 `7699373ac05eebcb0427d3806f44a918d45137cdd1a5df796e63619e566dc7c4` 成功长按选字并显示已有的添加笔记动作，菜单里缺少「查找选中文字」。修订版从 TXT、横排 EPUB、右起日文竖排 EPUB 和文字 PDF 的选区直接使用现有查找面板。选区中的数字按词搜索。清空并手输数字后，普通页码跳转仍可用。

同型号 iPhone 通过实际长按、选区操作、跳到命中和返回原位。横排 EPUB、日文竖排 EPUB、PDF **3／3** 通过安装的可执行文件 `0bd5c5c72c7cc5e0115addf728bfa31cf1e3a4c1c9cffc87dd82016ed223769f`。同一生产源码的 `2dcda17b0b9924d16ae763364a4c0d4502c316851bd3b20b20e5340d8aa660fe` 通过 TXT 的数字选区 `2`、恢复原位、保留搜索草稿和切回手输页码，现有查找的第 271／291 条与两次原位返回也通过。两轮手机均逐本核对经系统文件交接的样书哈希。

iPad Pro 11 英寸 M4（iPadOS 26.4）安装可执行文件 `5704f0bb97e0db1a1d2a9d155d84150e12ad1e5abad538e6143b7789b9e80a41`，四种格式 **4／4**。首轮在 PDF 的模拟器文件交接阶段失败，专项复跑改用逐本核对 SHA-256 的隔离书库再进入阅读界面。当前复跑入口为 `python3 -B native/tests/verify_apple_multilingual.py --device <iphone|ipad> --runtime <运行时> --selection-find-only`。样书、临时工程、报告及隔离模拟器均已清理。

从 `99c6df2c` 的源码快照运行 `native/ios/build-ios.sh` 发布未签名设备候选。IPA SHA-256 为 `cfe9ccc3afed76afe6dc506f7c6991d6daf0531c030b452d2d5c4df1b08df747`，应用 ZIP 为 `6d1508bf28ba54e8618502725b5c7728602cf55ac097e88281f8ff1072b35805`。两包通过 ZIP 完整性检查，18 个文件逐字节一致。主应用和分享扩展均为 arm64、最低 iOS 18.0，10 种文档类型和三套本地化通过检查。临时打包目录已清理。

<a id="apple-selection-citation"></a>

### RD-04 iPhone 与 iPad 从正文选区复制含出处（2026-12-11）

旧源码 `26364914` 在 iPhone 16 Pro 的 iOS 18.1 Release（`2936eef50644f2bbcf83b68b5294e942ab0a26b34103a0eb9bc56fcc2d4a2a15`）实际长按选中 `SeaReader`，普通复制逐字命中，选区菜单未提供含出处的操作。修订版允许在 TXT、横排 EPUB、日文竖排 EPUB 和文字 PDF 的原生选区中直接复制书名、作者、出处及引文。

包含 OPDS 修复的 Release 可执行文件 `d472f146cfc52859da541b3f2f61343e0d3459d92922fafb40c03e0996bfb001` 在 iPhone 16 Pro（iOS 18.1）和 iPad Pro 11 英寸 M4（iPadOS 26.4）各通过 **4／4**。实际比较普通复制及含出处的系统剪贴板。TXT 出处为从 1 开始的原文位置 8，两份 EPUB 各记录实际章节，日文竖排实测选区为 `。`，印刷页标为 A5 的 PDF 使用物理第 2 页。四项同时核对阅读位置和已保存标注。通过 SHA-256 核对书库输入，使用真实原生选区操作。整轮退出码为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device <iphone|ipad> --runtime <运行时> --selection-copy-only`。临时工程、报告、样书和隔离模拟器均已清理。

从 `3cb4439f` 用 `native/ios/build-ios.sh` 发布包含选区查找、含出处复制和 OPDS 修复的未签名候选。IPA SHA-256 为 `25f0779722e25a996102670502dbc709403c7a55bff8f611c21b419f4e52e028`，应用 ZIP 为 `9f7bbd9e3d4431e9e1b7557e05df7b6db194b8832b77dd805db95cfe1f0ed9b5`。两份归档通过完整性检查，18 个文件逐字节一致。主应用及分享扩展均为 arm64、最低 iOS 18.0，10 种文档类型和三套本地化通过校验。

<a id="apple-pdf-selection-note"></a>

### FMT-03／RD-04 iPhone 与 iPad 直接添加 PDF 选区笔记（2026-12-11）

旧版 `57e6bd9c` 在 iPhone 16 Pro（iOS 18.1）原生长按选中 PDF 物理第 2 页的 `Lighthouse`，可见原有的复制和高亮操作，选区缺少直接添加笔记。旧 Release 可执行文件 SHA-256 为 `044cb372d9000eae5309e87f241f42d2b24aa2b8c46a11c4e783856dbdb26f3c`。

修订版从 PDFKit 选区打开原生笔记编辑器。新笔记保存引文、实际页码和位置区域，默认无高亮。重选已有标注并添加笔记时保留相同区域的记录和颜色。标注列表可跳回原文，也可编辑笔记和高亮状态。

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 Release 模拟器均从 PDFKit 长按选中印刷页标 A5 的 `Lighthouse`。两端均验证空白和取消、实际写入失败后保留草稿并重试、结束进程后重开、从其他页跳回物理第 2 页，以及已有薄荷绿标注的 UUID 和颜色保留。两端笔记均保存一段 PDF 区域。iPhone 可执行文件 SHA-256 为 `f649cc18add51cddb2daaf62cc4e12b97a89523b56f22e52d1124f0f1d1528e8`，iPad 为 `0fd05b6190d69defeac0771489f750102f0b05104e58b0533239630cc4fcbb1f`。两轮生产改动一致，iPad 复跑调整了用例的选区识别。临时 UI 工程、样书和模拟器均已清理。

原生 XCTest **4／4**，验证 Windows v1 PDF 无高亮笔记导出、回读和去重，原 PDF 字节完整，并回归 Android 四种 PDF 高亮样式、AZW4 区域交换和编辑笔记写入失败后的重试。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --pdf-selection-note-only` 复跑 UI 验收。

从包含插图查看和 PDF 笔记的 `fea05632` 源码，在 iOS 26.4 iPhone 16 Pro 和 iPadOS 26.4 iPad Pro 11 英寸 M4 复跑。两端均安装 Release 可执行文件 `d220c67a154fb435f7e8ea52a6b3ba253c68556b34c118ea4375a77764156f30`，逐本核对样书哈希。两端均通过添加无高亮笔记、失败重试、物理第 2 页 `Lighthouse` 的冷启动回跳，以及已有薄荷绿标注保留。整轮退出码为 0，样书、构建和模拟器已清理。

<a id="apple-pdf-rotated-region-exchange"></a>

### FMT-03／RD-04 Apple 旋转及裁切 PDF 的选区交换（2026-12-11）

旧 Apple 共享转换器在实际 PDFKit 原稿上拒绝六张旋转页的选区导入和导出。未旋转但使用非零裁切原点时也会错位，小样中原稿矩形 `(76,162,80,36)` 被读为 `(59.697,107.273,96.970,43.636)`。修订使用 Windows v1 显示页左上归一坐标和 PDFKit 的实际裁切变换。以相同原稿对照 PDFKit、Quartz、PDFium 像素及 Windows 所用 PdfPig 版本。旧版未旋转 Apple 记录在同页唯一引文与 MediaBox 区域精确吻合时保留原位置。

macOS 标准烟测 **142 项**通过，含旋转及裁切 PDF 的新增 **11 项**。用独立的原稿和显示页坐标核对 0°、90°、180°、270°，并覆盖 −90°、360°、裁切原点、大于页界的矩形、非正交旋转拒绝、纯页锚点以及相同无高亮笔记重导去重。iPhone 16 Pro 18.1 arm64 模拟器的 Release XCTest **4／4**，零失败、零跳过。选区由 PDFKit 在带可选文字层的四份裁切 PDF 上取得，逐份保存无高亮笔记，导出 Windows v1，再导入两次，核对原稿坐标、引文、样式和原件字节。另外三个回归覆盖未旋转笔记、Android 四种 PDF 标注和 AZW4。首轮通过 PDFKit 重写生成的旧夹具丢失文字层，复跑改由共用生成器直接写入原稿页字典，原有样书字节保持一致。两轮临时构建、样书和设备均已清理。

从 `7a4b3f52` 用 `native/ios/build-ios.sh` 发布 0.1.0（1）未签名设备候选。IPA SHA-256 为 `8103a942047fda50e028288072a4a20054777c98c742686b46b691d1dc8e649b`，应用 ZIP 为 `ca4751a1e954296ea56ad8c473649188dcb366d913836b185126dcadc6af745b`。两份归档完整性通过，18 个应用文件逐字节一致。主应用和分享扩展均为 arm64、最低 iOS 18.0，核对 10 种文档类型及三套界面本地化。临时打包目录已清理。

iPad Pro 11 英寸 M4 的 iPadOS 26.4（23E244）arm64 隔离模拟器对同一修订复跑四项 PDF 交换 XCTest，**4／4**，零失败、零跳过。两端合计 **8／8**。复跑用 `native/ios/check.sh` 的 Release 配置，在 `SeaReaderTests/MobileExchangeTests` 中选取旋转裁切笔记、未旋转笔记、Android PDF 高亮及 AZW4 高亮的四项测试。iPad 临时构建、样书和设备随运行清理。

<a id="apple-pdf-inline-note"></a>

### FMT-03／RD-04 iPhone 与 iPad 从 PDF 原文打开已保存笔记（2026-12-11）

旧 `61faad44` Release 源码在 iPhone 16 Pro 18.1 模拟器保存 PDF 第 2 页 `Lighthouse` 的无高亮笔记，冷启动后回到原文，段旁没有已保存笔记入口。新版本由 PDFKit 的实际裁切页坐标放置原生可访问按钮。按钮避开正文，在高倍缩放、文本密排或裁切后没有空位时，可直接点按原选区打开同一个编辑器，也可通过辅助功能激活。PDF 链接、表单和正在进行的文本选择沿用原来的触控入口。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 模拟器安装同一 Release 可执行文件 `e3275ae66dc54387d24d66ae7771b06deae5ecb24238c40fc4cd8a532f835fa6`，各通过两项原生触控 XCTest，共 **4／4**。两端从冷启动后的原稿打开无高亮笔记，核对空白页缘翻页、长按选字与工具状态。实际捏合到 102% 和 115% 后，分别打开并修改薄荷绿笔记。两台都在 300% 的密排原稿中实际点按 `AnchorBeacon` 打开无高亮笔记，关闭后原稿位置与倍率保持。分项核对笔记 UUID、原物理页、引文、每个矩形和保存颜色。iPad 上 `Lighthouse` 的段旁按钮与文字的屏幕矩形没有相交，笔记坐标与直接由 PDFKit 从原稿取得的矩形逐值一致。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --pdf-selection-note-only`。

补测 iOS／iPadOS 26.4。iPhone 16 Pro 的 Release 可执行文件 `b9df0bdb1b62ddf9a181ad48ecc522eada2f709d14956d27b8fa89622c0a2dda` 通过两项 XCTest。首次自动化选取最大滚动视图时发生捏合倍率超时，改为在前台 PDF 滚动区注入手势后，同一原稿在创建笔记前和保存薄荷绿笔记后均从 100% 放大到 131%，并在放大后实际打开和编辑原笔记。300% 密排样书的原文点按也通过。

iPad Pro 11 英寸 M4 的 iPadOS 26.4（23E244）首轮为 **1／2**，唯一失败为双指缩放断言。实测冷启动打开无高亮笔记、页缘翻页 2 → 1 → 2、标注面板回跳及 100% 下打开和编辑原处的薄荷绿笔记，保留原 UUID 和原区域。密排裁切分别在 294% 和 295% 实际点按原文通过，返回后倍率和选区保持。该轮在保存笔记前后，两档拟真双指动作的页面倍率均为 100%。对同型号、同原稿和同一视口复装旧 `61faad44` 的 Release 文件 `ab160c7a704947176c25ed5e86aa217bd04735f664980b1bc5b9710d1893b324`，在未创建笔记时复现同样的 100% → 100%。随后补测了[较宽的双指轨迹和修订后的公开 XCTest](#ipad-26-4-pdf-wide-pinch)。临时构建、样书和设备日志已清理。

<a id="ipad-26-4-pdf-wide-pinch"></a>

**iPadOS 26.4 原生 PDF 双指缩放复验（2026-12-11）** 在同型号同系统的隔离 iPad 用 `1c50b267` 构建未改动的 arm64 Release，实装可执行文件 SHA-256 为 `f2f0aa295b6c2f9cf41bd413fe1198fc639c38a0a4836236ff15cf98051fdd3f`。书库使用逐字节核对过的 `reader-copy-fixed.pdf`，SHA-256 为 `3eed0bbe0ea7fa5666f01d0956be6aca4ad7cc02adaaadfec9b900783df337a2`。另一次临时触摸探针确认，XCTest 较短的捏合事件送达 `PDFScrollView` 且识别器进入变化状态，但两指约从 6 pt 张开到 20 pt 时，PDFKit 倍率和页面倍率保持 100%。

通过 `agent-device` 0.22.0 对原生视口发送约 144→209 pt 的两条同步触摸路径。没有笔记时，PDF 从 100% 放大至 123%。随后在物理第 2 页实际长按 `Lighthouse`，保存原文笔记并设为薄荷绿。同一 Release 再次以宽手势放大至 123%，反向捏合后缩小至 97%，始终显示第 2 页和原书页码 A5。放大及缩小后的阅读区各有 49,189 和 47,912 个像素达到差异阈值。缩放后从原文再次打开笔记，核对引文、内容、样式和同一条记录。测试模拟器、临时构建、工具进程及画面对照已清理，实体 iPad 触控仍待验收。[双指手势工具文档](https://agent-device.dev/docs/commands)

**公开 XCTest 复跑。** 在 iPadOS 26 的测试输入增大公开捏合幅度，密排 PDF 用例改为从样书的 PDFKit 选区取得 `AnchorBeacon` 的中心。两台模拟器运行同一 Release 可执行文件，SHA-256 为 `905c5eb92d48d9861f84ed625ead7b4a4b2909219fac8e4b3f3d4d5fd4668a7c`。iPadOS 26.4 的薄荷绿笔记用例从 100% 放大到 144%，在第 2 页原文打开并编辑同一条笔记，密排笔记在 296% 打开并保持倍率。iPhone 16 Pro 的 18.1 对照保留原手势输入，从 100% 放大到 133%，密排笔记在 300% 打开并保持倍率。两端各 **2／2**，退出码均为 0。构建、样书、模拟器均已清理。复跑入口为 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --pdf-selection-note-only`。

用 `native/ios/build-ios.sh` 构建同一生产源码的 0.1.0（1）未签名候选。IPA SHA-256 为 `cd301b551fa068fc1dd6ad375da6ce0226324afbfb0165e7809e14a53bdf3c14`，应用 ZIP 为 `56d5325271bc412179441ba35511d89dcbfa7e248100ebd680f680adefe16719`。主应用与分享扩展均为 arm64、最低 iOS 18.0，两归档通过完整性检查并逐字节核对 18 个文件、10 种文档类型及三套界面本地化。临时构建、样书、测试设备和对应主机日志已清理。

<a id="android-direct-selection-note"></a>

### RD-04 Android 直接从选区添加笔记（2026-12-10）

旧 Release APK `a28b0ee33db4…` 在 Android 15 Pixel 6 通过原生长按选中文字后，菜单缺少「添加笔记」。修订版可以从该菜单直接打开笔记表单，默认无高亮，保存后可在标注列表查看。对已有同范围标注添加笔记时，表单沿用该条目的内容和样式。

Release APK `f7a14701203995f6027d0660a2ac2d8d5eee78b730cb09cf32c86e71bb22b2d7` 在同型号隔离模拟器通过 TXT、横排 EPUB、原书指定 `vertical-rl` 的 EPUB **3／3**。原生菜单、取消后无记录、SQLite 拒写后保留草稿并重试、正文无高亮、标注列表和 Windows v1 重复导入均通过。三份样书的 UTF-16 范围依次为 `19..37`、`39..57`、`27..45`。结束进程并重开后，选区、引文、笔记和 `highlight: "none"` 保持一致。两次仪器测试结果码均为 −1。用 `python3 -B native/tests/verify_android_multilingual.py --device phone --direct-selection-note-only` 复跑。

相同 APK 在另一台 Android 15 Pixel 6 隔离模拟器通过六语种 TXT／EPUB **12／12**，核对开篇翻页、末段可见和原文位置恢复。繁体 Big5 切换 GB18030 再切回后保持偏移 1712，Big5-HKSCS、EUC-KR 和 Windows-1256 手动选码后重开通过。日文竖排通过注音、双向页缘翻页与旋转后的查找和返回。阿拉伯文 RTL TXT／EPUB 通过拉丁字符混排、阿拉伯和波斯数字页码、查找及旋转后的返回。仪器结果码为 −1。

同一 APK 在 Android 14 Pixel Tablet 上通过直接笔记 **3／3**，两阶段进程分别为 2071 和 2768。横排 EPUB 的浮动菜单未向无障碍测试公开该按钮，该步在实际长按选字后调用系统原生菜单中可用的「添加笔记」。手机另通过原有纯笔记及高亮重设、范围跳转、跨页选区和保存失败重试回归。两种设备的隔离模拟器、签名和样书已清理。

用 `python3 -B native/android/check.py --package-release` 构建 APK 和 AAB 并通过 Release lint。AAB SHA-256 为 `3b3c5d705f4b3e5eaf60d4e3fee31a17160dbf6b0c22c830f1dc5faef04494f0`。APK 与实测安装源逐字节一致，两份归档及其校验清单均通过，APK 的 16 KB ZIP 对齐通过。通用清理回收旧候选约 **201 MiB**，当前回退候选为 `a28b0ee33db4-da1fe5cd1e71`。

### RD-02／RD-04 Android 从选区查找所选文字（2026-12-11）

旧 Release APK `f7a147012039…` 在 Android 15 Pixel 6 可用原生长按选中 `002`，但选字菜单无法发起「书内查找」。修订版可从 TXT、横排 EPUB、原书竖排 EPUB 和文字 PDF 直接提交所选文字，沿用现有查找结果与原位返回。选区中的 `002` 按字面搜索。普通工具栏仍支持手输页码跳转。

Android 15 Pixel 6 隔离模拟器安装修订 APK `36ef2eb879aaf6f2fb574256b05be4fcbaac1562a69bb46e7bffb573555931e2`。TXT、横排 EPUB 和 PDF 均从实际 `002` 选区命中预期原文，竖排 EPUB 在 WebView 中选中 `VerticalFindCode` 并显示原文着色。四种格式均核对打开查找时留在原位、结果选择、重开时的草稿和已选条目，以及返回原页与锚点。竖排浮动菜单未向自动化公开「书内查找」，该步在真实长按后调用系统原生菜单中的命令。上述专项 **4／4**，原有查找续位专项也通过。用 `python3 -B native/tests/verify_android_multilingual.py --device phone --selected-text-find-only` 复跑。样书、签名和隔离模拟器随运行清理。

同一 APK 在另一台 Android 15 隔离模拟器通过原生六语种 TXT／EPUB **12／12**，含繁体 Big5 换码后原文偏移 1712、手动 Big5-HKSCS／EUC-KR／Windows-1256、日文竖排注音及旋转后查找返回、阿拉伯文 RTL 混排与本地数字跳页。TXT、横排及竖排 EPUB 的三组直接选区笔记另验证取消、拒写、重试、选区和导出。两次仪器结果码均为 −1，整轮退出码为 0。

<a id="android-authored-paragraph-direction"></a>

### FMT-02／RD-04 Android 横排 EPUB 的段落方向（2026-12-11）

用 iOS 原有测试的同一份 EPUB 复现。样书将 `SeaReader B12 مرحبًا.` 置于声明右到左的段落，旧版 `f7a147012039…` 在 Android 15 Pixel 6 的原生布局读成左到右。中间候选 `eea3379716f7…` 通过流式 EPUB。把第二章标为固定版后，其第一章横排正文再次复现方向错误。

修订版让原生分页和正文使用 EPUB 声明的方向，在混合版式的横排章节中也生效。Release APK `778b4f1844e0610db7c67118d0cbac37f305cacfbb81cf69ccef852ab2e83d1d` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 上通过两份书各七组断言。覆盖书籍继承、显式左到右、显式右到左、`dir="auto"`、嵌套以及 CSS `!important` 覆盖。逐段核对原生布局方向和 UTF-16 原文位置。复制整段选区时，剪贴板与正文逐字符一致。两台设备的仪器结果码均为 −1，整轮退出码为 0。用 `python3 -B native/tests/verify_android_multilingual.py --device both --authored-epub-direction-only --apk <APK>` 复跑。

Android 系统的第三方「处理文字」操作可能收到布局用的方向字符。直接相邻且内部没有独立段落的语义区块，仍沿用 Android HTML 解析产生的原文段落边界。

用 `python3 -B native/android/check.py --package-release` 发布同一 APK 和 AAB。AAB SHA-256 为 `d4369a248ff94985a51e762ef98650725ae88c1e0e97dcfb0ceeb683cf417fd0`。Release lint、两份归档和校验清单、APK 16 KB ZIP 对齐均通过。通用清理移除两个过期候选，回收约 400 MiB，并保留回退候选 `eea3379716f7-bbb454a1f446`。另核对并删除 8 份可重生成或可从原件暂存的测试副本，共 1,267,387 字节。

同一发布 APK 在手机和平板各完成六种语言 TXT／EPUB **12／12**。逐本检查开篇、翻页、后部原文和续读位置。两端繁体 Big5 切换 GB18030 后再切回，原文仍在 UTF-16 偏移 1712。手动选择 Big5-HKSCS、EUC-KR 和 Windows-1256 后重开均正确。日文竖排注音、页缘正反翻页、原文查找和旋转后返回通过。阿拉伯文两种格式还通过左右混排、阿拉伯和波斯数字跳页。平板另外通过固定版 RTL 封面、左右页与居中页、缩略图跳转及旋转后的原书页恢复。整轮退出码为 0，隔离测试产物已清理。

<a id="android-selection-citation"></a>

### RD-04 Android 从正文选区复制含出处（2026-12-11）

旧 APK `778b4f1844e0…` 在 Android 15 Pixel 6 真实长按选中 `HarborCitation` 后，系统菜单只有已有的选区操作。修订版为书库中的 TXT、横排 EPUB、日文竖排 EPUB 和文字 PDF 提供「复制含出处」。引用包含书名、作者、原文和位置。TXT 使用从 1 开始的原文 UTF-16 位置，EPUB 使用原书章节，PDF 使用物理页码。普通复制仍只输出选中文字。

Release APK `7f3218cca6e30d630c58ba7651809dc8236487aff771bc190294c54c787589ac` 在同型号隔离模拟器通过 **4／4**。剪贴板逐字符核对书名 `The Lantern Archive`、作者 `李 海`、引文 `HarborCitation`，以及 TXT 的原文位置 23、两份 EPUB 的各自第 2 章、PDF 第 2 页。TXT 引文前含非 BMP 字符。四种格式也核对普通复制、原文位置不变和未新增标注。日文竖排在真实 WebView 选字后调用系统原生菜单命令，部分横排普通复制同样调用原生菜单。原有从选区查找专项另通过 **4／4**。两项仪器结果码均为 −1，整轮退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --selection-copy-with-source-only`。临时工程、样书和隔离模拟器已清理。

Android 14 Pixel Tablet 安装同一发布 APK，四种格式 **4／4**，逐项核对引用与普通复制。打开选区前后的阅读位置依次为 `(0, 0)`、`(4, 45)`、`(2, 30)` 和 `(1, null)`，未新增标注。仪器结果码为 −1，整轮退出码为 0。可用 `--device tablet --selection-copy-with-source-only --apk <APK>` 复跑。

用 `python3 -B native/android/check.py --package-release` 发布与两端测试逐字节一致的 APK。AAB SHA-256 为 `3532dd62a1d0835a968156031d0dfba93550bac24ab76ab8ab4dcb840cae9924`。两份归档、SHA-256、Release lint 及 APK 16 KB ZIP 对齐均通过。通用清理另回收一个约 202 MiB 的中间候选，回退包为 `778b4f1844e0-d4369a248ff9`。

<a id="android-reader-bookmark-controls"></a>

### RD-04／SYS-01 Android 阅读器快捷书签（2026-12-11）

旧 APK `7f3218cca6e3…` 在 Android 15 Pixel 6 阅读第 2 页时收到 Ctrl+D，书签记录仍为空。修订版用 Ctrl+D 或「更多」中的操作切换当前位置的书签，用 Ctrl+Shift+D 打开已选书签筛选的列表。按住快捷键及重复按键事件不会反复切换。移除书签后，相同原文位置已有的页面笔记仍然可见。Windows v1 交换的书签和页面笔记分别保存。旧 v29 数据升级后保留原书签及其笔记。

Android 15 Pixel 6 和 Android 14 Pixel Tablet 使用同一 Release APK `258c1b620ef4c623004f2cbebc67a43d3b73fe4dec1cf27ce9e5cc6a82c43b84`，均通过 TXT、EPUB、PDF **3／3**。实测注入系统键盘事件、菜单增删、Escape 关闭、阅读锚点、旧数据迁移和 Windows v1 导出再导入。手机的 TXT 和 EPUB 原文分别为内部页索引 1、UTF-16 位置 518 和 582；平板分别为 `1:1044` 和 `2:460`。两端 PDF 均在物理第 2 页。两轮仪器结果码为 −1，整轮退出码为 0。用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only` 复跑。临时工程、样书和隔离模拟器已清理。

从修正暂存位置后的提交 `966d0d14` 单独检出，在 Android 15 Pixel 6 复跑同一入口，安装 APK 的 SHA-256 为 `3c0cfbb6d55e66d9f1050c422e7743a93b9f7424a1c95e6096cd143e77c0d72c`。再次通过 v29 迁移、三种格式的同一原文锚点、快捷键、触控及交换，退出码为 0。

<a id="android-pdf-selection-note"></a>

### FMT-03／RD-04 Android 直接添加 PDF 选区笔记（2026-12-11）

Android 15 Pixel 6 在旧 Release APK `7f3218cca6e3…` 的 PDF 物理第 2 页实际长按选中 `LanternEntry`。原生选区菜单缺少直接添加笔记，同一次验收中有效的 Windows v1 `highlight: "none"` PDF 标注导入报告漏掉一条，书库没有对应记录。

修订版从原生 PDF 选区直接创建无高亮笔记。用实际原文、物理页和选区矩形记录出处。同一选区已有颜色时可以补写笔记并保留原色。标注编辑可显式添加或清除高亮。Windows v1 交换保留无高亮状态、笔记、引文及对应物理区域，并检查重复导入。

在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 实测同一 Release APK `52758433e1711a3fc934518b9616ee3087f7040be42970e2758fcc70fb1c8d8e`。两端都通过实际长按、空白和取消、模拟数据库拒写后保留草稿再重试，随后结束进程并确认新进程可从第 1 页跳回物理第 2 页原区域，再返回第 1 页。手机保留一段矩形，平板沿用 Android 14 文字解析所得的十二个字形矩形。两端均逐像素对照了无高亮保存、主动添加淡紫色或薄荷绿、修改笔记后保留颜色及清除颜色后恢复无高亮的画面。

两端通过 Windows v1 无高亮条目的导出、读回、重复导入、五位小数区域坐标及已有四种高亮的兼容检查，也通过旧 v16 数据读取。手机和修订测试初始化后的平板分别完成两次进程实测，生产 APK 哈希一致。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --pdf-selection-note-only`。临时工程、样书和模拟器已清理。

用 `python3 -B native/android/check.py --package-release` 发布与实测逐字节一致的 APK。AAB SHA-256 为 `bfc30a60d0fc03e395a423c5bc446bcd663d36c84a223993ab0709846949de5b`。Release lint、两份归档、SHA-256 清单及 APK 16 KB ZIP 对齐均通过。通用清理又回收一个 202 MiB 的旧候选，该轮回退包为 `fe932730e569-db87572c799a`。

<a id="android-pdf-inline-note"></a>

### FMT-03／RD-04 Android 从 PDF 原文打开已保存笔记（2026-12-11）

旧 APK `52758433e171…` 在 Android 15 Pixel 6 的 PDF 物理第 2 页保存 `LanternEntry` 的无高亮笔记。系统单点原选区后，已保存的笔记正文未出现，数据库和原书页位仍有效。修订支持从原选区或页边笔记图标打开原记录，并提供系统可搜索、聚焦和激活的按钮。初版虚拟节点导致系统文本搜索找不到物理页平移操作，修订版同时返回可见物理页与虚拟笔记节点。

Android 15 Pixel 6 和 Android 14 Pixel Tablet 安装同一 Release APK `5543b898a514386ce7a70cf7ac20444c31dccf70a8d263cd3e90941fd503d765`。两端均实际点原选区、页边图标及空白页缘和中央，冷启动后仍可打开同一笔记。系统文本搜索仍能找到 `Page 2` 并执行原生平移。两端均在 230% 的缩放、平移后实际点按原文并用系统返回关闭，验证视口不变。用系统触摸探索设置验证笔记节点获得无障碍焦点后可由窗口再次读取并激活。连续滚动保持位置，旋转后的实际双页可从右叶原处打开。无高亮笔记保留原文字形像素，原有四种 PDF 样式与 Windows v1 往返通过。四次仪器运行均为 −1，`python3 -B native/tests/verify_android_multilingual.py --device both --pdf-selection-note-only` 整轮退出 0。

正式候选目录的未签名 APK 与两台模拟器的实测源 APK 逐字节一致，AAB SHA-256 为 `7a9866a77e8e3b3d51c1e6fccfb0ae8d61adc8f8d3b658474f8e48e39f8f18a2`。Release lint、SHA-256 清单、两归档及 APK 16 KB ZIP 对齐通过。保存前一份已校验的 `52758433e171-bfc30a60d0fc` 作为回退候选，定向清除中间候选 `54f544ed94f4-dee4597072c5`，回收 201.6 MiB。通用清理另回收已过期的上一轮回退候选 `fe932730e569-db87572c799a`，复查无其他符合条件的旧候选。模拟器、临时签名、构建及样书随运行清理。

<a id="android-current-candidate-multilingual-20261211"></a>

### FMT-01／FMT-02 Android 发布 APK 的十二份样书复验（2026-12-11）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 均安装 `52758433e171…` 发布 APK 的测试签名版本，各通过六语种 TXT／EPUB **12／12**。两端都核对旧编码原文、五项短样本和手动选码检查、繁体 Big5 换码往返保留 UTF-16 偏移 1712。日文竖排核对注音、直排数字、页缘与系统键翻页。阿拉伯文两种格式核对 RTL 与拉丁混排、本地数字跳页、搜索和旋转后的两级原位返回，EPUB 另用系统触摸事件验证反向滑动。平板另通过 RTL 固定版封面、物理页槽、缩略图跳转及旋转位置检查。三次仪器结果码均为 −1，`python3 -B native/tests/verify_android_multilingual.py --device both --apk <当前 APK>` 以 0 退出。临时签名、构建、样书及模拟器随运行清理。

PDF 原文笔记的最终发布 APK `5543b898a514…` 经相同入口完整复验。Android 15 Pixel 6 与 Android 14 Pixel Tablet 各通过六语种 **12／12**。两端繁体 Big5 TXT 的手动换码往返保持原文偏移 1712，日文竖排 EPUB 的注音、直排数字、页缘翻页及旋转后查找回跳通过。阿拉伯文 TXT 与 EPUB 的 RTL 混排、本地数字跳页和旋转查找通过，EPUB 另通过实际系统触摸翻页。平板固定版 RTL 封面、页槽、缩略图跳转及旋转后的原选页通过。三次仪器结果码均为 −1，整轮退出 0。临时签名、工程、样书和隔离模拟器均随运行清理。[发布 APK](#android-pdf-inline-note)

### LIB-02 Android 系列列表返回位置（2026-12-10）

Android 14 Pixel Tablet 隔离模拟器以旧 Release APK `268fcb4687c4b8d3c8ddab0d01aaaf14cae0a1ec59d3cd542a8c70fd705bf1ac` 复现。搜索得到 48 个系列后滚动列表，进入 Series 18，再用工具栏返回。第一条可见系列由 Series 16、纵坐标 −11 px 跳到 Series 01、162 px。

修复保存系列标识和可见行偏移，同时保留筛选条件。Release APK `f56d572e7f263b0a00c280126e3a6def86d265a47fd92cbf148ae2b107fa4019` 在同型号模拟器实测工具栏返回、系统返回及从上次阅读位置启动后返回书库，三次均恢复 Series 16、−11 px 和原有 13 个可见行。原生仪器测试退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --series-overview-viewport-only`。

Android 15 手机试跑时模拟器蓝牙服务因 SIGABRT 退出，应用未获得窗口焦点。该轮未验证手机上的系列返回。临时模拟器、样书和测试签名已清理。

Android 15 Pixel 6 后续用同一 APK 经窄屏书架菜单进入「系列」，系统 `ListView.removeUnusedFixedViews` 因表头布局参数类型错误触发 `ClassCastException`。系列列表改用普通书库同款原生表头参数后，用新 Release APK `e0147de974d991e3a3e7ad731e86c79c0a6b03ec0aacaa4cba400b8515ee4fe5` 重测。Android 15 手机与 Android 14 Pixel Tablet 均通过工具栏返回、系统返回及阅读恢复后三条路径，第一条可见系列均为 Series 16、−11 px。手机的 15 行与平板的 13 行分别逐行保持。两台设备的仪器结果码均为 −1。用 `python3 -B native/tests/verify_android_multilingual.py --device both --series-overview-viewport-only` 复跑。

<a id="apple-fixed-outline-candidate"></a>

### RD-02／RD-03 iOS 和 iPadOS 的 PDF／AZW4 同页目录定位（2026-12-10）

两份样书各包含指向原版第 1 页上部的直接 XYZ 目标，以及同页下部的命名目标。命名目标仅指定纵坐标。iPhone 16 Pro 的旧版 XCTest 可读取两条目录及页码，两条的页内坐标均为空。

修复后由 PDFKit 读取页内坐标，并用原生滚动区域定位。没有指定的轴沿用当前视口，当前位置和缩放可经「返回原处」恢复。冷重开按原有检查点恢复视口，目录高亮按当前物理页判断。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器均使用 iOS／iPadOS 18.1（22B81）arm64。两端各通过六项指定的原生 PDF XCTest，合计 **12／12**，结果包记录零失败、零跳过。PDF 和 AZW4 各验证同页直接与命名目标、视口返回和缩放保持。iPhone 覆盖单页和连续，iPad 另覆盖双页。其余用例检查按物理页导航、同页搜索定位及返回、布局切换和原生选字。可用 `native/ios/check.sh` 指定 Debug、对应模拟器以及 `SeaReaderTests/MobileLayoutTests` 中的 PDF 用例复跑。

共享解析器更新后，macOS arm64 的原生 smoke 运行退出码为 0，共 162 项通过，覆盖原有 PDFKit 视口回归、AZW4 与多语言格式样书。原有 PDF／AZW4 生成样书的字节与变更前一致。临时编译、样书与本轮结果包随运行清理。

同页补验为 PDF、AZW4 各增加同页和下一页的 `/Fit` 目录项。使用恢复旧判断的对照构建，从页下部 XYZ 位置请求同页 `/Fit`，iPhone 与 iPad 的十组格式及模式组合均拒绝跳转。修订版对齐目标页的顶部，保留当前缩放，并记录实际选择的目录项。两台 iOS／iPadOS 18.1 隔离模拟器的原生 PDFKit 测试从下部 XYZ 跳同页 `/Fit`、再跳下一物理页的 `/Fit`，序列化返回历史后连续两次恢复同页 `/Fit` 与下部 XYZ，核对视口、缩放和目录项。iPhone 覆盖单页及连续，iPad 另覆盖双页。两台设备各通过 7 项原生测试，**14／14**，零失败、零跳过。专项为 `SeaReaderTests/MobileLayoutTests/testPDFPageOnlyOutlineRestoresSamePageViewportAndSelectedEntry`，可通过 `native/ios/check.sh` 指定模拟器复跑。临时构建、样书、报告和模拟器均已清理。

用源码 `0c7ec0ba` 重建 0.1.0（1）设备候选。未签名 IPA SHA-256 为 `d63ef390dea3b8c97d36c9d0f36532ffa2831d4abe8a4dad82e44ae3a05c79f0`，应用 ZIP 为 `b27e0710937e0d24ed572ae17f3c88cef05b0d2c722b6b74c851662bb13c2506`。两份归档完整，18 个对应文件逐字节一致。主应用与分享扩展均为 arm64，最低 iOS 18.0，已核对两种设备类型启用的 10 种文档类型和三套本地化。正式签名及真机安装待验收。

### LIB-02 iPhone 与 iPad 书库原生批量操作（2026-12-10）

旧版在 iPhone 16 Pro 的「书库显示」菜单可以切换列表，缺少直接选择多本书的入口。修复后在同一菜单启用选择模式，封面与列表均可选书。收藏或书架成员的批量更改单次保存，书库更新后可从原筛选继续操作。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 使用 iOS／iPadOS 18.1 隔离模拟器。两端以同一 Release 可执行文件 `60077b1302ba412417b5247c9b479f7a7db379919dc16cf44380251816bd6571` 和 3 份哈希核对的 TXT 样书进行原生 XCUITest，各通过 1 项，合计 **2／2**。

两端均从封面选择 2 本书，建立含这两本书的新书架，批量加入和移出收藏。切换列表后选择另一组 2 本加入现有书架，再移除一条书架成员关系。三本原书均留在书库。结束应用进程并重启后，核对目标书架只显示预期的两本。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --batch-shelf-only`。

### RD-02／RD-03 Android 的 PDF／AZW4 同页目录定位（2026-12-10）

Android 14 Pixel Tablet 隔离模拟器使用 Release APK `f56d572e7f263b0a00c280126e3a6def86d265a47fd92cbf148ae2b107fa4019` 的本地测试签名副本。PDF 和 AZW4 使用与 Apple 专项相同的两份生成样书。逐本从停靠目录选择同一物理页的两个条目。在单页 230% 缩放时，可见中心的归一化纵坐标从 0.500 到 0.217 再到 0.758，第二条的横坐标保持 0.462，连续两次「返回原处」逐级恢复原视口。选择第二条后核对页脚的目录标题。

切换连续滚动后，两份样书的同页滚动位置均从 0 到 159 再到 1983 px。逐次返回恢复上一个目标与 0 px，按 2 px 误差验收。原生仪器也检查旋转裁切的页面及 FitH、FitV、FitBH、FitBV、FitR 的坐标，保留全页 Fit 的页码定位。两份样书在两种阅读模式合计 **4／4**，仪器结果码为 −1，命令退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --pdf-outline-position-only`。编译、签名与隔离模拟器均随运行清理。

Android 15 Pixel 6 隔离模拟器从实际发布目录安装同一 APK 的测试签名副本。两份样书均经手机临时目录跳转。单页 230% 下的归一化纵坐标从 0.500 到 0.329 再到 0.671，第二条保持横坐标 0.217，两次返回后恢复 0.500。连续滚动的两份样书均从 0 到 81 再到 1008 px，逐次返回恢复 81 和 0 px。手机专项 **4／4**，仪器结果码为 −1。用同一命令改为 `--device phone` 复跑。

同页补验为 PDF、AZW4 各加入两个仅指向页码的 `/Fit` 目录项。旧 Release APK `b1a88195…` 在 Android 14 Pixel Tablet 的单页 230% 视图复现，选中 PDF 同页「整页」目录项后，归一化纵坐标仍停在 0.758。修订版在原生目录选中该条目时对齐页顶，保留缩放，返回时恢复原视口及选中的目录项。新版 Release APK `e84a301d6fda7fba5cbf2082efc9a2dbc8e1b4b1f68f6ed1407ce9ba2e7b1b48` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 上通过两个格式的单页及连续模式，共 **8／8**。单页 230% 时，同页整页跳转把纵坐标从约 0.671 恢复到 0.329（手机）、从约 0.758 恢复到 0.217（平板）。随后跳转至第二物理页，逐次返回核对两个目标及原目录项。连续模式从 1008 px／1983 px 到 0，再返回原滚动位置。两端仪器结果码均为 −1，复跑命令以 0 退出。

用源码 `7b39ce8b` 发布 `release/android/e84a301d6fda-e1cc0a19e3c3/`。未签名 APK 与两台设备的专项构建字节相同。AAB SHA-256 为 `e1cc0a19e3c34a8a9e2549130487df00f81c4dbffd199b578fa3549bdb5d9d3a`。Release lint、两包 SHA-256 清单、AAB 压缩完整性和 APK 16 KB ZIP 对齐通过。AAB 内八份本机库与实际通过 16 KB 分包安装回归的 `ef7c059e…` 逐字节一致。通用清理回收约 201 MiB 的旧 `0ef11b2de9a6-d524dbbc1a28`，保留本候选、回退候选 `b1a88195b604-ef7c059e3674` 和已固定的验收包。

<a id="mobile-device-candidates-current"></a>

### 本轮 iOS 和 Android 设备候选包（2026-12-10）

iOS 用 `native/ios/build-ios.sh` 构建 0.1.0（1）。主应用和分享扩展均为 arm64，最低 iOS 18.0。系统分享覆盖 10 种文档类型，三套本地化齐全。未签名 IPA SHA-256 为 `3c7024b04c96807a83eb6831dd69bc08fbbd9e81f7d3a0c47a223bd18bdd7102`，应用 ZIP 为 `1c9dfe9d221ae3bc799cb18d12fa93f76f1c4260e7a909c7e5efe44dcea40b34`。两份归档的 18 个应用文件逐项匹配，独立压缩校验通过。

Android 用 `python3 -B native/android/check.py --package-release` 完成 Release lint、APK 和 AAB 构建，校验目录为 `release/android/f56d572e7f26-b6fdfb828179/`。APK SHA-256 为 `f56d572e7f263b0a00c280126e3a6def86d265a47fd92cbf148ae2b107fa4019`，与通过以上平板专项的构建相同，并通过 `zipalign -c -P 16 4`。AAB SHA-256 为 `b6fdfb8281791a12d16322abff606ffcf6fbeb09d8607d8afd946535bfc22200`。两份归档的 SHA-256 清单校验通过，发布中间文件随运行清理。两端实体设备与正式签名仍待验收。

修复系列列表表头后重建 Android 候选 `release/android/e0147de974d9-9d5a11e389d7/`。APK SHA-256 为 `e0147de974d991e3a3e7ad731e86c79c0a6b03ec0aacaa4cba400b8515ee4fe5`，与通过手机和平板系列专项的构建一致。AAB SHA-256 为 `9d5a11e389d70496cdd5e07094026fdec9d75135278a417210850587c94b2f38`。Release lint、SHA-256 清单、AAB 压缩校验及 APK 16 KB ZIP 对齐均通过。

通用清理回收了约 201 MiB 的过期滚动候选。保留当前 Android 候选和通过 PDF／AZW4 专项的回退候选 `f56d572e7f26-b6fdfb828179`。用 `.keep` 固定 `268fcb4687c4-0d708400993a`，供继续复现已记录的日文竖排无障碍问题。

<a id="android-shelf-batch-current"></a>

### LIB-02 Android 手机与平板书库原生批量操作（2026-12-10）

Android 14 Pixel Tablet 的旧发布 APK `e0147de974d991e3a3e7ad731e86c79c0a6b03ec0aacaa4cba400b8515ee4fe5` 从实际书库进入「显示」，专项找不到「选择书籍」。新构建在同一菜单启用选择。封面和列表共用已选书籍，书库内可批量收藏或取消收藏、加入已有书架、带所选书籍新建书架，以及从当前自定义书架移出。系统返回先退出选择，恢复单书操作。

Release APK `0ef11b2de9a6010a953c98821a201eb067cf5f51cd1c75e9056afc3f1a6cd1c7` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器各通过原生专项，合计 **2／2**。两端分别对四本 TXT 样书执行网格与列表多选、已有书架、批量收藏增删、新建时重名提示及修正、移出当前书架。重新打开主界面并用新的数据库连接逐一核对书籍 ID、书架成员和未选书的收藏。两端仪器结果码均为 −1，整轮退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-batch-actions-only`。临时构建、样书、签名和隔离模拟器均随运行清理。

未签名包位于 `release/android/0ef11b2de9a6-d524dbbc1a28/`。APK 和专项通过的构建逐字节一致，AAB SHA-256 为 `d524dbbc1a286416063cb2b419e52e1075b357b293bd30d35321196b76d042ca`。Release lint、SHA-256 清单、AAB 压缩校验及 APK 16 KB ZIP 对齐均通过。

系列表头修订版 AAB `9d5a11e389d70496cdd5e07094026fdec9d75135278a417210850587c94b2f38` 另用 bundletool 1.17.2 安装到 Android 15 Pixel 6 ARM64 隔离模拟器，设备确认为真实 16,384 字节内存页。基础、ARM64 和 xxhdpi 三个分包的 16 KB ZIP 对齐与设备端 SHA-256 均校验通过。随后六语种流程中的 ADB 页码输入命令等待超过 30 秒，本轮完成分包安装校验，未完成冷启动样书验收。隔离 SDK、镜像、临时签名和设备已清理。

批量书库修订版 AAB 中的 8 份本机动态库与上述分包实测候选逐字节相同。ARM64 和 x86_64 的 4 份本机库的 ELF 加载段均至少按 16 KB 对齐。

Android 14 Pixel Tablet 隔离模拟器另安装批量书库修订版 APK `0ef11b2de9a6010a953c98821a201eb067cf5f51cd1c75e9056afc3f1a6cd1c7` 的临时签名版本。六种语言的 TXT／EPUB 从系统「文件」逐本导入，核对开篇后跳到末页，结束进程并删除导入原件，再从书库核对新进程、原末页和末段。**12／12**，命令退出码为 0。繁体 Big5 TXT 恢复第 13–14／14 页，日文竖排 EPUB 恢复第 10／10 页，阿拉伯文 RTL TXT 和 EPUB 恢复第 13–14／14 页与第 9–10／10 页，均读回对应末句。可用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --cold-only --apk <该 APK>` 复跑。样书、签名和隔离设备均已清理。

本轮通用清理回收约 201 MiB 的过期候选。保留批量书库候选、用于回退的系列表头修订版 `e0147de974d9-9d5a11e389d7` 以及已固定的日文竖排复现包。

<a id="apple-reading-directory"></a>

### RD-02／RD-03 iPhone 与 iPad 阅读目录滚动恢复（2026-12-10）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 iOS／iPadOS 18.1 隔离模拟器使用同一份 52 章 TXT 样书。样书 SHA-256 为 `de04ac9285ab3b61844a2024ab8df526f7934b3e664e261c2357e9ff4b07514c`。改动前的 Release `db1423ca9059f1c5f27706f822a3a949ea972f3a3be4d5cfa01ded20a908f986` 两端均实际进入第 32 章并读到对应正文，重开目录后该章均不在可点击范围内。

修订版以原生 SwiftUI 滚动容器恢复当前章节或最近浏览的目录条目。目录滑动和正文位置分别记录，目录内另有系统选中状态。Release `efbfb6c991b82c008f8f8ecc6693cafd838182273aebee3d5bf6e494c692d930` 在两端均通过当前章可见、手动浏览、关闭重开、正文位置和返回原位检查，**2／2**。iPhone 临时目录恢复手动浏览过的第 48 章。iPad 经横屏到竖屏切换恢复第 47 章。两端在目录浏览期间均保持第 32 章正文，返回原位后读回第 1 章。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --directory-scroll-only`。

iPad 用等待实际窗口尺寸和工具出现的用例单独复跑，Release 可执行文件 `d4c834d1253bbcd4dcbb90b189bae411a7d0a2bd8b97199f0e0da7aa9460f40a`，相同旋转与目录操作以 0 退出。临时构建、样书和隔离模拟器均已清理。

用 `native/ios/build-ios.sh` 重建 0.1.0（1）。主应用、分享扩展均为 arm64，最低 iOS 18.0。未签名 IPA SHA-256 为 `58d95ab1ef4018e7d410fa994b5f573d376e185067850de3c18fc5132db0a3f8`，应用 ZIP 为 `e68e3d3438bde8e2f07fb00f57dd8720335717761fb7ab73f470f6c358f6e808`。两份归档通过压缩完整性检查，18 个文件逐项一致，并核对 10 种文档类型与三套本地化。

<a id="apple-document-drop-candidate"></a>

### LIB-01 iPhone 与 iPad 书库原生文档拖放（2026-12-10）

旧版书库拖放接收列表未覆盖所有应用注册的文档类型。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 iOS／iPadOS 18.1 原生 XCTest 都复现了仅声明 DOCX、ODT 或 FB2 类型的提供项未被书库接受。修订版从主应用的文档声明读取拖放类型，交给原有复制、去重和入库流程。

两端同一组原生测试各通过 4 项，合计 **8／8**。相应测试从仅声明文档类型的系统项目提供器导入 DOCX、ODT、FB2、CBZ 和 AZW4，重新打开书库后逐字节核对原件，并检查 PNG 和阅读数据 JSON 的拖放类型协商。

另外，在临时 Release 测试构建中，从同窗口的原生测试拖动源真实拖入书库。旧版 iPhone 先成功拖入 PDF，随后同一操作未能导入 ODT。修订版 iPhone 和 iPad 均成功拖入 PDF 和 ODT，入库原件哈希一致，合计 **2／2**，命令退出码为 0。对应模拟器可执行文件 SHA-256 为 `c4a7289cdcb7d0d450f62b5de24d4909be2c64692072fdfa6b76782c8c5e91ed`。旧版 iPad 的手势对照在模拟器启动时失败，两端的旧版文档协商结果见原生 XCTest。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --shelf-drop-only`。临时拖动源、样书、构建和隔离模拟器均已清理。

用 `native/ios/build-ios.sh` 生成 0.1.0（1）设备候选。主应用和分享扩展为 arm64，最低 iOS 18.0。未签名 IPA SHA-256 为 `28428ca37f2888bf760fbab407f8160866ba7163205af871f8808a0de85b5582`，应用 ZIP 为 `cf73d1d76cf31df6ac3387d2394286d5b495f430426fdd6b5b3bfa5ca35e4f8d`。两份归档各有 18 个对应文件，压缩校验通过，覆盖 10 种文档类型和三套本地化。

<a id="android-opds-focus-candidate"></a>

### SRC-01 Android OPDS 目录返回时恢复入口焦点（2026-12-10）

旧 Release APK `0ef11b2de9a6010a953c98821a201eb067cf5f51cd1c75e9056afc3f1a6cd1c7` 在 Android 14 Pixel Tablet 上从实际 HTTP OPDS 目录进入子目录。请求均返回 200，工具栏返回后父目录显示，原来触发跳转的按钮失去键盘焦点。

修订版保存实际触发跳转的控件标识，并沿用已有的滚动位置恢复。目录入口的无障碍名称增加当前书目上下文。Android 15 Pixel 6 和 Android 14 Pixel Tablet 使用同一 Release APK `b1a88195b604d632e99fbfb94ffb659765d55a72bf7c7f7e08b25966b5e137c3`，从具有重复标题和相同按钮文字的实际目录使用原生键盘打开子目录，核对工具栏返回和系统返回都聚焦原入口，并从恢复的焦点再次打开同一子目录。

两端还通过下一页和订阅入口的返回焦点。重复入口及下一页控件在手机均恢复到 y=2043 px，在平板均为 y=1384 px。订阅入口分别回到 y=357 和 272 px。每端实际 HTTP 依次请求 `/catalog`、两次 `/child/17` 及 `/next`，全为 200。两端仪器结果码均为 −1，整轮退出码为 0。本段验证键盘输入焦点。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --catalog-return-focus-only`。临时 HTTP 样本、签名和隔离模拟器已清理。

用 `python3 -B native/android/check.py --package-release` 生成 `release/android/b1a88195b604-ef7c059e3674/`。APK 与手机和平板专项测试的构建逐字节一致。AAB SHA-256 为 `ef7c059e3674f150a6e1bc3759f3777e0ac81edfff716af2e30e72ff567192bd`。Release lint、两包 SHA-256 清单、AAB 压缩完整性及 APK 16 KB ZIP 对齐均通过。

Android 15 Pixel 6 Google APIs 隔离模拟器另外安装同一发布 APK 的测试签名版本，实际绑定 TalkBack `15.0.0.639625893` 并开启触摸探索。通过原生无障碍动作聚焦并激活第 18 个同名目录入口。工具栏返回和系统返回均自动恢复同一按钮的原生无障碍焦点，连续三次观察均为 y=1189 px。系统焦点查询和原生控件状态相符，实际请求 `/catalog` 与两次 `/child/17` 均为 200，命令退出码为 0。本轮验证焦点与激活，语音播报仍待验证。临时测试与隔离模拟器已清理。

通用清理回收约 201 MiB 的过期 Android 候选，保留当前候选、回退候选 `0ef11b2de9a6-d524dbbc1a28` 和已固定的日文竖排复现包。

<a id="apple-opds-parent-return"></a>

### SRC-01 iPhone 与 iPad 的 OPDS 父目录恢复（2026-12-11）

在真实本地 HTTP OPDS 目录的同一条目中提供多条入口。iPhone 16 Pro 的 iOS 18.1 旧 Release `07ff006a…` 能在冷启动恢复第 31 卷子目录。点返回后父目录显示靠前条目，第 31 卷入口不在可见区。修订版保存实际入口标识，冷启动后从子目录返回时直接定位该行。普通返回保留父目录已滚到的位置。

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 模拟器均通过实际滚动与点按。普通返回前后第 31 卷入口中心分别保持 y=600.00 pt 和 y=1100.50 pt。冷启动返回时两端分别位于 y=584.67 pt 和 y=751.00 pt，无需再次滚动即可点开同一子目录。两端的 `/catalog`、四次 `/child/31` 和 `/next` 均收到 HTTP 200，返回「下一页」入口和原订阅也通过。两端 Release 可执行文件 SHA-256 均为 `80ca6402ba902e59065a9730c82ec11ffe0437eef7c7768d7a99d2ad0e4da40d`，整轮退出码为 0。触控模拟器的原生焦点探针未取得键盘焦点，外接键盘与 VoiceOver 待实测。复跑用 `python3 -B native/tests/verify_apple_catalog_return.py`。临时工程、目录样本、报告及隔离模拟器均已清理。

从 `271f51c3` 的源码快照用 `native/ios/build-ios.sh` 发布设备候选，包含选区查找和 OPDS 修复。未签名 IPA SHA-256 为 `24a4ba2deb61f715679ba4e5030cb3316eda1d9b3c1c8944d29433239080a3a4`，应用 ZIP 为 `16fa62eacb0593eaf65c774f6dbf497b49a7ef9ba3bfaf05039313c279232d41`。两份归档通过完整性校验，18 个应用文件逐字节一致。主应用和分享扩展均为 arm64、最低 iOS 18.0，10 种文档类型和三套本地化通过检查。

<a id="android-opds-focus-cold"></a>

### FMT-01／FMT-02 Android OPDS 修订版 APK 的系统文件导入和冷启动（2026-12-10）

Android 15 Pixel 6 Google APIs ARM64 隔离模拟器，运行时页大小为 4,096 字节。安装 `b1a88195b604d632e99fbfb94ffb659765d55a72bf7c7f7e08b25966b5e137c3` 的本地测试签名副本。从系统「文件」逐本导入，核对开篇并跳到末段。强制停止进程、删除 Downloads 中的原件后，从书库开启新进程，逐本恢复到相同末页和末句，**12／12**。

| 六语种样书 | TXT 冷重开末页 | EPUB 冷重开末页 |
| --- | --- | --- |
| 繁体中文，TXT 为 Big5 | 14／14 | 11／11 |
| 日文，EPUB 为右起竖排 | 14／14 | 14／14 |
| 阿拉伯文 RTL | 17／17 | 14／14 |
| 简体中文 | 14／14 | 11／11 |
| 英语 | 17／17 | 14／14 |
| 韩语 | 14／14 | 11／11 |

本轮在临时样书列表将 Big5、日文、阿拉伯文排在前面，六语种均执行同一验收流程。系统界面树偶发空根节点，经入口已有重试恢复。`python3 -B native/tests/verify_android_multilingual.py --device phone --cold-only --apk <未签名 APK>` 以 0 退出，签名、样书和隔离模拟器已清理。

<a id="android-opds-focus-aab16k"></a>

### FMT-01／FMT-02 Android OPDS 修订版 AAB 的 16 KB 阅读验收（2026-12-10）

用 bundletool 1.17.2 安装当前 AAB `ef7c059e3674f150a6e1bc3759f3777e0ac81edfff716af2e30e72ff567192bd` 的测试签名分包。Android 15 Pixel 6 ARM64 隔离模拟器确认运行时内存页为 16,384 字节，基础、ARM64 和 xxhdpi 分包各通过 16 KB ZIP 对齐，设备端 SHA-256 与主机文件匹配。

原生阅读仪器通过六种语言的 TXT／EPUB **12／12**，逐本核对开篇、翻页、重新打开、末段和返回原文。繁体 Big5 TXT 手动切至 GB18030 后切回 Big5，仍恢复原文偏移 1712。日文 EPUB 核对右起竖排、注音、页缘与系统键翻页，以及旋转后的原文搜索和返回。阿拉伯文样书核对 RTL 混排、数字页码和搜索原位，EPUB 另通过真实注入的 RTL 滑动。短篇 Big5、GB18030、Big5-HKSCS、EUC-KR 和 Windows-1256 专项均通过。仪器结果码为 −1，进程退出码为 0。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle <AAB> --bundletool <bundletool 1.17.2>`。本轮在一次性测试副本将模拟器引导等待放宽至 360 秒，保留启动完成检查。测试签名、分包、样书、SDK 镜像和隔离设备均随运行清理。

<a id="apple-26-4-reading-current"></a>

### FMT-01／FMT-02 Apple 原生 Release 的 26.4 六语种复验（2026-12-10）

从源码 `0e604077` 的独立副本构建 Release。iPhone 16 Pro 的 iOS 26.4（23E244）隔离模拟器经文件 URL 导入六语种 TXT／EPUB，逐本核对 SHA-256。首个阿拉伯文 EPUB 的模拟器文件交接中断两次，重试后全部导入。实际安装可执行文件 SHA-256 为 `e12cf810c90e063955781391e28101457b9fb9b8c5c313ace951225ad5d03e4b`。

iPhone 原生 XCUITest 逐本核对开篇、章节跳转、末段和结束进程后的续读，**12／12**。繁体 Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复第 16／16 页及原书第 23 页，阿拉伯文 TXT 与 EPUB 恢复第 20／20 页和第 16／16 页。英文 TXT 与 EPUB 另验证原生选字、高亮、重开、删除和再次重开，**2／2**。书库在标准及最大辅助字号各验证三套外观，**6／6**。

iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器使用同一 Release 可执行文件，也从系统文件入口导入十二份并逐本核对 SHA-256。原生双页阅读 **12／12**，逐本核对开篇第 1–2 页、章节跳转、末段和结束进程后恢复原文。繁体 Big5 TXT、阿拉伯文 TXT 均恢复第 9–10／10 页，日文竖排 EPUB、阿拉伯文 RTL EPUB 均恢复第 7–8／8 页，前者同时读回原书第 23 页。日语界面通过 TXT 与 EPUB 实际触屏选字、高亮、重开、删除和再次重开，**2／2**。标准及最大辅助字号的三套书库外观 **6／6**。

两端多语言阅读共 **24／24**。`python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 以 0 退出，两台隔离模拟器、样书、构建与报告均已清理。此轮基于上述独立源码，之后的原生文档拖放专项见[实测记录](#apple-document-drop-candidate)。

<a id="desktop-multilingual-footnote-regression"></a>

### FMT-01／FMT-02 脚注解析改动后的桌面多语言回归（2026-12-11）

macOS 26.4.1 在本机用含新版共享 EPUB 脚注解析的 arm64 Release 实测。可执行文件 SHA-256 为 `45d73a22a1844d4b64b93ad072e045b8868a37f62c048964f2a00de17dfee555`，共享解析文件的 Git blob 为 `52585e81f026310a2124d68dd65977f7449c501c`。六语种十二份 TXT／EPUB 经桌面原生窗口打开，核对开篇、下一页、上一页返回开篇、第二章、末段和进程重开恢复，**12／12**。繁体 Big5 TXT 恢复第 13／13 页，日文竖排 EPUB 恢复第二章第 7／7 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 13／13 和第 8／8 页。`native/macos/Tests/Window/reader_window.py --case multilingual` 以 0 退出，隔离构建、书库和样书随运行清理。

Windows 阅读器、打包入口和同一组六语种样书及桌面测试入口与 `7a085edd` 相同。该提交的 Windows 运行器原生桌面多语言步骤和失败后清理步骤均通过，沿用其 **12／12** 验收结果。 [Windows 原生桌面验收](https://github.com/matthewdailytools/seareader/actions/runs/48625451820/job/149434806259)

<a id="android-talkback-system-split-baseline"></a>

### SYS-01／FMT-02 Android 系统分屏的 TalkBack 焦点基线（2026-12-11）

在 Android 15 Pixel Tablet 的 Google APIs 隔离模拟器上安装 Release APK `5543b898a514386ce7a70cf7ac20444c31dccf70a8d263cd3e90941fd503d765` 的测试签名副本。系统 TalkBack `15.0.0.639625893` 保持绑定和触摸探索，独立仪器以 `FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES` 查询真实 Chromium 正文节点。通过 WMShell 把系统「设置」与 SeaReader 配对。两个 Activity 的任务记录都进入 `multi-window`，阅读窗从 2560 × 1600 px 变为 1270 × 1600 px，再恢复全宽。进入和退出分屏均重建阅读 Activity。

三段都保持日文竖排 EPUB 第二章、原书第 23 页、原文偏移 0。设备页码随重排从 5–6／8 变为 6／10，再恢复到 5–6／8。全宽时聚焦原句「第二章の最初の行。」。进入分屏后即使 SeaReader 仍持有系统输入焦点，也没有自动恢复该正文焦点。一轮系统树含该句，可手动从 `[1026,194][1198,1202]` 重新聚焦。另一轮页面已有 490 个 DOM 正文字符，实际 Chromium 无障碍子树连续超过 5 秒没有正文文字节点。退出分屏后原句可重新聚焦，自动焦点有时落在工具栏返回按钮。此轮验证节点和焦点，语音播报待验收。

复验时用 `adb shell dumpsys activity activities` 查找两项任务，在 Android 15 模拟器以 `adb shell dumpsys activity service SystemUIService WMShell splitscreen moveToSideStage <设置任务 ID> 1` 进入分屏，用同一服务的 `splitscreen exitSplitScreen <阅读器任务 ID>` 恢复全宽。通过任务模式、两个窗口的实际边界和 TalkBack 服务状态确认系统分屏已生效。

<a id="android-talkback-system-split-focus"></a>

### SYS-01／FMT-02 Android 阅读窗重建后恢复竖排正文焦点（2026-12-11）

阅读窗宽度变化导致 Activity 重建时，Android 14 及以上可保存当前 TalkBack 正文节点对应的书目及原文位置。新窗口仍持有输入焦点时，恢复同一段可见正文。若该页已经画出且实际 Chromium 正文子树持续为空，仅重载负责原文的当前阅读页一次。读者已操作、新窗口失焦或原文位置变化时停止尝试。

Android 15 Pixel Tablet Google APIs 隔离模拟器用含焦点修订的 Release APK `65ba7b4d10058643e4cc2037e9cb89906a061a45fa52c5e9f8ec8f8f8da52509` 复测。TalkBack `15.0.0.639625893` 持续绑定。目录停靠和关闭目录分别完成一次 2560 → 1270 → 2560 px 系统分屏往返，分屏和恢复全宽后均自动聚焦同一句「第二章の最初の行。」，合计 **4／4**。两次分屏均看到 DOM 的同一段范围 1889–2322 含 490 字，但原生无障碍树未提供正文。实际导航类型从 `navigate` 变为 `reload`，重载后该页重新提供 33 个真实 Chromium 文字节点。原书第 23 页和原文偏移 0 保持一致。另一次分屏由系统「设置」持有输入焦点，三次检查均观察到 SeaReader 未抢焦点。此轮仍需在实体设备核对语音播报。

<a id="apple-authored-epub-footnote-style"></a>

### FMT-02c iPhone 与 iPad EPUB 脚注保留原书样式（2026-12-11）

iOS 原生脚注面板保留脚注正文的粗体、斜体、嵌套粗斜体、下划线和删除线。正文沿用系统辅助字号和文字选择，复制按钮写入原有纯文本。标准流式正文、日文竖排和固定版链接共用原生脚注面板。共享样书把带样式的脚注及另一条无关脚注放在阅读顺序之外，使用独立固定版样书覆盖实际固定版渲染入口。

iPhone 16 Pro 的 iOS 18.1 隔离模拟器使用同一套样书对照旧版和修订版。两版均通过横排、竖排、固定版的实际链接激活、脚注纯文本复制和关闭后原位返回。旧版截图的五个样式标记全部显示为常规正文。修订版 **3／3** 显示预期样式，三张面板裁图字节一致，另核对未混入另一条脚注。旧版 Debug 代码镜像 SHA-256 为 `39e50e49fa233eb305fe73c76a65ccd795bbc63bf5facad8d91967dc0c110d19`，修订版为 `f0e49e1605d3dd87dbc3e6853c691ce7cf41ea7295af0abc7dfc6134d150cc59`。

iPad Pro 11 英寸 M4 在 iPadOS 18.1 的最大辅助字号下用同一修订镜像完成 **3／3**。两台模拟器的测试均预置并核对 EPUB 原始字节，再从原生书库打开并实际触发链接。iPhone 的修订裁图 SHA-256 为 `84896bbc4fb7cc1aa53ed94f8dc3846660e7e8c15cea02c5be655b445e5f11fd`，iPad 为 `409df60ffdb7015dc0d0f060d8252ff687af517c2aa774e0949e7a554b58a03a`。三项原生模型 XCTest 通过，覆盖书外脚注与普通片段链接、原文样式范围及复制字节、组合字符内部的样式边界。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --rich-footnote-only`，可加 `--maximum-text-size`。26.4 专项模拟器冷启动停在 Core Location 数据迁移，未完成该轮复验。临时构建、样书、设备及裁图均已清理。

iPhone 与 iPad 通用的 arm64 未签名 Release 重新打包。IPA SHA-256 为 `70d1f8d9de9afa0a402e2a06270a880288bc908bceab88e55f1daf7dd590eb89`，应用 ZIP 为 `9a8fa1c5ea19e28c149889f75d9b0cd0a79d2ca8ed0df26cecfb8566b1ca56ea`。两份归档完整并比对了 18 个应用文件，主应用和分享扩展的最低版本均为 iOS 18.0。正式签名实机验收待完成。

<a id="android-authored-epub-footnote-style"></a>

### FMT-02c Android 原生面板保留 EPUB 脚注样式（2026-12-11）

旧 Release APK `5543b898a514…` 在 Android 15 Pixel 6 的横排 EPUB 实际激活脚注链接。原生面板可以选字、复制原文并关闭，粗体标记 `StrongHarbor` 显示为普通正文。修订在 XML 解析时保留原书粗体、斜体、下划线和删除线的文字范围，原生可选文字面板应用这些样式。复制按钮仍写入纯文本，保留原有换行。

Release APK `ee5ade61d3e14c728448fdd77578d4d66ec455ff062c289420aec8aac49316fb` 在同型号 Android 15 隔离模拟器上通过横排脚注的粗体、斜体、粗斜体组合、下划线及删除线检查。剪贴板为逐字节相同的纯文本。点关闭或使用系统返回都停在原阅读位置。

<a id="android-footnotes-talkback-release"></a>

### Android EPUB 脚注与分屏焦点合并候选包（2026-12-11）

用 `python3 -B native/android/check.py --package-release` 构建合并两项修订的 Release。APK SHA-256 为 `7f5b35f2d44238efaaee8a55caafeca4fd99aafcd654628e474cb3f2a10e540f`，AAB 为 `497a023eec7d1e85c81d4d1655cdc6684d56b4110fca3cb1d052c6556a6c52df`。发布前补齐正文节点查询的显式 API 34 判断，保留最低 API 26。Release lint、清单哈希、两个归档完整性及 APK 16 KB ZIP 对齐均通过。初次 lint 失败的暂存目录已经清理。

独立清理保留本候选及已验证回退候选 `5543b898a514-7a9866a77e8e`，移除已被替代且未固定的 `52758433e171-bfc30a60d0fc`，约 202 MiB。复查已无可清理的过期暂存目录或 Android 候选。

Android 15 Pixel 6 和 Android 14 Pixel Tablet 安装 `7f5b35f2d442…` APK 的测试签名副本。两端的横排原生链接及竖排、固定版页面的实际触摸链接各通过 **3／3**。在原生文本面板核对五种样式和原有纯文本复制。横排通过关闭与系统返回，竖排关闭后链接位置一致，固定版关闭后原书页、倍率和视口位置一致。普通书内链接仍能跳到精确段落并返回原位。用 `python3 -B native/tests/verify_android_multilingual.py --epub-footnote-styles-only --apk <未签名 APK>` 复跑。

Android 15 Pixel 6 随后用同一安装包通过六语种 TXT／EPUB **12／12**。五项旧编码检查通过，繁体 Big5 TXT 换码往返保持原文偏移 1712。日文竖排核对注音和直排数字，阿拉伯文核对 RTL 混排及阿拉伯、波斯数字跳页。两种语言均通过旋转后的查找及返回原位。

Android 14 Pixel Tablet 用同一安装包通过六语种 TXT／EPUB **12／12**，同样核对 Big5、GB18030、Big5-HKSCS、EUC-KR、Windows-1256、日文竖排，以及旋转后查找和阿拉伯文 RTL。平板独有的固定版 RTL 跨页检查也通过，含封面、物理页槽、单页居中、缩略图跳转和旋转后保留原页。整轮测试退出码为 0，测试签名、样书、构建及两台隔离模拟器均已清理。

同一个 `7f5b35f2d442…` APK 在 Android 15 Pixel Tablet 上复验实际系统分屏。目录停靠和关闭目录的两个往返均通过 **4／4** 次焦点恢复。TalkBack 保持绑定，宽度 2560 → 1270 → 2560 px，原书第 23 页及原文偏移 0 保持。另一次停靠分屏触发自动重载并恢复正文焦点，回到全宽的首个早期采样仍在重载。随后独立完整复测通过。首次从书库开书仍可能在正文画出后没有真实 Chromium 文字节点。本轮一次冷开预检手动刷新才能建立初始正文焦点。分屏往返期间没有手动聚焦，冷开异常单独跟踪。

<a id="apple-18-1-multilingual-after-footnotes"></a>

### FMT-01／FMT-02 Apple 18.1 Release 多语言复验（2026-12-11）

iPhone 16 Pro 的 iOS 18.1 隔离模拟器从系统文件入口逐本导入六语种 TXT／EPUB，十二份入库原件均匹配 SHA-256。安装的 Release 可执行文件 SHA-256 为 `cf8ccc7b0d9b8e254d1aba871c235b56ed154d81b9735305ff6ed5d11e8b979c`。开篇、第二章、末段、结束进程后恢复同末页和原文均通过，**12／12**。繁体 Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复第 16／16 页并读回原书第 23 页，阿拉伯文 RTL TXT、EPUB 分别恢复第 20／20 和第 16／16 页。

iPad Pro 11 英寸 M4 的 iPadOS 18.1 隔离模拟器使用同一 Release，经系统文件入口导入十二份并逐本核对 SHA-256。阿拉伯文 EPUB 的系统文件交接首次中断，自动重试后成功。原生双页阅读 **12／12**。繁体 Big5 TXT 和阿拉伯文 RTL TXT 恢复第 9–10／10 页，日文竖排 EPUB 和阿拉伯文 RTL EPUB 恢复第 7–8／8 页。日文 EPUB 同时读回原书第 23 页。两端合计通过 **24／24** 次开篇、章节跳转、末段和冷启动续读检查。

iPhone 英文界面和 iPad 日文界面分别通过 TXT、EPUB 的实际选字、高亮保存、重开确认、删除后重开，合计 **4／4**。`python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 以 0 退出，单次构建、样书、报告和隔离模拟器均随退出清理。

<a id="android-talkback-cold-vertical-tree"></a>

### SYS-01／FMT-02 Android 竖排 EPUB 首次开书时恢复正文读屏节点（2026-12-11）

`7f5b35f2d442…` 在新启动的 Android 15 Pixel Tablet 首次从书库打开原书第 23 页。目录停靠时右页显示 409 个 DOM 正文字符，连续采样没有读到真实 Chromium 正文节点，相邻左页有 29 个。两个清除应用数据后的对照轮次正常或自行恢复，故障呈间歇性。

修订在 TalkBack 的触摸探索开启时检查已绘制并可见的测量页。如果同一页持续没有真实正文节点，且该页没有读屏焦点，只刷新当前绑定一次。系统已选中的控件继续持有焦点。这项检查与分屏焦点恢复共享重载标记。

候选 Release APK `8ce7615d775d4f3f51c70d4ddcd7ec6462b70b13a8e9af04f1f991d936669040` 在新启动的 Android 15 Pixel Tablet 上实测两次首开。两次都是左页范围 2250–2634 已显示 434 个 DOM 正文字符，真实正文节点为 0。自动刷新后两次均恢复到 29 个真实节点，保留同一范围。相邻右页持续有 28 个节点且无需重载。焦点保持在系统已选中的返回按钮，测试在首次开书阶段没有刷新页面或主动聚焦。另一次清除应用数据后的回归通过真实分屏和恢复全宽的焦点检查。旧版本右页缺失和修订版左页恢复均由独立系统树观察。

通过正式本地发布入口重建并比对 APK，与上述实测版本逐字节一致。AAB SHA-256 为 `5e1337776f441b5dabbd4cac742cbf0751366fd47665de6f403fb4469a3b6658`。Release lint、清单哈希、两个归档完整性、APK 16 KB ZIP 对齐和最低 API 26／目标 API 35 均通过。独立清理保留上一份已通过脚注、六语种和分屏验收的 `7f5b35f2d442-497a023eec7d` 供回退，移除再前一份无固定标记的旧候选，约 213 MiB。

从发布目录安装同一 `8ce7615d775d…` APK 的本地测试签名副本，在新启动的 Android 15 Pixel Tablet 上完成两轮复验，分别覆盖目录停靠和关闭目录。首次开书直接提供正文读屏节点。随后从全宽实际进入 1270 px 系统分屏并恢复到 2560 px，两轮的两个重排阶段均自动恢复同一日文原句的 TalkBack 焦点，保留原书第 23 页、内部页序 2 及原文偏移 0。首次开书和重排阶段均未由测试重载或主动聚焦正文。初次两次额外尝试遇到模拟器 System UI 无响应，均在打开样书前退出。复验后运行数据及临时产物已清理。

同一发布 APK 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 各通过三种脚注入口、纯文本复制、原位关闭以及普通章节链接返回历史。两端再各通过六语种 TXT／EPUB **12／12**。繁体 Big5 TXT 换码往返保留偏移 1712，短篇 Big5／GB18030 和手动 Big5-HKSCS、EUC-KR、Windows-1256 均通过。日文竖排及阿拉伯文 RTL 的排版、旋转查找和返回通过，平板另通过固定版 RTL 跨页。首次手机旧脚注节点定位一度超时，重建隔离模拟器后完整复跑通过。整轮退出码为 0，测试签名、样书及模拟器随运行清理。

<a id="apple-rich-footnote-26-4"></a>

### FMT-02c iOS／iPadOS 26.4 的 EPUB 脚注复验（2026-12-11）

从 `b61b733a` 构建 iOS 模拟器 Release，安装的可执行文件 SHA-256 为 `10452e27c8d8b7611de9cafb51b3b5405b3c50da4f458a2dcdcf9de8cf28688b`。iPhone 16 Pro 26.4 隔离模拟器核对两份 EPUB 样书的入库字节，从实际横排、日文竖排和固定版链接打开原生脚注。三次均读回预期正文，剪贴板纯文本与预期 UTF-8 字节一致，关闭后页位及返回状态保持，**3／3**。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --rich-footnote-only`。

iPadOS 26.4 在 iPad（A16）隔离模拟器使用 `b61b733a` 的另一份 Release 构建，可执行文件 SHA-256 为 `16fe65b14f0e3789deaaeaa2979089a24125c28a9ad057bbdde2310448b73440`。两份样书哈希一致，实际打开横排、日文竖排和固定版脚注后，剪贴板原文逐字节匹配，关闭保持原位及返回状态，**3／3**。iPad Pro 11 英寸 M4 首轮停在 XCTest 启动，独立复跑停在 Core Location 数据迁移。切换 iPad（A16）执行同一验收，并在该轮隔离副本关闭 XCTest 附加诊断，退出码为 0。所有本轮独立设备、样书、截图和构建已随退出清理。

<a id="android-folio-cold-aab16k-dec11"></a>

### FMT-01／FMT-02 Android 首开读屏修订版 AAB 的 16 KB 冷重开（2026-12-11）

用 bundletool 1.17.2 将发布 AAB `5e1337776f441b5dabbd4cac742cbf0751366fd47665de6f403fb4469a3b6658` 拆分并用本地一次性证书签名。Android 15 Pixel 6 ARM64 的 Google APIs 16 KB 镜像第 5 版报告 `getconf PAGE_SIZE` 为 16384。三个实际分包均通过 `zipalign -c -P 16 4`，并逐个核对设备端与本地分包 SHA-256。基础 `206ded7c…`、ARM64 `93a28870…`、xxhdpi `8f69e089…` 全部一致。

从系统「文件」逐本导入同一组六语种 TXT／EPUB，验证开篇、末段、删除导入原件及结束进程后恢复同一末页和末句，**12／12**。繁体 Big5 TXT 恢复第 15／15 页，日文竖排 EPUB 第 14／14 页，阿拉伯文 RTL TXT 与 EPUB 分别第 18／18 和第 14／14 页。几次系统无障碍空根节点均由脚本原有重试恢复。复跑使用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前未签名 AAB> --bundletool <可执行文件>`。独立系统镜像、测试证书、分包、原件和模拟器数据已清理。

<a id="apple-cancel-download-index-write-failure"></a>

### SRC-02 iPhone／iPad 下载取消遇到队列写入失败（2026-12-11）

旧 Release 在 iPhone 16 Pro 18.1 的真实暂停 HTTP 下载中复现异常。服务端已发送 131072 字节，取消时写入队列失败，旧版仍停止传输并删掉前缀。恢复写入后无法保存同一请求，重新打开队列时旧任务显示失败。

修订在保存取消请求成功后才停止传输。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 Release 原生书源 XCTest 各通过 **22／22**，零失败、零跳过。两端用同一真实 HTTP 测试核对写入受阻时任务仍在运行、已下载 131072 字节逐字节保留且尚不可预览。恢复队列写入后再次取消，先读回同一任务的取消记录，再核对暂存清除，重新加载同一队列仍为已取消。测试安装的 Release 可执行文件 SHA-256 为 `4191353bd18d885ed236510f1640eebf95dda51813efb5d66986b3fb6e01a6d8`。手机首次自动化启动未进入测试，用同一构建在已完成启动的独立设备上复跑通过。测试书源、构建、样书、模拟器和对应日志已清理。

<a id="android-inline-horizontal-text-note"></a>

### RD-04 Android 从 TXT 和横排 EPUB 原文打开已保存笔记（2026-12-11）

旧发布 APK `8ce7615d775d…` 在 Android 15 Pixel 6 隔离模拟器保存 TXT 选区笔记后，实际点按原字形未打开笔记详情。修订为原生文字块提供按原文范围命中笔记的动作。无高亮笔记用三个小点标示，保留存储及交换中的无高亮值。普通点按与文字块的具名无障碍操作共用同一编辑流程。作者链接与笔记重叠时保留作者链接的点按入口。

Release APK `65ee5be75959cc00bd5590749d6b656861ed0e2653139c238a975ee220906225` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 上通过 TXT 与横排 EPUB 的正文点按、原生编辑、具名无障碍动作及原文范围与导出核对。两端均从实际画面读到无高亮笔记的原文小点。无障碍验证使用系统节点接口和动作派发。此处记录前台实测，冷启动与连续滚动复验单独记录。

同一 APK 在 Android 14 Pixel Tablet 通过完整的隔离 `--inline-selection-note-only` 复验。TXT 的原文范围 19–37、EPUB 的 39–57 在保存、编辑、冷启动和连续滚动中均能从原文字形打开。两份书的具名无障碍动作及实际小点颜色均核对通过。另验证导入 TXT／EPUB 无高亮笔记、清除和恢复高亮、Windows v1 重新导入，以及跨两段 TXT 笔记从任一原文段打开同一条记录。三组仪器结果码均为 −1。首次截图采样未等到模拟器绘制完成，改为在实际操作并确认画面就绪后采样，复验通过。

Android 15 Pixel 6 随后用同一 APK 完整复验 **2／2**。TXT 与横排 EPUB 的前台、冷启动和连续滚动均通过实际点按。同步通过 Windows v1 无高亮选区导入及导出、本机已有笔记优先、清除及恢复高亮，以及分组 TXT 笔记换码后的原文范围。一次重新启动时系统设置服务崩溃，未到达 EPUB 复验点按。改为等待新正文节点可操作后用同一 APK 复跑，整轮退出码为 0。两台隔离模拟器、构建和样书已清理。

通过 `python3 -B native/android/check.py --package-release` 发布的 APK 与上述手机和平板实测输入逐字节一致。AAB SHA-256 为 `1534d8cba44c5d0c4c7ffa37462f0bbaeeebde1228969a9d27ac4bbac7afd309`。两份归档、校验清单、Release lint、APK 16 KB ZIP 对齐及最低 API 26／目标 API 35 均已核对。清理保留上一份 `8ce7615d775d-5e1337776f44` 供回退，回收一份再前的旧候选约 202 MiB。

<a id="apple-inline-original-text-note"></a>

### RD-04 iPhone 与 iPad 从 TXT 和流式 EPUB 原文打开已保存笔记（2026-12-11）

修订让 TXT 与可重排 EPUB 的已保存选区笔记可从原文字形打开，继续使用原有笔记编辑器及同一个标注 UUID。无高亮笔记在原位置显示细点线，保存和交换值仍为无高亮。作者链接享有点按优先，重叠笔记优先命中较窄范围。点按原文时核对当前页与选区，关闭后保持原阅读位置。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 Release 模拟器均通过 TXT 和横排 EPUB 的选区新增、冷启动后原文点按及关闭后续读。TXT 另从原文编辑薄荷绿笔记，核对 UUID、原文范围和样式保持。iPhone 上同时回归横排、竖排及固定版 EPUB 原有脚注。原生模型 XCTest 核对 UTF-16 范围、无高亮状态、作者链接优先、空白及活动选区保护和较窄范围命中。

竖排最终手势修订以同一 Release 可执行文件 `2f6269d6d6595c38cefb3293a174995fc243b87a1c71ffc130dcdc3928b7f8a7` 在两台 18.1 模拟器实际复测。两端单击原字形均打开同一条已保存笔记，双击保持原页且没有打开编辑器，长按显示原生选字操作，核对笔记原文位置保持。早期测试曾发现 WebKit 的第二次触摸会触发笔记，已通过最终构建的实际双击复验。可用 `python3 -B native/tests/verify_apple_multilingual.py --direct-selection-note-only` 复跑。隔离构建、样书、模拟器和报告已清理。

用 `native/ios/build-ios.sh` 打包以上手势修订及下载取消修复。未签名设备 IPA SHA-256 为 `a43a3ae85264d64d2ba047795cb93c21d3e88f8009010649fecf70dc55e5e48b`，应用 ZIP 为 `368af0c1471ba2f5837bafc18e55420635908436ba51b533ebcece789beb1f86`。18 个文件在两归档内逐字节一致，主程序和分享扩展均为 arm64、最低 iOS 18.0，覆盖两类设备。正式签名及真机验收待完成。

<a id="android-inline-vertical-text-note"></a>

### RD-04 Android 从日文竖排 EPUB 原文打开已保存笔记（2026-12-11）

竖排正文从已保存的原书范围打开原生编辑器。无高亮笔记保留原文细点标记和无高亮交换值。作者链接重叠时，点按作者链接仍可前往原目标并返回原阅读位置，其余笔记原文可以打开编辑器。长按保留系统选字操作。

Release APK SHA-256 为 `aa5532484ebd749c5c55312dff9cec2861f3a5a18996eb523bdf9e0cb47696cd`。Android 15 Pixel 6 和 Android 14 Pixel Tablet 两台模拟器各通过分页、冷启动后分页及应用内连续滚动中的原文点按（6/6）。两端均核对编辑和重开后的原文范围为第一章 UTF-16 `8..<25`，通过作者链接前往第二章并返回，保留真实长按选字，并以 Windows v1 导出保留无高亮状态。开启触摸探索后，两端均通过系统无障碍聚焦及打开动作。独立 TalkBack 朗读和实体触屏待单独验收。作者指定滚动另见[对应专项](#android-inline-authored-scroll-note)。本轮连续滚动验证覆盖 `/vertical-page/` 的连续拼页。使用 `python3 -B native/tests/verify_android_multilingual.py --vertical-inline-note-only` 可复跑，构建、模拟器、样书及报告均已清理。

`python3 -B native/android/check.py --package-release` 发布的 APK 与上述实测输入逐字节一致。AAB SHA-256 为 `5359c74ca72ed2b1a4a7b6e9ec6fa8b29e011a08c4458f07f40090e99b23e870`。校验清单、两份归档完整性、Release lint、APK 16 KB ZIP 对齐及最低 API 26／目标 API 35 全部通过。新 AAB 的八份原生库与已完成 12/12 实际拆分包验收的 AAB 逐字节一致，当前整个 AAB 的拆分安装仍待实测。按发布保留规则保留已校验的横排候选 `65ee5be75959-1534d8cba44c` 供回退，清理已被替代的候选约 202 MiB。复查没有可清理的过期暂存或候选。

<a id="android-inline-authored-scroll-note"></a>

### RD-04 Android 作者指定连续滚动的日文竖排 EPUB（2026-12-11）

Android 15 Pixel 6 隔离模拟器安装同一发布 APK `aa5532484ebd749c5c55312dff9cec2861f3a5a18996eb523bdf9e0cb47696cd`。样书声明 `rendition:flow=scrolled-continuous`。阅读布局使用书籍默认并核对真实 WebView 为 `/vertical-scroll/`、书写方向为 `vertical-rl`、正文容器可横向滚动。暖读及停止进程后重新打开的两轮分别使用进程 `2332`、`3341`。两轮均用触摸打开原文笔记、编辑后重开，并通过重叠的作者链接前往第二章再回到原位置。Windows v1 导出保留第一章 UTF-16 `8..<25` 及无高亮状态。首轮曾遇到返回时的屏幕坐标断言，保留诊断后在完整独立复跑中通过，应用仍为同一 APK。原有分页、应用内连续拼页和触摸探索另用同一 APK 回归通过。

Android 14 Pixel Tablet 后用当前固定版修订 APK `2c9529d8d1c26e8a5147930232a16b0304ef259c75a244e07e492cdc7f336b51` 独立复跑。热读进程 `2170` 和冷启动进程 `2672` 均验证 `/vertical-scroll/`、原文点按编辑、作者链接往返、第一章偏移 `8..<25` 以及 Windows v1 无高亮导出，整个入口以 0 退出。

复跑入口为 `python3 -B native/tests/verify_android_multilingual.py --device both --vertical-authored-scroll-note-only`，可用 `--apk <APK>` 指定候选。两轮临时模拟器、应用签名、构建和样书均已清理。

<a id="apple-inline-authored-scroll-note"></a>

### RD-04 iPhone 与 iPad 作者指定连续滚动的日文竖排 EPUB

iPhone 16 Pro 和 iPad Pro 11 英寸 M4（18.1，22B81）经系统文件入口导入声明 `rendition:flow=scrolled-continuous` 的日文竖排样书。两端的 Release 可执行文件 SHA-256 均为 `e1161f515d5c82f278f9dd034f4379a6c12e0869c708014df79ab948d0c16bcb`，样书 SHA-256 为 `734f060e1440edc35950493578c42c2cfebdd8b0a96dd72aa6322b0eb943263b`。实际排版面板在书籍默认设置下显示「连续滚动」。

用与作者链接重叠的已保存原文笔记测试。两端各通过 **3／3**：触摸原字编辑，从作者链接跳到第二章 UTF-16 偏移 8 后返回原字列，以及结束进程后从原文重新打开笔记。返回时同一字形的中心误差在 2 pt 内。笔记 UUID、第一章 UTF-16 `8..<25`、日文引文、无高亮状态和 EPUB 原件字节均一致。测试预置重叠笔记，本次验收覆盖定位、编辑和返回。

首轮测试已保存编辑，断言因把前导空格算入预期而失败，调整测试后两端通过。iPad 系统文件交接较慢，由现有验收入口重试后成功。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --authored-vertical-note-only`。构建、样书、模拟器及对应日志均已清理。

<a id="android-fixed-epub-copy-find-selection"></a>

### RD-04 Android 固定版 EPUB 带出处复制与书内查找

在 Android 15 ARM64 Pixel 6 模拟器用上一版 APK `264e98c4…` 实际长按独立 SVG 的第二个 `HarborArchive`。系统选字菜单有添加笔记和普通复制，缺少带出处复制与查找。修订版从当前原稿选区读取文字，复制时带上书名、作者和物理页码，查找时把原文交给现有的全书搜索。

Release APK SHA-256 为 `4b652c6f0a070abc736b74322879f1857decb401b51e84594950dd05d813a645`。同一 Android 15 模拟器（4 KB 内存页，WebView 124.0.6367.219）上，固定 XHTML 和独立 SVG 两种样书均核对引用中的书名、作者「李 海」、原书物理第 2 页和选区 `HarborArchive`，普通复制仍只包含选中文字。书内查找实际打开第 1 页的结果，从历史回到原第 2 页。SVG 实际触点依次点按工具条与溢出菜单。XHTML 通过可见的原生无障碍控件执行两项操作，并覆盖冷重开、原文标注、230% 缩放和作者链接。[同页精确命中复验](#android-fixed-epub-exact-search)

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --fixed-svg-selection-note-only` 和 `--fixed-epub-selection-note-only`。Release 编译、Lint 和原生测试通过，临时构建、样书和模拟器已清理。

用 `python3 -B native/android/check.py --package-release` 发布本轮 APK 和 AAB。Release lint、两份归档完整性及 APK 静态 16 KB ZIP 对齐通过。两份包中的八个原生库均与上轮实际 16 KB 验收包逐字节一致。发布暂存目录已清理。[当前候选包和 SHA-256](#真机验收所用的本地候选包)

从当轮 AAB `327ba26628adfc32d62785eb9e4014a2144234a13f6c99f85639d14b8988cf2d` 用 Bundletool 1.17.2 拆分安装。在两台独立 Android 15 ARM64 Pixel 6 模拟器（`AE3A.240806.043`，内存页 4,096 字节）分别复验固定 SVG 和固定 XHTML 的选字、复制出处、搜索往返和原文笔记。XHTML 另在冷启动后核对同一标注。三个仪器阶段均通过，运行前后 AAB 哈希一致。

两轮的基础、arm64-v8a 和 xxhdpi 分包逐个通过 16 KB ZIP 对齐，设备读回 SHA-256 与各轮安装输入一致。独立测试签名使两轮分包哈希不同。临时 Bundletool、测试签名、样书、构建和模拟器均已清理。

<a id="android-fixed-epub-exact-search"></a>

### RD-02 Android 固定版 EPUB 同页精确查找

在旧 APK `4b652c6f…` 上从实际 SVG 选字菜单查找，同页点选第一处命中后只显示原稿页，未绘出该处文字的临时框线。修订版以原稿文本在渲染页面上的实际坐标定位各次命中，包含跨多个行内标签的词。只有索引文字与渲染原文核对一致时才绘框。坐标无法确认时仍可按物理页定位。

Release APK SHA-256 为 `bfea3840099111111986a6d9b4505f80e0c3f751c1266f0c3afe3d1a96bc47f6`。Android 15 Pixel 6（WebView 124.0.6367.219）通过 XHTML 和独立 SVG，Android 8.0（WebView 58.0.3029.125）通过 XHTML。实际点击结果并从原稿画面对照第一处跨标签文字及同页第二处文字的独立框线。两次返回依次恢复第一处的框线并清除。230% 放大后移动视口、重选同一命中可回到该处，返回历史仍只有原先的定位记录。另核对普通复制、引用、作者链接、原有笔记和冷启动。

Android 8 的旧 WebView 在几何尚未就绪时曾返回空值。修订会在绘制回调后读取，空值时在当前原稿页做有限重试。五个仪器测试阶段均通过。复跑用 `--device phone --fixed-svg-selection-note-only`、`--device phone --fixed-epub-selection-note-only` 和 `--device api26 --fixed-epub-selection-note-only`。临时构建、样书、签名和模拟器均已清理。

从 `46e3cbcb` 用 `python3 -B native/android/check.py --package-release` 发布新 APK 和 AAB。两份归档内的八个原生库均与上一轮回退候选以及已在 16 KB 环境实际安装的 `7dc134c6…` AAB 逐字节一致。用 Bundletool 1.17.2 从此轮 AAB 生成分包，在 Android 8.0 ARM64 Pixel 2 模拟器（`OSR1.180418.028.A3`，WebView 58.0.3029.125，实测 4 KB 内存页）安装并通过固定版 XHTML 专项。两处框线与各自原文位置一致，230% 放大后重选能复位，返回逐次恢复，冷启动后保留实际选区笔记。测试退出码为 0，运行前后 AAB 的 SHA-256 一致。

| 已安装并通过 16 KB ZIP 对齐检查的分包 | 设备读回 SHA-256 |
| --- | --- |
| 基础 | `e2cf74cfde4d3eb5f8c409d2d18d378e19931d6be8e57ee09340926d3903329a` |
| arm64-v8a | `2cf252a1604d86372cd1988ab5dbfc13a551eb164e6cb28da46afa3a39db7de6` |
| xxhdpi | `dec13c8a6886ac11f2305cae60b875454593322bbecb2dd00eadb2e88ff55c02` |

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --fixed-epub-selection-note-only --bundle <待测 AAB> --bundletool <可执行文件>`。发布和分包的临时目录均已清理。[候选归档及 SHA-256](#真机验收所用的本地候选包)

<a id="android-fixed-epub-direct-highlight"></a>

### RD-04 Android 固定版 EPUB 原文直接高亮

旧发布 APK `bfea3840…` 在 Android 15 真实长按独立 SVG 页的第二个 `HarborArchive`，系统选字菜单的溢出项已有添加笔记、复制出处和书内查找，缺少直接高亮。修订后，选区菜单直接打开原生的琥珀、薄荷、淡紫、下划线选择器，取消不写入记录。给已有原文笔记选样式只修改着色，保留笔记正文及原稿坐标。

Android 15 Pixel 6 ARM64 模拟器（`AE3A.240806.043`，WebView 124.0.6367.219，4 KB 内存页）实装同一未签名 Release APK `a68bc72d1000db1942ecd5a2bd054da5e5ac4f6d84d8f5d9019d6d08d8f7c396` 的测试签名副本。独立 SVG 用实际触摸长按和溢出菜单操作，核对精确文字范围、取消、无笔记的薄荷高亮、单独清除，以及给原笔记加下划线后再恢复为无高亮笔记。普通复制、复制出处、230% 下的同页查找往返及作者链接通过。

固定 XHTML 的 `BeaconMark` 直接保存后，在当次阅读和新进程冷启动各核对一次原稿真实着色。Android 按 Windows v1 导出并重新读取后，仍保留薄荷样式、空笔记和原稿位置，归一化矩形各分量的差值在 0.00002 内。测试中的单点采样曾落在作者原稿的深红插图上，调整为书写范围内多点取样后通过，入库原书字节未改变。XHTML 两阶段与 SVG 专项均正常退出，临时构建、签名和模拟器已清理。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --fixed-epub-selection-note-only` 或同脚本的 `--fixed-svg-selection-note-only`。

<a id="android-fixed-epub-direct-highlight-release"></a>

### Android 直接高亮候选的 16 KB 分包与六语种验收

从 `35575837` 用 `python3 -B native/android/check.py --package-release` 重建 APK 与 AAB。Release lint、两份归档完整性及 APK 16 KB ZIP 对齐通过。APK 和 AAB 各八个原生库与上一候选逐字节一致。用 Bundletool 1.17.2 从本轮 AAB 生成 Android 15 ARM64 Pixel 6 拆分包，模拟器实测内存页为 16,384 字节，三个分包安装后的设备读回哈希与输入一致。

| 已安装分包 | 设备读回 SHA-256 |
| --- | --- |
| 基础 | `5c0bc9e5af2f5a3872882ede405c070577091e4c9aac9fbcf56317c664e54f8a` |
| arm64-v8a | `279c4dc11902f214456a7efc896450cb61de447069eed37aadb9b8698a189bd3` |
| xxhdpi | `d379b0c92c2aa1c95c695c076f79d265c4c60f2f761d6d5b0f8f515acd2edcf9` |

经系统文件入口实际导入六语种十二份 TXT／EPUB，逐本结束进程并移除导入副本后从书库打开，**12／12** 恢复同一末页及末段。繁体 Big5 TXT 第 15／15 页，日文竖排 EPUB 第 14／14 页，阿拉伯文 RTL TXT／EPUB 分别为第 18／18、14／14 页。运行中出现的系统辅助功能空根节点由既有重试恢复，测试退出码为 0，AAB 哈希运行前后一致。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <待测 AAB> --bundletool <可执行文件>`。从官方 SDK 临时安装的系统镜像及模拟器、分包、签名和样书均随本轮清理。[Android 16 KB 验证说明](https://developer.android.com/guide/practices/page-sizes#test)

发布后核对新包及回退包 `bfea38400991-1482d4401835` 的清单，通用清理仅移除被替代的 `4b652c6f0a07-327ba26628ad` 归档，回收约 202 MiB。再次预览没有可清理候选。

<a id="apple-fixed-epub-exact-search"></a>

### RD-02 iPhone 与 iPad 固定版 EPUB 同页精确查找

旧版 `ffcb1e90` 的固定 XHTML 和独立 SVG 原文选区可添加笔记和高亮，原生菜单缺少复制出处及查找选中文字。修订复用原生复制出处和书内搜索。固定版搜索结果带原文字符范围，正文核对一致后才根据渲染坐标绘制临时框线。无可见坐标时可按原物理页定位。临时框线与保存的笔记、高亮分别处理。

在 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 iOS 18.1 模拟器上，`43d2b0ca…` 版固定 XHTML 和独立 SVG 各通过五项实际操作。复制出处核对选区、书名、作者与原物理页。先后选择同一页的两个同词结果，两处各自绘框，返回先恢复第一处再清除。237% 放大后移动视口，重选同一结果可以回到原处，一次返回即可复位。此前 `f86c62a3…` 实测重选同一个结果时无法回到目标位置。

进一步用真实 WKWebView 复现了 CSS `visibility:hidden` 文字仍会返回布局坐标的问题。加上可见性校验的 Release 可执行文件 `59f2578063094d8156daf0236ed32bf9e1eb57c8bb565a0f60ea1e02bbad6c9b` 在 iPhone 18.1 和 26.4 各通过固定 XHTML 六项、独立 SVG 五项。第三处隐藏的同词仍按原文索引出现在结果中，实际点选后无临时框线，放大视口的位置保持不变。两处可见文字仍可精确定位。两份原书未写入修改，临时框线不会进入保存的高亮。原作者链接和冷启动笔记另见后续原文笔记专项。

在真实 WKWebView 中生成 2,048 个 SVG 原文标注矩形，复现旧绘制顺序耗尽容量，命中仍能定位但已无空间画框。修订先为当前搜索框保留空间，保留总上限和原标注的前后绘制顺序，清除查找后恢复全部原标注。原生绘制收到同页延迟消息时核对当前字符范围，切换或清除结果时清掉旧框。另在剪贴板超时的故障注入中验证验收脚本会终止并回收记录进程，成功读取仍逐字节写入简中和阿拉伯文数据。

iPadOS 18.1（22B81）用合并修订的 Release 可执行文件 `31c70c5ff687c4dd7292902742043d75d8ae7058c6f696215a798f16c79fc30d` 通过独立 SVG 五项和固定 XHTML 六项。首轮测试等待第四条结果时遗漏了 358.5 pt 高的弹窗内滚动。复跑实际滚动到第二页的结果再回到第一处，并通过复制出处、两处独立框线、隐藏命中、237% 放大后重选和返回检查。两份原书哈希与导入前一致，临时框线未进入书库。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --fixed-epub-selection-only`。

iPhone 16 Pro 的 iOS 26.4（23E244）用同一 Release 可执行文件通过同样的十一项。两端的固定 XHTML 原书 SHA-256 均为 `ab4bb850a1ecff5b5c861cc803cbe8098a4ccf2e883ff0242d176d5453ec893c`，独立 SVG 均为 `f31f5b0eeb6cb909e0dcfef3686c3acbc643d509ff527d879808a3b81c60ae68`。iPhone 复跑使用同一入口的 `--device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。隔离模拟器、样书、测试日志和构建目录已清理。

用 `native/ios/build-ios.sh` 从 `244a1409` 的同一源码生成未签名 arm64 设备包，主应用及分享扩展以 iOS 18.0 为最低系统。两份归档的 20 个文件逐字节一致，验证十种文档类型及简中、英语、日语资源。模拟器通过后，将校验过的两份归档发布到 `release/ios/`，正式目录中的归档重新通过完整性和 SHA-256 检查，打包临时目录已清理。[当前设备归档及 SHA-256](#真机验收所用的本地候选包)

<a id="apple-reader-adjacent-find-matches"></a>

### RD-02 iPhone 与 iPad 跳到相邻原文搜索结果

对照 Windows 和 macOS 阅读器的相邻命中操作。在旧 `fe0035a0` Release 的 iPadOS 18.1 实际选到固定版 SVG 的第一处文字和流式 EPUB 的第 251 项，两次都需重开查找列表才能切换。修订后，阅读器在当前原文命中处提供上一处和下一处的触屏按钮。首尾停止，关闭查找后可回到已选结果，变更查询时清除之前的切换状态。步进只使用有确切原文范围的搜索结果，结果列表仍保留 OCR 项。

同一 Release 可执行文件 SHA-256 `c579c75ff4347fa76f7ba60e3bebc46fde8eb2b4053c39e4e952b7dc61587add` 在隔离 iPadOS 18.1（22B81）和 iPhone iOS 26.4（23E244）各通过两个原生用例。独立 SVG 核对同页两处实际着色、再跳物理第 2 页、首尾停住、连续三次返回及改查找词后清除状态。流式 EPUB 核对已加载批次间第 250↔251 项、重开查找后的选中项及返回原文。两份原书字节一致，临时着色未进入书库。一次复用旧模拟器时跨页框线没有出现在测试区域，改用新隔离设备后两种系统完整通过。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --epub-find-step-only`，以 `--device ipad` 或 `--device iphone` 指定设备并配合 `--runtime`。

另在 iPadOS 18.1 通过两个模型与 UIKit 测试。验证了现有五类阅读响应者注册及分派 F3／Shift-F3，原有 Command-F、Escape 和前后翻页并行可用，并核对精确命中与 OCR 混排及纯 OCR 批次的边界行为。

同一源码的 iPadOS 18.1 Release `6bdfd521bada65cdda917bf1c0dbb5b644709bc6200d5e4836ba563156a22efb` 另在 M4 iPad 模拟器实测硬件键盘通道。聚焦并核对本次测试的模拟器窗口后发送 F3，阅读器绘出同页第二处原文。Shift-F3 恢复第一处原文，两个阶段均从实际界面核对。此前 XCUITest 直接合成 F3 时，阅读器没有收到相同的按键效果。实测完成后恢复原前台窗口，隔离模拟器及暂存已清理。

使用 `native/ios/build-ios.sh` 从通过触屏验收的 `49d6ce03` 生产源码构建 arm64 设备版。两份归档的 20 个应用文件逐字节一致，验证主应用和分享扩展的最低 iOS 18.0、十种系统文档类型和三种界面语言。发布后再次校验归档完整性和 SHA-256，打包暂存目录已清理。[当前设备候选包及 SHA-256](#真机验收所用的本地候选包)

<a id="apple-fixed-epub-original-text-note"></a>

### RD-04 iPhone 与 iPad 固定版 EPUB 原文选区笔记（2026-12-11）

固定版 XHTML 通过原生长按选字创建笔记。应用在原稿页内按章节和 UTF-16 位置校验选区；笔记保持原书字节，原生编辑器沿用同一个标注 UUID。默认只保存笔记，可在编辑时选择高亮。作者链接仍处理其原有跳转和脚注。

旧 Release 在 iPhone 16 Pro 18.1 隔离模拟器加载作者原稿，实际长按后缺少「添加选区笔记」。修订后的同一 Release 可执行文件 `374efd6efa1cc091146250cdac1ffd6d098da35e3822dddfc1960cae9cd64144` 在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 两台 18.1 模拟器均通过三组检查。长按正文第二个 `Fixed` 保存无高亮笔记，核对确切 UTF-16 偏移 35。结束进程后点原文打开相同 UUID，点击同词标题和双击均未触发编辑。修改为薄荷绿后核对实际绘制像素。原有脚注能打开和关闭，阅读位置及原 EPUB 字节保持一致。

复跑入口为 `python3 -B native/tests/verify_apple_multilingual.py --fixed-epub-note-only`。两台设备的修订版流程以 0 退出，旧版与修订版的临时设备、设备日志、构建和样书均已清理。本节点验收覆盖含正文的固定 XHTML 单页。固定 SVG、VoiceOver 从原文直接打开和 Windows 几何标注交换另待验收。

使用 `native/ios/build-ios.sh` 从同一生产源码生成设备候选。未签名 IPA SHA-256 为 `546888257032faa49f58a3f6883633d84c0c2c0830c8acc5c025515dcb096fc9`，应用 ZIP 为 `373c4b96ada03221c688272801a42d9a14dcd85d456a130264abaa51f0bfcbad`。两份归档的 18 个文件逐字节相同，完整性检查通过。主应用与分享扩展均为 arm64、最低 iOS 18.0，并验证十种系统文件类型及中、英、日三套界面资源。临时打包目录随退出清理。

<a id="android-fixed-epub-windows-geometry"></a>

### RD-04／SYS-02 Android 固定版 EPUB 的 Windows 矩形标注与续读（2026-12-11）

Android 导入固定版 EPUB 的 Windows v1 `page/rects` 标注，按原稿的归一化矩形绘制。可在标注或学习卡面板跳到原稿位置并原路返回，在原生编辑器修改笔记后重新导出。无高亮标注保持无填色，作者链接接收原有触摸。互换流程另修复固定版 EPUB 续读记录遗漏，按从 1 开始的物理页码导入和导出，并保留原有 EPUB 章节位置的读取。

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装同一 Release APK `2c9529d8d1c26e8a5147930232a16b0304ef259c75a244e07e492cdc7f336b51`。使用 Windows v1 格式的两份矩形笔记，重导两次后仍为两条，超出书页范围的第三条被拒绝。两端均实际核对薄荷绿像素、无高亮区域的原纸色、点按与笔记重叠的书内链接、跳转后返回、编辑及物理第 2 页续读位置和矩形导出再读。初次平板点击发生在 WebView 完成绘制前，等待原文链接出现后完整复验通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --fixed-epub-geometry-note-only`。Android 从固定版原生选区新建笔记见[后续专项](#android-fixed-epub-selection-note)。macOS 当前固定版笔记使用本地文本锚。

`python3 -B native/android/check.py --package-release` 发布的 APK 与两端实际测试的 APK 字节一致。AAB SHA-256 为 `c4c40f58f57bd59f9cd6f6462eb42ac2303e57f198e71078959c43e62e1421c3`。两包通过清单和归档完整性校验，Release lint、APK 16 KB ZIP 对齐、最低 API 26／目标 API 35 均通过。保留 `aa5532484ebd-5359c74ca72e` 供回退，清理约 213 MiB 的过期候选，按发布规则复查无剩余可清理候选。测试及打包临时目录均已清理。

<a id="android-fixed-release-aab-16kb"></a>

### SYS-02 当前 Android 固定版修订 AAB 的 16 KB 分包与多语言续读（2026-12-11）

使用官方 bundletool 1.17.2 校验并拆分发布 AAB `c4c40f58f57bd59f9cd6f6462eb42ac2303e57f198e71078959c43e62e1421c3`。Android 15 Pixel 6 ARM64 隔离模拟器的内存页实际为 16,384 字节。三份拆分包通过 16 KB ZIP 对齐，安装后从设备读回的 SHA-256 与主机生成文件逐一一致。

| 拆分文件 | 实测 SHA-256 |
| --- | --- |
| `base-master_2.apk` | `0dfca9607935d9cb66635499243820f3b872f90261bef6229a31b27542c06405` |
| `base-arm64_v8a.apk` | `fc3c0d20b9cd678953245192f138be959ca6271af48c2031b75e9bcbd88a72db` |
| `base-xxhdpi.apk` | `4a959e09a39ddb2ac1810e30333ab7ed23902ba05f20f9dfa86ba39ce95350ce` |

经系统文件入口实际导入十二份书，逐本读到末段后强制停止应用并移除导入原件。重开进入不同进程，恢复原末页并读回末句，**12／12**。繁体 TXT 使用 Big5，日文 EPUB 为右起竖排，阿拉伯文 TXT 与 EPUB 为从右到左正文。

| 样书语言 | TXT 冷启动末页 | EPUB 冷启动末页 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩语 | 15／15 | 12／12 |
| 繁体中文 | 15／15 | 12／12 |
| 日语 | 15／15 | 14／14 |
| 阿拉伯语 | 18／18 | 14／14 |

使用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <AAB> --bundletool <可执行文件>` 复跑。整轮退出码为 0，临时镜像、模拟器、分包、测试签名与样书已清理。

<a id="android-fixed-epub-selection-note"></a>

### RD-04 Android 固定版 EPUB 长按选字、原稿笔记与书内片段（2026-12-11）

固定 XHTML 原稿用原生长按进入选字，选择「添加笔记」时读取真实 DOM 文字矩形，按物理页归一化后保存。作者的同页链接可以在 WebView 内滚动，更新后的绘制和点按会计入这个偏移及外层缩放。已有笔记可从原文字形或系统命名无障碍动作打开。默认只保存笔记，启用高亮后沿用同一物理范围。

旧发布 APK 在实际长按后没有「添加笔记」。修订 APK `9f656a1c2fa8209e2fee57e289b25ddfe65a28c94d88472b70829f28740f2e17` 在三台 Release 模拟器共通过六个独立进程。Android 15 Pixel 6 为 `2848`／`3858`，Android 14 Pixel Tablet 为 `2193`／`2756`，Android 8 Pixel 2 为 `3988`／`4494`。点击作者片段后分别观测到约 124.57、138、139 个 CSS 像素的页内滚动，真实选区仍保存到原稿第二次出现的词。三端均核对在原页打开笔记、冷启动重开、排除同词另一处、原稿薄荷色像素、230% 重选仍编辑同一条笔记、Windows v1 矩形导出及书内链接跳转返回。原 EPUB 的 SHA-256 保持一致。

Android 8 的 Chromium WebView 58.0.3029.125 实际拒绝夹具在原书里写入的脚本和点击事件。新版 Android 的相同视觉标记也保持不变。旧 WebView 会把紧邻的绝对定位文本节点连起来选词，夹具补充明确词界，并用同一真实选区的范围检查覆盖文字首尾。复跑用 `python3 -B native/tests/verify_android_multilingual.py --fixed-epub-selection-note-only`。独立 SVG 单页选字及实体屏幕读屏待另验。

发布目录 `release/android/9f656a1c2fa8-1a7abfd9d5c8` 内 APK 与上述实测输入一致，AAB SHA-256 为 `1a7abfd9d5c8dac454e7226d0897b0a17daa3e738359819405a349c5688be805`。Release lint、归档和清单校验及 APK 的 16 KB ZIP 对齐均通过，最低 API 26、目标 API 35。

<a id="apple-fixed-epub-windows-geometry"></a>

### RD-04 Apple 固定版 EPUB 的 Windows 矩形标注与导出（2026-12-11）

iOS 和 iPadOS 从系统文件导入 Windows v1 的 `page/rects` 笔记，用原稿坐标绘制原有颜色。两个几何位置相同、Windows `position` 字符串不同的标注分别保留。编辑沿用已有标注，作者的书内链接仍能使用。连续阅读里的跳转和返回会恢复同一长页内或跨页的实际视口。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器使用同一 Release 可执行文件 `040108a31d5316b519e533de5cf99d77ed9a29b534ce36f012a07dddea4fbdc0`。iPhone 通过完整的系统文件导入、原稿绘制、编辑、连续视口返回及导出，并核对原 EPUB 字节。iPad 完成同样的阅读断言，因系统文件选择器在复跑时未响应，另用同一候选和已验证书库复验系统文件导出。两种原始位置字符串及文字、样式、编辑内容和第 2 页记录均通过。iPad 导出后的原书字节核验待复跑。

另通过四项模型回归，覆盖原始键去重、旋转裁剪的 PDF、旧 PDF 笔记和重排 EPUB 锚点。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --fixed-epub-geometry-note-only`。隔离模拟器及临时构建已清理。当前发布目录仍指向上一已归档的实体设备候选。

<a id="android-fixed-svg-viewport"></a>

### FMT-02／RD-04 Android 固定版 EPUB 的独立 SVG 页（2026-12-11）

固定版 EPUB 的独立 SVG 用有效 `viewBox` 作为原稿页幅。旧版把 `width="100%" height="100%" viewBox="10 20 1200 600"` 的宽幅原稿放进 600 × 900 的竖幅视口。Android 15 Pixel 6 模拟器上的实际 WebView 从 1028 × 1542 修正为 1028 × 514，保留原稿 2∶1 的页幅和非零坐标原点。

Release APK `cbfe4570f83ed6e533abce62d6ee2e18f3a85056b1d49268e54940d4172943d4` 实测导入 Windows v1 标注后核对高亮像素及相邻未涂色像素。用触屏点回笔记，打开与另一条笔记重叠的 SVG 作者链接，再从 XHTML 目标返回原页。复验矩形和物理页导出、脚本隔离及原 EPUB 字节。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --fixed-svg-viewport-only`。

Android 14 Pixel Tablet 用同一 APK 通过页幅、笔记绘制、笔记点按、作者链接返回、导出和脚本隔离复验，实际页幅为 2464 × 1232。复跑用 `--device tablet --fixed-svg-viewport-only`。

首轮测试只查询活动窗口，漏读系统的浮动选区菜单。修订后的验收等待可交互窗口和剪贴板内容，再通过触屏点按菜单。Android 14 Pixel Tablet（WebView 113）和 Android 15 Pixel 6（WebView 124）在同一个 Release APK 上都通过了「添加笔记」和「复制」。两端均选中 SVG 原文第二处同名词，核对实际字形坐标、原文重开、作者链接返回后再开、Windows v1 导出和原书字节。复跑用 `--device both --fixed-svg-selection-note-only`，两轮退出码均为 0。临时构建、模拟器和样书已清理。

**TalkBack** 用旧 Release `cbfe4570f83e…` 在同一个 SVG 页保存两条引文为 `HarborArchive` 的笔记。系统焦点能到页面，TalkBack 只得到一个动作，打开的是第二条。修正固定 EPUB 标注动作的中英日名称，重复引文各有独立的编号动作。

Android 15 Pixel 6（WebView 124.0.6367.219）使用 Release APK `7c7a548f81c128857fcc7ec08377f30dce7d404b726338c2294e1fb05f7f3fd9` 的测试签名副本，通过 TalkBack 绑定及触摸探索预检。实际页面焦点读到两个不同动作 ID，分别打开对应笔记；打开高亮通过。删除第一条后，剩余的笔记恢复单条名称并仍能打开。相同 APK 在 Android 14 Pixel Tablet 通过固定 XHTML 的选字、书内片段和冷启动回归。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-fixed-note-actions-only`。实体设备的语音播报待验收。

<a id="apple-fixed-svg-original-text-note"></a>

### RD-04 Apple 固定版 EPUB 的独立 SVG 原文笔记（2026-12-11）

实测发现 WebKit 的独立 SVG 文字选区能保存原文位置，DOM 的选区矩形却偏离实际印刷字形，冷启动后点原词打不开笔记。修订版把选区内的 SVG 字形矩形变换到固定页的原生画布，用同一坐标绘制高亮并识别点按。原文仍使用 UTF-16 锚点，作者定义的 `translate`、`viewBox` 和书内链接保持可用。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器使用同一 Release 可执行文件 `df0583a2507fe7aca3ecb3ae8d829c4b98da2eec0a11d1d55677a47a5f56328c`。两端用真实触摸长按并保存第二个 `Harbor`，核对章节 0 和 UTF-16 偏移 26。冷启动从原文打开同一笔记，目标范围显示薄荷绿，前一个同名词保持原稿颜色；作者链接、跳转返回和原 EPUB 字节均通过。同一构建另通过 iPhone 的固定 XHTML 选区笔记回归。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --fixed-svg-note-only`。本次临时构建、模拟器与对应日志已清理，VoiceOver 和实体设备仍待验收。

**系统无障碍** 在 iPhone 18.1 的旧应用，变换文字和普通 SVG 文字各有一个系统文字元素，作者用 `xlink` 定义的书内链接可触摸，但系统链接查询为空。现在给符合条件的单段 SVG 文字内链生成一个链接名称。作者已有无障碍设置、画面及原书字节保留。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器用同一候选 `2f99062c77691279dacab6d0e00480bc5f630f6005c62ef9c8b5c1fdfb11680d` 复验。两端的两类文字和作者链接各只有一个系统元素，点选系统链接可前往第 2 页并返回。在原生「标注」中编辑已保存笔记，原 UUID、章序和 UTF-16 锚点均保留。iPhone 另通过触摸选字、冷启动重开、薄荷高亮和作者链接触摸回归。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --fixed-svg-accessibility-only`。临时构建与模拟器已清理，实体设备的 VoiceOver 语音待验收。

<a id="apple-fixed-svg-vertical-decoration"></a>

### RD-04 Apple 固定版 SVG 竖排批注方向（2026-12-11）

iPhone 16 Pro（18.1）的旧 Release `8f5670d12a84db7c4b163692a4f79e7948ff5b59f4359677b0a02d2ad3cecbde` 把日文竖排笔记点线和下划线分别画成列底部的 65×2 和 72×5 px 横线。修订版根据 SVG 计算后的书写方向和下划线侧绘制，保留原选区范围及原文定位。在系统 WebKit 未提供作者所写左右侧时，按语言使用竖排的默认侧。[CSS Text Decoration](https://www.w3.org/TR/css-text-decor-3/#text-underline-position-property) · [WebKit 18.2 更新](https://webkit.org/blog/16301/webkit-features-in-safari-18-2/)

同一修订 Release `4bae09ee2fd07b3f6f57ef6efb2ba059fdc201ce30a8e9e9b8fdfecea6f984fa` 在 iPhone 18.1 读回日文右侧点线 2×479 px 与右侧实线 6×486 px。在 iPad Pro 11 英寸 M4（26.4）读回右侧点线 1×643 px 和作者指定的左侧实线 4×644 px。两端均通过实际点按原文打开对应笔记、精确核对 UTF-16 偏移、引文和 UUID，以及横排 SVG 的选字、重开、原书链接和原件 SHA-256 检查。iPhone 另通过固定版 XHTML 的笔记锚点、冷重开绘制和原书链接回归。混排 EPUB 验收样书的 SHA-256 为 `5c71973fc155f2713df5c844e5b937a3c542b6edc9d9fc3f702461d74f896a1e`。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --fixed-svg-note-only` 并指定以上设备与运行时。各轮临时构建、样书、模拟器和日志均已清理。

从 `458991e2` 重建本地未签名 arm64 设备候选，主应用及分享扩展最低支持 iOS 18.0。IPA SHA-256 为 `09867228587f70b88a58902a73f75ebe14457f7151f7d5053e6aa42a3fc8db3c`，应用 ZIP 为 `5c760a12a9a89949ce11bbf47740970f157d55e73bab6b2a99bd028b5f1360b8`。二者各含 20 个一致文件，两种设备规格、十种系统文档类型和三语资源均通过校验。

<a id="android-fixed-svg-vertical-decoration"></a>

### RD-04 Android 固定版 SVG 竖排批注方向（2026-12-11）

Android 15 的旧 Release `fc2669bc0b26…` 在 Chromium 实际渲染日文竖排时，笔记提示和下划线仍出现在文字列底部。修订版从固定版 WebView 的实际文字范围取得绘制侧，使用原书的书写方向和语言。范围无法明确归属单个方向时，沿用底部标记。Windows v1 的几何坐标、样式和本地存储格式继续通用。

Android 15 Pixel 6（WebView 124）的修订未签名 APK `3bebe60f17f70eedf3a23a12eb8087fa34cc2616f13516e743b2f7d94806ff6e` 经临时签名实装为 `6edaf5c1b21e22ce0b8fcd78ccca3ab3a39fbf69880c76aa7657c6aa85b389ed`。实测日文笔记提示为右侧 6×21 px，日文下划线为右侧 14×373 px，繁中竖排下划线为左侧 15×373 px。狭长横排 `I` 的下划线仍是底部 27×15 px。此 WebView 将样书的作者侧边声明计算为 `auto`，本轮覆盖日文和繁中的语言默认侧。四条批注均核对实际原文点按、Windows v1 交换坐标及样式、原件哈希。另通过横排 SVG 原文选字、复制、作者链接和返回，以及固定 XHTML 选区笔记的原位重开和冷启动复验。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --fixed-svg-vertical-decoration-only`。临时构建、签名和模拟器均已清理。

从 `66b730fc` 发布未签名 APK 与 AAB。发布 APK 与本轮实测的未签名输入逐字节一致，AAB SHA-256 为 `8cf2ab22c0bc3f464e2b72352297087c172c9f8e9320272d2f7fffb0495a66ec`。两份归档完整性、发布清单、Release lint 和 APK 的 16 KB 对齐通过。本地归档 `release/android/3bebe60f17f7-8cf2ab22c0bc/` 已由发布保留规则清理。[当前候选及 16 KB 复验](#android-cloud-bookmark-release)

通用发布清理保留前一候选 `fc2669bc0b26-9a3e5fc4a414` 供回退，移除已被两份更新候选替代的 `89c275a27470-8c80c59799ff`，回收约 202 MiB。复查无可回收的遗留临时目录或 Android 候选。

<a id="android-current-fixed-svg-16kb-cold"></a>

#### 当前发布 AAB 的 16 KB 六语种冷启动（2026-12-11）

直接用本地发布 AAB `8cf2ab22c0bc3f464e2b72352297087c172c9f8e9320272d2f7fffb0495a66ec` 生成并安装分包。设备为 Google APIs 修订 5 的 Android 15 ARM64 Pixel 6 隔离模拟器，运行时页大小为 16,384 字节。bundletool 1.17.2 生成的基础、ARM64、xxhdpi 包均通过 16 KB 对齐检查，设备读回的 SHA-256 与本地分包一致。安装版本为 0.1.0（1），未装仪器测试 APK。

| 正文语言 | TXT 冷启动恢复 | EPUB 冷启动恢复 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩语 | 15／15 | 12／12 |
| 繁体中文 | Big5，15／15 | 12／12 |
| 日语 | 15／15 | 竖排，14／14 |
| 阿拉伯语 | RTL，18／18 | RTL，14／14 |

十二份样书均通过系统文件入口导入，核对开篇后读至末页。删除下载文件、结束应用进程，再由新进程从书库打开，逐本读回同一末页和末句。书库内留存的十二份原书均通过 SHA-256 核对。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>`，需能运行 API 35 的 ARM64 16 KB 系统镜像。模拟器、临时 SDK、签名和分包已清理，发布 AAB 哈希保持一致。

<a id="apple-current-in-place-preservation"></a>

### SYS-02 iPhone 与 iPad 覆盖升级后保留原书、位置和标注（2026-12-11）

在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 iOS／iPadOS 18.1（22B81）模拟器，从 `0032ee54` 的旧版原生书库导入四份重点样书，逐本在开篇保存书签并在末段写页笔记。结束应用后，直接将 `f2561fc3` 的 Release 覆盖安装旧版。两台设备分别在覆盖后的数据容器和实际冷启动阅读后核对四个完整原书、四个 UTF-16 位置以及八条含 UUID 的书签和笔记记录，全部保持一致。

| 样书 | iPhone 恢复页码 | iPad 恢复页码 |
| --- | --- | --- |
| 繁体 Big5 TXT | 16／16 | 9–10／10 |
| 日文右起竖排 EPUB | 16／16，原书页码 23 | 7–8／8，原书页码 23 |
| 阿拉伯文 RTL TXT | 20／20 | 9–10／10 |
| 阿拉伯文 RTL EPUB | 16／16 | 7–8／8 |

两台均从原生界面读回精确的页笔记正文，点开原开篇书签，再返回同一末段。实测旧版和新版模拟器可执行文件 SHA-256 分别为 `ff0745cc11f1023dfb2317094ebf6373549aaa3d10830242532afadc5d2187c8` 和 `74047756e133b135f2e943b837595081d376666b4f0fc828a741c97ec345cc2c`。现有复跑入口为 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --replace-from-ref 0032ee54`。第四本阿拉伯文 EPUB 和逐条标注核对为本轮临时扩展。

首轮在高频无障碍快照枚举时触发 `XCTAutomationSupport` 崩溃，改用逐本独立的测试进程后通过。已清理对应崩溃报告、测试模拟器、样书和临时工具目录。发布 IPA 和应用 ZIP 哈希保持一致。

<a id="workos-native-cloud-sync"></a>

### 账号与在线同步 · WorkOS 接入（2026-12-11）

本地官网使用 WorkOS AuthKit。应用通过系统浏览器注册或登录，成功后按应用持有的验证器兑换独立的设备会话。原书按书逐本选择上传；TXT、EPUB、PDF 的原书按 SHA-256 匹配。官网实测和 Worker 的合成身份回归见[官网验收](website/README.md#本地-workos-登录)。

**真实 WorkOS 协议联调** 用 WorkOS Staging 的一个一次性账号，在本地 HTTPS Worker 上取得四份独立的原生协议设备会话。当前 Workers 兼容配置拒绝授权码请求原用的重定向模式。修复后在真实 AuthKit 登录页完成浏览器授权、回调和一次性兑换，四个设备 ID 指向同一账号。Android 测试会话上传六语种 TXT，iOS 会话写入阅读进度，macOS 会话写入书签，Windows 会话拉取快照和增量并下载原书。原书字节和 SHA-256 一致，未登录下载失败，撤销一个设备后其他设备仍可访问。[协议步骤及范围](website/README.md#本地-workos-登录) · [线上四个原生应用实测](#workos-public-all-four-native)

**Android → macOS 原生联调** 在同一个本地 HTTPS Worker 和 WorkOS Staging 账号上，Android 15 Pixel 6 的临时 Release 候选经实际 Chrome 124 页面回调并兑换设备会话，冷启动从 Keystore 恢复。用原生阅读器打开 TXT 至第 3／9 页并保存书签，通过账户窗口提交三项记录，再单独上传原书。设备收到的云端原书 SHA-256 为 `df8a3f9998b1fc33314b7de0ab3f30c5185fb6f38e962c6d3a81a6aef8613ed4`。macOS 临时 Release 可执行文件 `9e8c74c8945d38e3fdf40aced6fd7c2dcb6c7539c6522c2d76dec866ccc89ba6` 从实际书库的原生账户窗口发起 WorkOS，使用独立 Chrome 会话完成授权。在云端书架下载 Android 上传的书，核对原书字节、UTF-16 偏移 645 与一条书签。

**macOS → Android 原生联调** 用一台 Mac 上的两份独立本机书库和 Keychain 测试命名空间运行实际原生窗口。发送端手动同步书目、位置和书签，并在原生确认弹窗上传多语言 TXT，冷启动继续保持会话。第二份 Mac 书库及 Android 原生账户窗口都下载了同一本，原书 SHA-256 `f21799fbf94829800c697b9aa0480005da975592f12e33bc70cc2d002314f88e`、UTF-16 进度 14 和书签 35 一致。Android 首轮未保存该书签的自定义名称，单独跟踪修复。两份 Mac 会话均在原生窗口退出，临时 Keychain 记录和构建已清理。联调用临时 HTTPS 预览和隔离的设备信任配置。

<a id="workos-iphone-android-macos-native-chain"></a>

**iPhone → Android → macOS 同一账号接力（2026-12-11）** 在同一个本地 HTTPS Wrangler Worker、D1、私有 R2 和真实 WorkOS Staging 一次性账号上，三个原生应用分别从自己的账户界面发起登录，各自完成托管 AuthKit 回调与设备会话兑换。源码基线为 `0032ee54`。测试使用隔离应用数据和仅供本轮本地预览的 TLS 信任配置。

| 实测设备 | 原生操作及结果 | 实测构建 SHA-256 |
| --- | --- | --- |
| iPhone 16 Pro，iOS 18.1 | 在 Safari 完成授权，从系统 Keychain 冷启动恢复登录。发布 `workos-native-harbor` 的原书、UTF-16 阅读位置 2262 和书签 1946，再从账户界面退出。 | `ea20f939f72e772b8d006b5ca647e13fd7a48a9d0ec284c9fcc7f9e084658c1e` |
| Pixel 6，Android 15，Chrome 124 | 从空书库下载并冷启动恢复第 6／9 页及第二章原文，核对原位置 2262 和书签 1946。原生翻到第 9／9 页、新增书签并同步，发送两项，冲突、待处理和拒绝均为 0。应用与 Worker 均记录位置 3311、书签 1946 和 3311。 | `b359687e82901f53e898058af2e2dac7dca28803f4688cdd22a7c9cc7d497340`（实装测试签名 APK） |
| macOS 原生 Release | 在独立 Chrome 完成授权。从空书库下载原件，原生账号窗口与书库均核对位置 3311、书签 1946 和 3311。打开阅读器恢复《Chapter 2: The Return》第 9–10／10 页，核对可见末段并从账户界面退出。 | `20b7836dbd4efb8cb1bef4b0f5dc24969aa776c4a7a536a65633b7f65faf5684` |

三端核对同一个 3,383 字节原件，SHA-256 为 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`。关闭本地预览前，D1 只含一个 WorkOS 账号、三个独立设备和同一份原书记录，位置及书签与 macOS 读回一致。测试身份已删除并确认不存在，运行目录、证书、模拟器、测试书库和浏览器配置均已清理。本轮本地预览仅验证三端接力。后续[四端线上联调](#workos-public-all-four-native)已验证 Windows 与这三端使用同一 WorkOS 账号下载并核对原书、进度和书签。

<a id="workos-hosted-staging-deployment"></a>

**WorkOS 线上内测部署（2026-12-11）** `seareader-staging.onlinefreetools.org` 运行 `d9dcd102-73fb-4dea-ac44-003818fb1fd7`，使用原有认证密钥、邮箱白名单、D1 和 R2。D1 新增 `0003_workos.sql` 和 `0004_native_workos.sql`，旧迁移仍在，前一 Worker 版本 `dd7bdf10-4c48-4229-b75f-cb7ce5cfb591` 可用于回退。实际线上接口返回 `workosAvailable: true` 与 `emailCodeAvailable: false`，简中、英文、日文账户页均返回 HTTP 200。站点本地测试、实际 Worker HTTP 冒烟和部署预检均通过。[线上内测账号页](https://seareader-staging.onlinefreetools.org/account/)

用单一合成身份准备了一个 0% 流量的临时版本，默认版本始终承接 100% 流量。早期隔离浏览器到达真实 AuthKit 表单后，未完成提交和回调。使用独立、可见的 Chrome 复跑时，核对了密码输入焦点和控件的实际可点击区域，完成下列线上步骤。

| 步骤 | 线上结果 |
| --- | --- |
| 默认 Worker 发起原生授权、首次兑换 | HTTP 200、HTTP 202 |
| WorkOS 托管页登录、SeaReader 回调 | HTTP 303，浏览器显示 `SeaReader sign-in complete` |
| 授权后兑换设备会话、查询账号 | 均为 HTTP 200，原测试账号及设备 ID 一致 |
| 同一会话请求默认版本 | HTTP 401，默认白名单拒绝测试账号 |
| 在测试版本退出、再次使用该会话 | HTTP 200、HTTP 401 |

本轮从真实浏览器验证回调，从原生协议请求验证设备会话。临时版本已移出部署，默认版本承接 100% 流量。测试流程、D1 账号和 WorkOS 测试身份均已清理。Windows 的实际线上入口与取消另见[原生验收](#windows-hosted-workos-start)。

**新账号线上注册** 在独立的 SeaReader WorkOS Staging 项目核对 `Sign-up` 已启用，`Waitlist` 已禁用。用此前不存在的一次性邮箱打开线上原生授权，在中文 AuthKit 托管页点击注册并设置密码，从对应的测试邮箱验证事件取得验证码，在同一个浏览器内完成验证。回调返回 HTTP 303，显示登录成功。应用协议兑换和账号查询均返回 HTTP 200，默认白名单拒绝该测试会话。退出后重放返回 HTTP 401。测试身份、D1 流程及临时路由均已清理。[WorkOS 邮箱验证](https://workos.com/docs/authkit/email-verification)

<a id="workos-seareader-dashboard-preview"></a>

**配置复验（2026-12-13）** 按指定命令启动本地 HTTPS 预览。在本地和线上内测分别发起网页授权，确认使用同一个 WorkOS Client ID，分别带各自的 HTTPS 回调和 PKCE S256，跟随跳转后 AuthKit 托管页均返回 HTTP 200。线上能力接口确认已开放 WorkOS 注册，旧邮件验证码入口关闭。官网自动测试、HTTP 冒烟及部署预检退出码为 0。本次复验覆盖授权入口。真实账号注册和原生同步结果见下文。

**本地与线上授权复验（2026-12-13）** 两处能力接口均显示 WorkOS 可用、自助注册开放、旧邮件验证码关闭。使用实际网页授权接口核对本地和内测 HTTPS 回调及 S256，跟随跳转后两个 AuthKit 入口均返回 HTTP 200。本地请求使用 Wrangler 自签证书。指定 WorkOS Dashboard 在当前 Chrome 会话中跳转到管理后台登录页，控制台设置未修改。本轮覆盖授权入口，真实注册和四端同账号同步见既有验收。

**SeaReader 控制台与本地预览复核** 2026-12-11 在已登录的 Chrome 中切换到独立的 SeaReader Staging 项目，核对应用已登记本地和线上两条 HTTPS 回调，线上为默认。邮箱密码登录和自助注册已启用，候补名单关闭。线上内测账户页实际跳转到 SeaReader 的 AuthKit 中文登录页，从该页可继续打开注册表单。现有配置已满足本地和内测的入口要求，控制台本轮只读。

以 `scripts/with-scratch.sh node website/workflow.mjs preview` 启动，Wrangler 四条 D1 迁移全部应用于临时数据库。用本次 Wrangler 自带的开发证书校验本地 HTTPS。三语账户页返回 200，认证能力显示 WorkOS 可用，未登录访问账号接口返回 401。网页授权和原生浏览器授权均指向与线上相同的 SeaReader AuthKit，使用已登记的本地回调。原生兑换覆盖待授权 202、验证器错误 410、取消回调 303 和取消后兑换 410。预览退出后删除了临时数据库和配置副本。官网 `check` 的自动测试、本地 HTTP 冒烟与部署预检通过。本轮覆盖配置及入口，完整注册和四端登录同步见此前的真实账号验收。[四端线上验收](#workos-public-all-four-native)

**2026-12-12 配置复核。** 在 Chrome 的 WorkOS 控制台确认当前应用为 SeaReader / Staging，本地 HTTPS 回调和线上内测回调都已登记，线上内测为默认回调。用现有本地配置重新启动预览，四条临时数据库迁移成功。以 Wrangler 随附的开发证书校验本地 HTTPS 后，账户能力接口与线上内测均返回 WorkOS 可用、注册入口开放、旧邮箱验证码登录关闭。实际访问预览生成的 AuthKit 授权地址返回 HTTP 200，授权参数中的回调与控制台登记一致。再次从本地预览和线上内测分别发起网页授权，两条链路均携带各自的 HTTPS 回调及 S256 PKCE 参数，并到达同一个 AuthKit Staging 登录页（HTTP 200）。Chrome 控制台确认托管注册已启用、候补名单已关闭。本轮复核到托管登录页，账号注册、设备会话和四端同步见此前实测。[四端线上验收](#workos-public-all-four-native)

**官网同步状态复验** 用当前本地 WorkOS 配置复跑 HTTPS 预览。三语账户页、实际 AuthKit 登录页和从登录页打开的注册表单均返回 200，匿名账号查询返回 401。线上内测的认证能力接口返回 WorkOS 开放、旧邮件登录关闭。本轮检查入口并沿用此前的新账号和四端同账号实测结果。首页与同步指南的三语文案已更新，写明受邀用户可用支持云同步的原生内测版同步书目、进度与书签。三语渲染、迁移指南、本地 HTTP 冒烟和部署预检通过。

<a id="workos-public-native-mac-android"></a>

**macOS 与 Android 查看同一个线上书架** 在同一个一次性 WorkOS Staging 账号准备《workos-native-harbor》。内测 HTTPS 服务返回同一份私有 R2 原书，3,383 字节，SHA-256 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`。未登录下载返回 HTTP 401。原生测试构建仅向实际内测 API 固定同一个 0% Worker 版本，保留系统 TLS 和默认服务的邮箱白名单。

| 实测客户端 | 原生结果 |
| --- | --- |
| macOS Release `e193f60e09cf917778bb41c05a76d3f675f601350760b33efa5a6c71c401bbfc` | 从原生账号窗口打开真实 AuthKit，回调 HTTP 303。下载后核对原书和两条书签名称，从第二章第 9–10／10 页读回末段。退出进程后从隔离 Keychain 恢复登录，再在原生窗口退出。 |
| Android 15 Pixel 6 Release `94a6bf44aced2c500865ab7b45765d4c2f67d11fd825002f70ef0307546610bb` | 原生按钮打开模拟器内系统 Chrome，真实回调 HTTP 303。回到应用后领取会话，从 Keystore 冷启动恢复，再从账户界面下载原书。新进程打开原生书架并恢复末段，退出后再启动只显示登录入口。 |

独立本地文件和数据库核对两端原书 SHA-256、UTF-16 阅读位置 3311，以及书签 1946、3311 全部一致。线上 D1 确认两个原生设备会话都已撤销。临时书库、构建、模拟器、Keychain、账号、私有原书及测试版本已清理。Windows 首轮实际停在等待授权，GitHub 的就绪行在作业结束后才可下载。iPhone 的 Safari 已启动，测试脚本在读取重装后变更的模拟器容器路径时退出。两端本轮未取得原生在线下载结果。[Windows 首轮作业](https://github.com/matthewdailytools/seareader/actions/runs/48726641846/job/149785646542)

<a id="workos-public-all-four-native"></a>

**Windows、macOS、iPhone、Android 用同一个线上 WorkOS 账号同步（2026-12-11）** 在 `seareader-staging.onlinefreetools.org` 用同一个一次性 WorkOS Staging 账号准备私有测试书架。四个客户端分别从原生账户界面发起真实 AuthKit 登录，各自获得独立的设备会话。四端下载同一份 3,383 字节的《workos-native-harbor》，逐端核对原书 SHA-256 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`、UTF-16 位置 3311 和书签 1946、3311。线上 D1 复核四条独立设备记录均属于同一账号，且退出后全部撤销。未登录下载返回 HTTP 401。

| 原生客户端 | 实测结果 | 验收构建 SHA-256 |
| --- | --- | --- |
| Windows Server 2025 x64 | WPF 原生账户窗口实际打开默认 Edge。用同一请求在隔离 Chrome 完成授权，原生兑换保存 DPAPI 会话，下载原书后核对文件和全部锚点。原生退出清除凭据，重放已撤销会话返回 HTTP 401。 | 便携 ZIP `07e4ef155a08c4b47542c8796f89322d82a025e09909a80f78624a6ef9667599` |
| macOS 26.4.1 arm64 | 原生账户窗口经真实 AuthKit 回调后同步和下载，确认两条书签名称。实际打开第二章第 9–10／10 页读到末段，再在原生窗口退出。 | Release `f7d0cf320016bb99a3a308115c17cbf10d888ec7dd57b65eb4f0089b6d0475de` |
| iPhone 16 Pro，iOS 18.1 | 从原生按钮打开 Safari，借隔离 Chrome 完成同一授权的线上回调。重新启动应用从系统 Keychain 恢复会话，下载并实际打开末段。退出后再启动，确认会话清除。 | 签名模拟器 Debug `12483213a6ebb0fe7477cf41135708961b09892cfa13478672b0155a549085ac` |
| Android 15 Pixel 6 | 模拟器内系统 Chrome 完成实际回调，回应用兑换会话。原生账户窗口从 Keystore 冷启动恢复会话，下载原书，冷启动阅读到末段。退出后再启动只显示登录入口。 | 临时签名 Release APK `1001186469adce650e763fb3767bff1c3a79d4d436149aa3c0dad974e6a9cd0d` |

本轮测试请求显式固定到 0% 流量的 Worker 版本。真实 HTTPS 和线上 D1、私有 R2 均由现有内测资源提供。Windows 用运行编号和尝试次数精准匹配 D1 待授权记录，解决了实时日志未送达造成的首轮等待超时。iPhone 复跑从最新数据容器读取授权文件，解决测试脚本在安装后读取旧路径的问题。临时版本、测试账号及 R2 原书已清理，默认版本继续接收 100% 流量。Windows 作业未发布测试归档。[Windows 通过的作业](https://github.com/matthewdailytools/seareader/actions/runs/48728735788/job/149792619191)

**Windows** 在书库设置中打开原生账号窗口，提供 WorkOS 注册登录、同步书目／进度／书签、处理进度冲突、逐本传输私有原书及撤销设备。会话保存在当前 Windows 用户的 DPAPI 容器。Windows Server 2025 实际运行 `c38842cc` 的 Release 便携包，打开原生账号界面并通过 DPAPI 保存、重开与删除会话。Big5 TXT 锚点和省略引文的 EPUB 章内偏移均通过。模拟协议复现了本机切换到第二账号后可能上传第一账号的进度。后续更改把云端进度、书签和下载原书绑定到来源账号，登录后由用户主动同步。[Windows 桌面首轮验收](https://github.com/matthewdailytools/seareader/actions/runs/48681629367/job/149633716101)

Windows 修订便携包 `ed640f47` 的原生账号探针验证了该问题的修复。第一账号导入的进度、云书签和原书只供该账号同步或手动传输。另一账号仍能同步独立的本地书签，不能覆盖第一账号的进度或移除其云书签。[Windows 桌面复验](https://github.com/matthewdailytools/seareader/actions/runs/48682511037/job/149636741375)

Windows 退出登录现在先清除本机 DPAPI 会话、账号和云端列表，再请求服务器撤销设备。断网时页面显示已在本机退出，并提示无法确认在线会话结束。Windows Server 2025 在私有桌面运行 Release 便携包 `8512eb58`，实际点按退出按钮。以两组模拟 HTTP 响应分别覆盖等待撤销时凭据清除、断网以及成功撤销后界面。三组状态均通过，重开凭据存储无法恢复已退出的会话。[Windows 原生账号复验](https://github.com/matthewdailytools/seareader/actions/runs/48697805608/job/149689407718)

<a id="windows-cloud-bookmark-labels"></a>

**Windows 云书签名称。** 旧版在真实 Worker 接受带名称的书签后，Windows 能读回同一位置，但重开接收端书库时名称缺失。修订版在来源账号的书签记录中保存名称。书签面板显示完整名称的可读文字和原位置，云端改名、清空名称或为旧数据库中的书签补齐名称时保留同一个本机 ID 和原文锚点。本机独立书签保留原记录。另验证过期或其他账号的写入不能更改该名称。[旧版复现](https://github.com/matthewdailytools/seareader/actions/runs/48759811746/job/149896511876)

Windows Server 2025 的私有桌面运行源码 `6b6e20f4` 的 x64 Release 便携包，ZIP SHA-256 为 `02d79f57dc37180aa1a16570ebe523f34092ac1f4fc79363f6472ce36294b671`。两个 WPF 原生账户窗口用合成身份和隔离 HTTPS Worker 完成授权、下载、双向同步和退出。实际读取重开的 SQLite，并从原生书签列表核对日文、繁体中文、阿拉伯文和表情符号标签。下载原书字节、阅读位置和书签锚点均一致。作业通过，测试进程和临时书库已回收。[修订版实测](https://github.com/matthewdailytools/seareader/actions/runs/48762859299/job/149906977867)

<a id="windows-cloud-bookmark-conflicts"></a>

**Windows 云书签冲突和恢复保护。** 在 Windows Server 2025 私有桌面用实际 Worker 删除并恢复书目。旧版 `ffcb1e90` 把先前书签从快照消失当作删除，导致本机书签被移除。修订版按书目版本保存有明确来源的删除记录，保留服务器拒绝的本机变更，退出并重开原生账户窗口后仍可处理。确认前重新核对当前账号、书目版本、本机书签及云端记录。[旧版复现](https://github.com/matthewdailytools/seareader/actions/runs/48765563858/job/149916262062)

修订版从 `8ae716e5` 构建。x64 Release 便携 ZIP SHA-256 为 `cc359872bfc30845f437dc753c20b9da077f30120118a4cfab15b6d8aa12d4f0`。离线队列中的一次添加和一次删除均以原操作 ID 和内容重试，隔离 Worker 对两项明确返回 `book_replaced`。普通同步保留本机书签和待确认记录。实际点按「上传书签」后用新 ID 和当前书目版本提交，保留原本机书签。云端改名后或本机重新添加书签后，过期的删除选择均未提交。再次核对后点按保留云端版本，原行 ID 保持；收到真实删除记录后点按接受删除，只移除所选书签。旧库名称迁移和账号隔离回归也通过。作业通过，测试进程和临时书库已回收。[修订版原生验收](https://github.com/matthewdailytools/seareader/actions/runs/48768313219/job/149925653153)

<a id="windows-native-local-worker-sync"></a>

Windows Server 2025 在私有桌面运行 `14d9dee7` 的 x64 便携包，SHA-256 为 `ab93b9eac519cba7fe09a62624983fbcb180cf2fc287ff535fc46970be7f6e9d`。两套独立书库从实际 WPF 账户按钮发起网页登录，验证等待授权、Worker 回调、设备兑换和同一账号下的两个 DPAPI 凭据。重开账户窗口可用原设备会话重新取书目。身份颁发使用合成测试服务，SeaReader 的 HTTPS Worker、D1 和私有 R2 运行在同一 CI 作业。后续[线上入口测试](#windows-hosted-workos-start)覆盖真实托管页，[四端线上联调](#workos-public-all-four-native)覆盖 Windows 授权回调和设备兑换。

发送端从界面确认上传多语言 TXT。接收端从空书库下载并打开，核对原书 SHA-256 `aba9ae29bd3dd54fcbf278dc5cb9b2aebbd8125970fd70f3f51fa7d27579db50`、UTF-16 阅读进度 24 和书签 46。第二端写入进度 86 和书签 118，第一端从账户窗口同步后保留书签 46、118，并恢复进度 86。两端均通过界面退出并确认凭据文件清除。

首轮功能通过后，浏览器子进程持有临时文件导致清理失败。复跑将私有桌面的探针和子进程纳入本次 Windows Job，在结束时回收所归属的 31 个进程，验收和临时目录清理均通过。Windows 复跑使用 `python -B scripts/with-scratch.py pwsh -File native/tests/Test-PortablePackage.ps1 -Archive <便携包> -VerifyCloudAccount -VerifyCloudWorker`。[Windows 原生与本地 Worker 验收](https://github.com/matthewdailytools/seareader/actions/runs/48711177003/job/149734586661)

<a id="windows-hosted-workos-start"></a>

**Windows 线上 WorkOS 入口（2026-12-11）** Windows Server 2025 在私有桌面运行 `509f9e0a` 的 x64 便携包，归档 SHA-256 为 `da9a31abfbbf248ae487955e9b7ad245e36b7bc04052b891bb93e9e9574098eb`。从真实 WPF 账户窗口点击登录或注册，实际系统 Edge 打开内测服务的原生授权地址，并显示真实 AuthKit 登录表单。原生兑换返回 HTTP 202，随后实际点按取消，回到未登录界面，账户会话文件为空，同步入口未打开。测试没有提交账号密码。验收回收了独立 Job 的 29 个进程及临时浏览器数据。本轮只验证取消流程。Windows 身份兑换和云同步见后续[四端线上联调](#workos-public-all-four-native)。[原生 Windows 与线上 WorkOS 入口](https://github.com/matthewdailytools/seareader/actions/runs/48722343652/job/149771565490)

**macOS** 在书库工具栏打开原生账号窗口。实际启动隔离 Debug 应用，用系统辅助功能核对窗口、WorkOS 按钮及未登录状态。使用本机模型与模拟协议验证 Keychain 会话恢复、重复重试、进度冲突与阅读中延迟覆盖、书签删除、账号隔离及私有原书 SHA-256；明确上传或移除原书时，其他本机图书不会随之上传。Xcode 构建、macOS 常规冒烟及本节点专项通过。

Apple 共享同步代码统一 UTF-32LE 的线上编码名。macOS 读取含图形字符和繁体中文的 UTF-32LE TXT，实际校验 UTF-16 偏移、旧编码名、书签 ID 和拒绝半个代理对。UTF-32BE 保持独立。共享代码通过 iOS 18 模拟器目标类型检查。

<a id="macos-cloud-offline-signout"></a>

**macOS 本机退出登录。** 在 26.4.1（25E253）隔离的原生账户窗口实际点按「退出登录」。旧源码 `ffcb1e90` 已清除测试 Keychain 凭据，但服务器响应被延迟时仍显示旧账户，也无法重新登录。修订后先完成本机退出，再用该次设备凭据请求服务器撤销。断网时界面明确提示本机已退出及服务器会话暂无法确认。本机凭据清除失败时保留账户供用户重试。

修订版实际验证在线和断网两次退出。隔离签名应用 SHA-256 为 `36cc6e671d5fd00e42cb5bb2470ff01d907b01d877cbbe9431ba5f4f712c4cec`。两次均在服务器撤销被阻塞期间清除系统 Keychain，WorkOS 登录入口分别在 0.79 秒和 0.40 秒后可用。结束进程再打开后均保持未登录，隔离 Worker 的 `/me` 对已撤销会话、断网退出的会话及无关会话分别返回 401、200、200。

ARM64 Release 构建、英文及日文资源语法校验和 **165 项**冒烟均通过。新增回归覆盖等待服务器时重新登录、迟到的旧会话响应及本机凭据清除失败。临时应用、隔离凭据、书库和 Worker 均已清理。

<a id="macos-workos-local-storage-retry"></a>

**macOS WorkOS 登录后的本机状态恢复。** 用隔离 SQLite 书库和模拟 WorkOS 服务运行 `native/macos/Tests/smoke.sh`。旧版成功兑换设备会话后，遇到无法解析的同步记录。恢复记录后再次点登录，账户仍无法恢复。修订版提示本机同步状态错误，保留原记录和设备凭据。记录恢复可读后，再次点登录沿用同一设备会话，正常显示已登录，浏览器只启动一次。新增三项断言和原生冒烟均通过。

<a id="macos-cloud-bookmark-conflicts"></a>

**macOS 云书签冲突安全修订。** 旧队列中的书签请求在书目恢复后可能被拒绝。此前界面有时把快照中缺少书签当作云端已删除，用户确认后可能删掉唯一的本机书签。修订版仅在服务器明确返回删除记录时提供「接受云端删除」。云端缺项时可以明确上传本机版本。确认前重新核对账号、书目恢复版本、所见的云端记录和本机书签。

macOS 26.4.1 的 ARM64 Release 构建和英文、日文资源语法校验通过。`native/macos/Tests/smoke.sh` 通过 **156 项**，其中 **14 项**覆盖旧队列重放、旧账本迁移、本机书签 UUID 保持、书目换代、过期选择及真实删除。测试使用隔离书库和模拟 HTTP 传输。首轮后台辅助功能树只返回窗口容器，随后用实际前台窗口复验。

在 macOS 26.4.1（25E253）启动由 `d920d479` 源码构建的隔离测试应用，SHA-256 为 `d4c274a13c34de6fca5bc3d9bd06e8ad6ef826fac6f1b7f8c9a6c2eb77ab9017`。从原生账户窗口实际点按「上传本机书签」，核对测试服务收到当前书目版本、原标签和 UTF-16 位置 14，本机 UUID 保留。另一行收到真实删除事件后显示「接受云端删除」，点按只移除选中的一条书签。两项通过。退出后清理测试应用、独立窗口偏好和临时书库。

**Android** 在设置中打开原生「账号与同步」。Android 15 隔离模拟器实际点按入口，核对 WorkOS 注册登录控件；测试版未签名 APK SHA-256 `24212012a1b04412bbe8c145424da5576c098267eee3cfbd42af13ea92deab29`。模拟协议验证浏览器地址和 PKCE、设备会话兑换、Keystore 冷启动及损坏凭据拒绝。真实书库验证 TXT 续读、书签删除、私有笔记保留、EPUB 章内偏移、PDF 物理页和原书 SHA-256。模拟丢失提交响应后重试的操作 ID 和内容一致。Release 编译、lintVital 和原生测试通过。测试签名包和模拟器数据随临时目录清理。

Android 8 和 Android 15 使用同一隔离 Release 候选 `89c275a27470c6565c02ddca653009d786d68140c794b710073085b7535551fd` 复验 SQLite v30→v31 与两个测试账号来回切换。重开后仍只向当前账号上传可用的本地记录，另一账号的进度、书签和私有原书不会被误同步。允许上传的本地原书仍可手动上传，切回来源账号可继续更新进度。复跑用 `python3 -B native/tests/verify_android_multilingual.py --cloud-account-switch-only`。

Android 15 Pixel 6 的真实 WorkOS 会话在断开模拟器到本地 Worker 的通道后复现了旧版退出失败，结束进程后仍能重新加载旧会话。在同一隔离设备升级到修订版 Release 测试候选 `fd3f5b2316ba8be1482188c095f606dd05d2b3b11f6ef93fff38fca58115f6d7`，断网退出清除本机凭据并提示无法确认在线会话结束，结束进程后只显示登录入口。另用原生仪器让撤销请求保持等待，核对 Keystore 会话清除和账号面板更新，再模拟连接失败。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-offline-sign-out-only`。

Android 修订版保留云书签的名称。旧版实测收到 UTF-16 位置 23 后名称为空。新 Release `fc2669bc0b26e6e405005c7a4a24016580a7a7d1571f5a1ae545d8b75d878dfb` 在 Android 15 隔离模拟器通过 SQLite v30→v32 升级、名称下载及回传、旧书签名称补齐、重开、云端改名或清空，以及同位置书签的跨账号隔离。专项使用合成 HTTPS 响应。另一项原生界面回归从 TXT 的书签列表读到 `QA native bookmark · 舊書籤 · العربية`，移除书签后独立页注仍保留。TXT、EPUB、PDF 的原生书签操作及旧版 SQLite 迁移通过。复跑用 `--cloud-account-switch-only` 和 `--reader-bookmark-controls-only`。

<a id="android-cloud-bookmark-conflicts"></a>

**Android 云端书签冲突。** 「账号与同步」可查看本机和云端版本，再选择保留、删除或上传。冲突记录按账号保留，操作时重新核对两端版本。自动编码书目的首次测试无法确认云端版本，已修复 SQLite 事务中的编码核对。旧队列请求因书目恢复而失效时，保留本机书签，等取得新书目版本后可明确重试。

Android 15 ARM64 Pixel 6 用 Release APK `264e98c426b12b6c8833b46c9074d1f35f89b75459656bb03f33e2d5a0d458cb` 和独立测试包 `bcdd6c98cdca883ed712f3633fc8cdeb108181f4d021c76c0a61b8dfb4bf8e06` 实际点按原生冲突列表和详情。「保留云端」恢复了当前云端标签，「删除云端书签」保留了独立页内笔记。

SQLite 和模拟服务专项退出码为 0，覆盖保留本机、明确的云端删除回执、快照缺失后的手动上传、变化后的过期选择、旧账本兼容、相同操作 ID 的重放及恢复书目后的重试。切到另一账号后使用旧冲突记录时，核对该账号收到零条网络请求。SQLite v30 迁移和 v32 标签隔离也通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-account-switch-only`。构建、测试签名和模拟器已清理。[四端线上 WorkOS 实测](#workos-public-all-four-native)

**iOS／iPadOS** 在原生设置中打开「账户与云同步」。iOS 18.1 的 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 均实测 WorkOS 入口，Release 界面候选 SHA-256 `b35e7623dd39d0f6a7ddbf757099a0c071c8f85ffbbfa42f4ade4a9064f1568e`。后续签名 XCTest 实际读写及清除模拟器 Keychain，用合成 WorkOS 响应验证设备会话和退出。真实本机书库通过 TXT、EPUB、PDF 锚点、原书及书签操作、阅读中延迟覆盖和同机切换账号隔离。测试模拟器和构建目录已清理。

原生账户面板的入口明确显示「使用 WorkOS 登录或注册」。同一 Release 界面候选 `37035e57270d386ab6f0e2c3f1583489ddd38b908ad0af4b1bb5e3fc64ae3107` 在 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 模拟器分别打开「设置」和「账户与云同步」，各检查简体中文、英文和日文的原生按钮名称、可用状态及登录前的面板。打包检查同步校验英文和日文资源。[托管注册实测](website/README.md#本地-workos-登录)

**iPhone → iPad 原生联调** 两台 18.1 模拟器使用同一个真实 WorkOS Staging 账号和上述本地 HTTPS Worker。原生按钮实测打开 Safari 的 WorkOS 登录页。用独立 Chrome 会话接续原生应用发起的同一次授权请求，完成真实回调并由原生应用兑换、保存和冷启动恢复会话。此次会话写入仅调试模拟器可启用的临时沙箱。Safari 独立完成回调与发布包 Keychain 的端到端组合仍待复验。

iPhone 在阅读器跳至样书第二个标题，保存书签并从账户面板上传原书。修订版 iPad 模拟器可执行文件 `4d7650b46f21eaa0a347bd4a39689621e6659dab58be7084b5ece68edf609038` 实际从云端书架下载并打开 `workos-native-harbor`，核对恢复的正文、原书 SHA-256 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`、原文进度 2262 和书签 1946，二者均以 UTF-16 计。云端书名和作者在导入原书时一并保存。普通 Debug 构建另通过本机书库重开、非空作者、重复导入及原书字节的 XCTest。旧 iPad 的下载对照卡在测试按钮定位，未取得旧版导入书名证据。复跑入口为 `python3 -B native/tests/verify_apple_workos.py --root-certificate <本次本地预览根证书>`，需要开发用 WorkOS 账号、运行中的 HTTPS 预览及操作者完成浏览器登录。临时模拟器、证书和构建均随运行清理。

另用独立 iPhone 模拟器复验 Safari 路径。实际账户按钮打开 WorkOS 托管页，测试域邮箱成功输入。自动化未找到可用的继续按钮，也未进入密码页。该次测试账号已删除，模拟器及本地预览已清理。

<a id="apple-workos-safari-native-sync"></a>

**iPhone → iPad 仅用 Safari 的补验（2026-12-11）** 在两台 18.1（22B81）隔离模拟器使用同一真实 WorkOS Staging 测试账号、本地 HTTPS Worker 和实际 D1／R2 接口。分别从 SeaReader 原生账户按钮进入模拟器 Safari，在 AuthKit 托管页完成邮箱、密码和回调。两端测试均捕获 Safari 的成功页，回到应用兑换独立设备会话，结束进程后重新打开账户仍显示已登录。复跑使用 `python3 -B native/tests/verify_apple_workos.py --root-certificate <本次本地预览根证书>`，在两台模拟器的 Safari 中完成登录。

同一 Debug 模拟器可执行文件 SHA-256 `de7b76d5cef687af19fc6981a354f6fe41c75dde110e917beba295e572d48243`。iPhone 在第二个标题写入阅读位置和书签，再上传 TXT 原书。iPad 从空书库同步并下载，核对原书 SHA-256 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`、第二个标题正文、UTF-16 进度 2262 和书签 1946。两端的设备会话写入调试模拟器专用凭据沙箱。测试账号均已删除并确认不存在，模拟器、证书和本地预览已清理。发布包 Keychain 与线上四端联调仍待验收。

**系统 Keychain 复验** 验收脚本现在构建并校验 Xcode 本地签名的模拟器应用，用系统 Keychain 保存独立的测试会话。两台 18.1 模拟器安装可执行文件 `21abb53a4855660c909032ef02656dc3455b811c17980b40b54d2c4c5979a050`，再次经 Safari 登录，回到应用后冷启动恢复会话。iPhone 上传的原书、进度与书签在 iPad 上逐项相同。最后用两端账户界面的退出按钮清除会话，再次结束并重开应用，均只显示登录入口。自动验收将读写结果和 Keychain 退出作为各端必需的检查。Apple 发行签名和实体设备验收仍待完成。

<a id="apple-cloud-compact-navigation-title"></a>

**iPhone 账户页标题** iPhone 16 Pro 的 WorkOS 实测中，英文账户标题在大号导航标题中截断。账户页采用原生行内导航标题后，iPhone SE 第三代（18.1）Release 可执行文件 `99cd2c8d9f0ac01d10a7c869d0c5e8de0ab1800a728e23446501d3be8e2b781c` 在标准和最大辅助字号下通过简中、英文、日文 **6／6** 个组合。逐张从实际画面读回完整标题，点按原生返回后重新进入，并核对三语登录或注册按钮可见、启用且可点按。临时截图、模拟器和编译目录已清理。

同一修订在 iPhone SE 第三代 iOS 26.4（23E244）的 Release 模拟器再次通过 **6／6**。从标准和最大辅助字号的实际截图读回三个完整标题，原生返回、重新进入和三语登录或注册按钮均通过。已安装可执行文件 SHA-256 为 `4ede40006da3213d31785a6a33a38d3521a7dcdae1b04069083ea4e02d7fec6e`。

<a id="apple-cloud-signed-in-devices"></a>

**iPhone 与 iPad 原生设备管理（2026-12-11）** 在「设置 → 账户与云同步 → 已登录设备」可查看设备名称和最近活动。列表标明当前设备，可刷新并确认撤销其他设备的登录。

iPhone SE 第三代 iOS 26.4（最大辅助字号）与 iPad Pro 11 英寸 M4 iPadOS 18.1 使用同一签名模拟器构建，可执行文件 SHA-256 为 `128605a9b323d7ff3e3d10f4b39719e459011f6a2882ed84d68f0dce66c42dcd`。本轮原生界面接入回环地址上的隔离 Worker 与 D1，用测试会话写入各自的系统 Keychain。[四端实际线上 WorkOS 授权](#workos-public-all-four-native)

三个原生界面阶段均通过。iPad 先读到同账号两台设备，识别本机。iPhone 在最大辅助字号下确认撤销按钮至少 44 pt 高，点取消并刷新后，仍可看到 iPad。确认撤销后，只移除了 iPad 的列表项。实际 Worker 的 `/me` 对 iPhone、iPad、另一账号分别返回 HTTP 200、401、200。被撤销的 iPad 冷启动两次均回到 WorkOS 登录入口。`MobileCloudSyncTests` 两项通过，官网认证与 WorkOS 协议共十二项通过。隔离 Worker、会话、构建、报告和模拟器随运行清理。

<a id="apple-cloud-offline-signout"></a>

**iOS 与 iPadOS 本机退出登录。** 点按「退出登录」先从系统 Keychain 清除凭据，移除账户和同步列表，再请求服务器撤销该次设备会话。等待服务器时即可重新登录。断网时提示已在此设备退出及服务器会话暂无法确认。Keychain 清除失败时保留账户，可重试退出。

iPhone SE 第三代（iOS 18.1）实际使用原生账户页，签名模拟器 Debug 可执行文件 SHA-256 为 `5823afed54966e79fc241a211045c0a7cea1d5a9372ec34e70f017935f36a705`。测试传输对两个独立会话分别延迟 16 秒后提交撤销或返回断网错误。两次点按后约 2 秒即恢复可用的 WorkOS 登录入口，关闭应用并再次打开后仍只有登录入口。回环 Worker 和 D1 的 `/me` 对已在线撤销、断网退出及另一账号的会话分别返回 401、200、200。

`MobileCloudSyncTests` **6／6** 通过，覆盖在线和断网退出、等待服务器期间的 Keychain 清除、模拟 Keychain 失败后保留账户、书签冲突及 TXT／EPUB／PDF 锚点。macOS 共用客户端编译及常规冒烟通过。本轮原生退出界面证据来自 iPhone。构建、测试会话、模拟器及主机日志已清理。[四端线上 WorkOS 实测](#workos-public-all-four-native)

以 `bash native/ios/build-ios.sh` 重建本地设备候选。主应用和分享扩展均为 arm64、最低 iOS 18.0，iPhone 和 iPad 的十种系统文档类型与三种界面语言通过校验。IPA 和应用 ZIP 内的 20 个文件逐项一致。归档输出的临时目录已清理。[设备候选包及 SHA-256](#真机验收所用的本地候选包)

<a id="apple-workos-local-storage-retry"></a>

**iOS WorkOS 登录后的本机状态恢复。** 在 iPhone 16 Pro（iOS 18.1）运行 Release XCTest，使用系统 Keychain、隔离书库和模拟 WorkOS 服务。旧版遇到无法解码的同步归属文件或账号记录时提前显示已登录。修订版显示本机同步状态错误，保留原文件和已兑换的凭据，状态恢复可读后沿用同一设备会话，无需再打开浏览器。首次授权、再次点登录和冷启动恢复均已覆盖，确认设备列表在恢复后可用。`MobileCloudSyncTests` 全部 **7／7** 通过，临时构建、书库和模拟器已清理。[macOS 对应回归](#macos-workos-local-storage-retry)

<a id="apple-cloud-bookmark-conflicts"></a>

**Apple 云端书签冲突（2026-12-11）。** 原生账户页显示本机和云端版本。用户可保留任一版本，或确认任一端已有的删除。云端没有该记录时可明确上传本机书签。只有收到真实删除记录才显示「接受云端删除」。提交时重新核对当前书目版本、本机书签和云端版本。原有同步账本继续使用。

iPhone SE 第三代 iOS 18.1 的标准字号隔离运行，两项原生界面测试均通过。签名模拟器构建 `7b21aa6adef1d56fa3929b4c2c835c7cd5b8c11448e1868292faaac4adb43beb` 经系统文件入口导入 TXT，逐字节核对 SHA-256 `f368c395cf710715cae7420e0e135324bac194fb5ee26c9d16622dd74dc927b4`，从账户页上传四条书签。随后用实际回环 Worker 和 D1 的另一测试设备写入不同版本，冷启动回到账户确认本机和云端仍保留各自版本。实际点按保留本机、保留云端、接受云端删除和删除云端书签。最终书库和 Worker 均保留两条指定标签及原文 UTF-16 位置，两条删除均生效，另一账号书签为空，原书字节一致。

`MobileCloudSyncTests` **4／4** 通过，覆盖双端版本更新后放弃旧选择、两端同时删除、旧离线队列被换代书目拒绝后保留本机书签，以及同步读取期间重新添加书签时停止提交旧删除。现有 Worker 同步测试 **7／7** 通过。构建、测试会话、样书及测试设备已清理。

以 `5ea9ea21` 重建本地未签名 arm64 设备候选。主应用和分享扩展最低 iOS 18.0，支持 iPhone 和 iPad，三个界面语言及十种系统文档类型通过打包校验。IPA 和应用 ZIP 各含 20 个逐字节一致的文件，两份归档均通过独立完整性检查。

| 本地设备归档 | SHA-256 |
| --- | --- |
| `release/ios/SeaReader-unsigned.ipa` | `286380a0d8c48e69d97f84bf2af16ff124e1260317d49e932c02775e50b001c2` |
| `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip` | `0ab8a79ec0b83ea23be51459d5d1d8486d665eea7ae0af6a63aa4b9bcb5e340e` |

<a id="android-workos-aab-16kb"></a>

### SYS-02 Android WorkOS 候选的 16 KB 安装及多语言回归（2026-12-11）

从 `64b16669` 的源码快照构建 APK 和 AAB，纳入 WorkOS 原生账户及 SQLite v31 账号隔离。Release lint 通过。两个发布归档的 SHA-256 分别为 `89c275a27470c6565c02ddca653009d786d68140c794b710073085b7535551fd` 和 `8c80c59799ffd6dd477da081ee7ca921ba5647e5f168f31a0ed7769432f972e1`。APK 通过 16 KB ZIP 对齐。Android 15 Pixel 6 ARM64 隔离模拟器实测内存页 16,384 字节，用 bundletool 1.17.2 安装三份拆分包。分包通过 ZIP 对齐，设备端读取的哈希与主机一致。

| 分包 | 实测 SHA-256 |
| --- | --- |
| `base-master_2.apk` | `931655c3814670d72531919a5b964a593262f14f2650e5a2b4afc74c36a7f855` |
| `base-arm64_v8a.apk` | `57b48e5ba7efb96b7669e135a1c1050cae3de2f8f9e3df0663bea63d226df732` |
| `base-xxhdpi.apk` | `95d41ca8421c416a9e7ac3fdbebde5a662f8c69422caf7113b76fdb2eed1b52e` |

经系统文件逐本导入简中、英语、韩文、繁体中文、日文和阿拉伯文 TXT／EPUB，跳到末页后结束进程、移除原件并从书库冷重开，**12／12** 读回末页和末句。繁体 Big5 TXT 第 15／15 页，日文右起竖排 EPUB 第 14／14 页，阿拉伯文 RTL TXT 和 EPUB 分别第 18／18、14／14 页。偶发的辅助功能空树经原测试重试恢复。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <AAB> --bundletool <可执行文件>`。

临时 SDK、镜像、分包、测试证书、模拟器和样书已清理。保留上一候选 `9f656a1c2fa8-1a7abfd9d5c8` 供回退，清理更早候选约 202 MiB。本包的源码时间点早于[独立 SVG 页幅修订](#android-fixed-svg-viewport)。

<a id="android-v32-current-mobile-release"></a>

### SYS-02 Android SQLite v32 候选的 16 KB 多语言与升级回归（2026-12-11）

从 `a80846f3` 构建 SQLite v32 的 Release APK 与 AAB，纳入 WorkOS、断网退出、云书签名称和固定 SVG 修订。APK SHA-256 为 `fc2669bc0b26e6e405005c7a4a24016580a7a7d1571f5a1ae545d8b75d878dfb`，AAB 为 `9a3e5fc4a4147eb1d091addaa8ba483c04b18177bde4bfd89511b7ec46ec1f52`。Release lint 为 0 错误、137 条警告。APK 最低 API 26、目标 API 35，版本 0.1.0（1）。APK 和分包的 ZIP 对齐、AAB 的目标页对齐声明及原生库的 ELF 加载段均通过 16 KB 校验。验收后的本地归档 `fc2669bc0b26-9a3e5fc4a414` 已由发布保留规则清理，当前候选与最近回退候选均已核对。[当前分发候选的 16 KB 复验](#android-talkback-aab-16kb-cold)

在 API 35、16,384 字节内存页的 ARM64 Pixel 6 隔离模拟器，用 bundletool 1.17.2 安装的基础、ARM64 和 xxhdpi 分包在设备端分别核对 SHA-256 `23bd86897f29207a542e66db52cfc6ce91326291f9b8b541a55d9b678d3b91ab`、`4542ad83753a81df66715836093c1dcaae81a2be4fe0f442f4cf67398a1fa154`、`4deb7d0288360b1e2b8193319afca4670df5d27cdc2302c5d6f9a5b173039fd7`。六语种 `TXT／EPUB` 共 12／12 通过系统导入、阅读到末页、结束进程、删除下载原件和冷启动续读。繁体 Big5 TXT 第 15 页，日文右起竖排 EPUB 第 14 页，阿拉伯文 RTL TXT 和 EPUB 分别第 18 页、第 14 页，全部读回末句。

另用同一临时签名，从 v31 回退 APK `89c275a27470-8c80c59799ff` 原地升级至上述 v32 分包，Big5 TXT 第 15 页及书签、日文竖排 EPUB 第 14 页和阿拉伯文 RTL TXT 第 18 页均保留。原生仪器通过 v30→v32 数据库迁移、云书签名称回填和双账号隔离，以及离线退出。在相同 16 KB 候选上，实际 TalkBack 聚焦固定 SVG 页，分别打开两条同引文笔记和高亮；删除一条后，剩余笔记仍能通过单独动作打开。实体设备的读屏语音仍待验收。

同一分包通过固定 SVG 原文选字、系统复制、作者链接与返回、笔记及导出的精确坐标核对。首轮关闭笔记弹窗后即截图，邻近空白像素在同一坐标由 `#FFF9EEC7` 过渡至原稿色 `#FFF8EBBE`。验收改为在三秒内连续两帧命中同一精确像素值，复跑通过。临时 SDK、模拟器、分包和签名已清理。保留 v31 回退包，使用发布规则移除另一份约 202 MiB 的过期候选，复查无可清理项。

<a id="android-v32-tablet-multilingual-and-split"></a>

### SYS-01／SYS-02 Android SQLite v32 候选的平板续读及分屏（2026-12-11）

在 Android 15 API 35 的 ARM64 Pixel Tablet 隔离模拟器，使用 `fc2669bc0b26e6e405005c7a4a24016580a7a7d1571f5a1ae545d8b75d878dfb` 的 Release APK，系统页 4096 字节，横屏 2560×1600 px。运行时安装文件与本轮临时签名副本哈希一致。六语种十二份 TXT／EPUB 各经系统文件导入和跳至末页，随后结束进程、删除导入副本并从书库冷重开。原末页和末句 **12／12** 一致。繁体 Big5 TXT 第 9／9 页，日文竖排 EPUB 第 7–8／8 页，阿拉伯文 RTL TXT 和 EPUB 分别第 11–12／12、9–10／10 页。

另在同配置的新隔离设备用同一 APK 实测与系统「设置」并排。四份重点样书均完成 2560→1270→2560 px 的实际窗口变化。Big5 TXT、日文右起竖排 EPUB 和阿拉伯文 RTL TXT／EPUB 在分屏前后均能从目录读回第二章原文，**4／4**。日文原书第 23 页也在全宽状态核对。日文用例由脚本既有的分隔条重试恢复全宽。复跑分别使用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --cold-only --apk <当前 APK>` 与 `--system-split-only`。两个隔离模拟器、测试签名、样书和构建产物已清理，发布 APK 与 AAB 校验通过。

<a id="apple-workos-multilingual-candidate"></a>

### SYS-02 Apple WorkOS 候选的六语种复验（2026-12-11）

从 `64b16669` 的源码快照构建 arm64 设备候选，最低系统 iOS 18.0。主应用与分享扩展的 20 个文件在 IPA 与应用 ZIP 中逐一匹配，十种系统文档类型通过校验。IPA SHA-256 为 `04362872b8dab80e72d263d77ff29832fbb01ecff19647b30cb45558f0ae815c`，应用 ZIP 为 `035bdaf1a147701c464b80e9726a85848ad3a2c26990366d24f5f9b8be6e99a4`。打包流程现在检查英语和日语的 WorkOS 登录、同步文案。用同一设备构建验证了资源完整时产生两份归档，故意移除日语资源后在发布前失败。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器使用同一源码的 Release 可执行文件 `fde3ec7a00784430091e365eb1587678df629a618caeb91e6fd0c2f1fc2f6a2e`。两端均通过系统入口导入 **12／12** 并比对原件哈希。每份样书均核对开篇、第二章、末页及冷启动续读。iPad 使用双页布局。iPhone 首件阿拉伯文 EPUB 交接中断两次，本轮测试按原有重试恢复。

| 重点样书 | iPhone 冷启动续读 | iPad 冷启动续读 |
| --- | --- | --- |
| 繁体 Big5 TXT | 第 16／16 页 | 第 9–10／10 页 |
| 日文右起竖排 EPUB | 第 16／16 页，原书页码 23 | 第 7–8／8 页，原书页码 23 |
| 阿拉伯文 RTL TXT | 第 20／20 页 | 第 9–10／10 页 |
| 阿拉伯文 RTL EPUB | 第 16／16 页 | 第 7–8／8 页 |

两台模拟器分别通过标准与大字号下三套书库外观的 6 项检查。TXT 薄荷绿和 EPUB 下划线均通过创建、保存、重开、删除及再次重开。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`。中间构建、样书、模拟器及对应日志已清理。本包的源码时间点早于[独立 SVG 笔记修订](#apple-fixed-svg-original-text-note)。

<a id="apple-current-multilingual-release"></a>

### SYS-02 iPhone 与 iPad `a80846f3` 候选的六语种回归（2026-12-11）

从 `a80846f3` 构建设备与模拟器候选，纳入云端下载保留书名和作者的修订。设备归档为 arm64，最低 iOS 18.0，支持 iPhone 和 iPad。两份归档的主应用与分享扩展共 20 个文件逐一比对相同，打包同时校验十种系统文档类型和三种语言的资源。

| 当轮设备归档文件名 | SHA-256 |
| --- | --- |
| `SeaReader-unsigned.ipa` | `b268eca4b95491d5f58a176ae9defb3d29498b76323d3828e09c927dc17a52c6` |
| `SeaReader-iOS-0.1.0-unsigned.app.zip` | `d441b338daa52a34fefb8027e1081a3d5b96169f3db13ec0551d03d3a1a895e6` |

这组 SHA-256 对应当轮构建。[当前设备归档](#真机验收所用的本地候选包)

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1（22B81）隔离模拟器安装同一 Release 可执行文件，SHA-256 为 `c9d36bfed2681f7a5940c2ecba0d4a9e092b2fd813b95077cc0a04e8795f3d44`。两端各 **12／12** 份样书通过原生文件导入、原书 SHA-256 比对、开篇、前后翻页、第二章与末页正文核对。逐本结束进程后，冷重开均恢复原末页和末句。iPad 使用双页布局。

| 重点样书 | iPhone 冷启动续读 | iPad 冷启动续读 |
| --- | --- | --- |
| 繁体 Big5 TXT | 第 16／16 页 | 第 9–10／10 页 |
| 日文右起竖排 EPUB | 第 16／16 页，原书页码 23 | 第 7–8／8 页，原书页码 23 |
| 阿拉伯文 RTL TXT | 第 20／20 页 | 第 9–10／10 页 |
| 阿拉伯文 RTL EPUB | 第 16／16 页 | 第 7–8／8 页 |

两台模拟器各通过标准与最大辅助字号下三套书库外观的六项检查。在 iPhone 英语界面及 iPad 日语界面分别用实际触屏选字，保存 TXT 薄荷绿和 EPUB 下划线，冷启动再次定位，删除后冷启动确认清除。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`。

设备归档为未签名 0.1.0（1）。本轮多语言实测使用 18.1，同一阅读候选的 26.4 复验见下文。签名实体设备仍待验收。临时构建、样书、模拟器及对应主机日志已清理。

<a id="apple-26-4-current-multilingual-release"></a>

### SYS-02 iOS 与 iPadOS 26.4 当前阅读候选的六语种回归（2026-12-11）

源码冻结于 `6fa6b6b0`。iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 26.4（23E244）隔离模拟器安装同一个 arm64 Release，实际可执行文件 SHA-256 为 `dee11c2c667a2b97ff16d7f07ca790a9fa5cf60167bb1212daf362f8ab9ea6f3`。两台各有 **12／12** 份 TXT／EPUB 通过系统文件导入并逐本核对原件 SHA-256，均通过开篇、前后翻页、第二章、末段和结束进程后的冷启动续读。

| 重点样书 | iPhone 冷启动续读 | iPad 冷启动续读 |
| --- | --- | --- |
| 繁体 Big5 TXT | 第 16／16 页 | 第 9–10／10 页 |
| 日文右起竖排 EPUB | 第 16／16 页，原书页码 23 | 第 7–8／8 页，原书页码 23 |
| 阿拉伯文 RTL TXT | 第 20／20 页 | 第 9–10／10 页 |
| 阿拉伯文 RTL EPUB | 第 16／16 页 | 第 7–8／8 页 |

两台各通过三套书库外观在标准和最大辅助字号下的 **6／6** 项检查，并各通过 TXT 薄荷绿和 EPUB 下划线的 **2／2** 项实际触屏选字、保存、冷重开、删除及再次冷重开。iPhone 使用英文界面，iPad 使用日文界面。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，整轮退出码为 0。临时构建、样书、报告、模拟器及其主机日志均已清理。后续账户标题修订另见[紧凑屏验收](#apple-cloud-compact-navigation-title)。

<a id="ipad-26-4-current-system-split"></a>

### SYS-01 iPadOS 26.4 当前候选的系统分屏（2026-12-11）

从 `8f93a498` 构建 Release，在 iPad Pro 11 英寸 M4（iPadOS 26.4，23E244）隔离模拟器安装可执行文件 `d2c1d612c3a3a115d4c1d7789249b9ed27c452d91b2f320b3b1c8688400c1716`。使用系统窗口模式与 Safari 左右并排，四份样书均通过 834→412→834 pt 的实际窗口变化，**4／4**。分屏中从临时目录核对第二章和同一段原文，恢复全宽后停靠目录仍选中第二章，关闭目录再次读回原段。

| 样书 | 与书库副本一致的原书 SHA-256 |
| --- | --- |
| 繁体 Big5 TXT | `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa` |
| 日文右起竖排 EPUB | `1d6ca4b49021d79690b7455c53c5ce75d1ece2a5df282541bc22c835023c1d56` |
| 阿拉伯文 RTL TXT | `d1aab9477081c05da2286ba3d28bb5b3ab5f76ea2610d6e03d1b9f5fdf5a186b` |
| 阿拉伯文 RTL EPUB | `1155074611f3aea5f1ee7836069bdf007ced30c7fdd2dd618fed30018b98dc27` |

首次启动较慢，同一隔离模拟器继续运行并通过，未重启。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only`。模拟器、主机日志、样书和构建均已清理，测试退出码为 0。

<a id="ipad-system-split-max-accessibility-current"></a>

### SYS-01 iPadOS 最大辅助字号的系统分屏

以 `efa718dc` 的阅读器源码构建 Release，在 iPad Pro 11 英寸 M4 模拟器核对系统最大辅助字号，再用系统窗口操作与 Safari 并排。两代系统分别经「文件」导入上表四份样书，逐本比对字节。繁体 Big5 和阿拉伯文 TXT 在窄窗核对第二章的可见标题，在全宽核对开篇。日文竖排 EPUB 和阿拉伯文 RTL EPUB 在两种宽度读到同一原句。逐本从临时目录选择第二章，恢复全宽后核对停靠目录保留选中状态。

| 系统 | 实测宽度与结果 | 通过轮次 Release 可执行文件 SHA-256 |
| --- | --- | --- |
| iPadOS 26.4（23E244） | 834→412→834 pt，4／4，XCTest 311.780 秒 | `380383b0d2cde6e1eb7a7295b90aaab9379bc804a2a28b802c7655642e240ac6` |
| iPadOS 18.1（22B81） | 834→504→834 pt，4／4，XCTest 247.133 秒 | `e5f1e45a2368cfc000ffe2d093a9f111e6b638c444869c3bda9691247c19390e` |

实际画面核对 26.4 日文从右起竖排，以及 18.1 在 Safari 旁的阿拉伯文 RTL 和混排数字。两次画面检查均为原书第 23 页、内部页码 6／10。18.1 首轮完成三本，第四本在系统桌面选 Safari 时图标一度不可点按，未确认 Safari 窗口出现。用原样测试和相同源码新建隔离模拟器后四本均通过。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --system-split-only --maximum-text-size`，用 `--runtime` 选择系统。三台临时模拟器、主机日志、样书、构建和报告已清理。

<a id="android-talkback-english-audio"></a>

### SYS-01 Android TalkBack 英文播报与触摸激活（2026-12-11）

在 Android 15 Google APIs ARM64 Pixel 6 隔离模拟器安装 Release APK `3bebe60f17f70eedf3a23a12eb8087fa34cc2616f13516e743b2f7d94806ff6e` 的测试签名副本 `c890c0802ac68c04b0e80ceb6e0e1c9e23de6357624783fd453f46d658fc0a59`。启用系统 TalkBack `15.0.0.639625893` 及触摸探索，语音引擎为 Google TTS `20240319.00_p0.617183227`。经系统文件选择器导入英语 TXT 和独立 SVG 书页组成的固定版 EPUB，两份样书分别为 `fecad16672ae823d35e12e7676f1393c2fc9d8d8d435f97c3781fd7a5705e569` 与 `dc7b1f619c89ccac101e9eb2c1c223a085c4a23d47c942821804df47fcb0d177`（SHA-256）。

以模拟器触点执行探索、双击和滑动，独立观察程序保持 TalkBack 运行并核对系统焦点。同步使用模拟器音频流录制实际 48 kHz 单声道 PCM，以本机离线语音识别复核录音。静默对照收到 0 个音频包。

| 场景 | 验收结果 |
| --- | --- |
| 英语 TXT 第 1 章 | 触摸探索将焦点从返回按钮移至实际正文。录音 9.892 秒，转录读到「English opening marker. The harbor master writes down the wind direction. Sailors read the notes before the fog reaches the pier.」。 |
| 固定版 EPUB 第 2 页的阅读工具 | 触摸探索聚焦后，3.464 秒录音转录读到「Collapsed, reading tools, button, double-tap.」。系统把两次模拟器触点按压识别为双击，展开工具并显示标注按钮。3.425 秒录音转录读到「Expanded.」。 |
| 固定版 EPUB 第 2 页的页标签 | 向右滑动将焦点移到该页，3.901 秒录音转录读到「Page 2.」。两条 SVG 原文在系统无障碍树中可读回，但触摸探索未聚焦到正文，单独请求正文焦点也未确认焦点转移或录到播报。 |

本轮确认模拟器上的英文 TXT 正文、固定版页标签与工具的语音输出。固定 SVG 正文、其他语种的实际语音与实体设备仍待验收。仅保留验收摘要，模拟器、样书、音频、截图及测试签名随运行清理。[多语言样书生成脚本](native/tests/FormatFeed/multilingual_fixtures.py)

<a id="android-talkback-arabic-audio"></a>

### SYS-01 Android TalkBack 阿拉伯文 RTL 正文播报（2026-12-11）

沿用同一 Android 15 Pixel 6 隔离模拟器、测试签名 APK 与 TalkBack。使用 Google TTS 的系统安装页下载 4.2 MB 阿拉伯语音数据，过程无需登录 Google 账户。引擎报告的本地阿拉伯语音从 0 个增至 5 个。系统界面仍为英语，将文字转语音语言选为阿拉伯语。

经系统文件选择器导入 `ar-rtl.txt`（SHA-256 `d1aab9477081c05da2286ba3d28bb5b3ab5f76ea2610d6e03d1b9f5fdf5a186b`）。第一页按 RTL 显示正文，同段包含拉丁词组和阿拉伯数字。触摸探索从返回按钮实际聚焦原文，24 小时制 15:44:19.723 收到正文焦点事件。同一操作录得 10.925 秒模拟器音频（48 kHz 单声道 PCM，905 个包），离线转录在阿拉伯语播报中确认原文短句「السلام عليكم」及相邻片段「القارب إلى」。转录中的部分词有误差，本项只确认听到的语言和原文片段。

本项覆盖手动选择阿拉伯语的模拟器播报。其余语种、实体设备、自动换语种和拉丁混排词的逐词发音仍待验收。仅保留验收摘要，模拟器语音数据及录音均随运行清理。

<a id="android-fixed-svg-talkback-audio"></a>

### SYS-01／FMT-02 Android TalkBack 朗读固定 SVG 正文（2026-12-11）

Android 15 ARM64 Pixel 6 隔离模拟器（Chromium WebView `124.0.6367.219`，TalkBack `15.0.0.639625893`）。同一仪器在旧发布 APK `3bebe60f17f7…` 上确认原生页码标签把 SVG 正文包进同一无障碍组。修订版 Release APK SHA-256 为 `cb2d185edfc2a65f199646940988e85bf8f54cadfb73e116c37f5883d337e70e`，测试签名副本为 `ac6331415310a73ae37242d16b4b1bda075260238a1bd17d9568fa9ae0bdacb0`。仅对 EPUB 清单声明的独立 SVG，把原生页码、平移和标注动作放到 WebView 的同级节点。原有 SVG 原文、链接、视觉布局及标注坐标沿用原渲染路径。

通过系统文件导入固定版样书 `dc7b1f619c89ccac101e9eb2c1c223a085c4a23d47c942821804df47fcb0d177`，冷开后在原书第 2 页进行实际模拟器触摸探索和左右滑动。直接探索两行录得 4.423 秒及 4.783 秒 48 kHz 单声道音频，离线转录与原句「Harbor lighthouse is lit.」「Northern signal is clear.」一致。左右滑动也分别录到了两条原句。另一次从阅读工具向右滑动录得「Page 2.」。早期先用 UIAutomator 查询再启用 TalkBack 的诊断，以及同一候选的个别初始触摸，只录到界面提示音或短暂静音。通过用例先以原生触点冷开，再绑定 TalkBack 和录音，随后独立查询系统焦点核对原文。

用原生缩放控件设为 230% 后，第 2 页的无障碍节点可执行左右平移，系统滚动事件的 X 坐标从 0 到 771。相同 APK 的 `--talkback-fixed-note-actions-only`、`--fixed-svg-selection-note-only` 与 `--fixed-svg-vertical-decoration-only` 三项原生测试均通过。依次核对同引文两条笔记、单独高亮及删除后剩余操作，选字复制、原文重开、作者链接往返和原书字节，以及日文和繁体中文竖排标记、横排对照和可交换坐标。本轮覆盖模拟器上的英文 SVG 正文播报，实体设备和其他语种的 SVG 实际播报仍待验收。仅保留摘要，模拟器、构建、样书和音频随运行清理。

<a id="android-talkback-aab-16kb-cold"></a>

### SYS-02 Android 固定 SVG 读屏修订版 AAB 的 16 KB 多语言回归（2026-12-11）

Android 15 ARM64 Pixel 6 隔离模拟器（`AE3A.240806.043`，页大小 16,384 字节），从当前 AAB `2195c4d6ca67b62663d10587bd6d29d5372e57f6c03d8080ad899bf7cabde198` 经 Bundletool 1.17.2 生成设备对应的拆分包。安装前通过 16 KB 对齐检查，安装后读回的三个拆分包 SHA-256 与输入一致。

| 拆分包 | 设备读回 SHA-256 |
| --- | --- |
| 基础 | `00ed245c19259f66f3112b03af39b3f69bba4297126245c37967d82fd6fa088d` |
| arm64-v8a | `68945588c33437681de5ae1f25f66dc33261d7d5170e51a0edfd5b59437f1eb3` |
| xxhdpi | `0af10581a9aaf69bd577cee1c05dcdf6fa1a6f289f2b52f9f833f9d27e2a2671` |

六语种的 TXT 和 EPUB 各通过系统「文件」导入并核对开篇、末段。结束应用进程后移除下载原件，从书库用新进程恢复同一末页和原文，**12／12**。退出码为 0，运行后候选 AAB 的校验和一致。

| 样书 | TXT 冷启动末页 | EPUB 冷启动末页 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩文 | 15／15 | 12／12 |
| 繁体中文（TXT 使用 Big5） | 15／15 | 12／12 |
| 日文（EPUB 右起竖排） | 15／15 | 14／14 |
| 阿拉伯文 RTL | 18／18 | 14／14 |

两份阿拉伯文样书均恢复原文末句 `خاتمة سجل الميناء.`。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>`。临时系统镜像、测试签名、拆分包、样书和隔离模拟器已清理。

<a id="android-cloud-bookmark-release"></a>

### Android 云书签冲突修订版发布候选

从 `ed6e6caa` 用 `python3 -B native/android/check.py --package-release` 构建 APK 和 AAB。Release lint、归档完整性、SHA-256 以及 APK 的 `zipalign -c -P 16 4` 均通过。清单声明版本 0.1.0（1）、最低 API 26、目标 API 35。APK 与原生书签冲突专项的输入逐字节一致。发布临时目录已清理。[候选归档及 SHA-256](#真机验收所用的本地候选包)

在 Android 15 ARM64 Pixel 6 隔离模拟器（`AE3A.240806.043`）实测内存页为 16,384 字节。从 AAB `7dc134c6ea70ee5d3b100c5a1a4e05a6e626dd5e9b9b13c6481a66db91e038c3` 以 Bundletool 1.17.2 生成三个设备拆分包，均通过 16 KB ZIP 对齐，安装后从设备读回的 SHA-256 与安装输入一致。

| 拆分包 | 设备读回 SHA-256 |
| --- | --- |
| 基础 | `c6738808475094b4cee21ec0ce93d1be81e5e6e55b288fea9f77adf210e030a6` |
| arm64-v8a | `13b54478f55cf16caef24368094bcacc56da6a74e048ddd343fc0adad0513a92` |
| xxhdpi | `c1ed398a4b52d2e1b6e1412ad9538028b906b0610e38c37ba6b670af15e2cf9c` |

从系统「文件」逐本导入并核对正文。读到末页后结束应用、移除下载原件，再从书库冷启动，恢复同一末页和原文，**12／12**。日文 EPUB 恢复右起竖排末页及 `日本語の読み終わり。`，两份阿拉伯文恢复 `خاتمة سجل الميناء.`。

| 样书 | TXT 冷启动末页 | EPUB 冷启动末页 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩文 | 15／15 | 12／12 |
| 繁体中文（TXT 使用 Big5） | 15／15 | 12／12 |
| 日文（EPUB 右起竖排） | 15／15 | 14／14 |
| 阿拉伯文 RTL | 18／18 | 14／14 |

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <待测 AAB> --bundletool <可执行文件>`。验收退出码为 0。临时 SDK、系统镜像、签名、拆分包、样书、模拟器和辅助进程已清理，发布 APK 与 AAB 再次通过清单校验。验收后的通用清理移除了过期候选。发布后续固定版 EPUB 修订时，分别回收了约 202 MiB 的 `cb2d185edfc2-2195c4d6ca67` 和本节使用的 `264e98c426b1-7dc134c6ea70`。第二次清理前核对当前包 `bfea38400991-1482d4401835` 及回退包 `4b652c6f0a07-327ba26628ad` 的清单，两份 APK 和两份 AAB 均通过；再次预览没有可清理候选。

<a id="macos-authored-epub-rtl-paragraphs"></a>

### FMT-02 macOS 保留 EPUB 原书的段落方向（2026-12-11）

macOS 26.4.1 的 arm64 Release 原生窗口实测，旧版将含拉丁词开头的 `dir="rtl"` 段落按自然方向置左。系统无障碍树读取实际字形范围，两段首词在窗口内的横坐标都为 410.5。修订后按原稿方向为分页和正文赋予相同段落属性，右起段首词移至 676.3，相邻左起段仍为 410.5。原文锚点仍按 UTF-16 定位。

修订版同一 arm64 Release 可执行文件 `aae0c3b5dc7c0697beb7b8f0e25c48da02002f9ce256431fde5993854545b01e` 通过六语种十二份 TXT／EPUB 的原生窗口入库、实际字节核对、翻页、第二章、末段和冷启动恢复。可用 `python3 -B native/macos/Tests/Window/reader_window.py --case rtl-paragraphs` 和 `--case multilingual` 复跑。

<a id="macos-txt-rtl-continuation"></a>

### FMT-01 macOS 右起 TXT 段落跨页续读（2026-12-11）

同一阿拉伯文段落跨页且续页从拉丁词开始时，旧版按续页文本重新判断方向，将该段和相邻 LTR 对照都放在 x=410.5。修订版按完整源段的方向处理续页，原生窗口字形范围的横坐标为 659.1，相邻 LTR 段保持 410.5。长 TXT 的分页与显示共用该方向判断，UTF-16 续读锚点沿用原文。

macOS 26.4.1 在同一 arm64 签名 Release 可执行文件 `72c91252d2c26dd3625a7f78cad4c1f25b3b01e997c5f3709737b10ef72ba2d7` 上通过 TXT 与 EPUB 方向对照 2／2，六语种十二份原生样书的入库 SHA-256、逐页正文、末段及退出重开也通过。繁体 Big5 TXT 恢复第 13／13 页，日文竖排 EPUB 恢复第二章第 7／7 页，阿拉伯文 TXT 和 EPUB 分别恢复第 13／13、8／8 页。原生冒烟另通过长 TXT 的 CRLF、emoji 及末页。各次临时构建和样书已清理。

<a id="apple-fixed-search-multilingual-fe0035a0"></a>

### FMT-01／FMT-02 iPhone 与 iPad 固定搜索候选的六语种完整回归（2026-12-11）

以 `fe0035a0` 的生产源码构建同一个 Release，可执行文件 SHA-256 为 `8640574fe3d3190c0de5d432b866b08c4942f4bb48a91975803eff4488c3e2f8`。该源码与上一轮 `244a1409` 的固定版精确搜索设备候选一致。在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 系统分别经系统文件入口导入十二份样书，逐一核对入库原件哈希。两端各 **12／12** 完成开篇、章节跳转、末段和冷启动续读，iPad 使用双页布局。

| 重点样书 | iPhone 冷启动恢复 | iPad 冷启动恢复 |
| --- | --- | --- |
| 繁体 Big5 TXT | 第 16／16 页 | 第 9–10／10 页 |
| 日文右起竖排 EPUB | 第 16／16 页，原书第 23 页 | 第 7–8／8 页，原书第 23 页 |
| 阿拉伯文 RTL TXT | 第 20／20 页 | 第 9–10／10 页 |
| 阿拉伯文 RTL EPUB | 第 16／16 页 | 第 7–8／8 页 |

两端通过标准与最大辅助字号下三套书库外观和导入取消操作。iPhone 英语界面、iPad 日语界面各通过薄荷色 TXT 和下划线 EPUB 的触屏选字、保存、冷重开、删除和再次冷重开。iPhone 导入阿拉伯文 EPUB 时系统交接中断一次，既有恢复流程成功接续。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，整轮退出码为 0，两个隔离模拟器、主机日志、样书及构建均已清理。新一轮设备候选的相邻搜索变化另有 [iPhone 与 iPad 专项实测](#apple-reader-adjacent-find-matches)。

<a id="macos-checked-local-original-multilingual"></a>

### FMT-01／FMT-02 macOS 移除导入副本后的十二份样书续读（2026-12-11）

macOS 26.4.1 Apple Silicon 的临时原生 arm64 Release 以 `fe0035a0` 的生产源码构建，可执行文件 SHA-256 为 `2d04f58f87388aabaecbf397443c3fab786c48c27b5fbb7bf4e1341befac2fa7`。六种语言十二份 TXT／EPUB 逐本通过系统入口导入，在实际阅读窗核对开篇、前后翻页、第二章原文和末段。逐本关闭并终止应用，校验书库私有原件的 SHA-256，再移除本轮用来导入的副本。重新启动后，从「全部书籍」打开同一书目，十二份均恢复同一末页和原文，库内仍各有一份内容一致的原件。繁体 Big5 TXT 恢复第 18／18 页，日文竖排 EPUB 恢复第二章第 8／8 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 18／18、14／14 页。

首轮验收从首页续读卡打开末页书目时未找到对应卡片，改用实际书库的书目控件后完整通过。复跑入口为 `native/macos/Tests/Window/reader_window.py <临时 Release 应用> <生成的样书目录> --case multilingual`。构建、书库、输入副本以及本轮在系统临时目录产生的窗口状态已清理。

<a id="macos-fixed-epub-windows-geometry"></a>

### RD-04 macOS 固定版 EPUB 矩形标注显示与往返（2026-12-11）

旧版两次导入同一份有效 Windows v1 矩形高亮后能准确匹配原书，只保存一条无法定位的交换记录，实际阅读器无可见标注。修订后，从导入入口和冷启动打开原书两条路径恢复可确认的旧标注，同一物理页、不同矩形的同引文仍可分别显示。无效矩形继续保留原始交换数据。

同一生产源码的 macOS 26.4.1 原生测试窗口在 640×1800 固定 XHTML 实测琥珀、薄荷、淡紫、下划线及无填色笔记。实际从标注面板跳转，跨物理页及同页长版面上的返回与前进均恢复各自视口。冷启动后再次核对位置，实际点按无填色标注区域内作者链接仍生效。外框一致且 `viewBox` 原点非零的独立 SVG 通过薄荷色绘制。重新导出保留原稿哈希、原始坐标、引文、笔记和样式。标准 Mac 原生冒烟一并通过。

另用真实 WKWebView 对照了 `width=320 height=450 viewBox="12 34 640 900"` 的 SVG。两个视口比例一致，但同一文字矩形由归一化坐标约 `(0.25, 0.218)` 变为 `(0.125, 0.109)`。交换记录缺少导出端的参考视口，遇到两种物理外框有差异的独立 SVG 时原样保留标注。窗口取证按实际原生窗口尺寸匹配，避开了系统台前调度缩略图。临时书库、窗口、截图、构建及系统窗口状态已清理。

<a id="windows-workos-multilingual-release"></a>

### FMT-01／FMT-02 Windows 最新同步源码的十二份样书（2026-12-11）

源码 `a80846f3` 的 Windows x64 Release 便携包 SHA-256 为 `15d7dda49ff6fde0a61439ecf6955a1d51766fe0d499aca8f810615868bfabf5`。Windows Server 2025 的托管私有桌面实际启动原生窗口，六语种十二份 TXT／EPUB 全部核对开篇、第二章、末段和重启续读。另验短篇 Big5 与 GB18030 自动识别、Big5 别名和 Android UTF-32 原文锚点。两份混排日文 EPUB 以 WebView2 的实际列位置、注音及直立数字核对竖排翻页，横排章节也各自通过前后翻页。样书、解包和临时书库清理检查通过。[Windows 原生多语言验收](https://github.com/matthewdailytools/seareader/actions/runs/48703105557/job/149707425413)

<a id="windows-current-multilingual-fe0035a0"></a>

### FMT-01／FMT-02 Windows 云书签修订后的十二份样书（2026-12-11）

在 Windows Server 2025 的私有桌面解包并启动 WPF／WebView2 Release 便携包，六语种十二份 TXT／EPUB 均通过开篇、第二章、末段和重开续读。短篇繁体中文 Big5 编码自动识别，重开恢复原文，Big-5、CP950 与 Windows-950 别名均通过。日文右起竖排通过注音、直立数字、双向页缘和同页同滚动位置恢复，两种横竖混排顺序均复核。阿拉伯文验证原生 RTL 顺序、WPF 字形、`٣١` 与 `۳۱` 跳页、三种阅读区尺寸及 EPUB 的 UTF-16 原文位置 4300。

验收专用提交 `6ef3b2e8` 与应用候选 `fe0035a0` 的 Git 源码树逐字节一致。工具核对 x64 便携包 185,001,599 字节，SHA-256 为 `68d8a39cf7c9fdc57625c043bc049d704d1bcda84aa0ae8fb6d48fb20e2c7cb7`。无效归档退出与十二份样书正常验收均通过临时目录清理检查。[Windows Actions 验收](https://github.com/matthewdailytools/seareader/actions/runs/48776457850/job/149953468454)

<a id="apple-fixed-epub-preview-search-checkpoint"></a>

### SRC-02 iPhone 与 iPad 下载预览恢复固定版 EPUB 的搜索高亮（2026-12-11）

从本机 RSS 下载含独立 SVG 的两页固定版 EPUB。旧版 `a59884d9` 能在三处命中绘制高亮，结束进程后打开同一预览时能恢复第二页，原来的高亮消失。修订版在 iPhone 16 Pro（iOS 26.4）和 iPad Pro 11 英寸 M4（iPadOS 18.1）的原生 Release 实测，通过正文像素核对当前命中、同页和跨页的逐次「返回原位」，直至回到没有高亮的开篇。之后实际点按原书链接并返回。主动关闭预览后再次启动，下载原件仍在，独立书库保持为空。

两台模拟器使用同一 Release 可执行文件 `439dee52d068315fbc5764232a74e4fdc2f66279f223bcfdd0f8346531633252`，下载原件 SHA-256 为 `0727a3acc9a79053a9660c94bc7e3a7032134b6adc30a6845662d478218a6339`。固定版 EPUB 范围、旧版检查点、PDF 搜索视口和 TXT 续读的四项模型用例在 iPadOS 18.1 全部通过。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --fixed-epub-preview-search-only`，分别追加 `--device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 和 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`。构建、样书、书库和五台隔离模拟器均已清理。

<a id="android-reader-adjacent-find-matches"></a>

### RD-02 Android 阅读器的上一处与下一处匹配（2026-12-11）

从查找结果定位到明确的原文后，Android 原生阅读工具显示「上一处匹配」和「下一处匹配」。首尾停住，阅读器可继续加载后续结果。OCR 项仍可从结果列表单独打开。点「返回原位」逐次恢复原文位置和当时的高亮，换搜索词后使用新结果。

Android 15 Pixel 6 的 Release 仪器测试使用与本地未签名 APK 逐字节一致的输入 `6cd4d1fa60b2021abf36835585016c0f95e20b64929831331c98c5fc10e14ac9`。旧候选从结果列表打开独立 SVG 的第二处命中时，原生阅读器没有下一处匹配按钮。修订版实测固定 XHTML、独立 SVG、流式 EPUB 和 TXT。固定版测试从第二处到第一、第二、第三处，核对同页两处高亮、跨页坐标、首尾按钮、230% 缩放、逐次返回和已有高亮冷启动。流式 EPUB 实测跨批次第 250 与 251 处双向跳转、中间 OCR 项、UTF-16 原文范围和更换查询。

溢出的插图使样书封面实际视口变为约 696×979，原稿声明为 640×900。实际查找仍落在原稿页，坐标校验保留页级定位。将合成夹具的插图限制在原稿声明范围后，正向、反向和从列表直接打开都通过了原文高亮核对。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone`，分别追加 `--fixed-epub-selection-note-only`、`--fixed-svg-selection-note-only` 和 `--reader-find-continuity-only`。临时签名、构建、书库和模拟器已清理。

<a id="android-adjacent-find-16k-release"></a>

### FMT-01／FMT-02 Android 相邻搜索候选在 16 KB 环境的续读回归（2026-12-11）

同一份发布 AAB `9bb8842466d80d345e9be6011c32e3460157b9759fe1c90d737a0046b898959d` 用 Bundletool 1.17.2 在两台隔离 Android 15 Pixel 6 模拟器提取、安装并回读基础包、arm64 和 xxhdpi 拆分包。每台实际页大小为 16,384 字节。从系统「文件」导入，结束应用并移除导入副本后，从书库冷启动逐一核对末页和原文。

首轮简体中文、英语、韩文、繁体中文的 TXT／EPUB 及日文 TXT 共九份通过。日文竖排 EPUB 到达第二章第 14／14 页后，自动化未在界面树取得末段标记。用相同 AAB 和未修改的夹具重新安装，仅复跑日文及阿拉伯文四份，结果 **4／4**。日文 TXT 和竖排 EPUB 分别恢复第 15／15、14／14 页及 `日本語の読み終わり。`。阿拉伯文 RTL TXT 和 EPUB 分别恢复第 18／18、14／14 页及 `خاتمة سجل الميناء.`。繁体 Big5 TXT 首轮恢复第 14／14 页及 `繁體中文舊編碼終點。`，繁体 EPUB 恢复第 11／11 页。两次合计覆盖 **12／12**。

复跑入口为 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <AAB> --bundletool <可执行文件>`。两次的系统镜像、签名、拆分包、样书和模拟器均已清理。通用清理移除约 202 MiB 的过期候选 `bfea38400991-1482d4401835`，当前候选及上一回退候选的四份归档均通过清单校验，再次预览无可清理项。

<a id="windows-android-fixed-epub-annotation-roundtrip"></a>

### RD-04 Windows 绘制 Android 导出的固定版 EPUB 高亮（2026-12-11）

Android 15 从原生「阅读数据交换」和系统「文件」导出高亮数据。固定 XHTML 原书 SHA-256 为 `203b04985367aee8aa6f82d90d6cbf4bdbb8fd360cbeed6fc18b1f6b6f7c025b`。Windows 旧版成功识别原稿和导入标注，但 WebView2 在用隐藏窗口创建首次渲染控制器时返回 `0x80070578`。修订版使用实际 WPF 阅读窗的句柄创建离屏合成控制器，再将原稿位图交给原生阅读器。[Windows 首帧失败作业](https://github.com/matthewdailytools/seareader/actions/runs/48798120854/job/150028579986) · [Microsoft WebView2 合成控制器](https://learn.microsoft.com/en-us/dotnet/api/microsoft.web.webview2.core.corewebview2environment.createcorewebview2compositioncontrollerasync?view=webview2-dotnet-1.0.4255-prerelease)

Windows Server 2025 私有桌面实测 Release 便携包 SHA-256 `12f965360f2af485dbbe1968df3e99cf161503ac789670473299e75d7dc8df6b`。验收分支保留 Android 原始 JSON 的 LF 换行，逐字节校验 SHA-256 `32e2e2bd953688cf6f94a2deb303f96a8df1dce37baba43a752b527ae4363986`。实际从标注面板跳至第 2 页，核对 `BeaconMark` 字形与保存矩形重叠、矩形内薄荷色和无高亮的页边。两页的原稿像素也通过核对。返回第 1 页并关闭重开后，重复导入仍只有一条对应标注。重新导出保留原书哈希、矩形、引文、空笔记与样式。验收临时目录清理通过。[Windows 逐字节输入、绘制及往返验收](https://github.com/matthewdailytools/seareader/actions/runs/48801191788/job/150039357326)

<a id="android-catalog-http-charset"></a>

### SRC-01 Android 书源目录按 HTTP 声明读取 Big5（2026-12-11）

旧候选 `6cd4d1fa…` 的原生书源页收到 HTTP 200 的 Big5 RSS，目录名、书名和下载按钮出现乱码。修订版先用 XML 文件的 BOM，其次使用 HTTP 声明中可识别的字符集，其余交给解析器自动识别。带引号的 Big5 声明可用于没有 XML 编码声明的目录。[XML 编码优先级](https://www.rfc-editor.org/rfc/rfc7303.html#section-3.2)

Android 15 Pixel 6 的 Release APK `518940f98328da7c30974e4506362ae21aa643780ae13e887d582e8ae3e350dc` 在原生界面通过 **4／4**。Big5 目录、书名及下载按钮正确显示，实际下载 Big5 TXT 后预览、正式入库、移除队列副本并冷启动重开。库内原件 SHA-256 为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`。另通过 UTF-8 BOM 与 Big5 HTTP 声明冲突、普通 OPDS 及不可识别的 HTTP 字符集回退至 XML 声明三项对照。Release lint 通过，临时服务、构建、样书和模拟器已清理。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --catalog-download-formats-only`。

<a id="android-workos-local-sync-recovery"></a>

### Android WorkOS 会话与本机同步记录恢复（2026-12-11）

旧版原生账户窗口在本机同步记录损坏时未给出存储错误。Android 15 Pixel 6 实际安装修订 Release APK `09fae477d666cca3ebde58c900fa652c308d059b0c5fcdceb0eaae9c2c174d45`，使用模拟传输和真实 Android Keystore。冷打开面板时显示本机存储错误，恢复记录可读后再次点登录，恢复同一设备并显示同步入口。已登录时同步记录再次损坏，界面显示相同错误并允许重试。整个恢复过程的损坏记录和加密凭据均保留原字节，没有发出新的 WorkOS 请求。离线退出也通过，先清除凭据再请求服务器撤销。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-offline-sign-out-only`，临时构建和模拟器已清理。

<a id="apple-fixed-epub-translation-selection"></a>

### RD-04 iPhone 与 iPad 固定版 EPUB 选词进入翻译（2026-12-11）

iPadOS 18.1 的旧版 Release `5778f746…` 能在固定 XHTML 和独立 SVG 原稿第 2 页长按选中并复制 `HarborArchive`，选区菜单没有翻译入口。修订版从原生选区菜单打开已有的翻译面板，逐字核对输入为 `HarborArchive`，关闭后仍在原书第 2 页。带出处复制、原稿链接、同页多处查找、缩放平移后的回跳及暂时标记清除也通过。原书字节与入库前一致。

同一个 Release 模拟器可执行文件 `686c5e0a1c218f897a8449669fb3f36a1d9539344051ab45fac30c7ca73099b5` 在 iPad Pro 11 英寸 M4（iPadOS 18.1）和 iPhone 16 Pro（iOS 26.4）各通过 **2／2** 项原生 XCTest、**14／14** 个阶段标记。iPhone 首轮原生滑杆为 247%，超过旧测试的 245% 上限。扩大测试容差后，同一可执行文件通过，像素、原文位置及交互中倍率保持的断言继续生效。本轮验收覆盖原文交接，系统翻译模型下载、译文与断网使用仍待实测。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --fixed-epub-selection-only`，分别追加 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 和 `--device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。模拟器、样书、构建和日志已清理。

<a id="windows-fixed-epub-cloud-viewport"></a>

### RD-02 Windows 同步固定版 EPUB 连续滚动页码（2026-12-11）

Windows 连续滚动可保存固定版 EPUB 的物理页及页内视口。旧版同步在本机保存 `native-page-view` 时遗漏了该位置。修订版将它与旧式纯数字页码映射为同一个云端 EPUB 原文锚点。另一端传来同页进度时，保留本机页内视口。另一端翻到新页后，可同步到新页续读。

Windows Server 2025 实测 x64 Release 便携包 `27e940ae5b178cfdef1a9eeffa409970d2493e57f7e5728ba1da0a4a0aae7f46`。用原生应用的 SQLite 书库导入三页固定版 EPUB，分别读取带非零视口的第 2 页与旧数字页码，通过实际客户端同步逻辑处理模拟的同页和第 3 页进度，再从书库读回。三项均通过，另通过 DPAPI、Big5 TXT 定位、EPUB 章内偏移和跨账号隔离。临时目录已清理。[Windows 书库验收](https://github.com/matthewdailytools/seareader/actions/runs/48808619075/job/150065708995)

随后在私有桌面使用 x64 Release 便携包 `4068d9047294ed0f304cc32af45d8291269e7c6c9c1cec1ccf8cbaa1a45d8dbc` 打开三个真实 WPF 阅读窗口。实际绘制的第 2 页视口偏移为 0.3750，关窗后原样保存。用模拟传输收到同页进度后，重开仍是同一张原稿和偏移，书库记录逐字节相同。收到第 3 页进度后，重开的阅读窗显示第 3 页原稿，偏移为 0.0000，退出后从数据库可以读回该页。三次都核对原稿像素、可见视口和持久化位置。线上专项复验仍待完成。临时目录已清理，GitHub 保留作业日志。[Windows 阅读窗验收](https://github.com/matthewdailytools/seareader/actions/runs/48811499962/job/150075763008)

<a id="android-catalog-cloud-release-16k"></a>

### FMT-01／FMT-02 Android Big5 书源与账户修订版的 16 KB 分发验收（2026-12-11）

用 Bundletool 1.17.2 将发布 AAB `f7400749262eec4dfe60266201d57c234492b3988ceefbc3a6e223d865a82de1` 安装到隔离的 Android 15 Pixel 6。逐一回读基础、arm64 与 xxhdpi 拆分包核对字节，实际页大小为 16,384。先测试日文、阿拉伯文和繁体中文，再测其余三语种，样书内容沿用同一生成器。十二份均通过系统「文件」导入、正文末段、移除导入副本和冷启动续读，整轮退出码为 0。

| 样书 | TXT 冷启动末页 | EPUB 冷启动末页 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩文 | 15／15 | 12／12 |
| 繁体中文（TXT 使用 Big5） | 15／15 | 12／12 |
| 日文（EPUB 右起竖排） | 15／15 | 14／14 |
| 阿拉伯文 RTL | 18／18 | 14／14 |

发布 APK `518940f98328da7c30974e4506362ae21aa643780ae13e887d582e8ae3e350dc` 在另一台 Android 15 隔离模拟器通过账户恢复、离线退出、跨账号隔离与书签冲突实测。两份发布包、8 份原生库与回退包对照、APK 对齐及 Release lint 均已校验。构建、模拟器、临时 SDK 和测试签名已清理。通用清理回收过期候选 `a68bc72d1000-b00a51088bd5` 约 202 MiB，当前及回退候选均通过 SHA-256 清单校验。

<a id="apple-catalog-http-big5"></a>

### SRC-01 Apple 书源目录读取 HTTP 声明的 Big5（2026-12-11）

旧版 macOS 共用加载器收到真实 HTTP 200 的 Big5 RSS 后，XML 解析器按 UTF-8 读取并停止。修订版按 BOM、可识别的 HTTP 字符集和 XML 声明的顺序处理，支持带引号及转义字符的 HTTP 参数。转码时同步更新声明。macOS 的原生冒烟通过 Big5 目录及条目、下载和重开后正文与原件字节，还覆盖 HTTP 编码与内嵌声明冲突、UTF-8 BOM 更高优先级及未知字符集回退。[编码优先级](https://www.rfc-editor.org/rfc/rfc7303.html#section-3.2)

iPhone 16 Pro 和 iPad Pro 11 英寸 M4（18.1）用同一 Release 可执行文件 `744eb0f55a02996917c3ea4fb84ce1b4867efe8c779a1463a2af6faade7c7be6` 实际订阅 Big5 RSS。原生目录和书架显示「舊藏目錄」及「潮汐筆記」。两端从返回通用二进制类型的 `.html` 地址下载 Big5 TXT，加入书库后清除已完成下载。冷启动读回原末段及末页，iPhone 为第 16／16 页、iPad 为第 8／8 页。两端各保留一份原件，SHA-256 同为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`。复跑用 `python3 -B native/tests/verify_apple_big5_rss.py --device iphone --device ipad --html-endpoint`。临时服务、构建、书库、测试模拟器及日志已清理。

<a id="android-fixed-epub-translation-selection"></a>

### RD-04 Android 固定版 EPUB 选词翻译与下载预览（2026-12-11）

旧版 Android 15 Pixel 6 在固定版 EPUB 的原稿页可选字和复制，系统浮动选区菜单缺少翻译。修订 Release APK `042ffff86a3ea70ec5bc9ac40305413160ef5e1bd9ee5a21a4cf592a753893d2` 用同一套选区取词逻辑接入原生翻译面板。固定 XHTML 和独立 SVG 的第 2 页均实测从系统浮动选区菜单打开翻译，输入框只含选中的 `HarborArchive`，关闭后仍在第 2／2 页。复制与出处、相邻查找、标注、原书链接和片段回跳均通过，XHTML 在另一进程冷启动后恢复原标注。

同一 APK 用系统 DownloadManager 从回环 HTTP 实际下载固定 EPUB。从「下载」打开预览，在第 2 页选中 `Ledger` 进入原生翻译面板，关闭后仍回到第 2／2 页，书库没有新增记录。原稿测试脚本未改变页内颜色标记，验证预览执行应用自身的选区查询时仍限制出版物脚本。测试覆盖选中文字到界面的交接，译文及模型下载待验。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone`，分别追加 `--fixed-epub-selection-note-only` 和 `--fixed-svg-selection-note-only`。Release lint 通过，临时服务、样书、模拟器和构建已清理。

<a id="android-fixed-translation-release-16k"></a>

### FMT-01／FMT-02 Android 选词翻译候选的 16 KB 分发验收（2026-12-12）

用 Bundletool 1.17.2 将 AAB `04d45e71eb125d97b244e049255c285693ef4c755e9bcf5cae2dda7443427780` 生成并安装为基础、arm64 和 xxhdpi 拆分包，逐个核对设备上安装文件的 SHA-256。Android 15 Pixel 6 隔离模拟器的运行时页大小为 16,384 字节。用系统文件入口逐本导入，删去下载目录副本并冷启动后核对末页和正文，十二份样书全部通过，命令退出码为 0。

| 语种 | TXT 冷启动末页 | EPUB 冷启动末页 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩文 | 15／15 | 12／12 |
| 繁体中文（TXT 为 Big5） | 15／15 | 12／12 |
| 日文（EPUB 右起竖排） | 15／15 | 14／14 |
| 阿拉伯文 RTL | 18／18 | 14／14 |

本地 APK 和 AAB 已通过归档校验，内含八份原生库，与上一候选逐份 SHA-256 相同。APK 通过 16 KB ZIP 对齐。模拟器、SDK 临时副本、样书、构建和测试签名已清理。通用清理回收过期候选 `6cd4d1fa60b2-9bb8842466d8` 约 202 MiB，当前候选及回退候选的 SHA-256 清单均已验证。

<a id="android-fixed-translation-tablet-system-split"></a>

### SYS-01 Android 选词翻译候选的平板系统分屏（2026-12-12）

Android 15 Pixel Tablet（API 35，arm64，4 KB 运行时页）从系统「文件」导入四本样书。发布候选 APK SHA-256 为 `042ffff86a3ea70ec5bc9ac40305413160ef5e1bd9ee5a21a4cf592a753893d2`，测试签名版的安装文件与主机副本一致。在系统最近任务与「设置」配对分屏，再实际拖动系统分隔条，SeaReader 可用宽度由 2560 px 变为 1270 px，最后回到 2560 px。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 与 EPUB 均保留第二章锚点，**4／4** 通过。日文另核对原书页标 23，以及尺寸变化前后可见原段的重叠。

首轮在阿拉伯文 TXT 进入分屏前未等到「设置」成为配对窗口。用独立模拟器和同一候选复跑，四本均通过，退出码为 0。本轮覆盖系统分屏与窗口宽度往返。冷启动续读见[分发验收](#android-fixed-translation-release-16k)。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk <当前 APK>`。两个隔离模拟器、测试签名、临时样书及构建均已清理。

<a id="apple-fixed-epub-fragment-bookmark-exchange"></a>

### SYS-02 Apple 固定版 EPUB 原稿页书签往返（2026-12-12）

iPhone 18.1 模拟器的原生 XCTest 在旧版 `80c3d711` 复现了固定版 EPUB 的非零页内偏移书签丢失。进度已导出为物理第 2 页，书签和页备注均被省略。修订版通过 **2／2** 项模型测试。Windows v1 交换记录使用物理页，重复合并保留原有书签 ID 和页内位置。遇到同页多条不同备注时，保留原有本机记录。导出优先使用页首已有的备注，将同页其余无法表达的不同备注计入省略数。

iPad Pro 11 英寸 M4 在 iPadOS 18.1 用 Release 可执行文件 `27fd7a85c512a39864de73be9049ccf962ac432b35042cb89a5c9bf9381629eb` 通过 **2／2** 项原生界面测试及 **7／7** 个阶段。专项预置两条原稿批注，在阅读器中编辑薄荷色批注，并验证着色、无高亮样式、原稿链接和连续滚动返回。再从印刷页标 27 跳到物理第 2 页的原文片段，新建书签。冷启动从系统「文件」完成导出，验收备份 SHA-256 `aefa8a89115edc756c934ae0e3a5c56241c567d2fe9629d52bf308e9bfd87440`，进度和书签均为 `2`。

重新安装应用并仅放入原书，从系统「文件」导入同一份备份并合并。原生阅读器恢复第 2 页，书签可跳回该页。再次查看薄荷色批注时核对原区域和相邻未着色纸面。两条批注位置、矩形、引文、笔记和样式均从库中核对，原书 SHA-256 `cf8aa04a4c21f6a008b04c4b5eae1203fb375b82c3b9276671513e845e4b0882` 一致。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --fixed-epub-geometry-roundtrip-only`。

iPhone 的 iOS 26.4 复跑曾停在旧 Windows 夹具的系统文件选择，未收到文件 URL。iPad 另一次在原阅读进程返回设置后没有显示系统导出界面。该入口仍需复验，本次往返记录采用冷启动后导出。测试构建、备份副本、模拟器和主机设备日志均已清理。

**iPhone 26.4 系统文件往返。** 提交 `de2284c8` 的 iPhone 16 Pro（iOS 26.4，23E244）Release 可执行文件 `bdfbf91570f621461832960d512bf0be7c7f47ebd41123ac5bfdf85e2145d47a` 通过同一专项的 **2／2** 项界面测试及 **7／7** 个阶段。实际点按系统「文件」中的保存按钮，校验导出的 Windows v1 备份 SHA-256 `b62a81863957c6453caf932ff96f6d95c1bc99eac62b60d5413e6fe75968de6c`，进度和书签均为物理第 2 页。重新安装后仅放入同一份原书，实际从系统「文件」选择这份备份并合并。原生续读、书签跳转与返回、薄荷色原稿像素，以及两条批注的原矩形、样式和笔记均通过。原书 SHA-256 与 iPad 验收一致。复跑时将设备和系统参数改为 `--device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。

**iPad 同进程导出。** 在 iPadOS 18.1（22B81）用上述相同 Release 实际从印刷页标 27 定位到物理第 2 页，新建书签，返回书库，再从设置打开阅读数据交换并经系统「文件」保存。宿主观测到阅读、返回书库、点导出、选择器显示和保存完成时均为同一应用 PID `77125`。系统日志记录文件选择器实际出现和关闭。导出文件 SHA-256 为 `e216bd119bd07af457c3d628a0020151a4c412d5d93f4f7eabecec7a0a853a08`，核对原书标识、物理页 `2` 的续读与书签及两条矩形批注。

同一 iPhone 26.4 另复现从独立夹具应用选择旧 Windows 交换文件时，系统 `fileproviderd` 无法为本机提供器条目取得 URL，返回 `NSFileProviderErrorDomain -1005`。原文件与原子写入的对照副本均为 1390 字节，SHA-256 同为 `e071fd1818e44abc9b45026372cf040a5ce2906dda123b85e4ddf94910c28618`。两轮均停在系统选择器，SeaReader 未收到文件 URL。本轮可通过由实际导出产生的备份验证同一套系统选择、导入和合并流程。独立夹具交接仍待复验。四个临时设备及其日志、三个本次测试目录均已清理。

<a id="apple-cloud-fixed-epub-local-fragment"></a>

### RD-02／SYS-02 Apple 云同步保留固定版 EPUB 的本机位置（2026-12-12）

**macOS。** 旧版将云端的物理页页首与本机同页的原文片段视为不同位置，重开数据库后丢失本机片段和缩放视口。修订版用真实固定 XHTML 原书的链接解析片段，以 SQLite 保存视口和书签，再经原生同步客户端接收模拟的另一台设备更新。收到同页进度后，原片段、175% 视口和书签 ID 保持。收到云端改名后，保留原文位置和另一条本机书签及独立笔记。同步到另一页时，阅读器打开期间延后处理，关闭后应用新页并清除旧视口。收到明确的删除记录后，仅删除已关联的书签。用 `native/macos/Tests/smoke.sh` 在 macOS 26.4.1 arm64 运行，**182 项**通过，含上述六项。测试使用模拟同步传输、真实 EPUB 和 SQLite。临时书库、构建、回环服务及旧版复现产生的诊断文件已清理。

**iOS。** iPhone 16 Pro 的 iOS 18.1 隔离模拟器实测旧 Debug `b6b6a5bf…`。第一次同步把第 2 页的进度和书签偏移从 5 写回 0，清除 230% 缩放及页内滚动位置。修订版 Debug 可执行文件 `6682cb6a8ae8677a3f1b3631b44b31595e2eba3021e83c28d51f4948efe411fe` 通过全部 **8／8** 项 `MobileCloudSyncTests`。第一次同步后仍保留片段和视口，收到同页进度和书签改名后，重开书库核对原书签 ID、页内片段、新名称和另一条同页本机记录。另一端翻到第 1 页后更新续读位置并清除第 2 页的旧视口。导入原件逐字节一致。同期 WorkOS Keychain、跨账号隔离、离线退出和 TXT／EPUB／PDF 锚点测试通过。整轮使用模拟同步传输，模拟器、测试 Keychain、构建和设备日志已清理。

<a id="android-cloud-fixed-epub-physical-page"></a>

### SYS-02 Android 固定版 EPUB 的云端物理页同步（2026-12-12）

旧版在固定版 EPUB 上先查流式章节索引，无法交换已经保存的物理页和书签。在同一个 Android 15 Pixel 6 arm64 模拟器用旧 Release APK `042ffff8…` 实际导入双页固定原书并保存第 2 页片段和书签，同步报告发送 0 条、无法定位 2 条。修订版从固定页表取得同一物理页，云端使用从 0 编号的页和偏移 0。本机保留页内片段。

修订版 Release APK `0d724b099b0ca13e9df9a71730c00a8ab429621b92acdfb31b7be225da6495bf` 在同一隔离设备卸载重装后通过。原书 SHA-256 为 `1c5ee7f36ce5bd4cd6d59de51a7ae43fe0e0ba9be46923751ccbc4d213d1de90`。第 2 页进度和书签均实际发送。收到同页更新后，SQLite 保留原片段、175% 视口和旧书签。收到第 1 页进度和带名称的书签后，应用新页并清除旧视口，重开数据库仍可读回新位置、书签名称、独立本机笔记与第 2 页书签。旧物理页字段的解码、流式 EPUB UTF-16 锚点往返、TXT 书签和 SQLite v30 迁移也通过。测试使用模拟 HTTPS 传输，保留了真实导入和 SQLite 读写。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-account-switch-only`。临时签名、构建、两轮隔离模拟器及书库已清理。

**同步服务协议复验。** 在临时目录用本仓库 Worker、D1 和私有 R2 的本地运行时，向同一测试账号签发两个测试设备会话。第一个设备上传生成的固定版 EPUB，保存第 2 页进度与书签。第二个设备读取快照并下载原书，SHA-256 为 `abf829c3683fe294b6b1b6235f89be685ce2929f80f65a270463772d8c3db2b0`，字节一致。第二个设备写入第 1 页进度后，第一个设备从增量读取到新位置，原书签仍在第 2 页。另一账号的快照为空，原书下载返回 404。同步套件含本项在内 **8／8** 通过，临时服务及数据已清理。

<a id="android-fixed-epub-authored-fragment"></a>

### FMT-02／RD-02 Android 固定版 EPUB 精确定位原稿片段（2026-12-12）

Android 15 Pixel 6 的旧 Release APK `042ffff8…` 从正文链接、本页链接列表和原书页码进入第 2 页时，视口仍居中在 `(0.5, 0.5)`，原稿目标不在可见范围。修订版保留已解析的原书片段，由同一本书当前页面的渲染视图查询其坐标。浏览目录和原书页码时沿用同一定位路径。找不到目标片段时维持原有按页行为。

隔离模拟器实测 Release APK `c87ab554a448000e55609675d832713bac5ffb0fefe556ae96b4c113739c9e7c`。在单页模式 230% 缩放下实际点按正文跨页链接，并分别从本页链接列表、原书页码和原生目录进入同一目标。四个入口均将视口定位到 `(0.9140625, 0.9027778)`，通过原稿像素验证。逐次点「返回原位」均保留跳转前的视口和缩放。关闭阅读器后从同一书库重新打开，目标位置、缩放和原稿像素一致。连续滚动模式另核对原书页码定位和原位返回。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --fixed-epub-fragments-only`。临时构建、测试签名、隔离模拟器和原稿样本均已清理。

<a id="apple-cloud-candidate-multilingual"></a>

### FMT-01／FMT-02 Apple 同页云同步候选的六语种回归（2026-12-12）

**iPhone 16 Pro，iOS 26.4。** Release 可执行文件 `4a385aebeb9d38638a24cb26be8f5843cb7602b462a5d4f75a73d37f8e592556` 与 `2f3e1d64` 的设备候选使用同一生产源码。通过操作系统文件关联逐本导入，**12／12** 核对入库副本哈希。逐本实际打开原生阅读器，检查开篇、第二章、末段和冷启动原文，**12／12** 通过。繁体 Big5 TXT 恢复第 16／16 页。日文竖排 EPUB 恢复第 16／16 页与原书页标 23。阿拉伯文 RTL TXT 和 EPUB 分别恢复第 20／20 和 16／16 页。

标准和最大辅助字号下三套书库外观共 **6／6**，取消文件选择后书库正常。英文 TXT 薄荷色和 EPUB 下划线标注 **2／2**。书源、插图与 OCR 的六个专项按默认样本设置跳过。运行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 可复跑。iPhone 隔离模拟器及对应设备日志已清理。

**iPad Pro 11 英寸 M4，iPadOS 26.4（23E244）。** 安装与 iPhone 字节一致的 Release 可执行文件。系统文件交接、入库字节、章节导航、开篇、末段与双页模式冷启动均通过 **12／12**。繁体 Big5 TXT、阿拉伯文 RTL TXT 各恢复第 9–10／10 页。日文竖排 EPUB 和阿拉伯文 RTL EPUB 各恢复第 7–8／8 页，日文同时读回原书页标 23。标准和最大辅助字号的三套书库外观 **6／6**，日文 TXT 薄荷色及 EPUB 下划线标注 **2／2**，验收零失败，六个独立专项按默认样本设置跳过。整轮用 `--device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 串行复跑，退出码为 0。临时设备、日志、样书及构建均已清理。

<a id="android-fixed-fragment-cloud-release-16k"></a>

### FMT-01／FMT-02 Android 原稿片段及云同步候选的 16 KB 分发验收（2026-12-12）

用 Bundletool 1.17.2 安装发布 AAB `c3143596cc7a6da0c97450df054966399dd1899b8ea31d624a64696622dcb9aa`，核对设备安装的基础、arm64 和 xxhdpi 拆分包。Android 15 Pixel 6 隔离模拟器实际页大小为 16,384 字节。用系统文件入口逐本导入，核对开篇，读到末页后结束进程并删除下载目录中的副本。新进程从书库逐本读回同一末页与末段。先实测日文、阿拉伯文和繁体 Big5，六语种 TXT／EPUB 共 **12／12** 通过，退出码为 0。

| 语种 | TXT 冷启动末页 | EPUB 冷启动末页 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩文 | 15／15 | 12／12 |
| 繁体中文（TXT 为 Big5） | 15／15 | 12／12 |
| 日文（EPUB 右起竖排） | 15／15 | 14／14 |
| 阿拉伯文 RTL | 18／18 | 14／14 |

发布 APK 和 AAB 的八份原生库与上一候选逐份 SHA-256 相同，两份归档结构均通过完整性校验，APK 的 16 KB 对齐和 Release lint 通过。官方 16 KB 镜像、临时 SDK、模拟器、样书、构建及测试签名均已清理。

**同一安装的联合复验。** 当前发布 APK `bc03db66881133ab613c468e474df0ae50e2b200b279dfcdd84be8b7e6605004` 实际安装到一台 Android 15 Pixel 6 模拟器（arm64，4 KB）。连续执行 `--fixed-epub-fragments-only` 和 `--cloud-account-switch-only` 对应的原生用例，两个阶段均通过。四个单页入口在 230% 缩放显示同一个原稿目标，原位返回及关闭阅读器后重开保留对应视口。连续滚动下的印刷页标签和返回也通过。同步阶段使用隔离模拟传输，核对固定物理页上行、同页与跨页处理、SQLite 重开，以及流式 EPUB、旧版本迁移和真实账号面板的冲突处理动作。测试签名 APK 的主机副本与设备读回 SHA-256 均为 `015eaa149d456f99d416aa909c46ff54998c73a02b2c2d6fae4e1e693245b95c`。整轮退出码为 0，临时构建和设备已清理。

通用清理移除被替代的 Android 候选 `518940f98328-f7400749262e` 约 202 MiB。当前候选和回退候选 `042ffff86a3e-04d45e71eb12` 的 SHA-256 清单均通过，复查无符合清理条件的候选或废弃暂存。

### RD-04 iOS 从选字打开 EPUB 书内术语释义（2026-12-12）

对照 Windows 原生阅读器的选区术语释义入口，横排 EPUB 的系统选区菜单和竖排 EPUB 的选字工具在原书提供术语表时显示「术语释义」。打开后用选中文字筛选原书词条，保留关闭与前往原文操作。

iPhone 16 Pro（iOS 18.1）Release 可执行文件 `7f6a6b53d8263dc37466bf5109c18f372149b4b0ba6ac165046bc01434e76c29` 原生长按横排 EPUB 的 Chapter，点选术语释义、核对作者编写的定义并关闭，页码保持不变。同期 TXT、横排 EPUB、竖排 EPUB、PDF 的选字查找与返回均通过。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --selection-find-only`。

iPad Pro 11 英寸 M4（iPadOS 18.1）Release 可执行文件 `ae56c676fa705530258a290a1008282ff4d4e7aad26e902044ef878c6cc33543` 的横排、竖排释义均通过触控、定义核对与原页恢复。综合套件为 5／6。原有 PDF 查找用例的长按选到了 SeaReader，预期 Lighthouse，该项待复验。

PDF 用例的夹具改为每页仅含 Lighthouse，避免测试长按选到夹具页脚。使用 `--device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --selection-find-only` 在 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 串行复跑，同一 Release 可执行文件 `30876a25982befedff2c59d4827a57ce8fa1e9b226614f8848bb6b105c0e6ba8`。两端各通过 **6／6**：横排和竖排 EPUB 术语释义，以及 TXT、横排 EPUB、竖排 EPUB 和 PDF 的选字查找、跳转与返回。整轮退出码为 0。

<a id="android-selected-glossary-release"></a>

### RD-04 Android 从选字打开 EPUB 书内术语释义（2026-12-12）

横排与竖排 EPUB 的原生选区菜单在书内含术语表时提供「术语释义」。选中文字唯一匹配同名词条时直接显示作者编写的释义，其余查询进入预填选中文字的术语列表。关闭释义后留在原文位置。

Pixel 6、Android 15（API 35）arm64 模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。横排 EPUB 的 002 和竖排 EPUB 的 VerticalFindCode 都经原生长按打开对应释义，关闭后核对原页与源偏移。TXT、横排 EPUB、竖排 EPUB 和 PDF 的选字查找、跳转与返回亦通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --selected-text-find-only`。


<a id="android-glossary-aab-16k"></a>

### Android 当前分发候选的 16 KB 多语言验收（2026-12-12）

用 Bundletool 1.17.2 从 AAB `deb3d89471beacc0c45bfddede0dfd5969beb86b76f2a3d78399182913d8f5f6` 安装基础、arm64 和 xxhdpi 三个分包，核对安装文件的 SHA-256。Pixel 6 的 Android 15 隔离模拟器实际页大小为 16,384 字节。六语种 TXT／EPUB 经系统文件入口导入，共 **12／12** 通过。结束进程并移除下载副本后，从书库逐本读回相同末页和末段。

| 语种 | TXT 冷启动末页 | EPUB 冷启动末页 |
| --- | --- | --- |
| 简体中文 | 15／15 | 12／12 |
| 英语 | 18／18 | 14／14 |
| 韩文 | 15／15 | 12／12 |
| 繁体中文（TXT 为 Big5） | 15／15 | 12／12 |
| 日文（EPUB 右起竖排） | 15／15 | 14／14 |
| 阿拉伯文 RTL | 18／18 | 14／14 |

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.aab --cold-only`，并提供 Bundletool 和 Android 35 的 `google_apis_ps16k` arm64 镜像。成功运行退出码为 0，临时 SDK、系统镜像、模拟器、拆分包和样书均随 scratch 清理。


<a id="iphone-current-glossary-multilingual"></a>

### iPhone 当前候选的六语种阅读复验（2026-12-12）

在 iPhone 16 Pro、iOS 26.4 隔离模拟器安装 Release，实际可执行文件 SHA-256 为 `103e54f43be69565056aa7a2688ce422c7b36f179d4db3d7b3734fc570c74222`。与 iOS 设备候选 `30f11376` 的 iOS 及共享生产源码相同。通过系统文件入口导入 **12／12**，入库文件与原件 SHA-256 一致。六语种各一份 TXT 和 EPUB 通过原文核对、第二章跳转及末页冷启动续读。繁体 Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复第 16／16 页及原书页标 23，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 20／20、16／16 页。

标准和最大辅助字号下，三套书库外观、导入取消、筛选、书籍菜单及列表收藏通过。英语界面通过 TXT 薄荷绿和 EPUB 下划线两项触屏标注，覆盖保存、重开、删除及再次重开。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。


<a id="ipad-current-glossary-multilingual"></a>

### iPad 当前候选的六语种双页阅读复验（2026-12-12）

iPad Pro 11 英寸 M4、iPadOS 26.4 隔离模拟器安装与 iPhone 相同的 Release 可执行文件 `103e54f43be69565056aa7a2688ce422c7b36f179d4db3d7b3734fc570c74222`。从系统文件入口导入 **12／12**，逐本匹配原件 SHA-256。双页阅读中逐本验证原文、第二章跳转及末页冷启动续读。繁体 Big5 TXT 和阿拉伯文 RTL TXT 恢复第 9–10／10 页，日文竖排 EPUB 和阿拉伯文 RTL EPUB 恢复第 7–8／8 页，日文同时恢复原书页标 23。

标准和最大辅助字号下三套书库外观均通过。日语界面的 TXT 薄荷绿、EPUB 下划线通过触屏选字、保存、重开、删除和再次重开。使用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 串行运行两台设备，整轮退出码为 0。


<a id="android-glossary-tablet-system-split"></a>

### Android 当前 APK 的平板系统分屏复验（2026-12-12）

Android 15 Pixel Tablet 隔离模拟器安装当前 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 各与系统「设置」完成一次分屏往返。每份实际窗口宽度均为 2560 → 1270 → 2560 px，恢复全屏后核对第二章原文锚点，**4／4** 通过。系统最近任务部分节点未及时返回，验收入口用现有几何回退继续，四次均实际拖动系统分隔条退出。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk`，退出码为 0。

<a id="ipad-glossary-max-text-system-split"></a>

### iPad 当前候选的最大辅助字号分屏复验（2026-12-12）

iPad Pro 11 英寸 M4、iPadOS 26.4 隔离模拟器安装 Release 可执行文件 `0aba47c1c7d962fdf786c3482ac2ef96be92472512db460d062dc16909085292`。系统字号设为最大辅助字号。系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB，四份文件均匹配原件 SHA-256。与 Safari 并排并退出分屏，SeaReader 宽度均为 834 → 412 → 834 pt。四份样书的原文位置和停靠目录检查均通过，**4／4**。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only --maximum-text-size`，退出码为 0。


<a id="android-glossary-api26-upgrade"></a>

### Android 8.0 最低版本的覆盖安装及原生选字复验（2026-12-12）

Android 8.0 Pixel 2（API 26、arm64）隔离模拟器使用同一测试证书，从本地回退 APK `bc03db668811…` 原位升级到当前候选 APK `eee8e6bebac2…`。保留原书库，原导入副本移除后冷启动，繁体 Big5 TXT 恢复第 20／20 页、日文竖排 EPUB 恢复第 16／16 页、阿拉伯文 RTL TXT 恢复第 25／25 页。三本均读回升级前的末段，**3／3**。设备读回的测试签名替换包 SHA-256 为 `d8bb4a151e23cb6a53557f643caf1e107bdc100a780ca8475eaf365e91682ca4`。

另一台同配置的隔离模拟器安装相同当前候选。原生选字菜单打开横排 EPUB 和竖排 EPUB 的书内释义，关闭后回到原文位置。TXT、横排 EPUB、竖排 EPUB、PDF 均通过选字查找、精确命中和返回，合计 **6／6**。

复跑使用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk <当前 APK>`，分别加上 `--cold-only --upgrade-from <回退 APK>` 与 `--selected-text-find-only`。两轮退出码均为 0。

### Android 当前 APK 的通用原生仪器回归（2026-12-12）

Android 15 Pixel 6 上以测试证书安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`，通用原生仪器回归通过。覆盖 TXT 导入去重与损坏件拒绝、EPUB 原书页标和脚注、旧 Kindle 解压和 KF8、FB2 插图、PDF 缩放与 PDF／CBZ／AZW4 OCR、注释持久化、RSS／OPDS 解析、TXT 编码切换后的标注重映射、跨端阅读数据交换、阅读目标及重读。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --native-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk`，退出码为 0。


### RD-04 iPhone 与 iPad 选字直达原书释义（2026-12-12）

唯一同名词条直接打开术语释义，折叠空白并忽略大小写匹配。其余选字仍可在预填查询的术语表里继续搜索。保留术语正文选择、前往原文和关闭后回读功能。

同一 Release 可执行文件 `a7dbaf26a77decf06d2826194111e7e085628c089adcc82ac4fea923c330962d` 在 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器各通过 **6／6**。横排 EPUB 选中 Chapter 后直接出现释义标题和原书定义，界面没有搜索栏。竖排 EPUB 核对原书释义，横竖排关闭后均留在原页。TXT、横排 EPUB、竖排 EPUB 和 PDF 的原生选字查找、精确跳转和返回同轮通过，退出码为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --selection-find-only`。

设备版 IPA 与应用 ZIP 已重建并比对 20 个文件，主应用和分享扩展均为 arm64、最低 iOS 18.0。两端真实签名安装待验收。

**26.4 复验。** 同一生产源码的 Release 可执行文件 `25b4fddaf7959a3496b0302ee340a6833e253738c81dc27cd48b7efc603cc07f` 在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器各通过 **6／6**。两端从 26.4 的系统选字菜单打开横排 EPUB 的单条精确释义，核对竖排 EPUB 原书释义及关闭后原页，另完成 TXT、横排 EPUB、竖排 EPUB 和 PDF 的选字查找、跳转和返回。复跑使用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --selection-find-only`，整轮退出码为 0。

### SRC-01／SRC-02 Apple 当前候选的书源下载故障复验（2026-12-12）

用 `22ae7d8e` 的源码构建 Release，在 iPhone 16 Pro（iOS 26.4）和 iPad Pro 11 英寸 M4（iPadOS 26.4）隔离模拟器对本机故障书源运行 `MobileSourceTests`，两端各 **22／22**，零失败、零跳过。覆盖真实 HTTP 订阅和入库、断流后重试、队列冷重开后的 Range 续传、ETag 变化后重新下载、拒绝无效 206、取消清除临时数据、空响应重试，以及队列状态写入失败后的完成文件恢复。两轮退出码均为 0。复跑用 [书源故障样本与 Release 测试命令](README.md#书源故障样本)。

### SRC-01／SRC-02 Android 当前候选的故障下载与书源入库（2026-12-12）

Android 15 Pixel 6 隔离模拟器以测试证书安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。故障服务的断流恢复、空响应重试、网页误回与大小上限 **4／4**。原生书源从真实本地 HTTP 订阅、下载、预览及入库，移除下载队列任务后冷启动。Big5 TXT、旧 MOBI、OPDS 的 AZW3 和带查询参数的 Huffman MOBI **4／4**，私有书库里的文件分别匹配服务器原件的 SHA-256。

首轮书源流程完成前两本，第三本订阅时出现通用书源加载错误，服务器未记录该次请求。用同一 APK 和新隔离模拟器完整复跑，四份均通过。本轮未确认首轮断点的原因。复跑用 `--device phone --apk <当前 APK> --catalog-download-formats-only` 或使用本地故障服务加 `--download-faults-only --download-fixture-port 17831`。两项通过运行均以 0 退出。

### SRC-02 Android 当前 APK 的仅 Wi-Fi 下载与在途续传（2026-12-12）

当前 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 的隔离模拟器完成原生仪器回归。两端均核对默认网络先为已验证的蜂窝，受限任务等待，切到已验证的 Wi-Fi 后完成。两台设备均通过，整轮退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --native-only --wifi-download-policy --download-fixture-port 17831 --apk <当前 APK>`，本机服务使用 README 的故障夹具。

另用 Android 15 Pixel 6 的独立模拟器从原生书源下载 264,589 字节 EPUB。Wi-Fi 上接收前 131,072 字节后进入后台并切到已验证的蜂窝。系统下载任务 5 保留 131,072 字节和仅 Wi-Fi 策略，观察 90 秒未发出新的 EPUB 请求。恢复 Wi-Fi 后，应用仍在后台，服务器记录偏移 131,072 的续传并返回 HTTP 206。回到应用后打开下载预览，原生阅读器显示原书章节和正文。独立读取的预览文件 SHA-256 `250fcf2656ea102db299cefe44a312c369f37a6b803783ddc7503ff600156225` 与服务器完整 EPUB 一致。该次一次性脚本最后因使用了另一份 EPUB 的开篇文本断言而退出 1，实际正文与独立哈希检查均有结果。实体设备与运营商网络仍待验收。

### SYS-02 Android 当前候选的系统备份导入与固定版批注交换（2026-12-12）

Android 15 Pixel 6 的 Release APK `eee8e6bebac2…` 用系统「文件」导入 Windows v1 JSON，验证纯文本声明和通用二进制声明的文件均能交付给应用。取消合并、截断件和超限件均保留原阅读数据；重复合并保留本机设置；冷启动恢复 EPUB 第 7 页及原文偏移 339。专项退出码为 0。

Android 14 Pixel Tablet 安装同一 APK。原稿页批注专项验证 Windows 矩形的薄荷绿着色与无高亮留白，作者链接仍可点击，返回原位后可编辑并导出批注。专项退出码为 0。复跑入口分别为 `native/tests/verify_android_multilingual.py --device phone --epub-system-exchange-only --apk <当前 APK>` 和 `native/tests/verify_android_multilingual.py --device tablet --fixed-epub-geometry-note-only --apk <当前 APK>`。

### SYS-02 iOS／iPadOS 26.4 固定版 EPUB 系统备份往返（2026-12-12）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 使用 Release，通过系统「文件」导出固定版 EPUB 的第 2 页进度、书签和两条原稿批注。随后重新安装应用，仅放入原书，从系统「文件」导入刚导出的备份。两端都恢复第 2 页，书签跳转和返回原位通过，两条批注的物理页、矩形、笔记和样式保持一致。通过阅读界面采样像素核对薄荷绿批注及相邻无填色区域。iPhone 备份 SHA-256 为 `b5298d41083b3f1f051cc5b8ddca89411eefebae3106a46b9f78b57655114f10`。

iPad 首轮恢复进度和书签后，测试未滑动弹出的标注列表，停在查找可见批注。验收脚本现在实际滚动该列表，确认目标可点按后继续。iPad 同一生产源码复跑七个阶段通过、退出码为 0，备份 SHA-256 为 `811fb44cbe6b6bd32f52342dc4ee608e39fdf2b04450e520d6e90b4b9e1b3621`。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --fixed-epub-geometry-roundtrip-only`，iPhone 改为 `--device iphone`。

### Android 当前候选的账户切换、同步冲突及离线退出（2026-12-12）

Android 15 Pixel 6 的隔离 Release 模拟器安装当前 APK `eee8e6bebac2…`。使用模拟同步传输和原生账户 UI 验证 v30 SQLite 迁移、书签名称往返、A → B → A 阅读状态隔离。固定版 EPUB 验证物理页及书签上行、同页局部位置和视口保留、远端换页与冷启动恢复；流式 EPUB 的原文锚点往返同时通过。原生书签冲突面板覆盖保留本机、使用云端、确认删除、快照缺失及过期选择。

另一个隔离运行验证本机同步记录不可读时保留凭据及待同步记录，恢复后沿用原设备会话。断网退出先清理本机会话，网络请求失败后冷重开仍保持退出。两个专项退出码均为 0。复跑使用 `python3 -B native/tests/verify_android_multilingual.py --device phone --apk <当前 APK>`，分别加 `--cloud-account-switch-only` 与 `--cloud-offline-sign-out-only`。真实线上账户流程见[四端线上验收](#workos-public-all-four-native)。

### Apple 当前候选的 WorkOS 入口及同步隔离（2026-12-12）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装同一 Release 可执行文件 `dc0b4ea4fde2541a22438b8a94c36229ed4844ef267def72e1210ca5f4fc35a8`。两端各核对中、英、日三语原生账户入口及 WorkOS 登录按钮，整轮退出码为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --cloud-account-only`。

另在 iPhone 26.4 运行 Release `MobileCloudSyncTests`，**8／8** 项通过。使用模拟传输和系统 Keychain 核对离线退出先清本机会话、Keychain 错误保留重试入口、账户隔离、固定版同页视口、移植进度及书签冲突处理。复跑通过 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileCloudSyncTests` 指定 iOS 26.4 模拟器。真实 AuthKit 登录与同步见[四端线上验收](#workos-public-all-four-native)。

### SYS-01 Android 当前候选的 TalkBack 原稿批注操作（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装当前 Release APK `eee8e6bebac2…`。TalkBack 已绑定并开启触摸探索，固定版 EPUB 使用 WebView 124.0.6367.219。相同引文的两条笔记均可聚焦，分别通过带序号的动作打开；单独的高亮可打开，删除第一条后剩余笔记仍可打开。保存笔记数与暴露动作数均为 2，专项退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-fixed-note-actions-only --apk <当前 APK>`。本轮验收依据系统无障碍焦点和动作结果。

### SYS-01 iPadOS 26.4 当前候选的键盘查找复验（2026-12-12）

iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装 Release 可执行文件 `bf10e71f8851596c74d43cf82649ebdc7f7e8a01404bdf8d52c0ec9faff527ba`。用系统文件导入英文 EPUB，书库原件 SHA-256 一致。中文界面按 Command-F 打开查找，关闭后页码保持。用原生页脚按钮向前、向后翻页并回到原页，再按 Command-F 仍能打开查找。专项退出码为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --hardware-keyboard-only`。全键盘控制的焦点往返见[独立实测](#ipad-reading-tools-full-keyboard-escape)。

### LIB-03／LIB-04 Apple 当前候选的书库与重读回归（2026-12-12）

当前 Apple 生产源码在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器运行 Release `MobileLibraryTests`，两端均 **52 通过、1 跳过、零失败**。其中首页续读模型核对最多三本、过滤隐藏、读完与缺少原书的未读候选，以及没有可推荐书时的空态。入库模型覆盖满 24 小时取消置前与标签，重读模型覆盖重启续读、取消后还原旧位置和完成次数仅记一次。可选的 KindleGen 外部样本未提供。复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileLibraryTests` 指定模拟器。

### LIB-03c Android 当前候选的首页续读卡（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 安装当前 Release APK `eee8e6bebac2…`。四本样书中，前三本首页横滑可达，第四本从「全部在读」打开。切换书库再回首页保留横滑位置；用 Enter 打开第三本后恢复第 2 页，系统返回后焦点仍在该卡。第四本也恢复第 2 页。最终两台隔离模拟器均通过，整轮退出码为 0。

原仪器用例已接入共用 scratch 验收入口，并在本次临时构建生成所需 EPUB。首轮手机已通过，平板的自动布局未显示单页断言所需的页脚。测试夹具显式选择单页后，两台共同复跑通过。本用例覆盖首页与续读位置，双页续读另有独立回归。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --home-resume-cards-only --apk <当前 APK>`。

### FMT-03／RD-04 Android 当前候选的 OCR 查找与文件识别复验（2026-12-12）

Android 15 Pixel 6 安装当前 Release APK `eee8e6bebac2…`。取消编辑和原样保存均保留已有命中。清除及替换第 2 页 OCR 后，旧命中消失，查询和返回原位仍可用，第 3 页 OCR 与 PDF 原生文本均保留。Android 14 Pixel Tablet 安装同一 APK，经系统「文件」导入图片，识别后从前台剪贴板读回文字并与界面逐字比较。空白和损坏图片均显示对应错误并禁用复制。

两个专项退出码均为 0。复跑分别用 `python3 -B native/tests/verify_android_multilingual.py --device phone --ocr-find-invalidation-only --apk <当前 APK>` 与 `python3 -B native/tests/verify_android_multilingual.py --device tablet --image-ocr-files-only --apk <当前 APK>`。

### FMT-03／RD-04 iPadOS 26.4 的 OCR 保存与原稿页查找（2026-12-12）

当前生产源码的 Release `MobileOCRTests` 在 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器 **3／3**。Apple Vision 实际识别纯图像 PDF，保存后重开书库，按物理页找回识别结果。验证 CBZ 和 AZW4 识别文字按原稿页保存及交换。单图同时覆盖可识别、空白和损坏输入。复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileOCRTests` 指定 iPadOS 26.4 模拟器，本轮退出码为 0。

### FMT-01a Android 当前候选的大 TXT 首屏与续读（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装 Release APK `eee8e6bebac2…`。通过系统文件入口导入两份约 14 MiB 的中英混排 TXT。分行样书从目录跳到末章，单行样书按页码跳到末页，均核对返回第 1 页和冷启动续读。两份均通过，整轮退出码为 0。

| 样书 | 从点按书目到观察到正文绘制 | 到观察到完整页数 | 冷启动恢复 |
| --- | ---: | ---: | ---: |
| 分行 | 4,252 ms | 10,244 ms | 18,397／18,397 |
| 单行 | 2,991 ms | 5,017 ms | 18,396／18,396 |

时间含 ADB、界面查询及像素采样，每份采样一次。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --large-txt-import-only --apk <当前 APK>`。


### FMT-01a／RD-02 iOS 26.4 大 TXT 阅读进度面板修复（2026-12-12）

旧版在 iPhone 16 Pro 导入约 14 MiB 的分行 TXT 后，正文和完整页数已显示，点开阅读进度后 XCUITest 等待页码字段时超时，未进入末页跳转。修订取消 SwiftUI 滑杆逐页步进，拖动结果仍取整成页码，精确跳页继续使用页码输入。修订 Release 可执行文件 `da66edf6673cbc63da02b4c9cbe94ba116474aa5b3a683b7fc7923a0f405889a` 在两台 26.4 模拟器通过系统文件导入及哈希比对、开篇像素采样、末页跳转和冷启动续读，**4／4**。

| 模拟器 | 样书 | 观察到正文绘制 | 观察到完整页数 | 冷启动恢复 |
| --- | --- | ---: | ---: | ---: |
| iPhone 16 Pro | 分行 | 2,105 ms | 11,213 ms | 28,617／28,617 |
| iPhone 16 Pro | 单行 | 2,076 ms | 13,182 ms | 21,463／21,463 |
| iPad Pro 11 英寸 M4 | 分行 | 2,414 ms | 6,472 ms | 9,062／9,062 |
| iPad Pro 11 英寸 M4 | 单行 | 2,331 ms | 9,459 ms | 9,062／9,062 |

从书目点按开始计时，含 XCUITest 查询和像素采样，每组一次。iPhone 另用普通样书复验滑杆取消、末页跳转、精确页码输入和返回原位，Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB **4／4**。两轮退出码均为 0。复跑用 `--large-txt-import-only` 和 `--progress-scrubber-only`，运行时选 26.4。未签名设备 IPA 和应用 ZIP 已重建，20 个归档文件逐一匹配，真机仍待验收。

### FMT-01a／RD-02 Android 8.0 与 15 的大 TXT 进度滑杆（2026-12-12）

同一 Release APK `eee8e6bebac2…` 在 Android 8.0 Pixel 2 与 Android 15 Pixel 6 的隔离模拟器导入分行与单行两份约 14 MiB 的 TXT。原生阅读进度面板可打开，在滑杆中部点按时，页码输入框更新至有效的中间页。取消后仍为第 1 页并可读开篇。随后用目录或精确页码跳至末页、回到首屏并冷启动恢复末页，**4／4**。本轮 Android 8.0 两份均为 25,755 页，Android 15 两份均为 17,560 页。

将滑杆和取消操作加入现有 scratch 验收入口。用 `python3 -B native/tests/verify_android_multilingual.py --large-txt-import-only --apk <当前 APK>` 分别指定 `--device api26` 与 `--device phone`，两轮退出码均为 0。


### RD-02 Apple 进度滑杆的短书精度与大书复验（2026-12-12）

全连续滑杆版 `5f9e6b5e` 在 iPhone 与 iPad 的 18.1 模拟器各通过四份样书。iPad 26.4 最大辅助字号下，阿拉伯文 RTL TXT 有一次拖到末端只选中第 10／11 页。修订版在 100 页以内逐页步进，超过 100 页继续使用连续滑杆及精确页码输入。

修订版在 iPad Pro 11 英寸 M4、26.4 最大辅助字号下通过 Big5 TXT、日文竖排 EPUB 与阿拉伯文 RTL TXT／EPUB **4／4**，验证滑杆取消、末页跳转、精确输入及返回原位。iPhone 16 Pro、26.4 同源版另用两份约 14 MiB 的 TXT 复验，分别跳到第 28,617 页和 21,463 页并冷启动恢复，**2／2**。两轮退出码均为 0。复跑用 `--device ipad --progress-scrubber-only --maximum-text-size` 或 `--device iphone --large-txt-import-only`，运行时选 26.4。未签名 IPA 与应用 ZIP 已重建，20 个归档文件相同。

### RD-02 Apple 当前候选的竖排与 RTL 查找、旋转及返回（2026-12-12）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装与 `bff3f02d` 设备候选同生产源码的 Release 可执行文件 `cc91c3dc8cdfe36b7fa0454f67a335909885d0b72dfd17a89834f3645aa859bf`。两端经系统文件入口导入日文竖排 EPUB、阿拉伯文 RTL TXT 及 EPUB，六份书库副本均匹配原件哈希。

三份样书在两端都通过原文查找、转横屏保留命中、跳回开篇、转回竖屏后逐次返回命中与开篇，并以像素采样核对命中高亮及最终清除，**6／6**。阿拉伯文 TXT 的阿拉伯数字跳页及 EPUB 的波斯数字跳页各在两端通过，**4／4**。整轮退出码为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --search-only`。

本轮再次核对设备候选的 IPA 与应用 ZIP 哈希。CoreDevice 和 ADB 未列出已连接的实体设备，macOS 钥匙串仍无有效的代码签名身份。实体设备和正式签名验收继续按[真机缺口](#真机验收所用的本地候选包)登记。

### RD-02 Android 8.0 的 PDF 与 AZW4 同页目录定位（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器运行当前 Release APK `eee8e6bebac2…`。PDF 与 AZW4 分别从目录跳到同一物理页内两个不同位置。在缩放及连续滚动下核对视口中心、滚动量和逐次返回，最终回到初始位置。两种格式均通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --pdf-outline-position-only --apk <当前 APK>`，退出码为 0。

### RD-02 Android 当前候选的相邻命中与搜索历史（2026-12-12）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 使用同一个当前 Release APK `eee8e6bebac2…`。两端均验证查找面板重开恢复第二批结果及选中项、两次返回原文、保留未提交草稿，以及主动清除、换编码、换书时重置查询。流式 EPUB 在第 250／251 个命中之间用触屏跨批次往返，核对当前结果行、准确高亮和历史；已有 OCR 不参与原稿文字的相邻命中。两台隔离模拟器均以 0 退出。

首次调用专用入口时缺少生成的链接 EPUB，现由同一 scratch 运行生成后再构建测试包。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-find-continuity-only --apk <当前 APK>`。

### FMT-02／RD-04 Android 当前候选的富文本脚注与固定版链接（2026-12-12）

Release APK `eee8e6bebac2…` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器各通过横排、竖排和固定版 EPUB 的脚注。原生面板保留行内样式，剪贴板读回纯文本，关闭后恢复三个来源位置。普通原书链接另验证支持跳转历史。首轮的固定版预检误把 WebView 总开关当作书内脚本限制，阻塞了验收。预检已改为核对可见视口、载入状态和当前页，仍通过实际触摸打开脚注。

Android 15 另通过独立 SVG 原稿页的视口、矩形笔记和原书链接返回专项，并验证原书脚本没有修改可见内容。复跑分别用 `--device both --epub-footnote-styles-only` 与 `--device phone --fixed-svg-viewport-only`，并指定当前 APK。两个验收入口均以 0 退出。

### FMT-02／RD-04 iPhone 与 iPad 26.4 的富文本脚注回归（2026-12-12）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 在 26.4 隔离模拟器使用当前生产源码的 Release。横排、竖排和固定版 EPUB 均从原文链接打开同一富文本脚注，两端剪贴板读回文本逐字匹配。关闭后保留正文、页码和原有返回状态，两端合计 **6／6**。

iPad 首轮打开脚注时脚本过早记录了「正在分页」状态，关闭面板后页码已完成。验收脚本改为等页码稳定后再记录位置，单独复跑 iPad 三组均通过，退出码为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --rich-footnote-only`，iPhone 改为 `--device iphone`。

### FMT-02／RD-03 Android 当前候选的 RTL 原稿跨页与旋转（2026-12-12）

当前 Release APK `eee8e6bebac2…` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器通过固定版 EPUB 的 RTL 封面、左右页槽、居中页、缩略图及横竖屏切换后保留原稿页。手机另通过放大到 230% 后的原稿链接往返、旋转、纸色切换、双页切换和从书库重开，检查倍率与原稿视口。

现可用 `python3 -B native/tests/verify_android_multilingual.py --device both --fixed-epub-rotation-only --apk <当前 APK>` 在同一次 scratch 运行复跑。整轮退出码为 0。手机的附加视口用例需要在放大后存在横向平移空间，平板初始宽屏的试跑没有该动作，因此平板入口验证实际跨页与选页旋转，手机验证放大视口。实体设备旋转待验收。

### iPadOS 26.4 当前候选的排版套件（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器运行 Release `MobileLayoutTests`，**69／69** 通过。覆盖固定版 EPUB 原书页槽和横屏跨页、缩放视口、原稿页缩略图，以及日文竖排和原文标注。该套件通过原生渲染和模型验证页槽与视口。

首轮「原文笔记与作者链接」测试只设置 UITextView 的选区范围。iOS 26 在退出选字菜单后仍可保留该范围，原测试因此在菜单关闭时错误要求禁止打开笔记。修订后的用例分别模拟菜单打开与关闭，验证打开菜单时拦截笔记、关闭菜单后同一笔记恢复可点。完整套件复跑退出码为 0。复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileLayoutTests` 并指定 iPadOS 26.4 模拟器。

### FMT-02／RD-02 Android 当前 APK 的原稿片段定位（2026-12-12）

Android 15 Pixel 6 隔离模拟器实装 Release APK `eee8e6bebac2…`。固定版 EPUB 在 230% 缩放下，从正文实际点按链接、从本页链接列表、从原书页码及从目录进入同一原稿片段，四个单页入口均在第 2 页显示目标像素，视口中心一致为 `(0.9140625, 0.9027778)`。逐次返回保留来源位置，重开后恢复放大视口，连续滚动的原书页码入口同样落到目标片段。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --fixed-epub-fragments-only --apk <当前 APK>`，退出码为 0。

### SRC-02／RD-02 Apple 当前候选的固定版下载预览续读（2026-12-12）

在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器，以同一 Release 可执行文件 `527dbda55491002841f4a20c23a9619f4128af966033d8e1dc0a9767f834878f` 从本机 RSS 真实下载固定版 SVG EPUB。两端各核对搜索当前命中高亮、冷启动恢复、逐次返回较早命中与开篇、原书链接及关闭预览后书库仍为空，五个阶段全部通过。两端下载文件 SHA-256 均为 `0727a3acc9a79053a9660c94bc7e3a7032134b6adc30a6845662d478218a6339`，与原件一致。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --fixed-epub-preview-search-only`，整轮退出码为 0。

### LIB-01 Android 当前候选的并发导入和原件恢复（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 安装 Release APK `eee8e6bebac2…`。两端通过并发导入同内容 TXT、去重和缺失原书后重导恢复，核对恢复原书字节及原阅读记录。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --import-integrity-only --apk <当前 APK>`，退出码为 0。系统分享多附件另见此前的[原生入口测试记录](native/tests/mobile-release-android-runtime-2026-12-06.log)。

### LIB-01／SYS-02 Apple 26.4 的系统分享回退与损坏附件（2026-12-12）

iPhone 16 Pro 的当前 Release 通过独立发送应用打开系统分享面板。发送器的文件 URL 无法读取时，SeaReader 分享扩展使用同一附件提供的 EPUB 表示，应用打开原书并核对入库 SHA-256。iPad Pro 11 英寸 M4 通过系统分享接收截断的阅读数据 JSON，应用提示无法读取且保留原书；随后有效的 Windows v1 数据仍可导入，恢复第二章、一个书签和 EPUB 默认布局。

两轮退出码均为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，分别加 `--device iphone --shared-exchange-fallback-only` 与 `--device ipad --shared-exchange-invalid-only`。这是模拟器系统交接专项，实体设备的正式签名分享扩展和多附件交接仍待验收。

### RD-04 Android 当前候选的译文和离线缓存（2026-12-12）

Android 15 Pixel 6 隔离模拟器实际安装 Release APK `eee8e6bebac2…`。未下载模型时提示需要模型。联网下载后，英译中产生汉字译文，英译日和日译英通过目标词核对。关闭 Wi-Fi 与移动数据并确认没有活动默认网络，结束进程后再次运行，三种翻译方向均使用缓存通过。五个仪器阶段均通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --translation-only --apk <当前 APK>`，退出码为 0。

### RD-04 iPadOS 26.4 固定版 XHTML 与 SVG 的选字操作（2026-12-12）

iPad Pro 11 英寸 M4 的 26.4 隔离模拟器使用当前生产源码的 Release `d265503d0982c7cc60ed749c37c71021416a1f93441f1bcf0d82c5a394aca2c3`。两份原稿经系统「文件」导入且 SHA-256 一致。固定版 XHTML 和独立 SVG 的原生选区菜单均通过带出处复制与翻译原文交接，校验关闭后回到原稿，另核对同一查找结果重选、高亮、返回与放大。SVG 原书链接和 XHTML 隐藏命中分别通过。两项原生 XCTest 的十四个阶段均通过。此处覆盖选字到翻译面板，实体设备上的模型和实际译文仍待验收。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --fixed-epub-selection-only`，退出码为 0。

### FMT-02／RD-01 Android 当前候选的竖排与横竖混排翻页方向（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 使用 Release APK `eee8e6bebac2…`。两份日文 EPUB 分别左起和右起竖排，书脊均显式指定从左向右翻页。两端验证右缘前进、左缘返回、注音及直立字形、Page Down／Page Up、选区关闭后再翻页及末段返回。另用两份横竖混排 EPUB 实测章节切换时各自页缘及滑动方向，平板补验双页。手机共四组、平板六组通过。

首轮手机有一份书在重开做选字测试时仍在分页，未到达翻页断言。测试为该重开步骤单独预留最多约 30 秒，继续要求完整页码。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --direction-only --apk <当前 APK>`，整轮退出码为 0。

### FMT-02／RD-01 Apple 26.4 的竖排、混排及阿拉伯语翻页方向（2026-12-12）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器使用同一 Release 可执行文件 `166c410d403bca8b8b90180306f11714cf7e1e6d16518f71f8932c519ed1a860`，各通过七份方向样书。两份书脊显式指定从左到右翻页的日文 EPUB 分别使用左起和右起竖排，均验证右缘前进和左缘返回。两份横竖混排 EPUB 验证跨章后按该章的版式切换页缘与滑动方向。另验证默认日文竖排、阿拉伯语从右向左 EPUB、英文从左向右 TXT，以及关闭选字菜单后恢复页缘翻页。iPad 同时验证双页往返。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --direction-only`，整轮退出码为 0。实体设备的触控手势仍待验收。

### RD-04 Apple 26.4 日文连续竖排的原文笔记与返回（2026-12-12）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器使用 Release 可执行文件 `c201d47631aaa1555c57124ace0e03f1dd6ca732a693dc266abc76f4af4ba560`，各通过三个阶段。用作者指定连续滚动的日文竖排 EPUB，点原文编辑与作者链接重叠的既有笔记，经作者链接跨章并返回原字列，再结束进程并冷重开，从原文重新打开同一笔记。两端均核对导入 SHA-256，完成后 EPUB 原件字节保持一致。用例预置笔记，验收范围为定位、编辑和返回。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --authored-vertical-note-only`，退出码为 0。临时构建、样书和模拟器已清理，实体设备待验收。

### FMT-01／FMT-02 Android 平板六语种系统导入与冷启动（2026-12-12）

Android 14 Pixel Tablet ARM64 隔离模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9` 的临时签名副本。简中、英文、韩文、繁中、日文和阿拉伯文各一份 TXT 和 EPUB，逐本经系统文件选择器导入，读到末页后结束进程并移除下载副本，从书库冷启动恢复，原末页和末句 **12／12** 一致。繁体 Big5 TXT 恢复第 13–14／14 页，日文竖排 EPUB 第 10／10 页，阿拉伯文 RTL TXT 与 EPUB 分别第 13–14／14 和 9–10／10 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk --cold-only`，退出码为 0。临时签名、样书和模拟器随运行清理，实体平板待验收。

### RD-02／SYS-01 iPadOS 18.1 最大辅助字号与 Safari 分屏（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器使用 Release 可执行文件 `baf34be71d5d0b578d11c9d61f2a7678e87ab5831e28d5aa5d8968c53533ba20`。测试确认系统处于最大辅助字号，并核对繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 的导入 SHA-256。与 Safari 并排再恢复全宽，四份样书的实际窗口宽度均为 834 → 504 → 834 pt。四份均通过分屏中的原文位置及恢复后的停靠目录检查。

通过 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --system-split-only --maximum-text-size --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 复跑，退出码为 0。构建、样书和隔离模拟器已清理，实体 iPad 待验收。

### SYS-02 Android 平板的 iOS EPUB 阅读数据交换（2026-12-12）

Android 14 Pixel Tablet 隔离模拟器使用 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9` 的临时签名副本。通过系统文件选择器打开 iOS 导出的 Windows v1 数据。取消预览、有效合并、重复合并和冷启动原文恢复均通过，核对书签页索引 7、原文偏移 339。纯文本附件可进入合并预览，以二进制类型提交同一数据再次合并时保留本机进度。截断和超限文件均被拒绝，原书与已有阅读记录保持。

通过 `python3 -B native/tests/verify_android_multilingual.py --device tablet --epub-system-exchange-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时签名、样书、构建和隔离模拟器已清理。

### SYS-02 iPhone 26.4 通过系统分享处理损坏的阅读数据（2026-12-12）

iPhone 16 Pro 隔离模拟器使用 Release 可执行文件 `b986c8645973da2eafc0b552420990f12a9171f57ca0ff9f0d3a57199774b995`。通过独立发送应用打开 iOS 系统分享面板，SeaReader 拒绝截断的阅读数据。有效的 Windows v1 数据仍可经同一路径合并，核对 EPUB 第二章续读位置、一条分享书签及书籍默认布局。

首轮 XCTest 在系统分享面板找不到操作项，未将附件交给应用；使用新的隔离模拟器和相同源码完整复跑通过，退出码为 0。命令为 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shared-exchange-invalid-only`。两轮临时文件与隔离设备均已清理。

### RD-04 Android 当前候选的键盘与触控书签（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装同一 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。两端各通过 TXT、EPUB、PDF 原生菜单与系统键盘事件的书签操作，保留原文位置与独立页注。TXT／EPUB 的 UTF-16 锚点在手机分别为 518、582，在平板分别为 1044、460。两端 PDF 均为物理第 2 页，SQLite v29 迁移也各通过一次。

通过 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk` 复跑，两个仪器结果码均为 −1，整轮退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

同一候选在最低支持版本 Android 8.0（API 26）Pixel 2 隔离模拟器通过 TXT、EPUB、PDF 的触控和键盘书签操作，以及 SQLite v29 迁移。TXT／EPUB 分别恢复 UTF-16 锚点 341、412，PDF 恢复物理第 2 页，独立页注保留。将上述命令的 `--device both` 改为 `--device api26` 可复跑，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

### SYS-01a iPadOS 18.1 当前候选的阅读查找快捷键（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器使用 Release 可执行文件 `c84be56203c4773bfbcfc25564b07dd177820f687f3363d12bdfa283980dcd22`，经系统文件入口导入英文 EPUB，原件与入库副本 SHA-256 一致。中文界面通过 Command-F 打开查找，触控关闭后保留页码。用原生按钮向前、向后翻页回到原页后，再次按 Command-F 仍可打开查找。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --hardware-keyboard-only`，退出码为 0。此项验证查找快捷键及原位返回，实体键盘与全键盘控制见[焦点专项](#ipad-reading-tools-full-keyboard-escape)。构建、样书和隔离模拟器已清理。

### Android 8.0 当前候选的原生整套仪器回归（2026-12-12）

Android 8.0（API 26）Pixel 2 隔离模拟器实装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9` 的临时签名副本。原生仪器套件通过 TXT 导入、去重及换码时标注锚点映射、损坏文件拒绝、日文竖排与 EPUB 作者链接及脚注、旧 Kindle 解压和 KF8 重组、FB2 与 FB2 ZIP 插图、PDF 缩放和 PDF／CBZ／AZW4 OCR。同时验证 RSS／OPDS 解析、EPUB 原文锚点交换、阅读目标和重读。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --native-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk`，仪器结果码为 −1，命令退出码为 0。临时签名、样书、构建和模拟器已清理。

### iOS 18.1 当前 Release 的原生整套回归（2026-12-12）

iPhone 16 Pro 隔离模拟器运行 Release `SeaReaderTests`。整套复跑共 185 项，**183 通过、2 跳过、0 失败**。八项同步、69 项排版及 22 项书源测试均通过。两项跳过为可选的真实 KindleGen 混合样本和 Android 跨页 TXT 导出夹具。

首轮同一套件有一项失败。日文竖排 EPUB 的原文锚点已保存，缩窄窗口后仍可见，但重新打开后一次取样未确认锚点可见。单项隔离复跑通过，随后同一源码在新的隔离设备完整复跑通过，触发原因仍未确认。本轮通过 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -destination "platform=iOS Simulator,id=<UUID>" -parallel-testing-enabled NO -only-testing:SeaReaderTests` 运行，并按 README 配置本机 RSS 故障夹具。两次全套和单项复测的临时构建、服务与模拟器均已清理。

### SYS-02 当前 Android 与 iOS 18.1 的跨页 TXT 标注往返（2026-12-12）

Android 15 Pixel 6 以 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9` 从原生阅读器导出 Windows-1252 TXT 的跨页高亮。原书 SHA-256 为 `09e8412524dbf2d084ab41d3619cb1a327c7cb9e6f1fa4f6c2f60411d13eec97`，导出包含 UTF-16 范围 `1296..<1306`、引文、附注及琥珀色样式。

iPhone 16 Pro 的 iOS 18.1 Release 运行 `MobileExchangeTests/testCrossPageTXTExchangeFromAndroid`，连续合并两次、重开书库后仍为单条标注，摘录和附注一致。iOS 重导出后，Android 再次导入并核对恢复原来的两页分段和唯一标注，整轮退出码为 0。首轮在系统关闭模拟器后无法写入 iOS 缓存；复跑先显式启动并等待模拟器就绪。本轮使用 README 的跨页 TXT 往返入口，两轮临时构建、夹具和隔离设备均已清理。

### FMT-04 iOS 18.1 当前候选的真实 KindleGen 混合样书（2026-12-12）

在 iPhone 16 Pro 的 iOS 18.1 Release 隔离模拟器补跑 `MobileLibraryTests/testNativeHybridKindleGenSample`，**1／1** 通过，零跳过。应用从本机 HTTP 取得 libmobi 固定版本的 MOBI，原书 SHA-256 为 `a301cce8187f1f1ea9562196c46328ca75585da280d4b742827cebd4698697c9`。通过书库导入后默认识别为 AZW3，验证书名、正文和「Main page」目录。另读取同一书的旧 MOBI 版，两版均能解码同一张原始 JPEG，图片 SHA-256 为 `cfb90f94b22a45507c67d8442a55f05cf963cdc77bc8db16ea3a3cdaada5c5ce`。[固定样本](https://github.com/bfabiszewski/libmobi/blob/906274205c11944b628da1c553b255acb1af7c55/tests/samples/sample-multimedia.mobi)

复跑时将 `TEST_RUNNER_SEAREADER_HYBRID_FIXTURE_URL` 指向临时本机 HTTP 服务，通过 `native/ios/check.sh` 指定上述单项。服务、原书、构建与隔离模拟器已清理。

### iOS／iPadOS 18.1 当前候选的三语 WorkOS 入口（2026-12-12）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的隔离模拟器使用同一 Release 可执行文件 `7f82270667d3fa490d1b700814897fdfc9522fc6e8d1fa2bc3fbaa1f42e5a480`。两端从原生设置打开账户页，分别核对简体中文、英文和日文的登录前界面与 WorkOS 登录或注册按钮，**6／6** 通过。本轮覆盖原生入口，真实登录、设备会话与同步见[四端线上验收](#workos-public-all-four-native)。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --cloud-account-only`，退出码为 0。构建与隔离模拟器已清理。

### Android 8.0 当前候选的云同步账号隔离（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。使用模拟同步传输，验证 A → B → A 切换时阅读数据隔离、SQLite v30 迁移、书签名称往返。固定版 EPUB 核对物理页、书签上行、同页保留局部位置和视口、远端换页及 SQLite 冷重开；流式 EPUB 核对原文锚点往返。原生冲突处理界面验证保留本机、采用云端、确认删除、快照缺失、过期选择和旧队列恢复。

通过 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-account-switch-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk` 复跑，三个阶段均通过，退出码为 0。临时构建、签名和隔离模拟器已清理。真实服务授权见[四端线上验收](#workos-public-all-four-native)。

### Android 8.0 当前候选的本机同步状态恢复与离线退出（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。通过原生账户入口和模拟传输验证本机同步状态不可读时保留待同步记录及设备凭据，恢复可读后继续使用原设备会话。退出先清除本机会话，再尝试服务器撤销。模拟网络失败后冷启动仍维持退出状态，服务器撤销结果未获确认。

通过 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-offline-sign-out-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时构建、签名和隔离模拟器已清理。

### RD-04 iPhone 当前候选的普通复制与带出处复制（2026-12-12）

iPhone 16 Pro 的 iOS 26.4 隔离模拟器使用 Release 可执行文件 `90c0f5812956a260347b349bbdb9c23437aed5023e44fe34e07b2233b786ccbc`，预置四份逐本通过 SHA-256 校验的样书。从原生选字菜单执行普通复制和带出处复制，读回系统剪贴板。TXT、横排 EPUB、日文竖排 EPUB 和 PDF 均通过两种复制，并核对原阅读位置和标注。

通过 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --selection-copy-only` 复跑，八次复制检查均通过，退出码为 0。临时构建、样书和隔离模拟器已清理。

### RD-04 Android 8.0 当前候选的普通复制与带出处复制（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。TXT、横排 EPUB、日文竖排 EPUB 和 PDF 的普通复制及带出处复制均通过。系统剪贴板核对引文及对应的原文位置、章节或物理页，复制后阅读位置保持，未新增阅读标记。

首轮测试从仪器后台线程首次初始化系统剪贴板服务，Android 8.0 要求该线程有 Looper，测试因此提前中止。将测试中的服务获取移入现有主线程读取后，四种格式均通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --selection-copy-with-source-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk`，退出码为 0。两轮临时构建、签名和隔离模拟器已清理。

### RD-04 iPadOS 18.1 当前候选的选字复制（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器使用 Release 可执行文件 `e955bb491e85101985e78062af6812b5ffffcf7f6207e4b0884b6ee9e62bf25a`。四份样书通过 SHA-256 校验。从原生选字菜单实际执行 TXT、横排 EPUB、日文竖排 EPUB 和 PDF 的普通复制与带出处复制。系统剪贴板检查 **8／8**，原页与标注保留。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --selection-copy-only`，退出码为 0。临时构建、样书和隔离模拟器已清理。

### RD-04 Android 平板当前候选的原书连续竖排笔记（2026-12-12）

Android 14 Pixel Tablet 隔离模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。在日文 EPUB 作者指定的连续滚动布局中，暖读和冷启动两轮均通过原文点按编辑笔记，以及经重叠的作者链接跨章后返回。两轮进程不同，并均核对 `/vertical-scroll/` 与第一章 UTF-16 `8..<25`。导出保留无高亮状态。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --vertical-authored-scroll-note-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、样书、签名和隔离模拟器已清理。

### FMT-01／FMT-02 Android 8.0 当前候选的六语种阅读与翻页（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。完整多语言套件通过六语种 TXT／EPUB **12／12** 和五项旧编码检查。繁体 TXT 换码往返保留 UTF-16 偏移 1712。日文竖排核对注音、行内横排数字和页缘翻页；阿拉伯文核对 RTL 与拉丁混排、本地数字跳页、旋转后的搜索及两级返回，EPUB 另通过系统触摸滑动。方向专项的四份日文样书均通过，包括显式从左到右翻页及横竖混排跨章。

完整套件首轮在英文 TXT、日文竖排 EPUB 和阿拉伯文 EPUB 的滑杆草稿检查中发现旧系统触控拖动可停在倒数一页。修订后的取消用例要求拖动已改变页码且滑杆和输入框一致；确认跳转仍精确核对末页及末段。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk`，方向专项加 `--direction-only`。两项均以 0 退出，临时构建、签名、样书和隔离模拟器已清理。

同一 APK 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器完整复跑，六语种 TXT／EPUB 各 **12／12**，五项旧编码各通过。两端的英文 TXT、日文竖排 EPUB、阿拉伯文 RTL EPUB 均通过滑杆取消、精确末页跳转及原位返回。日文与阿拉伯文旋转后搜索和返回、繁体 Big5 换码锚点、阿拉伯文系统滑动均通过。平板另通过固定版 RTL 封面、物理页槽、单页居中、缩略图跳转及旋转后原页保持。将上面的 `--device api26` 改为 `--device both` 复跑，整轮退出码为 0。临时目录随运行清理。

### FMT-01／FMT-02 iPadOS 18.1 当前候选的六语种双页阅读（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器运行 Release 可执行文件 `80f8ce96c16c4fb949d75358bb4f0f390f4827cfd3d469e3c92ac97a0a04fd39`。通过系统文件入口导入十二份六语种 TXT／EPUB，逐本匹配原件 SHA-256，双页阅读的开篇、第二章、末段及冷启动续读 **12／12**。繁体 Big5 TXT 和阿拉伯文 RTL TXT 恢复第 9–10／10 页，日文竖排 EPUB 和阿拉伯文 RTL EPUB 恢复第 7–8／8 页，日文同时保留原书第 23 页。

两档字号的三套书库外观、格式筛选和取消导入通过。日文界面另通过 TXT 薄荷色及 EPUB 下划线的保存、重开、删除和再次重开。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`，退出码为 0。临时构建、样书和隔离模拟器已清理。

### SYS-01 Android 平板当前候选的大字号 TalkBack 书架操作（2026-12-12）

Android 15 Pixel Tablet 隔离模拟器使用 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。开启 TalkBack、触摸探索和 200% 系统字号后，长标题阿拉伯文 TXT 与日文竖排 EPUB 的书架动作均可独立获得焦点并激活。核对完整书名标签、动作菜单及收藏增删后只更新目标书目，两组均通过。

通过 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-shelf-actions-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。本轮覆盖无障碍节点及焦点动作，实体设备语音播报仍待验收。临时构建、签名、样书和隔离模拟器已清理。

### RD-04 iPadOS 26.4 当前候选的 PDF 原文笔记与缩放（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器使用 Release 可执行文件 `a08115f2f40387c3e92e3887cd5319f8e7d8be7bb93097be0aa97e2a3880e42c`，两份原稿的入库字节均经 SHA-256 校验。两项原生触控测试 **2／2**。冷启动后从 PDF 第 2 页原文打开无高亮笔记，在实际捏合到 144% 后从同一页原文编辑薄荷色笔记。密排原稿在 294% 下直接点按原字打开笔记，退出后保留倍率及原字屏幕位置。

首轮密排样书长按后系统选字菜单出现，但未观察到「添加选区笔记」按钮。同一源码在新隔离模拟器完整复跑通过，触发原因仍未确认。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --pdf-selection-note-only`，退出码为 0。两轮临时构建、样书和隔离模拟器均已清理。

### RD-04 Android 8.0 当前候选的 PDF 选区笔记与视口保持（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器安装 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。暖读和冷启动在不同进程完成，均核对物理第 2 页和相同原文矩形。暖读验证原文点按、段旁按钮、空白页缘及无障碍动作；冷启动验证放大和平移后的视口、系统返回、连续滚动及实际双页布局。四种已有高亮样式和 Windows v1 数据往返也通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --pdf-selection-note-only --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk`，两轮仪器结果码均为 −1，命令退出码为 0。临时构建、样书、签名和隔离模拟器已清理。

### SRC-02 Android 8.0 当前候选的下载断流和续传（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器通过本机 HTTP 故障书源执行原生下载，使用 Release APK `eee8e6bebac264933deca36b9541c077df0156557cd4ff6e878112353c83f2a9`。断流后的 EPUB 从非零 HTTP Range 续传，完成后字节与原件一致。下载取消、重试、队列写入失败与清理中断恢复、空响应重试、网页误响应和大小限制均通过。

按 README 启动本机故障夹具，用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --native-only --download-fixture-port 17831 --apk release/android/eee8e6bebac2-deb3d89471be/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时 HTTP 服务、样书、构建、签名和模拟器已清理。实体蜂窝与 Wi-Fi 切换仍待验收。

### SRC-01／SRC-02 iPadOS 26.4 当前候选的书源与下载恢复（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器运行当前 Release 的 `MobileSourceTests`，**22／22** 通过，零跳过。使用本机 HTTP 故障书源验证 EPUB 断流后跨重开续传、错误 Range 丢弃残片、取消后清除残片、空响应重试和超限停止。另通过无扩展名 Kindle 书源的下载、预览及入库，PDF 预览搜索位置与视口恢复，以及 TXT 显式编码与原文位置恢复。

按 README 启动本机故障夹具，通过 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -destination "platform=iOS Simulator,id=<UUID>" -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileSourceTests` 复跑，退出码为 0。临时服务、样书、构建和隔离模拟器已清理。

### FMT-02／RD-02 Android 8.0 固定版 EPUB 的原稿片段定位（2026-12-12）

旧候选在 Android 8.0 Pixel 2 上，经原书页码进入单页第 2 页时未定位到页内片段。当前修订在旧 WebView 尚未返回片段几何时做有限重试。测试的链接触点探针也兼容了旧 WebView 缺少 `visualViewport` 的情况。

修订 Release APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72` 上，本页链接列表、正文触点、原书页码和目录四条单页入口均在 230% 定位第 2 页同一原稿片段，视口中心为 `(0.9140625, 0.9027778)`。重开保留视口，连续滚动的原书页码入口也到达同一片段。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --fixed-epub-fragments-only`，退出码为 0。临时构建、签名、样书和模拟器已清理。

<a id="android-fixed-fragment-release"></a>

### Android 固定版 EPUB 片段定位修订候选（2026-12-12）

用 `python3 -B native/android/check.py --package-release` 生成本页所列 APK 与 AAB。清单哈希、两个归档的 ZIP 完整性、APK 的 16 KB ZIP 对齐及 Release lint 均通过。APK 与已通过 Android 8.0 定位专项的输入哈希一致，Android 15 Pixel 6 实装后也通过单页四个入口、重开视口与连续滚动。Android 14 Pixel Tablet 的横屏连续滚动通过，单页测试在准备平移时找不到横向滚动动作，未进入定位断言。该平板单页专项的补验结果见下文。

打包与运行临时目录均已清理。保留此前已通过 16 KB 实际拆分安装的候选 `eee8e6bebac2-deb3d89471be` 供回退。正式签名与实体安装仍待验收。新 AAB 的运行时拆分安装见下节。

<a id="android-fixed-fragment-aab-16k"></a>

### Android 固定版 EPUB 修订 AAB 的 16 KB 拆分安装与冷启动（2026-12-12）

Bundletool 1.17.2 从 AAB `f571a5e3dc7953aeecea3871c2c3ae86fc8c2d3eb6fb12051f9e0ca8aad78a6e` 生成并安装基础、arm64 和 xxhdpi 三个拆分包，逐包核对设备中安装文件 SHA-256。Android 15 Pixel 6 隔离模拟器运行时页大小为 16,384 字节。经系统文件入口导入、读到末页、结束进程和移除下载副本，六语种 TXT／EPUB **12／12** 在冷启动后读回同一末页和末句。Big5 TXT 为第 15 页，日文竖排 EPUB 为第 14 页，阿拉伯文 RTL TXT 和 EPUB 分别为第 18 页和第 14 页。

独立 SDK 中实际复制命令行工具后，AVD 管理器识别临时安装的镜像。使用 Gradle 缓存中的 Bundletool 1.17.2，复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --bundle release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.aab --bundletool <可执行文件> --cold-only`，退出码为 0。临时 SDK、镜像、拆分包、签名、样书和隔离模拟器均已清理。

<a id="android-tablet-fragment-return"></a>

### RD-02 当前候选的 Android 平板固定版 EPUB 片段与返回（2026-12-12）

Android 14 Pixel Tablet 以竖屏运行发布 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。在 230% 下，正文触点、本页链接、原书页码与停靠目录均定位到第 2 页同一片段，返回核对各入口原视口。关闭目录后重开仍保留视口，竖屏连续滚动的原书页码入口也通过。此前的横屏连续滚动结果保持有效。

验收先将临时平板切到有横向平移空间的竖屏。目录打开后以实际变窄的视口作为跳转前基准。触点探针读到旧帧时重新采样，以当前可见字形和 DOM 命中共同确认触点。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --fixed-epub-fragments-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、签名、样书与模拟器均已清理。

<a id="android-fragment-upgrade"></a>

### SYS-02 Android 固定版 EPUB 修订候选的覆盖安装（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器先安装回退候选 `eee8e6bebac2-deb3d89471be`，经系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT，逐本读到末页并移除下载副本。用同一临时签名覆盖安装新候选 `064e6e03907a-f571a5e3dc79`。两个设备均核对替换后的安装哈希 `acd95532dfbe85d51eb213a55eed50be67d1d8d161ba1543aa532e10ca996f1d`，并在新进程从原书库恢复三本书的末页和末句，**6／6**。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --cold-only --upgrade-from <回退 APK> --apk <当前 APK>` 复跑，退出码为 0。临时签名、样书、构建与模拟器已清理。正式签名的真机覆盖安装仍待验收。

同一覆盖安装在最低支持版本 Android 8.0（API 26）Pixel 2 隔离模拟器复验，**3／3**。替换后的临时签名 APK 在设备上核对 SHA-256 `9475fff4826346100b9136ce493ffc1f983940bc211c77f27fe84d067e70cdc8`。移除下载副本后，繁体 Big5 TXT、日文竖排 EPUB 与阿拉伯文 RTL TXT 分别恢复第 20／20、16／16、25／25 页及原末句。复跑将设备参数改为 `--device api26`，退出码为 0。临时目录及隔离模拟器已清理。

### RD-02 Android 固定版 EPUB 修订候选的旋转与视口（2026-12-12）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。两端均通过原书 RTL 封面、左右物理页槽、居中页、缩略图跳转及旋转后原稿页保持。手机附加的放大视口用例通过原书链接、横竖屏切换、纸色切换与双页往返，倍率和原稿位置保持。

通过 `python3 -B native/tests/verify_android_multilingual.py --device both --fixed-epub-rotation-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，三个仪器阶段均通过，退出码为 0。临时构建、签名、样书和隔离模拟器已清理，实体设备旋转仍待验收。

### Android 固定版 EPUB 修订候选的同步与书签冲突（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。模拟同步传输下，两端固定版 EPUB 均通过物理页和书签上传、同页同步保留片段与视口、远端换页与冷启动恢复。流式 EPUB 通过原文锚点往返。SQLite v30 迁移、书签名称往返、A → B → A 账号隔离和原生冲突处置界面亦通过。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，两个设备各三个阶段通过，退出码为 0。临时构建、签名、书库和模拟器已清理。真实授权与服务同步另见[四端线上验收](#workos-public-all-four-native)。

<a id="android-fragment-selection"></a>

### RD-04 Android 固定版 EPUB 修订候选的选区、笔记和翻译入口（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器实装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`，各通过暖读、冷启动和下载预览三个阶段。原生选区通过带出处复制、翻译原文交接、相邻查找和返回、230% 下重选高亮、笔记编辑及冷启动恢复。薄荷色高亮保存原稿矩形并可按 Windows v1 导出，下载预览的翻译仅接收选中文字且书库未入库。

Android 8.0 Pixel 2 的相同专项停在系统选字溢出菜单。原生 ActionMode 包含「翻译」，但测试未在可见节点中找到该项。测试性溢出滚动也未解决，已撤回。API 26 的这一入口仍待验收。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --fixed-epub-selection-note-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，手机和平板整轮退出码为 0。各轮临时产物已清理。

Android 8.0 选字工具栏新增失败诊断，记录菜单注册项、阅读器窗口及匹配节点的可见性。当前候选复现「翻译」已注册但打开溢出后无匹配节点。临时调整菜单顺序后，系统在独立弹窗暴露大写 `TRANSLATE` 节点，仍标记为不可见；另一种将翻译设为有空间则显示的尝试也未通过。两种生产试验和测试滚动试验均已撤回，保留诊断，原生触摸入口待实测。临时产物已清理。

**Android 8.0 补验。** 模拟器截图确认系统溢出列表可滚动且裁切首屏以下选项。修订仪器测试在弹窗列表内注入触摸滑动，匹配旧系统的大写标签，在节点的操作矩形位于弹窗之内时实际点按，并核对出现翻译面板及精确原文。预览的选区坐标探针也兼容缺少 `visualViewport` 的旧 WebView。沿用同一发布 APK，Android 8.0 暖读、冷启动与下载预览三阶段均通过。书内原文为 `HarborArchive`，下载预览为 `Ledger`，两次均保持第 2 页，预览未把书加入书库。以同一命令改用 `--device api26`，退出码为 0。各轮临时产物均已清理。

**Android 8.0 当前候选复验（2026-12-13）。** 同一 APK 用当前验收脚本重跑三阶段，退出码为 0。两次均从系统溢出菜单实际点按翻译，分别核对 `HarborArchive` 和 `Ledger`，关闭翻译后仍在第 2／2 页，下载预览未将文件加入书库。冷启动从另一进程核对薄荷绿高亮、空备注和 Windows v1 导出坐标。测试覆盖从原文选区到翻译面板，实际译文另见翻译模型验收。临时构建、签名和模拟器已清理。

**修订仪器的 Android 14／15 复验。** Android 15 Pixel 6 和 Android 14 Pixel Tablet 使用同一发布 APK，各通过暖读、冷启动和下载预览三阶段。原书通过系统溢出菜单实际点按「翻译」，预览通过首屏动作点按，原文分别为 `HarborArchive` 和 `Ledger`，原稿位置均保持第 2 页。带出处复制、230% 查找回跳、冷启动笔记及 Windows v1 原稿矩形也通过。以本节 `--device both` 命令复跑，六个仪器阶段均通过，退出码为 0，临时构建、签名、样书与模拟器已清理。

<a id="android-fragment-multilingual-release"></a>

### Android 固定版 EPUB 修订候选的六语种整套复验（2026-12-12）

当前 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72` 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器各通过六语种 TXT／EPUB **12／12**、五项旧编码和滑杆取消及精确末页跳转。繁体 TXT 换码保留 UTF-16 偏移 1712，日文竖排和阿拉伯文 RTL 通过旋转后原文搜索与返回，阿拉伯文 EPUB 另通过系统触摸滑动和本地数字跳页。平板的固定版 RTL 跨页同时通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、样书、签名和隔离模拟器已清理。再次核对四份正式签名前的本地候选和真机样书包哈希均一致，本机仍未检测到实体设备或有效的 Apple 签名身份。

<a id="android-fragment-release-system-split"></a>

### RD-02／SYS-01 Android 15 平板当前候选的系统分屏（2026-12-12）

Android 15 Pixel Tablet 隔离模拟器实装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。繁体 Big5 TXT、日文右起竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 各与系统「设置」并排，再通过系统分隔条恢复全宽。四份窗口宽度均为 2560 → 1270 → 2560 px，第二章原文锚点均保留，**4／4**。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时样书、签名和模拟器已清理，实体平板待验收。

### SYS-01／RD-02 Android 15 当前候选的 200% 系统字号冷启动（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`，确认系统字号为 200%。六语种 TXT／EPUB **12／12** 均通过系统文件入口、末段阅读、删除下载副本及冷启动续读。繁体 Big5 TXT 保留第 35 页与跨页末句，日文竖排 EPUB 保留第 60 页，阿拉伯文 RTL TXT 和 EPUB 分别保留第 43、38 页及原末句。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --large-text-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时样书、签名和隔离模拟器已清理。

<a id="apple-stable-accessibility-epub-footer"></a>

### RD-01／SYS-01 小屏最大辅助字号的流式 EPUB 翻页修订（2026-12-12）

iPhone SE 第三代的 iOS 26.4 隔离模拟器复现简中 EPUB 原书页标换行时页脚高度变化，翻页触发重分页后停在开篇。修订为在窄屏辅助字号下为流式 EPUB 预留稳定的页脚说明高度。测试分别核对实际正反翻页和返回的原文，再以稳定页数验证跳至末页和冷启动。

修订 Release 可执行文件 `3a135bb3ae8f44a10b384d4aeb574d251ea2351f38edbc96e19d780de21ef361`，最大辅助字号下系统导入十二份并逐本校验原件，六语种 TXT／EPUB **12／12** 通过。简中 EPUB 冷启动恢复第 26 页，繁体 Big5 TXT 第 25 页，日文竖排 EPUB 第 30 页并保留原书第 23 页，阿拉伯文 RTL TXT 与 EPUB 分别恢复第 38、34 页。通过 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --large-text-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

**设备候选重建。** 以相同生产源码运行 `bash native/ios/build-ios.sh`，生成上表所列未签名通用 IPA 与应用 ZIP。20 个应用归档文件逐一匹配，两份 ZIP 完整性校验均通过，主应用与分享扩展均为 arm64、最低 iOS 18.0，核对了 iPhone 和 iPad 的十种文档类型及三种界面语言。

**iPad 分屏复验。** iPad Pro 11 英寸 M4 的 iPadOS 26.4 Release 隔离模拟器以最大辅助字号实装 `23c6013bbff8274c41755b6ba6e682f22fc598a5f4a36ae5029052de0b07cc8f`。Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 逐本校验原件并与 Safari 实际分屏。四份窗口宽度均为 834 → 412 → 834 pt，原文位置与停靠目录均保持，**4／4**。复跑参数为 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only --maximum-text-size`，退出码为 0。打包与测试临时目录、样书和隔离模拟器已清理，正式签名与实体设备仍待验收。

### RD-02 iPhone SE iOS 18.1 最大辅助字号的页码控制（2026-12-12）

iPhone SE 第三代隔离模拟器使用包含窄屏 EPUB 页脚修订的 Release `44e0be3910b187027e4e5d4065f9b9d9b764c20b46fb62506b8ddaa01641159c`，确认系统为最大辅助字号。四份原件通过 SHA-256 校验。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 的拖动取消、确认跳末页、返回原位和精确页码输入 **4／4**。末页依次为第 25、30、38、34 页，日文保留原书第 23 页。

通过 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --progress-scrubber-only --maximum-text-size` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### RD-01 iPhone SE iOS 26.4 最大辅助字号的翻页方向（2026-12-12）

iPhone SE 第三代隔离模拟器使用 Release 可执行文件 `d86ed97f3a13a24d0ac1919ce89356aa2d0995a6eda5b955594cb3cc448bfe88`。七份原件通过 SHA-256 校验。五份日文 EPUB（含两份横竖混排）、阿拉伯文 RTL EPUB 和英文 TXT 的页面边缘正反翻页及文字选区防误翻 **7／7**。两份日文混排另通过首章方向与第二章双向滑动，返回后保留原文位置与原书页标。

测试现在可滚动定位大字号书架中的样书，也可滚动系统选区操作面板，直至高亮按钮可访问。本轮修改限于验收工具。通过 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --direction-only --maximum-text-size` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

**iPad 双页复验。** iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器启用最大辅助字号，安装 Release 可执行文件 `0749072feb7b3d2cb31de1f1a65925c403a817c1e1569cecd1d1fe669ab0ae0c`，七份原件均通过 SHA-256 校验。五份日文 EPUB、阿拉伯文 RTL EPUB 与英文 TXT 的双页正反翻页和选区防误翻 **7／7**。日文混排两份均从第二章第 5–6 页滑到第 7–8 页，再回到原文和原书页标 23。阿拉伯文 RTL EPUB 从第 1–2 页翻到第 3–4 页后正确返回原书页标 12。沿用上面的命令，将 `--device iphone-se` 改为 `--device ipad` 即可复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### SYS-01 Android 当前候选的 TalkBack 与主题切换（2026-12-12）

Android 15 Pixel 6 和 Pixel Tablet 隔离模拟器实装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。TalkBack 与触摸探索启用后，用阿拉伯文 RTL TXT 和日文竖排 EPUB 验证系统浅色、深色、独立暖色纸张、浅色系统下保持暖色纸张，以及恢复跟随系统。仪器检查逐步核对正文可访问、焦点和纸色，手机和平板各 **10／10**。

Android 14 平板镜像缺少 TalkBack，该轮未执行读屏断言。验收脚本现在会在缺包时给出明确原因。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-theme-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，手机使用 `--device phone`。临时构建、签名、样书和隔离模拟器已清理。

### SYS-01 Apple 当前候选的主题切换（2026-12-12）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4（iOS／iPadOS 26.4）隔离模拟器安装同一 Release 可执行文件 `308e8e7f0e3521f11d9888ec70be7860daaec2f649170fd33aae2b581bd5d80e`。两端均核对阿拉伯文 RTL TXT 与日文竖排 EPUB 的入库文件 SHA-256。两份样书分别通过系统浅色、系统深色、独立护眼纸色、切回系统浅色并保留护眼纸色、恢复跟随系统。每阶段检查可访问正文、阅读位置和读区实际纸色，两端各 **10／10**。实体设备的 VoiceOver 播报与焦点交接仍待验收。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-theme-only`，退出码为 0。临时构建、样书和隔离模拟器已清理。

### LIB-01 Apple 当前候选的系统文件批量导入（2026-12-12）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 iOS／iPadOS 26.4 隔离模拟器各从应用内打开系统「文件」选择器，一次选中六语种 TXT／EPUB。应用保持运行时核对书库已写入全部十二项，每份样书恰有一条书目且入库原件 SHA-256 与输入一致。两端各 **12／12**，包含繁体 Big5 TXT、日文竖排 EPUB 与阿拉伯文 RTL TXT／EPUB。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --files-import-only`，退出码为 0。临时构建、样书和隔离模拟器已清理。本轮覆盖系统选择器的有效样书批量导入。正式签名分享扩展的改名重复与损坏附件混合批次仍待真机验收。

### LIB-01b Android 当前候选的重复导入和原件恢复（2026-12-12）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器均安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。原生仪器专项在两端分别通过并发 TXT 导入、改名去重和缺失私有原件后并发重导。恢复后的书目 ID、原件字节、阅读位置、收藏、带注书签和高亮保持一致。空白、空文件和不可识别字节分别返回预期错误，未新增书目或留下部分文件，超限 TXT 也被拒绝。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --import-integrity-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、签名、书库和隔离模拟器已清理。本轮直接验证原生书库导入逻辑，系统分享混合批次另有独立验收。

### RD-04 Android 当前候选的翻译模型与断网缓存（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。五个仪器阶段全部通过，从未下载模型时的提示开始，联网获取模型后核对英译中、英译日、日译英的实际译文，再关闭 Wi-Fi 与移动数据、确认无活动默认网络并结束应用进程。冷启动后三种方向均从已下载模型获得译文。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --translation-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时模型、模拟器、构建和签名已清理。支持本地翻译的 Apple 实体设备仍待验证。

### SRC-02 当前 Android 发布候选的仅 Wi-Fi 下载（2026-12-12）

用 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72` 在 Android 15 Pixel 6 及 Android 14 Pixel Tablet 隔离模拟器通过下载策略仪器测试。两端确认默认网络从已验证蜂窝切到已验证 Wi-Fi，受限任务从等待转为完成，重试策略与原生回归通过。正式运营商网络仍待真机实测。

首轮缺少本地书源服务，停在等待检查点。启动 README 中的临时书源后，以 `python3 -B native/tests/verify_android_multilingual.py --device both --native-only --download-fixture-port 17831 --wifi-download-policy --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 完整复跑，退出码为 0。脚本现会在构建前检查本地主机端口，已验证关闭端口时会直接提示启动书源。临时服务、构建、签名及隔离模拟器已清理。

### FMT-01／FMT-02 当前 Apple 候选在 iPhone iOS 18.1 的六语种实测（2026-12-12）

iPhone 16 Pro 的 iOS 18.1 隔离模拟器安装 Release 可执行文件 `d03a257b7bbf6a3426b0667e180b70e199cc05c02444856695193d67bce15ce4`。六语种 TXT／EPUB **12／12** 经系统文件入口导入并逐本核对 SHA-256，均通过开篇、前后翻页、第二章、末段和冷启动原位续读。繁体 Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复第 16／16 页及原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 20／20、16／16 页。标准和大字号书架筛选通过，英文 EPUB 下划线和 TXT 薄荷绿选区标注保存、重开、删除及再重开 **2／2**。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`，退出码为 0。临时构建、样书和隔离模拟器已清理。

**iPadOS 18.1 双页复验。** iPad Pro 11 英寸 M4 隔离模拟器安装同一生产源码的 Release 可执行文件 `83b35054316180fa2399c920d8cadaaff5ece75cd9cc720a7c4ea5ac8b8769a9`。十二份原件均匹配 SHA-256。六语种 TXT／EPUB 的开篇、双页正反翻页、第二章、末段及冷启动续读 **12／12**。繁体 Big5 TXT、阿拉伯文 RTL TXT 均恢复第 9–10／10 页，日文竖排 EPUB 和阿拉伯文 RTL EPUB 均恢复第 7–8／8 页，日文同时保留原书页标 23。标准和大字号书架筛选通过，日文界面下的 EPUB 下划线和 TXT 薄荷绿标注 **2／2**。沿用前一轮命令，将 `--device iphone` 改为 `--device ipad`，退出码为 0。临时构建、样书和隔离模拟器已清理。

### RD-02 iPadOS 26.4 最大辅助字号的精确跳页待查（2026-12-12）

iPad Pro 11 英寸 M4 隔离模拟器启用最大辅助字号，当前原生 Release 导入十二份样书并全部匹配 SHA-256。首份简中 TXT 通过开篇、双页正反翻页和第二章跳转。精确跳末页时，自动化确认输入框为有效页码 11、「前往」已启用且可命中，但点按后面板仍在，软键盘保持显示。测试中止，其余十一份的最大字号精确跳页未执行。保留输入值、按钮状态和面板关闭断言，以便复现并区分翻页入口与末句加载失败。

尝试调整按钮样式和位置，以及在测试中通过系统键盘按钮收键盘，均未解决，试改已撤回。尚未确认是否能在人工触屏中复现。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --large-text-only`。临时构建、样书和隔离模拟器已清理。

<a id="ipad-accessibility-precise-page-fix"></a>

### RD-02 iPad 最大辅助字号的精确跳页修订（2026-12-12）

iPad 在辅助字号下使用系统数字与标点键盘输入页码，已有页码格式和范围校验继续生效。iPadOS 26.4 的 iPad Pro 11 英寸 M4 隔离模拟器实装 Release `9ea82ac6eb9ed26cc1ae3a1dc47821ef66c5af5d848d3f75faec593b9c16fe37`。最大辅助字号下十二份原件均核对 SHA-256。输入目标页码后点按面板「前往」，十二份样书均通过精确跳末页、返回原位、末段原文与冷启动续读。繁体 Big5 TXT、阿拉伯文 RTL TXT 恢复第 11 页，日文竖排 EPUB、阿拉伯文 RTL EPUB 恢复第 7–8 页，日本样书保留原书页标 23。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --large-text-only`，退出码为 0。

以同一生产源码重建上表 IPA 与应用 ZIP，两份归档的 20 个应用文件逐一一致，主应用和分享扩展均为 arm64、最低 iOS 18.0。构建、样书和隔离模拟器已清理。

**iPadOS 18.1 页码控制复验。** iPad Pro 11 英寸 M4 隔离模拟器以最大辅助字号运行同一生产源码的 Release `bb3c248ac837e2944fde599a21868358d7a7a0dc4c5b848248d0d674815ab9f9`。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 的原件四份均匹配 SHA-256。拖动取消、确认跳转、返回原位及精确页码输入 **4／4**，TXT 均到第 11 页，EPUB 均到第 7–8 页，日文保留原书页标 23。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --progress-scrubber-only --maximum-text-size`，退出码为 0。临时构建、样书和隔离模拟器已清理。

**iPadOS 26.4 页码控制复验。** 同一生产源码的 Release `93c07ed35df15a840d272afcffb523262ad000522098c6eeda144f56e888b9a9` 在 iPad Pro 11 英寸 M4 隔离模拟器上启用最大辅助字号。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 四份原件均匹配 SHA-256。拖动取消、确认跳末页、返回原位和精确页码输入 **4／4**。TXT 均跳到第 11 页，EPUB 均跳到第 7–8 页，日文原书页标仍为 23。将上面的 runtime 改为 `com.apple.CoreSimulator.SimRuntime.iOS-26-4` 即可复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### LIB-01／SYS-02 当前 Apple 候选的混合附件组件复验（2026-12-12）

iPadOS 26.4 隔离模拟器从当前源码构建 Release，用 `native/ios/check.sh` 运行五项 `MobileLibraryTests`。多附件拖放去重及报坏、有效与损坏文件混合导入、分享暂存队列发布、书库写入失败后重试、分享发布时拒绝不可读与超限附件均通过，**5／5**。临时构建、样书和隔离模拟器已清理。该轮覆盖组件中的输入和交接，正式签名扩展从系统分享面板接收真机混合样书包仍待验收。

### LIB-01 iPad 当前候选的原生书架拖放复验（2026-12-12）

iPadOS 26.4 的 iPad Pro 11 英寸 M4 隔离模拟器安装 Release `08ab1c65d0081f62da0d8f17a93d5066d92164124eb73089e1cf2fc0b267159f`。从同窗口的原生测试拖动源分别把类型明确的 PDF 和 ODT 拖入书架，**2／2**，入库原件 SHA-256 与输入一致。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-drop-only`，退出码为 0。临时构建、样书和隔离模拟器已清理。实体 iPad 的跨应用拖放仍待实测。

### 当前 iPhone Release 原生 XCTest 回归（2026-12-12）

iPhone 16 Pro 的 iOS 26.4 隔离模拟器用当前生产源码运行 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -parallel-testing-enabled NO -only-testing:SeaReaderTests`，目标为本次创建的设备 UUID。185 项中 **175 通过、10 跳过、0 失败**，退出码为 0。跳过项依赖额外夹具，包括 Android 跨页 TXT 交换与本机 HTTP 故障服务。同步组件八项均通过。本轮证据为原生 XCTest，实际系统文件入口、精确跳页和 WorkOS 托管授权另见对应实测。临时构建、样书和隔离模拟器已清理。

**补跑本地 HTTP 书源。** 同一 iPhone Release 源码在 iOS 26.4 新建隔离模拟器，按 README 启动临时故障书源并设置 `TEST_RUNNER_SEAREADER_SOURCE_FIXTURE_URL` 和 `TEST_RUNNER_SEAREADER_QUEUE_FAULTS`。以 `-only-testing:SeaReaderTests/MobileSourceTests` 复跑，**22／22** 通过，此前默认跳过的八项 HTTP 夹具用例均执行。实测覆盖断流重试、重开后的非零 Range 续传、错误范围清理、空响应重试、取消清前缀、超限中断和书源下载入库。首次主机就绪探测未连接到回环服务，使用明确绕过代理的回环探测后完整通过，退出码为 0。临时服务、构建、样书和隔离模拟器已清理。

**补跑 Android ↔ iPhone 跨页 TXT 交换。** Android 15 Pixel 6 用当前候选 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72` 导出跨页 TXT 和 Windows v1 阅读数据。iPhone 16 Pro 的 iOS 26.4 隔离模拟器用当前 Release 在 `MobileExchangeTests/testCrossPageTXTExchangeFromAndroid` 实际合并两次，冷重开后仍只有一条标注，引文与附注一致，随后重新导出。Android 读取 iOS 导出文件，核对原有两页分段和唯一标注，往返各阶段退出码为 0。按 README 的跨页 TXT 往返入口复跑。临时签名、交换样本、构建和隔离模拟器已清理。

### RD-04 当前 Android 候选的系统文件图片 OCR（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。从系统文件选择器选取三份图片，正常图片识别后复制，前台进程读取系统剪贴板与识别文本一致。空白 PNG 和截断 PNG 均显示相应错误并禁用复制，**3／3**。通过 `python3 -B native/tests/verify_android_multilingual.py --device phone --image-ocr-files-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时构建、签名、图片和隔离模拟器已清理。

**最低系统复验。** Android 8.0 Pixel 2 隔离模拟器实装同一发布 APK。系统文件选图后，正常图片的识别结果与前台读取的剪贴板一致，空白与截断 PNG 均显示相应错误并禁用复制，**3／3**。沿用上一条命令改为 `--device api26`，退出码为 0。临时签名、构建、图片和模拟器已清理。

### RD-04 当前 Apple 候选的图片 OCR（2026-12-12）

iPhone 16 Pro iOS 26.4 隔离模拟器的 Release `MobileOCRTests` **3／3**，覆盖正常、空白和损坏图片，扫描 PDF 保存及搜索，以及 CBZ／AZW4 原稿页 OCR 往返。iPad Pro 11 英寸 M4 的 iPadOS 26.4 模拟器从原生设置使用系统「文件」选取三张样图，**3／3**。正常图的识别结果写入剪贴板后独立回读为 `SILVER LIGHTHOUSE`，空白和截断样图分别提示原因，均无复制入口。

首轮系统选择器返回时 XCTest 查询跨进程无障碍节点中断。测试改为先确认识别结果元素出现，再用 XCTest 元素谓词验证内容。通过 `python3 -B native/tests/verify_apple_ocr_files.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑，退出码为 0。样图、临时文件提供应用、构建和隔离模拟器已清理。

**iPhone 系统照片复验。** iPhone 16 Pro 的 iOS 26.4 隔离模拟器使用当前 Release，从设置打开图片文字识别，经系统「照片」选择大尺寸 JPEG，识别并复制 `SILVER LIGHTHOUSE`，独立回读剪贴板一致。扫描应用数据容器，未找到与源照片逐字节相同的副本。复跑用 `python3 -B native/tests/verify_apple_ocr_files.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --photos-only`，退出码为 0。临时图片、构建和隔离模拟器已清理。

### Android 8.0 当前候选的账户恢复与离线退出（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。借助模拟传输和系统 Keystore 验证本机同步记录读取失败时保留日志及凭据，恢复后沿用原设备会话，无需重新打开 WorkOS。离线退出先清理本机会话，再尝试在线撤销。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-offline-sign-out-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、测试签名和隔离模拟器已清理。[实际线上四端授权与同步](#workos-public-all-four-native)

**Android 8.0 账号切换复验。** 同一发布 APK 使用模拟同步传输，在 Pixel 2 隔离模拟器通过固定版 EPUB 物理页与书签上传、同页同步保留片段与视口、远端换页、冷启动 SQLite 恢复，以及流式 EPUB 原文锚点往返。SQLite v30 迁移、书签名称、A → B → A 隔离和原生书签冲突处理均通过，含输入过期、书目恢复和旧队列重放。复跑将上述命令的专项参数换成 `--cloud-account-switch-only`，三个仪器阶段均通过，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

### FMT-01／FMT-02 当前 Android 候选在最低系统的六语种冷启动（2026-12-12）

Android 8.0 Pixel 2 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。六语种 TXT／EPUB 逐本经系统文件入口打开，移除下载副本后结束进程并从书库重开，末页及原文 **12／12**。繁体 Big5 TXT 恢复第 20 页，日文竖排 EPUB 恢复第 16 页，阿拉伯文 RTL TXT／EPUB 分别恢复第 25、20 页。用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cold-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时签名、样书和隔离模拟器已清理。

<a id="android-current-api26-full-multilingual"></a>

**Android 8.0 当前 APK 完整阅读复验（2026-12-13）。** 同一 APK 在 Pixel 2 隔离模拟器通过六语种 TXT／EPUB **12／12** 与五项旧编码检查 **5／5**。Big5 TXT 从 GB18030 改回 Big5 时原文 UTF-16 偏移保持 1712。日文竖排 EPUB 验证注音、行内横排数字、左右页缘及旋转后搜索回跳。阿拉伯文 RTL TXT／EPUB 验证拉丁混排及本地数字跳页，EPUB 另通过系统触摸滑动。英语 TXT、日文竖排 EPUB 和阿拉伯文 EPUB 的进度滑杆均通过。用上一段命令去掉 `--cold-only` 复跑，退出码为 0。临时构建、签名、样书和模拟器均已清理。

### VIS-01 当前 Android 候选的原生书架外观（2026-12-12）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。暖纸、清透、墨色在标准与 200% 字号下共 **12／12**；标准字号手机为 3／2／3 列，平板为 5／4／5 列，200% 时手机均为两列、平板均为三列。两端两档字号的列表与封面切换、收藏增删及取消系统导入均通过。平板 200% 从全宽缩至 1700 px 时仍可从菜单进入书架管理，恢复后管理回到侧栏。

通过 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-layout-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时样书、签名和隔离模拟器已清理。

### VIS-01 当前 Apple 候选的原生书架外观（2026-12-12）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 iOS／iPadOS 26.4 隔离模拟器安装同一 Release `b3a12ad8edde0414f0a8eb0dfd00484ce8bcc451fa51c6b7914b155b840546dc`。每端逐本导入十二份样书并核对原件 SHA-256。两端在标准和最大辅助字号下分别通过暖纸、清透和墨色书架网格检查，合计 **12／12**。同一本书的列表菜单、收藏增删、格式筛选、取消系统导入后返回书架均通过。

通过 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-layout-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### RD-03 当前 Android 候选的阅读时暂缓熄屏（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。两端均从原生排版菜单操作暂缓熄屏，核对窗口标记默认关闭、开启后应用到正文、打开排版面板或返回书架时释放、关闭面板及重新进入阅读时恢复。再次关闭后设置持久化，**2／2**。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --reading-display-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、签名和隔离模拟器已清理。实体设备的实际熄屏时间仍待验收。

### RD-03 当前 Apple 候选的阅读时暂缓熄屏（2026-12-12）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 iOS／iPadOS 26.4 隔离模拟器实装同一 Release `eb963ae54f6439beb92ca5ef2e3e7fed58dc80488707a76f0e62493949bb5fe3`。两端各导入一份原件哈希一致的样书，从原生排版菜单核对暂缓熄屏默认关闭、开启、终止并重新打开后保留启用，以及再次关闭，**2／2**。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --reading-display-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。实体设备的实际熄屏时间仍待验收。

### SYS-01 当前 iPad 候选的最大辅助字号分屏（2026-12-12）

iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器安装含精确跳页修订的 Release `a7751dfbf15a04ba32370d0e8abb7429387e1bd30bc9c9f1a783fbd2978dae48`，启用最大辅助字号。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 的四份入库原件匹配 SHA-256。与 Safari 实际分屏，读区宽度均为 834 → 412 → 834 pt。四份样书均保持原文位置，窄窗可打开并返回临时目录，全宽恢复停靠目录和已选章节，**4／4**。

通过 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only --maximum-text-size` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。实体平板分屏仍待验收。

**iPadOS 18.1 分屏复验。** 当前 Release `7e0af2b4ae1f6fd9ae49f0c506cbd7ace5fb4880abd2da7cffc732884cf0d07b` 在最大辅助字号下经旧版系统多任务菜单与 Safari 分屏。四份入库原件均匹配 SHA-256。Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 的窗口均从 834 pt 缩到 504 pt，再回到全宽，原文位置、临时目录的选择和恢复后的停靠目录 **4／4**。复跑将上一条命令的 runtime 换成 `com.apple.CoreSimulator.SimRuntime.iOS-18-1`，退出码为 0。

首轮前两份通过，第三份查询系统多任务菜单时连接中断。该次系统崩溃报告显示 `EXC_BAD_ACCESS`，触发线程为 `XCTAutomationSupport` 的日志故障回调，调用链包含 `__LIBTRACE_CLIENT_QUARANTINED_DUE_TO_HIGH_LOGGING_VOLUME__`；同一生产源码在全新隔离模拟器未复现。保留系统崩溃报告 `SeaReader-2026-12-12-212135.ips` 供后续诊断，临时构建、样书与隔离模拟器已清理。

### SYS-01 当前 Android 平板候选的竖排正文无障碍节点（2026-12-12）

Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`，使用 WebView 113.0.5672.136。分别在无障碍服务早接入、晚接入和持续接入的情况下关闭停靠目录。重排后 **16／16** 页保留同一个 WebView 和文档，并在稳定后暴露正文节点。一次重排前初次取样为零，重排后连续两次取样均读到 33 个正文节点。可用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --vertical-dock-accessibility-diagnostic --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。本轮覆盖关闭应用内停靠目录，系统分屏中的焦点与实际播报另待实测。

**Android 15 平板复验。** 同一发布 APK 装入 Pixel Tablet 隔离模拟器，WebView 为 124.0.6367.219。无障碍服务早接入、晚接入、持续接入分别验收 2、2、12 页。十六页在重排前均有正文节点，关闭停靠目录后仍保有同一文档及可读正文，系统树和已取样的本地树无空页，**16／16**。将上述命令的设备参数换为 `--device tablet35` 即可复跑，退出码为 0。临时签名、构建、样书和隔离模拟器已清理。

### SYS-01／RD-04 当前 Android 候选的固定 EPUB 读屏标注操作（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`，启用 TalkBack 和触摸探索。原生仪器使用系统无障碍操作分别激活两条引文相同的固定版 EPUB 笔记和一个独立高亮，删除一条笔记后验证剩余笔记仍可单独激活。以 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-fixed-note-actions-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时签名、构建、样书和隔离模拟器已清理。本轮核对目标焦点与动作，分屏焦点和语音不在本次专项内。

### SYS-01／LIB-02 当前 Android 候选的 TalkBack 书架操作（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`，启用 TalkBack、触摸探索和 200% 系统字号。两本长标题样书的列表行操作按钮均可通过完整书名分别取得无障碍焦点并打开菜单。逐本加入和移出收藏后检查书库记录，确认操作指向正确书目。通过 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-shelf-actions-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时构建、样书、签名和隔离模拟器已清理。

### SYS-01 当前 Android 候选的 TalkBack 正文焦点恢复（2026-12-12）

Android 15 Pixel 6 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`，启用 TalkBack 与触摸探索。阿拉伯文 RTL TXT 在系统浅色、深色、独立暖色纸张、切回浅色保留暖色及恢复跟随系统的五个检查点均通过，包含系统主题变化后自动恢复原正文焦点。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-text-focus-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

### 当前 iPad 候选的 WorkOS 原生入口（2026-12-12）

iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器安装含精确跳页修订的 Release `4761ef645e6f15f3b43404ceac01611a295db910a1130299a26c4366e3001f6d`。从原生设置分别核对简体中文、英语、日语中的账号界面和 WorkOS 登录或注册入口，**3／3**。用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --cloud-account-only` 复跑，退出码为 0，临时构建与隔离模拟器已清理。本轮未使用真实账号。[四端线上认证与同步](#workos-public-all-four-native)

### Android 当前候选的签名后归档校验（2026-12-12）

在受控临时目录中用一次性测试证书签署当前发布 APK，签名前后应用负载一致。Android Build Tools 35.0.0 验证 API 26 起的 APK 签名，v2、v3 校验通过，签名后的 16 KB ZIP 对齐也通过。临时签名和测试 APK 已清理。真机验收仍需正式分发密钥及实体设备。操作见[构建与签名说明](README.md)。

### WorkOS 与同步服务的当前回归（2026-12-12）

运行 `scripts/with-scratch.sh node website/workflow.mjs check`，临时 D1 上的自动测试 **24／24** 通过。覆盖原生授权兑换只生成一个设备会话、取消与过期、WorkOS PKCE、账号隔离、设备撤销、并发进度冲突、书签墓碑和私有原书哈希校验。中英日 15 个官网页面 HTTP 冒烟通过，未登录的快照请求返回 401，Wrangler 部署预检退出码为 0。临时数据库和构建已清理。本轮仅查询线上内测的认证能力，返回 WorkOS 可用、注册开启、旧邮件验证码关闭。[真实四端登录与同步](#workos-public-all-four-native)

### SRC-01／SRC-02 当前 Android 候选的旧编码与旧格式书源（2026-12-12）

Android 15 Pixel 6 隔离模拟器实装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。从原生 RSS／OPDS 书源对 Big5 TXT、旧 MOBI、AZW3/KF8 和带查询参数的 Huffman MOBI 执行目录系统返回、下载、预览、正式入库、移除下载任务后冷启动，**4／4**。四份私有库原件的 SHA-256 均与 HTTP 服务样本一致。通过 `python3 -B native/tests/verify_android_multilingual.py --device phone --catalog-download-formats-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时服务、签名、样书和隔离模拟器已清理。

### SRC-01／SRC-02 当前 Apple 候选的 Big5 书源往返（2026-12-12）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装 Release `e3b8f43dec8bea81e6bf068e2473931c1081270bd2763bd5c6e43b682cbf0ee9`。两端实测读取 HTTP 声明 Big5 的 RSS，下载以 `.html` 结尾的 Big5 TXT，预览、入库并清除下载后冷启动续读，**2／2**。iPhone 恢复第 16／16 页，iPad 恢复第 8／8 页，均读到第二章末段。两份入库原件 SHA-256 均为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`。用 `python3 -B native/tests/verify_apple_big5_rss.py --device iphone --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --html-endpoint` 复跑，退出码为 0。临时服务、构建、样书和隔离模拟器已清理。

### SRC-01 当前 Apple 候选的 OPDS 长目录返回（2026-12-12）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装 Release `52a37a2744111dc852eddcecb6a7b589a518db82d839907ad26444eb664c5129`。两端从原生订阅界面打开长目录，实测滚动到第 31 卷并进入子目录。返回与冷启动后可在原视口重新打开同一卷。每端服务端均记录一次目录、四次第 31 卷子目录和一次下一页请求，全部返回 HTTP 200。以 `python3 -B native/tests/verify_apple_catalog_return.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑，退出码为 0。临时服务、构建和隔离模拟器已清理。

### SRC-01 当前 Android 候选的 OPDS 返回焦点（2026-12-12）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。两端通过原生输入焦点打开 OPDS 第 17 卷、下一页和订阅，再逐次用系统返回。手机第 17 卷与下一页焦点恢复在 y=2043 px，订阅 y=422 px；平板分别为 y=1384 和 y=272 px。三个返回入口在两端均通过。通过 `python3 -B native/tests/verify_android_multilingual.py --device both --catalog-return-focus-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，退出码为 0。临时服务、签名、构建及隔离模拟器已清理。

**OPDS 刷新位置复验。** 同一发布 APK 在 Android 15 手机和 Android 14 平板隔离模拟器上刷新长目录。服务端插入九条同名条目后，手机可见的第 19–28 卷、平板可见的第 18–26 卷保持原列表坐标；同名新增条目未挤走当前条目的定位。将上一条命令的专项参数换为 `--catalog-refresh-position-only` 即可复跑，两端均通过，退出码为 0。临时服务、构建、签名和隔离模拟器已清理。

### RD-02 当前 iPhone 候选的竖排及 RTL 搜索回跳（2026-12-12）

iPhone 16 Pro 的 iOS 26.4 隔离模拟器安装 Release `8e61461758d3aff8577805eccc33d7ec3113738b48f1c01be91feb52808e5869`。日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 共三份，各核对原件 SHA-256、原生搜索结果、旋转后原文命中和返回原位，并以像素采样检查命中高亮及返回后清除，**3／3**。阿拉伯文 TXT／EPUB 另核对阿拉伯数字与波斯数字触发的页码跳转，**2／2**。通过 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --search-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

**iPad 双页搜索复验。** iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器安装同一生产源码的 Release `8850ae68ebd8ac5d9962a78572e18a556fb5fc1f03ca3d12c938ed713e547190`。三份入库原件 SHA-256 一致。日文竖排 EPUB 与阿拉伯文 RTL TXT／EPUB 的命中高亮、横竖屏切换、返回原文位置及清除临时高亮 **3／3**；阿拉伯和波斯数字跳页 **2／2**。沿用上一条命令，将设备改为 `--device ipad`，退出码为 0。临时构建、样书和隔离模拟器已清理。

### RD-02 当前 Android 候选的跨批搜索与原文回跳（2026-12-12）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。两端均通过重开查找后恢复第二批和已选命中、连续两次返回原位、保存未提交草稿，以及主动清除、换编码和换书后重置。流式 EPUB 另通过实际触摸在第 250 与 251 条间双向跨批跳转，核对原文高亮、选中行、返回历史及跳过 OCR 命中。通过 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-find-continuity-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk` 复跑，四个仪器阶段均通过，退出码为 0。临时构建、样书、签名和隔离模拟器已清理。

### RD-02 当前 Apple 候选的跨批搜索与连续回跳

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装同一 Release `26d7dfb86fd6fb840fdfcfb25e8deeba3d7a7e1bb823110632b2be4aa41abdbe`。两端各校验样书原件 SHA-256，从第 271 条命中重新打开查找，确认该条仍可见且选中。选择第 291 条后连续两次返回原位，依次恢复第 271 条与最初的正文位置，**2／2**。通过 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --reader-find-continuity-only` 复跑，退出码为 0。临时构建、样书和模拟器已清理。

### RD-02 当前 Apple 候选的 EPUB 相邻搜索命中（2026-12-13）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装同一 Release `2ad6055c732f5a6ad8c72aa8ca4fd6de76e5213b157d8381720f9439e643eba6`。两端各导入并校验两份原件的 SHA-256，通过固定版 EPUB 同页及跨页相邻命中触摸操作，以及流式 EPUB 跨批次命中导航，共 **4／4**。通过 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --epub-find-step-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### SYS-01／RD-02 当前 iPad 候选的查找快捷键（2026-12-13）

iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器安装 Release `9e2270ba5f731137b9e9af4c47b30394db41eaa087e08f35109e9800f6c7ff9c`，导入英文 EPUB 后核对原件 SHA-256。用注入的 Command-F 打开查找，触控关闭后保持原页；通过阅读器原生按钮前后翻页并返回，随后再次用 Command-F 打开查找。以 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --hardware-keyboard-only` 复跑，退出码为 0。临时构建、样书和模拟器已清理。实体外接键盘操作仍待验证。

### LIB-03 当前 Android 候选的首页续读与焦点（2026-12-13）

Android 15 Pixel 6 及 Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。两端均核对首页三张可横滑续读卡、第四本从「全部在读」打开，以及阅读返回后的书卡位置与输入焦点。首轮手机仪器异常退出，输出不足以定位原因；同一 APK 在新建隔离模拟器完整复跑，两端均通过，退出码为 0。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --home-resume-cards-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`。临时构建、样书、签名和模拟器已清理。

### LIB-03 当前 Apple 候选的首页多书续读（2026-12-13）

新增可重复的原生界面验收，用四份两页 PDF 在隔离书库预置第 2 页。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 模拟器安装同一 Release `492b7e45a0df41611541c2aa3c2bc416199553a6ffd6aa0da78d749e0fb3de7e`，每端四份夹具均匹配 SHA-256。两端从首页三张续读卡横滑到第三本，打开第 2 页并返回，原书卡仍可直接点按。再从「全部在读」打开第四本，同样恢复第 2 页，**2／2**。通过 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --home-resume-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

**18.1 兼容复验。** 旧版 XCTest 查询屏外书卡是否可点按时报告无有效触点。测试改为核对书卡可见范围，滚动后在卡片内部点按。iPhone 16 Pro（iOS 18.1 和 26.4）与 iPad Pro 11 英寸 M4（iPadOS 18.1）均通过第三本续读、返回原卡位置及从完整列表打开第四本第 2 页。本轮 iPhone 两套系统使用同一 Release `1108a5d3fc2546df8107820c90441c7962f5c2b68ca3531c1b8eceb48adea031`，iPad 使用相同生产源码的 `2cb147ef13b299d70d20060923b2495404ea5cb9f7a4df8d6311ff2e3d91622c`，四份样书各运行均核对 SHA-256。复跑沿用 `--home-resume-only`，可重复指定两个 runtime。临时构建、样书和隔离模拟器已清理。

**iPadOS 26.4 复验新版续读测试。** iPad Pro 11 英寸 M4 隔离模拟器使用 Release `0994fa7a9527cefa13e207a1ac4dceb91608648db3b03ebe183c4f310c450e16`，核对四份 PDF 原件 SHA-256，用修订后的卡片可见范围断言及内部触点通过第三本续读和返回、第四本完整列表续读。以 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --home-resume-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

<a id="apple-series-filtered-viewport-fix"></a>

### LIB-02 Apple 系列筛选后的返回位置修订（2026-12-13）

iOS 26.4 的 iPhone 模拟器复现从筛选结果进入系列卷册后，活动的系统搜索遮住返回入口。结束搜索再返回时，可见首行偏移五项。修订在进入卷册时先保存筛选文本并关闭搜索界面，使用实际可见的第一项作为返回锚点。返回时恢复筛选与列表位置。

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器安装 Release `7a3d9f2200dea98969ec2662ae06b96190ccc8981ddd474436ff4d07234c4104`，18.1 隔离模拟器安装同一生产源码的 `57444d417800c028e23fa12d73d59596e503813311d527d051f7fd7df95835fd`。四次均打开筛选列表的深处卷册，验证普通返回、冷启动恢复原文、再次返回原筛选视口，并核对续读检查点保存筛选及锚点。以 `python3 -B native/tests/verify_apple_multilingual.py --device both --series-overview-only` 分别指定两种系统运行时复跑，两轮退出码均为 0。

同一生产源码重建上表未签名设备包，IPA 与应用 ZIP 的 20 个应用文件逐一一致。临时构建、样书和隔离模拟器已清理。

**系列修订后的小屏书库回归。** iPhone SE 第三代 iOS 26.4 隔离模拟器安装 Release `1d3166ae172c3375cc3a2f4656a57b7e55f3fb14807e9a02c2f3a8a404320125`，十二份原件 SHA-256 均一致。标准与最大辅助字号下三套外观 **6／6**，格式筛选、同书列表操作与收藏增删、取消导入后返回书库均通过。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-layout-only`，退出码为 0。临时构建、样书及隔离模拟器已清理。

**Android 系列位置对照。** Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`，筛选后打开第 18 项。工具栏返回、系统返回与冷启动续读后，均保留第 16 项的 y=-11 px 锚点及全部可见条目，手机 14 项、平板 13 项，**2／2**。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --series-overview-viewport-only --apk release/android/064e6e03907a-f571a5e3dc79/SeaReader-Android-unsigned.apk`，退出码为 0。临时构建、样书、签名及模拟器已清理。

**系列修订后的 iPad Release XCTest。** iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -parallel-testing-enabled NO -only-testing:SeaReaderTests` 运行当前源码，目标指定该设备 UUID。185 项中 **174 通过、11 跳过、0 失败**；69 项布局、八项同步和三项 OCR 均通过。跳过项为八项外部 HTTP 夹具、Android 跨页交换、独立 KindleGen 样本与仅适用于 iPhone 的竖排页边距测试。退出码为 0，临时构建、样书和隔离模拟器已清理。

**系列修订后的 iPhone 六语种整套回归。** iPhone 16 Pro 的 iOS 26.4 隔离模拟器安装 Release `731628b52a8e13de228036388523bcd718f22e2d2cbf895d0cd96f292e840a99`。十二份样书均经系统文件入口导入并匹配 SHA-256，逐本通过开篇、正反翻页、章节、末段和冷启动续读，**12／12**。Big5 TXT 恢复第 16 页，日文竖排 EPUB 恢复第 16 页与原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 20／16 页。两档字号的书架检查与 EPUB 下划线、TXT 薄荷绿标注回归也通过。以 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

<a id="apple-current-ipad-accessibility"></a>

**系列修订后的 iPad 最大辅助字号整套回归。** iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器安装包含精确跳页与系列返回位置修订的 Release `cb5a8c6c18cce7c27a79060343f5b8de0d8af4dd69c4a14e4b3e1cb2eccfd13d`。确认系统使用最大辅助字号，十二份 TXT 和 EPUB 样书经系统文件入口导入并匹配 SHA-256，开篇、翻页、跨章、末段与冷启动续读 **12／12** 通过。Big5 TXT 与阿拉伯文 RTL TXT 均恢复到第 11 页，日文竖排和阿拉伯文 RTL EPUB 均恢复到第 7–8 页，日文竖排 EPUB 同时恢复原书页标 23。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --large-text-only`，退出码为 0。临时构建、样书和隔离模拟器已清理。

**iPad 最大辅助字号下的系统分屏。** 同一系列修订后的生产源码在 iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器构建 Release `96f73581fd08a562f33e9f646ce396d0772d426d43aff5bb3d0001f32908800e`。确认最大辅助字号及四份原件 SHA-256。Big5 繁体 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 均与 Safari 实际分屏，经过 834 → 412 → 834 pt，保持阅读位置与章节，恢复全宽后重现停靠目录，**4／4**。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only --maximum-text-size`，退出码为 0。临时构建、样书与模拟器已清理。

**iPhone SE 在旧版系统和最大辅助字号下的整套回归。** iPhone SE 第三代的 iOS 18.1 隔离模拟器安装系列筛选修订后的 Release `30c53e50dca46a3a2ad86e7c37893e47fab8a2c9fc0bb46b4482fe57f63c941b`。十二份样书经系统文件入口导入并匹配 SHA-256，开篇、翻页、章节跳转、末段和冷启动续读 **12／12**。Big5 繁体 TXT 恢复第 25 页，日文竖排 EPUB 恢复第 30 页及原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 38／34 页。以 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --large-text-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### Android 原生设备撤销与失效会话（2026-12-13）

Android 8.0 Pixel 2、Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装当前 Release APK `064e6e03907a9de254ac1231804a788f491e493b3f69d40fe7b0bc4d0a62ce72`。通过原生账户弹窗，三端均识别本机设备，取消撤销后继续显示另一台设备，确认撤销后收起该设备且保留本机凭据。模拟服务对本机下一次设备列表请求返回 401 后，应用清除 Keystore 保护的会话并恢复登录入口。同期本机同步记录恢复和离线退出通过。复跑使用 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only --apk <当前 APK>`，最低版本另指定 `--device api26`，两轮退出码为 0。本轮使用模拟传输，临时构建、签名和模拟器已清理。

<a id="android-workos-reopen"></a>

### Android 原生 WorkOS 登录页重开和取消（2026-12-13）

从浏览器返回原生账户页时，可以重新打开同一次 WorkOS 授权，也可以取消后发起新授权。Android 8.0 Pixel 2、Android 15 Pixel 6 和 Android 14 Pixel Tablet 实装新 Release APK。原生仪器拦截系统浏览器 Intent，并通过模拟传输核对重开复用原服务端授权请求、取消后发起第二条独立请求，**3／3**。会话恢复、离线退出和设备撤销同时通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only --apk <当前 APK>`，最低版本另指定 `--device api26`。真实托管登录见[线上四端验收](#workos-public-all-four-native)。本轮临时构建、签名和模拟器已清理。

<a id="android-workos-aab-16k"></a>

### Android WorkOS 修订 AAB 的 16 KB 分包验收（2026-12-13）

当前 AAB `a99091d060bc1e4b5464176cd7d5a63c223af7308509831eabd4897ef56a72eb` 由 Bundletool 1.17.2 在 Android 15 Pixel 6 隔离模拟器实际安装。运行时内存页为 16,384 字节，基础、arm64 和 xxhdpi 三份分包均匹配设备端 SHA-256。逐本从系统文件入口打开样书，跳末页，结束应用进程并移除下载副本。简中、英语、韩文、繁体中文、日文和阿拉伯文 TXT／EPUB 从书库冷启动均读回末句，**12／12**。Big5 TXT 第 15 页，日文竖排 EPUB 第 14 页，阿拉伯文 RTL TXT／EPUB 分别第 18、14 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>`，退出码为 0。本轮临时 SDK 使用独立的命令行工具及模拟器，连接共享平台和构建工具，在临时目录安装 Android 35 的 16 KB 镜像。镜像、签名、分包、样书和模拟器已清理。正式签名及实体安装仍待验收。

### Android WorkOS 修订候选的覆盖安装（2026-12-13）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 先安装回退 APK `064e6e03907a-f571a5e3dc79`，从系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT，逐本读至末页并移除下载副本。用同一测试证书覆盖安装当前 APK `f378ae5e6dff-a99091d060bc`，两个设备均核对实际安装的签名 APK SHA-256 `330a904b5b5b74e23766183857ca5b0daf864c8587f71af1f3ae37fd0002c6f1`。从原书库冷启动续读 **6／6**，手机版分别恢复第 15、14、18 页，平板分别恢复第 13–14、10、13–14 页，均读回原文末句。手机测试期间有一次系统界面树为空，测试重试后继续执行并通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --cold-only --upgrade-from <回退 APK> --apk <当前 APK>`，退出码为 0。临时签名、样书、构建及模拟器已清理。本轮验证书库和续读，正式签名真机与账户会话的覆盖安装仍待验收。

**覆盖安装后的 Android 账户会话。** 在 Android 8.0 Pixel 2、Android 15 Pixel 6 和 Android 14 Pixel Tablet 的隔离模拟器上，从上一段的回退 APK 覆盖安装同一个当前候选。旧版把测试会话写入系统 Keystore 保护的本地存储，新版冷启动读回同一账户、设备和凭据，原生账户页显示邮箱及可用的同步按钮，**3／3**。每端同时核对替换包哈希、Big5 繁体 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 的原末页与末句，**9／9**。使用同一覆盖安装命令加 `--verify-upgrade-session`，最低版本另指定 `--device api26`。测试会话为本地夹具，未访问 WorkOS。临时构建、签名、样书和模拟器已清理。

### SYS-02 iPadOS 26.4 当前候选覆盖安装（2026-12-13）

iPad Pro 11 英寸 M4 隔离模拟器从系列筛选修订前的 `fcc7cff1` Release 原地升级，旧、新可执行文件 SHA-256 分别为 `e62fc69cde3ff4e5587cd7b2fc4a176f77b090d9793befaab403beb0b8032425` 与 `236cebf98d5436da9783c34d12029218a6b6535c827477f13b2dd262f2d9f5f2`。三份原书升级前后均匹配入库 SHA-256，保存的原文锚点一致，冷启动从原书库读回末句 **3／3**。Big5 繁体 TXT 和阿拉伯文 RTL TXT 均保持第 9–10 页，日文竖排 EPUB 保持第 7–8 页及原书页标 23。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --replace-from-ref fcc7cff1`，退出码为 0。临时构建、样书与模拟器已清理。本次覆盖原书和续读，书签与笔记的覆盖安装证据见[此前专项](#apple-current-in-place-preservation)。

**iPadOS 26.4 书签覆盖安装复验。** 同一复跑入口用旧版为三份样书各在开篇添加一条书签，再读到末段。覆盖安装后先检查三份原书的 SHA-256、续读锚点与完整的书签记录，包括 UUID。在新版阅读器的原生标注面板中，三本书均可点按旧版第 1 页书签，读到开篇原文，再跳回原末段，**3／3**。本轮替换的模拟器 Release 可执行文件为 `469968efe41f39354402abc47b8a44935aaa31c5c78c1be6ad44e5326d0b0132`。测试退出码为 0，临时构建、样书和模拟器已清理。

**iPhone iOS 18.1 书签覆盖安装复验。** iPhone 16 Pro 隔离模拟器从 `fcc7cff1` 覆盖安装当前 Release `bd754d8a9ab3a943a9f13cc0fa3c489ed63a9efd8a36d7101116b7ed10d78d48`。三份原书 SHA-256、原文位置和书签 UUID 全部保留。逐本从新版标注面板点开旧书签，读到开篇，再跳回同一末段，**3／3**。Big5 TXT 与日文竖排 EPUB 均保持第 16 页，后者保留原书页标 23，阿拉伯文 RTL TXT 保持第 20 页。

首轮在查找书签按钮时触发 iOS 18.1 的 `XCTAutomationSupport` 日志回调崩溃。改为每份样书在独立 XCTest 进程执行，保留升级前后的所有断言，复跑退出码为 0。使用上一小节命令，设备改为 `--device iphone`，运行时改为 `com.apple.CoreSimulator.SimRuntime.iOS-18-1`。临时构建、样书、模拟器及本轮崩溃报告已清理。

### SYS-02 iOS 合并 EPUB 默认布局后立即结束进程（2026-12-13）

iPhone 16 Pro 的 iOS 18.1 隔离模拟器安装当前 Release `f36f4b6c854d6a28f7904c3c0518e7ae1154770418e05a0360d358e41c3744a7`。从系统文件选择器导入声明 EPUB 默认连续滚动的 Windows v1 阅读数据。出现「已合并阅读数据」后，测试直接终止应用进程，未先按 Home 或关闭提示。重开后导入声明分页的另一份数据，确认已有偏好仍优先，从系统文件选择器导出的 Windows v1 JSON 仍为 `epub-reading-mode: scroll`。原 EPUB 实测可连续滚动，重开仍使用连续滚动，并可单独改为单页。原件 SHA-256 一致。

使用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --epub-exchange-only` 复跑，退出码为 0。当前版本未复现历史记录中的终止后偏好丢失。本轮使用 XCTest 的进程终止，正式签名真机待复验。临时构建、样书、导入导出文件和模拟器已清理。

**iPadOS 26.4 复验。** iPad Pro 11 英寸 M4 隔离模拟器安装 Release `09f39df6bfb7450aa81124604f48982373a869b60ea704c8c28f61391d7f917f`。从系统文件导入连续滚动偏好后，出现合并成功提示即终止应用。重开后再导入分页偏好，导出的 Windows v1 JSON 仍为 `scroll`。同一原 EPUB 可连续滚动，重开后保持设置，也可单独改为单页。原书 SHA-256 一致。

最初两轮测试点按合并按钮后，iPad 的嵌套表单停在预览。测试改为等待按钮可点按、使用按钮中心触点，并仅在原表单仍显示时重试一次，完整复验通过。生产代码无改动。复跑沿用上一小节命令，指定 `--device ipad` 和 `com.apple.CoreSimulator.SimRuntime.iOS-26-4`，退出码为 0。临时构建、文件和模拟器已清理。

**Android 15 EPUB 偏好终止和重导复验。** Pixel 6 隔离模拟器安装含 WorkOS 登录恢复的 Release APK `f378ae5e6dff06b7654f8aebb50f7dcaeede811029fb6678184b285c79120e5a`。由系统文件选择器合并 Windows v1 EPUB 连续滚动偏好，在成功提示仍显示时强制停止应用。重启再合并分页偏好，第二次强制停止后，磁盘偏好仍为 `CONTINUOUS`。两次读取书库均核对原书 SHA-256、已有书签与本机续读位置未变，从原生书库重新打开后读回原文。同期覆盖取消、截断和超限文件拒绝、以纯文本或不可识别二进制类型提交 JSON，以及重复导入保留本机进度。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --epub-system-exchange-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和模拟器已清理。

**Android 14 平板复验。** Pixel Tablet 隔离模拟器安装同一 Release APK，经系统文件导入连续滚动偏好，合并成功后立即停止，重开并导入冲突的分页偏好。两次读回磁盘设置均为 `CONTINUOUS`，原书 SHA-256、本机续读锚点和已有书签均保持。冷打开英文 EPUB 后读回开篇原句，在原生「排版 → 阅读布局」核对「连续滚动」已选中。先前试跑的读盘检查通过，自动化分别卡在布局菜单的关闭操作与工具栏展开判断。修订测试按可见控件进入布局菜单，读取其实际选中项；完整复跑退出码为 0。命令沿用上一段，将设备改为 `--device tablet`。临时构建、签名、样书及模拟器已清理。

**Android 8.0 最低版本复验。** Pixel 2 隔离模拟器安装同一 Release APK，从旧版系统文件选择器导入 iOS 导出的 Windows v1 阅读数据。取消合并后原书库保持初始状态，正式合并后冷启动恢复第 7 页及偏移 339。截断和超限文件均被拒绝，纯文本及未知二进制类型的等价 JSON 可进入预览或合并，重复合并保留本机续读及唯一原书签。连续滚动偏好在成功提示后立即强制停止，冷启动再导入分页偏好，磁盘记录与原生布局所选仍为连续滚动，原书 SHA-256 一致。复跑沿用手机命令，指定 `--device api26`，退出码为 0。临时构建、签名、样书和模拟器已清理。

**Android 15 Windows v1 系统文件导出。** 在同一 Pixel 6 Release 候选的导入、重导和偏好持久化验收后，从原生「阅读数据交换」打开系统保存界面，将 JSON 存到 Downloads。直接读取导出文件确认 Windows v1 架构、EPUB 连续滚动 `scroll`、匹配原书 SHA-256 的书目 ID、第一章本机续读位置及第二章书签均保留。本轮含浏览、合并、强制停止、导出和冷重开，退出码为 0。沿用 `--device phone --epub-system-exchange-only --apk <当前 APK>` 复跑。临时导出文件、签名、构建和模拟器已清理。

### Android 当前候选的线上 WorkOS 浏览器往返（2026-12-13）

Android 15 Pixel 6 隔离模拟器使用 Release APK `f378ae5e6dff06b7654f8aebb50f7dcaeede811029fb6678184b285c79120e5a`。从原生账户页实际启动系统 Chrome，读到 SeaReader Staging 的 AuthKit 邮箱输入控件。用系统返回回到 SeaReader，再点「重新打开登录网页」，Chrome 再次加载同一 AuthKit 登录表单。再次系统返回并取消登录，原生账户页恢复可点按的登录或注册入口。首次启动测试停在 Chrome 通知引导，跳过引导后完成两次实际浏览器往返。临时模拟器、签名和构建已清理。

另对线上 Worker 的一次性授权做协议复验。连续打开同一流程会更新浏览器状态，模拟旧页面取消后兑换仍返回 202，新页面取消后兑换返回 410。本轮浏览器实测覆盖真实托管页、重开与原生取消，协议复验使用模拟取消回调，两者均未提交用户凭据。[真实账号授权和同步](#workos-public-all-four-native)

### SYS-02 Android 实际导出经 iPhone 读取并重导（2026-12-13）

Android 15 Pixel 6 使用当前 APK `f378ae5e…`，从系统保存界面生成 Windows v1 JSON，SHA-256 为 `7e36c47a1791ce8ebe969501e2fcd6a965b46c095591c11a9c4aaafda2b6f925`。把实际输出原样交给 iOS 18.1 iPhone 16 Pro 的系统文件选择器，iPhone Release 可执行文件为 `a49aae062f0a834086ae4ca8e2f163f4d9f50812da6810e166bc31c77d11e6d2`。两端都使用[同一 EPUB 原件](native/tests/FormatFeed/epub-exchange/en.epub)，SHA-256 为 `0365bbe91b0154f1b0bf8337405c1ef7f055311d792dacee1fbf8bdf3423a735`。iPhone 在合并成功后立即结束应用，冷启动后通过系统文件界面重导。对照两份 JSON，原书 ID、第一章续读位置、第二章末句书签和 EPUB 连续滚动偏好均保留。iPhone 另实际滚动正文并验证单书可切换为单页。

首轮 iPhone 使用了不同字节的同名 EPUB，指定同一原件后通过。复跑时用一个临时目录串联两端，将命令末尾的路径替换为当前未签名 APK。Android 验收入口仅把系统导出的原字节交给共享临时目录，iPhone 入口先核对书目 ID 与共用原书的 SHA-256，再检查重导文件中的原文章节及书签。

```sh
scripts/with-scratch.sh sh -eu -c '
  export_json="$SEAREADER_SCRATCH/android-epub-reading-data.json"
  python3 -B native/tests/verify_android_multilingual.py --device phone --epub-system-exchange-only --apk "$1" --epub-exchange-output "$export_json"
  python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --epub-exchange-only --epub-exchange-input "$export_json"
' sh '<当前未签名 APK>'
```

使用上述串联入口在 Android 15 Pixel 6 与 iOS 18.1 iPhone 16 Pro 复跑，Android 输出 SHA-256 为 `6335aafa8a274ddcbf79b3543c9786c03e15466c3f0726eabb94ada706aa6bf0`，iPhone 采用 Release `7f9f81ecfb818476ff4b0a10f43e9a0bb7a8da078bb4f9644103dd11646b6b0c`。重导确认续读章节及书签原文，退出码为 0。启动检查拒绝写到临时目录之外。一次 ADB 数据库拉取失败后的临时目录和成功复跑的 JSON、构建、模拟器均已清理。

### VIS-01 iPhone SE iOS 18.1 三套书库外观（2026-12-13）

iPhone SE 第三代 375 pt 隔离模拟器安装 Release `4f4629fd7255706c48337ce6373f5b1bab2618c55b7d6e3716f6929ae94373ab`，导入十二份样书并核对 SHA-256。标准字号下暖纸、清透及墨色分别为 3／2／3 列，最大辅助字号均为两列，卡片宽 160.5 pt，**6／6**。两档字号均通过工具栏与筛选区无重叠、格式筛选、取消系统导入、同书菜单、加入及移出收藏和切回封面后首位保持。实际画面核对暖纸大字号下搜索、四个工具入口、首排封面和底栏可见，长标题通过书库滚动继续查看。[iPhone SE 最大辅助字号原生截图](native/ios/验收/2026-12-13/iphone-se-ios18-large-warm-paper.jpg)

首轮在 iOS 18.1 的 XCTest 无障碍日志回调崩溃。逐套外观独立运行后，清透首轮读到了此前列表操作留下的状态。修订测试为纯外观阶段显式指定封面布局，保留暖纸阶段的真实列表往返。完整复跑用 `--device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --shelf-layout-only` 加 `--shelf-evidence-dir`，退出码为 0。保留一张验收图，临时构建、原始截图、模拟器与本轮崩溃报告已清理。

<a id="apple-compact-shelf-tools"></a>

### VIS-01 Apple 窄屏辅助字号下的书库工具（2026-12-13）

将书架筛选、格式筛选、书库显示和导入文件的独立图标限制在标准字号范围的最高档。搜索、书名和菜单文本继续使用系统辅助字号，四个工具入口保留 44 pt 高的触控区。iPhone SE 第三代 iOS 26.4 安装 Release `9f207e49db525f955d59a6bdc240a1617fab6c97f812ea7dd9d8c4ce58b4e2a3`，十二份原件均匹配 SHA-256，两档字号和三套外观 **6／6**，取消导入、筛选、单书菜单和收藏往返通过。逐张验收保留一张大字号暖纸原生画面。[修订后的原生截图](native/ios/验收/2026-12-13/iphone-se-ios26-large-compact-tools.jpg)

iOS 18.1 的新版测试通过标准字号三套外观与最大辅助字号四个 44 pt 工具入口、导入取消、筛选及收藏操作。在旧系统的重复快照检查中仍触发 XCTest 无障碍回调崩溃，该系统的新版完整流程仍待复验。通过 `native/ios/build-ios.sh` 重建未签名 IPA 与应用 ZIP，双归档 20 个应用文件匹配，主应用与分享扩展均为 arm64 iOS 18.0 设备目标。十种文档类型和三套界面语言校验通过。临时构建、模拟器及本轮崩溃报告已清理。

**iOS 18.1 新版完整复验。** 同一图标修订在 iPhone SE 第三代的 iOS 18.1 隔离模拟器使用 Release `b07ac7ece859c96baa361a26ee11d1e8cc55fada6e697ead2d46a16a6411f349`。暖纸封面与工具栏、暖纸列表与收藏分开运行，保留所有断言。十二份样书原件 SHA-256 一致，标准和最大辅助字号的三套外观 **6／6**。两档字号均通过导入取消、筛选、单书菜单、收藏往返和返回封面后的首本位置；最大辅助字号的四个工具高度均为 44 pt。用 `--device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --shelf-layout-only` 复跑，退出码为 0，临时构建、样书和模拟器已清理。

### VIS-01 Apple 工具图标修订后的 iPad 书库（2026-12-13）

iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器安装 Release `a22d7eaeefd0114b4e29ddc994990fcfb0c04ca6de269f55ce5cf63432327d26`，核对十二份入库原件 SHA-256。标准字号下暖纸、清透和墨色三套为 5／4／5 列，最大辅助字号均为四列。外观 **6／6**，两档字号均通过原生筛选、取消系统导入、单书菜单、收藏增删、封面与列表切换，并保持原首本。以 `--device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-layout-only` 复跑，退出码为 0。临时构建、样书和模拟器已清理。

### VIS-01 Android WorkOS 修订候选的手机与平板书库（2026-12-13）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `f378ae5e6dff06b7654f8aebb50f7dcaeede811029fb6678184b285c79120e5a`。标准字号下三套外观的列数分别为手机 3／2／3、平板 5／4／5，200% 字号手机均为两列、平板均为三列，**12／12**。两端的封面与列表切换、同书收藏增删、取消系统导入共 **4／4**。平板在 200% 字号下收窄到 1700 px，仍能从菜单打开书架管理。以 `--device both --shelf-layout-only --apk <当前 APK>` 复跑，退出码为 0。临时签名、样书和模拟器已清理。

<a id="android-workos-current-multilingual"></a>

### FMT-01／FMT-02 Android 当前 APK 六语种手机与平板复验（2026-12-13）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装同一 Release APK `f378ae5e6dff06b7654f8aebb50f7dcaeede811029fb6678184b285c79120e5a`。六语种 TXT／EPUB 各 **12／12**，五项旧编码两端各 **5／5**。Big5 繁体 TXT 手动从 GB18030 改回 Big5 时保持 UTF-16 位置 1712。日文竖排 EPUB 核对注音、直立字符、前后页缘和旋转后查找原文及返回。阿拉伯文 TXT／EPUB 核对 RTL 与拉丁字符混排、本地数字跳页及旋转后的原位返回，EPUB 另通过实际触摸滑动。两端均通过英文 TXT、日文 EPUB 和阿拉伯文 EPUB 的进度滑杆。平板另通过固定版 RTL 封面、物理页槽、居中、缩略图跳转和旋转保持。

以 `python3 -B native/tests/verify_android_multilingual.py --device both --apk <当前 APK>` 复跑，退出码为 0。临时构建、测试签名、样书和模拟器已清理。当前 AAB 的系统文件导入和冷启动见[16 KB 分包验收](#android-workos-aab-16k)。

<a id="android-workos-current-system-split"></a>

### Android 15 平板当前 APK 系统分屏（2026-12-13）

Pixel Tablet 隔离模拟器安装与上节相同的 Release APK，从系统文件导入繁体 Big5 TXT、日文右起竖排 EPUB、阿拉伯文 RTL TXT 与 EPUB。四份样书各与系统「设置」并排，再拖动系统分隔条恢复全宽，窗口宽度均为 2560 → 1270 → 2560 px，第二章原文位置和目录检查 **4／4**。日文另核对恢复全屏后仍有缩窄前可见的原文段落。

以 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk <当前 APK>` 复跑，退出码为 0，临时签名、样书和模拟器已清理。

### iPadOS 18.1 当前 Release 最大辅助字号系统分屏（2026-12-13）

iPad Pro 11 英寸 M4 隔离模拟器安装 Release 可执行文件 `fefdb51793b63e5c7136c15903c21723c7d83e2eb71b860d48ce63b7cb54bd3e`。在最大辅助字号下导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 与 EPUB，核对四份原件 SHA-256。与 Safari 通过系统多任务分屏菜单并排，再恢复全屏，窗口宽度均为 834 → 504 → 834 pt。四份样书的原文位置、临时目录与恢复后的停靠目录均通过，**4／4**。

以 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --system-split-only --maximum-text-size` 复跑，退出码为 0，临时构建、样书和模拟器已清理。

<a id="android-workos-current-api26"></a>

### Android 8.0 最低系统版本的当前 APK 多语言复验（2026-12-13）

Pixel 2 API 26 隔离模拟器安装 Release APK `f378ae5e6dff06b7654f8aebb50f7dcaeede811029fb6678184b285c79120e5a`。六语种 TXT／EPUB 通过 **12／12**，检查翻页、阅读器重开、末段和返回来源。短 Big5、GB18030 和手动选择 Big5-HKSCS、EUC-KR、Windows-1256 共 **5／5**。Big5 正文手动纠正编码后保留 UTF-16 位置 1712。日文 EPUB 通过竖排、注音、左右页缘翻页和旋转后的查找返回。阿拉伯文 TXT／EPUB 通过 RTL 混排及本地数字跳页，EPUB 另通过实际触摸滑动。

以 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk <当前 APK>` 复跑，退出码为 0。临时签名、样书和隔离模拟器已清理。

同一 APK 在新隔离 Pixel 2 上另跑 `--cold-only`，六语种 TXT／EPUB **12／12** 在进程结束后重新打开并恢复末段。Big5 TXT 恢复第 20／20 页，日文竖排 EPUB 第 16／16 页，阿拉伯文 RTL TXT 和 EPUB 分别为第 25／25 和 20／20 页。退出码为 0，临时签名、样书和隔离模拟器已清理。

<a id="iphone-current-dec13-multilingual"></a>

### iPhone 26.4 当前 Release 六语种样书和触屏标注（2026-12-13）

iPhone 16 Pro 隔离模拟器使用含书库工具图标修订的 Release，可执行文件 SHA-256 为 `55ef0fa571f575b94a07e791df86dbc5f93732c64ce3ec350786871914c31aea`。经系统文件入口导入简体中文、英语、韩文、Big5 繁体中文、日文及阿拉伯文的十二份 TXT／EPUB，原件 SHA-256 **12／12** 一致。开篇、第二章、末段、结束进程后续读 **12／12**。Big5 TXT 恢复第 16 页，日文竖排 EPUB 恢复第 16 页和原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 20／16 页。

标准和最大辅助字号下的三套书库外观与筛选通过。触屏创建 EPUB 下划线和 TXT 薄荷绿高亮，保存、重开、删除后再重开，**2／2**。用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

<a id="ipad-current-dec13-multilingual"></a>

### iPadOS 26.4 当前 Release 最大辅助字号六语种样书（2026-12-13）

iPad Pro 11 英寸 M4 隔离模拟器的当前 Release 可执行文件 SHA-256 为 `d74a60ae0824dea4bc48c8166341d44230db367c3f2c44ee67645726b63460a8`。系统文件入口导入十二份 TXT／EPUB，核对原件 SHA-256 **12／12**。最大辅助字号下检查开篇、章节跳转、末段和结束进程后续读，**12／12**。繁体 Big5 TXT 恢复第 11／11 页，日文竖排 EPUB 恢复第 7–8／8 页及原书页标 23，阿拉伯文 RTL TXT 与 EPUB 分别恢复第 11／11、7–8／8 页。

用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --large-text-only` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### FMT-02 Android 当前 APK 的 EPUB 脚注与返回（2026-12-13）

Android 15 Pixel 6 隔离模拟器安装 Release APK `f378ae5e6dff06b7654f8aebb50f7dcaeede811029fb6678184b285c79120e5a`。横排、竖排及固定版 EPUB 的原生脚注均通过，**3／3**。脚注面板保留原有行内样式，复制得到纯文本，关闭后返回各自的原文位置。普通书内链接继续保留跳转和返回记录。

以 `python3 -B native/tests/verify_android_multilingual.py --device phone --epub-footnote-styles-only --apk <当前 APK>` 复跑，退出码为 0，临时签名、样书和隔离模拟器已清理。

### RD-02 iPadOS 26.4 当前 Release 最大辅助字号精确跳页（2026-12-13）

iPad Pro 11 英寸 M4 隔离模拟器的 Release 可执行文件 SHA-256 为 `f1c74cbffa5f8579dd54f6c15e75f7b0ecec6b93d9224f8fe007169569f42e18`。最大辅助字号下核对四份入库原件的 SHA-256。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 与 EPUB 均通过滑杆拖动后取消、确认跳至末页、返回原位和精确输入页码，**4／4**。两份 TXT 到达第 11／11 页，两份 EPUB 到达第 7–8／8 页，日文 EPUB 保留原书页标 23。

以 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --progress-scrubber-only --maximum-text-size` 复跑，退出码为 0。临时构建、样书和隔离模拟器已清理。

### 当前 Android 候选通用原生仪器回归（2026-12-13）

Android 15 Pixel 6 隔离模拟器安装 Release APK `f378ae5e6dff06b7654f8aebb50f7dcaeede811029fb6678184b285c79120e5a`。验证 TXT 导入、去重、换码后的标注和损坏件拒绝，EPUB 竖排、链接、脚注与原书页标，旧 Kindle 解压、KF8 重组、HUFF/CDIC 与封面，FB2／FB2 ZIP 插图，PDF 缩放及 PDF／CBZ／AZW4 OCR。同期通过 RSS／OPDS 解析、阅读数据交换、阅读目标和重读。

以 `python3 -B native/tests/verify_android_multilingual.py --device phone --native-only --apk <当前 APK>` 复跑，仪器结果码为 −1，命令退出码为 0。临时签名、构建、样书和隔离模拟器已清理。

### SRC-01／SRC-02 当前 Android 候选的原生书源与冷启动（2026-12-13）

Android 15 Pixel 6 隔离模拟器运行上节的 Release APK。通过实际 HTTP 测试书源，从 RSS／OPDS 目录分别获取 Big5 TXT、旧 MOBI、AZW3／KF8 及带查询参数的 Huffman MOBI。逐本通过目录系统返回、下载、预览、正式入库、移除下载任务后冷启动重开，**4／4**。四份入库原件 SHA-256 均与服务器样书一致。

以 `python3 -B native/tests/verify_android_multilingual.py --device phone --catalog-download-formats-only --apk <当前 APK>` 复跑，退出码为 0。临时 HTTP 服务、签名、样书和隔离模拟器已清理。

### FMT-04 Android 旧版 MOBI 的原书粗斜体（2026-12-13）

Android 旧版 MOBI 的原生正文现在复用 KF8 的粗斜体处理，读取书内样式表和行内声明。在共用的 Windows-1252 PalmDOC 夹具中，第二章的「Final」应保留原书粗体与斜体，紧接的「entry.」通过行内字重设置恢复正常字重并保留斜体。原文字符、NCX 目录次序和层级保持。

Android 15 Pixel 6 的上一候选 `f378ae5e…` 在新断言复现「Final」无样式。修订 Release APK `fc34d2c0b4fed365a71afe313251ecad7adc43835e8cb06a6bfe13cce8019b50` 通过通用原生仪器回归，退出码为 0。iPhone 16 Pro 的 iOS 26.4 Release 模拟器在 `MobileLibraryTests/testNativePalmDOCImportPreservesEncodingAndChapterOrder` 用同一份夹具通过，退出码为 0。临时构建、样书和隔离模拟器已清理。

<a id="android-legacy-mobi-release"></a>

### Android 旧版 MOBI 修订候选的打包与多语言实测（2026-12-13）

`python3 -B native/android/check.py --package-release` 构建并发布上表的未签名 APK 和 AAB，Release lint 及两份归档和 SHA-256 校验通过。APK 与已通过原生仪器回归的构建逐字节一致，并通过 16 KB ZIP 对齐检查。

用同一发布 APK 在 Android 15 Pixel 6 隔离模拟器执行 `--device phone --apk <当前 APK>`，十二份 TXT／EPUB **12／12**，旧编码 **5／5**。日文竖排 EPUB 核对注音、双向翻页和旋转后查找返回，阿拉伯文 RTL TXT／EPUB 核对混排、旋转后原位返回和本地数字跳页。临时构建、签名、样书和隔离模拟器已清理。

<a id="android-legacy-mobi-tablet-split"></a>

### Android 15 平板旧版 MOBI 修订 APK 系统分屏（2026-12-13）

Pixel Tablet 隔离模拟器实装 APK `fc34d2c0b4fed365a71afe313251ecad7adc43835e8cb06a6bfe13cce8019b50`。繁体 Big5 TXT、日文右起竖排 EPUB、阿拉伯文 RTL TXT 与 EPUB 与系统「设置」分屏并恢复全宽，窗口宽度均为 2560 → 1270 → 2560 px。原文和目录检查 **4／4**，日文在全宽状态核对原书页标 23 及缩窄前后的原文段落重叠。

首轮在日文竖排页未取到正文无障碍节点。独立隔离设备用同一 APK 完整复跑，四份均通过，其中阿拉伯文 TXT 从系统分隔条退出时使用验收脚本已有的拖动重试。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk <当前 APK>`，退出码为 0。临时签名、样书和模拟器已清理。

<a id="android-legacy-mobi-aab-16k"></a>

### Android 旧版 MOBI 修订 AAB 的 16 KB 分包验收（2026-12-13）

以 Bundletool 1.17.2 从 AAB `fb408f83aed13f46b3fd05db91189a7f71d34522319756a46e93384e27df7b99` 生成适配 Android 15 Pixel 6 的基础、arm64、xxhdpi 分包。三个分包均通过 16 KB ZIP 对齐和安装后设备字节校验，系统运行时页大小为 16,384 字节。系统文件导入十二份六语种 TXT／EPUB，移除导入副本并结束进程后，逐本从书库恢复末页和原文末句，**12／12**。繁体 Big5 TXT 和日文竖排 EPUB 均恢复第 14／14 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 17／17、14／14 页。

使用本机缓存的 Bundletool 与运行库及临时安装的官方 16 KB SDK 镜像。以 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>` 复跑，退出码为 0。临时镜像、分包、签名、样书和模拟器已清理。

### SYS-02 Android 8.0 旧版 MOBI 修订候选覆盖安装（2026-12-13）

Pixel 2 API 26 隔离模拟器以同一临时签名从上一候选 `f378ae5e6dff-a99091d060bc` 覆盖安装当前候选 `fc34d2c0b4fe-fb408f83aed1`。替换后的安装 APK SHA-256 为 `26a6a3cb543c3dc51dd023d8767491d32c5964ae73913e435a44f74a28c37db3`。冷启动后，原生账户面板和本机 Keystore 会话继续使用原账户、设备和测试凭据。移除导入原件后，从原书库读回 Big5 TXT 的第 20／20 页、日文竖排 EPUB 的第 16／16 页和阿拉伯文 RTL TXT 的第 25／25 页，原末句 **3／3**。

使用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cold-only --verify-upgrade-session --upgrade-from <上一候选 APK> --apk <当前 APK>`。首轮在旧应用进程查询时收到 ADB 退出码 255，独立复跑退出码为 0。会话由本地夹具写入，本轮未访问 WorkOS。临时构建、签名、样书和隔离模拟器已清理。

### SYS-02 Android 14／15 当前 APK 覆盖安装与会话恢复（2026-12-13）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器从上一候选 `f378ae5e6dff-a99091d060bc` 覆盖安装当前候选 `fc34d2c0b4fe-fb408f83aed1`。以同一临时签名替换后，两台设备核对实际安装 APK SHA-256 `dce54cc5221f89d3dccd848f658b00f5536e119d34635594dd0ccadec1f8c05e`。原生账户面板使用 Keystore 中原账户、设备及测试凭据，**2／2**。两端移除导入原件后，从原书库冷启动恢复 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 的原末页及末句，**6／6**。

首轮手机在旧版精确跳页后仍显示第一页。独立复跑手机及平板均通过，命令与 Android 8.0 小节相同，改用 `--device both`，退出码为 0。本轮使用本地测试会话。临时构建、签名、样书及隔离模拟器已清理。

### FMT-04 Android Kindle 自动目录保留原书标题样式（2026-12-13）

没有 NCX 的旧版 MOBI 从原书标题生成目录。上一候选 `fc34d2c0…` 能生成「Harbor dispatch」和「Harbor return」两条目录，但丢失第一条的标题斜体。修订保留标题元素供样式选择器匹配，解析后的标题继续使用原生排版。使用共用 Windows-1252 PalmDOC 生成器派生无 NCX 的夹具，核对两条目录和「Harbor dispatch」的完整斜体区间。带 NCX 的旧版 MOBI 继续通过正文、章内样式和目录层级断言。

Android 15 Pixel 6 的修订 Release APK `0187044cf65c681017733b726b649293169254011c008e58ab42f578b3e6bfa6` 以 `python3 -B native/tests/verify_android_multilingual.py --device phone --native-only` 运行完整仪器套件，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

<a id="android-kindle-generated-headings-release"></a>

### Android 自动目录标题样式修订的发布候选（2026-12-13）

`python3 -B native/android/check.py --package-release` 通过 Release lint 并发布上表的 APK 和 AAB。两份归档通过完整性及 SHA-256 校验，APK 另通过 16 KB ZIP 对齐，且与 Android 15 仪器测试 APK 逐字节一致。该发布 APK 在最低支持版本 Android 8.0 Pixel 2 隔离模拟器以 `--device api26 --native-only --apk <当前 APK>` 通过整套原生仪器回归，含有 NCX 和无 NCX 的 PalmDOC 样书，退出码为 0。

临时构建、签名、样书和模拟器已清理。当前 AAB 的 16 KB 分包实测见下节，正式签名实体分发仍待验收。

<a id="android-kindle-headings-aab-16k"></a>

### Android 自动目录标题样式修订 AAB 的 16 KB 冷启动（2026-12-13）

以 Bundletool 1.17.2 从 AAB `e8f4345088b28b6a222dfd7a086dc725a1228baecac45d182bdd6393db9181fb` 为 Android 15 Pixel 6 隔离模拟器生成基础、arm64 和 xxhdpi 分包。三个分包均通过 16 KB ZIP 对齐，设备读回哈希与安装文件一致，运行时页大小为 16,384 字节。十二份 TXT／EPUB 经系统文件入口导入，移除导入副本并结束进程后，从原生书库重新打开均恢复末页和末句，**12／12**。Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 分别恢复第 15、14、18、14 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>`。

### SYS-02 Android 自动目录标题样式修订 AAB 的 16 KB 覆盖安装（2026-12-13）

在另一台 Android 15 Pixel 6 隔离模拟器上从上一候选 `fc34d2c0b4fe-fb408f83aed1` 的 APK 覆盖安装上节 AAB 的三个分包，使用同一临时签名。分包对齐及设备哈希校验通过，运行时页大小为 16,384 字节。升级后读回原账户、设备及 Keystore 测试会话。从原书库冷启动打开 Big5 TXT、日文竖排 EPUB 与阿拉伯文 RTL TXT，分别恢复升级前第 15、14、18 页及原文末句，**3／3**。已移除系统文件导入副本。

在上节命令加上 `--verify-upgrade-session --upgrade-from <上一候选 APK>` 可复跑。冷启动和覆盖安装两轮退出码均为 0。测试会话由本地夹具提供。临时 SDK 镜像、分包、签名、样书和隔离模拟器均已清理。

<a id="apple-workos-browser-reopen"></a>

### iOS WorkOS 浏览器重试状态（2026-12-13）

在 iPhone 16 Pro 的 iOS 26.4 Release 隔离模拟器，模拟系统打开浏览器结果为成功、失败、成功。旧版再次打开成功后仍显示「无法打开系统浏览器」，新回归在旧版失败。修订后，同一次授权继续使用原浏览器 URL，再次打开成功即清除旧提示；已取消或已结束的授权不接收迟到的浏览器结果。随后取消授权，清除待登录入口使用的 URL，测试 Keychain 无新会话。

使用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileCloudSyncTests` 指定隔离模拟器，**9／9**，包括本地会话、书签冲突和同步锚点回归，退出码为 0。浏览器结果和服务传输由夹具提供，临时构建、模拟器和测试凭据已清理。

以 `bash native/ios/build-ios.sh` 重建上表设备 IPA 与应用 ZIP。归档共 20 个应用文件逐一匹配，两份归档均通过完整性和 SHA-256 校验，主应用及分享扩展还通过 arm64 和 iOS 18.0 目标检查。该归档仍需正式签名后安装验证。

### iPhone 原生 WorkOS 登录页的 Safari 往返（2026-12-13）

iPhone 16 Pro 的 iOS 26.4 隔离模拟器安装临时签名的 Release 可执行文件 `0b91daeff019b1c19d1a060d32c01935d6519865d4af8e1730cca33980ab4b2c`。从原生账户页发起线上内测授权，实际进入系统 Safari 并定位托管登录表单；返回 SeaReader 后点击「重新打开登录网页」，再次看到 Safari 中的表单。返回应用并取消后，恢复可操作的登录入口，重开和同步按钮均不可见。全程未输入凭据。

未签名模拟器构建两次未能从原生入口打开 Safari。改用模拟器临时签名，执行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --cloud-browser-only`，退出码为 0。临时构建、浏览器数据及隔离模拟器已清理。[此前真实身份与四端同步](#workos-public-all-four-native)

**iPad Safari 复验。** iPad Pro 11 英寸 M4 的 iPadOS 26.4 隔离模拟器安装临时签名的 Release `bbbad6cfe00a66d76da9e49b10a62d0b4ed2f14b5232cde405408d48effed10d`，通过原生账户页打开系统 Safari 中真实的 WorkOS 托管表单，回到应用后重开表单，再返回取消并检查未登录状态。上一条命令改为 `--device ipad`，退出码为 0。未输入凭据，临时构建、浏览器数据及隔离模拟器已清理。

### iPhone 至 iPad 的真实 WorkOS 授权与阅读同步复验（2026-12-13）

用当前源码的临时签名 Debug 验收构建 `129ed8a6670208196b36a9a3eae0f361747e176f2af370c82503f87594d718e4`，在 iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 26.4 隔离模拟器验证。同一个一次性 WorkOS Staging 账号使用保留测试域名。两端均从原生账户入口打开 Safari，再在独立 Chrome 会话完成同一授权，两个 HTTPS 本地回调均返回 303。各端在原生应用中取得独立设备会话，结束进程后从系统 Keychain 恢复。

iPhone 先同步样书《workos-native-harbor》的第二章位置及书签，再上传原书。iPad 同步并下载后从原生书库读到对应原文。两端原书 SHA-256 均为 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`，脚本逐项比对原文位置及书签一致。两端分别从原生账户界面退出，再次启动后均恢复未登录界面。测试账号删除后查询返回 404。

运行 `python3 -B native/tests/verify_apple_workos.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --root-certificate <预览证书>`，配合本地 HTTPS 预览，退出码为 0。首轮测试域名被路由到 SSO，换用保留的 `.test` 域名后以密码授权。Chrome 在 Safari 初次载入结束后接手同一请求，两次回调与同步均通过。临时测试账号、浏览器数据、预览 D1／R2、构建和模拟器已清理。[WorkOS 测试域名](https://workos.com/docs/email#testing-with-example-domains)

### Android WorkOS 无可用浏览器时保留授权重试入口（2026-12-13）

Android 在系统无法启动浏览器时保留该次授权，账户面板显示失败原因，并保留重开及取消入口。浏览器成功打开后恢复等待提示，并沿用原授权 URL。用户取消后仍可另建独立授权。

在原生账户面板用测试注入模拟首次 `ActivityNotFoundException`，旧逻辑构建 `cf0ba184…` 未出现重开入口。Android 15 Pixel 6 与 Android 14 Pixel Tablet 在修订 Release `0ff4c74ff4e393f6ea267d7abf2cfb09b6ed8fe06da895bd97e41502bb1e7c60` 上均通过失败后重开、清除失败提示、再次重开复用原授权和取消后重新创建授权，**2／2**。同期通过设备撤销、离线退出和本机状态恢复。以 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only` 复跑，退出码为 0。网络与浏览器启动结果由测试夹具提供，临时构建、签名和隔离模拟器已清理。

<a id="android-workos-browser-failure-release"></a>

### Android WorkOS 浏览器失败修订的发布候选（2026-12-13）

`python3 -B native/android/check.py --package-release` 构建并发布上表的 APK 和 AAB，Release lint 和两份归档、校验和通过，APK 另通过 16 KB ZIP 对齐。安装至 Android 8.0 Pixel 2 隔离模拟器，使用 `--device api26 --cloud-offline-sign-out-only --apk <当前 APK>` 通过上节浏览器失败重试、取消、设备撤销及会话恢复，退出码为 0。本轮无真实账号请求，临时构建、签名和隔离模拟器已清理。

### Android WorkOS 浏览器失败修订 APK 的多语言复验（2026-12-13）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器均实装发布 APK `0ff4c74ff4e393f6ea267d7abf2cfb09b6ed8fe06da895bd97e41502bb1e7c60`。十二份 TXT／EPUB 各 **12／12**，旧编码各 **5／5**。Big5 更正编码保持 UTF-16 位置 1712，日文竖排 EPUB 验证注音、页缘翻页和旋转后查找返回，阿拉伯文 RTL TXT／EPUB 验证混排、本地数字跳页和原位返回。平板另通过固定版 RTL 封面、物理页槽、缩略图跳页与旋转定位。

以 `python3 -B native/tests/verify_android_multilingual.py --device both --apk <当前 APK>` 复跑，退出码为 0。临时构建、签名、样书和两台隔离模拟器已清理。

### SYS-02 Android WorkOS 浏览器失败修订 AAB 的 16 KB 覆盖安装（2026-12-13）

Android 15 Pixel 6 隔离模拟器的运行时页大小为 16,384 字节。从上一候选 `0187044cf65c-e8f4345088b2` 的 APK 用同一临时签名覆盖安装 AAB `6675a66393e495b584301afd9fcd4c061166106081700d5598bae44f9803a2ac` 的基础、arm64 和 xxhdpi 分包。三份安装分包均匹配主机文件哈希并通过 16 KB ZIP 对齐。由正常的主页「设置 → 云同步」入口确认升级前后的原账户、设备及 Keystore 测试会话。移除导入副本后，Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 从原书库恢复各自第 15、14、18 页及末句，**3／3**。

首轮验收直接调用当前版本的内部账户面板构造函数，旧版 APK 缺少该签名。改为在两个版本中通过正常账户界面核对后，复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --verify-upgrade-session --upgrade-from <上一候选 APK> --bundle <当前 AAB> --bundletool <可执行文件>`，退出码为 0。临时镜像、分包、签名、样书和隔离模拟器已清理。

### Android WorkOS 浏览器启动失败的真实系统复验（2026-12-13）

在 Android 15 Pixel 6 隔离模拟器安装发布 APK `0ff4c74ff4e393f6ea267d7abf2cfb09b6ed8fe06da895bd97e41502bb1e7c60`。临时停用模拟器的 Chrome，从原生账户界面发起真实线上 WorkOS 授权。系统启动失败后，应用显示浏览器无法打开，并保留「重新打开登录网页」。恢复 Chrome 后，第一次重开进入实际 AuthKit 托管表单。回到 SeaReader 确认失败提示已消失，再次重开同样进入表单。回到应用取消后，恢复可点按的登录入口。未输入账号凭据。

以 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-browser-only --apk <当前 APK>` 复跑，退出码为 0。本轮同时覆盖 Chrome 首次启动的通知及搜索引擎提示，浏览器设置只在隔离模拟器中处理。测试签名、Chrome 数据和模拟器已清理。

### SYS-01 当前 Android 15 平板竖排 EPUB 正文无障碍节点（2026-12-13）

Pixel Tablet 隔离模拟器安装发布 APK `0ff4c74ff4e393f6ea267d7abf2cfb09b6ed8fe06da895bd97e41502bb1e7c60`，使用 WebView 124.0.6367.219。关闭停靠目录后，早接入、晚接入及持续接入三种无障碍服务时序下，**16／16** 页均在原 WebView 和文档内显示完整重排原文，系统树都有正文节点。六次本地采样也都有正文。一次重排前系统正文节点为零，重排后的三次采样均恢复可读节点。

首轮与 API 26 检查并行时，三组仪器未通过。使用单台隔离模拟器独立运行 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --vertical-dock-accessibility-diagnostic --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。本轮验证正文节点，实际读屏语音另行验收。

### RD-04 Android 8.0 当前发布 APK 固定版 EPUB 选区复验（2026-12-13）

在 API 26 Pixel 2 隔离模拟器安装 APK `0ff4c74ff4e393f6ea267d7abf2cfb09b6ed8fe06da895bd97e41502bb1e7c60`，通过书库暖读、结束进程后冷启动和下载预览三阶段。书内在第 2 页从系统选区发起翻译，面板只接收 `HarborArchive`，下载预览同页只接收 `Ledger`，未将预览书加入书库。冷启动保留薄荷色高亮和空笔记，并通过 Windows v1 原稿矩形精确核对。

首轮与平板并行时通过书内翻译交接后仪器退出失败。单台隔离模拟器用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --fixed-epub-selection-note-only --apk <当前 APK>` 独立复跑，三阶段均通过，退出码为 0。临时构建、签名、样书和模拟器已清理。本轮核对选中文字到翻译面板的交接。

### SYS-01 当前 Android APK 的 TalkBack 正文焦点与纸色（2026-12-13）

Android 15 Pixel 6 隔离模拟器安装 APK `0ff4c74ff4e393f6ea267d7abf2cfb09b6ed8fe06da895bd97e41502bb1e7c60`，启用系统 TalkBack 和触摸探索。首轮从系统浅色切到深色时，阿拉伯文 RTL TXT 纸色和正文正确，焦点落到返回按钮。独立复跑核对浅色、深色、护眼纸色、切回系统浅色仍保留护眼、恢复跟随系统，**5／5**。两次系统主题切换均自动恢复同一段原文焦点。本轮只确认无障碍焦点和纸色，首轮的焦点偏移仍有待复现定位。

以 `python3 -B native/tests/verify_android_multilingual.py --device phone --talkback-text-focus-only --apk <当前 APK>` 复跑，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

### SYS-01 当前 Android APK 的 TalkBack 英文 TXT 实际播报（2026-12-13）

Android 15 Pixel 6 隔离模拟器安装发布 APK `0ff4c74ff4e393f6ea267d7abf2cfb09b6ed8fe06da895bd97e41502bb1e7c60`。通过系统文件入口导入英文 TXT，原件 SHA-256 为 `c58b73067ef4f7508c8ce66b48b77ad7638999640730960bc9139753b78542ef`。启用系统 TalkBack 及触摸探索。部分试跑受首次通知权限弹窗遮挡。关闭弹窗并确认读窗持有系统焦点后，通过模拟器触摸事件在正文上滚动指尖。

同一操作通过模拟器本机 gRPC 音频流录得 48 kHz 单声道 PCM，1443 个音频包，约 17.0 秒。以本机离线 Whisper 核对实际播报，读到了「English opening marker. The harbor master writes down the wind direction. Sailors read the notes before the fog reaches the pier.」，随后播报可用操作。此前只有短暂音频的试跑未计作正文播报通过。仅保留本摘要，临时依赖、签名、样书、音频和模拟器已清理。实体设备和当前版其他语种的播报仍待验收。

### SYS-01 Android 主题切换后等待读窗恢复 TalkBack 正文焦点（2026-12-13）

系统主题切换会重建原生读窗。修订在窗口已获得焦点、同一本书的目标正文已完成布局后请求 TalkBack 焦点。如果读窗随后再次失焦，则停止本次恢复。仍只处理切换前已聚焦的原生正文。

在 Android 15 Pixel 6 的隔离模拟器启用 TalkBack 和触摸探索，用阿拉伯文 RTL TXT 比对。上一候选 APK `0ff4c74f…` 在连续深浅主题切换的第九项复现焦点落到返回按钮。新版 APK `a3be941e611643c54ac98f3b072208f6ca46ab76e5f88c8eba2d7f8bba71ca85` 两轮均通过九项原生断言，核对系统浅深色、独立护眼和连续切换后的实际纸色及同一段原文焦点。修订后的验收入口会按顺序核对新增检查点，手机测试退出码为 0。临时构建、样书和模拟器已清理。

<a id="android-talkback-same-reader-window"></a>

### SYS-01 Android 在同一读窗切换主题并保留 TalkBack 正文焦点（2026-12-13）

仅延后恢复焦点的 APK `a3be941e…` 在 Android 15 平板首轮仍发生焦点落到返回按钮。最终修订在系统切换深浅色时，从已聚焦的 TXT 正文记录焦点，保留原 Activity 和读窗并重绘纸色；如果窗口再次失焦，停止待执行的焦点恢复。

Android 15 Pixel 6 和 Pixel Tablet 隔离模拟器安装上表 APK `0299d35f8342a73a0d393ee737b01ee169a78378bfebf2b8b39b6f0f23ad9215`，各通过阿拉伯文 RTL TXT 的九项纸色和焦点检查，共 **18／18**。每次系统切换额外断言原 Activity 未销毁且仍持有窗口焦点，两端均读回同一正文。复跑分别以 `--device phone` 和 `--device tablet35` 加 `--talkback-text-focus-only --apk <当前 APK>`，退出码均为 0。Android 14 默认平板镜像未安装 TalkBack，因此使用 Android 15 平板镜像。

`python3 -B native/android/check.py --package-release` 已通过 Release lint 并发布上述 APK 和 AAB。两份归档通过完整性与 SHA-256 校验，APK 另通过 16 KB ZIP 对齐。临时构建、签名、样书和隔离模拟器已清理。

<a id="android-talkback-reader-multilingual"></a>

### Android TalkBack 焦点修订 APK 的六语种手机与平板复验（2026-12-13）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器均安装发布 APK `0299d35f8342a73a0d393ee737b01ee169a78378bfebf2b8b39b6f0f23ad9215`。两端六语种 TXT／EPUB 各 **12／12**，五项旧编码各 **5／5**。Big5 手动更正后保留 UTF-16 原文偏移 1712。日文竖排 EPUB 核对注音、左右页缘与旋转后的查找返回。阿拉伯文 RTL TXT／EPUB 核对混排、本地数字跳页及原位恢复，EPUB 另通过系统注入的触摸滑动。平板通过 RTL 固定版的物理页槽、缩略图跳转及旋转后同页恢复。

以 `python3 -B native/tests/verify_android_multilingual.py --device both --apk <当前 APK>` 复跑，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

<a id="android-talkback-reader-aab-16k"></a>

### Android TalkBack 焦点修订 AAB 的 16 KB 分包及冷启动（2026-12-13）

使用 Bundletool 1.17.2 将 AAB `60ac10fff960437b8b5729d7ff441b70c1667431de9b7cf00452e6e52e1e1961` 生成基础、arm64、xxhdpi 三份分包，在 Android 15 Pixel 6 隔离模拟器安装。全部通过 16 KB ZIP 对齐和设备安装文件 SHA-256 核对，系统实际运行时页为 16,384 字节。十二份样书通过系统文件入口导入，移除导入副本并结束进程后均从书库恢复到末页、末句，**12／12**。Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 分别恢复第 14、14、17、14 页。

用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>` 复跑，退出码为 0。临时 SDK 镜像、分包、签名、样书和隔离模拟器已清理。

<a id="android-epub-reading-language"></a>

### Android EPUB 正文语种复验（2026-12-13）

当流式 EPUB 的各章声明同一种正文语言时，横排原生阅读器将语言与正文一同传给系统无障碍服务，竖排阅读器在生成的 WebView 页面根元素声明语言。判断依据是章节自身的 `xml:lang` 或 `lang`。本轮验证了语言信息传递，未实测 TalkBack 自动切换语音后的六语种发音。[EPUB 语言元数据规范](https://www.w3.org/TR/2023/REC-epub-33-20230525/#sec-opf-dclanguage)

Android 15 Pixel 6 和 Android 14 Pixel Tablet 使用上表 APK，各通过 **12／12** 份 TXT／EPUB、**5／5** 项旧编码。通过系统无障碍节点读回简中、英文、韩文、繁中和阿拉伯文的语种标签，从实际竖排页面读回日文 `ja`。Big5 手动更正后仍保留 UTF-16 源偏移 1712。两端均核对日文竖排和阿拉伯文 RTL 的书内查找与旋转回位，平板另外通过 RTL 固定版翻页、缩略图跳转与旋转续读。

复跑命令为 `python3 -B native/tests/verify_android_multilingual.py --device both --apk <当前 APK>`。Release lint、APK 的 16 KB ZIP 对齐及 APK／AAB 的归档完整性和 SHA-256 均通过。

<a id="android-epub-reading-language-api26"></a>

### Android 8.0 EPUB 正文语种修订 APK 的最低系统验证（2026-12-13）

Android 8.0 Pixel 2 API 26 隔离模拟器安装当前 Release APK `5dcc7c4aad314df93e8e09e1691364dc192da28ebac4dd72e44978a46ed8fd32`。通过六语种 TXT／EPUB **12／12** 和旧编码 **5／5**。五份横排 EPUB 从系统无障碍正文节点读回语种，竖排 EPUB 从实际 WebView 页面读回 `ja`。Big5 手动改选后保留 UTF-16 偏移 1712。日文竖排和阿拉伯文 RTL 核对页缘翻页、原文查找、旋转后的两处返回点。阿拉伯文 EPUB 还通过系统触摸滑动，TXT 和 EPUB 分别接受本地数字跳页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk <当前 APK>`，退出码为 0。

在另一台隔离 Pixel 2 上对同一 APK 运行 `--cold-only`。十二份样书通过系统文件选择器导入，删除导入副本并强制停止应用后，**12／12** 从原生书库恢复同一末页及末句。Big5 TXT 为第 20／20 页，日文竖排 EPUB 第 18／18 页，阿拉伯文 RTL TXT 和 EPUB 分别为第 25／25 和 20／20 页。退出码为 0，两轮临时构建、签名、样书和模拟器均已清理。

<a id="android-epub-reading-language-aab"></a>

### Android EPUB 正文语种修订 AAB 的 16 KB 实装（2026-12-13）

对上表 AAB 使用 Bundletool 1.17.2 生成设备分包，在实际运行时页大小为 16,384 字节的 Android 15 Pixel 6 ARM64 隔离模拟器实装。安装的每份 APK 均通过 16 KB ZIP 对齐检查，并逐个匹配设备端与本地 SHA-256。用系统文件入口逐本导入十二份 TXT／EPUB，移除导入副本并结束进程后，均从原生书库恢复同一末页及末句，**12／12**。

用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>` 复跑，退出码为 0。临时 SDK 镜像、分包、签名、样书和模拟器已清理。

<a id="apple-epub-reading-language"></a>

### iOS EPUB 章节语种与无障碍正文（2026-12-13）

流式 EPUB 读取章节 XHTML 的 `xml:lang` 或 `lang`。横排正文把章节语言交给 UIKit 的 `accessibilityLanguage`，竖排页面在 WebView 根元素声明语言。连续竖排将同语种章节合并时保留共同标签。[后续修订](#apple-joined-vertical-chapter-languages)为混合语种合并页保留各章语言标签。本轮验证了正文语种属性和页面标记，VoiceOver 的实际自动换语种播报待验。[UIKit 语种属性](https://developer.apple.com/documentation/objectivec/nsobject-swift.class/accessibilitylanguage) · [EPUB 正文语言](https://www.w3.org/TR/2023/REC-epub-33-20230525/#sec-opf-dclanguage)

iOS 26.4 隔离 iPhone 17 Pro 专项 **2／2**。实际加载双语 EPUB，验证首章正文元素的 `xml:lang="ar"` 覆盖根元素的英文声明，而第二章继承 `en`，UIKit 文本视图分别读回 `ar` 和 `en`。日文竖排 WebView 在常规页、样式标记页和含链接页均读回 `ja`，保留首列画面位置和带链接的直排数字。

此轮以 `bash native/ios/build-ios.sh` 生成未签名 IPA 和应用 ZIP。核对两份归档的 20 个文件完全一致，主应用和分享扩展均为 arm64 iOS 18.0 设备目标，支持 iPhone 和 iPad，检查十种文档类型及三种界面语言。实体安装及签名待验。

<a id="apple-epub-reading-language-iphone"></a>

#### iPhone 26.4 十二份样书回归

iPhone 16 Pro 隔离模拟器安装语种修订 Release 可执行文件 `f47b5ffab0e79b119b49d84c249e50bcfa480f7e0fcb2ca39112be3810440417`。逐本核对入库 SHA-256、第二章、末段和冷启动续读，**12／12**。Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复第 14／14 页及原书页码 23，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 20／20 和 16／16 页。英文界面下的 EPUB 下划线和 TXT 薄荷色高亮均完成选字、保存、重开与删除，**2／2**。

同一共享 EPUB 解析器在本机通过 `native/macos/Tests/smoke.sh`，退出码为 0。

<a id="apple-epub-reading-language-ipad"></a>

#### iPad 26.4 十二份样书回归

iPad Pro 11 英寸 M4 隔离模拟器安装与 iPhone 相同的 Release 可执行文件。十二份样书逐本核对入库 SHA-256、第二章、末段和双页冷启动续读，**12／12**。Big5 TXT 恢复第 9–10／10 页，日文竖排 EPUB 恢复第 7–8／8 页及原书页码 23，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 9–10／10 和 7–8／8 页。日语界面的 EPUB 下划线与 TXT 薄荷色高亮均完成选字、保存、重开与删除，**2／2**。

两端用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 复跑，退出码为 0。临时构建、样书、模拟器和对应日志均已清理。

<a id="apple-joined-vertical-chapter-languages"></a>

### iOS 连续竖排 EPUB 的章节语种（2026-12-13）

合并连续竖排章节时，WebView 分别标记各章声明的语言，章内原文、链接和插图继承相应标签。同语种合并页沿用页根标签。语言标记沿用既有 UTF-16 原文位置映射。本轮验收覆盖章节级语种。[后续修订](#apple-epub-inline-language)保留 XHTML 中嵌套的语种声明。

iOS 26.4 隔离 iPhone 17 Pro 和 iPad Pro 11 英寸 M4 各通过 **2／2** 项 XCTest。原生书库打开连续竖排样书后，从实际 WebView 读回 `ja`、`ja-JP`，第二章链接继承 `ja-JP`。跳到第二章的原文锚点后，调整阅读宽度再重开，锚点仍可见。横排 UIKit 文本视图读回首章 `ar` 和次章 `en`。

按上表重新打包未签名 IPA 和应用 ZIP，两份归档完整性、SHA-256 和 20 个打包文件逐一校验通过。本轮为连续竖排和横排语种专项，十二份样书的完整界面回归对应上一构建。临时构建、样书、模拟器和日志已清理。

<a id="apple-epub-inline-language"></a>

### iOS EPUB 段内语种（2026-12-13）

共享 EPUB 解析器记录正文中相对于章节语种的声明及 UTF-16 范围。横排 UIKit 文本视图通过 `accessibilityAttributedValue` 为引文提供 `accessibilitySpeechLanguage`，连续竖排 WebView 为相应原文片段保留语言标签。验收覆盖系统接口可读的语种元数据，VoiceOver 实际自动换语种播报仍待验。[Apple 朗读语种属性](https://developer.apple.com/documentation/foundation/nsattributedstring/key/accessibilityspeechlanguage)

macOS 的共享解析器冒烟测试输出 182 项通过，退出码为 0。

iOS／iPadOS 26.4 隔离 iPhone 17 Pro 与 iPad Pro 11 英寸 M4 各通过 **3／3** 项 XCTest。阿拉伯文横排正文的语言仍为 `ar`，实际 UIKit 无障碍正文只有英文引文的范围标为 `en`，原文与无障碍文本逐字一致，RTL 布局验证通过。实际连续竖排 WebView 读回第二章的 `ja-JP` 及章内英文短句的 `en`，原文锚点在改变阅读宽度并重开后保持可见。

重新生成上表两份未签名候选。归档完整性、SHA-256 和 20 个文件的逐一核对均通过，临时构建、样书、模拟器和对应日志已清理。

<a id="android-epub-inline-language"></a>

### Android 横排 EPUB 段内语种（2026-12-13）

解析横排 EPUB 时，用 `xml:lang` 或 `lang` 记录段内语种切换。语言范围沿用原有 UTF-16 位置，剪裁到分页或阅读视图后交给系统无障碍节点。视觉正文、剪贴板原文和分页所用文本保持一致。

Android 15 Pixel 6 和 Android 14 Pixel Tablet 各通过普通流式 EPUB 与混合布局 EPUB 两类专项。系统无障碍节点从阿拉伯文正文读回 `ar`，从英文引文读回 `en`。两端核对七段原书指定的排版方向、UTF-16 位置及复制原文。Pixel 6 另通过跨页 TXT／EPUB 段落方向与锚点检查。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --authored-epub-direction-only`。

当前 APK 和 AAB 通过 Release lint、SHA-256 和归档完整性检查，APK 另通过 16 KB ZIP 对齐。本轮验证系统可读的语种范围，[后续 TalkBack 录音与合成日志](#android-talkback-mixed-epub-speech)验证了横排阿拉伯文和英文自动换语种。[后续竖排语种专项](#android-vertical-epub-inline-language)

同一发布 APK 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 再跑六语种 TXT／EPUB，各通过 **12／12**、旧编码各 **5／5**。Big5 更正编码后保留 UTF-16 位置 1712，日文竖排及阿拉伯文 RTL 的查找、翻页和旋转回位通过。Android 8.0 Pixel 2 另通过两种 EPUB 布局的段内语种专项。以上流程退出码均为 0，临时构建、样书、模拟器及签名已清理。

<a id="android-vertical-epub-inline-language"></a>

### Android 竖排 EPUB 段内语种（2026-12-13）

流式竖排 EPUB 在 WebView 的正文片段保留原书语种标记，沿用既有 UTF-16 位置。初次渲染、分页和滚动页更新采用同一组语言范围。测试对日文竖排样书的两章各加入英文引文，从实际页面读取整页的 `ja` 与引文的 `en`，检查保留注音和直排数字，以及翻页、原文查找和旋转后的返回点。测试读取实际 WebView 标签，TalkBack 自动换语种后的发音仍待验。

当前 APK 和 AAB 通过 Release lint、归档完整性与 SHA-256 校验，APK 另通过 16 KB ZIP 对齐。

Android 15 Pixel 6 与 Android 14 Pixel Tablet 各通过六语种 TXT／EPUB **12／12** 和旧编码 **5／5**。Big5 手动改正编码后仍保留 UTF-16 偏移 1712，阿拉伯文 RTL 的混排、本地数字跳页、触摸翻页与旋转回位通过，平板另通过 RTL 固定版物理页槽和旋转续读。复跑命令为 `python3 -B native/tests/verify_android_multilingual.py --device both`。脚本实装 APK 的 SHA-256 与上表发布归档一致，退出码为 0。临时构建、签名、样书和模拟器均已清理。

<a id="android-vertical-inline-language-api26"></a>

#### 当前 Android APK 的 Android 8.0 复验（2026-12-13）

Android 8.0 Pixel 2 API 26 隔离模拟器安装当前 APK `21b2c45a992dd9b4c204723e967ce3e0d3f286c57dacf280ea60026121323d53`。六语种 TXT／EPUB **12／12**，旧编码 **5／5**。Big5 手动更正后保留 UTF-16 位置 1712。日文竖排两章读回英文引文的语种，注音与直排数字通过，旋转后恢复书内查找和两个返回点。阿拉伯文 RTL 的混排、触摸翻页和本地数字跳页通过。

以 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk <当前 APK>` 复跑，退出码为 0。临时构建、样书、签名和模拟器已清理。

<a id="android-vertical-inline-language-aab"></a>

#### 当前 Android AAB 的 16 KB 分包实装（2026-12-13）

Bundletool 1.17.2 将发布 AAB `ab6fc02dbcf5a70bd5a87ee1f30d766da7a2865cb9599065d4f70887500d021e` 拆分，并在 Android 15 Pixel 6 ARM64 隔离模拟器安装。运行时实际页大小为 16,384 字节。基础、arm64、xxhdpi 三份分包均通过 16 KB ZIP 对齐检查，设备端 SHA-256 与本地分包逐一匹配。

十二份 TXT／EPUB 逐本通过系统「文件」导入。移除导入副本并强制停止应用后，**12／12** 从原生书库恢复同一末页及末句。Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 分别恢复第 14／14、14／14、17／17、14／14 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>`，退出码为 0。临时 SDK 镜像、测试签名、分包、样书和模拟器均已清理。

<a id="android-talkback-mixed-epub-speech"></a>

### Android TalkBack 实际切换阿拉伯语和英语（2026-12-13）

在两个新建的 Android 15 Pixel 6 隔离模拟器安装同一 APK `21b2c45a992dd9b4c204723e967ce3e0d3f286c57dacf280ea60026121323d53`。通过 Google 文字转语音的系统页面安装约 4.2 MB 阿拉伯语语音包，两轮均保留系统默认语音。经系统文件选择器导入测试 EPUB，启用 TalkBack，通过模拟器触点探索第一章正文，同时录制 48 kHz 单声道 PCM。合成事件记录调用进程、文本长度和语种。[Android TTS 合成事件字段](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/main/core/java/android/speech/tts/EventLogTags.logtags)

| EPUB | 实际正文合成事件 | 离线语音转录 |
| --- | --- | --- |
| 阿拉伯文段落中的英文引文声明 `lang="en"`，样书 SHA-256 `ecb13f2ba4778f6bfd1831e212ae553561c86e9cf267a282b3300f3fcff58937` | `ara` 38 字符 → `eng-USA` 36 字符 → `ara` 22 字符。随后以系统英语读出操作提示。 | 16.115 秒音频识别出开头「السلام عليكم」和完整英文「The lantern shines above the harbor.」，英文之后再次识别为阿拉伯文。 |
| 对照样书仅移除英文引文的 `lang`，SHA-256 `b2a07e0287491a0fcaec145d20f6e6810a43853b452e673da2a73595c84bc31f` | 正文合并为一个 `ara` 96 字符合成事件，调用进程确认为 TalkBack。随后英语事件对应系统操作提示。 | 15.906 秒音频中英文引文的转录变成「The lantern chains of the harbour」。 |

两轮录音的阿拉伯文转录均有个别词误差。验收依据为录音中的语言顺序、完整英文引文和系统合成事件。本轮覆盖横排 EPUB 中该两种语言的自动切换。其他语种、竖排实际发音和实体设备待验。仅保留验收摘要，录音、临时样书、测试签名及模拟器语音数据均已清理。

<a id="android-talkback-vertical-audio-diagnostic"></a>

### Android TalkBack 日文竖排正文播报诊断（2026-12-13）

Android 15 Pixel 6 隔离模拟器实装当前 APK `21b2c45a992dd9b4c204723e967ce3e0d3f286c57dacf280ea60026121323d53`，通过 Google 文字转语音安装约 22 MB 日语语音包，保留系统默认语音。日文竖排测试 EPUB 的 SHA-256 为 `d2379822528dba93676b1ee0b0eb350484ff024da871c17d14d9be1117f6ea07`，在日文正文中嵌入声明为英文的引文。

TalkBack 开启时，系统无障碍节点把日文和英文正文合并成一个 62 UTF-16 单元的文本节点。读取到的唯一 `LocaleSpan` 为覆盖整个节点的 `ja`。此前 WebView 检查已确认英文引文自身有 `lang="en"`。Chromium 的 Android 无障碍节点构建器可以用节点语言给整段文本加 `LocaleSpan`，本次结果确认合并节点未交付英文子范围。[Chromium 无障碍节点构建器](https://chromium.googlesource.com/chromium/src/+/7460ef0ef707a3b39849f45cceebdb5f5e6d8424/content/public/android/java/src/org/chromium/content/browser/accessibility/AccessibilityNodeInfoBuilder.java)

触摸探索与横向导航手势未录到正文。保持 TalkBack 运行的独立探针向正文请求系统无障碍焦点，调用返回成功，随后读回的焦点仍在返回按钮。录音及语音合成日志仅确认界面控件播报，竖排正文朗读和自动换语种验收未通过。仅保留诊断摘要，临时探针、样书、录音、语音包及模拟器已清理。

<a id="android-vertical-epub-accessibility-focus"></a>

### Android 竖排 EPUB 英文引文的系统无障碍焦点（2026-12-13）

在 Chromium WebView 124.0.6367.219 上，用原诊断样书验证同一段日文、英文引文、日文的系统无障碍树。混合语种竖排正文中的外语引文可作为独立阅读对象。外语链接沿用链接本身的操作并声明语种，引文焦点不加入键盘 Tab 顺序。此前节点把三段合在一起，焦点请求会退回返回按钮。修订后系统树分别读回三段原文；在 TalkBack 已开启的 Pixel 6 上，系统焦点探针逐段请求并读回对应的焦点。

按新节点位置执行触摸探索，另尝试键盘的连续阅读快捷键。录音和合成事件仍未确认竖排正文播报。这次验收覆盖独立正文节点和系统焦点，实际发音仍待验证。[TalkBack 连续阅读快捷键](https://support.google.com/accessibility/android/answer/6110948)

当前 APK 和 AAB 通过 Release lint、归档完整性和 SHA-256 核对，APK 另通过 16 KB ZIP 对齐。

当前发布 APK 在 Android 15 Pixel 6 与 Android 14 Pixel Tablet 各通过六语种样书 **12／12**、旧编码 **5／5**，并从系统无障碍树独立读回日文竖排样书的英文引文。Big5 保留原文位置，注音、直排数字、RTL 翻页、查找和旋转回位通过。平板另通过 RTL 固定版页槽及旋转。用 `python3 -B native/tests/verify_android_multilingual.py --device both --apk <当前 APK>` 复跑，退出码为 0。临时构建、探针、语音数据、录音、样书和模拟器已清理。

<a id="android-vertical-focus-api26"></a>

#### Android 8.0 竖排无障碍焦点修订 APK 复验（2026-12-13）

Android 8.0 Pixel 2 API 26 隔离模拟器安装当前 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。十二份六语种样书 **12／12**、旧编码 **5／5**。日文竖排 WebView 保留外语语种标记，安卓系统无障碍树从节点的正文或内容说明读回独立英文引文。Big5 手动更正保留 UTF-16 位置 1712，阿拉伯文 RTL 混排和本地数字跳页通过。

以 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk <当前 APK>` 复跑，退出码为 0。临时构建、签名、样书和模拟器已清理。

#### Android 15 TalkBack 连续朗读入口复验（2026-12-13）

同一 APK 与日英混合竖排样书在 Pixel 6 隔离模拟器复跑。开启 TalkBack 并安装日语语音包，系统无障碍探针确认焦点在第一段日文。三指手势打开 TalkBack 菜单，录音辨识出「Read from focused item」。双击触发首次连续朗读说明，探针点击「OK」后重新打开菜单并再执行一次双击。录音及合成事件仍未确认日文正文或英文引文。首次说明弹窗和菜单语音可重复复现，竖排实际朗读仍待验收。[TalkBack 菜单与连续朗读](https://support.google.com/accessibility/android/answer/6007066)

临时录音、探针、样书、语音数据及模拟器已清理。

<a id="apple-epub-inline-language-ios18"></a>

### iOS 18.1 原生 EPUB 语种复验（2026-12-13）

iOS 18.1 iPhone 16 Pro 和 iPadOS 18.1 iPad Pro 11 英寸 M4 隔离模拟器从当前源码各通过 **3／3** 项 XCTest。横排 UIKit 正文保留阿拉伯语章节语种，英文引文范围单独提供英语朗读属性，阿拉伯文左右排版通过。连续竖排 WebView 保留两章标签及英文引文语种，改变阅读宽度并重开后仍恢复到原文锚点。

用 `native/ios/check.sh` 分设备运行 `testAuthoredEPUBDirectionOverridesTheFirstStrongCharacter`、`testAuthoredVerticalFlowJoinsNativeColumnsAndRestoresCanonicalAnchor` 和 `testEPUBChapterLanguageReachesTheNativeReader`，两个进程退出码均为 0。临时构建、测试样书、模拟器和对应日志已清理。实际 VoiceOver 播报、iOS 18.0 实体安装与正式签名待验。

#### iOS 18.1 原文查找、旋转与本地数字跳页（2026-12-13）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 使用当前源码的隔离 Release 构建，分别从系统文件入口导入日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB，入库后核对原书 SHA-256。两端各通过 **3／3** 项书内查找、原文高亮像素检查、旋转回位和搜索返回；阿拉伯文两种格式均在阅读进度和查找中通过本地数字跳页，**2／2**。

iPhone 可执行文件 SHA-256 为 `b2703d6094c302dcdef594ee7fc83e5c65711731337a2baf93056e44129649d7`。同一轮 iPad 测完前两份样书后，在阿拉伯文 EPUB 的粘贴权限查询处异常退出。宿主崩溃报告记录 `EXC_BAD_ACCESS`，崩溃栈顶为 `XCTAutomationSupport` 的日志回调，调用链包含无障碍快照与系统日志限流。用相同源码和原样测试在新建 iPad 复跑全部三份，退出码为 0，可执行文件 SHA-256 为 `c2fac49fd85fc33c9d41973900477cf1caa7b6442d059b0fc911e7e3af5eca9c`。未能稳定复现首轮崩溃，保留宿主诊断报告。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --search-only`。iPhone 可用 `--device iphone` 执行同一专项。临时构建、测试书库、模拟器及对应日志已清理。

<a id="apple-cloud-account-ios18-dec13"></a>

### iOS 18.1 账号及同步状态复验（2026-12-13）

当前源码在 iPhone 16 Pro 的 iOS 18.1 隔离模拟器通过 `MobileCloudSyncTests` **9／9**。使用测试传输及隔离 Keychain，核对账号切换后的数据隔离、断网退出、Keychain 写入故障后的重试、固定版 EPUB 同页片段和视口、书签冲突与重新确认、TXT／EPUB／PDF 的跨端阅读锚点，以及重新打开 WorkOS 地址后保留同一授权流程。测试覆盖本地状态和协议交互，真实托管页另行复验。

用 `native/ios/check.sh -only-testing:SeaReaderTests/MobileCloudSyncTests` 指向 iOS 18.1 模拟器复跑，退出码为 0。构建、模拟器及对应日志已清理。

<a id="android-cloud-account-dec13-current"></a>

### Android 当前 APK 的断网退出与设备会话（2026-12-13）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 Release APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。两端在原生账户界面用测试传输验证断网退出和设备会话。同步存储暂时不可读时保留操作日志和设备凭据，恢复后读回原设备会话。取消撤销保留其他设备，确认后发送撤销请求，当前设备凭据失效时清除本机会话。WorkOS 浏览器重开复用原授权流程，取消后可新开流程。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only --apk <当前 APK>` 复跑，退出码为 0。临时构建、签名和模拟器已清理。

#### Android Chrome 的真实 WorkOS 托管页复验（2026-12-13）

Android 15 Pixel 6 隔离模拟器安装同一 Release APK。停用 Chrome 后，从原生账户页发起线上 WorkOS 授权，界面显示浏览器不可用并保留重新打开入口。启用 Chrome 后，两次从原生界面打开真实 AuthKit 登录表单，返回后可取消并恢复注册登录按钮。本轮覆盖真实托管页及重开、取消，未提交用户身份。

首轮 Chrome 无响应，待其他 Android 模拟器退出后在新建 Pixel 6 上复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-browser-only --apk <当前 APK>`，退出码为 0。临时签名、浏览器配置和模拟器已清理。

#### iPhone 与 iPad Safari 的真实 WorkOS 托管页复验（2026-12-13）

iOS 26.4 iPhone 16 Pro 与 iPadOS 26.4 iPad Pro 11 英寸 M4 隔离模拟器安装同一 Release 可执行文件，SHA-256 为 `323c5bc12952ee312cc117b79a26bf26f2a8bd8d91159473264837e81b7c9d8e`。两端分别从原生账户界面发起授权，Safari 两次打开真实托管登录表单。取消后原生注册登录按钮恢复可用，重开入口收起。测试到达真实表单，未提交账号密码。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --cloud-browser-only` 复跑，退出码为 0，临时构建、浏览器会话、模拟器及对应日志已清理。

<a id="android-account-isolation-current-dec13"></a>

### Android 当前 APK 的账号切换和书签冲突复验（2026-12-13）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装上表 APK，使用测试传输在原生账户界面验证 A → B → A 切换、SQLite v30 迁移与书签名称往返。固定版 EPUB 在同一物理页保留本机片段和视口，收到另一物理页的进度后保存到 SQLite，冷启动读回。两端还通过书签冲突的本机与云端选择、过期选择复核、删除确认以及恢复后的书不继承旧删除请求。

两端以 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk <当前 APK>` 复跑，退出码为 0。临时构建、签名和模拟器已清理。

<a id="android-current-tablet-split-dec13"></a>

### Android 15 平板当前 APK 系统分屏复验（2026-12-13）

Pixel Tablet 的 Android 15 隔离模拟器安装当前 Release APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`，实际与系统「设置」并排。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 共 **4／4**，均在实际宽度 2560 → 1270 → 2560 px 保留第二章正文锚点并恢复停靠目录。

用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk <当前 APK>` 复跑，退出码为 0。临时样书、签名及模拟器已清理。

<a id="ipad-current-split-dec13-language"></a>

### iPadOS 26.4 当前源码最大辅助字号分屏复验（2026-12-13）

iPad Pro 11 英寸 M4 隔离模拟器安装当前源码的 Release 可执行文件 `9bb6e69b8a6345c529f689991091783f8e96b3ceb9892a6917c90c8a151155c3`。通过系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB，入库 SHA-256 均匹配。最大辅助字号下与 Safari 实际分屏，窗口宽度 834 → 412 → 834 点，四份样书均保留章节正文与停靠目录选择，**4／4**。

以 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --system-split-only --maximum-text-size` 复跑，退出码为 0。临时构建、书库、模拟器和对应日志已清理。

<a id="android-focus-aab-16kb-dec13"></a>

### Android 当前分发候选的 16 KB 实装与续读（2026-12-13）

Bundletool 1.17.2 将当前 AAB `657769923cc45af98b837785eaf481dc22cea08252ad0c738699ed6504ef2c92` 拆为基础、arm64 和 xxhdpi 分包。在 Android 15 Pixel 6 ARM64 隔离模拟器实际安装，运行时页大小为 16,384 字节。三份分包的 16 KB ZIP 对齐及设备端 SHA-256 逐一通过。

由系统文件入口导入十二份六语种 TXT／EPUB，移除导入副本并强制停止应用后，**12／12** 恢复同一末页及末句。Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 分别恢复第 15／15、14／14、18／18 和 14／14 页。

以 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>` 复跑，退出码为 0。临时 SDK 镜像、分包、签名、样书和模拟器已清理。

<a id="ipad18-current-split-dec13"></a>

### iPadOS 18.1 当前源码最大辅助字号分屏复验（2026-12-13）

iPad Pro 11 英寸 M4 隔离模拟器使用当前源码的 Release 可执行文件 `6063ed36c18a2ebb9ee331a08b49040365c7007bad92f957063a457034046997`，通过系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB，入库 SHA-256 全部匹配。最大辅助字号下与 Safari 实际分屏，阅读器窗口宽度 834 → 504 → 834 点。四份样书均保留章节正文，回到全屏时恢复停靠目录选中的章节，**4／4**。

首轮通过前三份样书，第四份的分屏测试尚未开始，XCTest 在应用重开后未找到「书库」按钮。同一源码与原样测试在新建隔离模拟器上通过完整四份，退出码为 0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --system-split-only --maximum-text-size`。临时构建、样书、模拟器和对应日志已清理。

### Android 当前候选书库外观复验（2026-12-13）

在 Pixel 6 与 Pixel Tablet 隔离模拟器安装当前候选 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`，用简中、英文、韩文 TXT 和 EPUB 核对原生书库。按暖纸、清透、夜读顺序，标准字号的手机为 3／2／3 列、平板为 5／4／5 列。200% 字号下手机各两列、平板各三列，**12／12** 布局组合通过。两端在两档字号下均通过列表与封面切换、收藏与取消收藏、系统导入取消。平板在窄宽度下通过侧栏切换检查。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-layout-only --apk <当前 APK>`。隔离模拟器和临时样书已清理。

### iPhone 和 iPad 当前候选书库外观复验（2026-12-13）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 使用 iOS／iPadOS 26.4 模拟器，Release 可执行文件 SHA-256 为 `7e8191084dba64a243cffa5234f2f7a280e4c9ac86b974af8de4a78bdf9bd570`。两端各导入十二份六语种 TXT／EPUB，导入文件 SHA-256 全部匹配。标准及大字号下分别检查暖纸、清透、夜读封面网格，**12／12** 通过。暖纸列表在两端两档字号下通过，**4／4**。两端两档字号的筛选检查均通过。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --shelf-layout-only`，退出码为 0。临时构建、样书、模拟器和其余截图已清理。[iPhone 标准字号暖纸](native/ios/验收/2026-12-13/current-iphone-ios-26-4-standard-warm-paper.jpg) · [iPad 大字号清透](native/ios/验收/2026-12-13/current-ipad-ios-26-4-large-cool-light.jpg)

### RD-04 Android 发布候选的原生书签复验（2026-12-13）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装发布候选 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。由原生菜单和系统键盘事件添加及移除书签，TXT、EPUB、PDF 两端 **6／6** 通过，保留阅读位置与独立页注。TXT／EPUB 的 UTF-16 锚点在手机为 518／582、平板为 1044／460，PDF 均位于原稿第 2 页。SQLite v29 迁移在两台设备均通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only --apk <当前 APK>`，两个仪器结果码均为 −1，整轮退出码为 0。临时构建、签名、样书与隔离模拟器已清理。

### RD-02 当前 Android 发布候选查找连续性（2026-12-13）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装当前 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。两端重开查找后均恢复第二批结果和已选命中，连续两次返回正文位置，保留未提交草稿。主动清除、改编码和换书后均按预期重置。流式 EPUB 在第 250／251 项间触控双向跨批，通过原文高亮、结果行、历史和查询重置检查，OCR 项未纳入原文相邻跳转。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-find-continuity-only --apk <当前 APK>`，两台仪器结果码均为 −1，整轮退出码为 0。临时构建、测试签名、样书和隔离模拟器已清理。

### RD-02 当前 iPhone 和 iPad 候选查找连续性（2026-12-13）

在 iOS／iPadOS 26.4 的 iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器安装同一 Release 可执行文件 `7bea0a8012ae83b6fd99e8ac5b112c188d6b772f5f86050b930e44b15782f9f3`。两台设备分别校验入库 TXT 的 SHA-256。选中第 271 个命中，关闭并重开查找后，该项仍可见并具有无障碍选中状态。再选第 291 个命中并连续两次返回，依次恢复第 271 项的原文与最初的正文位置，**2／2**。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --reader-find-continuity-only`，退出码为 0。临时构建、样书和隔离模拟器已清理。

### SYS-02 当前 Android 发布候选导出经 iPhone 读取并重导（2026-12-13）

Android 15 Pixel 6 使用发布 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。系统文件选择器可导入纯文本及未知二进制类型的 Windows v1 JSON，拒绝截断和超限文件并保留本机数据。取消、正式合并、重复合并及冷启动均通过，冷启动续读为第 7 页、偏移 339。连续滚动偏好在合并后立即强制停止、重启并输入冲突偏好后仍保留。系统保存界面导出的 JSON SHA-256 为 `2b9189085ab4ce393a2d20f51e19c6f400d110bd498a015a9000b59980838d93`。

iOS 18.1 iPhone 16 Pro 使用当前源码的 Release 可执行文件 `63b138227a7d6b6c84a8cb8750e95b6564c1e59ecdbcf05f83ea300005725e18`。核对共用 EPUB 原件 SHA-256 后，通过系统文件选择器合并 Android 导出的原始 JSON，再冷启动并重导。重导仍为 Windows v1，保留书目 ID、第一章续读章节、第二章末句书签及默认连续滚动偏好。正文滑动、重开和单书切换成单页也通过。

沿用上文 SYS-02 的串联命令替换当前 APK，整轮退出码为 0。临时 JSON、样书、构建及隔离模拟器已清理。

### RD-01 当前 Android 发布候选在最低系统上的日文 EPUB 翻页（2026-12-13）

Android 8.0 Pixel 2 API 26 隔离模拟器安装 release APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。四份日文 EPUB **4／4** 通过。左起和右起竖排两份均显示注音和行内直排数字，页缘与 Page Down／Page Up 按原书翻页方向工作，选择正文后首次点击页缘只收起选区。两份横竖混排分别核对两个章节的页缘及相反滑动方向，返回同一页和原文。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --direction-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和模拟器已清理。

### RD-01 iOS 18.1 窄屏最大辅助字号方向复验（2026-12-13）

在 iPhone SE 第三代 iOS 18.1 隔离模拟器上，将系统字号设为最大辅助字号。七份样书导入 SHA-256 均匹配。首轮在首份横竖混排 EPUB 的选词步骤停住，UIKit 将高亮操作置于可滚动菜单，测试原有的集合视图查询没有覆盖这类菜单。补充从可见的拷贝菜单项开始滚动，原有翻页及选区断言继续执行。

重跑的 Release 可执行文件 SHA-256 为 `53e5b61abf954ed8109cbf6701b6b0a92954aa5bf9dd643b0930cd5430816a70`。五份日文竖排及混排 EPUB、阿拉伯文 RTL EPUB、英文 TXT，页缘前后翻页及首次点击页缘只关闭选区均 **7／7**。两份混排 EPUB 均通过两章的页缘、滑动方向与原文回位。阿拉伯文 EPUB 向前翻到第 2／34 页，再返回第 1／34 页。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --direction-only --maximum-text-size`，退出码为 0。两轮临时构建、样书及模拟器已清理。

### SYNC Android 8.0 当前发布候选的账号切换和同步冲突（2026-12-13）

Pixel 2 API 26 隔离模拟器安装发布 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。在模拟同步传输下，原生客户端三个阶段均通过。固定版 EPUB 上报原稿页与书签，同页远端更新保留本机片段和视口，远端换页冷启动读回，流式 EPUB 锚点完成往返。SQLite v30 迁移、书签名称、A → B → A 数据隔离通过。原生书签冲突界面通过本机或云端选择、删除确认、过期选择、旧队列以及书目恢复后的隔离检查。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-account-switch-only --apk <当前 APK>`，退出码为 0。临时构建、签名和隔离模拟器已清理。[四端线上真实 WorkOS 联调](#workos-public-all-four-native)

### Android 8.0 当前发布候选离线退出与设备撤销（2026-12-13）

Pixel 2 API 26 隔离模拟器安装 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。原生账户界面使用测试传输通过三个阶段。同步存储不可读时保留操作日志和设备凭据，恢复后沿用原设备会话。离线退出先清理本机会话，再尝试联网撤销，网络失败并冷启动后仍保持退出。取消撤销保留其他设备，确认后发送删除请求，当前凭据返回 401 时清除本机会话。重新打开 WorkOS 浏览器复用同一授权，取消后可发起新的授权。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-offline-sign-out-only --apk <当前 APK>`，退出码为 0。临时构建、签名及模拟器已清理。

### SYS-02 当前 iPadOS 18.1 分享合并后立即冷启动（2026-12-13）

iPad Pro 11 英寸 M4 隔离模拟器安装当前源码的 Release 可执行文件 `28a06362860ac95739ee5a572bef620e809de22f20c6c47907ce3edd0340a554`。从独立发送应用的系统分享面板，以文件 URL 交给 SeaReader 分享扩展一份 Windows v1 阅读数据。取消后可以重新打开附件，确认合并成功后立即结束应用。冷启动后核对书库原书字节、EPUB 第二章续读、偏移 4124 的一条书签和连续滚动默认布局，全部通过。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --shared-exchange-cold-only`，退出码为 0。临时构建、样书、发送应用及隔离模拟器已清理。

### SYS-02 当前 Android 发布候选在 API 26 覆盖安装（2026-12-13）

在 Pixel 2 Android 8.0 隔离模拟器，使用同一临时签名将上一个 APK `21b2c45a992dd9b4c204723e967ce3e0d3f286c57dacf280ea60026121323d53` 覆盖升级至发布候选 `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。移除系统导入副本后，Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 均从库内恢复同一末句与末页，分别为 20／20、18／18、25／25。测试夹具在旧版本写入的设备会话在新版本经原生账户入口读回，无需重新授权。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cold-only --verify-upgrade-session --upgrade-from <上一候选 APK> --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

### SYS-02 Android 当前候选覆盖安装保留原生书签（2026-12-13）

沿用上节两份 APK 和临时签名，在 Android 8.0 Pixel 2 与 Android 14 Pixel Tablet 隔离模拟器逐本导入 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT。旧版在开篇通过阅读器菜单添加书签，再读到末页并删除系统导入副本。覆盖安装后从本机书库冷启动，六次均读回原末页和末句。通过新版原生标注面板逐项执行「跳转」，手机均返回第 1 页，平板均返回第 1–2 页，六次均读回同一开篇原文。测试会话在两端均恢复。

复跑在上节命令加入 `--verify-upgrade-bookmarks`，设备分别指定 `api26` 与 `tablet`。本专项通过原生菜单创建和读回书签。两次试跑分别修正了先展开阅读工具和实际点击书签行的操作。手机与平板完整通过，临时构建、样书、签名和隔离模拟器已清理。

### SYS-02 Android 8.0 覆盖安装保留高亮与无着色笔记（2026-12-13）

沿用上节两份 APK 和 Pixel 2 隔离模拟器。系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT。在旧版用原生存储接口为每本写入一条薄荷色高亮和一条无着色文本笔记。覆盖安装后用新版原生解析器及存储接口核对六条标注的原文、UTF-16 范围、样式和笔记内容，**6／6** 保留。三本书的末页续读和原生标注面板跳回开篇也通过。

在上节覆盖安装命令加入 `--verify-upgrade-annotations` 和 `--verify-upgrade-bookmarks` 可复跑。首轮六条标注已读回，书签检查因日文原句分布在多个无障碍节点而中断。修订后书签核对开篇页码，标注单独核对原文范围。完整重跑退出码为 0。临时构建、样书、签名和模拟器已清理。

**Android 14 平板复验。** Pixel Tablet 隔离模拟器以相同旧版与当前 APK 完成覆盖安装，六条文本标注的原文、UTF-16 范围、样式和笔记内容均保留。繁体 Big5 TXT 和阿拉伯文 RTL TXT 均恢复第 13–14／14 页，日文竖排 EPUB 恢复第 10／10 页。三本书均可从原生标注面板点开旧书签，返回第 1–2 页。旧版本保存的测试设备会话成功恢复。复跑指定 `--device tablet`，并使用 `--verify-upgrade-session --verify-upgrade-annotations --verify-upgrade-bookmarks`，退出码为 0。临时构建、样书、签名及隔离模拟器已清理。

<a id="ipad18-current-upgrade"></a>

### SYS-02 当前 iPadOS 18.1 候选保留旧版书签与续读（2026-12-13）

iPad Pro 11 英寸 M4 的 iPadOS 18.1 隔离模拟器从 `fcc7cff1` 的 Release 覆盖安装当前 Release，覆盖后可执行文件 SHA-256 为 `e3c8f3c8727cf37339431e1a96717fa9e6e3d0adafa4ee615f45272a8f61f5c8`。繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 的原书 SHA-256、续读锚点和完整书签记录均一致。三本书冷启动读回原末段，分别是第 9–10／10、7–8／8（原书第 23 页）和 9–10／10，原生书签回开篇验证通过。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --replace-from-ref fcc7cff1`，退出码为 0。临时构建、样书与隔离模拟器已清理。

<a id="iphone26-current-upgrade"></a>

### SYS-02 当前 iOS 26.4 候选覆盖安装与竖排重新分页（2026-12-13）

iPhone 16 Pro 隔离模拟器从 `fcc7cff1` 的 Release 覆盖安装当前 Release，复跑可执行文件 SHA-256 为 `5c02140f0d337b3cc26e956a811a62192aac0c7588d31119db56e5c533e4322c`。繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 的原书哈希、续读锚点和完整书签记录均一致。三本书均在冷启动后读到原末段，可从旧书签跳回开篇并再次回到末段。

日文竖排 EPUB 的屏幕分页由 16／16 变为 14／14，保留原书第 23 页和第二章。首轮脚本按屏幕页码逐字比对，因重新分页退出。调整后仅允许该竖排样书的屏幕总页数变化，同时核对两版均为末页，且原书页码和章节一致。两个 TXT 仍严格比对页码，分别为 16／16 与 20／20。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --replace-from-ref fcc7cff1`，退出码为 0。两轮临时构建、样书与模拟器已清理。

**Android 15 手机复验。** Pixel 6 隔离模拟器用同一对 APK 覆盖安装。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 分别恢复第 15／15、14／14、18／18 页及原末句。三本均从标注面板使用旧书签返回第 1 页，六条文本标注的原文、UTF-16 范围、样式和笔记内容保留，旧版测试设备会话也在新版账户页读回。复跑指定 `--device phone`，并使用 `--verify-upgrade-session --verify-upgrade-annotations --verify-upgrade-bookmarks`。UI 自动化树暂时为空后由原入口重试恢复，整轮退出码为 0。临时构建、签名、样书和隔离模拟器已清理。

<a id="android16kb-current-upgrade"></a>

### SYS-02 当前 Android AAB 的 16 KB 分包覆盖安装（2026-12-13）

Android 15 Pixel 6 模拟器实际运行页大小为 16,384 字节。先安装旧 APK `21b2c45a992dd9b4c204723e967ce3e0d3f286c57dacf280ea60026121323d53`，再将当前 AAB `657769923cc45af98b837785eaf481dc22cea08252ad0c738699ed6504ef2c92` 生成基础、arm64 和 xxhdpi 三份 APK，以同一临时证书覆盖安装。三份分包均通过 16 KB ZIP 对齐及设备安装字节哈希验证。

繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 分别恢复第 15／15、14／14、18／18 页和原末句。三条旧书签均跳到第 1 页，六条高亮和无着色笔记的原文、范围、样式及内容均保留，原生账户页恢复原测试设备会话。

使用 Bundletool 1.17.2 与 Android 35 的 16 KB 镜像，复跑指定 `--device phone16k --cold-only --verify-upgrade-session --verify-upgrade-annotations --verify-upgrade-bookmarks --upgrade-from <上一候选 APK> --bundle <当前 AAB> --bundletool <可执行文件>`。系统禁用增量安装，ADB 自动回退流式安装。一次临时 SDK 缺少 AVD 管理工具，补齐后整轮退出码为 0。临时 SDK、分包、样书、签名和模拟器已清理。

### iPhone SE iOS 18.1 的真实 WorkOS 托管页往返（2026-12-13）

第三代 iPhone SE 隔离模拟器安装当前源码的临时签名 Release，可执行文件 SHA-256 为 `e32124de791336f34d92d72abd167a8011ffb13fda0a51f8f26a564c13f2e92e`。从原生账户界面打开 Safari，加载真实 WorkOS AuthKit 托管表单，返回应用后重新打开同一次授权，再返回并取消。取消后可再次点按登录或注册，未产生设备会话。本轮未提交凭据。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --cloud-browser-only`，退出码为 0。临时构建、签名、Safari 数据和隔离模拟器已清理。[真实账号授权与四端同步](#workos-public-all-four-native)

**iPadOS 18.1 平板复验。** iPad Pro 11 英寸 M4 的隔离模拟器以临时签名 Release `7f00f61354a14a33e6f0f90ed88eb877e66c811845fd8fdd42b8a235788082f3` 完成同一流程。原生账户页两次打开 Safari 的真实 WorkOS 表单。取消授权后原生入口恢复可用。本轮未提交凭据。复跑指定 `--device ipad`，退出码为 0。临时构建、签名、Safari 数据和模拟器已清理。

### Android 8.0 的真实 WorkOS 托管页往返（2026-12-13）

Android 8.0 Pixel 2 隔离模拟器安装当前 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。旧镜像使用系统注册的 WebView Browser Tester 处理 HTTPS。禁用该处理程序后，从原生账户页发起授权，确认应用显示浏览器打开失败并保留重试入口。重新启用后两次打开真实 AuthKit 表单，使用系统返回键回到 SeaReader，取消后登录注册入口恢复可用。未提交凭据。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-browser-only --apk <当前 APK>`。测试改为用系统查询定位旧镜像的浏览器，并用系统返回键处理其任务栈，完整重跑退出码为 0。临时签名与模拟器已清理。

**Android 15 Chrome 回归。** 同一 APK 在 Pixel 6 隔离模拟器执行新版浏览器专项。禁用 Chrome 后授权保留重试入口，恢复 Chrome 后两次加载真实 AuthKit 表单，返回并取消后登录入口恢复可用。Android 无障碍树短暂为空后由测试重试恢复。复跑指定 `--device phone`，退出码为 0。未提交凭据，临时签名和模拟器已清理。

**Android 15 平板复验。** Pixel Tablet 隔离模拟器安装同一 APK。由平板原生账户页启动授权，Chrome 禁用时呈现错误和重试入口，重新启用后两次读到真实 AuthKit 邮箱表单。返回应用并取消后恢复登录或注册按钮。未提交凭据。使用 `--device tablet35 --cloud-browser-only --apk <当前 APK>` 复跑。一次空白无障碍树由脚本重试恢复，完整流程退出码为 0，临时签名和模拟器已清理。

<a id="macos-dec13-current-multilingual"></a>

### macOS 当前源码十二份多语言样书复验（2026-12-13）

macOS 26.4.1 Apple Silicon 使用 `68c0d648` 源码的临时 arm64 Release，可执行文件 SHA-256 为 `c199a6b9ceb1b93d61f93a612bef8f127d1a598614ce7f19dc4156587b3b6c4d`。原生窗口实测六种语言的 TXT 和 EPUB，十二份均核对开篇、前后翻页、第二章、末段以及从书库冷启动恢复。移除导入副本后原书继续可读，库内 SHA-256 与原件一致。阿拉伯文 RTL TXT 与 EPUB 分别恢复第 13／13、8／8 页。使用 `native/macos/Tests/Window/reader_window.py <临时 Release 应用> <生成的样书目录> --case multilingual`，退出码为 0。临时构建、书库和样书已清理。

<a id="windows-dec13-current-multilingual"></a>

### Windows 当前源码十二份多语言样书复验（2026-12-13）

Windows Server 2025 x64 托管原生桌面运行 `ea2a9a2c` 的 Release 便携包，SHA-256 为 `23b3a1fbade63981f58f528d6415bbf519c69fe69b834280b25042a381e568bf`。日志逐本确认六种语言的 TXT 和 EPUB **12／12**，均通过开篇、第二章、末段和重开恢复。繁体 Big5、日文竖排及阿拉伯文 RTL 的方向和原文检查通过。便携包测试临时目录清理通过。CI 日志记录共享英文 EPUB 的 SHA-256，样书字节保留在对应短期验收归档。[Windows 原生桌面作业](https://github.com/matthewdailytools/seareader/actions/runs/49126080813/job/151118034582)

<a id="iphone26-dec13-complete-multilingual"></a>

### iPhone 26.4 当前源码十二份多语言样书复验（2026-12-13）

iPhone 16 Pro 隔离模拟器使用 `bfc1b571` 源码的 Release，可执行文件 SHA-256 为 `f041c91b68576ccb3cfb3a5a3ed7a7cf0632b84f713ef54a8f46b3d0b21182bf`。十二份 TXT／EPUB 入库文件 SHA-256 均匹配，开篇、第二章、末段及冷启动续读 **12／12**。繁体 Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复第 14／14 页及原书第 23 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 20／20、16／16 页。标准和大字号的三套书库外观 **6／6**，TXT 薄荷色和 EPUB 下划线均通过触摸选字、保存、冷重开、删除和再次重开。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，退出码为 0。临时构建、样书及隔离模拟器已清理。

<a id="ipad26-dec14-complete-multilingual"></a>

### iPadOS 26.4 当前源码十二份多语言样书复验（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器使用 `a5164633` 源码的 Release，可执行文件 SHA-256 为 `091f15994a609c0da449f4e1a0c88e5a738d581ca21669dcea18a2faf7290f2c`。十二份 TXT／EPUB 入库哈希均匹配，双页开篇、章节跳转、末段和冷启动续读 **12／12**。繁体 Big5 TXT 恢复第 9–10／10 页，日文竖排 EPUB 恢复第 7–8／8 页及原书第 23 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 9–10／10、7–8／8 页。三套书库外观两档字号 **6／6**，日文界面的 TXT 薄荷色和 EPUB 下划线均通过触屏选字、保存、冷重开、删除和再次重开。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`，退出码为 0。临时构建、样书及隔离模拟器已清理。

### SYS-01 当前 Android 平板候选的 TalkBack 正文焦点与纸色（2026-12-14）

Android 15 Pixel Tablet 隔离模拟器安装当前 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`。保持 TalkBack 连接，在阿拉伯文 RTL TXT 和日文竖排 EPUB 分别核对系统浅色、系统深色、独立护眼、系统切回浅色后保留护眼、恢复跟随系统五个阶段。十个阶段均核对实际纸色像素，并从 TalkBack 焦点读回对应正文，**10／10**。本轮检查焦点和无障碍原文，实体探索手势和实际播报声音仍待验。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-theme-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名及模拟器已清理。

**Android 15 手机焦点复验。** Pixel 6 隔离模拟器安装同一 APK，保持 TalkBack 及触摸探索启用。在同一原生阅读窗口对阿拉伯文 RTL TXT 执行纸色五阶段及两次追加的系统深浅色往返，**9／9**。核对像素纸色、窗口焦点与同一段无障碍正文，系统切换后无需重新选择原文。复跑用 `--device phone --talkback-text-focus-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名及模拟器已清理。

### SYS-01 当前 iPhone SE 候选的 EPUB 段内语种（2026-12-14）

第三代 iPhone SE 独立 iOS 18.1 模拟器运行当前源码的 Release XCTest。三项专项通过。阿拉伯文横排章节的默认语种为 `ar`，UIKit 的无障碍正文保持原文，英文引文另有 `en` 朗读语种。连续日文竖排 WebView 保留 `ja`、`ja-JP` 和英文引文的 `en`，改变阅读宽度并重开后仍定位到原锚点。原书排版方向覆盖首个强方向字符的判断也通过。

使用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES` 在隔离设备执行 `MobileLayoutTests` 的 `testAuthoredEPUBDirectionOverridesTheFirstStrongCharacter`、`testAuthoredVerticalFlowJoinsNativeColumnsAndRestoresCanonicalAnchor`、`testEPUBChapterLanguageReachesTheNativeReader`，退出码为 0。临时构建、样书和模拟器已清理。实际 VoiceOver 语音仍待实体设备验收。

### iOS 18.1 当前候选原生书库回归（2026-12-14）

第三代 iPhone SE 隔离模拟器从 `39d5cab8` 运行 arm64 Release 的 `MobileLibraryTests`。XCTest 结果为 **52 项通过、1 项跳过、0 项失败**。套件涵盖批量导入、重复文件去重、损坏附件报错、续读持久化、系列分组及今日上架的 24 小时边界。

复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileLibraryTests` 并指定隔离 iOS 18.1 模拟器。临时构建、夹具和模拟器已清理。

**补齐真实 KindleGen 样书。** 同一 iPhone SE／iOS 18.1 Release 书库套件通过本机 HTTP 加载固定版本的 `sample-multimedia.mobi`，下载前核对原件 SHA-256 为 `a301cce8187f1f1ea9562196c46328ca75585da280d4b742827cebd4698697c9`。补测覆盖默认 KF8 和旧版 MOBI 两种正文，以及原书目录与嵌入图片。完整 XCTest 结果为 **53 项通过、0 项跳过、0 项失败**。复跑时设置 `TEST_RUNNER_SEAREADER_HYBRID_FIXTURE_URL` 指向临时本机 HTTP 样书。服务、原件、构建、结果包和模拟器已清理。[固定样本](https://github.com/bfabiszewski/libmobi/blob/906274205c11944b628da1c553b255acb1af7c55/tests/samples/sample-multimedia.mobi)

### FMT-04 Android 8.0 当前候选的真实 KindleGen 样书（2026-12-14）

Pixel 2 API 26 隔离模拟器安装发布 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4`，从临时 HTTP 服务导入同一份经 SHA-256 校验的 `sample-multimedia.mobi`。原生仪器核对默认 KF8 的书名、原文和目录，再读取旧版 MOBI 正文版本，两版均通过嵌入插图校验。完整原生仪器套件同时通过导入去重、损坏文件、注释、阅读交换以及其他格式回归。

复跑指定 `--device api26 --native-only --kindlegen-fixture-port <临时 HTTP 端口> --apk <当前 APK>`，退出码为 0。临时服务、原件、构建、签名和模拟器已清理。

### RD-01／RD-02 当前 iPadOS 18.1 原生排版套件（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器以 `5fd72806` 源码运行 arm64 Release 的 `MobileLayoutTests`，**70 项通过、0 项跳过、0 项失败**。原生渲染及模型覆盖固定版 EPUB 页槽和跨页、PDF 原稿缩放与定位、日文连续竖排、横排及段内语种，以及正文锚点和标注。

复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileLayoutTests` 指定 iPadOS 18.1 隔离模拟器。临时构建、样书、结果包及模拟器已清理。

### FMT-02 iPhone SE 最大辅助字号的 EPUB 脚注（2026-12-14）

第三代 iPhone SE 的 iOS 18.1 隔离模拟器使用当前 Release `62efbb6b70caf2df9b0a1b57e9b3ab65fea86260ce992175e9103613d3cbe5a1`，两份入库 EPUB 哈希均匹配。最大辅助字号下，横排、日文竖排和固定版的原生脚注 **3／3**。核对注释正文和剪贴板纯文本，关闭后返回原阅读位置。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --rich-footnote-only --maximum-text-size`，退出码为 0。临时构建、样书、剪贴板测试文件和模拟器已清理。

<a id="android-accessible-epub-links-dec14"></a>

### FMT-02／SYS-01 Android EPUB 语种标记保留无障碍链接（2026-12-14）

Android 15 Pixel Tablet 用上一 APK 复现横排 EPUB 无障碍脚注动作无效。触摸验证通过后，原生无障碍测试也复现普通书内链接无法激活。正文语言标记生成时使用了节点文字中的链接包装对象，系统无法按原对象识别动作。修订后，从实际显示的文本保留原链接 span，再给无障碍文字添加语种。正文与选区使用的文本保持不变。修订版在 Android 15 平板通过原先失败的无障碍动作。

用 `python3 -B native/android/check.py --package-release` 重建上表 APK／AAB，Release lint、归档验证和 APK 16 KB ZIP 对齐通过。用新 APK 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 运行 `--device both --epub-footnote-styles-only`，横排、日文竖排及固定版脚注各 **3／3**，行内样式、纯文本复制和关闭回原位均通过，普通链接的跳转与返回记录也通过。临时构建、样书、签名和隔离模拟器已清理。

<a id="android-api26-accessible-epub-links-dec14"></a>

### Android 8.0 无障碍链接修订候选的十二份多语言样书（2026-12-14）

Pixel 2 API 26 隔离模拟器安装当前发布 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。六种语言的 TXT／EPUB 通过 **12／12**，另通过五项旧编码。Big5 手动更正仍保留 UTF-16 偏移 1712。六份 EPUB 均读回正文语种；日文竖排的英文引文节点、注音、直排数字及旋转后的查找回位通过。阿拉伯文 TXT／EPUB 的 RTL 混排、本地数字跳页及旋转回位通过，EPUB 另通过真实触摸翻页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk <当前 APK>`，退出码为 0。临时构建、样书、签名及隔离模拟器已清理。

<a id="android-dec14-current-phone-and-tablet-multilingual"></a>

### Android 当前修订版手机和平板多语言复验（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`，六语种 TXT／EPUB 各 **12／12**，旧编码各 **5／5**。Big5 更正后保留 UTF-16 偏移 1712。日文竖排通过注音、直排数字、段内语种和原文查找回位。阿拉伯文 TXT 及 EPUB 通过 RTL 混排和本地数字跳页，EPUB 另通过触摸翻页。平板固定版 RTL 的物理页槽、缩略图跳转及旋转回位通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --apk <当前 APK>`，退出码为 0。临时构建、样书、签名和隔离模拟器已清理。

<a id="android16kb-accessible-links-upgrade-dec14"></a>

### SYS-02 Android 无障碍链接修订 AAB 的 16 KB 覆盖安装（2026-12-14）

Android 15 Pixel 6 隔离模拟器实际运行页大小为 16,384 字节。从上一 APK `53fa1acb79dc1b83a7e57439436304a301289f8cb81959be456b2b36c39d0cd4` 覆盖安装当前 AAB `34250078726d59db33b4dc1802542b9e12046901f43c47eb4cc74a06c5f78664` 生成的基础、arm64 和 xxhdpi 分包。三份分包通过实际安装字节哈希及 16 KB ZIP 对齐。繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 分别恢复第 15／15、14／14、18／18 页和原末句。三条书签均跳回开篇，六条文本标注及原测试设备会话均保留。

沿用上节 16 KB 覆盖安装的复跑参数并替换 APK 和 AAB，以 Bundletool 1.17.2 和独立临时 SDK 完成，退出码为 0。临时镜像、分包、构建、签名、样书及模拟器已清理。

<a id="android16kb-accessible-links-cold-dec14"></a>

### SYS-02 Android 当前 AAB 的 16 KB 全新安装与冷启动（2026-12-14）

全新 Android 15 Pixel 6 隔离模拟器报告运行时页为 16,384 字节。用 Bundletool 1.17.2 将同一 AAB `34250078726d59db33b4dc1802542b9e12046901f43c47eb4cc74a06c5f78664` 生成基础、arm64、xxhdpi 分包，核对三份分包的 16 KB ZIP 对齐和设备安装哈希。

通过系统文件入口导入六种语言的十二份 TXT／EPUB。移除系统导入副本并强制停止后，从原生书库逐本冷启动，**12／12** 保留末页和末句。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 与 EPUB 分别恢复第 15／15、14／14、18／18 和 14／14 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone16k --cold-only --bundle <当前 AAB> --bundletool <可执行文件>`，退出码为 0。临时 SDK、分包、样书、签名和模拟器已清理。

### SYS-01 Android 当前修订版的竖排停靠目录重排（2026-12-14）

Android 15 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`，WebView 124.0.6367.219。分别在无障碍服务早接入、晚接入和持续接入时关闭停靠目录。重排后 **16／16** 个页面仍使用同一个 WebView 和文档，系统均能读取正文节点。持续接入阶段有两次重排前首次取样为空，重排后三次取样均恢复该页正文。英文引文的语种和节点另由同一 APK 的[多语言回归](#android-dec14-current-phone-and-tablet-multilingual)验证。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --vertical-dock-accessibility-diagnostic --apk <当前 APK>`，退出码为 0。临时构建、样书、签名及模拟器已清理。

<a id="android-tablet-split-accessible-epub-dec14"></a>

### RD-01／SYS-01 当前 Android 平板候选的系统分屏（2026-12-14）

Android 15 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`，与系统「设置」实际并排。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 共 **4／4**。阅读窗口宽度从 2560 缩到 1270，再返回 2560 像素，均保留第二章原文位置，返回全屏后恢复停靠目录。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --apk <当前 APK>`，退出码为 0。临时样书、签名及隔离模拟器已清理。

### SRC-02 当前 Android 候选的下载故障与重试（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。通过独立 FormatFeed 故障会话验证中断下载、空响应、把 HTML 当作 EPUB 的响应及超限文件。两端从下载面板重试，保留文件名和队列顺序，恢复后的 EPUB 与服务器原件逐字节一致并能分页。错误文件不能作为书打开，普通 HTML 下载仍可读。

复跑用本地 [FormatFeed 故障样本](README.md#书源故障样本)，指定 `--device both --download-faults-only --download-fixture-port 17831 --apk <当前 APK>`，退出码为 0。临时服务、样书、构建、签名及隔离模拟器已清理。

### SRC-02 当前 iPadOS 18.1 书源下载与恢复（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器运行 `6576db17` 源码的 arm64 Release，接入本地 FormatFeed 故障服务。完整 `MobileSourceTests` **22 项通过、0 项跳过、0 项失败**。覆盖断流、空响应、超限、误返 HTML、取消后清理、队列持久化故障与重启恢复。服务日志确认从 131072 字节发起 Range 续传，正确的 206 可继续读取，起点错一字节的响应被拒绝。

按 [本地故障书源](README.md#书源故障样本) 配置两个 XCTest 环境变量，再用 `native/ios/check.sh` 指定 iPadOS 18.1 隔离模拟器和 `SeaReaderTests/MobileSourceTests`。临时服务、样书、测试结果包、构建和模拟器已清理。

<a id="android-dec14-wifi-download"></a>

### SRC-02 当前 Android 候选的仅 Wi-Fi 下载（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。系统默认网络先为已验证的蜂窝，无限制下载可发出请求，限制任务等待。切换到已验证的 Wi-Fi 后，限制任务继续并完成。两端原生仪器套件均通过，临时 HTTP 服务收到相应请求。

复跑使用 [FormatFeed](README.md#书源故障样本)，指定 `--device both --native-only --download-fixture-port 17831 --wifi-download-policy --apk <当前 APK>`，退出码为 0。临时服务、样书、签名、构建和隔离模拟器已清理。实体设备网络切换仍待验收。

### 同步当前 Android 候选的账号隔离与书签冲突（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端运行原生仪器测试，验证 SQLite v30 旧库迁移、A → B → A 切换时的阅读数据隔离、书签名称往返，以及原生冲突面板的本地／云端选择、确认删除、过期选择和旧操作队列。固定版 EPUB 上传物理页与书签，同页偏移及视口保留、其他设备换页、SQLite 冷重开和流式锚点往返均通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only --apk <当前 APK>`，退出码为 0。本轮使用测试传输，[真实 WorkOS 四端授权和同步](#workos-public-all-four-native)另有记录。临时构建、测试签名、样书及隔离模拟器已清理。

### SYS-01 当前 Android 平板候选的 TalkBack 书架操作（2026-12-14）

Android 15 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。在 TalkBack 和触摸探索启用时，分别通过长书名定位阿拉伯文 TXT 和日文竖排 EPUB 的书架操作按钮。两本书均可独立取得无障碍焦点并打开对应菜单，加入和移出收藏后核对数据库，变更仅作用于目标书目，**2／2**。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-shelf-actions-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书及模拟器已清理。实体设备的触摸探索和语音播报仍待验收。

<a id="macos-dec14-multilingual-baseline"></a>

### macOS Release 六语种桌面阅读基线复验（2026-12-14）

macOS 26.4.1 Apple Silicon 从 `37499c5a` 构建 arm64 Release，可执行文件 SHA-256 为 `08035630f84110b2fdb400af53e00516eca32c0f469522aff982ae887e4729ad`。原生阅读窗验证简中、英语、韩语、繁中、日语、阿拉伯语 TXT／EPUB 共 **12／12**。逐本检查开篇、正反翻页、第二章原文、末段及移除导入副本后的冷启动续读，库内原件 SHA-256 均与输入一致。繁体 Big5 TXT 恢复第 13／13 页，日文竖排 EPUB 恢复第二章第 7／7 页，阿拉伯文 RTL TXT 和 EPUB 分别恢复第 13／13、8／8 页。

同一 [FormatFeed 样书生成器](native/tests/FormatFeed/multilingual_fixtures.py)用于 Windows CI、iOS 和 Android 验收。按此前 macOS 原生窗口命令复跑 `--case multilingual`，退出码为 0。本轮检查原文、翻页和续读，段落方向的字形坐标见[专项验收](#macos-authored-epub-rtl-paragraphs)。临时 Release、书库及样书已清理。

<a id="macos-dec14-direction"></a>

### FMT-01／FMT-02 macOS 当前 Release 排版方向复验（2026-12-14）

macOS 26.4.1 Apple Silicon 从 `628a5b57` 构建 arm64 Release，可执行文件 SHA-256 为 `197ab448f40300665717fd4fef133a34df78a0a2267452976331d993647e4f44`。在原生阅读窗量测字形范围。原书指定右起、以拉丁词开头的阿拉伯文 EPUB 段落首词横坐标为 676.3，跨页后以拉丁词续接的阿拉伯文 TXT 为 659.1，两组相邻左起对照均为 410.5，**2／2**。

混合竖排 EPUB 的两种竖排方向均按阅读顺序呈现全部 59 个编号标记。双页模式通过取消手势、惯性翻页、窄窗重排和进程重启续读。连续模式通过双向跨章、取消手势、惯性和 Page Up／Down。这里使用原生窗口的合成输入事件。

分别用 `multilingual_fixtures.py` 和 `native/macos/Tests/format_fixtures.py` 生成样书，再运行 `native/macos/Tests/Window/reader_window.py` 的 `--case rtl-paragraphs` 与 `--case both`，退出码为 0。临时 Release、样书及书库已清理。

<a id="ipad18-dec14-direction"></a>

### RD-01／SYS-01 iPadOS 18.1 最大辅助字号的双页翻页（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器使用当前 Release，可执行文件 SHA-256 为 `b91f96a747a0193f1e96a9449b9f8eedf1b8c6a8b9c50c4c0c22580ffa91ddba`。系统字号为最大辅助字号，七份入库样书均匹配 SHA-256，页缘前进、返回及选字后首次点页缘关闭选区 **7／7**。日文右起竖排与阿拉伯文 RTL EPUB 均从第 1–2 页前进到第 3–4 页，再回到开篇。两份横竖混排 EPUB 在第二章按当前读向滑动，从第 5–6 页前进到第 7–8 页并返回原位。两份另设左起书脊的竖排 EPUB 亦通过。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --direction-only --maximum-text-size`，退出码为 0。临时构建、样书及模拟器已清理。实体触控仍待验收。

### LIB-02 当前 Android 发布候选的批量书架操作（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端各用四份 TXT 核对封面和列表多选、批量收藏和取消收藏、加入已有书架、创建书架时处理重名，以及移出书架成员。重开主界面后，通过新的数据库连接核对既有和新建书架的准确书籍 ID，以及未选书的收藏保留，**2／2**。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-batch-actions-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名和模拟器已清理。

### LIB-02 当前 iPadOS 18.1 发布构建的批量书架操作（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器安装 arm64 Release，可执行文件 SHA-256 为 `f4b55040f14ee12e182b91c8bcbe760dedef02e32ebd3e90a04ab3e6c3a36991`。以三份哈希匹配的 TXT 运行原生 XCUITest，经封面多选新建书架、批量加入及取消收藏，再从列表选择另一组加入已有书架并移出一条成员关系。结束应用后重新打开，目标书架保留预期两本，三份原书均留在书库，**1／1**。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --batch-shelf-only`，退出码为 0。临时构建、样书及模拟器已清理。

### RD-04 Android 当前发布候选的原生书签控件（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。TXT、EPUB、PDF 通过触控菜单和系统键盘事件的书签增删，保留阅读位置与独立页注，两端合计 **6／6**。TXT／EPUB 的 UTF-16 锚点分别为手机 518／582、平板 1044／460，PDF 均为原稿第 2 页。SQLite v29 迁移两端均通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和模拟器已清理。

### 移动验收共用临时目录的清理复验（2026-12-14）

在 macOS 本机隔离测试共用 `scripts/with-scratch.py`。在发布卷内创建中间产物，命令正常退出及返回 17 后，本轮目录均删除，原退出码保留。向非交互运行发送 SIGTERM，子进程完成信号处理后目录删除，包装器返回 143。独立清理预览只列出过期且未锁定的租约，执行后只删除该目录。持有锁的过期租约与无租约目录均保留，释放锁后下一次清理才删除该过期目录。

本地检查工作目录约 5.4 GiB，其中 Android 发布目录约 2.0 GiB，macOS 约 2.7 GiB。Android 当前候选、回退及带 `.keep` 的候选按既有规则保留。执行检查未发现其余可回收的 Android 候选或本项目遗留临时目录。macOS 旧归档和验收物仍在原路径，本轮仅核验具备租约的清理路径。

### FMT-02／SYS-01 Android 8.0 当前候选的 EPUB 无障碍链接（2026-12-14）

Pixel 2 API 26 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。原生仪器通过系统无障碍节点打开脚注、跳到书内链接对应原文并返回原位，同时验证带样式的链接保留高亮、旧分页位置迁移后可续读竖排 EPUB、查找命中可标记。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --epub-link-accessibility-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和模拟器已清理。实体设备上的 TalkBack 触摸探索仍待验收。

### RD-02／SYS-01 当前 Android 候选取消正在打开的书（2026-12-14）

Android 8.0 Pixel 2 与 Android 15 Pixel 6 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。原生仪器暂缓后台打开任务，从首页续读和书库各点开一本 TXT 后按系统返回键。两项打开均取消，释放后台任务后原书不会重新打开，原有打开时间不变。随后在同一书库选择另一份 TXT，可读到对应正文，退出后返回原书库。两端均通过。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --pending-reader-back-only --apk <当前 APK>`，退出码为 0。此模式的 `both` 使用 API 26 和 API 35 手机。临时构建、签名、样书和模拟器已清理。

### SRC-02／SYS-01 当前 Android 候选在下载预览丢失后的恢复（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。从一条指向缺失下载文件的预览记录启动，简体中文、英语和日语的错误标题及正文均匹配。确认后清除旧预览记录，并回到对应语言的下载页，两端合计 **6／6**。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --localized-preview-only --apk <当前 APK>`，退出码为 0。本轮覆盖本地预览记录恢复，网络故障和重试见 SRC-02 下载专项。临时构建、签名、样书及模拟器已清理。

### RD-02／RD-04 当前 Android 候选的选字查找和原位返回（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端从 TXT、横排 EPUB、日文竖排 EPUB 和 PDF 选区发起书内查找，验证按所选字面文本命中目标、确切跳转和原位置返回，共 **8／8**。横排及竖排 EPUB 的选字释义也通过。Android 15 的竖排验证在长按形成选区后由仪器调用原生浮动菜单命令。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --selected-text-find-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和模拟器已清理。

<a id="workos-dec14-default-preview"></a>

### WorkOS 默认内测入口和本地预览配置复验（2026-12-14）

直接请求默认内测服务，未加 Worker 版本覆盖。能力接口确认 WorkOS 可用、注册开启、旧邮件验证码关闭，未登录的 `/api/v1/me` 返回 401。同源网页请求生成 S256 PKCE 授权，回调为 `https://seareader-staging.onlinefreetools.org/auth/callback`，沿重定向到 AuthKit 托管表单返回 200。

本地通过 `scripts/with-scratch.sh node website/workflow.mjs preview` 使用已有配置启动，开发证书使用本地测试连接。能力接口与内测一致，同源授权生成 S256 PKCE 和 `https://localhost:8787/auth/callback`。本轮本地入口的 WorkOS 跟随请求返回 302 后遇到 TLS 握手失败，该项保留待复验。本轮未提交身份，也未更改 WorkOS 或 Worker 配置。预览进程及临时数据已清理。[四端真实授权和同步验收](#workos-public-all-four-native)

**本地 Chrome 复跑。** 重新用已有配置启动临时预览。从账户 API 取得授权地址，核对 S256 PKCE 和 `https://localhost:8787/auth/callback` 后，用独立临时配置的无头 Chrome 打开。Chrome 渲染了 AuthKit 邮箱输入框，未出现 TLS 或连接错误。本轮验证到托管表单，未提交账号凭据。预览进程、浏览器配置及临时数据均已清理。

**默认内测原生协议复跑。** 使用与原生客户端相同的同源请求头和一次性设备校验器，不指定 Worker 版本。`POST /api/v1/auth/native/start` 返回 200、同源浏览器地址和 600 秒有效期，无设备会话。浏览器入口返回 302，携带 S256 PKCE 和内测 HTTPS 回调，WorkOS 托管 HTML 返回 200。提交正确的设备校验器时，由于浏览器尚未授权，兑换返回 `202 pending` 且无会话 Cookie；匿名账户请求仍返回 401。首个探测遗漏 `Origin`，被服务以 403 拒绝，补上客户端实际发送的同源头后通过。本轮未提交身份、未产生已登录设备会话。默认内测的完整真实授权、兑换和数据同步仍待联调；既有四端完整证据来自显式选用测试版本的运行。

### Android 当前候选的 WorkOS 浏览器往返（2026-12-14）

Android 15 Pixel 6 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。暂时停用系统 Chrome 后从原生账户页发起默认线上 WorkOS 授权，界面保留重试入口。恢复 Chrome 后两次进入实际 AuthKit 表单，返回应用并取消后，注册登录入口恢复可用。无障碍树两次短暂为空，测试重试后继续通过。本轮未提交凭据。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-browser-only --apk <当前 APK>`，退出码为 0。临时签名和模拟器已清理。[四端真实身份及同步验收](#workos-public-all-four-native)

### 当前 Android 候选的同步存储恢复、离线退出和设备撤销（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。原生账户页通过三组模拟传输场景。同步存储暂时不可读时保留操作日志和凭据，恢复后继续使用同一设备会话。退出先清理本机会话，网络请求失败后仍保持退出。取消撤销保留另一设备，确认后撤销该设备，当前凭据收到 401 时清理本机会话。重开浏览器复用原 WorkOS 授权，取消后可开始新授权。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-offline-sign-out-only --apk <当前 APK>`，退出码为 0。临时构建、签名和模拟器已清理。[真实 WorkOS 授权和四端同步](#workos-public-all-four-native)

### iPadOS 18.1 当前源码的同步逻辑回归（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器运行 `051ea8bd` 的 arm64 Release，`MobileCloudSyncTests` **9 项通过、0 项失败、0 项跳过**。覆盖固定版 EPUB 同页同步保留片段、缩放和视口，TXT／EPUB／PDF 阅读锚点，账号切换隔离，书签冲突重新确认，恢复书目后的待同步书签，离线退出、Keychain 失败重试、本地同步状态恢复和 WorkOS 浏览器重开。

使用隔离 Keychain 和测试传输。复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests` 指定同型 iPadOS 18.1 隔离模拟器。临时构建、书库、模拟器、结果包及本次设备日志已清理。[真实 WorkOS 四端联调](#workos-public-all-four-native)

### RD-02 当前 Android 候选的查找进度与跨批定位（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端重开查找均恢复第二批和当前命中，保留未提交的查询及两次正文返回位置。主动清除、改编码和换书均重置旧查询。流式 EPUB 用触控在第 250 和 251 条命中间双向切换，核对原文高亮、列表选中行和返回历史。原文的相邻结果切换跳过 OCR 命中。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-find-continuity-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和模拟器已清理。

### RD-04 当前 Android 候选的系统文件图片 OCR（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端均从系统文件选择器选择正常、空白和截断的 PNG。正常图识别后复制，前台进程读回系统剪贴板与识别文字一致。空白及损坏图片均显示对应错误并禁用复制，共 **6／6**。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --image-ocr-files-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样图和模拟器已清理。

### RD-02 当前 Android 候选的 PDF／AZW4 同页目录定位（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。PDF 和 AZW4 的同一原稿页包含两个目录目标。两端在单页 230% 缩放下均跳到不同的目标坐标，返回后恢复原视口中心。连续模式下，两个目标在手机分别位于 81、1008 px，在平板位于 159、1983 px，返回均恢复原位。两端两种格式及两种模式共 **8／8**。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --pdf-outline-position-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名及模拟器已清理。

### Android 阅读交互合并验收入口（2026-12-14）

`python3 -B native/tests/verify_android_multilingual.py --device both --reader-interactions-only --apk <当前 APK>` 一次构建并签署测试包，在每台隔离模拟器依次验收查找续位、书签及选字查找。用例间清除本轮模拟器内的应用数据。Android 15 Pixel 6 和 Android 14 Pixel Tablet 均通过，**6／6**。临时构建、签名和模拟器随运行清理。

试跑将「复制出处」也放入同一轮时，Android 14 平板在长按日文竖排正文时超时。该用例用 `--device tablet --selection-copy-with-source-only` 独立复跑后四种格式全部通过。复制出处继续使用独立入口，合并运行中的超时原因尚未确认。

**复制出处合并复验。** 竖排长按探针在找到正文后等待 WebView 的绘制就绪回调，再取同一阅读视图的坐标并注入触摸，仍核对完整选区和剪贴板。将「复制出处」纳入 `--reader-interactions-only` 后，Android 15 Pixel 6 和 Android 14 Pixel Tablet 的四组用例共 **8／8**。两端在 TXT、横排 EPUB、日文竖排 EPUB 和 PDF 中均通过来源引用、纯文本复制和阅读位置保持。本轮只修改验收工具，使用同一发布 APK。临时构建、签名和模拟器已清理。

**最低支持版本复验。** Android 8.0（API 26）Pixel 2 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。用 `--device api26 --reader-interactions-only` 验证修订的 WebView 就绪等待，查找续位、书签、选字查找和复制出处 **4／4**。竖排 EPUB 从原生选区触发查找、释义及带出处复制，分别核对目标原文、返回位置和剪贴板。临时构建、签名、样书和模拟器已清理。

### LIB-01 Android 当前候选的系统文件混合批量导入（2026-12-14）

Android 15 Pixel 6 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。从系统文件选择器两次导入同一批五个附件，两次均显示截断 EPUB 的文件名。书库最终只保留繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL EPUB 三份唯一原件。原生仪器读取库内文件，逐本核对 SHA-256；改名 Big5 未增加书目。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --mixed-files-import-only --apk <当前 APK>`。生成器复用真机混合样书，测试切换到列表模式并使用系统多选确认按钮。退出码为 0，临时构建、签名、样书和模拟器已清理。本轮覆盖应用的系统文件选择入口，实体设备的分享面板另待验收。

**Android 14 平板复验。** Pixel Tablet 隔离模拟器安装同一 Release APK。连续两次从系统文件选择器提交五个混合附件，均提示 `truncated.epub`。最终恰有三条书目，Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL EPUB 的库内原件 SHA-256 均匹配，改名副本未重复入库。复跑同一命令改用 `--device tablet`，退出码为 0。临时构建、签名、样书和模拟器已清理。

<a id="android-dec14-mixed-share-sheet"></a>

**Android 15 系统分享面板。** Pixel 6 隔离模拟器安装同一 Release APK，从系统文件管理器两次选择并分享全部五个附件，在系统分享面板点选 SeaReader。两次分别显示损坏 EPUB 的文件名，最终三份唯一入库原件 SHA-256 均匹配。新增 `--device phone --mixed-files-share-only --apk <当前 APK>` 复跑入口，退出码为 0。测试重开文件管理器以复位多选，并展开分享面板查找应用。临时构建、签名、样书及模拟器已清理。实体设备仍待验收。

**Android 14 平板系统分享面板。** Pixel Tablet 隔离模拟器安装同一 Release APK，从系统文件管理器两次分享同一批五个附件。两次均在系统面板选择 SeaReader，应用报告损坏 EPUB 的文件名。最终三个有效原件的 SHA-256 全部匹配，改名的 Big5 副本未新增书目。将复跑设备改为 `--device tablet`，退出码为 0。临时构建、签名、样书及模拟器已清理。

### LIB-01 Apple 混合分享附件的入库与续读（2026-12-14）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器运行 arm64 Release XCTest。用与 Android 系统分享测试同源的五份真机样书，构造原生文件 URL 提供方并经分享收件箱两次入库。两端只保留三份有效原件，逐字节一致。损坏 EPUB 按文件名报告，改名 Big5 副本去重，重开书库后保留 Big5 原文锚点，收件箱处理完成后清空。**两台设备各通过 1 项**。

复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -only-testing:SeaReaderTests/MobileLibraryTests/testSharedMultilingualBatchKeepsThreeOriginalsAndReadingPosition` 指定隔离模拟器。测试从原生附件提供方开始，实体设备上的系统分享面板及 App Group 签名仍待验收。临时编译、样书、结果包、模拟器和对应设备日志已清理。

<a id="apple-dec14-mixed-share-sheet"></a>

### LIB-01 iPhone 系统分享面板的混合多语言附件（2026-12-14）

iPhone 16 Pro 的 iOS 18.1 隔离模拟器安装临时签名 Release，可执行文件 SHA-256 为 `46c2175d7bf16a00dcf250fca297b472e4983b57f8f5b5b5591ed7d24479b10a`。独立发送应用两次通过系统分享面板向 SeaReader 扩展交付同一批五个附件。两次都在接收应用看到 `truncated.epub` 的错误提示。最终仅三份有效原件，库内内容与繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL EPUB 输入逐字节一致，改名 Big5 副本未重复入库。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --mixed-files-share-only`，退出码为 0。临时签名、构建、样书、测试发送应用及模拟器已清理。真机分发签名仍待验收。

**iPadOS 18.1 系统分享面板复验。** iPad Pro 11 英寸 M4 隔离模拟器安装临时签名 Release，可执行文件 SHA-256 为 `9d93c6c13d0c90461c84d016e5bbbd65d855c2deae300a7bcec235467b18cd7c`。独立发送应用两次从平板系统分享面板向 SeaReader 扩展传送五份混合附件。两次均显示截断 EPUB 的文件名；库内最终三份原件与输入逐字节一致。复跑使用上述命令并将设备改为 `--device ipad`，退出码为 0。临时签名、发送应用、样书及模拟器已清理。

**重复系统分享后的冷启动续读。** iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器使用临时签名 Release `a83c850bd2b28035f351048d7dfc6229227ee127d6dd4b06be20f3835aa13664`。第一次分享后通过原生精确页码控件跳到 Big5 TXT 末页并退出阅读。第二次分享同一批附件后结束应用，从书库重开。iPhone 恢复第 16／16 页，iPad 恢复第 9–10／10 页，均显示原末段。两端仍只有三份逐字节匹配的原件，两次坏附件提示均通过。复跑用 `--device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --mixed-files-share-only`，退出码为 0。临时构建、签名、样书、发送应用和模拟器已清理。

**Android 重复系统分享后的冷启动续读。** Android 15 Pixel 6 与 Android 14 Pixel Tablet 重复分享同一批五份附件。第一次分享后通过原生页码输入跳到 Big5 TXT 末页，第二次分享后结束应用再从书库打开。手机恢复第 15／15 页，平板恢复第 13–14／14 页，两端均显示原末段。两次坏附件提示均通过，书库仍仅三份原件且 SHA-256 全部匹配。复跑用 `--device both --mixed-files-share-only --apk <当前 APK>`，退出码为 0。临时构建、签名、样书和模拟器已清理。

**Android 发布包分享入口校验。** `python3 -B native/android/check.py --package-release` 在发布前检查合并后的 Release 清单，核对应用 ID、导出的主 Activity，以及多文件分享的默认类别和 TXT／EPUB／PDF MIME 声明。隔离清单移除 `SEND_MULTIPLE` 后被校验拒绝。正常打包、Release lint、归档完整性均通过，APK 与 AAB 的 SHA-256 仍与上表一致。编译及 lint 中间文件随运行清理。

**Android APK 16 KB 对齐发布校验。** `--package-release` 现在通过 Gradle 调用 SDK Build Tools 的 `zipalign -c -P 16 4`，在发布前检查 APK。构造的未对齐原生库 ZIP 项被 `zipalign` 拒绝。正常发布通过对齐检查、Release lint、分享入口和归档完整性检查，APK／AAB SHA-256 继续与交接表一致。临时样本、构建和报告已清理。AAB 的分包实际安装证据见[16 KB 模拟器复验](#android16kb-accessible-links-cold-dec14)。

**Android 原生库 16 KB 复核。** 发布前同时检查 APK 和 AAB 内臂架构及 x86-64 的 ELF 可加载段。两份归档各有四个库，OCR 和翻译库的全部可加载段均通过 16 KB 对齐。隔离试验将一个 ELF 可加载段声明改为 4 KB 后被拒绝。正常 `--package-release` 的 APK ZIP 对齐、Release lint 和两份归档校验均通过，SHA-256 与交接表一致。临时样本、构建和报告已清理。

**当前 Android APK 的签名演练。** 在隔离目录为上表 APK 使用一次性测试证书签名。Build Tools 35.0.0 按最低 API 26 验证，v2 和 v3 签名均通过。签名前后分别通过 16 KB ZIP 对齐。比对 ZIP 内容时识别出三项新增的 `META-INF` 签名文件，原 638 项负载的名称和字节均一致。临时证书与签名 APK 已清理，正式发布密钥及真机安装仍待验收。

**Android 模拟器签名副本的对齐检查。** Android 多语言验收入口在生成测试签名后，除了校验签名并比较应用负载，还会检查当前候选 APK 的 16 KB ZIP 对齐。Android 8.0 Pixel 2 隔离模拟器使用这一入口完成签名、安装及 EPUB 无障碍链接专项，退出码为 0。复跑用 `--device api26 --epub-link-accessibility-only --apk <当前 APK>`。签名副本、测试证书、样书和模拟器随运行清理。

**Android AAB 分包签名与安装校验。** 验收入口现在在安装前逐个验证分包签名，并要求分包使用同一证书。用 Bundletool 1.17.2 从当前 AAB 为 Android 15 Pixel 6 隔离模拟器提取基础、arm64 和 xxhdpi 分包。三份均通过签名与 16 KB ZIP 对齐，安装后逐包 SHA-256 匹配。EPUB 脚注、书内链接跳转与返回专项通过。复跑用 `--device phone --bundle <当前 AAB> --bundletool <可执行文件> --epub-link-accessibility-only`，退出码为 0。本机此次缺少 16 KB 系统镜像，实际 16 KB 挂载环境见[同一 AAB 的既有实装](#android16kb-accessible-links-cold-dec14)。临时工具、分包、签名、构建和模拟器已清理。

### RD-04 当前 Android AAB 在 16 KB 环境的系统图片 OCR（2026-12-14）

Android 15 Pixel 6 arm64 隔离模拟器报告运行时页大小 16,384 字节。用 Bundletool 1.17.2 从 AAB `34250078726d59db33b4dc1802542b9e12046901f43c47eb4cc74a06c5f78664` 提取基础、arm64、xxhdpi 分包。三份均通过签名和 16 KB ZIP 对齐，安装字节 SHA-256 逐一匹配。系统文件选择器的正常、空白和损坏 PNG **3／3**，正常图识别可复制并从前台读回同一文本，后两组各显示对应错误並禁用复制。

用 `--device phone16k --image-ocr-files-only --bundle <当前 AAB> --bundletool <可执行文件>` 复跑，退出码为 0。仪器 APK 被系统拒绝增量安装，ADB 自动转为流式安装后成功。临时 SDK、镜像、工具、分包、签名、样图和模拟器已清理。

### RD-04 当前 Android AAB 在 16 KB 环境的离线翻译（2026-12-14）

Android 15 Pixel 6 arm64 隔离模拟器实测页大小为 16,384 字节。Bundletool 1.17.2 从 AAB `34250078726d59db33b4dc1802542b9e12046901f43c47eb4cc74a06c5f78664` 生成基础、arm64、xxhdpi 分包，三份均通过签名、16 KB ZIP 对齐和安装字节哈希比对。

翻译专项五阶段全部通过。先验证未缓存时的提示，再在线下载中文和日文模型。禁用 Wi-Fi 和蜂窝数据并确认无活动默认网络，结束应用进程后用缓存模型完成英译中、英译日和日译英。复跑用 `--device phone16k --translation-only --bundle <当前 AAB> --bundletool <可执行文件>`，退出码为 0。临时 SDK、镜像、翻译模型、工具、分包、签名和模拟器已清理。

**Android 历史构建中间文件清理。** 复核旧归档 `legacy-3eb6b7110f24-a6e55f1f7d23` 的 APK、AAB 完整 SHA-256 与历史验收日志匹配后，只删除其中 Gradle 生成的原生调试符号 ZIP 和 SDK 依赖清单，合计 27,154,478 字节。保留历史 APK、AAB、验收报告、当前候选、回退及固定标记的归档。现行发布入口只交付 APK、AAB 和 SHA-256 清单，这两类中间文件随临时构建清理。独立清理未发现额外可回收的目录。

### SRC-01 当前 Android 候选的 OPDS 返回位置与输入焦点（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。经本机 HTTP 服务依次打开目录、同名第 17 卷和下一页，再逐次用系统返回。真实目录及分页请求均返回 200。两端均恢复第 17 卷、下一页和订阅入口原输入焦点与列表坐标，共 **6／6**。手机第 17 卷和下一页恢复在 y=2043 px，订阅为 y=422 px，平板分别为 y=1384 px 和 y=272 px。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --catalog-return-focus-only --apk <当前 APK>`，退出码为 0。临时 HTTP 服务、构建、签名及模拟器已清理。

**当前 Android 候选的 OPDS 刷新位置。** Android 15 Pixel 6 与 Android 14 Pixel Tablet 使用同一 APK。目录刷新时，本机 HTTP 服务回送九个新插入的同名条目。手机第 19–28 卷、平板第 18–26 卷均保留原屏幕坐标，未被新条目替换。两端各两次实际目录请求返回 200。复跑用 `--device both --catalog-refresh-position-only --apk <当前 APK>`，退出码为 0。临时服务、构建、签名及模拟器已清理。

### SRC-01 当前 iOS／iPadOS 18.1 的 OPDS 返回与冷启动定位（2026-12-14）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 隔离模拟器安装 Release `2fa460ceabd14b6b1171087c0f996aaa0c28bef635f25653e3823a8cd2a5a545`。先从原生长目录打开第 31 卷，普通返回前后入口中心保持在手机 y=622.67 pt、平板 y=1105 pt。结束进程重开后，两端无需重新滚动即可打开对应子目录，下一页和订阅返回也通过。每端实际请求一次目录、四次同一子目录和一次下一页，均返回 HTTP 200。

复跑用 `python3 -B native/tests/verify_apple_catalog_return.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`，退出码为 0。本轮验证触控视口和入口，未取得外接键盘焦点。临时服务、构建、报告和模拟器已清理。

### SRC-01／FMT-01 当前 iOS／iPadOS 18.1 的 Big5 RSS 下载与冷启动（2026-12-14）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器运行同一 Release，可执行文件 SHA-256 为 `4497b61ca6058c5d12f213ea2b0a6924e9036c2eb8a66187e2979d3a0cc76d35`。本机 HTTP 服务提供 Big5 RSS，下载地址以 `.html` 结尾并返回 `application/octet-stream` 的 Big5 TXT。两端均识别繁体书目及正文，经过下载与入库后，库内 TXT 的 SHA-256 均为 `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa`，与服务端原件一致。冷启动恢复第二章原末段，iPhone 第 16／16 页，iPad 第 8／8 页。

复跑用 `python3 -B native/tests/verify_apple_big5_rss.py --device iphone --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --html-endpoint`，退出码为 0。临时服务、样书、构建、报告和模拟器已清理。

### SRC-01／FMT-01 当前 Android 候选的书源下载格式识别与冷启动（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器均安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。从原生 RSS／OPDS 书源打开目录、用系统返回并重新进入，再经 HTTP 下载、预览、正式入库、移除下载队列副本、结束进程并从书库重开。两端的 Big5 TXT、旧 MOBI、AZW3／KF8 和带查询参数的 Huffman MOBI 均通过，共 **8／8**。服务统一以 `application/octet-stream` 提供样书。两端均写入正确的书库格式，冷启动后显示对应正文。每份库内原件均与 HTTP 样本字节一致。

| 样书 | 两端入库原件 SHA-256 |
| --- | --- |
| Big5 TXT | `ff7e8aa5a2ef66c72d9129fd1e2fe3f2118fc8e753f8007a2f75fa8dc7ea61aa` |
| 旧 MOBI | `495c227eb394a58dee981af8c7f30e8892021a49bb19d29826c826d749793029` |
| AZW3／KF8 | `92e8d43da9656abfec0b27329061acee5f0de17e873f11bf8646eeb23f27f345` |
| Huffman MOBI | `bb1409ecaccee634d795dbe3e4eff4ebf0591ab94e06e52b377ae30b740b52e4` |

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --catalog-download-formats-only --apk <当前 APK>`，退出码为 0。临时 HTTP 服务、样书、签名和隔离模拟器已清理。

### VIS-02／SYS-01 当前 iOS／iPadOS 18.1 的系统深浅色与阅读纸色（2026-12-14）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 隔离模拟器运行同一 Release，可执行文件 SHA-256 为 `21144113e114cfac32bcc0c5e33caf6589cc27c964767a1af5aff6c8b95f5a2d`。两端分别核对入库后的阿拉伯文 RTL TXT 和日文竖排 EPUB 与样书的 SHA-256 一致。

每本依次通过系统浅色、系统深色、手动选择护眼纸色、系统切回浅色时保留护眼纸色、恢复跟随书库。两端共 **20／20**。每阶段检查开篇正文的无障碍元素与阅读窗口相交，并在实际截图中测得对应纸色。iPhone 的日文 EPUB 在系统切回浅色前后均测得 44,353 个护眼纸色采样点，iPad 均为 53,066。实体设备的 VoiceOver 播报与焦点交接仍待验收。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --system-theme-only`，退出码为 0。临时构建、样书、报告和隔离模拟器已清理。

### VIS-02／SYS-01 当前 Android 15 平板的 TalkBack 与主题切换（2026-12-14）

Android 15 Pixel Tablet Google APIs 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。在阿拉伯文 RTL TXT 和日文竖排 EPUB 内分别执行系统浅色、系统深色、独立护眼纸色、系统切回浅色并保留护眼纸色、恢复跟随系统。**10／10**，各阶段从 TalkBack 聚焦节点核对对应正文，并从截图核对实际纸色。阿拉伯文各阶段有 15,044／16,000 个采样点匹配预期纸色，日文为 12,995／16,000。实际播报音频及实体触摸探索仍待验收。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-theme-only --apk <当前 APK>`，退出码为 0。临时构建、样书、测试签名和隔离模拟器已清理。

### SYS-02 Android 平板备份在 iPhone 与 iPad 的导入和重导（2026-12-14）

Android 14 Pixel Tablet 隔离模拟器运行 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。系统文件入口通过取消、有效合并、重复合并、截断及超限文件拒绝、强制停止及冷启动回归。重复合并保留本机进度和书签。系统保存面板导出的 Windows v1 JSON 保留 EPUB 连续滚动、阅读位置和书签，SHA-256 为 `5cb0fc4515ca70360a1d2ca4eb54e7c62e201671743ce06fa3a5d27d332d9d6c`。

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器使用 Release 可执行文件 `298af7a07cadaad67a10b39fdafa04477602993f5bb7c690529ce7bd3a49487c`。两端均验证 EPUB 原件 SHA-256 后，从系统文件选择器导入同一份 Android 导出。实际滑动改变阅读进度，结束进程重开仍使用连续滚动，可为单本书切换为单页。两端经系统保存面板重导的文件均保留 `epub-reading-mode=scroll` 及对应的阅读和书签章节。

沿用上文共用临时目录的复跑命令，Android 改为 `--device tablet`，Apple 改为 `--device both`。整个链路退出码为 0，临时 JSON、样书、构建、签名和隔离模拟器已清理。

### SYS-02／RD-04 当前 iOS／iPadOS 18.1 的固定版 EPUB 备份往返（2026-12-14）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 隔离模拟器运行 Release `5b0ed7bf82322d90f2ab0afc3335d2b13033f655b9d22e6128034ff4cc85b745`，导入原 EPUB 并核对原件 SHA-256。两端各通过七个阶段，共 **14／14**。在原生阅读窗口核对原稿高亮像素、作者链接跳转和返回、连续视口以及片段书签，再从第 2 页非零原文偏移经系统「文件」导出备份。重新安装后仅放回同一原书，导入原备份并验证第 2 页续读、书签跳转及两条原稿批注的位置、矩形和样式。

备份 SHA-256 分别为 iPhone `fc4193b770c6fa25eeb5c7b2453661a4dbacd85fbef0085ffbd4cd4c2b75a2c9`、iPad `5a762c757ed97d6b0c28f7a27f99e0974229d0134cc57a3d60844810efb5b5c5`。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --fixed-epub-geometry-roundtrip-only`，退出码为 0。临时备份、样书、构建和隔离模拟器已清理。

### RD-04／SYS-02 当前 Android 手机和平板的固定版 EPUB 批注交换（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端使用 Windows v1 固定版 EPUB 批注样本，均通过原稿矩形的薄荷绿像素、相邻留白、原书链接跳转并精确返回、编辑及导出批注，共 **2／2**。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --fixed-epub-geometry-note-only --apk <当前 APK>`，退出码为 0。临时构建、样书、测试签名和隔离模拟器已清理。

### FMT-03／RD-04 当前 Android 候选的 PDF 原文选字与冷启动（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端从物理第 2 页实际选中 `LanternEntry`，验证取消草稿、保存失败后保留草稿并重试、从正文及页边打开笔记、有色与无高亮的像素差异，以及 Windows v1 往返。结束进程后恢复并定位到原批注区域，另通过缩放平移、连续滚动及双页模式的原文操作。手机保留一个选区矩形，平板保留十二个字形矩形。

首轮手机在关闭批注后点击空白左页缘，仍停在第 2 页。用同一 APK 在新的隔离模拟器完整复跑，手机和平板的保存及冷启动均通过，共 **4／4**。首轮触发条件尚未确认。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --pdf-selection-note-only --apk <当前 APK>`。两轮临时构建、样书、测试签名和隔离模拟器已清理。

**补充复验。** PDF 仪器测试现在等到批注弹窗交还窗口焦点、原 PDF 页仍可见后，再实际点击页缘。仍要求一次触摸完成翻页。相同 APK 在 Pixel 6 与 Pixel Tablet 上重新通过保存和冷启动四个阶段，进程退出码为 0。该改动只涉及仪器测试，首轮现象的根因尚未确认。

### FMT-03／RD-04 当前 iOS／iPadOS 18.1 的 PDF 选字批注与缩放（2026-12-14）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 隔离模拟器使用同一 Release `d422f095bee6e2896998a3d95aa8bc87b8a2f2ba651f5035640637da4d6fd7a6`，各核对两份 PDF 原件哈希。两端通过四项原生触控测试，从物理第 2 页选中 `Lighthouse` 写笔记，冷启动后从原文读回。再修改薄荷绿笔记，实际捏合至 iPhone 133%、iPad 145%，仍能在原处打开。密排 `AnchorBeacon` 样书在两端均于 300% 缩放下直接点原文打开笔记，关闭后验证原处坐标、缩放和已有记录。

前两轮密排用例中，iOS 18.1 应用进程分别在查询滑块和等待编辑面板消失时崩溃。两份报告的触发线程均落在 `XCTAutomationSupport` 的运行时日志回调，经过高日志量隔离分支。复测仅在密排用例的应用启动环境降低系统活动日志，并用局部断言消息替代滑块检查时的全应用快照。原生触摸和验收断言均保留。复跑 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --pdf-selection-note-only`，退出码为 0。临时构建、样书、报告目录和隔离模拟器已清理。

### 当前 iOS／iPadOS 18.1 的 WorkOS Safari 往返（2026-12-14）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 隔离模拟器使用临时签名的 Release，可执行文件 SHA-256 为 `ac3ff35dfa0aa920e7c625749a24600b021574677cf8cbb703b0290b01708945`。两端从原生「账户与云同步」启动默认内测 WorkOS 登录，Safari 均显示托管表单。回到应用后通过「重新打开登录页」再次进入表单。随后返回并取消，注册登录按钮恢复可用，重开与立即同步入口均未出现。两端 **2／2**，本轮未提交账号凭据。[四端真实授权与同步验收](#workos-public-all-four-native)

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --cloud-browser-only`，退出码为 0。临时构建、测试签名、Safari 数据及隔离模拟器已清理。

### 当前 Android 15 平板的 WorkOS 浏览器恢复（2026-12-14）

Android 15 Pixel Tablet Google APIs 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。禁用 Chrome 后，从原生账户页发起默认内测 WorkOS 登录，授权仍可重试。重新启用 Chrome 后两次显示实际托管表单。回到应用并取消后，原生登录或注册入口恢复可用。系统无障碍树一次短暂为空，测试重新读取后通过。本轮未提交凭据。[四端真实授权与同步验收](#workos-public-all-four-native)

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --cloud-browser-only --apk <当前 APK>`，退出码为 0。临时签名、Chrome 测试数据和隔离模拟器已清理。

### FMT-02／RD-02 当前 Android 固定版 EPUB 的横竖屏与原位返回（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端通过固定版 RTL 封面、原书跨页排列、居中单叶、缩略图跳转及横竖屏切换后保留所选页。手机另在 230% 下通过原书链接触摸、返回后还原平移和缩放、旋转、切换纸色和双页往返。

首轮手机在原书链接触摸后未读到第 2 页，第二轮未取得第 1 页的横向无障碍平移动作。复测明确指定单页作为起始布局，并在注入一次真实触摸前，用当前渲染标记与 DOM 命中共同确认链接坐标。两项改动只涉及测试。以 `python3 -B native/tests/verify_android_multilingual.py --device both --fixed-epub-rotation-only --apk <当前 APK>` 复跑，三组仪器结果通过，退出码为 0。临时构建、样书、签名和隔离模拟器已清理。

### FMT-02／RD-02 当前 Android 固定版 EPUB 的原书片段定位（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。单页模式下，两端分别通过本页链接列表、触摸原书链接、印刷页码和目录到达物理第 2 页的原书片段，再核对返回前的平移和缩放。连续滚动模式下，两端均通过印刷页码跳转并返回。应用重开后，两端从第 2 页保留 230% 缩放和归一化视口中心 (0.9141, 0.9028)，截图检测到目标标记。双页和旋转由[上一轮专项](#fmt-02rd-02-当前-android-固定版-epub-的横竖屏与原位返回2026-12-14)覆盖。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --fixed-epub-fragments-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名与隔离模拟器已清理。

### FMT-01 当前 iOS／iPadOS 18.1 的大 TXT 首屏、分页与续读（2026-12-14）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 隔离模拟器使用同一 Release，可执行文件 SHA-256 为 `1aae6cc14ad3db6e4787d0d83eaec196a4d2b889dbb177f7fb35a92bbf03f066`。两端均经系统文件选择器导入约 14 MiB 的分行和单行 UTF-8 样书，四份入库原件均通过 SHA-256 核对。两端均显示开篇繁体原文，按页码跳到末页并确认末字。结束进程后均恢复末页，**4／4**。

| 设备 | 样书 | 首屏正文 | 完整页数可用 | 冷启动恢复页 |
| --- | --- | --- | --- | --- |
| iPhone 16 Pro | 分行 | 1.995 秒 | 10.054 秒 | 28,617 |
| iPhone 16 Pro | 单行 | 1.973 秒 | 12.113 秒 | 21,463 |
| iPad Pro 11 英寸 M4 | 分行 | 2.164 秒 | 6.291 秒 | 9,062 |
| iPad Pro 11 英寸 M4 | 单行 | 2.040 秒 | 6.148 秒 | 9,062 |

各组单次采样，从点按书目起计，包含 XCUITest 查询和首屏像素采样。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --large-txt-import-only`，退出码为 0。临时构建、样书、报告和隔离模拟器已清理。

### FMT-01 当前 Android 大 TXT 的单页与双页续读（2026-12-14）

Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两端各经系统文件选择器导入约 14 MiB 的分行和单行 UTF-8 样书。首段繁体正文、滑杆取消、末页跳转、返回原位、结束进程后恢复末页 **4／4**。两份分行样书通过第二章目录跳转，两份单行样书通过页码输入跳转。

| 设备 | 样书 | 首屏采样 | 页数采样 | 恢复末页 |
| --- | --- | --- | --- | --- |
| Pixel 6 | 分行 | 3.171 秒 | 6.284 秒 | 18,397 |
| Pixel 6 | 单行 | 2.771 秒 | 4.766 秒 | 18,396 |
| Pixel Tablet | 分行 | 2.946 秒 | 4.982 秒 | 22,725 |
| Pixel Tablet | 单行 | 3.720 秒 | 2.981 秒 | 12,783 |

采样从点按书目开始，各组一次。首屏采样包含截图与像素检查，页数采样包含界面查询，二者的先后顺序受采样开销影响。平板首轮显示了双页页码，但脚本只识别单页。第二轮与第三轮在重复跳转时点击目录开关，关闭了仍在显示的停靠目录。脚本现识别双页页码，并优先点击已可见章节。手机先通过，修订后平板完整通过。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --large-txt-import-only --apk <当前 APK>`，手机用 `--device phone`。临时构建、样书、签名和隔离模拟器已清理。

### 当前 iOS／iPadOS 18.1 的账户界面和 iPhone 同步回归（2026-12-14）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器运行同一 Release，可执行文件 SHA-256 为 `4446981c775faf0bd0e8bb97609584500c9762bdf2cfd75d1e19bdf53b3f10a2`。从系统语言为英语、简体中文与日语的原生设置进入账户页，三语账户入口和 WorkOS 登录注册按钮 **6／6**。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --cloud-account-only`。

另在独立 iPhone 16 Pro 18.1 隔离模拟器执行 Release 的 `MobileCloudSyncTests`，**9／9**。隔离 Keychain 与测试传输覆盖离线清除本机会话、Keychain 失败重试、同步存储恢复、账号隔离、固定 EPUB 同页保留缩放与视口，以及书签冲突和恢复书目的待同步书签。复跑用 `native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests` 指定隔离模拟器。两轮退出码均为 0，临时构建、书库、报告与隔离模拟器已清理。[真实 WorkOS 四端联调](#workos-public-all-four-native)

### 默认内测的 Apple WorkOS 联调入口（2026-12-14）

`verify_apple_workos.py` 可以用 `--default-staging` 从 iPhone 与 iPad 原生账户页连接默认内测。该入口使用客户端固定的线上地址与独立测试 Keychain，无需本地预览证书或指定 Worker 版本。完整运行应由操作者在两个隔离模拟器的 Safari 中使用同一专用 WorkOS 测试账号授权，随后自动核对会话、原书、续读和书签。已有的本地预览模式继续使用 `--root-certificate`。

本轮在 iOS／iPadOS 18.1 执行 `python3 -B native/tests/verify_apple_workos.py --default-staging --preflight`。iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的签名模拟器 Debug 可执行文件 SHA-256 为 `6ca1cf13aacbfff2405e24109b02d8d3d7a37314e23827dcdd9cf82ae2c32622`。两个阶段均从原生账户页进入真实 Safari 托管表单并取消，**2／2**，退出码为 0。临时构建、样书、签名、浏览器数据与隔离模拟器已清理。本轮未提交身份，默认内测的实际登录、兑换与同步仍待验收。

**当前官网与同步服务回归。** `scripts/with-scratch.sh node website/workflow.mjs check` 完整通过，四条迁移应用到临时 D1，认证、WorkOS 和同步测试通过，随后完成本地 HTTP 冒烟和内测 Worker 打包 dry-run。测试覆盖原生授权仅兑换一次、取消与过期、已验证内测用户限制、账号间隔离、跨设备记录和原件哈希。该轮用测试凭据和临时存储，未发布 Worker。临时安装、D1 数据和构建已清理。线上内测接入仍要求一个邮箱已验证、位于当前部署白名单且可完成 AuthKit 登录的专用测试身份；本轮未确认有可用身份。

### 当前 Android 8.0 的 WorkOS 系统浏览器交接（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。暂时停用系统 URL 处理应用后，原生账户页的授权仍可重试。恢复系统处理应用 `org.chromium.webview_shell` 后，两次打开默认内测的真实 WorkOS 托管表单。系统返回并取消后，原生登录或注册入口恢复可用。本轮验证最低支持版本的浏览器交接，未提交身份。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-browser-only --apk <当前 APK>`，退出码为 0。测试签名、浏览器数据及隔离模拟器已清理。

### 当前 Android 8.0 的账号隔离、书签冲突及 EPUB 视口同步（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器运行 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。三组原生仪器回归通过。固定版 EPUB 保留同一原稿页的片段偏移和视口，接受其他设备的新页进度，并验证冷重开 SQLite 与流式 EPUB 锚点往返。账号 A → B → A 切换通过旧 SQLite v30 迁移、书签名称往返和阅读记录隔离。原生书签冲突界面验证保留本机、采用云端、明确删除回执、快照丢失、过期选择和恢复书目。

本轮使用测试传输。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-account-switch-only --apk <当前 APK>`，退出码为 0。临时构建、书库、样书、签名和隔离模拟器已清理。

### 当前 Android 8.0 的离线退出、存储恢复与设备撤销（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。三组原生仪器场景使用测试传输。同步存储暂时不可读时保留操作日志和凭据，恢复后沿用原设备会话。退出先清除本机会话，服务器请求失败后仍保持退出。取消设备撤销保留另一设备，确认撤销后移除该设备；当前会话收到 401 后清除本地凭据。重新打开托管登录入口沿用当前授权，取消后可开始新授权。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-offline-sign-out-only --apk <当前 APK>`，退出码为 0。临时构建、签名和隔离模拟器已清理。

### FMT-01／FMT-02 当前 Android 8.0 的十二份多语言样书冷启动（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。通过系统文件入口逐本导入六语种 TXT 和 EPUB，核对开篇原句，按页码跳到末页并核对尾句。移除系统下载目录的样书副本并结束应用进程后，从书库重开，**12／12** 恢复到末页原句。

| 语言 | TXT 恢复末页 | EPUB 恢复末页 |
| --- | ---: | ---: |
| 简体中文 | 20 | 16 |
| 英语 | 25 | 20 |
| 韩语 | 20 | 16 |
| 繁体中文 | 20（Big5） | 16 |
| 日语 | 20 | 18（竖排） |
| 阿拉伯语 | 25 | 20（RTL） |

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cold-only --apk <当前 APK>`，退出码为 0。本轮以末页和正文核对冷启动，逐列排版和手势见四端多语言专项。临时样书、签名及隔离模拟器已清理。

### FMT-02／RD-01 当前 Android 8.0 的日文竖排与阿拉伯文段落方向（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。四份日文 EPUB 通过。两份竖排样书核对注音、数字直排、原书翻页方向、物理键翻页、重开与原文返回。两份横竖混排样书分别从横排或竖排开篇，核对切入另一种章节后两侧页缘和相反方向的滑动均能前进并返回同页。

同一 APK 另通过流式与混排样书的七种原书段落方向，核对阿拉伯文和英语的无障碍语种、UTF-16 选区偏移及剪贴板原文。复跑分别加 `--device api26 --direction-only --apk <当前 APK>` 和 `--device api26 --authored-epub-direction-only --apk <当前 APK>`。两轮均以 0 退出，临时构建、样书、签名及隔离模拟器已清理。

### FMT-02／RD-01 当前 Android 8.0 的阿拉伯文 EPUB 选字和 RTL 手势（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`，英文 TXT 与阿拉伯文 RTL EPUB **2／2**。两者均验证先收起原生选区再翻页，重开后确认原文，跳到末段后返回原位。阿拉伯文混排拉丁字母，正文行右端抵达 896 px 阅读区右缘，辅助功能公开语种 `ar`。左页缘及系统注入的右滑前进，右页缘返回，Page Down 与 Page Up 可往返，使用波斯数字「۲۰」可跳到第 20 页。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --horizontal-selection-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名及隔离模拟器已清理。

### FMT-01／FMT-02 当前 Android 8.0 的旧编码和旋转后原文查找（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。十二份六语种 TXT／EPUB 原生阅读器回归 **12／12**。短篇 Big5 和 GB18030 自动识别并精准显示原文。手动选择 Big5-HKSCS、EUC-KR 和 Windows-1256 后重开仍正确显示。繁体长篇从 GB18030 切回 Big5 时保留原文偏移 1712。

日文竖排 EPUB 和阿拉伯文 TXT／EPUB 均在旋转后保留原文字形的查找高亮与两个返回位置。阿拉伯文两种格式分别在阅读进度和查找入口核对阿拉伯数字「٢٥」与波斯数字「۲۰」跳页。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --apk <当前 APK>`，退出码为 0。临时构建、样书、测试签名和隔离模拟器已清理。

### LIB-01 当前 Android 8.0 的混合文件批量导入（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。从系统文件选择器连续两次提交同一批五份附件，两次均出现带文件名的损坏 EPUB 提示。最终库内只有繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL EPUB 三份唯一原件，逐本 SHA-256 与样本相符。改名的 Big5 副本未产生重复书目。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --mixed-files-import-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名与隔离模拟器已清理。

### LIB-01 当前 Android 8.0 的系统分享和 Big5 续读（2026-12-14）

Android 8.0 Pixel 2 隔离模拟器使用 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。两次从系统分享面板发送同批五份附件到 SeaReader，均显示截断 EPUB 的文件名。首次分享后把 Big5 样书读到第 20 页，重复分享并结束进程后仍恢复第 20／20 页及末段。库中仅有三份有效原件，逐本 SHA-256 与样本一致。

首轮脚本停在旧版「Share via」面板。适配实际标题并直接选择可见的 SeaReader，新版面板继续按原操作展开。以 `python3 -B native/tests/verify_android_multilingual.py --device api26 --mixed-files-share-only --apk <当前 APK>` 复跑，退出码为 0。临时构建、样书、测试签名和隔离模拟器已清理。

**新版分享面板复验。** Android 15 Pixel 6 与 Android 14 Pixel Tablet 运行同一 APK。用兼容 Android 8.0 分享面板的脚本从两端系统面板各发出两次相同的五附件分享。两端均收到两次损坏 EPUB 文件名提示，库内恰有三份唯一原件且逐本 SHA-256 匹配。冷启动后 Big5 样书在手机恢复第 15／15 页，在平板恢复双页第 13–14／14 页。复跑同一命令改为 `--device both`，退出码为 0。临时构建、样书、签名和隔离模拟器已清理。

### VIS-01／LIB-02 当前 iPhone SE iOS 18.1 的三套书库外观（2026-12-14）

第三代 iPhone SE 的 375 pt 隔离模拟器运行 Release `cb09e21baf6842a493cb10908fea3a47a33eb7a7f797de0ef6ce40d21f86791f`，经系统文件入口导入十二份样书并逐本核对 SHA-256。暖纸、清透、墨色书库在标准字号下分别为 3／2／3 列，最大辅助字号下均为两列，列宽均为 160.5 pt。两档字号均通过取消导入、收藏和格式筛选、打开书卡操作、封面与列表往返、增删收藏与保持首本位置。

首轮最大字号用例触发 iOS 18.1 的 XCTest 日志回调崩溃。复验减少该用例的活动日志，纯网格阶段显式起于封面布局，列表交互则通过真实菜单切回封面后再运行往返，避免继承其他阶段的布局状态或覆盖实际用户切换。完整复跑 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --shelf-layout-only`，退出码为 0。临时构建、样书、结果包和隔离模拟器已清理。

### VIS-01／LIB-02 当前 Android 手机和平板的三套书库外观（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器运行 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`，经系统文件入口逐本导入简体中文、英语和韩文的 TXT 与 EPUB。按暖纸、清透、墨色顺序，标准字号下手机为 3／2／3 列、平板为 5／4／5 列。200% 字号下手机各两列、平板各三列，**12／12**。两端在两档字号下均通过封面与列表切换、收藏和取消收藏、取消系统导入。平板在 1700 px 窄窗切换到菜单入口也通过。

首轮连续导入时第二次文件选择器未打开。验收脚本现在等待当前书名和格式出现在书库后才开始下一次导入。以 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-layout-only --apk <当前 APK>` 复跑，退出码为 0。临时样书、签名和隔离模拟器已清理。

### VIS-01／LIB-02 当前 iPadOS 18.1 的三套书库外观（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器运行 Release `fa50a0348654708822fbe843278347604696d1d7080a68023e22735ddadec0a1`，从系统文件入口导入十二份样书并逐本核对 SHA-256。标准字号下保留宽屏侧栏，暖纸、清透、墨色依次为 5／4／5 列。最大辅助字号下切换为筛选菜单，三套均为四列，卡宽均为 188 pt，**6／6**。两档字号均通过取消系统导入、格式筛选、书卡菜单、封面与列表往返、收藏增删及首本书位置保持。

沿用小屏书库复验的测试修订。以 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --shelf-layout-only` 运行，退出码为 0。临时构建、样书、结果包及隔离模拟器已清理。

### LIB-03 当前 Android 手机和平板的首页续读位置（2026-12-14）

Android 15 Pixel 6 与 Android 14 Pixel Tablet 隔离模拟器安装 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。首页三张续读卡可横向滚动，第四本从「全部在读」进入。切到书库再回首页后，第三张卡的横向位置相同。键盘打开第三本恢复第 2 页，返回后恢复书卡焦点。两端 **2／2**。

首轮手机切换前后读取的位置相差 5 px。复验在位置连续稳定后才采样，仍要求切换前后横坐标完全一致。本轮只改动测试，首轮差异的根因尚未确认。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --home-resume-cards-only --apk <当前 APK>`，退出码为 0。临时构建、样书、签名及隔离模拟器已清理。

### LIB-03 当前 iOS／iPadOS 18.1 的首页续读位置（2026-12-14）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器使用 Release `6b22ee250c034ab753fb23eb6f4c54af1dc07992358ac7e4b5095a1a028bf0e4`。每端预置四份两页 PDF 并逐份核对原件 SHA-256。从首页横滑到第三张续读卡，打开并恢复第 2 页，返回首页后可在保留的视口直接再次点按该卡。第四本从「全部在读」打开，亦恢复第 2 页。两端 **2／2**。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --home-resume-only`，退出码为 0。临时样书、构建、结果包和隔离模拟器已清理。

### SYS-01／RD-02 当前 iPadOS 18.1 最大辅助字号下的系统分屏（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器使用 Release `b13667a02a7c24b9fca86b91160c7e3d203fe1978155ed6b36269f22067b55d9`。启用最大辅助字号，经系统文件入口导入繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB，四份原件均通过 SHA-256 校验。四本均在实际系统分屏中经历阅读窗口宽度 834 → 504 → 834 pt，缩窄及恢复后均通过原文位置和停靠目录验证，**4／4**。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --system-split-only --maximum-text-size`，退出码为 0。临时构建、样书、结果包和隔离模拟器已清理。

### SYS-01／RD-02 当前 Android 15 平板在 200% 字号下的系统分屏（2026-12-14）

Android 15 Pixel Tablet 隔离模拟器运行 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`，确认系统字号为 200%。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 与 EPUB 分别在原生阅读器打开第二章，与系统「设置」并排，再拖动系统分屏手柄恢复全宽。四次窗口均为 2560 → 1270 → 2560 px，缩窄和恢复后均核对原文位置，**4／4**。

复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --split-large-text --apk <当前 APK>`，退出码为 0。新增开关只在本次隔离模拟器更改字号。临时样书、测试签名与模拟器已清理。

### RD-01／RD-02 当前 iPhone SE 最大辅助字号的进度与跳页（2026-12-14）

第三代 iPhone SE iOS 18.1 隔离模拟器使用 Release `6499ad66916fc36d215cdc48012435b0714fd6785205f655203731f8c7310436`。在最大辅助字号下，繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 共 **4／4**，均验证取消进度拖动、末页跳转、精确输入与返回原位。四本分别核对第 25、28、38、34 页末段，日文同时核对原书页码由 12 至 23。样书副本逐份通过 SHA-256 校验。

复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --progress-scrubber-only --maximum-text-size`，退出码为 0。临时构建、样书、报告和隔离模拟器已清理。

### SYS-01 当前 iPhone SE 最大辅助字号的 WorkOS 浏览器交接（2026-12-14）

第三代 iPhone SE iOS 18.1 隔离模拟器运行临时签名 Release `23bc2175ca1f2fe4fe9c8f55a0d291da737015fda4abf98f87aeea2f5c7f94f9`，确认系统使用最大辅助字号。设置页的「账户与云同步」位于首屏之外，滚动可触达。原生界面两次打开默认内测的真实 WorkOS 托管表单；返回并取消后，登录注册按钮恢复可用，同步入口仍关闭。本轮仅到托管表单，未提交账号凭据。

验收脚本的 WorkOS 浏览器模式现支持最大字号，用例在点按前主动滚动至目标可操作。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --cloud-browser-only --maximum-text-size`，退出码为 0。临时构建、签名、Safari 数据及隔离模拟器已清理。

### SYS-01a 当前 iPadOS 18.1 的阅读查找快捷键和 Escape 探针（2026-12-14）

iPad Pro 11 英寸 M4 隔离模拟器使用 Release `ee8f4eae7a0011a0125413e1e3341f45907cc27b3797ac53fe9454e3d216b251`。经系统文件入口导入英文 EPUB，原件和入库副本的 SHA-256 一致。Command-F 在前后翻页前后均能打开原生查找。触控关闭查找以及向前、向后翻页后均核对原页进度，完整用例退出码为 0。

另外在临时用例中加入 XCTest 注入 Escape 的断言，实测 iPadOS 18.1 普通键盘模式下排版按钮仍可见，未确认 Escape 已收起阅读工具。该断言未进入通过用例。此前的全键盘控制焦点证据来自 iPadOS 26.4 虚拟硬件键盘，当前候选的 18.1 外接键盘 Escape 与焦点恢复仍待单独实测。[既有焦点专项](#ipad-reading-tools-full-keyboard-escape)

通过项复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --hardware-keyboard-only`。两轮临时构建、样书、结果包和隔离模拟器均已清理。

**Escape 诊断复跑。** 使用 `SEAREADER_PROBE_READER_ESCAPE=1 python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --hardware-keyboard-only` 可单独复现。当前实现的 Release 可执行文件 `3af38716bbac06e6f446a52651d074e3ecd904164a7f5071967d1bd61de1fee1` 仍在 XCTest 注入 Escape 后报告工具栏未关闭，诊断按实退出 1。试验去除 UIKit 按钮外层的 SwiftUI 快捷键，以及在 Escape 可用性变化时刷新第一响应者，均未使探针通过，已撤回这两处产品改动。已清理各轮临时构建、样书、测试报告及隔离模拟器。普通查找回归与 Escape 诊断可独立执行，虚拟键盘注入和实体键盘的结果仍需分别核对。

**iPadOS 26.4 同一注入方式的对照。** iPad Pro 11 英寸 M4 隔离模拟器使用 Release `47a891d2b5287aea50be51d8c08d2d37dd05e5c63269132c9b883f29363dd7ca`，入库的英文 EPUB 原件 SHA-256 匹配。用上面的同一探针只替换运行时为 `com.apple.CoreSimulator.SimRuntime.iOS-26-4`，XCTest 注入 Escape 后排版按钮仍存在，复现同一断言失败，退出码为 1。因此该失败也出现在 26.4 的普通 XCTest 路径。此前 26.4 开启全键盘控制并用虚拟硬件键盘的实测通过。当前结果需要按键盘输入路径及焦点状态复验。临时样书、构建、报告和隔离模拟器已清理。

### iOS 18.1 系统文件图片 OCR（2026-12-14）

从 SeaReader「设置 → 图片文字识别」打开系统「文件」，依次选择有字 PNG、空白 PNG 和损坏 PNG。iPhone 16 Pro 首轮通过。修订后，iPhone SE（第三代）和 iPad Pro 11 英寸（M4）也各通过三项。测试从系统剪贴板核对原文 `SILVER LIGHTHOUSE`，并分别核对空白和损坏提示。iPad 初次复跑点击文件缩略图上缘后，选择器仍打开。改用系统文件单元格点击，并确认选择器关闭后再核对 OCR 结果。剪贴板验证独立于 XCTest 暴露的编辑器值。

使用 `python3 -B native/tests/verify_apple_ocr_files.py --device ipad` 或替换为对应 iPhone 机型复跑。该项覆盖设置入口和系统文件选择。阅读器中的 OCR 面板关闭操作见下方。

**关闭阅读器 OCR 后保留页码。** iPad Pro 11 英寸（M4）的 iPadOS 18.1 隔离模拟器从原生书库打开两页 PDF，使用阅读进度跳到第 2 页，再从阅读工具打开 OCR。关闭 OCR 面板后再次读到「第 2／2 页」对应的无障碍值。用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --pdf-selection-note-only` 复跑。

**系统文件选择器取消。** 后续在 iPhone SE 和 iPad 添加取消步骤时，复跑在首次选择有效 PNG 后仍停留在文件选择器，未执行到取消断言。已保留此前通过的文件 OCR 验收入口。取消操作改用下列专项独立验证。

**iPhone 和 iPad 取消后保留已识别文字。** iOS 18.1 的 iPhone SE（第三代）和 iPadOS 18.1 的 iPad Pro 11 英寸（M4）均从原生「照片」选择大尺寸 JPEG，识别完成后打开「文件」选择器并取消。回到 OCR 页面后首次点按复制，独立读取系统剪贴板仍为 `SILVER LIGHTHOUSE`。应用数据容器中没有与原图字节完全相同的副本。用 `python3 -B native/tests/verify_apple_ocr_files.py --device ipad --photos-only` 或将机型替换为 `iphone-se` 复跑，两轮退出码均为 0。

**iPhone 关闭阅读器 OCR 后保留页码。** iPhone 16 Pro 的 iOS 18.1 隔离模拟器以 Release 运行同一两页 PDF，从阅读进度跳到第 2 页，打开再关闭原生 OCR 面板后，进度仍为第 2／2 页。完整专项同时通过 PDF 选区笔记、冷启动打开无高亮笔记、缩放 133% 时打开薄荷绿笔记，以及缩放 300% 时从裁切正文打开笔记。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --pdf-selection-note-only`，退出码为 0。隔离模拟器、样书和构建已清理。

**Android 平板 PDF 的 OCR 查找更新。** Android 14 Pixel Tablet 的隔离模拟器安装 Release APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。从 PDF 第 2 页取消清除或原样保存，旧命中仍能打开。确认清除或替换后，更新旧命中并保留原查询，从新命中返回原位有效。第 3 页的 OCR、第 1 页的 PDF 原生文字及入库原件字节均保留。两次首轮在关闭确认框后立即读取仍在切换的无障碍窗口，未能取得编辑框。验收改为等编辑框可见，不依赖空框的占位提示。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --ocr-find-invalidation-only --apk <当前 APK>`，退出码为 0，报告包含 OCR 专项完成标记。

**最低支持版本的 PDF OCR 查找。** Android 8.0（API 26）Pixel 2 的隔离模拟器使用同一 Release APK，执行 `--device api26 --ocr-find-invalidation-only`。取消清除、原样保存、确认清除、改写、重新查找和返回原位均通过。第 3 页 OCR、第 1 页原生文字及 PDF 原件字节通过核对。专项报告包含完成标记，仪器结果码为 −1，脚本退出码为 0。

**Android 14 平板在 200% 系统字号下的分屏。** Pixel Tablet 隔离模拟器安装 Release APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`。繁体 Big5 TXT、日文竖排 EPUB 与阿拉伯文 RTL TXT／EPUB 均通过 **4／4**。与系统「设置」实际并排后，四次窗口均由 2560 缩至 1270 像素，再通过拖动系统分隔线恢复 2560 像素。缩窄后从界面树核对第二章的原句和目录，复原则再次核对正文。日文另验证全宽恢复前后的可见段落交集和原书第 23 页。本轮验证系统无障碍树能回读正文，TalkBack 语音仍需单独验收。用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --system-split-only --split-large-text --apk <当前 APK>` 复跑，退出码为 0。

### SYS-01 Android 15 分屏后恢复 TalkBack 日文正文焦点

Android 15 Pixel Tablet 的隔离模拟器持续启用 TalkBack 和触摸探索，以独立仪器读取系统焦点。从原生阅读器单页模式聚焦日文竖排 EPUB 的「日本語の読み始め。」。旧 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1` 和系统「设置」真实并排后，阅读器仍为活动窗口，宽度为 1270 像素，但焦点落到「返回」。修订版在失去窗口焦点时保存之前聚焦的正文锚点，仅在书目及原文视口仍匹配时交给原有恢复流程。

修订 Release 复跑通过。进入系统分屏及退出恢复全宽后，均自动回到同一句日文正文，测试未再次对正文请求焦点。仪器结果码为 −1，脚本退出码为 0。用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-split-focus-only` 复跑。本轮实测系统焦点，未录制 TalkBack 音频。临时构建、签名、样书和模拟器已清理。

### 含 TalkBack 分屏修订的 Android 发布候选（2026-12-14）

从 `942a06fc` 构建 [APK](release/android/03b59409158c-e29df86b5368/SeaReader-Android-unsigned.apk) 与 [AAB](release/android/03b59409158c-e29df86b5368/SeaReader-Android-unsigned.aab)。Release lint、系统分享入口、APK ZIP 对齐及 APK／AAB 各四个原生库的 16 KB ELF 对齐均通过。两个归档已独立按 `SHA256SUMS` 复核。

同一本地候选 APK 的测试签名副本在 Android 15 Pixel Tablet 以 200% 系统字号与系统「设置」实际分屏。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB **4／4**，四次窗口宽度均为 2560 → 1270 → 2560 px。缩窄时从原生界面核对第二章和正文，恢复后再次核对原文。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --system-split-only --split-large-text --apk <当前 APK>`。

同一候选 APK 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 分别完成十二份样书的冷启动续读，两端各 **12／12**。样书经系统文件入口逐本导入，测试删除系统导入副本、强制停止应用，再从书库打开并核对末页与末句。日文竖排 EPUB 分别恢复到第 14／14、10／10 页，繁体 Big5 TXT 恢复到第 15／15、13–14／14 页，阿拉伯文 TXT／EPUB 也均恢复正确原文及末页。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --cold-only --apk <当前 APK>`，退出码为 0。临时构建、样书、测试签名和隔离模拟器已清理。

**新版 AAB 的 16 KB 分包升级。** Android 15 Pixel 6 隔离模拟器实测运行时页大小为 16,384 字节。先安装上一候选 APK `53280e8089e9fdf798d9defcd754dd10d199081e9b2df662dbddf883ea9d04a1`，再用同一临时证书覆盖安装新版 AAB `e29df86b536803b94e925646cd1d433ce8459b8ebd0a9bd3c0e936a217b746e4` 生成的三个设备分包。签名、16 KB ZIP 对齐及实际安装分包哈希通过。繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 分别恢复第 15／15、14／14、18／18 页和正确末句，三个旧书签都回到第 1 页。标注恢复与原测试设备会话也通过专项断言。

复跑沿用 Bundletool 1.17.2 和 `--device phone16k --cold-only --verify-upgrade-session --verify-upgrade-annotations --verify-upgrade-bookmarks --upgrade-from <上一候选 APK> --bundle <当前 AAB> --bundletool <可执行文件>`。首次临时 SDK 的命令行工具通过符号链接定位到宿主 SDK，AVD 管理器未看到临时安装的镜像。将命令行工具复制到同一临时 SDK 后复跑退出码为 0。临时镜像、SDK 工具副本、构建、签名和模拟器已清理。

**默认 WorkOS 内测环境的测试身份核对。** 默认内测的能力接口返回 WorkOS 可用、注册开启、旧验证码关闭。一次原生启动请求的 AuthKit 重定向使用与本地配置相同的 WorkOS 应用、S256 和内测 HTTPS 回调。提交正确设备验证器、浏览器尚未授权时，返回 `202 pending` 且没有会话 Cookie。用本地对应的 WorkOS API 凭据只读查询该环境的 AuthKit 用户列表，HTTP 200、零条用户且无下一页。内测 Worker 仍要求已验证邮箱位于白名单内，目前缺少可用于默认入口真实授权和同步的测试身份。本次没有修改 WorkOS 或 Worker 配置。

`scripts/with-scratch.sh node website/workflow.mjs check` 以 0 退出。四条迁移、认证与同步自动测试、HTTP 冒烟及 Worker 打包 dry-run 均通过。临时数据库及构建已清理。

**iOS WorkOS 兑换暂时失败后保留原授权。** 原生账户模型在兑换暂遇网络错误、429 或 5xx 时保留同一浏览器地址和授权，显示重试状态，每五秒再尝试兑换。恢复为待授权后回到正常轮询，过期仍由原期限及 HTTP 410 判定。简中、英语和日语均有状态文案。

iPhone 16 Pro 的 iOS 18.1 隔离模拟器运行 Release `MobileCloudSyncTests`，**10／10**。本次新增用例用隔离传输返回 503、待授权及成功三种响应，核对浏览器仅打开一次、等待时无设备凭据，完成后相同授权写入 Keychain。自动测试使用模拟服务，默认线上真实会话另待专用身份验证。构建、模拟器和临时测试数据已清理。

**iOS 首次打不开系统浏览器时保留 WorkOS 授权。** 原生账户页继续提供「重新打开登录网页」和「取消登录」，沿用原授权地址。首次打开失败时不发送兑换请求，打开成功后才恢复轮询，仍遵守原授权期限。iPhone 16 Pro iOS 18.1 隔离模拟器的 Release `MobileCloudSyncTests` **11／11**。新增用例从模拟的系统浏览器首次打开失败开始，核对重开使用同一地址、等待时没有兑换请求，以及成功后写入设备凭据。该故障专项使用注入的浏览器结果与测试传输。临时构建和模拟器已清理。

### Apple 当前 WorkOS 浏览器回归与未签名候选

从 `caf0f302` 构建 Release。iPhone 16 Pro 和 iPad Pro 11 英寸（M4）的 iOS／iPadOS 18.1 独立模拟器安装同一测试签名可执行文件，SHA-256 为 `a6e71fb03873267d4c6f832cd8a70670d902b5f6de8d1f94b6de19578ebede8b`。两端由原生「账户与云同步」打开真实默认内测 AuthKit 页面，返回应用重新打开页面，再取消并核对注册登录入口恢复，**2／2**。这轮未提交账号凭据。用 `python3 -B native/tests/verify_apple_multilingual.py --device both --cloud-browser-only` 复跑，退出码为 0。

同一生产源码发布 0.1.0（1）未签名 [应用 ZIP](release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip) 和 [IPA](release/ios/SeaReader-unsigned.ipa)，SHA-256 分别为 `1c69b6514409aed8656183f300cc8e656a20099a385254904d1bd1932d7aa33c` 和 `b7f89cc19ee9e73862444c07bc87fa035fcfd2a09df0490193c22643e083eb3a`。两份归档的 20 个应用文件逐字节一致。主程序及分享扩展的 App Group、最低 iOS 18.0、10 类文档及三个界面语言已核对。临时模拟器与构建已清理。正式签名和实际设备安装仍待验收。

### 当前 Apple WorkOS 修订版的多语言阅读回归

iPhone 16 Pro 的 iOS 18.1 隔离模拟器使用 Release 可执行文件 `9d8b392691fce1bb7e6f1da9736168f96b4ef13411859fc28bba2e196e534687`，与 `caf0f302` 候选使用同一生产源码。十二份 TXT／EPUB 的入库哈希、第二章跳转、末页末句和冷启动续读 **12／12**。繁体 Big5 TXT 恢复第 16／16 页，日文竖排 EPUB 恢复第 14／14 页及原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 20／20、16／16 页。标准及最大辅助字号下三套书库外观通过，TXT 薄荷色和 EPUB 下划线均通过选区、保存、重开、删除与再次重开。

iPad Pro 11 英寸（M4）的 iPadOS 18.1 隔离模拟器运行同一 Release，在双页模式下通过十二份入库哈希、第二章跳转及末页冷启动续读，**12／12**。繁体 Big5 TXT 恢复第 9–10／10 页，日文竖排 EPUB 恢复第 7–8／8 页与原书页标 23，阿拉伯文 RTL TXT／EPUB 分别恢复第 9–10／10、7–8／8 页。三套书库外观在两种字号下均通过，日语界面的两项标注也通过完整往返。iPhone 与 iPad 共 **24／24**。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1`，整轮退出码为 0。两台隔离模拟器、临时样书、构建及报告已清理。

**当前 iPad 候选在最大辅助字号下的真实系统分屏。** iPad Pro 11 英寸（M4）的 iPadOS 18.1 隔离模拟器运行当前 WorkOS 修订源码的 Release `355256ad5d5fe191be758b9be48e9d7eccd0ff6cc61849f82ac795210fd3013f`。繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 和 EPUB 的入库文件哈希均匹配。与 Safari 实际并排及恢复全宽的窗口宽度均为 834 → 504 → 834 pt，四本缩窄及恢复后均保持第二章原文位置并恢复对应的停靠目录，**4／4**。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --system-split-only --maximum-text-size`，退出码为 0。临时样书、构建、报告及模拟器已清理。

**当前 iPadOS 18.1 模拟器的硬件键盘路径。** iPad Pro 11 英寸（M4）隔离模拟器运行当前源码的 Release `32c8f18844bad8a43dea7efa3e5bdf566231af9f749c25f912dd518d2b3e37db`，核对英文 EPUB 入库字节后打开原书第 12 页。通过 macOS Simulator 窗口发送普通硬件键盘按键。Escape 把「Reading Tools」从 Expanded 改为 Collapsed，排版操作消失，阅读进度仍为第 1–2／8 页。Page Down 到达第 3–4／8 页，Page Up 回到第 1–2／8 页与原书第 12 页。同一交互的 XCTest 直接注入此前仍未触发 Escape。此次使用 Simulator 的键盘转发，未测试 18.1 全键盘控制下的焦点回退或实体键盘。临时样书、构建和模拟器已清理。

**当前 iPadOS 18.1 全键盘控制下的阅读工具焦点。** iPad Pro 11 英寸（M4）隔离模拟器运行 Release `c633eb03d616cde7a9403e9c5997afba6c00b1cc406284ef2a0553d8e076e274`。通过模拟器系统设置启用「全键盘控制」，从书库打开已核对入库字节的英文 EPUB。展开阅读工具后用右方向键聚焦顶部工具按钮，再用下方向键把可见焦点框移到「More」。通过 Simulator 键盘转发按 Escape 后，工具栏收起，焦点框回到顶部工具按钮。随后按空格重新展开，读窗仍保持第 1–2／8 页、原书第 12 页和开篇正文。模拟器与临时产物已清理，实体键盘仍待验收。

**iOS 云书架显示原书的来源账号限制。** 设备上已由另一账号下载相同哈希的原书时，原生云书架显示来源账号提示，隐藏无法执行的上传和下载按钮。提示提供简中、英语和日语。iPad Pro 11 英寸（M4）的 iPadOS 18.1 隔离模拟器通过 Release `MobileCloudSyncTests` **12／12**。新增用例用隔离测试传输下载账号 A 的原书，切到也拥有相同哈希原书的账号 B，核对来源保护、零新增下载请求及本机文件字节不变。同一套件覆盖阅读进度和书签的账号隔离。本轮测试状态模型和原书下载，未使用真实线上账号。临时构建和模拟器已清理。

**Android 原书传输列表的账号归属提示。** 云端出现与另一账号在此设备下载的原书相同的书目时，原生传输列表按书名显示来源限制，并禁用该行。可传输的其他原书仍列出正常操作。简中、英语和日语均有提示。Android 15 Pixel 6 隔离模拟器的 Release `--cloud-account-switch-only` 通过，实际从账户页同步并打开原书列表，核对受限提示与并存的可上传项，确认没有发出受限原书请求。同轮通过 A → B → A 书签和阅读数据隔离、固定版 EPUB 阅读锚点及书签冲突。测试使用隔离传输，临时构建、签名和模拟器已清理。

**Android 原书传输在 200% 系统字号下。** Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器复跑当前 Release 的 `--device both --cloud-account-switch-only`，退出码为 0。原书列表启动时核对 Activity 实际字体倍率为 2.0。两端的系统无障碍树均可读回受限书目的完整提示，受限行不会触发操作。实际点选另一条可上传书目，两端均进入显示完整书名的确认框。取消后测试服务收到零条额外原书请求。测试结束恢复原字号，临时模拟器、构建和签名已清理。

**包含原书账号归属提示的两端 Release 候选。** 从 `18ee9198` 构建上方真机交接表中的新版 Apple IPA／应用 ZIP 和 Android APK／AAB，四份归档的 SHA-256 已独立核对。Apple 包的 20 个应用文件在双归档逐一匹配，主程序与分享扩展的 App Group、10 类文档和三种界面语言通过。Android Release lint、系统分享入口、APK ZIP 对齐及 APK／AAB 各四个原生库的 16 KB ELF 对齐通过。新版 APK 的测试签名副本在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 通过 `--device both --cloud-account-switch-only`，含 200% 字号的原书限制、允许项确认和取消、账号切换后的阅读数据隔离。临时构建、签名及模拟器已清理。

**当前 Android 原书传输修订在最低支持版本上的回归。** Android 8.0（API 26）Pixel 2 隔离模拟器实装候选 APK `1c667ede075cd34ec271d64b214983b799179b18e239026129451864817b5b8c` 的测试签名副本。在 200% 系统字号下核对原书账号限制提示和不可点击的受限行。另一项可上传书目打开完整书名的确认框，取消后无额外原书请求。同轮通过 A → B → A 的阅读位置及书签隔离、固定版 EPUB 的同页视口保留，以及书签冲突处理。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device api26 --cloud-account-switch-only --apk <当前 APK>`，仪器结果码为 −1，脚本退出码为 0。

<a id="android-original-account-aab-16kb"></a>

**原书账号归属候选的 16 KB 分包升级。** Android 15 Pixel 6 隔离模拟器确认运行时页大小为 16,384 字节。从前一候选 APK `03b59409158c761509cfd6d47c039601f42a61d87d22eec218e685ec0a031df8` 升级至当前 AAB `863a9f4ee34c59c97f49cad5e1462a4e84e6665977b5287cd4461a8f7c358fba`。使用同一临时证书，核对三个分包的签名、16 KB ZIP 对齐和实际安装哈希。繁体 Big5 TXT、日文竖排 EPUB 和阿拉伯文 RTL TXT 保持第 15／15、14／14、18／18 页及原末句，三条旧书签各跳到第 1 页，标注和测试设备会话也通过恢复断言。

本轮用本机缓存的 Bundletool 1.17.2 和对应运行依赖复跑 `--device phone16k --cold-only --verify-upgrade-session --verify-upgrade-annotations --verify-upgrade-bookmarks --upgrade-from <上一 APK> --bundle <当前 AAB> --bundletool <可执行文件>`，退出码为 0。直接下载工具超时，首次本地启动缺少运行依赖，补齐后通过。临时镜像、工具包装、签名、分包、构建及模拟器均已清理。

<a id="ipad-original-account-upgrade"></a>

**含原书账号归属提示的 iPadOS 18.1 覆盖安装。** iPad Pro 11 英寸（M4）隔离模拟器先安装 `caf0f302` Release，将繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 通过系统文档打开路径导入，逐本核对原件哈希、保存末页和书签。覆盖安装当前 Release 后，实装可执行文件 SHA-256 为 `4e8bbb5baf920b07cf2bde6dcef9e96271d96607075da03762c43faa7b78c193`。入库原件、保存的原文锚点和三条书签记录逐项匹配。实测重开后三本分别恢复到第 9–10／10、7–8／8、9–10／10 页，日文仍为原书第 23 页，三本均读回末页原句。用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --replace-from-ref caf0f302` 复跑，退出码为 0。临时工程、构建、样书和模拟器已清理。

<a id="iphone-original-account-upgrade"></a>

**含原书账号归属提示的 iOS 26.4 覆盖安装。** iPhone 16 Pro 隔离模拟器先安装 `caf0f302` Release，逐本导入并核对繁体 Big5 TXT、日文竖排 EPUB、阿拉伯文 RTL TXT 的文件哈希。旧版保存三本的末页锚点和书签。覆盖安装当前 Release 后，实装可执行文件 SHA-256 为 `564450e2363be730d2797ee54b0f212fffc47859d34e77e5615f2e1c2c56a316`，原件、三个原文锚点和三条书签记录均保持一致。重开三本分别回到第 16／16、14／14、20／20 页并读到对应末句，日文仍显示原书第 23 页。用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4 --replace-from-ref caf0f302` 复跑，退出码为 0，临时工程、报告、样书和模拟器已清理。

**iOS 原书限制在传输层复核。** 云书架提示与下载入口共用账号归属状态。若下载入口仍收到另一账号的原书请求，直接显示账号关联说明，且不发送请求。原件 ID 与 SHA-256 不一致仍单独按原书校验错误处理。iPhone 16 Pro 的 iOS 18.1 隔离模拟器通过 Release `MobileCloudSyncTests` **12／12**，核对被阻止的下载状态、测试服务请求次数和原件字节。测试使用隔离传输，临时构建与模拟器已清理。

**iOS 原账号恢复缺失的原书。** iPad Pro 11 英寸（M4）的 iPadOS 18.1 隔离模拟器通过 Release `MobileCloudSyncTests` **12／12**。测试删除账号 A 下载的文件，保留设备书目、原文进度与书签。A 重新下载后，原件字节、书目 ID、UTF-16 位置及书签 UUID 均与恢复前一致。切换至也拥有相同哈希原书的账号 B 后，再次请求仍被本机拦截，服务端只收到来自 A 的首次下载与恢复请求。使用隔离测试传输，临时构建和模拟器已清理。

**iOS 原书恢复修订的交接包。** 从 `121dc826` 运行 `bash native/ios/build-ios.sh`，更新真机交接表中的未签名 IPA 和应用 ZIP。两个归档的 20 个应用文件逐一匹配，主应用与分享扩展的 App Group、设备声明及三种界面语言通过。独立读包复核 SHA-256、ZIP 完整性及简中、英语、日语的账号归属提示。原书恢复专项使用同一生产源码的 iPad 模拟器 Release。当前未连接实体设备，Apple 签名身份为 0，交接包尚待签名及真机验收。

**当前 Android 发布候选的真实 WorkOS 浏览器交接。** Android 15 Pixel 6 与 Pixel Tablet、Android 8.0 Pixel 2 三台隔离模拟器安装 APK `1c667ede075cd34ec271d64b214983b799179b18e239026129451864817b5b8c` 的测试签名副本。每台先暂时停用系统 URL 处理应用，核对原生账号页保留重试入口；恢复处理应用后，从原生界面两次打开真实默认内测 AuthKit 表单，返回应用并取消后登录注册入口再次可用。Android 15 使用 Chrome，Android 8.0 使用系统 WebView Shell，**3／3**。复跑以 `--cloud-browser-only --apk <当前 APK>` 分别指定 `--device phone`、`tablet35`、`api26`，退出码均为 0。本轮未提交账号凭据，临时签名、配置与模拟器已清理。

### Android 下载原书保留云端书名和作者（2026-12-14）

Android 15 Pixel 6 隔离模拟器上，旧 APK `1c667ede075c…` 下载已由其他设备更名的 EPUB 后，显示文件内的「Cloud reflow QA」和空作者。修订版首次下载保留云端题名「港の本 · 雲端修訂版」与作者「林海 · مها」，也能按 EPUB 自带的书名搜索。TXT 的韩文题名和作者同样通过。重开 SQLite 后两本均保持未读，原件字节一致，再次同步没有重复提交书目。移除本机 EPUB 文件再补回后，保留本机改名、作者、原文偏移、笔记、书签和账号归属。

修订版 Release APK SHA-256 为 `f487a28d35fc6a53cd1d04d95c948b8be28ac1d9e2fb9c84fd23ac4636fdfe9e`。使用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-account-switch-only` 和隔离测试服务，固定版 EPUB、SQLite v30 迁移、账号 A → B → A 与书签冲突界面同轮通过，退出码为 0。临时签名、构建、书库和模拟器均已清理。

### 云端进度冲突保留未看过的候选位置（2026-12-14）

另一设备提交较旧版本的进度时，服务端可新增候选位置而不改变当前进度的版本号。网页现在同时提交该书展示的候选数量。同步服务在计算结果和写入事务时均核对数量。若有新候选，拒绝旧选择并要求重新核对。旧版客户端仍可沿用原有请求格式。

隔离 Miniflare、D1 与 R2 下运行 `website/test/sync.test.mjs`，**9／9** 通过。新增用例核对保留云端、采用其他设备位置、同一操作重试、非法数量、重新选择，以及新增候选和确认请求并发时仍保留新位置。使用本地预览的锁定依赖，未部署到线上。移动端的选择界面和本地同步账本另行验证。

<a id="mobile-single-original-dec14"></a>
### 移动端单本原书传输与 WorkOS 登录实测（2026-12-14）

只传一本原书时，客户端先读取云端书目并复核所选版本。传输期间不发送其他书籍、书签和阅读进度，也不推进全库增量游标。首次下载可恢复这本书的进度和书签，补回缺失文件时保留本机尚未同步的修改。用户仍可单独点「立即同步」处理全库变更。

使用 `scripts/with-scratch.sh node website/workflow.mjs preview` 和本地 HTTPS 回调，数据库及原书存储均为临时实例。通过 WorkOS Staging 接口建一个独立的已验证测试账号。两端从原生账户页发起授权，在各自独立的 Chrome 会话完成同一授权请求的 AuthKit 表单，回调均为 303，原生会话兑换均为 200。两端均在应用重启后恢复钥匙串登录，退出接口均返回 200，再次重启均保持登出。测试结束后删除该账号并复查返回 404，临时预览、样书、模拟器与构建目录均已移除。此次未走新用户邮箱收件验证，也未在 Safari 内填写表单。

| 原生模拟器 | 实测结果 |
| --- | --- |
| iPhone 16 Pro，iOS 26.4 | 导入 `workos-native-harbor.txt`，创建书签、翻页并同步。上传提示显示书名和目标账号。先取消再确认，服务端仅收到一次原书 PUT，返回 200。 |
| iPad Pro 11 英寸 M4，iPadOS 18.1 | 从空书库登录，拉取书目、下载原书并打开阅读。一次原书 GET 返回 200。书名、字节和标记通过本机落盘核对。 |

两台设备的 Debug 模拟器可执行文件 SHA-256 均为 `c8725e172182b54583b866bd9fba68dafc646fd475c14ebf1ef62bcace6f3e3c`，样书 SHA-256 均为 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`。两端均为第 1 章，正文偏移 2262，唯一书签偏移 1946，备注为空。使用 [原生 WorkOS 测试](native/tests/verify_apple_workos.py) 的 publish 和 retrieve 两阶段。首次 iPadOS 26.4 测试卡在系统启动测试应用时，已中止并清理。改在 18.1 上复用同一构建执行 retrieve，并逐字段对照 iPhone 的结果。26.4 的 iPad 本轮未计通过。

Android 15 Pixel 6 模拟器使用隔离服务和原生账户页，Release APK SHA-256 为 `db16d9eaf3a52831c4c0bf70e5b3860cffe64700727023fc70de4c0f93b43b59`，临时签名包通过 16 KB ZIP 对齐核验。单本上传、首次下载和本地原件缺失后的修复分别产生一次 PUT、两次 GET。下载后恢复偏移 23 和书签 35，修复后保留本机偏移 46 及书签 35、58。期间其他待发操作的 ID 和增量游标不变，另一设备的修改未提前应用。显式同步后以原操作 ID 重试书签，收到另一设备的进度。云端书目已删除再恢复时，旧确认无法触发传输。测试入口为 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only`。该 APK 同时包含下轮阅读位置冲突修订。

<a id="android-progress-review-dec14"></a>
### Android 手机和平板的阅读位置冲突与旧队列（2026-12-14）

用 [单本传输验收](#mobile-single-original-dec14) 同一 APK 和命令在 Android 15 Pixel 6、Android 14 Pixel Tablet 两个独立模拟器顺序运行。两端均通过 6／6 组，均为 `INSTRUMENTATION_CODE: -1`，总退出码为 0。覆盖 TXT／EPUB 题名作者和原件恢复、固定版 EPUB 同页位置及跨页修改、SQLite v30 与账号 A → B → A 隔离、单本原书传输、阅读位置冲突、书签冲突界面。使用隔离的模拟同步服务。原书和书签走原生界面，进度冲突通过原生同步代码和落盘数据核验。

进度复核先后改变云端当前版本和候选列表，旧选择均未提交。选中第二项后本机偏移为 12，保留云端时明确传空候选 ID。升级前缺少候选数量的旧选择退出待发队列，旁边的书签按原操作 ID 送达。本机后来读到偏移 24 时，旧选择被阻止。同步位置后，服务端在确认请求到达时又新增一个候选，客户端保留三项备选及当前本机位置，重新选择后落到偏移 27。提交后新增候选的并发保护需要同步服务部署候选数量校验。本轮仅对本地服务验证了该校验。

<a id="apple-progress-review-dec14"></a>
### iPhone 与 iPad 共用的阅读位置复核和单本传输回归（2026-12-14）

在 iPad Pro 11 英寸 M4 模拟器、iPadOS 18.1、arm64 Release 上运行 [MobileCloudSyncTests](native/ios/Tests/MobileCloudSyncTests.swift)，**17／17** 通过，零失败，用时 81.754 秒。使用 `native/ios/check.sh`，指定 `-configuration Release ENABLE_TESTABILITY=YES -parallel-testing-enabled NO -only-testing:SeaReaderTests/MobileCloudSyncTests`。使用独立测试书库、钥匙串和模拟服务，结束后已移除临时设备与构建目录。真实授权和下载另见[两台设备 WorkOS 联调](#mobile-single-original-dec14)。

- 每本书把本机位置、云端位置和各设备的候选放在一起。选中第二个候选及保留云端两次提交分别核对候选数 2 和 1。本书被删除再恢复、进度版本更新、出现新候选时，旧确认失效。
- 在列表打开后翻页、加载文档时另一窗口翻页、服务端在提交时增加候选、断网后本机继续阅读并重启，均保留新位置供重新选择。升级时跳过不带候选数量的旧选择，同一队列的书签按之前的操作 ID 重试成功。
- 单本原书传输不清空待发队列、不推进全库游标，换账号或书目恢复后无法沿用旧上传确认。固定版 EPUB 同页视口、PDF／TXT／EPUB 定位、书签冲突、WorkOS 重开与临时错误重试、离线退出和账号隔离同轮通过。此次按模型与实际存储验收，新的冲突按钮读屏文案仍需 VoiceOver 实机复核。

同日 `scripts/with-scratch.sh node website/workflow.mjs check` 完整检查通过，包括临时 D1 四次迁移、网站与 Worker 测试、预览检查和部署预演。默认内测入口的 `/api/v1/auth/availability` 返回注册已开放、WorkOS 已启用、旧验证码入口已关闭。未发布新 Worker，未更改账号白名单。

### 移动端同步修订的设备候选核验（2026-12-14）

本节记录上一轮 `05b01617` 的构建。当时的 Android 回退候选 `db16d9eaf3a5-0d6f248cf806` 已于 12 月 16 日按保留规则清理。[候选包清单及完整哈希](#mobile-sync-packages-dec14)已更新到后续构建。

- `python3 -B native/android/check.py --package-release` 的 63 个任务成功。Release Lint、系统分享入口和 APK 对齐通过，APK 与 AAB 各 4 个原生库均满足 16 KB ELF 对齐。另用 `SHA256SUMS` 对两份发布文件复核。三语资源的 4 条新提示参数一致。
- `bash native/ios/build-ios.sh` 核对主应用和分享扩展的 App Group、arm64、最低 iOS 18.0、10 种文档和三种语言。IPA 与应用 ZIP 的 20 个文件逐一匹配。解包读取两个归档中的英语及日语资源，13 个新增键均有译文，书名、设备名和位置参数与源文一致。
- 两个发布入口均已回收临时目录。独立清理检查发现前一轮分屏、多语言冷启动与 16 KB 升级基线 `03b59409158c-e29df86b5368` 已移出正常回退范围，本文仍直接引用该 APK 与 AAB。重新校验后在本地以 `.keep` 保留，解除引用时由发布维护者移除标记。清理后复查无可回收的遗留运行目录和旧候选。

<a id="apple-review-confirmation-dec14"></a>
### Apple 设备原生阅读位置复核与取消（2026-12-14）

从账户页进入时，云端位置和每个设备的进度现在各占一行。确认框给出书名、位置来源、具体偏移和其他候选将被清除的提示。取消返回原列表，旧选择失效时弹出提示，避免仅在列表顶部更新状态。[iPhone SE 辅助字号实测](native/ios/验收/2026-12-14/iphone-se-ios18-progress-confirmation.png)

用 `python3 -B native/tests/verify_apple_workos.py --progress-review` 的本机隔离服务和 Debug 模拟器测试配置，执行 [XCUITest](native/ios/UITests/MobileCloudAccountTests.swift) 并核对[请求与落盘记录](native/tests/apple_cloud_review.py)。两台设备均为系统 18.1，实装程序 SHA-256 均为 `e6d82810ae722fbdc5dcfbd5e7cff4e23347bbadc7e0f6e2d62f0bced4d70175`。使用独立的测试钥匙串与本机模拟身份，没有发起 WorkOS 授权。

- iPhone SE 第三代使用辅助字号，iPad Pro 11 英寸 M4 使用默认字号。从「设置」打开账户，两个同名设备的选项分别读出 340 和 230。点第二个位置再取消，冷启动后不点同步即可找回列表。候选按钮可点区域至少 44 pt 高。
- 首次确认时由服务插入偏移 450 的第三个候选并拒绝旧确认。两端都有明确提示并显示新候选。iPhone 重新选 230，iPad 保留云端的 75。每端仅收到两次提交，候选数依次为 2 和 3，操作 ID 不同，保留云端时发送空候选值。本机 TXT 正文偏移与同步账本一致，无遗留冲突或待发操作。
- 首轮 iPhone 界面步骤成功，核验脚本仍读取 XCTest 重装前的旧容器。改为测试后重新查询应用数据路径，复用同一构建在两个新模拟器复跑，均通过。临时设备和测试文件已清理。验证了读屏标签和控件值，未验证真人使用 VoiceOver 的听觉体验。

<a id="android-local-reading-goals-dec14"></a>
### LIB-03d Android 阅读目标按本地日期统计（2026-12-14）

对照 [Windows](native/SeaReader.Native/LibraryStore.ReadingGoals.cs) 与 [macOS](native/macos/Sources/LibraryStore.swift) 的阅读目标。首页和明细统一使用当前时区的日期。明细列出含今天在内的七个自然日，缺记录显示 0。今天用当前目标，历史使用各日记录的目标，未来日期不计入达标和本年度完成数。昨天达标而今天仍在读时保留连续天数，隔一个未达标的完整自然日后归零。当前和最长连续达标天数均有中、英、日界面。

Android 15 Pixel 6、Android 14 Pixel Tablet 隔离模拟器实装同一 Release APK 的临时签名副本，未签名 APK SHA-256 为 `d2441c81dabdc3e791ec2c06fe4506803c6e72b0acf42a2e95beb5d5fba62bfd`。两个原生用例组的退出标记均为 `INSTRUMENTATION_CODE: -1`。可用 `python3 -B native/tests/verify_android_multilingual.py --device both --reading-goals-only` 复验。该次构建还含同轮 Android 进度复核改动。

- 覆盖稀疏日期、今日与历史目标不同、近期和历史最佳连续天数、年界、未来记录、阅读数据交换、上架 24 小时边界、纽约夏令时的 23 和 25 小时日期。
- 在测试进程内从 GMT−12 切到 GMT+12，直接触发应用时区接收器。首页从 7 秒／10 分钟刷新为 2／10 分钟，目标页当前连续达标从 1 天变为 0 天。未保存的输入 35 保留，关闭后已保存目标仍为 10。没有调整设备系统时钟，此项未验证真实系统广播的投递时间。

<a id="android-review-ui-dec14"></a>
### Android 原生进度冲突入口、同名设备与断网恢复（2026-12-14）

在[阅读目标回归](#android-local-reading-goals-dec14)的相同 Release APK 和两个模拟器上，接续执行 `--cloud-account-switch-only` 对应的原生仪器测试。Android 15 Pixel 6 和 Android 14 Pixel Tablet 各通过 **6／6** 组。覆盖 TXT 和 EPUB 题名及原件修复、固定版 EPUB 位置、SQLite v30 与账号切换、单本传输、阅读进度和书签冲突。两个模式的四次原生仪器测试退出标记均为 `-1`，总退出码为 0。使用隔离的模拟服务，临时签名、书库、模拟器及编译目录已回收。

- 重开账户面板从本机同步记录恢复进度冲突，查看候选到确认之前请求数不变。另一账号看不到这些候选，尝试提交原账号的选择也未触发网络请求。
- 两个设备都叫「Other phone」。实际点选带 12.5% 的第二行，将本地偏移更新为 12，再次出现冲突时点「保留云端」，偏移仍为 12。原生弹窗包含本机位置、云端位置、设备候选和清除范围。
- 断网前的选择保存在本机。翻页到偏移 33 后重连，旧请求没有重放，偏移保持 33。重新确认后再次断网，没有翻页的情况下按原操作 ID 重试成功，偏移为 30。基本场景另见[并发与旧队列](#android-progress-review-dec14)。

<a id="apple-offline-review-dec14"></a>
### iOS 与 iPadOS 断网后重试阅读位置（2026-12-14）

离线队列保存此次确认所见的书目、本机位置、云端版本和候选列表。重新连接时先拉取更新。账号、恢复版本、本机位置或候选变化时停止发送旧选择，保留同一队列的书签。缺少复核信息的旧版选择也需要重新确认。

iPad Pro 11 英寸 M4 模拟器（iPadOS 18.1）用 `native/ios/check.sh` 运行 arm64 Release，开启 `ENABLE_TESTABILITY=YES`。使用本机模拟服务、独立钥匙串和临时书库。[同步回归](native/ios/Tests/MobileCloudSyncTests.swift) 18／18 通过，同轮含阅读目标、跨午夜统计和交换共 24／24 通过。

- 选择保留云端后在送达前断网。另一设备新增偏移 12 的候选，重启后云端没有收到旧选择，本机展示两个候选。
- 再选偏移 12，送达前再次断网。期间未翻页、候选未变，重试仅送达一次，操作 ID 与本机保存的一致，云端偏移变为 12，冲突清空。
- 客户端预检能覆盖发送前已发生的变化。请求在途时新增候选仍需服务端校验候选数量，见 [Apple 并发用例](#apple-progress-review-dec14)。本次未更新线上 Worker。

<a id="android-progress-receipt-dec14"></a>
### Android 云端已保存位置但回执丢失（2026-12-14）

在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器上，Release APK（未签名 SHA-256 为 `7ba6ee5e4061363859e93f7ae98f472c22117e62fb8ed918e5af9b29d47857a5`）各通过 `--cloud-account-switch-only` 的 6／6 组原生仪器测试。与同期的更早阅读记录共用构建，模拟服务在写入新位置、清空候选之后中断响应。此处没有请求 WorkOS 或线上书库。

- 云端下一版本与所选位置、百分比一致，且书目恢复版本、本机位置和账号未变时，重开同步直接应用偏移 36 和 37.5%，不再发出旧选择。旧版账本点「保留云端」同样恢复。再次点同一个确认按钮仅应用一次，偏移为 42。
- 百分比不符、本机继续翻页、出现额外候选、云端版本又前进一次、书目删除后恢复，均不把旧选择当作确认成功，当前轮次保留本机位置。

<a id="android-goals-history-dec14"></a>
### Android 更早的阅读记录（2026-12-14）

[近七天](#android-local-reading-goals-dec14)下方新增「更早的阅读记录」。有更早的非零阅读时长时才显示入口。原生列表使用简中、英语和日语资源，按日期倒序加载历史记录。关闭列表回到原来的目标编辑页。

Android 15 Pixel 6 与 Android 14 Pixel Tablet 模拟器，在未签名 SHA-256 为 `7ba6ee5e4061363859e93f7ae98f472c22117e62fb8ed918e5af9b29d47857a5` 的 Release APK 测试签名副本上分别通过 `--reading-goals-only`。两次均返回 `INSTRUMENTATION_CODE: -1`。此次构建也含[同步回执恢复](#android-progress-receipt-dec14)。

- 从原生界面打开历史，7 天前的 15／15 分钟在 95 天前的 8 秒／15 分钟之前。七天明细内已有的日期不重复，零时长和未来日期不出现。
- 弹窗保持打开，模拟进程时区由 GMT−12 变为 GMT+12 并调用应用的时区接收器。原先位于七天明细首日的 2／12 分钟进入历史。关闭弹窗后目标输入框保留 35，取消编辑仍为 10。未改设备时间。

<a id="apple-local-reading-goals-dec14"></a>
### LIB-03d iOS 与 iPadOS 阅读目标和更早的记录（2026-12-14）

首页和原生详情以本地日期为准，含今天的七天里没有阅读记录的日期显示 0，历史日期不重算目标。当前连续天数、历史最佳和年度完成数排除未来日期。最近七天之外的记录可在同一表单内展开。[iPhone 实测画面](native/ios/验收/2026-12-14/iphone-ios18-goals-history.png) · [Android 历史记录](#android-goals-history-dec14)

- [五项阅读目标测试](native/ios/Tests/MobileGoalsTests.swift)、跨午夜记录和阅读数据交换合计 7／7，在 iPadOS 18.1 的 arm64 Release 上通过。覆盖稀疏记录、调整今日目标、昨日达标后今日尚未达标、漏读整天、闰日、跨年、上海与洛杉矶时区、夏令时切换的 23 和 25 小时自然日。简中、英语、日语的闰日日期、历史标题和 3／35 分钟显示逐一核对。
- iPhone 16 Pro 和 iPad Pro 11 英寸 M4 的 18.1 模拟器实装相同 Release 可执行文件，SHA-256 为 `7815441031ca0ab9050fd45cbb24f4d4393a16b77b7acbcff4f9a6f748d1fc1e`。通过[原生英文界面](native/ios/UITests/MobileGoalsUITests.swift)将每日目标从 20 调到 21 分钟，核对两个连续天数和七个日期，展开 2024 年 2 月 29 日的 3／35 分钟。冷启动仍为 21，调回 20 后核实存储中只有原来的闰日记录。
- 可用 `python3 -B native/tests/verify_apple_multilingual.py --device both --reading-goals-only` 复验。两个设备均输出 `APPLE_MULTILINGUAL_GOALS_PASS`，退出码为 0。测试模拟器与临时书库已删除。

<a id="apple-progress-receipt-dec14"></a>
### iOS 与 iPadOS 已提交的阅读位置丢失回执（2026-12-14）

[断网送达前重试](#apple-offline-review-dec14)之外，另在模拟服务写入位置、清空其他候选之后断开连接。只有账号、书目恢复版本、本机位置未变、云端版本恰好前进一次、位置与百分比均符合选择且没有其他候选时，才在第一次恢复同步时应用已保存的结果。核对不通过时保留本机位置。

- 选偏移 18 后服务端已处理，回执丢失。本机仍在 3。重启后首次同步即恢复 18，未再提交。另一次选择「保留云端」丢失回执后，用户再次点同一确认，云端只收到一条保留操作，客户端正确显示已完成。最后让云端又写入一次相同偏移 36，因版本再次变化，本机保持 18 并提示重新核对。
- iPad Pro 11 英寸 M4 模拟器（iPadOS 18.1），`native/ios/check.sh`、arm64 Release、`ENABLE_TESTABILITY=YES`、禁用并行。同步 **19／19**，连同[阅读目标、分日和交换](#apple-local-reading-goals-dec14)共 **26／26**，零失败，用时 90.200 秒。覆盖本机持久化和注入的网络故障，未在外网中断真实连接。

<a id="workos-mobile-preview-recheck-dec14"></a>
### 本地 HTTPS 预览复核 WorkOS 注册与登录（2026-12-14）

用 `scripts/with-scratch.sh node website/workflow.mjs preview` 加载本机配置，依次在临时 D1 应用 0001 至 0004。用随开发服务提供的本地证书校验 `https://localhost:8787`。账户页和认证能力查询返回 200，注册和 WorkOS 均已启用，旧邮件验证码入口已关闭。匿名查询个人信息返回 401。

- 分别用 iOS、Android、Windows、macOS 作为设备名发送原生协议请求。开始授权均为 200，打开同源授权入口均为 302，目标是 WorkOS AuthKit，使用 S256 和本地 `/auth/callback`。尚未授权时四次兑换都返回 202 等待状态，没有签发会话。首轮临时检查程序使用了错误长度的验证器，收到 400。按[协议](website/SYNC-API.md#账号与设备)改用 32 个随机字节后通过，无需修改客户端。
- 普通 HTTP 脚本直连托管页收到 403。用隔离的桌面 Chrome 打开新的授权请求，托管页返回 200，邮箱输入框、登录及注册入口均可见。未提交账号密码，未改动 WorkOS 应用或白名单。结束后端口已释放，临时数据库及浏览器配置已删除。
- 这是四组协议检查和一次浏览器表单验证。实际授权与下载另见[四端原生线上记录](#workos-public-all-four-native)和[iPhone 与 iPad 本地联调](#mobile-single-original-dec14)。

<a id="android-default-library-lifetime-dec14"></a>
### Android 多次打开同步面板时保留默认书库连接（2026-12-14）

首次在 Pixel 6 完成[云端回执丢失测试](#android-progress-receipt-dec14)时，系统日志提示两次默认 `library.db` 连接泄漏。原来每次创建主界面都会创建新的 SQLiteOpenHelper，界面关闭后仍可能有同步或导入任务。现在由应用进程复用一个只持有应用上下文的默认书库。独立的测试书库继续在用完后关闭。

使用未签名 APK 的 SHA-256 为 `3c94594a8ef7b5af26bdb393d5ec415927947e953cd6970b6888a14bb8abd935` 的 Release 构建，验证临时签名前后应用内容一致。在单本上传、下载、补回原件三次启动宿主界面时，逐次核对默认书库实例相同，并且不同于独立测试书库。

- Android 14 Pixel Tablet 通过阅读目标、历史记录及 6／6 组同步仪器测试。两个进程内测试结束时，系统日志中没有默认书库连接泄漏警告。
- Android 15 Pixel 6 首轮增量安装后，未能在时限内获取首页今日时长和「传输原书」两个控件，首轮组合任务退出 1。新建相同型号模拟器，复用相同签名的 APK 和测试程序，采用完整流式安装，并沿用 API 35 测试镜像的蓝牙干扰隔离。阅读目标和 6／6 组同步均通过，默认书库连接泄漏警告为零。两项环境条件同时变化，未单独确定首轮超时原因。

<a id="mobile-receipts-packages-dec14"></a>
### 阅读目标和进度回执修订后的本地候选（2026-12-14）

当时 Apple 应用源码对应 `edffc3ab`，Android 对应 `46d8dd22`。历史归档记录如下，[本地候选清单](#mobile-sync-packages-dec14)随新构建更新。

| 用途 | 12 月 14 日发布路径（Apple 同名文件已替换） | 当时的 SHA-256 |
| --- | --- | --- |
| Apple 设备 IPA | `release/ios/SeaReader-unsigned.ipa` | `57a55f64870c53f9ce5822095627cf19b915f5533b6996e8fd5ea2f31bce49ac` |
| Apple 应用 ZIP | `release/ios/SeaReader-iOS-0.1.0-unsigned.app.zip` | `c48d4c6e473911e6c3b73c78ce2d8ef5c7905b812611ab39c5887d26dff75ffc` |
| Android 直接安装候选 | `release/android/3c94594a8ef7-99fab4c33572/SeaReader-Android-unsigned.apk` | `3c94594a8ef7b5af26bdb393d5ec415927947e953cd6970b6888a14bb8abd935` |
| Android 分发候选 | `release/android/3c94594a8ef7-99fab4c33572/SeaReader-Android-unsigned.aab` | `99fab4c3357205f4e3e1d10836f9c56ee6ca53ce215c6323716aed2cbe05d33e` |

版本均为 0.1.0（1），本地未签名。GitHub 保存源代码、复跑命令和验收记录。

- Apple 通过 `bash native/ios/build-ios.sh`，核对主程序和系统分享扩展的 App Group、arm64、最低 iOS 18.0、十种文档类型和三种语言。IPA 与应用 ZIP 的 20 个文件逐一匹配。另检查两个归档内主程序的中、英、日阅读目标文案及归档完整性。两个设备主程序均未包含模拟器专用的账户测试开关。
- Android 在同一临时项目中通过 `native/android/check.py` 运行 Release 仪器测试构建、APK 对齐、AAB 和 Release lint，共 89 个 Gradle 任务成功。Lint 报告有 142 条警告，未报错误。经[手机和平板测试](#android-default-library-lifetime-dec14)后用原发布入口核对分享声明、压缩包完整性和 APK／AAB 各四个原生库的 16 KB ELF 对齐。两份发布文件通过 `SHA256SUMS` 复核。此次实际安装使用 APK 的测试签名副本，未重新安装 AAB 分包。
- 发布后先预览再执行 `python3 -B scripts/with-scratch.py --cleanup --apply`，仅删除不再作为回退版且无引用路径的旧候选 `1c667ede075c-863a9f4ee34c`，约 202 MiB。保留当前版、上个回退版和八份带 `.keep` 的验收基线。再次预览没有可回收的旧候选或运行目录。

<a id="android-account-launcher-dec14"></a>
### Android 15 模拟器账户与目标测试的系统窗口干扰（2026-12-14）

[默认书库修复](#android-default-library-lifetime-dec14)首次复跑通过后，另建 Pixel 6 模拟器再次复现两个控件查找超时。系统显示 SeaReader 主界面已启动，实际获得焦点的是 `Application Not Responding: com.android.systemui`。[系统弹窗截图](native/android/验收/2026-12-14/android15-phone-system-ui-timeout.png)

- 两个短界面用例在 API 35 上采用完整流式安装，沿用其他原生界面用例的模拟器蓝牙隔离。启动应用前检查桌面焦点。如有系统界面无响应弹窗，仅在窗口明确属于 `com.android.systemui` 时点「等待」。不会处理 SeaReader 自身无响应或其他应用的对话框。
- 首次执行预检成功点了「等待」，随后读取界面树时弹窗已消失，脚本因为仍在等待此按钮而超时。修订后每次取得界面树便重新核对当前窗口。模拟正常桌面、系统超时、弹窗自行消失、SeaReader 超时、其他进程超时五种情况均符合预期。
- 最后从[本地候选清单](#mobile-sync-packages-dec14)读取 APK `3c94594a8ef7…`，在新 Pixel 6 上实际运行完整流式安装和桌面就绪检查。这次没有弹窗。阅读目标与历史记录通过，账户与同步 **6／6**，两次原生仪器结果均为 `-1`，默认书库连接泄漏警告为 0，进程退出 0。只保留上方一张系统干扰截图，临时签名、测试包和模拟器已回收。

### Android 已订阅目录离线重开和下载换版（2026-12-14）

Android 15 Pixel 6、Android 14 Pixel Tablet 隔离模拟器各完成 4 组 Release 仪器回归，均通过。未签名 APK 的 SHA-256 为 `80b05f81beb8b9335b8e6a4f11922e4a1495d3ae7b92faf0cd2dc344061ed416`。两台安装同一份临时签名副本，16 KB ZIP 对齐检查通过。下列模式均由 [Android 验收入口](native/tests/verify_android_multilingual.py) 支持，本轮共用构建。临时 HTTP 服务、样书、签名和设备已随脚本清除。

- SRC-01 的 `--catalog-offline-only` 从原生添加订阅开始。强制结束进程后服务返回 503，仍显示原目录和子目录入口。第一次重试返回损坏 XML，原文件逐字节未变。第二次重试取得新版，返回再打开时以 503 验证新版可读。手动截短副本后校验失败，恢复完整文件再退订，地址和副本均已清除。仅已订阅地址保留最多 4 MiB 的原始 XML 及跳转基址和编码。此轮以 HTTP 故障模拟服务不可达，未关闭实体网络。
- `--catalog-refresh-position-only` 在同名书前插入九项，手机原可见第 20 至 28 项、平板第 18 至 26 项坐标不变。`--catalog-return-focus-only` 验证工具栏和系统返回、下一页回退和订阅按钮焦点，原条目手机 y=2043，平板 y=1384。
- SRC-02b 的 `--download-faults-only` 使用 [故障服务](README.md#书源故障样本)。系统实际下载两本不同 EPUB，测试将第一本的文件描述符指向可删除的隔离副本，保留系统成功行。权限及临时错误不会触发丢失状态，副本删除后可重试，恢复文件后可正常读取。相同链接换书后预览和入库均为 Styled Footnote，旧版 Harbor Notes 的字节和阅读页不变。另验系统行被删除、断流、空文件、错误 HTML 和过大响应。

### iOS 下载副本丢失后重试与换版（2026-12-14）

在 iPad Pro 11 英寸 M4 模拟器、iPadOS 18.1 arm64 Release 上用 [本地故障书源](README.md#书源故障样本) 和 `native/ios/check.sh` 执行 [MobileSourceTests](native/ios/Tests/MobileSourceTests.swift)，**24／24** 通过，耗时 4.382 秒，无跳过。首轮测试代码误用笔记构造接口，改为载入实际书页、建立文字选区再保存笔记，重跑成功。临时测试书库、设备及日志已清除。

- SRC-02b 新增两例，用 URLProtocol 让同一地址返回长度相同的 Edition A 和 Edition B。删除的是下载副本。运行中发现副本缺失或空文件，任务进入可重试状态，可从原链接再次发起；重启后发现同样的问题也可重试。文件相同则沿用原入库关联，换版时计算完整临时文件的 SHA-256，先解除旧关联，再发布新副本。重启持久化后预览和入库均为 B，A 的原文和选区笔记保持不变。
- 同轮执行真实回环 HTTP 的订阅入库、断流、非零 Range 续传、服务异常、取消和过大响应回归。测试未操作用户书库、未切换实体蜂窝网络。

### iOS 书籍详情、手动选卷与下一卷（2026-12-14）

LIB-02 新增 SwiftUI 书籍详情页。从书库书卡操作菜单进入，保留独立的书名与作者编辑入口。详情页展示封面、书名、作者、格式、导入日期、已有进度和改名前书名。没有记录原文件名的书不显示沙盒中的散列文件名。按每个系列分别显示本卷和可选卷，打开后沿用原有的书架返回和恢复流程。可用简中、英文和日文。

- iPadOS 18.1 的 [MobileLibraryTests](native/ios/Tests/MobileLibraryTests.swift) 中 `testSeriesGroupsOrderAndBackfillsExistingEPUBs` 与 `testSeriesNextVolumeUsesTheSelectedMembershipAndOnlyUnambiguousPositions` 使用 arm64 Release，**2／2** 通过。与前文 24 项书源测试同一轮，共 26 项。按系列归属区分同名异作者、一本多系列、1.2 与 1.10 的层级次序和小数次序。缺卷号、相邻卷号有重复、相关整数卷下混用小数和层级编号、已到末卷均不建议下一卷，仍保留全部可选书目。
- [原生界面测试](native/tests/verify_apple_multilingual.py) 用 `--series-overview-only --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 的流程，共用 Release 可执行文件 SHA-256 `864501c16efa86544d0f8f4dff71a20d98040a7524d61171c1931a00fcaae3fd`。准备 48 个系列各三卷，另加一个筛选外对照。模拟器书库使用英文 EPUB，卷序 2、1、1.5，界面为简中。原生 UI 实际操作 **2／2** 通过。
- iPhone 16 Pro 打开系列 17，iPad Pro 11 英寸 M4 打开系列 21。分别从首卷书卡直接阅读、关闭详情、手选末卷、返回再点下一卷进入 1.5。退到后台、结束进程并重启后书名与正文吻合。回到系列总览时筛选仍为 h，首行相差至多一行，持久化锚点分别为 qa-series-15 和 qa-series-20。
- 首轮 iPhone 在提交搜索时识别到屏幕外的软键盘按钮，测试改为只点可见键，否则以回车提交。应用可执行文件摘要未变。临时设备、测试书库和构建目录已删除，未做实体设备读屏确认。

### Android 书籍详情、手动选卷与下一卷（2026-12-14）

LIB-02 通过网格书卡长按或列表书卡的操作按钮进入原生详情对话框。可查看封面、书名、作者、格式、导入日期、已有完成日期和改名前书名。阅读位置复用首页显示页码的逻辑。EPUB 系列索引在后台读取，按所选系列标记本卷、展示其他卷。缺卷号、相邻编号重复、相关整数卷的小数和层级顺序冲突时保留手选，隐藏有歧义的下一卷。无原文件名记录时不展示内部散列名。保留独立编辑入口，新增简中、英文及日文文案。

复跑用 [Android 原生测试入口](native/tests/verify_android_multilingual.py) 的 `--device both --series-overview-viewport-only`。Android 15 Pixel 6 与 Android 14 Pixel Tablet 各通过一组，**2／2**。两台使用同一 Release APK，未签名 SHA-256 `f9e0f9a26736059581fa61595b69cae337ede6cd58a050a1f8a4812de1198db1`，测试签名后通过 16 KB ZIP 对齐校验。

- 实际导入 48 个匹配系列和一个筛选外对照。第 16 到 20 系列按卷 2、1、1.5 乱序导入英文 EPUB。另对小数、层级、缺失、重复和混合编号执行独立断言。
- 原生页面筛选后滚至第 16 系列，在第 18 系列直接阅读、关闭详情、手选末卷，再从首卷选下一卷，核对阅读正文、目标书 ID 和保存的返回信息。工具栏返回、系统返回及结束 Activity 后重新启动恢复阅读再返回，均保留第 16 行 y=-11。手机 15 行、平板 13 行的可见标题和坐标全部一致。本轮重建 Activity，未强杀 Android 进程。Android 强制停止测试见前述书源回归。
- 首轮网格模式错误查找仅列表才有的更多按钮。修正为对实际书卡执行无障碍长按，压缩对照组的额外卷数，重新构建测试程序，应用 APK 摘要未变。已移除隔离设备、临时书库、构建和复测副本。未改变发布目录。

### Android 原生 PDF 搜索跨批与返回（2026-12-14）

Android 15 Pixel 6 隔离模拟器安装 Release 测试签名副本，构建报告 APK SHA-256 为 `2a2fbad9fad86b63801a46eae024d780ac9338dd257377478011e8da8e1fa6e5`，16 KB ZIP 对齐通过。运行 [原生阅读交互检查](native/tests/verify_android_multilingual.py) 中的 PDF 用例通过。可单跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --pdf-find-step-only`。

- 首张 PDF 有 255 处可定位的文字，第二页只有预存 OCR。点击第 250 处后向前跨批到 251，再退到 250，连续返回 251、250 和起点。重开结果页验证批次和选中项，读取实际页面绘制结果，匹配框四边与 PDF 坐标误差均在两点内。
- 实际分发 F3、Shift+F3 验证第 1、2 处来回切换。第 255 处与 OCR 页互跳时保留页级提示，OCR 不绘制虚构的文字框。验证首尾禁用、返回路径、原文件字节、已存 OCR 和用户标注不变。测试数据随运行删除。本项是模拟器原生界面验收，实体键盘和实机待验。

### WorkOS 四个原生设备会话的自动回归（2026-12-14）

- 在 [WorkOS 测试](website/test/workos.test.mjs) 增加一次完整的四端接力。用模拟的 WorkOS 身份和临时 D1，依次完成四次原生授权、回调和兑换。核对同一账号、四个设备 ID 及当前设备标识。Windows 新建 TXT 书目，Android 取得书目并记录进度，iOS 添加韩文书签，macOS 读取增量并更新进度，四份快照的内容、版本及游标一致。
- Android 退出后原会话拉取返回 401，其他三个会话仍能读取同一快照。Android 再登录保留账号及书库，设备 ID 更新，旧会话仍为 401。运行 `scripts/with-scratch.sh node website/workflow.mjs check`，**27／27** 通过，HTTP 预览检查和部署预演成功。
- 另用 `scripts/with-scratch.sh node website/workflow.mjs preview` 读取本机配置，在 HTTPS 预览验证账户页 200、匿名身份 401、允许注册、WorkOS 启用、旧邮件验证码关闭。四个设备名各自取得独立请求，授权入口 302 到 WorkOS，校验 S256、本机回调和授权前兑换 202。结束后确认 8787 端口及临时目录已释放。此轮没有提交账号、修改线上配置或部署，真实客户端结果见[四端同账号验收](#workos-public-all-four-native)。

### Android 查找在界面重建、清空和改词后的行为（2026-12-14）

Android 15 Pixel 6 隔离模拟器，Release 未签名 APK SHA-256 `f37e69d8fa51d775425db30810b703b3ff8ce43d9b6a49d7121ab8098e26aaf7`，安装测试签名副本。16 KB ZIP 对齐通过。[原生仪器测试](native/android/app/src/androidTest/java/com/matthewdailytools/seareader/LibraryTestRunner.kt) 中 PDF、TXT 查找连续性和流式 EPUB 查找 **3／3** 通过。

- 停在第 256 行 OCR 结果时调用系统 Activity 重建，重新验证当前页、OCR 提示、无虚构矩形、选中项和返回历史，再退到有文字坐标的第 255 处。只在配置重建期间保留数据，新界面重新建立回调及 PDF 文件引用。进程退出后不恢复完整查询。
- 改查找草稿后取消并返回第 2 处，恢复原词时选中第 2 行。清空或改搜 `scanned` 后返回旧位置，不重新绘制过期矩形、不显示旧步进按钮。标注定位与查找临时框分开处理。原文件、OCR 文本和持久高亮记录核对通过。
- 首轮流式 EPUB 在列表滚动后找不到第 250 行。测试改为检查目标行是否已显示后再操作，复跑跨批往返、跳过仅有 OCR 的行、实际下划线、结果选中和正文位置均通过。可用 `python3 -B native/tests/verify_android_multilingual.py --device phone --reader-interactions-only` 复跑，或用 `--pdf-find-step-only` 单跑 PDF。

### iOS 原生 PDF 查找跨批、高亮与返回（2026-12-14）

iPhone 16 Pro 模拟器 iOS 18.1，arm64 Release 实装可执行文件 SHA-256 `ae6c9652a59b76e21752caae2c7c070cb2accfb01b1739f57c7a41b8a78b5615`。用 [XCUITest](native/ios/UITests/PDFFindStepTests.swift) 操作真实 PDFKit 阅读器，**5／5** 个检查点通过。复跑命令为 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --pdf-find-step-only`。

- 样书两页，首张 251 处、次张 1 处。验证第一处禁用向前、251 → 250 → 251 跨批切换、252 跨页末端、原路连续返回、重复点选及清空后返回。采样页面中部高亮像素的位置和宽度，复查重开面板时可见的选中行、批次和读屏值，关闭后原书散列不变，未写入批注。初版测试重开第 250 行后顶部搜索框在屏幕外，改为回到第二批再操作清空，回退覆盖两个批次。
- iPad Pro 11 英寸 M4、iPadOS 18.1 隔离模拟器，`native/ios/check.sh` 下运行 Release [MobileLayoutTests](native/ios/Tests/MobileLayoutTests.swift) 查找、锚点、目录、标注和返回相关用例，**21／21** 通过。包含预览序列化后首次恢复保留矩形、清除后历史只恢复原视口、失效查询行不复活、仅在默认缩放且整处可见时合并重复点击。OCR 以整页定位，不生成虚构选区。预览重启和 OCR 此项为模型测试。

### iPhone 与 iPad 的 TXT 返回和 PDF 界面对照（2026-12-14）

沿用上一节 iOS Release 可执行文件，iPhone 16 Pro 与 iPad Pro 11 英寸 M4 隔离模拟器上均核对 SHA-256 一致，系统版本均为 18.1。

- iPad 的 `--pdf-find-step-only` **5／5** 通过。首轮点查找未打开面板，改用控件中心的实际触点后，首末处、跨批和跨页的选区、列表选中项、清空与连续返回均与 iPhone 一致，原书无改写。
- 两台设备的 `--reader-find-continuity-only` **2／2** 通过。首轮 iPhone 的键盘搜索键在无障碍树中存在，坐标却超出可视窗口。将 [TXT 测试](native/ios/UITests/MultilingualReadingTests.swift) 改为在当前输入框发送回车。实际选中第二批第 271 处，重开面板确认选中行可见，再选第 291 处，连续返回第 271 处和开头，末次返回后不残留历史按钮。
- 复跑使用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1` 加上对应单项参数。本轮仅调整 UI 测试操作。

### Android 8.0、14 和 15 的阅读交互复验（2026-12-14）

三台隔离模拟器用同一未签名 Release APK `f37e69d8fa51d775425db30810b703b3ff8ce43d9b6a49d7121ab8098e26aaf7` 的测试签名副本。每次安装前校验 APK 内容及 16 KB ZIP 对齐。入口为 [Android 多语言脚本](native/tests/verify_android_multilingual.py)，测试实现见 [LibraryTestRunner](native/android/app/src/androidTest/java/com/matthewdailytools/seareader/LibraryTestRunner.kt)。

| 设备 | 验收范围 | 结果 |
| --- | --- | --- |
| Android 15 Pixel 6 | `--device phone --reader-interactions-only` | 5 组通过 |
| Android 14 Pixel Tablet | `--device tablet --reader-interactions-only` | 5 组通过 |
| Android 8.0 Pixel 2 | `--device api26 --pdf-find-step-only` | PDF 专项通过 |

- 手机和平板的五组分别覆盖 PDF 查找、TXT 与流式 EPUB 查找、键盘和触摸书签、选中文字查找、普通复制和带出处复制。书签检查含 v29 迁移及 TXT、EPUB、PDF 页注。选词和复制覆盖 TXT、横排与竖排 EPUB、PDF，复查原文定位和无新增标注。
- Android 14 在启动 Activity 前生成预期值，第一次未初始化 PDFBox。测试准备阶段补齐后通过。Android 8 在结果弹窗关闭后偶发无法获取当前无障碍窗口。测试改为读取可见原生按钮自身的无障碍信息并按实际屏幕坐标触摸，返回操作通过当前阅读器控件触发。复跑第 250 与 251 处、F3 与 Shift+F3、第 255 处与 OCR、重建、草稿、清空及改词均通过。手机和平板先前使用全局无障碍树定位，最后这项测试定位调整只在 Android 8 重跑。
- Android 8 重试时模拟器将新建分区扩为 6 GB，磁盘一度不足。最终运行在临时目录复制 SDK 的初始用户镜像，使用模拟器随附的 `e2fsck` 和 `resize2fs` 预建 2 GB 数据分区后运行同一专项，退出码为 0。SDK 镜像和共享缓存保持原样。

### iOS 固定与流式 EPUB 查找、系统文件导入（2026-12-14）

iPhone 16 Pro 与 iPad Pro 11 英寸 M4，系统 18.1，模拟器 arm64 Release 实装 SHA-256 均为 `ae6c9652a59b76e21752caae2c7c070cb2accfb01b1739f57c7a41b8a78b5615`。[查找专项](native/tests/verify_apple_multilingual.py) 按生成样书内的 OPF 书名预置独立书库，先核对 SHA-256，运行结束后再检查两本书的文件和持久标注。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --epub-find-step-only`。

- iPhone、iPad 各通过固定版 SVG 触摸步进、改查找词后取消旧定位和流式 EPUB 跨批步进，两个格式共 **4／4**，另有旧词取消 **2／2**。本轮 PDF、TXT、EPUB 三组界面用例使用同一应用，最终均通过，查找专项只验已入库样书。
- **文件链接直开未通过。** 两台新建 iPhone 模拟器各尝试三次 `simctl openurl`，均未将固定版样书交给 SeaReader。第二次模拟器日志显示 CoreSimulatorBridge 向 Mobile Safari 发起打开请求，原生书库为空。保留这项独立限制。
- **系统“文件”选择器通过 2／2。** 另用同源 Release 构建 `32ae538f94914e49e56bb4f1491d9a877bf4e9a02fde0d4db6925f8a15eeb31b`。在临时测试副本里将 [批量导入测试](native/ios/UITests/MultilingualReadingTests.swift) 的文件列表和首本书断言指定为上述 EPUB 样书，仓库常规入口仍保留原来的六语种 12 本。首次在文件夹加载完之前就固定选择了隐藏扩展名的查询，修订后滚动期间始终匹配全名和省略扩展名的名称。实际从书库进入“导入文件”，选择并打开两本书，核对入库数量和各自原件字节。固定版 SHA-256 `f31f5b0eeb6cb909e0dcfef3686c3acbc643d509ff527d879808a3b81c60ae68`，流式版 `4070253fbe7c15016b9b244d245ca083eb141b6619bd323608c75ab8062d0ff6`。本项不计作全量多语言重跑。

### 移动端原书页码共用样书（2026-12-14）

[临时样书生成器](native/tests/FormatFeed/printed_find_fixtures.py)为两端提供相同的三本 EPUB。横排书同名异章，正文唯一的数字 2 与原书重号 2、相近页标 12、大小写 i 和 I、含不换行空格的 Plate A 并存。竖排书仅在 NCX 声明两个 ix。固定版两个 ix 的文字偏移相同，目标色块分别在画面高度的 20% 和 80%。

在两个独立临时目录生成，逐本比对内容，三份均逐字节一致。ZIP 校验、首项 mimetype 存储方式、XML 解析及 11 条 NAV／NCX 引用的目标 ID 核对通过。仅保留生成器。界面验收按系统分项记录。

### WorkOS 控制台和本机身份配置核验（2026-12-14）

在已登录的 Chrome 核对项目名称、环境和应用。最初提供的控制台链接落在其他项目。SeaReader 使用独立的 Staging 项目，本机配置生成的网页和原生授权请求中的客户端 ID 均与该项目一致。控制台自助注册为 Enabled，候补名单为 Disabled。回调仅有 `https://localhost:8787/auth/callback` 和 `https://seareader-staging.onlinefreetools.org/auth/callback`，后者是默认项。未修改任一项目的设置。

运行 `scripts/with-scratch.sh node website/workflow.mjs preview`，使用临时 D1 和预览服务自带证书。账户页 200，匿名身份 401，注册及 WorkOS 可用，邮件验证码关闭。网页授权地址和 iOS、Android、macOS、Windows 四份原生请求均使用本机回调及 S256。四次原生兑换在用户操作前均为 202，模拟用户取消的回调均为 303，再兑换均为 410。退出后 8787 端口和临时目录已释放。本轮核对应用归属、回调和取消授权。真实账号的设备接力另见[四端同账号验收](#workos-public-all-four-native)。

2026-12-15 复跑本机 HTTPS 预览。四个设备名分别生成独立的登录请求，逐一比对 AuthKit 授权地址的客户端 ID 与本机配置，并验证 S256 和本机回调。账户页、注册开关、匿名身份与四次取消后兑换结果均与 12 月 14 日一致。已关闭预览，核对 8787 端口及临时数据库均已释放。本次仅测试本机协议，未操作真实账号或调整线上配置。

### Apple 共用 EPUB 页码解析与 iOS 查找模型（2026-12-14）

- 解析优先使用 EPUB 3 导航中可解析的页标，缺少可用目标时回退到 NCX。保留固定版元素 ID，区分同一页中文字偏移相同的空白色块。查找按完整页标匹配，优先保留大小写，不换行空格和连续空白按一个空格处理。单独的原书页码列表继续支持部分匹配。
- 在 iPad Pro 11 英寸 M4、iPadOS 18.1 临时模拟器用 `native/ios/check.sh` 运行 [MobileLayoutTests](native/ios/Tests/MobileLayoutTests.swift) 的 8 项 Release 测试，8／8 通过。含两个新增原书页码查找用例、既有重号页、固定版视口与有效搜索范围、横排 UTF-16 锚点、跳转历史、PDF 重号实体页。退出后已删除测试设备。
- `native/macos/Tests/smoke.sh` 共 182 条 PASS，退出码 0，覆盖原书页码、固定版几何、阅读器查找和账户同步模型。本节点只记录模型及共用解析回归。

### Android 原书页码、排版页与正文查找（2026-12-14）

- Pixel 6（Android 15）与 Pixel Tablet（Android 14）临时模拟器使用同一份非调试 Release 应用，签名前 SHA-256 为 `488632b999b4871338dd448a8cf95ff6d5748c52e543a09588e1c1c6d663dd05`。两台设备均为 `INSTRUMENTATION_CODE: -1`，两轮合计六本次全部通过。
- 在横排书长按数字 2 查正文，手输 2 分别选择两个同名章节、排版第 2 页以及唯一匹配的数字正文。核对命中下划线、草稿、清除、原位置和落盘偏移。原书页码不混入 12，单独输入 12、i、I 和大小写混合且带重复空格的 Plate A 均跳到对应位置。
- 竖排只依据 NCX 的两个 ix，检查南北灯台两段日文、竖排方向与逐次返回。固定版在 230% 放大后从下方切到上方，核对画面中心与可见范围，逐次返回下方和首页。三本均复核原件字节，查找不写入批注。
- 首两次在测试应用运行前分别遇到系统桌面无响应、冷启动超过 180 秒。延长临时设备开机等待，并在系统无响应弹窗消失后重新校验桌面焦点。复用原 APK 与测试包通过两种设备，退出后已删除模拟器及临时截图。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --epub-printed-find-only`。

### 官网与四端会话回归（2026-12-14）

`scripts/with-scratch.sh node website/workflow.mjs check` 共 27／27 通过，无跳过，HTTP 冒烟和内测部署 dry-run 通过。四份原生会话共用书库和单设备退出用例使用模拟 WorkOS 身份，未发起真实账号注册或远端部署。已在[本地登录说明](website/README.md#本地-workos-登录)加入控制台项目与应用 ID 的核对步骤，避免从其他项目的 Users 链接进入错误环境。

### iPhone 与 iPad 原书页码查找和返回（2026-12-14 至 15）

iPhone 16 Pro 和 iPad Pro 11 英寸 M4 均使用 18.1 版临时模拟器及同一 Release 应用，可执行文件 SHA-256 为 `7b67d1628c8f174c7499d69741ede68000f0ea7838255a79947446859412220d`。[三个 XCUITest 用例](native/ios/UITests/EPUBPrintedFindTests.swift)每台均通过，共 6／6 个用例、10／10 个分项检查。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --epub-printed-find-only`。

| 分项 | 两台设备均通过的检查 |
| --- | --- |
| 选区 | 长按开篇数字 2，查找选中文字时只出现正文命中。 |
| 同名章节 | 手输 2，两个原书结果显示第 2、3 章，12 未混入。跳到 South pier 后重开查找选中第 3 章，返回开篇。 |
| 排版页和正文 | 选择前往第 2 页、清空、输入 12、I 和 Plate A，核对各自候选。查 South pier 提供正文命中和相邻匹配按钮，返回原位。 |
| 日文竖排 | NCX 的两个 ix 以出现次序区分。实际显示南、北灯台两段，逐次返回南侧及首屏。中途重开查找显示正确的选中行。 |
| 固定版 | 放大超过 200% 后从查找到下方蓝块，从独立原书页码列表到上方红块。两处文字偏移都是零。取色核对目标，逐次返回下方及首页，缩放保持。 |

逐本核对原件内容和 SHA-256，未写入临时高亮或固定版批注。早期 iPhone 运行在系统启动应用时超时。iPad 初次在 18 秒后仍在竖排分页，测试将打开书后的分页等待上限延至 120 秒，继续要求出现排版第 1 页，再在新模拟器完整复跑。退出后清理设备、样书和构建。此处为模拟器验收。

### Android 超出排版总页数的原书页码（2026-12-15）

[原生界面测试](native/android/app/src/androidTest/java/com/matthewdailytools/seareader/LibraryTestRunner.kt)仅在临时横排副本添加页标 9999。修复手输有效原书页码时同时显示排版页越界提示的问题。原书页码选择器取消后保留输入，关闭查找仍在原位。重新输入并选中 9999 后实际读到 South pier，并核对原文偏移及返回。Pixel Tablet 上另看到原书 12 对应排版 6／15，目标行显示 Twelve sails。

- Pixel 6（Android 15）与 Pixel Tablet（Android 14）在签名前 SHA-256 为 `1558b5f7b4368c87c71618c293fe1c9e32b46534a671a1cf93bd18352fd52411` 的同一 Release APK 上通过，两端均返回 `INSTRUMENTATION_CODE: -1`。复跑包含前次横排、日文竖排和固定版的全部检查。初次取消检查误将测试说明作为控件查找条件，改成查询输入框的实际文字后在两种设备上完整通过。
- 本轮临时模拟器、签名、安装包、日志和截图已清理。独立清理预检未发现可删的中间目录或已被替代的发布包，保留 8 份已标记的 Android 验收包。

### iPhone 与 iPad 手工排序和首次入库时间（2026-12-15）

- 对照 Windows 手工排序和 macOS 的追加方式。已有排名不变，未排过的书按首次入库先后追加，同一时刻按书目 ID 排序。书架、筛选结果和调整顺序编辑器共用同一规则。阅读这类书返回时仍以原书为定位锚点。首页继续独立计算「今日上架」。
- 在 18.1 arm64 Release 模拟器用 `native/ios/check.sh` 运行。iPhone 16 Pro 通过 **27／27**，含 24 项 MobileSourceTests，指定本机故障书源与 RSS 后覆盖真实 HTTP 下载、预览、入库、中断恢复和重试。另三项为入库后跨午夜及两书相继到期、手工顺序筛选与重启、云端补回原件的账号归属和首次入库时间。只用隔离账号与模拟同步服务。
- iPad Pro 11 英寸 M4 执行 100 项，MobileCloudSyncTests 19／19、MobileLibraryTests 56／57、MobileSourceTests 16／24，合计 **91 通过、9 跳过、0 失败**。跳过的 8 项 HTTP 用例已在上述 iPhone 配置通过，另 1 项需可选 KindleGen 混合样书。两端都在到期前 1 毫秒和恰满 24 小时验证顺序及下一个计时点。两台临时设备与构建均已清理。此处为数据和服务层，首页计时与系统分享界面另验。

<a id="apple-arrival-dec15"></a>
### LIB-04a iPhone 与 iPad 首页跨到期和冷启动（2026-12-15）

在 `a0e6a2e2` 对应的生产代码上，用 `python3 -B native/tests/verify_apple_multilingual.py --device both --shelf-arrival-expiry-only` 的 Release 构建和 XCUITest，核对两本 TXT 的书卡坐标、英文辅助名称、入库时间和原书字节。两台 18.1 模拟器实装 SeaReader 的 SHA-256 均为 `13de47306d2d2ddae840be4254bc6c14fe40f15e1aa3bde4ee19379233886d01`。

| 模拟器 | 第一次打开与冷启动 | 首页保持前台，静置越过 24 小时边界 | 到期后再冷启动 |
| --- | --- | --- | --- |
| iPhone 16 Pro | 两次均为 Zulu Dock 在前，带 Added Today | 新书左边缘从 20 移至 145.33 pt，Atlas Pier 回到 20 pt，标签消失 | 顺序和标签正确，4／4 |
| iPad Pro 11 英寸 M4 | 两次均为 Zulu Dock 在前，带 Added Today | 新书左边缘从 20 移至 135.5 pt，Atlas Pier 回到 20 pt，标签消失 | 顺序和标签正确，4／4 |

只在应用退出时将测试书的入库时间设为距到期约 36 秒。首轮手机在应用再次启动时卡住，停止该轮后用原程序和新的临时设备重跑。两端均无手动刷新或系统改时，且未改动入库记录或书籍内容。结合上节毫秒边界、跨午夜、重导和书源测试与前次下载入库验收，LIB-04 记为模拟器通过。设备通知和 VoiceOver 真机结果仍单独验收。

### Android 原书、同步进度和异步入库后的书架刷新（2026-12-15）

修复接收原书或阅读进度后仍按旧书目重绘的问题。从下载队列入库时切到首页或书库，完成后也会刷新当前书架并保留可见位置。正在打开或阅读时只更新内存，不把用户带回书架。即使面板已经关闭或导入后续步骤报错，已经写入的书目仍可刷新。

- 在 Android 15 Pixel 6 和 Android 14 Pixel Tablet 隔离模拟器实装不可调试 Release，未签名 APK SHA-256 为 `4a40c60df7468eb9be5ba12dcfe2826b9b5f951054d8b8fc48f07353cdce65ff`，与同期手工排序改动共用构建。两台分别通过 `--cloud-account-switch-only` **6／6** 和 `--download-faults-only` **1／1**。使用本机模拟云端与实际 HTTP 书源，未登录线上账户。
- 真实 Activity 使用隔离 SQLite 书库。下载和修复单本原书、接收及选择阅读位置后，在同一页面核对首页续读操作、书卡上的「今日上架」及辅助名称。用临时触发器阻断入库后的进度写入，观察到错误提示，确认原书内容完整、书卡可见，且没有伪造已读进度。换账号、单本传输不动全库游标、冲突重试与书签选择均通过。
- 下载中断与空文件两条路径各重试一次，点击「加入书库」后在同一个主线程回调内分别切到首页和书库，关闭完成提示后不再次导航，核对新书卡、上架标签及下载记录与本地书目的关联。网页误回、大小上限和下载副本丢失后的恢复也通过。复跑见 [README 书源故障样本](README.md#书源故障样本)。

<a id="android-arrival-dec15"></a>
### LIB-04a Android 手工顺序、前台到期和冷启动（2026-12-15）

手工排序已有名次保持不动，新加入的书按首次入库时间从早到晚追加，同一时刻以书目 ID 区分。书架与顺序编辑器使用同一规则，打开未手排的书后仍保留原定位。首页照常按入库时间将新书置前，到期按普通顺序显示。

- 在 `bca23ec8` 基础上加入以上排序变更，Android 15 Pixel 6、Android 14 Pixel Tablet 分别通过 `--shelf-arrival-expiry-only` **3／3**。使用与上一节相同的 Release APK，核对签名前后内容一致。三次原生仪器运行分别启动新进程。两端均核对 SQLite 保存的手工名次、筛选、已读时间变化、同刻入库、改名重导、跨午夜以及相差 1 毫秒的到期边界。
- 两端均观察到新书 Tide 排在最近阅读的 Signal 前且可见 Added Today。冷启动保留，随后在临时书库内将到期时间调至约 35 秒后，重新打开首页后不导航，核对到期前仍置前、到期后两本顺序交换，标签与辅助名称同步移除。进程再次启动仍为 Signal 在前，入库时间不变。未更改系统时钟。
- 首轮手机因冷启动超过夹具的 40 秒余量，首次检查时已经过期。现将冷启动保留与短倒计时分开，完整复跑手机和平板通过。结合上节真实 HTTP 正式入库与前次预览、重导验证，本项记为模拟器通过。测试包、临时书库与模拟器随运行清理。

<a id="apple-cloud-share-dec15"></a>
### iPhone 和 iPad 系统分享后更新已打开的账户页（2026-12-15）

iPhone SE 第三代的复现程序 SHA-256 为 `fd99946479fed7e03828b8f9acb0dec519f779af6e2717d847bd044c5d7f517f`。从系统分享面板完成导入后，EPUB 已经逐字节写入本地书库。回到原账户页等待 20 秒，辅助功能树仍为 Waiting for the original file。修复后账户页直接观察本地书库，用原件摘要查找候选，再核对格式、账号归属与文件是否可用。无需再次同步，仍由用户主动决定是否上传。

在 18.1 隔离模拟器用 `python3 -B native/tests/verify_apple_workos.py --progress-review` 对应的签名 Debug 模拟器构建和本机模拟身份运行，未发起真实 WorkOS 登录。两端实装可执行文件 SHA-256 同为 `c7721232feb4505fe030291712e0c795499fa11459955dda96e69752859be2db`。测试通过真实的 iOS 分享面板和 SeaReader 扩展，从独立发送应用分享 EPUB。首次发送应用冷启动超时后，改为在同步前启动发送端，分享时切换到该应用。系统启动超时的尝试未计入通过。

| 设备 | 处理来自其他设备的进度 | 从系统分享返回账户页 |
| --- | --- | --- |
| iPhone SE 第三代，辅助功能大字 | 两个候选，重开后确认，第三个候选到达时拒绝过期选择，再选偏移 230 | 上传按钮出现且可用，等待文案消失，无额外请求 |
| iPad Pro 11 英寸 M4 | 同样验证过期选择，最终保留当前位置 75 | 上传按钮出现且可用，等待文案消失，无额外请求 |

两端均核对两次解决冲突请求、最终游标对应的进度、候选和待发队列已清空，TXT 与 EPUB 原件保持不变。EPUB SHA-256 为 `0365bbe91b0154f1b0bf8337405c1ef7f055311d792dacee1fbf8bdf3423a735`。另在 iPadOS 18.1 arm64 **Release** 上复跑 MobileCloudSyncTests **19／19**，包含原件缺失与补回、退出后禁止关联、同一摘要切换账号仍隔离。临时设备、书目、模拟服务和构建已清理。

### iOS 连续阅读的原文位置与交换（2026-12-15）

- 修正普通 TXT 和横排 EPUB 在同一正文块内滚动后，书库只更新本机画面而原文位置停在块首的问题。手势结束时按屏幕顶端可见行更新 UTF-16 位置。无手势的定位保留行内目标，旧版块首记录仍可使用合法的本机视口，其他章节或页的视口不参与恢复。
- iPad Pro 11 英寸 M4、iPadOS 18.1 隔离模拟器通过 `native/ios/check.sh` 跑 Release。MobileCloudSyncTests 19／19、MobileLayoutTests 78／78、MobileLibraryTests 57／58，共 154 项通过、1 项跳过、0 项失败。跳过项是未提供的可选 KindleGen 混合版样书。
- 新用例验证包含代理对字符的 TXT、横排和竖横混排 EPUB 的原文位置与云端模型互转。另从 TXT 预览入库，重开后导出 Windows v1 阅读记录，由第二个空库导入，核对 UTF-16 偏移 800。此节点验证模型及本地文件交换，未调用线上 WorkOS 或运行 Windows 客户端。

### Android 三章 EPUB 正反向阅读（2026-12-15，FMT-02a）

用 `python3 -B native/tests/verify_android_multilingual.py --device both --chapter-reading-order-only` 的 Release 验收入口，在临时书库打开《Scroll Harbor》。依次检查 P000000 至 P000051、中间一行 Bridge000、E000000 至 E000154 共 208 个标记。分页从实际可见文本行和左右栏取值，逐屏前进后反向回到首页。连续滚动通过系统触摸往返，按行中点是否可见识别标记，只允许相邻屏幕共同可见的重叠部分重复出现。

| 模拟设备 | 单页 | 双页 | 连续滚动 |
| --- | --- | --- | --- |
| Pixel 6，Android 15 | 12 页，短章第 4 页 | 未启用 | 正向 16 屏、反向 14 屏 |
| Pixel Tablet，Android 14 | 15 页，短章第 5 页 | 8 个画面，15 页，短章第 5 页 | 正反各 18 屏 |

五项均通过，未出现顺序变化、漏行或多读。手机滚动中曾出现临时文字选区，随后继续到末尾并返回首行。运行使用包含连续阅读位置修复的临时签名 Release，签名前 APK SHA-256 `915682943122a4fadca6e826793f1173439fbc665f425d2bebea7c4e59aed9cb`。本次覆盖普通横排 EPUB，不包含书内强制竖排或实体设备。

### Android 连续滚动进度、书签与旧记录恢复（2026-12-15）

- TXT 按全文 UTF-16 保存，横排 EPUB 在本地按原文块和块内偏移保存，生成云端位置时转换为章内偏移。滚动停下、切版式、重排、保存检查点和预览入库共用原文位置。用原来排版的宽度判断本机像素能否复用。兼容旧版本同时保存精准位置和段首空视口，以及旧 TXT 已滚动但只有视口记住可见行的情况。
- 用 `python3 -B native/tests/verify_android_multilingual.py --device both --continuous-source-sync-only` 的原生仪器入口复验。手机一轮未滚出起始行，改为抬手时等输入队列处理完，并在释放前补一个静止触摸点。应用未变，更换隔离模拟器后两台均通过。签名前 Release APK SHA-256 `8ec0b2ffe32b3a6d4a7f9589966c5a9f5dbb10d2ce8c502feff0832654d658b9`。临时签名后安装，检查为不可调试构建。

| 设备 | TXT 全文 | EPUB 第二原文块内 |
| --- | --- | --- |
| Pixel 6，Android 15 | 1720 → 1848 | 432 → 560 |
| Pixel Tablet，Android 14 | 1720 → 1834 | 432 → 546 |

先验证只开关书不会把精确的行内目标改回段首，再实际触摸滚动。按原生排版读取首个可见行，核对数据库、书签和上传位置。保留本机视口重开、清空本机视口后按同步记录重开均落在该行。另验证旧版 TXT 滚动后改用单页重开。使用含波浪表情及汉字的临时样书、隔离数据库与客户端的云端 JSON 转换，没有发起真实账号授权或上传。

### iPhone 和 iPad 三章 EPUB 的翻页与滚动顺序（2026-12-15，FMT-02a）

运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --chapter-reading-order-only` 的 Release 验收入口。iOS／iPadOS 18.1 隔离模拟器实装可执行文件 SHA-256 均为 `0eef513d947626d85da0f5003ffc0e3cffe28399ca7510f03b6fb80e0f14285e`。复用 Android 的编号样书《Scroll Harbor》。长段落的辅助功能值会被截短，改为在同一屏幕快照中读取文本框下的逐行文字，避免把父框和子行重复计算。

- iPhone 16 Pro 单页 13 页、13 屏。iPad Pro 11 英寸 M4 双页 9 页、5 屏，核对左右栏顺序及末页。两台逐屏向前，208 个标记与原文序列完全相同，逐屏向后还原原来的页码和正文。
- 连续滚动两台均从第一章拖过单行短章进入第三章，再回第一章起点。各核对三章正文共 208 个标记、两处边界双向各一次同屏衔接以及原书字节。此项观察跨章区域，没有逐行滚到第三章末尾。
- 早期一次模拟器启动超时未计为通过。结果来自重跑完成的原生界面用例，不覆盖物理设备触控或竖排。

### iPhone、iPad 段内滚动和冷启动续读（2026-12-15）

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --continuous-source-sync-only` 对应的原生界面测试，在 iOS／iPadOS 18.1 隔离模拟器打开两本临时书。两台实装 Release 可执行文件 SHA-256 均为 `66a39974211846d7c980535f4f7c41bda2cf70f27b2c5a42cbf14751c85b1f3e`。

- 首轮用例把裁过的父文本框坐标当作正文位置，已改查实际行。随后复现 iPad 向上拖动 359 点后，书库内的滚动比例从约 42.5% 变成 49.1%，原文却仍停在 1963。第一次调整又出现手势过程中回跳，未计为通过。最终在滚动停止、最后一行的位置稳定后再取原文位置。另一次定位、重排或退出会取消待处理的计时任务，读不到正文时不覆盖上一次有效记录。
- 先仅写入行中原文位置，不提供本机像素位置。开关书不移动时保留精确目标。再次开书并触摸滚动，核对可见行、书库 `sourcePosition` 和视口的 `anchor`、`visibleText`。退出进程，删除临时记录的本机视口，再次启动，核对仅用原文坐标可以找回该行，文件字节不变。

| 设备 | TXT 全文 UTF-16 | EPUB 第三章 UTF-16 |
| --- | --- | --- |
| iPhone 16 Pro | 1963 → 2024，T000253 | 563 → 624，E000078 |
| iPad Pro 11 英寸 M4 | 1963 → 2048，T000256 | 563 → 648，E000081 |

四项均通过。测试使用与接收同步位置相同的本地字段，未把临时数据上传或进行新的 WorkOS 登录。初次启动超时及重试失败均未计入通过数。

### 最终移动端滚动回归复核（2026-12-15）

在 `6bd225b7` 的 Apple 阅读器与测试源码上，用同一个 Release 可执行文件（SHA-256 `66a39974211846d7c980535f4f7c41bda2cf70f27b2c5a42cbf14751c85b1f3e`）复跑段内续读与三章 EPUB 两组测试。iPhone 16 Pro 单页 13 屏，iPad Pro 11 英寸 M4 双页 9 页、5 屏，逐屏往返内容一致。两台连续模式均核对 208 个标记和两处边界双向共 4 次同屏衔接。两组界面测试进程均以 0 退出，同版本的两端续读结果见上表。

本轮 Android 及 Apple 的测试目录、临时书库和隔离模拟器均已清除。独立清理预览未发现符合条件的遗留目录或可替换的旧候选包。保留已有 8 份固定的 Android 验收包。本次未更换 WorkOS 配置、发布应用或部署服务。

### iOS 的竖排连续阅读与查找重排（2026-12-15）

- 修复 FMT-02b、RD-01 和 RD-02 的部分问题。普通可重排 EPUB 手选连续滚动时，相邻同向竖排章合并到同一横向滚动区域，横排章和换向处各自分段。保留仅含横排的书、原书指定的自动布局和本机偏好优先级。
- iOS 在分页完成后用章号和 UTF-16 原文位置重新定位已加载的查找结果及下一批游标，并保留选中行。返回时以当前命中为准。改词或清空会清除正文及历史里的临时标记，保留历史位置。修复跨页命中被重复计数的问题。每章「哈哈哈哈哈」查「哈哈」，每页容纳 1 至 4 字时和整章都只命中偏移 0 和 2，分批取一条的结果也相同。
- 用 `native/ios/check.sh` 在隔离的 iPhone 16 Pro、iOS 18.1 模拟器运行 [MobileLayoutTests](native/ios/Tests/MobileLayoutTests.swift)。首轮查找相关 12 项通过，加入连续滚动和重复匹配后重跑 **22／22 通过**，计数包含前 12 项。覆盖双向竖排 WebKit、注音和直立数字、跨分块章内位置、混排分段、宽度变化与重开、TXT 及 EPUB 的查找批次、固定版预览与 PDF 返回历史。已删除两次构建与模拟器。Release 触屏交互和真机结果单独记录。

### Android 左起和右起竖排的查找与旋转（2026-12-15）

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --direction-only`。Release 未签名 APK 的 SHA-256 为 `8ec0b2ffe32b3a6d4a7f9589966c5a9f5dbb10d2ce8c502feff0832654d658b9`。本节点扩充原生仪器测试，使用修改手选连续滚动前的客户端。临时签名安装并核对文件，16 KB 对齐通过。

| 模拟器 | 通过 | 左起、右起 EPUB 重开时的设备页 | 混排翻页与返回 |
| --- | --- | --- | --- |
| Pixel 6，Android 15 | 4／4 | 8／14 | 两册单页 |
| Pixel Tablet，Android 14 | 6／6 | 3／4 | 两册单页和两册双页，双页含 1–2 → 3–4 → 1–2、6–7 → 8–9 → 6–7 |
| Pixel 2，Android 8.0，系统 WebView 58.0.3029.125 | 4／4 | 10／18 | 两册均为 17 页，含 9 → 10 → 9 和 10 → 11 → 10 |

API 26 复用同一对临时签名 APK，通过相同的 `verify_profile` 执行。复跑可将 `--device both` 改为 `--device api26`。三款模拟器共 **14／14** 组通过，其中两种竖排的查找旋转为 **6／6**。已核对临时目录及模拟器清除。

两本日文样书的翻页方向均为 LTR，字列分别为 `vertical-lr` 和 `vertical-rl`。用日文末句查找，依次检查初次命中、旋转后和从首页第一次返回时的文字、标记字形矩形与视口相交、书库保存位置。三次均为源块 3、UTF-16 偏移 624。跳到首页时标记消失，恢复原方向并两次返回后回到第二章的源块 2、偏移 0，旧标记清空。块号与偏移从 0 计。还核对了页缘、滑杆、PageUp／PageDown 和选区收起。

### iPhone 与 iPad 竖排查找、返回和手选连续滚动（2026-12-15）

复跑 `python3 -B native/tests/verify_apple_multilingual.py --device both --vertical-find-rotation-only`。iOS／iPadOS 18.1，两个隔离模拟器实装的 Release 可执行文件 SHA-256 均为 `ef2cf6b6dee4cb5df6855bfb5bf316fa9e479f9cb26817db440587a124a1ec56`。两册 LTR 书脊的日文 EPUB 直接放入临时书库，执行前后校验文件，未产生永久高亮。4 组均通过。

| 模拟器与初始布局 | 字列 | 高亮像素，依次为初选、横屏、返回、清空、清空后返回 | 从第二章横滑回第一章的原文偏移 |
| --- | --- | --- | --- |
| iPhone 16 Pro 单页 | 左起 | 15402 / 10268 / 15402 / 0 / 0 | 1786 |
| iPhone 16 Pro 单页 | 右起 | 15402 / 10268 / 15402 / 0 / 0 | 1786 |
| iPad Pro 11 英寸 M4 双页 | 左起 | 4486 / 4486 / 6729 / 0 / 0 | 1187 |
| iPad Pro 11 英寸 M4 双页 | 右起 | 6729 / 4486 / 6729 / 0 / 0 | 1162 |

从第一章查找第二章的段号 `2-0`。点第 2 处，下一处到第 3 处，横屏重排后确认相邻匹配按钮、列表选中行和着色，返回第 2 处。转回竖屏再到第 3 处，清空查找，逐次返回到第 2 处和第一章首句。直接读临时书库，四组的第 2、3 处偏移均为 116、168。手选连续滚动后点下一章，沿字列反向横滑回第一章。日文末句查找见原 `--search-only`，本项用不同段号区分同页命中。

iPad 首轮已居中选中第 3 处，输入框随列表滚到上方，测试错误地等待输入框出现。更正为校验查找面板和选中行，需要清空时滚回输入框，在新的 iPad 模拟器重跑通过。应用二进制未变，首轮失败未计入。临时模拟器、书库、测试包及截图均已删除。

### Android 手选竖排连续滚动与冷启动（2026-12-15）

普通可重排 EPUB 没有声明阅读方式时，手选连续滚动曾把多个独立的竖排区块上下排列，横滑到分块边界后无法继续。现在对包含竖排的书按相邻章节的写字方向划分滚动范围，同向竖排在一个 WebView 内横向连续滚动。进入横排章后，列表中只显示同一横排范围。保持原有按书、按格式和共用设置的优先级。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --vertical-inline-note-only`，退出码 0。Release APK SHA-256 为 `96877df293a5d0b3664be97a51d8003602cfe6e15ac055aea5fe8503f7f1522a`，仪器 APK 为 `2114453f894a42e25963a047efd058a0df698e3ca14f7edd7f91140cbca5e05a`。

| 隔离模拟器 | 右起竖排从第一章横滑进入第二章 | SQLite 源块、UTF-16 偏移 | 冷启动后锚点 |
| --- | --- | --- | --- |
| Pixel 6，Android 15 | 9 次 | 2、226 | 屏内可见 |
| Pixel Tablet，Android 14 | 4 次 | 2、876 | 屏内可见 |

两端均从菜单手选连续滚动，在同一 WebView 越过分块及章界，强制结束进程后核对保存的选择和原文位置。另用左起竖排混排样书横滑，进入横排章并返回。核对原文笔记、作者链接和切回单页后的无障碍操作。首轮手机在返回竖排时过早读取 WebView，等到页面已加载并可响应翻页后重新执行，两端通过。单独编译和两轮运行的临时目录已移除。滑动次数随屏幕大小变化。末段短于视口时「标为读完」的出现时机仍待专项验证。

### Android 手选滚动修复后的方向与原书指定滚动回归（2026-12-15）

使用 `2cc12e98` 的生产源码，重新构建未签名 Release APK，SHA-256 仍为 `96877df293a5d0b3664be97a51d8003602cfe6e15ac055aea5fe8503f7f1522a`，临时签名后 16 KB 对齐通过。按 [Android 多语言验收脚本](native/tests/verify_android_multilingual.py) 的 `verify_profile` 分别在新建的模拟器运行，退出码 0。以下为同一构建的最终结果，未与前述旧构建相加。

- 方向专项可用 `--device both --direction-only` 和 `--device api26 --direction-only` 复跑。Pixel 6、Pixel Tablet、Pixel 2 分别通过 4、6、4 组，合计 **14／14**。六组左右竖排的高亮均在屏内，旋转和首次返回时均位于 3:624，最终回到 2:0，标记清空。首轮手机在冷开和旋转重新分页时超时。仪器测试现在等新视口页码就绪，竖排冷开、重开和旋转沿用已有的 300 次轮询上限，页码、原文位置和可见性校验均保留。
- 另用 `--device both --vertical-authored-scroll-note-only` 对照作者指定连续滚动的 EPUB。Pixel 6 和 Pixel Tablet 均验证打开、编辑原文笔记、跟随链接和返回，强制结束进程后重新打开。两端两个进程核对的原文范围均为第 0 章 UTF-16 [8, 25)。手机首次点按未在时限内读到笔记弹窗，同一对签名包换用全新模拟器重跑通过。首次失败未计入，原因未确定。
- 本次临时书库、APK、测试记录和模拟器均已清除。独立清理预览无待删的遗留目录或过期候选，保留 8 份已固定的 Android 验收包。未替换发布包。

### LIB-03a Android 竖排连续滚动的读完按钮（2026-12-15）

旧版 `921508df` 在 Android 15 Pixel 6 复现了短末章无法完成的问题。距末列已在 1 CSS 像素内，首个可见原文位置仍在第一章的块 1、偏移 392，页脚停在「下一章」。修复后按当前字列方向和最后一组章节的实际边界显示按钮。点按时再次确认滚动位置，保留首列锚点，原地更新完成状态。

按 [Android 多语言脚本](native/tests/verify_android_multilingual.py) 的 `verify_profile` 执行，复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --vertical-finish-only`。Release APK SHA-256 为 `c7fa5e1fe16bf31a26dbb21a286bed44b9b6f655e91d255228632cf03049f3ea`，仪器 APK 为 `1b3b350db55f4a56e57e13824e8c02e623f429b06f6aa8c067546fa0eef8ea14`。隔离模拟器 **6／6** 通过。下表为完成时首列的原文块和 UTF-16 偏移，均从 0 起算。

| 日文 EPUB 布局 | 最后一块 | Pixel 6，Android 15 | Pixel Tablet，Android 14 |
| --- | --- | --- | --- |
| 手选连续滚动，右起短末章 | 2 | 1、260 | 0、878 |
| 原书连续滚动，左起长末章 | 2 | 2、542 | 2、554 |
| 原书逐章滚动，右起短末块 | 4 | 3、980 | 3、242 |

横滑至末列后退回正文，完成按钮消失，书籍仍可续读。再次抵达后主动点按，位置不变，原 WebView 仍在书尾，完成按钮禁用。长末章仅占一块，刚进入和旋转后均不能提前结束本轮重读，点按后计一轮。两个首读样例均为零轮重读。逐章滚动的非末章仍可进入下一章。此项只验收模拟器内的当次阅读，冷启动、笔记与真机另计。

### iOS 收到云端进度后的续读位置与页码（2026-12-15）

接收其他设备的 TXT、流式 EPUB 位置时，旧版把原文索引分块当作本机屏幕页，沿用原有总页数。现在只在接受了不同位置时清除过期页码、总数和旧视口，保留原文位置和续读入口。未变更的位置保留本机排版。PDF 和固定版 EPUB 直接使用经校验的物理页面。

iPhone 16 Pro，iOS 18.1 隔离模拟器，Debug 临时签名。通过 `native/ios/check.sh` 指定该模拟器，带 `-parallel-testing-enabled NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=YES -only-testing:SeaReaderTests/MobileCloudSyncTests`，**20／20** 通过，用时 94.851 秒。首次禁用签名导致钥匙串报错 `-34018`，该轮未计入。临时设备和构建已清理。

- 新用例的 TXT 共 100 行、799 个 UTF-16 单元，索引只有一块，实际排版超过一页。阅读期间延后套用其他设备的位置，关书后接受偏移 400，重新载入书库并按原文位置映射到本机排版的第 51 行。再次同步未向云端反写新位置。随后出现冲突仍能核对保留的本机锚点。
- 另验流式 EPUB 切章、PDF 物理页、固定版 EPUB 同页片段与视口、换页后保留总数、单本下载、WorkOS 会话重试和账号隔离。此轮为原生模型、文件与钥匙串回归，服务端用模拟传输，未向线上发送书籍或登录信息。

### iPhone SE 与 iPad 同步冲突处理后的首页续读（2026-12-15）

按 `python3 -B native/tests/verify_apple_workos.py --progress-review` 的签名 Debug 构建与 [界面用例](native/ios/UITests/MobileCloudAccountTests.swift) 验证，使用本机隔离服务、测试身份和临时钥匙串。系统均为 18.1，实装可执行文件 SHA-256 均为 `6b130db5dfa740186e649d6a9bbb9ccef4d5fb610e8e2e547b6717f8c8538be4`。两台模拟器均通过。

- 初始 TXT 位置为 21，预置本机第 2／19 页。先取消冲突选择，终止后重开，续读卡仍显示第 2／19 页。首次提交时其他设备增加一个候选，应用要求重新确认。iPhone SE 第三代在辅助功能大字号下选用较早的位置 230，iPad Pro 11 英寸 M4 保留云端当前的位置 75。两台均提交两次，候选数从 2 变为 3。
- 在账户页通过系统分享扩展接收 EPUB 后，上传入口原地刷新，没有额外网络请求。关闭设置，返回首页，TXT 卡片仍有「继续阅读」，未读出旧页码或源分块。核对书库原文位置与云端一致，页码和总页数均已清空，冲突与待发队列为空，原件字节未变。
- 首轮脚本在接收分享后直接查找续读卡，此时应用显示书库。补上切回首页的操作，使用相同应用二进制重跑通过。首轮未计入。临时目录、设备、样书已删除。本节点未请求线上身份或修改 WorkOS 配置。

### Android 书尾修复后的竖排笔记回归（2026-12-15）

使用 `e7442ace` 书尾专项同一对临时签名 APK，未重新编译。按 [Android 多语言脚本](native/tests/verify_android_multilingual.py) 对应模式在独立模拟器串行执行。最终两项退出码均为 0。

- Pixel 6，Android 15，`--device phone --vertical-inline-note-only`。手选连续滚动后横滑 10 次进入第二章，原文块 2、偏移 382。强制结束进程后重开，原文位置在屏内，笔记与无障碍动作通过。
- Pixel Tablet，Android 14，`--device tablet --vertical-authored-scroll-note-only`。原书指定连续滚动，重启前后均使用竖排滚动视图，笔记原文范围保持在第一章 UTF-16 [8, 25)。
- 手机此前一次未检测到首次横滑，一次因 Google 字体服务所在进程退出而被系统结束，两次窗口未获得焦点。均未计入通过数。换用新模拟器完整复跑通过，未由此判定实机稳定性。基线、修复及笔记复跑的四个临时目录均已清理。

### LIB-03a iPhone 与 iPad 竖排书尾、重读和冷启动（2026-12-15）

竖排连续滚动现在独立判断最后一组章节和 WebKit 实际滚动边界，按字列方向识别末列。保存的仍是屏幕前端原文位置。实测发现重新对齐前端文字和页边距后，可能距书尾差几个像素，末句可见却显示「下一章」。现在仅在差距不超过一列且滚到边界后采到相同原文锚点时，恢复末列对齐。

通过 [Apple 多语言脚本](native/tests/verify_apple_multilingual.py) 的 `verify_runtime` 执行，复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device both --vertical-finish-only`。两台隔离模拟器均为系统 18.1，Release 实装可执行文件 SHA-256 为 `b379fa1e42e14a8c6524aa5023e7f520e579543135f3d79be56ed4e6ca514163`，**4／4** 通过。下表的章从 1 起算，原文偏移是从 0 起算的 UTF-16 单元。点按前、点按后和重新启动时一致。

| 日文 EPUB | iPhone 16 Pro | iPad Pro 11 英寸 M4 |
| --- | --- | --- |
| 右起，LTR 书脊，手选连续滚动，短末章首读 | 第一章 637 | 第一章 439 |
| 左起，RTL 书脊，原书指定连续滚动，长末章重读 | 第二章 626 | 第二章 428 |

- 两册分别把字列顺序和书脊方向设为相反。短末章已在屏内时可完成，即使前端仍在第一章。长末章只有一个正文分块，刚进入时不能完成。前一组短章仍显示「下一章」。回滑、横竖屏切换与到边界继续滑动均不结算。
- 首读点按后清除想读状态，重读点按后仅结束原轮次。冷启动再开时「已读完」禁用，完读时间和轮次不变。原件逐字节一致，无新增高亮。首次测试中 WebKit 把多列合并为一段可访问文字，又把屏外左列坐标截为零。改以独立书内链接定位首末句，排除被截断的列。测试定位失败和修复前的冷开失败均未计入。
- 在 iPhone 16 Pro 18.1 用 `native/ios/check.sh` 和临时签名复跑 23 项 MobileLayoutTests 及 1 项 MobileLibraryTests，合计 **24／24** 通过，含 WebKit 原文位置、竖排、查找、选区和重读。最终构建的测试设备、书库和工作目录已清理。未覆盖真机或外置键盘。

### Android 同步后的首页页码和连续续读（2026-12-15）

应用云端位置时，TXT 和流式 EPUB 从数据库清除旧总数，只有匹配新位置的本机分页结果才能显示页码。保留「继续阅读」操作。使用已打开的文档区分流式与固定页面，PDF 与固定版 EPUB 记录物理总数。未接收新位置的旧记录不作批量改写。

按 [Android 多语言脚本](native/tests/verify_android_multilingual.py) 一次构建后复用 `verify_profile`。73 项构建任务成功，16 KB ZIP 对齐通过。未签名 Release APK SHA-256 为 `4f7d6cfd5422e5b880193b9d16778ea59f02bb37d0e5833bc0a76089a17e61eb`，临时签名应用为 `e628678d51453123b42b4a62b1a2181b8bbe2cc7ca89ac8f7fb52d81bb57c0fc`，仪器 APK 为 `060f85b2d3255de5832d41fbec64f27e64dfac6daa1bf055e6d8b6e7b2c93972`。各轮核对安装后的摘要。

- `--device both --cloud-account-switch-only` 在 Pixel 6（Android 15）及 Pixel Tablet（Android 14）各 **7／7** 通过。100 行 TXT 仅有一个分块，接受第 51 行的偏移 400 后，原本与首行匹配的第 1／8 页失效，无页码和进度条。新测量结果与偏移 400 匹配后显示第 5／8 页。第二章开头和固定版第二张都无文字偏移，仅后者显示第 2／2 页。核对了原生卡片、进度条和无障碍描述。未测试实体设备 TalkBack 语音。
- `--device phone --continuous-source-sync-only` 手机通过，TXT 原文偏移 1720 → 1848，横排 EPUB 偏移 432 → 560，均在第 1 块（从 0 起算），验证视口、书签和按源位置重开。`--device phone --home-resume-cards-only` 亦通过，含三张卡片、第四本入口、返回后的可见性和键盘焦点。
- 手机首次显示固定版第 2／2 页时窗口未获焦点，未计入。保留焦点断言，用同一对 APK 在全新模拟器完整通过。使用隔离数据与模拟同步服务。五次模拟器运行和临时构建目录均已清理。

### iPhone 与 iPad 仅按同步原文位置续读（2026-12-15）

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --continuous-source-sync-only` 对应的 Release 构建与 `verify_runtime` 测试，实装可执行文件 SHA-256 均为 `9665507b43c23ca16618683b3e651050f7c1347a1cdda341d389b1beed23db7d`。iOS／iPadOS 18.1 隔离模拟器 **4／4** 通过。

按接受云端位置后的书库状态准备样书，首次打开前确认没有本地页码、总数或滚动视口。检查目标行紧贴阅读区顶部，退出时保留行中间的精确 UTF-16 偏移。再次打开，实际滚动后关闭，清除新生成的页码、总数及视口，冷启动从原文位置恢复。

| 设备 | TXT 第一章原始 → 重开偏移 | 横排 EPUB 第三章原始 → 重开偏移 |
| --- | --- | --- |
| iPhone 16 Pro | 1963 → 2024 | 563 → 624 |
| iPad Pro 11 英寸 M4 | 1963 → 2048 | 563 → 648 |

两端都核对了行的屏幕坐标、重新建立的本地分块、冷开后的精确原文锚点及原件字节。此处用本机隔离书库模拟接收后的状态，未发起网络同步。临时目录和设备已清理。

### 本机 WorkOS 注册入口和临时目录中断回收（2026-12-15）

- 用 `scripts/with-scratch.sh node website/workflow.mjs preview` 读取本机配置，在隔离的本地 D1 运行迁移。核对预览证书后，账户页返回 200，匿名个人信息返回 401。允许注册、WorkOS 已启用，旧邮件验证码关闭。网页和 iOS、Android、macOS、Windows 四个原生协议请求使用相同客户端与本机回调。四端均取得不同的请求，授权跳转 302，使用 AuthKit 和 S256。兑换前返回 202，模拟取消回调 303，取消后兑换 410。此项没有提交真实身份，也没有修改控制台或部署。真实四端结果见[内测账号联调](#workos-public-all-four-native)。
- `scripts/with-scratch.sh node website/workflow.mjs check` 的 27 项测试全部通过，无跳过，含模拟四个设备会话。HTTP 冒烟与部署预演成功。
- 使用管道过滤日志后按 Ctrl+C，曾在删除过程中失去目录归属标记，留下约 298 MiB 临时数据。本次已针对该预览目录清理。修复后直接运行预览并停止，目录和 8787 端口均已释放。再从带管道的命令中断预览，清理预览识别出一份约 285 MiB 的已解锁目录，下一次启动包装器自动回收。独立预览最终无待删项，8 份固定验收包保留。
- `scripts/with-scratch.sh python3 -B scripts/test_with_scratch.py -v` 两项通过。另在隔离目录实际验证正常退出、退出码 17、SIGTERM 及清理中强制终止。仅完整的清理状态能提前回收。过龄目录、活动锁、未标记目录、截断状态和符号链接目标符合保留规则。实测为 macOS，Windows 包装器保留原行为。
- 对本工作副本另外核对了无锁、无引用的旧临时数据，删除 38 个 iOS 生成的编译中间文件（38,355,820 字节）及两处空目录树。保留含 SeaReader 崩溃报告的旧诊断目录和未到期的空租约。

### iPhone 与 iPad 全部在读的格式、进度与同名书（2026-12-15）

- LIB-03 对照移动原型的首页与全部在读。修前在 iPhone 16 Pro 复现第四本 PDF 行只读出「Resume Volume 4、第 2 页」。修后首页和列表共用封面、书名、格式、重读状态和页码，列表补作者。已知总数时同时显示进度条，只有原文锚点时不推算页数。
- iOS / iPadOS 18.1 的 iPhone 16 Pro、iPad Pro 11 英寸（M4）隔离模拟器，运行 `python3 -B native/tests/verify_apple_multilingual.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --device both --home-resume-only` 对应的 Release XCUITest。实装可执行文件 SHA-256 均为 `42c9ff8e8727519a7f7a1bb330566decd0c09406c067f45d5fb969cf1cac6762`。
- 各用 7 个临时原件。首页横滑到第三本 PDF，打开第 2／2 页并返回到原卡。完整列表显示第四本 PDF 的格式和第 2／2 页，打开后仍为第 2 页。韩文 TXT 只有原文位置，列表没有页码。同名同作者的英文 TXT 和 EPUB 显示各自格式、已知的第 2／9 页与第 4 页，分别点开后检查可见的 `[1-09]` 及第二章 The Lantern，读取书库确认两份原件均打开过、TXT 偏移和 EPUB 章节正确。逐本比对原始字节。
- 初版测试给 TXT 只填了历史页码，重排后出现第 3／16 页。修订用例加上真实原文锚点，将重排前的列表页码和重排后的正文位置分别验收。旧版复现和初次失败未计入通过。另用 `native/ios/check.sh` 验证首页上限与重读恢复两项 XCTest。

### Android 全部在读的同名书、重读和本机页数（2026-12-15）

- LIB-03 原生列表改为可换行的两层文字。书名下方显示格式、作者、可用进度和重读状态。与首页共用页码校验，避免把同步传入的 TXT 原文块号或旧设备的页号当成本地页码。
- 用 `scripts/with-scratch.sh` 调用 Android 验收脚本的临时工程生成、Release 构建、临时签名和 `verify_profile(home_resume_cards_only=True)`，复跑入口为 `python3 -B native/tests/verify_android_multilingual.py --device both --home-resume-cards-only`。两台隔离模拟器实装同一份 16 KB 对齐的 Release APK，SHA-256 为 `73974c4380dbc77027f3f871c603f9b2845846ef4ac4dbe227854b4d6c89936a`，仪器包为 `a501f13b6fc8fd498aa0376c77446638e623e085285cb3dd0bc6070cceb19041`。
- 4 份 Harbor Notes EPUB 与 1 份同名同作者 TXT。完整列表选择重读 EPUB，第 2／2 页、第二章正文及重读状态均正确。TXT 用本地同步接口写入源块 1、UTF-16 偏移 1820，确认旧的 1／8 和源块号都不显示。点开核对南码头原文标记与偏移，返回首页后再进完整列表。Pixel 6（Android 15）两处均显示第 4／7 页，Pixel Tablet（Android 14）两处均为第 5／9 页。焦点恢复和关闭返回通过。
- 首轮手机检查未滚到屏幕外的首页卡片，后续一次未匹配系统大写的关闭按钮。修正测试操作，应用二进制未变。最终两台仪器测试均返回 -1，临时工程和模拟器均已回收。此项未使用网络或登录线上账号。

### Android 同页书签的原文摘录、搜索与精确跳转（2026-12-15）

- RD-04a。无名称和笔记的 TXT、流式 EPUB 书签按原文偏移读取第一个非空行。每条最多扫描 256 个 UTF-16 单元、展示 72 个及必要的省略号，保留组合字符，清掉文字方向覆盖符。EPUB 可以续读同章下一块，不取下一章的文字。原有名称和笔记优先，摘录进入本地筛选，不写数据库或同步。
- 通过 `scripts/with-scratch.sh` 封装 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only`，另外核对实装 SHA-256 和两种摘录的成功标记。Pixel 6（Android 15，1080×2400）及 Pixel Tablet（Android 14，2560×1600）隔离模拟器均为 arm64-v8a，Release APK 为 `be12efc7428d21d2fc56b4d07a4af1a8a5371e699eb3b04c3a13c77877ca81d1`，仪器包为 `9d4d1c425494ccddf6961a338de04454e28fd7609447a28c4defca0240e93752`。
- 两端均一次通过 6 项。TXT 的 T000000 与 T000001、EPUB 的 E000000 与 E000001 同页可分辨，小写搜索只命中第二条，菜单跳转的原文偏移均为 8，原始书签和笔记未改。另核对缺省位置、跨块与章末、空白、方向控制符、表情肤色修饰符及截断。既有 TXT、EPUB、PDF 第 2 页书签操作和 v29 迁移通过。仪器均返回 -1。手机临时截图核对两种格式原文各自可读。两台 AVD、构建、临时签名和截图已回收。

### iPhone 与 iPad 同页书签的原文摘录、搜索与重排（2026-12-15）

- RD-04a。对照 Windows 书签的原文预览，修复两条无名书签挤到同一页时只显示相同页码且无法按原文筛选的问题。按章内 UTF-16 偏移取首个非空行，最多扫描 256 个单元、显示 72 个单元及必要的省略号。过滤方向覆盖符，保留原文的自然文字方向。大 TXT 使用已有文本索引。笔记优先，摘录仅在面板内存中用于显示和搜索，不写回书签、笔记或云端。固定页保留原来行为。
- 用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --bookmark-previews-only` 对应的原生 Release XCUITest。首轮核对截图发现摘录继承了较浅的按钮色，调整为系统正文色并扩展整行点击范围。复测的实装可执行文件 SHA-256 为 `1b7f15f89417bc392ba372c96a9e85c3e227120ac94f478f5a3dfa882174e36a`。
- Scroll Ledger.txt 第一章和 Scroll Harbor.epub 第三章各放两条无笔记书签，原文偏移为 0 和 8。在 18 磅与冷启动后的 30 磅下分别确认同一页码显示两条不同的原文。输入 T000001 或 E000001 只剩第二条，点开 EPUB 能到 Last pier。重排后检查本机保存的章、偏移 8、原始书签数组和两个原文件字节均正确。
- iPhone 16 Pro 的 TXT 页数从 17 变为 25，EPUB 从 12 变为 17。iPad Pro 11 英寸（M4）的 TXT 从 11 变为 15，EPUB 从 8 变为 11。两台 iOS / iPadOS 18.1 隔离模拟器均通过，截图核对系统正文色和单条搜索结果。构建、书库和设备已清理。复用的同一安装包副本仅用于下项跨端专项。
- 用 `native/ios/check.sh` 和临时签名在 iPhone 16 Pro 复跑。书签预览、布局和书库 8 项、云同步 20 项、交换 23 项通过，0 失败。另 1 项 `testCrossPageTXTExchangeFromAndroid` 需要 Android 生成的文件，按 README 单独跑。同步传输使用模拟服务，覆盖钥匙串、账户隔离、冲突、撤销和原文位置。
- `scripts/with-scratch.sh node website/workflow.mjs check` 为 27／27，HTTP 冒烟和部署预演通过。用同一入口的 `preview` 核对证书、本机客户端和回调，注册开放，WorkOS 可用。网页和四个独立原生请求均使用 S256，四端依次通过待授权 202、取消回调 303、再次兑换 410。端口和临时 D1 已释放。本次没有新注册、登录真实身份或部署。既有线上记录见[四端同账号验收](#workos-public-all-four-native)。

### Android → iPhone → Android 跨页 TXT 往返补验（2026-12-15）

补齐本轮 iOS 交换套件中需要外部输入的一项。按 [README](README.md) 中的跨页 TXT 验收入口 在同一个 `scripts/with-scratch.sh` 临时目录串联以下步骤。

1. Pixel 6（Android 15）用 `verify_android_multilingual.py` 的 `--cross-page-txt-exchange-dir` 对应流程，导出 3,200 字节的 Windows-1252 TXT 和 1,076 字节的 Windows v1 阅读数据。未签名 Release APK 与本轮 Android 书签验收一致，临时签名后实装 SHA-256 为 `27dd23110ad4e5d51b1fbb765bb00c7dbe2bc7790052c38d9ed55567f0d9ad43`。
2. 在隔离 iPhone 16 Pro（iOS 18.1）预装上项 Release 并将这两个文件放入应用缓存。设置 `TEST_RUNNER_SEAREADER_ANDROID_CROSS_PAGE_TXT=1`，通过 `native/ios/check.sh` 以临时签名的 Debug 测试宿主运行 `MobileExchangeTests/testCrossPageTXTExchangeFromAndroid`。用例实际执行通过，重复合并两次、重开书库后只有一条标注，导出 1,169 字节。两份 JSON 的标注位置解析后完全相同，范围 [1296, 1306)，编码、原文、附注和琥珀色高亮一致。
3. 在新的 Pixel 6 模拟器上使用同一 Android 安装包，通过 `--cross-page-txt-return` 对应流程导入 iOS 文件。原来的两页分段均恢复，再合并仍只有一条标注，仪器返回 -1。

iOS 上轮 51 项加此项，共 52 项实际执行通过。此项验证本地文件交换，未走网络。往返测试退出码 0，临时应用、样书、交换数据、签名及模拟器已回收。独立清理预览没有可清理的遗留目录或过期候选，原有 8 份固定 Android 包保留。

### Android 同名书目的位置与书签冲突（2026-12-15）

- 修正 EPUB 本机内容块序号被显示为物理页的问题。选中冲突后按原书解析 TXT 正文偏移、EPUB 章和章内位置，PDF 显示物理页。读取失败显示位置不可用。格式和标题均相同时附文件指纹前 8 位。长标题和位置可换行。
- 在共享临时目录调用 `verify_android_multilingual.py` 的 Release 构建、签名和 `verify_profile(cloud_account_switch_only=True)`，复跑命令为 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only`。Pixel 6（API 35）及 Pixel Tablet（API 34）模拟器各 8 项通过。实装 APK SHA-256 为 `60e449c488b634e535416e164f9a625585b3316a0a61f2a3b5597d0b94554c38`，测试 APK 为 `db3f8ff867a14eb2bd2a9eef09ce39becb192b38c783bc0f902ef6dfbf68969c`。
- 四本同名书的原生弹窗分别核对 EPUB 第 2 章偏移 2619、TXT 旧记录偏移 1298、另一份 TXT 缺失及 PDF 第 2 页。选用 EPUB 第 1 章偏移 5 后核对数据库，其余三本不动。长书名书签两种选择、旧队列重试及回执丢失也通过。使用隔离模拟账号，未连接线上服务或核验 TalkBack 实际播音。临时构建及设备已清理。

### iOS 云端改名或删除时保留完整本机书签笔记（2026-12-15）

- 在修复前的 iPhone 16 Pro 18.1 模拟器上，先同步两条同为 240 个 UTF-16 单元前缀、尾段不同的书签。模拟服务删除第一条并改名第二条。复现本机内容丢失、缺少两条待确认记录，回归用例共 3 次断言失败。
- 现在云端改删可能覆盖完整笔记时，先让读者处理冲突。确认绑定当前账户、本机完整书签及云端版本。只把短名称写入云端和同步记录。第一次核对后又改动笔记、加载原书期间再改尾段，均保留新内容和待核对状态，直至选择与实际写入版本一致。验证冷启动重建、保留本机、接受删除、再次同步和短名称之外的文字未进入同步记录。
- 使用 `native/ios/check.sh` 和临时签名执行 `-only-testing:SeaReaderTests/MobileCloudSyncTests`，最终 21／21 通过，0 跳过，0 失败，99.014 秒。测试使用模拟服务和模拟器钥匙串。临时书库、编译结果和设备已清理。

### macOS 同步长书签笔记的冲突保护（2026-12-15）

- 核对 iOS 修复时发现 macOS 也将笔记缩短为云端名称。现在本机完整书签参与确认和写入前的核对。远端删除或改名会丢失本机尾段时，保留原文，待用户选择。面板展示本机完整笔记、TXT 偏移、EPUB 章节与章内位置或 PDF 页码。删除本机、删除云端及覆盖完整笔记增加确认。
- 在 macOS 本机用 `scripts/with-scratch.sh` 执行 `native/macos/Tests/smoke.sh`（swiftc 并发限制为 1），190 条 PASS。新增 8 条覆盖 240 个 UTF-16 单元之后的尾文、相同短名称的不同位置、确认后和写入前再次编辑、明确选择、重开以及两次读取 SQLite 同步记录确认未保存私有尾文。三语资源校验通过。
- 本机 SQLite 与模拟传输实测，面板编译通过。本项未实际点按 macOS 确认框，也未使用线上账号。

### iPhone SE 和 iPad 同名书签的两种删除确认（2026-12-15）

- 账户面板补上格式和原文位置。可展开本机完整笔记，并显示仅同步名称的提醒。删除或替换前，确认框列出目标书、位置和作用范围。过时的选择提示重新核对。按钮提供独立的辅助功能标签、位置值和至少 44 点的点击高度。英文和日文资源通过 `plutil -lint`。
- 复跑 `python3 -B native/tests/verify_apple_workos.py --bookmark-review`。在共享临时目录调用相同的构建及验收函数。iPhone SE 第三代（辅助功能大字号）和 iPad Pro 11 英寸 M4（默认字号）均为 18.1 隔离模拟器，实装同一临时签名 Debug，SHA-256 `19c00b8beef05e20d1ca10e95f3d87ea8279ea674969069f48ddc8f9e02a9465`。两台均通过原生 XCUITest 和模拟服务请求、书库与同步记录核对。
- 同一本 TXT 的书签名称相同。两次取消均不提交。重启后仅确认从本机删除位置 14、从云端删除位置 32。每台仅发出一次云端删除，版本为 2。位置 21 和 39 仍待处理，46 保留。再次启动后核对待办、本机原件、阅读位置、页数均符合预期。临时设备和目录已清理。未测真人 VoiceOver 播音。
- 本次另在 Chrome 的 SeaReader / Staging 页面核对应用和默认内测回调。用户提供的环境编号与该环境不同。未改控制台。运行 `scripts/with-scratch.sh node website/workflow.mjs preview`，比对应用、证书及本机回调。真实 AuthKit 托管页返回 200，含登录和注册入口。网页和四份原生授权请求使用 S256，四份原生请求分别通过待授权 202、取消回调 303、再次兑换 410。退出后本机端口和临时 D1 已释放。未重新注册或登录真实用户，四端同账号记录见[线上验收](#workos-public-all-four-native)。

### iOS 同名版本与长笔记复验（2026-12-15）

- 同名书在账户书架、原书操作、进度选择、书签及确认框显示格式。同名同格式再附原件 SHA-256 前 8 位。标识只用于界面，不修改书名、书签 ID 或同步数据。长笔记先显示名称摘要，页内可展开全文。
- `verify_apple_workos.py --bookmark-review` 对应的隔离构建和测试函数在 iPhone SE 第三代和 iPad Pro 11 英寸 M4（18.1）各通过一次。两台实装 Debug SHA-256 为 `824d67e2fc98d67939607cb95f43a3ebdf321a3cdec800774ee6ea6f2d47ff92`。同名两份 TXT 与一份 EPUB 的模拟云书架中，原件为 `e744e6d1…`。位置 14 和 21 的笔记前 240 个 UTF-16 单元相同。本机展开第 14 处可看到其尾文，未展开的第 21 处不显示尾文。核对同一版本在按钮和确认框中的标识，实际执行本机和云端删除，完整复查上项的选择、取消、重开及未改数据。同步记录不含私有尾文。临时书库和设备已清理。
- 另运行 `scripts/with-scratch.sh node website/workflow.mjs check`。4 条本地迁移、27／27 自动测试、HTTP 冒烟、部署预演通过。默认内测站另发起一次原生请求，WorkOS 客户端和内测 HTTPS 回调匹配，核对 S256、待授权 202、取消 303、再兑换 410。没有建立设备会话或部署新版本。

### 同名版本修改后的 Apple 进度冲突与系统分享回归（2026-12-15）

- 使用上一项实装的同一 Debug 可执行文件 `824d67e2…`，按 `python3 -B native/tests/verify_apple_workos.py --progress-review` 的 `verify_review` 流程运行。首次复用编译产物时漏复制样书清单，测试在准备书库时退出。补齐临时样书目录后用全新模拟器完成验收。
- iPhone SE（辅助功能大字号）与 iPad Pro 11 英寸 M4 在 18.1 上分别验证候选位置从两条变为三条。取消后重启可再次选择，第一次提交过时被拒，重新核对后手机选择偏移 230，平板保留偏移 75。每台两次提交。检查书库和同步记录保留正确原文锚点，重排前不显示旧页码。
- 两台均从系统分享接收同一 EPUB。保持账户面板打开，上传入口直接出现，额外同步与原件传输请求为 0。文件 SHA-256 为 `0365bbe91b0154f1b0bf8337405c1ef7f055311d792dacee1fbf8bdf3423a735`。使用隔离账户和本机模拟服务。设备、临时包和书库已回收。

### Android 长目录保留浏览位置和阅读工具（2026-12-15）

- 手机用系统单选目录标出当前章，平板停靠列表与窄窗目录共享浏览位置。首次打开定位当前章，手动滚动后重开回到浏览处。跳章、退回或换书时重新定位，不用目录的滚动位置覆盖正文。修复系统连续重建时，在原书尚未打开前把展开的工具栏保存成折叠的问题。
- 使用与 Apple 相同的 52 章 TXT，SHA-256 `de04ac9285ab3b61844a2024ab8df526f7934b3e664e261c2357e9ff4b07514c`。首次平板检查误把双页右下角的章标题和下一页正文首句视为必须同屏，改为核对章标题及数据库偏移。后续宽窄切换暴露工具栏折叠，修复后保留直接点击目录的断言。
- 复跑 `python3 -B native/tests/verify_android_multilingual.py --device both --directory-scroll-only`。本轮在隔离工程增量构建后用同一 `verify_profile`，实装 Release SHA-256 `f8909ab90ed974a84b6a5c15a49255d5ee65e7d193ee7b66f472e87e9b698270`，测试 APK `57d6632e48e0f7faa5e30cd2d13aed3e168054b9ce8913f8385d74a447e01c56`。16 KB 对齐及两台实装摘要均通过。
- Pixel 6 API 35，411 dp，118.93 秒。第 32 章居中，手动浏览到第 45 章。Pixel Tablet API 34，1280 → 540 → 1280 dp，67.70 秒。第 32 章浏览至第 47 章，窗口重建后继续保留目录与工具栏状态。两台均核对正文偏移 15225、返回第 1 章和另一册同目录书独立定位。仪器返回 -1，未见关联数据库或运行时异常。临时设备、书库、签名与构建均已清理。

### Android 页笔记写入重试、窗口重建与并发改名（2026-12-15）

- 以前点击保存后即关闭页笔记编辑器，写入失败丢失输入。现在成功写入才关闭。系统重建时只在内存保留对应书籍、目标记录、文本和选区。保存时在同一 SQLite 事务内比较原行再写入，书签或笔记已变化时不覆盖，保留草稿供复制核对。
- `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only` 对应的临时工程和 `verify_profile`。首轮手机旧摘录搜索控件拒绝输入，未计通过。未改代码复跑通过，再集成目录工具栏修复，手机和平板均在同一签名 Release 上跑完。实装 APK SHA-256 `d30bd24e995c2d1586298256126dd71a130cd979f8de24c5ca86b285cb877436`，仪器 APK `acbc86e0a6a5b785a58f972c59d321916e2f1ba4967fa5af0d0d75a4cb543006`。
- Pixel 6（API 35）和 Pixel Tablet（API 34）各验证拒写并重试、`Activity.recreate()` 后恢复输入再保存、云端改名后拒绝过时修改。页码均为第 2 页，原文块 1，目标 slot 1，三组偏移分别为手机 710／713／710、平板 636／639／636。检查长草稿含中文、表情和阿拉伯文，对照同块另一条、另一页、书签所属账户、云端名称和原件。
- 同次通过 v29 迁移、TXT 和 EPUB 偏移 8 的摘录、TXT／EPUB／PDF 键盘与触摸书签。两个验收进程均以 0 退出，仪器返回 -1，临时工程、签名和 AVD 已回收。此项是模拟器活动重建，未测试实体设备旋转或系统终止进程后恢复未保存草稿。

### iPhone 与 iPad 同页第二条书签的笔记归属（2026-12-15）

- 以 `40862226` 为基线，iPhone 原生 Release `f238300f7994665545fd1a494f6c88b43e57321b1b7dd3eade4dba96ba7b66a2` 复现。TXT 和 EPUB 选中偏移 8，返回标注面板后输入笔记，阅读位置仍为 8，但笔记写到了偏移 0 的第一条。现在分页顶端优先核对准确原文位置，编辑绑定书籍、书签 ID 和原文位置。已滚动的页面仍按可见正文定位。未推测或移动历史笔记。
- 对应复跑 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --bookmark-previews-only`。在临时工程调用相同构建、启动、验收函数。两台实装的独立修复版 Release 为 `672b3c5bb0394545922e03df690b77e71d6277b154c8101e762e3d846d72c2af`，不含并行账户界面改动。首次回读时已填内容的编辑器不再显示占位文字，改为按实际内容定位，再用同一应用重跑。
- iPhone 16 Pro 用时 200.944 秒，18 → 30 → 18 磅时 TXT 17 → 25 → 17 页，EPUB 12 → 17 → 12 页。iPad Pro 11 英寸 M4 用时 198.371 秒，TXT 11 → 15 → 11 页，EPUB 8 → 11 → 8 页。两台各通过六阶段。TXT 仅第 1 章偏移 8 写入 81008，EPUB 仅第 3 章偏移 8 写入 83008。偏移 0 仍为空，书签 ID、原件字节、换书、冷启动及翻页后跳回均核对。范围是 18.1 模拟器横排单页。
- 另以合入账户与页笔记两项改动的源码运行 `native/ios/check.sh` 临时签名 iPhone 16 Pro 测试。书签摘录 3、云同步 21、布局 82、书库页笔记 1、交换 23 通过，共 130 项通过，0 失败。131 项中的 `testCrossPageTXTExchangeFromAndroid` 依赖 Android 当场生成的文件而跳过，见上方 12 月 15 日跨页 TXT 往返专项，未重复计入。临时设备、书籍和构建均已回收。

### iOS 页笔记、书签与账号同步分离（2026-12-15）

- 原先页笔记共用书签名称，单独记笔记会创建云书签，移除书签也可能删掉笔记。现在两个操作独立，已有同位标记优先沿用 UUID。只写笔记不上传，不在离线请求、书签名称或账号同步记录里存正文。旧书库没有新增字段时沿用原书签名称规则，第一次独立编辑保留原有名称。已传到其他设备的旧名称不会被自动清除。
- 读写使用打开编辑器时的完整记录和原文位置对照。落盘失败或原记录发生变化时保留草稿，避免丢失或覆盖。仅有笔记的行在 Windows v1 文件里只生成页注。TXT、流式 EPUB、PDF 和固定版 EPUB 分别验证同位合并、重复导入及回导。固定版同一物理页的片段书签不重复添加。
- 隔离 iPhone 16 Pro 模拟器，iOS 18.1，临时签名。在 `native/ios/check.sh` 运行 136 项，书签预览 3、同步 23、交换 25、布局 82、书库 2，共 135 通过，0 失败。依赖 Android 新导出文件的一项跨页 TXT 用例跳过，留给文件往返专项。本次使用模拟云传输和真实模拟器钥匙串，含离线重试、云端改名／移动／删除、重加书签、切换账号与过期冲突。没有操作线上账号。
- 本节点记录数据层与同步回归。原生界面增加分别保存笔记和添加／移除书签、按两类筛选、写入失败留稿和完成前保存，另做 Release 界面验收。

### Android 选区笔记与已有标注在界面重建后保留草稿（2026-12-15）

- 在修复前的 Pixel 6 上重现了 3 类丢稿。TXT 与 PDF 新选区拒写后，再次创建 Activity 时输入框消失。跨两个分段的 TXT 旧高亮在恢复可写后重建也丢失草稿。失败结果未计入通过。
- 现在编辑器随阅读界面恢复原书、原文范围、输入、光标选择和样式。写入时同时检查书籍导入版本、编码、分页依据、原标注和全部分段。遇到其他编辑时拒绝覆盖，并保留当前文字。PDF 改样式保持原选区。
- `python3 -B native/tests/verify_android_multilingual.py --device phone --annotation-drafts-only` 及 `--device tablet35` 对应流程，使用同一临时签名 Release 在两个隔离 Android 15 API 35 arm64 模拟器上验证。每台 5 组仪器均为 -1，宿主均为 0。未签名 APK SHA-256 为 `6bd72c4e0bb22d95573728b63f8000b8d8e8bdc841e6de21e6afaa124f158a48`，签名后为 `b52ea9a76ffb6379114994d5ab48d6907be6a4b0bb61dc7bc1be2f8a105e9c4f`。
- 两端 TXT 双段、EPUB 单段修改都通过拒写、重建、重试、样式恢复和并发修改保护。PDF 第 2 页新增与修改、放大、双页、连续阅读、进程重开和 Windows v1 文件往返通过。直接选中文字的范围分别为 TXT [19,37)、横排 EPUB [39,57)、竖排 EPUB [27,45)，均回读 18 字原文。平板 TXT 有一次通过原生菜单动作分发添加笔记，未计作全程触摸。未测试杀进程恢复未保存草稿或实体设备。

### 独立页笔记与书签实际往返，补齐 iOS 跨页 TXT 输入（2026-12-15）

- 同一临时目录内按 README 的跨页 TXT 流程实测，Android 未签名 Release SHA-256 为 `557e575f57bae38ed4c66cd5ec73e568442eeb745c2226800bb41fec625c387c`，临时签名同一 APK 分别安装到两个全新的 Pixel 6 API 35 arm64 模拟器。
- 首台生成 3,200 字节 Windows-1252 TXT 和 1,955 字节 Windows v1 JSON。iPhone 16 Pro 模拟器 iOS 18.1 实际接收文件，临时签名 XCTest 连续两次导入，重开书库，导出 2,062 字节 JSON。第二台 Pixel 先删除临时书的所有原标注并确认空库，再两次导入 iPhone 的原文件并复导。两台仪器均为 -1，宿主正常退出，临时文件、签名及模拟器已回收。
- 两份 JSON 均只有 1 个书签、3 条标注。1288 为独立页笔记，1312 为带书签的页笔记，1296 至 1306（不含末位）为横跨两个页面的 10 字高亮。原文、两处中文与表情笔记、书签坐标、编码和高亮分段全部一致。此处测试 Windows v1 格式，未启动 Windows 客户端。
- 同批 iOS 55 项全部执行通过，含上轮跳过的跨页 TXT。书签预览 3、同步 23、交换 26、书库 3。已修正新下载的云书签名称被当作页笔记导出的问题，原生下载回归另验带名称的纯书签导出后只有书签、没有虚构注释。旧书库保持可读。
- `scripts/with-scratch.sh node website/workflow.mjs check` 本轮 27／27、Wrangler HTTP 冒烟和部署预演通过。未新建线上账号、未部署，未改 WorkOS 环境。对照[原生四端在线同步记录](#workos-public-all-four-native)时请区分本地文件交换和在线同步。

### Android 自定义书架按显示顺序追加和重新加入（2026-12-15）

- 修复已移出成员残留手工排名的问题。单本、批量加入和编辑书架成员时保留原有成员顺序，新成员按来源列表显示顺序追加。重新导入前也会排除该书架的失效排名。内置书架和原书不变。
- 使用上述 README 书架专项，隔离书架功能构建，同一临时签名 Release 安装到 Pixel 6（1080×2400，420 dpi）和 Pixel Tablet（2560×1600，320 dpi），Android 15 API 35 arm64。实际回读应用 SHA-256 均为 `357b1a079ff5cb48265e66a8d910a44116632d5c8198de00eff0696ac5eaccbb`。手机 90.17 秒、平板 162.41 秒，两台均通过。首轮手机测试用固定标题查找已改为当前书架名的入口，修正用例后用相同应用重跑。
- 两台均按 B、A 点击，列表顺序 A、B，新建得到 A、B，追加到 G 后得到 G、A、B。移出 G 后为 A、B，重新加入后为 A、B、G。重开 SQLite 并重建 Activity 后核对屏幕书卡顺序，应用相关崩溃及连接池告警均为 0。此项未杀进程。
- 编译器参数类型提示修正后用 `python3 -B native/android/check.py --console=plain --max-workers=2 :app:testDebugUnitTest --tests com.matthewdailytools.seareader.CollectionOrderTest` 在合入其他节点的源码上复跑，4／4 通过，无跳过。另用 SQLite 隔离检查失效排名、未排名成员和事务回滚。临时目录、安装包和设备均已清理。

### iOS 自定义书架顺序与紧凑导航栏（2026-12-15）

- 批量勾选按来源列表显示顺序加入新书架或已有书架。移出成员的同时移除该架旧排名，重新加入时排在原有成员之后。补齐旧书库中尚未排名的成员，保持其他书架的手工排序。测试另验拒写后成员和排序一起回退、单本重加、旧排名及 Windows v1 文件补入成员。
- iPhone SE 打开长名称书架时，导航栏曾把书库显示和导入按钮收进更多菜单。紧凑书库现把筛选放到左侧，显示和导入留在右侧。平板保留侧栏。首轮复测通过了重加和持久化，但测试的启动参数锁住标题排序。改成从原生菜单选择书名及手工排序后重跑，首轮未计入。
- 用 `verify_apple_multilingual.py --batch-shelf-only` 对应流程分别在 iPhone SE 第三代、iPad Pro 11 英寸 M4 的 iOS 18.1 模拟器上实装，同一 Release 可执行文件 SHA-256 为 `ab4ba2e07597c0617cdaac58dfc13b8a287af4bced9ac8fa4af0b1b1e140a6f1`。两台均通过重加专项和完整批量操作。
- 先按书名显示，逆序点 ko、en，得到 en、ko。再加入已存在的 ko 和新书 zh-hans，成员无重复。移出 ko 后冷启动，核对收藏、书架和三本原书记录，再从全部书籍重新加入 ko。文件排名和实际书卡坐标均为 en、zh-hans、ko。模拟器及临时目录均已回收。

### iOS 独立页笔记、筛选与拒写重试的 Release 界面验收（2026-12-15）

- `verify_apple_multilingual.py --bookmark-previews-only` 对应流程，iOS 18.1，分别指定 `--device iphone-se` 和 `--device ipad`。两次最终安装的应用源码与测试文件均与工作区逐文件一致。iPhone SE 第三代的可执行文件 SHA-256 为 `b293126c7bbddcef9d8aca11a47328dbbf45895d970d4b958f479facc536cbd3`，iPad Pro 11 英寸 M4 为 `b59831a84eb0db4914ecc65676ea66574c02a2513dc6b6ea7e6b4cf98b8ab2e1`。两次退出码均为 0。
- 设备各自导入 Scroll Ledger.txt 和 scroll-harbor.epub。每本原有两个同页书签，位于 0 和 8。18 号字搜索第二个书签，改为 30 号字再定位，临时把书库索引替换为非空目录。写入失败显示错误、保留草稿和旧数据。恢复后重试，移除及重加书签，原笔记和 UUID 保持不变。
- 冷启动后恢复 18 号字，翻到下一页只写笔记。全部标注有 3 行，书签筛选只列原有 2 行，笔记筛选只列带笔记的书签和独立页笔记。重开编辑器并跳回第二条，核对 TXT 第一章和 EPUB 第三章原文位置 8。两份书的字节、两个书签原 ID、空云名称、页注内容及仅笔记状态逐项核对通过。
- 未通过的调试轮次单列。小屏第三行在惰性列表视口外，iPad 按整屏坐标滑动又落在弹窗外，改从“已保存”分区标题滑动。另外两次复测在 18.1 的 `XCTAutomationSupport` 日志回调中 SIGSEGV，触发线程均经过系统高日志量隔离。仅在这个 UI 用例启动应用时设置 `OS_ACTIVITY_MODE=disable`，保留所有交互、磁盘断言和正常应用日志配置，重跑两台通过。
- 已回收本次隔离模拟器、临时书库、生成的样书及两份对应的测试日志回调崩溃报告。独立清理预览无可回收的遗留目录或过期候选包，保留 8 份已固定的 Android 验收包。未使用真机，未重新签发发布包。

### WorkOS 官网撤销手机后四端重连（2026-12-15）

- 在 Chrome 打开 SeaReader / Staging 应用的 Redirect URIs，确认 `https://localhost:8787/auth/callback` 与默认的 `https://seareader-staging.onlinefreetools.org/auth/callback`。给定 Users 链接使用另一环境编号，未更改任一环境。按 `scripts/with-scratch.sh node website/workflow.mjs preview` 启动隔离站点，注册开放，WorkOS 可用，旧邮件验证码入口停用。网页授权跳转到真实 AuthKit 托管页面，HTTP 200，含登录与注册入口。使用本地应用标识核对授权 URL 和本机回调，取消网页授权返回 303。
- 对本地站点分别以 Windows、macOS、iOS、Android 为设备名调用原生协议，逐次检查独立的客户端和 WorkOS S256 验证、待授权 202、取消回调 303 及再次兑换 410。结束预览后确认端口释放，临时站点及 D1 已清理。
- 扩展 [四端登录与同步测试](website/test/workos.test.mjs)。在测试提供方和隔离数据库中，Android 退出重登后，再由同一账号的网页设备列出五个会话，按设备 ID 撤销 iOS。旧会话读取和上传进度均为 401。iOS 用新设备 ID 重登后，旧会话仍为 401，设备列表中的 ID 和四端的书目、进度、韩文书签、游标均与预期一致。
- `scripts/with-scratch.sh node website/workflow.mjs check` 完成 4 条本地迁移、27／27 项自动测试、Wrangler HTTP 冒烟和部署预演。未修改线上数据或部署。此次真实认证到托管页与取消为止，完整线上登录及四端实装同步见[此前记录](#workos-public-all-four-native)。

### SRC-02 识别伪装成 EPUB 的下载页面（2026-12-15）

- 用 [FormatFeed 故障服务](native/tests/FormatFeed/server.py) 返回 HTTP 200、带 UTF-8 BOM 和前置注释的登录网页，分别标成 `application/octet-stream` 和 `text/plain`。修订前 Android 15 Pixel 6 的 DownloadManager 将 masked.epub 报为成功 8，预期失败 16。修复后，队列、预览和入库均拦截这两种页面，明确选择 HTML 的同一内容仍能预览与入库。服务恢复后从原任务重试，取得真正的 EPUB。
- Android 在后台检查文件开头 4 KiB，打开文件时还在同一个描述符上做定位读取，覆盖系统刚完成、队列尚未刷新时的操作。以 `125fbc1f` 加下载修复与用例，在 Android 15 的 Pixel 6（1080×2400，420 dpi）和 Pixel Tablet（2560×1600，320 dpi）使用 [故障验收](native/tests/verify_android_multilingual.py) 的 `--download-faults-only` 流程，两端各通过一次。原生重试、重试原件字节比对、合法 HTML 预览模型和原生入库、断流、空文件、超限和换版均通过。无应用崩溃或数据库连接池警告。未签名 APK SHA-256 `43720bb009e533ae280432e1e46e033c1674e28b001ecf134774741af81471bf`，两台回读安装包 SHA-256 `60c34fdcd51a24eafbbbe070bfa88f398611eace08f6e93bb31d871d4efa4dbc`。16 KiB 对齐通过。
- iOS 在发布下载前对完整文件的前 16 KiB 复用阅读器的标记识别，并拒绝未声明的 HTML 和 XHTML 响应。iPhone 16 Pro 模拟器 18.1，按 README 为 `native/ios/check.sh` 配置两个本地 HTTP 地址，Release [MobileSourceTests](native/ios/Tests/MobileSourceTests.swift) 26／26 通过，无跳过。包括真实 HTTP 的两类错误响应、重开与恢复、同书去重和明确 HTML 入库。另以 URLProtocol 模拟 206，把带 XML 声明的网页根标记保存在续传前段，验证失败且移除续传文件。共用解析器的 `native/macos/Tests/smoke.sh` 输出 190 条 PASS，退出码 0。
- 以上为有界的文件开头检查，未覆盖任意网站或真机。临时下载源、测试书库、模拟器和编译中间文件均由各自测试入口回收。

### 移动端首页快捷操作交互原型（2026-12-15）

- [四端原型](SeaReader-四端原型.html) 的移动首页补上导入、搜索书库、书库外观和设置。iOS 在标题上方分两组排列，搜索在独立面板即时显示匹配的书目，选书后可返回首页。Android 在标题后显示图标，空间充足时加文字，提交搜索后显示全库匹配结果。两端外观与各自设置共用同一选项，支持跟随系统。Windows 与 macOS 保留桌面导航。
- 在临时环境用 Chromium 对本地 HTML 跑 8 组交互，iOS、Android 各覆盖 320／375 像素宽手机与 768／1024 像素宽平板，含标准与辅助字号。修正 iOS 平板图标按钮宽度 22 像素、Android 手机按钮高度 44 像素的问题。最终两端目标分别至少 44×44、48×48 CSS 像素，内容区无横向溢出。逐组切换深色和系统外观、取消搜索、按作者搜索、打开与返回。两端还选择韩文文件名，检查设置、示例登录取消／完成、同步、上传确认、远程撤销与退出。无脚本异常。
- 此项为浏览器原型测试，仅模拟文件和账户交互。原生应用与 WorkOS 实际授权单列。

### Android 原生首页导入、搜索、外观与设置（2026-12-15）

- Kotlin 和原生 Views 在首页提供四个入口。窄屏保留图标和无障碍名称，标题空间不足时单独分行。平板按当前字体和可用宽度测量后决定是否显示图标旁文字。首页搜索取消保留书库原筛选，提交后查全库。从首页选文件不会因旧搜索词而隐藏刚导入的书。
- 复跑 `python3 -B native/tests/verify_android_multilingual.py --device both --home-shortcuts-only`。此次使用同一临时签名包分别调用两台 API 35 模拟器的验收流程，并补跑已有首页续读仪器。Pixel 6 在 411 dp 英文标准字号与 320 dp 中日英 200% 字号，Pixel Tablet 在 800 dp 英文标准字号与中日英 200% 字号，8／8 通过。平板标准英文和放大中文保留图文，放大日文和英文自动收为图标。逐项核对原生按钮实际点击范围至少 48 dp、搜索与取消、外观保存及设置。
- 两端都从系统文件选择器取消一次，搜索不存在的书名，再从首页导入 HomeHarbor.txt，核对入库字节及显示结果。续读回归 2／2，重读 EPUB 在 2／2，TXT 从源位置恢复后，手机为 4／7，平板为 3／5。首台平板启动时模拟器系统进程无响应，未跑到业务步骤，重建隔离设备后通过。没有修改系统异常处理规则。
- 以 `125fbc1f` 加首页改动单独打包，未签名 APK SHA-256 `e55d82a1f96fc89cac8fe648ebd13b25898d00515318abb2ef6e9e944e5d5933`，签名后 `bb4370747d8efcd271cb8abc21c38d2bf5f61f4c07bf63d3231a515a90aa681d`。未进行真机或正式签名验收。

### iOS 来源目录下载、预览、导入及返回（2026-12-15）

- iPhone SE 第三代与 iPad Pro 11 英寸 M4 在 iOS 18.1 模拟器上通过，两个设备复用同一 Release 构建，主程序 SHA-256 `e9a4cc4537ab10e6b01abf8018a07c4cdcd0ce8fada960ed61465bc03e19e4e4`。临时目录内生成项目并调用 `verify_apple_catalog_return.verify_devices`，复跑入口为 `python3 -B native/tests/verify_apple_catalog_return.py --device iphone-se --device ipad`。
- OPDS 长目录 Open Volume 31 返回前后纵坐标分别为 591.5 → 591.5、1058.5 → 1058.5 pt，冷启动回到原条目，坐标分别为 393.5、751.0 pt。书目预览前后偏移不超过 1 pt，预览中冷启动能回到正文，再返回来源条目。首轮手机测试仅检查屏幕内行数，改为逐行滚动并按名称核验状态后，两台设备均完成全部断言。
- `ledger.txt` 普通下载、传输中请求预览、完成后再预览和导入共一次 HTTP 请求。`direct.txt` 直接导入。验证 503 后普通重试不自动入库，主动取消和离开目录后也不会误导入。清理已完成任务并冷启动后仅两本入库且可读，SHA-256 分别为 `a12b3e1c8cda58c19ce38fd1311fef835623aca795f6182b9a2efa91b6258d01`、`f328bcbefa4ccc51a545e89ff527365d5eb9f53d0be8b679d40fece22b7b9999`。
- 另在 UI 构建后限制任务复用条件为链接和文件格式均相符。iPhone 16 Pro 模拟器 iOS 18.1 重新构建，`MobileSourceTests` 27／27 通过，含同一网址不可把已下载 HTML 复用为 EPUB 的回归。

### Android 原生目录下载、预览、导入及返回（2026-12-15）

- 在普通下载按钮旁新增操作菜单。预览可回到原条目，离开目录或应用暂停时清除待执行的预览和导入，传输保留在系统队列中。相同网址的 HTML／XHTML 任务不会直接充当 EPUB。
- API 35 arm64 模拟器 Pixel 6 与 Pixel Tablet 各使用同一对 Release 应用和仪器包，分别完成热返回和强制停止后冷开。普通返回位置差断言不超过 2 px，冷启动无需滚动即可找到原控件，实测两次返回与初始坐标一致，手机为 2043 px，平板为 2238 px。各设备本地服务 `ledger.txt` 和 RSS `direct.txt` 各一次，`recover.txt` 404 后普通重试 200，`same` 两次请求分别检查网页格式复用和 EPUB 拒收。复点已入库书目没有重复，取消和离开目录均无误导入。
- 复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --catalog-download-actions-only`，平板改为 `--device tablet35`。平板额外回归 `--catalog-refresh-position-only`，插入九条同名项前后第 25 至 38 行坐标不变。手机追加旧刷新测试时 ADB 已离线，未计入。平板启动时系统界面短暂未响应，等待恢复后通过。
- 基于 `4b1b1279` 和目录补丁单独构建，未签名 APK SHA-256 `6e6578f2289d85832dccde80fbc82346ca6857bfd89515a697890f0991306f7b`，签名后 `cef3affa9584db02558a3ed29c6e08be24fd2e1810672a2c81fde04240ab663a`，仪器包 `53846f3d73a4c49a7d2720f96a01a8e85b2b9e70aacde092066a5539f6c8c73f`。临时 AVD、构建和测试数据已回收。

### iOS 首页导入、全库搜索、外观及设置（2026-12-15）

- SwiftUI 首页两侧提供导入、搜索、外观及设置。搜索结果与全部在读共用原生列表，搜索范围独立于书库页的分类。通过 `UIDocumentPickerViewController` 选择系统临时副本，等面板关闭再导入。多选成功显示并向旁白播报处理份数。应用只清理本次返回的自身临时目录中的普通文件，书库原件和系统提供方原件另验。
- Release iOS 18.1 的 iPhone SE 第三代与 iPad Pro 11 英寸 M4，合并目录功能后的主程序 SHA-256 `c7d3cb9dda95f6c2267141917603bbf3c9d733f61bff4a2acc444e97abb15a46`。复跑 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --home-actions-only`，平板改用 `--device ipad`。先取消选择，再从十二份样书中选择英文和韩文 EPUB，检查数量提示与原件、入库字节及无临时残留。四种外观逐一选中，重启后设置保留墨色夜读。从收藏切回首页，先搜空结果，关闭后重搜 Harbor Reading Log，打开正文再返回，书库仍为收藏。首轮小屏搜索时导航栏只显示取消，修正测试先退出输入状态再关闭。
- 首页和文件选择器初版主程序 `25b3a9236436f9b14c3098f9914d8497a704e40034e06f0a19be34bee6a7f7db`，尚未合入目录操作与数量提示。iOS 18.1 上两台设备的 `--home-resume-only` 均通过，含续读卡、全部在读列表、TXT／EPUB／PDF 阅读返回及七份原件核对。26.4 上 iPhone 16 Pro 从书库、iPad Pro 11 英寸 M4 从首页实际多选六种语言的 TXT 和 EPUB，均入库 12／12，逐本核对 SHA-256、提供方原件和临时副本。平板还通过搜索和主题检查。此项验证文件交接，未重新逐章验收全部排版。
- iPhone 16 Pro 18.1 的 Release XCTest 选跑云同步、阅读数据交换、书库及来源共 137 项，135 项通过，0 失败。未提供 Android 跨页 TXT 交换文件与可选 KindleGen 混合样本，两项跳过。已验证临时文件清理只删除指定副本，未实测实体设备或旁白语音。
- iOS 18.1 的 iPhone SE 多选十二份文件时，首轮 SwiftUI 打开原件与后续 UIKit 复制模式都曾只收到六份 EPUB，未出现应用导入失败提示。系统在点击打开时记录六次 `fileproviderd` 无法取得本地文件地址（-1005）。尝试辅助应用逐份原子写入也未消除遗漏，已撤回该尝试。此轮 18.1 混合批量导入未通过。首页双书用例与十二份混合导入独立，后者仍逐项要求全部选中、入库并核对哈希。

### iOS WorkOS 钥匙串提示与最终首页版文件交接（2026-12-15）

- 在 iPhone 16 Pro、iOS 18.1 模拟器上，先复用了没有签名的阅读专项包。授权前出现“无法保存同步状态，请检查书库和磁盘空间”，未打开 Safari。复查代码确认钥匙串错误和书库文件错误共用提示。改用标准 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --cloud-browser-only` 隔离签名构建，实装 Release 主程序 SHA-256 `2b0c1fd41ce8e23d8f83fe1016cc1ce4b0f988816b72972d93e09a2ad57607bc`，从首页设置进入账号面板，两次实际显示 Safari 登录表单，取消后登录按钮恢复，重开按钮消失，没有进入已登录状态。该构建含首页与目录功能，早于本节错误提示修改。未输入账号，也未在此轮兑换真实会话。
- iOS 现单列钥匙串无法访问的中、英、日提示。用 `native/ios/check.sh` 在独立 iPhone 16 Pro 18.1 临时签名 Debug 构建运行 `-only-testing:SeaReaderTests/MobileCloudSyncTests`，24／24 通过，无跳过。新增测试通过不可读的凭据存储复现故障，确认准备和重试登录时均显示钥匙串错误，未打开浏览器、发起网络请求或写入与删除凭据。书库损坏和退出时清凭据失败沿用各自的提示。
- 用已验收的首页程序 `c7d3cb9d` 复查文件交接。iPhone SE 18.1 的临时样书提供程序改用 `UIDocument` 保存后，书库内逐个勾选 12 份，系统仍有六条本地提供方 -1005，只有 EPUB 入库，未保留这次辅助程序改动。另在 iPhone 16 Pro 18.1 通过 `verify_apple_multilingual.import_samples` 逐本调用系统文件 URL 交接，简中、英文、韩文、Big5 繁中、日文竖排和阿拉伯文的 TXT／EPUB 共 12／12 均有打开记录，书目 ID 与原件 SHA-256、库内字节一致。短文本 Big5 和 GB18030 区分单测也通过。单文件结果不计作 18.1 批量选择通过，也不代表已逐页检查排版。

### Android WorkOS 登录页重开、账号切换与离线退出（2026-12-15）

- Android 源码 `568282fe`，Pixel 6 API 35、arm64-v8a、1080×2400、420 dpi。Release 与仪器合并构建成功。两次独立构建未签名 APK SHA-256 均为 `4438eef50c32207090b8448d1081ce227d56f2a2c0e0a82dd849d999a4338042`，复验临时签名包 `9acfbe24797c430945d56b9d3337f1b72688c8cb65dacf84ca06b6cd0446ee44`，仪器包 `9e3559f7493bbb76f0cb44fcc3f26710e75d8a05050b32f3db043d10eb6f335d`。签名后 16 KB ZIP 对齐检查通过。
- 在共享临时目录调用 Android 多语言验收入口的构建和签名，复用同一对包，每项单独启动全新 AVD。复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone` 分别加 `--cloud-account-switch-only`、`--cloud-offline-sign-out-only`、`--cloud-browser-only`。首次云书架测试发现界面已有续读卡但活动窗口未获焦点，等待超时。未放宽断言，重跑 8／8 通过。验证账号隔离、冲突选择和未测量页码的显示。离线退出测试通过，网络请求失败仍清除本机登录，覆盖日志损坏、取消及确认撤销、401 失效、补开和取消登录。
- 浏览器专项验证 Chrome 不可用、恢复后打开真实 AuthKit 登录页、重新打开和取消。首轮测试通过，其间 Chrome 进程一度无响应后自行恢复，SeaReader 无相应报错。另外两次独立运行分别遇到 Chrome 首次设置界面取不到界面节点，以及第二次重开超时、焦点留在 SeaReader。最后一次超时未记录应用内部轮询状态，无法认定唯一原因。
- 检查发现原先轮询兑换时“重新打开登录页”仍可用，点击却因忙碌直接返回。现在保留本次流程的一次请求，显示正在打开，禁用重复点击且保留取消。收到待授权或可重试错误后才重开相同的登录地址，登录成功、离开、关闭、取消及终止错误均丢弃请求。
- 修复版 `--cloud-offline-sign-out-only` 在模拟服务明确阻塞兑换响应，确认点击后不会中断兑换。202 返回后只重开同一网址一次，取消后能新建独立流程，200 成功后本机凭据已保存且不会重开。离线退出、设备撤销、损坏日志恢复也均通过。该测试的成功会话使用测试凭据。
- 合并修复后签名的 Release 与仪器在同一台隔离 AVD 上先做上述受控验证，再通过 `verify_hosted_workos_browser` 实际打开 Chrome。浏览器不可用时授权保留，恢复后两次显示 AuthKit 表单，取消后回到可用登录按钮。首次初始化时 `uiautomator` 短暂缺少界面节点，重取后通过。该轮未输入账号。同一对签名包另起一台全新 Pixel 6 单独复跑浏览器专项，同样两次出现表单，取消恢复登录，修复后实测 2／2。
- 修复版未签名 APK SHA-256 `687730b0a6d18eebdd0a9c674a1b443c2b2413e478ce980348528a59913b7c6d`，临时签名后 `186bd23613f6f19ec544727af6596de66c59537718e97fafe3919f5fdf30c1f4`，仪器包 `ed8b603cd02c91704183c0cd56d0d47e2e747aba6bc835cd9b2c5ca14a381984`。临时应用、仪器包及 AVD 已随测试退出回收。未改动 WorkOS 控制台或部署。

### 原生登录返回页跟随应用语言（2026-12-15）

- 修复前用英文区域标记 `en-US` 发起原生授权，SeaReader 成功页错误地返回 `locale=zh-Hans`。iOS 改用应用实际选定的本地化，服务端兼容旧版客户端传来的地区和下划线写法。中、英、日之外的返回页沿用中文回退。未改变 WorkOS 托管表单的语言策略。
- 隔离 iPhone 16 Pro、iOS 18.1，`native/ios/check.sh` Debug 执行 MobileCloudSyncTests 中的授权、重开、兑换重试和凭据恢复专项，4／4 通过。发起授权测试拦截本地请求，核对默认应用语言和六种标记。与书库用例合计 65 项，64 通过、1 项跳过、0 失败。
- `scripts/with-scratch.sh node website/workflow.mjs check` 两次均 28／28 通过。核对模拟授权成功、取消、兑换和再次兑换失效，另用本地 HTTP 请求检查 `en-US`、`ja_JP` 和 `zh-Hans-CN` 的页面语言。迁移、冒烟和部署预演通过。本轮未部署，未更换控制台配置或完成新的在线注册。

### WorkOS 四端语言与取消回调实测（2026-12-15）

- 用 `0f46c523` 的 `scripts/with-scratch.sh node website/workflow.mjs preview` 读取本机配置并应用四项临时 D1 迁移。使用预览证书验证 HTTPS 主机名。账户页 200，匿名查询 401，注册和 WorkOS 开启，旧邮件验证码关闭。网页与四份原生授权地址均核对同一客户端、本机回调和 S256。
- 四组独立 Cookie 分别请求原生接口，iOS `en-US → en`、Android `ja_JP → ja`、macOS `zh-Hans-CN → zh-Hans`、Windows `en_GB → en`。逐一核对待授权 202，模拟取消后重定向 303，返回 HTML 200，页面语言、标题、主标题和正文均符合预期，再次兑换 410。4／4 通过。
- 这是本机四份协议请求，未启动四个客户端或跟随外部授权地址，未创建身份或会话。预览已关闭，端口及临时目录已释放。真实内测接力见[四端同账号验收](#workos-public-all-four-native)。

### Android 搜索和格式筛选中的文件导入（2026-12-15）

- 从书库导入或接收多份文件时，成功后清除挡住结果的旧分类、格式、搜索和选书状态，按当前排序定位到导入的书。失败时保留原筛选。中、英、日文提示按不同书目计数，部分成功时和损坏文件的名称、错误一起显示。导入期间已切换到其他界面时保留当前操作。
- 从 `bc179a4b` 的隔离源码只应用本节导入改动。Pixel 6，Android 15 API 35 模拟器。复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --mixed-files-import-only`。两次用 Files 全选，均先确认系统显示选中 5 份。含 Big5 繁中 TXT、改名副本、日文竖排及阿拉伯文 EPUB、损坏的 `truncated.epub`。两次提示均含 3 本及损坏文件，最终三份原书的 SHA-256 与样书相符。
- 第二轮从 TXT 筛选和 `AbsentHarbor` 空结果开始，单独打开坏书后保留空结果和 TXT，再混合导入，恢复全部格式并找到三本书。旧版观察到错误提示缺少成功数量，未能在旧版可靠确认选中份数。测试已改用系统全选和数量断言。
- Release APK 未签名 SHA-256 `0984c13781d57c9d65692c16eb80756456acfb6d34e1e258e61c6d671028c688`，临时签名后 `7786247507043cb1d074f835d3becc9cac146b23a4354f39eb80b312dabccd23`，仪器包 `f155082df64b0733bf7f4933f682d17d282f900d2362593050111ddfcdc2f978`。16 KB ZIP 对齐通过。本轮使用文件选择器。

### Android 分享多语言附件与保留进度（2026-12-15）

- 复用上节 `4d537e14` 的签名包，另启全新 Pixel 6 API 35 模拟器。复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --mixed-files-share-only`。在系统文件管理器两次全选 5 份文件，经分享面板送入 SeaReader。两轮均提示 3 本书，并列出 `truncated.epub` 及损坏原因，改名的 Big5 TXT 未增加书目。
- 首次分享后跳到 Big5 繁中 TXT 第 15／15 页。再次分享后结束进程，冷启动重开仍为 15／15，末段包含“繁體中文舊編碼終點。”。仪器核对书库恰有 3 本，繁中 TXT、日文和阿拉伯文 EPUB 原件 SHA-256 均一致。临时证书、样书、构建和模拟器已回收。

### iOS 导入后的筛选、部分失败与书卡定位（2026-12-15）

- 书库内成功导入后显示全部格式和分类，关闭搜索和选书状态，保留排序。单书显示书名，重复内容按书目去重，多本有重复时同时显示文件数和书目数。混合失败的系统文件选择或拖放同时列出成功和错误，取消与全部失败保留原筛选。通过分享扩展送达的书目也可定位，原有分享错误横幅保留。首页选择文件不会重置书库独立的筛选条件。
- 首先在 iPhone SE 18.1 用一份英文 TXT 验证。随后改为手工排序的 11 本书，发现混合导入后目标书卡顶部在屏幕下方 796 pt 处。两次定位尝试都未通过。改为在新网格已有可见书目、错误提示关闭时按书目 ID 定位。最终模拟器 Release 主程序 SHA-256 `2e08f5505b72472894d0db4645540aa637233e5efc5e5842a6c1d5dadc26a816`。
- 复跑 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --import-visibility-only`，平板改用 `--device ipad`。iPhone SE 第三代和 iPad Pro 11 英寸 M4 的 18.1 隔离模拟器均通过。从收藏筛选 TXT，取消选择及只选损坏 EPUB 后仍为收藏和 TXT。再经系统文件选择器选入正常英文 EPUB、改名副本和损坏文件。核对同一提示含成功的书名与失败文件名，关闭后回到全部格式，末尾的 Harbor Reading Log 可直接点击。11 本预置书和 1 本新增书的 SHA-256 全部符合预期，三份提供方原件未变，应用临时目录没有遗留副本。此项只经选择器添加一份唯一新书。
- 临时签名 iPhone 16 Pro 18.1 Debug，`native/ios/check.sh` 的 MobileCloudSyncTests 25／25、MobileLibraryTests 60／61 通过，0 失败，未提供可选 KindleGen 混合样本跳过 1 项。含共享批次重试、Big5 重复导入后保留位置、部分失败和拖放去重。单测在最后一次滚动时机调整前运行，最终定位由 Release 界面复验。

### Android EPUB 日文竖排逐字注音和源位置（2026-12-15）

- 针对同一组 ruby 中原文与多个 rt 相间的日文 EPUB，按原文片段逐项显示读音。原来的源页边界仍保护整组。用原生 HTML 解析后的边界处理实体、粗体、换行空白及代理对。整组注音和缺少中间原文的连续 rt 保留整组读法，超过边界上限也整组回退。
- 从 `4d537e14` 的 Android 导入版合入解析和仪器改动，隔离构建 Release 并验证 16 KB ZIP 对齐。复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --authored-epub-direction-only`，另将 phone 改为 api26。Pixel 6 API 35 及 Pixel 2 API 26（系统 WebView 58.0.3029.125）通过。包括横排与混排书的七种段落方向、剪贴板、UTF-16 和阿拉伯文与英文的辅助功能语言。
- 在实际竖排阅读视图验证左右两种列方向，港与湾分别对应各自假名，潮汐整组注音，保留纵中横和原文高亮。检查原文和注音有非零布局、选区对应 [3, 4) 与 [9, 11)，并核对 1,299 个汉字后整组进入下一源页。
- 超过 16,384 个拆分边界的样书曾在反复打开时超时。独立计时用 16,385 个 rt，验证后续正常组不受影响。改为顺序扫描并跳过空标签等重复工作。API 35 单次解析从 17,120 ms（线程 CPU 5,182 ms）到 368 ms（68 ms），再次解析 109 ms（59 ms）。各轮宿主负载不同，时间仅作现场记录。
- API 26 在优化前曾出现一次进程退出，日志无可定位的崩溃栈。优化后两次全新模拟器冷启动均通过，未复现异常或 ANR，两轮压力样书首次均为 42 ms，重复为 47 和 55 ms。未判定首次退出原因。
- 最终未签名 APK SHA-256 `58bb93683bcc199f0ed349f22714629954e7c6da3caa5b8dfe49ea9ab9f59720`，临签应用 `a276ad885b9794c34b37a15283b6b527609a2f0e1ae635c9cf3df8a6c28a4423`，临签仪器 `111984e2b8bbeaf7c09002bb5c3a063dd8779651cc081cf06776dcc4a80d0217`。已回收隔离构建、仪器与模拟器。

### iOS 系统文件选择器批量交接复验（2026-12-15）

- 用 `07ff889b` 的临时签名 Release 主程序，SHA-256 `2e08f5505b72472894d0db4645540aa637233e5efc5e5842a6c1d5dadc26a816`。在独立模拟器中使用系统「文件」选择器，逐一核对勾选状态，新增对处理份数的断言，随后检查 12 份书目 ID、库内字节、提供方原件以及临时目录。覆盖简中、英文、韩文、Big5 繁中、日文竖排和阿拉伯文的 TXT／EPUB。本节验证文件交接，不计作逐章排版复验。
- iOS 18.1 的辅助应用尝试先通过系统导出面板发布样书，面板停留在禁用的存储按钮，已撤回实验。保留由独立样书应用提供原件的原有路径，未改变用户文件名或读取逻辑。
- iPhone SE 第三代 18.1 和 iPhone 16 Pro 26.4，先按语言逐对点 EPUB 再点 TXT。第一轮 TXT 临时样书的文件名带 `-TXT` 标记，两台均 12／12。第二轮去掉标记，恢复 `en.txt` 等原文件名，两台仍均 12／12。每次均核对应用处理回执、入库哈希、提供方原件和无临时副本。iPhone SE 两轮采集的系统文件提供方日志均未检出此前的 -1005。
- iPad Pro 11 英寸 M4、18.1 另跑 `--home-actions-only`，取消后导入英文与韩文 EPUB 2／2，检查处理份数、四种外观、重启、跨分类搜索、阅读返回和收藏筛选保留。原件与临时目录核对通过。
- 最后一轮在 iPhone SE 18.1 同时恢复原来的 TXT 文件名和每组先点 TXT 再点 EPUB 的顺序。12／12 通过，未观察到 -1005。代码保留原来的样书命名和点选顺序，复用两种入口的选择器操作，检查处理份数而非假设首条清单书名在当前视口。复跑 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --files-import-only`。三次对照均未复现早前遗漏，原因仍未确定。

### 移动阅读原型的跳转往返（2026-12-15）

- 从目录或页码跳转后，可从顶栏后退、前进。手机在出现历史按钮时缩短两侧操作，并为图标提供完整的辅助功能名称。记录保留滚动偏移，重新跳转会舍弃当前点之后的旧目标。
- 在隔离 Chrome 中打开 `SeaReader-四端原型.html`，iOS 和 Android 各用 320 像素辅助字号、390 像素标准字号、1100 像素平板布局实测，另验 1200 像素 macOS 共享逻辑，共 7／7。由第 2 章跳到 3、4，返回 3、2，前进至 3、4，再返回 3 改跳 1。旧目标消失，新的往返仍可用，换书历史为空。手机收起工具后可直接点击，外接键盘事件走同一路径。
- 双按钮同时出现时，移动顶栏无水平溢出，原型中的图标点击区在 iOS 和 Android 分别至少为 44 和 48 CSS 像素。此项只覆盖浏览器交互原型。

### iOS 与 macOS 在恢复登录失败后退出本机（2026-12-15）

- 冷启动从钥匙串取到会话，但连接失败或本地同步记录不可读时，账户页不显示身份、书架、设备和同步操作。用户可以重试恢复登录，或直接在本机退出。恢复成功沿用原会话，退出失败仍可重试。钥匙串自身不可读时沿用专门的存储错误提示。
- 从 `1a4e9533` 的临时副本只叠加本节点的 11 个文件。macOS 使用 `native/macos/Tests/smoke.sh`，192 项通过。iPhone 16 Pro 模拟器 iOS 18.1 用临时签名 Debug 和 `native/ios/check.sh -only-testing:SeaReaderTests/MobileCloudSyncTests`，26／26 通过。首次运行的临时源码与输出路径嵌套，样书保护在测试开始前拦截，分离后完成复跑。
- 使用独立钥匙串和测试传输验证冷启动断网、清除失败再试、拒绝读取钥匙串、损坏记录恢复和退出。退出后损坏的原始记录字节未改，未重新打开 WorkOS。临时目录、模拟器和宿主日志已清理。此节点为模型与存储验证，未向线上发起请求。

### Windows 会话被拒绝后的本机凭据清理（2026-12-15）

- 修复账户窗口处理 HTTP 401 或 409 `session_changed` 时，凭据文件只读引发的未捕获异常。服务已拒绝的账户立即隐藏身份、云端书目、设备和同步入口。清除失败时只允许重试删除本机凭据，成功后才显示登录按钮。
- GitHub Actions 使用 `3eabbabb` 构建 Windows x64 便携包并在独立桌面实测。[Windows 账户与临时 Worker 作业](https://github.com/matthewdailytools/seareader/actions/runs/49432833360/job/152162061526) 通过。两种拒绝响应各验凭据可写与只读，共 4／4。可写时自动删除，只读时再次点击仍可重试，解除只读后成功清除，未将失效会话再次提交给退出接口。正常联网退出与断网本机退出均通过。
- 同一作业使用两个 WPF 账户窗口，在临时 Worker 领取同一测试账户的两份独立 DPAPI 会话，核对原书字节、UTF-16 进度与书签位置，覆盖离线修改、书签冲突和已删除版本。使用隔离身份与本地 D1、R2，未登录真实 WorkOS。

### Android 14 平板的混合导入与手工排序长书架（2026-12-15）

- 在独立 Pixel Tablet API 34 AVD 上，用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --mixed-files-import-only` 的系统文件选择流程复验。系统「最近」还收录了自动化产生的 XML。改为先进入「下载」，再全选并断言数量。两轮各选中预期的 5 份，看到 3 本及损坏文件提示。TXT 筛选和无结果搜索下取消或仅选损坏 EPUB，原筛选仍在。整批重选后显示全部格式，实存 3 本的 SHA-256 与原件一致。
- 新增 `--device tablet --import-visibility-only`。先导入 11 份样书，切换手工排序列表，当前仅 8 行可见。启用 TXT 筛选后用系统文件选择器加入英文 EPUB，直接点末行进入第 1–2／14 页，读到英文开篇标记。返回后行边界仍为 (596,1304,2524,1436)，手工排序保留。六语种 TXT 和 EPUB 共 12／12 份原件 SHA-256 匹配。首次运行发现 adb 保留源文件时间，第 12 份被排在系统选择器屏外，修正临时副本的送达时间后复跑通过。
- 两项使用 `1a4e9533` 的同一未签名 Release APK `58bb93683bcc199f0ed349f22714629954e7c6da3caa5b8dfe49ea9ab9f59720`。混合导入临签应用 `582bf0b2cb52cb5fe3a7c2e8e202222b1aa75b9447f9703a44c636a2da7af920`，长书架临签应用 `aad4be9db3b7e23c435a880bf7f764a656c4d9d20b51ead496bac742bcd7babd`。此次验证文件导入、定位和字节完整性，仅打开英文 EPUB 阅读。

### Pixel Tablet 系统分享和 Big5 续读复验（2026-12-15）

- 使用 `dfb7a8d4` 的验收代码和上节手工排序的同一套临签包，Pixel Tablet API 34 实测 `--device tablet --mixed-files-share-only`。仪器 SHA-256 `b31d4ccdf80ab0807fe1cf570de28533d873442b1cf14c2a850a483d028c7fa3`。两次通过系统 Files 全选 5 份并分享给 SeaReader，均看到 3 本和损坏的 `truncated.epub`。
- 第一次分享后将 Big5 TXT 跳到末页，回书架设为 TXT 并搜索 `AbsentHarbor`。再次分享后恢复全部格式和三书可见。冷启动从书库重开仍能读到末段，页码 13–14／14。仪器查验 3 份唯一原件 SHA-256，均匹配。测试包、临时原书和 AVD 已回收。本轮仅复测平板。

### iPhone 和 iPad 从原生账户页面恢复会话、退出并重启（2026-12-15）

- 复跑入口为 `python3 -B native/tests/verify_apple_workos.py --session-recovery`。本次从 `a374adcc` 叠加本节点改动，通过同一构建与验证函数复用签名包。iOS 18.1 独立模拟器，Debug 临签可执行文件 SHA-256 `527f375b959c27a23462b3196a31ead4b9246b7781235ce11bdd3e09955e0dd0`。本地回环服务预置模拟器专用钥匙串，重启阶段明确禁止重新写入测试凭据。两个场景各只收到两次身份查询和一次退出请求。
- iPhone SE 第三代英文界面，首次和手动重试均返回 503。恢复页隐藏身份、设备及登录入口，保留重试与退出。点退出后即使服务仍为 503，也可回到登录，提示在线会话结束尚未获确认。iPad Pro 11 英寸 M4 日文界面，首次查询 503，点重试后 200，显示原账户邮箱和设备入口，退出 200。两个设备重开只显示登录入口，原书 SHA-256 和实际字节均未改变。两项 2／2，临时目录与模拟器已释放。同时指定本地恢复与在线预检会在运行前拒绝，实测返回 2 且无新临时目录残留。
- 另执行 `scripts/with-scratch.sh node website/workflow.mjs preview`，临时 D1 应用 4 项迁移，核对预览 HTTPS 证书和 SeaReader Staging 应用。账户页 200，未登录身份接口 401，注册和 WorkOS 已开放，旧邮件验证码关闭。网页与四份独立原生请求的应用和本机回调一致，均采用 S256。iOS、Android、macOS、Windows 各通过 302 授权跳转、待兑换 202、取消回调 303、再次兑换 410。预览目录和 8787 端口已释放。这是协议验证，未登录线上身份、修改控制台或部署。[既有四端原生同账号验收](#workos-public-all-four-native)

### Apple 客户端会话被拒绝且钥匙串暂时无法清除（2026-12-15）

- 已登录后若设备列表请求收到 HTTP 401，或同步收到 409 `session_changed`，立即丢弃会话、身份、书架和设备。系统钥匙串删除失败时，账户页只保留本机清理操作，不用已被拒绝的会话换取登录或发起同步。与断网后仍可恢复的会话分开处理。
- 基于 `a374adcc` 只叠加七个账户相关文件，排除顶部模拟器测试开关。独立 iPhone 16 Pro 18.1 模拟器临时签名 Debug 运行 `native/ios/check.sh -only-testing:SeaReaderTests/MobileCloudSyncTests`，27／27，0 失败。macOS `native/macos/Tests/smoke.sh`，202 项通过，含两种拒绝状态各 5 项断言。
- 用受控响应和故障存储验证同一客户端重开账号窗口、重复退出均未重用会话。iOS 另验新建客户端只发一次身份复核，仍被拒绝时继续隐藏资料。恢复写权限后只清本机，未向服务器再发注销请求，原书保留。已回收模拟器和日志，未请求真实账号。

### iOS 双向跳转、搜索批次与日文竖排旋转（2026-12-15）

- 阅读器顶栏按需显示返回原位和回到跳转位置，支持 ⌘[ 和 ⌘]。双向共用 32 个历史位置。后退时保留离开位置，另跳新目标会替换旧分支。支持恢复连续滚动、固定版式视口、漫画缩放和 PDF 搜索信息，预览检查点兼容旧版。清空查找会同时清除前后历史中的临时匹配。
- 从 `1a4e9533` 单独叠加本次 iOS 阅读器改动，使用临时签名 Release 和原生 XCUITest。三个专项复用同一可执行文件 SHA-256 `0954506ed942ba8d3e693edaad617dbbde637e94f647d2ac43cb40e180e22ae1`，模拟器运行时 18.1，均使用独立的临时书库。通过 `python3 -B native/tests/verify_apple_multilingual.py` 对应模式可复跑。
- iPhone SE 第三代 `--reader-find-continuity-only`，从开篇跳到 TXT 第 271 和 291 项，两次返回、两次前进，再从 271 改跳 281。旧前进目标消失，新路径往返正文正确，最窄屏下两个方向的按钮均可点击且互不重叠。
- iPad Pro 11 英寸 M4 `--pdf-find-step-only`，核对第 250、251、252 项跨批次往返和 PDFKit 渲染选区。清除查找后连续后退再前进，选区未重新出现，原书 SHA-256 未变且未生成标注。
- iPhone SE 第三代 `--vertical-find-rotation-only`，日文 EPUB 的 `vertical-lr` 和 `vertical-rl` 分别实测旋转、退回、前进到第 3 项和清除查找。两种列序的第 2、3 项均回到原偏移 116、168。清空查找后位置仍可往返，高亮像素为零，跨章拖回第 0 章偏移 1802。
- iPhone 16 Pro 18.1 的 `native/ios/check.sh` Debug 回归 20／20，覆盖 32 条边界、旧版检查点、固定 EPUB、OCR、PDF、混合文字和搜索位置。首次编译发现新增测试把 PDFKit 文档直接传入阅读页索引，改为按原 PDF 页创建阅读章节后复跑通过。模拟器与临时输出已清理。快捷键此次在交互原型验证，未接实体键盘。

### Android 同步记录不可读时恢复或退出原账户（2026-12-15）

- 在 Android 原生账户面板，已保存凭据但同步日志损坏时隐藏身份、设备、同步与重新登录，提供「重试恢复登录」和本机退出。记录修复后沿用原设备会话，不另发起 WorkOS 登录。
- 在独立 Pixel 6 Android 15 AVD 上，以 `1a4e9533` 加本节点五个文件，执行 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-offline-sign-out-only` 对应的仪器流程。恢复、重开、损坏日志下的离线退出、撤销设备、重开登录页、取消和授权成功均通过。受控传输在调用退出接口时断言凭据已经清除，模拟断网后界面提示远程注销未确认，原同步日志保持原样。使用测试身份和受控响应，未连接线上账户。
- Release APK `1d5c4de3707212250e89e8f345470a7e932ac40015685409b0af7952b1206001`，临签 APK `09905f3af09a88ea37f72ba8fa74449d4969594b09a90bc002aeb80e041abef3`，仪器包 `796ce2ec4d608bfd53f4e6628e3a32f24d8fe6ab2f3844cbb739ee7fd028d3ef`。16 KiB 对齐和仪器检查均通过，临时包与 AVD 已清理。

### Android 被拒绝会话的隐藏与本机清理重试（2026-12-15）

- 云端返回 HTTP 401 或 409 `session_changed`，同时本机无法删除加密凭据时，原生账户面板清空身份、书架及待处理信息，只保留重试退出。用令牌摘要匹配待删除的旧记录，不将令牌明文写入偏好。已经替换为新会话时，重试不删除新凭据。
- 全新 Pixel 6 Android 15 AVD，用 `1a4e9533` 加两个 Android 账号节点的代码，复跑 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-offline-sign-out-only` 对应的 Release 仪器流程。401 时将凭据目录设为只读，确认隐藏资料，写入摘要，恢复权限后仅清本机。409 时同时阻断偏好读写，重建面板仍不展示旧资料。替换新会话再清理旧记录，新凭据仍在。两条拒绝路径各仅发出最初的一次受控请求，未重用失效会话。
- 若连偏好写入也被系统拒绝，摘要只在当前应用进程内有效。未验证这种情况下进程被系统终止后的行为。未向线上账号发送请求。
- Release APK `0db41d9688810508779b184889ddbe8c91d8960a38a9e583332de3ecaf48aa2d`，临签 `c83ded68f29fded154389bdddeaf7ff818f19788190bb3b6f2fc3b0208c984cd`，仪器包 `f1af8df4aec04f35c567720d5d01ca5736cf90974108ad175b901407c189a2cc`。16 KiB 对齐和完整离线退出专项通过，AVD、临时安装包及测试数据已回收。

### Android 阅读器双向历史、跨书隔离与最终合并构建（2026-12-15）

- 为手机和平板加入「回到跳转位置」，与「返回原位」共用 32 条记录。支持 Alt+Page Up 和 Alt+Page Down，输入文字时不拦截。重新跳转会截断旧分支，关闭查找会消除两侧的临时选区，保留原有书签和标注。系统重建和切换 TXT 编码时保留历史游标。
- 在独立 Android 15 Pixel 6 API 35 AVD 用同一临签应用跑完三个专项 3／3。未签名 Release APK `cfa5708ed411b19d9a9b68f60ec528ff393bd0d070f44c0feacc2c8bcd27b942`，临签应用 `2750c777e14a446fe2bc17cfd5085318398c33d76f3312d51236f34ce707fd0d`。入口为 `python3 -B native/tests/verify_android_multilingual.py --device phone` 后追加下列单项模式。
- `--pdf-find-step-only` 通过 250／251 跨批次、跨页、255 到 OCR 命中、精确矩形、Activity 重建后前进、草稿和清除。另用 `--epub-printed-find-only` 验证日文竖排 NCX 原文锚点、同页固定版式放大视口 0.8 → 0.2 → 0.8 → 0.2 → 0.8。两项使用仪器 `6b1e28313cf0f7277b9668913334faa09b407d62369e6ad569fc7c31d6149ac3`。
- `--reader-find-continuity-only` 首次跨书误触同前缀的 Library Appearance，改用精确的 Library 导航按钮，等书架布局完成再移到书目行。仅重编仪器为 `746620e166b0084fc30da35901bf172be02ee337152f8f81cebcf838bead7f5a`。一次启动未获窗口焦点而超时，同包在新 AVD 复验通过。覆盖 TXT 两次往返、32 条上限、UTF-8 重映射、换书后查找和双向历史清空、EPUB 第 250／251 项、触摸与模拟键盘事件、清除查找不重绘高亮及新目标舍弃前进分支。
- 阅读器和账户专项分别在独立源码副本实测。全部 Android 更改合并后，执行 `python3 -B native/android/check.py --no-parallel --max-workers=2 --console=plain -PseaReaderTestBuildType=release :app:verifyReleaseApkAlignment :app:assembleReleaseAndroidTest`，74 项任务执行成功，Release、仪器包和 16 KiB 对齐均通过。合并构建前后八个源文件与资源文件逐一核对未变。此合并包未重复运行全部设备用例。

### iOS XCTest 临时目录清理复核（2026-12-15）

- 查到一处 12 月 14 日测试留下的不完整 `xcresult/Staging` 目录，只包含 140 个模拟器诊断文件，合计约 2.4 MiB。另有一个仅含空租约的运行目录。核对所属仓库、文件所有者、目录内容、文档引用、打开文件和租约锁后定点移除。未动保留候选、验收附件或共享缓存。
- `native/ios/check.sh` 默认传入 `-collect-test-diagnostics never`，避免失败后后台采集器重建已清理目录。显式传入 `on-failure` 或 `never` 时以调用方为准。本机通过临时项目和实际 `xcodebuild -showBuildSettings` 验证三种调用均只传一次参数，退出码均为 0。另指定不存在的工程触发退出码 66，四次的临时工程和 DerivedData 均已清理。`scripts/test_with_scratch.py` 2／2 通过。该项验证构建入口和失败路径，没有重跑整套 XCTest。

### 移动原型的书架分类与阅读目录（2026-12-15）

- iPad 主导航改为顶部标签，Android 平板保留左侧主导航。书架分类可单独收起，原型保留同一页面中的各平台选择。固定目录不再让查找、书签和排版一起停靠，切换面板和章节后保留阅读锚点。
- 在临时 Chrome 用户目录加载本地原型，各走两轮触控。1100 像素窗口下点击书库、已读完、搜索「灯塔」、收起、辅助字号、恢复、分类菜单、展开。375 像素下侧栏让位，恢复宽窗仍选中原书，搜索词未丢。打开《灯塔日志》固定目录并跳到第 2 页，切 400 像素再放宽，查找后返回，检查两平台各自的目录、导航和分类状态。无横向溢出。分类按钮 iPad 44 × 44、Android 48 × 48 CSS 像素。另复跑手机 320、390、平板 1100 与 macOS 1200 的历史前进、回退、分支和跨书隔离，7／7 通过。
- 本节点为原型验证。另按 `scripts/with-scratch.sh node website/workflow.mjs preview` 复查本地 WorkOS。HTTPS 校验证书和主机，4 项临时迁移成功，账户页 200、匿名身份 401、注册和 WorkOS 开启、旧验证码关闭。网页和四端协议共五组独立 state 和 S256，均匹配本机客户端与回调。四份原生请求依次通过 302、待授权 202、取消 303、本地化结果页 200 和再次兑换 410。未提交登录信息或更改外部配置。预览端口、临时站点和本轮原型截图已释放。

### Android 平板收起书架分类并保留筛选（2026-12-15）

- 宽窗书库标题旁增加 48 dp 原生分类开关，按钮按展开状态切换图标和无障碍名称。焦点随按钮恢复。收起时仍保留左侧主导航和分类选择器。窗口或字号导致可用空间不足时临时用选择器，不改变手动偏好。
- 以 `7a20cfce` 加本节点构建 Release，未签名 APK SHA-256 `d31e28256ccb222d16008b0689ef25a5919af4ed017224726b90e69259b7b260`，临时签名副本通过 16 KB ZIP 对齐。Android 14 API 34 Pixel Tablet 2560 × 1600 模拟器运行 `verify_shelf_sidebar`，三组通过。可用 `--device tablet --shelf-sidebar-only` 复跑。
- 导入中、英两本 EPUB，选择 EPUB 并搜索 Harbor。收起分类后书卡左边界从 x=560 移至 192。切换想读、首页和全部书籍，搜索与格式保持。600 dp 窄窗改用底部导航，放宽后保持收起。阅读中固定目录、缩窄、放宽、关闭目录并退出，书架状态不变。强停后中文界面记住收起，展开后日文冷启记住展开。英文 200% 字号在 850 dp 用选择器，恢复宽窗后分类重新出现。
- 首轮误用会随同排按钮移动的格式按钮坐标。改为比较同一本书的书卡位置，清空本轮隔离数据后整组重测。已回收临时包、样书和模拟器。未验证实体设备和 TalkBack 朗读。

<a id="windows-dec15-current-multilingual"></a>

### Windows 最新账号窗口版的十二份样书（2026-12-15）

- Windows Server 2025 x64 托管桌面从 `c7c9e6ea` 构建并运行 Release 便携包，SHA-256 `25162d76d4f1890e1590ceff2604d4fd9ca31a9adb9a90ecc02e99d3ab75d920`，185,001,951 字节。[GitHub Actions #259，原生桌面及清理日志](https://github.com/matthewdailytools/seareader/actions/runs/49441289231/job/152191085067)。
- 逐本核对 zh-hans、en、ko、zh-hant-big5、ja-vertical、ar-rtl 的 TXT 和 EPUB。十二份均打开、找到第二章及末段，重开保留末段。Big5 TXT 自动识别和手动选择后重开正确，Big-5、CP950、Windows-950 保留 UTF-16 锚点。日文竖排左缘前进、右缘返回，附加两本横竖混排 EPUB 验证不同首章方向。阿拉伯文 EPUB 保留 RTL，左缘前进、右缘回原位，TXT 用 ٣١ 和 ۳۱ 定位末页。便携包测试已确认清除临时目录。此作业没有进行在线账号授权。

### 手机和平板原型的跨页摘录（2026-12-15）

- 在临时 Chrome 中切换 iOS 与 Android，分别用 320 像素辅助字号和 1100 像素固定目录。四组均能在第 2 页记录含换行、中文、日文、韩文、阿拉伯文、表情和标签字符的笔记，在另一页复制，内容和原出处逐字一致，阅读页不变。点页码回原位后笔记完整，清空笔记后没有空白摘录操作。
- 首轮平板固定目录高于正文时，进度条挡住「下一页」。已将工具与翻页区定位到同一个正文列，触控复跑 4／4 通过。模拟浏览器允许和拒绝剪贴板，拒绝时完整文字已选中，面板无横向溢出。使用页面内替身，没有改写宿主剪贴板。

### Android 已保存标注的原生复制摘录（2026-12-15）

- 文字、固定版 EPUB、PDF 标注详情与带笔记书签的菜单均增加「复制摘录」。使用与共享相同的书名、可选作者、原书页码或范围、引文和笔记。没有笔记的普通书签不显示复制或共享。旧版系统使用提示消息，Android 13 起使用系统剪贴板提示。三语补齐失败提示。
- `7a20cfce` 加摘录节点独立构建的 Release 通过 16 KB 对齐，未签名 SHA-256 `838621f27439b54f81d26244e2063e42ec55302b958f7eb0c117366407bd0e01`，临签 `ff12d6798bdf468997d61a4bcf07dab616e2010cd628ffc0a2e28a2dc3e6b9fb`，临签仪器包 `ab85a7fedb4decd0bb4d05da9021460d4b57cda7a4ce4e45bb33e6d445ff4ac4`。此包未合入平板分类开关。
- 同一版本在 Android 15 Pixel 6、Android 14 Pixel Tablet、Android 8.0 Pixel 2 三个独立模拟器各 5／5，合计 15／15。中文界面跨第 1–2 原书页的 TXT 纯笔记含中文、表情和换行后的阿拉伯文、英文界面无作者 EPUB 高亮、日文界面固定版 EPUB 第 2 页笔记、英文界面 PDF 第 2 页高亮及同页两份书签逐项检查。原生剪贴板仅一项纯文本，逐字一致。复制后阅读位置和持久标注不变。复跑入口 `--device both --saved-excerpt-copy-only` 和 `--device api26 --saved-excerpt-copy-only`。未量测系统提示可见时长。

<a id="macos-dec15-multilingual"></a>

### macOS 更新账号和文档读取后的十二份样书（2026-12-15）

- 在 macOS 26.4.1 Apple Silicon 上从 `6d3a6efd` 的独立源码构建临时 arm64 Release，临时签名后可执行文件 SHA-256 `b6245fa4c6ad4810b838512882ab0a9a6d0eb4c8d13fce3803506cd121886d0c`。用 `native/macos/Tests/Window/reader_window.py` 的 `--case multilingual` 在独立书库检查每本书的开篇、下一页、上一页、第二章和末段。移走导入副本后从书库重开，12／12 均回到原末段。重新生成同一批样书，12 个原件哈希与验收输出再次逐个吻合。
- 按简中、英文、韩文、繁中 Big5、日文、阿拉伯文排序，TXT 重开至 13／13、16／16、13／13、13／13、13／13、13／13 页。对应 EPUB 为 8／8、12／12、8／8、8／8、第二章内 7／7、8／8 页。旧编码测试用 Big5 TXT，日文竖排使用 EPUB。临时应用、编译文件、探针、AppKit 创建的空状态目录和测试书库已清理，发布目录未改。

### iPad 书架分类与固定目录独立恢复（2026-12-15）

- 宽窗正常字号默认展示书架分类。分类按钮提供 44 pt 点击区与中、英、日标签。收起后可从菜单换书架，窄窗与辅助字号使用菜单。阅读目录沿用可用宽度判断。只有显式操作才改写偏好，已打开的窗口各自持有当前状态。
- iPadOS 18.1 iPad Pro 11 英寸 M4 在第一次冷启动检查两次复现界面与保存值不符。第二次只读核对隔离应用的偏好，磁盘上分类为关闭、目录为打开，重进书库却显示分类。去掉会干扰初始化的场景存储，分别从本机两个偏好键初始化窗口状态。
- 以 `7a20cfce` 加本节点构建模拟器 Release，可执行文件 SHA-256 `179e86db8ba0a36edd66ed074d2516f06cfc2b7ce1f98a500ee40a8b138f5acc`。iPad 实测收藏中收起、菜单切回全部、选第 32 章、浏览到第 47 章、旋转再开目录、返回第 1 章均通过。两次冷启动依次恢复「书架收起、目录展开」和「书架展开、目录关闭」，应用偏好文件与界面一致。
- iPhone SE 第三代在 52 章目录里曾快速越过目标。改用受控滑动后，拖动和短滑都出现松手后误选起始行，复现第 4、17、16 章。现在拖动及减速中暂停章节按钮，滚动容器仍可操作。复跑连续三次滑动后正确点到第 32 章，但重开半屏目录时，刚才浏览的第 49 章不在可见的第 40–47 章内。临时目录改用大尺寸面板，补充「关闭」按钮。窗口扩宽且临时目录仍开着时，暂停显示停靠目录，避免两个目录争用浏览位置。
- iOS 18.1 iPhone SE 第三代最终 Release 可执行文件 SHA-256 `a9c3c3c58de7f9bcb4e5fdf169ed0fff768a5a978d34ef631c7b47fa69526e68`。启动曾在系统桌面停留，自动化随后自行启动应用。实测小屏使用分类菜单，连续五次短滑未跳章，选择第 32 章，关闭后重开仍选中第 32 章。再滑动两次浏览至第 45 章，点「关闭」、重开仍见第 45 章，正文仍在第 32 章，返回原位后为第 1 章。XCTest 1／1。此次未实测保持临时目录打开时的分屏扩宽。

<a id="android-tablet-dec15-multilingual"></a>

### Android 14 Pixel Tablet 合并版十二份样书（2026-12-15）

- `229efe82` 的 `native/android` 树 `6e8f83698c73fb1c086c0b5357e7efe6d426a67e` 已含书架侧栏和摘录。隔离运行 `:app:verifyReleaseApkAlignment :app:assembleReleaseAndroidTest`，74 项任务通过。另用多语言验收入口重新构建、临签并复核 16 KB 对齐。未签名 SHA-256 `dc506168a3e20928b16573d97e424e4c961bea0c41c7d51fe66c2d5434d991fd`，临签 APK `35c4318c066cac69f2f19b8d3ea6e48430328980e5161427724d53528ec1afc7`，临签仪器包 `9db5ecb82b0bd03afceb9bc9fa72c16417419a378546e57472fdec3dd82a137d`。
- 在临时 Pixel Tablet 上使用同一份应用及仪器包执行 `verify_profile` 的默认全量流程。首轮系统弹窗夺走焦点，GB18030 短篇后中断。Android 14、15 的全量验收现在启动前等待桌面稳定。只在检测到 System UI 无响应时延长连续稳定期至 30 秒，应用不响应不会被跳过。用模拟时钟核对正常启动、间隔 18 秒的两次系统无响应和应用自身无响应。新设备重跑时正常安装、桌面就绪，两项仪器调用均返回 -1，临时设备与本轮测试副本已清理。
- 实际阅读 12／12。六种语言的 TXT 从第 1 页翻至第 2 页，重新打开均落在 5／9 页。EPUB 除日文为 3／4 外均重开至 4／6。逐本检查末段和返回原文，六本 EPUB 的阅读语言均匹配。另通过短篇 Big5、GB18030 自动识别和 Big5-HKSCS、EUC-KR、Windows-1256 手动选择后重开。
- 日文 EPUB 竖排注音及直立数字正确，英文引文单独标记语种，左缘前进、右缘返回。日文和两本阿拉伯文均验证旋转后原文搜索高亮及两个返回点。阿拉伯文混排含拉丁字母，TXT 用 ٩、EPUB 用 ۶ 在进度和查找中跳页。另验证 EPUB 右滑前进及固定版 RTL 封面、单双页、缩略图跳转和旋转后的选中页。

### iPhone 和 iPad 从标注列表复制摘录（2026-12-15）

- 长按页笔记、文字标注、PDF 或固定版 EPUB 标注，可以选「复制摘录」或原有的「共享标注」。两者共用出处和笔记格式。新增中文、英文、日文菜单和复制后的辅助功能播报，普通空白书签不提供这两项操作。
- 测试设备均使用 iOS / iPadOS 18.1 临时模拟器。用系统剪贴板逐字核对书名、作者、原书位置和摘录内容。覆盖 TXT 页笔记、英文 EPUB 无笔记高亮、日文竖排 EPUB 笔记、固定版 XHTML EPUB 第 2 页和 PDF。检查复制后标注仍可操作、阅读进度与返回入口保持不变、原始记录没有被修改。另测即时选区普通复制和附出处复制（TXT、横排 EPUB、日文竖排 EPUB、PDF）。
- iPhone SE 第三代通过 5／5，模拟器 Release 可执行文件 SHA-256 `21143a9995df883e1ffc9a8d63569bdfb143f2494ee76cb5a2065d317fdece39`。此时尚未合入最终目录修复，首次测试等待已保存标注菜单的逻辑随后加强。
- iPad Pro 11 英寸 M4 首测时，固定版摘录、横排 EPUB 和 PDF 的首次剪贴板读取为空。稍后在同设备读取的 EPUB 和 PDF 内容哈希分别与 Chapter、Lighthouse 一致。单独轮询剪贴板仍有一次超时。现等待原生菜单完全关闭，再读取模拟器系统剪贴板。空读和上一条选文会重试，保留原始空白和换行，15 秒内没有新内容仍失败。脚本另以模拟数据检查空读、过期值、多语种字节和超时。
- iPad 最终合并版含目录修改，可执行文件 SHA-256 `01348311c9893d8aa9aff4f5b84a0742ca68ed372cef94d49800ac740d430848`。218.59 秒内通过 5／5，系统剪贴板五份摘录、四份普通选文、四份附出处选文均逐字匹配。本轮没有录制 VoiceOver 实际播报。

### iOS 阅读数据 JSON 共享扩展声明（2026-12-15）

- 核对实际构建时发现，`db3a4220` 已将 `public.json` 加入 `project.yml`，仓库中的 `ShareExtension/Info.plist` 仍缺少这一项。现补齐共享扩展激活条件，避免重新生成工程时出现额外差异。
- `plutil -lint` 通过，仓库和临时工程的扩展 plist 字节相同，两个文件和本轮合并版应用内 `SeaReaderShare.appex` 的激活规则一致，均包含 12 条类型条件。实际构建已包含 JSON，本项仅核对声明，未再次演练系统共享导入。

<a id="iphone-dec15-multilingual"></a>

### iPhone 合并目录与摘录后的十二本样书和独立文件导入（2026-12-15）

- iPhone 16 Pro，iOS 18.1 模拟器，Release 可执行文件 SHA-256 `01348311c9893d8aa9aff4f5b84a0742ca68ed372cef94d49800ac740d430848`。日常阅读套件曾误跑需要专用文件提供器的筛选导入，在选择损坏书时失败。已拆开初始书库不同的两个场景，筛选导入由 `--import-visibility-only` 单独安装文件提供器及 11 本书。
- 新建模拟器通过系统交接导入 12 份样书，哈希一致。阅读测试 1007.882 秒，逐本检查开篇、章节、末段及冷启动位置。12 本全部产生一次章节通过和一次续读通过记录，冷启动显示与关书前末段相同。简中、英文、韩文、繁中 Big5 和日文横排 TXT 均为 16／16 页，阿拉伯文 TXT 为 20／20 页。四本中英韩与繁中 EPUB 为 12／12 页，日文竖排 EPUB 为 14／14 页，阿拉伯文 EPUB 为 16／16 页。
- 同轮英文界面 EPUB 下划线和 TXT 薄荷色高亮均通过选中、保存、重开、删除和再次重开。三个 XCTest 通过，依赖独立环境的 RSS、目录返回、插图与 OCR 六项跳过。本次复用了同一 Release 跳过书架主题组合测试，完整阅读入口为 `python3 -B native/tests/verify_apple_multilingual.py --device iphone`。
- 另一台同规格的临时 iPhone 单独运行筛选导入，70.873 秒，1／1 通过。在收藏中筛选 TXT，取消和单独导入损坏书后保留筛选，再混选损坏书、正常书和改名重复书，核对提示、回到全部格式且新书可点。此处记录的是 XCTest 界面结果。

### WorkOS 本地和线上内测的授权入口复验（2026-12-15 晚）

- 用 `scripts/with-scratch.sh node website/workflow.mjs preview` 加载本机未纳入 Git 的配置，应用四条临时数据库迁移。以 Miniflare 附带的证书校验本地 HTTPS，内测使用系统信任链。两个站点账户页均为 200，未登录 `/api/v1/me` 均为 401，均开放注册及 WorkOS 并关闭旧验证码入口。
- 两处 `/api/v1/auth/workos/start` 返回相同的 SeaReader Client ID，均与本地一致。回调分别为 `https://localhost:8787/auth/callback` 和 `https://seareader-staging.onlinefreetools.org/auth/callback`，均使用 S256。第一次线上托管页面请求未取得 HTTP 响应，重新从两处发起授权，最终均抵达同一 AuthKit Staging 主机并返回 200。结束预览后确认临时目录已清理。
- 本轮无法连接本机 Chrome 控制台，没有修改项目设置或提交登录表单。[此前的 SeaReader 控制台复核](#workos-seareader-dashboard-preview)和[同账号四端原生登录与同步](#workos-public-all-four-native)独立记录。

### Android 手机和平板原生选文及已存摘录（2026-12-15 晚）

- 复用已验收的非调试 Release APK，SHA-256 为 `35c4318c066cac69f2f19b8d3ea6e48430328980e5161427724d53528ec1afc7`，本轮仪器 APK 为 `b0aaaa4d7170c1a3ac19c46864e3d4738bf89f87bcb4d10cdbbf1fa67e8e30b1`。安装前复核签名与哈希。Android 15 Pixel 6、Android 14 Pixel Tablet 两个新建模拟器各通过 **9／9** 组。
- 早先手机在日文竖排第二章查找到原文后，长按落点未可靠触发选文。测试改为先核对源块和字符偏移，等待实际分页完成和高亮可见，按字形定位。横排验证当前选文工具栏已生效。也处理了系统界面未就绪、查找输入框晚于标题出现的问题。
- TXT、横排 EPUB、竖排 EPUB、PDF 均逐字核对普通复制和带出处复制，未创建标注或移动阅读器。清空临时应用数据后，简中 TXT 跨页、英文 EPUB、日文固定版式 EPUB、英文 PDF 和页笔记均从已保存列表检查剪贴板与来源。
- 复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --selection-copy-with-source-only`，另一次改用 `--saved-excerpt-copy-only`。本次串行使用同一对 APK，测试进程退出码 0，临时模拟器和 APK 副本已清理。

### iPad 两个侧栏及 iPhone 日文、阿拉伯文查找（2026-12-15 晚）

- 同一 iOS 18.1 模拟器 Release 可执行文件 SHA-256 `01348311c9893d8aa9aff4f5b84a0742ca68ed372cef94d49800ac740d430848`。iPad Pro 11 英寸 M4 的目录专项 1／1 通过，135.942 秒。两组反向的书架分类和阅读目录开关在重启后分别保留，长目录选中第 32 章，浏览到第 47 章再返回仍为第 1 章。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --directory-scroll-only`。
- iPhone 16 Pro 上日文竖排 EPUB 的模拟器文件交接一度超时，正常重试后 3 份样书的 SHA-256 均一致。原文搜索专项 1／1 通过，259.100 秒，覆盖日文竖排 EPUB、阿拉伯文 RTL 的 TXT 与 EPUB，以及两份阿拉伯文样书的本地数字跳页。
- 旋转前、横屏、回到竖屏和清除匹配后，查找标记像素数依次为日文 EPUB 34281／34281／34281／0，阿拉伯文 TXT 29780／29780／29780／0，阿拉伯文 EPUB 29780／29705／29780／0。复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --search-only`。

### 官网设备会话和阅读同步复验（2026-12-15 晚）

- `scripts/with-scratch.sh node website/workflow.mjs check` 的 28 项测试全部通过，无跳过或取消。覆盖模拟四端 WorkOS 登录和共用书库、失效授权、设备撤销及账号冲突。Wrangler 本地 HTTP 冒烟和内测部署预检通过，未部署或更改线上数据。
- `scripts/with-scratch.sh node website/test/browser-flow.mjs` 退出码 0。独立的桌面和移动 Chrome 各检查三语 15 页。临时数据库中注入模拟设备会话，桌面导入原生 EPUB 阅读数据，移动页面自动收到书目和进度。下载的原书和样书逐字节相同，离线更新后重试，另一端读到新位置和书签备注。
- 切换账号后的旧标签页无法写入或退出新会话。跨账号导入需要确认且不传原书，撤销的设备失去接口和网页访问权限，模拟再次验证后清理 D1 和 R2 测试数据。测试浏览器只对隔离的本地模拟站点接受开发证书，日志中出现自签证书握手告警，页面及同步断言均通过。未发送邮件，未使用真实用户会话。

### Android 原书下载确认与切换账号（2026-12-15 晚）

- Android 15 Pixel 6 和 Pixel Tablet 两台隔离模拟器共用非调试 Release APK `eacea6004427069317efb3ec474947dcedee85f1b3bef4b6e3c83b6e1e2a4bff`，仪器 APK `4d352ce3f76931f469ab1c1bc01528ea29c4d51dbdd4bbe7ca3bd1a0c57990a7`。每台从清空的应用数据启动账号专项，九条通过记录均齐全。复跑用 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-account-switch-only`，平板改为 `--device tablet35`。
- 原生列表按格式、书名和同名版本的短指纹区分原书。确认框显示当前账号。取消、退出或切换账号后确认均未发出原书请求，新账号未被操作，书目、笔记和同步日志保持不变。正常操作仅下载所选版本。确认后拉快照或取文件途中切换账号，旧传输被拒绝，没有将另一版本导入本机。
- 模拟服务另验证 A → B → A 隔离、书签冲突、位置候选、离线处理、单书传输不清空待同步队列，以及已入库但进度写入失败后的恢复。未向真实 WorkOS 发送账号请求。

### iOS 逐本下载确认和账号切换（2026-12-15 晚）

- `python3 -B native/tests/verify_apple_workos.py --original-download` 从原生设置进入账户，使用回环服务提供的已登录会话。iOS 18.1 英文 iPhone SE 第三代 1／1 通过（36.075 秒），日文 iPad Pro 11 英寸 M4 1／1 通过（34.766 秒）。另检查简中文案格式化。
- 两份同名 TXT 在书架和确认框显示格式、标题及摘要前八位，确认时核对账号。取消 `e0898ccd` 版本后操作仍可用。确认 `e744e6d1` 后只发出一次匹配的原书 GET。核对请求序列、入库标题和原书字节，SHA-256 为 `e744e6d1d813b0b1f336283195045f65db966aba9abc0f36ab0ef527035bd6de`。
- 另用 `native/ios/check.sh` 在独立 iPhone SE 第三代模拟器运行 `-only-testing:SeaReaderTests/MobileCloudSyncTests`，28／28 通过，119.133 秒。覆盖确认后账号已切换、云端原书已恢复成新版本等情况。此次未向真实 WorkOS 提交登录表单。

### Android 首页和书库的 Ctrl+F（2026-12-15 晚）

- Android 15 Pixel 6 与 Pixel Tablet 均使用上文账号专项同一 Release APK `eacea6004427069317efb3ec474947dcedee85f1b3bef4b6e3c83b6e1e2a4bff`。通过系统按键事件在首页打开全库搜索，未点按输入框就直接输入。重复 Ctrl+F 保留查询，取消后可重新打开，回车提交 Harbor。在书库再次按 Ctrl+F 看到已有查询。打开 HomeHarbor 后同一按键触发「书内查找」，取消后回到正文。两台均通过。
- 另验从首页进入和取消系统文件选择器、导入、旧筛选下搜索全库、外观及设置。手机 411 dp、平板 800 dp 的英文常规字号各 1 轮，手机 320 dp 和平板 800 dp 的简中、日文、英文 200% 字号各 3 轮，共 8／8 通过。
- 独立复跑用 `python3 -B native/tests/verify_android_multilingual.py --device both --home-shortcuts-only`。本轮同一批次的平板书签面板专项出现首行缺失，合并进程退出码为 1。这里仅计入有完整通过记录的首页专项，书签另行复测。

### iOS 首页 ⌘F 和搜索面板首次聚焦（2026-12-15 晚）

- 首轮不再代替用户点按搜索框后，iPad 外接键盘专项和 iPhone、iPad 从首页导入后的搜索均在首次输入 `NoHit123` 时报告输入框无焦点。只在首页响应 ⌘F，并在系统面板显示完成后激活一次原生搜索。已打开搜索、阅读器、设置或文件选择器时不重新触发首页操作。
- iOS 18.1 模拟器 Release 可执行文件 SHA-256 `352cba6310aa961d648841624314e301f42d057fc05877b2b4b8e646ad2a7172`。沿用不点输入框的测试，iPad Pro 11 英寸 M4 键盘专项 38.044 秒，iPhone 16 Pro 首页 160.040 秒，iPad 首页 101.480 秒，**3／3 通过**。使用系统模拟按键，无实体键盘。
- 首次直接输入无结果词，重复 ⌘F 保留查询。关闭后再次 ⌘F，直接键入 `harbor reading` 并打开英文书。iPad 键盘专项核对正文查找。两台首页专项经系统文件选择器导入英文与韩文 EPUB，切换外观与分类后跨分类搜索，返回后核对两本原件 SHA-256 和临时副本清理。
- 复跑用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --hardware-keyboard-only` 以及 `python3 -B native/tests/verify_apple_multilingual.py --device both --home-actions-only`。

### Android「书签与标注」面板及键盘松键（2026-12-15 晚）

- 「全部」和「书签」都能在当前位置直接添加或移除书签，也能记录页笔记。空列表仍有入口。切换书签保留筛选词、选中类型、笔记与原阅读位置。放大字号后两个操作上下排列。
- Pixel Tablet API 35 首次在 EPUB 找不到 `Page 1 · E000000`。复用旧 APK `eacea600…4bff`，让测试按住 Ctrl+Shift+D，等面板取得焦点、出现「记录当前位置」后才抬键，TXT 同样丢失 `Page 1 · T000000`。弹窗误将打开操作的松键当作关闭。首版保护也约束了 Esc，两个模拟器都能查到两条摘录，但 Esc 关闭超时。最终只对在弹窗内开始的 Ctrl+Shift+D 响应关闭，Esc 仍可独立关闭。
- 最终非调试 APK SHA-256 `768dcc89a89e4b940a6580f810972b4504844691f5429db914ca5ba605675ec0`，仪器 APK `e2f033fb7b0556e6b9f058ccfd69ef1c92be7638d8c469fe09e4bf1858c92b35`。签名及 16 KB ZIP 对齐通过。两台 Android 15 模拟器均逐项核验了延迟松键、第二次快捷键关闭、重新打开、Esc 关闭、两行原文、搜索第二条后跳转至偏移 8，另验 v29 迁移和页笔记写入重试、页面重建、过期编辑。

| 隔离设备 | TXT、EPUB、PDF 书签面板 | 页笔记 | 已存摘录复制 |
| --- | --- | --- | --- |
| Pixel 6 | 3／3，第二页 TXT 原文偏移 543，EPUB 偏移 604，PDF 第 2 页 | 3／3 | 5／5 |
| Pixel Tablet | 3／3，第二页 TXT 原文偏移 1603，EPUB 偏移 532，PDF 第 2 页 | 3／3 | 5／5 |

- 平板首次运行最终版时，TXT 通过后进程中止。模拟器事件日志 21:50:07 的 `am_kill` 明确为 Google Play 服务退出后，系统终止依赖其 FontsProvider 的 SeaReader。该次合并运行保留失败结果。将签名和 SHA-256 完全相同的两份 APK 复制到独立临时目录，再建同型号设备。额外观察到 Google Play 服务重启一次，待其进程连续稳定 65 秒并复查桌面后重跑，书签及复制均通过，退出码 0。
- 单项复跑用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --reader-bookmark-controls-only` 和 `--saved-excerpt-copy-only`，手机改为 `--device phone`。两项使用同一对 APK 时在专项之间清空隔离应用数据。65 秒等待仅用于本次诊断复测。

### Android 15 平板书签专项独立复跑（2026-12-15）

- 上轮临时使用的等待条件已纳入标准验收入口。API 35 的书签专项等系统桌面就绪，Pixel Tablet 另要求 Google Play 服务进程连续稳定 65 秒。进程更换、消失或桌面失焦重新计时，240 秒内未就绪报错。仅影响测试准备，不重试运行中的失败。
- `scripts/with-scratch.sh python3 -B native/tests/test_android_launcher.py` 四项通过。随后执行 `JAVA_TOOL_OPTIONS=-XX:ActiveProcessorCount=2 python3 -B native/tests/verify_android_multilingual.py --device tablet35 --reader-bookmark-controls-only`，退出码 0。未签名 Release APK SHA-256 为 `fa75cb8640e42d4fc608df51950af6be32ab5b8007ba3d3900a3fb452e52e869`。
- 新建模拟器实测 v29 迁移、TXT 和 EPUB 第二条摘录跳转至偏移 8、TXT／EPUB／PDF 全部与筛选面板切换书签且保留笔记、写入失败重试、系统重建和陈旧编辑均通过。已核对本轮临时目录清除。

### 移动原型搜索快捷键与账户面板（2026-12-15）

在独立 Chrome 页面以 430 × 920 视口分别切换 iOS 和 Android 原型。旧版 df90934c 首页按 ⌘F 或 Ctrl+F，直接输入 Harbor 再按相同快捷键，两端都变为空字符串。修订后两端均保留 Harbor，主动关闭后重开为空。在书库外观、设置和模拟等待 WorkOS 授权页面按相同快捷键，原面板和状态保持。两种原型均无页面脚本异常。本项测试不提交真实登录表单。
