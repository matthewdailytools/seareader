using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

public partial class MainWindow
{
    internal sealed record PrintedPageChoice(EpubPrintedPage Page, EpubChapter Chapter, bool RepeatedTitle, int Occurrence)
    {
        public string Display => $"{Page.Label} · {Location}";

        public string Location
        {
            get
            {
                var title = Chapter.DisplayTitle;
                if (RepeatedTitle) title = $"{title} · {InterfaceLanguage.Format("第 {0} 章", Page.Chapter + 1)}";
                return Occurrence == 0 ? title : $"{title} · {InterfaceLanguage.Format("第 {0} 处", Occurrence)}";
            }
        }
    }

    private bool enteringPrintedPage;
    private CancellationTokenSource? printedPageRequest;
    private bool HasPrintedPages => epub is EpubDocument { PrintedPages.Count: > 0 };

    private void OnPageJumpMode(object sender, RoutedEventArgs e)
    {
        if (!HasPrintedPages || seekingPosition) return;
        SetPrintedPageMode(!enteringPrintedPage);
        UpdateGoToPageAvailability();
        FocusPageJumpInput();
    }

    private void SetPrintedPageMode(bool printed)
    {
        if (enteringPrintedPage == printed) return;
        enteringPrintedPage = printed;
        CancelPrintedPageRequest();
        UpdatePageJumpScopeLabel();
        UpdatePageJumpHint(NumericPageCount(pageJumpScope));
        GoToPageBox.MaxLength = printed ? 256 : 10;
        GoToPageBox.InputScope = printed ? null : new InputScope { Names = { new InputScopeName(InputScopeNameValue.Digits) } };
        if (printed)
        {
            if (GoToPageBox.Text.Length != 0) GoToPageBox.Clear();
            else UpdatePrintedPageMatches();
        }
        else
        {
            PrintedPageMatches.Visibility = Visibility.Collapsed;
            PrintedPageMatches.ItemsSource = null;
            if (PageJumpPanel.IsVisible) FillCurrentPageNumber();
        }
    }

    private void OnPrintedPageQueryChanged(object sender, TextChangedEventArgs e)
    {
        if (PageJumpPanel.IsVisible && GoToPageBox.IsEnabled) SetPageJumpFeedback("");
        if (!enteringPrintedPage) return;
        CancelPrintedPageRequest();
        UpdatePrintedPageMatches();
    }

    private void UpdatePrintedPageMatches()
    {
        if (epub is not EpubDocument source) return;
        var choices = ReadPrintedPageChoices(source, GoToPageBox.Text, allowPrefix: true);
        PrintedPageMatches.ItemsSource = choices;
        PrintedPageMatches.Visibility = choices.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private static PrintedPageChoice[] ReadPrintedPageChoices(EpubDocument source, string query, bool allowPrefix)
    {
        query = string.Join(' ', query.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        if (query.Length == 0 && !allowPrefix) return [];
        IReadOnlyList<EpubPrintedPage> matches = source.PrintedPages;
        if (query.Length != 0)
        {
            var exact = matches.Where(page => page.Label.Equals(query, StringComparison.Ordinal)).ToArray();
            matches = exact.Length != 0 ? exact : matches.Where(page => allowPrefix ?
                page.Label.StartsWith(query, StringComparison.OrdinalIgnoreCase) :
                page.Label.Equals(query, StringComparison.OrdinalIgnoreCase)).ToArray();
        }
        var repeated = matches.GroupBy(page => (page.Label, page.Chapter)).Where(group => group.Skip(1).Any())
            .ToDictionary(group => group.Key, _ => 0);
        var repeatedTitles = matches.GroupBy(page => source.Chapters[page.Chapter].Title, StringComparer.Ordinal)
            .Where(group => group.Select(page => page.Chapter).Distinct().Skip(1).Any())
            .Select(group => group.Key).ToHashSet(StringComparer.Ordinal);
        var choices = new PrintedPageChoice[matches.Count];
        for (int index = 0; index < matches.Count; index++)
        {
            var page = matches[index];
            var chapter = source.Chapters[page.Chapter];
            var key = (page.Label, page.Chapter);
            if (repeated.TryGetValue(key, out var occurrence))
                repeated[key] = ++occurrence;
            choices[index] = new PrintedPageChoice(page, chapter, repeatedTitles.Contains(chapter.Title), occurrence);
        }
        return choices;
    }

    private bool FocusPrintedPageMatches()
    {
        if (!PrintedPageMatches.HasItems || !PrintedPageMatches.IsVisible) return false;
        if (PrintedPageMatches.SelectedIndex < 0) PrintedPageMatches.SelectedIndex = 0;
        PrintedPageMatches.ScrollIntoView(PrintedPageMatches.SelectedItem);
        PrintedPageMatches.UpdateLayout();
        if (PrintedPageMatches.ItemContainerGenerator.ContainerFromIndex(PrintedPageMatches.SelectedIndex) is ListBoxItem item)
            item.Focus();
        else PrintedPageMatches.Focus();
        return true;
    }

    private Task SeekEnteredPrintedPageAsync()
    {
        if (PrintedPageMatches.SelectedItem is PrintedPageChoice selected) return SeekPrintedPageChoiceAsync(selected);
        if (PrintedPageMatches.Items.Count == 1 && PrintedPageMatches.Items[0] is PrintedPageChoice only)
            return SeekPrintedPageChoiceAsync(only);
        if (!FocusPrintedPageMatches())
        {
            SetPageJumpFeedback("找不到这个原书页码。");
            GoToPageBox.Focus();
            GoToPageBox.SelectAll();
        }
        return Task.CompletedTask;
    }

    private async void OnPrintedPageListKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) return;
        e.Handled = true;
        await SeekEnteredPrintedPageAsync();
    }

    private async void OnPrintedPageDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (e.ChangedButton != MouseButton.Left || e.OriginalSource is not DependencyObject element ||
            ItemsControl.ContainerFromElement(PrintedPageMatches, element) is not ListBoxItem { DataContext: PrintedPageChoice choice }) return;
        e.Handled = true;
        await SeekPrintedPageChoiceAsync(choice);
    }

    private Task SeekPrintedPageChoiceAsync(PrintedPageChoice choice)
    {
        PrintedPageMatches.SelectedItem = choice;
        return SeekPrintedPageAsync(choice.Page, () => enteringPrintedPage && PageJumpPanel.IsVisible &&
            ReferenceEquals(PrintedPageMatches.SelectedItem, choice), SetPageJumpFeedback);
    }

    private void OnPrintedPageSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!enteringPrintedPage || !PageJumpPanel.IsVisible) return;
        CancelPrintedPageRequest();
        SetPageJumpFeedback("");
    }

    private async Task<bool> SeekPrintedPageAsync(EpubPrintedPage page, Func<bool> isVisible, Action<string> feedback)
    {
        if (!isVisible() || closing || moving || turningPage || seekingPosition || verticalReflowing ||
            reading is not { IsCancellationRequested: false } session || epub is not EpubDocument source ||
            page.Chapter < 0 || page.Chapter >= source.Chapters.Count) return false;
        CancelPrintedPageRequest();
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        printedPageRequest = request;
        var origin = CaptureNavigationLocation();
        feedback("");
        try
        {
            if (pdf is FixedEpubPageBook fixedBook)
                return IsCurrent() && await NavigateFixedEpubTargetAsync(fixedBook,
                    new FixedEpubTarget(page.Chapter, page.Fragment, page.LiteralFragment), request.Token,
                    feedback: feedback, preservePanelsUntilLocated: true, canCommit: CanCommit);

            var target = new TextPageStart(-1, 0, -1);
            string? fragment = null;
            if (page.Fragment.Length != 0)
            {
                var anchors = await source.ReadChapterAnchorsAsync(page.Chapter, request.Token);
                if (!IsCurrent()) return false;
                if (page.LiteralFragment is { } literal && anchors.TryGetValue(literal, out var anchor))
                    fragment = literal;
                else if (anchors.TryGetValue(page.Fragment, out anchor))
                    fragment = page.Fragment;
                else
                {
                    feedback("找不到这个原书页码在正文中的位置。");
                    return false;
                }
                target = anchor.ToTextPosition();
            }
            if (!IsCurrent()) return false;
            var destination = new ReaderLocation(page.Chapter, Math.Max(0, target.Offset), 0, target)
            {
                VerticalFragment = fragment
            };
            if (await NavigateReaderLocationAsync(destination, showTransientAnnotation: false, jumpOrigin: origin,
                preservePanelsUntilLocated: true, canCommit: CanCommit, navigationToken: request.Token)) return true;
            if (IsCurrent()) feedback("找不到这个原书页码在正文中的位置。");
            return false;
        }
        catch (OperationCanceledException) when (request.IsCancellationRequested) { return false; }
        catch (Exception error) when (error is IOException or InvalidDataException)
        {
            if (IsCurrent()) feedback("暂时无法读取这个原书页码的位置。");
            return false;
        }
        finally
        {
            if (ReferenceEquals(printedPageRequest, request)) printedPageRequest = null;
        }

        bool CanCommit() => isVisible() && !closing && !request.IsCancellationRequested && ReferenceEquals(printedPageRequest, request) &&
            ReferenceEquals(reading, session) && ReferenceEquals(epub, source);

        bool IsCurrent() => CanCommit() && !moving && !turningPage && !seekingPosition && !verticalReflowing &&
            SameReaderLocation(origin, CaptureNavigationLocation());
    }

    private void CancelPrintedPageRequest()
    {
        printedPageRequest?.Cancel();
        printedPageRequest = null;
    }
}
