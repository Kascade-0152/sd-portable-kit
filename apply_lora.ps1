param(
  [string]$Selection = $env:SD_LORA_SEL,
  [string]$Weight = $env:SD_LORA_WEIGHT,
  [string]$BasePrompt = $env:SD_BASE_PROMPT,
  [string]$OutPrompt = $env:SD_OUT_PROMPT,
  [string]$OutTags = $env:SD_OUT_TAGS,
  [string]$OutNote = $env:SD_OUT_NOTE,
  [string]$Family = $env:SD_LORA_FAMILY
)

$ErrorActionPreference = 'Stop'
$outEnc = New-Object System.Text.UTF8Encoding($false)
$cp = 0
if ($env:SD_CP -and [int]::TryParse($env:SD_CP, [ref]$cp) -and $cp -gt 0) {
  try {
    if ($cp -eq 65001 -or $cp -eq 65000) {
      $outEnc = New-Object System.Text.UTF8Encoding($false)
    } else {
      $outEnc = [System.Text.Encoding]::GetEncoding($cp)
    }
  } catch { }
}

function Write-TextFile([string]$path, [string]$text) {
  if (-not $path) { return }
  $dir = Split-Path -Parent $path
  if ($dir -and -not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
  }
  [System.IO.File]::WriteAllText($path, $text, $outEnc)
}

try {
  $idxName = '_lora_index.txt'
  if ($Family -and $Family -ne 'all') { $idxName = '_lora_index_' + $Family + '.txt' }
  $idxPath = Join-Path (Join-Path $PSScriptRoot 'loras') $idxName
  if (-not (Test-Path -LiteralPath $idxPath)) {
    $scan = Join-Path $PSScriptRoot 'list_lora.ps1'
    if (Test-Path -LiteralPath $scan) {
      if ($Family -and $Family -ne 'all') { & $scan -Family $Family | Out-Null } else { & $scan | Out-Null }
    }
  }

  $entries = @()
  if (Test-Path -LiteralPath $idxPath) {
    foreach ($line in [System.IO.File]::ReadAllLines($idxPath, [System.Text.Encoding]::UTF8)) {
      if (-not $line.Trim()) { continue }
      $parts = $line -split '\|', 4
      if ($parts.Count -lt 3) { continue }
      $act = ''
      if ($parts.Count -ge 4) { $act = $parts[3].Trim() }
      $entries += [PSCustomObject]@{
        Idx = [int]$parts[0]
        Name = $parts[1].Trim()
        Dir = $parts[2].Trim()
        Act = $act
      }
    }
  }

  $w = 1.0
  $wstr = '1'
  if ($Weight) {
    $candidate = ($Weight.Trim()) -replace ',', '.'
    $parsed = 0.0
    if ([double]::TryParse($candidate, [System.Globalization.NumberStyles]::Float,
        [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
      if (-not [double]::IsNaN($parsed) -and -not [double]::IsInfinity($parsed) -and $parsed -ge 0.0) {
        $w = $parsed
      }
    }
  }
  $wstr = $w.ToString('0.###', [System.Globalization.CultureInfo]::InvariantCulture)

  $selected = @()
  $seen = @{}
  $seps = '[\s,;+' + [char]0xFF0C + [char]0x3001 + ']+'
  $tokens = @()
  if ($Selection) { $tokens = $Selection -split $seps }
  foreach ($tokRaw in $tokens) {
    $tok = $tokRaw.Trim()
    if (-not $tok) { continue }
    if ($tok -eq '0') { continue }
    $hit = $null
    $num = 0
    if ([int]::TryParse($tok, [ref]$num)) {
      $hit = $entries | Where-Object { $_.Idx -eq $num } | Select-Object -First 1
    } else {
      $stem = $tok -replace '\.(safetensors|ckpt)$', ''
      $hit = $entries | Where-Object { $_.Name -ieq $stem } | Select-Object -First 1
    }
    if ($null -eq $hit) {
      Write-Output "[LoRA] invalid choice ignored: $tok"
      continue
    }
    if (-not $seen.ContainsKey($hit.Idx)) {
      $seen[$hit.Idx] = $true
      $selected += $hit
    }
  }

  $base = ''
  if ($BasePrompt) { $base = ($BasePrompt.Trim() -replace '[\r\n]+', ' ') }

  $addPhrases = New-Object System.Collections.Generic.List[string]
  $phraseSeen = @{}
  $tags = @()
  $notes = @()
  foreach ($e in $selected) {
    $tags += ('<lora:{0}:{1}>' -f $e.Name, $wstr)
    $notes += ('{0} (weight {1})' -f $e.Name, $wstr)
    if (-not $e.Act) { continue }
    $act = ($e.Act -replace '[\r\n]+', ' ').Trim()
    $actKey = $act.ToLowerInvariant()
    if ($phraseSeen.ContainsKey($actKey)) { continue }
    $trigger = (($act -split ',')[0]).Trim()
    $present = $false
    if ($trigger) {
      $pattern = '(?i)(?<![A-Za-z0-9_])' + [regex]::Escape($trigger) + '(?![A-Za-z0-9_])'
      if ([regex]::IsMatch($base, $pattern)) { $present = $true }
      foreach ($p in $addPhrases) {
        if ([regex]::IsMatch($p, $pattern)) { $present = $true }
      }
    }
    if (-not $present) {
      $phraseSeen[$actKey] = $true
      $addPhrases.Add($act) | Out-Null
    }
  }

  $finalPrompt = $base
  if ($addPhrases.Count -gt 0) {
    $added = $addPhrases -join ', '
    if ($base) { $finalPrompt = $added + ', ' + $base } else { $finalPrompt = $added }
  }
  $tagLine = ($tags -join ' ')
  $noteLine = 'none'
  if ($notes.Count -gt 0) { $noteLine = ($notes -join ', ') }

  Write-TextFile $OutPrompt $finalPrompt
  Write-TextFile $OutTags $tagLine
  Write-TextFile $OutNote $noteLine

  if ($selected.Count -gt 0) {
    Write-Output ("[LoRA] selected: " + $noteLine)
    if ($addPhrases.Count -gt 0) {
      Write-Output ("[LoRA] auto trigger words: " + ($addPhrases -join ', '))
    } else {
      Write-Output "[LoRA] trigger words already present in prompt, nothing added"
    }
  }
} catch {
  Write-Output ("[LoRA][WARN] apply_lora failed: " + $_.Exception.Message)
  try { if ($BasePrompt -and $OutPrompt) { Write-TextFile $OutPrompt $BasePrompt } } catch { }
  try { if ($OutTags) { Write-TextFile $OutTags '' } } catch { }
  try { if ($OutNote) { Write-TextFile $OutNote 'none' } } catch { }
}
