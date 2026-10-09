# Turns assets/RISK_MAP.png (continents on white) into assets/risk_map_board.png
# with the white keyed out to transparency, so the map sits on the dark board
# instead of a white slab. Re-run after replacing RISK_MAP.png.
#
#   powershell -ExecutionPolicy Bypass -File game\dev\key_map.ps1

$ErrorActionPreference = "Stop"
$assets = Join-Path (Split-Path $PSScriptRoot) "assets"

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class MapKey {
    // GIMP-style colour-to-alpha against white: each pixel keeps as much
    // opacity as it needs to read as its original colour over white.
    public static void Run(string src, string dst) {
        using (var input = new Bitmap(src))
        using (var bmp = input.Clone(new Rectangle(0, 0, input.Width, input.Height), PixelFormat.Format32bppArgb)) {
            var rect = new Rectangle(0, 0, bmp.Width, bmp.Height);
            var data = bmp.LockBits(rect, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
            var px = new byte[data.Stride * bmp.Height];
            Marshal.Copy(data.Scan0, px, 0, px.Length);
            for (int i = 0; i < px.Length; i += 4) {
                double b = px[i], g = px[i + 1], r = px[i + 2];
                double a = Math.Max(255 - r, Math.Max(255 - g, 255 - b)) / 255.0;
                if (a < 0.04) { px[i] = px[i + 1] = px[i + 2] = px[i + 3] = 0; continue; }
                px[i]     = (byte)Math.Round(Math.Min(255, Math.Max(0, (b - 255 * (1 - a)) / a)));
                px[i + 1] = (byte)Math.Round(Math.Min(255, Math.Max(0, (g - 255 * (1 - a)) / a)));
                px[i + 2] = (byte)Math.Round(Math.Min(255, Math.Max(0, (r - 255 * (1 - a)) / a)));
                px[i + 3] = (byte)Math.Round(a * 255);
            }
            Marshal.Copy(px, 0, data.Scan0, px.Length);
            bmp.UnlockBits(data);
            bmp.Save(dst, ImageFormat.Png);
        }
    }
}
"@

[MapKey]::Run((Join-Path $assets "RISK_MAP.png"), (Join-Path $assets "risk_map_board.png"))
Write-Host "wrote $(Join-Path $assets 'risk_map_board.png')"
