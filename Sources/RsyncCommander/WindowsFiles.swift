#if os(Windows)
import Foundation
import WinSDK

/// Výpis lokálneho priečinka na Windowse priamo cez rozhranie systému.
///
/// `FileManager.contentsOfDirectory(at:includingPropertiesForKeys:)` zlyhá na celom priečinku, keď
/// sa nedá prečítať jediná položka – a v domovskom priečinku také sú vždy (staré odkazy „Application
/// Data“, „My Documents“…, do ktorých bežný účet nesmie). Tu sa položka bez prístupu len vypíše bez údajov.
enum WindowsFiles {
    /// „FAT“ a „FAT32“ (nie exFAT): súbor na nich má najviac 4 GB.
    static func isFAT32(_ path: String) -> Bool {
        var root = [WCHAR](repeating: 0, count: 1024)
        var name = [WCHAR](repeating: 0, count: 64)
        let found = path.replacingOccurrences(of: "/", with: "\\").withCString(encodedAs: UTF16.self) {
            GetVolumePathNameW($0, &root, DWORD(root.count))
        }
        guard found, GetVolumeInformationW(root, nil, 0, nil, nil, nil, &name, DWORD(name.count)) else { return false }
        return String(decoding: name.prefix { $0 != 0 }, as: UTF16.self).uppercased().hasPrefix("FAT")
    }

    static func replace(_ source: String, with target: String) -> Bool {
        longPath(source).withCString(encodedAs: UTF16.self) { from in
            longPath(target).withCString(encodedAs: UTF16.self) { MoveFileExW(from, $0, DWORD(MOVEFILE_REPLACE_EXISTING)) }
        }
    }

    /// Zmaže prázdny priečinok (s obsahom zlyhá). rmdir() z C berie cestu v kódovej stránke ANSI, takže
    /// priečinky s diakritikou, emoji či písmom CJK by po presune v zdroji ostali.
    static func removeEmptyDirectory(_ path: String) -> Bool {
        longPath(path).withCString(encodedAs: UTF16.self) { RemoveDirectoryW($0) }
    }

    /// Cesta pre funkcie Windowsu aj nad 260 znakov: \\?\C:\… a \\?\UNC\server\… (bez nich by sa priečinok s dlhým
    /// menom po presune nezmazal). Relatívne cesty a už označené ostanú.
    static func longPath(_ path: String) -> String {
        let native = Platform.slashed(path).replacingOccurrences(of: "/", with: "\\")
        if native.hasPrefix("\\\\?\\") { return native }
        if native.hasPrefix("\\\\") { return "\\\\?\\UNC\\" + native.dropFirst(2) }
        let chars = Array(native)
        if chars.count >= 3, chars[0].isLetter, chars[1] == ":", chars[2] == "\\" { return "\\\\?\\" + native }
        return native
    }

    /// Odkaz alebo spojenie (junction, symlink – príznak REPARSE_POINT 0x400). Čo sa zistiť nedá, sa berie ako odkaz,
    /// aby sa cez to nič nemazalo. Rovnaké GetFileAttributesExW ako vo výpise nižšie.
    static func isReparsePoint(_ path: String) -> Bool {
        var data = WIN32_FILE_ATTRIBUTE_DATA()
        let known = longPath(path)
            .withCString(encodedAs: UTF16.self) { GetFileAttributesExW($0, GetFileExInfoStandard, &data) }
        return !known || data.dwFileAttributes & 0x400 != 0
    }

    static func list(_ folder: String, hidden: Bool) throws -> [FileEntry] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder)
        var base = Platform.slashed(folder)
        while base.hasSuffix("/") { base.removeLast() }
        var entries: [FileEntry] = []
        for name in names {
            let path = base + "/" + name
            var data = WIN32_FILE_ATTRIBUTE_DATA()
            let known = path.withCString(encodedAs: UTF16.self) { GetFileAttributesExW($0, GetFileExInfoStandard, &data) }
            let attributes = known ? data.dwFileAttributes : 0
            // Skryté sú položky s príznakom „skryté“ a (ako na ostatných systémoch) názvy s bodkou na začiatku.
            if !hidden, attributes & 0x2 != 0 || name.hasPrefix(".") { continue }
            let isDirectory = attributes & 0x10 != 0
            var size: Int64?
            var modified: Date?
            if known {
                if !isDirectory { size = Int64(data.nFileSizeHigh) << 32 | Int64(data.nFileSizeLow) }
                // FILETIME: stovky nanosekúnd od 1. 1. 1601.
                let ticks = UInt64(data.ftLastWriteTime.dwHighDateTime) << 32 | UInt64(data.ftLastWriteTime.dwLowDateTime)
                modified = Date(timeIntervalSince1970: Double(ticks) / 10_000_000 - 11_644_473_600)
            }
            entries.append(FileEntry(url: URL(fileURLWithPath: path), path: path, name: name, isDirectory: isDirectory,
                                     size: size, modified: modified))
        }
        return entries
    }
}
#endif
