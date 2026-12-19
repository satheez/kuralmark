using System.Runtime.InteropServices;

namespace Kuralmark.Core;

/// <summary>Reads text in pictures with Tesseract (tesseract50.dll, built into the app's ocr folder), using the
/// language data that the Installer downloads. One instance reads one page at a time.</summary>
public sealed unsafe class TextRecognizer : IDisposable
{
    static readonly object Gate = new();
    static nint library;
    static delegate* unmanaged[Cdecl]<nint> create;
    static delegate* unmanaged[Cdecl]<nint, void> delete;
    static delegate* unmanaged[Cdecl]<nint, byte*, byte*, int> init3;
    static delegate* unmanaged[Cdecl]<nint, byte*, byte*, int> setVariable;
    static delegate* unmanaged[Cdecl]<nint, byte*, int, int, int, int, void> setImage;
    static delegate* unmanaged[Cdecl]<nint, int, void> setResolution;
    static delegate* unmanaged[Cdecl]<nint, byte*> getText;
    static delegate* unmanaged[Cdecl]<byte*, void> deleteText;
    static delegate* unmanaged[Cdecl]<nint, void> clear;
    static delegate* unmanaged[Cdecl]<nint, void> end;
    static delegate* unmanaged[Cdecl]<byte*> version;

    /// <summary>Opens tesseract50.dll (its leptonica DLL sits next to it). Safe to call more than once.</summary>
    public static void Load(string dllPath)
    {
        lock (Gate)
        {
            if (library != 0) return;
            if (!File.Exists(dllPath)) throw new FileNotFoundException("The text-reading library isn't in this copy of Kuralmark.", dllPath);
            var lib = NativeLibrary.Load(dllPath);
            nint Get(string name) => NativeLibrary.GetExport(lib, name);
            create = (delegate* unmanaged[Cdecl]<nint>)Get("TessBaseAPICreate");
            delete = (delegate* unmanaged[Cdecl]<nint, void>)Get("TessBaseAPIDelete");
            init3 = (delegate* unmanaged[Cdecl]<nint, byte*, byte*, int>)Get("TessBaseAPIInit3");
            setVariable = (delegate* unmanaged[Cdecl]<nint, byte*, byte*, int>)Get("TessBaseAPISetVariable");
            setImage = (delegate* unmanaged[Cdecl]<nint, byte*, int, int, int, int, void>)Get("TessBaseAPISetImage");
            setResolution = (delegate* unmanaged[Cdecl]<nint, int, void>)Get("TessBaseAPISetSourceResolution");
            getText = (delegate* unmanaged[Cdecl]<nint, byte*>)Get("TessBaseAPIGetUTF8Text");
            deleteText = (delegate* unmanaged[Cdecl]<byte*, void>)Get("TessDeleteText");
            clear = (delegate* unmanaged[Cdecl]<nint, void>)Get("TessBaseAPIClear");
            end = (delegate* unmanaged[Cdecl]<nint, void>)Get("TessBaseAPIEnd");
            version = (delegate* unmanaged[Cdecl]<byte*>)Get("TessVersion");
            library = lib;
        }
    }

    public static string Version => library == 0 ? "" : Marshal.PtrToStringUTF8((nint)version()) ?? "";

    nint api;

    /// <summary>A reader for <paramref name="languages"/> (like "tam+eng"), with the .traineddata files in
    /// <paramref name="dataFolder"/>.</summary>
    public TextRecognizer(string dataFolder, string languages)
    {
        if (library == 0) throw new InvalidOperationException("The text-reading library isn't loaded.");
        api = create();
        var folder = NativePath.For(dataFolder);
        if (!folder.EndsWith(Path.DirectorySeparatorChar)) folder += Path.DirectorySeparatorChar;
        int result;
        fixed (byte* path = Utf8(folder))
        fixed (byte* lang = Utf8(languages))
            result = init3(api, path, lang);
        if (result != 0)
        {
            delete(api);
            api = 0;
            throw new InvalidDataException($"The text-reading data for {languages} couldn't be loaded.");
        }
        fixed (byte* name = Utf8("debug_file"))
        fixed (byte* value = Utf8("NUL"))
            setVariable(api, name, value);
    }

    static byte[] Utf8(string s) => System.Text.Encoding.UTF8.GetBytes(s + "\0");

    /// <summary>The text in one page of 8-bit grey pixels, as Tesseract gives it (see RecognizedText.Clean).</summary>
    public string Read(byte[] grey, int width, int height, int stride, int dpi)
    {
        ObjectDisposedException.ThrowIf(api == 0, this);
        if (width <= 0 || height <= 0 || grey.Length < stride * height) throw new ArgumentException("The page has no pixels.");
        fixed (byte* pixels = grey)
        {
            setImage(api, pixels, width, height, 1, stride);
            setResolution(api, dpi > 0 ? dpi : 300);
            var text = getText(api);
            try { return text == null ? "" : Marshal.PtrToStringUTF8((nint)text) ?? ""; }
            finally
            {
                if (text != null) deleteText(text);
                clear(api);
            }
        }
    }

    public void Dispose()
    {
        if (api == 0) return;
        end(api);
        delete(api);
        api = 0;
    }
}
