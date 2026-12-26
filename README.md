# SeaReader

Windows 11 x64 原生阅读器。[下载最新未签名便携版](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246)，解压后运行 `SeaReader.exe`。

## macOS、iOS、iPadOS 和 Android 开发入口

迁移以 Windows 原生提交 [655dcb4](https://github.com/matthewdailytools/seareader/tree/655dcb43f95c6ff6918e9753e23e4c799fd11391) 为基线。该提交包含三套新外观，晚于上方下载版本。

1. 先读[跨端迁移指南](SeaReader-跨端迁移指南.md)，按目标平台确定界面、交互、实现顺序和实机对照图。
2. 按[跨端功能验收](SeaReader-跨端功能验收.md)逐项开发、测试和登记差异。四个平台分别验收。
3. [当前设计](SeaReader-发布版设计.md)说明功能归属。[四端交互原型](SeaReader-四端原型.html)演示导航路径，部分画面早于本次迁移基线。

### 移动原生工程

- [iOS 与 iPadOS](native/ios/project.yml) 使用 SwiftUI、UIKit 和 PDFKit，共用 macOS 的文档解析。需要 Xcode、XcodeGen 和 iOS 18 以上的运行目标。
- [Android](native/android/settings.gradle.kts) 使用 Kotlin、Android Views、SQLite 和 PdfRenderer。需要 JDK 17 或兼容的 Android Studio JBR、Android SDK 35 和 API 26 以上的运行目标。

从仓库根目录执行。两端检查脚本在临时目录生成测试书。iOS 命令中的目标设备必须已安装在本机，Android 命令需要启动模拟器或连接设备。

```sh
native/ios/check.sh -destination "platform=iOS Simulator,name=iPhone 16 Pro,OS=18.1"
python3 -B native/android/check.py :app:installDebug :app:installDebugAndroidTest
adb shell am instrument -w \
  com.matthewdailytools.seareader.test/com.matthewdailytools.seareader.LibraryTestRunner
```

复验 iOS 原生 XCTest 的 Release 构建时，给检查脚本追加 `-configuration Release ENABLE_TESTABILITY=YES`，让测试 target 能通过 `@testable import SeaReader` 读取应用模块。

`native/ios/check.sh` 默认保留 XCTest 的标准输出和失败信息，关闭失败时的额外系统诊断，避免后台收集器在临时目录清理后重新生成文件。需要详细排障时可显式添加 `-collect-test-diagnostics on-failure`。

Android Release 仪器测试使用下文的验收脚本，或在 `scripts/with-scratch.sh` 管理的临时工程中运行 Gradle 的 `:app:assembleRelease :app:assembleReleaseAndroidTest`，加上 `-PseaReaderTestBuildType=release`。需要手动安装时，用同一份测试证书签署两份 APK。测试包与目标 APK 使用相同构建类型。

在 Mac 上从仓库根目录运行 `python3 -B native/tests/verify_apple_multilingual.py`，可复跑 iPhone 和 iPad 的 Release 多语言界面验收。默认使用 iOS 18.1 模拟器，可用 `--device iphone` 或 `--device ipad` 单独运行，或用 `--runtime` 指定已安装的系统运行时。可重复传入 `--runtime`，用同一构建依次测试多个系统版本。脚本用系统文件入口导入十二份 TXT／EPUB，逐本核对字节、翻页和返回原位，再从末页结束进程，核对冷重开恢复同一末页及末段原文。另在 iPhone 英语和 iPad 日语界面核对 TXT／EPUB 的触屏选字、高亮及删除，可用 `--highlights-only` 单独复跑。用 `--search-only` 可复跑日文竖排 EPUB 与阿拉伯文 TXT／EPUB 的原文查找、旋转及返回原位。结束后清理临时模拟器和构建目录。

用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --files-import-only` 复跑 iOS 18.1 系统「文件」批量导入，26.4 改用 `--device iphone --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4`。测试在隔离模拟器选中第一份样书时放入两份没有书目记录的文件，分别将 Big5 繁体 TXT 和阿拉伯文 EPUB 的中间字节改动一位，其余十个位置保持为空。测试从书库一次选中十二份多语言样书，核对处理份数、书目数量、每本的 SHA-256、提供方原件及临时副本清理。两份旧文件都必须被正确的原件替换。18.1 曾发生本地文件提供方报错 -1005 且部分已选文件未交给应用。2026-12-18 曾在 iPad 重现。若界面测试在回执检查等步骤失败，脚本会在移除模拟器前尝试列出缺失或原件异常的样书、额外和重复记录数，以及测试期间系统文件提供方含 -1005 的日志行数。日志行数不能直接认定为漏交的文件数。若书库或日志不可读，摘要会注明无法检查。保留最初的失败，仍要求十二份全部通过。

用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --import-visibility-only` 复验 iOS 书库导入，平板用 `--device ipad`。从手工排序的书库切到收藏并筛选 TXT，先取消选择，再只打开坏书，最后混选正常 EPUB、改名副本和坏书。检查筛选、成功和失败提示、新书位置、原件和临时副本。Android 可用 `python3 -B native/tests/verify_android_multilingual.py --device phone --mixed-files-import-only` 复验搜索无结果、TXT 筛选、混合导入和去重。

iPhone 和 iPad 系统分享用 `python3 -B native/tests/verify_apple_multilingual.py --device both --runtime com.apple.CoreSimulator.SimRuntime.iOS-18-1 --mixed-files-share-only`。先传入失效附件，再传入 Big5 繁体 TXT、日文竖排和阿拉伯文 EPUB、改名副本与损坏的 EPUB。检查分享扩展指明失效文件并给出重试提示，书库另行指出损坏的书。重复分享并重启后，核对三份原件的字节和 Big5 末页的正文与页码。

Android 系统分享用 `python3 -B native/tests/verify_android_multilingual.py --device both --mixed-files-share-only`。纯文字分享应提示选择文件，取消后留在原页面。两次混合分享后核对三份原件，并在 Big5 末页收到空分享，打开系统选择器再取消。手机和平板从同一帧比对页码、正文区域和原文起止位置。默认 Pixel 6 模拟器另将窗口增高 10%，验证末页能容纳更多原文，恢复原高度后再次比对。不同窗口先核对正文边界，屏幕开孔和系统栏都可能影响总页数。Android 10 及以上另测同一附件从两处传入并夹带说明文字和链接。

用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --import-visibility-only` 复验长书架。在手工排序列表中从 11 本增至 12 本，检查 TXT 筛选下导入的英文 EPUB 是否立即可见，阅读返回后比较所在行的位置和全部原件的 SHA-256。

用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --home-actions-only` 复验 iOS 首页。平板改用 `--device ipad`。测试从首页取消一次导入，重新打开选择器导入英文和韩文 EPUB，核对处理数量、书库外观、重启、跨分类搜索和阅读返回。用 `--home-resume-only` 另测续读卡与全部在读列表。另用 `--device ipad --hardware-keyboard-only` 复查外接键盘。从首页按 ⌘F 直接输入书名，关闭后再次搜索，进入阅读器后同一快捷键查找正文。用 ⌘D 添加或移除当前页书签，⇧⌘D 打开书签列表，在书签筛选下再按一次关闭。移除书签后检查页笔记和阅读位置是否保留。

Apple 可用 `--book-details-only` 复验简体中文、英语和日语界面的书目保存失败及重试。脚本只在新建的模拟器里暂时阻断书库索引写入，核对原表单里的书名和作者仍可编辑，恢复写入后用同一表单保存。

运行 `python3 -B native/tests/verify_android_multilingual.py` 可复跑 Android Release 多语言验收。需要 Android 模拟器、Command-line Tools、Build Tools 35.0.0 及宿主架构对应的 Android 35 Google APIs 和 Android 34 AOSP 系统镜像。默认依次测试 Pixel 6 和 Pixel Tablet。每台模拟器退出后立即回收该设备的临时目录与数据盘，共用安装包及本轮证据保留到整组测试结束。仅在 SDK 镜像有明确的 data/empty_data_disk 标记且没有 userdata.img 模板时预建临时数据盘。包括全零模板在内的其他镜像由模拟器自行初始化，Android 14 平板可能要求约 7.2 GiB 可用空间。单独测试时，也可用 `--device phone` 或 `--device tablet` 单独运行。指定 `--apk` 可复用同一源码构建的未签名 APK。使用 `--bundle <AAB>` 时，脚本通过 `bundletool` 安装设备拆分包。可用 `--bundletool <可执行文件>` 指定本地工具。脚本在构建前检查所选设备的系统镜像，模拟器数据及配置、测试证书和构建产物均写入单次临时目录并随退出清理。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --home-resume-cards-only` 在 Pixel 6 和 Pixel Tablet 上复验 Android 首页续读卡。用 PDF、固定版 EPUB、CBZ、AZW4、可重排 EPUB 和 TXT 检查预览入库与桌面格式交换。重开书库后核对页码、进度条、读屏标签和原文位置，再验证重复导入不覆盖本地进度。测试同时检查同名书、重读、云端位置、横滑卡片及键盘焦点。可加 `--apk` 指向本机未签名候选。

运行 `python3 -B native/tests/verify_android_multilingual.py --device both --home-shortcuts-only` 复验 Android 首页。使用 API 35 手机与平板模拟器，检查从系统文件选择器取消和导入、旧筛选下搜索全库、书库外观和设置。手机另在 320 dp 宽、200% 字号下切换中日英三种界面。首页按 Ctrl+F 后直接输入，回车提交。书库再次按 Ctrl+F 保留当前查询，在书内则打开正文查找。

系列搜索和返回位置可用 `python3 -B native/tests/verify_apple_multilingual.py --device both --series-overview-only` 与 `python3 -B native/tests/verify_android_multilingual.py --device both --series-overview-viewport-only` 复验。测试输入只有空白和首尾带空白的关键词，从长列表中进入系列，再通过书籍详情切换卷册，核对恢复后的筛选和可见行。

Apple 和 Android 的多语言验收脚本都支持 `--device both --annual-goals-only`。这组测试用七本多语言 TXT 和 EPUB 检查年度书目展开与收起、超额进度、已完成的一轮重读、改到上年、统计开关及当日时长留存。Android 专项检查通过 WindowInspector 读取原生对话框，使用脚本自建的 API 34、35 模拟器。

Apple 和 Android 的多语言验收脚本均支持 `--device both --reading-goals-only`，可在手机和平板上核对七个本地自然日、连续达标天数及更早的历史目标。Apple 另核对加减按钮、直接输入、取消与重新编辑、每日和年度目标的冷启动恢复及闰日记录。Android 在进程内切换时区，核对日期边界和未保存的输入，验证全角与阿拉伯文数字、非法粘贴和单独调整年度目标时导入记录不变。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --shelf-arrival-expiry-only` 或 `python3 -B native/tests/verify_android_multilingual.py --device both --shelf-arrival-expiry-only` 复验「今日上架」。测试只调整临时书库的首次入库时间。手机和平板分别检查冷启动、首页保持在前台跨过入库后第 24 小时的到期点时标签与置前同时取消，以及再次启动后的顺序。

用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --batch-shelf-only` 复验自定义书架，平板改用 `--device ipad`。用例按书名排序，逆序勾选两本书，新建书架后追加第三本。移出一本，冷启动后重新加入，再按手工排序核对文件和屏幕顺序。

用 `python3 -B native/tests/verify_android_multilingual.py --device phone --shelf-batch-actions-only` 验证 Android 自定义书架，平板改用 `--device tablet35`。按书名排序后逆序选择，检查新建和追加顺序。移出第一本再加入，打开手工排序，重建界面后核对卡片位置和书库排序。

两个多语言验收脚本均可加 `--device both --continuous-source-sync-only` 复验 TXT 与横排 EPUB 的段内续读。测试从一行中间的原文位置开始，滚动后清除本机视口，再按原文位置重开。使用隔离书库，无需 WorkOS 账号。

Android 阅读含术语表的 EPUB 时，可从「目录」进入术语表，或用外接键盘按 Ctrl+Shift+G 打开和关闭。词条与释义都可搜索，点选词条后选择前往原文。用 `python3 -B native/tests/verify_android_multilingual.py --device both --selected-text-find-only` 复验横排和竖排，将最后一项换成 `--fixed-epub-fragments-only` 可核对放大后的固定版式定位。

iPhone 和 iPad 都可从「目录」进入术语表，iPad 宽屏还可点顶栏的书本图标。使用外接键盘可按 ⌘L 开关术语表。运行 `python3 -B native/tests/verify_apple_multilingual.py --device both --study-cards-only` 复验两种 EPUB 的学习卡片、术语筛选和原文位置。iPad 模拟器在书库页单独发送一次 ⌘，避免 XCTest 重启应用后丢失首个修饰键。分别核对切换书籍、冷启动后的首次 ⌘L、普通 L 及触屏入口。iPhone 冷启动验证目录入口。

使用 `--device both --chapter-reading-order-only` 可复验三章 EPUB。单页、双页分别按屏核对 208 个正文标记，翻回时逐屏比对。连续滚动检查只有一行的中间章和前后两章能否双向衔接。

两个多语言脚本都支持 `--device both --directory-scroll-only`。用 52 章 TXT 验证目录能显示当前章节、再次打开时恢复上次浏览的章节，滚动目录不改变正文位置。Android 平板还会在停靠目录和窄窗弹窗之间切换。

用 `python3 -B native/tests/verify_apple_multilingual.py --device ipad --directory-scroll-only` 复验 iPad 书架分类与固定目录。切到收藏、收起分类，再从菜单返回全部书籍。先固定阅读目录，重启检查书架收起且目录展开。再关闭目录、展开书架，重启检查相反组合。小屏手机改用 `--device iphone-se` 验证书架菜单与临时目录。

用 `python3 -B native/tests/verify_android_multilingual.py --device tablet --shelf-sidebar-only` 检查平板书架分类。宽窗下收起或展开分类，核对书卡实际起点、搜索、格式、想读、导航与阅读目录。再检查 600 dp 窄窗、三语冷启动和 200% 系统字号回退。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --reader-bookmark-controls-only` 检查键盘、触摸书签和页笔记。测试在临时书库拒绝一次写入，核对草稿、重试结果及相邻笔记。另测系统重建页面及保存前云端名称发生变化。在「书签与标注」的全部列表和书签筛选下切换当前书签，核对筛选词和已有页笔记。

用 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --selection-copy-only` 实测 iOS 复制，平板改用 `--device ipad`。长按「标注」里的已保存记录，检查「复制摘录」与「共享标注」同时可用。逐字核对页笔记、横排及日文竖排 EPUB、PDF、固定版 EPUB 五份摘录，另核对四种即时选区的普通复制和附出处复制。测试从临时模拟器读取剪贴板，复查进度和标注记录。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --saved-excerpt-copy-only` 核对 Android 已保存笔记和标注的「复制摘录」，旧系统用 `--device api26`。检查跨页 TXT、无作者 EPUB、固定版 EPUB、PDF、带笔记书签，逐字读取剪贴板。纯书签无复制或共享入口。即时选区的回归入口为 `--selection-copy-with-source-only`。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --bookmark-previews-only` 检查 iPhone 和 iPad，另可选 `--device iphone-se` 复验小屏。TXT 和 EPUB 各放同页两条书签，搜索第二条后编辑笔记，临时阻断书库写入后重试，移除再添加书签。换字号并冷启动后，翻页只写一条笔记，分别按书签和笔记筛选，再跳回原位置。测试会核对原书、书签 ID、笔记正文和独立页注的归属。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --direction-only` 复验日文左起、右起竖排和混排章节的翻页方向。两册竖排书还会查找末句、旋转屏幕、跳回首页并两次返回，逐步核对原文偏移和屏幕内的高亮。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --page-roundtrip-only` 在 Android 手机和平板逐页核对六种语言的 12 本 TXT 和 EPUB。可加 `--apk` 指定本地候选。两种设备均使用单页布局和 21 sp 字号，通过下一页、上一页从首页翻到末页再返回。每页核对页码、总页数和对应的解码原文。横排检查原生文本控件与方向标记，竖排检查 WebView 正文及书写方向。另用 `--direction-only` 验证手势。

用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --spread-roundtrip-only` 在 Android 15 平板以 21 sp 强制双页，逐屏往返核对六语 12 本样书。也可指定 `tablet` 测 Android 14。按页码范围分别读取左右半屏的原生正文或竖排 WebView，核对 TXT 从左页开始、日文竖排和阿拉伯文 EPUB 从右页开始。竖排按章节配对，章节页数为奇数时允许末页独立显示。此项检查控件位置和原文，不判断像素裁切。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --page-roundtrip-only` 在 iPhone 单页、iPad 双页逐本前进至末页再返回。按页码顺序读取 TextKit 行和 WebKit 正文，核对 TXT 解码结果及 EPUB 两章正文与注音，返回时核对原页内容和双页顺序。临时快照与样书随运行清理。用 `scripts/with-scratch.sh python3 -B native/tests/test_apple_page_roundtrip.py` 检查重复页、缺字、错序和注音等反例。

两个多语言脚本均可用 `--reader-find-continuity-only` 检查 TXT 查找后的返回、前进及新跳转替换旧路径。iOS 还会在触控跳转后用 ⌘[ 和 ⌘] 往返，检查正文位置和历史两端的按键行为。Android 在单页与连续滚动模式分别检查 Alt+Page Up／Down，先松 Alt 仍按历史跳转，长按只触发一次，取消不跳转。还会在按键期间打开查找框，核对对话框取得焦点、阅读器重新获得焦点和松键三个时点的原文偏移，再用下一次组合键返回。另用 `--pdf-find-step-only` 复验 PDF 跨批次往返和清空高亮。每次只选一种模式。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --vertical-find-rotation-only` 在 iPhone、iPad 复验两种日文竖排的相邻匹配、旋转、后退、前进和清除。随后手选连续滚动，从第二章横滑回第一章。样书直接放入临时书库，前后校验文件字节及批注。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --reread-restart-only` 复验 Android 本轮重读。检查 TXT 取消后恢复原页及页内行位置，PDF 从书库和阅读器两次重开同一轮并取消恢复第 2 页。可加 `--apk` 指定本地候选。

用 `python3 -B native/tests/verify_android_multilingual.py --device both --vertical-finish-only` 检查 Android 竖排 EPUB 的书尾操作。手选连续滚动、原书指定连续滚动和逐章滚动都要到最后一列才显示完成按钮。连续滚动的长末章还会从最后一列重开本轮，核对轮次 ID 和书首列位置。回滑时检查按钮消失，点按后核对原文位置和重读记录。脚本随后强制停止应用，核对新进程从书库重开三本书时的末列位置和已读完状态，并验证开始及取消重读时的本地视口。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --reread-restart-only` 复验 iPhone 和 iPad 的重读。先从已读完的 PDF 开始重读，再从阅读器和冷启动后的书库分别选择「重新开始本轮」。核对同一轮 ID、页序和总页数，取消本轮后恢复原页。

用 `python3 -B native/tests/verify_apple_multilingual.py --device both --vertical-finish-only` 复验竖排 EPUB 的书尾操作。手选连续滚动的短末章和原书指定连续滚动的长末章分别覆盖首读和重读。长末章从最后一列重开本轮，回到第一章首列后再次读到书末。横滑、回退、旋转和冷启动时检查完成按钮、原文位置和读完时间。

在 macOS 上运行 `python3 -B native/tests/verify_mobile_bookmark_relay.py --apk <本地未签名 Release APK 路径>`，用 iPhone 16 Pro iOS 18.1 和 Pixel 6 API 35 模拟器接力同步 UTF-8、Big5 两份 TXT、日文竖排 EPUB 和带重复页码的 PDF。需要两套模拟器运行时、Node.js、npm 和支持 `req -addext` 的 OpenSSL。脚本沿用 Windows 同步验收的本地 HTTPS Worker 和模拟 WorkOS 授权，在临时 D1 上兑换同一账号的两个设备会话。两端分别运行原生同步代码。第一轮由 Android 删除并重加书签，iPhone 一次同步接回新名称。第二轮由 iPhone 删除并重加，Android 在原书签上离线改名。核对确认前云端名称不变，确认后 iPhone 收到本机选择。两轮都检查各自的私人笔记。随后 iPhone 向临时 R2 上传 Big5 原书，Android 下载并接收原文位置，再回传新位置和多语言书签。iPhone 移除云端原书后，两端核对本地原件与书签，Android 另查私人笔记。接着由 Android 上传竖排 EPUB 和两条仅末字不同的书签，iPhone 下载后从「乙」移到「甲」并改名，Android 接收后移除云端原书。检查两条书签、进度和两端本地原件。最后 iPhone 上传原书页码都为「1」的两页 PDF，Android 改名后再跨页、删除其中一条书签。检查实际页序、进度百分比、同页缩放、私人笔记和移除云端文件后的本机副本。

为上面的命令追加 `--desktop-peers` 可联测四个设备会话。先把 .NET 9 SDK 的 `dotnet` 加到 PATH。脚本用 Swift 编译 macOS 同步客户端，用 .NET 编译 Windows 的 CloudApiClient，两者在 macOS 上通过临时证书访问同一个本地 Worker。移动端完成 PDF 接力后，在同一本 Big5 TXT 上依次由 macOS、Windows、iPhone、Android 写入偏移 50、60、65、68。检查位置回传、版本递增和偏移 72 的书签保留。桌面客户端各自输出 `MAC_PROGRESS_RELAY_PASS` 和 `WINDOWS_API_PROGRESS_RELAY_PASS`，iPhone 输出 `APPLE_DESKTOP_PROGRESS_PASS`。桌面端覆盖 API 互操作，桌面窗口、系统凭据持久化和 Windows 系统环境仍须分别验收。

接力结束后，脚本通过 iPhone 会话撤销同名 Android 设备，核对旧会话无法读写、其余设备列表和书库快照一致。把被拒绝的同一笔进度交给有效会话写入，检查游标和版本只增加一次，再让已撤销会话重试，仍须返回 401。其余会话各自重发原请求、用相同操作编号提交不同进度、再重发原请求，核对回执不变、不同进度被拒绝且快照保持一致。最后逐台退出。成功输出 `RELAY_RETRY_PASS` 和 `RELAY_REVOCATION_PASS`。这一步直接请求本地 Worker，未操作客户端的退出按钮。

接力脚本还会在 Android 下载的 Big5 TXT 和 iPhone 下载的竖排 EPUB 上各改动一个字节。先用完整副本确认同步正常，再检查损坏状态、未上传的进度和书签。普通同步应保留损坏副本并报告异常，只有确认下载后才恢复原书。iPhone 另检查错误账号的确认无效。恢复前后检查原书字节、本机编辑、云端状态和后续跨设备同步。测试只写入临时书库。

同步前，脚本在两个设备的模拟授权流程中分别中断交换、重开网页，再送达旧网页的回调。只允许当前尝试提示重开，原请求应仍能等待授权。最后一次授权成功后只可兑换一次。看到两条 `MOBILE_RELAY_REOPEN_PASS` 表示这一步通过，随后将会话交给原生客户端。此步骤不操作 Safari 或 Chrome 界面。

看到 `MOBILE_BOOKMARK_RELAY_PASS` 且退出码为 0 表示通过。证书、测试会话、书库、两台模拟器与编译输出随本轮回收。不会读取官网密钥或操作线上账号。

复验阅读位置冲突时，Apple 运行 `python3 -B native/tests/verify_apple_workos.py --progress-review`。另用 `python3 -B native/tests/verify_apple_workos.py --bookmark-review` 在 iPhone SE 和 iPad 上核对同名书签、取消、重启以及本机和云端两种删除。Android 运行 `python3 -B native/tests/verify_android_multilingual.py --device both --cloud-account-switch-only` 覆盖位置与书签。上述用例使用隔离会话和模拟同步服务。真实 WorkOS 注册登录及回调配置见[官网联调说明](website/README.md#本地-workos-登录)。

iPhone、iPad 和 Android 的首页、书库均有可见的云同步入口。登录后按格式和内容摘要合并本机书目与云端书目，支持仅云端书目、逐本下载与本机可读状态，续读按已知阅读时间排序。默认自动交换书目、阅读位置和书签，可在账户页关闭「自动同步阅读数据」。关闭时仍可查看远端书目，原书仍须逐本确认传输。「刷新云端书架」始终只查看远端记录，不上传本机更改或消费待发送操作；「立即同步」可手动双向交换阅读数据。用 `python3 -B native/tests/verify_apple_workos.py --browse-original` 检查首次同步前的浏览、下载与同名版本隔离，使用临时回环服务和模拟器。重传时依次模拟云端空间不足与同书传输占用，两次提示后均可从原书架手动重试。

移动端新增书架直达回归：`python3 -B native/tests/verify_apple_workos.py --integrated-shelf` 实际安装 iPhone SE 与 iPad 模拟器应用，从原生书库确认同名不同摘要书目和取消、下载、摘要校验；Android 的 `--cloud-account-switch-only` 同时覆盖新书架入口和原书逐本操作。既有严格手动协议回归在隔离会话中显式关闭自动生命周期，保留原有请求数与游标断言。

原书按书传输。确认下载前核对账号、格式和书名。同名且同格式的版本附有文件 SHA-256 前八位。用 `python3 -B native/tests/verify_apple_workos.py --original-download` 和 Android 的 `--cloud-account-switch-only` 验证取消不下载、确认后只取选中版本。两项均使用隔离的测试会话。Apple 的下载测试把同名版本放在 26 本书的中间，首次浏览测试把目标放在仅两本书的末尾。两组均要求下载完成时「打开书籍」和「移除云端原书」完整可见且能直接点按。

用 `python3 -B native/tests/verify_apple_workos.py --fixed-resume` 验证 iPhone SE 和 iPad 的云端续读。测试在临时模拟器和本机回环服务上分别下载印刷页码重复的 PDF 和固定版 EPUB，只提供原文位置。先退出应用再冷启动，检查首次打开前的首页页码、点卡片后实际到达的页面和原书内容。可加 `--runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 指定系统版本。

Android 登录时，如果默认浏览器无法载入 WorkOS，可返回账户页点「选择其他浏览器」，在系统选择器中选用已安装的浏览器。只有一个可用浏览器时，系统可能直接打开它。此操作继续当前授权。若正在确认登录，应用会先等确认结果。取消登录、授权过期或登录完成都会清除等待中的打开请求。

在隔离模拟器上复查 WorkOS 托管登录页，运行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone --cloud-browser-only` 或 `python3 -B native/tests/verify_android_multilingual.py --device phone --cloud-browser-only`。两者均从原生账号页打开真实表单，核对邮箱登录按钮和注册链接，重开并取消，不提交账号。iPhone 和 iPad 会展开 Safari 地址栏并校验 SeaReader Staging 的完整 AuthKit 主机名。用 `--device both` 一起复查两种布局。Android 也要求浏览器地址栏显示对应主机名，并在同一份界面树中找到两项操作。用 `--device tablet35` 复查 Chrome 平板布局，用 `--device api26` 复查旧版 WebView Browser Tester 的完整 HTTPS 地址。浏览器未识别或地址栏不唯一时不通过。切换租户时需同时复核 iOS、Android 和 Windows 托管页测试中的主机名。Android 还会在临时模拟器内停用和恢复浏览器，确认返回应用后错误消失。用 `python3 -B native/tests/verify_apple_workos.py --default-staging --preflight` 可分别从有样书的 iPhone 和空书库的 iPad 检查登录入口及取消状态。这些检查不代表登录成功或同步完成。Apple 入口自动使用模拟器签名以访问钥匙串。Android 将最后一个参数改为 `--cloud-offline-sign-out-only` 可通过模拟响应复测授权查询期间的重开、取消、成功登录和离线退出。同一组测试也检查浏览器不可用时自动过期、返回前台和重开前的有效期，以及确认登录时跨过有效期的成功和等待两种结果。

Android 15 双浏览器回归用 `python3 -Bu native/tests/verify_android_multilingual.py --device phone --cloud-browser-only --dual-browser`，平板用 `--device tablet35`。保留 Chrome 默认设置，先验证不可用和两次重开，再在一次性模拟器内安装从 `native/tests/chooser` 构建的 testOnly WebView。选择时核对两个包名，按返回取消选择，再选 QA Browser，检查该进程界面中的已提交 HTTPS 来源、邮箱登录和注册入口。最后按返回并在应用中取消登录。测试浏览器只用于加载预发布表单，不输入凭据，随临时工程清除。

用 `python3 -B native/tests/verify_apple_workos.py --session-recovery` 从 iPhone SE 和 iPad 原生账户页复测冷启动恢复失败。iPhone SE 用两台独立模拟器分别测试持续不可用和重试后恢复，iPad 测试重试后恢复。恢复后在日语界面检查同名设备的撤销流程。三次测试均使用回环服务，退出并重启后核对请求次数、登录入口和原书字节。Android 的 `--cloud-offline-sign-out-only` 还覆盖同步日志损坏、会话被拒绝、清除凭据失败和切换账户后保护新会话。这些故障测试无需提供线上账号。

iOS 和 Android 的已登录设备列表始终显示上次活动、登录时间和会话编号。即使设备同名、登录时间相同，也可以对照目标设备上标为本机的编号，再在确认框中核对。撤销另一台同名设备后，刷新列表仍能看到原来的编号。每次重新登录都会得到新的编号。上述 iPhone SE、iPad 和 Android 用例共用一对同名设备 ID，检查列表、无障碍信息和确认框里的编号，以及取消后服务端实际收到的撤销目标。Android 还会在重新打开列表时调换两行的位置。撤销请求返回 `404 not_found` 时，两端重新查询列表。仅确认目标会话不存在时提示该会话已不在列表中，不自动重发撤销请求。

用 `python3 -B native/tests/verify_apple_workos.py --session-recovery --replace-from-ref 2c67cef0` 验证 Apple 端升级后保留登录。可将提交号换成支持同一隔离钥匙串测试的旧版本。脚本在临时目录构建两版 Debug 模拟器应用，先核对空钥匙串下的登录入口，仅在旧版写入模拟会话。覆盖安装后校验新旧可执行文件，检查离线重试、恢复、退出和再次冷启动。测试只访问回环服务。六语书库升级另用 `verify_apple_multilingual.py` 的 Release 流程验收。

Apple 在处理冲突后保持账户页打开，从系统分享面板导入云端书架正在等待的 EPUB，检查回到原页后是否出现「上传原书」，且未自动上传。Android 在下载单本原书或接收进度后检查首页书卡与续读操作，并模拟原书已入库而进度写入失败的情况。

Apple 和 Android 脚本均支持 `--system-theme-only`，可用日文竖排 EPUB 和阿拉伯文 TXT 复验系统深浅色实时切换、独立护眼纸色和恢复跟随书库。两端核对实际截图中的纸色和开篇正文。

给任一多语言验收脚本加上 `--device both --epub-printed-find-only`，可用三本临时 EPUB 复验书内查找。手输数字时分别检查原书页码、当前排版页和正文结果，长按选中的数字只搜索正文。用 `각 が CAFÉ` 查同一章中采用两种 Unicode 写法的页标，依次跳到两个原文位置并返回。另检查日文竖排同章重号、固定版放大后的同页不同位置和逐次返回。Apple 用截图核对目标色块，Android 检查视口中心和屏幕可见范围。Android 还用三页 PDF 检查完整页标排在部分匹配前、重号保留物理页顺序、跳到第 3 页后返回第 1 页。加 `--include-api26` 可用同一 APK 复验 Android 8.0。

Apple 可用 `--rich-footnote-only` 复跑 EPUB 脚注。样书覆盖横排、竖排和固定版式，核对脚注的原书文字样式、剪贴板纯文本和关闭后的阅读位置。可加 `--maximum-text-size` 复验最大辅助字号。

Android 可用 `--epub-footnote-styles-only` 复跑相同的 EPUB 脚注。脚本分别核对横排原生链接、日文竖排和固定版网页内的触摸链接、五种文字样式、纯文本复制、关闭后的原文位置及普通章节链接的返回历史。

用 `python3 -B native/tests/verify_android_multilingual.py --device phone --annotation-drafts-only` 验证从 TXT、横排和竖排 EPUB、PDF 选区新增笔记，以及编辑已有的单段、跨段和 PDF 标注。改用 `--device tablet35` 复验平板。脚本在隔离书库中模拟拒写，重建阅读界面后检查正文、选区和样式，再验证重试、并发修改保护和冷启动回读。

Android 可用 `--inline-selection-note-only` 复跑从 TXT 和横排 EPUB 原文打开已保存笔记。用例核对触摸与无障碍动作、冷启动、连续滚动、无高亮标记及 Windows v1 交换。

Android 可用 `--vertical-inline-note-only` 复跑日文竖排 EPUB 的原文笔记。对未声明阅读方式的书，手选连续滚动，横滑越过分块进入下一章，再冷启动核对原文位置。另检查竖横混排的分章显示、原文链接的跳转和返回，以及开启触摸探索后的系统无障碍动作。

Android 可用 `--vertical-authored-scroll-note-only` 复跑作者指定 `scrolled-continuous` 的日文竖排 EPUB。验收检查原生阅读页的滚动布局，并核对笔记位置和书内链接的往返。

Android 可用 `--fixed-epub-geometry-note-only` 复跑固定版 EPUB 从 Windows v1 导入矩形标注、原稿绘制、作者链接、编辑、物理页续读与重新导出。

Android 可用 `--fixed-epub-selection-note-only` 复跑固定版 XHTML 里的原生长按选字、页内链接滚动后的原稿坐标、冷启动重开和高亮。用 `--device api26` 复验 Android 8 的原生选区和脚本隔离。

Apple 可用 `--direct-selection-note-only` 复跑 TXT、横排 EPUB 和日文竖排 EPUB 的原文笔记。用例核对从选区新增、冷启动、从原书正文打开及保留绘制样式。竖排用例另核对单击、双击与长按。

Apple 可用 `--fixed-epub-note-only` 复跑固定版 EPUB XHTML 原文笔记。用例核对长按选字、重复词的准确位置、冷启动后从原文打开、实际高亮颜色和作者脚注。

Apple 可用 `--fixed-epub-geometry-note-only` 复跑 Windows v1 固定 EPUB 矩形笔记的文件导入、绘制、编辑、书内链接返回和文件导出。

Android 另可用 `--theme-accessibility-only` 在同一次原生仪器测试中保持无障碍连接，逐步核对可见正文节点和截图纸色。可与 `--bundle` 搭配复测 Release 拆分包。

Android 可用 `--vertical-reflow-only` 验证竖排 EPUB 在增大阅读字号和缩窄窗口时重新分页，逐页核对原文和原文锚点，并检查竖排缩略图、脚注及插图。

Android 可用 `--large-txt-index-only` 复验两份约 14 MiB TXT 的前六页、完整索引和末段定位。用 `--device api26` 在 Android 8.0 模拟器复跑。输出记录的是文档引擎耗时，首屏绘制另行验收。

Android 可用 `--measured-txt-only` 复验原生 TXT 阅读界面的缩略图、字号重排、尾页跳转和返回原位。该用例另记录一份 14 MiB 合成文本的实际行高分页引擎耗时。

Android 可用 `--device api26 --large-txt-import-only` 通过系统文件选择器导入两份约 14 MiB 的中英混排 TXT。分行样书通过目录跳到末章，单行样书按页码跳到末页，两份均核对返回第 1 页及删除下载原件后的末页续读。用例同时记录点按书目后观测到正文绘制和完整页数的耗时，包含界面自动化开销。用 `--device phone` 可在 Android 15 模拟器复跑。

iOS 首次入库时先保存本次校验过的原书，再写入书目。目标位置已有普通文件时，写入书目失败会尝试还原原文件。若还原也失败，保留书库内该次暂存目录中的旧文件，供书库恢复时核对，不能当作构建缓存清理。封面在书目写入成功后单独保存。

Android 首次入库时在数据库事务内先插入书目，再安装核验过的原书。插入失败时保留原有文件，文件安装失败时回滚新增书目。两端都拒绝把符号链接和目录当作原书覆盖。

移动端重新导入相同内容时，按 SHA-256 核对书库私有副本。缺失、截断或内容损坏时，用本次导入的已校验文件修复，保留原书的阅读记录。健康副本不重写。阅读数据恢复预览分别列出缺少原书和原书校验失败的数量，最多显示三本校验失败的书名。先重新导入对应原书，再重新预览。预览后已匹配的文件发生变化时，合并会中止。

Android 可用 `python3 -B native/tests/verify_android_multilingual.py --device both --import-integrity-only --include-api26` 复验首次入库遇到数据库拒绝写入、并发导入、修复、异常路径保护和恢复冲突。三台模拟器共用一次构建，单测最低版本可用 `--device api26 --import-integrity-only`。Apple 通过 `native/ios/check.sh` 运行 MobileLibraryTests 中的并发重导和损坏修复用例，以及 MobileExchangeTests 中的 `testExchangeRejectsChangedOriginalAndRestoresOnlyVerifiedBooks`。

Android 可用 `--device tablet --system-split-only` 与系统「设置」并排。iPad 可用 `python3 -B native/tests/verify_apple_multilingual.py --system-split-only` 与 Safari 并排。两端都核对日文竖排 EPUB、阿拉伯文 RTL TXT／EPUB 和繁体 Big5 TXT 在分屏前后的可见正文与实际窗口宽度。

Android 15 平板可用 `python3 -B native/tests/verify_android_multilingual.py --device tablet35 --talkback-split-focus-only` 复跑 TalkBack 分屏焦点。专项持续启用 TalkBack，核对进入分屏和恢复全宽后自动聚焦先前打开的日文正文。

Android 可用 `--device phone --translation-only --apk <未签名APK>` 在隔离的 Android 15 模拟器复验中、日文翻译模型的实际下载和冷启动离线翻译。运行时需要联网获取模型，脚本会关闭该临时模拟器的 Wi-Fi 和移动数据，再核对系统默认网络及实际译文。

Apple 可用 `python3 -B native/tests/verify_apple_multilingual.py --epub-exchange-only` 复跑 EPUB 默认布局的系统导入与导出。测试从独立临时应用选取两份 Windows v1 JSON，核对合并后的阅读行为和导出数据。`--epub-roundtrip-only` 会先用系统面板导出，再重启 SeaReader 并导入同一份 JSON。`--epub-export-only` 单独验证系统导出。

iOS 和 iPadOS 也可从系统分享面板将阅读数据 JSON 发送给 SeaReader，再在「设置 → 阅读数据交换」打开共享文件，核对匹配书目后确认合并。取消时文件仍可稍后查看。

Apple 可用 `python3 -B native/tests/verify_apple_multilingual.py --large-txt-import-only` 在 iPhone 和 iPad 模拟器复验约 14 MiB 的分行及单行 TXT。用例从系统文件入口导入样书，采样正文像素，记录点按书目后观测到正文和完整页数的耗时，再核对末页及冷启动续读。

已安装 Android 35 的 Google APIs 16 KB 页大小镜像（`google_apis_ps16k`）时，可传入 `--device phone16k`。脚本先核对模拟器实际报告的页大小为 16,384 字节，再安装候选包并执行所选验收。

在 macOS 上临时安装该镜像时，通过 `scripts/with-scratch.sh` 在同一轮内完成安装和验收。将 `ANDROID_HOME` 和 `ANDROID_SDK_ROOT` 指向 `$SEAREADER_SCRATCH/sdk`，用原 SDK 的 `sdkmanager --sdk_root="$ANDROID_HOME" 'system-images;android-35;google_apis_ps16k;arm64-v8a'` 安装镜像。将原 SDK 的 `cmdline-tools` 和 `emulator` 复制到临时 SDK（同一 APFS 卷可用 `cp -Rc`），其余所需的 `platform-tools`、`build-tools` 和 `platforms` 可链接。工具目录使用软链接时，avdmanager 可能回到原 SDK 查找镜像。可先将 `ANDROID_AVD_HOME` 设为本次临时目录下新建的空目录，用临时 SDK 的 avdmanager 创建并删除一个 Pixel 6 探测设备，再启动验收。

使用 `python3 -B native/tests/verify_android_multilingual.py --catalog-download-formats-only` 可在手机和平板的 Release 模拟器复跑书源流程。脚本提供本地 RSS 与 OPDS，验证系统返回订阅列表、重新打开目录，以及 MOBI／AZW3 样书的下载、预览、入库和清除下载记录后的冷启动重开。样书来自无扩展名和以 `.html` 结尾的下载地址，入库文件以 SHA-256 核对。可加 `--apk <未签名 APK>` 复用已构建的候选包。

使用 `python3 -B native/tests/verify_android_multilingual.py --device phone --image-ocr-files-only` 可复跑 Android 通过系统「文件」选图、识别结果复制和空白／损坏图片提示。可把 `--device phone` 换成 `--device api26`，或用 `--apk <未签名 APK>` 指定候选包。

移动端可以逐本检查六种语言的 TXT 和 EPUB 开篇与冷启动恢复末页。Apple 使用 `python3 -B native/tests/verify_apple_multilingual.py --device both --reading-only`，同时检查前后翻页、目录跳转和返回原位。Android 使用 `python3 -B native/tests/verify_android_multilingual.py --device both --cold-only`。两端单独运行 `--appearance-only` 可核对三种外观中首屏的翻页按钮。测试会读取可用状态，并测量实际显示的文字或图标与背景之间的颜色差，避免禁用按钮与普通按钮看起来一样。

需要核对实际画面时，在同一次 `scripts/with-scratch.sh` 运行内给以上正文测试或 `--large-text-only` 添加 `--reader-evidence-dir "$SEAREADER_SCRATCH/pages"`。每个设备的每本书有 `-opening.png` 和 `-restored.png` 两张图。先检查正文、双页顺序、末段和页脚，再退出临时环境。下例适用于 macOS 终端，按回车后自动清理截图。

```sh
scripts/with-scratch.sh bash -c '
  set -e
  python3 -B native/tests/verify_apple_multilingual.py --device iphone --reading-only --reader-evidence-dir "$SEAREADER_SCRATCH/pages"
  open "$SEAREADER_SCRATCH/pages"
  read -r -p "看完截图后按回车清理"
'
```

使用 `--cold-only` 可通过原生界面验证逐本导入和冷启动续读。配合已有 `--apk` 或 `--bundle <AAB>` 时，无需构建测试 APK。加上 `--upgrade-from <旧版未签名APK>` 可验证覆盖安装后续读。旧包和替换产物采用同一测试证书，覆盖安装后核对所有已安装 APK 的哈希、末页和原文。逐本读到末页和重新打开验收结束时，均在强制停止前后检查系统事件。若记录了阅读器主进程无响应，即使界面已恢复也判失败。

Android 的 `--cold-only --upgrade-from` 默认测三本，即 Big5 TXT、日文竖排 EPUB 和阿拉伯文 TXT。加 `--upgrade-all-languages` 测六语 TXT 与 EPUB 共 12 本。按需再加 `--verify-upgrade-session` 检查隔离设备会话，`--verify-upgrade-bookmarks` 检查书签跳转，`--verify-upgrade-annotations` 检查标注与笔记定位，全语言下另核对原书 SHA-256。若两版排版规则相同，加 `--verify-upgrade-folios` 严格比对末页、双页范围和总页数。预期会重排的升级可以省略此选项，仍须定位末页并匹配末句。普通冷启动始终比对完整页码。日文竖排 EPUB 的升级回读还会检查新版页脚的原书页码。恢复末页应显示原书 23，同时开启书签与标注校验时，点开篇书签、重返末页、点开篇笔记依次应显示 12、23、12。旧版只负责写入阅读位置，不要求旧版已修复页脚。

Apple 覆盖安装验收可用 `python3 -B native/tests/verify_apple_multilingual.py --device both --replace-from-ref <旧提交> --upgrade-all-languages` 示范。脚本使用临时模拟器构建两版 Release，默认三本，加 `--upgrade-all-languages` 后覆盖六语 TXT 与 EPUB 共 12 本，分别核对原书、末页、书签、页笔记和选区笔记，并在结束时自动清理。新版每读完一本都会重新读取书库，检查所有原书、书签、页笔记、选区笔记及原文位置。仅当日文竖排 EPUB 的末页重排时，允许该书自身的末页位置变化，仍要求末页、原书页码和章节符合预期。

复测 TXT 去重标题引起的分页变化，运行 `python3 -B native/tests/verify_apple_multilingual.py --device iphone-se --txt-title-upgrade-from-ref 35033500`。该专项自动启用最大辅助字号，仅检查英文、阿拉伯文 TXT 从 38 页变为 37 页时的末页正文、原文位置、书签与两类笔记。常规覆盖安装仍沿用原有页码检查。

用 Android 原生读取器生成跨页 TXT 交换样本时，在 Android 验收脚本传入 `--device phone --cross-page-txt-exchange-dir <目录>`。在同一临时运行中用 `SEAREADER_ANDROID_EXCHANGE_DIR="$SEAREADER_SCRATCH" native/ios/check.sh -destination "platform=iOS Simulator,id=$UDID" -only-testing:SeaReaderTests/MobileExchangeTests`，其中环境变量指向上一步的实际交换目录，UDID 指向隔离模拟器。入口将两份输入文件复制到临时 XCTest 资源包，核对输出包含 `APPLE_CROSS_PAGE_TXT_PASS`。也可沿用应用缓存输入并设置 `TEST_RUNNER_SEAREADER_ANDROID_CROSS_PAGE_TXT=1`。测试在应用缓存写出 `cross-page-txt-ios.json`。测试安装可能更换容器路径，取回文件前用 `simctl get_app_container` 重新查询数据容器。在原 Android 命令附加 `--cross-page-txt-return <iOS 导出文件>`。测试先清空隔离书库中这本测试书的旧标注，再导入两次，验证跨页高亮的两段、独立页笔记和带书签页笔记。整个过程在同一次 `scripts/with-scratch.sh` 运行中完成，交换目录放在 `$SEAREADER_SCRATCH` 下。

从仓库根目录构建移动端候选包。

```sh
bash native/ios/build-ios.sh
python3 -B native/android/check.py --package-release
```

两端打包后，运行 `scripts/with-scratch.sh python3 -B native/tests/verify_mobile_handoff.py`。它只读核对[真机验收表](SeaReader-跨端功能验收.md#真机验收所用的本地候选包)里的四份未签名归档、Android 发布清单和两份真机样书，要求本机已生成这些文件。发布目录有更新的未固定 Android 候选时会报错。临时重建样书后逐项比较，退出即清理。该命令不验证签名或实际安装。

iOS 脚本用 `project.yml` 在临时目录生成工程，构建 arm64 Release，并核对主应用和分享扩展的版本、最低系统版本、iPhone／iPad 支持、系统打开与分享类型、三种界面语言及两个压缩包内的文件。未签名的应用 ZIP 和 `SeaReader-unsigned.ipa` 均输出到 `release/ios/`。设备安装需要有效签名和对应配置。

iPhone／iPad 真机内测使用 Xcode 的 Release Testing 分发。用 `project.yml` 在临时源码目录生成工程，为 `SeaReader` 和 `SeaReaderShare` 选择同一 Apple Developer 团队。两个 App ID 的配置描述文件均需允许 `group.com.matthewdailytools.seareader`，并覆盖本次登记的设备。以 `SeaReader` scheme 和通用 iOS 设备目标归档，再由 Xcode Organizer 导出签名 IPA。工程、归档及 DerivedData 都放在本次临时目录中，只将交付的签名 IPA 留在 `release/ios/`。安装后按[真机验收表](SeaReader-跨端功能验收.md#真机验收所用的本地候选包)记录签名包哈希，实际验证分享扩展和主应用可通过 App Group 交接文件。[Apple 注册设备分发指南](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices)

Android 脚本在临时目录构建 Release APK、AAB 并运行 lint。通过后将两个未签名包和 SHA-256 校验清单一同发布到 `release/android/` 下的哈希目录。每次成功发布后保留当前候选及最近一个回退候选，自动清理超过 24 小时且目录内容和校验清单符合发布格式的旧候选。候选按 `SHA256SUMS` 的修改时间排序，重新发布相同包时通过校验后刷新该时间。添加和移除固定标记不会改变发布顺序。需要长期保留某个候选时，在该候选目录内创建 `.keep` 文件。真机安装和分发需要对应签名。

Android 真机直接安装使用分发签名的 APK。先对未签名 APK 执行 `zipalign -c -P 16 4`。如需重新对齐，在签名之前完成。用对应分发密钥执行 `apksigner sign --ks <密钥库> --out <签名APK> <未签名APK>`，在提示时输入密码。再用 `apksigner verify --verbose --min-sdk-version 26` 和 `zipalign -c -P 16 4` 检查签名 APK。覆盖安装前确认签名证书与设备上的版本匹配，以保留书库和阅读数据。[APK 签名](https://developer.android.com/tools/apksigner) · [16 KB ZIP 对齐](https://developer.android.com/tools/zipalign)

默认测试使用仓库附带及本地生成的样本，包括 Android 实际导出的 PDF 选区高亮。需要真实 KindleGen 样本的额外用例在缺少样本时跳过。可把共用的 KindleGen 样本放入 `native/android/app/src/androidTest/assets/`，运行 `native/ios/check.sh` 时会在临时测试工程中补齐相应样本。 如需在 Android 回读 iOS 的 PDF 高亮测试导出，可在执行 `xcodebuild` 时设置 `TEST_RUNNER_SEAREADER_KEEP_PDF_EXCHANGE_FIXTURE=1`，在模拟器应用缓存中取得各标注样式的 JSON。

当前工程覆盖文件导入、书库、基础阅读与续读，以及 RSS／OPDS 订阅、下载预览和独立入库。iOS 测试复用 TXT、EPUB、PDF、FB2／ZIP、HTML、DOCX、ODT、CBZ 和 AZW4 样本；Android 已接入 TXT、PDF、基础横排 EPUB、FB2／ZIP、HTML、DOCX、ODT、CBZ、无 DRM 的旧版 MOBI／AZW／PRC、AZW3／KF8 重排正文和 AZW4 Print Replica。解析样本通过只证明相应格式可识别和读取。各端的排版、手势、高级格式、书源下载和数据交换仍按跨端功能清单逐项验证。

要运行 iOS 的本地 HTTP 书源集成用例，在独立终端运行以下命令。它会生成样书并在服务退出时清理。

```sh
scripts/with-scratch.sh sh -eu -c '
  python3 -B native/tests/FormatFeed/mobile_fixtures.py --native-root "$SEAREADER_SCRATCH/native"
  fixtures="$SEAREADER_SCRATCH/native/ios/Tests/Fixtures"
  feed_dir="$SEAREADER_SCRATCH/feed"
  mkdir -p "$feed_dir/books"
  cp "$fixtures/mobile-rss.xml" "$feed_dir/"
  cp "$fixtures/harbor-notes.epub" "$feed_dir/books/"
  exec python3 -m http.server 18721 --bind 127.0.0.1 --directory "$feed_dir"
'
```

运行 iOS 测试时在 `xcodebuild` 前加上 `TEST_RUNNER_SEAREADER_SOURCE_FIXTURE_URL=http://127.0.0.1:18721/mobile-rss.xml`。Android Studio 模拟器可在书源页添加 `http://10.0.2.2:18721/mobile-rss.xml` 复测下载及入库。已安装测试 APK 时，可复跑队列验证。

在 Mac 上运行 `python3 -B native/tests/verify_apple_big5_rss.py` 可用 iOS 18.1 的 iPhone 和 iPad 模拟器复跑 Big5 RSS 下载。用 `--runtime com.apple.CoreSimulator.SimRuntime.iOS-26-4` 可切换至已安装的 26.4，添加 `--html-endpoint` 可验证以 `.html` 结尾、返回通用二进制内容的下载地址。脚本验证原生书源下载、入库、清除下载和结束进程后恢复到末页，并核对书库中的 TXT 与原样书字节一致。两台模拟器逐台运行，每台测试退出后即清理设备数据。

运行 `python3 -B native/tests/verify_apple_ocr_files.py` 可复跑 iOS／iPadOS 从系统「文件」选图、识别文字、剪贴板回读以及空白和损坏图片提示。脚本在临时目录生成样图和测试构建。可用 `--device iphone` 或 `--device ipad` 指定设备，用 `--runtime` 指定已安装的模拟器运行时。

```sh
adb shell am instrument -w \
  -e queue_fixture http://10.0.2.2:18721/books/harbor-notes.epub \
  com.matthewdailytools.seareader.test/com.matthewdailytools.seareader.LibraryTestRunner
```

### 书源故障样本

运行 `python3 -B native/tests/verify_apple_catalog_return.py --device iphone-se --device ipad` 验证从 OPDS 目录直接下载并预览或导入。脚本使用独立的本地服务，核对预览返回位置、冷启动、下载复用、失败重试、取消、离开目录以及清理下载队列后的书库副本。

Android 用 `python3 -B native/tests/verify_android_multilingual.py --device phone --catalog-download-actions-only` 检查 OPDS 和 RSS 目录的直接下载、预览、导入及冷启动返回。平板改用 `--device tablet35`。换成 `--catalog-refresh-position-only` 可复验远端目录插入同名条目后的定位。

在 Android 手机和平板模拟器复跑已订阅目录的离线恢复，使用 `python3 -B native/tests/verify_android_multilingual.py --device both --catalog-offline-only`。脚本自行启动临时 OPDS 服务，订阅后强制结束应用，依次注入 HTTP 503 和损坏内容，检查旧目录可读、重试后显示新卷及退订清除副本。只保存已订阅的目录，各页上限为 4 MiB。打开下级目录和下载书籍仍需联网。

要复跑下载中断、重试及异常响应测试，启动带故障夹具的本地 RSS 服务。

```sh
scripts/with-scratch.sh sh -eu -c '
  exec python3 -B native/tests/FormatFeed/server.py --port 17831 --output "$SEAREADER_SCRATCH/feed" --download-faults
'
```

iOS/iPadOS 模拟器可以用同一个服务运行普通下载和故障用例。将命令中的 UUID 换成目标模拟器的 UUID。

```sh
TEST_RUNNER_SEAREADER_SOURCE_FIXTURE_URL=http://127.0.0.1:17831/feed.xml \
TEST_RUNNER_SEAREADER_QUEUE_FAULTS=http://127.0.0.1:17831 \
native/ios/check.sh -configuration Release ENABLE_TESTABILITY=YES ARCHS="$(uname -m)" \
  -destination "platform=iOS Simulator,id=<模拟器 UUID>" \
  -parallel-testing-enabled NO \
  -only-testing:SeaReaderTests/MobileSourceTests
```

Android 模拟器运行上述仪器测试命令时，在运行器名称前加入 `-e queue_faults http://10.0.2.2:17831`。

在上述服务运行期间，使用 `python3 -B native/tests/verify_android_multilingual.py --device both --download-faults-only --download-fixture-port 17831` 可单独复跑 Android 队列测试。测试覆盖中断、空文件、过大响应，以及已入库的下载副本丢失后，同一链接返回另一本 EPUB。模拟器和临时书库在脚本退出时清除。iOS 的 `MobileSourceTests` 同时覆盖同内容重新下载与等长 TXT 换版。

保留上述服务运行时，可用 `python3 -B native/tests/verify_android_multilingual.py --device phone --download-faults-only --download-fixture-port 17831` 在隔离 Release 模拟器单独复跑中断恢复、空文件重试、网页误回和大小上限。使用 `--device api26` 可在最低支持版本复跑。

保持上述书源故障夹具服务运行，再执行 `python3 -B native/tests/verify_android_multilingual.py --native-only --download-fixture-port 17831 --wifi-download-policy` 会在隔离的 Android 14 和 15 模拟器上核对仅 Wi-Fi 下载与重试策略。脚本先确认默认网络为蜂窝，受限任务进入等待后再开启 Wi-Fi，并核对这些任务完成。

从 Android 原生书源验证后台续传时，在模拟器中订阅 `http://10.0.2.2:17831/faults/background-qa/retry-feed.xml`，点下载后回到系统桌面。服务器仅发送前 512 字节，记录系统是否在应用回到前台前发出非零 Range 请求。返回 SeaReader 后打开预览，核对 EPUB 内容。另可订阅 `http://10.0.2.2:17831/faults/handoff-qa/handoff-feed.xml`，服务器发送前 128 KiB 后保持连接约 30 秒，便于在后台切换 Wi-Fi 和蜂窝网络。复跑时换用新的路径标识，方便区分服务端日志。

## Windows 源码构建

需要 Windows x64、.NET 10 SDK、Node.js 和 Visual C++ x64 可再发行组件。

```powershell
npm ci
dotnet run --project native/SeaReader.Native
./native/package-win.ps1
```

本轮 Windows 候选默认使用 `%APPDATA%\SeaReader-Windows` 的独立书库，不自动读取或迁移旧 `%APPDATA%\seareader`。`SEAREADER_DATA_DIR` 仍可显式指定书库。候选兼容其他端当前的阅读数据交换与云同步格式，首发范围见 [Windows 对齐计划](Windows-macOS-alignment-plan.md)。

运行当前 Windows 原生账户、阅读数据交换和六语阅读回归：

```powershell
pwsh -NoProfile -File native/tests/Check-Windows.ps1
```

入口自动通过 scratch 包装器构建和测试；WPF 源码、编译结果、样书与隔离书库随运行清理。可用 `-Dotnet <SDK中的dotnet.exe>` 指定 SDK，或用 `-PackageDirectory <已解压便携包>` 检查指定包。`-Modes` 接受逗号分隔的专项名称，例如 `library-cloud-account,library-reading-data,pdf-search`；`windows-cloud-worker` 使用本机临时 HTTPS 服务。需要留存验收日志时显式传入 `-EvidenceDirectory <目录>`，该目录由调用者管理，默认不保留日志。

## macOS 原生版

SwiftUI／AppKit 项目位于 [native/macos](native/macos)。最低部署版本为 macOS 14，内测包同时包含 Apple Silicon 和 Intel 架构。在本地使用 Xcode 构建，也可运行以下命令：

```bash
native/macos/build-macos.sh debug
native/macos/Tests/smoke.sh
native/macos/build-macos.sh package
```

内测版输出到 `release/macos/SeaReader.app` 和 `release/macos/SeaReader-macOS.dmg`。打包时随应用安装无 DRM Kindle 阅读组件和本地翻译运行时。优先使用可用的系统翻译，首次使用本地翻译时按需获取模型。调试版使用独立的书库目录。

命令行调试应用输出到 `release/macos/debug/SeaReader.app`。

### 构建和测试临时文件

macOS 和 Linux 非交互运行时，包装器为任务创建独立进程组。主命令正常或异常退出后，包装器通知同组残留进程退出，最多等待 3 秒后强制结束，再删除临时目录。收到外部中断时仍保留 20 秒退出时间。预览服务器应在前台运行到测试结束，避免主动脱离进程组。交互终端不对共享进程组执行清理。可用 `scripts/with-scratch.sh python3 -B scripts/test_with_scratch.py` 回归验证。

每次构建和测试使用独立的临时目录。macOS 和 Linux 用 `scripts/with-scratch.sh <命令> [参数]`，Windows 用 `python scripts/with-scratch.py <命令> [参数]`。包装器设置 `SEAREADER_SCRATCH`、`TMPDIR`、`TEMP` 和 `TMP`，在命令成功或失败退出后删除本次临时目录，并处理可捕获的中断。工具有专用输出参数时，将编译中间文件、临时样书、截图和测试报告定向到 `SEAREADER_SCRATCH`。例如，临时生成多语言样书可运行：

```bash
scripts/with-scratch.sh sh -c 'python3 -B native/tests/FormatFeed/multilingual_fixtures.py "$SEAREADER_SCRATCH/books"'
```

iOS 打包和 XCTest、macOS 打包和冒烟测试会自动使用包装器。Windows 打包会把 .NET 中间产物写进单次发布专用的临时目录。Android 和 Apple 多语言验收、Apple RSS 验收也会自动使用同一包装器，并在退出时清理本次创建的模拟器。Apple 验收入口还按本次设备 UUID 清理 CoreSimulator 保留在主机上的日志，覆盖正常退出、失败和可处理的中断。

Android 日常检查使用 `python3 -B native/android/check.py`，默认编译 Debug 版，也接受其他 Gradle 任务，例如 `python3 -B native/android/check.py :app:lintDebug`。脚本在临时目录复制构建所需的源码和样书，Gradle 项目缓存、Kotlin 会话数据和构建产物随临时副本一起清除。Windows 上将 `python3` 换为 `python`。需要留下 APK、AAB 或报告时，请使用发布流程。

构建和测试命令应在前台运行到结束，以便退出时自动清理。macOS 和 Linux 下，包装器会在清理期间保留并锁定本次运行的 `.lease`。若删除中途被强制终止，下次运行可继续回收已明确标记为正在清理且已解锁的同工作副本目录。其他带有效归属标记的残留仍需解锁且超过 7 天才会回收。每次顶层运行都会检查系统临时目录和默认发布目录。Windows 在正常退出、失败退出和可捕获中断时清理本次目录。便携包验收脚本 `native/tests/Test-PortablePackage.ps1` 会清理解包、样书、临时书库和探针输出。IDE 构建仍遵循 IDE 中配置的输出路径。

`release/` 用于交付。逐轮截图、日志、生成样书和打包中间文件随临时目录清理。按平台发布流程保留当前交付物和所需回退包。需要长期留档的验收证据、可复用样书、指定归档的发布包、用户书库和共享依赖缓存保留在各自的位置。

可在仓库根目录用以下命令预览和执行清理，无需重新构建。在 macOS 和 Linux 上用 `python3`。

```sh
python -B scripts/with-scratch.py --cleanup
python -B scripts/with-scratch.py --cleanup --apply
```

macOS、iOS 和 Android 打包在发布目录所在磁盘创建专用临时目录。编译、测试和发布暂存随退出清理。在 macOS 和 Linux 上，自动回收和独立清理均检查默认的 `release/macos/`、`release/ios/`、`release/android/`、`release/windows-native/` 和 `release/device-acceptance/`。只有带有本工作副本创建的持有标记的临时目录才能回收。已验证的交付物才移到正式路径。

macOS 翻译打包的解包目录、依赖暂存及 npm 日志随单次运行清理。经过 SHA-256 校验的 Node.js 归档保留在 `$XDG_CACHE_HOME/SeaReaderBuild`，未设置时使用 `~/Library/Caches/SeaReaderBuild`。通用清理也检查这个缓存目录下属于当前工作副本的过龄临时目录。

独立清理可立即回收符合发布格式的旧 Android 候选。Android 清理和发布共用同一把锁，回收前校验当前候选和回退候选的包哈希。验收记录或覆盖安装测试需要保留具体 APK、AAB 时，在对应候选目录内创建 `.keep`。 独立清理会报告固定保留的 Android 候选数量及归档大小。手工存放的旧发行包或验收目录按原有留档管理。

排查磁盘占用时可分别查看 `release/`、`native/` 和 `.git/`。历史发行包、指定回退包和验收截图可能占用较多空间。`release/cross-platform-fixtures/` 也可能含验收命令引用的样书。清理命令会报告是否找到符合条件的临时目录或旧 Android 候选。新增脚本时，构建和测试应默认写入单次临时目录，确需跨轮保留的输出应注明用途及由哪个发布流程负责清理。

从 Windows 迁移时，先退出 Windows 版并复制包含 `library.sqlite` 和 `books` 的目录，再从 macOS 设置的「数据」页选择该副本。迁移会核对书籍哈希，并列出无法映射的阅读记录。

0.1.6（11）补齐流式正文的捏合预览、缩放反馈和固定版的键盘缩放。见[本机验收记录](native/macos/验收/0.1.6/对照与实测.md)。

0.1.5（10）继续对照 Windows 候选提交 655dcb4。首页同时显示最多三本在读。见[本轮续读、竖排双页、跨章滚动和缩放恢复](native/macos/验收/0.1.5/对照与实测.md)、[上版逐项对照和三套外观](native/macos/验收/0.1.4/对照与实测.md)、[跨端阅读数据交换](native/macos/验收/0.1.4/数据与翻译.md)、[扩展格式测试命令](native/macos/验收/0.1.4/格式验证.md)和[历次验收记录](native/macos/验收记录.md)。
