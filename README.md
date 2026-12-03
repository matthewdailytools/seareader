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
