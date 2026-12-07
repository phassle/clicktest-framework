# The test step of `clicktest run` in ssh:// mode. run.sh fills in the
# placeholders, writes this to the Target and runs it through a scheduled
# task, so the Click tests run inside the Desktop session.
#
# Writes its own pid (so a timeout can kill the process tree), the test
# output, and last the exit code. run.sh waits for the exit-code file.
#
# Tests one project, not the solution: with a solution, every test project
# writes the same TRX file and only the last one's results survive.
$ErrorActionPreference = 'Continue'
$PID | Out-File -FilePath '{{PID_FILE}}' -Encoding ascii -NoNewline
Set-Location '{{REMOTE_DIR}}'
$env:CLICKTEST_EVIDENCE_DIR = '{{EVIDENCE_DIR}}'
New-Item -ItemType Directory -Force -Path $env:CLICKTEST_EVIDENCE_DIR | Out-Null
dotnet test '{{PROJECT_PATH}}' --configuration Release --no-build --filter "{{TEST_FILTER}}" --logger "trx;LogFileName=test-results.trx" --results-directory '{{TRX_DIR}}' 2>&1 |
  Out-File -LiteralPath '{{OUTPUT_LOG}}' -Encoding utf8
$code = $LASTEXITCODE
Set-Content -LiteralPath '{{EXITCODE_FILE}}' -Value $code -NoNewline
