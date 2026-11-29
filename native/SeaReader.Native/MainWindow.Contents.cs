using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private IChapterBook? contentsBook;
    private TextDocument? contentsNovel;
    private (TextDocument Document, CancellationTokenSource Lifetime, Task<NovelContentsEntry[]> Scan)? novelContentsIndex;
    private ContentsEntry[] contentsEntries = [];
    private ContentsEntry? currentContentsEntry;
    private (ContentsEntry Entry, ReaderLocation Location)? chosenContentsEntry;
    private CancellationTokenSource? contentsSession;
    private CancellationTokenSource? contentsTargetRequest;
    private readonly Dictionary<int, Task<IReadOnlyDictionary<string, EpubAnchor>>> contentsAnchors = [];
    private bool contentsRefreshQueued;
    private bool contentsPinned;
    private bool IsContentsOpen => contentsPinned || shownPanel == Panel.Contents;
    private double ContentsDockInset => ReaderStage.Margin.Left;
    private bool HasTextNovelContents => text != null && epub == null && pdf == null;
    private bool CanShowBookContents => epub != null || HasTextNovelContents;

    private void PlaceContentsPanel()
    {
        const double inset = 12;
        if (contentsPinned)
        {
            var sidebarWidth = Math.Clamp(Math.Round(ReaderSurface.ActualWidth * .27), 148, 272);
            var sidebarTop = Math.Max(45, ReaderHeaderBottom() + 7);
            var margin = new Thickness(inset, sidebarTop, 0, inset);
            if (ContentsPanel.Width != sidebarWidth) ContentsPanel.Width = sidebarWidth;
            if (ContentsPanel.Margin != margin) ContentsPanel.Margin = margin;
            SetContentsDockInset(sidebarWidth + inset * 2);
            return;
        }
        var width = Math.Min(310, Math.Max(0, ReaderSurface.ActualWidth - inset * 2));
        var anchor = ContentsButton.TranslatePoint(new Point(ContentsButton.ActualWidth / 2, ContentsButton.ActualHeight), ReaderSurface);
        var top = anchor.Y + 7;
        var left = Math.Clamp(anchor.X - width / 2, inset, Math.Max(inset, ReaderSurface.ActualWidth - width - inset));
        ContentsPanel.Width = width;
        ContentsPanel.MaxHeight = Math.Clamp(ReaderSurface.ActualHeight - top - 58, 0, 440);
        ContentsPanel.Margin = new Thickness(left, top, 0, 0);
    }

    private void SetContentsDockInset(double inset)
    {
        if (ContentsDockInset == inset) return;
        // The lane resize keeps the reading anchor when an already docked sidebar changes width.
        var changingDock = ContentsDockInset == 0 || inset == 0;
        if (changingDock && !closing && !moving && !turningPage && !seekingPosition && text != null && !continuous && !HasVerticalEpub &&
            ReferenceEquals(text, windowDocument) && ReaderSurface.IsVisible)
        {
            if (HasSpread) RememberSpreadPosition();
            else pageResizeLocation ??= CaptureLayoutLocation();
        }
        ReaderStage.Margin = new Thickness(inset, 0, 0, 0);
        var toolbar = ReaderToolbar.Margin;
        ReaderToolbar.Margin = new Thickness(inset + 12, toolbar.Top, toolbar.Right, toolbar.Bottom);
        if (Grid.GetRow(CompactReaderControls) == 1)
        {
            var compact = CompactReaderControls.Margin;
            CompactReaderControls.Margin = new Thickness(inset, compact.Top, compact.Right, compact.Bottom);
        }
    }

    private void SetContentsPinned(bool pinned)
    {
        contentsPinned = pinned;
        ContentsPanel.VerticalAlignment = pinned ? VerticalAlignment.Stretch : VerticalAlignment.Top;
        System.Windows.Controls.Panel.SetZIndex(ContentsPanel, pinned ? 1 : 4);
        ContentsPinButton.Content = pinned ? "取消固定" : "固定";
        var name = pinned ? "取消固定目录" : "将目录固定到左侧";
        ContentsPinButton.ToolTip = name;
        AutomationProperties.SetName(ContentsPinButton, name);
        if (pinned)
        {
            ContentsPanel.MaxHeight = double.PositiveInfinity;
            PlaceContentsPanel();
        }
        else
        {
            pinnedContentsKeyboardTarget = null;
            SetContentsDockInset(0);
        }
    }

    private void OnToggleContentsPin(object sender, RoutedEventArgs e)
    {
        if (!IsContentsOpen || !CanShowBookContents || closing) return;
        if (contentsPinned)
        {
            CloseReaderPanel(focus: false, cancelSearch: true);
            SetContentsPinned(false);
            shownPanel = Panel.Contents;
            readerPanelReturnFocus = ContentsButton;
            if (readerControls != ReaderControls.All) SetReaderControls(ReaderControls.Header);
            ReaderHeader.UpdateLayout();
            PlaceContentsPanel();
        }
        else
        {
            shownPanel = null;
            readerPanelReturnFocus = null;
            readerPanelKeyboardTarget = null;
            SetContentsPinned(true);
            if (readerControls != ReaderControls.All) SetReaderControls(ReaderControls.Hidden);
        }
        ContentsList.Focus();
    }

    private void OnCloseContents(object sender, RoutedEventArgs e)
    {
        if (contentsPinned) ClosePinnedContents(focus: true);
        else ClosePanel();
    }

    private void ClosePinnedContents(bool focus)
    {
        if (!contentsPinned) return;
        var focused = ContentsPanel.IsKeyboardFocusWithin;
        EndContentsSession();
        ContentsPanel.Visibility = Visibility.Collapsed;
        SetContentsPinned(false);
        if (shownPanel is Panel.Search or Panel.PdfPages) UpdatePanelPlacement();
        if (focus && focused) FocusReadingSurface();
    }

    private void DisplayContents()
    {
        if (!CanShowBookContents || reading is not { } session) return;
        EndContentsSession();
        var panelSession = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        contentsSession = panelSession;
        if (HasTextNovelContents && text is { } novel)
        {
            ContentsHeading.Text = "自动目录";
            ContentsList.Focus();
            if (ReferenceEquals(contentsNovel, novel)) ShowNovelContents();
            else
            {
                SetContentsStatus("正在识别章节…");
                _ = DisplayNovelContentsAsync(novel, session.Token, panelSession);
            }
            return;
        }
        if (epub is not { } source) return;
        ContentsHeading.Text = "目录";
        if (!ReferenceEquals(contentsBook, source))
        {
            contentsBook = source;
            contentsEntries = source is EpubDocument { Navigation.Count: > 0 } document
                ? document.Navigation.Select(entry => new ContentsEntry(entry.Title, entry.Chapter, entry.Fragment, entry.Depth)).ToArray()
                : source.Chapters.Select((entry, index) => new ContentsEntry(
                    string.IsNullOrWhiteSpace(entry.Title) ? $"第 {index + 1} 章" : entry.Title, index, null, 0)).ToArray();
            ContentsList.ItemsSource = contentsEntries;
        }
        SetContentsStatus("");
        UpdateCurrentContentsEntry(FindCurrentContentsEntry(CaptureContentsLocation(), null), initialize: true);
        ContentsList.Focus();
        QueueContentsRefresh();
    }

    private async Task DisplayNovelContentsAsync(TextDocument novel, CancellationToken readingToken,
        CancellationTokenSource panelSession)
    {
        var token = panelSession.Token;
        try
        {
            var entries = await ReadNovelContentsIndex(novel, readingToken).WaitAsync(token);
            if (token.IsCancellationRequested || !ReferenceEquals(contentsSession, panelSession) || !ReferenceEquals(text, novel)) return;
            contentsNovel = novel;
            contentsEntries = entries.Select(entry => new ContentsEntry(entry.Title, null, null, entry.Depth, entry.Offset)).ToArray();
            ContentsList.ItemsSource = contentsEntries;
            ShowNovelContents();
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
    }

    private void ShowNovelContents()
    {
        SetContentsStatus(contentsEntries.Length == 0 ? "未识别到章节标题。可用搜索或页码定位。" : "");
        UpdateCurrentContentsEntry(FindCurrentContentsEntry(CaptureContentsLocation(), null), initialize: true);
    }

    private Task<NovelContentsEntry[]> ReadNovelContentsIndex(TextDocument novel, CancellationToken readingToken)
    {
        if (novelContentsIndex is { } index && ReferenceEquals(index.Document, novel) &&
            !index.Scan.IsCanceled && !index.Scan.IsFaulted) return index.Scan;
        ResetNovelContentsIndex();
        var lifetime = CancellationTokenSource.CreateLinkedTokenSource(readingToken);
        var token = lifetime.Token;
        var scan = Task.Run(() => NovelContents.Scan(novel.Text, token), token);
        novelContentsIndex = (novel, lifetime, scan);
        return scan;
    }

    private void ResetNovelContentsIndex()
    {
        if (novelContentsIndex is not { } index) return;
        novelContentsIndex = null;
        index.Lifetime.Cancel();
        index.Lifetime.Dispose();
    }

    private void EndContentsSession()
    {
        CancelContentsTarget();
        if (contentsSession is { } session)
        {
            contentsSession = null;
            session.Cancel();
            session.Dispose();
        }
        contentsRefreshQueued = false;
    }

    private void ResetContents()
    {
        ClosePinnedContents(focus: false);
        EndContentsSession();
        chapterBoundaryRequest?.Cancel();
        chapterBoundaryRequest = null;
        reflowChapterTargets = null;
        ResetChapterProgress();
        contentsAnchors.Clear();
        contentsBook = null;
        contentsNovel = null;
        ResetNovelContentsIndex();
        contentsEntries = [];
        currentContentsEntry = null;
        chosenContentsEntry = null;
        ContentsList.ItemsSource = null;
    }

    private void QueueContentsRefresh()
    {
        if (!IsContentsOpen || contentsSession is not { } session || contentsRefreshQueued) return;
        contentsRefreshQueued = true;
        Dispatcher.InvokeAsync(() => _ = RefreshContentsAsync(session), DispatcherPriority.Background);
    }

    private async Task RefreshContentsAsync(CancellationTokenSource session)
    {
        if (!ReferenceEquals(contentsSession, session)) return;
        var token = session.Token;
        var location = CaptureContentsLocation();
        var fixedBook = pdf as FixedEpubPageBook;
        var vertical = HasVerticalEpub;
        var positionChanged = false;
        try
        {
            if (fixedBook is { Publication.Navigation.Count: > 0 })
            {
                var target = await FindCurrentFixedChapterAsync(fixedBook, token);
                token.ThrowIfCancellationRequested();
                if (ReferenceEquals(pdf, fixedBook) && SameReaderLocation(location, CaptureContentsLocation()))
                    UpdateCurrentContentsEntry(chosenContentsEntry is { } chosen && SameReaderLocation(chosen.Location, location)
                        ? chosen.Entry : target is { } chapterStart ? FindContentsTarget(chapterStart.Page, chapterStart.Fragment) : null);
                return;
            }
            if (vertical && contentsBook is EpubDocument verticalBook)
            {
                var view = IsFacingVerticalPage ? facingVerticalView : verticalView;
                var entry = await FindVerticalContentsEntryAsync(verticalBook, location, view, token);
                token.ThrowIfCancellationRequested();
                positionChanged = !HasVerticalEpub ||
                    !ReferenceEquals(view, IsFacingVerticalPage ? facingVerticalView : verticalView) ||
                    !SameReaderLocation(location, CaptureContentsLocation());
                if (!positionChanged && ReferenceEquals(contentsBook, verticalBook)) UpdateCurrentContentsEntry(entry);
                return;
            }
            IReadOnlyDictionary<string, EpubAnchor>? anchors = null;
            if (pdf == null && location.Chapter is { } index && contentsBook is EpubDocument document &&
                contentsEntries.Any(entry => entry.Chapter == index && entry.Fragment != null))
                anchors = await LookupContentsAnchorsAsync(document, index, token);
            token.ThrowIfCancellationRequested();
            var latest = CaptureContentsLocation();
            if (latest.Chapter == location.Chapter)
            {
                var entry = FindCurrentContentsEntry(latest, anchors);
                if (entry == null && latest.Chapter is { } spine && contentsBook is EpubDocument publication)
                {
                    var groups = GetReflowChapterTargets(publication);
                    var boundary = await FindReflowChapterBoundaryAsync(publication, groups, spine, ChapterSourceOffset(latest),
                        forward: false, inclusive: true, token);
                    token.ThrowIfCancellationRequested();
                    positionChanged = !SameReaderLocation(latest, CaptureContentsLocation());
                    if (positionChanged) return;
                    if (boundary is { } preceding)
                        entry = FindContentsTarget(preceding.Spine, preceding.Entry.Fragment);
                }
                UpdateCurrentContentsEntry(entry);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException ||
            vertical && (error is COMException or InvalidOperationException or JsonException))
        {
            if (!token.IsCancellationRequested)
                UpdateCurrentContentsEntry(FindCurrentContentsEntry(CaptureContentsLocation(), null));
        }
        finally
        {
            if (ReferenceEquals(contentsSession, session))
            {
                contentsRefreshQueued = false;
                var latest = CaptureContentsLocation();
                if (positionChanged || (vertical || fixedBook != null || HasTextNovelContents
                    ? !SameReaderLocation(location, latest) : latest.Chapter != location.Chapter))
                    QueueContentsRefresh();
            }
        }
    }

    private ReaderLocation CaptureContentsLocation() => CaptureNavigationLocation();

    private ContentsEntry? FindContentsTarget(int chapterIndex, string? fragment) =>
        contentsEntries.FirstOrDefault(entry => entry.Chapter == chapterIndex && (entry.Fragment ?? "") == (fragment ?? ""));

    private async Task<ContentsEntry?> FindVerticalContentsEntryAsync(EpubDocument document, ReaderLocation location,
        VerticalEpubView? view, CancellationToken token)
    {
        if (chosenContentsEntry is { } chosen && SameReaderLocation(chosen.Location, location)) return chosen.Entry;
        if (location.Chapter is not int spine) return null;
        if (view != null && location.VerticalAnchor is { } anchor)
        {
            // A WebView glyph's DOM position is independent from offsets in the flattened horizontal text.
            var fragments = contentsEntries.Where(entry => entry.Chapter == spine)
                .Select(entry => entry.Fragment).OfType<string>().Distinct(StringComparer.Ordinal).ToArray();
            if (await view.ReadCurrentChapterFragmentAsync(anchor, fragments, token) is { } fragment)
                return FindContentsTarget(spine, fragment);
        }
        if (FindContentsTarget(spine, null) is { } wholeSpine) return wholeSpine;
        var previous = await FindReflowChapterBoundaryAsync(document, GetReflowChapterTargets(document), spine - 1, int.MaxValue,
            forward: false, inclusive: true, token);
        return previous is { } boundary ? FindContentsTarget(boundary.Spine, boundary.Entry.Fragment) : null;
    }

    private Task<IReadOnlyDictionary<string, EpubAnchor>> LookupContentsAnchorsAsync(EpubDocument document, int index, CancellationToken token)
    {
        if (!contentsAnchors.TryGetValue(index, out var load) || load.IsFaulted || load.IsCanceled)
        {
            if (contentsAnchors.Count >= 8 && !contentsAnchors.ContainsKey(index))
                contentsAnchors.Remove(contentsAnchors.Keys.First());
            contentsAnchors[index] = load = document.ReadChapterAnchorsAsync(index, reading?.Token ?? token);
        }
        return load.WaitAsync(token);
    }

    private ContentsEntry? FindCurrentContentsEntry(ReaderLocation location, IReadOnlyDictionary<string, EpubAnchor>? anchors)
    {
        if (chosenContentsEntry is { } chosen && SameReaderLocation(chosen.Location, location)) return chosen.Entry;
        if (pdf is FixedEpubPageBook fixedBook) return fixedBook.Publication.Navigation.Count == 0
            ? contentsEntries.FirstOrDefault(entry => entry.Chapter == location.Offset) :
            location.FixedChapter is { } chapterStart ? FindContentsTarget(chapterStart.Chapter.Page, chapterStart.Chapter.Fragment) : null;
        if (HasVerticalEpub) return location.Chapter is int spine ? FindContentsTarget(spine, null) : null;
        var sourceOffset = ChapterSourceOffset(location);
        if (HasTextNovelContents && contentsNovel != null && ReferenceEquals(contentsNovel, text) &&
            novelContentsIndex is { Scan.IsCompletedSuccessfully: true } indexedNovel)
        {
            var index = FindNovelChapter(indexedNovel.Document, indexedNovel.Scan.Result, sourceOffset);
            return index >= 0 ? contentsEntries[index] : null;
        }
        ContentsEntry? best = null;
        int bestOffset = -1;
        foreach (var entry in contentsEntries)
        {
            if (entry.Chapter != location.Chapter || !entry.CanNavigate) continue;
            EpubAnchor anchor = default;
            if (entry.Fragment is { } fragment && (anchors == null || !anchors.TryGetValue(fragment, out anchor))) continue;
            var offset = anchor.SourceOffset;
            if (offset <= sourceOffset && (offset > bestOffset ||
                offset == bestOffset && entry.Fragment != null && best?.Fragment == null))
            {
                best = entry;
                bestOffset = offset;
            }
        }
        return best;
    }

    private static int FindNovelChapter(TextDocument novel, NovelContentsEntry[] entries, int offset)
    {
        int first = 0, end = entries.Length;
        while (first < end)
        {
            var middle = first + (end - first) / 2;
            if (entries[middle].Offset <= offset) first = middle + 1;
            else end = middle;
        }
        // A reading position at the start of an indented heading is already in that chapter.
        return first < entries.Length && novel.FindLine(entries[first].Offset) == novel.FindLine(offset) ? first : first - 1;
    }

    private static ReaderLocation NovelChapterLocation(int offset) => new(null, offset, 0, new TextPageStart(offset, 0, offset));

    private void UpdateCurrentContentsEntry(ContentsEntry? entry, bool initialize = false)
    {
        var previous = currentContentsEntry;
        if (!initialize && ReferenceEquals(previous, entry)) return;
        if (previous != null) previous.IsCurrent = false;
        if (entry != null) entry.IsCurrent = true;
        currentContentsEntry = entry;
        if (!initialize && (contentsTargetRequest != null ||
            ContentsList.SelectedItem != null && !ReferenceEquals(ContentsList.SelectedItem, previous))) return;
        ContentsList.SelectedItem = entry;
        if (entry != null) ContentsList.ScrollIntoView(entry);
    }

    private async void OnContentsClick(object sender, MouseButtonEventArgs e)
    {
        if (e.OriginalSource is not DependencyObject element ||
            ItemsControl.ContainerFromElement(ContentsList, element) is not ListBoxItem { DataContext: ContentsEntry entry }) return;
        e.Handled = true;
        ContentsList.SelectedItem = entry;
        await SelectContentsEntryAsync(entry);
    }

    private async void OnContentsKey(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter || ContentsList.SelectedItem is not ContentsEntry entry) return;
        e.Handled = true;
        await SelectContentsEntryAsync(entry);
    }

    private async Task SelectContentsEntryAsync(ContentsEntry entry)
    {
        if (contentsSession is not { } session || !IsContentsOpen || contentsTargetRequest != null ||
            closing || moving || turningPage || seekingPosition || switchingReaderFullScreen || !entry.CanNavigate) return;
        var source = epub;
        var novel = HasTextNovelContents ? text : null;
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        contentsTargetRequest = request;
        var token = request.Token;
        var origin = CaptureContentsLocation();
        SetContentsStatus("");
        try
        {
            if (entry.SourceOffset is int offset && novel != null)
            {
                if (!await NavigateReaderLocationAsync(NovelChapterLocation(offset), jumpOrigin: origin,
                    preservePanelsUntilLocated: true, canCommit: CanCommit, navigationToken: token) && CanCommit())
                    SetContentsStatus("暂时无法定位到此章。");
                return;
            }
            if (source == null || entry.Chapter is not { } index) return;
            if (pdf is FixedEpubPageBook fixedBook)
            {
                if (await NavigateFixedEpubTargetAsync(fixedBook, new FixedEpubTarget(index, entry.Fragment ?? ""), token,
                    chapterReference: true, feedback: SetContentsStatus, preservePanelsUntilLocated: true, canCommit: CanCommit) &&
                    ReferenceEquals(epub, source))
                    chosenContentsEntry = (entry, CaptureContentsLocation());
                return;
            }
            TextPageStart target = new(-1, 0, -1);
            if (entry.Fragment is { } fragment && source is EpubDocument document)
            {
                var anchors = await LookupContentsAnchorsAsync(document, index, token);
                token.ThrowIfCancellationRequested();
                if (!anchors.TryGetValue(fragment, out var anchor))
                {
                    SetContentsStatus("找不到此目录项在正文中的位置。");
                    return;
                }
                target = anchor.ToTextPosition();
            }
            if (!CanCommit() || !SameReaderLocation(origin, CaptureContentsLocation())) return;
            var destination = new ReaderLocation(index, Math.Max(0, target.Offset), 0, target)
            {
                VerticalFragment = entry.Fragment
            };
            if (await NavigateReaderLocationAsync(destination, jumpOrigin: origin, preservePanelsUntilLocated: true,
                canCommit: CanCommit, navigationToken: token))
            {
                if (ReferenceEquals(epub, source)) chosenContentsEntry = (entry, CaptureContentsLocation());
            }
            else if (CanCommit()) SetContentsStatus("暂时无法读取此目录项的正文位置。");
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException)
        {
            if (CanCommit()) SetContentsStatus("暂时无法读取此目录项的正文位置。");
        }
        finally
        {
            if (ReferenceEquals(contentsTargetRequest, request)) contentsTargetRequest = null;
        }

        bool CanCommit() => !closing && !token.IsCancellationRequested && IsContentsOpen &&
            ReferenceEquals(contentsSession, session) && ReferenceEquals(contentsTargetRequest, request) &&
            ReferenceEquals(ContentsList.SelectedItem, entry) && ReferenceEquals(epub, source) &&
            (novel == null || ReferenceEquals(text, novel));
    }

    private void OnContentsSelectionChanged(object sender, SelectionChangedEventArgs e) => CancelContentsTarget();

    private void CancelContentsTarget()
    {
        var pending = contentsTargetRequest;
        contentsTargetRequest = null;
        pending?.Cancel();
    }

    private void SetContentsStatus(string message)
    {
        if (ContentsStatus.Text == message) return;
        ContentsStatus.Text = message;
        ContentsStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (message.Length != 0 && ContentsStatus.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(ContentsStatus)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private sealed class ContentsEntry(string title, int? chapter, string? fragment, int depth, int? sourceOffset = null) : INotifyPropertyChanged
    {
        private bool isCurrent;
        public string Title { get; } = title;
        public int? Chapter { get; } = chapter;
        public string? Fragment { get; } = fragment;
        public int? SourceOffset { get; } = sourceOffset;
        public Thickness Indent { get; } = new(Math.Clamp(depth, 0, 8) * 13, 0, 0, 0);
        public bool CanNavigate => Chapter.HasValue || SourceOffset.HasValue;
        public bool IsCurrent
        {
            get => isCurrent;
            set
            {
                if (isCurrent == value) return;
                isCurrent = value;
                PropertyChanged?.Invoke(this, new(nameof(IsCurrent)));
            }
        }
        public event PropertyChangedEventHandler? PropertyChanged;
    }
}
