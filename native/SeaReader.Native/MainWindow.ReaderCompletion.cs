using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private Task readingStateWrite = Task.CompletedTask;
    private int readingScrollRevision;

    private bool IsLastRenderedPhysicalPage => pdf is { PageCount: > 0 } document && CurrentPdfImage != null &&
        (HasContinuousPdf ? continuousPdfLeaves.GetValueOrDefault(document.PageCount - 1)?.Image.Source != null :
            Math.Max(pdfPrimaryPage, pdfFacingPage) == document.PageCount - 1);

    private bool IsLastTextWindow => HasContinuousReflow ?
        !HasMoreContinuousReflow(1) && !AdjacentReflowChapter(1).HasValue :
        text is { } document && ReferenceEquals(windowDocument, document) &&
        visibleRows.Count > 0 && windowEnd == document.Lines.Count &&
        (epub == null || chapter == epub.Chapters.Count - 1);

    private bool HasReachedReaderEnd()
    {
        if (pdf != null) return IsLastRenderedPhysicalPage && (!continuous || !CanScroll(PdfSurface, 1));
        if (HasVerticalEpub) return !CanTurnVerticalEpub(1);
        if (text == null) return false;
        if (UsesIndexedPageTurns)
        {
            if (HasSpread && textPagination is { } spread)
                return (displayedTextSpread.Second ?? displayedTextSpread.First) == spread.Count - 1;
            if (doublePage && !paginationFailed) return false;
            if (textPagination is { } pages) return CurrentTextPage(pages) == pages.Count - 1;
        }
        return IsLastTextWindow && textScroll is { ViewportHeight: > 0 } viewport && !CanStepTextViewport(viewport, 1);
    }

    private void ObserveReaderScroll(ScrollViewer viewport, int direction)
    {
        if (direction < 0 && continuous) readingScrollRevision++;
        if (direction == 0 || closing || moving || turningPage || seekingPosition ||
            book is not { } opened || !CanScroll(viewport, direction)) return;

        var canFinish = continuous && direction > 0 && (pdf != null ? IsLastRenderedPhysicalPage : IsLastTextWindow);
        var revision = canFinish ? ++readingScrollRevision : readingScrollRevision;
        var wasContinuous = continuous;
        var offset = viewport.VerticalOffset;
        // The native wheel command and the reader's explicit scroll both apply their offsets during layout.
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (revision != readingScrollRevision || !ReferenceEquals(book, opened) || continuous != wasContinuous ||
                moving || turningPage || seekingPosition || (viewport.VerticalOffset - offset) * direction <= .01) return;
            RecordCommittedReadingActivity();
            if (canFinish) FinishBookAfterForwardReading();
        }, DispatcherPriority.ContextIdle);
    }

    private void FinishBookAfterForwardReading()
    {
        if (!closing && book is { } opened && HasReachedReaderEnd()) QueueReaderFinish(opened);
    }

    private async Task RefreshReaderFinishActionAsync()
    {
        ReaderFinishMenuItem.IsEnabled = false;
        if (book is not { } opened || closing) return;
        try
        {
            await readingStateWrite;
            var entry = await store.GetBookEntryAsync(opened.Id);
            if (entry != null && !closing && ReferenceEquals(book, opened) && ReaderToolsButton.ContextMenu.IsOpen)
                UpdateReaderFinishAction(entry);
        }
        catch (Exception error) { if (!closing && ReferenceEquals(book, opened)) ShowStatusError(error, "无法读取本书的阅读状态。"); }
    }

    private void UpdateReaderFinishAction(BookEntry entry)
    {
        var startReread = entry.ReadingState == LibraryReadingState.Finished && !entry.IsRereading;
        ReaderFinishMenuItem.Header = startReread ? InterfaceLanguage.Text("开始重读") : entry.IsRereading ? InterfaceLanguage.Text("完成本轮重读") : InterfaceLanguage.Text("标记已读完");
        ReaderFinishMenuItem.Tag = startReread;
        ReaderFinishMenuItem.IsEnabled = !startReread || readingWindows != null;
    }

    private async void OnReaderFinishAction(object sender, RoutedEventArgs e)
    {
        if (book is not { } opened || closing || !ReaderFinishMenuItem.IsEnabled ||
            ReaderFinishMenuItem.Tag is not bool startReread) return;
        ReaderFinishMenuItem.IsEnabled = false;
        if (startReread)
        {
            if (readingWindows is { } manager) await manager.StartReaderRereadAsync(opened);
            return;
        }
        QueueReaderFinish(opened);
    }

    private void QueueReaderFinish(BookEntry opened)
    {
        SaveCurrentPosition();
        var position = FlushPositionAsync();
        readingStateWrite = WriteReaderFinishAsync(readingStateWrite, position, opened);
    }

    private async Task WriteReaderFinishAsync(Task previous, Task position, BookEntry opened)
    {
        try
        {
            await previous;
            await position;
            if (!await store.TryMarkBookFinishedAsync(opened.Id)) return;

            readingWindows?.NotifyReaderPositionSaved();
            if (closing || !ReferenceEquals(book, opened)) return;
            var entry = await store.GetBookEntryAsync(opened.Id);
            if (entry == null || closing || !ReferenceEquals(book, opened)) return;
            UpdateReaderFinishAction(entry);
            _ = AnnounceReaderActionAsync(opened, opened.IsRereading ? "已完成本轮重读" : "已加入「已读完」");
        }
        catch (Exception error) { if (!closing && ReferenceEquals(book, opened)) ShowStatusError(error, "无法保存本书的阅读状态。"); }
    }
}
