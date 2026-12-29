# Testy jadra na Windowse s pribalenými nástrojmi MSYS2.
#   powershell -File scripts\windows\test.ps1 -Engine .build\release\RsyncCommander.exe -Tools build\windows\tools\usr\bin
param([string]$Engine = ".build\release\RsyncCommander.exe", [string]$Tools = "build\windows\tools\usr\bin")
$ErrorActionPreference = "Continue"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$env:RSC_TOOLS_DIR = (Resolve-Path $Tools).Path
$Engine = (Resolve-Path $Engine).Path
$failed = 0
function Check($ok, $what) {
    if ($ok) { Write-Output "ok    $what" } else { Write-Output "FAIL  $what"; $script:failed++ }
}
$work = Join-Path ([IO.Path]::GetTempPath()) ("rsc-test-" + [guid]::NewGuid())
$src = Join-Path $work "zdroj s medzerou"
New-Item -ItemType Directory -Force (Join-Path $src "priečinok\hlbšie") | Out-Null
Set-Content -Encoding UTF8 (Join-Path $src "súbor č. 1.txt") "prvý"
Set-Content -Encoding UTF8 (Join-Path $src "priečinok\hlbšie\c.txt") "tretí"

# Prázdny výstup (program spadol alebo sa nespustil) musí byť chyba. $global: – v skripte by priradenie vytvorilo vlastnú premennú.
$global:LASTEXITCODE = 99
$last = & $Engine --path-selftest | Select-Object -Last 1
Check (($LASTEXITCODE -eq 0) -and ($last -eq "all passed")) "cesty a masky (--path-selftest), kód $LASTEXITCODE"
$version = & (Join-Path $env:RSC_TOOLS_DIR "rsync.exe") --version | Select-Object -First 1
Check ($version -match "rsync\s+version\s+3") "pribalený rsync: $version"

$dst = Join-Path $work "cieľ"
$out = & $Engine --headless copy $dst $src
$out | Out-Host
Check ($LASTEXITCODE -eq 0) "kopírovanie s overením"
if ($LASTEXITCODE -ne 0) {
    # Pri chybe celý log rsyncu – samotná hláška jadra nestačí.
    $log = ($out | Where-Object { $_ -like "log: *" } | Select-Object -Last 1) -replace "^log: ", ""
    if ($log -and (Test-Path -LiteralPath $log)) { Get-Content -Encoding UTF8 -LiteralPath $log | Select-Object -Last 25 | Out-Host }
}
Check ((Get-Content -Encoding UTF8 -ErrorAction SilentlyContinue (Join-Path $dst "zdroj s medzerou\priečinok\hlbšie\c.txt")) -eq "tretí") "obsah po kopírovaní"
Check (Test-Path -LiteralPath (Join-Path $dst "zdroj s medzerou\súbor č. 1.txt")) "názov s diakritikou"

$moved = Join-Path $work "presun"
& $Engine --headless move $moved (Join-Path $src "súbor č. 1.txt") | Out-Host
Check (($LASTEXITCODE -eq 0) -and (Test-Path -LiteralPath (Join-Path $moved "súbor č. 1.txt")) -and -not (Test-Path -LiteralPath (Join-Path $src "súbor č. 1.txt"))) "presun"

$list = & $Engine --list-json $dst | ConvertFrom-Json
Check ($list.entries.name -contains "zdroj s medzerou") "výpis priečinka (--list-json)"

# Archív stiahnutý z internetu: rozbalený súbor musí niesť tú istú značku (Mark of the Web).
$zip = Join-Path $work "archív.zip"
Compress-Archive -Path (Join-Path $dst "zdroj s medzerou\priečinok") -DestinationPath $zip
Set-Content -LiteralPath $zip -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"
$listed = & $Engine --archive-list $zip
Check (($listed -join "`n") -match "priečinok") "výpis archívu"
$extracted = & $Engine --archive-extract "$zip/priečinok/hlbšie/c.txt" | Select-Object -First 1
Check (($LASTEXITCODE -eq 0) -and (Test-Path -LiteralPath $extracted)) "rozbalenie z archívu: $extracted"
$mark = Get-Content -LiteralPath $extracted -Stream Zone.Identifier -ErrorAction SilentlyContinue
Check ($mark -match "ZoneId=3") "rozbalený súbor má značku stiahnutia z internetu"

# Názvy mimo kódovej stránky systému (cyrilika, japončina): tar.exe z Windowsu na nich zlyhá, pribalený bsdtar nie.
$foreign = Join-Path $work "cudzie"
New-Item -ItemType Directory -Force (Join-Path $foreign "папка"), (Join-Path $foreign "日本") | Out-Null
Set-Content -Encoding UTF8 (Join-Path $foreign "папка\файл.txt") "x"
Set-Content -Encoding UTF8 -LiteralPath (Join-Path $foreign "日本\語 [1].txt") "y"
$zip2 = Join-Path $work "cudzie mená.zip"
Compress-Archive -Path (Join-Path $foreign "*") -DestinationPath $zip2
$listed = & $Engine --archive-list $zip2
Check ((($listed -join "`n") -match "папка") -and (($listed -join "`n") -match "日本")) "výpis archívu s názvami mimo kódovej stránky"
$listed = & $Engine --archive-list "$zip2/папка"
Check (($listed -join "`n") -match "файл\.txt") "priečinok vnútri archívu"
$extracted = & $Engine --archive-extract "$zip2/日本/語 [1].txt" | Select-Object -First 1
Check (($LASTEXITCODE -eq 0) -and (Test-Path -LiteralPath $extracted) -and ((Get-Content -Encoding UTF8 -LiteralPath $extracted) -eq "y")) "rozbalenie súboru s cudzím názvom: $extracted"

# Zlomyseľný archív: názvy so spätnou lomkou a „..“ nesmú pri rozbalení zapísať mimo cieľ.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$escape = "rsc-unik-" + [guid]::NewGuid() + ".txt"
$outside = @((Join-Path ([IO.Path]::GetTempPath()) $escape), (Join-Path $work $escape), (Join-Path $env:LOCALAPPDATA $escape))
$evil = Join-Path $work "zly.tar"
# tar (ustar) zapísaný ručne: zip by spätné lomky pri čítaní sám zmenil na obyčajné.
function TarEntry([string]$name, [string]$text) {
    $h = New-Object byte[] 512
    $n = [Text.Encoding]::UTF8.GetBytes($name); [Array]::Copy($n, 0, $h, 0, $n.Length)
    $d = [Text.Encoding]::UTF8.GetBytes($text)
    function Put($s, $at) { $b = [Text.Encoding]::ASCII.GetBytes($s); [Array]::Copy($b, 0, $h, $at, $b.Length) }
    Put "0000644" 100; Put "0000000" 108; Put "0000000" 116
    Put ([Convert]::ToString($d.Length, 8).PadLeft(11, "0")) 124; Put "00000000000" 136
    Put "        " 148; $h[156] = 48; Put "ustar" 257; Put "00" 263
    $sum = 0; $h | ForEach-Object { $sum += $_ }
    Put ([Convert]::ToString($sum, 8).PadLeft(6, "0")) 148; $h[154] = 0; $h[155] = 32
    $body = New-Object byte[] ([Math]::Ceiling($d.Length / 512) * 512); [Array]::Copy($d, 0, $body, 0, $d.Length)
    return $h + $body
}
$bytes = (TarEntry "dnu/ok.txt" "ok") + (TarEntry "dnu/..\..\..\$escape" "unik") + (TarEntry "dnu/..\..\$escape" "unik") `
    + (TarEntry "dnu/sub\..\..\..\..\$escape" "unik") + (TarEntry "dnu/C:\Users\$env:USERNAME\AppData\Local\$escape" "unik") + (New-Object byte[] 1024)
[IO.File]::WriteAllBytes($evil, [byte[]]$bytes)
$listed = & $Engine --archive-list "$evil/dnu"
Check (($listed -join "`n") -match "ok\.txt") "výpis archívu so zlými názvami"
# Predpoklad kontroly úniku: rozbalenie naozaj prebehlo (inak by „nič neuniklo“ platilo aj po páde).
$global:LASTEXITCODE = 99
$out = & $Engine --archive-extract "$evil/dnu"
$code = $LASTEXITCODE
$extracted = $out | Select-Object -First 1
Check (($code -eq 0) -and $extracted -and (Test-Path -LiteralPath (Join-Path $extracted "ok.txt"))) "rozbalenie archívu so zlými názvami prebehlo (kód $code)"
$leaked = $outside | Where-Object { Test-Path -LiteralPath $_ }
Check (-not $leaked) "názvy so spätnou lomkou neunikli z cieľa pri rozbalení ($extracted) $leaked"
$leaked | ForEach-Object { Remove-Item -LiteralPath $_ -Force }

Remove-Item -Recurse -Force $work
if ($failed -eq 0) { Write-Output "Všetko prešlo." } else { Write-Output "Zlyhalo: $failed"; exit 1 }
