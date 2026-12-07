# Saves a screenshot of the whole desktop, then writes a marker file to say
# it is done. Used when the test step times out. In ssh:// mode run.sh runs
# this through its own scheduled task, because an SSH session cannot see the
# Desktop session's screen. See docs/research/desktop-session-over-ssh.md.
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
