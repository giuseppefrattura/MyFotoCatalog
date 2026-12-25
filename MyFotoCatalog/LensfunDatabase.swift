//
//  LensfunDatabase.swift
//  MyFotoCatalog
//

import Foundation

enum LensDistortionModel: String, Equatable {
    case ptlens
    case poly3
    case poly5
}

struct LensDistortionCalibration: Equatable {
    let focal: Double
    let model: LensDistortionModel
    let a: Double
    let b: Double
    let c: Double
    let k1: Double
    let k2: Double
}

struct LensProfile: Equatable, Identifiable {
    var id: String { "\(maker)::\(model)" }
    let maker: String
    let model: String
    let mount: String?
    let cropFactor: Double
    let distortions: [LensDistortionCalibration]
}

final class LensfunDatabase: NSObject, XMLParserDelegate {
    private(set) var profiles: [LensProfile] = []

    // Parser state
    private var inLens = false
    private var currentElement = ""
    private var currentText = ""
    private var currentMaker = ""
    private var currentModel = ""
    private var currentMount: String?
    private var currentCropFactor = 1.0
    private var currentDistortions: [LensDistortionCalibration] = []

    static let shared: LensfunDatabase = {
        let db = LensfunDatabase()
        if let data = builtInXML.data(using: .utf8) {
            db.load(xmlData: data)
        }
        return db
    }()

    /// Built-in subset covering common Nikon D750 and Ricoh GR III optics.
    static let builtInXML = """
    <lensdatabase version="2">
        <lens>
            <maker>Ricoh</maker>
            <model>Ricoh GR III 18.3mm f/2.8</model>
            <mount>Ricoh GR</mount>
            <cropfactor>1.5</cropfactor>
            <calibration>
                <distortion model="ptlens" focal="18.3" a="0.008" b="-0.025" c="0.0"/>
            </calibration>
        </lens>
        <lens>
            <maker>Nikon</maker>
            <model>Nikon AF-S Nikkor 24-70mm f/2.8G ED</model>
            <mount>Nikon F</mount>
            <cropfactor>1.0</cropfactor>
            <calibration>
                <distortion model="ptlens" focal="24" a="0.011" b="-0.036" c="0.0"/>
                <distortion model="ptlens" focal="35" a="-0.002" b="0.004" c="0.0"/>
                <distortion model="ptlens" focal="50" a="0.0" b="0.008" c="0.0"/>
                <distortion model="ptlens" focal="70" a="0.004" b="-0.002" c="0.0"/>
            </calibration>
        </lens>
        <lens>
            <maker>Nikon</maker>
            <model>Nikon AF-S Nikkor 50mm f/1.8G</model>
            <mount>Nikon F</mount>
            <cropfactor>1.0</cropfactor>
            <calibration>
                <distortion model="ptlens" focal="50" a="0.006" b="-0.018" c="0.0"/>
            </calibration>
        </lens>
        <lens>
            <maker>Nikon</maker>
            <model>Nikon AF-S Nikkor 35mm f/1.8G ED</model>
            <mount>Nikon F</mount>
            <cropfactor>1.0</cropfactor>
            <calibration>
                <distortion model="ptlens" focal="35" a="0.005" b="-0.022" c="0.0"/>
            </calibration>
        </lens>
        <lens>
            <maker>Nikon</maker>
            <model>Nikon AF-S Nikkor 85mm f/1.8G</model>
            <mount>Nikon F</mount>
            <cropfactor>1.0</cropfactor>
            <calibration>
                <distortion model="poly3" focal="85" k1="-0.002"/>
            </calibration>
        </lens>
    </lensdatabase>
    """

    static func undistortRadius(_ r: Double, calibration cal: LensDistortionCalibration, amount: Double = 1.0) -> Double {
        let r2 = r * r
        let rawFactor: Double
        switch cal.model {
        case .ptlens:
            let d = 1.0 - cal.a - cal.b - cal.c
            rawFactor = cal.a * r2 * r + cal.b * r2 + cal.c * r + d
        case .poly3:
            rawFactor = 1.0 - cal.k1 + cal.k1 * r2
        case .poly5:
            rawFactor = 1.0 + cal.k1 * r2 + cal.k2 * r2 * r2
        }
        let blended = 1.0 + (rawFactor - 1.0) * amount
        return r * blended
    }

    func load(xmlData: Data) {
        let parser = XMLParser(data: xmlData)
        parser.delegate = self
        parser.parse()
    }

    func match(cameraModel: String?, lensModel: String?) -> LensProfile? {
        let query = [lensModel, cameraModel]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !query.isEmpty else { return nil }

        // Prefer explicit lens model match first
        for term in query {
            if let exact = profiles.first(where: { $0.model.lowercased().contains(term) || term.contains($0.model.lowercased()) }) {
                return exact
            }
        }
        // Fallback: keyword token overlap (e.g. "GR III", "50mm", "24-70mm")
        for term in query {
            let tokens = term.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "-" })
                .map(String.init)
                .filter { $0.count >= 3 }
            if let best = profiles.max(by: { lhs, rhs in
                let lm = lhs.model.lowercased()
                let rm = rhs.model.lowercased()
                let ls = tokens.filter { lm.contains($0) }.count
                let rs = tokens.filter { rm.contains($0) }.count
                return ls < rs
            }) {
                let bm = best.model.lowercased()
                if tokens.filter({ bm.contains($0) }).count >= 2 {
                    return best
                }
            }
        }
        return nil
    }

    // MARK: - XMLParserDelegate

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        currentText = ""

        if elementName == "lens" {
            inLens = true
            currentMaker = ""
            currentModel = ""
            currentMount = nil
            currentCropFactor = 1.0
            currentDistortions = []
        } else if inLens && elementName == "distortion",
                  let modelStr = attributeDict["model"],
                  let model = LensDistortionModel(rawValue: modelStr),
                  let focalStr = attributeDict["focal"],
                  let focal = Double(focalStr) {
            let cal = LensDistortionCalibration(
                focal: focal,
                model: model,
                a: Double(attributeDict["a"] ?? "0") ?? 0,
                b: Double(attributeDict["b"] ?? "0") ?? 0,
                c: Double(attributeDict["c"] ?? "0") ?? 0,
                k1: Double(attributeDict["k1"] ?? "0") ?? 0,
                k2: Double(attributeDict["k2"] ?? "0") ?? 0
            )
            currentDistortions.append(cal)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        guard inLens else { return }
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "maker": currentMaker = trimmed
        case "model": currentModel = trimmed
        case "mount": currentMount = trimmed.isEmpty ? nil : trimmed
        case "cropfactor": currentCropFactor = Double(trimmed) ?? 1.0
        case "lens":
            if !currentModel.isEmpty {
                profiles.append(LensProfile(
                    maker: currentMaker,
                    model: currentModel,
                    mount: currentMount,
                    cropFactor: currentCropFactor,
                    distortions: currentDistortions
                ))
            }
            inLens = false
        default:
            break
        }
        currentText = ""
    }
}
