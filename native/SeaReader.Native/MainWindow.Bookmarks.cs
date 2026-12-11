using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed class BookmarkLocation(BookmarkEntry entry, ReaderLocation? destination,
        ReaderLocation? matchDestination, bool sourcePositionPending) : INotifyPropertyChanged
    {
        public BookmarkEntry Entry { get; } = entry;
        public ReaderLocation? Destination { get; private set; } = destination;
        public ReaderLocation? MatchDestination { get; private set; } = matchDestination;
        public bool SourcePositionPending { get; private set; } = sourcePositionPending;
        public bool CanNavigate => Destination.HasValue;
        public string LocationLabel { get; private set; } = "";
        public string? Excerpt { get; private set; }
        public string? DisplayText => string.IsNullOrEmpty(Entry.Label) ? Excerpt : Entry.Label;
        public string AccessibleName { get; private set; } = "";

        public event PropertyChangedEventHandler? PropertyChanged;

        public void SetResolvedLocation(ReaderLocation? location)
        {
            SourcePositionPending = false;
            MatchDestination = location;
            if (!location.HasValue) return;
            var wasNavigable = CanNavigate;
            Destination = location;
            if (!wasNavigable) PropertyChanged?.Invoke(this, new(nameof(CanNavigate)));
        }

        public void Update(string label, string? excerpt)
        {
            if (LocationLabel != label)
            {
                LocationLabel = label;
                PropertyChanged?.Invoke(this, new(nameof(LocationLabel)));
            }
            if (Excerpt != excerpt)
            {
                Excerpt = excerpt;
                PropertyChanged?.Invoke(this, new(nameof(Excerpt)));
                PropertyChanged?.Invoke(this, new(nameof(DisplayText)));
            }
            var name = DisplayText is { Length: > 0 } description
                ? InterfaceLanguage.Format("{0}。{1}", label, description) : label;
            if (AccessibleName != name)
            {
                AccessibleName = name;
                PropertyChanged?.Invoke(this, new(nameof(AccessibleName)));
            }
        }
    }

    private CancellationTokenSource? bookmarkPreviews;
    private CancellationTokenSource? bookmarkTargetRequest;

    private async void OnGoToBookmark(object sender, RoutedEventArgs e) => await GoToSelectedBookmarkAsync();

    private async void OnBookmarkDoubleClick(object sender, MouseButtonEventArgs e) => await GoToSelectedBookmarkAsync();

    private async void OnBookmarkKey(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter || BookmarksList.SelectedItem is not BookmarkLocation) return;
        e.Handled = true;
        await GoToSelectedBookmarkAsync();
    }

    private async Task GoToSelectedBookmarkAsync()
    {
        if (closing || moving || turningPage || seekingPosition || switchingReaderFullScreen ||
            bookmarkTargetRequest != null || shownPanel != Panel.Bookmarks ||
            reading is not { IsCancellationRequested: false } session ||
            BookmarksList.SelectedItem is not BookmarkLocation { CanNavigate: true } selected ||
            ReadStoredDestination(selected.Entry.Position) is not { } target) return;

        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        bookmarkTargetRequest = request;
        SetBookmarkStatus("正在定位书签…");
        try
        {
            if (!await NavigateReaderLocationAsync(target.Location, target.Marks,
                showTransientAnnotation: AnnotationAt(selected.Entry.Position) is not { } annotation ||
                    !ReaderHighlightPalette.IsVisibleAnnotation(annotation),
                storedPosition: selected.Entry.Position, preservePanelsUntilLocated: true,
                canCommit: CanCommit, navigationToken: request.Token) && CanCommit())
                SetBookmarkStatus("暂时无法读取所选书签的位置。");
        }
        finally
        {
            if (ReferenceEquals(bookmarkTargetRequest, request)) bookmarkTargetRequest = null;
        }

        bool CanCommit() => !closing && !request.IsCancellationRequested && shownPanel == Panel.Bookmarks &&
            ReferenceEquals(reading, session) && ReferenceEquals(bookmarkTargetRequest, request) &&
            ReferenceEquals(BookmarksList.SelectedItem, selected);
    }

    private void OnBookmarkSelectionChanged(object sender, SelectionChangedEventArgs e) => CancelBookmarkTarget();

    private void CancelBookmarkTarget()
    {
        var request = bookmarkTargetRequest;
        bookmarkTargetRequest = null;
        request?.Cancel();
        SetBookmarkStatus("");
    }

    private void EndBookmarksSession()
    {
        CancelBookmarkTarget();
        CancelBookmarkPreviews();
    }

    private void SetBookmarkStatus(string message)
    {
        if (BookmarkStatus.Text == message) return;
        InterfaceLanguage.SetText(BookmarkStatus, message);
        BookmarkStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (message.Length != 0 && BookmarkStatus.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(BookmarkStatus)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private BookmarkPageSelection CaptureBookmarkPage(string position)
    {
        if (continuous || text == null || HasVerticalEpub) return new BookmarkPageSelection(position, null, null, null, null);

        var location = CaptureNavigationLocation();
        // A partial index only contributes pages once both leaves and the next boundary are known.
        var pages = HasSpread ? spreadPagination : doublePage ? null : textPagination;
        int? page = pages != null ? CurrentTextPage(pages) : null;
        var activeChapter = epub == null ? (int?)null : HasSpread && facingSelected ? facingPage?.Chapter : chapter;
        var document = HasSpread && facingSelected ? facingPage?.Document : text;
        return new BookmarkPageSelection(position, epub, pages, page, location)
        {
            SourceLength = activeChapter == location.Chapter ? document?.Text.Length : null
        };
    }

    private string NewBookmarkPosition(BookmarkPageSelection selection)
    {
        if (selection.Location is not { } location) return selection.Position;
        if (selection.Pages is { } pages && selection.Page is int page)
        {
            var start = pages.GetPage(page, out var index);
            return SerializeTextPosition(Math.Max(0, start.Offset), start.Fraction, textPosition: start, locationChapter: index,
                context: start.Illustration == null ? CaptureEpubContext(start.Offset, index) : null);
        }
        return location.TextPosition is { } position ? SerializeTextPosition(location.Offset, location.Fraction,
            textPosition: position, locationChapter: location.Chapter,
            context: position.Illustration == null ? CaptureEpubContext(location.Offset, location.Chapter) : null) : selection.Position;
    }

    private bool HasBookmarkOnActivePage()
    {
        if (readerBookmarksBookId != book?.Id || readerBookmarkPositions.Count == 0) return false;
        var position = ReadPosition();
        if (readerBookmarkPositions.Contains(position)) return true;
        if (continuous || text == null || HasVerticalEpub || BookmarksList.ItemsSource is not BookmarkLocation[] items) return false;

        var selection = CaptureBookmarkPage(position);
        var marked = items.Any(item => BookmarkMatchesSelection(item.MatchDestination, selection));
        if (!marked && bookmarkPreviews == null && epub is EpubDocument source && reading is { } session &&
            selection.Location?.Chapter is int index)
        {
            var pending = items.Where(item => item.SourcePositionPending && item.Destination?.Chapter == index).ToArray();
            if (pending.Length > 0) _ = LoadBookmarkPreviewsAsync(source, pending, session.Token, includeExcerpts: false);
        }
        return marked;
    }

    private async Task ReloadBookmarksAsync()
    {
        if (book is not { } open || closing) return;
        var version = ++readerBookmarksVersion;
        try
        {
            var saved = await store.ListBookmarksAsync(open.Id);
            if (closing || !ReferenceEquals(book, open) || version != readerBookmarksVersion) return;
            readerBookmarksBookId = open.Id;
            readerBookmarkPositions = saved.Select(entry => entry.Position).ToHashSet(StringComparer.Ordinal);
            var hadFocus = shownPanel == Panel.Bookmarks && BookmarksList.IsKeyboardFocusWithin;
            var selected = (BookmarksList.SelectedItem as BookmarkLocation)?.Entry.Id;
            var items = saved.Select(CreateBookmarkLocation).ToArray();
            BookmarksList.ItemsSource = items;
            if (hadFocus)
            {
                BookmarksList.SelectedItem = items.FirstOrDefault(item => item.Entry.Id == selected) ?? items.FirstOrDefault();
                BookmarksList.Focus();
            }
            CancelBookmarkPreviews();
            if (shownPanel == Panel.Bookmarks && epub is { } source && reading is { } session && items.Length > 0)
                _ = LoadBookmarkPreviewsAsync(source, items, session.Token);
            UpdateBookmarkButton();
        }
        catch (Exception error) { if (!closing && ReferenceEquals(book, open)) ShowStatusError(error, "无法读取书签。"); }
    }

    private BookmarkLocation CreateBookmarkLocation(BookmarkEntry entry)
    {
        var destination = ReadStoredDestination(entry.Position)?.Location;
        var pending = epub is EpubDocument && NeedsEpubSourceResolution(entry.Position);
        var match = !pending && text != null ? ReadStoredTextDestination(entry.Position, epub, requireValidChapter: true) : null;
        var item = new BookmarkLocation(entry, destination, match, pending);
        item.Update(BookmarkPageLabel(item), epub == null && pdf == null && text != null ? BookmarkExcerpt(item, text.Text) : null);
        return item;
    }

    private string BookmarkSectionLabel(ReaderLocation? destination) => destination switch
    {
        null => InterfaceLanguage.Text("位置不可用"),
        { } location when pdf != null => InterfaceLanguage.Format("第 {0} 页", location.Offset + 1),
        { Chapter: int index } when epub != null => CompactProgressPreview(epub.Chapters[index].DisplayTitle) ??
            InterfaceLanguage.Format("第 {0} 章", index + 1),
        { Offset: int offset } => InterfaceLanguage.Format("字符位置 {0}", offset)
    };

    private string BookmarkPageLabel(BookmarkLocation item)
    {
        if (textPagination is not { } pages || item.Destination is not { TextPosition: { } position } location)
            return BookmarkSectionLabel(item.Destination);
        var section = BookmarkSectionLabel(location);
        var number = pages.FindPage(location.Chapter ?? 0, position);
        if (HasMixedEpubPagination && location.Chapter is int spine)
        {
            if (ReadVerticalBookPagination() is { } index && !index.IsVerticalChapter(spine) &&
                index.TryGetBookPage(spine, number - pages.FirstPageOfChapter(spine), out var absolute))
                return InterfaceLanguage.Format("第 {0} 页 · {1}", absolute + 1, section);
            return section;
        }
        return location.Chapter.HasValue ? InterfaceLanguage.Format("第 {0} 页 · {1}", number + 1, section) :
            InterfaceLanguage.Format("第 {0} 页", number + 1);
    }

    private string? BookmarkExcerpt(BookmarkLocation item, string source)
    {
        if (item.Destination is not { TextPosition: { } position } location) return null;
        if (position.Illustration.HasValue) return InterfaceLanguage.Text("插图");
        var offset = position.SourceOffset >= 0 ? position.SourceOffset : Math.Max(0, position.Offset);
        if (position.SourceOffset < 0 && position.Fraction > 0 && textPagination is { } pages)
        {
            // Older positions store a fraction of a display row. Use the indexed line when it is in that same row.
            var start = pages.GetPage(pages.FindPage(location.Chapter ?? 0, position), out _);
            if (start.Offset == position.Offset && start.SourceOffset >= 0) offset = start.SourceOffset;
        }
        if (offset >= source.Length) return null;
        if (offset > 0 && char.IsLowSurrogate(source[offset]) && char.IsHighSurrogate(source[offset - 1])) offset--;
        return CompactProgressPreview(source.AsSpan(offset));
    }

    private void RefreshBookmarkPageLabels()
    {
        if (shownPanel != Panel.Bookmarks || BookmarksList.ItemsSource is not BookmarkLocation[] items) return;
        foreach (var item in items)
            item.Update(BookmarkPageLabel(item), item.Destination?.TextPosition?.Illustration != null
                ? InterfaceLanguage.Text("插图")
                : epub == null && pdf == null && text != null ? BookmarkExcerpt(item, text.Text) : item.Excerpt);
    }

    private async Task LoadBookmarkPreviewsAsync(IChapterBook source, BookmarkLocation[] items, CancellationToken readingToken,
        bool includeExcerpts = true)
    {
        var load = bookmarkPreviews = CancellationTokenSource.CreateLinkedTokenSource(readingToken);
        var token = load.Token;
        var current = chapter;
        var currentText = text;
        var facing = facingPage?.Chapter;
        var facingText = facingPage?.Document;
        try
        {
            await Task.Yield();
            foreach (var group in items.GroupBy(item => item.Destination?.Chapter))
            {
                token.ThrowIfCancellationRequested();
                if (group.Key is not int index) continue;
                try
                {
                    var content = includeExcerpts ? (index == current ? currentText?.Text : index == facing ? facingText?.Text : null) ??
                        await source.ReadChapterAsync(index, token) : null;
                    foreach (var item in group)
                    {
                        token.ThrowIfCancellationRequested();
                        if (item.SourcePositionPending)
                        {
                            var location = await ResolveBookmarkDestinationAsync(item.Entry.Position, source, token);
                            token.ThrowIfCancellationRequested();
                            item.SetResolvedLocation(location);
                        }
                        item.Update(BookmarkPageLabel(item), content != null ? BookmarkExcerpt(item, content) : item.Excerpt);
                    }
                }
                catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
                {
                    System.Diagnostics.Trace.TraceWarning($"Unable to preview bookmarks in section {index + 1}: {error.Message}");
                }
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        finally
        {
            if (ReferenceEquals(bookmarkPreviews, load))
            {
                bookmarkPreviews = null;
                load.Dispose();
                if (!token.IsCancellationRequested) UpdateBookmarkButton();
            }
        }
    }

    private void CancelBookmarkPreviews()
    {
        if (bookmarkPreviews is not { } current) return;
        bookmarkPreviews = null;
        current.Cancel();
        current.Dispose();
    }
}
