# Builds the commit `clicktest run` sent to the Target (ticket #43). Rendered
# by lib/clicktest/run.sh (token substitution via render_template) and run as
# a plain SSH command, not a scheduled task: the build needs no Desktop
# session, only the test step does (see run_wrapper.ps1).
Set-Location '{{REMOTE_DIR}}'
dotnet restore '{{SLN_NAME}}' 2>&1
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
dotnet build '{{SLN_NAME}}' --configuration Release --no-restore 2>&1
exit $LASTEXITCODE
