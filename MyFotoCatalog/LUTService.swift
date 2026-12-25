//
//  LUTService.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage
import CoreGraphics

struct CubeLUT: Equatable {
    let title: String?
    let size: Int
    let is3D: Bool
    let data: [Float] // RGBA interleaved floats
    let domainMin: SIMD3<Float>
    let domainMax: SIMD3<Float>
}

enum LUTError: LocalizedError {
    case invalidHeader
    case unsupportedSize(Int)
    case invalidDataCount(expected: Int, actual: Int)
    case invalidLine(String)

    var errorDescription: String? {
        switch self {
        case .invalidHeader: return "Intestazione file .cube non valida."
        case .unsupportedSize(let s): return "Dimensione LUT non supportata (\(s))."
        case .invalidDataCount(let expected, let actual): return "Dati LUT incompleti: attesi \(expected), trovati \(actual)."
        case .invalidLine(let line): return "Riga .cube non valida: \(line)"
        }
    }
}

enum BuiltInFilmLook: String, CaseIterable, Codable, Identifiable {
    case none = "Nessuno"
    case ricohPositiveFilm = "Ricoh Positive Film"
    case ricohHiContrastBW = "Ricoh Hi-Contrast B&W"
    case kodakPortra400 = "Portra 400"
    case fujiVelvia50 = "Velvia 50"
    case kodakTriX400 = "Tri-X 400"
    case cinematicTealOrange = "Cinematic Teal/Orange"

    var id: String { rawValue }

    func apply(to input: CIImage, intensity: Double) -> CIImage {
        let amt = min(1.0, max(0.0, intensity))
        guard self != .none, amt > 0.001 else { return input }

        let styled: CIImage
        switch self {
        case .none:
            return input
        case .ricohPositiveFilm:
            styled = input
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.18, kCIInputSaturationKey: 1.14, kCIInputBrightnessKey: -0.02])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1.03, y: 0.01, z: -0.01, w: 0),
                    "inputGVector": CIVector(x: 0.0, y: 1.0, z: 0.01, w: 0),
                    "inputBVector": CIVector(x: -0.02, y: 0.02, z: 0.96, w: 0)
                ])
        case .ricohHiContrastBW:
            styled = input
                .applyingFilter("CIColorMonochrome", parameters: [kCIInputColorKey: CIColor(red: 0.98, green: 0.98, blue: 0.98), kCIInputIntensityKey: 1.0])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.42, kCIInputBrightnessKey: -0.04])
        case .kodakPortra400:
            styled = input
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 0.96, kCIInputSaturationKey: 0.95, kCIInputBrightnessKey: 0.03])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1.04, y: 0.02, z: 0.0, w: 0),
                    "inputGVector": CIVector(x: 0.01, y: 1.01, z: 0.0, w: 0),
                    "inputBVector": CIVector(x: -0.02, y: 0.01, z: 0.94, w: 0),
                    "inputBiasVector": CIVector(x: 0.015, y: 0.01, z: 0.005, w: 0)
                ])
        case .fujiVelvia50:
            styled = input
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.24, kCIInputSaturationKey: 1.32, kCIInputBrightnessKey: -0.01])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1.05, y: -0.02, z: 0.0, w: 0),
                    "inputGVector": CIVector(x: 0.0, y: 1.05, z: -0.02, w: 0),
                    "inputBVector": CIVector(x: -0.01, y: 0.0, z: 1.06, w: 0)
                ])
        case .kodakTriX400:
            styled = input
                .applyingFilter("CIColorMonochrome", parameters: [kCIInputColorKey: CIColor(red: 1.0, green: 0.99, blue: 0.97), kCIInputIntensityKey: 1.0])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.28, kCIInputBrightnessKey: 0.01])
        case .cinematicTealOrange:
            styled = input
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.15, kCIInputSaturationKey: 1.06])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1.06, y: 0.03, z: -0.04, w: 0),
                    "inputGVector": CIVector(x: -0.01, y: 1.01, z: 0.03, w: 0),
                    "inputBVector": CIVector(x: -0.05, y: 0.04, z: 1.02, w: 0),
                    "inputBiasVector": CIVector(x: -0.01, y: 0.01, z: 0.025, w: 0)
                ])
        }

        if amt >= 0.999 { return styled }
        return LUTService.blend(base: input, overlay: styled, amount: amt)
    }
}

enum LUTService {
    static func parseCube(_ text: String) throws -> CubeLUT {
        var title: String?
        var size3D: Int?
        var size1D: Int?
        var domainMin = SIMD3<Float>(0, 0, 0)
        var domainMax = SIMD3<Float>(1, 1, 1)
        var rawTriplets: [Float] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }

            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let head = parts.first else { continue }

            switch head.uppercased() {
            case "TITLE":
                title = line.dropFirst(5).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"")))
            case "LUT_3D_SIZE":
                guard parts.count >= 2, let n = Int(parts[1]) else { throw LUTError.invalidHeader }
                guard (2...65).contains(n) else { throw LUTError.unsupportedSize(n) }
                size3D = n
            case "LUT_1D_SIZE":
                guard parts.count >= 2, let n = Int(parts[1]) else { throw LUTError.invalidHeader }
                guard (2...4096).contains(n) else { throw LUTError.unsupportedSize(n) }
                size1D = n
            case "DOMAIN_MIN":
                guard parts.count >= 4, let x = Float(parts[1]), let y = Float(parts[2]), let z = Float(parts[3]) else {
                    throw LUTError.invalidLine(line)
                }
                domainMin = SIMD3<Float>(x, y, z)
            case "DOMAIN_MAX":
                guard parts.count >= 4, let x = Float(parts[1]), let y = Float(parts[2]), let z = Float(parts[3]) else {
                    throw LUTError.invalidLine(line)
                }
                domainMax = SIMD3<Float>(x, y, z)
            default:
                guard parts.count >= 3,
                      let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]),
                      r.isFinite, g.isFinite, b.isFinite else {
                    throw LUTError.invalidLine(line)
                }
                rawTriplets.append(r)
                rawTriplets.append(g)
                rawTriplets.append(b)
                rawTriplets.append(1.0)
            }
        }

        if let n = size3D {
            let expected = n * n * n * 4
            guard rawTriplets.count == expected else {
                throw LUTError.invalidDataCount(expected: n * n * n, actual: rawTriplets.count / 4)
            }
            return CubeLUT(title: title, size: n, is3D: true, data: rawTriplets, domainMin: domainMin, domainMax: domainMax)
        }

        if let n = size1D {
            let expected = n * 4
            guard rawTriplets.count == expected else {
                throw LUTError.invalidDataCount(expected: n, actual: rawTriplets.count / 4)
            }
            return CubeLUT(title: title, size: n, is3D: false, data: rawTriplets, domainMin: domainMin, domainMax: domainMax)
        }

        throw LUTError.invalidHeader
    }

    static func apply(lut: CubeLUT, to input: CIImage, intensity: Double) -> CIImage {
        let amt = min(1.0, max(0.0, intensity))
        guard lut.is3D, amt > 0.001, (2...64).contains(lut.size) || lut.size == 65 else {
            return input
        }
        // CIColorCubeWithColorSpace max dimension is 64 on some systems; skip cleanly if > 64
        guard lut.size <= 64 else { return input }

        let cubeData = lut.data.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return input }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(lut.size, forKey: "inputCubeDimension")
        filter.setValue(cubeData, forKey: "inputCubeData")
        filter.setValue(CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), forKey: "inputColorSpace")
        guard let output = filter.outputImage else { return input }
        return amt >= 0.999 ? output : blend(base: input, overlay: output, amount: amt)
    }

    static func applyGrain(to input: CIImage, amount: Double) -> CIImage {
        let amt = min(1.0, max(0.0, amount))
        guard amt > 0.001, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else {
            return input
        }
        let extent = input.extent
        let grayNoise = noise
            .cropped(to: extent)
            .applyingFilter("CIColorMonochrome", parameters: [kCIInputColorKey: CIColor(red: 0.5, green: 0.5, blue: 0.5), kCIInputIntensityKey: 1.0])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(amt * 0.14))
            ])
        return grayNoise.applyingFilter("CIOverlayBlendMode", parameters: [kCIInputBackgroundImageKey: input]).cropped(to: extent)
    }

    static func applyHalation(to input: CIImage, amount: Double) -> CIImage {
        let amt = min(1.0, max(0.0, amount))
        guard amt > 0.001 else { return input }
        let extent = input.extent
        let redGlow = input
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1.0, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0.15, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0.0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: -0.55, y: -0.55, z: -0.55, w: 0)
            ])
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 8.0 * amt + 2.0])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: CGFloat(amt * 0.65), y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: CGFloat(amt * 0.25), z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ])
            .cropped(to: extent)
        return redGlow.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: input]).cropped(to: extent)
    }

    static func blend(base: CIImage, overlay: CIImage, amount: Double) -> CIImage {
        let clamped = CGFloat(min(1.0, max(0.0, amount)))
        let mask = CIImage(color: CIColor(red: clamped, green: clamped, blue: clamped, alpha: 1.0)).cropped(to: base.extent)
        return overlay.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: base,
            kCIInputMaskImageKey: mask
        ]).cropped(to: base.extent)
    }
}

struct LUTStore {
    let root: URL

    private var directory: URL {
        root.appendingPathComponent(".myfotocatalog/luts", isDirectory: true)
    }

    func availableLUTs() -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension.lowercased() == "cube" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    func save(sourceURL: URL) throws -> String {
        let text = try String(contentsOf: sourceURL, encoding: .utf8)
        _ = try LUTService.parseCube(text)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = sourceURL.deletingPathExtension().lastPathComponent
        let dest = directory.appendingPathComponent(name + ".cube")
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try text.write(to: dest, atomically: true, encoding: .utf8)
        return name
    }

    func load(named name: String) -> CubeLUT? {
        let url = directory.appendingPathComponent(name + ".cube")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return try? LUTService.parseCube(text)
    }
}
