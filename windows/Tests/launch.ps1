# Запускает готовый ClaudeChats.exe, нажимает его клавиши, щёлкает по значку и снимает экран.
# Только для GitHub Actions: кладёт примеры чатов в .claude и подменяет собой приложение Claude.
param([Parameter(Mandatory)] [string] $Exe, [Parameter(Mandatory)] [string] $Pictures)
$ErrorActionPreference = 'Stop'
if (-not $env:GITHUB_ACTIONS) { throw 'This is only for GitHub Actions: it writes into .claude and takes over claude:// links.' }

Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class Desk
{
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct IconId { public int Size; public IntPtr Window; public uint Id; public Guid Guid; }
    delegate bool Each(IntPtr window, IntPtr extra);

    [DllImport("user32")] static extern bool EnumWindows(Each each, IntPtr extra);
    [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
    [DllImport("user32")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32", EntryPoint = "GetWindowLongPtrW")] static extern IntPtr GetWindowLongPtr(IntPtr window, int index);
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr window, StringBuilder text, int length);
    [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
    [StructLayout(LayoutKind.Sequential)] struct Point { public int X, Y; }
    [DllImport("user32")] static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32")] static extern void keybd_event(byte key, byte code, uint flags, UIntPtr extra);
    [DllImport("user32")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32")] static extern void mouse_event(uint flags, int x, int y, uint data, UIntPtr extra);
    [DllImport("shell32")] static extern int Shell_NotifyIconGetRect(ref IconId icon, out Rect place);

    static List<IntPtr> WindowsOf(int process)
    {
        var found = new List<IntPtr>();
        EnumWindows((window, extra) => { int owner; GetWindowThreadProcessId(window, out owner); if (owner == process) found.Add(window); return true; }, IntPtr.Zero);
        return found;
    }

    public static string Title(IntPtr window) { var text = new StringBuilder(200); GetWindowTextW(window, text, 200); return text.ToString(); }

    /// Панель отличается от окна настроек тем, что её нет в Alt+Tab.
    public static IntPtr Shown(int process, bool panel)
    {
        foreach (var window in WindowsOf(process))
            if (IsWindowVisible(window) && Title(window) == "Claude Chats" && ((GetWindowLongPtr(window, -20).ToInt64() & 0x80) != 0) == panel) return window;
        return IntPtr.Zero;
    }

    /// Чьи окна сейчас впереди: то, что получает клавиши, и то, что видно в этой точке.
    public static int[] InFront(int x, int y)
    {
        int keys, seen;
        GetWindowThreadProcessId(GetForegroundWindow(), out keys);
        GetWindowThreadProcessId(WindowFromPoint(new Point { X = x, Y = y }), out seen);
        return new[] { keys, seen };
    }

    public static Rect? Icon(int process)
    {
        foreach (var window in WindowsOf(process))
            for (uint id = 1; id <= 3; id++)
            {
                var icon = new IconId { Size = Marshal.SizeOf<IconId>(), Window = window, Id = id };
                Rect place;
                if (Shell_NotifyIconGetRect(ref icon, out place) == 0) return place;
            }
        return null;
    }

    public static void Press(params byte[] keys)
    {
        foreach (var key in keys) keybd_event(key, 0, 0, UIntPtr.Zero);
        Array.Reverse(keys);
        foreach (var key in keys) keybd_event(key, 0, 2, UIntPtr.Zero);
    }

    public static void Click(int x, int y)
    {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(300);
        mouse_event(2, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(50);
        mouse_event(4, 0, 0, 0, UIntPtr.Zero);
    }
}
'@

$failed = 0
function Check([string] $name, [bool] $passed) {
    Write-Host "$($passed ? 'ok  ' : 'FAIL') $name"
    if (-not $passed) { $script:failed++ }
}
function Wait([scriptblock] $until, [double] $seconds = 5) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do { if (& $until) { return $true }; Start-Sleep -Milliseconds 50 } while ($clock.Elapsed.TotalSeconds -lt $seconds)
    return $false
}
New-Item $Pictures -ItemType Directory -Force | Out-Null
$Pictures = (Resolve-Path $Pictures).Path
function Shoot([string] $name) {
    $screen = [Windows.Forms.SystemInformation]::VirtualScreen
    $picture = [Drawing.Bitmap]::new($screen.Width, $screen.Height)
    $canvas = [Drawing.Graphics]::FromImage($picture)
    $canvas.CopyFromScreen($screen.Location, [Drawing.Point]::Empty, $screen.Size)
    $picture.Save((Join-Path $Pictures "$name.png"))
    $canvas.Dispose(); $picture.Dispose()
}

# Примеры чатов. Их процесс — этот сценарий, поэтому приложение считает их открытыми.
$sessions = New-Item "$HOME\.claude\sessions" -ItemType Directory -Force
$project = New-Item "$HOME\.claude\projects\sample" -ItemType Directory -Force
$link = 'local_00000000-0000-4000-8000-000000000001'
function Add-Chat([string] $id, [string] $name, [string] $status, [double] $minutes, [string] $tool, $data, [string] $app) {
    $at = [DateTimeOffset]::UtcNow.AddMinutes(-$minutes)
    $session = @{ pid = $PID; sessionId = $id; name = $name; status = $status; promptedAt = $at.ToUnixTimeMilliseconds(); statusUpdatedAt = $at.ToUnixTimeMilliseconds() }
    if ($app) { $session.hostSessionId = $app }
    if ($tool) {
        $line = @{ isSidechain = $false; timestamp = $at.AddSeconds(1).ToString('yyyy-MM-ddTHH:mm:ss.fffZ'); message = @{ content = @(@{ type = 'tool_use'; id = 't'; name = $tool; input = $data }) } }
        ConvertTo-Json $line -Depth 9 -Compress | Set-Content "$project\$id.jsonl"
    }
    ConvertTo-Json $session -Compress | Set-Content "$sessions\$id.json"
}
Add-Chat 's1' 'Export the report to Excel' 'busy' 2 'AskUserQuestion' @{ questions = @(@{ question = 'Which date format?' }) }
Add-Chat 's2' 'Sign in with an SMS code' 'busy' 12 'TodoWrite' @{ todos = @(
    @{ activeForm = 'Reading the code'; status = 'completed' }, @{ activeForm = 'Running the tests'; status = 'in_progress' }, @{ activeForm = 'Opening a PR'; status = 'pending' }) } $link
Add-Chat 's3' 'Calendar bug' 'idle' 8 'mcp__ccd_turn__wrap_up' @{ recap = 'Done, the PR is open.' }
Add-Chat 's4' 'Landing page copy' 'idle' 180

# Вместо приложения Claude ссылку получает команда, которая записывает её в файл.
$opened = Join-Path $env:RUNNER_TEMP 'opened.txt'
$command = New-Item 'HKCU:\Software\Classes\claude\shell\open\command' -Force
Set-Item $command.PSPath "cmd.exe /c echo %1> `"$opened`""
Set-ItemProperty 'HKCU:\Software\Classes\claude' 'URL Protocol' ''

Write-Host "$([Environment]::OSVersion.VersionString), $([Runtime.InteropServices.RuntimeInformation]::OSArchitecture), screen $([Windows.Forms.SystemInformation]::VirtualScreen.Size), explorer: $(@(Get-Process explorer -ErrorAction Ignore).Count)"
Shoot '0-before'
# На ARM не закончен первый вход в Windows: поверх всего вопросы о конфиденциальности, за ними меню «Пуск».
# Их программы закрываются без ответа. Известная беда этого образа: github.com/actions/runner-images/issues/14069
$greeters = 'WWAHost', 'StartMenuExperienceHost', 'SearchHost', 'SystemPropertiesPerformance', 'OneDrive', 'OneDriveSetup'
$middle = [Windows.Forms.SystemInformation]::VirtualScreen
$calm = [Diagnostics.Stopwatch]::StartNew()
$isFree = Wait {
    $front = [Desk]::InFront($middle.Width / 2, $middle.Height / 2)
    $inTheWay = @(Get-Process $greeters -ErrorAction Ignore | Where-Object { $_.Name -eq 'WWAHost' -or $_.Id -in $front })
    foreach ($process in $inTheWay) {
        Write-Host "     closing $($process.Name)"
        Stop-Process $process -Force -ErrorAction Ignore
        $calm.Restart()
        Start-Sleep 1
    }
    $calm.Elapsed.TotalSeconds -gt 3
} 40
Check 'nothing covers the desktop' $isFree
Shoot '0-desktop'

function Test-Count([int] $process) {
    $window = [Desk]::Shown($process, $false)
    if ($window -eq 0) { return $false }
    $text = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, 'Open now: 4 chats')
    try { $null -ne [Windows.Automation.AutomationElement]::FromHandle($window).FindFirst('Descendants', $text) } catch { $false } # Окно ещё строится.
}
# Чаты читаются, пока окно настроек строится. Раньше оно изредка пропускало их и оставалось с «0 chats», поэтому запусков несколько.
$counted = 0
foreach ($i in 1..5) {
    $app = Start-Process $Exe -PassThru
    if (Wait { Test-Count $app.Id } 15) { $counted++ }
    Stop-Process -Id $app.Id
    $app.WaitForExit()
}
Check "the settings count the chats at every launch: $counted of 5" ($counted -eq 5)

$clock = [Diagnostics.Stopwatch]::StartNew()
$app = Start-Process $Exe -PassThru
$id = $app.Id
$isOpen = { [Desk]::Shown($id, $true) -ne 0 }
$isClosed = { [Desk]::Shown($id, $true) -eq 0 }
# Чтобы одна неудача не переворачивала смысл следующих нажатий.
function Close-Panel { if (-not (& $isClosed)) { [Desk]::Press(0x11, 0x12, 0x43); $null = Wait $isClosed } }
try {
    Check 'the settings open at the first launch' (Wait { [Desk]::Shown($id, $false) -ne 0 } 30)
    Write-Host "     after $([int] $clock.ElapsedMilliseconds) ms"
    $settings = [Desk]::Shown($id, $false)
    Start-Sleep 2
    Shoot '1-settings'

    Check 'the spark is in the notification area' (Wait { $null -ne [Desk]::Icon($id) })
    # Новые значки Windows прячет под стрелку. Здесь включается то же, что делает пользователь, когда вытаскивает его оттуда.
    $known = { Get-ChildItem 'HKCU:\Control Panel\NotifyIconSettings' -ErrorAction Ignore | Where-Object { $_.GetValue('ExecutablePath') -like '*ClaudeChats.exe' } }
    if (Wait { & $known }) { & $known | ForEach-Object { Set-ItemProperty $_.PSPath 'IsPromoted' 1 } } else { Write-Host '     Windows keeps no setting for the icon' }

    [Desk]::Press(0x11, 0x12, 0x43)
    Check 'Ctrl+Alt+C opens the panel' (Wait $isOpen)
    Start-Sleep 1
    Shoot '2-shortcut'
    Check 'the panel gets the keyboard' ([Desk]::GetForegroundWindow() -eq [Desk]::Shown($id, $true))
    [Desk]::Press(0x1B)
    Check 'Esc closes it' (Wait $isClosed)
    Check 'the keyboard goes back to the window before' (Wait { [Desk]::GetForegroundWindow() -eq $settings })
    Close-Panel

    [Desk]::Press(0x11, 0x12, 0x43)
    $null = Wait $isOpen
    Start-Sleep 1
    [Desk]::Press(0x11, 0x12, 0x43)
    Check 'Ctrl+Alt+C again closes it' (Wait $isClosed)
    Close-Panel

    $place = [Desk]::Icon($id)
    if ($place) {
        Write-Host "     the icon is at $($place.Left),$($place.Top) - $($place.Right),$($place.Bottom)"
        [Desk]::Click(($place.Left + $place.Right) / 2, ($place.Top + $place.Bottom) / 2)
    }
    Check 'a click on the spark opens the panel' ($place -and (Wait $isOpen))
    Start-Sleep 1
    Shoot '3-spark'
    Close-Panel

    [Desk]::Press(0x11, 0x12, 0x43)
    $null = Wait $isOpen
    Start-Sleep 1
    [Desk]::Press(0x28)
    Start-Sleep 1
    Shoot '4-chosen'
    [Desk]::Press(0x0D)
    $null = Wait { (Test-Path $opened) -and (Get-Item $opened).Length -gt 0 } 10
    $got = (Test-Path $opened) ? "$(Get-Content $opened)".Trim().Trim('"') : 'nothing'
    Check "Enter opens the chat in the Claude app: $got" ($got -eq "claude://claude.ai/epitaxy/$link")
    Check 'and closes the panel' (Wait $isClosed)
    Start-Sleep 1
    Shoot '5-after'
    Check 'the app is still running' (-not $app.HasExited)
} finally {
    if ($app.HasExited) {
        Write-Host "the app ended with code $($app.ExitCode)"
        Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Level = 1, 2 } -MaxEvents 5 -ErrorAction Ignore | ForEach-Object { Write-Host $_.Message }
    } else { Stop-Process -Id $id }
}
Write-Host "failed $failed"
exit [Math]::Min($failed, 1)
