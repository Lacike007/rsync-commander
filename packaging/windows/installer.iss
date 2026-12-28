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
; „Spúšťať po prihlásení“ zapína appka (Nastavenia → Zálohy); odinštalovanie hodnotu odstráni, inštalácia ju nevytvára.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Rsync Commander"; Flags: uninsdeletevalue dontcreatekey

[UninstallDelete]
; Výber funkcií z inštalátora (číta ho appka pri prvom spustení; pozri „Čo chcete používať?“ nižšie).
Type: files; Name: "{app}\installer-features.txt"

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

; Stránka „Čo chcete používať?“: skupiny funkcií rovnaké ako v okne Funkcie a doplnky (linux/features.json). Inštalátor nič ďalšie
; neinštaluje: výber zapíše do installer-features.txt a appka pri prvom spustení skryje nevybrané skupiny z ponúk a otvorí Funkcie.
en.FeaturesCaption=What do you want to use?
sk.FeaturesCaption=Čo chcete používať?
cs.FeaturesCaption=Co chcete používat?
fr.FeaturesCaption=Que voulez-vous utiliser ?
es.FeaturesCaption=¿Qué quiere usar?
pl.FeaturesCaption=Z czego chcesz korzystać?
en.FeaturesSub=Choose the features you are interested in.
sk.FeaturesSub=Vyberte funkcie, ktoré vás zaujímajú.
cs.FeaturesSub=Vyberte funkce, které vás zajímají.
fr.FeaturesSub=Choisissez les fonctions qui vous intéressent.
es.FeaturesSub=Elija las funciones que le interesan.
pl.FeaturesSub=Wybierz funkcje, które Cię interesują.
en.FeaturesDesc=Setup installs nothing else. The app hides the unchecked features from its menus and, at the first start, shows how to add the programs the chosen ones need. You can turn them on any time in Help → Features and add-ons.
sk.FeaturesDesc=Inštalátor nič ďalšie neinštaluje. Appka skryje nevybrané funkcie z ponúk a pri prvom spustení ukáže, ako doplniť programy, ktoré vybrané funkcie potrebujú. Kedykoľvek ich zapnete v Pomocník → Funkcie a doplnky.
cs.FeaturesDesc=Instalátor nic dalšího neinstaluje. Aplikace skryje nevybrané funkce z nabídek a při prvním spuštění ukáže, jak doplnit programy, které vybrané funkce potřebují. Kdykoli je zapnete v Nápověda → Funkce a doplňky.
fr.FeaturesDesc=L’installation n’ajoute rien d’autre. L’application masque dans ses menus les fonctions non cochées et, au premier démarrage, montre comment ajouter les programmes dont les fonctions choisies ont besoin. Vous pouvez les réactiver à tout moment dans Aide → Fonctions et modules.
es.FeaturesDesc=La instalación no añade nada más. La aplicación oculta en sus menús las funciones sin marcar y, en el primer inicio, muestra cómo añadir los programas que necesitan las elegidas. Puede activarlas en cualquier momento en Ayuda → Funciones y complementos.
pl.FeaturesDesc=Instalator niczego więcej nie instaluje. Aplikacja ukryje niezaznaczone funkcje w menu, a przy pierwszym uruchomieniu pokaże, jak dodać programy potrzebne wybranym. Możesz je włączyć w każdej chwili w Pomoc → Funkcje i dodatki.
; BEGIN GENERATED (linux/features.json, skupiny pre Windows; kontroluje linux/features_selftest.py)
sk.FeatGroupTranscribe=Prepis reči na text
en.FeatGroupTranscribe=Speech to text
fr.FeatGroupTranscribe=Transcription de la parole en texte
es.FeatGroupTranscribe=Transcripción de voz a texto
cs.FeatGroupTranscribe=Přepis řeči na text
pl.FeatGroupTranscribe=Zamiana mowy na tekst
sk.FeatGroupTranslate=Preklad súborov
en.FeatGroupTranslate=File translation
fr.FeatGroupTranslate=Traduction de fichiers
es.FeatGroupTranslate=Traducción de archivos
cs.FeatGroupTranslate=Překlad souborů
pl.FeatGroupTranslate=Tłumaczenie plików
sk.FeatGroupCloud=Cloudové úložiská
en.FeatGroupCloud=Cloud storage
fr.FeatGroupCloud=Stockage cloud
es.FeatGroupCloud=Almacenamiento en la nube
cs.FeatGroupCloud=Cloudová úložiště
pl.FeatGroupCloud=Magazyny w chmurze
sk.FeatGroupPdf=Nástroje PDF
en.FeatGroupPdf=PDF tools
fr.FeatGroupPdf=Outils PDF
es.FeatGroupPdf=Herramientas PDF
cs.FeatGroupPdf=Nástroje PDF
pl.FeatGroupPdf=Narzędzia PDF
sk.FeatGroupVideo=Videá a titulky
en.FeatGroupVideo=Videos and subtitles
fr.FeatGroupVideo=Vidéos et sous-titres
es.FeatGroupVideo=Vídeos y subtítulos
cs.FeatGroupVideo=Videa a titulky
pl.FeatGroupVideo=Pliki wideo i napisy
sk.FeatGroupOffice=Dokumenty do PDF
en.FeatGroupOffice=Documents to PDF
fr.FeatGroupOffice=Documents en PDF
es.FeatGroupOffice=Documentos a PDF
cs.FeatGroupOffice=Dokumenty do PDF
pl.FeatGroupOffice=Dokumenty do PDF
sk.FeatGroupArchives=Archívy
en.FeatGroupArchives=Archives
fr.FeatGroupArchives=Archives
es.FeatGroupArchives=Archivos comprimidos
cs.FeatGroupArchives=Archivy
pl.FeatGroupArchives=Archiwa
sk.FeatGroupTv=Posielanie do TV
en.FeatGroupTv=Sending to a TV
fr.FeatGroupTv=Envoi vers une TV
es.FeatGroupTv=Envío a la TV
cs.FeatGroupTv=Posílání do TV
pl.FeatGroupTv=Wysyłanie na telewizor
sk.FeatGroupOcr=Rozpoznanie textu
en.FeatGroupOcr=Text recognition
fr.FeatGroupOcr=Reconnaissance de texte
es.FeatGroupOcr=Reconocimiento de texto
cs.FeatGroupOcr=Rozpoznání textu
pl.FeatGroupOcr=Rozpoznawanie tekstu
sk.FeatGroupPhotos=Fotky HEIC
en.FeatGroupPhotos=HEIC photos
fr.FeatGroupPhotos=Photos HEIC
es.FeatGroupPhotos=Fotos HEIC
cs.FeatGroupPhotos=Fotky HEIC
pl.FeatGroupPhotos=Zdjęcia HEIC
sk.FeatGroupAi=Asistent AI
en.FeatGroupAi=AI assistant
fr.FeatGroupAi=Assistant IA
es.FeatGroupAi=Asistente de IA
cs.FeatGroupAi=Asistent AI
pl.FeatGroupAi=Asystent AI
; END GENERATED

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

{ BEGIN GENERATED (linux/features.json) }
const
  FeatureCount = 11;

function FeatureId(I: Integer): String;
begin
  case I of
    0: Result := 'transcribe';
    1: Result := 'translate';
    2: Result := 'cloud';
    3: Result := 'pdf';
    4: Result := 'video';
    5: Result := 'office';
    6: Result := 'archives';
    7: Result := 'tv';
    8: Result := 'ocr';
    9: Result := 'photos';
    10: Result := 'ai';
  else
    Result := '';
  end;
end;

procedure AddFeatureChoices(Page: TInputOptionWizardPage);
begin
  Page.Add(CustomMessage('FeatGroupTranscribe'));
  Page.Add(CustomMessage('FeatGroupTranslate'));
  Page.Add(CustomMessage('FeatGroupCloud'));
  Page.Add(CustomMessage('FeatGroupPdf'));
  Page.Add(CustomMessage('FeatGroupVideo'));
  Page.Add(CustomMessage('FeatGroupOffice'));
  Page.Add(CustomMessage('FeatGroupArchives'));
  Page.Add(CustomMessage('FeatGroupTv'));
  Page.Add(CustomMessage('FeatGroupOcr'));
  Page.Add(CustomMessage('FeatGroupPhotos'));
  Page.Add(CustomMessage('FeatGroupAi'));
end;
{ END GENERATED }

var
  FeaturesPage: TInputOptionWizardPage;
  WasUpgrade: Boolean;

{ Stránka s výberom funkcií (po výbere úloh). Predvolene je všetko vybraté: kto len klikne na Ďalej, nič nestratí ani neskryje. }
procedure InitializeWizard;
var
  I: Integer;
begin
  FeaturesPage := CreateInputOptionPage(wpSelectTasks, CustomMessage('FeaturesCaption'), CustomMessage('FeaturesSub'),
    CustomMessage('FeaturesDesc'), False, False);
  AddFeatureChoices(FeaturesPage);
  for I := 0 to FeatureCount - 1 do
    FeaturesPage.Values[I] := True;
end;

{ Pri aktualizácii sa stránka nezobrazí a nastavenia existujúceho používateľa sa nemenia. }
function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = FeaturesPage.ID) and IsUpgrade;
end;

{ Výber ide do súboru v priečinku appky (riadok groups=a,b,c), len pri prvej inštalácii cez sprievodcu; tichá inštalácia
  (/SILENT, /VERYSILENT: jednoklikovú aktualizáciu aj winget) nič nezapíše. }
procedure CurStepChanged(CurStep: TSetupStep);
var
  I: Integer;
  Line: String;
begin
  if CurStep = ssInstall then
    WasUpgrade := IsUpgrade;
  if (CurStep = ssPostInstall) and (not WizardSilent) and (not WasUpgrade) then
  begin
    Line := 'groups=';
    for I := 0 to FeatureCount - 1 do
      if FeaturesPage.Values[I] then
      begin
        if Copy(Line, Length(Line), 1) <> '=' then
          Line := Line + ',';
        Line := Line + FeatureId(I);
      end;
    SaveStringToFile(ExpandConstant('{app}\installer-features.txt'), Line + #13#10, False);
  end;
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
