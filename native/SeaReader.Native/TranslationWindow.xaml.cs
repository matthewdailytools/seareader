using System.Windows;
using System.Windows.Automation.Peers;

namespace SeaReader.Native;

public partial class TranslationWindow : Window
{
    private bool closed, ready;
    private readonly NativeTranslation translator;
    private CancellationTokenSource? active;

    public TranslationWindow(LibraryStore store, string selectedText)
    {
        InitializeComponent();
        translator = new NativeTranslation(store.DataDirectory);
        if (selectedText.Length > 6000)
        {
            int length = char.IsHighSurrogate(selectedText[5999]) ? 5999 : 6000;
            selectedText = selectedText[..length];
            SetStatus("选区较长，已载入前 6000 字符以内的内容。");
        }
        InputText.Text = selectedText;
        Closed += (_, _) => { closed = true; active?.Cancel(); };
        _ = ToolWindowTheme.AttachAsync(this, store);
        _ = LoadDefaultsAsync(store);
    }

    private async Task LoadDefaultsAsync(LibraryStore store)
    {
        TranslateButton.IsEnabled = InstallButton.IsEnabled = SourceLanguage.IsEnabled = TargetLanguage.IsEnabled = false;
        var defaults = await ReadingToolDefaults.LoadAsync(store);
        if (closed) return;
        SourceLanguage.SelectedValue = defaults.Source;
        var source = defaults.Source == "auto" ? NativeTranslation.DetectLanguage(InputText.Text) : defaults.Source;
        TargetLanguage.SelectedValue = defaults.Target == "auto" ? (source == "zh" ? "en" : "zh") : defaults.Target;
        ready = true;
        TranslateButton.IsEnabled = InstallButton.IsEnabled = SourceLanguage.IsEnabled = TargetLanguage.IsEnabled = true;
    }

    private void SetStatus(string message)
    {
        if (closed) return;
        InterfaceLanguage.SetText(StatusText, message);
        UIElementAutomationPeer.FromElement(StatusText)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private async void OnTranslate(object sender, RoutedEventArgs e) => await RunAsync(false);
    private async void OnInstall(object sender, RoutedEventArgs e) => await RunAsync(true);
    private void OnCancel(object sender, RoutedEventArgs e) => active?.Cancel();

    private void OnCopy(object sender, RoutedEventArgs e)
    {
        try { Clipboard.SetText(OutputText.Text); SetStatus("译文已复制。"); }
        catch (System.Runtime.InteropServices.ExternalException) { SetStatus("剪贴板暂时不可用。"); }
    }

    private async Task RunAsync(bool install)
    {
        if (!ready || closed || active != null) return;
        var input = InputText.Text.Trim();
        var source = (string)SourceLanguage.SelectedValue;
        var target = (string)TargetLanguage.SelectedValue;
        if ((!install || source == "auto") && input.Length == 0)
        {
            SetStatus(install ? "请选择原文语言，或先输入原文。" : "请输入要翻译的文字。");
            return;
        }
        if (source == "auto") source = NativeTranslation.DetectLanguage(input);
        if (source == target)
        {
            SetStatus("原文和目标语言不能相同。");
            return;
        }

        using var request = new CancellationTokenSource();
        active = request;
        TranslateButton.IsEnabled = InstallButton.IsEnabled = SourceLanguage.IsEnabled =
            TargetLanguage.IsEnabled = CopyButton.IsEnabled = false;
        InputText.IsReadOnly = true;
        CancelButton.IsEnabled = true;
        SetStatus(install ? "正在下载并校验模型。安装完成后可离线使用。" : "正在本地翻译…");
        try
        {
            var translation = await translator.RunAsync(source, target, install ? "" : input, install, request.Token);
            request.Token.ThrowIfCancellationRequested();
            if (closed) return;
            if (!install) OutputText.Text = translation;
            SetStatus(install ? "模型已安装，可以离线翻译。" : "翻译完成。");
        }
        catch (OperationCanceledException) { if (!closed) SetStatus("任务已取消。"); }
        catch (Exception error)
        {
            if (closed) return;
            System.Diagnostics.Trace.TraceWarning($"Offline translation operation failed: {error.GetType().Name}");
            var fallback = install ? "无法安装离线翻译模型。" : "离线翻译失败。";
            SetStatus(InterfaceLanguage.KnownMessage(error.Message, fallback));
        }
        finally
        {
            active = null;
            if (!closed) ResetControls();
        }

        void ResetControls()
        {
            InputText.IsReadOnly = false;
            TranslateButton.IsEnabled = InstallButton.IsEnabled = SourceLanguage.IsEnabled = TargetLanguage.IsEnabled = true;
            CopyButton.IsEnabled = OutputText.Text.Length > 0;
            CancelButton.IsEnabled = false;
        }
    }
}
