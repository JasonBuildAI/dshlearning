$ErrorActionPreference = 'Stop'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$manifestPath = Join-Path $repositoryRoot 'metadata/source-files.sha256'
$expectedLine = '^([0-9a-fA-F]{64})  (.+)$'
$checked = 0
$failures = [System.Collections.Generic.List[string]]::new()

foreach ($line in [System.IO.File]::ReadLines($manifestPath)) {
  if ([string]::IsNullOrWhiteSpace($line)) {
    continue
  }
  if ($line -notmatch $expectedLine) {
    $failures.Add("Malformed manifest line: $line")
    continue
  }

  $expectedHash = $Matches[1].ToLowerInvariant()
  $relativePath = $Matches[2].Replace('/', [System.IO.Path]::DirectorySeparatorChar)
  $filePath = Join-Path $repositoryRoot $relativePath

  if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
    $failures.Add("Missing file: $relativePath")
    continue
  }

  $actualHash = (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actualHash -ne $expectedHash) {
    $failures.Add("Hash mismatch: $relativePath")
    continue
  }

  $checked++
}

if ($failures.Count -gt 0) {
  $failures | ForEach-Object { Write-Error $_ }
  exit 1
}

Write-Output "Verified $checked source files against metadata/source-files.sha256."