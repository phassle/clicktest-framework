# Run on the Windows machine by create-vm.sh. Turns the machine into a test
# environment that meets the contract: a logged-in desktop session reachable over SSH.
param(
    [Parameter(Mandatory)] [string] $AdminUser,
    [Parameter(Mandatory)] [string] $AdminPassword,
    [Parameter(Mandatory)] [string] $Hostname,
    [Parameter(Mandatory)] [string] $SshPublicKey,
    # Where SSH and Remote Desktop are allowed from: the Tailscale network or a given address.
    [Parameter(Mandatory)] [string] $AllowedSource,
    # Empty if the machine should not join a Tailscale network.
    [string] $TailscaleAuthKey = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

Write-Output '1/7 OpenSSH server'
Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' | Out-Null
Set-Service -Name sshd -StartupType Automatic
Start-Service sshd
New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell `
    -Value 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -PropertyType String -Force | Out-Null

# Administrators' keys are read from this file, not from the user's home directory.
$keyFile = 'C:\ProgramData\ssh\administrators_authorized_keys'
Set-Content -Path $keyFile -Value $SshPublicKey -Encoding ascii
icacls $keyFile /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null

# Key only, no password over SSH.
$sshdConfig = 'C:\ProgramData\ssh\sshd_config'
(Get-Content $sshdConfig) -replace '^#?PasswordAuthentication.*', 'PasswordAuthentication no' | Set-Content $sshdConfig
Restart-Service sshd

# SSH is allowed only from the given source.
Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -Name 'OpenSSH-Restricted-In' -DisplayName 'OpenSSH (restricted source)' `
    -Direction Inbound -Protocol TCP -LocalPort 22 -RemoteAddress $AllowedSource -Action Allow | Out-Null

Write-Output '2/7 .NET SDK and git'
# Chocolatey installs both machine-wide (its packages add themselves to the
# machine PATH), which a new SSH session picks up after the reboot at the
# end of create-vm.sh. NEEDS A TARGET TO VERIFY: never run against a real
# Windows machine.
Set-ExecutionPolicy Bypass -Scope Process -Force
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
$choco = Join-Path $env:ProgramData 'chocolatey\bin\choco.exe'
& $choco install -y --no-progress dotnet-8.0-sdk git
if ($LASTEXITCODE -ne 0) { throw 'choco install dotnet-8.0-sdk git failed' }

Write-Output '3/7 Tailscale'
$tailscale = 'C:\Program Files\Tailscale\tailscale.exe'
if ($TailscaleAuthKey) {
    $msi = Join-Path $env:TEMP 'tailscale.msi'
    Invoke-WebRequest -Uri 'https://pkgs.tailscale.com/stable/tailscale-setup-latest-amd64.msi' -OutFile $msi
    Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /quiet /norestart TS_UNATTENDEDMODE=always" -Wait
    # The key decides which Tailscale network the machine joins.
    & $tailscale up --auth-key=$TailscaleAuthKey --hostname=$Hostname --unattended
    if ($LASTEXITCODE -ne 0) { throw 'tailscale up failed' }
} else {
    Write-Output 'Skipped, no key given.'
}

Write-Output '4/7 Auto-logon'
# Sysinternals Autologon stores the password encrypted, not in clear text in the registry.
$autologon = Join-Path $env:TEMP 'Autologon64.exe'
Invoke-WebRequest -Uri 'https://live.sysinternals.com/Autologon64.exe' -OutFile $autologon
& $autologon /accepteula $AdminUser $env:COMPUTERNAME $AdminPassword
if ($LASTEXITCODE -ne 0) { throw 'Autologon failed' }

Write-Output '5/7 No screen lock, screen saver or sleep'
powercfg /change standby-timeout-ac 0
powercfg /change monitor-timeout-ac 0
powercfg /hibernate off
$policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
New-Item -Path $policy -Force | Out-Null
New-ItemProperty -Path $policy -Name NoLockScreen -Value 1 -PropertyType DWord -Force | Out-Null
$system = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
New-ItemProperty -Path $system -Name InactivityTimeoutSecs -Value 0 -PropertyType DWord -Force | Out-Null
# No "Choose privacy settings for your device" screen at the first logon. On
# a recreated Target it sat on top of the desktop, so every Click test passed
# (UI Automation reaches the window underneath) while every screenshot showed
# that screen instead of the app (issues #67, #69).
$oobe = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE'
New-Item -Path $oobe -Force | Out-Null
New-ItemProperty -Path $oobe -Name DisablePrivacyExperience -Value 1 -PropertyType DWord -Force | Out-Null
# $AdminUser has never logged on yet at this point (this script runs before
# the first auto-logon), so there is no HKCU hive for that account to edit
# directly. Disable the screen saver in the Default user profile instead, so
# the profile Windows creates at first logon inherits it.
New-PSDrive -PSProvider Registry -Name HKU -Root HKEY_USERS -ErrorAction SilentlyContinue | Out-Null
$defaultHive = 'C:\Users\Default\NTUSER.DAT'
reg load 'HKU\DefaultUser' $defaultHive | Out-Null
try {
    $defaultDesktop = 'HKU:\DefaultUser\Control Panel\Desktop'
    New-ItemProperty -Path $defaultDesktop -Name ScreenSaveActive -Value '0' -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $defaultDesktop -Name ScreenSaverIsSecure -Value '0' -PropertyType String -Force | Out-Null
} finally {
    [gc]::Collect()
    [gc]::WaitForPendingFinalizers()
    reg unload 'HKU\DefaultUser' | Out-Null
}

Write-Output '6/7 Remote Desktop only from the given source'
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
Get-NetFirewallRule -DisplayGroup 'Remote Desktop' | Set-NetFirewallRule -Enabled True -RemoteAddress $AllowedSource

Write-Output '7/7 Desktop shortcut: disconnect to console'
# Closing the Remote Desktop window (rather than signing out) leaves the
# auto-logon session merely disconnected, which locks it and can break a
# Click test; the documented fix is "tscon <sessionID> /dest:console" (see
# docs/research/desktop-session-over-ssh.md on branch
# research/desktop-session-over-ssh). This script and shortcut give a
# Remote Desktop user a one-click way to do that themselves. NEEDS A TARGET
# TO VERIFY: the `quser` column parsing below has not been run for real.
$clicktestDir = 'C:\ProgramData\clicktest'
New-Item -Path $clicktestDir -ItemType Directory -Force | Out-Null
$disconnectScript = Join-Path $clicktestDir 'disconnect-to-console.ps1'
@'
# Reconnects the current user's active session onto the physical console, so
# that closing the Remote Desktop window disconnects Remote Desktop without
# leaving the Desktop session locked. Runs standalone, from a desktop
# shortcut, long after bootstrap, on a machine with no repo checkout to
# dot-source from -- so Get-ActiveSessionId below is a copy, not a
# reference. It must stay byte-identical to the same-named function in
# lib/clicktest/restore_judge.ps1 (which is unit-tested, see
# tests/clicktest/restore_judge_test.ps1); this bootstrap script cannot
# unit-test it the same way, since it never runs except on a real Windows
# machine, so tests/azure/bootstrap_disconnect_script_test.ps1 instead pins
# this copy and the original to stay identical.
function Get-ActiveSessionId {
    param([AllowNull()] [string[]] $QuserLines)

    if (-not $QuserLines -or $QuserLines.Count -lt 2) { return $null }

    $dataRows = $QuserLines | Select-Object -Skip 1
    foreach ($row in $dataRows) {
        if ($row -match '\bActive\b') {
            $fields = $row.TrimStart('>').Trim() -split '\s+'
            return $fields[2]
        }
    }
    return $null
}

$quserLines = quser $env:USERNAME 2>$null
$sessionId = Get-ActiveSessionId -QuserLines $quserLines
if (-not $sessionId) {
    Write-Host "No active session found for $env:USERNAME."
    exit 1
}
& "$env:windir\System32\tscon.exe" $sessionId /dest:console
'@ | Set-Content -Path $disconnectScript -Encoding ascii

$shell = New-Object -ComObject WScript.Shell
# The Public desktop, not $AdminUser's own profile (which does not exist yet;
# see the Default-profile note above), so the shortcut appears for anyone who
# signs in, including over Remote Desktop.
$shortcut = $shell.CreateShortcut('C:\Users\Public\Desktop\Disconnect to console.lnk')
$shortcut.TargetPath = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"
$shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$disconnectScript`""
$shortcut.Description = 'Reconnects this Remote Desktop session onto the console, instead of leaving it locked.'
$shortcut.Save()

Write-Output 'Done.'
if ($TailscaleAuthKey) { & $tailscale ip -4 }
