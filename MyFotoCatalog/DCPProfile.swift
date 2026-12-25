//
//  DCPProfile.swift
//  MyFotoCatalog
//

import Foundation

struct DCPProfile: Equatable {
    var profileName: String?
    var uniqueCameraModel: String?
    var calibrationIlluminant1: Int = 17 // Standard Light A (2856K)
    var calibrationIlluminant2: Int = 21 // D65 (6504K)
    var colorMatrix1: [Double] = [1, 0, 0, 0, 1, 0, 0, 0, 1]
    var colorMatrix2: [Double] = [1, 0, 0, 0, 1, 0, 0, 0, 1]
    var forwardMatrix1: [Double]?
    var forwardMatrix2: [Double]?
    var profileToneCurve: [Double]?

    static func kelvin(for illuminant: Int) -> Double {
        switch illuminant {
        case 17: return 2856.0  // Standard A
        case 19: return 5000.0  // D50
        case 20: return 5500.0  // D55
        case 21: return 6504.0  // D65
        case 22: return 7500.0  // D75
        default: return 5500.0
        }
    }

    func interpolatedColorMatrix(forKelvin temp: Double) -> [Double] {
        guard colorMatrix1.count == 9, colorMatrix2.count == 9 else {
            return colorMatrix1.count == 9 ? colorMatrix1 : [1, 0, 0, 0, 1, 0, 0, 0, 1]
        }
        let k1 = Self.kelvin(for: calibrationIlluminant1)
        let k2 = Self.kelvin(for: calibrationIlluminant2)
        let invT = 1.0 / max(1500.0, temp)
        let inv1 = 1.0 / k1
        let inv2 = 1.0 / k2
        let denom = inv2 - inv1
        let t = abs(denom) > 1e-9 ? min(1.0, max(0.0, (invT - inv1) / denom)) : 0.5
        return zip(colorMatrix1, colorMatrix2).map { $0 * (1.0 - t) + $1 * t }
    }

    /// Parses Adobe DNG Camera Profile (.dcp) binary files (TIFF-style with magic 0x4352 / 'CR').
    static func parse(data: Data) throws -> DCPProfile {
        guard data.count >= 8 else { throw RAWDecoderError.invalidHeader }
        let b0 = data[data.startIndex]
        let b1 = data[data.startIndex + 1]
        let isLE: Bool
        if b0 == 0x49 && b1 == 0x49 { isLE = true }
        else if b0 == 0x4D && b1 == 0x4D { isLE = false }
        else { throw RAWDecoderError.invalidHeader }

        func u16(_ offset: Int) -> UInt16? {
            guard offset >= 0, offset + 2 <= data.count else { return nil }
            let a = UInt16(data[data.startIndex + offset])
            let b = UInt16(data[data.startIndex + offset + 1])
            return isLE ? (a | (b << 8)) : ((a << 8) | b)
        }
        func u32(_ offset: Int) -> UInt32? {
            guard offset >= 0, offset + 4 <= data.count else { return nil }
            let a = UInt32(data[data.startIndex + offset])
            let b = UInt32(data[data.startIndex + offset + 1])
            let c = UInt32(data[data.startIndex + offset + 2])
            let d = UInt32(data[data.startIndex + offset + 3])
            return isLE ? (a | (b << 8) | (c << 16) | (d << 24)) : ((a << 24) | (b << 16) | (c << 8) | d)
        }
        func i32(_ offset: Int) -> Int32? {
            guard let v = u32(offset) else { return nil }
            return Int32(bitPattern: v)
        }
        func readASCII(offset: Int, count: Int) -> String? {
            guard offset >= 0, count > 0, offset + count <= data.count else { return nil }
            let slice = data[(data.startIndex + offset)..<(data.startIndex + offset + count)]
            let trimmed = slice.split(separator: 0).first.map(Data.init) ?? Data(slice)
            return String(data: trimmed, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func readSRationals(offset: Int, count: Int) -> [Double] {
            var out: [Double] = []
            for i in 0..<count {
                let base = offset + i * 8
                guard let num = i32(base), let den = i32(base + 4), den != 0 else { continue }
                out.append(Double(num) / Double(den))
            }
            return out
        }

        guard let magic = u16(2) else { throw RAWDecoderError.invalidHeader }
        guard magic == 0x4352 || magic == 42 else { throw RAWDecoderError.unsupportedMagic(magic) }
        guard let ifdOff = u32(4), Int(ifdOff) + 2 <= data.count, let count = u16(Int(ifdOff)) else {
            throw RAWDecoderError.invalidHeader
        }

        var profile = DCPProfile()
        for i in 0..<Int(count) {
            let entryOff = Int(ifdOff) + 2 + i * 12
            guard let tag = u16(entryOff),
                  let nU32 = u32(entryOff + 4),
                  let valOff = u32(entryOff + 8) else { continue }
            let n = Int(nU32)
            switch tag {
            case 0xC614: // UniqueCameraModel
                let off = n <= 4 ? entryOff + 8 : Int(valOff)
                profile.uniqueCameraModel = readASCII(offset: off, count: n)
            case 0xC6F8: // ProfileName
                let off = n <= 4 ? entryOff + 8 : Int(valOff)
                profile.profileName = readASCII(offset: off, count: n)
            case 0xC65A: // CalibrationIlluminant1
                profile.calibrationIlluminant1 = Int(u16(entryOff + 8) ?? 17)
            case 0xC65B: // CalibrationIlluminant2
                profile.calibrationIlluminant2 = Int(u16(entryOff + 8) ?? 21)
            case 0xC621: // ColorMatrix1
                let m = readSRationals(offset: Int(valOff), count: min(n, 9))
                if m.count == 9 { profile.colorMatrix1 = m }
            case 0xC622: // ColorMatrix2
                let m = readSRationals(offset: Int(valOff), count: min(n, 9))
                if m.count == 9 { profile.colorMatrix2 = m }
            case 0xC714: // ForwardMatrix1
                let m = readSRationals(offset: Int(valOff), count: min(n, 9))
                if m.count == 9 { profile.forwardMatrix1 = m }
            case 0xC715: // ForwardMatrix2
                let m = readSRationals(offset: Int(valOff), count: min(n, 9))
                if m.count == 9 { profile.forwardMatrix2 = m }
            default:
                break
            }
        }
        return profile
    }
}

struct DCPStore {
    let root: URL

    private var directory: URL {
        root.appendingPathComponent(".myfotocatalog/dcp", isDirectory: true)
    }

    func availableProfiles() -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension.lowercased() == "dcp" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    func importProfile(from sourceURL: URL) throws -> DCPProfile {
        let data = try Data(contentsOf: sourceURL)
        let profile = try DCPProfile.parse(data: data)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let dest = directory.appendingPathComponent(sourceURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try data.write(to: dest, options: .atomic)
        return profile
    }
}
