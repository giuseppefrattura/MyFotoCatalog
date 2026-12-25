import Foundation
import CoreImage

@main
struct Phase4to7AdvancedTests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() throws {
        let baseCI = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1.0)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))

        // 1. Fase 4: MaskLayer Codable & boolean composition
        let layer = MaskLayer(
            name: "Cielo",
            components: [
                MaskComponent(kind: .linearGradient, operation: .add, startY: 0.0, endY: 0.6),
                MaskComponent(kind: .luminanceRange, operation: .intersect, rangeMin: 0.3, rangeMax: 1.0)
            ],
            adjustments: LocalAdjustments(exposure: -0.5, dehaze: 0.3)
        )
        let encodedLayer = try JSONEncoder().encode(layer)
        let decodedLayer = try JSONDecoder().decode(MaskLayer.self, from: encodedLayer)
        assert(decodedLayer == layer, "MaskLayer round-trip Codable")
        let masked = AIMaskService.applyMaskLayers([layer], to: baseCI)
        assert(masked.extent.width == 64 && masked.extent.height == 64, "MaskLayer renders cleanly")

        // 2. Fase 5: RetouchOperation Codable & render
        let ops = [
            RetouchOperation(kind: .heal, x: 0.5, y: 0.5, sourceX: 0.3, sourceY: 0.3, radius: 0.08),
            RetouchOperation(kind: .contentAware, x: 0.7, y: 0.2, sourceX: 0.7, sourceY: 0.2, radius: 0.06)
        ]
        let retouched = RetouchService.apply(operations: ops, to: baseCI)
        assert(retouched.extent.width == 64 && retouched.extent.height == 64, "RetouchService renders cleanly")

        // 3. Fase 6: DenoiseCensusService & Hann tile window
        let d750Lo = DenoiseCensusService.estimateNoise(cameraModel: "NIKON D750", iso: 100)
        let d750Hi = DenoiseCensusService.estimateNoise(cameraModel: "NIKON D750", iso: 6400)
        assert(d750Hi.sigma > d750Lo.sigma, "higher ISO estimates more noise")
        assert(DenoiseAIService.hannWeight(index: 0, size: 512, overlap: 32) == 0.0, "Hann starts at 0")
        assert(DenoiseAIService.hannWeight(index: 256, size: 512, overlap: 32) == 1.0, "Hann interior is 1")
        let tiles = DenoiseAIService.tileRects(imageSize: CGSize(width: 1000, height: 800), tileSize: 512, overlap: 32)
        assert(tiles.count == 6, "1000x800 splits into 6 overlapping 512x512 tiles (step 480)")
        assert(tiles.last?.maxX == 1000 && tiles.last?.maxY == 800, "tiles cover full image extent")

        // 4. Fase 7: SmartEditService macros & AlterEgoService Ridge regression + persistence
        let smart = SmartEditService.applyMacros(SmartMacroSettings(balance: 0.5, atmosphere: 0.4, color: 0.3, presence: 0.2), to: AdjustmentSettings())
        assert(smart.exposure > 0 && smart.dehaze > 0 && smart.tone.vibrance > 0 && smart.sharpness > 0, "Smart macros map to classic params")

        var s1 = AdjustmentSettings(); s1.exposure = 0.5; s1.contrast = 1.15; s1.tone.vibrance = 0.12
        var s2 = AdjustmentSettings(); s2.exposure = -0.2; s2.contrast = 1.10; s2.tone.vibrance = 0.08
        let samples = [
            AlterEgoSample(features: ImageFeatureVector(values: [0.25, 0.5, 0.2, 0.0, 0.1]), settings: s1),
            AlterEgoSample(features: ImageFeatureVector(values: [0.65, 0.6, 0.3, 0.05, 0.0]), settings: s2)
        ]
        guard let style = AlterEgoService.train(name: "MioStile", samples: samples) else {
            fatalError("AlterEgo training failed")
        }
        let predicted = AlterEgoService.predict(features: ImageFeatureVector(values: [0.35, 0.55, 0.25, 0.0, 0.0]), style: style, base: AdjustmentSettings())
        assert(predicted.contrast > 1.05 && predicted.tone.vibrance > 0.05, "AlterEgo predicts learned style")

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MyFotoCatalog-AE-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let aeStore = AlterEgoStore(root: root)
        try aeStore.save(style)
        let loaded = aeStore.loadAll()
        assert(loaded.count == 1 && loaded[0].name == "MioStile", "AlterEgo .myfotostyle persisted")

        print("Phase 4-7 Advanced tests passed")
    }
}
