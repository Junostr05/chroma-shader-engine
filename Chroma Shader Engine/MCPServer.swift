import Foundation
import Network
import Observation
import Security

/// A tiny HTTP/1.1 server on the loopback interface only: one request per connection, answered with a body.
nonisolated final class LoopbackHTTPServer: @unchecked Sendable {
    struct Request {
        var method: String
        var path: String
        var headers: [String: String]     // lowercase names
        var body: Data
    }
    struct Response {
        var status: Int
        var headers: [String: String] = [:]
        var body = Data()
    }
    typealias Handler = @Sendable (Request) async -> Response

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "chroma.mcp.http")

    /// Tries `port`, then the next ones; returns the port it listens on.
    func start(preferredPort: UInt16, handler: @escaping Handler) -> UInt16? {
        stop()                                  // never two listeners
        for offset in 0..<20 {
            let port = preferredPort + UInt16(offset)
            guard let nwPort = NWEndpoint.Port(rawValue: port) else { continue }
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .loopback      // never reachable from another machine
            guard let l = try? NWListener(using: parameters, on: nwPort) else { continue }
            let ready = DispatchSemaphore(value: 0)
            let state = Box<NWListener.State>(.setup)
            l.stateUpdateHandler = { s in
                state.value = s
                switch s { case .ready, .failed: ready.signal(); default: break }
            }
            l.newConnectionHandler = { [weak self] connection in self?.serve(connection, handler: handler) }
            l.start(queue: queue)
            _ = ready.wait(timeout: .now() + 3)
            if case .ready = state.value {
                listener = l
                return port
            }
            // Not ready (yet): give the port back for certain before trying the next one, so no stray listener stays behind.
            let closed = DispatchSemaphore(value: 0)
            l.stateUpdateHandler = { s in if case .cancelled = s { closed.signal() } }
            l.cancel()
            _ = closed.wait(timeout: .now() + 1)
        }
        return nil
    }

    /// Returns once the port is free, so starting again takes the same one.
    func stop() {
        guard let old = listener else { return }
        listener = nil
        let closed = DispatchSemaphore(value: 0)
        old.stateUpdateHandler = { s in if case .cancelled = s { closed.signal() } }
        old.cancel()
        _ = closed.wait(timeout: .now() + 1)
    }

    private final class Box<T>: @unchecked Sendable {
        var value: T
        init(_ v: T) { value = v }
    }

    private final class Buffer: @unchecked Sendable { var data = Data() }

    private func serve(_ connection: NWConnection, handler: @escaping Handler) {
        let buffer = Buffer()
        connection.start(queue: queue)
        func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isComplete, error in
                if let data { buffer.data.append(data) }
                if let request = Self.parse(buffer.data) {
                    Task {
                        let response = await handler(request)
                        connection.send(content: Self.render(response), completion: .contentProcessed { _ in connection.cancel() })
                    }
                } else if isComplete || error != nil || buffer.data.count > 16 << 20 {
                    connection.cancel()
                } else {
                    receive()
                }
            }
        }
        receive()
    }

    /// A complete request, or nil while more bytes are needed.
    private static func parse(_ data: Data) -> Request? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            if let colon = line.firstIndex(of: ":") {
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = end.upperBound
        guard data.count - bodyStart >= length else { return nil }
        return Request(method: String(first[0]), path: String(first[1]), headers: headers,
                       body: data.subdata(in: bodyStart..<(bodyStart + length)))
    }

    private static func render(_ r: Response) -> Data {
        let reasons = [200: "OK", 202: "Accepted", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                       404: "Not Found", 405: "Method Not Allowed"]
        var head = "HTTP/1.1 \(r.status) \(reasons[r.status] ?? "OK")\r\nContent-Length: \(r.body.count)\r\nConnection: close\r\n"
        for (k, v) in r.headers { head += "\(k): \(v)\r\n" }
        head += "\r\n"
        return Data(head.utf8) + r.body
    }
}

/// The app's Model Context Protocol server: Claude, Codex and other agents connect to it to read and edit shaders.
/// It listens on 127.0.0.1 only and every request must carry the token; it is off until the person turns it on.
@MainActor @Observable
final class MCPService {
    static let enabledKey = "mcpEnabled"
    static let preferredPort: UInt16 = 47321

    private(set) var isRunning = false
    private(set) var port: UInt16 = 0
    private(set) var requestCount = 0
    private(set) var lastClient = ""
    private(set) var lastActivity: Date?
    private(set) var token: String

    @ObservationIgnored weak var store: ShaderStore?
    @ObservationIgnored private let server = LoopbackHTTPServer()
    @ObservationIgnored private var sessions: [String: String] = [:]      // session id -> the agent's name

    init() {
        token = Self.loadOrCreateToken()
    }

    static var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chroma Shader Engine", isDirectory: true)
    }

    private static var tokenURL: URL { supportFolder.appendingPathComponent("mcp-token") }
    static var infoURL: URL { supportFolder.appendingPathComponent("mcp.json") }
    static var shimURL: URL { supportFolder.appendingPathComponent("chroma-mcp.py") }

    private static func loadOrCreateToken() -> String {
        if let t = try? String(contentsOf: tokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), t.count >= 32 {
            return t
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let t = bytes.map { String(format: "%02x", $0) }.joined()
        try? FileManager.default.createDirectory(at: supportFolder, withIntermediateDirectories: true)
        try? t.write(to: tokenURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenURL.path)
        return t
    }

    /// A new token: agents connected with the old one have to be given the new one.
    func renewToken() {
        try? FileManager.default.removeItem(at: Self.tokenURL)
        token = Self.loadOrCreateToken()
        if isRunning { writeInfo() }
    }

    var endpoint: String { "http://127.0.0.1:\(port)/mcp" }

    func start() {
        guard !isRunning else { return }
        let handler: LoopbackHTTPServer.Handler = { [weak self] request in
            guard let self else { return LoopbackHTTPServer.Response(status: 404) }
            return await self.handle(request)
        }
        guard let p = server.start(preferredPort: Self.preferredPort, handler: handler) else { return }
        port = p
        isRunning = true
        writeInfo()
        installShim()
    }

    func stop() {
        server.stop()
        isRunning = false
        try? FileManager.default.removeItem(at: Self.infoURL)
    }

    /// Where the stdio shim finds the port and the token.
    private func writeInfo() {
        let info: [String: Any] = ["port": Int(port), "token": token, "endpoint": endpoint]
        if let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted]) {
            try? data.write(to: Self.infoURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.infoURL.path)
        }
    }

    private func installShim() {
        try? FileManager.default.createDirectory(at: Self.supportFolder, withIntermediateDirectories: true)
        try? MCPShim.script.write(to: Self.shimURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Self.shimURL.path)
    }

    // MARK: requests

    private func json(_ object: Any, status: Int = 200, extra: [String: String] = [:]) -> LoopbackHTTPServer.Response {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        var headers = ["Content-Type": "application/json"]
        headers.merge(extra) { $1 }
        return LoopbackHTTPServer.Response(status: status, headers: headers, body: data)
    }

    private func handle(_ request: LoopbackHTTPServer.Request) async -> LoopbackHTTPServer.Response {
        // A web page in a browser must not be able to talk to this server: the host has to be the loopback address and
        // there must be no foreign origin. The token is required on top of that.
        let host = request.headers["host"] ?? ""
        guard host.hasPrefix("127.0.0.1:") || host.hasPrefix("localhost:") else { return .init(status: 403) }
        if let origin = request.headers["origin"], !origin.isEmpty { return .init(status: 403) }
        guard request.path == "/mcp" || request.path.hasPrefix("/mcp?") else { return .init(status: 404) }
        let given = (request.headers["authorization"] ?? "").replacingOccurrences(of: "Bearer ", with: "")
        guard given == token else {
            return .init(status: 401, headers: ["WWW-Authenticate": "Bearer"], body: Data("missing or wrong token".utf8))
        }
        switch request.method {
        case "POST": break
        case "DELETE":
            if let id = request.headers["mcp-session-id"] { sessions[id] = nil }
            return .init(status: 204)
        default:
            return .init(status: 405, headers: ["Allow": "POST, DELETE"])          // no server-initiated stream
        }
        guard let parsed = try? JSONSerialization.jsonObject(with: request.body) else {
            return json(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "parse error"]], status: 400)
        }
        requestCount += 1
        lastActivity = Date()
        let session = request.headers["mcp-session-id"]

        if let batch = parsed as? [[String: Any]] {
            var replies: [[String: Any]] = []
            var newSession: String?
            for message in batch {
                let (reply, sid) = await handleMessage(message, session: session)
                if let reply { replies.append(reply) }
                if let sid { newSession = sid }
            }
            if replies.isEmpty { return .init(status: 202) }
            return json(replies, extra: newSession.map { ["Mcp-Session-Id": $0] } ?? [:])
        }
        guard let message = parsed as? [String: Any] else {
            return json(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32600, "message": "invalid request"]], status: 400)
        }
        let (reply, sid) = await handleMessage(message, session: session)
        guard let reply else { return .init(status: 202) }          // a notification: nothing to answer
        return json(reply, extra: sid.map { ["Mcp-Session-Id": $0] } ?? [:])
    }

    private static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    /// The reply (nil for a notification) and the session id to hand out, for `initialize`.
    private func handleMessage(_ message: [String: Any], session: String?) async -> ([String: Any]?, String?) {
        let id = message["id"]
        let method = message["method"] as? String ?? ""
        let params = message["params"] as? [String: Any] ?? [:]
        func result(_ value: Any) -> [String: Any] { ["jsonrpc": "2.0", "id": id ?? NSNull(), "result": value] }
        func failure(_ code: Int, _ text: String) -> [String: Any] {
            ["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": text]]
        }
        guard id != nil else { return (nil, nil) }                    // notifications (initialized, cancelled, …)

        switch method {
        case "initialize":
            let info = params["clientInfo"] as? [String: Any]
            let name = Self.actorName(from: info?["name"] as? String)
            let sid = UUID().uuidString
            sessions[sid] = name
            lastClient = name
            let asked = params["protocolVersion"] as? String ?? ""
            let version = Self.supportedVersions.contains(asked) ? asked : Self.supportedVersions[0]
            return (result([
                "protocolVersion": version,
                "capabilities": ["tools": ["listChanged": false], "resources": ["listChanged": false], "prompts": ["listChanged": false]],
                "serverInfo": ["name": "chroma-shader-engine", "title": "Chroma Shader Engine", "version": "1.0"],
                "instructions": MCPTools.instructions,
            ]), sid)
        case "ping":
            return (result([String: Any]()), nil)
        case "tools/list":
            return (result(["tools": MCPTools.definitions]), nil)
        case "resources/list":
            return (result(["resources": MCPMore.resources(store)]), nil)
        case "resources/read":
            guard let uri = params["uri"] as? String, let text = MCPMore.readResource(uri, store) else { return (failure(-32002, "resource not found"), nil) }
            return (result(["contents": [["uri": uri, "mimeType": uri.hasPrefix("chroma://docs") ? "text/markdown" : "text/plain", "text": text]]]), nil)
        case "prompts/list":
            return (result(["prompts": MCPMore.prompts]), nil)
        case "prompts/get":
            guard let n = params["name"] as? String, let p = MCPMore.prompt(n, params["arguments"] as? [String: Any] ?? [:]) else { return (failure(-32602, "unknown prompt"), nil) }
            return (result(p), nil)
        case "tools/call":
            guard let name = params["name"] as? String else { return (failure(-32602, "missing tool name"), nil) }
            let actor = session.flatMap { sessions[$0] } ?? "Agent"
            lastClient = actor
            guard let store else { return (failure(-32603, "the app has no open window"), nil) }
            let outcome = await MCPTools.call(name, arguments: params["arguments"] as? [String: Any] ?? [:], actor: actor, store: store)
            MCPMore.record(actor: actor, tool: name, outcome: outcome)
            return (result(["content": outcome.content, "isError": outcome.isError]), nil)
        default:
            return (failure(-32601, "method not found: \(method)"), nil)
        }
    }

    /// "claude-code" -> "Claude", "codex-mcp-client" -> "Codex", anything else as it calls itself.
    static func actorName(from client: String?) -> String {
        let raw = (client ?? "").lowercased()
        if raw.contains("claude") { return "Claude" }
        if raw.contains("codex") { return "Codex" }
        if raw.contains("cursor") { return "Cursor" }
        let trimmed = (client ?? "").trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Agent" : String(trimmed.prefix(24))
    }
}

/// A stdio front for the HTTP server, for agents that start MCP servers as programs (Codex, Claude Desktop): it reads the
/// port and the token from the app's support folder and forwards each JSON-RPC message.
enum MCPShim {
    static let script = #"""
    #!/usr/bin/env python3
    """Chroma Shader Engine: MCP over stdio, forwarded to the running app (see mcp.json next to this file)."""
    import json, os, sys, urllib.request, urllib.error

    folder = os.path.dirname(os.path.abspath(__file__))
    session = None

    def info():
        with open(os.path.join(folder, "mcp.json")) as f:
            return json.load(f)

    def reply(obj):
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            message = json.loads(line)
        except ValueError:
            continue
        ident = message.get("id") if isinstance(message, dict) else None
        try:
            i = info()
            request = urllib.request.Request(i["endpoint"], data=line.encode(), method="POST")
            request.add_header("Content-Type", "application/json")
            request.add_header("Accept", "application/json, text/event-stream")
            request.add_header("Authorization", "Bearer " + i["token"])
            if session:
                request.add_header("Mcp-Session-Id", session)
            with urllib.request.urlopen(request, timeout=300) as response:
                session = response.headers.get("Mcp-Session-Id") or session
                body = response.read().decode()
            if body.strip():
                sys.stdout.write(body.strip() + "\n")
                sys.stdout.flush()
        except (OSError, urllib.error.URLError, KeyError, ValueError) as error:
            if ident is not None:
                reply({"jsonrpc": "2.0", "id": ident, "error": {"code": -32000,
                       "message": "Chroma Shader Engine is not running, or its MCP server is off (" + str(error) + "). "
                                  "Open the app and turn on Agenten verbinden."}})
    """#
}
