using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private IReadOnlyList<BookEntry>? continueShelfProgressSnapshot;
    private BookEntry[] continueShelfEntries = [];
    private IReadOnlyDictionary<string, BookResumePosition>? continueShelfPositions;

    internal readonly record struct ContinueRailViewport(double Offset, string? BookId = null, double Left = 0);
    private ContinueRailViewport continueRailViewport;
    private bool continueRailRestoreQueued;
    private bool restoringContinueRail;
    private double pendingContinueWheelDistance;
    private bool continueWheelQueued;

    private sealed class LibraryResumeCard(BookEntry book) : INotifyPropertyChanged
    {
        private BookResumePosition? savedPosition;
        public BookEntry Book { get; private set; } = book;
        public bool IsSuggestion => Book.OpenedAt == null;
        public string? Location { get; private set; }
        public string Detail { get; private set; } = book.IsRereading || book.ReadingPercent.HasValue ? book.ReadingLabel : book.FormatLabel;
        public int? Percent { get; private set; } = book.ReadingPercent ?? (book.IsRereading ? 0 : (int?)null);

        public event PropertyChangedEventHandler? PropertyChanged;

        internal void UpdateBook(BookEntry entry)
        {
            if (Book == entry) return;
            Book = entry;
            PropertyChanged?.Invoke(this, new(nameof(Book)));
            PropertyChanged?.Invoke(this, new(nameof(IsSuggestion)));
        }

        internal void UpdatePosition(BookResumePosition position)
        {
            savedPosition = position;
            RefreshLanguage();
        }

        internal void RefreshLanguage()
        {
            var position = savedPosition.GetValueOrDefault();
            var location = LibraryResumeLocation(Book, position);
            var caption = Book.IsRereading ? InterfaceLanguage.Format("重读中 · {0}", location ?? Book.FormatLabel) : location;
            if (Location != caption)
            {
                Location = caption;
                PropertyChanged?.Invoke(this, new(nameof(Location)));
            }
            var percent = position.Percent ?? Book.ReadingPercent ?? (Book.IsRereading ? 0 : (int?)null);
            var detail = percent is int value ? $"{value}% · {location ?? Book.FormatLabel}" :
                location == null ? Book.FormatLabel : $"{location} · {Book.FormatLabel}";
            if (Book.IsRereading) detail = InterfaceLanguage.Format("重读中 · {0}", detail);
            if (savedPosition == null) detail = Book.IsRereading || Book.ReadingPercent.HasValue ? Book.ReadingLabel : Book.FormatLabel;
            if (Percent != percent)
            {
                Percent = percent;
                PropertyChanged?.Invoke(this, new(nameof(Percent)));
            }
            if (Detail == detail) return;
            Detail = detail;
            PropertyChanged?.Invoke(this, new(nameof(Detail)));
        }
    }

    private void OnHomeFeatureSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (!e.WidthChanged) return;
        var wide = e.NewSize.Width >= 640;
        LibraryFeatureGoalColumn.Width = new GridLength(wide ? 38 : 0, GridUnitType.Star);
        LibraryFeatureGoal.Visibility = wide ? Visibility.Visible : Visibility.Collapsed;
    }

    private static string? LibraryResumeLocation(BookEntry entry, BookResumePosition position)
    {
        if ((BookFormats.IsPageBook(entry.Format) || entry.Format == "epub") &&
            ReadSavedPdfViewport(position.Position) is { } viewport)
            return InterfaceLanguage.Format("第 {0} 页", viewport.Page + 1);
        if (entry.Format == "pdf" && int.TryParse(position.Position, NumberStyles.None, CultureInfo.InvariantCulture, out int page) && page > 0)
            return InterfaceLanguage.Format("第 {0} 页", page);
        return ParsePosition(position.Position)?.Chapter is int chapter && chapter >= 0
            ? InterfaceLanguage.Format("第 {0} 章", chapter + 1) : null;
    }

    private void OnLibraryContinueWheel(object sender, MouseWheelEventArgs e)
    {
        e.Handled = true;
        if (Keyboard.Modifiers == ModifierKeys.Shift && LibraryContinueScroll.ScrollableWidth > 0)
        {
            QueueContinueRailWheel(-e.Delta / 2.0);
            return;
        }

        LibraryContentScroll.RaiseEvent(new MouseWheelEventArgs(e.MouseDevice, e.Timestamp, e.Delta)
        {
            RoutedEvent = Mouse.MouseWheelEvent
        });
    }

    private bool HandleContinueRailHorizontalWheel(long state, Point screenPoint)
    {
        var delta = (short)(state >> 16);
        if (closing || delta == 0 || !LibrarySurface.IsVisible || !LibraryContinueScroll.IsVisible ||
            LibraryContinueScroll.ScrollableWidth <= .5 || (state & (MouseShiftFlag | MouseControlFlag)) != 0 ||
            Keyboard.Modifiers != ModifierKeys.None || Mouse.Captured != null) return false;
        if (LibrarySurface.InputHitTest(LibrarySurface.PointFromScreen(screenPoint)) is not Visual hit ||
            (!ReferenceEquals(hit, LibraryContinueScroll) && !LibraryContinueScroll.IsAncestorOf(hit))) return false;
        QueueContinueRailWheel(delta / 2.0);
        return true;
    }

    private void QueueContinueRailWheel(double distance)
    {
        pendingContinueWheelDistance += distance;
        if (continueWheelQueued) return;
        continueWheelQueued = true;
        _ = Dispatcher.InvokeAsync(() =>
        {
            var displacement = pendingContinueWheelDistance;
            pendingContinueWheelDistance = 0;
            continueWheelQueued = false;
            if (!closing && LibraryContinueScroll.IsVisible)
                ScrollContinueRailTo(LibraryContinueScroll.HorizontalOffset + displacement);
        }, DispatcherPriority.Input);
    }

    private void OnStepContinueRail(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { Tag: string direction } || !LibraryContinueScroll.IsVisible) return;
        var current = LibraryContinueScroll.HorizontalOffset;
        var starts = LibraryContinueList.Items.OfType<LibraryResumeCard>()
            .Select(card => FindContinueCardButton(card)).OfType<Button>()
            .Select(button => button.TranslatePoint(new Point(), LibraryContinueList).X);
        var target = direction == "1" ? starts.FirstOrDefault(x => x > current + .5, LibraryContinueScroll.ScrollableWidth) :
            starts.LastOrDefault(x => x < current - .5, 0);
        ScrollContinueRailTo(target);
    }

    private void ScrollContinueRailTo(double offset) => LibraryContinueScroll.ScrollToHorizontalOffset(
        Math.Clamp(offset, 0, LibraryContinueScroll.ScrollableWidth));

    private void FocusAdjacentContinueCard(LibraryResumeCard card, Key direction)
    {
        var items = LibraryContinueList.Items;
        var index = items.IndexOf(card);
        var next = index + (direction == Key.Right ? 1 : -1);
        if (index >= 0 && next >= 0 && next < items.Count && items[next] is LibraryResumeCard neighbor &&
            FindContinueCardButton(neighbor) is { } button && button.Focus()) button.BringIntoView();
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
            continueShelfEntries = shown;
            continueShelfPositions = positions;
            RefreshContinueShelfLabels();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException)
        {
            Trace.TraceWarning($"Unable to read the Continue shelf progress: {error.Message}");
        }
    }

    private void RefreshContinueLabels()
    {
        foreach (var card in LibraryContinueList.Items.OfType<LibraryResumeCard>()) card.RefreshLanguage();
        RefreshContinueShelfLabels();
    }

    private void RefreshContinueShelfLabels()
    {
        if (continueShelfPositions == null) return;
        foreach (var entry in continueShelfEntries)
        {
            var position = continueShelfPositions.GetValueOrDefault(entry.Id);
            var percent = position.Percent ?? entry.ReadingPercent;
            var label = entry.IsRereading ? InterfaceLanguage.Format("重读中 · {0}", $"{percent ?? 0}%") :
                percent is int value ? $"{value}%" : LibraryResumeLocation(entry, position) ?? entry.ReadingLabel;
            entry.Display.SetResumeLabel(label);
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
        if (!ReferenceEquals(e.OriginalSource, LibraryContinueScroll) || closing || !LibraryContinueScroll.IsVisible) return;
        var left = LibraryContinueScroll.HorizontalOffset;
        var moveFocusRight = ContinueRailPreviousButton.IsKeyboardFocused && left <= .5;
        var moveFocusLeft = ContinueRailNextButton.IsKeyboardFocused && LibraryContinueScroll.ScrollableWidth - left <= .5;
        ContinueRailPreviousButton.IsEnabled = left > .5;
        ContinueRailNextButton.IsEnabled = LibraryContinueScroll.ScrollableWidth - left > .5;
        if (moveFocusRight && ContinueRailNextButton.IsEnabled) ContinueRailNextButton.Focus();
        if (moveFocusLeft && ContinueRailPreviousButton.IsEnabled) ContinueRailPreviousButton.Focus();
        if (restoringContinueRail) return;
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
        else pendingContinueWheelDistance = 0;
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
