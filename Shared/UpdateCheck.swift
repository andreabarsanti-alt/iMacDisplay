import Foundation

/// Checks GitHub for a newer RemoteMirror release. The repository is private: the check signs in with the
/// Mac's GitHub credentials (the keychain entry git uses), and only when the developer tools' git is
/// installed (the /usr/bin/git stub would otherwise ask to install them). Without it there is no automatic
/// check: "Releases on GitHub…" opens the page in the browser. Nothing is downloaded or installed.
public enum UpdateCheck {
    public static let latestURL = URL(string: "https://api.github.com/repos/andreabarsanti-alt/iMacDisplay/releases/latest")!
    public static let releasesPage = URL(string: "https://github.com/andreabarsanti-alt/iMacDisplay/releases/latest")!

    public struct Update: Equatable {
        public let version: String
        public let page: URL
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

    /// The GitHub token from `git credential fill`, or nil (no developer tools, or not signed in).
    static func githubToken() -> String? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/git")
                || fm.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git") else { return nil }
        let p = Process(), inPipe = Pipe(), outPipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["credential", "fill"]
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"; env["GIT_ASKPASS"] = "/usr/bin/false"; env["SSH_ASKPASS"] = "/usr/bin/false"
        p.environment = env
        p.standardInput = inPipe; p.standardOutput = outPipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        inPipe.fileHandleForWriting.write("protocol=https\nhost=github.com\n\n".data(using: .utf8)!)
        try? inPipe.fileHandleForWriting.close()
        let out = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return out.split(separator: "\n").first { $0.hasPrefix("password=") }.map { String($0.dropFirst(9)) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    public static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// Calls back on the main thread with an update, or nil (none, offline, or a dev build).
    public static func check(current: String = currentVersion, completion: @escaping (Update?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            guard let token = githubToken() else {
                DispatchQueue.main.async {
                    print("{\"event\":\"update_check\",\"current\":\"\(current)\",\"update\":\"not signed in\"}")
                    completion(nil)
                }
                return
            }
            request(current: current, token: token, completion: completion)
        }
    }

    static func request(current: String, token: String, completion: @escaping (Update?) -> Void) {
        var req = URLRequest(url: latestURL, timeoutInterval: 10)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("RemoteMirror-update-check", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var result: Update?
            if let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String, isNewer(tag, than: current) {
                let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPage
                result = Update(version: tag, page: page)
            }
            DispatchQueue.main.async {
                print("{\"event\":\"update_check\",\"current\":\"\(current)\",\"update\":\"\(result?.version ?? "none")\"}")
                completion(result)
            }
        }.resume()
    }
}
