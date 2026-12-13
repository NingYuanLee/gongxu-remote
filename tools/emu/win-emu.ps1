# 宿主机侧输入助手：Win32 强制前台 + 真实鼠标点击 / SendKeys，用于系统弹窗（如输入法首次配置）
# 这类设备内注入无效、只能由宿主机点击的场景。-Action click 会先置顶并校验落点归属，避免点到别的窗口。
param(
  [Parameter(Mandatory=$true)][ValidateSet('status','focus','click','safeclick','keys','topmost')][string]$Action,
  [int]$X = 0,
  [int]$Y = 0,
  [string]$Text = '',
  [int]$ProcessId = 0,
  [switch]$On
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -Namespace EmuNative -Name User32 -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
[DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
[DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
[DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool f);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, IntPtr e);
[DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
[DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
public struct RECT { public int Left, Top, Right, Bottom; }
public struct POINT { public int X, Y; }
'@
[EmuNative.User32]::SetProcessDPIAware() | Out-Null
$target = if ($ProcessId -ne 0) { Get-Process -Id $ProcessId } else { Get-Process Emulator | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1 }
if (-not $target) { throw 'emulator process with a window not found' }
$h = $target.MainWindowHandle
$script:rect = New-Object EmuNative.User32+RECT
function Get-Rect { [EmuNative.User32]::GetWindowRect($h, [ref]$script:rect) | Out-Null; $script:rect }
function Get-RootAt([int]$sx, [int]$sy) {
  $pt = New-Object EmuNative.User32+POINT
  $pt.X = $sx; $pt.Y = $sy
  $w = [EmuNative.User32]::WindowFromPoint($pt)
  if ($w -eq [IntPtr]::Zero) { return [IntPtr]::Zero }
  return [EmuNative.User32]::GetAncestor($w, 2)
}
function Set-Topmost([bool]$top) {
  $after = if ($top) { [IntPtr](-1) } else { [IntPtr](-2) }
  $flags = 0x0001 -bor 0x0002 -bor 0x0010
  [EmuNative.User32]::SetWindowPos($h, $after, 0, 0, 0, 0, $flags) | Out-Null
  Start-Sleep -Milliseconds 120
}
function Focus-Emu {
  $fg = [EmuNative.User32]::GetForegroundWindow()
  if ($fg -eq $h) { return $true }
  $fgThread = [EmuNative.User32]::GetWindowThreadProcessId($fg, [IntPtr]::Zero)
  $curThread = [EmuNative.User32]::GetCurrentThreadId()
  [EmuNative.User32]::AttachThreadInput($fgThread, $curThread, $true) | Out-Null
  [EmuNative.User32]::SetForegroundWindow($h) | Out-Null
  [EmuNative.User32]::AttachThreadInput($fgThread, $curThread, $false) | Out-Null
  Start-Sleep -Milliseconds 100
  return ([EmuNative.User32]::GetForegroundWindow() -eq $h)
}
$r = Get-Rect
switch ($Action) {
  'status' {
    $sx = $r.Left + $X; $sy = $r.Top + $Y
    "hwnd=$h rect=$($r.Left),$($r.Top) size=$($r.Right-$r.Left)x$($r.Bottom-$r.Top) fg=$([EmuNative.User32]::GetForegroundWindow()) rootAtPoint=$((Get-RootAt $sx $sy))"
  }
  'topmost' {
    Set-Topmost ([bool]$On)
    "topmost=$([bool]$On) fg=$([EmuNative.User32]::GetForegroundWindow())"
  }
  'focus' {
    Set-Topmost $true
    $ok = Focus-Emu
    "focused=$ok fg=$([EmuNative.User32]::GetForegroundWindow())"
  }
  'click' {
    Set-Topmost $true
    $ok = Focus-Emu
    $r = Get-Rect
    $sx = $r.Left + $X; $sy = $r.Top + $Y
    $root = Get-RootAt $sx $sy
    if ($root -ne $h) { Set-Topmost $false; "abort rootAtPoint=$root expected=$h"; exit 3 }
    [EmuNative.User32]::SetCursorPos($sx, $sy) | Out-Null
    Start-Sleep -Milliseconds 90
    [EmuNative.User32]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 70
    [EmuNative.User32]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
    "focused=$ok root=$root clicked=$sx,$sy fg=$([EmuNative.User32]::GetForegroundWindow())"
  }
  'keys' {
    Set-Topmost $true
    $ok = Focus-Emu
    if (-not $ok) { Set-Topmost $false; "abort notForeground fg=$([EmuNative.User32]::GetForegroundWindow())"; exit 3 }
    [System.Windows.Forms.SendKeys]::SendWait($Text)
    "focused=$ok keys=$Text fg=$([EmuNative.User32]::GetForegroundWindow())"
  }
}
