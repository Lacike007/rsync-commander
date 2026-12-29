// Mazanie celého stromu na cudzom disku (staré snímky). Len macOS.
#if canImport(AppKit)
import Foundation

/// Zmaže priečinok aj s obsahom len cez popisovače (openat s O_NOFOLLOW, unlinkat): priečinok, ktorý niekto počas
/// mazania vymení za odkaz (zdieľaný cieľ), nikam nezavedie. Na iný súborový systém sa neprejde. Každá chyba
/// znamená „niečo ostalo“ (false).
enum SafeTree {
    /// Koľko priečinkov nad sebou je naraz otvorených; hlbšie sa najprv presunú ku koreňu stromu.
    static var maxOpen = 48
    /// Pre testy: medzi zistením, že položka je priečinok, a jeho otvorením.
    static var beforeOpen: ((String) -> Void)?

    /// Mená v otvorenom priečinku; nil = nedá sa prečítať celý.
    static func names(in directory: Int32) -> [String]? {
        // Vlastný popisovač: čítanie neposunie pozíciu v pôvodnom.
        let own = openat(directory, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard own >= 0, let stream = fdopendir(own) else { if own >= 0 { close(own) }; return nil }
        defer { closedir(stream) }
        var found: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else { return errno == 0 ? found : nil }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name != "." && name != ".." { found.append(name) }
        }
    }

    /// Meno, ako ho vypísal priečinok, a jeho zložený a rozložený zápis. macOS na exFAT vypíše meno s diakritikou
    /// inak, než pod akým ho dovolí zmazať či otvoriť.
    private static func forms(_ name: String) -> [String] {
        var result = [name]
        for form in [name.precomposedStringWithCanonicalMapping, name.decomposedStringWithCanonicalMapping]
        where !result.contains(where: { $0.utf8.elementsEqual(form.utf8) }) { result.append(form) }
        return result
    }

    private static func unlinkEntry(_ directory: Int32, _ name: String, _ flags: Int32) -> Bool {
        for form in forms(name) {
            if unlinkat(directory, form, flags) == 0 { return true }
            if errno != ENOENT { return false }
        }
        var info = stat()
        if fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) != 0 { return errno == ENOENT }   // už tam nie je
        // Premenovanie funguje aj tam, kde zmazanie pod týmto menom nie.
        let plain = ".rsc-zmazat-" + UUID().uuidString
        for form in forms(name) where renameat(directory, form, directory, plain) == 0 {
            if unlinkat(directory, plain, flags) == 0 { return true }
            _ = renameat(directory, plain, directory, form)
            return false
        }
        return false
    }

    private static func openFolder(_ directory: Int32, _ name: String) -> Int32 {
        for form in forms(name) {
            let fd = openat(directory, form, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd >= 0 || errno != ENOENT { return fd }
        }
        return -1
    }

    /// Položka `name` v otvorenom priečinku `parent`, aj s obsahom. Odkaz sa zmaže sám.
    static func remove(_ parent: Int32, _ name: String) -> Bool {
        var info = stat(), top = stat()
        if fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) != 0 { return errno == ENOENT }
        guard fstat(parent, &top) == 0, info.st_dev == top.st_dev else { return false }
        guard (info.st_mode & S_IFMT) == S_IFDIR else { return unlinkEntry(parent, name, 0) }
        beforeOpen?(name)
        let root = openFolder(parent, name)
        guard root >= 0 else { return false }
        defer { close(root) }
        var own = stat()
        guard fstat(root, &own) == 0, own.st_dev == top.st_dev else { return false }
        var deferred: [String] = []

        func empty(_ folder: Int32, depth: Int) -> Bool {
            guard let entries = names(in: folder) else { return false }
            var ok = true
            for entry in entries {
                var item = stat()
                if fstatat(folder, entry, &item, AT_SYMLINK_NOFOLLOW) != 0 {
                    if errno != ENOENT { ok = false }
                    continue
                }
                if item.st_dev != own.st_dev { ok = false; continue }
                if (item.st_mode & S_IFMT) != S_IFDIR {
                    if !unlinkEntry(folder, entry, 0) { ok = false }
                    continue
                }
                if depth >= maxOpen {
                    let moved = ".rsc-hlboko-" + UUID().uuidString
                    if forms(entry).contains(where: { renameat(folder, $0, root, moved) == 0 }) { deferred.append(moved) } else { ok = false }
                    continue
                }
                beforeOpen?(entry)
                let child = openFolder(folder, entry)
                guard child >= 0 else { ok = false; continue }
                var opened = stat()
                if fstat(child, &opened) != 0 || opened.st_dev != own.st_dev || !empty(child, depth: depth + 1) { ok = false }
                close(child)
                if !unlinkEntry(folder, entry, AT_REMOVEDIR) { ok = false }
            }
            return ok
        }

        var ok = empty(root, depth: 1)
        while let moved = deferred.popLast() {
            let child = openFolder(root, moved)
            guard child >= 0 else { ok = false; continue }
            if !empty(child, depth: 2) { ok = false }
            close(child)
            if !unlinkEntry(root, moved, AT_REMOVEDIR) { ok = false }
        }
        return unlinkEntry(parent, name, AT_REMOVEDIR) && ok
    }
}
#endif
