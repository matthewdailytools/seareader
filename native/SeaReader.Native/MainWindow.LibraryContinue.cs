using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private IReadOnlyList<BookEntry>? continueShelfProgressSnapshot;

    internal readonly record struct ContinueRailViewport(double Offset, string? BookId = null, double Left = 0);
    private ContinueRailViewport continueRailViewport;
    private bool continueRailRestoreQueued;
    private bool restoringContinueRail;

    private sealed class LibraryResumeCard(BookEntry book) : INotifyPropertyChanged
    {
        public BookEntry Book { get; private set; } = book;
        public string Detail { get; private set; } = book.FormatLabel;
        public int? Percent { get; private set; }

        public event PropertyChangedEventHandler? PropertyChanged;

        internal void UpdateBook(BookEntry entry)
        {
            if (Book == entry) return;
            Book = entry;
            PropertyChanged?.Invoke(this, new(nameof(Book)));
        }

        internal void UpdatePosition(BookResumePosition position)
        {
            var location = LibraryResumeLocation(Book, position) ?? Book.FormatLabel;
            var detail = position.Percent is int value ? $"{value}% · {location}" :
                location == Book.FormatLabel ? location : $"{location} · {Book.FormatLabel}";
            if (Percent != position.Percent)
            {
                Percent = position.Percent;
                PropertyChanged?.Invoke(this, new(nameof(Percent)));
            }
            if (Detail == detail) return;
            Detail = detail;
            PropertyChanged?.Invoke(this, new(nameof(Detail)));
        }
    }

    private static string? LibraryResumeLocation(BookEntry entry, BookResumePosition position)
    {
        if (entry.Format is "pdf" or "epub" && ReadSavedPdfViewport(position.Position) is { } viewport)
            return $"第 {viewport.Page + 1} 页";
        if (entry.Format == "pdf" && int.TryParse(position.Position, NumberStyles.None, CultureInfo.InvariantCulture, out int page) && page > 0)
            return $"第 {page} 页";
        return ParsePosition(position.Position)?.Chapter is int chapter && chapter >= 0 ? $"第 {chapter + 1} 章" : null;
    }

    private void OnLibraryContinueWheel(object sender, MouseWheelEventArgs e)
    {
        e.Handled = true;
        if (Keyboard.Modifiers == ModifierKeys.Shift && LibraryContinueScroll.ScrollableWidth > 0)
        {
            LibraryContinueScroll.ScrollToHorizontalOffset(LibraryContinueScroll.HorizontalOffset - e.Delta / 2.0);
            return;
        }

        LibraryContentScroll.RaiseEvent(new MouseWheelEventArgs(e.MouseDevice, e.Timestamp, e.Delta)
        {
            RoutedEvent = Mouse.MouseWheelEvent
        });
    }

    private void RequestContinueShelfProgress(BookEntry[] shown, bool replaced)
    {
        if (shown.Length == 0 || !replaced && ReferenceEquals(continueShelfProgressSnapshot, books)) return;
        continueShelfProgressSnapshot = books;
        _ = LoadContinueShelfProgressAsync(shown, books);
    }

    private async Task LoadContinueShelfProgressAsync(BookEntry[] shown, IReadOnlyList<BookEntry> snapshot)
    {
        try
        {
            var positions = await store.GetResumePositionsAsync(shown.Select(entry => entry.Id).ToArray());
            if (closing || !ReferenceEquals(books, snapshot)) return;
            foreach (var entry in shown)
            {
                var position = positions.GetValueOrDefault(entry.Id);
                var detail = position.Percent is int percent ? $"{percent}%" : LibraryResumeLocation(entry, position);
                entry.Display.SetResumeLabel(detail ?? "在读");
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException)
        {
            Trace.TraceWarning($"Unable to read the Continue shelf progress: {error.Message}");
        }
    }

    private LibraryResumeCard[] UpdateContinueCards(IEnumerable<BookEntry> recent)
    {
        var existing = LibraryContinueList.Items.OfType<LibraryResumeCard>().ToArray();
        var reuse = existing.ToDictionary(card => card.Book.Id, StringComparer.Ordinal);
        var entries = recent.ToArray();
        var cards = entries.Select(entry => reuse.GetValueOrDefault(entry.Id) ?? new LibraryResumeCard(entry)).ToArray();
        var changed = !existing.SequenceEqual(cards);
        var focus = Keyboard.FocusedElement as Button;
        var focusedCard = focus?.DataContext as LibraryResumeCard;
        var focusedIndex = focus != null && LibraryContinueList.IsAncestorOf(focus) ? Array.IndexOf(existing, focusedCard) : -1;
        if (changed && cards.Length == 0) continueRailViewport = default;
        else if (changed && focusedIndex < 0 && !continueRailRestoreQueued &&
            LibraryContinueScroll.IsVisible && LibraryContinueScroll.ScrollableWidth > .5)
            continueRailViewport = CaptureContinueRailViewport(existing, cards);

        for (int index = 0; index < cards.Length; index++) cards[index].UpdateBook(entries[index]);
        if (!changed) return cards;
        LibraryContinueList.ItemsSource = cards;
        if (focusedIndex < 0)
        {
            RestoreContinueRailViewport();
            return cards;
        }
        if (cards.Length == 0)
        {
            LibrarySearchToggle.Focus();
            return cards;
        }

        var retained = focusedCard != null && cards.Contains(focusedCard);
        var target = retained ? focusedCard! : cards[Math.Min(focusedIndex, cards.Length - 1)];
        var actionName = retained ? focus!.Name : "ContinueBookOpenButton";
        LibraryContinueList.UpdateLayout();
        FindContinueCardButton(target, actionName)?.Focus();
        return cards;
    }

    private ContinueRailViewport CaptureContinueRailViewport(LibraryResumeCard[] existing, LibraryResumeCard[] next)
    {
        var offset = LibraryContinueScroll.HorizontalOffset;
        if (offset <= .5) return default;
        if (LibraryContinueScroll.IsVisible &&
            Descendant<ScrollContentPresenter>(LibraryContinueScroll) is { ActualWidth: > 0 } viewport)
        {
            foreach (var card in existing)
            {
                if (!next.Contains(card) || FindContinueCardButton(card) is not { IsArrangeValid: true, ActualWidth: > 0 } button) continue;
                var left = button.TranslatePoint(new Point(), viewport).X;
                if (left < viewport.ActualWidth && left + button.ActualWidth > 0)
                    return new ContinueRailViewport(offset, card.Book.Id, left);
            }
        }
        return new ContinueRailViewport(offset);
    }

    private void OnContinueRailScrollChanged(object sender, ScrollChangedEventArgs e)
    {
        if (!ReferenceEquals(e.OriginalSource, LibraryContinueScroll) || restoringContinueRail || closing ||
            !LibraryContinueScroll.IsVisible) return;
        if (e.ViewportWidthChange != 0 || e.ExtentWidthChange != 0)
        {
            QueueContinueRailViewportRestore();
            return;
        }
        if (continueRailRestoreQueued || e.HorizontalChange == 0 || LibraryContinueScroll.ScrollableWidth <= .5) return;
        var cards = LibraryContinueList.Items.OfType<LibraryResumeCard>().ToArray();
        continueRailViewport = CaptureContinueRailViewport(cards, cards);
    }

    private void OnContinueRailVisibilityChanged(object sender, DependencyPropertyChangedEventArgs e)
    {
        if (e.NewValue is true) QueueContinueRailViewportRestore();
    }

    private void QueueContinueRailViewportRestore()
    {
        if (closing || continueRailRestoreQueued || continueRailViewport.Offset <= .5) return;
        continueRailRestoreQueued = true;
        _ = Dispatcher.InvokeAsync(() =>
        {
            try { if (!closing) RestoreContinueRailViewport(); }
            finally { continueRailRestoreQueued = false; }
        }, DispatcherPriority.Loaded);
    }

    private void RestoreContinueRailViewport()
    {
        if (!LibraryContinueScroll.IsVisible || restoringContinueRail ||
            continueRailViewport.Offset <= .5 && LibraryContinueScroll.HorizontalOffset <= .5) return;
        restoringContinueRail = true;
        try
        {
            LibraryContinueScroll.UpdateLayout();
            var width = LibraryContinueScroll.ScrollableWidth;
            if (width <= .5) return; // Keep the narrow position while the entire rail fits.
            var saved = continueRailViewport;
            var offset = saved.Offset;
            if (Descendant<ScrollContentPresenter>(LibraryContinueScroll) is { ActualWidth: > 0 } viewport)
            {
                var current = LibraryContinueScroll.HorizontalOffset;
                if (saved.BookId is { } id && LibraryContinueList.Items.OfType<LibraryResumeCard>()
                        .FirstOrDefault(item => item.Book.Id == id) is { } card &&
                    FindContinueCardButton(card) is { ActualWidth: > 0 } button)
                    offset = current + button.TranslatePoint(new Point(), viewport).X - saved.Left;
                if (Keyboard.FocusedElement is FrameworkElement { ActualWidth: > 0 } focused && viewport.IsAncestorOf(focused))
                {
                    var left = current + focused.TranslatePoint(new Point(), viewport).X;
                    var min = left - Math.Max(0, viewport.ActualWidth - focused.ActualWidth);
                    offset = Math.Clamp(offset, min, left);
                }
            }
            offset = Math.Clamp(offset, 0, width);
            if (Math.Abs(LibraryContinueScroll.HorizontalOffset - offset) <= .5) return;
            LibraryContinueScroll.ScrollToHorizontalOffset(offset);
            LibraryContinueScroll.UpdateLayout();
        }
        finally { restoringContinueRail = false; }
    }

    private Button? FindContinueCardButton(LibraryResumeCard card, string name = "ContinueBookOpenButton") =>
        LibraryContinueList.ItemContainerGenerator.ContainerFromItem(card) is ContentPresenter container
            ? container.ContentTemplate?.FindName(name, container) as Button : null;

    private async Task LoadLibraryResumeCardsAsync(LibraryResumeCard[] cards, IReadOnlyList<BookEntry> snapshot)
    {
        try
        {
            var positions = await store.GetResumePositionsAsync(cards.Select(card => card.Book.Id).ToArray());
            if (closing || !ReferenceEquals(books, snapshot)) return;
            foreach (var card in cards) card.UpdatePosition(positions.GetValueOrDefault(card.Book.Id));
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException)
        {
            Trace.TraceWarning($"Unable to read library resume positions: {error.Message}");
        }
    }

    private int? ReadTextResumePercent(ReaderLocation location)
    {
        if (text == null) return null;
        int offset = location.TextPosition is { SourceOffset: >= 0 } exact ? exact.SourceOffset : location.Offset;
        if (epub == null) return ResumePercent(offset, text.Text.Length);
        if (location.Chapter is not int index || index < 0 || index >= epub.Chapters.Count) return null;
        if (index == ActiveMixedChapter && ReadVerticalBookPagination() is { } bookPages &&
            ReadCurrentVerticalBookPage(bookPages) is int page)
            return ResumePercent(page, Math.Max(1, bookPages.Count - 1));

        double? verticalFraction = location.VerticalScroll is { IsValid: true } scroll ? scroll.Progress : null;
        if (index == chapter && verticalState is { IsContinuous: false } state && state.HasMeasuredPages)
            verticalFraction = (double)state.Page / Math.Max(1, state.PageCount - 1);
        if (verticalFraction is double singleChapter && epub.Chapters.Count == 1)
            return (int)(singleChapter * 100);

        if (chapterReadingStarts is not { Count: > 1 } starts || index >= starts.Count - 1) return null;
        long start = starts[index];
        if (verticalFraction is double fraction)
            return ResumePercent(start + (long)((starts[index + 1] - start) * fraction), starts[^1]);
        return ResumePercent(start + Math.Clamp((long)offset, 0, starts[index + 1] - start), starts[^1]);
    }

    private static int? ResumePercent(long offset, long total) =>
        total > 0 ? (int)(Math.Clamp(offset, 0, total) * 100.0 / total) : null;
}
