param([string]$Program, [string[]]$Pages, [string]$Worker, [switch]$Actions, [switch]$DarkActions, [switch]$Extended, [switch]$Resize, [switch]$PointerStates, [switch]$PointerDark, [switch]$PointerChecked, [switch]$PointerSwitch, [string]$Inactive)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
if (!$Worker) {
  # SSH runs in Session 0. Target only a process launched by this test in
  # the same user's interactive session, never an already open Gallery.
  $name = 'GalleryCapture-' + [guid]::NewGuid().ToString('N')
  @{program=(Resolve-Path $Program).Path; pages=$Pages; actions=[bool]$Actions; darkActions=[bool]$DarkActions; extended=[bool]$Extended; resize=[bool]$Resize; pointer=[bool]$PointerStates; pointerDark=[bool]$PointerDark; pointerChecked=[bool]$PointerChecked; pointerSwitch=[bool]$PointerSwitch; inactive=$Inactive} | ConvertTo-Json | Set-Content "$name.input"
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -File `"$PSCommandPath`" -Worker $name" -WorkingDirectory $PSScriptRoot
  $principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
  Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Settings $settings | Out-Null
  try {
    Start-ScheduledTask -TaskName $name
    for ($i=0; $i -lt 290; $i++) {
      Start-Sleep -Seconds 1
      if (Test-Path "$name.err") {throw (Get-Content "$name.err" -Raw)}
      if (Test-Path "$name.done") {Get-Content "$name.done"; return}
    }
    throw 'Capture timed out'
  } finally {
    Unregister-ScheduledTask -TaskName $name -Confirm:$false
    Remove-Item "$name.input","$name.done","$name.err" -ErrorAction SilentlyContinue
  }
}
try {
  $config = Get-Content "$Worker.input" -Raw | ConvertFrom-Json
  $results = @()
  Add-Type -AssemblyName System.Drawing
  Add-Type -AssemblyName UIAutomationClient
  Add-Type -AssemblyName UIAutomationTypes
  function Read-GalleryNodes($window) {
    $root = [System.Windows.Automation.AutomationElement]::FromHandle($window.MainWindowHandle)
    $items = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($element in $items) {
      $info = $element.Current
      if ($info.ProcessId -ne $window.Id -or !$info.Name) {continue}
      $bounds = $info.BoundingRectangle
      if ($bounds.IsEmpty -or $bounds.Width -le 0 -or $bounds.Height -le 0) {continue}
      $point = New-Object GallerySnapshot+POINT
      $point.x = [int]$bounds.Left
      $point.y = [int]$bounds.Top
      if (![GallerySnapshot]::ScreenToClient($window.MainWindowHandle,[ref]$point)) {throw 'Invalid bounds'}
      $node = @{text=$info.Name; role=$info.ControlType.ProgrammaticName; rect=@($point.x,$point.y,$bounds.Width,$bounds.Height)
                enabled=$info.IsEnabled; focused=$info.HasKeyboardFocus}
      $node.framework = $info.FrameworkId
      $node.windowClass = $info.ClassName
      if ($info.NativeWindowHandle -ne 0) {
        $hwnd = [IntPtr]$info.NativeWindowHandle
        $node.windowEnabled = [GallerySnapshot]::IsWindowEnabled($hwnd)
      }
      $pattern = $null
      if ($node.role -eq 'ControlType.CheckBox' -and $element.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern,[ref]$pattern)) {
        $node.checked = [int]$pattern.Current.ToggleState
      }
      if ($node.role -in 'ControlType.RadioButton','ControlType.TabItem','ControlType.ListItem','ControlType.TreeItem' -and $element.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern,[ref]$pattern)) {
        $node.selected = $pattern.Current.IsSelected
      }
      $node
    }
  }
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public class GallerySnapshot {
[DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr hwnd);
[DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
public static bool LeftDown() { return GetAsyncKeyState(1) < 0; }
[DllImport("user32.dll")] static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
// This function is synchronous. The release is guaranteed even on failed captures.
public static void HoldForSnapshot(Action snapshot) {
    if (LeftDown()) throw new InvalidOperationException("Left mouse button already held");
    try {
        mouse_event(2, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(150);
        if (!LeftDown()) throw new InvalidOperationException("No press");
        snapshot();
        if (!LeftDown()) throw new InvalidOperationException("Early release");
    } finally {
        mouse_event(4, 0, 0, 0, UIntPtr.Zero);
    }
}
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd,out RECT rect);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hwnd,IntPtr after,int x,int y,int w,int h,uint flags);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd,IntPtr dc,uint flags);
[DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd,out RECT rect);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr hwnd);
[DllImport("user32.dll")] public static extern bool ScreenToClient(IntPtr hwnd,ref POINT p);
public struct RECT { public int x,y,w,h; }
public struct POINT { public int x,y; }
[DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hwnd,ref POINT pt);
[DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO state);
struct LASTINPUTINFO { public uint size,time; }
public static bool IsIdle() {
    LASTINPUTINFO state=new LASTINPUTINFO();
    state.size=(uint)Marshal.SizeOf(state);
    return GetLastInputInfo(ref state) && unchecked((uint)Environment.TickCount-state.time)>120000;
}
}
'@
  [GallerySnapshot]::SetProcessDPIAware()|Out-Null
  if ($config.inactive) {
    if ($config.inactive -notin 'light','dark' -or ![GallerySnapshot]::IsIdle()) {throw 'Inactive capture needs an idle test desktop'}
    Add-Type -AssemblyName System.Windows.Forms
  }
  if ($config.actions -or $config.pointer -or $config.inactive -eq 'dark') {
    if (![GallerySnapshot]::IsIdle()) {throw 'The interactive desktop has been active recently'}
    . "$PSScriptRoot\winput.ps1"
    Assert-Idle
  }
  foreach ($page in $config.pages) {
    $p = Start-Process -FilePath $config.program -ArgumentList '--page',$page -PassThru -RedirectStandardError "$PSScriptRoot\$page.log"
    try {
      for ($i=0; $i -lt 80; $i++) {
        Start-Sleep -Milliseconds 200
        $p.Refresh()
        if ($p.HasExited) {throw "$page exited with $($p.ExitCode) before capture"}
        if ($p.MainWindowTitle -eq 'Desktop UI Gallery' -and $p.MainWindowHandle -ne 0) {break}
      }
      if ($p.SessionId -eq 0 -or $p.MainWindowTitle -ne 'Desktop UI Gallery') {throw 'No Gallery window'}
      Start-Sleep -Milliseconds 900
      $dpi=[GallerySnapshot]::GetDpiForWindow($p.MainWindowHandle)
      $rect=New-Object GallerySnapshot+RECT
      if (![GallerySnapshot]::GetClientRect($p.MainWindowHandle,[ref]$rect)) {throw 'No size'}
      function Save-GalleryState([string]$state, [IntPtr]$foreground=$p.MainWindowHandle) {
        if ([GallerySnapshot]::GetForegroundWindow() -ne $foreground) {
          throw "Unexpected foreground before $state"
        }
        $bmp=New-Object Drawing.Bitmap($rect.w,$rect.h)
        try {
          $gfx=[Drawing.Graphics]::FromImage($bmp)
          $dc=$gfx.GetHdc()
          try { $ok=[GallerySnapshot]::PrintWindow($p.MainWindowHandle,$dc,3) }
          finally { $gfx.ReleaseHdc($dc); $gfx.Dispose() }
          if (!$ok) {throw 'Capture unavailable'}
          $bmp.Save("$PSScriptRoot\$state.png",[Drawing.Imaging.ImageFormat]::Png)
        } finally { $bmp.Dispose() }
        $nodes = @(Read-GalleryNodes $p)
        if ([GallerySnapshot]::GetForegroundWindow() -ne $foreground) {
          throw "Unexpected foreground during $state"
        }
        ConvertTo-Json -Depth 4 -InputObject $nodes | Set-Content -Encoding UTF8 "$state.json"
        return $nodes
      }
      function Assert-GalleryFill([string]$state,[bool]$expectedOn) {
        $bitmap = [Drawing.Bitmap]::FromFile("$PSScriptRoot\$state.png")
        try {
          $blue = 0
          for ($j=0; $j -lt $indicator[3]; $j++) {
            for ($i=0; $i -lt $indicator[2]; $i++) {
              $pixel = $bitmap.GetPixel($indicator[0]+$i,$indicator[1]+$j)
              if ($pixel.B - $pixel.R -gt 100) { $blue++ }
            }
          }
          $isOn = $blue -gt ($indicator[2]*$indicator[3]*0.1)
          if ($isOn -ne $expectedOn) { throw "Wrong checked state after $($step[0])" }
        } finally { $bitmap.Dispose() }
      }
      $active = [GallerySnapshot]::GetForegroundWindow() -eq $p.MainWindowHandle
      $nodes = @(Save-GalleryState "$page-light")
      if ($config.resize) {
        $hwnd = $p.MainWindowHandle
        $outer = New-Object GallerySnapshot+RECT
        if (![GallerySnapshot]::GetWindowRect($hwnd,[ref]$outer)) {throw 'No frame'}
        $dx = $outer.w - $outer.x - $rect.w
        $dy = $outer.h - $outer.y - $rect.h
        $initial = $rect
        foreach ($state in 'compact','expanded') {
          $w = if ($state -eq 'compact') {900*$dpi/96} else {$initial.w}
          $h = if ($state -eq 'compact') {640*$dpi/96} else {$initial.h}
          # Keep position, Z order and activation unchanged.
          if ($p.HasExited -or $p.MainWindowHandle -ne $hwnd -or
              ![GallerySnapshot]::SetWindowPos($hwnd,[IntPtr]::Zero,0,0,($w+$dx),($h+$dy),0x16)) {
            throw 'Resize failed'
          }
          Start-Sleep -Milliseconds 800
          if (![GallerySnapshot]::GetClientRect($hwnd,[ref]$rect) -or $rect.w -ne $w -or $rect.h -ne $h) {
            throw "Unexpected client size $($rect.w) x $($rect.h)"
          }
          $nodes = @(Save-GalleryState "$page-$state")
        }
      }
      $steps = @()
      if ($config.inactive -eq 'dark') {
        $steps = ,@('Dark','dark')
      } elseif ($config.pointer) {
        $scenarios = Get-Content "$PSScriptRoot\actions.json" -Encoding UTF8 -Raw | ConvertFrom-Json
        $stem = $page
        $steps = ,($scenarios.$page[0])
        if ($config.pointerChecked) { $steps = ,@('Auto-save documents','off') }
        if ($config.pointerSwitch) { $steps = ,@('Dark Sidebar','on') }
        if ($config.pointerDark) {
          $steps = ,@('Dark','dark') + $steps
          $stem = "$page-dark"
        }
        if ($config.pointerChecked) { $stem += '-checked' }
        if ($config.pointerSwitch) { $stem += '-switch' }
      } elseif ($config.actions) {
        $stem = $page
        $scenarios = Get-Content "$PSScriptRoot\actions.json" -Encoding UTF8 -Raw | ConvertFrom-Json
        foreach ($step in $scenarios.$page) {
          if (!$config.extended -and ($steps.Count -ge 3 -or $page -in @('toggles','pickers'))) {break}
          $steps += ,$step
        }
        if ($config.darkActions) {
          $stem = "$page-dark"
          $steps = ,@('Dark','dark') + $steps
        } elseif ($steps.Count) { $steps = @(@('Dark','dark'),@('Dark','restored')) + $steps }
        else { $steps = ,@('Dark','dark') }
      }
      $index = 0
      foreach ($step in $steps) {
        $matchesFound = @($nodes | Where-Object { $_.text -eq $step[0] -and $_.role -eq 'ControlType.Group' })
        if (!$matchesFound.Count) {
          $matchesFound = @($nodes | Where-Object { $_.text -eq $step[0] -and $_.role -eq 'ControlType.Text' })
        }
        if (!$matchesFound.Count) {throw "Missing target $($step[0])"}
        $box = $matchesFound[0].rect
        if ($matchesFound.Count -gt 1) {
          # Only accept overlapping bounds of regular/selected labels.
          $left = ($matchesFound | ForEach-Object {$_.rect[0]} | Measure-Object -Maximum).Maximum
          $top = ($matchesFound | ForEach-Object {$_.rect[1]} | Measure-Object -Maximum).Maximum
          $right = ($matchesFound | ForEach-Object {$_.rect[0]+$_.rect[2]} | Measure-Object -Minimum).Minimum
          $bottom = ($matchesFound | ForEach-Object {$_.rect[1]+$_.rect[3]} | Measure-Object -Minimum).Minimum
          $box = @($left, $top, ($right-$left), ($bottom-$top))
        }
        if ($box.Count -ne 4 -or $box[2] -le 0 -or $box[3] -le 0) {throw 'Invalid UIA bounds'}
        $hitBox = $box
        if ($page -eq 'toggles' -and $step[0] -ne 'Dark') {
          # A labeled checkbox exposes its entire row as the hit target.
          # Verify that the row includes its own label, then sample just
          # the indicator square on its leading edge.
          if ($step[0] -in @('Show line numbers','Disabled Off','Auto-save documents') -and $box[2] -gt $box[3] * 1.5) {
            $label = @($nodes | Where-Object { $_.text -eq $step[0] -and $_.role -eq 'ControlType.Text' })
            if ($label.Count -ne 1 -or $label[0].rect[0] -lt $box[0]+$box[3] -or
                $label[0].rect[0]+$label[0].rect[2] -gt $box[0]+$box[2]+1) {
              throw "Invalid checkbox row for $($step[0])"
            }
            $box = @($box[0],$box[1],$box[3],$box[3])
          }
        }
        $indicator = $box
        if (!$config.pointer) {
          # Use the whole accessible row for clicks, and just its leading
          # indicator for the visual assertion.
          $box = $hitBox
        }
        $point = New-Object GallerySnapshot+POINT
        $point.x = [int]($box[0]+$box[2]/2)
        $point.y = [int]($box[1]+$box[3]/2)
        if ($point.x -le 0 -or $point.x -ge $rect.w -or $point.y -le 0 -or $point.y -ge $rect.h) {
          throw 'Target outside client'
        }
        if (![GallerySnapshot]::ClientToScreen($p.MainWindowHandle,[ref]$point)) {throw 'No client origin'}
        Assert-Idle
        Assert-Owner $p.Id $point.x $point.y
        [WInput]::Glide($point.x,$point.y,450)
        Assert-Owner $p.Id $point.x $point.y
        $pos = [WInput]::Pos()
        if ($pos[0] -ne $point.x -or $pos[1] -ne $point.y -or [WInput]::ForegroundPid() -ne $p.Id) {
          throw 'Pointer or foreground process changed'
        }
        if ($config.pointer -and $step[0] -ne 'Dark') {
          Start-Sleep -Milliseconds 400
          $hover = @(Save-GalleryState "$stem-hover")
          if ($page -eq 'toggles') {Assert-GalleryFill "$stem-hover" $config.pointerChecked}
          elseif ($hover.text -contains $step[1]) {throw "Early feedback at hover"}
          $pos = [WInput]::Pos()
          if ($pos[0] -ne $point.x -or $pos[1] -ne $point.y -or [WInput]::ForegroundPid() -ne $p.Id) {
            throw 'Pointer or foreground process changed during hover'
          }
          Assert-Owner $p.Id $point.x $point.y
          [GallerySnapshot]::HoldForSnapshot({
            $held = @(Save-GalleryState "$stem-pressed")
            if ($page -eq 'toggles') {Assert-GalleryFill "$stem-pressed" $config.pointerChecked}
            elseif ($held.text -contains $step[1]) {throw "Early feedback during press"}
          })
          Start-Sleep -Milliseconds 600
          $nodes = @(Save-GalleryState "$stem-released")
          if ($page -eq 'toggles') {Assert-GalleryFill "$stem-released" (!$config.pointerChecked)}
          elseif ($nodes.text -notcontains $step[1]) {throw 'No release feedback'}
          $index++
          continue
        }
        [WInput]::Click($point.x,$point.y)
        Start-Sleep -Milliseconds 800
        if ($step[0] -eq 'Dark') {
          $nodes = @(Save-GalleryState "$page-$($step[1])")
          continue
        }
        $index++
        $nodes = @(Save-GalleryState "$stem-action-$index")
        if ($page -eq 'toggles') {
          # No UIA TogglePattern on composed controls. Check the active blue
          # fill inside the actual UIA track/box, never the surrounding row.
          Assert-GalleryFill "$stem-action-$index" ($step[1] -eq 'on')
          continue
        }
        if ($nodes.text -notcontains $step[1]) {throw "After $($step[0]), missing $($step[1])"}
      }
      if ($config.inactive) {
        if ([GallerySnapshot]::GetForegroundWindow() -ne $p.MainWindowHandle) {throw 'Gallery lost activation early'}
        # Transfer focus to a second window owned by this worker. Never
        # activate an existing user window or change foreground lock rules.
        $helper = New-Object System.Windows.Forms.Form
        try {
          $helper.Text = 'Gallery focus check'
          $helper.ShowInTaskbar = $false
          $helper.Size = New-Object Drawing.Size(190,60)
          $helper.Show()
          $helper.Activate()
          for ($i=0; $i -lt 16; $i++) {
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 50
          }
          $nodes = @(Save-GalleryState "$page-$($config.inactive)" $helper.Handle)
          $active = $false
        } finally { $helper.Dispose() }
      }
      $results += @{page=$page; active=$active; width=$rect.w; height=$rect.h; scale=$dpi/96; session=$p.SessionId; actionsPassed=$index}
    } finally {
      if (!$p.HasExited) { $p.CloseMainWindow() | Out-Null; if (!$p.WaitForExit(2000)) {$p.Kill()} }
    }
  }
  ConvertTo-Json -InputObject $results | Set-Content "$Worker.done"
} catch {
  $_ | Out-String | Set-Content "$Worker.err"
  exit 1
}
