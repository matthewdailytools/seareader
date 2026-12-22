using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Pipes;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class App : Application
{
    private readonly CancellationTokenSource closing = new();
    private Mutex? instance;
    private bool ownsInstance;

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        bool languageLoaded = false;
        try
        {
            string data = Path.GetFullPath(Environment.GetEnvironmentVariable("SEAREADER_DATA_DIR")
                ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "SeaReader-Windows"));
            string identity = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(data.ToUpperInvariant())))[..20];
            string channel = "SeaReader-" + identity;
            instance = new Mutex(true, @"Local\" + channel, out ownsInstance);
            var files = e.Args.Where(Path.IsPathFullyQualified).ToArray();
            if (!ownsInstance)
            {
                using var client = new NamedPipeClientStream(".", channel, PipeDirection.Out, PipeOptions.Asynchronous);
                using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(5));
                await client.ConnectAsync(timeout.Token);
                await JsonSerializer.SerializeAsync(client, files, cancellationToken: timeout.Token);
                Shutdown();
                return;
            }

            var store = new LibraryStore(data);
            await store.InitializeAsync();
            InterfaceLanguage.Apply(await store.GetPreferenceAsync(InterfaceLanguage.Preference));
            languageLoaded = true;
            var windows = new ReaderWindowManager(store);
            ShutdownMode = ShutdownMode.OnLastWindowClose;
            var resume = files.Length == 0 ? await ReadStartupBookAsync(store) : null;
            _ = ReceiveFilesAsync(channel, windows, Dispatcher, closing.Token);
            if (resume != null)
            {
                // The window manager already shows the library if opening the book fails.
                // Closing the reader during startup should let WPF exit normally.
                await windows.OpenReaderAsync(resume);
                return;
            }
            if (Dispatcher.HasShutdownStarted) return;

            var library = windows.ShowLibrary();
            if (files.Length > 0) await library.OpenFilesAsync(files);
        }
        catch (Exception error)
        {
            Trace.TraceError($"SeaReader could not start: {error}");
            var language = languageLoaded ? InterfaceLanguage.Current : CultureInfo.CurrentUICulture.TwoLetterISOLanguageName;
            MessageBox.Show(InterfaceLanguage.Text("SeaReader 无法启动，请重新打开应用。", language),
                "SeaReader", MessageBoxButton.OK, MessageBoxImage.Error);
            Shutdown(1);
        }
    }

    private static async Task<BookEntry?> ReadStartupBookAsync(LibraryStore store)
    {
        try
        {
            if (await store.GetPreferenceAsync(LibraryWorkflowSettings.StartupPreference) != LibraryWorkflowSettings.LastRead)
                return null;
            return (await store.ListAsync()).FirstOrDefault(entry => LibraryWorkflowSettings.CanContinue(entry, entry.ReadingState));
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException)
        {
            Trace.TraceWarning("SeaReader startup reading preference: {0}", error.Message);
            return null;
        }
    }

    private static async Task ReceiveFilesAsync(string channel, ReaderWindowManager windows, Dispatcher dispatcher,
        CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            try
            {
                await using var server = new NamedPipeServerStream(channel, PipeDirection.In, 1,
                    PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await server.WaitForConnectionAsync(token).ConfigureAwait(false);
                using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
                deadline.CancelAfter(TimeSpan.FromSeconds(5));
                var files = await JsonSerializer.DeserializeAsync<string[]>(server, cancellationToken: deadline.Token)
                    .ConfigureAwait(false);
                if (files is null) continue;
                await dispatcher.InvokeAsync(() =>
                {
                    var library = windows.ShowLibrary();
                    _ = library.OpenFilesAsync(files.Where(path => !string.IsNullOrEmpty(path) && Path.IsPathFullyQualified(path)));
                }, DispatcherPriority.Normal, token).Task.ConfigureAwait(false);
            }
            catch (OperationCanceledException) { }
            catch (IOException) { }
            catch (JsonException) { }
        }
    }

    protected override void OnExit(ExitEventArgs e)
    {
        closing.Cancel();
        if (ownsInstance) instance?.ReleaseMutex();
        instance?.Dispose();
        base.OnExit(e);
    }
}
