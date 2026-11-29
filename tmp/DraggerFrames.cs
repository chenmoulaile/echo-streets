// Dragger source art -> 96x96 pixel sprite + 30 animation frames.
// Source preference: the AI-generated crawler from the ModelScope Qwen-Image MCP
// endpoint (tmp/gen/dragger/qwen_attempt1.png, 2048x2048, magenta background);
// fallback: the root zombie_dragger.png (512x512).
// Pipeline: chroma-key magenta -> despill -> keep largest connected component
//   (drops the stray ground-shadow dashes the generator drew) -> square bbox with
//   feet on the bottom edge -> area-average downsample to 96x96 -> k-means 32
//   palette -> binary alpha -> assets/sprites/zombie_dragger.png
//   -> 30 frames by integer pixel shifts only (no rotation, no resampling):
//   idle 4 / walk 6 / run 6 / attack 3 / grab 4 / hurt 2 / death 5
//   (counts match zombie_sprite.gd ANIMS) into assets/sprites/zombie_frames/.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public class DraggerFrames
{
    static bool IsMagenta(int r, int g, int b)
    {
        return r > 140 && g < 125 && b > 100 && (r - g) > 80 && (b - g) > 45;
    }

    public static void Run()
    {
        string[] sources = {
            @"D:\mygame\tmp\gen\dragger\qwen_attempt1.png",
            @"D:\mygame\zombie_dragger.png",
        };
        string srcPath = null;
        foreach (string s in sources)
        {
            if (System.IO.File.Exists(s)) { srcPath = s; break; }
        }
        if (srcPath == null) { Console.WriteLine("DRAGGER ERR: no source art"); return; }
        Console.WriteLine("DRAGGER source: " + srcPath);

        int w, h;
        int[] rgb;
        bool[] op;
        Load(srcPath, out w, out h, out rgb, out op);
        Despill(rgb, op, w * h);
        KeepLargest(op, w, h);

        int x0, y0, x1, y1;
        if (!BBox(op, w, h, out x0, out y0, out x1, out y1))
        {
            Console.WriteLine("DRAGGER ERR: empty foreground");
            return;
        }
        int bw = x1 - x0 + 1;
        int bh = y1 - y0 + 1;
        Console.WriteLine("DRAGGER bbox " + bw + "x" + bh + " at (" + x0 + "," + y0 + ")");

        // Downsample into a 96x96 canvas, content max-dim <= 92, feet on row 95.
        double scale = 92.0 / Math.Max(bw, bh);
        int dw = Math.Max(1, (int)Math.Round(bw * scale));
        int dh = Math.Max(1, (int)Math.Round(bh * scale));
        int dx0 = (96 - dw) / 2;
        int dy0 = 96 - dh;
        byte[] outRgb = new byte[96 * 96 * 3];
        bool[] outOp = new bool[96 * 96];
        for (int dy = 0; dy < dh; dy++)
        {
            int syA = y0 + (int)Math.Floor(dy / scale);
            int syB = y0 + (int)Math.Ceiling((dy + 1) / scale);
            if (syB <= syA) syB = syA + 1;
            for (int dx = 0; dx < dw; dx++)
            {
                int sxA = x0 + (int)Math.Floor(dx / scale);
                int sxB = x0 + (int)Math.Ceiling((dx + 1) / scale);
                if (sxB <= sxA) sxB = sxA + 1;
                long r = 0, g = 0, b = 0;
                int cnt = 0, tot = 0;
                for (int sy = syA; sy < syB && sy < h; sy++)
                    for (int sx = sxA; sx < sxB && sx < w; sx++)
                    {
                        int si = sy * w + sx;
                        tot++;
                        if (!op[si]) continue;
                        r += (rgb[si] >> 16) & 0xFF;
                        g += (rgb[si] >> 8) & 0xFF;
                        b += rgb[si] & 0xFF;
                        cnt++;
                    }
                if (tot == 0 || cnt * 10 < tot * 4) continue;
                int di = (dy0 + dy) * 96 + (dx0 + dx);
                outOp[di] = true;
                outRgb[di * 3] = (byte)(r / cnt);
                outRgb[di * 3 + 1] = (byte)(g / cnt);
                outRgb[di * 3 + 2] = (byte)(b / cnt);
            }
        }

        int[][] palette = KMeans(outRgb, outOp, 32);
        ApplyPalette(outRgb, outOp, palette);
        WritePng(@"D:\mygame\assets\sprites\zombie_dragger.png", outRgb, outOp);
        Console.WriteLine("DRAGGER sprite written (96x96)");

        // Frames: {dx, dy, darken%} per frame, integer shifts only.
        string[] states = { "idle", "walk", "run", "attack", "grab", "hurt", "death" };
        int[][][] frames = {
            new int[][] { new int[]{0,0,100}, new int[]{0,-1,100}, new int[]{0,0,100}, new int[]{0,-1,100} },
            new int[][] { new int[]{-2,1,100}, new int[]{-1,0,100}, new int[]{0,-1,100},
                          new int[]{1,0,100}, new int[]{2,1,100}, new int[]{1,0,100} },
            new int[][] { new int[]{-3,1,100}, new int[]{-1,1,100}, new int[]{1,0,100},
                          new int[]{3,-1,100}, new int[]{1,-1,100}, new int[]{-1,0,100} },
            new int[][] { new int[]{0,2,100}, new int[]{1,3,100}, new int[]{0,3,100} },
            new int[][] { new int[]{0,1,100}, new int[]{0,2,100}, new int[]{0,2,100}, new int[]{0,1,100} },
            new int[][] { new int[]{-2,0,100}, new int[]{2,0,100} },
            new int[][] { new int[]{0,0,85}, new int[]{0,1,72}, new int[]{0,2,58},
                          new int[]{0,4,45}, new int[]{0,5,35} },
        };
        int written = 0;
        for (int s = 0; s < states.Length; s++)
            for (int i = 0; i < frames[s].Length; i++)
            {
                WriteFrame(states[s], i, frames[s][i], outRgb, outOp);
                written++;
            }
        Console.WriteLine("DRAGGER frames written: " + written);
    }

    static void Load(string path, out int w, out int h, out int[] rgb, out bool[] op)
    {
        using (var src = new Bitmap(path))
        using (var bmp = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb))
        {
            using (var g = Graphics.FromImage(bmp)) g.DrawImage(src, 0, 0, src.Width, src.Height);
            w = bmp.Width;
            h = bmp.Height;
            var rect = new Rectangle(0, 0, w, h);
            var data = bmp.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            var raw = new byte[w * h * 4];
            Marshal.Copy(data.Scan0, raw, 0, raw.Length);
            bmp.UnlockBits(data);
            rgb = new int[w * h];
            op = new bool[w * h];
            for (int i = 0; i < w * h; i++)
            {
                int r = raw[i * 4 + 2];
                int g = raw[i * 4 + 1];
                int b = raw[i * 4 + 0];
                int a = raw[i * 4 + 3];
                if (a < 40 || IsMagenta(r, g, b)) { op[i] = false; rgb[i] = 0; }
                else { op[i] = true; rgb[i] = (r << 16) | (g << 8) | b; }
            }
        }
    }

    static void Despill(int[] rgb, bool[] op, int n)
    {
        for (int i = 0; i < n; i++)
        {
            if (!op[i]) continue;
            int r = (rgb[i] >> 16) & 0xFF;
            int g = (rgb[i] >> 8) & 0xFF;
            int b = rgb[i] & 0xFF;
            int excess = Math.Min(r - g, b - g);
            if (excess > 0)
            {
                r -= (int)(excess * 0.85);
                b -= (int)(excess * 0.85);
                if (r < 0) r = 0;
                if (b < 0) b = 0;
                rgb[i] = (r << 16) | (g << 8) | b;
            }
        }
    }

    static void KeepLargest(bool[] op, int w, int h)
    {
        var best = new bool[w * h];
        var seen = new bool[w * h];
        var stack = new Stack<int>();
        int bestCount = 0;
        for (int start = 0; start < w * h; start++)
        {
            if (!op[start] || seen[start]) continue;
            var comp = new List<int>();
            stack.Push(start);
            seen[start] = true;
            while (stack.Count > 0)
            {
                int p = stack.Pop();
                comp.Add(p);
                int px = p % w;
                int py = p / w;
                if (px > 0 && op[p - 1] && !seen[p - 1]) { seen[p - 1] = true; stack.Push(p - 1); }
                if (px < w - 1 && op[p + 1] && !seen[p + 1]) { seen[p + 1] = true; stack.Push(p + 1); }
                if (py > 0 && op[p - w] && !seen[p - w]) { seen[p - w] = true; stack.Push(p - w); }
                if (py < h - 1 && op[p + w] && !seen[p + w]) { seen[p + w] = true; stack.Push(p + w); }
            }
            if (comp.Count > bestCount)
            {
                bestCount = comp.Count;
                best = new bool[w * h];
                foreach (int p in comp) best[p] = true;
            }
        }
        for (int i = 0; i < w * h; i++) op[i] = best[i];
        Console.WriteLine("DRAGGER largest component: " + bestCount + " px");
    }

    static bool BBox(bool[] op, int w, int h, out int x0, out int y0, out int x1, out int y1)
    {
        x0 = -1; y0 = -1; x1 = -1; y1 = -1;
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++)
                if (op[y * w + x])
                {
                    if (x0 < 0 || x < x0) x0 = x;
                    if (x1 < 0 || x > x1) x1 = x;
                    if (y0 < 0 || y < y0) y0 = y;
                    if (y1 < 0 || y > y1) y1 = y;
                }
        return x0 >= 0;
    }

    static int[][] KMeans(byte[] rgb, bool[] op, int k)
    {
        var samples = new List<int>();
        int stride = Math.Max(1, (96 * 96) / 4000);
        for (int i = 0; i < 96 * 96; i += stride)
            if (op[i]) samples.Add(i);
        if (samples.Count == 0) samples.Add(0);
        var cents = new int[k][];
        for (int c = 0; c < k; c++)
        {
            int si = samples[(int)((long)c * samples.Count / k)];
            cents[c] = new int[] { rgb[si * 3], rgb[si * 3 + 1], rgb[si * 3 + 2] };
        }
        for (int iter = 0; iter < 10; iter++)
        {
            var sum = new long[k][];
            var cnt = new int[k];
            for (int c = 0; c < k; c++) sum[c] = new long[3];
            foreach (int i in samples)
            {
                int bc = 0;
                long bd = long.MaxValue;
                for (int c = 0; c < k; c++)
                {
                    long dr = rgb[i * 3] - cents[c][0];
                    long dg = rgb[i * 3 + 1] - cents[c][1];
                    long db = rgb[i * 3 + 2] - cents[c][2];
                    long d = dr * dr + dg * dg + db * db;
                    if (d < bd) { bd = d; bc = c; }
                }
                sum[bc][0] += rgb[i * 3];
                sum[bc][1] += rgb[i * 3 + 1];
                sum[bc][2] += rgb[i * 3 + 2];
                cnt[bc]++;
            }
            for (int c = 0; c < k; c++)
                if (cnt[c] > 0)
                    cents[c] = new int[] { (int)(sum[c][0] / cnt[c]), (int)(sum[c][1] / cnt[c]), (int)(sum[c][2] / cnt[c]) };
        }
        return cents;
    }

    static void ApplyPalette(byte[] rgb, bool[] op, int[][] cents)
    {
        for (int i = 0; i < 96 * 96; i++)
        {
            if (!op[i]) continue;
            int bc = 0;
            long bd = long.MaxValue;
            for (int c = 0; c < cents.Length; c++)
            {
                long dr = rgb[i * 3] - cents[c][0];
                long dg = rgb[i * 3 + 1] - cents[c][1];
                long db = rgb[i * 3 + 2] - cents[c][2];
                long d = dr * dr + dg * dg + db * db;
                if (d < bd) { bd = d; bc = c; }
            }
            rgb[i * 3] = (byte)cents[bc][0];
            rgb[i * 3 + 1] = (byte)cents[bc][1];
            rgb[i * 3 + 2] = (byte)cents[bc][2];
        }
    }

    static void WriteFrame(string state, int idx, int[] spec, byte[] srcRgb, bool[] srcOp)
    {
        int dx = spec[0];
        int dy = spec[1];
        int dark = spec[2];
        byte[] rgb = new byte[96 * 96 * 3];
        bool[] op = new bool[96 * 96];
        for (int y = 0; y < 96; y++)
        {
            int ny = y + dy;
            if (ny < 0 || ny >= 96) continue;
            for (int x = 0; x < 96; x++)
            {
                int nx = x + dx;
                if (nx < 0 || nx >= 96) continue;
                int si = y * 96 + x;
                if (!srcOp[si]) continue;
                int di = ny * 96 + nx;
                op[di] = true;
                rgb[di * 3] = (byte)Math.Min(255, srcRgb[si * 3] * dark / 100);
                rgb[di * 3 + 1] = (byte)Math.Min(255, srcRgb[si * 3 + 1] * dark / 100);
                rgb[di * 3 + 2] = (byte)Math.Min(255, srcRgb[si * 3 + 2] * dark / 100);
            }
        }
        WritePng(@"D:\mygame\assets\sprites\zombie_frames\zombie_dragger_" + state + "_" + idx + ".png", rgb, op);
    }

    static void WritePng(string path, byte[] rgb, bool[] op)
    {
        using (var bmp = new Bitmap(96, 96, PixelFormat.Format32bppArgb))
        {
            for (int y = 0; y < 96; y++)
                for (int x = 0; x < 96; x++)
                {
                    int i = y * 96 + x;
                    if (op[i]) bmp.SetPixel(x, y, Color.FromArgb(255, rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2]));
                    else bmp.SetPixel(x, y, Color.FromArgb(0, 0, 0, 0));
                }
            bmp.Save(path, ImageFormat.Png);
        }
    }
}
