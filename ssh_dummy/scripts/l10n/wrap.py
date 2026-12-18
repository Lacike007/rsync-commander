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
DENY = {"Rsync Commander", "/Library/Mobile Documents/com~apple~CloudDocs", "/Library/CloudStorage", "GNU tar", "Proton Drive", "Google Drive", "pCloud Drive", "Synology Drive", "iCloud Drive", "{ [ -e %@ ] || [ -L %@ ]; } && exit 17; mv -- %@ %@", "if [ -e %@ ] || [ -L %@ ]; then exit 17; fi; ", "mv -- %@ %@ || exit 1;", "RS Commander", "Rsync Commander %@", "\n\nrsync %@ – %@\n", "NSWindow Frame RsyncCommander", "NSWindow Frame RSCommander", "%@×%@", "rsync %@ – %@", "init(coder:) has not been implemented",
        "openrsync (%@)", "Transfer starting:", "rsync error:", "rsync warning:", "Permission denied",
        "Rsync Commander – %@\nrsync %@ (%@)\n", "použitie: --headless <mode> <cieľ> <zdroj>...\n",
        "Jazyk / Language", "Slovenčina", "RsyncCommanderFavoritesChanged", "RsyncCommanderVolumeEjecting", "Jazyk / Language:", "SSH / SFTP",
        "rsc-%C", "ControlPath=~/.ssh/rsc-%C", "yyyy/MM/dd HH:mm:ss", "rsync %@", "mkdir -p -- %@", "rm -rf -- ",
        "[ -e %@ ] && exit 17; mv -- %@ %@", "Rsync Commander: %@", "#!/bin/sh\nexec %@ --askpass \"$1\"\n",
        "protocol %@", "rsync %@", "%@/%@.app", "Editor (F4):", "Sublime Text", "Visual Studio Code", "%@'s password:", "@%@'s password:", "enter passphrase for key", "imported=%@ updated=%@ skipped=%@ passwords=%@ warnings=%@", "%@, %@", "; do stat -c '%s %Y' -- \"$f\" 2>/dev/null || stat -f '%z %m' -- \"$f\" 2>/dev/null || echo -; done", "cd -- %@ && %@", "for f in ", " -iname %@ 2>/dev/null | head -n %@", " -not -path '*/.*'", "#!/bin/zsh\nrm -f -- \"$0\"\nclear\nexec ", "cd -- %@ && %@", "exec \"$SHELL\" -l", "find %@ -mindepth 1", "mv -- %@ %@", "du -sk -- ", "brew install rsync", "brew install sevenzip", "MMM d yyyy", "MMM d HH:mm yyyy", "yyyy-MM-dd HH:mm:ss", " link to ", " -type f -exec grep -IliF -e %@ -- {} +", " 2>/dev/null | head -n %@", "▶UP--DIR◀", "▶SUB-DIR◀", "brew install --cask libreoffice",
        "Claude Code", "Gemini CLI", "Codex CLI", "https://…/?q={prompt}", "command -v %@", "%@; else printf '%s\\n' %@; fi; exec \"$SHELL\" -l", "#!/bin/zsh\nrm -f -- \"$0\"\nclear\nexec \"$SHELL\" -l -c %@\n", "shasum -a 256", "shasum -a 1", "yyyy:MM:dd HH:mm:ss", "shasum -a 512", "md5 -r", "cd -- %@ || exit 1; if command -v %@ >/dev/null 2>&1; then ", "%@ -- %@; else %@ -- %@; fi", "cd -- %@ && head -c 1048576 -- %@", "%@  %@\n",
        "host key verification failed", "remote host identification has changed", "timed out", "connection refused", "no route to host", "network is unreachable", "could not resolve hostname", "name or service not known", "nodename nor servname", "permission denied (", "publickey", "keyboard-interactive", "gssapi", "hostbased", "permission denied, please", "too many authentication failures", "connection closed", "connection reset", "broken pipe"}
DENY |= {'.', "cd -- %@ || exit 1; nl=$(printf '\\n_'); nl=${nl%_}; for f in * .[!.]* ..?*; do ", 'case $f in *"$nl"*) continue;; esac; { [ -e "$f" ] || [ -L "$f" ]; } || continue; ', 't=F; [ -d "$f" ] && [ ! -L "$f" ] && t=D; s=$(du -sk -x -- "$f" 2>/dev/null | cut -f1); ', 'printf \'%s\\t%s\\t%s\\n\' "${s:-0}" "$t" "$f"; done', 'sh -c ', 'cd -- %@ || exit 1; du -sk -x -- * .[!.]* ..?* 2>/dev/null; echo %@; ', 'find . -mindepth 1 -maxdepth 1 -type d 2>/dev/null', '%.1f %%', 'You help users of Rsync Commander, a file manager that copies files with rsync and ssh, understand an error. ', 'Explain briefly and in plain words what went wrong and what the user can do about it. Answer in %@. ', 'Never ask for passwords or private keys.', 'You are an assistant inside Rsync Commander, a file manager. The user selected files; each attached file is ', "preceded by a line with its name. Do what the user asks with them. Answer in the language of the user's request; ", 'if there is no request text, answer in %@. Use plain text or simple Markdown, no preamble.', 'Describe these files briefly.', 'Claude (Anthropic)', 'Gemini (Google)', 'HTTP %@: %@', 'You are a connection test.', 'Reply with the single word OK.', 'You name files by their content for a file manager.', 'Bearer %@'}
DENY |= {'find %@ -depth%@ -type d -empty -delete 2>/dev/null', 'if [ -e %@ ] || [ -L %@ ]; then [ -e %@ ] || [ -L %@ ] || mv -- %@ %@; fi;', 'undo() { %@ }; ', 'cd -- %@ && find . -mindepth 1', ' -mindepth 1', 'if [ -e %@ ] || [ -L %@ ]; then undo; exit 17; fi; ', '--working-directory=%@', 'mv -- %@ %@ || { undo; exit 1; };', 'cmp: EOF on '}
DENY |= {'exec du -sk -x -- "$@" 2>/dev/null', "cd -- %@ || exit 1; nl=$(printf '\\n_'); nl=${nl%_}; set --; for f in * .[!.]* ..?*; do ", 't=F; [ -d "$f" ] && [ ! -L "$f" ] && t=D; printf \'T\\t%s\\t%s\\n\' "$t" "$f"; set -- "$@" "./$f"; done; ', '[ $# -gt 0 ] || exit 0; if [ $# -gt 4000 ]; then printf \'%s\\0\' "$@" | xargs -0 du -sk -x -- 2>/dev/null; exit 0; fi; '}
DENY |= {"Prolific PL2303", "WCH CH340", "Silicon Labs CP210x", "Cisco USB Console", "USB Product Name",
         "#!/bin/zsh\nrm -f -- \"$0\"\nclear\nprintf '%s\\n' %@\nsleep 2\nexec "}
SKIP_FILES = {"Localization.swift", "Translations.swift", "RsyncCommand.swift", "AskpassBroker.swift", "main.swift", "Icons.swift", "Remote.swift", "SSHCopy.swift"}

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
keys.setdefault("Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.", "SSHCopy.swift")
keys.setdefault("Cez SSH sa dá naraz kopírovať len z jedného servera.", "SSHCopy.swift")
keys.setdefault("Priečinok a súbor s rovnakým názvom: %@", "SSHCopy.swift")
keys.setdefault("Na serveri nie je nainštalovaný rsync. Priečinky sa dajú prehliadať aj bez neho, ale na kopírovanie ho treba nainštalovať aj na server (napr. sudo apt install rsync).", "Remote.swift")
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
out += '    ]\n'
# Ďalšie jazyky zo scripts/l10n/<jazyk>.json (kľúč = slovenský text s %@); chýbajúci text sa zobrazí po anglicky.
others = {}
for language in ("fr", "es", "cs", "pl"):
    path = os.path.join('scripts', 'l10n', f'{language}.json')
    table = json.load(open(path, encoding='utf-8')) if os.path.exists(path) else {}
    others[language] = table
    entries = ''.join(f'        "{esc(k)}": "{esc(v)}",\n' for k, v in table.items() if k in keys)
    out += f'    static let {language}: [String: String] = ' + (f'[\n{entries}    ]\n' if entries else '[:]\n')
out += """
    static func table(_ language: String) -> [String: String] {
        switch language {
        case "fr": return fr
        case "es": return es
        case "cs": return cs
        case "pl": return pl
        default: return en
        }
    }
}
"""
open('Sources/RsyncCommander/Translations.swift', 'w').write(out)
print(len(keys), 'texts,', len(missing), 'missing English')
for k in missing:
    print('  MISSING:', json.dumps(k, ensure_ascii=False))
sys.exit(1 if missing else 0)
