import Foundation

/// Persists copies of validated public CA certificates inside Application Support
/// so they remain reusable even if the original file in Downloads is deleted.
struct SavedCertStore {
    struct Entry: Codable, Equatable {
        let id: String
        let fileName: String
        let storedName: String
        let project: String
        let savedAt: Date

        var displayTitle: String {
            let dateText = Self.dateFormatter.string(from: savedAt)
            let trimmedProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedProject.isEmpty {
                return "\(fileName) - \(dateText)"
            }
            return "\(fileName) (\(trimmedProject)) - \(dateText)"
        }

        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter
        }()
    }

    let directory: URL
    private let limit: Int

    init(directory: URL? = nil, limit: Int = 20) {
        if let directory {
            self.directory = directory
        } else {
            let appSupport =
                FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first
                ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
            self.directory =
                appSupport
                .appendingPathComponent("Burp2Magisk", isDirectory: true)
                .appendingPathComponent("SavedCerts", isDirectory: true)
        }
        self.limit = limit
    }

    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    func fileURL(for entry: Entry) -> URL {
        directory.appendingPathComponent(entry.storedName)
    }

    func list() -> [Entry] {
        guard let data = try? Data(contentsOf: indexURL),
            let decoded = try? makeDecoder().decode([Entry].self, from: data)
        else { return [] }
        return decoded.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
    }

    @discardableResult
    func save(
        from sourceURL: URL, fileName: String? = nil, project: String, now: Date = Date()
    ) throws -> Entry {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bytes = try Data(contentsOf: sourceURL)
        let displayName = fileName ?? sourceURL.lastPathComponent
        let trimmedProject = project.trimmingCharacters(in: .whitespacesAndNewlines)

        var entries = list()
        // If an entry with the exact same bytes and project already exists, refresh it in place.
        if let existingIndex = entries.firstIndex(where: { entry in
            entry.project == trimmedProject
                && (try? Data(contentsOf: fileURL(for: entry))) == bytes
        }) {
            let existing = entries.remove(at: existingIndex)
            let updated = Entry(
                id: existing.id, fileName: displayName, storedName: existing.storedName,
                project: trimmedProject, savedAt: now)
            entries.insert(updated, at: 0)
            try persist(entries)
            return updated
        }

        let id = UUID().uuidString
        let ext = sourceURL.pathExtension.isEmpty ? "der" : sourceURL.pathExtension.lowercased()
        let storedName = "\(id).\(ext)"
        let destination = directory.appendingPathComponent(storedName)
        try bytes.write(to: destination, options: .atomic)

        let entry = Entry(
            id: id, fileName: displayName, storedName: storedName,
            project: trimmedProject, savedAt: now)
        entries.insert(entry, at: 0)
        if entries.count > limit {
            for dropped in entries.suffix(from: limit) {
                try? FileManager.default.removeItem(at: fileURL(for: dropped))
            }
            entries.removeLast(entries.count - limit)
        }
        try persist(entries)
        return entry
    }

    func delete(id: String) throws {
        var entries = list()
        if let index = entries.firstIndex(where: { $0.id == id }) {
            let removed = entries.remove(at: index)
            try? FileManager.default.removeItem(at: fileURL(for: removed))
            try persist(entries)
        }
    }

    func clearAll() throws {
        for entry in list() {
            try? FileManager.default.removeItem(at: fileURL(for: entry))
        }
        try persist([])
    }

    private func persist(_ entries: [Entry]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try makeEncoder().encode(entries)
        try data.write(to: indexURL, options: .atomic)
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Fetches Burp Suite's CA certificate directly from its local proxy listener (`http://<host:port>/cert`).
enum BurpCertFetcher {
    struct FetchResult {
        let fileURL: URL
        let detectedProject: String?
    }

    enum FetchError: LocalizedError {
        case invalidAddress
        case badResponse(Int)
        case emptyResponse

        var errorDescription: String? {
            switch self {
            case .invalidAddress:
                return "Invalid Burp proxy address. Use host:port (for example, 127.0.0.1:8080)."
            case .badResponse(let code):
                return "Burp proxy returned HTTP \(code). Make sure Burp Suite is running."
            case .emptyResponse:
                return "Burp proxy returned an empty response."
            }
        }
    }

    /// Normalizes user input like "127.0.0.1:8080" or "http://localhost:8080/" into ".../cert".
    static func certURL(from rawAddress: String) -> URL? {
        let trimmed = rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme =
            trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard var components = URLComponents(string: withScheme),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            let host = components.host, !host.isEmpty
        else { return nil }
        if components.path.isEmpty || components.path == "/" {
            components.path = "/cert"
        }
        return components.url
    }

    /// Best-effort detection of a local Burp Pro disk project name by matching
    /// the PID listening on `url`'s TCP port to any open `.burp` project file.
    /// Returns nil for Temporary projects, Burp Community, or remote hosts.
    static func detectLocalProjectName(for url: URL) -> String? {
        guard let host = url.host?.lowercased(),
            ["127.0.0.1", "localhost", "::1", "0.0.0.0"].contains(host)
        else { return nil }
        let port = url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
        guard let pidOutput = runLsof(["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"]) else {
            return nil
        }
        let pids = pidOutput.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
        for pid in pids {
            if let filesOutput = runLsof(["-nP", "-p", pid, "-Fn"]),
                let name = parseBurpProjectName(fromLsofOutput: filesOutput)
            {
                return name
            }
        }
        return nil
    }

    /// Exposed separately so parsing can be tested without a live Burp process.
    static func parseBurpProjectName(fromLsofOutput output: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard rawLine.first == "n" else { continue }
            let path = String(rawLine.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard path.hasPrefix("/"), path.lowercased().hasSuffix(".burp") else { continue }
            let name = URL(fileURLWithPath: path)
                .deletingPathExtension()
                .lastPathComponent
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        return nil
    }

    private static func runLsof(_ arguments: [String]) -> String? {
        let lsof = "/usr/sbin/lsof"
        guard FileManager.default.isExecutableFile(atPath: lsof) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: lsof)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Downloads the certificate bytes directly (bypassing macOS system proxy settings
    /// so talking to Burp's listener never loops) and writes them to a temporary `cacert.der`.
    static func fetch(
        from rawAddress: String, completion: @escaping (Result<FetchResult, Error>) -> Void
    ) {
        guard let url = certURL(from: rawAddress) else {
            completion(.failure(FetchError.invalidAddress))
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config)
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData

        session.dataTask(with: request) { data, response, error in
            defer { session.finishTasksAndInvalidate() }
            if let error {
                completion(.failure(error))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(FetchError.badResponse(http.statusCode)))
                return
            }
            guard let data, !data.isEmpty else {
                completion(.failure(FetchError.emptyResponse))
                return
            }
            do {
                let dir = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        "Burp2Magisk-fetch-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(
                    at: dir, withIntermediateDirectories: false)
                let fileURL = dir.appendingPathComponent("cacert.der")
                try data.write(to: fileURL, options: .atomic)
                let detectedProject = detectLocalProjectName(for: url)
                completion(
                    .success(FetchResult(fileURL: fileURL, detectedProject: detectedProject)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
