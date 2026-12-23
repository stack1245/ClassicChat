param([Parameter(Mandatory)][System.Diagnostics.Process]$Owner,[switch]$JumpList,[switch]$InfoOnly)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true') { throw 'Hosted desktop required' }
$process = $Owner
$AppProcessId = $Owner.Id
$process.Refresh()
if ($process.ProcessName -ne 'classicchat' -or $process.MainWindowTitle -ne 'ClassicChat') { throw 'Unexpected test app' }
$main = $process.MainWindowHandle
Add-Type -AssemblyName WindowsBase,UIAutomationClient,UIAutomationTypes
. "$PSScriptRoot/chat-document.ps1"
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
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr hwnd);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeoutW(IntPtr hwnd,uint msg,IntPtr w,IntPtr l,uint flags,uint timeout,out UIntPtr result);
    public static void FinishMove(IntPtr hwnd) {
        UIntPtr result;
        if (SendMessageTimeoutW(hwnd,0x232,IntPtr.Zero,IntPtr.Zero,2,5000,out result)==IntPtr.Zero)
            throw new Exception("Companion did not finish WM_EXITSIZEMOVE");
    }
    [DllImport("user32.dll", EntryPoint="SystemParametersInfoW")]
    static extern bool GetWorkArea(uint action,uint size,out Rect rect,uint options);
    public static int[] WorkArea() {
        if(!GetWorkArea(0x30,0,out var r,0)) throw new Exception("Missing work area");
        return new[]{r.left,r.top,r.right-r.left,r.bottom-r.top};
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Contrast { public uint size, flags; public IntPtr scheme; }
    [DllImport("user32.dll",SetLastError=true)]
    static extern bool SystemParametersInfoW(uint action,uint size,ref Contrast value,uint options);
    static Contrast ReadContrast() {
        var value=new Contrast{size=(uint)Marshal.SizeOf<Contrast>()};
        if(!SystemParametersInfoW(0x42,value.size,ref value,0)) throw new System.ComponentModel.Win32Exception();
        return value;
    }
    public static bool HighContrast() => (ReadContrast().flags & 1)!=0;
    public static void SetContrast(bool enabled) {
        var value=ReadContrast();
        value.scheme=IntPtr.Zero;
        value.flags=enabled ? value.flags|1u : value.flags & ~1u;
        if(!SystemParametersInfoW(0x43,value.size,ref value,2)) throw new System.ComponentModel.Win32Exception();
    }
    [DllImport("user32.dll")] public static extern uint GetSysColor(int index);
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
    [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr hwnd);
    public static void CancelPreview(uint pid, IntPtr hwnd) {
        uint owner;
        uint thread=GetWindowThreadProcessId(hwnd,out owner);
        if(hwnd==IntPtr.Zero || owner!=pid || Find(pid,thread,"capture")!=hwnd)
            throw new Exception("Invalid capture window");
        if(!PostMessage(hwnd,0x10,IntPtr.Zero,IntPtr.Zero)) throw new Exception("Preview close failed");
    }
    [StructLayout(LayoutKind.Sequential)] struct GuiInfo {
        public int size,flags;
        public IntPtr active,focus,capture,menu,move,caret;
        public Rect rect;
    }
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread,ref GuiInfo info);
    [DllImport("user32.dll")] static extern bool IsChild(IntPtr parent,IntPtr child);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr hwnd,int command);
    public static void ReportFocus(IntPtr window, bool failure=false) {
        var level=failure ? "error" : "notice";
        GuiInfo info=new GuiInfo {size=Marshal.SizeOf<GuiInfo>()};
        bool available=GetGUIThreadInfo(0,ref info);
        GetWindowThreadProcessId(GetForegroundWindow(),out var foregroundPid);
        try {
            using var process = System.Diagnostics.Process.GetProcessById((int)foregroundPid);
            Console.WriteLine($"::{level}::Focus probe foreground={process.ProcessName}");
        } catch (ArgumentException) { Console.WriteLine("::notice::Foreground process gone"); }
        Console.WriteLine("::"+level+"::Focus probe GUI={0} visible={1} active={2} child={3} minimized={4}",
            available,IsWindowVisible(window),info.active==window,IsChild(window,info.focus),IsIconic(window));
    }
    public static void ReportInitialFocus(IntPtr window) {
        GuiInfo info=new GuiInfo {size=Marshal.SizeOf<GuiInfo>()};
        bool available=GetGUIThreadInfo(0,ref info);
        Console.WriteLine($"::notice::First launch GUI={available} visible={IsWindowVisible(window)} minimized={IsIconic(window)} foreground={GetForegroundWindow()==window} active={info.active==window} childFocus={IsChild(window,info.focus)}");
    }
    public static IntPtr FocusedBrowser(IntPtr window) {
        GuiInfo info=new GuiInfo {size=Marshal.SizeOf<GuiInfo>()};
        if(!GetGUIThreadInfo(0,ref info) || info.active!=window || IsIconic(window)
           || !IsWindowVisible(window) || !IsChild(window,info.focus)) return IntPtr.Zero;
        var name=new StringBuilder(128);
        GetClassName(info.focus,name,128);
        return name.ToString().StartsWith("Chrome_") ? info.focus : IntPtr.Zero;
    }
    [StructLayout(LayoutKind.Sequential)] struct KeyInput {
        public ushort vk,scan;
        public uint flags,time;
        public UIntPtr extra;
    }
    // Both supported Windows targets have a 32-byte INPUT union aligned to 8.
    [StructLayout(LayoutKind.Explicit, Size=40)] struct Input {
        [FieldOffset(0)] public uint type;
        [FieldOffset(8)] public KeyInput key;
    }
    [DllImport("user32.dll")] static extern uint SendInput(uint count,Input[] keys,int size);
    [DllImport("user32.dll")]
    public static extern bool MoveWindow(IntPtr hwnd,int x,int y,int width,int height,bool repaint);
    public static void Launcher(IntPtr target) {
        if(IntPtr.Size!=8 || FocusedBrowser(target)==IntPtr.Zero) {
            ReportFocus(target);
            throw new Exception("Launcher focus");
        }
        SendLauncher();
    }
    public static bool EditorFocused(IntPtr form,IntPtr editor) {
        GuiInfo info=new GuiInfo {size=Marshal.SizeOf<GuiInfo>()};
        uint owner;
        GetWindowThreadProcessId(form,out owner);
        return owner==(uint)Environment.ProcessId && IsChild(form,editor)
            && GetGUIThreadInfo(0,ref info) && info.active==form && info.focus==editor;
    }
    public static void EditorLauncher(IntPtr form,IntPtr editor) {
        if(IntPtr.Size!=8 || !EditorFocused(form,editor)) throw new Exception("Editor focus");
        SendLauncher();
    }
    static void SendLauncher() {
        var events=new Input[4];
        ushort[] keys={0x12,0x20,0x20,0x12};
        for(int i=0;i<4;i++) {
            events[i].type=1;
            events[i].key.vk=keys[i];
            events[i].key.flags=i<2?0u:2u;
        }
        if(SendInput(4,events,Marshal.SizeOf<Input>())!=4) throw new Exception("Launcher input");
    }
    public static IntPtr Main;
    public static bool CloseChatMain(uint pid) {
        return Main != IntPtr.Zero && GetWindowThreadProcessId(Main,out var owner) != 0 &&
               owner == pid && IsWindowVisible(Main) && PostMessage(Main,0x10,IntPtr.Zero,IntPtr.Zero);
    }
    [StructLayout(LayoutKind.Sequential)] struct NotifyID { public int size;public IntPtr hwnd; public uint id; public Guid guid; }
    [StructLayout(LayoutKind.Sequential)] struct Rect {public int left,top,right,bottom;}
    [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref NotifyID icon,out Rect rect);
    // Independent shell control. Never substitute this icon for the app under test.
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct ProbeData {
        public int size;
        public IntPtr hwnd;
        public uint id, flags, message;
        public IntPtr icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string tip;
        public uint state, stateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string info;
        public uint timeout;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=64)] public string title;
        public uint infoFlags;
        public Guid guid;
        public IntPtr balloon;
    }
    [DllImport("shell32.dll",CharSet=CharSet.Unicode)] static extern bool Shell_NotifyIcon(uint op,ref ProbeData data);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr LoadIcon(IntPtr module,IntPtr id);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr CreateWindowEx(
        uint ex,string cls,string title,uint style,int x,int y,int w,int h,IntPtr parent,IntPtr menu,IntPtr instance,IntPtr param);
    [DllImport("user32.dll")] static extern bool DestroyWindow(IntPtr hwnd);
    public static void Probe(IntPtr tray) {
        var hwnd=CreateWindowEx(0,"STATIC","ClassicChat QA",0,0,0,1,1,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero);
        if(hwnd==IntPtr.Zero) throw new Exception("Control window unavailable");
        var data=new ProbeData{size=Marshal.SizeOf<ProbeData>(),hwnd=hwnd,id=1,flags=6,
            icon=LoadIcon(IntPtr.Zero,(IntPtr)32512),tip="ClassicChat QA control"};
        bool added=false;
        try {
            added=data.icon!=IntPtr.Zero && Shell_NotifyIcon(0,ref data);
            Console.WriteLine("Control icon registered: "+added+" process "+RuntimeInformation.ProcessArchitecture);
            System.Threading.Thread.Sleep(1500);
            foreach(var owner in new[]{hwnd,tray}){
                var codes=new StringBuilder();
                for(uint i=0;i<(owner==hwnd?2:12);i++){
                    var query=new NotifyID{size=Marshal.SizeOf<NotifyID>(),hwnd=owner,id=i};
                    Rect bounds;
                    int hr=Shell_NotifyIconGetRect(ref query,out bounds);
                    codes.AppendFormat(" {0}=0x{1:X8}",i,hr);
                }
                Console.WriteLine((owner==hwnd?"Control":"ClassicChat")+" GetRect"+codes);
            }
        } finally {
            if(added) Shell_NotifyIcon(2,ref data);
            DestroyWindow(hwnd);
        }
    }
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
    [DllImport("user32.dll",CharSet=CharSet.Unicode)]
    static extern IntPtr FindWindowEx(IntPtr parent,IntPtr after,string cls,string title);
    public static IntPtr Menu(uint pid){
        var menu=IntPtr.Zero;
        while ((menu=FindWindowEx(IntPtr.Zero,menu,"#32768",null))!=IntPtr.Zero) {
            GetWindowThreadProcessId(menu,out uint owner);
            if(owner==pid && IsWindowVisible(menu)) return menu;
        }
        return IntPtr.Zero;
    }
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindow(string cls,string title);
    public static IntPtr Taskbar() => FindWindow("Shell_TrayWnd", null);
    [DllImport("wtsapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool WTSQuerySessionInformation(IntPtr server,int session,int field,out IntPtr value,out int bytes);
    [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr value);
    [DllImport("user32.dll", SetLastError=true)] static extern IntPtr OpenInputDesktop(uint flags,bool inherit,uint access);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr hwnd);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
    public static void ReportDesktop(int session) {
        // WTSConnectState is 0 for Active and 4 for Disconnected.
        string state;
        if(WTSQuerySessionInformation(IntPtr.Zero,session,8,out var data,out var size)) {
            try { state=size==4 ? Marshal.ReadInt32(data).ToString() : "unknown"; }
            finally { WTSFreeMemory(data); }
        } else state="error "+Marshal.GetLastWin32Error();
        var input=OpenInputDesktop(0,false,1); // DESKTOP_READOBJECTS
        string access=input==IntPtr.Zero ? "error "+Marshal.GetLastWin32Error() : "readable";
        if(input!=IntPtr.Zero) CloseDesktop(input);
        var bar=Taskbar();
        GetWindowThreadProcessId(GetForegroundWindow(),out var foregroundPid);
        if(foregroundPid!=0) {
            try {
                using(var owner=System.Diagnostics.Process.GetProcessById((int)foregroundPid))
                    Console.WriteLine("Foreground process "+owner.ProcessName);
            } catch(ArgumentException) { Console.WriteLine("Foreground process exited"); }
        }
        Console.WriteLine($"Desktop probe session={session} state={state} input={access} foreground={GetForegroundWindow()!=IntPtr.Zero} monitors={GetSystemMetrics(80)} size={GetSystemMetrics(0)}x{GetSystemMetrics(1)} shellPresent={bar!=IntPtr.Zero} shellHung={bar!=IntPtr.Zero && IsHungAppWindow(bar)}");
    }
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
            if(cls=="mini" || cls=="settings" || cls=="capture"){
                var title=new StringBuilder(80);
                GetWindowText(hwnd,title,80);
                string t=title.ToString();
                if(IsWindowVisible(hwnd) && hwnd!=Main && (cls=="capture" ? t=="Take Screenshot" : cls=="mini" ? t=="Mini Chat" : t=="Settings" || t=="ClassicChat Settings")){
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
    [DllImport("user32.dll")] static extern bool SetPhysicalCursorPos(int x,int y);
    [DllImport("user32.dll")] static extern bool GetPhysicalCursorPos(out CursorPoint point);
    [StructLayout(LayoutKind.Sequential)] struct CursorPoint {public int x,y;}
    [DllImport("user32.dll")] static extern void mouse_event(uint flags,uint x,uint y,uint data,UIntPtr extra);
    public static int[] TrayPoint(IntPtr tray) {
        uint id=TrayId(tray);
        var info=new NotifyID{size=Marshal.SizeOf<NotifyID>(),hwnd=tray,id=id};
        if(id==uint.MaxValue || Shell_NotifyIconGetRect(ref info,out Rect r)!=0 ||
           r.right<=r.left || r.bottom<=r.top) return null;
        return new[]{(r.left+r.right)/2,(r.top+r.bottom)/2};
    }
    public static bool PositionTrayCursor(int x,int y) => SetPhysicalCursorPos(x,y);
    public static bool ClickTray(IntPtr tray,int x,int y) {
        var p=TrayPoint(tray);
        if(p==null || x!=p[0] || y!=p[1] || !GetPhysicalCursorPos(out var at) ||
           x!=at.x || y!=at.y) return false;
        mouse_event(8,0,0,0,UIntPtr.Zero);
        mouse_event(16,0,0,0,UIntPtr.Zero);
        return true;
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
[ClassicTrayTest]::ReportDesktop($process.SessionId)
function Find-ClassicWindow([string]$ClassName) {
    $process.Refresh()
    foreach ($thread in $process.Threads) {
        $handle = [ClassicTrayTest]::Find($AppProcessId,$thread.Id,$ClassName)
        if ($handle -ne [IntPtr]::Zero) { return $handle }
    }
    return [IntPtr]::Zero
}
trap {
    Write-Host "::error::Tray check failed at $($_.ScriptStackTrace.Split([char]10)[0])"
    break
}
function Wait-ClassicCondition([string]$Label,[scriptblock]$Condition) {
    for ($i=0;$i -lt 60;$i++) {
        if (& $Condition) { Write-Output "PASS $Label"; return }
        Start-Sleep -Milliseconds 200
    }
    Write-Host "::error::Timeout waiting for $Label"
    throw "Timeout waiting for $Label"
}
$config = Join-Path $env:APPDATA 'io.github.stack1245.classicchat/settings.json'
[ClassicTrayTest]::Main=$main
if ($env:INTERACTION -match '^tray-(125|150|175)$') {
    $scale = [int]$Matches[1] / 100
    $dpi = [ClassicTrayTest]::GetDpiForWindow($main)
    $frame = [Windows.Automation.AutomationElement]::FromHandle($main).Current.BoundingRectangle
    Write-Host "Display DPI $dpi main $frame"
    if ($dpi -ne 96*$scale) { throw 'Wrong effective DPI' }
    $x,$y,$width,$height = [ClassicTrayTest]::WorkArea()
    Write-Host "Work area $x,$y,$width,$height"
    $w = [Math]::Min([double]$width,912*$scale)
    $h = [Math]::Min([double]$height,596*$scale)
    if ($frame.Width -ne $w -or $frame.Height -ne $h -or
        $frame.X -ne $x+[Math]::Floor(($width-$w)/2) -or $frame.Y -ne $y+[Math]::Floor(($height-$h)/2)) {
        throw "Unexpected first main window frame $frame"
    }
}
if ($JumpList) {
    & "$PSScriptRoot/jumplist.ps1" -Owner $process
    return
}
$labels = @('Copy app info: ClassicChat 1.0.0','Reload','Open ClassicChat window','Open companion window','Log out','Quit')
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
    # Use Explorer's normal foreground handoff only with an unambiguous icon.
    $clickedIcon = $false
    $xy = [ClassicTrayTest]::TrayPoint($tray)
    if ($xy -and [ClassicTrayTest]::PositionTrayCursor($xy[0],$xy[1])) {
        try {
            $hit = [Windows.Automation.AutomationElement]::FromPoint([Windows.Point]::new($xy[0],$xy[1]))
            if ($hit -and $hit.Current.Name -eq 'ClassicChat' -and
                $hit.Current.ControlType -eq [Windows.Automation.ControlType]::Button -and
                (Get-Process -Id $hit.Current.ProcessId -ErrorAction Ignore).ProcessName -eq 'explorer') {
                $clickedIcon = [ClassicTrayTest]::ClickTray($tray,$xy[0],$xy[1])
            }
        } catch [Windows.Automation.ElementNotAvailableException] { $clickedIcon = $false }
    }
    if (!$clickedIcon) { [ClassicTrayTest]::Notify($AppProcessId,$tray,$false) }
    Write-Host "Tray menu $Index via physical icon=$clickedIcon"
    Wait-ClassicCondition 'native menu opened' { ([ClassicTrayTest]::Menu($AppProcessId)) -ne [IntPtr]::Zero }
    $invoked = $false
    for ($attempt=0;$attempt -lt 25;$attempt++) {
        Start-Sleep -Milliseconds 150
        $hwnd = [ClassicTrayTest]::Menu($AppProcessId)
        if ($hwnd -eq [IntPtr]::Zero -or ![ClassicTrayTest]::IsWindowVisible($hwnd)) { continue }
        $menu = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
        if ($env:TRAY_IMAGE -eq 'true' -and !$attempt -and ($Index -eq 2 -or
            ($env:CHECK_CONTRAST -eq 'true' -and ($Index -eq 1 -or
                ($Index -eq 0 -and [ClassicTrayTest]::HighContrast()))))) {
            Add-Type -AssemblyName System.Drawing
            Start-Sleep -Milliseconds 450
            $box = $menu.Current.BoundingRectangle
            if ($box.IsEmpty -or $box.Width -lt 100 -or $box.Width -gt 600 -or
                $box.Height -lt 80 -or $box.Height -gt 450 -or [ClassicTrayTest]::Menu($AppProcessId) -ne $hwnd) {
                throw 'Unexpected menu bounds or owner'
            }
            Write-Host "Menu bounds $box"
            $bitmap = [Drawing.Bitmap]::new([int]$box.Width,[int]$box.Height)
            $graphics = [Drawing.Graphics]::FromImage($bitmap)
            try {
                $graphics.CopyFromScreen($box.X,$box.Y,0,0,$bitmap.Size)
                $file = switch ($Index) { 0 {'tray-contrast.png'} 1 {'tray-restored.png'} 2 {'tray.png'} }
                $bitmap.Save((Join-Path $env:RUNNER_TEMP $file),[Drawing.Imaging.ImageFormat]::Png)
                Write-Host "Menu bounds $box background $($bitmap.GetPixel(8,8))"
                if ($env:CHECK_CONTRAST -eq 'true') {
                    if ($bitmap.Width -ne 267 -or $bitmap.Height -ne 179) { throw "Unexpected menu size $box" }
                    foreach ($row in 0..5) {
                        $y = 14 + 28*$row
                        $bg = $bitmap.GetPixel(8,$y)
                        $ink = 0
                        if ($Index -eq 0) {
                            $rgb = $bg.R + 256*$bg.G + 65536*$bg.B
                            if ($rgb -notin @([ClassicTrayTest]::GetSysColor(4),[ClassicTrayTest]::GetSysColor(13))) {
                                throw "Unexpected high contrast background $rgb"
                            }
                        }
                        foreach ($u in 12..175) {
                            foreach ($v in ($y-8)..($y+8)) {
                                $p = $bitmap.GetPixel($u,$v)
                                if ([Math]::Abs([int]$p.R-$bg.R)+[Math]::Abs([int]$p.G-$bg.G)+[Math]::Abs([int]$p.B-$bg.B) -gt 270) { $ink++ }
                            }
                        }
                        if ($ink -lt 25) { throw "Missing visible text in row $row of $file" }
                    }
                    Write-Host "PASS contrast drawing $file"
                }
            } finally {
                $graphics.Dispose()
                $bitmap.Dispose()
            }
        }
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
    if (!$invoked) {
        Write-Host "::error::Tray command index=$Index popup=$hwnd expected=$($labels.Count) accessible=$($items.Count)"
        throw 'Native menu or accessible items missing'
    }
    Start-Sleep -Milliseconds 600
    Write-Output "Invoked $($labels[$Index])"
}
function Test-ClassicRecall([IntPtr]$Window,[string]$Label,[string]$phase) {
    try {
        Wait-ClassicCondition "$Label browser focused before minimize after $phase" {
            [ClassicTrayTest]::FocusedBrowser($Window) -ne [IntPtr]::Zero
        }
    } catch {
        [ClassicTrayTest]::ReportFocus($Window,$true)
        throw
    }
    $browser = [ClassicTrayTest]::FocusedBrowser($Window)
    if (!$browser.ToInt64()) { throw 'Browser lost focus' }
    $null = [ClassicTrayTest]::ShowWindowAsync($Window,6)
    Wait-ClassicCondition "$Label minimized" { [ClassicTrayTest]::IsIconic($Window) }
    $start = [Diagnostics.ProcessStartInfo]::new($Owner.Path)
    $start.UseShellExecute = $false
    $start.WindowStyle = [Diagnostics.ProcessWindowStyle]::Normal
    if ($Label -eq 'mini') { $start.ArgumentList.Add('--open-companion') }
    $launcher = $null
    try {
        if (Get-Command Show-ClassicTestLauncher -CommandType Function -ErrorAction Ignore) {
            $launcher = [Windows.Forms.Form]::new()
            Show-ClassicTestLauncher $launcher
            if (![ClassicTrayTest]::IsIconic($Window)) { throw 'Window restored before duplicate launch' }
        }
        if ($launcher -and [LaunchFocus]::GetForegroundWindow() -ne $launcher.Handle) {
            throw 'Foreground changed before duplicate launch'
        }
        $second = [Diagnostics.Process]::Start($start)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (!$second.WaitForExit(50)) {
            if ($launcher) { [Windows.Forms.Application]::DoEvents() }
            if ($timer.ElapsedMilliseconds -ge 15000) { throw 'Duplicate process did not exit' }
        }
        if ($second.ExitCode -ne 0) { throw 'Duplicate process failed to exit cleanly' }
        if ($launcher) {
            try {
                Wait-ClassicCondition "$Label restored before launcher disposal" {
                    foreach ($sample in 1..6) {
                        if ($sample -gt 1) { Start-Sleep -Milliseconds 100 }
                        [Windows.Forms.Application]::DoEvents()
                        if ([ClassicTrayTest]::FocusedBrowser($Window) -ne $browser) { return $false }
                    }
                    return $true
                }
            } catch {
                [ClassicTrayTest]::ReportFocus($Window,$true)
                Write-Host "::error::Duplicate $Label original browser=$browser actual=$([ClassicTrayTest]::FocusedBrowser($Window))"
                throw
            }
        }
    } finally {
        if ($launcher) { $launcher.Dispose() }
    }
    # A single focus sample can catch the middle of the restore animation.
    try {
        Wait-ClassicCondition "$Label duplicate restored stable original browser focus" {
            foreach ($sample in 1..3) {
                if ($sample -gt 1) { Start-Sleep -Milliseconds 100 }
                if ($Owner.HasExited -or [ClassicTrayTest]::FocusedBrowser($Window) -ne $browser) { return $false }
            }
            return $true
        }
    } catch {
        [ClassicTrayTest]::ReportFocus($Window,$true)
        throw
    }
}
function Test-ClassicCompanionFrame([IntPtr]$Window) {
    if ($env:INTERACTION -notmatch '^tray-(125|150|175)$') { return }
    $ratio = [int]$Matches[1] / 100
    $left,$top,$workWidth,$workHeight = [ClassicTrayTest]::WorkArea()
    $frame = [Windows.Automation.AutomationElement]::FromHandle($Window).Current.BoundingRectangle
    $actualDpi = [ClassicTrayTest]::GetDpiForWindow($Window)
    Write-Host "Companion DPI $actualDpi frame $frame"
    # Round logical limits before scaling, then center using whole device pixels.
    $logicalWidth = [Math]::Min(440.0,[Math]::Floor($workWidth/(2*$ratio)-12+0.5))
    $logicalHeight = [Math]::Min(572.0,[Math]::Floor($workHeight/$ratio-24+0.5))
    $expectedWidth = [Math]::Floor($logicalWidth*$ratio+0.5)
    $expectedHeight = [Math]::Floor($logicalHeight*$ratio+0.5)
    if ($actualDpi -ne 96*$ratio -or $frame.Width -ne $expectedWidth -or
        $frame.Height -ne $expectedHeight -or
        $frame.X -ne $left+[Math]::Floor(($workWidth-$expectedWidth)/2) -or
        $frame.Bottom -ne $top+$workHeight-12*$ratio) {
        throw "Unexpected companion geometry $frame at $actualDpi DPI"
    }
}
function Test-ClassicKeys {
    [ClassicTrayTest]::ReportInitialFocus($main)
    Wait-ClassicCondition 'first launch stabilizes on the main browser without recall' {
        $browser = [ClassicTrayTest]::FocusedBrowser($main)
        if ($browser -eq [IntPtr]::Zero) { return $false }
        Start-Sleep -Milliseconds 500
        [ClassicTrayTest]::FocusedBrowser($main) -eq $browser
    }
    Write-Host '::notice::Initial main WebView focused without recall'
    Test-ClassicRecall $main 'main' 'initial launch'
    [ClassicTrayTest]::Launcher($main)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        $mini = Find-ClassicWindow 'mini'
        if ($mini -ne [IntPtr]::Zero) { break }
        Start-Sleep -Milliseconds 10
    } while ($timer.ElapsedMilliseconds -lt 12000)
    if ($mini -eq [IntPtr]::Zero) { throw 'Alt+Space did not show companion' }
    Write-Host "First visible companion observed after $($timer.ElapsedMilliseconds) ms from launcher return"
    Test-ClassicCompanionFrame $mini
    if ([ClassicTrayTest]::GetMenu($mini) -ne [IntPtr]::Zero) { throw 'Unexpected companion menu bar' }
    Test-ClassicRecall $mini 'mini' 'shortcut'
    Test-ClassicCompanionFrame $mini
    [ClassicTrayTest]::Launcher($mini)
    try {
        Wait-ClassicCondition 'Alt+Space hides companion and returns focus to main' {
            ![ClassicTrayTest]::IsWindowVisible($mini) -and [ClassicTrayTest]::FocusedBrowser($main) -ne [IntPtr]::Zero
        }
    } catch {
        Write-Host "::error::After Alt+Space companion visible=$([ClassicTrayTest]::IsWindowVisible($mini))"
        [ClassicTrayTest]::ReportFocus($main)
        throw
    }
    Start-Sleep -Milliseconds 400
    if ([ClassicTrayTest]::IsWindowVisible($mini)) { throw 'Companion reopened on key release' }
    [ClassicTrayTest]::Launcher($main)
    Wait-ClassicCondition 'Alt+Space restores same focused companion' {
        [ClassicTrayTest]::FocusedBrowser($mini) -ne [IntPtr]::Zero
    }
    # Never send the next shortcut on a transient focus sample. A second
    # toggle on key release is still a failure, even if the window reopens.
    try {
        Wait-ClassicCondition 'recalled companion retains browser focus' {
            $focused = [ClassicTrayTest]::FocusedBrowser($mini)
            foreach ($sample in 1..5) {
                if ($sample -gt 1) { Start-Sleep -Milliseconds 100 }
                if (![ClassicTrayTest]::IsWindowVisible($mini)) { throw 'Companion hidden on key release' }
                if ($focused -eq [IntPtr]::Zero -or [ClassicTrayTest]::FocusedBrowser($mini) -ne $focused) { return $false }
            }
            return $true
        }
    } catch {
        [ClassicTrayTest]::ReportFocus($mini,$true)
        throw
    }
    Test-ClassicCompanionFrame $mini
    Write-Output 'PASS companion has no native menu bar'
    # An editor owned by the isolated test host, outside the app and its WebViews.
    [ClassicTrayTest]::Launcher($mini)
    Wait-ClassicCondition 'companion hidden before external call' { ![ClassicTrayTest]::IsWindowVisible($mini) }
    Add-Type -AssemblyName System.Windows.Forms
    $form = [System.Windows.Forms.Form]::new()
    try {
        $editor = [System.Windows.Forms.TextBox]::new()
        $editor.Text = 'sample draft'
        $form.Controls.Add($editor)
        $form.Show()
        $form.Activate()
        $null = $editor.Focus()
        Wait-ClassicCondition 'external editor focused' {
            [System.Windows.Forms.Application]::DoEvents()
            [ClassicTrayTest]::EditorFocused($form.Handle,$editor.Handle)
        }
        foreach ($length in 0,3) {
            $editor.Select(4,$length)
            [ClassicTrayTest]::EditorLauncher($form.Handle,$editor.Handle)
            Wait-ClassicCondition 'external Alt+Space focuses existing companion' {
                [System.Windows.Forms.Application]::DoEvents()
                [ClassicTrayTest]::FocusedBrowser($mini) -ne [IntPtr]::Zero
            }
            [ClassicTrayTest]::Launcher($mini)
            # Dispatch activation messages while Windows transfers focus back.
            # Require the same selection for 250 ms, including after key release.
            $elapsed = [Diagnostics.Stopwatch]::StartNew()
            $stable = [Diagnostics.Stopwatch]::new()
            $confirmed = $false
            do {
                [System.Windows.Forms.Application]::DoEvents()
                $hidden = ![ClassicTrayTest]::IsWindowVisible($mini)
                $focused = [ClassicTrayTest]::EditorFocused($form.Handle,$editor.Handle)
                $intact = $editor.Text -ceq 'sample draft'
                $start = $editor.SelectionStart
                $actual = $editor.SelectionLength
                if ($hidden -and $focused -and $intact -and $start -eq 4 -and $actual -eq $length) {
                    $stable.Start()
                    if ($stable.ElapsedMilliseconds -ge 250) { $confirmed = $true; break }
                } else {
                    $stable.Reset()
                }
                Start-Sleep -Milliseconds 15
            } while ($elapsed.ElapsedMilliseconds -lt 12000)
            if (!$confirmed) {
                [ClassicTrayTest]::ReportFocus($form.Handle,$true)
                Write-Host "::error::External return hidden=$hidden editor=$focused draft=$intact selection=$start,$actual expected=4,$length"
                throw 'External editor did not retain its original focus and selection'
            }
            Write-Output "PASS external editor stable selection 4,$length"
        }
    } finally {
        $form.Dispose()
    }
}
function Test-ClassicInfo {
    Invoke-ClassicMenu 0
    $infoPath = Join-Path $env:LOCALAPPDATA 'io.github.stack1245.classicchat/device-id'
    $arch = if ($env:RUNNER_ARCH -eq 'ARM64') { 'arm64' } else { 'x86_64' }
    Wait-ClassicCondition 'app info copied' {
        $text = (Get-Clipboard -Raw) -replace "\r\n","`n"
        $text -cmatch '^name: ClassicChat\nversion: 1\.0\.0\nlocale: ([a-zA-Z0-9-]+)\ndevice_id: ([0-9a-f-]{36})\nos_name: Windows_NT\nos_version: [0-9.]+\narch: (arm64|x86_64)\n\z' -and
            $Matches[1] -eq (Get-Culture).Name -and $Matches[3] -ceq $arch -and
            (Test-Path $infoPath) -and $Matches[2] -ceq (Get-Content $infoPath -Raw)
    }
    $firstInfo = Get-Clipboard -Raw
    Set-Clipboard -Value 'reset'
    Invoke-ClassicMenu 0
    Wait-ClassicCondition 'repeat copy retains profile identifier' { (Get-Clipboard -Raw) -ceq $firstInfo }

    Write-Host '::notice::Verified app information fields and repeat copy'
}
if ($InfoOnly) {
    Wait-ClassicCondition 'notification area ready' { (Find-ClassicWindow 'tray_icon_app') -ne [IntPtr]::Zero }
    $tray = Find-ClassicWindow 'tray_icon_app'
    Set-Clipboard -Value 'reset'
    Test-ClassicInfo
    return
}
[ClassicTrayTest]::ReportFocus($main)
$keyboardFailure = $null
try {
    Test-ClassicKeys
} catch {
    $keyboardFailure = $_
    if ($_.Exception.GetBaseException().Message -in 'Launcher focus','Launcher input') {
        Write-Host "::error::$($_.Exception.GetBaseException().Message)"
    }
    [ClassicTrayTest]::ReportFocus($main)
    $process.Refresh()
    $prefs = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    Write-Output "Launcher target=$($prefs.launcherTarget) enabled=$($prefs.shortcutEnabled) responding=$($process.Responding)"
    Write-Warning "Keyboard check failed: $_"
}
Write-Output "Taskbar present: $([ClassicTrayTest]::HasTray()) in session $($process.SessionId)"
if (![ClassicTrayTest]::HasTray()) {
    throw 'Tray interaction unavailable on a runner without a taskbar.'
}
Wait-ClassicCondition 'native tray window ready' { (Find-ClassicWindow 'tray_icon_app') -ne [IntPtr]::Zero }
$tray = Find-ClassicWindow 'tray_icon_app'
[ClassicTrayTest]::Probe($tray)
if (![ClassicTrayTest]::CloseChatMain($AppProcessId)) { throw 'Initial close failed' }
Wait-ClassicCondition 'hidden' { ![ClassicTrayTest]::IsWindowVisible($main) }
Invoke-ClassicMenu 2
Wait-ClassicCondition 'main restored' { [ClassicTrayTest]::IsWindowVisible($main) }
Test-ClassicRecall $main 'main' 'tray menu'
Invoke-ClassicMenu 3
Wait-ClassicCondition 'mini opened' { (Find-ClassicWindow 'mini') -ne [IntPtr]::Zero }
$mini = Find-ClassicWindow 'mini'
[ClassicTrayTest]::Notify($AppProcessId,$tray,$true)
Wait-ClassicCondition 'left release hides only companion' { ![ClassicTrayTest]::IsWindowVisible($mini) -and [ClassicTrayTest]::IsWindowVisible($main) }
[ClassicTrayTest]::Notify($AppProcessId,$tray,$true)
Wait-ClassicCondition 'left release restores same companion' { (Find-ClassicWindow 'mini') -eq $mini -and [ClassicTrayTest]::IsWindowVisible($main) }
Test-ClassicRecall $mini 'mini' 'tray click'
if ($env:CHECK_DISPLAY_CHANGE -eq 'true') {
    & "$PSScriptRoot/display-scale.ps1" -ResolutionOnly
    if (![ClassicTrayTest]::MoveWindow($mini,60,60,800,500,$true)) { throw 'Resize failed' }
    Wait-ClassicCondition 'expanded companion at Full HD' {
        [Windows.Automation.AutomationElement]::FromHandle($mini).Current.BoundingRectangle.Width -eq 800
    }
    [ClassicTrayTest]::FinishMove($mini)
    $frame = [Windows.Automation.AutomationElement]::FromHandle($mini).Current.BoundingRectangle
    if ($frame -ne [Windows.Rect]::new(60,60,800,500)) { throw "Move completion shifted companion to $frame" }
    Write-Host '::notice::Companion kept 60,60 800x500 after WM_EXITSIZEMOVE'
    [TestDisplay]::SelectResolution(1024,768)
    Wait-ClassicCondition 'visible companion fits new work area without recall' {
        (Find-ClassicWindow 'mini') -eq $mini -and [ClassicTrayTest]::IsWindowVisible($mini) -and
            [Windows.Automation.AutomationElement]::FromHandle($mini).Current.BoundingRectangle.Width -eq 500
    }
    Write-Host '::notice::Display change 1920x1080 to 1024x768 resized visible companion from 800 to 500'
}
if ($env:CHECK_CONTRAST -eq 'true') {
    if ([ClassicTrayTest]::HighContrast()) { throw 'Expected default desktop' }
    try {
        [ClassicTrayTest]::SetContrast($true)
        Wait-ClassicCondition 'high contrast on' { [ClassicTrayTest]::HighContrast() }
        Start-Sleep 3
        Invoke-ClassicMenu 0
        Wait-ClassicCondition 'copy in high contrast' { (Get-Clipboard -Raw) -match '^name: ClassicChat' }
    } finally {
        [ClassicTrayTest]::SetContrast($false)
    }
    Wait-ClassicCondition 'high contrast off' { ![ClassicTrayTest]::HighContrast() }
    Start-Sleep 3
}
Test-ClassicInfo
Wait-ClassicCondition 'both chat documents available before tray reload' {
    (Get-ChatDocumentId $main) -and (Get-ChatDocumentId $mini)
}
$mainBefore = Get-ChatDocumentId $main
$miniBefore = Get-ChatDocumentId $mini
Start-Sleep 1
if (!$mainBefore -or !$miniBefore -or (Get-ChatDocumentId $main) -ne $mainBefore -or
    (Get-ChatDocumentId $mini) -ne $miniBefore) { throw 'Unstable documents before tray reload' }
Invoke-ClassicMenu 1
Wait-ClassicCondition 'tray reload replaces both documents in their original windows' {
    $after = Get-ChatDocumentId $main
    $miniAfter = Get-ChatDocumentId $mini
    $after -and $after -ne $mainBefore -and $miniAfter -and $miniAfter -ne $miniBefore -and
        (Find-ClassicWindow 'mini') -eq $mini -and !$process.HasExited
}
Write-Host '::notice::Tray Reload replaced both documents without replacing their windows'
if ($env:CHECK_RELOAD_DRAFT -eq 'true') {
    . "$PSScriptRoot/draft-editor.ps1"
    $draft = 'companion draft 456'
    $draftEditor = Test-Editor 'Mini Chat' $draft -WriteDraft -SelectSuffix
    [ClassicTrayTest]::Notify($AppProcessId,$tray,$true)
    Wait-ClassicCondition 'hide companion with draft' { ![ClassicTrayTest]::IsWindowVisible($mini) }
    Invoke-ClassicMenu 3
    Wait-ClassicCondition 'restore companion with draft' { [ClassicTrayTest]::FocusedBrowser($mini) -ne [IntPtr]::Zero }
    Test-DraftSelection $draftEditor '456' 'recall'
    Test-Editor 'Mini Chat' $draft
    Write-Host '::notice::Companion recall preserved draft and selection'
    $draftEditor = Test-Editor 'Mini Chat' $draft -SelectSuffix
    $mainBefore = Get-ChatDocumentId $main
    $miniBefore = Get-ChatDocumentId $mini
    if (!$mainBefore -or !$miniBefore) { throw 'Missing documents before draft test' }
    Invoke-ClassicMenu 1
    $deadline = [DateTime]::UtcNow.AddSeconds(45)
    do {
        Start-Sleep -Milliseconds 250
        $after = Get-ChatDocumentId $main
        if ($after -and $after -ne $mainBefore) { break }
    } while ([DateTime]::UtcNow -lt $deadline)
    if (!$after -or $after -eq $mainBefore) {
        $root = [Windows.Automation.AutomationElement]::FromHandle($main)
        $docs = $root.FindAll([Windows.Automation.TreeScope]::Descendants,
            [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,
                [Windows.Automation.ControlType]::Document))
        $challenge = @($docs | Where-Object { $_.Current.Name -match 'Just a moment|Attention Required|Access denied' }).Count
        Write-Host "::error::Second reload documents=$($docs.Count) unchanged=$($after -eq $mainBefore) challenge=$challenge miniSame=$((Get-ChatDocumentId $mini) -eq $miniBefore)"
        throw 'Second Reload did not produce a new ChatGPT document'
    }
    if ((Get-ChatDocumentId $mini) -ne $miniBefore) {
        Write-Host '::error::Draft companion document changed on second reload'
        throw 'Expected active companion document to remain'
    }
    Test-DraftSelection $draftEditor '456' 'Reload'
    Test-Editor 'Mini Chat' $draft
    Write-Host '::notice::Tray Reload preserved companion draft and selection'
}
try {
    if ($env:INTERACTION -match '^tray-(125|150|175)$') {
        $ratio = [int]$Matches[1] / 100
        $exePath = $process.MainModule.FileName
        $target = [Windows.Rect]::new(65,73,384*$ratio+1,360*$ratio+1)
        if (![ClassicTrayTest]::MoveWindow($mini,65,73,$target.Width,$target.Height,$true)) { throw 'Move failed' }
        Wait-ClassicCondition 'custom companion frame' {
            [Windows.Automation.AutomationElement]::FromHandle($mini).Current.BoundingRectangle -eq $target
        }
        [ClassicTrayTest]::FinishMove($mini)
        [ClassicTrayTest]::Notify($AppProcessId,$tray,$true)
        Wait-ClassicCondition 'custom frame hidden' { ![ClassicTrayTest]::IsWindowVisible($mini) }
        Invoke-ClassicMenu 3
        Wait-ClassicCondition 'custom frame recalled' {
            (Find-ClassicWindow 'mini') -eq $mini -and [ClassicTrayTest]::IsWindowVisible($mini) -and
                [Windows.Automation.AutomationElement]::FromHandle($mini).Current.BoundingRectangle -eq $target
        }
        Invoke-ClassicMenu 5
        if (!$process.WaitForExit(15000) -or $process.ExitCode -ne 0) { throw 'First quit failed' }
        $process = Start-Process -FilePath $exePath -WindowStyle Hidden -PassThru
        $AppProcessId = $process.Id
        Wait-ClassicCondition 'restart main' {
            $process.Refresh()
            $process.MainWindowTitle -eq 'ClassicChat'
        }
        $main = $process.MainWindowHandle
        [ClassicTrayTest]::Main = $main
        Wait-ClassicCondition 'restart tray' { (Find-ClassicWindow 'tray_icon_app') -ne [IntPtr]::Zero }
        $tray = Find-ClassicWindow 'tray_icon_app'
        Invoke-ClassicMenu 3
        Wait-ClassicCondition 'restart companion' { (Find-ClassicWindow 'mini') -ne [IntPtr]::Zero }
        $mini = Find-ClassicWindow 'mini'
        foreach ($delay in 0,1500) {
            Start-Sleep -Milliseconds $delay
            $actual = [Windows.Automation.AutomationElement]::FromHandle($mini).Current.BoundingRectangle
            Write-Host "Restart frame $actual expected $target"
            if ($actual -ne $target) { throw 'Companion frame changed across restart' }
        }
        Write-Host "::notice::Companion retained $target on recall and restart at scale $ratio"
    }
    $exePath = $process.MainModule.FileName
    $oldId = $process.Id
    $settingsHash = (Get-FileHash -LiteralPath $config).Hash
    Invoke-ClassicMenu 4
    if (!$process.WaitForExit(20000) -or $process.ExitCode -ne 0) { throw 'Logout did not exit cleanly' }
    $findReplacement = {
        Get-Process -Name classicchat -ErrorAction SilentlyContinue | Where-Object {
            $_.Id -ne $oldId -and $_.Path -eq $exePath -and $_.MainWindowTitle -eq 'ClassicChat'
        }
    }
    Wait-ClassicCondition 'logout restarts the same executable once' { @(& $findReplacement).Count -eq 1 }
    $process = & $findReplacement
    # Get-Process discovers the PID without retaining a waitable process
    # handle. Open it while the replacement is alive to read its exit code.
    $replacementHandle = $process.SafeHandle
    if ($replacementHandle.IsInvalid) { throw 'Cannot observe replacement process exit' }
    $AppProcessId = $process.Id
    $main = $process.MainWindowHandle
    [ClassicTrayTest]::Main = $main
    Wait-ClassicCondition 'new main and tray without companion' {
        [ClassicTrayTest]::IsWindowVisible($main) -and (Find-ClassicWindow 'mini') -eq [IntPtr]::Zero -and
            (Find-ClassicWindow 'tray_icon_app') -ne [IntPtr]::Zero
    }
    $tray = Find-ClassicWindow 'tray_icon_app'
    if ((Get-FileHash -LiteralPath $config).Hash -ne $settingsHash) { throw 'Logout changed native settings' }
    Write-Host '::notice::Logout restarted app with new PID, main window, tray and unchanged settings'
    Invoke-ClassicMenu 5
    if (!$process.WaitForExit(15000)) {
        Write-Host '::error::Replacement still running 15 seconds after tray quit'
        throw 'Replacement quit timed out'
    }
    if ($process.ExitCode -ne 0) {
        Write-Host "::error::Replacement exited with code [$($process.ExitCode)]"
        throw 'Replacement exit code was not zero'
    }
    Write-Host '::notice::Replacement exited with code 0 after tray quit'
    Write-Output 'PASS tray quit'
    if ($keyboardFailure) { throw $keyboardFailure }
} finally {
    if ($process.Id -ne $Owner.Id -and !$process.HasExited) {
        Stop-Process -InputObject $process
        $process.WaitForExit()
    }
}
