# Run on the Target as the SSH user (agent), by setup-agent.sh. Makes the Target a
# machine where a coding agent (Claude Code) develops and runs the Click tests on the
# same machine, reaching the Desktop session through `ssh://agent@localhost` (issue #67).
#
# Idempotent: every step checks first, so it is safe to run again. Run it once before
# the owner logs in (installs the tools) and once after (clones the repos, checks all).
# It cannot do the two interactive logins, `gh auth login` and `claude` -> `/login`;
# it says so at the end.
#
# Not part of bootstrap.ps1: that runs as SYSTEM through `az vm run-command` before
# anyone has logged in, while these steps belong to the agent user (its PATH, its SSH
# key, its environment) and the logins need a person.
#
# Windows PowerShell 5.1: no 7-only syntax (checked in CI).
param(
    # Folder for the clones, same layout as on the Mac: <SourceRoot>\<owner>\<repo>.
    [string] $SourceRoot = 'C:\Source',
    # Repos to clone once gh is logged in, as owner/repo.
    [string[]] $Repos = @('phassle/App-QA-POC')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$gitBin = 'C:\Program Files\Git\bin'
$claudeBin = Join-Path $env:USERPROFILE '.local\bin'
$sshDir = Join-Path $env:USERPROFILE '.ssh'
$key = Join-Path $sshDir 'id_ed25519'
$adminKeys = 'C:\ProgramData\ssh\administrators_authorized_keys'
$target = 'ssh://' + $env:USERNAME + '@localhost'

function Add-ToPath([string] $dir, [string] $scope) {
    $path = [Environment]::GetEnvironmentVariable('Path', $scope)
    if (($path -split ';') -contains $dir) { return "already on the $scope PATH" }
    $parts = @($path -split ';' | Where-Object { $_ -ne '' }) + $dir
    [Environment]::SetEnvironmentVariable('Path', ($parts -join ';'), $scope)
    return "added to the $scope PATH"
}

function Update-SessionPath {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Test-Command([string] $name) {
    return [bool](Get-Command $name -ErrorAction SilentlyContinue)
}

Write-Output '1/7 gh and Node.js (winget, machine-wide)'
$packages = [ordered]@{ 'gh' = 'GitHub.cli'; 'node' = 'OpenJS.NodeJS.LTS' }
foreach ($command in $packages.Keys) {
    if (Test-Command $command) { Write-Output "  $command already installed"; continue }
    & winget install --exact --id $packages[$command] --scope machine --silent `
        --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "winget install $($packages[$command]) failed with $LASTEXITCODE" }
    Write-Output "  $command installed"
}

Write-Output '2/7 Git Bash on PATH'
# git (from bootstrap.ps1) puts only Git\cmd on PATH. clicktest is bash, and Claude
# Code's Bash tool uses Git Bash; Git\bin also puts Git's own ssh first, which is the
# one that works to localhost (Windows' ssh.exe to localhost timed out, issue #67).
if (-not (Test-Path (Join-Path $gitBin 'bash.exe'))) { throw "Git Bash not found in $gitBin" }
Write-Output ('  ' + (Add-ToPath $gitBin 'Machine'))

Write-Output '3/7 Claude Code (native installer)'
Update-SessionPath
if (-not (Test-Path (Join-Path $claudeBin 'claude.exe'))) {
    Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression | Out-Null
    Write-Output '  installed'
} else { Write-Output '  already installed' }
# The installer only prints a note about this, it does not do it.
Write-Output ('  ' + (Add-ToPath $claudeBin 'User'))

Write-Output "4/7 SSH key for $target"
New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
if (-not (Test-Path $key)) {
    # Start-Process with one argument string: Windows PowerShell 5.1 drops an empty
    # argument (-N '') when it starts a native program directly.
    Start-Process -FilePath 'C:\Windows\System32\OpenSSH\ssh-keygen.exe' -Wait -NoNewWindow `
        -ArgumentList ('-q -t ed25519 -N "" -C ' + $env:USERNAME + '-localhost-target -f "' + $key + '"')
    Write-Output '  key created'
} else { Write-Output '  key already exists' }
# The agent user is an administrator, and sshd_config reads administrators' keys from
# this file, not from ~/.ssh/authorized_keys. Add-Content keeps the file's ACL.
$pub = (Get-Content "$key.pub" -Raw).Trim()
if (Select-String -Path $adminKeys -SimpleMatch $pub -Quiet) {
    Write-Output '  key already authorised'
} else {
    Add-Content -Path $adminKeys -Value $pub
    Write-Output "  key added to $adminKeys"
}
# Accept localhost's host key once, through Git Bash's ssh (the one clicktest uses).
$sshCheck = & (Join-Path $gitBin 'bash.exe') -lc ('ssh -o BatchMode=yes -o ConnectTimeout=10 ' +
    '-o StrictHostKeyChecking=accept-new ' + $env:USERNAME + '@localhost echo ok 2>/dev/null')
if ($sshCheck -ne 'ok') { throw "ssh $($env:USERNAME)@localhost from Git Bash failed: $sshCheck" }
Write-Output '  ssh to localhost works'

Write-Output '5/7 CLICKTEST_TARGET'
[Environment]::SetEnvironmentVariable('CLICKTEST_TARGET', $target, 'User')
Write-Output "  CLICKTEST_TARGET=$target (user environment)"

Write-Output "6/7 Repos under $SourceRoot"
Update-SessionPath
$ghReady = $false
if (Test-Command 'gh') {
    & gh auth status *> $null
    $ghReady = ($LASTEXITCODE -eq 0)
}
foreach ($repo in $Repos) {
    $dir = Join-Path $SourceRoot ($repo -replace '/', '\')
    New-Item -ItemType Directory -Force -Path (Split-Path $dir) | Out-Null
    if (Test-Path (Join-Path $dir '.git')) { Write-Output "  $repo already cloned in $dir"; continue }
    if (-not $ghReady) { Write-Output "  $repo not cloned yet: gh is not logged in"; continue }
    & gh auth setup-git | Out-Null
    & gh repo clone $repo $dir -- --quiet
    if ($LASTEXITCODE -ne 0) { throw "gh repo clone $repo failed" }
    Write-Output "  $repo cloned to $dir"
}

Write-Output '7/7 Status'
$claudeCreds = Test-Path (Join-Path $env:USERPROFILE '.claude\.credentials.json')
$todo = @()
if (-not $ghReady) { $todo += 'gh auth login   (GitHub.com, HTTPS, login with a web browser)' }
if (-not $claudeCreds) { $todo += 'claude, then /login, and wait for "Login successful" before /exit' }
if ($todo.Count -eq 0) {
    Write-Output '  Ready. Logged in to gh and Claude Code.'
} else {
    Write-Output "  Left for a person, in an SSH session as $($env:USERNAME):"
    $todo | ForEach-Object { Write-Output "    $_" }
    Write-Output '  Then run setup-agent.sh again.'
}
