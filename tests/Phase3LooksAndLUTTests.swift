import Foundation
import CoreImage

@main
struct Phase3LooksAndLUTTests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() throws {
        // 1. Valid 2x2x2 3D .cube LUT parsing
        let cubeText = """
        TITLE "Identity2"
        # Comment line
        LUT_3D_SIZE 2
        0.0 0.0 0.0
        1.0 0.0 0.0
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 1.0
        1.0 0.0 1.0
        0.0 1.0 1.0
        1.0 1.0 1.0
        """
        let lut = try LUTService.parseCube(cubeText)
        assert(lut.is3D && lut.size == 2 && lut.title == "Identity2" && lut.data.count == 32, "3D .cube parsed cleanly")

        // 2. Malformed .cube throws
        var failed = false
        do {
            _ = try LUTService.parseCube("LUT_3D_SIZE 2\n0 0 0\n")
        } catch {
            failed = true
        }
        assert(failed, "truncated .cube rejected")

        // 3. BuiltInFilmLook + grain + halation render cleanly
        let ci = CIImage(color: CIColor(red: 0.6, green: 0.4, blue: 0.3, alpha: 1.0)).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        let looked = BuiltInFilmLook.ricohPositiveFilm.apply(to: ci, intensity: 0.8)
        let grained = LUTService.applyGrain(to: looked, amount: 0.3)
        let halated = LUTService.applyHalation(to: grained, amount: 0.25)
        assert(halated.extent.width == 32 && halated.extent.height == 32, "film look + grain + halation keep extent")

        // 4. ReferenceMatchService shifts warmer/brighter when reference is warmer/brighter
        let src = ColorStats(meanL: 0.30, stdL: 0.12, meanA: 0.0, meanB: 0.0, meanSat: 0.20)
        let ref = ColorStats(meanL: 0.55, stdL: 0.22, meanA: -0.05, meanB: 0.18, meanSat: 0.42)
        let matched = ReferenceMatchService.computeMatchDelta(source: src, reference: ref, intensity: 1.0, base: AdjustmentSettings())
        assert(matched.exposure > 0.2, "reference match brightens toward reference")
        assert(matched.contrast > 1.0, "reference match boosts contrast toward reference")
        assert(!matched.whiteBalance.isAsShot && matched.whiteBalance.temperature > 5500, "reference match warms WB")
        assert(matched.tone.vibrance > 0.1, "reference match boosts vibrance")

        print("Phase 3 Looks & LUT tests passed")
    }
}
