# Zabalí Rsync Commander pre Windows: okno (PyInstaller) + jadro + nástroje MSYS2 → priečinok a inštalátor.
#   powershell -File scripts\windows\package.ps1 -Engine build\windows\RsyncCommander [-Arch x64|arm64]
# Architektúra (x64 alebo arm64) sa berie z Pythonu, ktorým beží PyInstaller (platform.machine()): vzniknú súbory
# rsync-commander-<verzia>-windows-<arch>-… Natívny ARM64 build sa robí na ARM64 Windowse (Python, Swift aj Inno Setup tam).
# Vstup: priečinok s jadrom (RsyncCommander.exe, knižnice Swiftu, tools\) – v CI ho skladá krok pred týmto.
# Výstup: build\windows\app\Rsync Commander\ (spustiteľné bez inštalácie) a dist\rsync-commander-<verzia>-windows-<arch>-setup.exe.
# Treba: Python s balíkmi z packaging/windows/requirements.txt (pip install --require-hashes -r …: PySide6-Essentials, cryptography, pyinstaller, pillow len na ikonu, pypdf, truststore); Inno Setup 6 (ISCC).
param([string]$Engine = "build\windows\RsyncCommander", [ValidateSet("", "x64", "arm64")][string]$Arch = "")
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root
$Engine = (Resolve-Path $Engine).Path
$version = (Select-String -Path "linux\rsync_commander.py" -Pattern '^VERSION = "(.*)"$').Matches[0].Groups[1].Value
if (-not $version) { throw "V linux\rsync_commander.py sa nenašla verzia." }

# Architektúra balíka = architektúra Pythonu (PyInstaller zabalí jeho knižnice a spúšťač); -Arch ju len potvrdzuje.
$machine = (python -c "import platform; print(platform.machine().lower())").Trim()
$pythonArch = switch ($machine) { "amd64" { "x64" } "arm64" { "arm64" } default { throw "Nepodporovaná architektúra Pythonu: $machine" } }
if ($Arch -and $Arch -ne $pythonArch) { throw "Python je $pythonArch, požadované -Arch $Arch." }
$Arch = $pythonArch
Write-Output "architektúra balíka: $Arch"

python packaging\windows\make_ico.py docs\icon.png packaging\windows\build\rsync-commander.ico
if ($LASTEXITCODE -ne 0) { exit 1 }
python -m PyInstaller --noconfirm --distpath build\windows\app --workpath build\windows\pyinstaller packaging\windows\rsync-commander.spec
if ($LASTEXITCODE -ne 0) { exit 1 }

$app = Join-Path $root "build\windows\app\Rsync Commander"
# Typ procesora zo záhlavia PE: okno, rscc aj jadro musia byť pre architektúru balíka (inak by sa inštalátor
# tváril ako ARM64 a nesl x64 programy alebo naopak). Pribalené nástroje MSYS2 sú vždy x64 (na ARM64 ich Windows emuluje).
function Get-PeMachine([string]$Path) {
    $b = [System.IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToInt32($b, 0x3C)
    switch ([BitConverter]::ToUInt16($b, $pe + 4)) { 0x8664 { "x64" } 0xAA64 { "arm64" } 0x14C { "x86" } default { "?" } }
}
foreach ($exe in (Join-Path $app "Rsync Commander.exe"), (Join-Path $app "rscc.exe"), (Join-Path $Engine "RsyncCommander.exe")) {
    $m = Get-PeMachine $exe
    if ($m -ne $Arch) { throw "$exe je $m, čakalo sa $Arch." }
}
Write-Output "ok    okno, rscc.exe a jadro sú $Arch"
$engineOut = Join-Path $app "engine"
New-Item -ItemType Directory -Force $engineOut | Out-Null
Copy-Item (Join-Path $Engine "RsyncCommander.exe"), (Join-Path $Engine "*.dll") $engineOut
Copy-Item -Recurse -Force (Join-Path $Engine "tools") $engineOut
Copy-Item LICENSE $app
# Softvérové OpenGL (Mesa llvmpipe, ~20 MB) PyInstaller priberá k Qt; okno z QtWidgets ho nepoužíva a jeho
# licencie by bolo treba vypisovať zvlášť – do balíka nejde.
Get-ChildItem $app -Recurse -Filter "opengl32sw.dll" | Remove-Item -Force
# Ďalej nepotrebné (nič ich neimportuje, Qt ich načíta len pre funkcie, ktoré okno nepoužíva): šifrovanie v Qt (https ide
# cez Python) aj s druhou kópiou OpenSSL, vykresľovanie Direct2D, prázdna platforma a dotyková sieť TUIO. ~10 MB.
$internal = Join-Path $app "_internal"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $internal "PySide6\plugins\tls"),
    (Join-Path $internal "PySide6\plugins\platforms\qdirect2d.dll"), (Join-Path $internal "PySide6\plugins\platforms\qminimal.dll"),
    (Join-Path $internal "PySide6\plugins\generic")
# OpenSSL: x64 Python má vlastné libssl-3.dll / libcrypto-3.dll, druhú kópiu (libssl-3-x64.dll, libcrypto-3-x64.dll)
# prináša Qt – tá ide preč. ARM64 Python pomenúva vlastný OpenSSL s príponou (libssl-3-arm64.dll) a Qt má rovnaké
# meno, takže ide o jeden súbor, ktorý používa aj _ssl.pyd – ten ostáva (nemazať!).
if ($Arch -eq "x64") {
    Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $internal "libssl-3-x64.dll"), (Join-Path $internal "libcrypto-3-x64.dll")
    $openssl = "libssl-3.dll", "libcrypto-3.dll"
} else {
    $openssl = "libssl-3-$Arch.dll", "libcrypto-3-$Arch.dll"
}
# https v appke ide cez Python (_ssl, _hashlib s vlastným OpenSSL): tie musia ostať.
foreach ($needed in (@("_ssl.pyd", "_hashlib.pyd") + $openssl)) {
    if (-not (Test-Path (Join-Path $internal $needed))) { Write-Error "Chýba $needed – https by v appke nefungovalo."; exit 1 }
}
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

$iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", (Get-Command ISCC.exe -ErrorAction SilentlyContinue).Source) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $iscc) { throw "Inno Setup 6 nie je nainštalovaný (choco install innosetup)." }
& $iscc "/DAppVersion=$version" "/DArch=$Arch" /Qp packaging\windows\installer.iss
if ($LASTEXITCODE -ne 0) { exit 1 }
Get-ChildItem "dist\*windows-$Arch-setup.exe" | ForEach-Object { Write-Output ("{0}  {1:N1} MB" -f $_.Name, ($_.Length / 1MB)) }

# --- Prenosná verzia: tá istá appka ako zip so značkou portable.txt (bez inštalácie; dáta v data\ vedľa programu) ----
$portable = Join-Path $root "build\windows\portable"
Remove-Item -Recurse -Force $portable -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $portable | Out-Null
$portableApp = Join-Path $portable "Rsync Commander"
Copy-Item -Recurse $app $portableApp
Copy-Item packaging\portable.txt (Join-Path $portableApp "portable.txt")
# Skúška: obľúbené z prenosného rscc.exe idú do data\config vedľa neho, do registrov nič (testovací kľúč nesmie vzniknúť).
$testKey = "Software\rsync-commander-package-check\portable-$PID"
$env:RSCC_SETTINGS_KEY = $testKey
& (Join-Path $portableApp "rscc.exe") fav add $root --name "package check" | Out-Null
$code = $LASTEXITCODE
Remove-Item Env:RSCC_SETTINGS_KEY
if ($code -ne 0 -or -not (Test-Path (Join-Path $portableApp "data\config\rsync-commander.ini"))) {
    throw "Prenosná verzia nezapísala nastavenia do data\config."
}
if (Test-Path "HKCU:\$testKey") { throw "Prenosná verzia zapísala do registrov." }
Remove-Item -Recurse -Force (Join-Path $portableApp "data")
Write-Output "ok    prenosná verzia píše dáta vedľa seba, nie do registrov"
$zip = "dist\rsync-commander-$version-windows-$Arch-portable.zip"
Remove-Item $zip -ErrorAction SilentlyContinue
# tar.exe (bsdtar vo Windowse 10+) píše do zipu cesty s / (Compress-Archive v PowerShelli 5.1 so \, čo niektoré
# rozbaľovače mimo Windowsu nepoznajú).
& "$env:SystemRoot\System32\tar.exe" -a -c -f $zip -C $portable "Rsync Commander"
if ($LASTEXITCODE -ne 0) { throw "Zip prenosnej verzie sa nepodarilo vytvoriť." }
Get-Item $zip | ForEach-Object { Write-Output ("{0}  {1:N1} MB" -f $_.Name, ($_.Length / 1MB)) }

# --- Prenosná verzia len pre terminál: rscc.exe (príkazy aj dvojpanelové rozhranie) + jadro, bez okna a Qt ----------
$cliPortable = Join-Path $portable "Rsync Commander CLI"
Copy-Item -Recurse (Join-Path $root "build\windows\app\rscc") $cliPortable
Copy-Item -Recurse $engineOut (Join-Path $cliPortable "engine")
Copy-Item LICENSE $cliPortable
Copy-Item packaging\portable.txt (Join-Path $cliPortable "portable.txt")
python scripts\windows\third_party.py $cliPortable
if ($LASTEXITCODE -ne 0) { exit 1 }
if (Test-Path (Join-Path $cliPortable "_internal\PySide6")) { throw "Prenosná verzia pre terminál obsahuje Qt." }
& (Join-Path $cliPortable "rscc.exe") --tui-selfcheck
if ($LASTEXITCODE -ne 0) { throw "rscc.exe v prenosnej verzii pre terminál nenašiel Textual." }
$env:RSCC_SETTINGS_KEY = $testKey
& (Join-Path $cliPortable "rscc.exe") fav add $root --name "package check" | Out-Null
$code = $LASTEXITCODE
Remove-Item Env:RSCC_SETTINGS_KEY
if ($code -ne 0 -or -not (Test-Path (Join-Path $cliPortable "data\config\rsync-commander.ini"))) {
    throw "Prenosná verzia pre terminál nezapísala nastavenia do data\config."
}
if (Test-Path "HKCU:\$testKey") { throw "Prenosná verzia pre terminál zapísala do registrov." }
# Kopírovanie cez jadro: rscc nájde jadro vedľa seba a log zapíše do data\logs.
$copyCheck = Join-Path $portable "cli-copy-check"
& (Join-Path $cliPortable "rscc.exe") copy (Join-Path $cliPortable "LICENSE") $copyCheck | Out-Null
if ($LASTEXITCODE -ne 0 -or -not (Get-ChildItem (Join-Path $cliPortable "data\logs") -Filter *.log -ErrorAction SilentlyContinue)) {
    throw "rscc.exe v prenosnej verzii pre terminál nepreniesol súbor cez jadro."
}
Remove-Item -Recurse -Force (Join-Path $cliPortable "data"), $copyCheck
Write-Output "ok    prenosná verzia pre terminál: rscc s rozhraním, jadro vedľa seba, dáta v data\, nie v registroch"
$cliZip = "dist\rsync-commander-$version-windows-$Arch-cli-portable.zip"
Remove-Item $cliZip -ErrorAction SilentlyContinue
& "$env:SystemRoot\System32\tar.exe" -a -c -f $cliZip -C $portable "Rsync Commander CLI"
if ($LASTEXITCODE -ne 0) { throw "Zip prenosnej verzie pre terminál sa nepodarilo vytvoriť." }
Get-Item $cliZip | ForEach-Object { Write-Output ("{0}  {1:N1} MB" -f $_.Name, ($_.Length / 1MB)) }
