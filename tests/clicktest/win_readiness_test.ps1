# Unit tests for lib/clicktest/win/Readiness.ps1: the Readiness check's
# verdict over facts, reading quser's output, and finding a setup screen.
#   powershell -NoProfile -File tests/clicktest/win_readiness_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
. (Join-Path $repoRoot 'lib/clicktest/win/Readiness.ps1')

function New-Facts {
    param($Session = 'Active', $Width = 1024, $Height = 768, $DotNet = '10.0.100', $Git = 'git version 2.47.0', $SetupScreens = @())
    [PSCustomObject]@{ SessionState = $Session; Width = $Width; Height = $Height; DotNetVersion = $DotNet; GitVersion = $Git; SetupScreens = $SetupScreens }
}

$ready = Get-ReadinessVerdict -Facts (New-Facts)
Assert-True $ready.Ready 'an active session at 1024x768 with .NET and git is ready'
Assert-Eq 0 $ready.Reasons.Count 'a ready verdict has no reasons'
Assert-Eq '1024x768' $ready.Resolution 'the verdict reports the resolution'

$verdict = Get-ReadinessVerdict -Facts (New-Facts -Session 'Disconnected')
Assert-True (-not $verdict.Ready) 'a disconnected session is not ready'
Assert-True $verdict.RebootHelps 'a reboot can fix a disconnected session'
Assert-True (($verdict.Reasons -join ' ') -like '*disconnected*') 'the reason names the disconnected session'

$verdict = Get-ReadinessVerdict -Facts (New-Facts -Session 'Unknown')
Assert-True (-not $verdict.Ready) 'an unknown session state is not ready'
Assert-True (-not $verdict.RebootHelps) 'a reboot does not fix an unknown session state: quser is still missing'
Assert-True (($verdict.Reasons -join ' ') -like '*quser*') 'the reason says the session state could not be read'

$verdict = Get-ReadinessVerdict -Facts (New-Facts -Width 1280 -Height 720)
Assert-True (-not $verdict.Ready) '1280x720 is too short'
Assert-True (-not $verdict.RebootHelps) 'a reboot does not fix a small resolution'
Assert-True ($verdict.Reasons[0] -like '*set-resolution*') 'the reason names its fix'
$verdict = Get-ReadinessVerdict -Facts (New-Facts -DotNet $null)
Assert-True (-not $verdict.Ready) 'no .NET is not ready'
Assert-True (-not $verdict.RebootHelps) 'a reboot does not install .NET'
Assert-True ($verdict.Reasons[0] -like '*bootstrap.ps1*') 'the .NET reason names its fix'
$verdict = Get-ReadinessVerdict -Facts (New-Facts -Git '')
Assert-True (-not $verdict.Ready) 'no git is not ready'
Assert-True (-not $verdict.RebootHelps) 'a reboot does not install git'
Assert-True ($verdict.Reasons[0] -like '*bootstrap.ps1*') 'the git reason names its fix'
Assert-True (-not $ready.RebootHelps) 'a ready Target needs no reboot'
$all = Get-ReadinessVerdict -Facts (New-Facts -Session 'Disconnected' -Width 640 -Height 480 -DotNet $null -Git $null)
Assert-Eq 4 $all.Reasons.Count 'every broken precondition gets its own reason'
Assert-True $all.RebootHelps 'one reason a reboot can fix is enough for a reboot'

$verdict = Get-ReadinessVerdict -Facts (New-Facts -SetupScreens @('WWAHost.exe -ServerName:App.wwa in session 1'))
Assert-True (-not $verdict.Ready) 'a setup screen in the Desktop session is not ready'
Assert-True (-not $verdict.RebootHelps) 'a reboot does not click a setup screen away'
Assert-Eq 1 $verdict.Reasons.Count 'a setup screen gets one reason'
Assert-True ($verdict.Reasons[0] -like '*WWAHost.exe -ServerName:App.wwa in session 1*') 'the reason names the setup screen and its session'
Assert-True ($verdict.Reasons[0] -like '*DisablePrivacyExperience*') 'the reason names the policy'
Assert-True ($verdict.Reasons[0] -like '*Click through it once*') 'the reason says to click through it once'
$oldFacts = [PSCustomObject]@{ SessionState = 'Active'; Width = 1024; Height = 768; DotNetVersion = '10.0.100'; GitVersion = 'git version 2.47.0' }
Assert-True (Get-ReadinessVerdict -Facts $oldFacts).Ready 'facts without a SetupScreens list are ready as before'

function New-Process {
    param($Name = 'WWAHost.exe', $SessionId = 1, $CommandLine = '"C:\Windows\system32\wwahost.exe" -ServerName:App.wwa')
    [PSCustomObject]@{ Name = $Name; SessionId = $SessionId; CommandLine = $CommandLine }
}
$found = @(Find-SetupScreens -Processes @((New-Process)))
Assert-Eq 1 $found.Count 'the setup host in session 1 is found'
Assert-Eq 'WWAHost.exe -ServerName:App.wwa in session 1' $found[0] 'it is named with its session'
Assert-Eq 1 @(Find-SetupScreens -Processes @((New-Process -Name 'wwahost.exe' -CommandLine 'wwahost.exe -servername:app.wwa'))).Count 'the name and the argument match in any case'
Assert-Eq 0 @(Find-SetupScreens -Processes @((New-Process -SessionId 0))).Count 'session 0 has no desktop: a host there covers nothing'
Assert-Eq 0 @(Find-SetupScreens -Processes @((New-Process -CommandLine 'wwahost.exe -ServerName:App.wwax'))).Count 'another server name is not the setup screen'
Assert-Eq 0 @(Find-SetupScreens -Processes @((New-Process -Name 'ShellExperienceHost.exe' -CommandLine 'ShellExperienceHost.exe -ServerName:App.AppXtk181.mca'))).Count 'the shell host is not a setup screen'
Assert-Eq 0 @(Find-SetupScreens -Processes @((New-Process -CommandLine $null))).Count 'a host whose command line cannot be read is not counted'
Assert-Eq 0 @(Find-SetupScreens -Processes @()).Count 'no processes, no setup screen'
$found = @(Find-SetupScreens -Processes @((New-Process -SessionId 2), (New-Process -Name 'explorer.exe' -CommandLine 'C:\Windows\Explorer.EXE')))
Assert-Eq 'WWAHost.exe -ServerName:App.wwa in session 2' ($found -join '|') 'only the setup host is named, in whichever Desktop session it runs'

$header = ' USERNAME              SESSIONNAME        ID  STATE   IDLE TIME  LOGON TIME'
Assert-Eq 'Active' (Get-SessionStateFromQuser -Lines @($header, '>agent                 console             1  Active      none   12/6/2026 10:53 AM')) 'an Active row is Active'
Assert-Eq 'Disconnected' (Get-SessionStateFromQuser -Lines @($header, ' agent                                     2  Disc        none   12/6/2026 10:53 AM')) 'a Disc row only is Disconnected'
Assert-Eq 'Disconnected' (Get-SessionStateFromQuser -Lines @()) 'no sessions at all is Disconnected'
Assert-Eq 'Active' (Get-SessionStateFromQuser -Lines @($header, ' other  2  Disc  none  x', ' agent  console  1  Active  none  x')) 'any Active row counts'

$activeLines = @($header, ' agent  console  1  Active  none  x')
Assert-Eq 'Active' (Get-SessionState -Route 'Direct' -QuserLines $null) 'a process already in a Desktop session needs no quser'
Assert-Eq 'Active' (Get-SessionState -Route 'Direct' -QuserLines @($header)) 'a process already in a Desktop session is not judged by quser'
Assert-Eq 'Unknown' (Get-SessionState -Route 'Task' -QuserLines $null) 'from session 0 without quser the state is unknown'
Assert-Eq 'Active' (Get-SessionState -Route 'Task' -QuserLines $activeLines) 'from session 0 quser decides: Active'
Assert-Eq 'Disconnected' (Get-SessionState -Route 'Task' -QuserLines @($header)) 'from session 0 quser decides: no session'

$text = Format-CheckReport -Verdict $ready
Assert-Eq 'Resolution: 1024x768' $text[0] 'the check report starts with the resolution'
Assert-Eq 'Target is ready.' $text[-1] 'a ready report ends with Target is ready.'

$text = Format-NotReadyText -Verdict (Get-ReadinessVerdict -Facts (New-Facts -Session 'Disconnected')) -Target 'ssh://agent@host'
Assert-Eq 'Target is not ready:' $text[0] 'the not-ready text starts with its heading'
Assert-True ($text[1] -like '  - *') 'each reason is a list item'
Assert-Eq 'Restore the Desktop session with: clicktest restore --target ssh://agent@host' $text[-1] 'a disconnected ssh:// Target names the restore command'
$text = Format-NotReadyText -Verdict (Get-ReadinessVerdict -Facts (New-Facts -Session 'Disconnected')) -Target 'local'
Assert-True (-not (($text -join ' ') -like '*clicktest restore*')) 'local mode does not name restore, which is ssh:// only'
$text = Format-NotReadyText -Verdict (Get-ReadinessVerdict -Facts (New-Facts -SetupScreens @('WWAHost.exe -ServerName:App.wwa in session 1'))) -Target 'ssh://agent@host'
Assert-True (($text -join ' ') -like '*WWAHost.exe -ServerName:App.wwa*') 'the not-ready text names the setup screen'
Assert-True (-not (($text -join ' ') -like '*clicktest restore*')) 'a setup screen does not name restore: a reboot does not click it away'

Complete-Tests
