param(
  [string]$Family = 'all'
)
$families = @('all', 'sd15', 'sdxl')
if ($families -notcontains $Family) { $Family = 'all' }

$roots = @(
  (Join-Path $PSScriptRoot 'loras')
)
$n = 0
$lines = New-Object System.Collections.Generic.List[string]
foreach ($r in $roots) {
  if (-not (Test-Path -LiteralPath $r)) { continue }
  Get-ChildItem -LiteralPath $r -Recurse -File -Include *.safetensors,*.ckpt -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_.Name -like 'put_loras_here*') { return }
    if ($_.Length -gt 4GB) { return }
    $isDiff = $false
    $fam = 'sd15'
    try {
      $fs = [System.IO.File]::OpenRead($_.FullName)
      try {
        $buf = New-Object byte[] 65536
        $read = $fs.Read($buf, 0, 65536)
        if ($read -ge 16) {
          $hlen = [int][BitConverter]::ToUInt64($buf, 0)
          if ($hlen -gt 0 -and $hlen -lt 100000000) {
            $take = [Math]::Min($hlen, $read - 8)
            if ($take -gt 0) {
              $hdr = [System.Text.Encoding]::UTF8.GetString($buf, 8, $take)
              if ($hdr -match 'lora\.down\.weight' -or $hdr -match 'lora_down\.weight' -or $hdr -match 'lora_A\.weight') {
                $isDiff = $true
              }
              # SDXL LoRA: dual text encoder keys (lora_te1_ / lora_te2_ / text_encoder_2) or label_emb
              if ($hdr -match 'lora_te2_|lora_te1_|text_encoder_2|label_emb') { $fam = 'sdxl' }
            }
          }
        }
      } finally { $fs.Close() }
    } catch { }
    if ($_.BaseName -match '_animagine_xl4$|_wai_illustrious_v17$|^sdxl') { $fam = 'sdxl' }
    if (-not $isDiff) { return }
    if ($Family -ne 'all' -and $fam -ne $Family) { return }
    # Activation words live in a sidecar with the same base name, e.g. inuyasha.txt
    $act = ''
    $actFile = Join-Path $_.DirectoryName ($_.BaseName + '.txt')
    if (Test-Path -LiteralPath $actFile) {
      try {
        $raw = [System.IO.File]::ReadAllText($actFile, [System.Text.Encoding]::UTF8)
        $act = (($raw -replace '\r?\n', ' ') -replace '\|', '/').Trim()
      } catch { }
    }
    $n++
    $line = '{0}|{1}|{2}|{3}' -f $n, $_.BaseName, $_.DirectoryName, $act
    $lines.Add($line)
    Write-Output $line
  }
}
try {
  $idxDir = Join-Path $PSScriptRoot 'loras'
  if (Test-Path -LiteralPath $idxDir) {
    $idxName = '_lora_index.txt'
    if ($Family -ne 'all') { $idxName = '_lora_index_' + $Family + '.txt' }
    [System.IO.File]::WriteAllLines((Join-Path $idxDir $idxName), $lines, (New-Object System.Text.UTF8Encoding($false)))
  }
} catch { }
