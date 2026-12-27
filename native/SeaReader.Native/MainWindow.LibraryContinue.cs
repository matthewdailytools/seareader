using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private IReadOnlyList<BookEntry>? continueShelfProgressSnapshot;
    private BookEntry[] continueShelfEntries = [];
    private IReadOnlyDictionary<string, BookResumePosition>? continueShelfPositions;

    private sealed class LibraryResumeCard(BookEntry book) : INotifyPropertyChanged
    {
        private BookResumePosition? savedPosition;
        public BookEntry Book { get; private set; } = book;
        public bool IsSuggestion => Book.OpenedAt == null;
        public bool IsCompact { get; private set; }
        public string Location { get; private set; } = ResumeCaption(book, null);
        public string Detail { get; private set; } = book.IsRereading || book.ReadingPercent.HasValue ? book.ReadingLabel : book.FormatLabel;
        public int? Percent { get; private set; } = book.ReadingPercent ?? (book.IsRereading ? 0 : (int?)null);

        public event PropertyChangedEventHandler? PropertyChanged;

        internal void SetCompact(bool value)
        {
            if (IsCompact == value) return;
            IsCompact = value;
            PropertyChanged?.Invoke(this, new(nameof(IsCompact)));
        }

        internal void UpdateBook(BookEntry entry)
        {
            if (Book == entry) return;
            Book = entry;
            PropertyChanged?.Invoke(this, new(nameof(Book)));
            PropertyChanged?.Invoke(this, new(nameof(IsSuggestion)));
            RefreshLanguage();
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
            var caption = ResumeCaption(Book, location);
            if (Location != caption)
            {
                Location = caption;
                PropertyChanged?.Invoke(this, new(nameof(Location)));
            }
            var percent = IsSuggestion ? null : position.Percent ?? Book.ReadingPercent ?? (Book.IsRereading ? 0 : (int?)null);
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

    private sealed record CloudResumeCard(string Id, FrameworkElement Content);

    private sealed class ResumeCardTemplateSelector(ItemsControl owner) : DataTemplateSelector
    {
        public override DataTemplate SelectTemplate(object item, DependencyObject container) =>
            (DataTemplate)owner.FindResource(item is CloudResumeCard ? "CloudResumeCardTemplate" : "LocalResumeCardTemplate");
    }

    private Button? FindResumeAction(object card)
    {
        if (card is LibraryResumeCard local) return FindContinueCardButton(local);
        return LibraryContinueList.ItemContainerGenerator.ContainerFromItem(card) is ContentPresenter container
            ? Descendant<Button>(container, button => button.IsEnabled && button.IsVisible) : null;
    }

    private void ApplyMixedResumeCards(IEnumerable<CloudResumeCard> remote)
    {
        var existing = LibraryContinueList.Items.Cast<object>().ToArray();
        var local = existing.OfType<LibraryResumeCard>().ToDictionary(card => card.Book.Id, StringComparer.Ordinal);
        var cloud = remote.ToDictionary(card => card.Id, StringComparer.Ordinal);
        var mixed = libraryCloudFeaturedOrder.Select(entry => entry.Remote
            ? (object?)cloud.GetValueOrDefault(entry.Id) : local.GetValueOrDefault(entry.Id))
            .Where(card => card is not null).Cast<object>().ToArray();
        if (mixed.Length == 0) mixed = local.Values.Cast<object>().ToArray();
        if (existing.SequenceEqual(mixed)) return;
        var focus = Keyboard.FocusedElement as Button;
        var focusedLocal = focus?.DataContext as LibraryResumeCard;
        string? focusedCloud = focus != null && LibraryContinueList.IsAncestorOf(focus)
            ? System.Windows.Automation.AutomationProperties.GetAutomationId(focus) : null;
        LibraryContinueList.ItemsSource = mixed;
        LibraryContinueList.UpdateLayout();
        if (focusedLocal != null && mixed.Contains(focusedLocal))
            FindContinueCardButton(focusedLocal, focus!.Name)?.Focus();
        else if (!string.IsNullOrEmpty(focusedCloud))
            Descendant<Button>(LibraryContinueList, item => System.Windows.Automation.AutomationProperties.GetAutomationId(item) == focusedCloud)?.Focus();
        UpdateHomeFeatureLayout(LibraryContinueSection.ActualWidth);
    }

    public static readonly DependencyProperty HomeFeatureColumnsProperty = DependencyProperty.RegisterAttached(
        "HomeFeatureColumns", typeof(int), typeof(MainWindow), new PropertyMetadata(1));

    public static int GetHomeFeatureColumns(DependencyObject target) => (int)target.GetValue(HomeFeatureColumnsProperty);

    public static void SetHomeFeatureColumns(DependencyObject target, int value) => target.SetValue(HomeFeatureColumnsProperty, value);

    private void OnHomeFeatureSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (e.WidthChanged) UpdateHomeFeatureLayout(e.NewSize.Width);
    }

    private void UpdateHomeFeatureLayout(double width)
    {
        int count = LibraryContinueList.Items.Count;
        double required = count == 1 ? 310 : count * 222 + Math.Max(0, count - 1) * 12;
        bool stacked = count > 1 && width < required;
        bool wide = count == 0 || width >= required + 16 + 220;
        int columns = stacked ? 1 : Math.Max(1, count);
        if (GetHomeFeatureColumns(LibraryContinueList) != columns)
            SetHomeFeatureColumns(LibraryContinueList, columns);

        var moveFocus = wide ? LibraryFeatureGoalCompact.IsKeyboardFocused : LibraryFeatureGoal.IsKeyboardFocused;
        LibraryFeatureGoalColumn.Width = new GridLength(count == 0 || !wide ? 0 :
            16 + Math.Min(360, Math.Max(220, Math.Min(width * .32, width - required - 16))));
        Grid.SetColumn(LibraryFeatureGoal, count == 0 ? 0 : 1);
        LibraryFeatureGoal.HorizontalAlignment = count == 0 ? HorizontalAlignment.Left : HorizontalAlignment.Stretch;
        LibraryFeatureGoal.Margin = new Thickness(count == 0 ? 0 : 16, 0, 0, 9);
        LibraryFeatureGoal.Visibility = wide ? Visibility.Visible : Visibility.Collapsed;
        LibraryFeatureGoalCompact.Visibility = wide ? Visibility.Collapsed : Visibility.Visible;
        if (moveFocus) (wide ? LibraryFeatureGoal : LibraryFeatureGoalCompact).Focus();
    }

    private static string ResumeCaption(BookEntry entry, string? location)
    {
        if (entry.OpenedAt == null) location = entry.Display.Author;
        if (entry.IsRereading) return string.IsNullOrWhiteSpace(location)
            ? InterfaceLanguage.Text("重读中") : InterfaceLanguage.Format("重读中 · {0}", location);
        return string.IsNullOrWhiteSpace(location) ? entry.FormatLabel : $"{entry.FormatLabel} · {location}";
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

    private void FocusAdjacentContinueCard(LibraryResumeCard card, Key direction)
    {
        var items = LibraryContinueList.Items;
        var index = items.IndexOf(card);
        var next = index + (direction is Key.Right or Key.Down ? 1 : -1);
        if (index >= 0 && next >= 0 && next < items.Count && FindResumeAction(items[next]) is { } button && button.Focus()) button.BringIntoView();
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
        LibraryContinueList.ItemTemplateSelector ??= new ResumeCardTemplateSelector(LibraryContinueList);
        var existing = LibraryContinueList.Items.OfType<LibraryResumeCard>().ToArray();
        var reuse = existing.ToDictionary(card => card.Book.Id, StringComparer.Ordinal);
        var entries = recent.ToArray();
        var cards = entries.Select(entry => reuse.GetValueOrDefault(entry.Id) ?? new LibraryResumeCard(entry)).ToArray();
        var changed = !existing.SequenceEqual(cards);
        var focus = Keyboard.FocusedElement as Button;
        var focusedCard = focus?.DataContext as LibraryResumeCard;
        var focusedIndex = focus != null && LibraryContinueList.IsAncestorOf(focus) ? Array.IndexOf(existing, focusedCard) : -1;
        for (int index = 0; index < cards.Length; index++)
        {
            cards[index].UpdateBook(entries[index]);
            cards[index].SetCompact(Math.Max(cards.Length, libraryCloudFeaturedOrder.Length) > 1);
        }
        if (!changed) return cards;
        LibraryContinueList.ItemsSource = cards;
        if (focusedIndex < 0) return cards;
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

    private Button? FindContinueCardButton(LibraryResumeCard card, string name = "ContinueBookOpenButton") =>
        LibraryContinueList.ItemContainerGenerator.ContainerFromItem(card) is ContentPresenter container
            ? Descendant<Button>(container, button => button.Name == name && ReferenceEquals(button.DataContext, card)) : null;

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
