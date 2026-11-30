import AppKit
import Foundation

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String, url: URL)
    case installing
    case failed(String)
}

/// Updates the app from the latest GitHub release: download, swap the app bundle, relaunch.
final class Updater: ObservableObject {
    /// The GitHub repository whose releases carry `TapDeck.zip`.
    static let repository = "Tim12iun/tapdeck"
    static let assetName = "TapDeck.zip"

    @Published var state: UpdateState = .idle

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// Only an app bundle in a folder we may write to can replace itself.
    var canInstall: Bool {
        let bundle = Bundle.main.bundleURL
        return bundle.pathExtension == "app"
            && FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
    }

    /// `silent`: used at launch, shows nothing unless an update exists.
    func check(silent: Bool) {
        if state == .checking || state == .installing { return }
        guard let url = URL(string: "https://api.github.com/repos/\(Updater.repository)/releases/latest") else { return }
        if !silent { state = .checking }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TapDeck", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            var result: UpdateState = silent ? .idle : .failed("Keine Verbindung zu GitHub")
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String {
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let assets = json["assets"] as? [[String: Any]] ?? []
                let asset = assets.first { ($0["name"] as? String) == Updater.assetName }
                if let self = self, Updater.isNewer(version, than: self.currentVersion),
                   let link = asset?["browser_download_url"] as? String, let download = URL(string: link) {
                    result = .available(version: version, url: download)
                } else {
                    result = silent ? .idle : .upToDate
                }
            }
            DispatchQueue.main.async {
                self?.state = result
            }
        }.resume()
    }

    func install() {
        guard case .available(_, let url) = state else { return }
        guard canInstall else {
            state = .failed("Die App liegt an einem Ort, der sich nicht überschreiben lässt")
            return
        }
        state = .installing

        URLSession.shared.downloadTask(with: url) { [weak self] file, _, _ in
            let ok = file.map { Updater.swapBundle(downloaded: $0) } ?? false
            DispatchQueue.main.async {
                if ok {
                    NSApp.terminate(nil)
                } else {
                    self?.state = .failed("Update konnte nicht installiert werden")
                }
            }
        }.resume()
    }

    /// Unpacks the download and starts a helper that waits for this app to quit, swaps the bundle and reopens it.
    private static func swapBundle(downloaded: URL) -> Bool {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("TapDeckUpdate-\(UUID().uuidString)", isDirectory: true)
        let zip = work.appendingPathComponent(assetName)
        let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
        do {
            try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
            try fm.moveItem(at: downloaded, to: zip)

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zip.path, unpacked.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else { return false }

            let newApp = unpacked.appendingPathComponent("TapDeck.app", isDirectory: true)
            guard fm.fileExists(atPath: newApp.appendingPathComponent("Contents/MacOS/TapDeck").path) else { return false }

            // The old bundle is moved aside first and only removed once the new one is in place.
            let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            mv "$3" "$3.old" && mv "$2" "$3" && rm -rf "$3.old"
            xattr -dr com.apple.quarantine "$3" 2>/dev/null
            open "$3"
            """
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = ["-c", script, "sh",
                                String(ProcessInfo.processInfo.processIdentifier),
                                newApp.path,
                                Bundle.main.bundleURL.path]
            try helper.run()
            return true
        } catch {
            return false
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
