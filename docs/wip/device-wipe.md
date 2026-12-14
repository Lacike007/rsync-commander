# Vymazať celý USB kľúč alebo kartu (návrh, 2026-12-14)

Používateľ (2026-12-13): prepísať CELÝ USB kľúč / pamäťovú kartu (všetky sektory vrátane voľného miesta a starých
zmazaných súborov) a potom ho znova naformátovať. Len USB kľúče a karty – nie interné disky.

## Kde
- Mac: Nástroje → „Vymazať celý USB kľúč alebo kartu…“
- Qt (Linux/Windows): Nástroje → to isté
- rscc: `rscc wipe-device [ZARIADENIE] [--fs exfat|fat32] [--name MENO] [--yes]` – bez argumentu vypíše zariadenia
- rscc ui: F9 → Nástroje → to isté
- MCP: NIE (nikdy).

## Ktoré zariadenia sa ponúknu (všetko musí platiť)
- celé fyzické zariadenie (nie oddiel, nie obraz disku, nie virtuálne – výnimka len v testoch: RSC_WIPE_TEST_IMAGES=1)
- pripojené cez USB alebo čítačku kariet (SD/MMC), vymeniteľné/vysúvateľné
- nie je na ňom systém, domovský priečinok ani odkladací priestor, nie je to disk, z ktorého beží appka
- veľkosť ≤ 2 TB; od 128 GB výrazné upozornenie („toto vyzerá skôr ako disk než kľúč“); točivé disky (Linux ROTA=1 od 128 GB, Windows MediaType HDD) sa neponúkajú
- Mac: `diskutil list -plist external physical` + `diskutil info -plist diskN`: WholeDisk, !Internal (výnimka: BusProtocol
  „Secure Digital“ – vstavaná čítačka je Internal), BusProtocol ∈ {USB, Secure Digital}, Removable/Ejectable,
  VirtualOrPhysical = Physical
- Linux: `lsblk -J -b -o NAME,PATH,TYPE,RM,HOTPLUG,TRAN,SIZE,MODEL,VENDOR,SERIAL,MOUNTPOINTS,LABEL,FSTYPE,UUID,PTUUID,
  PARTUUID,ROTA,MAJ:MIN` – TYPE=disk, len TRAN=usb (a /sys/block/<názov> vedie cez „/usb“) alebo mmcblk* s typom SD
  v /sys; žiadne všeobecné „RM a HOTPLUG“. Odmietne sa: systémové prípojné body (/, /boot, /home, [SWAP]…), živé médium
  (/run/live/medium, /cdrom, /run/archiso/bootmnt, /lib/live/mount, /run/initramfs, /rofs), zariadenie z /proc/cmdline
  (root=, live-media=… cez cestu, UUID=, LABEL=), swap z /proc/swaps, zariadenie pod loop zariadením (losetup,
  /sys/block/loop*/loop/backing_file); prípojné body sa dopĺňajú z /proc/self/mountinfo (major:minor).
- Windows: `Get-Disk` – BusType ∈ {USB, SD, MMC}, IsBoot/IsSystem/IsReadOnly výslovne False a výpis oddielov sa podaril
  (inak neznámy stav = odmietnuť), MediaType nie HDD

## Postup
1. Zoznam zariadení: výrobca, model, veľkosť, oddiely s menami a zaplnením.
2. Výber zariadenia → potvrdenie: veľký varovný text, čo všetko zmizne (mená oddielov), voľba systému súborov
   (exFAT predvolene; FAT32 pre ≤ 32 GB a staré zariadenia), meno nového oddielu, a potvrdenie súčtom
   (ako pri „Prepísať a zmazať“). Predvolené tlačidlo = Zrušiť.
3. Tesne pred začatím znova overiť, že je to TO ISTÉ zariadenie (sériové číslo + veľkosť + model + podpis disku
   a oddiely: PTUUID/UUID/názvy; Windows aj GUID/Signature/UniqueId, zoznam oddielov a písmená aplikácie priamo
   v povýšenom skripte) – používateľ mohol kľúč medzitým vymeniť. Linux: ešte raz pred vytvorením oddielu (základná
   identita bez oddielov). Windows: po `clean all` sa overí RAW a 0 oddielov, inak sa nehlási „hotovo“.
4. Odpojiť oddiely, prepísať celé zariadenie nulami (jeden prechod), vytvoriť tabuľku oddielov (MBR) a jeden
   oddiel s vybraným systémom súborov, pripojiť.
   - Mac: `diskutil unmountDisk`, `diskutil secureErase 0 diskN` (priebeh z výstupu), `diskutil eraseDisk ExFAT|MS-DOS
     MENO MBR diskN`. Ak diskutil odmietne (vlastníctvo), ponúknuť spustenie s heslom správcu.
   - Linux: UDisks2 cez `gdbus` (polkit sa postará o povolenie, bez sudo): Block.Format("dos", {erase: "zero"}),
     potom PartitionTable.CreatePartitionAndFormat(…, "exfat"|"vfat", {label}). Priebeh z objektu Job (Progress).
     Bez UDisks2: odmietnuť s vysvetlením.
   - Windows: s právami správcu (UAC): diskpart `select disk N` + `clean all` (zapíše nuly na celý disk), potom
     `Initialize-Disk`/`New-Partition -UseMaximumSize -AssignDriveLetter | Format-Volume -FileSystem exFAT|FAT32`.
     Priebeh: diskpart ho nehlási – odhad podľa veľkosti a uplynulého času.
5. Zrušenie: ponúkne sa; kľúč potom ostane nepoužiteľný, kým sa znova nenaformátuje (povie sa to vopred).
6. Na konci: „Hotovo. Kľúč je prázdny a naformátovaný ako exFAT „MENO“.“

## Poctivé upozornenie (v dialógu)
Kľúče a karty majú vlastný radič, ktorý časť pamäte skrýva (rezerva, opotrebované bunky). Prepísanie celého
zariadenia spoľahlivo zabráni obnove bežnými nástrojmi (PhotoRec, Recuva…), ale nie laboratórnemu čítaniu čipov.
Pre citlivé dáta: šifrovaný kľúč, alebo kľúč fyzicky zničiť.

## Testy
- výber zariadení z pevných výpisov (plist/lsblk/Get-Disk JSON) – interný disk, systémový disk, NVMe, obraz,
  oddiel, veľký disk, SD v čítačke → správne prijaté/odmietnuté
- Mac: skutočné vymazanie RAM disku (`hdiutil attach -nomount ram://…`) s RSC_WIPE_TEST_IMAGES=1
- Linux: obraz cez `udisksctl loop-setup` (ak polkit dovolí), inak len výber zariadení
- Windows VM: VHD (New-VHD/Mount-DiskImage) – ak sa dá; inak len výber zariadení
- skutočný USB kľúč: ručne s používateľom
