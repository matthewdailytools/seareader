using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;

namespace SeaReader.Native;

public partial class MainWindow
{
    private VerticalEpubIllustrationLayer? verticalIllustrations;
    private VerticalEpubIllustrationLayer? facingVerticalIllustrations;
    private CancellationTokenSource? verticalIllustrationRequest;

    private void MountVerticalIllustrations(ContentControl host, VerticalEpubView view, bool facing)
    {
        var layer = new VerticalEpubIllustrationLayer(OnOpenVerticalIllustration);
        if (facing) facingVerticalIllustrations = layer;
        else verticalIllustrations = layer;

        var container = new Grid();
        System.Windows.Controls.Panel.SetZIndex(layer, 1);
        container.Children.Add(layer);
        container.Children.Add(view.Surface);
        host.Content = container;
        host.PreviewKeyDown += (_, e) =>
        {
            if (e.Key != Key.Tab || Keyboard.Modifiers != ModifierKeys.None) return;
            var images = layer.Children.OfType<VerticalEpubIllustrationButton>().Where(button => button.IsVisible).ToArray();
            if (images.Length == 0) return;
            if (ReferenceEquals(e.OriginalSource, host)) e.Handled = images[0].Focus();
            else if (ReferenceEquals(e.OriginalSource, images[^1]))
                e.Handled = ((IKeyboardInputSink)view.Surface).TabInto(new TraversalRequest(FocusNavigationDirection.First));
        };
    }

    private void SetVerticalIllustrations(VerticalEpubState? primary, VerticalEpubState? facing)
    {
        verticalIllustrations?.SetImages(primary?.Illustrations ?? []);
        facingVerticalIllustrations?.SetImages(facing?.Illustrations ?? []);
    }

    private async void OnOpenVerticalIllustration(object sender, RoutedEventArgs e)
    {
        if (sender is not VerticalEpubIllustrationButton button || !CanOpenIllustration || verticalReflowing || verticalScrolling ||
            epub is not EpubDocument publication || reading is not { IsCancellationRequested: false } session) return;

        var facing = FacingVerticalEpubHost.IsAncestorOf(button);
        var host = facing ? FacingVerticalEpubHost : VerticalEpubHost;
        var view = facing ? facingVerticalView : verticalView;
        var state = facing ? verticalFacingState : verticalPrimaryState;
        if (view == null || state == null || !IsSourceVisible()) return;

        e.Handled = true;
        StopReaderTap();
        verticalIllustrationRequest?.Cancel();
        using var request = CancellationTokenSource.CreateLinkedTokenSource(session.Token);
        verticalIllustrationRequest = request;
        try
        {
            var image = button.Image;
            var figure = await publication.ReadRasterIllustrationAsync(image.Path, image.AlternativeText, request.Token);
            if (request.IsCancellationRequested || !ReferenceEquals(verticalIllustrationRequest, request) ||
                !CanOpenIllustration || verticalReflowing || verticalScrolling || !IsSourceVisible()) return;
            if (figure == null) ShowStatus("无法放大这张插图。");
            else ShowIllustration(figure, publication, button, IsSourceVisible);
        }
        catch (OperationCanceledException) when (request.IsCancellationRequested) { }
        finally
        {
            if (ReferenceEquals(verticalIllustrationRequest, request)) verticalIllustrationRequest = null;
        }

        bool IsSourceVisible() => ReferenceEquals(reading, session) && ReferenceEquals(epub, publication) &&
            ReferenceEquals(state, facing ? verticalFacingState : verticalPrimaryState) &&
            view != null && state != null && view.IsCurrentIllustration(state) &&
            button.IsVisible && host.IsAncestorOf(button);
    }
}
