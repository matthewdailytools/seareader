# Windows CI 301 验收

受测提交 fcdd46dbd4bb15dadeea602d531238649b760228，交接基线 0e3c3ef8。Windows Server 2025 10.0.26100 x64，.NET SDK 10.0.404。未包含本地未提交修改。

[作业日志](https://github.com/matthewdailytools/seareader/actions/runs/52072919513/job/161011630065) · [候选包](https://github.com/matthewdailytools/seareader/actions/runs/52072919513/artifacts/17962510310) · [回归证据](https://github.com/matthewdailytools/seareader/actions/runs/52072919513/artifacts/17961639566)。候选附件 2027-01-03 UTC 到期。

## PASS · 构建、便携包启动与 37 项回归

工作流命令摘录，变量由 windows-native-build.yml 设置。

```powershell
./native/package-win.ps1 -OutputDirectory $output -RestoreSource 'https://api.nuget.org/v3/index.json'
./native/tests/Test-PortablePackage.ps1 -Archive $archive -VerifyReaderTitlebar -VerifyStartupSpread
./native/tests/Check-Windows.ps1 -PackageDirectory $package -EvidenceDirectory $evidence -Modes 'fullscreen-navigation,ocr-language,library-transfer,library-recent-focus,home-reading-goals,epub-series,library-series,reader-navigator-dock,novel-contents,search-continuation,printed-page-selection,vertical-reflow,vertical-blank-page,vertical-printed-search,vertical-search,mixed-flow,pdf-search,extra-formats,kindle-formats,print-replica,deep-txt-resume,horizontal-spread-language,display-awake,animated-turn,spread-resize,library-cloud-account,library-reading-data,multilingual-reader,windows-cloud-worker,large-txt,language-startup,vertical-language-startup,startup-spread,translation-recovery,four-platform,reader-special,installed-resume'
```

实际日志摘录（去时间戳）。

```text
Verified portable archive SHA-256 d65baf0cb45b73ca3be6294605a23c3f8733cd8e1619742244373baaeb4e537c and 185033953 bytes
PASS fullscreen-navigation
PASS ocr-language
PASS library-transfer
PASS library-recent-focus
PASS home-reading-goals
PASS epub-series
PASS library-series
PASS reader-navigator-dock
PASS novel-contents
PASS search-continuation
PASS printed-page-selection
PASS vertical-reflow
PASS vertical-blank-page
PASS vertical-printed-search
PASS vertical-search
PASS mixed-flow
PASS pdf-search
PASS extra-formats
PASS kindle-formats
PASS print-replica
PASS deep-txt-resume
PASS horizontal-spread-language
PASS display-awake
PASS animated-turn
PASS spread-resize
PASS library-cloud-account
PASS library-reading-data
PASS multilingual-reader
PASS windows-cloud-worker
PASS The native account probe uses the disposable HTTPS loopback Worker.
PASS large-txt
PASS language-startup
PASS vertical-language-startup
PASS startup-spread
PASS translation-recovery
PASS four-platform
PASS Windows native txt export includes one original, resume, bookmark and multilingual note.
PASS Windows native epub export includes one original, resume, bookmark and multilingual note.
PASS Windows native pdf export includes one original, resume, bookmark and multilingual note.
PASS Windows native fixed export includes one original, resume, bookmark and multilingual note.
PASS reader-special
PASS installed-resume
PASS Restart displays the same page text after the real page turn.
SeaReader.dll SHA-256 F777C1634D2EC04C86C0BBD9DC4AC2E91B866D81E7CAE888F00BE409856B8748
```

## 验收边界

installed-resume 验证导入、翻页、关闭、重开和单本去重。全新安装、旧版升级及签名状态未验证。four-platform 为 Windows 端交换样本测试，云 Worker 为 HTTPS 回环测试。真实账号接力、个人 Windows 11 主机截图及实测窗口尺寸仍待验。独立账号及阅读数据对话框步骤跳过，以上同名功能由包回归模式覆盖。本机隔离桌面错误 5 见 cbd954ae。
