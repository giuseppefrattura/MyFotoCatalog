import Foundation
import CoreImage

@main
struct Phase2AutoAndDevelopTests {
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("Assertion failed: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() throws {
        // 1. AutoToneService: underexposed photo lifts exposure and shadows
        let dark = HistogramAnalysis(
            p05: 0.01, p5: 0.04, p50: 0.14, p95: 0.48, p995: 0.62,
            meanSaturation: 0.20, skinFraction: 0.02, clippedShadows: 0.08, clippedHighlights: 0.0
        )
        let darkScene = AutoToneService.inferScene(from: dark, hasFaces: false)
        let darkAuto = AutoToneService.computeAutoAdjustments(analysis: dark, scene: darkScene, base: AdjustmentSettings())
        assert(darkAuto.exposure > 0.3, "underexposed photo lifts exposure (got \(darkAuto.exposure))")
        assert(darkAuto.tone.vibrance > 0.1, "muted underexposed photo gets positive vibrance")
        assert(darkAuto.saturationGlobal == 1.0, "Auto keeps saturationGlobal conservative")

        // 2. AutoToneService: bright / clipped highlights pulls highlights down
        let bright = HistogramAnalysis(
            p05: 0.12, p5: 0.28, p50: 0.62, p95: 0.96, p995: 0.99,
            meanSaturation: 0.30, skinFraction: 0.02, clippedShadows: 0.0, clippedHighlights: 0.09
        )
        let brightScene = AutoToneService.inferScene(from: bright, hasFaces: false)
        let brightAuto = AutoToneService.computeAutoAdjustments(analysis: bright, scene: brightScene, base: AdjustmentSettings())
        assert(brightAuto.tone.highlights < -0.2, "clipped highlights are pulled down (got \(brightAuto.tone.highlights))")
        assert(brightAuto.tone.whites < 0.0, "clipped whites are pulled down")

        // 3. AutoToneService: single slider computation preserves others
        var custom = AdjustmentSettings()
        custom.exposure = 0.75
        custom.contrast = 1.15
        let onlyHighlights = AutoToneService.computeSingleSlider(.highlights, analysis: bright, scene: brightScene, base: custom)
        assert(onlyHighlights.exposure == 0.75 && onlyHighlights.contrast == 1.15, "single slider preserves other sliders")
        assert(onlyHighlights.tone.highlights < -0.2, "single slider computes highlights")

        // 4. AutoToneService: portrait protects skin tones via conservative vibrance
        let portraitScene = AutoToneService.inferScene(from: dark, hasFaces: true)
        assert(portraitScene.isPortrait, "face detection sets isPortrait")
        let portraitAuto = AutoToneService.computeAutoAdjustments(analysis: dark, scene: portraitScene, base: AdjustmentSettings())
        assert(portraitAuto.tone.vibrance <= 0.14, "portrait vibrance is capped to protect skin tones")

        // 5. ToneCurve monotone cubic spline interpolation
        let sCurve = [
            CurvePoint(x: 0.0, y: 0.0),
            CurvePoint(x: 0.25, y: 0.18),
            CurvePoint(x: 0.5, y: 0.5),
            CurvePoint(x: 0.75, y: 0.82),
            CurvePoint(x: 1.0, y: 1.0)
        ]
        assert(abs(ToneCurveSettings.evaluate(sCurve, at: 0.5) - 0.5) < 0.01, "S-curve passes through midpoint")
        assert(ToneCurveSettings.evaluate(sCurve, at: 0.25) < 0.20, "S-curve darkens shadows")
        assert(ToneCurveSettings.evaluate(sCurve, at: 0.75) > 0.80, "S-curve lifts highlights")
        let lut = ToneCurveSettings.sampleLUT(sCurve, count: 256)
        assert(lut.count == 256 && lut.first! <= lut.last!, "LUT is monotonic and 256 entries")

        // 6. Auto-crop inscribed rect for rotation
        let noRot = GeometrySettings.autoCropInscribedRect(for: 0, aspectRatio: 1.5)
        assert(noRot == CGRect(x: 0, y: 0, width: 1, height: 1), "zero rotation needs no crop")
        let rotated = GeometrySettings.autoCropInscribedRect(for: 10, aspectRatio: 1.5)
        assert(rotated.width > 0.5 && rotated.width < 1.0 && rotated.height > 0.5 && rotated.height < 1.0, "10-degree rotation yields valid inscribed crop")

        // 7. LensfunDatabase matching for Nikon D750 and Ricoh GR III
        let ricoh = LensfunDatabase.shared.match(cameraModel: "RICOH GR III", lensModel: nil)
        assert(ricoh?.maker == "Ricoh" && !(ricoh?.distortions.isEmpty ?? true), "matches Ricoh GR III lens")
        let nikon50 = LensfunDatabase.shared.match(cameraModel: "NIKON D750", lensModel: "AF-S Nikkor 50mm f/1.8G")
        assert(nikon50?.maker == "Nikon" && nikon50?.distortions.first?.focal == 50, "matches Nikon 50mm f/1.8G")

        // 8. Full GPU pipeline with ColorDevelopProcessor + Metal HSLShader
        var adv = AdjustmentSettings()
        adv.tone.whites = 0.2
        adv.tone.blacks = -0.1
        adv.tone.highlights = -0.3
        adv.tone.shadows = 0.3
        adv.tone.vibrance = 0.15
        adv.dehaze = 0.2
        adv.toneCurve.rgb = sCurve
        adv.colorGrading.shadows = ColorWheelValue(hue: 0.58, saturation: 0.25, luminance: -0.05)
        adv.pointColor = PointColorSettings(enabled: true, targetHue: 0.05, targetSat: 0.6, range: 0.2, hueShift: 0.02, satShift: -0.2, lumShift: 0.1)
        adv.calibration.redSat = 0.2
        adv.geometry.straightenAngle = 3.0
        let sampleCI = CIImage(color: CIColor(red: 0.6, green: 0.4, blue: 0.3, alpha: 1.0)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
        guard let cg = RenderPipeline.shared.renderCGImage(from: sampleCI, adjustments: adv, isCropModeActive: false) else {
            fatalError("Full advanced GPU pipeline failed")
        }
        assert(cg.width > 0 && cg.height > 0, "rendered CGImage has valid extent")

        // 9. Three distinct Auto proposals (Apple Auto / Lightroom / Editorial)
        let proposals = AutoToneService.generateThreeProposals(for: cg, base: AdjustmentSettings())
        assert(proposals.count == 3, "generates exactly 3 Auto proposals")
        assert(proposals[0].preset == .natural && proposals[1].preset == .dynamic && proposals[2].preset == .editorial, "expected proposal presets")
        assert(proposals[0].adjustments != proposals[1].adjustments && proposals[1].adjustments != proposals[2].adjustments, "all 3 proposals differ")
        for proposal in proposals {
            guard let rendered = RenderPipeline.shared.renderCGImage(from: sampleCI, adjustments: proposal.adjustments, isCropModeActive: false) else {
                fatalError("Proposal \(proposal.title) failed to render")
            }
            assert(rendered.width == 64 && rendered.height == 64, "proposal \(proposal.title) renders cleanly")
        }

        print("Phase 2 Auto & Develop tests passed")
    }
}
