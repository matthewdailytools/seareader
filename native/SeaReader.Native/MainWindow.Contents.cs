using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private IChapterBook? contentsBook;
    private ContentsEntry[] contentsEntries = [];
    private ContentsEntry? currentContentsEntry;
    private (ContentsEntry Entry, ReaderLocation Location)? chosenContentsEntry;
    private CancellationTokenSource? contentsSession;
    private readonly Dictionary<int, Task<IReadOnlyDictionary<string, EpubAnchor>>> contentsAnchors = [];
    private bool contentsRefreshQueued;
    private bool contentsResolvingTarget;

    private void PlaceContentsPanel()
    {
        const double inset = 12;
        var width = Math.Min(310, Math.Max(0, ReaderSurface.ActualWidth - inset * 2));
        var anchor = ContentsButton.TranslatePoint(new Point(ContentsButton.ActualWidth / 2, ContentsButton.ActualHeight), ReaderSurface);
        var top = anchor.Y + 7;
        var left = Math.Clamp(anchor.X - width / 2, inset, Math.Max(inset, ReaderSurface.ActualWidth - width - inset));
        ContentsPanel.Width = width;
        ContentsPanel.MaxHeight = Math.Clamp(ReaderSurface.ActualHeight - top - 58, 0, 440);
        ContentsPanel.Margin = new Thickness(left, top, 0, 0);
    }

    private void DisplayContents()
    {
        if (epub is not { } source || reading is not { } session) return;
        EndContentsSession();
        if (!ReferenceEquals(contentsBook, source))
        {
            contentsBook = source;
            contentsEntries = source is EpubDocument { Navigation.Count: > 0 } document
                ? document.Navigation.Select(entry => new ContentsEntry(entry.Title, entry.Chapter, entry.Fragment, entry.Depth)).ToArray()
                : source.Chapters.Select((entry, index) => new ContentsEntry(
                    string.IsNullOrWhiteSpace(entry.Title) ? $"第 {index + 1} 章" : entry.Title, index, null, 0)).ToArray();
            ContentsList.ItemsSource = contentsEntries;
        }
        contentsSession = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        SetContentsStatus("");
        UpdateCurrentContentsEntry(FindCurrentContentsEntry(CaptureContentsLocation(), null), initialize: true);
        ContentsList.Focus();
        QueueContentsRefresh();
    }

    private void EndContentsSession()
    {
        if (contentsSession is { } session)
        {
            contentsSession = null;
            session.Cancel();
            session.Dispose();
        }
        contentsResolvingTarget = false;
        contentsRefreshQueued = false;
    }

    private void ResetContents()
    {
        EndContentsSession();
        chapterBoundaryRequest?.Cancel();
        chapterBoundaryRequest = null;
        reflowChapterTargets = null;
        ResetChapterProgress();
        contentsAnchors.Clear();
        contentsBook = null;
        contentsEntries = [];
        currentContentsEntry = null;
        chosenContentsEntry = null;
        ContentsList.ItemsSource = null;
    }

    private void QueueContentsRefresh()
    {
        if (shownPanel != Panel.Contents || contentsSession is not { } session || contentsRefreshQueued) return;
        contentsRefreshQueued = true;
        Dispatcher.InvokeAsync(() => _ = RefreshContentsAsync(session), DispatcherPriority.Background);
    }

    private async Task RefreshContentsAsync(CancellationTokenSource session)
    {
        if (!ReferenceEquals(contentsSession, session)) return;
        var token = session.Token;
        var location = CaptureContentsLocation();
        var fixedBook = pdf as FixedEpubPageBook;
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
        catch (Exception error) when (error is IOException or InvalidDataException)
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
                if (positionChanged || (fixedBook != null ? !SameReaderLocation(location, latest) : latest.Chapter != location.Chapter))
                    QueueContentsRefresh();
            }
        }
    }

    private ReaderLocation CaptureContentsLocation() => CaptureNavigationLocation();

    private ContentsEntry? FindContentsTarget(int chapterIndex, string? fragment) =>
        contentsEntries.FirstOrDefault(entry => entry.Chapter == chapterIndex && (entry.Fragment ?? "") == (fragment ?? ""));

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
        var sourceOffset = Math.Max(0, location.TextPosition is { SourceOffset: >= 0 } textPosition
            ? textPosition.SourceOffset : location.Offset);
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

    private void UpdateCurrentContentsEntry(ContentsEntry? entry, bool initialize = false)
    {
        var previous = currentContentsEntry;
        if (!initialize && ReferenceEquals(previous, entry)) return;
        if (previous != null) previous.IsCurrent = false;
        if (entry != null) entry.IsCurrent = true;
        currentContentsEntry = entry;
        if (!initialize && ContentsList.SelectedItem != null && !ReferenceEquals(ContentsList.SelectedItem, previous)) return;
        ContentsList.SelectedItem = entry;
        if (entry != null) ContentsList.ScrollIntoView(entry);
    }

    private async void OnContentsClick(object sender, MouseButtonEventArgs e)
    {
        if (e.OriginalSource is not DependencyObject element ||
            ItemsControl.ContainerFromElement(ContentsList, element) is not ListBoxItem { DataContext: ContentsEntry entry }) return;
        e.Handled = true;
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
        if (contentsSession is not { } session || shownPanel != Panel.Contents || contentsResolvingTarget ||
            closing || moving || turningPage || seekingPosition || epub is not { } source || entry.Chapter is not { } index) return;
        var token = session.Token;
        var origin = CaptureContentsLocation();
        contentsResolvingTarget = true;
        SetContentsStatus("");
        try
        {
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
            if (ReferenceEquals(contentsSession, session)) contentsResolvingTarget = false;
        }

        bool CanCommit() => !closing && !token.IsCancellationRequested && shownPanel == Panel.Contents &&
            ReferenceEquals(contentsSession, session) && ReferenceEquals(epub, source);
    }

    private void SetContentsStatus(string message)
    {
        if (ContentsStatus.Text == message) return;
        ContentsStatus.Text = message;
        ContentsStatus.Visibility = message.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (message.Length != 0 && ContentsStatus.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(ContentsStatus)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private sealed class ContentsEntry(string title, int? chapter, string? fragment, int depth) : INotifyPropertyChanged
    {
        private bool isCurrent;
        public string Title { get; } = title;
        public int? Chapter { get; } = chapter;
        public string? Fragment { get; } = fragment;
        public Thickness Indent { get; } = new(Math.Clamp(depth, 0, 8) * 13, 0, 0, 0);
        public bool CanNavigate => Chapter.HasValue;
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
