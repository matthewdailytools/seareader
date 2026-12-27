# Windows CI 301 窗口实测与并行改动核对

对应 fcdd46dbd4bb15dadeea602d531238649b760228，命令、37 项 PASS 和包哈希见 [CI 301 记录](Windows-acceptance-2026-12-27-CI301.md)（02ef25c9）。[作业](https://github.com/matthewdailytools/seareader/actions/runs/52072919513/job/161011630065) · [含截图的回归证据入口](https://github.com/matthewdailytools/seareader/actions/runs/52072919513/artifacts/17961639566)。

Windows Server 2025 隔离桌面，缩放 100%。按 HWND 外框坐标相减，首页 400×610 → 1280×610 px，书架 400×770 → 1280×770 px。宽窗口由测试程序调整，超出运行器默认最大跟踪宽度。原生截图背景断言 PASS。窗口外框与 WPF 客户区 PNG 尺寸分别统计，附件未逐图目检，个人 Windows 11 交互验收仍待完成。

```text
The native window has arranged the wide shelf before comparing themes. Requested 1280 DIP (1280 px at 1.00×), actual window 1280.0 DIP and LibraryList 996.0 DIP, HWND (-48,-25)–(352,745) to (-48,-25)–(1232,745) px, original maximum track width 1044 px.
Wide Home lays out all three books alongside the annual goal. Requested 1280 DIP (1280 px at 1.00×), actual window 1280.0 DIP and LibraryContinueList 702.0 DIP, HWND (-48,-25)–(352,585) to (-48,-25)–(1232,585) px, original maximum track width 1044 px.
PASS Native screenshot retains the actual window background.
```

## 并行风险

本地 a0c7fa5f，主控 06e57651。git ls-files -u 无输出。仅在临时目录对六个有文本差异的文件各运行 git merge-file -p local base up（统一 LF）。MainWindow.CloudShelf.cs 返回 1，其余返回 0。未合并分支。并行任务的最近同步显示与上游登录状态分支相邻，移植时应保留上游的退出登录清理、混合续读卡片及 UpdateLibraryCloudSummary，另核验退出与切换账号后旧时间不可见。CI 301 不包含这些工作区改动。
