import Foundation

/// Checks GitHub (public repository, no sign-in) for a newer RemoteMirror release, and can download this
/// Mac's package and run its installer in Terminal (`downloadAndInstall`).
public enum UpdateCheck {
    public static let latestURL = URL(string: "https://api.github.com/repos/andreabarsanti-alt/iMacDisplay/releases/latest")!
    public static let releasesPage = URL(string: "https://github.com/andreabarsanti-alt/iMacDisplay/releases/latest")!

    public struct Update: Equatable {
        public let version: String
        public let page: URL
        /// Release files by name (RemoteMirror-MacBook.zip, RemoteMirror-iMac.zip).
        public var assets: [String: URL] = [:]
        public init(version: String, page: URL, assets: [String: URL] = [:]) {
            self.version = version; self.page = page; self.assets = assets
        }
    }

    /// Numeric parts of a version like "v1.2", "1.2.3" or a dev build "v1.1-4-gabc123"
    /// (dev builds count as their release; nil if there is no leading version).
    public static func parts(_ v: String) -> [Int]? {
        let s = v.hasPrefix("v") ? String(v.dropFirst()) : v
        let core = s.split(separator: "-").first.map(String.init) ?? s
        let p = core.split(separator: ".").map { Int($0) }
        guard !p.isEmpty, p.allSatisfy({ $0 != nil }) else { return nil }
        return p.compactMap { $0 }
    }

    /// True if `latest` is a higher version than `current`. Pure, unit-tested.
    public static func isNewer(_ latest: String, than current: String) -> Bool {
        guard let l = parts(latest), let c = parts(current) else { return false }
        for i in 0..<max(l.count, c.count) {
            let a = i < l.count ? l[i] : 0, b = i < c.count ? c[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    public static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// The outcome of a check, with the reason when it couldn't be done.
    public enum Outcome: Equatable {
        case update(Update)
        case upToDate(latest: String)
        case unavailable(String)

        public var update: Update? { if case let .update(u) = self { return u }; return nil }
        /// One line for a menu.
        public var label: String {
            switch self {
            case let .update(u): return "Update available: \(u.version)"
            case let .upToDate(l): return "Up to date (latest release \(l))"
            case let .unavailable(r): return "Can't check for updates: \(r)"
            }
        }
    }

    /// Calls back on the main thread with an update, or nil (none, offline, or a dev build).
    public static func check(current: String = currentVersion, completion: @escaping (Update?) -> Void) {
        checkOutcome(current: current) { completion($0.update) }
    }

    /// Calls back on the main thread with the outcome; logs it (with the reason) as `update_check`.
    public static func checkOutcome(current: String = currentVersion, completion: @escaping (Outcome) -> Void) {
        let finish: (Outcome) -> Void = { o in
            DispatchQueue.main.async {
                let detail: String
                switch o {
                case let .update(u): detail = "\"update\":\"\(u.version)\""
                case let .upToDate(l): detail = "\"update\":\"none\",\"latest\":\"\(l)\""
                case let .unavailable(r): detail = "\"update\":\"unknown\",\"reason\":\"\(r)\""
                }
                print("{\"event\":\"update_check\",\"current\":\"\(current)\",\(detail)}")
                completion(o)
            }
        }
        var req = URLRequest(url: latestURL, timeoutInterval: 10)
        req.setValue("RemoteMirror-update-check", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error { finish(.unavailable("GitHub not reachable (\(error.localizedDescription))")); return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                finish(.unavailable(code == 403 ? "GitHub's limit for checks was reached; try again in an hour" : "GitHub answered HTTP \(code)"))
                return
            }
            guard isNewer(tag, than: current) else { finish(.upToDate(latest: tag)); return }
            let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPage
            var assets: [String: URL] = [:]
            for a in json["assets"] as? [[String: Any]] ?? [] {
                if let n = a["name"] as? String, let u = (a["browser_download_url"] as? String).flatMap(URL.init(string:)) { assets[n] = u }
            }
            finish(.update(Update(version: tag, page: page, assets: assets)))
        }.resume()
    }

    public struct InstallError: Error, CustomStringConvertible {
        public let description: String
    }

    /// Downloads `asset` (this Mac's package) of `update` into ~/Downloads/RemoteMirror-<version>, unzips it and
    /// runs its installer in a Terminal window (`./install.sh --skip-network`: keeps the network settings,
    /// pairing key and permissions; it quits this app and opens the new one). `done` runs on the main
    /// thread: nil once Terminal was opened, or the error.
    public static func downloadAndInstall(_ update: Update, asset: String, done: @escaping (InstallError?) -> Void) {
        let fail: (String) -> Void = { m in
            print("{\"event\":\"update_install\",\"version\":\"\(update.version)\",\"error\":\"\(m)\"}")
            DispatchQueue.main.async { done(InstallError(description: m)) }
        }
        // a notice passed on by the MacBook carries no file list: releases name their files the same way
        let url = update.assets[asset]
            ?? URL(string: "https://github.com/andreabarsanti-alt/iMacDisplay/releases/download/\(update.version)/\(asset)")!
        print("{\"event\":\"update_download\",\"version\":\"\(update.version)\",\"asset\":\"\(asset)\"}")
        URLSession.shared.downloadTask(with: url) { tmp, response, error in
            let fm = FileManager.default
            guard let tmp, error == nil, (response as? HTTPURLResponse)?.statusCode == 200 else {
                fail("download failed (\(error?.localizedDescription ?? "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)"))"); return
            }
            let dest = fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/RemoteMirror-\(update.version)")
            try? fm.removeItem(at: dest)
            do { try fm.createDirectory(at: dest, withIntermediateDirectories: true) } catch { fail("can't create \(dest.path)"); return }
            let zip = dest.appendingPathComponent(asset)
            do { try fm.moveItem(at: tmp, to: zip) } catch { fail("can't save the download"); return }
            guard run("/usr/bin/ditto", ["-x", "-k", zip.path, dest.path]) == 0 else { fail("can't unzip \(asset)"); return }
            try? fm.removeItem(at: zip)
            let folder = dest.appendingPathComponent((asset as NSString).deletingPathExtension)
            guard fm.fileExists(atPath: folder.appendingPathComponent("install.sh").path) else { fail("no install.sh in \(asset)"); return }
            let script = folder.appendingPathComponent("Install RemoteMirror.command")
            let body = "#!/bin/bash\n# RemoteMirror \(update.version): update in place (network settings, pairing key and permissions are kept)\ncd \"$(dirname \"$0\")\" && ./install.sh --skip-network\necho\necho \"You can close this window.\"\n"
            do {
                try body.write(to: script, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            } catch { fail("can't write the install script"); return }
            guard run("/usr/bin/open", ["-a", "Terminal", script.path]) == 0 else { fail("can't open Terminal"); return }
            print("{\"event\":\"update_install\",\"version\":\"\(update.version)\",\"folder\":\"\(folder.path)\"}")
            DispatchQueue.main.async { done(nil) }
        }.resume()
    }

    private static func run(_ exe: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
