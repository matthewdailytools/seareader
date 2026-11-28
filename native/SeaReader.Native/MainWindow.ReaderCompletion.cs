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

    private void ObserveReaderEndScroll(ScrollViewer viewport, int direction)
    {
        if (!continuous) return;
        if (direction < 0) readingScrollRevision++;
        if (direction <= 0 || closing || moving || turningPage || seekingPosition || book is not { } opened ||
            !CanScroll(viewport, 1) || !(pdf != null ? IsLastRenderedPhysicalPage : IsLastTextWindow)) return;

        var revision = ++readingScrollRevision;
        var offset = viewport.VerticalOffset;
        // The native wheel command and the reader's explicit scroll both apply their offsets during layout.
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (revision != readingScrollRevision || !ReferenceEquals(book, opened) ||
                !continuous || moving || turningPage || seekingPosition || viewport.VerticalOffset <= offset + .01) return;
            FinishBookAfterForwardReading();
        }, DispatcherPriority.ContextIdle);
    }

    private void FinishBookAfterForwardReading()
    {
        if (!closing && book is { } opened && HasReachedReaderEnd()) QueueReaderReadingState(opened, null);
    }

    private async Task RefreshReaderFinishActionAsync()
    {
        ReaderFinishMenuItem.IsEnabled = false;
        if (book is not { } opened || closing) return;
        try
        {
            await readingStateWrite;
            var state = await store.GetReadingStateAsync(opened.Id);
            if (!closing && ReferenceEquals(book, opened) && ReaderToolsButton.ContextMenu.IsOpen)
                UpdateReaderFinishAction(state);
        }
        catch (Exception error) { if (!closing && ReferenceEquals(book, opened)) ShowStatus(error.Message); }
    }

    private void UpdateReaderFinishAction(LibraryReadingState state)
    {
        var finished = state == LibraryReadingState.Finished;
        ReaderFinishMenuItem.Header = finished ? "标为仍在阅读" : "标记已读完";
        ReaderFinishMenuItem.Tag = finished ? LibraryReadingState.None : LibraryReadingState.Finished;
        ReaderFinishMenuItem.IsEnabled = true;
    }

    private void OnReaderFinishAction(object sender, RoutedEventArgs e)
    {
        if (book is not { } opened || closing || !ReaderFinishMenuItem.IsEnabled ||
            ReaderFinishMenuItem.Tag is not LibraryReadingState state) return;
        ReaderFinishMenuItem.IsEnabled = false;
        QueueReaderReadingState(opened, state);
    }

    private void QueueReaderReadingState(BookEntry opened, LibraryReadingState? state)
    {
        SaveCurrentPosition();
        var position = FlushPositionAsync();
        readingStateWrite = WriteReaderReadingStateAsync(readingStateWrite, position, opened, state);
    }

    private async Task WriteReaderReadingStateAsync(Task previous, Task position, BookEntry opened, LibraryReadingState? state)
    {
        try
        {
            await previous;
            await position;
            if (state.HasValue) await store.SetReadingStateAsync(opened.Id, state.Value);
            else if (!await store.TryMarkBookFinishedAsync(opened.Id)) return;

            readingWindows?.NotifyReaderPositionSaved();
            if (closing || !ReferenceEquals(book, opened)) return;
            UpdateReaderFinishAction(state ?? LibraryReadingState.Finished);
            _ = AnnounceReaderActionAsync(opened, state == LibraryReadingState.None ? "已标为仍在阅读" : "已加入「已读完」");
        }
        catch (Exception error) { if (!closing && ReferenceEquals(book, opened)) ShowStatus(error.Message); }
    }
}
