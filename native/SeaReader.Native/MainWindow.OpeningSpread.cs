using System.Windows;

namespace SeaReader.Native;

public partial class MainWindow
{
    private static readonly TimeSpan OpeningSpreadWait = TimeSpan.FromMilliseconds(700);
    private OpeningSpread? openingSpread;
    private Size? openingSinglePageLane;

    private sealed class OpeningSpread
    {
        private TaskCompletionSource changed = new(TaskCreationOptions.RunContinuationsAsynchronously);
        internal Task Changed => changed.Task;

        internal void Notify()
        {
            var previous = changed;
            changed = new(TaskCreationOptions.RunContinuationsAsynchronously);
            previous.TrySetResult();
        }
    }

    private async Task PrepareOpeningSpreadAsync(OpeningSpread opening, CancellationToken token)
    {
        var location = CaptureLayoutLocation();
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
        deadline.CancelAfter(OpeningSpreadWait);
        try
        {
            while (doublePage && WantsSpread && !paginationFailed)
            {
                var changed = opening.Changed;
                if (AvailableSpreadPages is { } pages &&
                    await CommitSpreadNearAsync(pages, location).WaitAsync(deadline.Token) && (HasSpread || HasVerticalEpub)) return;
                await changed.WaitAsync(deadline.Token);
            }
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { }

        token.ThrowIfCancellationRequested();
        if (!doublePage || HasSpread || HasVerticalEpub) return;
        if (!WantsSpread)
        {
            await ApplySpreadLayoutAsync(location);
            return;
        }

        // Keep the rendered leaf and its line measure when a cold index has not reached the saved position.
        // A late index can supply the folio without replacing the visible leaf or its next unread line.
        spreadRevision++;
        openingSinglePageLane = ReadingLane.RenderSize;
    }

    private void EndOpeningSpread(OpeningSpread opening)
    {
        if (!ReferenceEquals(opening, openingSpread)) return;
        openingSpread = null;
        if (!closing) ReaderLoadingSurface.Visibility = Visibility.Collapsed;
    }
}
