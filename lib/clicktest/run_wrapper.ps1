# The scheduled task's action for `clicktest run`'s test step (ticket #43).
# Rendered by lib/clicktest/run.sh (token substitution via render_template),
# written to the Target, then run by a per-run scheduled task created with
# "run only when user is logged on" (InteractiveToken) and no elevation --
# only a task running this way can reach the Desktop session a Click test
# needs (see docs/research/desktop-session-over-ssh.md). It writes its own
# pid (so a timeout can taskkill the right process tree), the dotnet test
# output, and finally its own exit code, so lib/clicktest/run.sh can wait for
# the exit-code file and read the result without a live pipe back over SSH.
$ErrorActionPreference = 'Continue'
$PID | Out-File -FilePath '{{PID_FILE}}' -Encoding ascii -NoNewline
Set-Location '{{REMOTE_DIR}}'
$env:CLICKTEST_EVIDENCE_DIR = '{{EVIDENCE_DIR}}'
New-Item -ItemType Directory -Force -Path $env:CLICKTEST_EVIDENCE_DIR | Out-Null
dotnet test '{{SLN_NAME}}' --configuration Release --no-build --filter "{{TEST_FILTER}}" --logger "trx;LogFileName=test-results.trx" --results-directory '{{TRX_DIR}}' 2>&1 |
  Out-File -LiteralPath '{{OUTPUT_LOG}}' -Encoding utf8
$code = $LASTEXITCODE
Set-Content -LiteralPath '{{EXITCODE_FILE}}' -Value $code -NoNewline
