using namespace System.Windows.Automation
param([int]$AppId, [int]$BrowserId)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true' -or
    $env:CLASSICCHAT_DRAFT_TEST -ne 'selection' -or $env:CLASSICCHAT_TEST_ID -notmatch '^[a-f0-9]{32}$' -or
    $AppId -le 0 -or $BrowserId -le 0) { throw 'Isolated Windows desktop required' }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
$path = Join-Path $env:RUNNER_TEMP "classicchat-$($env:CLASSICCHAT_TEST_ID).png"
if (Test-Path -LiteralPath $path) { throw 'Unexpected existing image' }
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class ImageDialogs {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr hwnd,uint flags);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
    delegate bool Visit(IntPtr child, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, Visit visit, IntPtr data);
    [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr child);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern int GetClassName(IntPtr child, System.Text.StringBuilder name, int size);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern int GetWindowText(IntPtr child, System.Text.StringBuilder name, int size);
    public static string Title(IntPtr hwnd) {
        var name = new System.Text.StringBuilder(80);
        GetWindowText(hwnd,name,name.Capacity);
        return name.ToString();
    }
    public static Dictionary<int,IntPtr> Controls(IntPtr hwnd) {
        var found = new Dictionary<int,IntPtr>();
        EnumChildWindows(hwnd,(child,data)=>{
            if (!IsWindowVisible(child)) return true;
            int id=GetDlgCtrlID(child);
            var name=new System.Text.StringBuilder(80);
            GetClassName(child,name,name.Capacity);
            if ((id==1001 && name.ToString()=="Edit") ||
                (id==1 && name.ToString()=="Button" && Title(child).Replace("&","")=="Save"))
                found[id]=child;
            return true;
        },IntPtr.Zero);
        return found;
    }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr length,
        System.Text.StringBuilder text, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetGUIThreadInfo(uint id, ref Info info);
    [StructLayout(LayoutKind.Sequential)]
    struct Info {
        public int size, flags;
        public IntPtr active, focus, capture, menu, move, caret;
        public int x,y,right,bottom;
    }
    public static bool Ready(IntPtr dialog) {
        var info = new Info { size=Marshal.SizeOf<Info>() };
        return GetForegroundWindow()==dialog && GetGUIThreadInfo(0,ref info)!=0 &&
            Controls(dialog).TryGetValue(1001,out var edit) && info.focus==edit;
    }
    public static void Verify(IntPtr dialog, string path) {
        var actual = new System.Text.StringBuilder(path.Length+2);
        if (SendMessageTimeout(Controls(dialog)[1001],0x000D,(IntPtr)actual.Capacity,actual,2,3000,out _)==IntPtr.Zero ||
            actual.ToString()!=path) throw new Exception("Save path mismatch");
    }
    public static int Visible;
    public static IntPtr[] Owned(int app, int browser) {
        var result=new List<IntPtr>();
        IntPtr hwnd=IntPtr.Zero;
        Visible=0;
        while ((hwnd=FindWindowEx(IntPtr.Zero,hwnd,"#32770",null))!=IntPtr.Zero) {
            if (!IsWindowVisible(hwnd)) continue;
            Visible++;
            GetWindowThreadProcessId(hwnd,out uint pid);
            GetWindowThreadProcessId(GetAncestor(hwnd,3),out uint root);
            if (pid==app || pid==browser || root==app || root==browser) result.Add(hwnd);
        }
        return result.ToArray();
    }
}
'@
$edits = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Edit)
$buttons = [PropertyCondition]::new([AutomationElement]::ControlTypeProperty,[ControlType]::Button)
$submitted = $false
for ($attempt=0; $attempt -lt 80; $attempt++) {
    Start-Sleep -Milliseconds 250
    $owned = [ImageDialogs]::Owned($AppId,$BrowserId)
    if ($owned.Count -ne 1) { continue }
    $native = [ImageDialogs]::Controls($owned[0])
    $title = [ImageDialogs]::Title($owned[0])
    if ($attempt % 10 -eq 0) {
        Write-Host "::notice::Image picker title=$title native IDs=$($native.Keys -join ',')"
    }
    if ($native.ContainsKey(1001) -and $native.ContainsKey(1)) {
        # The shell populates the initial file name asynchronously.
        Start-Sleep -Milliseconds 1200
        if ([ImageDialogs]::Owned($AppId,$BrowserId) -notcontains $owned[0]) { continue }
        if (![ImageDialogs]::Ready($owned[0])) { continue }
        if ($path -notmatch '^[a-zA-Z0-9_:.\\ -]+$') { throw 'Unexpected runner path' }
        [Windows.Forms.SendKeys]::SendWait('^a')
        if (![ImageDialogs]::Ready($owned[0])) { throw 'Save dialog lost focus' }
        [Windows.Forms.SendKeys]::SendWait($path)
        Start-Sleep -Milliseconds 350
        [ImageDialogs]::Verify($owned[0],$path)
        if (![ImageDialogs]::Ready($owned[0])) { throw 'Save dialog lost focus' }
        [Windows.Forms.SendKeys]::SendWait('{ENTER}')
        $submitted = $true
        break
    }
    $dialog = [AutomationElement]::FromHandle($owned[0])
    $file = @($dialog.FindAll([TreeScope]::Descendants,$edits) |
        Where-Object { $_.Current.AutomationId -eq '1001' -and $_.Current.IsEnabled })
    $save = @($dialog.FindAll([TreeScope]::Descendants,$buttons) |
        Where-Object { $_.Current.AutomationId -eq '1' -and $_.Current.Name -eq 'Save' })
    if ($file.Count -ne 1 -or $save.Count -ne 1) { continue }
    $value = $file[0].GetCurrentPattern([ValuePattern]::Pattern)
    $value.SetValue($path)
    if ($value.Current.Value -cne $path) { throw 'Save path mismatch' }
    $save[0].GetCurrentPattern([InvokePattern]::Pattern).Invoke()
    $submitted = $true
    break
}
if (!$submitted) {
    $png = @(Get-ChildItem -LiteralPath "$HOME/Downloads" -Filter '*.png' -ErrorAction Ignore)
    Write-Host "::error::Save dialog unavailable, title=$title native=$($native.Keys -join ',') visible=$([ImageDialogs]::Visible) owned=$($owned.Count) fileFields=$($file.Count) saveButtons=$($save.Count) downloadedPNG=$($png.Count)"
    exit 1
}
$image = $null
for ($attempt=0; $attempt -lt 80; $attempt++) {
    Start-Sleep -Milliseconds 250
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { continue }
    try { $image = [Drawing.Bitmap]::new($path); break } catch { continue }
}
if (!$image) {
    $length = (Get-Item -LiteralPath $path -ErrorAction Ignore).Length
    $dialogs = [ImageDialogs]::Owned($AppId,$BrowserId) | ForEach-Object { [ImageDialogs]::Title($_) }
    $files = @(Get-ChildItem -LiteralPath $env:RUNNER_TEMP -Filter "classicchat-$($env:CLASSICCHAT_TEST_ID)*" | ForEach-Object Extension)
    Write-Host "::error::PNG unreadable bytes=$length dialogs=$dialogs extensions=$files"
    exit 1
}
try {
    if ($image.RawFormat.Guid -ne [Drawing.Imaging.ImageFormat]::Png.Guid -or
        $image.Width -ne 4 -or $image.Height -ne 3) { throw 'Expected original 4x3 PNG' }
    foreach ($x in 0..3) {
        foreach ($y in 0..2) {
            if ($image.GetPixel($x,$y).ToArgb() -ne [Drawing.Color]::FromArgb(255,18,52,86).ToArgb()) {
                throw 'Saved pixel mismatch'
            }
        }
    }
} finally { $image.Dispose() }
Write-Host '::notice::Native Save dialog preserved PNG dimensions and all 12 pixels'
