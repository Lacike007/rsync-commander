#!/usr/bin/env python3
"""Stiahne ikony obľúbených (Microsoft Fluent Emoji, štýl 3D, licencia MIT) do Resources/Emoji.

Súbor sa volá podľa kódov znaku (bez U+FE0F), napr. ⭐️ -> 2b50.png; rovnaký kľúč si počíta
FavoriteMark.bundledImage. Po zmene zoznamu ICONS spustite skript znova a zoznam preneste
do FavoriteMark.icons v Models.swift.
"""
import pathlib, subprocess, sys, urllib.parse, urllib.request

BASE = "https://raw.githubusercontent.com/microsoft/fluentui-emoji/main/"
SIZE = 64  # px; kreslí sa najviac 22 bodov, na Retine 44 px
ICONS = [
    ("⭐️", "Star"), ("❤️", "Red heart"), ("🏠", "House"), ("🏢", "Office building"), ("💼", "Briefcase"),
    ("📁", "File folder"), ("📂", "Open file folder"), ("🗂", "Card index dividers"), ("🗄", "File cabinet"), ("📦", "Package"),
    ("📄", "Page facing up"), ("📚", "Books"), ("🧾", "Receipt"), ("📊", "Bar chart"), ("📅", "Calendar"),
    ("✉️", "Envelope"), ("📌", "Pushpin"), ("🔖", "Bookmark"), ("🏷", "Label"), ("🗑", "Wastebasket"),
    ("📷", "Camera"), ("🖼", "Framed picture"), ("🎬", "Clapper board"), ("🎵", "Musical note"), ("🎨", "Artist palette"),
    ("🎮", "Video game"), ("🎓", "Graduation cap"), ("🎁", "Wrapped gift"), ("🛒", "Shopping cart"), ("💰", "Money bag"),
    ("🖥", "Desktop computer"), ("💻", "Laptop"), ("📱", "Mobile phone"), ("🖨", "Printer"), ("💾", "Floppy disk"),
    ("💿", "Optical disk"), ("🌐", "Globe with meridians"), ("☁️", "Cloud"), ("🔒", "Locked"), ("🔑", "Key"),
    ("🛠", "Hammer and wrench"), ("🧰", "Toolbox"), ("⚙️", "Gear"), ("🧪", "Test tube"), ("🚀", "Rocket"),
    ("⚡️", "High voltage"), ("🔥", "Fire"), ("✈️", "Airplane"), ("🌳", "Deciduous tree"), ("☕️", "Hot beverage"),
]

def key(emoji):
    return "-".join(f"{ord(c):x}" for c in emoji if ord(c) != 0xFE0F)

def main():
    out = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "Emoji"
    out.mkdir(parents=True, exist_ok=True)
    failed = []
    for emoji, name in ICONS:
        url = BASE + urllib.parse.quote(f"assets/{name}/3D/{name.lower().replace(' ', '_')}_3d.png")
        target = out / f"{key(emoji)}.png"
        try:
            target.write_bytes(urllib.request.urlopen(url, timeout=30).read())
        except Exception as error:
            failed.append(f"{emoji} {name}: {error}")
            continue
        subprocess.run(["sips", "-Z", str(SIZE), str(target)], check=True, capture_output=True)
    (out / "LICENSE").write_bytes(urllib.request.urlopen(BASE + "LICENSE", timeout=30).read())
    print(f"{len(ICONS) - len(failed)} ikon v {out}")
    print("Swift: [" + ", ".join(f'"{e}"' for e, _ in ICONS) + "]")
    if failed:
        sys.exit("Nestiahnuté:\n" + "\n".join(failed))

if __name__ == "__main__":
    main()
