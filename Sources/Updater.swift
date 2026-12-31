import AppKit
import Security

/// Gets new versions from the GitHub releases. A version installs only if it carries the signature of the running app.
enum Updater {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// A checked new version, on the same disk as the app it replaces.
    struct Download {
        let folder: URL
        let app: URL
        func discard() { try? FileManager.default.removeItem(at: folder) }
    }

    static let releases = URL(string: "https://github.com/PGHQdev/TinyVoice/releases/latest/download/")!
    static let version = Bundle.main.infoDictionary!["CFBundleShortVersionString"] as! String

    /// Only releases have the TinyVoice certificate. A build from source has another signature, so no release can replace it.
    static let isRelease: Bool = {
        var text: CFString?
        guard let own = try? requirement(), SecRequirementCopyString(own, [], &text) == errSecSuccess else { return false }
        return (text! as String).contains("certificate leaf = H\"")
    }()

    /// The version of the latest release, or nil if it is not newer than this app.
    static func check(_ source: URL = releases) async throws -> String? {
        let (data, response) = try await session.data(from: source.appendingPathComponent("version.txt"))
        try checkStatus(response)
        let latest = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard latest.range(of: #"^\d+(\.\d+)*$"#, options: .regularExpression) != nil else {
            throw Failure("The release has no valid version number.")
        }
        return isNewer(latest, than: version) ? latest : nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    static func download(_ source: URL = releases) async throws -> Download {
        let (file, response) = try await session.download(from: source.appendingPathComponent("TinyVoice.zip"))
        defer { try? FileManager.default.removeItem(at: file) }
        try checkStatus(response)
        let folder = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL, create: true)
        let new = Download(folder: folder, app: folder.appendingPathComponent("new/TinyVoice.app"))
        do {
            try unzip(file, to: folder.appendingPathComponent("new"))
            try verify(new.app)
        } catch {
            new.discard()
            throw error
        }
        return new
    }

    /// Puts the new version in the place of the running app. The old one stays if that fails.
    static func install(_ new: Download) throws {
        let files = FileManager.default, app = Bundle.main.bundleURL, old = new.folder.appendingPathComponent("old.app")
        do { try files.moveItem(at: app, to: old) } catch {
            new.discard()
            throw error
        }
        do { try files.moveItem(at: new.app, to: app) } catch {
            // If this fails too, the old app stays in the folder, so do not discard it.
            try files.moveItem(at: old, to: app)
            new.discard()
            throw error
        }
        new.discard()
    }

    /// Opens the app again after this process ends.
    static func restart() {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; open \"$2\"", "sh",
                            "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath]
        do { try helper.run() } catch { return } // stay open; the next start uses the new version
        NSApp.terminate(nil)
    }

    // No cookies and no cache, so a check carries nothing about earlier ones.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": "TinyVoice", "Accept-Language": "en"]
        return URLSession(configuration: configuration)
    }()

    private static func checkStatus(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw Failure("GitHub answered with error \(http.statusCode).")
        }
    }

    private static func unzip(_ file: URL, to folder: URL) throws {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", file.path, folder.path]
        ditto.standardError = FileHandle.nullDevice
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw Failure("The download is damaged.") }
    }

    private static func verify(_ app: URL) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess,
              SecStaticCodeCheckValidity(code!, flags, try requirement()) == errSecSuccess
        else { throw Failure("The download does not have the TinyVoice signature.") }
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let new = info?["CFBundleShortVersionString"] as? String, isNewer(new, than: version) else {
            throw Failure("The download is not a newer version.")
        }
    }

    /// What macOS itself uses to decide that two builds are the same app, for example to keep permissions.
    private static func requirement() throws -> SecRequirement {
        var own: SecCode?, code: SecStaticCode?, result: SecRequirement?
        guard SecCodeCopySelf([], &own) == errSecSuccess, SecCodeCopyStaticCode(own!, [], &code) == errSecSuccess,
              SecCodeCopyDesignatedRequirement(code!, [], &result) == errSecSuccess, let result
        else { throw Failure("This app has no valid signature.") }
        return result
    }
}
