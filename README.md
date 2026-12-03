# SeaReader

Windows 11 x64 原生阅读器。[下载最新未签名便携版](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246)，解压后运行 `SeaReader.exe`。

## macOS、iOS、iPadOS 和 Android 开发入口

迁移以 Windows 原生提交 [655dcb4](https://github.com/matthewdailytools/seareader/tree/655dcb43f95c6ff6918e9753e23e4c799fd11391) 为基线。该提交包含三套新外观，晚于上方下载版本。

1. 先读[跨端迁移指南](SeaReader-跨端迁移指南.md)，按目标平台确定界面、交互、实现顺序和实机对照图。
2. 按[跨端功能验收](SeaReader-跨端功能验收.md)逐项开发、测试和登记差异。四个平台分别验收。
3. [当前设计](SeaReader-发布版设计.md)说明功能归属。[四端交互原型](SeaReader-四端原型.html)演示导航路径，部分画面早于本次迁移基线。

## Windows 源码构建

需要 Windows x64、.NET 10 SDK、Node.js 和 Visual C++ x64 可再发行组件。

```powershell
npm ci
dotnet run --project native/SeaReader.Native
./native/package-win.ps1
```

## macOS 原生版

SwiftUI／AppKit 项目位于 [native/macos](native/macos)。最低部署版本为 macOS 14，内测包同时包含 Apple Silicon 和 Intel 架构。在本地使用 Xcode 构建，也可运行以下命令：

```bash
native/macos/build-macos.sh debug
native/macos/Tests/smoke.sh
native/macos/build-macos.sh package
```

内测版输出到 `release/macos/SeaReader.app` 和 `release/macos/SeaReader-macOS.dmg`。打包时随应用安装无 DRM Kindle 阅读组件和本地翻译运行时。优先使用可用的系统翻译，首次使用本地翻译时按需获取模型。调试版使用独立的书库目录。

从 Windows 迁移时，先退出 Windows 版并复制包含 `library.sqlite` 和 `books` 的目录，再从 macOS 设置的「数据」页选择该副本。迁移会核对书籍哈希，并列出无法映射的阅读记录。

0.1.6（11）补齐流式正文的捏合预览、缩放反馈和固定版的键盘缩放。见[本机验收记录](native/macos/验收/0.1.6/对照与实测.md)。

0.1.5（10）继续对照 Windows 候选提交 655dcb4。首页同时显示最多三本在读。见[本轮续读、竖排双页、跨章滚动和缩放恢复](native/macos/验收/0.1.5/对照与实测.md)、[上版逐项对照和三套外观](native/macos/验收/0.1.4/对照与实测.md)、[跨端阅读数据交换](native/macos/验收/0.1.4/数据与翻译.md)、[扩展格式测试命令](native/macos/验收/0.1.4/格式验证.md)和[历次验收记录](native/macos/验收记录.md)。
