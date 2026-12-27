# Windows 本地构建复测

补充 e9b32f39fa8639688573d85f9ed53f2563560d79。远端交接 0e3c3ef8，git fetch origin 仍因 FETCH_HEAD 拒绝访问失败。实际编译对象为 a0c7fa5f2024a126ff7c029c20a56f56ccee58aa 加本地既有修改（CloudLibrarySync.cs、InterfaceLanguage.cs、MainWindow.CloudShelf.cs、MainWindow.xaml、SeaReader.Native.csproj），未提交这些修改。无法凭该 SHA 单独复现本地源码。

Windows 10.0.26300 x64，PowerShell 7.7.0。默认 dotnet 未发现 SDK，独立缓存 SDK 10.0.404 可用。首次运行应用构建 PASS，探针构建 FAIL，MSB3030 找不到 apphost.exe。缩短临时路径并关闭 UseAppHost 后复测如下。

```powershell
$env:UseAppHost='false'; $env:TEMP=$env:TMP="$HOME\AppData\Local\Temp"; $sdk="$HOME\AppData\Local\SeaReaderBuild\dotnet-10.0.404\dotnet.exe"; & $sdk --list-sdks; $env:RestoreSources="$HOME\AppData\Local\SeaReaderBuild\nuget-feed"; $env:NuGetAudit="false"; $env:DOTNET_CLI_TELEMETRY_OPTOUT="1"; pwsh -NoProfile -File native/tests/Check-Windows.ps1 -Dotnet $sdk -Modes four-platform,library-cloud-account,library-reading-data,multilingual-reader
```

应用 DLL 和探针 DLL 构建 PASS，均为 0 警告 0 错误。控制台摘录如下。

```text
FAIL four-platform
FAIL library-cloud-account
FAIL library-reading-data
FAIL multilingual-reader
Exception calling "RunManagedProbe" with "3" argument(s)
```

四项均在托管探针启动时拒绝访问，脚本退出 1。PortableSmokeDesktop.cs 使用 CreateDesktop 和 CreateProcess，现有日志未区分具体失败调用。功能断言未获验证。已确认复测临时目录清理。仍需允许启动隔离桌面的环境、可用样书及跨端设备，安装升级、UI 截图与窗口尺寸、真实云同步和跨端回读待验。
