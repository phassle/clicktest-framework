# Sets the Desktop session's screen size on the Target, saved for the
# console session (keeping it after a reboot is not yet checked). Run by
# set-resolution.sh over SSH; the change itself must happen
# inside the Desktop session (an SSH session has no display), so this script
# writes a small inner script, runs it through a one-off scheduled task with
# /it (interactive, like clicktest's own test step), waits for its result and
# removes the task again.
#
# Found on 2026-12-06: the Target's console session came up at 1024x768,
# which made screenshots on the evidence page hard to read; 1280x1024 is the
# next step up. ChangeDisplaySettings with CDS_UPDATEREGISTRY (1) saves the
# size for the console session. A Remote Desktop login can still change it.
param(
  [int]$Width = 1280,
  [int]$Height = 1024
)
$ErrorActionPreference = 'Stop'

$work = 'C:\clicktest\set-resolution'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$resultFile = Join-Path $work 'result.txt'
Remove-Item $resultFile -ErrorAction SilentlyContinue

$inner = @"
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Display {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Ansi)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public int dmFields;
    public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight; }
  [DllImport("user32.dll")] public static extern bool EnumDisplaySettings(string d, int m, ref DEVMODE dm);
  [DllImport("user32.dll")] public static extern int ChangeDisplaySettings(ref DEVMODE dm, int f);
}
'@
`$dm = New-Object Display+DEVMODE
`$dm.dmSize = [Runtime.InteropServices.Marshal]::SizeOf(`$dm)
[Display]::EnumDisplaySettings(`$null, -1, [ref]`$dm) | Out-Null
`$before = "`$(`$dm.dmPelsWidth)x`$(`$dm.dmPelsHeight)"
`$dm.dmPelsWidth = $Width; `$dm.dmPelsHeight = $Height; `$dm.dmFields = 0x80000 -bor 0x100000
`$code = [Display]::ChangeDisplaySettings([ref]`$dm, 1)
[Display]::EnumDisplaySettings(`$null, -1, [ref]`$dm) | Out-Null
"before=`$before after=`$(`$dm.dmPelsWidth)x`$(`$dm.dmPelsHeight) code=`$code" | Out-File '$resultFile'
"@
$innerPath = Join-Path $work 'inner.ps1'
Set-Content -Path $innerPath -Value $inner

$task = 'clicktest-set-resolution'
schtasks /create /tn $task /tr "powershell -NoProfile -ExecutionPolicy Bypass -File $innerPath" /sc once /st 23:59 /it /f | Out-Null
schtasks /run /tn $task | Out-Null
$deadline = (Get-Date).AddSeconds(30)
while (-not (Test-Path $resultFile) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
schtasks /delete /tn $task /f | Out-Null

if (-not (Test-Path $resultFile)) {
  Write-Error 'No result within 30 seconds. Is the Desktop session logged on? Run clicktest check.'
  exit 1
}
$result = Get-Content $resultFile
Write-Output $result
if ($result -notmatch "after=${Width}x${Height} code=0") { exit 1 }
