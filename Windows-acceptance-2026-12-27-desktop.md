# Windows 隔离桌面诊断

补充 a9fd5c929f091239a05df5a341eed6fdd05cb3b0。本地 a0c7fa5f，远端交接 0e3c3ef8。Windows 10.0.26300 x64，PowerShell 7.7.0。

## FAIL · 隔离桌面创建

在仓库根目录执行以下诊断，仅调用现有测试程序的桌面创建方法。

```powershell
$code = @'
Add-Type -Path native/tests/PortableSmokeDesktop.cs
$t=[SeaReaderPackageSmoke]
$m=$t.GetMethod("OpenPrivateDesktop",[Reflection.BindingFlags]"Static,NonPublic")
try {$h=$m.Invoke($null,[object[]]::new(1)); "Desktop created"} catch {$e=$_.Exception; while($e){$e.GetType().Name; $e.Message; $e.NativeErrorCode; $e=$e.InnerException}; exit 1} finally {if($h){$t.GetMethod("CloseDesktop",[Reflection.BindingFlags]"Static,NonPublic").Invoke($null,@($h))}}
'@
python -B scripts/with-scratch.py pwsh -NoProfile -EncodedCommand ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code)))
```

输出摘录

```text
MethodInvocationException
Win32Exception
5
```

退出码 1。native/tests/PortableSmokeDesktop.cs 第 285–286 行 CreateDesktop 返回空句柄，错误 5（拒绝访问）。RunManagedProbe 首先调用此方法，尚未执行阅读器断言。四项功能仍为 BLOCKED。需在允许创建隔离桌面的 Windows 会话复测。保留现有隔离机制。

git worktree list 另列出 0c3e7604 安装测试工作树。本次未操作该树、书库或发布包。
