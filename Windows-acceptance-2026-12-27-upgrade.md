# Windows 便携包跨版本续读 · PASS

测试代码 54b36d1372ffc4649aa54002d76cf16af767e7e0。Windows Server 2025 x64，SDK 10.0.404。[作业日志](https://github.com/matthewdailytools/seareader/actions/runs/52075591209) · [哈希与探针日志](https://github.com/matthewdailytools/seareader/actions/runs/52075591209/artifacts/17962007480)。

[专用工作流](.github/workflows/windows-upgrade-301.yml) 分别下载运行 52053451038、52072919513 的便携包并核验 ZIP 摘要。仅在原附件可用期间可按原运行编号复测。两包解压在独立临时目录，以同一隔离书库执行：

```powershell
$env:SEAREADER_WINDOWS_UPGRADE_FROM = "$root/old/app"
./native/tests/Check-Windows.ps1 -PackageDirectory "$root/new/app" -EvidenceDirectory $logs -Modes installed-resume
```

旧版导入 TXT，Page Down 后关闭，新版打开同一原文件。UI Automation 读取的可见页文完全相同，书库仅一份原书。以下为日志摘录。

```text
5335e9d3390ddb061951de8f4ce5f5577dcaec2e B960DC4566D00C69AB640B44780071D49358FA6ABB9173D2060FCDA981AC4A6D
fcdd46dbd4bb15dadeea602d531238649b760228 D65BAF0CB45B73CA3BE6294605A23C3F8733CD8E1619742244373BAAEB4E537C
PASS Disposable probe released its 4 job processes.
PASS installed-resume
PASS Managed smoke loads SeaReader.dll from the exact extracted portable package.
SeaReader.dll SHA-256 F777C1634D2EC04C86C0BBD9DC4AC2E91B866D81E7CAE888F00BE409856B8748
PASS The upgrade uses distinct application builds.
PASS Installed reader imports and displays the first page.
PASS Page Down advances beyond the initial marker. Current text begins: MARKER-00005 The harbor lamp reflected in the water as a boat passed the he
PASS Installed reader closes normally with exit code zero.
PASS Reopening the original keeps exactly one imported book.
PASS Restart displays the same page text after the real page turn.
PASS Installed reader closes normally with exit code zero.
PASS Reopening the original keeps exactly one imported book.
PASS Cross-version page restored
```

新版测试库先初始化书库并写入显示偏好，旧版应用首次导入和保存进度。未覆盖旧数据库架构迁移、安装器覆盖升级、签名、卸载或真实账户同步。常规 installed-resume 未设置旧包路径时仍测试同版本重启。并行工作区同一测试文件有独立修改，整合时避免重复加入旧包选择逻辑。
