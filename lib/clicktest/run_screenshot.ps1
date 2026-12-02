# Captures the desktop on a timeout (ticket #43, Spec: "the run takes a
# screenshot of the desktop" on a timeout). Rendered by lib/clicktest/run.sh
# and run as its own short-lived scheduled task, the same "run only when user
# is logged on" mechanism as run_wrapper.ps1 -- only a task running inside
# the Desktop session can see the screen; the SSH session polling for it
# cannot (it runs outside that session; see
# docs/research/desktop-session-over-ssh.md).
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
$bitmap = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
$bitmap.Save('{{SCREENSHOT_PATH}}', [System.Drawing.Imaging.ImageFormat]::Png)
$graphics.Dispose()
$bitmap.Dispose()
New-Item -Path '{{DONE_MARKER}}' -ItemType File -Force | Out-Null
