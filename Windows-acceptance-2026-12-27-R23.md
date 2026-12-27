# Windows R23 验收记录 · 2026-12-27

远端交接基线 0e3c3ef80f3841ac3746361953425ef65ec3333b。本地 git fetch origin 报 cannot open '.git/FETCH_HEAD': Permission denied。测试脚本取自本地 a0c7fa5f2024a126ff7c029c20a56f56ccee58aa，工作区已有 Windows 修改。以下结果仅覆盖已有 R23 包和本机构建环境，未验证远端源码。

Windows 10.0.26300 x64，PowerShell 7.7.0，Python 3.11.9。dotnet --info 显示 Host 10.0.11，无 SDK。

## PASS · 归档完整性

Get-FileHash release/SeaReader-Windows-R23*.zip

- SeaReader-Windows-R23.zip，184884530 字节，4E7525ED56E6E59DB7DCEF936539B60C42B81CEC4827CCEEE26DAB8C15371E5A，与既有 c5e4e35f 验收记录一致。
- SeaReader-Windows-R23-rollback-5f848746.zip，7F14686A58BA2F81E8FBB5FC193532C0DC5911A2058EA60600B8CD2CC14DD0C2。

```text
python -B -c "import zipfile; z=zipfile.ZipFile('release/SeaReader-Windows-R23.zip');print(len(z.namelist()),z.testzip())"
2069 None
```

## BLOCKED · 构建和四端回读

```text
pwsh -NoProfile -File native/tests/Check-Windows.ps1 -Modes four-platform
No .NET SDKs were found.
Check-Windows.ps1:83
Program "dotnet.exe" ended with non-zero exit code: -2147450725 (0x8000809B).
```

## BLOCKED · 便携包 smoke

```text
python -B scripts/with-scratch.py pwsh -NoProfile -File native/tests/Test-PortablePackage.ps1 -Archive release/SeaReader-Windows-R23.zip
PASS Package contains Windows x64 binaries and all three compressed OCR models.
PASS Bundled Node loaded Transformers and the native ONNX runtime.
Invoke-RestMethod: native/tests/Test-PortablePackage.ps1:93
```

样书 API 请求连接超时，退出码 1。需在具备 .NET 10 SDK 和样书网络访问的 Windows 环境复测。安装、升级、阅读、窗口尺寸和截图、真实云同步与跨端回读均未验证。
