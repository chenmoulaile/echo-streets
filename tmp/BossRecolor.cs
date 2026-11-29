// Recolor boss frames: hue-replace the navy mask pixels of srcPrefix frames into a
// target color, keep luminance ordering, copy everything else verbatim.
// boss_roster bundle (audit section 5.3). Pure ASCII, System.Drawing only.
// Navy mask: luminance < 100 and b > r + 18 (same family as the GUN_LUT navy test).
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public class BossRecolor
{
    static bool IsNavy(int r, int g, int b)
    {
        int lum = (int)(r * 0.299 + g * 0.587 + b * 0.114);
        return lum < 100 && b > r + 18;
    }

    // Map a navy pixel to the target hue while preserving its luminance rank.
    // We keep the pixel's own luminance and apply the target color's chroma.
    static int[] Remap(int r, int g, int b, int tr, int tg, int tb)
    {
        int lum = (int)(r * 0.299 + g * 0.587 + b * 0.114);
        int tlum = (int)(tr * 0.299 + tg * 0.587 + tb * 0.114);
        if (tlum < 1) tlum = 1;
        double scale = (double)lum / tlum;
        int nr = (int)Math.Max(0, Math.Min(255, tr * scale));
        int ng = (int)Math.Max(0, Math.Min(255, tg * scale));
        int nb = (int)Math.Max(0, Math.Min(255, tb * scale));
        return new int[] { nr, ng, nb };
    }

    static readonly string[] States = { "idle_0", "idle_1", "idle_2", "idle_3",
        "hurt_0", "hurt_1", "death_0", "death_1", "death_2", "death_3", "death_4" };

    // framesDir, srcPrefix, dstPrefix, target r,g,b. Writes 11 recolored frames.
    public static string Run(string framesDir, string srcPrefix, string dstPrefix, int r, int g, int b)
    {
        var report = new System.Text.StringBuilder();
        foreach (var st in States)
        {
            string src = System.IO.Path.Combine(framesDir, srcPrefix + "_" + st + ".png");
            string dst = System.IO.Path.Combine(framesDir, dstPrefix + "_" + st + ".png");
            using (var srcBmp = new Bitmap(src))
            using (var bmp = new Bitmap(srcBmp.Width, srcBmp.Height, PixelFormat.Format32bppArgb))
            {
                var rect = new Rectangle(0, 0, bmp.Width, bmp.Height);
                var data = bmp.LockBits(rect, ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                var raw = new byte[bmp.Width * bmp.Height * 4];
                for (int y = 0; y < bmp.Height; y++)
                {
                    for (int x = 0; x < bmp.Width; x++)
                    {
                        int si = (y * bmp.Width + x) * 4;
                        int pr = srcBmp.GetPixel(x, y).R;
                        int pg = srcBmp.GetPixel(x, y).G;
                        int pb = srcBmp.GetPixel(x, y).B;
                        int pa = srcBmp.GetPixel(x, y).A;
                        int rr = pr, gg = pg, bb = pb;
                        if (pa > 0 && IsNavy(pr, pg, pb))
                        {
                            var m = Remap(pr, pg, pb, r, g, b);
                            rr = m[0]; gg = m[1]; bb = m[2];
                        }
                        raw[si + 0] = (byte)bb;
                        raw[si + 1] = (byte)gg;
                        raw[si + 2] = (byte)rr;
                        raw[si + 3] = (byte)pa;
                    }
                }
                Marshal.Copy(raw, 0, data.Scan0, raw.Length);
                bmp.UnlockBits(data);
                bmp.Save(dst, ImageFormat.Png);
            }
            report.Append("wrote " + dst + "\n");
        }
        return report.ToString();
    }
}