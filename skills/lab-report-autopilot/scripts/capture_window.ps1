# Save one window as PNG, frame and title bar included, without bringing it to the front.
# Usage: powershell.exe -NoProfile -ExecutionPolicy Bypass -File capture_window.ps1 -Title "part of the title" -Out figure.png
# -WithDialogs copies the window's area of the screen instead, for a dialog or menu that is a window of its own.
# It raises the window for a moment without taking the keyboard focus.
param(
  [Parameter(Mandatory = $true)][string]$Title,
  [Parameter(Mandatory = $true)][string]$Out,
  [switch]$WithDialogs
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public struct RECT { public int L, T, R, B; }
public static class Win {
  delegate bool Visit(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] static extern bool EnumWindows(Visit visit, IntPtr p);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int height, uint flags);
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attribute, out RECT r, int size);
  public static IntPtr Find(string part) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, p) => {
      var s = new StringBuilder(512);
      GetWindowText(h, s, 512);
      if (IsWindowVisible(h) && s.ToString().Contains(part)) { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
'@
[void][Win]::SetProcessDPIAware()
# Console processes report MainWindowHandle 0, so the window is found by its title.
$h = [Win]::Find($Title)
if ($h -eq [IntPtr]::Zero) { throw "No visible window has '$Title' in its title." }
if ([Win]::IsIconic($h)) { throw "The window '$Title' is minimized; restore it first." }
$window = New-Object RECT
$frame = New-Object RECT
[void][Win]::GetWindowRect($h, [ref]$window)
# 9 = DWMWA_EXTENDED_FRAME_BOUNDS: the visible frame without the invisible resize border.
[void][Win]::DwmGetWindowAttribute($h, 9, [ref]$frame, 16)
$width = $frame.R - $frame.L
$height = $frame.B - $frame.T
$image = New-Object Drawing.Bitmap $width, $height
$graphics = [Drawing.Graphics]::FromImage($image)
if ($WithDialogs) {
  # -1 and -2 = above all windows and back to normal; 0x13 = keep size, position and focus.
  [void][Win]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x13)
  try {
    Start-Sleep -Milliseconds 400
    $graphics.CopyFromScreen($frame.L, $frame.T, 0, 0, $image.Size)
  } finally {
    [void][Win]::SetWindowPos($h, [IntPtr](-2), 0, 0, 0, 0, 0x13)
  }
} else {
  $full = New-Object Drawing.Bitmap ($window.R - $window.L), ($window.B - $window.T)
  $canvas = [Drawing.Graphics]::FromImage($full)
  $dc = $canvas.GetHdc()
  # 2 = PW_RENDERFULLCONTENT, needed for browsers and other GPU-drawn windows.
  $drawn = [Win]::PrintWindow($h, $dc, 2)
  $canvas.ReleaseHdc($dc)
  if (-not $drawn) { throw "Windows could not draw '$Title'." }
  $graphics.DrawImageUnscaled($full, $window.L - $frame.L, $window.T - $frame.T)
}
$path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$image.Save($path, [Drawing.Imaging.ImageFormat]::Png)
"$path ${width}x$height"
