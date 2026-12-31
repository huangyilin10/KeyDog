# Black-box smoke test. Only run on GitHub's disposable Windows desktop.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_OS -ne 'Windows' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
  throw 'Only run in a fresh hosted Windows session.'
}
Set-Location -LiteralPath $env:GITHUB_WORKSPACE
$checks = Join-Path $env:GITHUB_WORKSPACE 'Tools\desktop-check'
$source = (Get-Item -LiteralPath (Join-Path $checks 'DesktopProbe.cs')).FullName
Write-Host "Independent application source: $source"
$dir = Join-Path $env:RUNNER_TEMP ([guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory -Path $dir
$null = New-Item -ItemType Directory -Path 'evidence' -Force
$report = (Resolve-Path evidence).Path
$exe = Join-Path $dir 'DesktopProbe.exe'
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /target:winexe /r:System.Windows.Forms.dll /r:System.Drawing.dll "/out:$exe" $source
if ($LASTEXITCODE -ne 0) { throw 'Could not compile the independent test target.' }
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Drawing;
using System.Drawing.Imaging;
public class Frame {
  public delegate bool Visit(IntPtr handle, IntPtr extra);
  [DllImport("user32.dll")] static extern bool EnumWindows(Visit cb, IntPtr extra);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr handle);
  [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out int id);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out Box b);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [StructLayout(LayoutKind.Sequential)] struct Box { public int left,top,right,bottom; }
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point p);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] static extern void mouse_event(uint flags, uint x,uint y,uint data,UIntPtr extra);
  public static void PressOption(IntPtr dialog,int x,int y) {
    Point pt=new Point(x,y);
    if(!Area(dialog).Contains(pt) || !SetCursorPos(x,y)) throw new Exception("Unreachable option");
    System.Threading.Thread.Sleep(80);
    if(GetAncestor(WindowFromPoint(pt),2)!=dialog) throw new Exception("Dialog is obscured");
    mouse_event(2,0,0,0,UIntPtr.Zero);
    mouse_event(4,0,0,0,UIntPtr.Zero);
  }
  public static int Active() {
    int id; GetWindowThreadProcessId(GetForegroundWindow(),out id); return id;
  }
  public static IntPtr[] Visible(int[] pids) {
    var handles = new System.Collections.Generic.List<IntPtr>();
    EnumWindows(delegate(IntPtr h,IntPtr data) {
      int id;
      GetWindowThreadProcessId(h,out id);
      if (IsWindowVisible(h) && Array.IndexOf(pids,id)>=0) handles.Add(h);
      return true;
    },IntPtr.Zero);
    return handles.ToArray();
  }
  public static Rectangle Area(IntPtr h) {
    Box b; if (!GetWindowRect(h,out b)) throw new Exception("Invalid window");
    return Rectangle.FromLTRB(b.left,b.top,b.right,b.bottom);
  }
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr dst,int x,int y,int w,int h,IntPtr src,int sx,int sy,uint op);
  public static void Capture(IntPtr h, int pid, string path) {
    int id; GetWindowThreadProcessId(h,out id);
    var r=Area(h);
    if (id!=pid || !IsWindowVisible(h) || r.Width>360 || r.Height>325) throw new Exception("Unexpected window");
    using(var bitmap=new Bitmap(r.Width,r.Height,PixelFormat.Format24bppRgb)) {
      using(var g=Graphics.FromImage(bitmap)) {
        IntPtr src=GetDC(IntPtr.Zero), dst=g.GetHdc();
        try {
          if (!BitBlt(dst,0,0,r.Width,r.Height,src,r.Left,r.Top,0x40CC0020u))
            throw new Exception("Cannot read the visible pet window");
        } finally { g.ReleaseHdc(dst); ReleaseDC(IntPtr.Zero,src); }
      }
      bitmap.Save(path,ImageFormat.Png);
    }
  }
}
'@ -ReferencedAssemblies System.Drawing.dll
$null=[Frame]::SetProcessDPIAware()
"Windows version $([Environment]::OSVersion.Version), interactive=$([Environment]::UserInteractive), session=$([Diagnostics.Process]::GetCurrentProcess().SessionId)"
"Desktop $([System.Windows.Forms.Screen]::PrimaryScreen.Bounds)"
node -v
if (-not [Environment]::UserInteractive) { throw 'No interactive desktop.' }
$electron = Join-Path (Get-Location) 'Windows\node_modules\electron\dist\electron.exe'
function Get-KeyDogProcesses {
  Get-Process -Name electron -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $electron }
}
function Wait-Probe([string]$phase) {
  $limit=[DateTime]::UtcNow.AddSeconds(16)
  while (-not (Test-Path "$dir/$phase.json")) {
    if (Test-Path "$dir/error.json") { throw (Get-Content "$dir/error.json" -Raw) }
    if ([DateTime]::UtcNow -gt $limit) { throw "Timeout waiting for $phase" }
    Start-Sleep -Milliseconds 20
  }
  Get-Content "$dir/$phase.json" -Raw | ConvertFrom-Json
}
function Start-Feedback {
  $deadline=[DateTime]::UtcNow.AddSeconds(24)
  $clicked=$false
  $detailsLogged=$false
  $dogHandle=[IntPtr]::Zero
  while ([DateTime]::UtcNow -lt $deadline) {
    $processes=@(Get-KeyDogProcesses)
    if ($processes.Count -gt 0) {
      foreach ($handle in [Frame]::Visible([int[]]$processes.Id)) {
        try { $rect=[Frame]::Area($handle) } catch { continue }
        try {
          $ui=[System.Windows.Automation.AutomationElement]::FromHandle($handle)
          if ($rect.Width -ge 150 -and $rect.Width -le 360 -and [math]::Abs($rect.Height/$rect.Width-0.895) -lt 0.03) {
            $dogHandle=$handle
            $script:dogPid=$ui.Current.ProcessId
          }
          if (-not $clicked -and $ui.Current.Name -eq 'KeyDog' -and $rect.Width -gt 360) {
            $parts=$ui.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
            $opts=@()
            foreach ($elem in $parts) {
              $name=$elem.Current.Name
              if (-not $detailsLogged) {
                Write-Host "$($elem.Current.ControlType.ProgrammaticName) '$name' $($elem.Current.AutomationId)"
              }
              if ($elem.Current.AutomationId -eq 'CommandButton_100') {
                $opts+=$elem
              }
            }
            if ($parts.Count -gt 1) { $detailsLogged=$true }
            foreach ($btn in $opts) {
              $label=$btn.Current.Name -replace '[^一-龥]', ''
              if ($label -match '开启键鼠互动') {
                $r=$btn.Current.BoundingRectangle
                [Frame]::PressOption($handle,[int]($r.Left+$r.Width/2),[int]($r.Top+$r.Height/2))
                $clicked=$true
                Write-Host 'Enabled feedback via the visible KeyDog opt-in dialog.'
                break
              }
            }
          }
        } catch [System.Windows.Automation.ElementNotAvailableException] {}
      }
    }
    if ($clicked -and $dogHandle -ne [IntPtr]::Zero) { return $dogHandle }
    Start-Sleep -Milliseconds 200
  }
  foreach ($w in [Frame]::Visible([int[]]$processes.Id)) {
    $ui=[System.Windows.Automation.AutomationElement]::FromHandle($w)
    Write-Host "KeyDog window: $($ui.Current.Name) $([Frame]::Area($w))"
  }
  throw "KeyDog startup incomplete: dialog accepted=$clicked, pet window=$dogHandle, process count=$($processes.Count)"
}
$probe=$null
try {
  # This is the same preflight and launch path a Windows user runs.
  & .\start-win.cmd
  if ($LASTEXITCODE -ne 0) { throw "Windows launcher failed ($LASTEXITCODE)" }
  $pet=Start-Feedback
  "KeyDog process $dogPid, real screen rectangle $([Frame]::Area($pet))"
  Start-Sleep -Milliseconds 700
  $probe=Start-Process -FilePath $exe -ArgumentList ('"'+$dir+'"') -PassThru
  $null=$probe.Handle
  $ready=Wait-Probe 'ready'
  if ($ready.pid -ne $probe.Id -or $probe.Id -eq $dogPid) { throw 'Target must be a different process.' }
  Set-Content -Path "$dir/go" -Value 'go'
  $states=@()
  foreach ($phase in 'idle','a','p','chord','move','press','drag','release') {
    $state=Wait-Probe $phase
    if (-not $state.foreground -or $state.pid -ne $probe.Id -or [Frame]::Active() -ne $probe.Id) {
      throw "Incorrect foreground window at $phase"
    }
    [Frame]::Capture($pet,$dogPid,"$report/$phase.png")
    if ([Frame]::Active() -ne $probe.Id) { throw "Focus changed at $phase" }
    Set-Content "$dir/$phase.ack" 'ok'
    $states+=$state
    Write-Host ($state | ConvertTo-Json -Compress)
  }
  $done=Wait-Probe 'done'
  if (-not $probe.WaitForExit(4000) -or $probe.ExitCode -ne 0) { throw 'Target failed to complete' }
  $states | ConvertTo-Json -Depth 3 | Set-Content -Path "$report/checkpoints.json" -Encoding utf8
  & (Join-Path $checks 'analyze.ps1') $report
} finally {
  if ($null -ne $probe -and -not $probe.HasExited) { $probe.Kill() }
  Get-KeyDogProcesses | Stop-Process -Force -ErrorAction SilentlyContinue
}
