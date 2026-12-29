//
//  MCPHTTPServer.swift
//  MyFotoCatalog
//

import Foundation
import Network

// MARK: - MCP JSON-RPC Protocol Handler

nonisolated final class MCPProtocolHandler: @unchecked Sendable {
    typealias ToolExecutor = @Sendable (String, [String: JSONValue]) async -> MCPCallToolResult
    typealias ResourcesLister = @Sendable () async -> [MCPResourceDefinition]
    typealias ResourceReader = @Sendable (String) async -> JSONValue?
    typealias HealthProvider = @Sendable () async -> JSONValue

    static let protocolVersion = "2025-03-26"
    static let serverName = "myfotocatalog-mcp"
    static let serverVersion = "1.0.0"

    private let executeTool: ToolExecutor
    private let listResourcesHandler: ResourcesLister
    private let readResourceHandler: ResourceReader
    private let healthProvider: HealthProvider

    init(
        executeTool: @escaping ToolExecutor,
        listResources: @escaping ResourcesLister = { [] },
        readResource: @escaping ResourceReader = { _ in nil },
        healthProvider: @escaping HealthProvider = { .object(["status": .string("ok")]) }
    ) {
        self.executeTool = executeTool
        self.listResourcesHandler = listResources
        self.readResourceHandler = readResource
        self.healthProvider = healthProvider
    }

    func healthInfo() async -> JSONValue {
        await healthProvider()
    }

    /// Processes a JSON-RPC 2.0 body (single object or batch array).
    /// Returns nil when only notifications were received (HTTP 202 Accepted).
    func handleJSONData(_ data: Data) async -> (data: Data?, isInitialize: Bool) {
        guard let trimmed = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let cleanData = trimmed.data(using: .utf8) else {
            let err = JSONRPCResponse(id: .null, error: .parseError("Empty request body"))
            return (try? encodeJSON(err), false)
        }

        if cleanData.first == UInt8(ascii: "[") {
            guard let requests = try? JSONDecoder().decode([JSONRPCRequest].self, from: cleanData) else {
                let err = JSONRPCResponse(id: .null, error: .parseError("Invalid JSON-RPC batch"))
                return (try? encodeJSON(err), false)
            }
            guard !requests.isEmpty else {
                let err = JSONRPCResponse(id: .null, error: .invalidRequest("Empty batch array"))
                return (try? encodeJSON(err), false)
            }
            var responses: [JSONRPCResponse] = []
            var sawInitialize = false
            for req in requests {
                let (resp, isInit) = await handleRequest(req)
                if isInit { sawInitialize = true }
                if let resp { responses.append(resp) }
            }
            if responses.isEmpty { return (nil, sawInitialize) }
            return (try? encodeJSON(responses), sawInitialize)
        }

        guard let request = try? JSONDecoder().decode(JSONRPCRequest.self, from: cleanData) else {
            let err = JSONRPCResponse(id: .null, error: .parseError("Invalid JSON-RPC object"))
            return (try? encodeJSON(err), false)
        }
        let (response, isInit) = await handleRequest(request)
        guard let response else { return (nil, isInit) }
        return (try? encodeJSON(response), isInit)
    }

    func handleRequest(_ request: JSONRPCRequest) async -> (response: JSONRPCResponse?, isInitialize: Bool) {
        guard request.jsonrpc == "2.0" else {
            guard let id = request.id else { return (nil, false) }
            return (JSONRPCResponse(id: id, error: .invalidRequest("jsonrpc must be '2.0'")), false)
        }

        // Notifications have no id
        guard let id = request.id else {
            return (nil, false)
        }

        switch request.method {
        case "initialize":
            let result: JSONValue = .object([
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": .object([
                    "tools": .object(["listChanged": .bool(false)]),
                    "resources": .object([
                        "subscribe": .bool(false),
                        "listChanged": .bool(false)
                    ])
                ]),
                "serverInfo": .object([
                    "name": .string(Self.serverName),
                    "version": .string(Self.serverVersion)
                ]),
                "instructions": .string("Server MCP locale di MyFotoCatalog per ispezionare, modificare non distruttivamente, classificare ed esportare le foto del catalogo aperto.")
            ])
            return (JSONRPCResponse(id: id, result: result), true)

        case "ping":
            return (JSONRPCResponse(id: id, result: .object([:])), false)

        case "tools/list":
            do {
                let encodedTools = try JSONValue.fromEncodable(MCPToolRegistry.allTools)
                return (JSONRPCResponse(id: id, result: .object(["tools": encodedTools])), false)
            } catch {
                return (JSONRPCResponse(id: id, error: .internalError(error.localizedDescription)), false)
            }

        case "tools/call":
            guard let params = request.params?.objectValue,
                  let name = params["name"]?.stringValue,
                  !name.isEmpty else {
                return (JSONRPCResponse(id: id, error: .invalidParams("Missing 'name' in tools/call")), false)
            }
            let args = params["arguments"]?.objectValue ?? [:]
            let toolResult = await executeTool(name, args)
            do {
                let encoded = try JSONValue.fromEncodable(toolResult)
                return (JSONRPCResponse(id: id, result: encoded), false)
            } catch {
                return (JSONRPCResponse(id: id, error: .internalError(error.localizedDescription)), false)
            }

        case "resources/list":
            let resources = await listResourcesHandler()
            do {
                let encoded = try JSONValue.fromEncodable(resources)
                return (JSONRPCResponse(id: id, result: .object(["resources": encoded])), false)
            } catch {
                return (JSONRPCResponse(id: id, error: .internalError(error.localizedDescription)), false)
            }

        case "resources/read":
            guard let params = request.params?.objectValue,
                  let uri = params["uri"]?.stringValue,
                  !uri.isEmpty else {
                return (JSONRPCResponse(id: id, error: .invalidParams("Missing 'uri' in resources/read")), false)
            }
            guard let content = await readResourceHandler(uri) else {
                return (JSONRPCResponse(id: id, error: JSONRPCError(code: -32002, message: "Resource not found: \(uri)")), false)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            let text = (try? encoder.encode(content)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            let result: JSONValue = .object([
                "contents": .array([
                    .object([
                        "uri": .string(uri),
                        "mimeType": .string("application/json"),
                        "text": .string(text)
                    ])
                ])
            ])
            return (JSONRPCResponse(id: id, result: result), false)

        default:
            return (JSONRPCResponse(id: id, error: .methodNotFound(request.method)), false)
        }
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }
}

// MARK: - Loopback HTTP/1.1 Server (Network.framework)

nonisolated final class MCPHTTPServer: @unchecked Sendable {
    static let maxBodyBytes = 10 * 1024 * 1024

    struct ParsedHTTPRequest {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private let queue = DispatchQueue(label: "com.myfotocatalog.mcp.http")
    private let handler: MCPProtocolHandler
    private let port: UInt16
    private let requireAuth: Bool
    private let authToken: String
    private var listener: NWListener?
    private var activeSessions: Set<String> = []
    private let sessionsLock = NSLock()

    var onStateChange: (@Sendable (Bool, UInt16?, String?) -> Void)?

    init(
        port: UInt16,
        requireAuth: Bool,
        authToken: String,
        handler: MCPProtocolHandler
    ) {
        self.port = port
        self.requireAuth = requireAuth
        self.authToken = authToken
        self.handler = handler
    }

    func start() throws {
        stop()
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "MCPHTTPServer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Porta non valida: \(port)"])
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        let listener = try NWListener(using: params)
        self.listener = listener

        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let actualPort = listener.port?.rawValue ?? self.port
                self.onStateChange?(true, actualPort, nil)
            case .failed(let error):
                self.onStateChange?(false, nil, error.localizedDescription)
            case .cancelled:
                self.onStateChange?(false, nil, nil)
            default:
                break
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        listener.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        sessionsLock.withLock {
            activeSessions.removeAll()
        }
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }

            if accumulated.count > Self.maxBodyBytes + 65536 {
                self.sendResponse(on: connection, status: 413, reason: "Payload Too Large", contentType: "text/plain", body: Data("Request too large".utf8))
                return
            }

            switch Self.parseHTTPRequest(from: accumulated) {
            case .incomplete:
                if isComplete {
                    connection.cancel()
                } else {
                    self.receiveHTTPRequest(on: connection, buffer: accumulated)
                }
            case .invalid(let message):
                self.sendResponse(on: connection, status: 400, reason: "Bad Request", contentType: "text/plain", body: Data(message.utf8))
            case .complete(let request):
                Task { [weak self] in
                    guard let self else { return }
                    await self.route(request: request, on: connection)
                }
            }
        }
    }

    enum HTTPParseResult {
        case incomplete
        case invalid(String)
        case complete(ParsedHTTPRequest)
    }

    static func parseHTTPRequest(from data: Data) -> HTTPParseResult {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator) else {
            return .incomplete
        }
        guard let headerText = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) else {
            return .invalid("Invalid HTTP header encoding")
        }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            return .invalid("Missing request line")
        }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            return .invalid("Malformed request line")
        }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let path = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }

        let bodySlice = data[headerEnd.upperBound...]

        if let transferEncoding = headers["transfer-encoding"]?.lowercased(),
           transferEncoding.contains("chunked") {
            switch decodeChunkedBody(Data(bodySlice)) {
            case .incomplete:
                return .incomplete
            case .invalid(let msg):
                return .invalid(msg)
            case .complete(let decoded):
                return .complete(ParsedHTTPRequest(method: method, path: path, headers: headers, body: decoded))
            }
        }

        if let lenStr = headers["content-length"] {
            guard let contentLength = Int(lenStr), contentLength >= 0 else {
                return .invalid("Invalid Content-Length")
            }
            if contentLength > maxBodyBytes {
                return .invalid("Content-Length exceeds limit")
            }
            if bodySlice.count < contentLength {
                return .incomplete
            }
            let body = Data(bodySlice.prefix(contentLength))
            return .complete(ParsedHTTPRequest(method: method, path: path, headers: headers, body: body))
        }

        return .complete(ParsedHTTPRequest(method: method, path: path, headers: headers, body: Data(bodySlice)))
    }

    private enum ChunkedResult {
        case incomplete
        case invalid(String)
        case complete(Data)
    }

    private static func decodeChunkedBody(_ data: Data) -> ChunkedResult {
        var result = Data()
        var idx = data.startIndex
        let crlf = Data("\r\n".utf8)

        while true {
            guard let lineEnd = data.range(of: crlf, in: idx..<data.endIndex) else {
                return .incomplete
            }
            guard let sizeStr = String(data: data[idx..<lineEnd.lowerBound], encoding: .ascii)?
                .split(separator: ";").first?
                .trimmingCharacters(in: .whitespaces),
                  let chunkSize = Int(sizeStr, radix: 16),
                  chunkSize >= 0 else {
                return .invalid("Invalid chunk size")
            }
            idx = lineEnd.upperBound
            if chunkSize == 0 {
                if data.endIndex - idx < 2 { return .incomplete }
                return .complete(result)
            }
            if result.count + chunkSize > maxBodyBytes {
                return .invalid("Chunked body exceeds limit")
            }
            guard let chunkEnd = data.index(idx, offsetBy: chunkSize + 2, limitedBy: data.endIndex) else {
                return .incomplete
            }
            result.append(data[idx..<data.index(idx, offsetBy: chunkSize)])
            idx = chunkEnd
        }
    }

    private func route(request: ParsedHTTPRequest, on connection: NWConnection) async {
        // DNS rebinding guard: accept only loopback Host headers
        if let host = request.headers["host"], !Self.isAllowedHostHeader(host) {
            sendResponse(
                on: connection,
                status: 403,
                reason: "Forbidden",
                contentType: "application/json",
                body: Data(#"{"error":"Forbidden Host header (loopback only)"}"#.utf8)
            )
            return
        }

        // CORS preflight
        if request.method == "OPTIONS" {
            sendResponse(on: connection, status: 204, reason: "No Content", contentType: "text/plain", body: Data())
            return
        }

        // Health check
        if request.method == "GET" && request.path == "/health" {
            let info = await handler.healthInfo()
            let data = (try? JSONEncoder().encode(info)) ?? Data(#"{"status":"ok"}"#.utf8)
            sendResponse(on: connection, status: 200, reason: "OK", contentType: "application/json", body: data)
            return
        }

        // Auth check for /mcp endpoints
        if request.path == "/mcp" {
            if requireAuth && !Self.matchesBearerToken(header: request.headers["authorization"], expected: authToken) {
                sendResponse(
                    on: connection,
                    status: 401,
                    reason: "Unauthorized",
                    contentType: "application/json",
                    body: Data(#"{"error":"Unauthorized: valid Bearer token required"}"#.utf8)
                )
                return
            }

            switch request.method {
            case "POST":
                let (responseData, isInitialize) = await handler.handleJSONData(request.body)
                var extraHeaders: [String: String] = [:]
                if isInitialize {
                    let sessionID = UUID().uuidString
                    sessionsLock.withLock {
                        _ = activeSessions.insert(sessionID)
                    }
                    extraHeaders["Mcp-Session-Id"] = sessionID
                } else if let incomingSession = request.headers["mcp-session-id"] {
                    extraHeaders["Mcp-Session-Id"] = incomingSession
                }

                if let responseData {
                    sendResponse(
                        on: connection,
                        status: 200,
                        reason: "OK",
                        contentType: "application/json",
                        body: responseData,
                        extraHeaders: extraHeaders
                    )
                } else {
                    sendResponse(
                        on: connection,
                        status: 202,
                        reason: "Accepted",
                        contentType: "application/json",
                        body: Data(),
                        extraHeaders: extraHeaders
                    )
                }

            case "GET":
                let accept = request.headers["accept"]?.lowercased() ?? ""
                if accept.contains("text/event-stream") {
                    sendResponse(
                        on: connection,
                        status: 200,
                        reason: "OK",
                        contentType: "text/event-stream",
                        body: Data(": connected\n\n".utf8),
                        extraHeaders: ["Cache-Control": "no-cache"]
                    )
                } else {
                    let info = await handler.healthInfo()
                    let data = (try? JSONEncoder().encode(info)) ?? Data(#"{"status":"ok"}"#.utf8)
                    sendResponse(on: connection, status: 200, reason: "OK", contentType: "application/json", body: data)
                }

            case "DELETE":
                if let sessionID = request.headers["mcp-session-id"] {
                    sessionsLock.withLock {
                        _ = activeSessions.remove(sessionID)
                    }
                }
                sendResponse(on: connection, status: 200, reason: "OK", contentType: "application/json", body: Data(#"{"ok":true}"#.utf8))

            default:
                sendResponse(on: connection, status: 405, reason: "Method Not Allowed", contentType: "application/json", body: Data(#"{"error":"Method not allowed"}"#.utf8))
            }
            return
        }

        sendResponse(
            on: connection,
            status: 404,
            reason: "Not Found",
            contentType: "application/json",
            body: Data(#"{"error":"Not found"}"#.utf8)
        )
    }

    static func isAllowedHostHeader(_ rawHost: String) -> Bool {
        let trimmed = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty { return false }
        let hostOnly: String
        if trimmed.hasPrefix("[") {
            guard let close = trimmed.firstIndex(of: "]") else { return false }
            hostOnly = String(trimmed[...close])
        } else if let colon = trimmed.firstIndex(of: ":") {
            hostOnly = String(trimmed[..<colon])
        } else {
            hostOnly = trimmed
        }
        return hostOnly == "localhost" || hostOnly == "127.0.0.1" || hostOnly == "[::1]" || hostOnly == "::1"
    }

    static func matchesBearerToken(header: String?, expected: String) -> Bool {
        let trimmedExpected = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExpected.isEmpty,
              let header = header?.trimmingCharacters(in: .whitespacesAndNewlines),
              header.count > 7,
              header.prefix(7).lowercased() == "bearer " else {
            return false
        }
        let provided = Data(header.dropFirst(7).trimmingCharacters(in: .whitespaces).utf8)
        let target = Data(trimmedExpected.utf8)
        guard provided.count == target.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(provided, target) {
            diff |= (a ^ b)
        }
        return diff == 0
    }

    private func sendResponse(
        on connection: NWConnection,
        status: Int,
        reason: String,
        contentType: String,
        body: Data,
        extraHeaders: [String: String] = [:]
    ) {
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: close\r\n"
        head += "Access-Control-Allow-Origin: *\r\n"
        head += "Access-Control-Allow-Headers: Content-Type, Authorization, Mcp-Session-Id\r\n"
        head += "Access-Control-Allow-Methods: GET, POST, DELETE, OPTIONS\r\n"
        head += "Access-Control-Expose-Headers: Mcp-Session-Id\r\n"
        for (k, v) in extraHeaders {
            head += "\(k): \(v)\r\n"
        }
        head += "\r\n"

        var packet = Data(head.utf8)
        packet.append(body)

        connection.send(content: packet, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
