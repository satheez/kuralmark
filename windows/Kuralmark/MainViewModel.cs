using System.Diagnostics;
using System.Globalization;
using System.Windows;
using System.Windows.Input;
using Kuralmark.Core;
using Microsoft.Win32;

namespace Kuralmark;

/// <summary>One text-reading language in Settings, with its name in the current language.</summary>
public sealed class OcrChoiceItem(OcrChoice info, Loc loc) : Observable
{
    public OcrChoice Info { get; } = info;
    public string Name => loc[Info.Label];
    public void Refresh() => Raise(nameof(Name));
}

/// <summary>One voice in the picker, with its name in the current language.</summary>
public sealed class VoiceChoice(VoiceInfo info, Loc loc, Voices voices) : Observable
{
    public VoiceInfo Info { get; } = info;
    public string Name => loc[Info.Label];
    public string Detail => loc[Info.Detail];
    public bool IsReady => voices.IsReady(Info.Id);
    public string State => IsReady ? loc["settings.installed"] : loc["settings.notInstalled"];
    public void Refresh() { Raise(nameof(Name)); Raise(nameof(Detail)); Raise(nameof(IsReady)); Raise(nameof(State)); }
}

public sealed class MainViewModel : Observable
{
    readonly SharedFiles shared;
    readonly Player player = new();
    CancellationTokenSource? saveCancel;
    CancellationTokenSource? setupCancel;
    CancellationTokenSource? readCancel;
    List<Chunk> parts = [];

    public Loc L { get; }
    public AppSettings Settings { get; }
    public Voices Voices { get; }
    public TextRules Rules => shared.Text;
    public List<VoiceChoice> VoiceChoices { get; }
    public List<OcrChoiceItem> OcrChoices { get; }
    public string Version { get; } = typeof(App).Assembly.GetName().Version?.ToString(3) ?? "0.1.0";

    public MainViewModel(SharedFiles shared, AppSettings settings)
    {
        this.shared = shared;
        Settings = settings;
        L = new Loc(shared.Strings, settings.Language);
        Voices = new Voices(shared.Engine, AppPaths.Home);
        VoiceChoices = shared.Engine.Voices.Select(v => new VoiceChoice(v, L, Voices)).ToList();
        selectedVoice = VoiceChoices.FirstOrDefault(v => v.Info.Id == settings.Voice)
            ?? VoiceChoices.First(v => v.Info.Id == shared.Engine.DefaultVoice.Id);
        speed = TextRulesEngine.ClampSpeed(settings.Speed, shared.Text);
        OcrChoices = shared.Engine.Ocr.Choices.Select(c => new OcrChoiceItem(c, L)).ToList();
        selectedOcrChoice = OcrChoices.First(c => c.Info.Id == shared.Engine.Ocr.Choice(settings.OcrLanguage).Id);
        L.PropertyChanged += (_, _) => { foreach (var v in VoiceChoices) v.Refresh(); foreach (var c in OcrChoices) c.Refresh(); RaiseAll(); };
        player.PartStarted += i => Application.Current?.Dispatcher.BeginInvoke(() => OnPartStarted(i));
        player.Failed += e => Application.Current?.Dispatcher.BeginInvoke(() => { Error = L.T("error.synth", ("error", e.Message)); StopPlaying(); });

        OpenCommand = new Command(Open, () => !IsReading);
        CancelReadingCommand = new Command(() => readCancel?.Cancel(), () => IsReading);
        PasteCommand = new Command(() => { if (Clipboard.ContainsText()) Text = Clipboard.GetText(); });
        ClearCommand = new Command(() => Text = "", () => Text.Length > 0);
        PlayCommand = new Command(PlayOrPause, () => VoiceReady && !IsSaving);
        StopCommand = new Command(StopPlaying, () => player.IsActive);
        SaveMp3Command = new Command(() => _ = Save(true), () => VoiceReady && !IsSaving);
        SaveWavCommand = new Command(() => _ = Save(false), () => VoiceReady && !IsSaving);
        CancelSaveCommand = new Command(() => saveCancel?.Cancel(), () => IsSaving);
        ShowSavedCommand = new Command(() => { if (File.Exists(LastSaved)) Process.Start("explorer.exe", $"/select,\"{LastSaved}\""); });
        DownloadCommand = new Command(() => _ = Download(), () => !IsDownloading);
        SettingsCommand = new Command(() => new SettingsWindow { DataContext = this, Owner = Application.Current.MainWindow }.ShowDialog());
        OpenFolderCommand = new Command(() => Process.Start("explorer.exe", $"\"{AppPaths.Ensure(AppPaths.Home)}\""));
        RemoveVoiceCommand = new Command(p => _ = RemoveVoice(p as VoiceChoice));
        DownloadVoiceCommand = new Command(p => { if (p is VoiceChoice v) { SelectedVoice = v; _ = Download(); } });
    }

    public ICommand OpenCommand { get; }
    public ICommand CancelReadingCommand { get; }
    public ICommand PasteCommand { get; }
    public ICommand ClearCommand { get; }
    public ICommand PlayCommand { get; }
    public ICommand StopCommand { get; }
    public ICommand SaveMp3Command { get; }
    public ICommand SaveWavCommand { get; }
    public ICommand CancelSaveCommand { get; }
    public ICommand ShowSavedCommand { get; }
    public ICommand DownloadCommand { get; }
    public ICommand SettingsCommand { get; }
    public ICommand OpenFolderCommand { get; }
    public ICommand RemoveVoiceCommand { get; }
    public ICommand DownloadVoiceCommand { get; }

    void RaiseAll()
    {
        foreach (var name in new[] { nameof(CountText), nameof(SpeedLabel), nameof(PlayLabel), nameof(SetupBody),
                                     nameof(VoiceMissing), nameof(Status), nameof(IsTamil), nameof(IsEnglish) })
            Raise(name);
    }

    // ---- Text

    string text = "";
    public string Text
    {
        get => text;
        set { if (Set(ref text, value ?? "")) { Raise(nameof(CountText)); Error = ""; Notice = ""; } }
    }

    /// <summary>A note under the editor that isn't an error, like where read text came from.</summary>
    string notice = "";
    public string Notice { get => notice; set => Set(ref notice, value); }

    public string CountText
    {
        get
        {
            var seconds = TextRulesEngine.EstimateSeconds(Text, Speed, Rules);
            var time = seconds < 60 ? L.T("time.seconds", ("n", seconds.ToString(CultureInfo.InvariantCulture)))
                                    : L.T("time.minutes", ("n", Math.Ceiling(seconds / 60.0).ToString(CultureInfo.InvariantCulture)));
            return L.T("editor.count", ("chars", TextRulesEngine.Length(Text).ToString("N0", CultureInfo.CurrentCulture)), ("time", time));
        }
    }

    void Open()
    {
        var patterns = "*.txt;*.md;*.markdown;" + PageReader.DialogPattern;
        var dialog = new OpenFileDialog { Filter = $"{L["editor.kinds"]} ({patterns})|{patterns}|All files (*.*)|*.*" };
        if (dialog.ShowDialog() != true) return;
        OpenPath(dialog.FileName);
    }

    /// <summary>Opens a text file into the editor, or reads the text in a picture or PDF.</summary>
    public void OpenPath(string path)
    {
        if (PageReader.CanRead(path)) { _ = ReadText(path); return; }
        try { Text = File.ReadAllText(path); }
        catch (Exception e) { Error = L.T("error.open", ("error", e.Message)); }
    }

    // ---- Text from pictures and PDFs

    OcrChoiceItem selectedOcrChoice;
    public OcrChoiceItem SelectedOcrChoice
    {
        get => selectedOcrChoice;
        set
        {
            if (value == null || !Set(ref selectedOcrChoice, value)) return;
            Settings.OcrLanguage = value.Info.Id;
            Settings.Save();
        }
    }

    bool isReading;
    public bool IsReading { get => isReading; set { if (Set(ref isReading, value)) CommandManager.InvalidateRequerySuggested(); } }
    string readingStatus = "";
    public string ReadingStatus { get => readingStatus; set => Set(ref readingStatus, value); }
    double? readingFraction;
    public double ReadingPercent => (readingFraction ?? 0) * 100;
    public bool ReadingIndeterminate => readingFraction == null;

    void SetReadingFraction(double? f)
    {
        readingFraction = f;
        Raise(nameof(ReadingPercent));
        Raise(nameof(ReadingIndeterminate));
    }

    async Task ReadText(string path)
    {
        if (IsReading) return;
        if (player.IsActive) StopPlaying();
        var name = Path.GetFileName(path);
        var ocr = shared.Engine.Ocr;
        var choice = SelectedOcrChoice.Info;
        Error = "";
        Notice = "";
        IsReading = true;
        SetReadingFraction(null);
        ReadingStatus = L.T("ocr.reading", ("name", name));
        readCancel = new CancellationTokenSource();
        var ct = readCancel.Token;
        try
        {
            if (!Voices.Installer.OcrReady(choice))
            {
                var download = new Progress<InstallProgress>(p =>
                {
                    SetReadingFraction(p.Fraction);
                    ReadingStatus = L.T("setup.downloading", ("item", L["item.ocr"]),
                        ("percent", ((int)((p.Fraction ?? 0) * 100)).ToString(CultureInfo.InvariantCulture)));
                });
                await Voices.Installer.InstallOcr(choice, download, ct);
                SetReadingFraction(null);
                ReadingStatus = L.T("ocr.reading", ("name", name));
            }
            var pages = new Progress<(int Page, int Pages)>(p =>
            {
                if (p.Pages < 2) return;
                SetReadingFraction((double)p.Page / p.Pages);
                ReadingStatus = L.T("ocr.page", ("current", (p.Page + 1).ToString(CultureInfo.InvariantCulture)),
                                    ("total", p.Pages.ToString(CultureInfo.InvariantCulture)), ("name", name));
            });
            var folder = Voices.Installer.OcrFolder;
            var read = await Task.Run(async () =>
            {
                TextRecognizer.Load(PageReader.Library);
                using var reader = new TextRecognizer(folder, choice.Id);
                return await PageReader.Read(path, ocr, reader, pages, ct);
            }, ct);
            if (read.Length == 0) { Error = L.T("ocr.nothing", ("name", name)); return; }
            Text = read;
            Notice = RecognizedText.SinhalaOnly(read) ? L["ocr.sinhala"] : L.T("ocr.done", ("name", name));
        }
        catch (OperationCanceledException) { }
        catch (Exception e)
        {
            var message = e is DllNotFoundException ? L.T("ocr.runtime") : e.Message;
            Error = L.T("error.ocr", ("name", name), ("error", message));
        }
        finally
        {
            IsReading = false;
            ReadingStatus = "";
            readCancel = null;
        }
    }

    // ---- Voice and speed

    VoiceChoice selectedVoice;
    public VoiceChoice SelectedVoice
    {
        get => selectedVoice;
        set
        {
            if (value == null || !Set(ref selectedVoice, value)) return;
            Settings.Voice = value.Info.Id;
            Settings.Save();
            RaiseVoiceState();
        }
    }

    public bool VoiceReady => Voices.IsReady(SelectedVoice.Info.Id);
    public bool NeedsSetup => !AnyVoiceReady;
    public bool AnyVoiceReady => Voices.Installer.EspeakReady && VoiceChoices.Any(v => Voices.Installer.VoiceReady(v.Info.Id));
    public bool NeedsVoice => !VoiceReady && AnyVoiceReady;
    public string SetupBody => L.T("setup.body", ("size", Voices.Installer.MegabytesNeeded(SelectedVoice.Info).ToString(CultureInfo.InvariantCulture)));
    public string VoiceMissing => L.T("voice.missing", ("size", Voices.Installer.MegabytesNeeded(SelectedVoice.Info).ToString(CultureInfo.InvariantCulture)));

    void RaiseVoiceState()
    {
        foreach (var name in new[] { nameof(VoiceReady), nameof(NeedsSetup), nameof(AnyVoiceReady), nameof(NeedsVoice),
                                     nameof(SetupBody), nameof(VoiceMissing) })
            Raise(name);
        foreach (var v in VoiceChoices) v.Refresh();
        CommandManager.InvalidateRequerySuggested();
    }

    double speed;
    public double Speed
    {
        get => speed;
        set
        {
            if (!Set(ref speed, TextRulesEngine.ClampSpeed(value, Rules))) return;
            Raise(nameof(SpeedLabel));
            Raise(nameof(CountText));
            Settings.Speed = speed;
            Settings.Save();
        }
    }
    public string SpeedLabel => TextRulesEngine.SpeedLabel(Speed, Rules);

    // ---- Set-up

    bool isDownloading;
    public bool IsDownloading { get => isDownloading; set => Set(ref isDownloading, value); }
    double? downloadFraction;
    public double DownloadPercent => (downloadFraction ?? 0) * 100;
    public bool DownloadIndeterminate => downloadFraction == null;
    string downloadStatus = "";
    public string DownloadStatus { get => downloadStatus; set => Set(ref downloadStatus, value); }

    async Task Download()
    {
        if (IsDownloading) return;
        IsDownloading = true;
        Error = "";
        setupCancel = new CancellationTokenSource();
        var progress = new Progress<InstallProgress>(p =>
        {
            downloadFraction = p.Fraction;
            Raise(nameof(DownloadPercent));
            Raise(nameof(DownloadIndeterminate));
            DownloadStatus = p.Item == "prepare"
                ? L["setup.preparing"]
                : L.T("setup.downloading", ("item", L["item." + p.Item]),
                      ("percent", ((int)((p.Fraction ?? 0) * 100)).ToString(CultureInfo.InvariantCulture)));
        });
        try
        {
            await Voices.Install(SelectedVoice.Info, progress, setupCancel.Token);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            Error = L.T("setup.failed", ("error", e.Message));
        }
        catch (OperationCanceledException) { }
        finally
        {
            IsDownloading = false;
            DownloadStatus = "";
            RaiseVoiceState();
        }
    }

    async Task RemoveVoice(VoiceChoice? v)
    {
        if (v == null) return;
        if (player.IsActive) StopPlaying();
        await Voices.Remove(v.Info.Id);
        RaiseVoiceState();
    }

    // ---- Playing

    bool isPlaying, isPaused;
    public bool IsPlaying { get => isPlaying; set { if (Set(ref isPlaying, value)) Raise(nameof(PlayLabel)); } }
    public bool IsPaused { get => isPaused; set { if (Set(ref isPaused, value)) Raise(nameof(PlayLabel)); } }
    public string PlayLabel => IsPlaying ? L["play.pause"] : IsPaused ? L["play.resume"] : L["play.play"];
    public string PlayGlyph => IsPlaying ? "\uE769" : "\uE768";

    string status = "";
    public string Status { get => status; set => Set(ref status, value); }
    string currentPart = "";
    public string CurrentPart { get => currentPart; set => Set(ref currentPart, value); }
    double partFraction;
    public double PartFraction { get => partFraction; set => Set(ref partFraction, value); }

    string error = "";
    public string Error { get => error; set { if (Set(ref error, value) && value.Length > 0) Notice = ""; } }

    async void PlayOrPause()
    {
        if (player.IsPlaying) { player.Pause(); IsPlaying = false; IsPaused = true; Raise(nameof(PlayGlyph)); return; }
        if (player.IsPaused) { player.Resume(); IsPlaying = true; IsPaused = false; Raise(nameof(PlayGlyph)); return; }
        if (RecognizedText.SinhalaOnly(Text)) { Error = L["ocr.sinhala"]; return; }
        parts = TextRulesEngine.Chunks(Text, Rules);
        if (parts.Count == 0) { Error = Text.Trim().Length == 0 ? L["error.empty"] : L["error.noLetters"]; return; }
        Error = "";
        Status = L["play.preparing"];
        IsPlaying = true;
        Raise(nameof(PlayGlyph));
        try
        {
            var speaker = await Voices.Get(SelectedVoice.Info.Id);
            if (!IsPlaying) return;
            player.Start(speaker, parts, () => Speed);
        }
        catch (Exception e)
        {
            Error = L.T("error.engine", ("error", e.Message));
            StopPlaying();
        }
    }

    void OnPartStarted(int i)
    {
        if (i < 0)
        {
            StopPlaying();
            Status = L["play.done"];
            return;
        }
        if (i >= parts.Count) return;
        Status = L.T("play.progress", ("current", (i + 1).ToString(CultureInfo.InvariantCulture)),
                     ("total", parts.Count.ToString(CultureInfo.InvariantCulture)));
        CurrentPart = parts[i].Text;
        PartFraction = (i + 1) * 100.0 / parts.Count;
    }

    void StopPlaying()
    {
        player.Stop();
        IsPlaying = false;
        IsPaused = false;
        Raise(nameof(PlayGlyph));
        Status = "";
        CurrentPart = "";
        PartFraction = 0;
        CommandManager.InvalidateRequerySuggested();
    }

    // ---- Saving

    bool isSaving;
    public bool IsSaving { get => isSaving; set => Set(ref isSaving, value); }
    double saveFraction;
    public double SaveFraction { get => saveFraction; set => Set(ref saveFraction, value); }
    string saveStatus = "";
    public string SaveStatus { get => saveStatus; set => Set(ref saveStatus, value); }
    string lastSaved = "";
    public string LastSaved { get => lastSaved; set => Set(ref lastSaved, value); }

    async Task Save(bool mp3)
    {
        if (RecognizedText.SinhalaOnly(Text)) { Error = L["ocr.sinhala"]; return; }
        var chunks = TextRulesEngine.Chunks(Text, Rules);
        if (chunks.Count == 0) { Error = Text.Trim().Length == 0 ? L["error.empty"] : L["error.noLetters"]; return; }
        var ext = mp3 ? "mp3" : "wav";
        var dialog = new SaveFileDialog
        {
            FileName = TextRulesEngine.SuggestFileName(Text, Rules) + "." + ext,
            DefaultExt = ext,
            Filter = mp3 ? "MP3 (*.mp3)|*.mp3" : "WAV (*.wav)|*.wav",
            InitialDirectory = Directory.Exists(Settings.SaveFolder) ? Settings.SaveFolder
                : Environment.GetFolderPath(Environment.SpecialFolder.MyMusic),
        };
        if (dialog.ShowDialog() != true) return;
        var path = dialog.FileName;
        Settings.SaveFolder = Path.GetDirectoryName(path) ?? "";
        Settings.Save();

        if (player.IsActive) StopPlaying();
        IsSaving = true;
        Error = "";
        LastSaved = "";
        saveCancel = new CancellationTokenSource();
        var progress = new Progress<(int Done, int Total)>(p =>
        {
            SaveFraction = p.Total == 0 ? 0 : p.Done * 100.0 / p.Total;
            SaveStatus = p.Done < p.Total
                ? L.T("save.progress", ("current", (p.Done + 1).ToString(CultureInfo.InvariantCulture)),
                      ("total", p.Total.ToString(CultureInfo.InvariantCulture)))
                : mp3 ? L["save.encoding"] : "";
        });
        try
        {
            var speaker = await Voices.Get(SelectedVoice.Info.Id);
            await Exporter.Save(speaker, chunks, Speed, path, mp3, progress, saveCancel.Token);
            LastSaved = path;
            SaveStatus = L.T("save.done", ("name", Path.GetFileName(path)));
        }
        catch (OperationCanceledException) { SaveStatus = ""; }
        catch (Exporter.Mp3UnavailableException) { Error = L["error.mp3Windows"]; SaveStatus = ""; }
        catch (Exception e) { Error = L.T("error.save", ("error", e.Message)); SaveStatus = ""; }
        finally
        {
            IsSaving = false;
            SaveFraction = 0;
            CommandManager.InvalidateRequerySuggested();
        }
    }

    // ---- Language

    public bool IsEnglish { get => L.Language == "en"; set { if (value) SetLanguage("en"); } }
    public bool IsTamil { get => L.Language == "ta"; set { if (value) SetLanguage("ta"); } }

    void SetLanguage(string language)
    {
        Settings.Language = language;
        Settings.Save();
        L.SetLanguage(language);
    }

    public void Shutdown()
    {
        player.Dispose();
        setupCancel?.Cancel();
        saveCancel?.Cancel();
        readCancel?.Cancel();
        Voices.Dispose();
    }
}
