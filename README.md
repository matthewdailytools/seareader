# SeaReader

SeaReader 是适用于 Windows 11 x64 的本地阅读器。当前设计与原型以 GitHub 已发布的 Windows 原生内测 `v0.1.0-native-internal.246` 为准。

- [下载 Windows 11 x64 未签名便携版](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246)。解压后运行 `SeaReader.exe`。
- [发布版设计与跨端接续](SeaReader-发布版设计.md)
- [发布版交互原型](SeaReader-四端原型.html)
- [Windows 验收记录](https://github.com/matthewdailytools/seareader/actions/runs/46563408378)

## Windows 源码构建

原生项目位于 `native/SeaReader.Native`。开发与打包使用 Windows x64、.NET 10 SDK、Node.js 和 Visual C++ x64 可再发行组件。

```powershell
npm ci
dotnet run --project native/SeaReader.Native
./native/package-win.ps1
```

原型可以直接用浏览器打开，也可通过 `python seareader_server.py` 在本机查看。原型使用同源 Windows 构建画面演示书库与阅读工具切换，实际文件导入、排版和下载请在原生应用中体验。
