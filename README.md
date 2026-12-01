# SeaReader

Windows 11 x64 原生阅读器。[下载最新未签名便携版](https://github.com/matthewdailytools/seareader/releases/tag/v0.1.0-native-internal.246)，解压后运行 `SeaReader.exe`。

- [当前设计与跨端验收范围](SeaReader-发布版设计.md)
- [四端交互原型](SeaReader-四端原型.html)

## Windows 源码构建

需要 Windows x64、.NET 10 SDK、Node.js 和 Visual C++ x64 可再发行组件。

```powershell
npm ci
dotnet run --project native/SeaReader.Native
./native/package-win.ps1
```
