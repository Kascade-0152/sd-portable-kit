@echo off
setlocal enabledelayedexpansion
title Stable Diffusion - Portable (OpenVINO GPU / Vulkan / CPU + LoRA)
cd /d "%~dp0"

set "MODELS=%~dp0models"
set "OUTROOT=%~dp0output"
if not exist "%OUTROOT%" mkdir "%OUTROOT%"
set "OVPY=%~dp0openvino\venv\Scripts\python.exe"
set "OVRUN=%~dp0openvino\ov_generate.py"
set "OVMODELS=%~dp0models_ov"

REM ===========================================================
REM  sd_launch.bat MODEL BACKEND "PROMPT" W H STEPS SEED COUNT
REM  (no arguments = interactive menu)
REM  MODEL: 7 = 7th_anime_v3_B_fp16   8 = mistoonAnime_v10 (SD1.5)
REM         9 = animagine-xl-4.0-opt  10 = waiIllustriousSDXL_v170 (SDXL, legacy sd-cli only)
REM ===========================================================
if not "%~1"=="" goto CLIMODE

:GOMENU
set "MODEL="
set "MODELPATH="
set "W="
set "H="
set "BACKEND="
set "SPROMPT="
set "COUNT="
set "SEED="
set "STEPS="
set "LORASEL="
set "LORATAGS="
set "LORAW="
set "LORANOTE=none"
set "SPROMPT_EMPTY=0"
set "ENGINE=ov"
set "OVDIR="

cls
echo ============================================================
echo    Stable Diffusion   -   Intel Arc OpenVINO GPU (XMX)
echo                            + Vulkan / CPU fallback
echo ============================================================
echo.
echo   [7]  7th_anime_v3_B            SD1.5   1.99 GB   TV anime
echo   [8]  mistoonAnime_v10          SD1.5   1.99 GB   clean anime
echo   [9]  Animagine XL 4.0 Opt      SDXL    6.94 GB   anime (Vulkan/CPU)
echo   [10] WAI-Illustrious v17.0     SDXL    6.94 GB   anime (Vulkan/CPU)
echo   [0]  Exit
echo.
set "MC="
set /p "MC=Choose model [7]: "
if not defined MC goto EOFEXIT
if "!MC!"=="0" goto EOFEXIT
if "!MC!"=="" set "MC=7"
if "!MC!"=="7" goto MODEL_OK
if "!MC!"=="8" goto MODEL_OK
if "!MC!"=="9" goto MODEL_OK
if "!MC!"=="10" goto MODEL_OK
echo.
echo [ERROR] Unknown model number: !MC!
pause
goto GOMENU

:MODEL_OK
set "FAMILY=sd15"
if "!MC!"=="9" set "FAMILY=sdxl"
if "!MC!"=="10" set "FAMILY=sdxl"

echo.
if "!FAMILY!"=="sdxl" goto BACKEND_SDXL
echo   Backend:
echo     [1] OpenVINO GPU (Arc XMX)   FASTEST, recommended
echo     [2] Legacy Vulkan (sd-cli)   old backend
echo     [3] Legacy CPU (sd-cli)      SLOW
echo.
set "BE="
set /p "BE=Choose backend [1]: "
if not defined BE goto EOFEXIT
if "!BE!"=="" set "BE=1"
set "ENGINE=ov"
set "BACKEND=vulkan0"
set "OPTARGS=--diffusion-fa --diffusion-conv-direct --disable-segmented-compute --eager-load"
if "!BE!"=="2" set "ENGINE=legacy"
if "!BE!"=="3" (set "ENGINE=legacy" & set "BACKEND=cpu" & set "OPTARGS=")
goto AFTER_BACKEND

:BACKEND_SDXL
echo   Backend ^(SDXL uses legacy sd-cli only; OpenVINO engine is SD1.5-only^):
echo     [1] Vulkan GPU ^(Arc iGPU^)   recommended
echo     [2] CPU                        SLOW
echo.
set "BE="
set /p "BE=Choose backend [1]: "
if not defined BE goto EOFEXIT
if "!BE!"=="" set "BE=1"
set "ENGINE=legacy"
set "BACKEND=vulkan0"
set "OPTARGS=--diffusion-fa --diffusion-conv-direct --disable-segmented-compute --eager-load"
if "!BE!"=="2" (set "BACKEND=cpu" & set "OPTARGS=")
:AFTER_BACKEND

echo.
set "SPROMPT="
set /p "SPROMPT=Prompt (empty = default): "
if not defined SPROMPT (
  set "SPROMPT=a red apple on a wooden table, soft daylight, photograph"
  set "SPROMPT_EMPTY=1"
)

echo.
if "!FAMILY!"=="sdxl" echo   Size ^(SDXL^): [1] 1024x1024  [2] 832x1216 portrait  [3] 1216x832 landscape  [4] 768x1344 tall  [5] custom
if not "!FAMILY!"=="sdxl" echo   Size: [1] 512x512  [2] 768x768  [3] 512x768 portrait  [4] 768x512 landscape  [5] custom
set "SC="
set /p "SC=Choose size [1]: "
if not defined SC set "SC=1"
if "!FAMILY!"=="sdxl" goto SIZE_SDXL
if "!SC!"=="2" (set "W=768" & set "H=768")
if "!SC!"=="3" (set "W=512" & set "H=768")
if "!SC!"=="4" (set "W=768" & set "H=512")
if "!SC!"=="5" (
  set "W="
  set "H="
  echo   width/height must be multiples of 8; SD1.5: keep max 768, 512 first then upscale
  set /p "W=Width [512]: "
  set /p "H=Height [512]: "
  if not defined W set "W=512"
  if not defined H set "H=512"
  for /f "delims=0123456789" %%i in ("!W!") do set "W=512"
  for /f "delims=0123456789" %%i in ("!H!") do set "H=512"
  if !W! LSS 8 set "W=512"
  if !H! LSS 8 set "H=512"
)
if not defined W (set "W=512" & set "H=512")
goto SIZE_DONE

:SIZE_SDXL
if "!SC!"=="2" (set "W=832" & set "H=1216")
if "!SC!"=="3" (set "W=1216" & set "H=832")
if "!SC!"=="4" (set "W=768" & set "H=1344")
if "!SC!"=="5" (
  set "W="
  set "H="
  echo   width/height must be multiples of 8; SDXL native 1024x1024
  set /p "W=Width [1024]: "
  set /p "H=Height [1024]: "
  if not defined W set "W=1024"
  if not defined H set "H=1024"
  for /f "delims=0123456789" %%i in ("!W!") do set "W=1024"
  for /f "delims=0123456789" %%i in ("!H!") do set "H=1024"
  if !W! LSS 64 set "W=1024"
  if !H! LSS 64 set "H=1024"
)
if not defined W (set "W=1024" & set "H=1024")
:SIZE_DONE

echo.
set "DEFSTEPS=20"
if "!FAMILY!"=="sdxl" set "DEFSTEPS=28"
set /p "STEPS=Steps [!DEFSTEPS!]: "
if not defined STEPS set "STEPS=!DEFSTEPS!"
set /p "SEED=Seed (empty = random): "
if not defined SEED set "SEED=-1"
set /p "COUNT=How many images [1]: "
if not defined COUNT set "COUNT=1"

call :SCANLORA
echo.
echo   LoRA (diffusers format; multi-select allowed, e.g. 3 or 3,5):
if "!LN!"=="0" echo     (none found)
for /l %%i in (1,1,!LN!) do (
  if defined LAC%%i (
    echo     [%%i]  !LNM%%i!  ^<trigger: !LAC%%i!^>
  ) else (
    echo     [%%i]  !LNM%%i!
  )
)
echo     [0]  no LoRA
echo.
set "LS="
set /p "LS=Choose LoRA(s) [0]: "
if not defined LS goto EOFEXIT
if "!LS!"=="" set "LS=0"
if "!LS!"=="0" goto PICKMODEL
set "LORAW=1"
set /p "LORAW=LoRA weight (all selected) [1]: "
if not defined LORAW set "LORAW=1"
set "SD_LORA_SEL=!LS!"
set "SD_LORA_WEIGHT=!LORAW!"
set "SD_BASE_PROMPT=!SPROMPT!"
if "!SPROMPT_EMPTY!"=="1" set "SD_BASE_PROMPT=anime screenshot style, high quality"
set "SD_OUT_PROMPT=%~dp0output\_lora_prompt.tmp"
set "SD_OUT_TAGS=%~dp0output\_lora_tags.tmp"
set "SD_OUT_NOTE=%~dp0output\_lora_note.tmp"
set "SD_LORA_FAMILY=!FAMILY!"
set "SD_CP="
for /f "tokens=2 delims=:" %%C in ('chcp') do set "SD_CP=%%C"
set "SD_CP=!SD_CP: =!"
set "SD_CP=!SD_CP:.=!"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0apply_lora.ps1"
set "LORATAGS="
if exist "!SD_OUT_TAGS!" (
  for /f "usebackq delims=" %%T in ("!SD_OUT_TAGS!") do set "LORATAGS=%%T"
)
if exist "!SD_OUT_PROMPT!" (
  for /f "usebackq delims=" %%P in ("!SD_OUT_PROMPT!") do set "SPROMPT=%%P"
)
if exist "!SD_OUT_NOTE!" (
  for /f "usebackq delims=" %%N in ("!SD_OUT_NOTE!") do set "LORANOTE=%%N"
)
if defined LORATAGS (
  set "LORAARG= --lora-model-dir "%~dp0loras""
) else (
  set "LORANOTE=none"
)
del /q "!SD_OUT_PROMPT!" "!SD_OUT_TAGS!" "!SD_OUT_NOTE!" >nul 2>nul
goto PICKMODEL

:CLIMODE
set "MC=%~1"
set "FAMILY=sd15"
if "!MC!"=="9" set "FAMILY=sdxl"
if "!MC!"=="10" set "FAMILY=sdxl"
set "BE=%~2"
if "%~2"=="" set "BE=gpu"
if "%~3"=="" (set "SPROMPT=a red apple on a wooden table, soft daylight, photograph") else (set "SPROMPT=%~3")
if "%~4"=="" (set "W=512") else (set "W=%~4")
if "%~5"=="" (set "H=512") else (set "H=%~5")
if "%~6"=="" (set "STEPS=20") else (set "STEPS=%~6")
if "%~7"=="" (set "SEED=-1") else (set "SEED=%~7")
if "%~8"=="" (set "COUNT=1") else (set "COUNT=%~8")
if "!FAMILY!"=="sdxl" if "%~4"=="" set "W=1024"
if "!FAMILY!"=="sdxl" if "%~5"=="" set "H=1024"
if "!FAMILY!"=="sdxl" if "%~6"=="" set "STEPS=28"
set "ENGINE=ov"
set "BACKEND=vulkan0"
set "OPTARGS=--diffusion-fa --diffusion-conv-direct --disable-segmented-compute --eager-load"
if /i "!BE!"=="cpu" (set "ENGINE=legacy" & set "BACKEND=cpu" & set "OPTARGS=")
if /i "!BE!"=="vulkan" set "ENGINE=legacy"
if /i "!BE!"=="legacy" set "ENGINE=legacy"
if "!FAMILY!"=="sdxl" set "ENGINE=legacy"
if "!FAMILY!"=="sdxl" set "BACKEND=vulkan0"
if "!FAMILY!"=="sdxl" set "OPTARGS=--diffusion-fa --diffusion-conv-direct --disable-segmented-compute --eager-load"
if "!FAMILY!"=="sdxl" if /i "!BE!"=="cpu" set "BACKEND=cpu"
if "!FAMILY!"=="sdxl" if /i "!BE!"=="cpu" set "OPTARGS="
set "LORASEL="
set "LORATAGS="
set "LORAARG="
set "LORANOTE=none"
goto PICKMODEL

:PICKMODEL
if "!MC!"=="7" set "MODEL=7th_anime_v3_B_fp16.safetensors"
if "!MC!"=="8" set "MODEL=mistoonAnime_v10.safetensors"
if "!MC!"=="9" set "MODEL=animagine-xl-4.0-opt.safetensors"
if "!MC!"=="10" set "MODEL=waiIllustriousSDXL_v170.safetensors"
if "!MC!"=="7" set "OVDIR=%OVMODELS%\7th_anime_v3_B_fp16"
if "!MC!"=="8" set "OVDIR=%OVMODELS%\mistoonAnime_v10_fp16"
set "VAEARG="
if not "!FAMILY!"=="sdxl" goto VAE_SET_DONE
if exist "%~dp0models\sdxl_vae-fp16-fix.safetensors" (
  set "VAEARG=--vae "%~dp0models\sdxl_vae-fp16-fix.safetensors""
) else (
  echo.
  echo [ERROR] SDXL VAE not found: %~dp0models\sdxl_vae-fp16-fix.safetensors
  pause
  goto GOMENU
)
:VAE_SET_DONE
if not defined MODEL (
  echo.
  echo [ERROR] Unknown model number: !MC!
  pause
  goto GOMENU
)
set "MODELPATH=%MODELS%\!MODEL!"
if not exist "!MODELPATH!" (
  echo.
  echo [ERROR] Model file not found:
  echo         !MODELPATH!
  echo.
  pause
  goto GOMENU
)
if "!ENGINE!"=="ov" (
  if not exist "!OVDIR!\" (
    echo.
    echo [ERROR] OpenVINO model dir not found:
    echo         !OVDIR!
    echo.
    pause
    goto GOMENU
  )
  if not exist "!OVPY!" (
    echo.
    echo [ERROR] OpenVINO runtime not found:
    echo         !OVPY!
    echo.
    pause
    goto GOMENU
  )
)

if defined LORATAGS (
  set "SPROMPT=!SPROMPT! !LORATAGS!"
)

for /f "usebackq delims=" %%I in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"`) do set "STAMP=%%I"
if not defined STAMP set "STAMP=run"
set "OUTDIR=%OUTROOT%\!STAMP!"
if not exist "!OUTDIR!" mkdir "!OUTDIR!"

echo.
echo ------------------------------------------------------------
if "!ENGINE!"=="ov" (
  echo  Engine  : OpenVINO GPU [Intel Arc XMX]
  echo  Model   : !OVDIR!
) else (
  echo  Engine  : Legacy sd-cli [!BACKEND!]
  echo  Model   : !MODEL!
)
echo  Size    : !W! x !H!    Steps: !STEPS!    Seed: !SEED!
echo  Count   : !COUNT! image^(s^)
echo  LoRA    : !LORANOTE!
echo  Prompt  : !SPROMPT!
echo  Save to : !OUTDIR!
echo ------------------------------------------------------------
echo  Please wait...
echo.

if /i "!COUNT!"=="1" ( set "OUTPAT=!OUTDIR!\img_%%03d.png" ) else ( set "OUTPAT=!OUTDIR!\batch_%%03d.png" )

if "!ENGINE!"=="ov" goto RUN_OV

"%~dp0sd-cli.exe" ^
  -m "!MODELPATH!" ^
  !VAEARG! ^
  -p "!SPROMPT!" ^
  -n "blurry, low quality, watermark, text, deformed" ^
  --steps !STEPS! --cfg-scale 7 ^
  -W !W! -H !H! -s !SEED! -b !COUNT! ^
  -o "!OUTPAT!" ^
  --backend !BACKEND! !OPTARGS! ^
  --vae-tiling ^
  --log-level info!LORAARG!
goto RUN_DONE

:RUN_OV
"!OVPY!" "!OVRUN!" ^
  --model-dir "!OVDIR!" ^
  --prompt "!SPROMPT!" ^
  --negative "blurry, low quality, watermark, text, deformed" ^
  --steps !STEPS! --cfg 7 ^
  --width !W! --height !H! --seed !SEED! --count !COUNT! ^
  --output "!OUTPAT!" ^
  --device GPU !LORAARG!

:RUN_DONE

echo.
echo ============================================================
echo  DONE.  !COUNT! image^(s^) saved to:
echo  !OUTDIR!
echo  (previous images are kept - nothing was deleted)
echo ============================================================
if not defined SD_NO_OPEN start "" "!OUTDIR!"

if not "%~1"=="" ( ping -n 4 127.0.0.1 >nul & goto EOFEXIT )
echo.
pause
goto GOMENU

:SCANLORA
set "LN=0"
for /l %%i in (1,1,20) do ( set "LNM%%i=" & set "LRD%%i=" & set "LAC%%i=" )
for /f "usebackq tokens=1,2,3,4 delims=|" %%a in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0list_lora.ps1" -Family !FAMILY!`) do (
  set "LNM%%a=%%b"
  set "LRD%%a=%%c"
  set "LAC%%a=%%d"
  set "LN=%%a"
)
exit /b 0

:EOFEXIT
endlocal
exit /b 0
