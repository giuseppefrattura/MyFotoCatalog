import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Darwin

@main
struct Phase15MCPServerTests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func writeSyntheticPNG(to url: URL, width: Int = 160, height: Int = 120, r: UInt8, g: UInt8, b: UInt8) throws {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let off = (y * width + x) * 4
                let grad = Double(x) / Double(max(1, width - 1))
                pixels[off] = UInt8(min(255, max(0, Int(Double(r) * (0.4 + 0.6 * grad)))))
                pixels[off + 1] = UInt8(min(255, max(0, Int(Double(g) * (0.4 + 0.6 * grad)))))
                pixels[off + 2] = UInt8(min(255, max(0, Int(Double(b) * (0.4 + 0.6 * grad)))))
                pixels[off + 3] = 255
            }
        }
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cg = ctx.makeImage(),
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "Phase15MCPServerTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to write synthetic PNG"])
        }
        CGImageDestinationAddImage(dest, cg, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Phase15MCPServerTests", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize synthetic PNG"])
        }
    }

    static func parseFirstJSONText(_ result: MCPCallToolResult) -> JSONValue {
        guard let first = result.content.first(where: {
            if case .text = $0 { return true }
            return false
        }), case .text(let text) = first,
        let data = text.data(using: .utf8),
        let parsed = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            assert(false, "Expected JSON text block in MCP result")
            return .null
        }
        return parsed
    }

    /// Minimal raw POSIX loopback HTTP client for deterministic tests with custom Host headers.
    static func asyncHTTP(port: UInt16, method: String, path: String, host: String? = nil, headers: [String: String] = [:], body: Data? = nil) async throws -> (status: Int, headers: [String: String], body: Data) {
        try await Task.detached {
            try rawHTTP(port: port, method: method, path: path, host: host, headers: headers, body: body)
        }.value
    }

    static func rawHTTP(port: UInt16, method: String, path: String, host: String? = nil, headers: [String: String] = [:], body: Data? = nil) throws -> (status: Int, headers: [String: String], body: Data) {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: "RawHTTP", code: 1, userInfo: [NSLocalizedDescriptionKey: "socket() failed"])
        }
        defer { close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr)

        let connectResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connectResult == 0 else {
            throw NSError(domain: "RawHTTP", code: 2, userInfo: [NSLocalizedDescriptionKey: "connect() failed on port \(port)"])
        }

        var req = "\(method) \(path) HTTP/1.1\r\n"
        req += "Host: \(host ?? "127.0.0.1:\(port)")\r\n"
        req += "Connection: close\r\n"
        for (k, v) in headers {
            req += "\(k): \(v)\r\n"
        }
        if let body {
            req += "Content-Length: \(body.count)\r\n"
        }
        req += "\r\n"

        var payload = Data(req.utf8)
        if let body { payload.append(body) }

        try payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < payload.count {
                let n = send(fd, base.advanced(by: sent), payload.count - sent, 0)
                if n <= 0 {
                    throw NSError(domain: "RawHTTP", code: 3, userInfo: [NSLocalizedDescriptionKey: "send() failed"])
                }
                sent += n
            }
        }

        var responseData = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n <= 0 { break }
            responseData.append(contentsOf: chunk[0..<n])
        }

        let sep = Data("\r\n\r\n".utf8)
        guard let sepRange = responseData.range(of: sep),
              let headerText = String(data: responseData[..<sepRange.lowerBound], encoding: .utf8) else {
            throw NSError(domain: "RawHTTP", code: 4, userInfo: [NSLocalizedDescriptionKey: "Malformed HTTP response"])
        }
        let lines = headerText.components(separatedBy: "\r\n")
        let statusParts = (lines.first ?? "").split(separator: " ")
        let status = statusParts.count >= 2 ? (Int(statusParts[1]) ?? 0) : 0
        var respHeaders: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                respHeaders[k] = v
            }
        }
        let respBody = Data(responseData[sepRange.upperBound...])
        return (status, respHeaders, respBody)
    }

    final class AtomicFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set(_ newValue: Bool) { lock.withLock { value = newValue } }
        func get() -> Bool { lock.withLock { value } }
    }

    @MainActor
    static func main() async throws {
        // Setup temporary catalog with two synthetic photos in a YYYY-MM-DD folder
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("myfotocatalog-mcp-test-\(UUID().uuidString)", isDirectory: true)
        let dateFolder = tempRoot.appendingPathComponent("2026-12-29", isDirectory: true)
        try FileManager.default.createDirectory(at: dateFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let photo1URL = dateFolder.appendingPathComponent("photo_main.png")
        let photo2URL = dateFolder.appendingPathComponent("photo_warm.png")
        try writeSyntheticPNG(to: photo1URL, r: 100, g: 120, b: 145)
        try writeSyntheticPNG(to: photo2URL, r: 220, g: 170, b: 100)

        let backend = try HeadlessCatalogBackend(rootURL: tempRoot)
        let engine = MCPPhotoEditEngine(backend: backend)

        assert(backend.photos.count == 2, "two photos scanned into test catalog")
        let p1 = backend.photos.first(where: { $0.name == "photo_main.png" })!
        let p2 = backend.photos.first(where: { $0.name == "photo_warm.png" })!
        let p1ID = p1.id.uuidString
        let p2ID = p2.id.uuidString

        // 1. Test MCPProtocolHandler
        let handler = MCPProtocolHandler(
            executeTool: { name, args in
                await MainActor.run { engine.callTool(name: name, arguments: args) }
            },
            listResources: {
                await MainActor.run { engine.listResources() }
            },
            readResource: { uri in
                await MainActor.run { engine.readResource(uri: uri) }
            },
            healthProvider: {
                .object(["status": .string("ok"), "toolCount": .int(MCPToolRegistry.allTools.count)])
            }
        )

        let (initResp, isInit) = await handler.handleRequest(JSONRPCRequest(jsonrpc: "2.0", id: .int(1), method: "initialize", params: nil))
        assert(isInit && initResp?.error == nil, "initialize succeeds")
        assert(initResp?.result?.objectValue?["protocolVersion"]?.stringValue == "2025-03-26", "protocol version matches")

        let (notifResp, _) = await handler.handleRequest(JSONRPCRequest(jsonrpc: "2.0", id: nil, method: "notifications/initialized", params: nil))
        assert(notifResp == nil, "notification returns nil")

        let (pingResp, _) = await handler.handleRequest(JSONRPCRequest(jsonrpc: "2.0", id: .string("p"), method: "ping", params: nil))
        assert(pingResp?.error == nil, "ping succeeds")

        let (listToolsResp, _) = await handler.handleRequest(JSONRPCRequest(jsonrpc: "2.0", id: .int(2), method: "tools/list", params: nil))
        let listedTools = listToolsResp?.result?.objectValue?["tools"]?.arrayValue ?? []
        assert(listedTools.count == 25, "tools/list returns 25 tools, got \(listedTools.count)")
        for tool in listedTools {
            let schemaType = tool.objectValue?["inputSchema"]?.objectValue?["type"]?.stringValue
            assert(schemaType == "object", "every tool has object inputSchema")
        }

        let (resListResp, _) = await handler.handleRequest(JSONRPCRequest(jsonrpc: "2.0", id: .int(3), method: "resources/list", params: nil))
        assert((resListResp?.result?.objectValue?["resources"]?.arrayValue?.count ?? 0) == 2, "resources/list returns 2 resources")

        let (resReadResp, _) = await handler.handleRequest(JSONRPCRequest(
            jsonrpc: "2.0", id: .int(4), method: "resources/read",
            params: .object(["uri": .string("myfotocatalog://catalog/summary")])
        ))
        assert(resReadResp?.error == nil, "resources/read summary succeeds")

        // 2. Test catalog, selection, preview, and scopes tools
        let listRes = engine.callTool(name: "list_photos", arguments: [:])
        assert(!listRes.isError && parseFirstJSONText(listRes).objectValue?["total"]?.intValue == 2, "list_photos finds 2 photos")

        let selRes = engine.callTool(name: "select_photo", arguments: ["photo_id": .string(p1ID)])
        assert(!selRes.isError && backend.selectedPhotoID == p1.id, "select_photo selects p1")

        let infoRes = engine.callTool(name: "get_photo_info", arguments: [:])
        assert(!infoRes.isError && parseFirstJSONText(infoRes).objectValue?["photo"]?.objectValue?["name"]?.stringValue == "photo_main.png", "get_photo_info defaults to selected photo")

        let prevRes = engine.callTool(name: "get_photo_preview", arguments: ["max_size": .int(512)])
        assert(!prevRes.isError, "get_photo_preview succeeds")
        var foundJPEG = false
        for block in prevRes.content {
            if case .image(let b64, let mime) = block, mime == "image/jpeg", let data = Data(base64Encoded: b64) {
                assert(data.count > 2 && data[0] == 0xFF && data[1] == 0xD8, "preview starts with JPEG SOI bytes")
                foundJPEG = true
            }
        }
        assert(foundJPEG, "get_photo_preview returned JPEG image content block")

        let scopeRes = engine.callTool(name: "get_photo_scopes", arguments: [:])
        assert(!scopeRes.isError && parseFirstJSONText(scopeRes).objectValue?["luminance"]?.objectValue?["p50"]?.doubleValue != nil, "get_photo_scopes returns luminance percentiles")

        // 3. Basic adjustments (with clamping & denoise AI)
        let basicRes = engine.callTool(name: "set_basic_adjustments", arguments: [
            "exposure": .double(5.0),
            "contrast": .double(1.2),
            "saturationGlobal": .double(1.1),
            "highlights": .double(-0.4),
            "shadows": .double(0.35),
            "whites": .double(0.15),
            "blacks": .double(-0.1),
            "vibrance": .double(0.25),
            "dehaze": .double(0.2),
            "sharpness": .double(40),
            "noiseReduction": .double(0.3),
            "denoiseAIStrength": .double(0.5),
            "denoiseAIMix": .double(0.8)
        ])
        assert(!basicRes.isError, "set_basic_adjustments succeeds")
        var adj = try backend.loadAdjustments(for: p1)
        assert(adj.exposure == 2.0, "exposure clamped to 2.0")
        assert(adj.contrast == 1.2 && adj.tone.highlights == -0.4 && adj.denoiseAIStrength == 0.5 && adj.denoiseAIMix == 0.8, "basic adjustments persisted")

        // 4. White balance
        let wbRes = engine.callTool(name: "set_white_balance", arguments: ["temperature": .double(6200), "tint": .double(8)])
        assert(!wbRes.isError, "set_white_balance succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(!adj.whiteBalance.isAsShot && adj.whiteBalance.temperature == 6200 && adj.whiteBalance.tint == 8, "white balance updated")

        // 5. HSL mixer (flat + nested)
        let hslRes = engine.callTool(name: "set_hsl_mixer", arguments: [
            "satRed": .double(0.3),
            "hueOrange": .double(-0.1),
            "lumYellow": .double(0.2),
            "channels": .object([
                "blue": .object([
                    "hue": .double(0.15),
                    "saturation": .double(0.4),
                    "luminance": .double(-0.25)
                ])
            ])
        ])
        assert(!hslRes.isError, "set_hsl_mixer succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.satRed == 0.3 && adj.hueOrange == -0.1 && adj.lumYellow == 0.2, "flat HSL persisted")
        assert(adj.hueBlue == 0.15 && adj.satBlue == 0.4 && adj.lumBlue == -0.25, "nested HSL persisted")

        // 6. Tone curve
        let curveRes = engine.callTool(name: "set_tone_curve", arguments: [
            "rgb": .array([
                .object(["x": .double(0.0), "y": .double(0.05)]),
                .object(["x": .double(0.5), "y": .double(0.55)]),
                .object(["x": .double(1.0), "y": .double(0.95)])
            ]),
            "red": .array([
                .object(["x": .double(0.0), "y": .double(0.0)]),
                .object(["x": .double(1.0), "y": .double(0.9)])
            ])
        ])
        assert(!curveRes.isError, "set_tone_curve succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.toneCurve.rgb.count == 3 && adj.toneCurve.red.count == 2, "tone curves persisted")

        // 7. Point color
        let pcRes = engine.callTool(name: "set_point_color", arguments: [
            "enabled": .bool(true), "targetHue": .double(0.6), "targetSat": .double(0.7),
            "range": .double(0.3), "hueShift": .double(0.05), "satShift": .double(0.2), "lumShift": .double(-0.1)
        ])
        assert(!pcRes.isError, "set_point_color succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.pointColor.enabled && adj.pointColor.targetHue == 0.6 && adj.pointColor.satShift == 0.2, "point color persisted")

        // 8. Color grading
        let cgRes = engine.callTool(name: "set_color_grading", arguments: [
            "shadows": .object(["hue": .double(0.55), "saturation": .double(0.3), "luminance": .double(-0.1)]),
            "midtones": .object(["hue": .double(0.1), "saturation": .double(0.15), "luminance": .double(0.0)]),
            "highlights": .object(["hue": .double(0.12), "saturation": .double(0.25), "luminance": .double(0.1)]),
            "balance": .double(0.2)
        ])
        assert(!cgRes.isError, "set_color_grading succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.colorGrading.shadows.hue == 0.55 && adj.colorGrading.highlights.saturation == 0.25 && adj.colorGrading.balance == 0.2, "color grading persisted")

        // 9. Calibration
        let calRes = engine.callTool(name: "set_calibration", arguments: [
            "shadowTint": .double(0.1), "redHue": .double(0.2), "redSat": .double(0.3),
            "greenHue": .double(-0.1), "greenSat": .double(0.15), "blueHue": .double(-0.2), "blueSat": .double(0.25)
        ])
        assert(!calRes.isError, "set_calibration succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.calibration.shadowTint == 0.1 && adj.calibration.blueSat == 0.25, "calibration persisted")

        // 10. Lens & geometry & crop
        let geomRes = engine.callTool(name: "set_lens_and_geometry", arguments: [
            "lensCorrectionEnabled": .bool(true),
            "distortionAmount": .double(1.1),
            "vignetteAmount": .double(-0.25),
            "quarterTurns": .int(1),
            "straightenAngle": .double(2.5),
            "cropAspectRatio": .string("1:1"),
            "applyAspectRatioCrop": .bool(true)
        ])
        assert(!geomRes.isError, "set_lens_and_geometry succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.lensCorrection.enabled && adj.lensCorrection.vignetteAmount == -0.25 && adj.geometry.quarterTurns == 1 && adj.geometry.straightenAngle == 2.5, "lens & geometry persisted")
        assert(adj.cropAspectRatio == .square && abs(adj.cropWidth - 0.75) < 0.01, "1:1 crop computed for 160x120 image")

        // 11. Film look, grain, halation
        let lookRes = engine.callTool(name: "set_film_lut_and_profile", arguments: [
            "filmLook": .string("Portra 400"),
            "lutIntensity": .double(0.75),
            "grainAmount": .double(0.25),
            "halationAmount": .double(0.15)
        ])
        assert(!lookRes.isError, "set_film_lut_and_profile succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.filmLook == "Portra 400" && adj.lutIntensity == 0.75 && adj.grainAmount == 0.25 && adj.halationAmount == 0.15, "film look persisted")

        // 12. Smart macros (live & baked)
        let smLiveRes = engine.callTool(name: "set_smart_macros", arguments: ["balance": .double(0.3), "color": .double(0.2), "bakeIntoSliders": .bool(false)])
        assert(!smLiveRes.isError, "set_smart_macros live succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.smartMacros.balance == 0.3 && adj.smartMacros.color == 0.2, "smart macros live saved")

        let smBakeRes = engine.callTool(name: "set_smart_macros", arguments: ["atmosphere": .double(0.2), "bakeIntoSliders": .bool(true)])
        assert(!smBakeRes.isError, "set_smart_macros bake succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.smartMacros.isDefault, "smart macros reset after baking")

        // 13. Masks CRUD
        let addMaskRes = engine.callTool(name: "manage_masks", arguments: [
            "action": .string("add_layer"),
            "name": .string("Cielo"),
            "kind": .string("sky"),
            "adjustments": .object(["exposure": .double(-0.5), "dehaze": .double(0.3)])
        ])
        assert(!addMaskRes.isError, "manage_masks add_layer succeeds")
        let layerID = parseFirstJSONText(addMaskRes).objectValue?["layer_id"]?.stringValue ?? ""
        assert(!layerID.isEmpty, "layer_id returned")

        let addCompRes = engine.callTool(name: "manage_masks", arguments: [
            "action": .string("add_component"),
            "layer_id": .string(layerID),
            "kind": .string("linearGradient"),
            "operation": .string("subtract"),
            "startY": .double(0.5),
            "endY": .double(1.0)
        ])
        assert(!addCompRes.isError, "manage_masks add_component succeeds")
        let compID = parseFirstJSONText(addCompRes).objectValue?["component_id"]?.stringValue ?? ""
        assert(!compID.isEmpty, "component_id returned")

        let updMaskRes = engine.callTool(name: "manage_masks", arguments: [
            "action": .string("update_layer"),
            "layer_id": .string(layerID),
            "opacity": .double(0.7)
        ])
        assert(!updMaskRes.isError, "manage_masks update_layer succeeds")

        let rmCompRes = engine.callTool(name: "manage_masks", arguments: [
            "action": .string("remove_component"),
            "layer_id": .string(layerID),
            "component_id": .string(compID)
        ])
        assert(!rmCompRes.isError, "manage_masks remove_component succeeds")

        let rmLayerRes = engine.callTool(name: "manage_masks", arguments: [
            "action": .string("remove_layer"),
            "layer_id": .string(layerID)
        ])
        assert(!rmLayerRes.isError, "manage_masks remove_layer succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.masks.isEmpty, "mask removed")

        // 14. Retouch CRUD
        let addRetRes = engine.callTool(name: "manage_retouch", arguments: [
            "action": .string("add"), "kind": .string("heal"),
            "x": .double(0.4), "y": .double(0.5), "sourceX": .double(0.45), "sourceY": .double(0.5),
            "radius": .double(0.05)
        ])
        assert(!addRetRes.isError, "manage_retouch add succeeds")
        let opID = parseFirstJSONText(addRetRes).objectValue?["operation_id"]?.stringValue ?? ""
        assert(!opID.isEmpty, "operation_id returned")

        let updRetRes = engine.callTool(name: "manage_retouch", arguments: [
            "action": .string("update"), "operation_id": .string(opID), "opacity": .double(0.6)
        ])
        assert(!updRetRes.isError, "manage_retouch update succeeds")

        let rmRetRes = engine.callTool(name: "manage_retouch", arguments: [
            "action": .string("remove"), "operation_id": .string(opID)
        ])
        assert(!rmRetRes.isError, "manage_retouch remove succeeds")

        // 15. Auto tone (preview_all + apply)
        let autoPrevRes = engine.callTool(name: "apply_auto_tone", arguments: ["preview_all": .bool(true)])
        assert(!autoPrevRes.isError && parseFirstJSONText(autoPrevRes).objectValue?["proposals"]?.arrayValue?.count == 3, "auto tone preview_all returns 3 proposals")

        let autoApplyRes = engine.callTool(name: "apply_auto_tone", arguments: ["style": .string("dynamic")])
        assert(!autoApplyRes.isError, "auto tone dynamic applied")

        // 16. Reference match
        let refRes = engine.callTool(name: "apply_reference_match", arguments: [
            "reference_photo_id": .string(p2ID),
            "intensity": .double(0.8)
        ])
        assert(!refRes.isError, "apply_reference_match succeeds")

        // 17. Alter-Ego (list + apply)
        let sampleStyle = AlterEgoStyle(
            name: "MioStile",
            sampleCount: 3,
            exposureWeights: [0.1, 0.0, 0.0, 0.0, 0.0],
            exposureBias: 0.25,
            contrastBias: 1.15,
            highlightsBias: -0.2,
            shadowsBias: 0.3,
            vibranceBias: 0.12
        )
        try AlterEgoStore(root: tempRoot).save(sampleStyle)
        let aeListRes = engine.callTool(name: "apply_alter_ego_style", arguments: ["action": .string("list")])
        assert(!aeListRes.isError && parseFirstJSONText(aeListRes).objectValue?["count"]?.intValue == 1, "alter ego list returns saved style")
        let aeApplyRes = engine.callTool(name: "apply_alter_ego_style", arguments: ["action": .string("apply"), "style_name": .string("MioStile")])
        assert(!aeApplyRes.isError, "alter ego apply succeeds")

        // 18. Presets (save, list, apply, delete)
        let savePresetRes = engine.callTool(name: "manage_presets", arguments: ["action": .string("save_from_photo"), "preset_name": .string("TestPreset")])
        assert(!savePresetRes.isError, "preset save_from_photo succeeds")
        let listPresetRes = engine.callTool(name: "manage_presets", arguments: ["action": .string("list")])
        assert(!listPresetRes.isError && parseFirstJSONText(listPresetRes).objectValue?["count"]?.intValue == 1, "preset list returns 1")
        let applyPresetRes = engine.callTool(name: "manage_presets", arguments: [
            "action": .string("apply"), "preset_name": .string("TestPreset"),
            "photo_ids": .array([.string(p2ID)]),
            "groups": .array([.string("tone"), .string("color")])
        ])
        assert(!applyPresetRes.isError, "preset apply succeeds")
        let delPresetRes = engine.callTool(name: "manage_presets", arguments: ["action": .string("delete"), "preset_name": .string("TestPreset")])
        assert(!delPresetRes.isError, "preset delete succeeds")

        // 19. set_full_adjustments (merge & replace)
        let mergeRes = engine.callTool(name: "set_full_adjustments", arguments: [
            "merge": .bool(true),
            "adjustments": .object(["exposure": .double(0.75)])
        ])
        assert(!mergeRes.isError, "set_full_adjustments merge succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.exposure == 0.75 && adj.filmLook == "Portra 400", "deep-merge preserved filmLook")

        let replaceRes = engine.callTool(name: "set_full_adjustments", arguments: [
            "merge": .bool(false),
            "adjustments": .object(["exposure": .double(0.25), "satBlue": .double(0.4)])
        ])
        assert(!replaceRes.isError, "set_full_adjustments replace succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.exposure == 0.25 && adj.satBlue == 0.4 && adj.filmLook == nil, "replace reset omitted fields")

        // 20. reset_adjustments (partial & all)
        let resetPartialRes = engine.callTool(name: "reset_adjustments", arguments: ["sections": .array([.string("hsl")])])
        assert(!resetPartialRes.isError, "reset partial hsl succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.satBlue == 0.0 && adj.exposure == 0.25, "partial reset only cleared hsl")

        let resetAllRes = engine.callTool(name: "reset_adjustments", arguments: ["sections": .array([.string("all")])])
        assert(!resetAllRes.isError, "reset all succeeds")
        adj = try backend.loadAdjustments(for: p1)
        assert(adj.isDefault, "full reset restored defaults")

        // 21. update_classification
        let classRes = engine.callTool(name: "update_classification", arguments: [
            "photo_id": .string(p1ID),
            "rating": .int(4),
            "flag": .string("pick"),
            "label": .string("green")
        ])
        assert(!classRes.isError, "update_classification succeeds")
        let dbState = try LibraryDatabase(root: tempRoot).states()["2026-12-29/photo_main.png"]
        assert(dbState?.rating == 4 && dbState?.flag == .pick && dbState?.label == .green, "classification persisted in SQLite")

        // 22. export_photo
        let exportRes = engine.callTool(name: "export_photo", arguments: [
            "photo_id": .string(p1ID),
            "format": .string("JPEG"),
            "quality": .double(0.9),
            "colorSpace": .string("sRGB"),
            "subfolder": .string("Exports")
        ])
        assert(!exportRes.isError, "export_photo succeeds")
        let exportedPath = parseFirstJSONText(exportRes).objectValue?["exported_path"]?.stringValue ?? ""
        assert(FileManager.default.fileExists(atPath: exportedPath), "exported JPEG exists on disk")

        // 23. Real loopback HTTP transport tests
        let testPort: UInt16 = 18473
        let server = MCPHTTPServer(port: testPort, requireAuth: false, authToken: "", handler: handler)
        let serverReady = AtomicFlag()
        server.onStateChange = { running, _, _ in
            if running { serverReady.set(true) }
        }
        try server.start()
        defer { server.stop() }

        for _ in 0..<50 {
            if serverReady.get() { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        assert(serverReady.get(), "MCPHTTPServer became ready on 127.0.0.1:\(testPort)")

        let health = try await asyncHTTP(port: testPort, method: "GET", path: "/health")
        assert(health.status == 200, "GET /health returns 200")

        let initBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#.utf8)
        let httpInit = try await asyncHTTP(port: testPort, method: "POST", path: "/mcp", headers: ["Content-Type": "application/json"], body: initBody)
        assert(httpInit.status == 200, "POST /mcp initialize returns 200")
        assert(httpInit.headers["mcp-session-id"] != nil, "Mcp-Session-Id returned on initialize")

        let notifBody = Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)
        let httpNotif = try await asyncHTTP(port: testPort, method: "POST", path: "/mcp", headers: ["Content-Type": "application/json"], body: notifBody)
        assert(httpNotif.status == 202, "POST /mcp notification returns 202")

        let callBody = Data(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_photos","arguments":{}}}"#.utf8)
        let httpCall = try await asyncHTTP(port: testPort, method: "POST", path: "/mcp", headers: ["Content-Type": "application/json"], body: callBody)
        assert(httpCall.status == 200, "POST /mcp tools/call returns 200")

        let rebindResp = try await asyncHTTP(port: testPort, method: "GET", path: "/health", host: "evil.example.com")
        assert(rebindResp.status == 403, "DNS rebinding Host rejected with 403")

        // Auth-enabled loopback test
        let authPort: UInt16 = 18474
        let authServer = MCPHTTPServer(port: authPort, requireAuth: true, authToken: "secret-mcp-token", handler: handler)
        let authReady = AtomicFlag()
        authServer.onStateChange = { running, _, _ in
            if running { authReady.set(true) }
        }
        try authServer.start()
        defer { authServer.stop() }
        for _ in 0..<50 {
            if authReady.get() { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        assert(authReady.get(), "Auth MCPHTTPServer ready on 127.0.0.1:\(authPort)")

        let unauth = try await asyncHTTP(port: authPort, method: "POST", path: "/mcp", headers: ["Content-Type": "application/json"], body: initBody)
        assert(unauth.status == 401, "Missing bearer token returns 401")

        let authed = try await asyncHTTP(port: authPort, method: "POST", path: "/mcp", headers: [
            "Content-Type": "application/json",
            "Authorization": "Bearer secret-mcp-token"
        ], body: initBody)
        assert(authed.status == 200, "Valid bearer token returns 200")

        print("Phase 15 MCP Server tests passed")
    }
}
