# 自动下载模型脚本（SD Portable Kit）
#
# 用法（在解压目录下运行）:
#   powershell -NoProfile -File download_models.ps1                      # 下载全部（SD1.5 + SDXL + VAE）
#   powershell -NoProfile -File download_models.ps1 -Set sd15            # 只下 SD1.5 套装（OpenVINO 模式用）
#   powershell -NoProfile -File download_models.ps1 -Set sdxl            # 只下 SDXL 套装（Vulkan/CPU 模式用）
#   powershell -NoProfile -File download_models.ps1 -Set vae             # 只下 SDXL fp16-fix VAE
#   powershell -NoProfile -File download_models.ps1 -Set list            # 查看清单
#   powershell -NoProfile -File download_models.ps1 -Mirror https://hf-mirror.com   # 国内镜像
#   powershell -NoProfile -File download_models.ps1 -Proxy http://127.0.0.1:7897    # 走本地代理
#   powershell -NoProfile -File download_models.ps1 -ConvertSd15         # 下完 SD1.5 后顺便转 OpenVINO（需先跑 setup_openvino_env.ps1）
#   powershell -NoProfile -File download_models.ps1 -DryRun              # 只打印 URL 不下载
#
# 模型均下载到本目录的 models\ 下（支持断点续传；大小校验通过才算完成）。
# 模型许可证以各原仓库为准（见 THIRD_PARTY_NOTICES.md）。本脚本只做下载，不修改文件。
param(
    [ValidateSet("all", "sd15", "sdxl", "vae", "list")][string]$Set = "all",
    [string]$Mirror = "https://huggingface.co",
    [string]$Proxy = "",
    [switch]$ConvertSd15,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$modelsDir = Join-Path $root "models"
if (-not (Test-Path -LiteralPath $modelsDir)) { New-Item -ItemType Directory -Force -Path $modelsDir | Out-Null }

# 清单：Set = sd15 / sdxl / vae；Name = 保存到 models\ 的文件名；Repo/Path = HF 上的位置；Size = 字节数校验；OvName = OpenVINO 输出目录名（models_ov\<OvName>_fp16）
$items = @(
    @{ Set = "sd15"; Name = "7th_anime_v3_B_fp16.safetensors";     Repo = "mixfox/7th_anime_v3_fp16";          Path = "7th_anime_v3_B.fp16.safetensors";  Size = 2132625894; OvName = "7th_anime_v3_B";    Note = "SD1.5 · 社区转存（原作者 7th / Civitai，许可以原页为准）" },
    @{ Set = "sd15"; Name = "mistoonAnime_v10.safetensors";        Repo = "nergaldarski/mistoonAnime";         Path = "mistoonAnime_v10.safetensors";     Size = 2132626102; OvName = "mistoonAnime_v10";  Note = "SD1.5 · 社区转存（原作者 mistoon / Civitai，许可以原页为准）" },
    @{ Set = "sdxl"; Name = "animagine-xl-4.0-opt.safetensors";    Repo = "cagliostrolab/animagine-xl-4.0";    Path = "animagine-xl-4.0-opt.safetensors"; Size = 6938350040; OvName = $null;               Note = "SDXL · 官方仓库 · OpenRAIL++" },
    @{ Set = "sdxl"; Name = "waiIllustriousSDXL_v170.safetensors"; Repo = "LyliaEngine/waiIllustriousSDXL_v170"; Path = "waiIllustriousSDXL_v170.safetensors"; Size = 6938040682; OvName = "waiIllustriousSDXL_v170"; Note = "SDXL · 官方仓库 · CDLA-Permissive-2.0" },
    @{ Set = "vae";  Name = "sdxl_vae-fp16-fix.safetensors";       Repo = "madebyollin/sdxl-vae-fp16-fix";     Path = "sdxl.vae.safetensors";             Size = 334641162;  OvName = $null;               Note = "SDXL fp16-fix VAE" }
)

if ($Set -eq "list") {
    $items | ForEach-Object { "{0,-5} {1,-40} {2,8:N2} GB  {3}" -f $_.Set, $_.Name, ($_.Size / 1GB), $_.Note }
    exit 0
}

if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
    throw "curl.exe not found (Windows 10/11 自带；请从 https://curl.se/windows/ 获取)"
}

$todo = $items | Where-Object { $Set -eq "all" -or $_.Set -eq $Set -or ($Set -eq "sdxl" -and $_.Set -eq "vae") }
$Mirror = $Mirror.TrimEnd("/")

foreach ($it in $todo) {
    $url = "{0}/{1}/resolve/main/{2}" -f $Mirror, $it.Repo, $it.Path
    $dst = Join-Path $modelsDir $it.Name
    if ($DryRun) {
        "DRY  {0}`n     -> {1} ({2:N2} GB)" -f $url, $dst, ($it.Size / 1GB)
        continue
    }
    if (Test-Path -LiteralPath $dst) {
        $cur = (Get-Item -LiteralPath $dst).Length
        if ($cur -eq $it.Size) { "SKIP {0} (already complete: {1:N2} GB)" -f $it.Name, ($cur / 1GB); continue }
        "RESUME {0} ({1:N2}/{2:N2} GB already there)" -f $it.Name, ($cur / 1GB), ($it.Size / 1GB)
    } else {
        "GET  {0}  [{1:N2} GB]  {2}" -f $it.Name, ($it.Size / 1GB), $it.Note
    }
    $curlArgs = @("-L", "-C", "-", "--retry", "5", "--retry-delay", "3", "--connect-timeout", "30", "-sS", "-o", $dst)
    if ($Proxy) { $curlArgs += @("-x", $Proxy) }
    $curlArgs += $url
    & curl.exe @curlArgs
    if ($LASTEXITCODE -ne 0) { Write-Warning ("curl exit {0} for {1} (可重新运行本脚本断点续传)" -f $LASTEXITCODE, $it.Name); continue }
    $got = (Get-Item -LiteralPath $dst).Length
    if ($got -eq $it.Size) { "OK   {0}  ({1:N2} GB, size verified)" -f $it.Name, ($got / 1GB) }
    else { Write-Warning ("SIZE MISMATCH {0}: got {1} expected {2} (重新运行可续传)" -f $it.Name, $got, $it.Size) }
}

if ($ConvertSd15 -and -not $DryRun) {
    $conv = Join-Path $root "openvino\tools\convert_model.ps1"
    $convPy = Join-Path $root "openvino\tools\convert-venv\Scripts\python.exe"
    if (-not (Test-Path -LiteralPath $convPy)) {
        Write-Warning "转换环境不在：请先运行 setup_openvino_env.ps1（然后重跑本脚本 -ConvertSd15，或手动跑 convert_model.ps1）"
    } else {
        foreach ($it in ($items | Where-Object { $_.Set -eq "sd15" -and $_.OvName })) {
            $src = Join-Path $modelsDir $it.Name
            $ovOut = Join-Path $root ("models_ov\" + $it.OvName + "_fp16")
            if (-not (Test-Path -LiteralPath $src)) { continue }
            if (Test-Path -LiteralPath $ovOut) { "OV   {0} already converted -> {1}" -f $it.Name, $ovOut; continue }
            "CONVERT {0} -> OpenVINO fp16 (~1 min, CPU)..." -f $it.Name
            & powershell -NoProfile -ExecutionPolicy Bypass -File $conv -ModelPath $src -Name $it.OvName -WeightFormat fp16
        }
    }
}

"Done. Models are in: $modelsDir"
"下一步：双击 sd_launch.bat 选模式（[1] OpenVINO GPU / [2] Legacy Vulkan / [3] Legacy CPU）"
