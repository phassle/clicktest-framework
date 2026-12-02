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

Write-Output '1/6 OpenSSH server'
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

Write-Output '2/6 .NET SDK and git'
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

Write-Output '3/6 Tailscale'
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

Write-Output '4/6 Auto-logon'
# Sysinternals Autologon stores the password encrypted, not in clear text in the registry.
$autologon = Join-Path $env:TEMP 'Autologon64.exe'
Invoke-WebRequest -Uri 'https://live.sysinternals.com/Autologon64.exe' -OutFile $autologon
& $autologon /accepteula $AdminUser $env:COMPUTERNAME $AdminPassword
if ($LASTEXITCODE -ne 0) { throw 'Autologon failed' }

Write-Output '5/6 No screen lock, screen saver or sleep'
powercfg /change standby-timeout-ac 0
powercfg /change monitor-timeout-ac 0
powercfg /hibernate off
$policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
New-Item -Path $policy -Force | Out-Null
New-ItemProperty -Path $policy -Name NoLockScreen -Value 1 -PropertyType DWord -Force | Out-Null
$system = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
New-ItemProperty -Path $system -Name InactivityTimeoutSecs -Value 0 -PropertyType DWord -Force | Out-Null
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

Write-Output '6/6 Remote Desktop only from the given source'
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
Get-NetFirewallRule -DisplayGroup 'Remote Desktop' | Set-NetFirewallRule -Enabled True -RemoteAddress $AllowedSource

Write-Output 'Done.'
if ($TailscaleAuthKey) { & $tailscale ip -4 }
