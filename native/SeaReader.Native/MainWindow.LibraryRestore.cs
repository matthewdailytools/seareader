using Microsoft.Win32;
using System.Diagnostics;
using System.Windows;

namespace SeaReader.Native;

public partial class MainWindow
{
    private CancellationTokenSource? libraryDataRestore;
    private Task libraryDataRestoreTask = Task.CompletedTask;

    private async void OnRestoreLibraryReadingData(object sender, RoutedEventArgs e)
    {
        if (!CanStartLibraryDataOperation) return;
        CloseLibraryNavigation(restoreFocus: true);
        libraryDataRestoreTask = RestoreLibraryReadingDataAsync();
        await libraryDataRestoreTask;
    }

    private async Task RestoreLibraryReadingDataAsync()
    {
        using var operation = new CancellationTokenSource();
        libraryDataRestore = operation;
        SetLibraryDataActionsEnabled(false);
        bool committed = false;
        try
        {
            var picker = new OpenFileDialog
            {
                Title = InterfaceLanguage.Text("选择阅读数据"),
                Filter = InterfaceLanguage.Text("JSON 文件 (*.json)") + "|*.json",
                CheckFileExists = true
            };
            if (picker.ShowDialog(this) != true) return;
            var token = operation.Token;
            token.ThrowIfCancellationRequested();

            SetLibraryStatus("正在检查阅读数据…");
            var data = await LibraryReadingDataImport.ReadJsonAsync(picker.FileName, token);
            var preview = await store.PreviewReadingDataRestoreAsync(data, token);
            token.ThrowIfCancellationRequested();
            var summary = InterfaceLanguage.Format("可匹配 {0} 本书。", preview.MatchedBooks) +
                FormatMissingBooks(preview.MissingBooks);
            var answer = MessageBox.Show(this,
                summary + "\n\n" + InterfaceLanguage.Text("恢复会补入缺少的阅读记录、收藏和偏好，保留当前已有记录。"),
                InterfaceLanguage.Text("恢复阅读数据"), MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel);
            if (answer != MessageBoxResult.OK)
            {
                SetLibraryStatus("");
                return;
            }

            SetLibraryStatus("正在恢复阅读数据…");
            await FlushLibraryReadingDataAsync(token);
            var result = await store.RestoreReadingDataAsync(data, token);
            committed = true;
            if (closing) return;
            libraryViewPreferences = null;
            readerAppearanceLoad = null;
            await ReloadLibraryAsync();
            var goals = await store.LoadReadingGoalsSettingsAsync();
            ApplySharedReadingGoalsSettings(goals);
            if (readingWindows is { } manager)
            {
                manager.ApplySharedReadingGoalsSettings(this, goals);
                await manager.RefreshReadersAfterDataRestoreAsync();
            }
            if (!closing)
            {
                if (result.MissingBooks == 0)
                    SetLibraryStatus("已恢复阅读数据。匹配 {0} 本书，补入 {1} 条记录。", result.MatchedBooks, result.AddedRecords);
                else
                    SetLibraryStatus("已恢复阅读数据。匹配 {0} 本书，补入 {1} 条记录。\n有 {2} 本书需先导入原书。导入后可再次恢复。",
                        result.MatchedBooks, result.AddedRecords, result.MissingBooks);
            }
        }
        catch (OperationCanceledException) when (operation.IsCancellationRequested) { }
        catch (Exception error)
        {
            Trace.TraceWarning($"Could not complete reading data restore: {error}");
            if (!closing) SetLibraryStatus(committed ? "阅读数据已恢复，刷新书库时出错。" : "无法恢复阅读数据。");
        }
        finally
        {
            libraryDataRestore = null;
            if (!closing) SetLibraryDataActionsEnabled(true);
        }
    }

    private static string FormatMissingBooks(int count) => count == 0 ? "" :
        "\n" + InterfaceLanguage.Format("有 {0} 本书需先导入原书。导入后可再次恢复。", count);

    internal Task RefreshReadingDataAfterRestoreAsync() => Task.WhenAll(ReloadBookmarksAsync(), ReloadNotesAsync());
}
