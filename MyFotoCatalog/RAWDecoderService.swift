//
//  RAWDecoderService.swift
//  MyFotoCatalog
//

import Foundation
import CoreImage

struct RAWHeaderInfo: Equatable {
    var isLittleEndian: Bool
    var make: String?
    var model: String?
    var compression: Int?
    var blackLevel: Double?
    var whiteLevel: Double?
    var cfaPattern: [UInt8]?
    var asShotNeutral: [Double]?
    var colorMatrix1: [Double]?
    var colorMatrix2: [Double]?
    var forwardMatrix1: [Double]?
    var forwardMatrix2: [Double]?
    var hasSubIFD: Bool = false

    var isNikonD750: Bool {
        (model ?? "").uppercased().contains("D750")
    }

    var isRicohGRIII: Bool {
        let m = (model ?? "").uppercased()
        return m.contains("GR III") || m.contains("GRIII")
    }
}

enum RAWDecoderError: LocalizedError {
    case invalidHeader
    case unsupportedMagic(UInt16)

    var errorDescription: String? {
        switch self {
        case .invalidHeader: return "Header TIFF/RAW non valido o troncato."
        case .unsupportedMagic(let m): return String(format: "Magic TIFF non supportato: 0x%04X", m)
        }
    }
}

enum RAWDecoderService {
    static let rawExtensions: Set<String> = ["nef", "dng", "arw", "cr2", "cr3", "raf", "orf", "rw2", "pef"]

    static func isRAWFile(_ url: URL) -> Bool {
        rawExtensions.contains(url.pathExtension.lowercased())
    }

    /// Livello 1: Fast linear GPU decode via Apple CIRAWFilter (supports Nikon D750 NEF & Ricoh GR III DNG).
    static func decodeLinearCIImage(from url: URL, draftMode: Bool = false) -> CIImage? {
        guard let rawFilter = CIRAWFilter(imageURL: url) else { return nil }
        rawFilter.boostAmount = 0.0
        rawFilter.boostShadowAmount = 0.0
        rawFilter.isDraftModeEnabled = draftMode
        return rawFilter.outputImage
    }

    /// Livello 2: Pure Swift binary TIFF/IFD/SubIFD header parser for Nikon D750 (.NEF) and Ricoh GR III (.DNG).
    static func parseRAWHeader(data: Data) throws -> RAWHeaderInfo {
        guard data.count >= 8 else { throw RAWDecoderError.invalidHeader }
        let b0 = data[data.startIndex]
        let b1 = data[data.startIndex + 1]
        let isLE: Bool
        if b0 == 0x49 && b1 == 0x49 { isLE = true }       // "II"
        else if b0 == 0x4D && b1 == 0x4D { isLE = false } // "MM"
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
        func readRationals(offset: Int, count: Int, signed: Bool) -> [Double] {
            var out: [Double] = []
            for i in 0..<count {
                let base = offset + i * 8
                if signed {
                    guard let num = i32(base), let den = i32(base + 4), den != 0 else { continue }
                    out.append(Double(num) / Double(den))
                } else {
                    guard let num = u32(base), let den = u32(base + 4), den != 0 else { continue }
                    out.append(Double(num) / Double(den))
                }
            }
            return out
        }

        guard let magic = u16(2) else { throw RAWDecoderError.invalidHeader }
        guard magic == 42 else { throw RAWDecoderError.unsupportedMagic(magic) }
        guard let firstIFD = u32(4) else { throw RAWDecoderError.invalidHeader }

        var info = RAWHeaderInfo(isLittleEndian: isLE)
        var visited: Set<Int> = []

        func parseIFD(at offset: Int) {
            guard !visited.contains(offset), offset >= 0, offset + 2 <= data.count else { return }
            visited.insert(offset)
            guard let entryCount = u16(offset) else { return }
            for i in 0..<Int(entryCount) {
                let entryOff = offset + 2 + i * 12
                guard let tag = u16(entryOff),
                      let type = u16(entryOff + 2),
                      let count = u32(entryOff + 4),
                      let valueOrOff = u32(entryOff + 8) else { continue }
                let n = Int(count)

                switch tag {
                case 0x0103: // Compression
                    info.compression = Int(type == 3 ? UInt32(u16(entryOff + 8) ?? 0) : valueOrOff)
                case 0x010F: // Make
                    let off = n <= 4 ? entryOff + 8 : Int(valueOrOff)
                    info.make = readASCII(offset: off, count: n)
                case 0x0110: // Model
                    let off = n <= 4 ? entryOff + 8 : Int(valueOrOff)
                    info.model = readASCII(offset: off, count: n)
                case 0x014A: // SubIFDs
                    info.hasSubIFD = true
                    if n == 1 {
                        parseIFD(at: Int(valueOrOff))
                    } else if n > 1 && Int(valueOrOff) + n * 4 <= data.count {
                        for k in 0..<min(n, 8) {
                            if let subOff = u32(Int(valueOrOff) + k * 4) {
                                parseIFD(at: Int(subOff))
                            }
                        }
                    }
                case 0x828E: // CFAPattern
                    if n <= 4 {
                        info.cfaPattern = (0..<n).map { data[data.startIndex + entryOff + 8 + $0] }
                    } else if Int(valueOrOff) + n <= data.count {
                        info.cfaPattern = Array(data[(data.startIndex + Int(valueOrOff))..<(data.startIndex + Int(valueOrOff) + n)])
                    }
                case 0xC61A: // BlackLevel
                    if type == 5 {
                        info.blackLevel = readRationals(offset: Int(valueOrOff), count: 1, signed: false).first
                    } else {
                        info.blackLevel = Double(type == 3 ? UInt32(u16(entryOff + 8) ?? 0) : valueOrOff)
                    }
                case 0xC61D: // WhiteLevel
                    info.whiteLevel = Double(type == 3 ? UInt32(u16(entryOff + 8) ?? 0) : valueOrOff)
                case 0xC621: // ColorMatrix1
                    info.colorMatrix1 = readRationals(offset: Int(valueOrOff), count: min(n, 9), signed: true)
                case 0xC622: // ColorMatrix2
                    info.colorMatrix2 = readRationals(offset: Int(valueOrOff), count: min(n, 9), signed: true)
                case 0xC628: // AsShotNeutral
                    info.asShotNeutral = readRationals(offset: Int(valueOrOff), count: min(n, 3), signed: false)
                case 0xC714: // ForwardMatrix1
                    info.forwardMatrix1 = readRationals(offset: Int(valueOrOff), count: min(n, 9), signed: true)
                case 0xC715: // ForwardMatrix2
                    info.forwardMatrix2 = readRationals(offset: Int(valueOrOff), count: min(n, 9), signed: true)
                default:
                    break
                }
            }
        }

        parseIFD(at: Int(firstIFD))
        return info
    }
}

struct RAWDiagnosticReport: Equatable {
    let url: URL
    let header: RAWHeaderInfo?
    let metadata: ExtendedPhotoMetadata
    let decodedLinearOK: Bool
    let matchedLens: String?
}

enum RAWDiagnostics {
    static func inspectFolder(_ folderURL: URL) -> [RAWDiagnosticReport] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil) else {
            return []
        }
        return urls.filter { RAWDecoderService.isRAWFile($0) }.map { url in
            let meta = MetadataService().extractExtended(from: url)
            let data = try? Data(contentsOf: url, options: .mappedIfSafe)
            let header = data.flatMap { try? RAWDecoderService.parseRAWHeader(data: $0) }
            let ok = RAWDecoderService.decodeLinearCIImage(from: url, draftMode: true) != nil
            let matched = LensfunDatabase.shared.match(cameraModel: meta.model ?? header?.model, lensModel: meta.lensModel)?.model
            return RAWDiagnosticReport(url: url, header: header, metadata: meta, decodedLinearOK: ok, matchedLens: matched)
        }
    }
}
