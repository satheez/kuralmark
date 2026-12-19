using System.Windows.Media;
using System.Windows.Media.Imaging;
using Kuralmark.Core;
using Windows.Data.Pdf;
using Windows.Storage;
using Windows.Storage.Streams;

namespace Kuralmark;

/// <summary>Reads the text in a picture or a PDF: turns each page into grey pixels on white, at the reading
/// resolution, and hands it to Tesseract (TextRecognizer).</summary>
public static class PageReader
{
    static readonly string[] PictureTypes = [".png", ".jpg", ".jpeg", ".tif", ".tiff", ".bmp", ".gif", ".webp", ".heic", ".heif", ".jfif"];

    /// <summary>The file types for the Open dialog, after the text ones.</summary>
    public static string DialogPattern => string.Join(";", PictureTypes.Append(".pdf").Select(t => "*" + t));

    public static bool CanRead(string path)
    {
        var ext = Path.GetExtension(path).ToLowerInvariant();
        return ext == ".pdf" || PictureTypes.Contains(ext);
    }

    /// <summary>tesseract50.dll and leptonica, in the ocr folder next to Kuralmark.exe.</summary>
    public static string Library => Path.Combine(AppContext.BaseDirectory, "ocr", "tesseract50.dll");

    /// <summary>The text of every page, tidied (RecognizedText.JoinPages). Stops between pages when cancelled.</summary>
    public static async Task<string> Read(string path, OcrInfo ocr, TextRecognizer reader, IProgress<(int Page, int Pages)>? progress,
                                          CancellationToken ct)
    {
        var pages = new List<string>();
        if (Path.GetExtension(path).Equals(".pdf", StringComparison.OrdinalIgnoreCase))
        {
            var file = await StorageFile.GetFileFromPathAsync(Path.GetFullPath(path));
            PdfDocument document;
            try { document = await PdfDocument.LoadFromFileAsync(file); }
            catch (Exception e) when ((uint)e.HResult == 0x8007052B) // a wrong password, which means it needs one
            {
                throw new InvalidDataException("This PDF is locked with a password.");
            }
            for (uint i = 0; i < document.PageCount; i++)
            {
                ct.ThrowIfCancellationRequested();
                progress?.Report(((int)i, (int)document.PageCount));
                using var page = document.GetPage(i);
                var grey = await Render(page, ocr);
                pages.Add(reader.Read(grey.Pixels, grey.Width, grey.Height, grey.Width, grey.Dpi));
            }
        }
        else
        {
            BitmapDecoder decoder;
            using (var stream = File.OpenRead(path))
                decoder = BitmapDecoder.Create(stream, BitmapCreateOptions.PreservePixelFormat | BitmapCreateOptions.IgnoreColorProfile,
                                               BitmapCacheOption.OnLoad);
            // A TIFF can hold several scanned pages; other pictures are read once.
            var count = decoder is TiffBitmapDecoder ? decoder.Frames.Count : 1;
            for (var i = 0; i < count; i++)
            {
                ct.ThrowIfCancellationRequested();
                progress?.Report((i, count));
                var grey = Picture(decoder.Frames[i], ocr);
                pages.Add(reader.Read(grey.Pixels, grey.Width, grey.Height, grey.Width, grey.Dpi));
            }
        }
        return RecognizedText.JoinPages(pages);
    }

    public sealed record Grey(byte[] Pixels, int Width, int Height, int Dpi);

    /// <summary>A PDF page drawn on white at the reading resolution (or smaller for a very large page).</summary>
    static async Task<Grey> Render(PdfPage page, OcrInfo ocr)
    {
        // The page size is in device-independent pixels, 96 to the inch.
        var scale = ocr.Dpi / 96.0;
        var longest = Math.Max(page.Size.Width, page.Size.Height) * scale;
        if (longest > ocr.MaxSide) scale *= ocr.MaxSide / longest;
        using var stream = new InMemoryRandomAccessStream();
        await page.RenderToStreamAsync(stream, new PdfPageRenderOptions
        {
            DestinationWidth = (uint)Math.Max(1, Math.Round(page.Size.Width * scale)),
            BackgroundColor = Windows.UI.Color.FromArgb(255, 255, 255, 255),
        });
        stream.Seek(0);
        var decoder = BitmapDecoder.Create(stream.AsStream(), BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
        return ToGrey(decoder.Frames[0], (int)Math.Round(scale * 96));
    }

    /// <summary>One frame of a picture, turned the right way up (as a camera recorded it) and made smaller if huge.</summary>
    static Grey Picture(BitmapFrame frame, OcrInfo ocr)
    {
        BitmapSource source = frame;
        var turn = Orientation(frame) switch { 3 => 180, 6 => 90, 8 => 270, _ => 0 };
        if (turn != 0) source = new TransformedBitmap(source, new RotateTransform(turn));
        var longest = Math.Max(source.PixelWidth, source.PixelHeight);
        if (longest > ocr.MaxSide)
        {
            var s = (double)ocr.MaxSide / longest;
            source = new TransformedBitmap(source, new ScaleTransform(s, s));
        }
        // Pictures often say 96 dpi whatever they hold; Tesseract does better with its usual guess then.
        var dpi = frame.DpiX >= 150 ? (int)Math.Round(frame.DpiX) : ocr.Dpi;
        return ToGrey(source, dpi);
    }

    static int Orientation(BitmapFrame frame)
    {
        try { return frame.Metadata is BitmapMetadata m && m.GetQuery("System.Photo.Orientation") is ushort o ? o : 1; }
        catch (Exception) { return 1; }
    }

    /// <summary>8-bit grey on white: see-through parts of a picture count as white paper.</summary>
    static Grey ToGrey(BitmapSource source, int dpi)
    {
        var bgra = new FormatConvertedBitmap(source, PixelFormats.Bgra32, null, 0);
        int w = bgra.PixelWidth, h = bgra.PixelHeight, stride = w * 4;
        var pixels = new byte[stride * h];
        bgra.CopyPixels(pixels, stride, 0);
        var grey = new byte[w * h];
        for (int i = 0, j = 0; j < grey.Length; i += 4, j++)
        {
            var a = pixels[i + 3] / 255.0;
            var y = 0.114 * pixels[i] + 0.587 * pixels[i + 1] + 0.299 * pixels[i + 2];
            grey[j] = (byte)Math.Round(y * a + 255 * (1 - a));
        }
        return new Grey(grey, w, h, dpi);
    }
}
