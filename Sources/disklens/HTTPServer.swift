import Foundation
import Darwin
import DiskLensCore

private actor ScanCache {
    var latestScan: ScanResult?
    func get() -> ScanResult? { latestScan }
    func set(_ result: ScanResult) { latestScan = result }
}

public final class LocalHTTPServer: @unchecked Sendable {
    private let host: String
    private let port: UInt16
    private let defaultRoot: String
    private let staticDir: String?
    private let registry: RuleRegistry
    private let scanner: APFSScanner
    private let historyStore: HistoryStore
    private let collector: CollectorEngine
    private let hiddenInspector: HiddenSpaceInspector
    private let uninstaller: AppUninstaller
    private let duplicateFinder: DuplicateFinder
    private let semanticStore: SemanticIndexStore
    private let quickFindEngine: QuickFindEngine

    private let scanCache = ScanCache()

    public init(
        host: String = "127.0.0.1",
        port: UInt16,
        defaultRoot: String,
        staticDir: String?,
        registry: RuleRegistry,
        historyStore: HistoryStore,
        appsDir: String?,
        libraryDir: String?
    ) {
        self.host = host
        self.port = port
        self.defaultRoot = defaultRoot
        self.staticDir = staticDir
        self.registry = registry
        self.hiddenInspector = HiddenSpaceInspector()
        self.scanner = APFSScanner(ruleRegistry: registry, hiddenSpaceInspector: hiddenInspector)
        self.historyStore = historyStore
        self.collector = CollectorEngine(safetyGuard: SafetyGuard(ruleRegistry: registry), snapshotInspector: hiddenInspector)
        self.uninstaller = AppUninstaller(
            appDirectories: appsDir.map { [$0] },
            libraryDirectory: libraryDir
        )
        self.duplicateFinder = DuplicateFinder()
        let semStore = SemanticIndexStore()
        self.semanticStore = semStore
        self.quickFindEngine = QuickFindEngine(semanticStore: semStore)
    }

    public func start() throws -> Never {
        let serverFD = socket(AF_INET, SOCK_STREAM, 0)
        guard serverFD >= 0 else {
            throw NSError(domain: "DiskLens.HTTP", code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "Failed to create socket"])
        }

        var reuse: Int32 = 1
        setsockopt(serverFD, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = host == "0.0.0.0" ? UInt32(INADDR_ANY).bigEndian : inet_addr(host)

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(serverFD, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            close(serverFD)
            throw NSError(domain: "DiskLens.HTTP", code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "Failed to bind \(host):\(port): \(String(cString: strerror(errno)))"])
        }

        guard listen(serverFD, 64) == 0 else {
            close(serverFD)
            throw NSError(domain: "DiskLens.HTTP", code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "Failed to listen on port \(port)"])
        }

        print("DiskLens server listening on http://\(host):\(port) (default root: \(defaultRoot))")
        fflush(stdout)

        while true {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    accept(serverFD, sockPtr, &clientLen)
                }
            }
            if clientFD < 0 { continue }

            Task {
                await self.handleConnection(clientFD: clientFD)
            }
        }
    }

    private func handleConnection(clientFD: Int32) async {
        defer { close(clientFD) }

        guard let req = readHTTPRequest(fd: clientFD) else { return }

        if req.method == "OPTIONS" {
            writeResponse(fd: clientFD, status: "204 No Content", contentType: "text/plain", body: Data())
            return
        }

        let parts = req.target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(parts[0])
        let query = parts.count > 1 ? Self.parseQuery(String(parts[1])) : [:]

        if path.hasPrefix("/api/") {
            await handleAPI(fd: clientFD, method: req.method, path: path, query: query, body: req.body)
        } else {
            serveStatic(fd: clientFD, path: path)
        }
    }

    private func handleAPI(
        fd: Int32,
        method: String,
        path: String,
        query: [String: String],
        body: Data
    ) async {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        do {
            switch (method, path) {
            case ("GET", "/api/health"):
                writeJSON(fd: fd, status: "200 OK", data: Data("{\"status\":\"ok\"}".utf8))

            case ("GET", "/api/config"):
                struct ConfigPayload: Codable {
                    let defaultRoot: String
                    let dbPath: String
                    let version: String
                }
                let data = try encoder.encode(ConfigPayload(defaultRoot: defaultRoot, dbPath: historyStore.dbPath, version: "1.0.0"))
                writeJSON(fd: fd, status: "200 OK", data: data)

            case ("GET", "/api/volume"):
                let info = hiddenInspector.inspect(volumePath: "/")
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(info))

            case ("GET", "/api/drives"):
                let drives = await Task.detached {
                    DriveHealthInspector().inspectConnectedDrives()
                }.value
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(drives))

            case ("GET", "/api/rules"):
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(registry.rules))

            case ("POST", "/api/scan"):
                struct ScanRequest: Codable {
                    let path: String?
                    let maxDepth: Int?
                    let recordHistory: Bool?
                }
                let decoded = body.isEmpty ? ScanRequest(path: nil, maxDepth: nil, recordHistory: nil) : (try? JSONDecoder().decode(ScanRequest.self, from: body)) ?? ScanRequest(path: nil, maxDepth: nil, recordHistory: nil)
                let targetPath = decoded.path?.isEmpty == false ? decoded.path! : defaultRoot
                let depth = decoded.maxDepth ?? 6
                let result = try await scanner.scan(rootPath: targetPath, maxDepth: depth)

                if decoded.recordHistory ?? true {
                    historyStore.recordSnapshot(from: result)
                }

                await scanCache.set(result)

                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(result))

            case ("GET", "/api/scan/latest"):
                if let cached = await scanCache.get() {
                    writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(cached))
                } else {
                    let result = try await scanner.scan(rootPath: defaultRoot, maxDepth: 6)
                    historyStore.recordSnapshot(from: result)
                    await scanCache.set(result)
                    writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(result))
                }

            case ("GET", "/api/diff"):
                let window = query["window"] ?? "7d"
                let root = query["root"] ?? defaultRoot
                let report = historyStore.computeDiff(rootPath: root, window: window)
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(report))

            case ("GET", "/api/categories"):
                if let cached = await scanCache.get() {
                    writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(cached.categoryMatches))
                } else {
                    let result = try await scanner.scan(rootPath: defaultRoot, maxDepth: 6)
                    await scanCache.set(result)
                    writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(result.categoryMatches))
                }

            case ("GET", "/api/apps"):
                let report = await Task.detached { [uninstaller] in
                    uninstaller.scanAppsAndOrphans()
                }.value
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(report))

            case ("POST", "/api/duplicates"):
                struct DupesReq: Codable {
                    let path: String?
                    let minSizeBytes: Int64?
                    let maxGroups: Int?
                    let skipAppBundles: Bool?
                }
                let req = body.isEmpty ? DupesReq(path: nil, minSizeBytes: nil, maxGroups: nil, skipAppBundles: nil) : (try? JSONDecoder().decode(DupesReq.self, from: body)) ?? DupesReq(path: nil, minSizeBytes: nil, maxGroups: nil, skipAppBundles: nil)
                let targetPath = req.path?.isEmpty == false ? req.path! : defaultRoot
                let opts = DuplicateFinder.Options(
                    minSizeBytes: req.minSizeBytes ?? 4096,
                    maxGroups: req.maxGroups ?? 300,
                    skipAppBundles: req.skipAppBundles ?? true
                )
                let report = try await duplicateFinder.findDuplicates(rootPath: targetPath, options: opts)
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(report))

            case ("POST", "/api/find"):
                struct FindReq: Codable {
                    let query: String
                    let scopePath: String?
                    let limit: Int?
                }
                let req = try JSONDecoder().decode(FindReq.self, from: body)
                let report = await quickFindEngine.search(
                    query: req.query,
                    options: QuickFindEngine.Options(scopePath: req.scopePath, limit: req.limit ?? 50)
                )
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(report))

            case ("GET", "/api/index/status"):
                let stats = semanticStore.stats()
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(stats))

            case ("POST", "/api/index"):
                struct IndexReq: Codable {
                    let path: String?
                    let enableOCR: Bool?
                    let maxFiles: Int?
                }
                let req = body.isEmpty
                    ? IndexReq(path: nil, enableOCR: nil, maxFiles: nil)
                    : (try? JSONDecoder().decode(IndexReq.self, from: body)) ?? IndexReq(path: nil, enableOCR: nil, maxFiles: nil)
                let targetPath = req.path?.isEmpty == false ? req.path! : defaultRoot
                let progress = await Task.detached { [semanticStore] in
                    semanticStore.indexDirectory(
                        rootPath: targetPath,
                        enableOCR: req.enableOCR ?? true,
                        maxFiles: req.maxFiles ?? 4000
                    )
                }.value
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(progress))

            case ("POST", "/api/collector/dry-run"):
                struct DryRunReq: Codable {
                    let actions: [CollectorAction]
                    let skipTrash: Bool?
                }
                let req = try JSONDecoder().decode(DryRunReq.self, from: body)
                let report = collector.dryRun(actions: req.actions, skipTrash: req.skipTrash ?? false)
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(report))

            case ("POST", "/api/collector/execute"):
                struct ExecReq: Codable {
                    let actions: [CollectorAction]
                    let skipTrash: Bool?
                    let confirmPermanentDelete: Bool?
                }
                let req = try JSONDecoder().decode(ExecReq.self, from: body)
                let execResult = collector.execute(
                    actions: req.actions,
                    skipTrash: req.skipTrash ?? false,
                    confirmPermanentDelete: req.confirmPermanentDelete ?? false
                )
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(execResult))

            case ("POST", "/api/snapshots/purge"):
                struct PurgeReq: Codable {
                    let dateString: String
                    let dryRun: Bool?
                }
                let req = try JSONDecoder().decode(PurgeReq.self, from: body)
                let res = hiddenInspector.purgeSnapshot(dateString: req.dateString, dryRun: req.dryRun ?? true)
                writeJSON(fd: fd, status: "200 OK", data: try encoder.encode(res))

            case ("POST", "/api/system/reveal"):
                struct PathReq: Codable { let path: String }
                let req = try JSONDecoder().decode(PathReq.self, from: body)
                let ok = SystemActions.revealInFinder(path: req.path)
                writeJSON(fd: fd, status: "200 OK", data: Data("{\"ok\":\(ok)}".utf8))

            case ("POST", "/api/system/quicklook"):
                struct PathReq: Codable { let path: String }
                let req = try JSONDecoder().decode(PathReq.self, from: body)
                let ok = SystemActions.quickLook(path: req.path)
                writeJSON(fd: fd, status: "200 OK", data: Data("{\"ok\":\(ok)}".utf8))

            default:
                writeJSONError(fd: fd, status: "404 Not Found", message: "Unknown API route: \(path)")
            }
        } catch {
            writeJSONError(fd: fd, status: "400 Bad Request", message: error.localizedDescription)
        }
    }

    private func serveStatic(fd: Int32, path: String) {
        guard let staticDir else {
            writeResponse(fd: fd, status: "200 OK", contentType: "text/plain", body: Data("DiskLens API Server Running. Build web/dist and pass --static web/dist to serve UI.".utf8))
            return
        }

        let cleanPath = path == "/" ? "/index.html" : path
        let fullPath = URL(fileURLWithPath: staticDir + cleanPath).standardizedFileURL.path
        let baseStandardized = URL(fileURLWithPath: staticDir).standardizedFileURL.path

        guard fullPath.hasPrefix(baseStandardized) else {
            writeResponse(fd: fd, status: "403 Forbidden", contentType: "text/plain", body: Data("Forbidden".utf8))
            return
        }

        var targetFile = fullPath
        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: targetFile, isDirectory: &isDir) || isDir.boolValue {
            targetFile = baseStandardized + "/index.html"
        }

        guard let data = try? Data(contentsOf: URL(fileURLWithPath: targetFile)) else {
            writeResponse(fd: fd, status: "404 Not Found", contentType: "text/plain", body: Data("Not found".utf8))
            return
        }

        writeResponse(fd: fd, status: "200 OK", contentType: Self.mimeType(for: targetFile), body: data)
    }

    private static func mimeType(for path: String) -> String {
        if path.hasSuffix(".html") { return "text/html; charset=utf-8" }
        if path.hasSuffix(".js") || path.hasSuffix(".mjs") { return "application/javascript; charset=utf-8" }
        if path.hasSuffix(".css") { return "text/css; charset=utf-8" }
        if path.hasSuffix(".svg") { return "image/svg+xml" }
        if path.hasSuffix(".json") { return "application/json; charset=utf-8" }
        if path.hasSuffix(".png") { return "image/png" }
        if path.hasSuffix(".woff2") { return "font/woff2" }
        return "application/octet-stream"
    }

    private struct HTTPRequest {
        let method: String
        let target: String
        let body: Data
    }

    private func readHTTPRequest(fd: Int32) -> HTTPRequest? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        let headerSeparator = Data("\r\n\r\n".utf8)
        var headerEndRange: Range<Data.Index>?

        while headerEndRange == nil {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n <= 0 { break }
            buffer.append(contentsOf: chunk[0..<n])
            headerEndRange = buffer.range(of: headerSeparator)
            if buffer.count > 1_048_576 { return nil }
        }

        guard let headerRange = headerEndRange else { return nil }
        let headerData = buffer[..<headerRange.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let reqParts = requestLine.split(separator: " ")
        guard reqParts.count >= 2 else { return nil }

        let method = String(reqParts[0])
        let target = String(reqParts[1])

        var contentLength = 0
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if key == "content-length" {
                    contentLength = Int(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) ?? 0
                }
            }
        }

        var bodyData = Data(buffer[headerRange.upperBound...])
        while bodyData.count < contentLength {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n <= 0 { break }
            bodyData.append(contentsOf: chunk[0..<n])
        }
        if bodyData.count > contentLength {
            bodyData = bodyData.prefix(contentLength)
        }

        return HTTPRequest(method: method, target: target, body: bodyData)
    }

    private func writeJSON(fd: Int32, status: String, data: Data) {
        writeResponse(fd: fd, status: status, contentType: "application/json; charset=utf-8", body: data)
    }

    private func writeJSONError(fd: Int32, status: String, message: String) {
        struct ErrPayload: Codable { let error: String }
        let data = (try? JSONEncoder().encode(ErrPayload(error: message))) ?? Data("{\"error\":\"Unknown error\"}".utf8)
        writeJSON(fd: fd, status: status, data: data)
    }

    private func writeResponse(fd: Int32, status: String, contentType: String, body: Data) {
        let headers = """
        HTTP/1.1 \(status)\r
        Content-Type: \(contentType)\r
        Content-Length: \(body.count)\r
        Access-Control-Allow-Origin: *\r
        Access-Control-Allow-Methods: GET, POST, OPTIONS\r
        Access-Control-Allow-Headers: Content-Type\r
        Connection: close\r
        \r

        """
        var payload = Data(headers.utf8)
        payload.append(body)
        payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < payload.count {
                let n = send(fd, base.advanced(by: sent), payload.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }

    private static func parseQuery(_ query: String) -> [String: String] {
        var dict: [String: String] = [:]
        for pair in query.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                let v = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                dict[k] = v
            }
        }
        return dict
    }
}
