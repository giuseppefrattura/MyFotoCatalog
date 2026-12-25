//
//  ToneCurveEditorView.swift
//  MyFotoCatalog
//

import SwiftUI

struct ToneCurveEditorView: View {
    @Binding var curve: ToneCurveSettings

    enum Channel: String, CaseIterable, Identifiable {
        case rgb = "RGB"
        case red = "R"
        case green = "G"
        case blue = "B"
        var id: String { rawValue }

        var strokeColor: Color {
            switch self {
            case .rgb: return .primary
            case .red: return .red
            case .green: return .green
            case .blue: return .blue
            }
        }
    }

    @State private var channel: Channel = .rgb
    @State private var draggingIndex: Int? = nil

    private var activePoints: Binding<[CurvePoint]> {
        switch channel {
        case .rgb: return $curve.rgb
        case .red: return $curve.red
        case .green: return $curve.green
        case .blue: return $curve.blue
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("", selection: $channel) {
                    ForEach(Channel.allCases) { ch in Text(ch.rawValue).tag(ch) }
                }
                .pickerStyle(.segmented)
                .controlSize(.mini)
                Spacer()
                Button("Reset") {
                    activePoints.wrappedValue = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            HStack(spacing: 4) {
                Button("Contrasto S") {
                    curve.rgb = [
                        CurvePoint(x: 0, y: 0),
                        CurvePoint(x: 0.25, y: 0.19),
                        CurvePoint(x: 0.5, y: 0.5),
                        CurvePoint(x: 0.75, y: 0.81),
                        CurvePoint(x: 1, y: 1)
                    ]
                }
                Button("Fade") {
                    curve.rgb = [
                        CurvePoint(x: 0, y: 0.08),
                        CurvePoint(x: 0.5, y: 0.5),
                        CurvePoint(x: 1, y: 0.94)
                    ]
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            GeometryReader { geo in
                let size = geo.size
                let pts = activePoints.wrappedValue.sorted { $0.x < $1.x }

                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(NSColor.controlBackgroundColor))

                    Canvas { ctx, s in
                        var grid = Path()
                        for step in [0.25, 0.5, 0.75] {
                            grid.move(to: CGPoint(x: s.width * step, y: 0))
                            grid.addLine(to: CGPoint(x: s.width * step, y: s.height))
                            grid.move(to: CGPoint(x: 0, y: s.height * step))
                            grid.addLine(to: CGPoint(x: s.width, y: s.height * step))
                        }
                        ctx.stroke(grid, with: .color(.secondary.opacity(0.22)), lineWidth: 1)

                        var diag = Path()
                        diag.move(to: CGPoint(x: 0, y: s.height))
                        diag.addLine(to: CGPoint(x: s.width, y: 0))
                        ctx.stroke(diag, with: .color(.secondary.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                        var path = Path()
                        for i in 0...64 {
                            let x = Double(i) / 64.0
                            let y = ToneCurveSettings.evaluate(pts, at: x)
                            let p = CGPoint(x: x * s.width, y: (1.0 - y) * s.height)
                            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        ctx.stroke(path, with: .color(channel.strokeColor), lineWidth: 1.8)
                    }

                    ForEach(Array(pts.enumerated()), id: \.offset) { idx, pt in
                        Circle()
                            .fill(channel.strokeColor)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color.white, lineWidth: 1))
                            .position(x: pt.x * size.width, y: (1.0 - pt.y) * size.height)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        var updated = pts
                                        guard idx < updated.count else { return }
                                        let nx = min(1.0, max(0.0, Double(value.location.x / max(1, size.width))))
                                        let ny = min(1.0, max(0.0, 1.0 - Double(value.location.y / max(1, size.height))))
                                        if idx == 0 {
                                            updated[idx] = CurvePoint(x: min(0.05, nx), y: ny)
                                        } else if idx == updated.count - 1 {
                                            updated[idx] = CurvePoint(x: max(0.95, nx), y: ny)
                                        } else {
                                            let lo = updated[idx - 1].x + 0.02
                                            let hi = updated[idx + 1].x - 0.02
                                            updated[idx] = CurvePoint(x: min(hi, max(lo, nx)), y: ny)
                                        }
                                        activePoints.wrappedValue = updated
                                        draggingIndex = idx
                                    }
                                    .onEnded { _ in draggingIndex = nil }
                            )
                            .onTapGesture(count: 2) {
                                if pts.count > 2 && idx > 0 && idx < pts.count - 1 {
                                    var updated = pts
                                    updated.remove(at: idx)
                                    activePoints.wrappedValue = updated
                                }
                            }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard draggingIndex == nil else { return }
                    let nx = min(0.96, max(0.04, Double(location.x / max(1, size.width))))
                    let ny = min(1.0, max(0.0, 1.0 - Double(location.y / max(1, size.height))))
                    if pts.allSatisfy({ abs($0.x - nx) > 0.04 }) && pts.count < 12 {
                        var updated = pts
                        updated.append(CurvePoint(x: nx, y: ny))
                        updated.sort { $0.x < $1.x }
                        activePoints.wrappedValue = updated
                    }
                }
            }
            .frame(height: 120)

            Text("Clic per aggiungere, trascina per regolare, doppio clic per rimuovere.")
                .font(.system(size: 9.5))
                .foregroundColor(.secondary)
        }
    }
}
