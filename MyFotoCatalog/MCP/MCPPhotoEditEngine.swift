//
//  MCPPhotoEditEngine.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

// MARK: - Backend Protocol

@MainActor
protocol MCPCatalogBackend: AnyObject {
    var catalogURL: URL? { get }
    var photos: [PhotoItem] { get }
    var albums: [LibraryAlbum] { get }
    var presets: [AdjustmentPreset] { get }
    var selectedPhotoID: UUID? { get }

    func photoIDs(in album: LibraryAlbum) -> Set<UUID>
    func loadAdjustments(for photo: PhotoItem) throws -> AdjustmentSettings
    func saveAdjustments(_ adjustments: AdjustmentSettings, for photo: PhotoItem) throws
    func selectPhoto(_ photo: PhotoItem)
    func updateClassification(_ photo: PhotoItem, change: ClassificationChange) throws
    func reloadPresets()
}

// MARK: - Headless Backend (for CLI / unit tests)

@MainActor
final class HeadlessCatalogBackend: MCPCatalogBackend {
    let rootURL: URL
    var catalogURL: URL? { rootURL }
    var photos: [PhotoItem] = []
    var albums: [LibraryAlbum] = []
    var presets: [AdjustmentPreset] = []
    var selectedPhotoID: UUID? = nil

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        try rescan()
    }

    func rescan() throws {
        let result = try LibraryScanService().scan(root: rootURL)
        self.photos = result.photos
        self.albums = result.albums
        self.presets = (try? PresetStore(root: rootURL).loadAll()) ?? []
        if let selectedPhotoID, !photos.contains(where: { $0.id == selectedPhotoID }) {
            self.selectedPhotoID = nil
        }
    }

    func photoIDs(in album: LibraryAlbum) -> Set<UUID> {
        (try? LibraryDatabase(root: rootURL).photoIDs(in: album.id)) ?? []
    }

    func loadAdjustments(for photo: PhotoItem) throws -> AdjustmentSettings {
        try CatalogStore(root: rootURL).load(for: photo.url)
    }

    func saveAdjustments(_ adjustments: AdjustmentSettings, for photo: PhotoItem) throws {
        try CatalogStore(root: rootURL).save(adjustments, for: photo.url)
    }

    func selectPhoto(_ photo: PhotoItem) {
        selectedPhotoID = photo.id
    }

    func updateClassification(_ photo: PhotoItem, change: ClassificationChange) throws {
        try LibraryDatabase(root: rootURL).update(id: photo.id, change: change)
        if let idx = photos.firstIndex(where: { $0.id == photo.id }) {
            switch change {
            case .rating(let r): photos[idx].rating = r
            case .flag(let f): photos[idx].flag = f
            case .label(let l): photos[idx].label = l
            }
        }
    }

    func reloadPresets() {
        presets = (try? PresetStore(root: rootURL).loadAll()) ?? []
    }
}

// MARK: - Edit Engine

@MainActor
final class MCPPhotoEditEngine {
    unowned let backend: MCPCatalogBackend

    init(backend: MCPCatalogBackend) {
        self.backend = backend
    }

    private func clamp(_ value: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, value.isFinite ? value : lo))
    }

    private func requireCatalog() throws -> URL {
        guard let url = backend.catalogURL else {
            throw NSError(domain: "MCPPhotoEditEngine", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Nessun catalogo aperto in MyFotoCatalog."
            ])
        }
        return url
    }

    private func resolvePhoto(from args: [String: JSONValue]) throws -> PhotoItem {
        _ = try requireCatalog()
        if let idStr = args["photo_id"]?.stringValue, !idStr.isEmpty {
            guard let uuid = UUID(uuidString: idStr) else {
                throw NSError(domain: "MCPPhotoEditEngine", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "photo_id non è un UUID valido: \(idStr)"
                ])
            }
            guard let match = backend.photos.first(where: { $0.id == uuid }) else {
                throw NSError(domain: "MCPPhotoEditEngine", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Foto non trovata nel catalogo: \(idStr)"
                ])
            }
            return match
        }
        if let filename = args["filename"]?.stringValue, !filename.isEmpty {
            guard let match = backend.photos.first(where: { $0.name == filename }) else {
                throw NSError(domain: "MCPPhotoEditEngine", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Foto non trovata per nome file: \(filename)"
                ])
            }
            return match
        }
        if let selectedID = backend.selectedPhotoID,
           let match = backend.photos.first(where: { $0.id == selectedID }) {
            return match
        }
        throw NSError(domain: "MCPPhotoEditEngine", code: 4, userInfo: [
            NSLocalizedDescriptionKey: "Nessuna foto selezionata e nessun photo_id specificato."
        ])
    }

    private func resolvePhotosForBatch(from args: [String: JSONValue]) throws -> [PhotoItem] {
        _ = try requireCatalog()
        if let idValues = args["photo_ids"]?.arrayValue, !idValues.isEmpty {
            var resolved: [PhotoItem] = []
            for value in idValues {
                guard let idStr = value.stringValue,
                      let uuid = UUID(uuidString: idStr),
                      let match = backend.photos.first(where: { $0.id == uuid }) else {
                    throw NSError(domain: "MCPPhotoEditEngine", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "Foto non trovata in photo_ids: \(value.stringValue ?? "")"
                    ])
                }
                resolved.append(match)
            }
            return resolved
        }
        return [try resolvePhoto(from: args)]
    }

    // MARK: - Resources

    func listResources() -> [MCPResourceDefinition] {
        [
            MCPResourceDefinition(
                uri: "myfotocatalog://catalog/summary",
                name: "Riepilogo Catalogo",
                description: "Percorso catalogo, conteggio foto, album, preset e foto selezionata.",
                mimeType: "application/json"
            ),
            MCPResourceDefinition(
                uri: "myfotocatalog://catalog/photos",
                name: "Elenco Foto",
                description: "Elenco sintetico di tutte le foto indicizzate nel catalogo aperto.",
                mimeType: "application/json"
            )
        ]
    }

    func readResource(uri: String) -> JSONValue? {
        switch uri {
        case "myfotocatalog://catalog/summary":
            guard let catalogURL = backend.catalogURL else {
                return .object(["open": .bool(false)])
            }
            return .object([
                "open": .bool(true),
                "catalogName": .string(catalogURL.lastPathComponent),
                "catalogPath": .string(catalogURL.path),
                "photoCount": .int(backend.photos.count),
                "albumCount": .int(backend.albums.count),
                "presetCount": .int(backend.presets.count),
                "selectedPhotoID": backend.selectedPhotoID.map { .string($0.uuidString) } ?? .null
            ])

        case "myfotocatalog://catalog/photos":
            let items: [JSONValue] = backend.photos.map { photoSummaryJSON($0) }
            return .object([
                "count": .int(items.count),
                "photos": .array(items)
            ])

        default:
            return nil
        }
    }

    // MARK: - Tool Dispatcher

    func callTool(name: String, arguments args: [String: JSONValue]) -> MCPCallToolResult {
        do {
            switch name {
            case "list_photos": return try handleListPhotos(args)
            case "get_photo_info": return try handleGetPhotoInfo(args)
            case "select_photo": return try handleSelectPhoto(args)
            case "get_photo_preview": return try handleGetPhotoPreview(args)
            case "get_photo_scopes": return try handleGetPhotoScopes(args)
            case "set_basic_adjustments": return try handleSetBasicAdjustments(args)
            case "set_white_balance": return try handleSetWhiteBalance(args)
            case "set_hsl_mixer": return try handleSetHSLMixer(args)
            case "set_tone_curve": return try handleSetToneCurve(args)
            case "set_point_color": return try handleSetPointColor(args)
            case "set_color_grading": return try handleSetColorGrading(args)
            case "set_calibration": return try handleSetCalibration(args)
            case "set_lens_and_geometry": return try handleSetLensAndGeometry(args)
            case "set_film_lut_and_profile": return try handleSetFilmLUTAndProfile(args)
            case "set_smart_macros": return try handleSetSmartMacros(args)
            case "manage_masks": return try handleManageMasks(args)
            case "manage_retouch": return try handleManageRetouch(args)
            case "apply_auto_tone": return try handleApplyAutoTone(args)
            case "apply_reference_match": return try handleApplyReferenceMatch(args)
            case "apply_alter_ego_style": return try handleApplyAlterEgoStyle(args)
            case "manage_presets": return try handleManagePresets(args)
            case "set_full_adjustments": return try handleSetFullAdjustments(args)
            case "reset_adjustments": return try handleResetAdjustments(args)
            case "update_classification": return try handleUpdateClassification(args)
            case "export_photo": return try handleExportPhoto(args)
            default:
                return .error("Tool MCP sconosciuto: \(name)")
            }
        } catch {
            return .error(error.localizedDescription)
        }
    }

    // MARK: - Helper Serializers

    private func photoSummaryJSON(_ photo: PhotoItem) -> JSONValue {
        .object([
            "id": .string(photo.id.uuidString),
            "name": .string(photo.name),
            "dateShot": .string(photo.formattedDate),
            "fileSize": .int(Int(min(photo.fileSize, Int64(Int.max)))),
            "cameraMake": photo.cameraMake.map { .string($0) } ?? .null,
            "cameraModel": photo.cameraModel.map { .string($0) } ?? .null,
            "width": photo.width.map { .int($0) } ?? .null,
            "height": photo.height.map { .int($0) } ?? .null,
            "rating": .int(photo.rating),
            "flag": .string(photo.flag.rawValue),
            "label": .string(photo.label.rawValue),
            "selected": .bool(photo.id == backend.selectedPhotoID)
        ])
    }

    private func savedResult(photo: PhotoItem, adjustments: AdjustmentSettings, message: String) throws -> MCPCallToolResult {
        try backend.saveAdjustments(adjustments, for: photo)
        let encoded = try JSONValue.fromEncodable(adjustments)
        return .json(.object([
            "ok": .bool(true),
            "photo_id": .string(photo.id.uuidString),
            "name": .string(photo.name),
            "message": .string(message),
            "adjustments": encoded
        ]))
    }

    private func renderCGImage(for photo: PhotoItem, adjustments: AdjustmentSettings, maxLongEdge: Int) -> CGImage? {
        guard var image = RenderPipeline.shared.render(sourceURL: photo.url, adjustments: adjustments) else {
            return nil
        }
        let extent = image.extent
        let longEdge = max(extent.width, extent.height)
        guard longEdge > 0 else { return nil }
        if longEdge > CGFloat(maxLongEdge) {
            let scale = CGFloat(maxLongEdge) / longEdge
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        return RenderPipeline.shared.context.createCGImage(
            image,
            from: image.extent,
            format: .RGBA8,
            colorSpace: RenderPipeline.shared.defaultOutputColorSpace
        )
    }

    private func encodeJPEG(_ cgImage: CGImage, quality: Double = 0.85) -> Data? {
        let buffer = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return buffer as Data
    }

    private func naturalDimensions(for photo: PhotoItem) -> CGSize {
        if let w = photo.width, let h = photo.height, w > 0, h > 0 {
            return CGSize(width: w, height: h)
        }
        if let src = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
           let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
           w > 0, h > 0 {
            return CGSize(width: w, height: h)
        }
        return CGSize(width: 3, height: 2)
    }

    // MARK: - 1. list_photos

    private func handleListPhotos(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        _ = try requireCatalog()
        var list = backend.photos

        if let albumIDStr = args["album_id"]?.stringValue, !albumIDStr.isEmpty {
            guard let albumUUID = UUID(uuidString: albumIDStr),
                  let album = backend.albums.first(where: { $0.id == albumUUID }) else {
                return .error("Album non trovato: \(albumIDStr)")
            }
            let allowed = backend.photoIDs(in: album)
            list = list.filter { allowed.contains($0.id) }
        }

        if let search = args["search"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !search.isEmpty {
            let needle = search.lowercased()
            list = list.filter {
                $0.name.lowercased().contains(needle) ||
                ($0.cameraMake?.lowercased().contains(needle) ?? false) ||
                ($0.cameraModel?.lowercased().contains(needle) ?? false)
            }
        }

        if let ratingMin = args["rating_min"]?.intValue {
            list = list.filter { $0.rating >= ratingMin }
        }

        if let flagStr = args["flag"]?.stringValue, let flag = PhotoFlag(rawValue: flagStr) {
            list = list.filter { $0.flag == flag }
        }

        if let labelStr = args["label"]?.stringValue, let label = PhotoLabel(rawValue: labelStr) {
            list = list.filter { $0.label == label }
        }

        if let dateShot = args["date_shot"]?.stringValue, !dateShot.isEmpty {
            list = list.filter { $0.formattedDate == dateShot }
        }

        let total = list.count
        let offset = max(0, args["offset"]?.intValue ?? 0)
        let limit = min(500, max(1, args["limit"]?.intValue ?? 50))
        let sliced = offset < total ? Array(list[offset..<min(total, offset + limit)]) : []

        let albumsJSON: [JSONValue] = backend.albums.map {
            .object([
                "id": .string($0.id.uuidString),
                "name": .string($0.name),
                "kind": .string($0.kind)
            ])
        }

        return .json(.object([
            "total": .int(total),
            "offset": .int(offset),
            "limit": .int(limit),
            "selectedPhotoID": backend.selectedPhotoID.map { .string($0.uuidString) } ?? .null,
            "photos": .array(sliced.map { photoSummaryJSON($0) }),
            "albums": .array(albumsJSON)
        ]))
    }

    // MARK: - 2. get_photo_info

    private func handleGetPhotoInfo(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let catalogURL = try requireCatalog()
        let photo = try resolvePhoto(from: args)
        let adjustments = try backend.loadAdjustments(for: photo)
        let encodedAdjustments = try JSONValue.fromEncodable(adjustments)
        let luts = LUTStore(root: catalogURL).availableLUTs()
        let dcps = DCPStore(root: catalogURL).availableProfiles()
        let styles = AlterEgoStore(root: catalogURL).loadAll().map {
            JSONValue.object([
                "id": .string($0.id.uuidString),
                "name": .string($0.name),
                "sampleCount": .int($0.sampleCount)
            ])
        }
        let presets = backend.presets.map {
            JSONValue.object([
                "id": .string($0.id.uuidString),
                "name": .string($0.name)
            ])
        }

        return .json(.object([
            "photo": photoSummaryJSON(photo),
            "path": .string(photo.url.path),
            "hasEdits": .bool(!adjustments.isDefault),
            "adjustments": encodedAdjustments,
            "available": .object([
                "builtInFilmLooks": .array(BuiltInFilmLook.allCases.map { .string($0.rawValue) }),
                "luts": .array(luts.map { .string($0) }),
                "dcpProfiles": .array(dcps.map { .string($0) }),
                "presets": .array(presets),
                "alterEgoStyles": .array(styles)
            ])
        ]))
    }

    // MARK: - 3. select_photo

    private func handleSelectPhoto(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        backend.selectPhoto(photo)
        return .json(.object([
            "ok": .bool(true),
            "selected": photoSummaryJSON(photo)
        ]))
    }

    // MARK: - 4. get_photo_preview

    private func handleGetPhotoPreview(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        let original = args["original"]?.boolValue ?? false
        let maxSize = min(2048, max(256, args["max_size"]?.intValue ?? 1024))
        let adjustments = original ? AdjustmentSettings() : try backend.loadAdjustments(for: photo)

        guard let cgImage = renderCGImage(for: photo, adjustments: adjustments, maxLongEdge: maxSize),
              let jpegData = encodeJPEG(cgImage, quality: 0.85) else {
            return .error("Impossibile renderizzare l'anteprima per \(photo.name).")
        }

        let summaryText: String
        if let (analysis, _) = AutoToneService.analyze(cgImage: cgImage) {
            summaryText = String(
                format: "Anteprima %@ di %@ (%dx%d px, %d byte JPEG) · p50=%.2f · clippedShadows=%.1f%% · clippedHighlights=%.1f%%",
                original ? "originale" : "modificata",
                photo.name,
                cgImage.width,
                cgImage.height,
                jpegData.count,
                analysis.p50,
                analysis.clippedShadows * 100.0,
                analysis.clippedHighlights * 100.0
            )
        } else {
            summaryText = "Anteprima \(original ? "originale" : "modificata") di \(photo.name) (\(cgImage.width)x\(cgImage.height) px, \(jpegData.count) byte JPEG)."
        }

        return MCPCallToolResult(
            content: [
                .image(data: jpegData.base64EncodedString(), mimeType: "image/jpeg"),
                .text(summaryText)
            ],
            isError: false
        )
    }

    // MARK: - 5. get_photo_scopes

    private func handleGetPhotoScopes(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        let original = args["original"]?.boolValue ?? false
        let adjustments = original ? AdjustmentSettings() : try backend.loadAdjustments(for: photo)

        guard let cgImage = renderCGImage(for: photo, adjustments: adjustments, maxLongEdge: 512),
              let (analysis, scene) = AutoToneService.analyze(cgImage: cgImage) else {
            return .error("Impossibile calcolare gli scopes per \(photo.name).")
        }

        let horizon = AutoToneService.detectHorizonAngle(in: photo.url)
        let rgb = computeRGBMeans(cgImage: cgImage)

        return .json(.object([
            "photo_id": .string(photo.id.uuidString),
            "name": .string(photo.name),
            "original": .bool(original),
            "luminance": .object([
                "p05": .double(analysis.p05),
                "p5": .double(analysis.p5),
                "p50": .double(analysis.p50),
                "p95": .double(analysis.p95),
                "p995": .double(analysis.p995),
                "dynamicRange": .double(analysis.dynamicRange)
            ]),
            "meanSaturation": .double(analysis.meanSaturation),
            "skinFraction": .double(analysis.skinFraction),
            "clippedShadows": .double(analysis.clippedShadows),
            "clippedHighlights": .double(analysis.clippedHighlights),
            "clipsShadows": .bool(analysis.clippedShadows > 0.01),
            "clipsHighlights": .bool(analysis.clippedHighlights > 0.01),
            "rgbMeans": .object([
                "red": .double(rgb.r),
                "green": .double(rgb.g),
                "blue": .double(rgb.b)
            ]),
            "scene": .object([
                "isPortrait": .bool(scene.isPortrait),
                "isHighKey": .bool(scene.isHighKey),
                "isLowKey": .bool(scene.isLowKey),
                "isBacklit": .bool(scene.isBacklit)
            ]),
            "horizonAngleDegrees": horizon.map { .double($0) } ?? .null
        ]))
    }

    private func computeRGBMeans(cgImage: CGImage) -> (r: Double, g: Double, b: Double) {
        let maxDim = 128
        let w = max(1, min(maxDim, cgImage.width))
        let h = max(1, min(maxDim, cgImage.height))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (0, 0, 0) }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        let count = Double(w * h)
        var sr = 0.0, sg = 0.0, sb = 0.0
        for i in 0..<(w * h) {
            let off = i * 4
            sr += Double(pixels[off]) / 255.0
            sg += Double(pixels[off + 1]) / 255.0
            sb += Double(pixels[off + 2]) / 255.0
        }
        return (sr / count, sg / count, sb / count)
    }

    // MARK: - 6. set_basic_adjustments

    private func handleSetBasicAdjustments(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        if let v = args["exposure"]?.doubleValue { adj.exposure = clamp(v, -2.0, 2.0) }
        if let v = args["contrast"]?.doubleValue { adj.contrast = clamp(v, 0.5, 1.5) }
        if let v = args["saturationGlobal"]?.doubleValue { adj.saturationGlobal = clamp(v, 0.0, 2.0) }
        if let v = args["highlights"]?.doubleValue { adj.tone.highlights = clamp(v, -1.0, 1.0) }
        if let v = args["shadows"]?.doubleValue { adj.tone.shadows = clamp(v, -1.0, 1.0) }
        if let v = args["whites"]?.doubleValue { adj.tone.whites = clamp(v, -1.0, 1.0) }
        if let v = args["blacks"]?.doubleValue { adj.tone.blacks = clamp(v, -1.0, 1.0) }
        if let v = args["vibrance"]?.doubleValue { adj.tone.vibrance = clamp(v, -1.0, 1.0) }
        if let v = args["dehaze"]?.doubleValue { adj.dehaze = clamp(v, -1.0, 1.0) }
        if let v = args["sharpness"]?.doubleValue { adj.sharpness = clamp(v, 0.0, 100.0) }
        if let v = args["noiseReduction"]?.doubleValue { adj.noiseReduction = clamp(v, 0.0, 1.0) }
        if let v = args["denoiseAIStrength"]?.doubleValue { adj.denoiseAIStrength = clamp(v, 0.0, 1.0) }
        if let v = args["denoiseAIMix"]?.doubleValue { adj.denoiseAIMix = clamp(v, 0.0, 1.0) }

        return try savedResult(photo: photo, adjustments: adj, message: "Regolazioni base aggiornate.")
    }

    // MARK: - 7. set_white_balance

    private func handleSetWhiteBalance(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        let explicitAsShot = args["isAsShot"]?.boolValue
        let hasTemp = args["temperature"]?.doubleValue != nil
        let hasTint = args["tint"]?.doubleValue != nil

        if let v = args["temperature"]?.doubleValue {
            adj.whiteBalance.temperature = clamp(v, 2000.0, 50000.0)
        }
        if let v = args["tint"]?.doubleValue {
            adj.whiteBalance.tint = clamp(v, -150.0, 150.0)
        }
        if let explicitAsShot {
            adj.whiteBalance.isAsShot = explicitAsShot
        } else if hasTemp || hasTint {
            adj.whiteBalance.isAsShot = false
        }

        return try savedResult(photo: photo, adjustments: adj, message: "Bilanciamento del bianco aggiornato.")
    }

    // MARK: - 8. set_hsl_mixer

    private func handleSetHSLMixer(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        func applyFlat(_ key: String, _ target: inout Double) {
            if let v = args[key]?.doubleValue { target = clamp(v, -1.0, 1.0) }
        }

        applyFlat("satRed", &adj.satRed)
        applyFlat("satOrange", &adj.satOrange)
        applyFlat("satYellow", &adj.satYellow)
        applyFlat("satGreen", &adj.satGreen)
        applyFlat("satAqua", &adj.satAqua)
        applyFlat("satBlue", &adj.satBlue)
        applyFlat("satPurple", &adj.satPurple)
        applyFlat("satMagenta", &adj.satMagenta)

        applyFlat("hueRed", &adj.hueRed)
        applyFlat("hueOrange", &adj.hueOrange)
        applyFlat("hueYellow", &adj.hueYellow)
        applyFlat("hueGreen", &adj.hueGreen)
        applyFlat("hueAqua", &adj.hueAqua)
        applyFlat("hueBlue", &adj.hueBlue)
        applyFlat("huePurple", &adj.huePurple)
        applyFlat("hueMagenta", &adj.hueMagenta)

        applyFlat("lumRed", &adj.lumRed)
        applyFlat("lumOrange", &adj.lumOrange)
        applyFlat("lumYellow", &adj.lumYellow)
        applyFlat("lumGreen", &adj.lumGreen)
        applyFlat("lumAqua", &adj.lumAqua)
        applyFlat("lumBlue", &adj.lumBlue)
        applyFlat("lumPurple", &adj.lumPurple)
        applyFlat("lumMagenta", &adj.lumMagenta)

        if let channels = args["channels"]?.objectValue {
            func applyBand(_ name: String, hue: inout Double, sat: inout Double, lum: inout Double) {
                guard let band = channels[name]?.objectValue else { return }
                if let v = band["hue"]?.doubleValue { hue = clamp(v, -1.0, 1.0) }
                if let v = band["saturation"]?.doubleValue { sat = clamp(v, -1.0, 1.0) }
                if let v = band["luminance"]?.doubleValue { lum = clamp(v, -1.0, 1.0) }
            }
            applyBand("red", hue: &adj.hueRed, sat: &adj.satRed, lum: &adj.lumRed)
            applyBand("orange", hue: &adj.hueOrange, sat: &adj.satOrange, lum: &adj.lumOrange)
            applyBand("yellow", hue: &adj.hueYellow, sat: &adj.satYellow, lum: &adj.lumYellow)
            applyBand("green", hue: &adj.hueGreen, sat: &adj.satGreen, lum: &adj.lumGreen)
            applyBand("aqua", hue: &adj.hueAqua, sat: &adj.satAqua, lum: &adj.lumAqua)
            applyBand("blue", hue: &adj.hueBlue, sat: &adj.satBlue, lum: &adj.lumBlue)
            applyBand("purple", hue: &adj.huePurple, sat: &adj.satPurple, lum: &adj.lumPurple)
            applyBand("magenta", hue: &adj.hueMagenta, sat: &adj.satMagenta, lum: &adj.lumMagenta)
        }

        return try savedResult(photo: photo, adjustments: adj, message: "Color Mixer HSL aggiornato.")
    }

    // MARK: - 9. set_tone_curve

    private func handleSetToneCurve(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        if args["reset"]?.boolValue == true {
            adj.toneCurve = ToneCurveSettings()
            return try savedResult(photo: photo, adjustments: adj, message: "Curve tonali ripristinate.")
        }

        func parsePoints(_ key: String) throws -> [CurvePoint]? {
            guard let arr = args[key]?.arrayValue else { return nil }
            guard arr.count >= 2 else {
                throw NSError(domain: "MCPPhotoEditEngine", code: 10, userInfo: [
                    NSLocalizedDescriptionKey: "La curva '\(key)' richiede almeno 2 punti di controllo."
                ])
            }
            var points: [CurvePoint] = []
            for item in arr {
                guard let obj = item.objectValue,
                      let x = obj["x"]?.doubleValue,
                      let y = obj["y"]?.doubleValue else {
                    throw NSError(domain: "MCPPhotoEditEngine", code: 11, userInfo: [
                        NSLocalizedDescriptionKey: "Punto curva non valido in '\(key)'."
                    ])
                }
                points.append(CurvePoint(x: clamp(x, 0.0, 1.0), y: clamp(y, 0.0, 1.0)))
            }
            return points.sorted { $0.x < $1.x }
        }

        if let p = try parsePoints("rgb") { adj.toneCurve.rgb = p }
        if let p = try parsePoints("red") { adj.toneCurve.red = p }
        if let p = try parsePoints("green") { adj.toneCurve.green = p }
        if let p = try parsePoints("blue") { adj.toneCurve.blue = p }

        return try savedResult(photo: photo, adjustments: adj, message: "Curve tonali aggiornate.")
    }

    // MARK: - 10. set_point_color

    private func handleSetPointColor(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        if let v = args["enabled"]?.boolValue { adj.pointColor.enabled = v }
        if let v = args["targetHue"]?.doubleValue { adj.pointColor.targetHue = clamp(v, 0.0, 1.0) }
        if let v = args["targetSat"]?.doubleValue { adj.pointColor.targetSat = clamp(v, 0.0, 1.0) }
        if let v = args["range"]?.doubleValue { adj.pointColor.range = clamp(v, 0.05, 0.5) }
        if let v = args["hueShift"]?.doubleValue { adj.pointColor.hueShift = clamp(v, -0.25, 0.25) }
        if let v = args["satShift"]?.doubleValue { adj.pointColor.satShift = clamp(v, -1.0, 1.0) }
        if let v = args["lumShift"]?.doubleValue { adj.pointColor.lumShift = clamp(v, -1.0, 1.0) }

        return try savedResult(photo: photo, adjustments: adj, message: "Point Color aggiornato.")
    }

    // MARK: - 11. set_color_grading

    private func handleSetColorGrading(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        func applyWheel(_ key: String, _ wheel: inout ColorWheelValue) {
            guard let obj = args[key]?.objectValue else { return }
            if let v = obj["hue"]?.doubleValue { wheel.hue = clamp(v, 0.0, 1.0) }
            if let v = obj["saturation"]?.doubleValue { wheel.saturation = clamp(v, 0.0, 1.0) }
            if let v = obj["luminance"]?.doubleValue { wheel.luminance = clamp(v, -0.5, 0.5) }
        }

        applyWheel("shadows", &adj.colorGrading.shadows)
        applyWheel("midtones", &adj.colorGrading.midtones)
        applyWheel("highlights", &adj.colorGrading.highlights)
        if let v = args["balance"]?.doubleValue { adj.colorGrading.balance = clamp(v, -1.0, 1.0) }

        return try savedResult(photo: photo, adjustments: adj, message: "Color Grading aggiornato.")
    }

    // MARK: - 12. set_calibration

    private func handleSetCalibration(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        if let v = args["shadowTint"]?.doubleValue { adj.calibration.shadowTint = clamp(v, -1.0, 1.0) }
        if let v = args["redHue"]?.doubleValue { adj.calibration.redHue = clamp(v, -1.0, 1.0) }
        if let v = args["redSat"]?.doubleValue { adj.calibration.redSat = clamp(v, -1.0, 1.0) }
        if let v = args["greenHue"]?.doubleValue { adj.calibration.greenHue = clamp(v, -1.0, 1.0) }
        if let v = args["greenSat"]?.doubleValue { adj.calibration.greenSat = clamp(v, -1.0, 1.0) }
        if let v = args["blueHue"]?.doubleValue { adj.calibration.blueHue = clamp(v, -1.0, 1.0) }
        if let v = args["blueSat"]?.doubleValue { adj.calibration.blueSat = clamp(v, -1.0, 1.0) }

        return try savedResult(photo: photo, adjustments: adj, message: "Calibrazione aggiornata.")
    }

    // MARK: - 13. set_lens_and_geometry

    private func handleSetLensAndGeometry(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        if let v = args["lensCorrectionEnabled"]?.boolValue { adj.lensCorrection.enabled = v }
        if let v = args["distortionAmount"]?.doubleValue { adj.lensCorrection.distortionAmount = clamp(v, 0.0, 1.5) }
        if let v = args["vignetteAmount"]?.doubleValue { adj.lensCorrection.vignetteAmount = clamp(v, -1.0, 1.0) }

        if let q = args["quarterTurns"]?.intValue {
            adj.geometry.quarterTurns = ((q % 4) + 4) % 4
        }
        if let delta = args["rotateSteps"]?.intValue {
            adj.geometry.quarterTurns = (((adj.geometry.quarterTurns + delta) % 4) + 4) % 4
        }
        if args["autoStraightenHorizon"]?.boolValue == true {
            if let detected = AutoToneService.detectHorizonAngle(in: photo.url) {
                adj.geometry.straightenAngle = clamp(detected, -45.0, 45.0)
            }
        } else if let angle = args["straightenAngle"]?.doubleValue {
            adj.geometry.straightenAngle = clamp(angle, -45.0, 45.0)
        }
        if let v = args["autoCropEnabled"]?.boolValue { adj.geometry.autoCropEnabled = v }

        if let ratioStr = args["cropAspectRatio"]?.stringValue,
           let ratio = CropAspectRatio(rawValue: ratioStr) {
            if args["applyAspectRatioCrop"]?.boolValue == true {
                adj.updateCropForAspectRatio(ratio, imageSize: naturalDimensions(for: photo))
            } else {
                adj.cropAspectRatio = ratio
            }
        }

        if args["cropX"] != nil || args["cropY"] != nil || args["cropWidth"] != nil || args["cropHeight"] != nil {
            var x = clamp(args["cropX"]?.doubleValue ?? adj.cropX, 0.0, 0.95)
            var y = clamp(args["cropY"]?.doubleValue ?? adj.cropY, 0.0, 0.95)
            let w = clamp(args["cropWidth"]?.doubleValue ?? adj.cropWidth, 0.05, 1.0)
            let h = clamp(args["cropHeight"]?.doubleValue ?? adj.cropHeight, 0.05, 1.0)
            if x + w > 1.0 { x = max(0.0, 1.0 - w) }
            if y + h > 1.0 { y = max(0.0, 1.0 - h) }
            adj.cropX = x
            adj.cropY = y
            adj.cropWidth = min(w, 1.0 - x)
            adj.cropHeight = min(h, 1.0 - y)
        }

        return try savedResult(photo: photo, adjustments: adj, message: "Correzione lente, geometria e ritaglio aggiornati.")
    }

    // MARK: - 14. set_film_lut_and_profile

    private func handleSetFilmLUTAndProfile(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let catalogURL = try requireCatalog()
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        if let lookRaw = args["filmLook"]?.stringValue {
            let trimmed = lookRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == BuiltInFilmLook.none.rawValue || trimmed.lowercased() == "none" {
                adj.filmLook = nil
            } else if let look = BuiltInFilmLook.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                adj.filmLook = look.rawValue
            } else {
                let valid = BuiltInFilmLook.allCases.map(\.rawValue).joined(separator: ", ")
                return .error("Film look non riconosciuto: '\(trimmed)'. Valori validi: \(valid)")
            }
        }

        if let lutRaw = args["lutName"]?.stringValue {
            let trimmed = lutRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                adj.lutName = nil
            } else {
                let available = LUTStore(root: catalogURL).availableLUTs()
                guard available.contains(trimmed) else {
                    return .error("LUT .cube '\(trimmed)' non trovata nel catalogo. Disponibili: \(available.joined(separator: ", "))")
                }
                adj.lutName = trimmed
            }
        }

        if let v = args["lutIntensity"]?.doubleValue { adj.lutIntensity = clamp(v, 0.0, 1.0) }
        if let v = args["grainAmount"]?.doubleValue { adj.grainAmount = clamp(v, 0.0, 1.0) }
        if let v = args["halationAmount"]?.doubleValue { adj.halationAmount = clamp(v, 0.0, 1.0) }

        if let dcpRaw = args["dcpProfileName"]?.stringValue {
            let trimmed = dcpRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                adj.dcpProfileName = nil
            } else {
                let available = DCPStore(root: catalogURL).availableProfiles()
                guard available.contains(trimmed) else {
                    return .error("Profilo DCP '\(trimmed)' non trovato nel catalogo. Disponibili: \(available.joined(separator: ", "))")
                }
                adj.dcpProfileName = trimmed
            }
        }

        return try savedResult(photo: photo, adjustments: adj, message: "Film look, LUT e profilo DCP aggiornati.")
    }

    // MARK: - 15. set_smart_macros

    private func handleSetSmartMacros(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)

        var macros = adj.smartMacros
        if let v = args["balance"]?.doubleValue { macros.balance = clamp(v, -1.0, 1.0) }
        if let v = args["atmosphere"]?.doubleValue { macros.atmosphere = clamp(v, -1.0, 1.0) }
        if let v = args["color"]?.doubleValue { macros.color = clamp(v, -1.0, 1.0) }
        if let v = args["presence"]?.doubleValue { macros.presence = clamp(v, -1.0, 1.0) }

        if args["bakeIntoSliders"]?.boolValue == true {
            adj = SmartEditService.applyMacros(macros, to: adj)
            adj.smartMacros = SmartMacroSettings()
            return try savedResult(photo: photo, adjustments: adj, message: "Smart macros consolidate negli slider base.")
        } else {
            adj.smartMacros = macros
            return try savedResult(photo: photo, adjustments: adj, message: "Smart macros aggiornate.")
        }
    }

    // MARK: - 16. manage_masks

    private func parseMaskKind(_ raw: String) -> MaskComponentKind? {
        if let exact = MaskComponentKind(rawValue: raw) { return exact }
        switch raw.lowercased() {
        case "subject": return .subject
        case "background": return .background
        case "person": return .person
        case "sky": return .sky
        case "faceparts", "face_parts", "face": return .faceParts
        case "samclick", "sam_click", "sam": return .samClick
        case "lineargradient", "linear_gradient": return .linearGradient
        case "radialgradient", "radial_gradient": return .radialGradient
        case "luminancerange", "luminance_range": return .luminanceRange
        case "colorrange", "color_range": return .colorRange
        case "depthrange", "depth_range": return .depthRange
        case "brush": return .brush
        default: return nil
        }
    }

    private func parseMaskOp(_ raw: String) -> MaskBooleanOp? {
        if let exact = MaskBooleanOp(rawValue: raw) { return exact }
        switch raw.lowercased() {
        case "add": return .add
        case "subtract": return .subtract
        case "intersect": return .intersect
        default: return nil
        }
    }

    private func applyLocalAdjustments(_ dict: [String: JSONValue], to target: inout LocalAdjustments) {
        if let v = dict["exposure"]?.doubleValue { target.exposure = clamp(v, -2.0, 2.0) }
        if let v = dict["contrast"]?.doubleValue { target.contrast = clamp(v, 0.5, 1.5) }
        if let v = dict["shadows"]?.doubleValue { target.shadows = clamp(v, -1.0, 1.0) }
        if let v = dict["highlights"]?.doubleValue { target.highlights = clamp(v, -1.0, 1.0) }
        if let v = dict["saturation"]?.doubleValue { target.saturation = clamp(v, 0.0, 2.0) }
        if let v = dict["sharpness"]?.doubleValue { target.sharpness = clamp(v, 0.0, 100.0) }
        if let v = dict["dehaze"]?.doubleValue { target.dehaze = clamp(v, -1.0, 1.0) }
    }

    private func buildMaskComponent(from args: [String: JSONValue]) throws -> MaskComponent {
        guard let kindRaw = args["kind"]?.stringValue,
              let kind = parseMaskKind(kindRaw) else {
            throw NSError(domain: "MCPPhotoEditEngine", code: 20, userInfo: [
                NSLocalizedDescriptionKey: "Tipo componente maschera mancante o non valido."
            ])
        }
        var comp = MaskComponent(kind: kind)
        if let opRaw = args["operation"]?.stringValue, let op = parseMaskOp(opRaw) {
            comp.operation = op
        }
        if let v = args["inverted"]?.boolValue { comp.inverted = v }
        if let v = args["startX"]?.doubleValue { comp.startX = clamp(v, 0.0, 1.0) }
        if let v = args["startY"]?.doubleValue { comp.startY = clamp(v, 0.0, 1.0) }
        if let v = args["endX"]?.doubleValue { comp.endX = clamp(v, 0.0, 1.0) }
        if let v = args["endY"]?.doubleValue { comp.endY = clamp(v, 0.0, 1.0) }
        if let v = args["radius"]?.doubleValue { comp.radius = clamp(v, 0.01, 1.0) }
        if let v = args["rangeMin"]?.doubleValue { comp.rangeMin = clamp(v, 0.0, 1.0) }
        if let v = args["rangeMax"]?.doubleValue { comp.rangeMax = clamp(v, 0.0, 1.0) }
        if let v = args["feather"]?.doubleValue { comp.feather = clamp(v, 0.0, 1.0) }
        return comp
    }

    private func handleManageMasks(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)
        guard let action = args["action"]?.stringValue else {
            return .error("Parametro 'action' richiesto per manage_masks.")
        }

        switch action {
        case "list":
            return .json(.object([
                "photo_id": .string(photo.id.uuidString),
                "count": .int(adj.masks.count),
                "masks": try JSONValue.fromEncodable(adj.masks)
            ]))

        case "add_layer":
            var components: [MaskComponent] = []
            if args["kind"]?.stringValue != nil {
                components.append(try buildMaskComponent(from: args))
            }
            var local = LocalAdjustments()
            if let localDict = args["adjustments"]?.objectValue {
                applyLocalAdjustments(localDict, to: &local)
            }
            let name = args["name"]?.stringValue ?? "Maschera \(adj.masks.count + 1)"
            let layer = MaskLayer(
                name: name,
                enabled: args["enabled"]?.boolValue ?? true,
                inverted: args["inverted"]?.boolValue ?? false,
                opacity: clamp(args["opacity"]?.doubleValue ?? 1.0, 0.0, 1.0),
                components: components,
                adjustments: local
            )
            adj.masks.append(layer)
            try backend.saveAdjustments(adj, for: photo)
            return .json(.object([
                "ok": .bool(true),
                "layer_id": .string(layer.id.uuidString),
                "masks": try JSONValue.fromEncodable(adj.masks)
            ]))

        case "update_layer":
            guard let idStr = args["layer_id"]?.stringValue,
                  let uuid = UUID(uuidString: idStr),
                  let idx = adj.masks.firstIndex(where: { $0.id == uuid }) else {
                return .error("Livello maschera non trovato.")
            }
            if let v = args["name"]?.stringValue { adj.masks[idx].name = v }
            if let v = args["enabled"]?.boolValue { adj.masks[idx].enabled = v }
            if let v = args["inverted"]?.boolValue { adj.masks[idx].inverted = v }
            if let v = args["opacity"]?.doubleValue { adj.masks[idx].opacity = clamp(v, 0.0, 1.0) }
            if let localDict = args["adjustments"]?.objectValue {
                applyLocalAdjustments(localDict, to: &adj.masks[idx].adjustments)
            }
            try backend.saveAdjustments(adj, for: photo)
            return .json(.object([
                "ok": .bool(true),
                "layer": try JSONValue.fromEncodable(adj.masks[idx])
            ]))

        case "remove_layer":
            guard let idStr = args["layer_id"]?.stringValue,
                  let uuid = UUID(uuidString: idStr) else {
                return .error("layer_id non valido.")
            }
            let before = adj.masks.count
            adj.masks.removeAll { $0.id == uuid }
            guard adj.masks.count < before else {
                return .error("Livello maschera non trovato: \(idStr)")
            }
            return try savedResult(photo: photo, adjustments: adj, message: "Livello maschera rimosso.")

        case "add_component":
            guard let idStr = args["layer_id"]?.stringValue,
                  let uuid = UUID(uuidString: idStr),
                  let idx = adj.masks.firstIndex(where: { $0.id == uuid }) else {
                return .error("Livello maschera non trovato.")
            }
            let comp = try buildMaskComponent(from: args)
            adj.masks[idx].components.append(comp)
            try backend.saveAdjustments(adj, for: photo)
            return .json(.object([
                "ok": .bool(true),
                "component_id": .string(comp.id.uuidString),
                "layer": try JSONValue.fromEncodable(adj.masks[idx])
            ]))

        case "remove_component":
            guard let idStr = args["layer_id"]?.stringValue,
                  let uuid = UUID(uuidString: idStr),
                  let idx = adj.masks.firstIndex(where: { $0.id == uuid }),
                  let compStr = args["component_id"]?.stringValue,
                  let compUUID = UUID(uuidString: compStr) else {
                return .error("layer_id o component_id non valido.")
            }
            let before = adj.masks[idx].components.count
            adj.masks[idx].components.removeAll { $0.id == compUUID }
            guard adj.masks[idx].components.count < before else {
                return .error("Componente maschera non trovato: \(compStr)")
            }
            try backend.saveAdjustments(adj, for: photo)
            return .json(.object([
                "ok": .bool(true),
                "layer": try JSONValue.fromEncodable(adj.masks[idx])
            ]))

        case "clear_all":
            adj.masks.removeAll()
            return try savedResult(photo: photo, adjustments: adj, message: "Tutte le maschere rimosse.")

        default:
            return .error("Azione manage_masks non valida: \(action)")
        }
    }

    // MARK: - 17. manage_retouch

    private func parseRetouchKind(_ raw: String) -> RetouchKind? {
        if let exact = RetouchKind(rawValue: raw) { return exact }
        switch raw.lowercased() {
        case "heal": return .heal
        case "clone": return .clone
        case "contentaware", "content_aware", "content-aware": return .contentAware
        default: return nil
        }
    }

    private func handleManageRetouch(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)
        guard let action = args["action"]?.stringValue else {
            return .error("Parametro 'action' richiesto per manage_retouch.")
        }

        switch action {
        case "list":
            return .json(.object([
                "photo_id": .string(photo.id.uuidString),
                "count": .int(adj.retouchOperations.count),
                "retouchOperations": try JSONValue.fromEncodable(adj.retouchOperations)
            ]))

        case "add":
            guard let kindRaw = args["kind"]?.stringValue,
                  let kind = parseRetouchKind(kindRaw) else {
                return .error("Parametro 'kind' mancante o non valido (heal, clone, contentAware).")
            }
            let x = clamp(args["x"]?.doubleValue ?? 0.5, 0.0, 1.0)
            let y = clamp(args["y"]?.doubleValue ?? 0.5, 0.0, 1.0)
            let sx = clamp(args["sourceX"]?.doubleValue ?? clamp(x + 0.08, 0.0, 1.0), 0.0, 1.0)
            let sy = clamp(args["sourceY"]?.doubleValue ?? y, 0.0, 1.0)
            let op = RetouchOperation(
                kind: kind,
                x: x,
                y: y,
                sourceX: sx,
                sourceY: sy,
                radius: clamp(args["radius"]?.doubleValue ?? 0.04, 0.002, 0.5),
                feather: clamp(args["feather"]?.doubleValue ?? 0.35, 0.0, 1.0),
                opacity: clamp(args["opacity"]?.doubleValue ?? 1.0, 0.0, 1.0)
            )
            adj.retouchOperations.append(op)
            try backend.saveAdjustments(adj, for: photo)
            return .json(.object([
                "ok": .bool(true),
                "operation_id": .string(op.id.uuidString),
                "retouchOperations": try JSONValue.fromEncodable(adj.retouchOperations)
            ]))

        case "update":
            guard let idStr = args["operation_id"]?.stringValue,
                  let uuid = UUID(uuidString: idStr),
                  let idx = adj.retouchOperations.firstIndex(where: { $0.id == uuid }) else {
                return .error("Operazione di ritocco non trovata.")
            }
            if let k = args["kind"]?.stringValue, let kind = parseRetouchKind(k) { adj.retouchOperations[idx].kind = kind }
            if let v = args["x"]?.doubleValue { adj.retouchOperations[idx].x = clamp(v, 0.0, 1.0) }
            if let v = args["y"]?.doubleValue { adj.retouchOperations[idx].y = clamp(v, 0.0, 1.0) }
            if let v = args["sourceX"]?.doubleValue { adj.retouchOperations[idx].sourceX = clamp(v, 0.0, 1.0) }
            if let v = args["sourceY"]?.doubleValue { adj.retouchOperations[idx].sourceY = clamp(v, 0.0, 1.0) }
            if let v = args["radius"]?.doubleValue { adj.retouchOperations[idx].radius = clamp(v, 0.002, 0.5) }
            if let v = args["feather"]?.doubleValue { adj.retouchOperations[idx].feather = clamp(v, 0.0, 1.0) }
            if let v = args["opacity"]?.doubleValue { adj.retouchOperations[idx].opacity = clamp(v, 0.0, 1.0) }
            try backend.saveAdjustments(adj, for: photo)
            return .json(.object([
                "ok": .bool(true),
                "operation": try JSONValue.fromEncodable(adj.retouchOperations[idx])
            ]))

        case "remove":
            guard let idStr = args["operation_id"]?.stringValue,
                  let uuid = UUID(uuidString: idStr) else {
                return .error("operation_id non valido.")
            }
            let before = adj.retouchOperations.count
            adj.retouchOperations.removeAll { $0.id == uuid }
            guard adj.retouchOperations.count < before else {
                return .error("Operazione di ritocco non trovata: \(idStr)")
            }
            return try savedResult(photo: photo, adjustments: adj, message: "Operazione di ritocco rimossa.")

        case "clear_all":
            adj.retouchOperations.removeAll()
            return try savedResult(photo: photo, adjustments: adj, message: "Tutte le operazioni di ritocco rimosse.")

        default:
            return .error("Azione manage_retouch non valida: \(action)")
        }
    }

    // MARK: - 18. apply_auto_tone

    private func parseAutoStyle(_ raw: String?) -> AutoStylePreset {
        guard let raw else { return .natural }
        switch raw.lowercased() {
        case "dynamic", "dinamico": return .dynamic
        case "editorial", "editoriale": return .editorial
        default: return .natural
        }
    }

    private func handleApplyAutoTone(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        let base = try backend.loadAdjustments(for: photo)
        let proposals = AutoToneService.generateThreeProposals(imageURL: photo.url, base: base)
        guard !proposals.isEmpty else {
            return .error("Impossibile calcolare le proposte Auto Tone per \(photo.name).")
        }

        if args["preview_all"]?.boolValue == true {
            let encoded: [JSONValue] = try proposals.map { prop in
                .object([
                    "style": .string(prop.preset.rawValue),
                    "title": .string(prop.title),
                    "subtitle": .string(prop.subtitle),
                    "summaryTags": .array(prop.summaryTags.map { .string($0) }),
                    "adjustments": try JSONValue.fromEncodable(prop.adjustments)
                ])
            }
            return .json(.object([
                "photo_id": .string(photo.id.uuidString),
                "preview_only": .bool(true),
                "proposals": .array(encoded)
            ]))
        }

        let targetStyle = parseAutoStyle(args["style"]?.stringValue)
        guard let selected = proposals.first(where: { $0.preset == targetStyle }) ?? proposals.first else {
            return .error("Proposta Auto Tone non trovata.")
        }
        return try savedResult(
            photo: photo,
            adjustments: selected.adjustments,
            message: "Auto Tone '\(selected.preset.rawValue)' applicato."
        )
    }

    // MARK: - 19. apply_reference_match

    private func handleApplyReferenceMatch(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        guard let refIDStr = args["reference_photo_id"]?.stringValue,
              let refUUID = UUID(uuidString: refIDStr),
              let refPhoto = backend.photos.first(where: { $0.id == refUUID }) else {
            return .error("reference_photo_id mancante o non trovato nel catalogo.")
        }
        let intensity = clamp(args["intensity"]?.doubleValue ?? 0.8, 0.0, 1.0)
        let base = try backend.loadAdjustments(for: photo)
        guard let matched = ReferenceMatchService.match(
            sourceURL: photo.url,
            referenceURL: refPhoto.url,
            intensity: intensity,
            base: base
        ) else {
            return .error("Impossibile eseguire Reference Match tra \(photo.name) e \(refPhoto.name).")
        }
        return try savedResult(
            photo: photo,
            adjustments: matched,
            message: "Reference Match applicato rispetto a \(refPhoto.name) (intensità \(Int((intensity * 100).rounded()))%)."
        )
    }

    // MARK: - 20. apply_alter_ego_style

    private func handleApplyAlterEgoStyle(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let catalogURL = try requireCatalog()
        let store = AlterEgoStore(root: catalogURL)
        let styles = store.loadAll()

        guard let action = args["action"]?.stringValue else {
            return .error("Parametro 'action' richiesto per apply_alter_ego_style.")
        }

        switch action {
        case "list":
            return .json(.object([
                "count": .int(styles.count),
                "styles": try JSONValue.fromEncodable(styles)
            ]))

        case "apply":
            let photo = try resolvePhoto(from: args)
            let chosen: AlterEgoStyle?
            if let idStr = args["style_id"]?.stringValue, let uuid = UUID(uuidString: idStr) {
                chosen = styles.first { $0.id == uuid }
            } else if let name = args["style_name"]?.stringValue {
                chosen = styles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            } else {
                chosen = nil
            }
            guard let style = chosen else {
                return .error("Stile Alter-Ego non trovato.")
            }
            guard let cgImage = renderCGImage(for: photo, adjustments: AdjustmentSettings(), maxLongEdge: 256),
                  let (analysis, _) = AutoToneService.analyze(cgImage: cgImage) else {
                return .error("Impossibile analizzare l'immagine per Alter-Ego.")
            }
            let base = try backend.loadAdjustments(for: photo)
            let predicted = AlterEgoService.predict(features: .from(analysis: analysis), style: style, base: base)
            return try savedResult(photo: photo, adjustments: predicted, message: "Stile Alter-Ego '\(style.name)' applicato.")

        default:
            return .error("Azione apply_alter_ego_style non valida: \(action)")
        }
    }

    // MARK: - 21. manage_presets

    private func parsePresetGroups(_ arr: [JSONValue]?) -> PresetGroups {
        guard let arr, !arr.isEmpty else { return .defaultDevelop }
        var groups: PresetGroups = []
        for item in arr {
            switch item.stringValue?.lowercased() {
            case "tone": groups.insert(.tone)
            case "color": groups.insert(.color)
            case "detail": groups.insert(.detail)
            case "crop": groups.insert(.crop)
            default: break
            }
        }
        return groups.isEmpty ? .defaultDevelop : groups
    }

    private func handleManagePresets(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let catalogURL = try requireCatalog()
        let store = PresetStore(root: catalogURL)
        guard let action = args["action"]?.stringValue else {
            return .error("Parametro 'action' richiesto per manage_presets.")
        }

        switch action {
        case "list":
            let all = try store.loadAll()
            return .json(.object([
                "count": .int(all.count),
                "presets": try JSONValue.fromEncodable(all)
            ]))

        case "save_from_photo":
            let photo = try resolvePhoto(from: args)
            guard let name = args["preset_name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else {
                return .error("Parametro 'preset_name' richiesto per save_from_photo.")
            }
            let adj = try backend.loadAdjustments(for: photo)
            let preset = AdjustmentPreset(name: name, adjustments: adj)
            try store.save(preset)
            backend.reloadPresets()
            return .json(.object([
                "ok": .bool(true),
                "preset": try JSONValue.fromEncodable(preset)
            ]))

        case "apply":
            let all = try store.loadAll()
            let chosen: AdjustmentPreset?
            if let idStr = args["preset_id"]?.stringValue, let uuid = UUID(uuidString: idStr) {
                chosen = all.first { $0.id == uuid }
            } else if let name = args["preset_name"]?.stringValue {
                chosen = all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            } else {
                chosen = nil
            }
            guard let preset = chosen else {
                return .error("Preset non trovato.")
            }
            let groups = parsePresetGroups(args["groups"]?.arrayValue)
            let targets = try resolvePhotosForBatch(from: args)
            for target in targets {
                let current = try backend.loadAdjustments(for: target)
                let updated = current.applying(preset.adjustments, groups: groups)
                try backend.saveAdjustments(updated, for: target)
            }
            return .json(.object([
                "ok": .bool(true),
                "preset_id": .string(preset.id.uuidString),
                "preset_name": .string(preset.name),
                "applied_count": .int(targets.count)
            ]))

        case "delete":
            let all = try store.loadAll()
            let chosen: AdjustmentPreset?
            if let idStr = args["preset_id"]?.stringValue, let uuid = UUID(uuidString: idStr) {
                chosen = all.first { $0.id == uuid }
            } else if let name = args["preset_name"]?.stringValue {
                chosen = all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            } else {
                chosen = nil
            }
            guard let preset = chosen else {
                return .error("Preset non trovato.")
            }
            try store.delete(id: preset.id)
            backend.reloadPresets()
            return .json(.object([
                "ok": .bool(true),
                "deleted_id": .string(preset.id.uuidString)
            ]))

        default:
            return .error("Azione manage_presets non valida: \(action)")
        }
    }

    // MARK: - 22. set_full_adjustments

    private func handleSetFullAdjustments(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        guard let overlay = args["adjustments"], case .object = overlay else {
            return .error("Parametro oggetto 'adjustments' richiesto.")
        }
        let merge = args["merge"]?.boolValue ?? true
        let finalJSON: JSONValue
        if merge {
            let current = try backend.loadAdjustments(for: photo)
            let currentJSON = try JSONValue.fromEncodable(current)
            finalJSON = JSONValue.deepMerge(base: currentJSON, overlay: overlay)
        } else {
            finalJSON = overlay
        }
        let updated = try finalJSON.decode(AdjustmentSettings.self)
        return try savedResult(photo: photo, adjustments: updated, message: merge ? "AdjustmentSettings aggiornato (deep-merge)." : "AdjustmentSettings sostituito.")
    }

    // MARK: - 23. reset_adjustments

    private func handleResetAdjustments(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let photo = try resolvePhoto(from: args)
        var adj = try backend.loadAdjustments(for: photo)
        let sections = args["sections"]?.arrayValue?.compactMap { $0.stringValue?.lowercased() } ?? ["all"]
        let def = AdjustmentSettings()

        if sections.contains("all") {
            adj.reset()
            return try savedResult(photo: photo, adjustments: adj, message: "Tutte le modifiche azzerate.")
        }

        for section in sections {
            switch section {
            case "tone":
                adj.exposure = def.exposure
                adj.contrast = def.contrast
                adj.saturationGlobal = def.saturationGlobal
                adj.tone = def.tone
                adj.dehaze = def.dehaze
                adj.sharpness = def.sharpness
            case "white_balance":
                adj.whiteBalance = def.whiteBalance
            case "hsl":
                adj.satRed = 0; adj.satOrange = 0; adj.satYellow = 0; adj.satGreen = 0
                adj.satAqua = 0; adj.satBlue = 0; adj.satPurple = 0; adj.satMagenta = 0
                adj.hueRed = 0; adj.hueOrange = 0; adj.hueYellow = 0; adj.hueGreen = 0
                adj.hueAqua = 0; adj.hueBlue = 0; adj.huePurple = 0; adj.hueMagenta = 0
                adj.lumRed = 0; adj.lumOrange = 0; adj.lumYellow = 0; adj.lumGreen = 0
                adj.lumAqua = 0; adj.lumBlue = 0; adj.lumPurple = 0; adj.lumMagenta = 0
            case "tone_curve":
                adj.toneCurve = def.toneCurve
            case "point_color":
                adj.pointColor = def.pointColor
            case "color_grading":
                adj.colorGrading = def.colorGrading
            case "calibration":
                adj.calibration = def.calibration
            case "lens":
                adj.lensCorrection = def.lensCorrection
            case "geometry":
                adj.geometry = def.geometry
            case "crop":
                adj.cropX = 0; adj.cropY = 0; adj.cropWidth = 1; adj.cropHeight = 1
                adj.cropAspectRatio = .free
            case "look":
                adj.filmLook = nil; adj.lutName = nil; adj.lutIntensity = 1.0
                adj.grainAmount = 0; adj.halationAmount = 0; adj.dcpProfileName = nil
            case "masks":
                adj.masks = []
            case "retouch":
                adj.retouchOperations = []
            case "denoise":
                adj.noiseReduction = 0; adj.denoiseAIStrength = 0; adj.denoiseAIMix = 1.0
            case "smart_macros":
                adj.smartMacros = SmartMacroSettings()
            default:
                break
            }
        }

        return try savedResult(photo: photo, adjustments: adj, message: "Sezioni ripristinate: \(sections.joined(separator: ", ")).")
    }

    // MARK: - 24. update_classification

    private func handleUpdateClassification(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let targets = try resolvePhotosForBatch(from: args)
        var appliedChanges: [String] = []

        for photo in targets {
            if let r = args["rating"]?.intValue {
                let clamped = max(0, min(5, r))
                try backend.updateClassification(photo, change: .rating(clamped))
                if !appliedChanges.contains("rating") { appliedChanges.append("rating") }
            }
            if let flagRaw = args["flag"]?.stringValue, let flag = PhotoFlag(rawValue: flagRaw) {
                try backend.updateClassification(photo, change: .flag(flag))
                if !appliedChanges.contains("flag") { appliedChanges.append("flag") }
            }
            if let labelRaw = args["label"]?.stringValue, let label = PhotoLabel(rawValue: labelRaw) {
                try backend.updateClassification(photo, change: .label(label))
                if !appliedChanges.contains("label") { appliedChanges.append("label") }
            }
        }

        return .json(.object([
            "ok": .bool(true),
            "updated_count": .int(targets.count),
            "changes": .array(appliedChanges.map { .string($0) })
        ]))
    }

    // MARK: - 25. export_photo

    private func handleExportPhoto(_ args: [String: JSONValue]) throws -> MCPCallToolResult {
        let catalogURL = try requireCatalog()
        let photo = try resolvePhoto(from: args)
        let adj = try backend.loadAdjustments(for: photo)

        var options = ExportOptions()
        if let f = args["format"]?.stringValue, let format = ExportFormat(rawValue: f.uppercased()) {
            options.format = format
        }
        if let q = args["quality"]?.doubleValue { options.quality = clamp(q, 0.1, 1.0) }
        if let b = args["bitDepth16"]?.boolValue { options.bitDepth16 = b }
        if let cs = args["colorSpace"]?.stringValue, let colorSpace = ExportColorSpace(rawValue: cs) {
            options.colorSpace = colorSpace
        }
        if let edge = args["maxLongEdge"]?.intValue, edge > 0 { options.maxLongEdge = edge }
        if let bp = args["borderPercent"]?.doubleValue { options.borderPercent = clamp(bp, 0.0, 20.0) }
        if let bw = args["borderWhite"]?.boolValue { options.borderWhite = bw }
        if let pm = args["preserveMetadata"]?.boolValue { options.preserveMetadata = pm }
        if let pat = args["filenamePattern"]?.stringValue, !pat.isEmpty { options.filenamePattern = pat }

        // Sandbox-safe subfolder strictly inside the catalog root
        let rawSubfolder = (args["subfolder"]?.stringValue ?? "Exports").trimmingCharacters(in: .whitespacesAndNewlines)
        let safeSubfolder = rawSubfolder.isEmpty ? "Exports" : rawSubfolder
        let rootStd = catalogURL.standardizedFileURL.path
        let exportDir = catalogURL.appendingPathComponent(safeSubfolder, isDirectory: true).standardizedFileURL
        guard exportDir.path == rootStd || exportDir.path.hasPrefix(rootStd + "/") else {
            return .error("La sottocartella di esportazione deve trovarsi all'interno del catalogo.")
        }
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)

        let baseFilename = ExportOptions.resolvedFilename(
            pattern: options.filenamePattern,
            photoName: photo.name,
            dateString: photo.formattedDate,
            index: 0,
            ext: options.format.fileExtension
        )
        var targetURL = exportDir.appendingPathComponent(baseFilename)
        if FileManager.default.fileExists(atPath: targetURL.path) {
            let stem = targetURL.deletingPathExtension().lastPathComponent
            let ext = targetURL.pathExtension
            var counter = 1
            repeat {
                let candidate = ext.isEmpty ? "\(stem)_\(counter)" : "\(stem)_\(counter).\(ext)"
                targetURL = exportDir.appendingPathComponent(candidate)
                counter += 1
            } while FileManager.default.fileExists(atPath: targetURL.path)
        }

        let success = ExportService().export(
            sourceURL: photo.url,
            targetURL: targetURL,
            adjustments: adj,
            options: options,
            rating: photo.rating,
            flag: photo.flag
        )
        guard success else {
            return .error("Esportazione fallita per \(photo.name).")
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: targetURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        return .json(.object([
            "ok": .bool(true),
            "photo_id": .string(photo.id.uuidString),
            "exported_path": .string(targetURL.path),
            "filename": .string(targetURL.lastPathComponent),
            "format": .string(options.format.rawValue),
            "fileSize": .int(Int(min(fileSize, Int64(Int.max))))
        ]))
    }
}
