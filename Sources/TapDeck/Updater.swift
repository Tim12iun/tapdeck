import AppKit
import Foundation

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    /// A newer version is being fetched in the background.
    case downloading(String)
    /// The new version is downloaded and unpacked; one click installs it.
    case ready(String)
    case installing
    case failed(String)
}

/// Updates the app from the latest GitHub release. It checks on its own, downloads quietly and
/// only offers "Aktualisieren" once everything is in place, so work is never interrupted.
final class Updater: ObservableObject {
    /// The GitHub repository whose releases carry `TapDeck.zip`.
    static let repository = "Tim12iun/tapdeck"
    static let assetName = "TapDeck.zip"
    static let checkInterval: TimeInterval = 6 * 60 * 60

    @Published var state: UpdateState = .idle

    private var preparedApp: URL?
    private var timer: Timer?

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    var currentBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    }

    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    var summary: String {
        switch state {
        case .idle: return "Version \(currentVersion)"
        case .checking: return "Suche nach Updates"
        case .upToDate: return "Version \(currentVersion) ist aktuell"
        case .downloading(let version): return "Version \(version) wird geladen"
        case .ready(let version): return "Version \(version) ist bereit"
        case .installing: return "Update wird installiert"
        case .failed(let reason): return reason
        }
    }

    /// Only an app bundle in a folder we may write to can replace itself.
    var canInstall: Bool {
        let bundle = Bundle.main.bundleURL
        return bundle.pathExtension == "app"
            && FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
    }

    /// Checks now and then every few hours while the app runs.
    func startChecking() {
        guard timer == nil else { return }
        check(silent: true)
        let t = Timer(timeInterval: Updater.checkInterval, repeats: true) { [weak self] _ in
            self?.check(silent: true)
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// `silent`: shows nothing unless an update turns up.
    func check(silent: Bool) {
        switch state {
        case .checking, .downloading, .ready, .installing: return
        default: break
        }
        guard let url = URL(string: "https://api.github.com/repos/\(Updater.repository)/releases/latest") else { return }
        if !silent { state = .checking }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TapDeck", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        let current = currentVersion

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            var result: UpdateState = silent ? .idle : .failed("Keine Verbindung zu GitHub. Später erneut versuchen.")
            var download: URL?
            var newVersion = ""
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String {
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let assets = json["assets"] as? [[String: Any]] ?? []
                let asset = assets.first { ($0["name"] as? String) == Updater.assetName }
                if Updater.isNewer(version, than: current),
                   let link = asset?["browser_download_url"] as? String, let assetURL = URL(string: link) {
                    download = assetURL
                    newVersion = version
                } else {
                    result = silent ? .idle : .upToDate
                }
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let download = download {
                    if self.canInstall {
                        self.state = .downloading(newVersion)
                        self.fetch(download, version: newVersion, silent: silent)
                    } else {
                        self.state = silent ? .idle : .failed("Die App liegt an einem Ort, der sich nicht überschreiben lässt. In „Programme“ verschieben.")
                    }
                } else {
                    self.state = result
                }
            }
        }.resume()
    }

    private func fetch(_ url: URL, version: String, silent: Bool) {
        URLSession.shared.downloadTask(with: url) { [weak self] file, _, _ in
            let unpacked = file.flatMap { Updater.unpack(downloaded: $0) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let app = unpacked {
                    self.preparedApp = app
                    self.state = .ready(version)
                } else {
                    self.state = silent ? .idle : .failed("Update konnte nicht geladen werden. Später erneut versuchen.")
                }
            }
        }.resume()
    }

    /// Swaps the app bundle for the prepared one and relaunches.
    func install() {
        guard case .ready = state, let newApp = preparedApp, canInstall else { return }
        state = .installing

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
        do {
            try helper.run()
            NSApp.terminate(nil)
        } catch {
            state = .failed("Update konnte nicht installiert werden. Version von Hand laden.")
        }
    }

    /// Unpacks the downloaded archive and returns the app inside it.
    private static func unpack(downloaded: URL) -> URL? {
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
            guard ditto.terminationStatus == 0 else { return nil }

            let newApp = unpacked.appendingPathComponent("TapDeck.app", isDirectory: true)
            guard fm.fileExists(atPath: newApp.appendingPathComponent("Contents/MacOS/TapDeck").path) else { return nil }
            return newApp
        } catch {
            return nil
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
