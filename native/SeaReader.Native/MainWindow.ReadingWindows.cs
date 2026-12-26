using System.Diagnostics;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const string ReaderWindowPreferencePrefix = "reader-window:";
    private ReaderWindowManager? readingWindows;
    private ReaderWindowPlacement? readerWindowPlacement;
    private bool readerOpenedForPlacement;
    private bool isDedicatedReader;
    private bool refreshingSharedLibrary;
    private bool sharedLibraryRefreshRequested;
    private (MouseDevice Device, int Timestamp)? readerClosePress;
    private bool routingReaderClosePointer;

    internal bool IsClosingWindow => closing;
    internal string ReaderOpenFailure => StatusText.Text;
    internal bool CanRememberWindowedBounds => !IsReaderFullScreen && !switchingReaderFullScreen;
    internal bool CanConfigureReadingDisplay => isDedicatedReader && readerOpenedForPlacement && !closing;
    internal bool CanHoldReadingDisplay => CanConfigureReadingDisplay && IsActive &&
        WindowState != WindowState.Minimized && ReaderSurface.IsVisible;

    private void BindReaderTitle(BookEntry? entry)
    {
        ReaderBookInfoPanel.DataContext = entry;
        UpdateNativeReaderCaption();
        if (entry == null)
        {
            ReaderTitle.ClearValue(TextBlock.TextProperty);
            if (!isDedicatedReader) Title = "SeaReader";
            return;
        }
        ReaderTitle.SetBinding(TextBlock.TextProperty, new Binding(nameof(BookLibraryDisplay.Title))
        {
            Source = entry.Display,
            NotifyOnTargetUpdated = true
        });
        if (!isDedicatedReader)
            SetBinding(TitleProperty, new Binding(nameof(BookLibraryDisplay.Title)) { Source = entry.Display });
    }

    internal void AttachReadingWindows(ReaderWindowManager manager, BookEntry? dedicatedBook = null)
    {
        readingWindows = manager;
        isDedicatedReader = dedicatedBook != null;
        if (dedicatedBook == null) return;
        libraryTheme = manager.CurrentLibraryTheme ?? libraryTheme;

        Activated += (_, _) => UpdateReaderClosePointerRouting();
        Deactivated += (_, _) => StopReaderClosePointerRouting();
        Closed += (_, _) => StopReaderClosePointerRouting();
        CloseReaderWindowButton.IsVisibleChanged += (_, _) =>
        {
            if (CloseReaderWindowButton.IsVisible) UpdateReaderClosePointerRouting();
            else StopReaderClosePointerRouting();
        };
        CloseReaderWindowButton.Visibility = Visibility.Visible;
        MinimizeReaderWindowButton.Visibility = Visibility.Visible;
        ReaderCloseWindowMenu.Visibility = Visibility.Visible;
        if (!BookFormats.HasPdfPages(dedicatedBook.Format))
            Width = ReaderPageGeometry.DefaultReaderWindowWidth;
        var display = dedicatedBook.Display;
        SetBinding(TitleProperty, new Binding(nameof(BookLibraryDisplay.Title)) { Source = display });
        InterfaceLanguage.SetText(ReaderLoadingText, "正在打开《{0}》…", display.Title);
        ReaderLoadingSurface.Visibility = Visibility.Visible;
        LibrarySurface.Visibility = Visibility.Collapsed;
        InterfaceLanguage.BindText(ReaderLibraryButton, ToolTipProperty, "打开书库窗口（Ctrl+L）");
        AutomationProperties.SetAcceleratorKey(ReaderLibraryButton, "Ctrl+L");
    }

    private bool HandleWindowCloseShortcut(KeyEventArgs e, ModifierKeys modifiers)
    {
        if (readingWindows == null || modifiers != ModifierKeys.Control || e.Key != Key.W) return false;
        e.Handled = true;
        if (!e.IsRepeat) CloseActiveReaderWindow();
        return true;
    }

    private void OnCloseReaderWindow(object sender, RoutedEventArgs e) => CloseActiveReaderWindow();

    private void OnMinimizeReaderWindow(object sender, RoutedEventArgs e)
    {
        if (isDedicatedReader && !closing && !switchingReaderFullScreen) SystemCommands.MinimizeWindow(this);
    }

    private bool IsReaderWindowAction(object? source) => IsReaderCloseControl(source) ||
        ReferenceEquals(source, MinimizeReaderWindowButton) || ReferenceEquals(source, ExitReaderFullScreenButton) ||
        source is Visual visual && (MinimizeReaderWindowButton.IsAncestorOf(visual) ||
            ExitReaderFullScreenButton.IsAncestorOf(visual));

    private bool IsReaderCloseControl(object? source) => ReferenceEquals(source, CloseReaderWindowButton) ||
        source is Visual element && CloseReaderWindowButton.IsAncestorOf(element);

    private bool CanRouteReaderClosePointer => isDedicatedReader && IsActive && !closing &&
        CloseReaderWindowButton.IsVisible && CloseReaderWindowButton.IsEnabled;

    private void UpdateReaderClosePointerRouting()
    {
        if (!CanRouteReaderClosePointer || readerClosePress == null && !AppearancePopup.IsOpen &&
            ReaderToolsButton.ContextMenu?.IsOpen != true)
        {
            StopReaderClosePointerRouting();
            return;
        }
        if (routingReaderClosePointer) return;
        InputManager.Current.PreProcessInput += OnReaderClosePointerInput;
        routingReaderClosePointer = true;
    }

    private void StopReaderClosePointerRouting()
    {
        readerClosePress = null;
        if (!routingReaderClosePointer) return;
        InputManager.Current.PreProcessInput -= OnReaderClosePointerInput;
        routingReaderClosePointer = false;
    }

    private void OnReaderClosePointerInput(object sender, PreProcessInputEventArgs args)
    {
        if (!CanRouteReaderClosePointer)
        {
            StopReaderClosePointerRouting();
            return;
        }
        if (args.StagingItem.Input is not MouseButtonEventArgs mouse) return;

        // Light-dismiss consumes the original press. Keep button release semantics across the capture change.
        if (mouse.RoutedEvent == Mouse.PreviewMouseDownOutsideCapturedElementEvent && mouse.ChangedButton == MouseButton.Left &&
            IsOwnReaderPopupCapture(mouse.MouseDevice.Captured) && MouseHitsReaderClose(mouse))
        {
            readerClosePress = (mouse.MouseDevice, mouse.Timestamp);
            return;
        }
        if (readerClosePress is not { } press) return;
        if (mouse.RoutedEvent == Mouse.PreviewMouseDownEvent &&
            (!ReferenceEquals(mouse.MouseDevice, press.Device) || mouse.Timestamp != press.Timestamp || mouse.ChangedButton != MouseButton.Left))
        {
            readerClosePress = null;
            UpdateReaderClosePointerRouting();
        }
        else if (mouse.RoutedEvent == Mouse.PreviewMouseUpEvent && mouse.ChangedButton == MouseButton.Left)
        {
            var close = ReferenceEquals(mouse.MouseDevice, press.Device) && MouseHitsReaderClose(mouse);
            readerClosePress = null;
            UpdateReaderClosePointerRouting();
            if (close) _ = Dispatcher.InvokeAsync(() =>
            {
                if (CanRouteReaderClosePointer) CloseActiveReaderWindow();
            }, DispatcherPriority.Input);
        }
    }

    private bool MouseHitsReaderClose(MouseEventArgs mouse) =>
        ReaderSurface.InputHitTest(mouse.GetPosition(ReaderSurface)) is { } hit && IsReaderCloseControl(hit);

    private bool IsOwnReaderPopupCapture(IInputElement? capture) => capture is Visual visual &&
        PresentationSource.FromVisual(visual) is { } source &&
        (AppearancePopup.IsOpen && ReferenceEquals(source, PresentationSource.FromVisual(AppearancePopupFrame)) ||
         ReaderToolsButton.ContextMenu is { IsOpen: true } menu &&
         (ReferenceEquals(source, PresentationSource.FromVisual(menu)) ||
          readerPageTurnMenu is { IsOpen: true, Child: Visual submenu } && ReferenceEquals(source, PresentationSource.FromVisual(submenu))));

    private void CloseActiveReaderWindow()
    {
        if (closing) return;
        StopReaderClosePointerRouting();
        ReaderToolsButton.ContextMenu.IsOpen = false;
        AppearancePopup.IsOpen = false;
        Close();
    }

    internal async Task<bool> OpenDedicatedBookAsync(BookEntry entry)
    {
        if (!isDedicatedReader || closing) return false;
        await OpenBookAsync(entry);
        readerOpenedForPlacement = !closing && book?.Id == entry.Id && (text != null || CurrentPdfImage != null);
        return readerOpenedForPlacement;
    }

    internal async Task PrepareReaderWindowPlacementAsync(BookEntry entry, Window? origin)
    {
        ReaderWindowPlacement.SavedBounds? saved = null;
        try
        {
            var value = await store.GetPreferenceAsync(ReaderWindowPreferencePrefix + entry.Id);
            if (value != null) saved = JsonSerializer.Deserialize<ReaderWindowPlacement.SavedBounds>(value, PositionJson);
        }
        catch (Exception error) { Trace.TraceWarning($"Unable to load reader window placement: {error.Message}"); }
        if (closing) return;
        readerWindowPlacement = new ReaderWindowPlacement(this);
        readerWindowPlacement.Prepare(saved, origin);
    }

    private async Task SaveReaderWindowPlacementAsync()
    {
        if (!readerOpenedForPlacement || book is not { } opened || readerWindowPlacement?.Capture() is not { } bounds) return;
        try { await store.SavePreferenceAsync(ReaderWindowPreferencePrefix + opened.Id, JsonSerializer.Serialize(bounds, PositionJson)); }
        catch (Exception error) { Trace.TraceWarning($"Unable to save reader window placement: {error.Message}"); }
    }

    internal async Task<bool> RestoreContinueEntryAsync(BookEntry entry)
    {
        if (closing || !entry.ContinueHidden || book?.Id != entry.Id) return false;
        try
        {
            await store.SetContinueHiddenAsync(entry.Id, hidden: false);
            return true;
        }
        catch (Exception error)
        {
            if (!closing && book?.Id == entry.Id) ShowStatusError(error, "无法恢复到继续阅读。");
            return false;
        }
    }

    internal async Task<bool> RecordReaderReactivationAsync(string id)
    {
        if (closing || book?.Id != id) return false;
        try
        {
            await store.RecordReaderReactivationAsync(id);
            return true;
        }
        catch (Exception error)
        {
            if (!closing && book?.Id == id) ShowStatusError(error, "无法保存最近阅读记录。");
            return false;
        }
    }

    private void RecordCommittedReadingActivity()
    {
        if (!isDedicatedReader || closing || !IsActive || WindowState == WindowState.Minimized || !ReaderSurface.IsVisible) return;
        pendingReadingActivity = store.NextBookActivityTime();
        readingWindows?.RenewReadingDisplay(this);
        SaveCurrentPosition();
    }

    private async Task OpenLibraryBookAsync(BookEntry entry)
    {
        if (libraryCloudSyncing && libraryCloudIdle is { } operation) await operation.Task;
        if (closing) return;
        if (readingWindows is { } manager) await manager.OpenReaderAsync(entry with { Display = GetLibraryDisplay(entry) });
        else await OpenBookAsync(entry);
    }

    private async Task ShowReadingLibraryAsync()
    {
        if (readingWindows is not { } manager || closing) return;
        SaveCurrentPosition();
        await FlushPositionAsync();
        if (!closing) manager.ReturnToLibrary(this);
    }

    internal void ShowLibraryFailure(string message) => SetLibraryStatus(message);

    internal async Task RefreshSharedLibraryAsync()
    {
        if (closing || !LibrarySurface.IsVisible) return;
        sharedLibraryRefreshRequested = true;
        if (refreshingSharedLibrary) return;
        refreshingSharedLibrary = true;
        try
        {
            while (sharedLibraryRefreshRequested && !closing)
            {
                sharedLibraryRefreshRequested = false;
                await ReloadLibraryAsync();
            }
        }
        catch (Exception error) { if (!closing) SetLibraryStatusError(error, "无法加载书库。"); }
        finally { refreshingSharedLibrary = false; }
    }
}
