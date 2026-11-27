# Check the Windows close path with a real shell that holds the worktree as its cwd.
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'lifecycle.ps1')

$dir = Join-Path ([IO.Path]::GetTempPath()) ('wt-pane-exit-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $dir | Out-Null
$child = $null
$originalHerdr = $env:HERDR_BIN_PATH
try {
  $code = @'
[IO.File]::WriteAllText('ready', '')
while (-not [IO.File]::Exists('release')) { [Threading.Thread]::Sleep(10) }
[Threading.Thread]::Sleep(150)
'@
  $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
  $child = Start-Process -FilePath (Get-Process -Id $PID).Path -WorkingDirectory $dir -PassThru `
    -ArgumentList '-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded
  $startup = [Diagnostics.Stopwatch]::StartNew()
  while (-not [IO.File]::Exists((Join-Path $dir 'ready'))) {
    if ($child.HasExited -or $startup.Elapsed.TotalSeconds -gt 15) { throw 'child did not start' }
    [Threading.Thread]::Sleep(10)
  }

  function Test-Herdr {
    $global:LASTEXITCODE = 0
    switch ("$($args[0]) $($args[1])") {
      'pane list' { '{"result":{"panes":[{"pane_id":"p1"}]}}' }
      'pane process-info' {
        if ($args[3] -eq 'unknown') { '{}' }
        else { '{"result":{"process_info":{"shell_pid":' + $child.Id + ',"foreground_processes":[]}}}' }
      }
      'workspace close' { [IO.File]::WriteAllText((Join-Path $dir 'release'), '') }
      default { throw "unexpected herdr command $args" }
    }
  }
  function Start-Sleep([int]$Milliseconds) { $script:gracePeriod = $Milliseconds }
  $env:HERDR_BIN_PATH = 'Test-Herdr'
  $gracePeriod = 0
  Close-WorktrunkWorktreeUi 'w1' $dir | Out-Null
  if (-not $child.HasExited -or $gracePeriod) { throw 'expected to wait for the shell to exit' }
  [IO.Directory]::Delete($dir, $true)

  $panes = @(@{pane_id='p1'}, @{pane_id='unknown'})
  $ids = @(Get-WorktrunkPaneProcessIds 'Test-Herdr' $panes)
  Wait-WorktrunkPaneExit $ids
  if ($ids.Count -or $gracePeriod -lt 1 -or $gracePeriod -gt 2000) {
    throw 'incomplete process information must keep the grace period'
  }
} finally {
  $env:HERDR_BIN_PATH = $originalHerdr
  if ($child) {
    if (-not $child.HasExited) { $child.Kill(); $child.WaitForExit() }
    $child.Dispose()
  }
  if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
}
Write-Output 'pane exit tests passed'
