# Windows 候选来源复核

## 主控与 CI 301

`git rev-parse 0e3c3ef8:native 06e57651:native` 两行均为 7da037f6f0eacb1336f4a17bae0dfd1e7cc64e37。主控 06e57651 与 Windows 分支共同基线 0e3c3ef8 的 native 目录一致。Windows 受测提交 fcdd46db 仅增加 Windows 工作流触发和证据条件，故[37 项 PASS](Windows-acceptance-2026-12-27-CI301.md)覆盖该主控版本的原生源码。二进制结论仅适用于记录中的确切 ZIP。

## 本地并行测试记录（只读复核）

以下目录均在 release 下。原执行命令与编译时工作区状态无法从文件名确认。未将这些结果计入 CI 301。

- windows-cloud-alignment-a0c7fa5f 的 library-cloud-account.log 中 DLL SHA-256 为 F682AF2C4CF39B78A07EB43A56386EE79497F869A7C4119B59230D914BC1570E。FAIL，固定 EPUB 第 2 页连续模式打开失败，LibraryCloudAccountSmoke.cs 第 545 行。
- windows-native-a0c7fa5f-evidence 的 results.log 为 18 PASS，17 份打印 DLL 摘要的日志均与下方 ZIP 匹配。另一项 native-roundtrip-export.log 仅有四类导出 PASS 和退出码。该构建固定 EPUB 第 2 页两次均通过。不同 DLL 的结果不足以证明前一失败已修复。
- installed-resume.log 记录翻页重开，没有旧包与新包接力的证据。跨版本升级仍待验证。

复核命令与结果如下。

```powershell
Get-FileHash release/SeaReader-Windows-Native-a0c7fa5f.zip
# A4BA014B145D409AF7A75E5AC4ED8534D0A1FBAE8788EEDC762D143653340484
python -B -c "import zipfile,hashlib; z=zipfile.ZipFile('release/SeaReader-Windows-Native-a0c7fa5f.zip'); print(len(z.namelist()),z.testzip(),hashlib.sha256(z.read('SeaReader.dll')).hexdigest())"
# 2083 None 98be6ec99ce9ccec8be9e7d285e547159f2ad4732c4b871bde559c8dda6460bf
```
