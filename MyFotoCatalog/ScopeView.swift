//
//  ScopeView.swift
//  MyFotoCatalog
//

import SwiftUI
import CoreGraphics

struct ScopeData: Equatable {
    var red: [Float]
    var green: [Float]
    var blue: [Float]
    var luma: [Float]
    var waveform: [Float]   // 64 columns x 32 rows normalized
    var waveformCols: Int
    var waveformRows: Int
    var clipsShadows: Bool
    var clipsHighlights: Bool

    static func compute(from cgImage: CGImage) -> ScopeData? {
        let maxDim = 256
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else { return nil }
        let scale = min(1.0, Double(maxDim) / Double(max(srcW, srcH)))
        let w = max(1, Int(Double(srcW) * scale))
        let h = max(1, Int(Double(srcH) * scale))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        var rBins = [Float](repeating: 0, count: 256)
        var gBins = [Float](repeating: 0, count: 256)
        var bBins = [Float](repeating: 0, count: 256)
        var lBins = [Float](repeating: 0, count: 256)

        let wfCols = 64
        let wfRows = 32
        var wf = [Float](repeating: 0, count: wfCols * wfRows)

        for y in 0..<h {
            for x in 0..<w {
                let off = (y * w + x) * 4
                let r = Int(pixels[off])
                let g = Int(pixels[off + 1])
                let b = Int(pixels[off + 2])
                let l = min(255, max(0, Int((0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)).rounded())))

                rBins[r] += 1
                gBins[g] += 1
                bBins[b] += 1
                lBins[l] += 1

                let col = min(wfCols - 1, (x * wfCols) / w)
                let row = min(wfRows - 1, (l * wfRows) / 256)
                wf[row * wfCols + col] += 1
            }
        }

        let maxHist = max(1.0, [rBins, gBins, bBins, lBins].compactMap { $0.max() }.max() ?? 1.0)
        for i in 0..<256 {
            rBins[i] /= maxHist
            gBins[i] /= maxHist
            bBins[i] /= maxHist
            lBins[i] /= maxHist
        }

        let maxWf = max(1.0, wf.max() ?? 1.0)
        for i in 0..<wf.count { wf[i] /= maxWf }

        let total = Float(w * h)
        let loClip = (lBins[0] + lBins[1]) * maxHist / total > 0.01
        let hiClip = (lBins[254] + lBins[255]) * maxHist / total > 0.01

        return ScopeData(
            red: rBins,
            green: gBins,
            blue: bBins,
            luma: lBins,
            waveform: wf,
            waveformCols: wfCols,
            waveformRows: wfRows,
            clipsShadows: loClip,
            clipsHighlights: hiClip
        )
    }
}

struct ScopeView: View {
    let data: ScopeData
    @State private var showWaveform = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("", selection: $showWaveform) {
                    Text("Istogramma").tag(false)
                    Text("Waveform").tag(true)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)

                Spacer()

                HStack(spacing: 4) {
                    Circle()
                        .fill(data.clipsShadows ? Color.blue : Color.secondary.opacity(0.25))
                        .frame(width: 7, height: 7)
                        .help(data.clipsShadows ? "Clipping ombre rilevato" : "Nessun clipping ombre")
                    Circle()
                        .fill(data.clipsHighlights ? Color.red : Color.secondary.opacity(0.25))
                        .frame(width: 7, height: 7)
                        .help(data.clipsHighlights ? "Clipping alte luci rilevato" : "Nessun clipping alte luci")
                }
            }

            if showWaveform {
                Canvas { context, size in
                    let cellW = size.width / CGFloat(data.waveformCols)
                    let cellH = size.height / CGFloat(data.waveformRows)
                    for row in 0..<data.waveformRows {
                        for col in 0..<data.waveformCols {
                            let val = data.waveform[row * data.waveformCols + col]
                            if val > 0.02 {
                                let y = size.height - CGFloat(row + 1) * cellH
                                let rect = CGRect(x: CGFloat(col) * cellW, y: y, width: cellW, height: cellH)
                                context.fill(Path(rect), with: .color(Color.white.opacity(Double(min(1.0, val * 1.8)))))
                            }
                        }
                    }
                }
                .frame(height: 82)
                .background(Color.black.opacity(0.85))
                .cornerRadius(6)
            } else {
                Canvas { context, size in
                    func drawChannel(_ values: [Float], color: Color) {
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: size.height))
                        for i in 0..<values.count {
                            let x = CGFloat(i) / CGFloat(values.count - 1) * size.width
                            let y = size.height - CGFloat(values[i]) * (size.height - 2)
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.addLine(to: CGPoint(x: size.width, y: size.height))
                        path.closeSubpath()
                        context.fill(path, with: .color(color))
                    }
                    drawChannel(data.red, color: Color.red.opacity(0.42))
                    drawChannel(data.green, color: Color.green.opacity(0.42))
                    drawChannel(data.blue, color: Color.blue.opacity(0.42))
                    drawChannel(data.luma, color: Color.white.opacity(0.28))
                }
                .frame(height: 82)
                .background(Color.black.opacity(0.85))
                .cornerRadius(6)
            }
        }
    }
}
