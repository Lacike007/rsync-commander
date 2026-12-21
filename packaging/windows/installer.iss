; Inštalátor Rsync Commandera pre Windows (Inno Setup 6). Spúšťa ho scripts\windows\package.ps1:
;   ISCC /DAppVersion=2.7 packaging\windows\installer.iss
; Inštaluje sa pre prihláseného používateľa bez práv správcu (dá sa prepnúť na „pre všetkých“).
#define AppName "Rsync Commander"
#ifndef AppVersion
  #define AppVersion "0.0"
#endif
; Architektúra balíka: /DArch=x64 (predvolene; beží aj na ARM64 Windowse emulovane) alebo /DArch=arm64 (natívny;
; na x64 Windowse sa nenainštaluje). Spúšťa ju scripts\windows\package.ps1 podľa Pythonu, ktorým sa balí.
#ifndef Arch
  #define Arch "x64"
#endif

[Setup]
AppId={{6B2F3D0A-4C1E-4E57-9A53-0D1C6E8B7A42}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Rsync Commander
AppPublisherURL=https://github.com/Lacike007/rsync-commander
DefaultDirName={autopf}\Rsync Commander
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\..\dist
OutputBaseFilename=rsync-commander-{#AppVersion}-windows-{#Arch}-setup
SetupIconFile=build\rsync-commander.ico
UninstallDisplayIcon={app}\Rsync Commander.exe
UninstallDisplayName={#AppName}
LicenseFile=..\..\LICENSE
Compression=lzma2
SolidCompression=yes
#if Arch == "arm64"
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
#else
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#endif
WizardStyle=modern
; Bežiaci Rsync Commander zavrie [Code] (CloseRunningApp) – Restart Manager ho zavrieť nevie, lebo appka
; ostáva v paneli úloh. Znova ho spustí len /RELAUNCH (aktualizácia z appky).
CloseApplications=no
RestartApplications=no
; rscc (Rsync Commander v termináli) sa dá spúšťať z PowerShellu: priečinok appky ide do PATH používateľa
; (pri inštalácii pre všetkých do systémovej PATH). Odinštalovanie ho z PATH zase vyberie.
ChangesEnvironment=yes

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "sk"; MessagesFile: "compiler:Languages\Slovak.isl"
Name: "cs"; MessagesFile: "compiler:Languages\Czech.isl"
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "pl"; MessagesFile: "compiler:Languages\Polish.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Aktualizácia: staré programové súbory preč, aby po nej neostali knižnice, ktoré nová verzia už nemá
; (napr. kodek HEVC z verzií do 2.7.4) ani staršie verzie rsyncu, ssh a ich knižníc. Nastavenia a logy
; používateľa sú inde (%LOCALAPPDATA%\Rsync Commander), tých sa to netýka.
; Len pri aktualizácii (v priečinku už je Rsync Commander): pri prvej inštalácii do existujúceho priečinka
; (napr. D:\Tools) by sa inak zmazali cudzie podpriečinky s rovnakým názvom.
Type: filesandordirs; Name: "{app}\_internal"; Check: IsUpgrade
Type: filesandordirs; Name: "{app}\engine"; Check: IsUpgrade
Type: filesandordirs; Name: "{app}\licenses"; Check: IsUpgrade

[Files]
Source: "..\..\build\windows\app\Rsync Commander\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
; Dlhé meno príkazu rscc (rovnaké ako balík pre Linux).
Source: "rsync-commander-cli.cmd"; DestDir: "{app}"; Flags: ignoreversion

[Registry]
Root: HKCU; Subkey: "Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{code:PathWithApp|{olddata}}"; Check: NeedsAddPath(False)
Root: HKLM; Subkey: "SYSTEM\CurrentControlSet\Control\Session Manager\Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{code:PathWithApp|{olddata}}"; Check: NeedsAddPath(True)

[Icons]
Name: "{autoprograms}\Rsync Commander"; Filename: "{app}\Rsync Commander.exe"
Name: "{autodesktop}\Rsync Commander"; Filename: "{app}\Rsync Commander.exe"; Tasks: desktopicon

[Run]
; runasoriginaluser: appka sa po inštalácii spustí pod používateľom, nie pod správcom (inak by si dáta uložila inde).
Filename: "{app}\Rsync Commander.exe"; Description: "{cm:LaunchProgram,Rsync Commander}"; Flags: nowait postinstall skipifsilent runasoriginaluser
; Aktualizácia z appky (tichá inštalácia s /RELAUNCH): po inštalácii ju znova spustiť. Bez /RELAUNCH
; (napr. tichá inštalácia v skúškach) sa nespustí.
Filename: "{app}\Rsync Commander.exe"; Flags: nowait runasoriginaluser; Check: Relaunch
; Fotky HEIC číta Windows len s rozšíreniami z Microsoft Store (appka vlastný kodek HEVC nepribaľuje).
; Ponúknu sa, len keď chýbajú; predvolene nezaškrtnuté.
Filename: "ms-windows-store://pdp/?ProductId=9PMMSR1CGPWG"; Description: "{cm:HeifStore}"; Flags: shellexec postinstall skipifsilent unchecked nowait runasoriginaluser; Check: AppxMissing('Microsoft.HEIFImageExtension')
Filename: "ms-windows-store://pdp/?ProductId=9NMZLZ57R3T7"; Description: "{cm:HevcStore}"; Flags: shellexec postinstall skipifsilent unchecked nowait runasoriginaluser; Check: AppxMissing('Microsoft.HEVCVideoExtension')

[CustomMessages]
en.HeifStore=HEIC photos: get "HEIF Image Extensions" from the Microsoft Store (free)
sk.HeifStore=Fotky HEIC: stiahnuť „HEIF Image Extensions“ z Microsoft Store (zadarmo)
cs.HeifStore=Fotky HEIC: stáhnout „HEIF Image Extensions“ z Microsoft Store (zdarma)
fr.HeifStore=Photos HEIC : obtenir « HEIF Image Extensions » dans le Microsoft Store (gratuit)
es.HeifStore=Fotos HEIC: obtener “HEIF Image Extensions” en Microsoft Store (gratis)
pl.HeifStore=Zdjęcia HEIC: pobierz „HEIF Image Extensions” ze sklepu Microsoft Store (bezpłatnie)
en.HevcStore=HEIC photos: get "HEVC Video Extensions" from the Microsoft Store (may be paid)
sk.HevcStore=Fotky HEIC: stiahnuť „HEVC Video Extensions“ z Microsoft Store (môže byť platené)
cs.HevcStore=Fotky HEIC: stáhnout „HEVC Video Extensions“ z Microsoft Store (může být placené)
fr.HevcStore=Photos HEIC : obtenir « HEVC Video Extensions » dans le Microsoft Store (peut être payant)
es.HevcStore=Fotos HEIC: obtener “HEVC Video Extensions” en Microsoft Store (puede ser de pago)
pl.HevcStore=Zdjęcia HEIC: pobierz „HEVC Video Extensions” ze sklepu Microsoft Store (może być płatne)
en.AppRunning=Rsync Commander is running. Setup will close it – transfers in progress will be interrupted.%n%nContinue?
sk.AppRunning=Rsync Commander je spustený. Inštalácia ho zavrie – prebiehajúce prenosy sa prerušia.%n%nPokračovať?
cs.AppRunning=Rsync Commander je spuštěný. Instalace ho zavře – probíhající přenosy se přeruší.%n%nPokračovat?
fr.AppRunning=Rsync Commander est en cours d’exécution. L’installation va le fermer – les transferts en cours seront interrompus.%n%nContinuer ?
es.AppRunning=Rsync Commander se está ejecutando. La instalación lo cerrará y se interrumpirán las transferencias en curso.%n%n¿Continuar?
pl.AppRunning=Rsync Commander jest uruchomiony. Instalator go zamknie – trwające transfery zostaną przerwane.%n%nKontynuować?
en.AppStillRunning=Rsync Commander is still running. Close it and try again.
sk.AppStillRunning=Rsync Commander stále beží. Zavrite ho a skúste to znova.
cs.AppStillRunning=Rsync Commander stále běží. Zavřete ho a zkuste to znovu.
fr.AppStillRunning=Rsync Commander est toujours en cours d’exécution. Fermez-le et réessayez.
es.AppStillRunning=Rsync Commander sigue en ejecución. Ciérralo y vuelve a intentarlo.
pl.AppStillRunning=Rsync Commander nadal działa. Zamknij go i spróbuj ponownie.

[Code]
const
  AppMutex = 'RsyncCommanderApp';
  SystemEnvironment = 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment';

{ PATH (používateľa alebo systémová podľa spôsobu inštalácie) a jej kľúč v registri. }
function PathRoot: Integer;
begin
  if IsAdminInstallMode then Result := HKEY_LOCAL_MACHINE else Result := HKEY_CURRENT_USER;
end;

function PathKey: String;
begin
  if IsAdminInstallMode then Result := SystemEnvironment else Result := 'Environment';
end;

{ Priečinok appky v PATH ešte nie je (porovnáva sa celá položka, bez ohľadu na veľkosť písmen a lomku na konci). }
{ Pôvodná hodnota PATH + priečinok appky; pri prázdnej hodnote bez úvodného „;“. }
function PathWithApp(Old: String): String;
begin
  if Trim(Old) = '' then
    Result := ExpandConstant('{app}')
  else
    Result := Old + ';' + ExpandConstant('{app}');
end;

function NeedsAddPath(System: Boolean): Boolean;
var
  Path, Dir: String;
begin
  Result := False;
  if System <> IsAdminInstallMode then
    Exit;
  Dir := Uppercase(RemoveBackslashUnlessRoot(ExpandConstant('{app}')));
  if not RegQueryStringValue(PathRoot, PathKey, 'Path', Path) then
  begin
    Result := True;
    Exit;
  end;
  Path := ';' + Uppercase(Path) + ';';
  Result := (Pos(';' + Dir + ';', Path) = 0) and (Pos(';' + Dir + '\;', Path) = 0);
end;

{ Pri odinštalovaní vyberie priečinok appky z PATH (ostatné položky ostanú, ako sú). }
procedure RemoveFromPath;
var
  Path, Dir, Item, Rest, Kept: String;
  P: Integer;
begin
  if not RegQueryStringValue(PathRoot, PathKey, 'Path', Path) then
    Exit;
  Dir := Uppercase(RemoveBackslashUnlessRoot(ExpandConstant('{app}')));
  Rest := Path;
  Kept := '';
  while Rest <> '' do
  begin
    P := Pos(';', Rest);
    if P = 0 then
    begin
      Item := Rest;
      Rest := '';
    end else
    begin
      Item := Copy(Rest, 1, P - 1);
      Rest := Copy(Rest, P + 1, Length(Rest));
    end;
    if (Item <> '') and (Uppercase(RemoveBackslashUnlessRoot(Item)) <> Dir) then
    begin
      if Kept <> '' then Kept := Kept + ';';
      Kept := Kept + Item;
    end;
  end;
  if Kept <> Path then
    RegWriteExpandStringValue(PathRoot, PathKey, 'Path', Kept);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    RemoveFromPath;
end;

{ V cieľovom priečinku už je Rsync Commander (aktualizácia, nie prvá inštalácia). }
function IsUpgrade: Boolean;
begin
  Result := FileExists(ExpandConstant('{app}\Rsync Commander.exe'));
end;

{ Zavrie bežiaci Rsync Commander (aj s jadrom a rsyncom, ktoré spustil). Vráti prázdny text, ak už nebeží. }
function CloseRunningApp(Silent: Boolean): String;
var
  I, Code: Integer;
begin
  Result := '';
  if not CheckForMutexes(AppMutex) then
    Exit;
  if Silent then
  begin
    { Aktualizácia z appky: appka sa zavrie sama, chvíľu na to počkať. }
    for I := 1 to 40 do
    begin
      Sleep(250);
      if not CheckForMutexes(AppMutex) then
        Exit;
    end;
  end
  else if MsgBox(CustomMessage('AppRunning'), mbConfirmation, MB_OKCANCEL) <> IDOK then
  begin
    Result := CustomMessage('AppStillRunning');
    Exit;
  end;
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /T /IM "Rsync Commander.exe"', '', SW_HIDE, ewWaitUntilTerminated, Code);
  for I := 1 to 40 do
  begin
    if not CheckForMutexes(AppMutex) then
      Exit;
    Sleep(250);
  end;
  Result := CustomMessage('AppStillRunning');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := CloseRunningApp(WizardSilent);
end;

function InitializeUninstall(): Boolean;
var
  Reason: String;
begin
  Reason := CloseRunningApp(UninstallSilent);
  Result := Reason = '';
  if not Result and not UninstallSilent then
    MsgBox(Reason, mbError, MB_OK);
end;

{ Chýba prihlásenému používateľovi balík z Microsoft Store (napr. rozšírenie pre HEIC)? }
function AppxMissing(Name: String): Boolean;
var
  Code: Integer;
begin
  Result := False;
  if Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
          '-NoProfile -NonInteractive -Command "if (Get-AppxPackage -Name ''' + Name + '*'') { exit 0 } else { exit 1 }"',
          '', SW_HIDE, ewWaitUntilTerminated, Code) then
    Result := Code = 1;
end;

function Relaunch: Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if CompareText(ParamStr(I), '/RELAUNCH') = 0 then
      Result := True;
end;
