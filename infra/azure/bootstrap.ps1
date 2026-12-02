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

Write-Output '1/5 OpenSSH server'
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

Write-Output '2/5 Tailscale'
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

Write-Output '3/5 Auto-logon'
# Sysinternals Autologon stores the password encrypted, not in clear text in the registry.
$autologon = Join-Path $env:TEMP 'Autologon64.exe'
Invoke-WebRequest -Uri 'https://live.sysinternals.com/Autologon64.exe' -OutFile $autologon
& $autologon /accepteula $AdminUser $env:COMPUTERNAME $AdminPassword
if ($LASTEXITCODE -ne 0) { throw 'Autologon failed' }

Write-Output '4/5 No screen lock, screen saver or sleep'
powercfg /change standby-timeout-ac 0
powercfg /change monitor-timeout-ac 0
powercfg /hibernate off
$policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
New-Item -Path $policy -Force | Out-Null
New-ItemProperty -Path $policy -Name NoLockScreen -Value 1 -PropertyType DWord -Force | Out-Null
$system = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
New-ItemProperty -Path $system -Name InactivityTimeoutSecs -Value 0 -PropertyType DWord -Force | Out-Null

Write-Output '5/5 Remote Desktop only from the given source'
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
Get-NetFirewallRule -DisplayGroup 'Remote Desktop' | Set-NetFirewallRule -Enabled True -RemoteAddress $AllowedSource

Write-Output 'Done.'
if ($TailscaleAuthKey) { & $tailscale ip -4 }
