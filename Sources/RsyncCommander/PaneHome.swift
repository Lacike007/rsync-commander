import Foundation

/// Východzie priečinky panelov a kam sa panel presunie, keď priečinok (alebo celý disk) zmizne.
/// Rozhodovanie je čistá funkcia, aby sa dalo skúšať bez diskov.
enum PaneHome {
    static func key(_ side: String) -> String { side + "StartPath" }

    /// Nastavený východzí priečinok panela („left“ / „right“), alebo nil = naposledy otvorený.
    static func startFolder(_ side: String) -> String? {
        guard let value = UserDefaults.standard.string(forKey: key(side)), !value.isEmpty else { return nil }
        return value
    }

    static func setStartFolder(_ side: String, _ path: String?) {
        if let path, !path.isEmpty { UserDefaults.standard.set(path, forKey: key(side)) }
        else { UserDefaults.standard.removeObject(forKey: key(side)) }
    }

    /// Dostupnosť cesty pri štarte a pri rozhodovaní o presune: `network` = leží na sieťovom disku (nikdy sa na hlavnom
    /// vlákne nepýtame disku, môže visieť), `absent` = neexistuje (aj disk /Volumes/NIECO, ktorý nie je pripojený).
    enum Availability { case present, absent, network }

    /// Odkaz priamo pod /Volumes (napr. „Macintosh HD“ -> /) sa nahradí skutočným umiestnením; iná cesta ostáva.
    /// `linkTarget` vráti skutočnú cestu odkazu, alebo nil, ak to nie je odkaz.
    static func realLocation(_ path: String, linkTarget: (String) -> String? = { PaneHome.volumeLinkTarget($0) }) -> String {
        guard path.hasPrefix("/Volumes/") else { return path }
        let rest = path.dropFirst("/Volumes/".count)
        let name = rest.prefix(while: { $0 != "/" })
        guard !name.isEmpty, let real = linkTarget("/Volumes/" + name) else { return path }
        let tail = String(rest.dropFirst(name.count))   // prázdny, alebo začína „/“
        if real == "/" { return tail.isEmpty ? "/" : tail }
        return real + tail
    }

    /// Skutočné umiestnenie odkazu pod /Volumes (nil = nie je odkaz). Číta sa len samotný odkaz, nikdy cieľ:
    /// ak vedie na sieťový disk, ktorého server nereaguje, hlavné vlákno nevisí.
    static func volumeLinkTarget(_ volume: String) -> String? {
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: volume)) != nil else { return nil }
        let mounts = NetworkVolumes.mounts()
        let real = resolveWithoutTouchingNetwork(volume, hops: 4,
                       networkRoot: { NetworkVolumes.networkRoot(of: $0, mounts: mounts, followLinks: false) },
                       readLink: { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) })
        return real == volume ? nil : real
    }

    /// Textové zjednotenie „.“ a „..“ bez prístupu na disk (absolútna cesta).
    static func standardizeText(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { _ = parts.popLast(); continue }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    /// Rozbalí odkazy v ceste po zložkách: číta sa len odkaz (`readLink`), nikdy cieľ. Pri prvej zložke, ktorá leží na
    /// sieťovom disku (`networkRoot` – tabuľka pripojení, bez prístupu na disk), sa končí a zvyšok sa pripojí ako text.
    /// Najviac `hops` odkazov (slučka sa tým skončí). Relatívny cieľ sa berie od priečinka odkazu.
    static func resolveWithoutTouchingNetwork(_ path: String, hops: Int, networkRoot: (String) -> String?,
                                              readLink: (String) -> String?) -> String {
        guard path.hasPrefix("/") else { return path }
        var pending = path.split(separator: "/").map(String.init)
        var current = ""
        var left = hops
        while !pending.isEmpty {
            let name = pending.removeFirst()
            if name == "." { continue }
            if name == ".." { current = (current as NSString).deletingLastPathComponent; if current == "/" { current = "" }; continue }
            let next = current + "/" + name
            if networkRoot(next) != nil { return standardizeText(([next] + pending).joined(separator: "/")) }
            if left > 0, let target = readLink(next) {
                left -= 1
                if target.hasPrefix("/") { current = "" } // relatívny cieľ ostáva od `current`
                pending = target.split(separator: "/").map(String.init) + pending
                continue
            }
            current = next
        }
        return current.isEmpty ? "/" : current
    }

    /// Zistí dostupnosť cesty bez čakania na sieť: sieťový disk sa nekontroluje (nil z `networkRoot` = nie je sieťový).
    static func availability(_ path: String, networkRoot: (String) -> String?, isMountPoint: (String) -> Bool,
                             isDirectory: (String) -> Bool,
                             linkTarget: (String) -> String? = { PaneHome.volumeLinkTarget($0) },
                             resolve: (String) -> String = { $0 }) -> Availability {
        // Cloudové úložisko sa pri štarte neobnovuje (nič sa nepripája samo): nikdy nie je „prítomné“.
        if CloudAddress.isCloud(path) { return .absent }
        let real = resolve(realLocation(path, linkTarget: linkTarget))
        if networkRoot(real) != nil { return .network }
        if real.hasPrefix("/Volumes/") {
            let name = real.dropFirst("/Volumes/".count).prefix(while: { $0 != "/" })
            if name.isEmpty || !isMountPoint("/Volumes/" + name) { return .absent }
        }
        return isDirectory(real) ? .present : .absent
    }

    /// Skutočná kontrola na tomto počítači (tabuľka pripojených diskov sa číta len raz).
    static func systemAvailability() -> (String) -> Availability {
        let mounts = NetworkVolumes.mounts()
        let points = Set(mounts.map { $0.point })
        return { path in
            availability(path, networkRoot: { NetworkVolumes.networkRoot(of: $0, mounts: mounts, followLinks: false) },
                         isMountPoint: { points.contains($0) }, isDirectory: { RsyncCommand.isDirectory($0) },
                         // odkaz v ceste (napr. ~/share -> /Volumes/server) sa rozbalí bez prístupu na sieť
                         resolve: { path in
                             resolveWithoutTouchingNetwork(path, hops: 8,
                                 networkRoot: { NetworkVolumes.networkRoot(of: $0, mounts: mounts, followLinks: false) },
                                 readLink: { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) })
                         })
        }
    }

    /// Nastavený východzí priečinok, ak existuje (inak nil – napr. USB kľúč nie je zasunutý alebo je na sieťovom disku).
    static func existingStart(_ side: String, availability: ((String) -> Availability)? = nil) -> String? {
        guard let start = startFolder(side) else { return nil }
        let expanded = (start as NSString).expandingTildeInPath
        return (availability ?? systemAvailability())(expanded) == .present ? expanded : nil
    }

    /// Nastavený východzí priečinok na sieťovom disku (pri štarte sa otvorí až po kontrole na pozadí).
    static func networkStart(_ side: String, availability: ((String) -> Availability)? = nil) -> String? {
        guard let start = startFolder(side) else { return nil }
        let expanded = (start as NSString).expandingTildeInPath
        return (availability ?? systemAvailability())(expanded) == .network ? expanded : nil
    }

    /// Kam sa panel otvorí pri štarte: východzí priečinok, ak je nastavený a existuje, inak naposledy otvorený, inak domov.
    static func launchPath(start: String?, last: String?, home: String) -> String {
        start ?? last ?? home
    }

    /// Kam sa má presunúť panel, ktorého priečinok `path` zmizol; nil = ostáva (priečinok existuje).
    /// Chýba len priečinok, ale disk je: najbližší existujúci nadradený. Chýba disk (nadradený by bol len /Volumes,
    /// koreň alebo prázdny prípojný bod): východzí priečinok panela, inak domov.
    static func destination(path: String, isDirectory: (String) -> Bool, isMountPoint: (String) -> Bool,
                            start: String?, home: String,
                            linkTarget: (String) -> String? = { PaneHome.volumeLinkTarget($0) }) -> String? {
        // /Volumes/Macintosh HD je odkaz na /, nie prípojný bod: cesta sa posudzuje podľa skutočného umiestnenia.
        let path = realLocation(path, linkTarget: linkTarget)
        guard path.hasPrefix("/"), !isDirectory(path) else { return nil }
        var parent = (path as NSString).deletingLastPathComponent
        while parent != "/", !parent.isEmpty, !isDirectory(parent) { parent = (parent as NSString).deletingLastPathComponent }
        let fallback = start.flatMap { isDirectory($0) && !($0 == path || $0.hasPrefix(path + "/")) ? $0 : nil } ?? home
        if parent.isEmpty || parent == "/" || parent == "/Volumes" { return fallback }
        // Zvyšok prípojného bodu bez disku (/Volumes/NIECO už nie je disk).
        if (parent as NSString).deletingLastPathComponent == "/Volumes", !isMountPoint(parent) { return fallback }
        return parent
    }

    static func selfTest() -> [String] {
        var failures: [String] = []
        func check(_ name: String, _ got: String?, _ want: String?) {
            if got != want { failures.append("PaneHome \(name): \(got ?? "nil") != \(want ?? "nil")") }
        }
        let dirs: Set<String> = ["/", "/Users", "/Users/me", "/Users/me/a", "/Users/me/a/b", "/Volumes", "/Volumes/KEY",
                                 "/Volumes/KEY/x", "/Volumes/Stale", "/Volumes/Other", "/Volumes/Other/p"]
        let mounts: Set<String> = ["/", "/Volumes/KEY", "/Volumes/Other"]
        let links: [String: String] = ["/Volumes/Macintosh HD": "/", "/Volumes/Alias": "/Volumes/Other"]
        func go(_ path: String, _ present: Set<String>, start: String? = nil) -> String? {
            destination(path: path, isDirectory: { present.contains($0) }, isMountPoint: { mounts.contains($0) },
                        start: start, home: "/Users/me", linkTarget: { links[$0] })
        }
        func avail(_ path: String, _ present: Set<String>, network: Set<String> = []) -> Availability {
            availability(path, networkRoot: { p in network.first { p == $0 || p.hasPrefix($0 + "/") } },
                         isMountPoint: { mounts.contains($0) }, isDirectory: { present.contains($0) },
                         linkTarget: { links[$0] })
        }
        var statted: [String] = []
        check("exists", go("/Volumes/KEY/x", dirs), nil)
        let gone = dirs.subtracting(["/Volumes/KEY", "/Volumes/KEY/x"])
        check("stick gone, deep", go("/Volumes/KEY/x/y/z", gone), "/Users/me")
        check("stick gone, start", go("/Volumes/KEY/x", gone, start: "/Users/me/a"), "/Users/me/a")
        check("stick gone, start missing", go("/Volumes/KEY/x", gone, start: "/Volumes/KEY/s"), "/Users/me")
        check("stick gone, start on the stick", go("/Volumes/KEY/x", gone, start: "/Volumes/KEY/x"), "/Users/me")
        check("stale empty mount dir", go("/Volumes/Stale/q", dirs), "/Users/me")
        check("folder gone, disk there", go("/Volumes/Other/p/q/r", dirs), "/Volumes/Other/p")
        check("folder gone to disk root", go("/Volumes/Other/zz", dirs), "/Volumes/Other")
        check("folder gone, home", go("/Users/me/a/b/c", dirs, start: "/Users/me"), "/Users/me/a/b")
        check("folder in root", go("/gone", dirs, start: "/Users/me/a"), "/Users/me/a")
        // Odkaz /Volumes/Macintosh HD -> /: najbližší existujúci nadradený, nie východzí priečinok.
        check("symlink volume, exists", go("/Volumes/Macintosh HD/Users/me/a", dirs), nil)
        check("symlink volume, folder gone", go("/Volumes/Macintosh HD/Users/me/a/gone", dirs), "/Users/me/a")
        check("symlink volume, deep gone", go("/Volumes/Macintosh HD/Users/me/a/gone/x/y", dirs), "/Users/me/a")
        check("symlink volume, gone in root", go("/Volumes/Macintosh HD/gone", dirs, start: "/Users/me/a"), "/Users/me/a")
        check("symlink to other disk", go("/Volumes/Alias/p/q/r", dirs), "/Volumes/Other/p")
        check("real location", realLocation("/Volumes/Macintosh HD/Users", linkTarget: { links[$0] }), "/Users")
        check("real location, root", realLocation("/Volumes/Macintosh HD", linkTarget: { links[$0] }), "/")
        check("real location, no link", realLocation("/Volumes/KEY/x", linkTarget: { links[$0] }), "/Volumes/KEY/x")
        // Dostupnosť pri štarte: sieťový disk sa nekontroluje, nepripojený /Volumes/NIECO neexistuje bez dotazu na disk.
        let net: Set<String> = ["/Volumes/Share"]
        let allDirs = dirs.union(["/Volumes/Share", "/Volumes/Share/docs"])
        check("avail local", "\(avail("/Users/me/a", allDirs, network: net))", "present")
        check("avail missing", "\(avail("/Users/me/zz", allDirs, network: net))", "absent")
        check("avail network", "\(avail("/Volumes/Share/docs", allDirs, network: net))", "network")
        check("avail network root", "\(avail("/Volumes/Share", allDirs, network: net))", "network")
        check("avail unmounted volume", "\(avail("/Volumes/Stale/q", allDirs, network: net))", "absent")
        check("avail mounted volume", "\(avail("/Volumes/KEY/x", allDirs, network: net))", "present")
        check("avail symlink volume", "\(avail("/Volumes/Macintosh HD/Users/me", allDirs, network: net))", "present")
        _ = availability("/Volumes/Share/docs", networkRoot: { _ in "/Volumes/Share" }, isMountPoint: { _ in true },
                         isDirectory: { statted.append($0); return true }, linkTarget: { _ in nil })
        check("avail network does not stat", "\(statted)", "[]")
        // Rozbalenie odkazov bez dotyku na sieť: číta sa len odkaz, nikdy cieľ.
        let fsLinks: [String: String] = ["/Volumes/Net": "/Volumes/Share/sub", "/Volumes/Rel": "../Users/me", "/Volumes/A": "/Volumes/B",
                                         "/Volumes/B": "/Volumes/A", "/Users/me/share": "/Volumes/Share/docs",
                                         "/Volumes/C1": "/Volumes/C2", "/Volumes/C2": "/Volumes/C3", "/Volumes/C3": "/Volumes/C4",
                                         "/Volumes/C4": "/Volumes/C5", "/Volumes/C5": "/Volumes/Share"]
        var linksRead: [String] = []
        func resolve(_ p: String, hops: Int = 4) -> String {
            resolveWithoutTouchingNetwork(p, hops: hops, networkRoot: { q in net.contains(where: { q == $0 || q.hasPrefix($0 + "/") }) ? "x" : nil },
                                          readLink: { linksRead.append($0); return fsLinks[$0] })
        }
        check("resolve network link", resolve("/Volumes/Net/x"), "/Volumes/Share/sub/x")
        check("resolve network link, no read inside network", "\(linksRead.filter { $0.hasPrefix("/Volumes/Share") })", "[]")
        check("resolve relative link", resolve("/Volumes/Rel/a"), "/Users/me/a")
        check("resolve home link to network", resolve("/Users/me/share/f"), "/Volumes/Share/docs/f")
        check("resolve loop ends", resolve("/Volumes/A/x"), "/Volumes/A/x")
        check("resolve hop bound", resolve("/Volumes/C1"), "/Volumes/C5")
        check("resolve no link", resolve("/Users/me/a"), "/Users/me/a")
        check("standardize", standardizeText("/a/./b/../c//d"), "/a/c/d")
        var touched: [String] = []
        let viaLink = availability("/Users/me/share/f", networkRoot: { p in net.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) ? "/Volumes/Share" : nil },
                                   isMountPoint: { _ in true }, isDirectory: { touched.append($0); return true }, linkTarget: { _ in nil },
                                   resolve: { resolve($0) })
        check("avail home link to network", "\(viaLink) \(touched)", "network []")
        check("relative ignored", go("rel", dirs), nil)
        check("launch start", launchPath(start: "/s", last: "/l", home: "/h"), "/s")
        check("launch last", launchPath(start: nil, last: "/l", home: "/h"), "/l")
        check("launch home", launchPath(start: nil, last: nil, home: "/h"), "/h")
        return failures
    }
}
