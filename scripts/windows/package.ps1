# Zabalí Rsync Commander pre Windows: okno (PyInstaller) + jadro + nástroje MSYS2 → priečinok a inštalátor.
#   powershell -File scripts\windows\package.ps1 -Engine build\windows\RsyncCommander
# Vstup: priečinok s jadrom (RsyncCommander.exe, knižnice Swiftu, tools\) – v CI ho skladá krok pred týmto.
# Výstup: build\windows\app\Rsync Commander\ (spustiteľné bez inštalácie) a dist\rsync-commander-<verzia>-windows-x64-setup.exe.
# Treba: Python s balíkmi z packaging/windows/requirements.txt (pip install --require-hashes -r …: PySide6-Essentials, cryptography, pyinstaller, pillow len na ikonu, pypdf, truststore); Inno Setup 6 (ISCC).
param([string]$Engine = "build\windows\RsyncCommander")
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root
$Engine = (Resolve-Path $Engine).Path
$version = (Select-String -Path "linux\rsync_commander.py" -Pattern '^VERSION = "(.*)"$').Matches[0].Groups[1].Value
if (-not $version) { throw "V linux\rsync_commander.py sa nenašla verzia." }

python packaging\windows\make_ico.py docs\icon.png packaging\windows\build\rsync-commander.ico
if ($LASTEXITCODE -ne 0) { exit 1 }
python -m PyInstaller --noconfirm --distpath build\windows\app --workpath build\windows\pyinstaller packaging\windows\rsync-commander.spec
if ($LASTEXITCODE -ne 0) { exit 1 }

$app = Join-Path $root "build\windows\app\Rsync Commander"
$engineOut = Join-Path $app "engine"
New-Item -ItemType Directory -Force $engineOut | Out-Null
Copy-Item (Join-Path $Engine "RsyncCommander.exe"), (Join-Path $Engine "*.dll") $engineOut
Copy-Item -Recurse -Force (Join-Path $Engine "tools") $engineOut
Copy-Item LICENSE $app
# Softvérové OpenGL (Mesa llvmpipe, ~20 MB) PyInstaller priberá k Qt; okno z QtWidgets ho nepoužíva a jeho
# licencie by bolo treba vypisovať zvlášť – do balíka nejde.
Get-ChildItem $app -Recurse -Filter "opengl32sw.dll" | Remove-Item -Force
# Licencie cudzích súčastí (THIRD-PARTY-NOTICES.txt + priečinok licenses).
python scripts\windows\third_party.py $app
if ($LASTEXITCODE -ne 0) { exit 1 }

# Skúška: zabalená appka sa musí sama spustiť, nájsť jadro a vykresliť okno.
$shot = Join-Path $root "build\windows\smoke.png"
Remove-Item $shot -ErrorAction SilentlyContinue
$env:QT_QPA_PLATFORM = "offscreen"
$run = Start-Process -FilePath (Join-Path $app "Rsync Commander.exe") -ArgumentList "--screenshot", "`"$shot`"" -PassThru
if (-not $run.WaitForExit(60000)) { $run.Kill(); throw "Zabalená appka sa do minúty neukončila." }
Remove-Item Env:QT_QPA_PLATFORM
if (-not (Test-Path $shot)) { throw "Zabalená appka nevykreslila okno (kód $($run.ExitCode))." }
Write-Output "ok    zabalená appka sa spustila a vykreslila okno"
# rscc.exe: príkazy aj pribalený Textual pre dvojpanelové rozhranie.
& (Join-Path $app "rscc.exe") --version
if ($LASTEXITCODE -ne 0) { throw "rscc.exe sa nespustil." }
& (Join-Path $app "rscc.exe") --tui-selfcheck
if ($LASTEXITCODE -ne 0) { throw "rscc.exe nenašiel Textual (dvojpanelové rozhranie)." }
Write-Output "ok    rscc.exe beží a má Textual"

$iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw "Inno Setup 6 nie je nainštalovaný (choco install innosetup)." }
& $iscc "/DAppVersion=$version" /Qp packaging\windows\installer.iss
if ($LASTEXITCODE -ne 0) { exit 1 }
Get-ChildItem dist\*windows*setup.exe | ForEach-Object { Write-Output ("{0}  {1:N1} MB" -f $_.Name, ($_.Length / 1MB)) }
