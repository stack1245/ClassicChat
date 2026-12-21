param([Parameter(Mandatory)][System.Diagnostics.Process]$Owner)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop required' }
$process = $Owner
$AppProcessId = $Owner.Id
$process.Refresh()
if ($process.ProcessName -ne 'classicchat' -or $process.MainWindowTitle -ne 'ClassicChat') { throw 'Unexpected test app' }
$main = $process.MainWindowHandle
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
[ComImport,Guid("618736E0-3C3D-11CF-810C-00AA00389B71"),InterfaceType(ComInterfaceType.InterfaceIsIDispatch)]
public interface IClassicAccessible {
    [DispId(-5001)] int ChildCount { get; }
    [DispId(-5003)] string this[object id] { get; }
    [DispId(-5018)] void Invoke([MarshalAs(UnmanagedType.Struct)] object id);
}
public static class ClassicTrayTest {
    [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr hwnd,uint objectId, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IClassicAccessible result);
    public static bool InvokeMenu(uint pid, string[] labels, int index) {
        IntPtr hwnd = Menu(pid);
        if(hwnd==IntPtr.Zero || !IsWindowVisible(hwnd)) return false;
        Guid iid=typeof(IClassicAccessible).GUID;
        IClassicAccessible popup;
        if(AccessibleObjectFromWindow(hwnd,0xfffffffc,ref iid,out popup)!=0 || popup==null) return false;
        int count=popup.ChildCount;
        if(count==0) return false;
        if(count!=labels.Length) throw new Exception("Accessible item count "+count);
        for(int i=0;i<count;i++) {
            string title=popup[i+1];
            if(title!=labels[i]) throw new Exception("Unexpected label at "+i+": "+title);
        }
        Console.WriteLine("Verified all labels via MSAA");
        popup.Invoke(index+1);
        return true;
    }
    public static IntPtr Main;
    [StructLayout(LayoutKind.Sequential)] struct NotifyID { public int size;public IntPtr hwnd; public uint id; public Guid guid; }
    [StructLayout(LayoutKind.Sequential)] struct Rect {public int left,top,right,bottom;}
    [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref NotifyID icon,out Rect rect);
    public static uint TrayId(IntPtr tray) {
        for(uint i=0;i<12;i++){
            var info=new NotifyID{size=Marshal.SizeOf<NotifyID>(),hwnd=tray,id=i};
            Rect r;
            if(Shell_NotifyIconGetRect(ref info,out r)==0){
                Console.WriteLine("Tray icon "+i+" bounds "+r.left+","+r.top+","+r.right+","+r.bottom);
                return i;
            }
        }
        return uint.MaxValue;
    }
    public static IntPtr Menu(uint pid){
        IntPtr menu=FindWindow("#32768",null);
        uint owner;GetWindowThreadProcessId(menu,out owner);
        return owner==pid ? menu : IntPtr.Zero;
    }
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindow(string cls,string title);
    public static IntPtr Taskbar() => FindWindow("Shell_TrayWnd", null);
    public static bool HasTray() => FindWindow("Shell_TrayWnd", null)!=IntPtr.Zero;
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, Callback fn, IntPtr state);
    public static IntPtr[] TaskbarChildren() {
        var handles = new System.Collections.Generic.List<IntPtr>();
        var root = Taskbar();
        if (root != IntPtr.Zero) EnumChildWindows(root,(hwnd,state)=>{
            if (IsWindowVisible(hwnd)) handles.Add(hwnd);
            return true;
        }, IntPtr.Zero);
        return handles.ToArray();
    }
    delegate bool Callback(IntPtr hwnd,IntPtr state);
    [DllImport("user32.dll")] static extern bool EnumThreadWindows(uint thread, Callback fn, IntPtr state);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd,StringBuilder text,int count);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd,StringBuilder text,int count);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr hwnd,uint msg,IntPtr w,IntPtr l);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    public static IntPtr Find(uint pid,uint thread,string cls) {
        IntPtr result=IntPtr.Zero;
        EnumThreadWindows(thread,(hwnd,state)=>{
            uint owner; GetWindowThreadProcessId(hwnd,out owner);
            if(owner!=pid)return true;
            var name=new StringBuilder(128);
            GetClassName(hwnd,name,128);
            if(cls=="mini" || cls=="settings"){
                var title=new StringBuilder(80);
                GetWindowText(hwnd,title,80);
                string t=title.ToString();
                if(IsWindowVisible(hwnd) && hwnd!=Main && (cls=="mini" ? t=="Mini Chat" : t=="Settings" || t=="ClassicChat Settings")){
                    result=hwnd;return false;
                }
                return true;
            }
            if(name.ToString()==cls && (cls=="tray_icon_app" || IsWindowVisible(hwnd))) {
                result=hwnd; return false;
            }
            return true;
        },IntPtr.Zero);
        return result;
    }
    public static void Notify(uint pid,IntPtr tray,bool left) {
        uint owner;
        uint thread=GetWindowThreadProcessId(tray,out owner);
        if(owner!=pid || tray==IntPtr.Zero || Find(pid,thread,"tray_icon_app")!=tray) throw new Exception("Invalid tray owner");
        // tray-icon 0.27.0 notification callback and button release
        uint id = TrayId(tray);
        if (id == uint.MaxValue) throw new Exception("No notification area bounds for ClassicChat");
        if(!PostMessage(tray,6002,(IntPtr)id,(IntPtr)(left ? 0x202 : 0x205))) throw new Exception("Tray did not accept menu request");
    }
}
"@
function Find-ClassicWindow([string]$ClassName) {
    $process.Refresh()
    foreach ($thread in $process.Threads) {
        $handle = [ClassicTrayTest]::Find($AppProcessId,$thread.Id,$ClassName)
        if ($handle -ne [IntPtr]::Zero) { return $handle }
    }
    return [IntPtr]::Zero
}
function Wait-ClassicCondition([string]$Label,[scriptblock]$Condition) {
    for ($i=0;$i -lt 60;$i++) {
        if (& $Condition) { Write-Output "PASS $Label"; return }
        Start-Sleep -Milliseconds 200
    }
    throw "Timeout waiting for $Label"
}
$config = Join-Path $env:APPDATA 'io.github.stack1245.classicchat/settings.json'
[ClassicTrayTest]::Main=$main
Write-Output "Taskbar present: $([ClassicTrayTest]::HasTray()) in session $($process.SessionId)"
if (![ClassicTrayTest]::HasTray()) {
    throw 'Tray interaction unavailable on a runner without a taskbar.'
}
Start-Sleep 3
$tray = Find-ClassicWindow 'tray_icon_app'
$labels = @('Copy app info: ClassicChat 1.0.0','Reload','Open ClassicChat window','Open companion window','Take Screenshot…','Main Window Always on Top','Classic Mode','Settings…','Log Out','Quit ClassicChat')
function Invoke-ClassicMenu([int]$Index) {
    $bar = [Windows.Automation.AutomationElement]::FromHandle([ClassicTrayTest]::Taskbar())
    $buttons = $bar.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
    Write-Output "Taskbar elements $($buttons.Count)"
    # Some Windows 11 taskbars expose their XAML island separately from the shell root.
    if (!$buttons.Count) {
        $buttons = @(foreach ($child in [ClassicTrayTest]::TaskbarChildren()) {
            $element = [Windows.Automation.AutomationElement]::FromHandle($child)
            $items = $element.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
            Write-Host "Taskbar child $($element.Current.ClassName) descendants $($items.Count)"
            $element
            foreach ($item in $items) { $item }
        })
    }
    foreach ($button in $buttons) {
        if ($button.Current.Name -match 'hidden icons|overflow' -or $button.Current.AutomationId -match 'Chevron') {
            Write-Output "Expanding notification area $($button.Current.AutomationId)"
            $pat = $null
            if ($button.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern,[ref]$pat)) {
                $pat.Invoke()
                Start-Sleep -Milliseconds 600
                break
            }
        }
    }
    Wait-ClassicCondition 'notification icon available' { [ClassicTrayTest]::TrayId($tray) -ne [uint32]::MaxValue }
    [ClassicTrayTest]::Notify($AppProcessId,$tray,$false)
    Wait-ClassicCondition 'native menu opened' { ([ClassicTrayTest]::Menu($AppProcessId)) -ne [IntPtr]::Zero }
    $invoked = $false
    for ($attempt=0;$attempt -lt 25;$attempt++) {
        Start-Sleep -Milliseconds 150
        $hwnd = [ClassicTrayTest]::Menu($AppProcessId)
        if ($hwnd -eq [IntPtr]::Zero -or ![ClassicTrayTest]::IsWindowVisible($hwnd)) { continue }
        $menu = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
        $items = $menu.FindAll([Windows.Automation.TreeScope]::Descendants,
            [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::MenuItem))
        if ($items.Count -eq $labels.Count) {
            for ($i=0;$i -lt $labels.Count;$i++) {
                if ($items[$i].Current.Name -ne $labels[$i]) { throw "Wrong label $i $($items[$i].Current.Name)" }
            }
            $items[$Index].GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
            $invoked = $true
            break
        }
        if ($attempt -ge 3 -and [ClassicTrayTest]::InvokeMenu($AppProcessId,$labels,$Index)) {
            $invoked = $true
            break
        }
    }
    if (!$invoked) { throw 'Native menu or accessible items missing' }
    Start-Sleep -Milliseconds 600
    Write-Output "Invoked $($labels[$Index])"
}
if (!$process.CloseMainWindow()) { throw 'Initial close failed' }
Wait-ClassicCondition 'hidden' { ![ClassicTrayTest]::IsWindowVisible($main) }
Invoke-ClassicMenu 2
Wait-ClassicCondition 'main restored' { [ClassicTrayTest]::IsWindowVisible($main) }
Invoke-ClassicMenu 3
Wait-ClassicCondition 'mini opened' { (Find-ClassicWindow 'mini') -ne [IntPtr]::Zero }
$mini = Find-ClassicWindow 'mini'
[ClassicTrayTest]::Notify($AppProcessId,$tray,$true)
Wait-ClassicCondition 'left release hides only companion' { ![ClassicTrayTest]::IsWindowVisible($mini) -and [ClassicTrayTest]::IsWindowVisible($main) }
[ClassicTrayTest]::Notify($AppProcessId,$tray,$true)
Wait-ClassicCondition 'left release restores same companion' { (Find-ClassicWindow 'mini') -eq $mini -and [ClassicTrayTest]::IsWindowVisible($main) }
Invoke-ClassicMenu 1
Invoke-ClassicMenu 0
Wait-ClassicCondition 'app info copied' { (Get-Clipboard -Raw) -match '^name: ClassicChat\r?\nversion: 1\.0\.0\r?\nos_name: Windows\r?\nos_version: [0-9.]+\r?\narch: (aarch64|x86_64)$' }
# Item 4 opens the interactive OS selector. Only verify its menu label here.
Invoke-ClassicMenu 5
Wait-ClassicCondition 'always on top persisted' { (Get-Content $config -Raw | ConvertFrom-Json).alwaysOnTop }
Invoke-ClassicMenu 6
Wait-ClassicCondition 'classic mode persisted' { (Get-Content $config -Raw | ConvertFrom-Json).classicMode }
Invoke-ClassicMenu 7
Wait-ClassicCondition 'settings opened' { (Find-ClassicWindow 'settings') -ne [IntPtr]::Zero }
Invoke-ClassicMenu 8
Wait-ClassicCondition 'logout closes companion and shows main' { (Find-ClassicWindow 'mini') -eq [IntPtr]::Zero -and [ClassicTrayTest]::IsWindowVisible($main) }
Invoke-ClassicMenu 9
if (!$process.WaitForExit(15000) -or $process.ExitCode -ne 0) { throw "Quit failed with exit code $($process.ExitCode)" }
Write-Output 'PASS tray quit'
