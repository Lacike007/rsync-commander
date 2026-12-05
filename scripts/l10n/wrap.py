"""Lokalizácia: obalí nové slovenské texty v zdrojákoch do L("…") a vygeneruje Translations.swift.

Použitie:  python3 scripts/l10n/wrap.py
  1. Napíš v Swifte text po slovensky ako obyčajný reťazec.
  2. Spusti skript – obalí ho do L() a vypíše texty, ktorým chýba angličtina.
  3. Doplň ich do scripts/l10n/en.py (kľúč = slovenský text, interpolácie ako %@) a spusti znova.
ALLOW = jednoslovné texty bez diakritiky, ktoré sa majú prekladať; DENY = reťazce, ktoré nie sú text pre ľudí.
"""
import os, sys, re, glob, json
HERE = os.path.dirname(os.path.realpath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
os.chdir(ROOT)
sys.path.insert(0, HERE)
from lits import scan, key_of

ALLOW = {"Prebieha %@", "prenos", "%@ prenosov", "Disky", "Prenos", "Overovanie", "Upratovanie",
         "Domov", "Plocha", "Dokumenty", "Limit", "Nastavenia", "Prenosy", "Okno", "Typ:", "Názov:", "Servery", "Hotovo"}
DENY = {"Rsync Commander", "%@×%@", "rsync %@ – %@", "init(coder:) has not been implemented",
        "openrsync (%@)", "Transfer starting:", "rsync error:", "rsync warning:", "Permission denied",
        "Rsync Commander – %@\nrsync %@ (%@)\n", "použitie: --headless <mode> <cieľ> <zdroj>...\n",
        "Jazyk / Language", "Slovenčina", "RsyncCommanderFavoritesChanged", "RsyncCommanderVolumeEjecting", "Jazyk / Language:", "SSH / SFTP",
        "rsc-%C", "ControlPath=~/.ssh/rsc-%C", "yyyy/MM/dd HH:mm:ss", "rsync %@", "mkdir -p -- %@", "rm -rf -- ",
        "[ -e %@ ] && exit 17; mv -- %@ %@", "Rsync Commander: %@", "#!/bin/sh\nexec %@ --askpass \"$1\"\n",
        "protocol %@", "rsync %@", "%@/%@.app", "Editor (F4):", "Sublime Text", "Visual Studio Code", "%@'s password:", "@%@'s password:", "enter passphrase for key", "imported=%@ updated=%@ skipped=%@ passwords=%@ warnings=%@", "%@, %@", "; do stat -c '%s %Y' -- \"$f\" 2>/dev/null || stat -f '%z %m' -- \"$f\" 2>/dev/null || echo -; done", "cd -- %@ && %@", "for f in ", " -iname %@ 2>/dev/null | head -n %@", " -not -path '*/.*'", "#!/bin/zsh\nrm -f -- \"$0\"\nclear\nexec ", "cd -- %@ && %@", "exec \"$SHELL\" -l", "find %@ -mindepth 1", "mv -- %@ %@", "du -sk -- ", "▶UP--DIR◀", "▶SUB-DIR◀"}
SKIP_FILES = {"Localization.swift", "Translations.swift", "RsyncCommand.swift", "AskpassBroker.swift", "main.swift", "Icons.swift", "Remote.swift"}

def eligible(lit):
    if lit.startswith('"""'): return False
    k = key_of(lit)
    if k in DENY: return False
    if k in ALLOW: return True
    plain = k.replace('%@', '')
    if not re.search(r'[A-Za-zÀ-ž]', plain): return False
    return bool(' ' in plain.strip() or re.search(r'[^\x00-\x7f]', plain))

keys = {}
for f in sorted(glob.glob('Sources/RsyncCommander/*.swift')):
    name = f.split('/')[-1]
    if name in SKIP_FILES: continue
    src = open(f).read()
    while True:
        done = True
        for (a, b, d) in sorted(scan(src)):
            if src[max(0, a-2):a] == 'L(': continue
            if eligible(src[a:b]):
                src = src[:a] + 'L(' + src[a:b] + ')' + src[b:]
                done = False
                break
        if done: break
    open(f, 'w').write(src)
    for (a, b, d) in scan(src):
        if src[max(0, a-2):a] == 'L(':
            keys.setdefault(key_of(src[a:b]), name)
# Texty obalené ručne v súboroch, ktoré skript preskakuje.
keys.setdefault("použiť uložené heslo pre %@", "AskpassBroker.swift")
keys.setdefault("Neplatná adresa servera", "RsyncCommand.swift")
keys.setdefault("„%@“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať.", "RsyncCommand.swift")
keys.setdefault("Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…", "RsyncCommand.swift")

from en import EN
missing = [k for k in keys if k not in EN]
def esc(x):
    return x.replace(chr(92), chr(92) * 2).replace('"', chr(92) + '"').replace(chr(10), chr(92) + 'n')
out = ('// Anglické preklady. Kľúčom je slovenský zdrojový text, kde každá interpolácia je nahradená %@.\n'
       '// V preklade sa dá poradie argumentov zmeniť zápisom %1$@, %2$@.\n'
       '// Súbor generuje scripts/l10n/wrap.py z scripts/l10n/en.py – needitovať ručne.\n'
       'enum Translations {\n    static let en: [String: String] = [\n')
for k, v in EN.items():
    if k in keys:
        out += f'        "{esc(k)}":\n            "{esc(v)}",\n'
out += '    ]\n}\n'
open('Sources/RsyncCommander/Translations.swift', 'w').write(out)
print(len(keys), 'texts,', len(missing), 'missing English')
for k in missing:
    print('  MISSING:', json.dumps(k, ensure_ascii=False))
sys.exit(1 if missing else 0)
