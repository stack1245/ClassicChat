[CmdletBinding(DefaultParameterSetName='Build')]
param(
    [Parameter(ParameterSetName='Package')]
    [switch]$JumpList,
    [Parameter(ParameterSetName='Package')]
    [switch]$LoginEntry,
    [string]$Installer = "$PSScriptRoot\..\dist\ClassicChat-1.0.0-x64.exe",
    [Parameter(Mandatory,ParameterSetName='Package')]
    [ValidatePattern('^[a-fA-F0-9]{64}$')]
    [string]$PackageHash,
    [Parameter(ParameterSetName='Build')]
    [string]$Binary = "$PSScriptRoot\..\src-tauri\target\release\classicchat.exe"
)
$ErrorActionPreference = 'Stop'
$setup = Get-Item -LiteralPath $Installer
if ($setup.VersionInfo.FileDescription.TrimEnd() -ne 'ClassicChat Setup 1.0.0') {
    throw 'Expected the 1.0.0 installer with isolated test AppId support.'
}
# Inno Setup itself may use another architecture. Check the installed payload.
$machine = switch -Wildcard ($setup.Name) {
    '*-arm64.exe' { 0xaa64 }
    '*-x64.exe' { 0x8664 }
    default { throw 'Unknown installer architecture' }
}
function Confirm-DesktopBinary([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)
    $header = [BitConverter]::ToInt32($bytes,60)
    if ([BitConverter]::ToUInt32($bytes,$header) -ne 0x4550 -or
        [BitConverter]::ToUInt16($bytes,$header+4) -ne $machine) { throw 'Unexpected PE machine' }
    $optional = $header+24
    if ([BitConverter]::ToUInt16($bytes,$optional) -ne 0x20b -or
        [BitConverter]::ToUInt16($bytes,$optional+68) -ne 2) { throw 'Expected a 64-bit GUI application' }
    foreach ($offset in 40,48) {
        $major = [BitConverter]::ToUInt16($bytes,$optional+$offset)
        $minor = [BitConverter]::ToUInt16($bytes,$optional+$offset+2)
        if ($major -gt 10 -or ($major -eq 10 -and $minor -gt 0)) { throw 'PE version excludes Windows 10' }
        Write-Output "PE optional header +$offset version $major.$minor"
    }
}
if ($PSCmdlet.ParameterSetName -eq 'Package') {
    if ((Get-FileHash $setup.FullName).Hash -ne $PackageHash) { throw 'Wrong package digest' }
    Write-Output "Verified package SHA256 $PackageHash"
} else {
    $expected = (Get-FileHash -LiteralPath $Binary).Hash
}
$id = [guid]::NewGuid().ToString('N').Substring(0,10)
$dir = Join-Path ([IO.Path]::GetTempPath()) "ClassicChat Test $id"
$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\io.github.stack1245.classicchat.test.${id}_is1"
if ($JumpList) {
    if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop required' }
    $dir = Join-Path $env:LOCALAPPDATA 'Programs/ClassicChat'
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\io.github.stack1245.classicchat_is1'
    $shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'ClassicChat.lnk'
    if (Test-Path -LiteralPath $shortcut) { throw 'Start shortcut already exists' }
}
if ((Test-Path -LiteralPath $dir) -or (Test-Path -LiteralPath $key)) {
    throw 'Test location already exists.'
}
function Invoke-ClassicChatSetup([string]$File, [string]$Options) {
    $process = Start-Process -FilePath $File -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART $Options" -WindowStyle Hidden -PassThru -Wait
    if ($process.ExitCode -ne 0) { throw "$File exited with $($process.ExitCode)" }
}

$uninstall = Join-Path $dir 'unins000.exe'
Write-Output "Testing $dir"
try {
    if ($JumpList) {
        Invoke-ClassicChatSetup $setup.FullName '/NOCLOSEAPPLICATIONS'
        $folder = (New-Object -ComObject Shell.Application).Namespace((Split-Path $shortcut))
        $link = $folder.ParseName('ClassicChat.lnk')
        if ($link.ExtendedProperty('System.AppUserModel.ID') -ne 'io.github.stack1245.classicchat' -or
            $link.GetLink.Path -ne (Join-Path $dir 'classicchat.exe')) { throw 'Incorrect Start shortcut identity or target' }
        Write-Output 'PASS normal Start shortcut identity and target'
    } else {
        Invoke-ClassicChatSetup $setup.FullName "/ClassicChatTestId=$id /NOCLOSEAPPLICATIONS /DIR=`"$dir`""
    }
    Confirm-DesktopBinary (Join-Path $dir 'classicchat.exe')
    foreach ($icon in 'companion.ico','reload.ico','quit.ico','light-companion.ico','light-reload.ico','light-quit.ico') {
        $asset = Join-Path $PSScriptRoot "../src-tauri/icons/tasks/$icon"
        $installed = Join-Path $dir $icon
        if ((Get-FileHash $asset).Hash -ne (Get-FileHash $installed).Hash) {
            throw "Jump List icon mismatch: $icon"
        }
    }
    Write-Output 'PASS installed Jump List icons'
    if ($PSCmdlet.ParameterSetName -eq 'Package' -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted') {
        $exe = Join-Path $dir 'classicchat.exe'
        $config = Join-Path $env:APPDATA 'io.github.stack1245.classicchat/settings.json'
        if (Test-Path $config) { throw 'Expected a clean runner' }
        # This is the interactive app under test on the disposable desktop.
        # SW_HIDE is not the startup state supplied by the installed shortcut.
        if ($env:RUNNER_ARCH -in 'ARM64','X64') {
            # Reproduce an interactive launch from a foreground process, not
            # a background CI worker racing the Windows Settings desktop.
            Add-Type -AssemblyName System.Windows.Forms
            # Match the installed app's coordinate system after changing scale.
            $dpiMode = [Windows.Forms.Application]::SetHighDpiMode([Windows.Forms.HighDpiMode]::PerMonitorV2)
            Write-Host "::notice::Launcher requested per-monitor DPI mode=$dpiMode"
            Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class LaunchFocus {
    // Disposable runners only. Keep a bounded timeline of input ownership.
    // Never collect window text, command lines, or clipboard contents.
    static readonly System.Collections.Generic.Queue<string> transitions = new();
    static readonly System.Diagnostics.Stopwatch elapsed = new();
    static IntPtr last;
    static System.Threading.Timer timer;
    public static void Observe() {
        elapsed.Restart();
        timer = new System.Threading.Timer(_ => {
            lock(transitions) {
                var hwnd=GetForegroundWindow();
                if(hwnd==last) return;
                last=hwnd;
                GetWindowThreadProcessId(hwnd,out uint id);
                string name="none";
                if(id!=0) {
                    try {
                        using var proc=System.Diagnostics.Process.GetProcessById((int)id);
                        name=proc.ProcessName;
                    } catch (Exception) { name="exited"; }
                }
                if(transitions.Count>=24) transitions.Dequeue();
                transitions.Enqueue($"{elapsed.ElapsedMilliseconds}ms {name}({id})");
            }
        },null,0,50);
    }
    public static void Mark(string name) {
        lock(transitions) {
            if(transitions.Count>=24) transitions.Dequeue();
            transitions.Enqueue($"{elapsed.ElapsedMilliseconds}ms {name}");
        }
    }
    public static string Finish() {
        timer?.Dispose();
        lock(transitions) return string.Join(" > ",transitions);
    }
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
    [StructLayout(LayoutKind.Sequential)] struct Point { public int x,y; }
    [DllImport("user32.dll")] static extern bool LogicalToPhysicalPointForPerMonitorDPI(IntPtr hwnd,ref Point point);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPhysicalPoint(Point point);
    [DllImport("user32.dll")] static extern bool SetPhysicalCursorPos(int x,int y);
    [DllImport("user32.dll")] static extern bool GetPhysicalCursorPos(out Point point);
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr hwnd);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags,uint x,uint y,uint data,UIntPtr extra);
    public static string ClickLauncher(IntPtr form,int x,int y) {
        var point=new Point {x=x,y=y};
        if (!LogicalToPhysicalPointForPerMonitorDPI(form,ref point)) return "conversion failed";
        var hit=WindowFromPhysicalPoint(point);
        if (hit!=form) {
            GetWindowThreadProcessId(hit,out uint pid);
            string name="unknown";
            try {
                using (var process=System.Diagnostics.Process.GetProcessById((int)pid)) name=process.ProcessName;
            } catch (ArgumentException) { name="exited"; }
            return $"obscured by {name}, DPI={GetDpiForWindow(form)}, logical={x},{y} physical={point.x},{point.y}";
        }
        if (!SetPhysicalCursorPos(point.x,point.y)) return "cursor unavailable";
        if (!GetPhysicalCursorPos(out Point actual) || actual.x!=point.x || actual.y!=point.y ||
            WindowFromPhysicalPoint(actual)!=form) return "cursor target changed";
        mouse_event(2,0,0,0,UIntPtr.Zero);
        mouse_event(4,0,0,0,UIntPtr.Zero);
        return "sent";
    }
}
'@
            function Wait-ClassicRunnerSetup {
                if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Hosted runner required' }
                # Let runner provisioning finish before handing off keyboard focus.
                # Never dismiss another process's prompt or send it input.
                $deadline = [Diagnostics.Stopwatch]::StartNew()
                $quiet = [Diagnostics.Stopwatch]::StartNew()
                $last = ''
                # Setup tasks can recur throughout the run. Wait for a quiet
                # interval, then validate the actual handoff to the installed app.
                $requiredQuiet = 10
                $sawTerminal = $false
                while ($quiet.Elapsed.TotalSeconds -lt $requiredQuiet -and $deadline.Elapsed.TotalSeconds -lt 240) {
                    [uint32]$foregroundId = 0
                    [void][LaunchFocus]::GetWindowThreadProcessId([LaunchFocus]::GetForegroundWindow(),[ref]$foregroundId)
                    $foregroundName = (Get-Process -Id $foregroundId -ErrorAction Ignore).ProcessName
                    # A background WSL process can outlive the terminal prompt.
                    # Only a visible setup window can obstruct this desktop.
                    $pending = @(Get-Process -Name wsl,WindowsTerminal -ErrorAction Ignore |
                        Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero -and
                            [LaunchFocus]::IsWindowVisible($_.MainWindowHandle) -and
                            ![LaunchFocus]::IsIconic($_.MainWindowHandle) })
                    # The hosted terminal periodically reopens. After it closes,
                    # use the next clear interval for the interactive test.
                    if ($pending.Count -or $foregroundName -in 'WindowsTerminal','wsl') {
                        $sawTerminal = $true
                    } elseif ($sawTerminal) {
                        $requiredQuiet = 2
                    }
                    if ($pending.Count -or $foregroundName -in 'wsl','WindowsTerminal','OneDrive','WWAHost') {
                        $quiet.Restart()
                        if ($last -ne $foregroundName) {
                            Write-Host "::notice::Waiting for runner setup, foreground=$foregroundName visible prompts=$($pending.Count)"
                            $last = $foregroundName
                        }
                    } elseif ($foregroundName -ne $last) {
                        $last = $foregroundName
                        $quiet.Restart()
                    }
                    Start-Sleep -Milliseconds 250
                }
                Write-Host "::notice::Setup wait $([int]$deadline.Elapsed.TotalSeconds)s, stable $([int]$quiet.Elapsed.TotalSeconds)s, foreground=$last"
                if ($quiet.Elapsed.TotalSeconds -lt $requiredQuiet) {
                    Write-Host "::error::Desktop setup timeout foreground=$last visible prompts=$($pending.Count)"
                    throw 'Runner setup still owns the desktop'
                }
            }
            function Show-ClassicTestLauncher([Windows.Forms.Form]$Form) {
                if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Hosted runner required' }
                $Form.Text = 'ClassicChat launch test'
                $Form.StartPosition = 'Manual'
                $Form.Location = [Drawing.Point]::new(8,8)
                $Form.ClientSize = [Drawing.Size]::new(160,90)
                $Form.TopMost = $true
                $Form.Tag = 0
                $Form.Add_MouseDown({ param($sender,$eventArgs) $sender.Tag = 1 + [int]$sender.Tag })
                $sent = 0
                $result = 'no attempt'
                $Form.Show()
                $Form.Activate()
                Write-Host "::notice::Launcher DPI=$($Form.DeviceDpi) bounds=$($Form.Bounds)"
                $stable = 0
                for ($n=0;$n -lt 600;$n++) {
                    [Windows.Forms.Application]::DoEvents()
                    if ([LaunchFocus]::GetForegroundWindow() -eq $Form.Handle) {
                        $Form.TopMost = $false
                        [Windows.Forms.Application]::DoEvents()
                        if ([LaunchFocus]::GetForegroundWindow() -eq $Form.Handle) {
                            $stable++
                            if ($stable -ge 5) { return }
                        } else { $stable = 0 }
                    } else { $stable = 0 }
                    if (!$stable -and $n % 10 -eq 9) {
                        # Reinsert our form above other topmost windows. Reassigning
                        # true alone is a no-op when the runner covers it.
                        if ($n % 200 -eq 199 -and !$sent) {
                            $Form.Hide()
                            [Windows.Forms.Application]::DoEvents()
                            $Form.Show()
                        }
                        $Form.TopMost = $false
                        $Form.TopMost = $true
                        $Form.BringToFront()
                        $Form.Activate()
                        [Windows.Forms.Application]::DoEvents()
                        if ($n % 50 -eq 49) {
                            $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
                            $Form.Location = [Drawing.Point]::new(
                                $(if (($n % 200) -in 49,149) { $area.Right-$Form.Width-8 } else { 8 }),
                                $(if (($n % 200) -in 99,149) { $area.Bottom-$Form.Height-8 } else { 8 }))
                            [Windows.Forms.Application]::DoEvents()
                        }
                        $point = $Form.PointToScreen([Drawing.Point]::new(40,40))
                        $result = [LaunchFocus]::ClickLauncher($Form.Handle,$point.X,$point.Y)
                        if ($result -eq 'sent') { $sent++ }
                    }
                    Start-Sleep -Milliseconds 100
                }
                [uint32]$other = 0
                [void][LaunchFocus]::GetWindowThreadProcessId([LaunchFocus]::GetForegroundWindow(),[ref]$other)
                $name = (Get-Process -Id $other -ErrorAction Ignore).ProcessName
                Write-Host "::error::Launcher not active, foreground process $name, verified clicks=$sent received=$($Form.Tag), last=$result"
                throw 'Test launcher did not receive foreground focus'
            }
            if ($env:RUNNER_ARCH -eq 'ARM64') { Wait-ClassicRunnerSetup }
            $launcher = [Windows.Forms.Form]::new()
            try {
                Show-ClassicTestLauncher $launcher
                # Launch directly from the foreground process so the shell
                # cannot interpose another owner between the form and app.
                $startInfo = [Diagnostics.ProcessStartInfo]::new($exe)
                $startInfo.UseShellExecute = $false
                $startInfo.WindowStyle = [Diagnostics.ProcessWindowStyle]::Normal
                if ([LaunchFocus]::GetForegroundWindow() -ne $launcher.Handle) {
                    throw 'Foreground changed before launch'
                }
                [LaunchFocus]::Observe()
                $app = [Diagnostics.Process]::Start($startInfo)
                $handoff = 0
                $startupLimit = 300
                for ($n=0;$n -lt $startupLimit;$n++) {
                    [Windows.Forms.Application]::DoEvents()
                    $app.Refresh()
                    if ($app.HasExited) { break }
                    $front = [LaunchFocus]::GetForegroundWindow()
                    [uint32]$frontId = 0
                    [void][LaunchFocus]::GetWindowThreadProcessId($front,[ref]$frontId)
                    if ($frontId -eq $app.Id -and $front -eq $app.MainWindowHandle -and $app.MainWindowTitle -eq 'ClassicChat') {
                        $handoff++
                        if ($handoff -ge 6) {
                            Write-Host '::notice::Verified stable ClassicChat foreground before launcher disposal'
                            break
                        }
                    } else { $handoff = 0 }
                    Start-Sleep -Milliseconds 100
                }
                if ($n -eq $startupLimit) {
                    $frontName = (Get-Process -Id $frontId -ErrorAction Ignore).ProcessName
                    Write-Host "::error::Foreground history $([LaunchFocus]::Finish())"
                    Write-Host "::error::Startup title matched=$($app.MainWindowTitle -eq 'ClassicChat') responsive=$($app.Responding) handoff samples=$handoff"
                    if (!$app.HasExited) { Stop-Process -InputObject $app; $app.WaitForExit() }
                    Write-Host "::error::Application did not receive foreground from launcher (foreground process $frontName)"
                    throw "Application did not receive foreground from launcher (foreground process $frontName)"
                }
            } finally { $launcher.Dispose() }
        } else {
            $app = Start-Process $exe -WindowStyle Normal -PassThru
        }
        try {
            for ($attempt=0; $attempt -lt 60; $attempt++) {
                Start-Sleep -Milliseconds 500
                $app.Refresh()
                if ($app.HasExited) { throw 'Application exited early' }
                if ($app.MainWindowTitle -eq 'ClassicChat') { break }
            }
            if ($app.MainWindowTitle -ne 'ClassicChat' -or !$app.Responding) { throw 'No responsive window' }
            if ((Get-Content $config -Raw | ConvertFrom-Json).launcherTarget -ne 'mini') { throw 'Wrong target' }
            Write-Output 'Installed application launched and initialized mini as the default target'
            if ($LoginEntry) {
                & "$PSScriptRoot/login.ps1" -Owner $app
            } else {
                & "$PSScriptRoot/tray.ps1" -Owner $app -JumpList:$JumpList
            }
        } catch {
            if ('LaunchFocus' -as [type]) {
                Write-Host "::error::Foreground history $([LaunchFocus]::Finish())"
                try {
                    $terminals = Get-CimInstance -ClassName Win32_Process -Filter "Name='WindowsTerminal.exe' OR Name='wsl.exe'" -ErrorAction Stop
                    foreach ($terminal in $terminals) {
                        $parent = (Get-Process -Id $terminal.ParentProcessId -ErrorAction Ignore).ProcessName
                        Write-Host "::warning::Runner $($terminal.Name) pid=$($terminal.ProcessId) parent=$parent"
                    }
                } catch { Write-Host 'Runner parent unavailable' }
            }
            throw
        } finally {
            if ('LaunchFocus' -as [type]) { [void][LaunchFocus]::Finish() }
            if (!$app.HasExited) { Stop-Process -InputObject $app; $app.WaitForExit() }
        }
    }
    $registration = Get-ItemProperty -LiteralPath $key
    if ($registration.DisplayVersion -ne '1.0.0' -or $registration.InstallLocation.TrimEnd('\') -ne $dir) {
        throw 'Incorrect uninstall registration.'
    }
    if ($PSCmdlet.ParameterSetName -eq 'Build' -and (Get-FileHash -LiteralPath (Join-Path $dir 'classicchat.exe')).Hash -ne $expected) {
        throw 'Installed executable differs from the release build.'
    }
} finally {
    if (Test-Path -LiteralPath $uninstall -PathType Leaf) {
        Invoke-ClassicChatSetup $uninstall ''
    }
}
for ($i = 0; $i -lt 50 -and (Test-Path -LiteralPath $dir); $i++) {
    Start-Sleep -Milliseconds 200
}
if ((Test-Path -LiteralPath $dir) -or (Test-Path -LiteralPath $key)) {
    throw 'Uninstall left files or registry data behind.'
}
if ($JumpList -and (Test-Path -LiteralPath $shortcut)) { throw 'Uninstall left Start shortcut behind' }
Write-Output 'ClassicChat 1.0.0 install, hash, registration and uninstall checks passed.'
