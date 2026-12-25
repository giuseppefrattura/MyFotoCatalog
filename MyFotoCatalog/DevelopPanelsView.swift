//
//  DevelopPanelsView.swift
//  MyFotoCatalog
//

import SwiftUI
import UniformTypeIdentifiers
import ImageIO

struct AutoSliderRow: View {
    let label: String
    let systemImage: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let onShiftDoubleClick: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(label, systemImage: systemImage)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .help("⇧ + doppio clic per Auto su \(label)")
                    .onTapGesture(count: 2) {
                        if NSEvent.modifierFlags.contains(.shift) {
                            onShiftDoubleClick()
                        }
                    }
                Spacer()
                Text(valueText)
                    .font(.system(.subheadline, design: .monospaced))
                    .foregroundColor(.primary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

struct AdvancedDevelopPanels: View {
    let photo: PhotoItem
    @Binding var adjustments: AdjustmentSettings
    @Binding var isEyedropperActive: Bool
    let onSingleAuto: (AutoSliderKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DisclosureGroup("Bilanciamento del Bianco") {
                VStack(spacing: 10) {
                    HStack {
                        Toggle("As Shot", isOn: $adjustments.whiteBalance.isAsShot)
                            .font(.caption)
                        Spacer()
                        Button {
                            isEyedropperActive.toggle()
                        } label: {
                            Label("Pipetta", systemImage: "eyedropper")
                        }
                        .buttonStyle(.bordered)
                        .tint(isEyedropperActive ? .accentColor : .secondary)
                        .controlSize(.mini)

                        Button("Auto WB") {
                            if let src = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
                               let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceThumbnailMaxPixelSize: 256
                               ] as CFDictionary),
                               let wb = PreviewInteractionService.computeAutoWB(from: cg) {
                                adjustments.whiteBalance = wb
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Temperatura").font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Text("\(Int(adjustments.whiteBalance.temperature)) K").font(.system(.caption, design: .monospaced))
                        }
                        Slider(value: Binding(
                            get: { adjustments.whiteBalance.temperature },
                            set: {
                                adjustments.whiteBalance.isAsShot = false
                                adjustments.whiteBalance.temperature = $0
                            }
                        ), in: 2000...50000, step: 100)
                        .controlSize(.small)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Tinta").font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Text(String(format: "%+d", Int(adjustments.whiteBalance.tint))).font(.system(.caption, design: .monospaced))
                        }
                        Slider(value: Binding(
                            get: { adjustments.whiteBalance.tint },
                            set: {
                                adjustments.whiteBalance.isAsShot = false
                                adjustments.whiteBalance.tint = $0
                            }
                        ), in: -150...150, step: 1)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 6)
            }
            .font(.subheadline)

            DisclosureGroup("Curva Tonale") {
                ToneCurveEditorView(curve: $adjustments.toneCurve)
                    .padding(.vertical, 6)
            }
            .font(.subheadline)

            DisclosureGroup("Color Grading & Point Color") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Color Grading (3-Way)").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    colorWheelRow(title: "Ombre", wheel: $adjustments.colorGrading.shadows)
                    colorWheelRow(title: "Mezzitoni", wheel: $adjustments.colorGrading.midtones)
                    colorWheelRow(title: "Alte luci", wheel: $adjustments.colorGrading.highlights)
                    HStack {
                        Text("Bilanciamento").font(.caption).foregroundColor(.secondary)
                        Slider(value: $adjustments.colorGrading.balance, in: -1...1, step: 0.05).controlSize(.small)
                    }

                    Divider()

                    Toggle("Point Color attivo", isOn: $adjustments.pointColor.enabled).font(.caption)
                    if adjustments.pointColor.enabled {
                        HStack {
                            Text("Tonalità target").font(.caption2).foregroundColor(.secondary)
                            Slider(value: $adjustments.pointColor.targetHue, in: 0...1, step: 0.01).controlSize(.small)
                        }
                        HStack {
                            Text("Range").font(.caption2).foregroundColor(.secondary)
                            Slider(value: $adjustments.pointColor.range, in: 0.05...0.5, step: 0.01).controlSize(.small)
                        }
                        HStack {
                            Text("Shift Hue").font(.caption2).foregroundColor(.secondary)
                            Slider(value: $adjustments.pointColor.hueShift, in: -0.25...0.25, step: 0.01).controlSize(.small)
                        }
                        HStack {
                            Text("Shift Sat").font(.caption2).foregroundColor(.secondary)
                            Slider(value: $adjustments.pointColor.satShift, in: -1...1, step: 0.05).controlSize(.small)
                        }
                        HStack {
                            Text("Shift Lum").font(.caption2).foregroundColor(.secondary)
                            Slider(value: $adjustments.pointColor.lumShift, in: -1...1, step: 0.05).controlSize(.small)
                        }
                    }

                    Divider()

                    Text("Calibrazione Camera").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    HStack {
                        Text("Tinta ombre").font(.caption2).foregroundColor(.secondary)
                        Slider(value: $adjustments.calibration.shadowTint, in: -1...1, step: 0.05).controlSize(.small)
                    }
                    HStack {
                        Text("Rosso Sat").font(.caption2).foregroundColor(.secondary)
                        Slider(value: $adjustments.calibration.redSat, in: -1...1, step: 0.05).controlSize(.small)
                    }
                    HStack {
                        Text("Verde Sat").font(.caption2).foregroundColor(.secondary)
                        Slider(value: $adjustments.calibration.greenSat, in: -1...1, step: 0.05).controlSize(.small)
                    }
                    HStack {
                        Text("Blu Sat").font(.caption2).foregroundColor(.secondary)
                        Slider(value: $adjustments.calibration.blueSat, in: -1...1, step: 0.05).controlSize(.small)
                    }
                }
                .padding(.vertical, 6)
            }
            .font(.subheadline)

            DisclosureGroup("Ottica & Geometria") {
                VStack(alignment: .leading, spacing: 8) {
                    if let matched = LensfunDatabase.shared.match(cameraModel: photo.cameraModel, lensModel: nil) {
                        Text("Profilo Lensfun: \(matched.model)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Toggle("Correzione lente", isOn: $adjustments.lensCorrection.enabled)
                        .font(.caption)
                    HStack {
                        Text("Vignettatura").font(.caption).foregroundColor(.secondary)
                        Slider(value: $adjustments.lensCorrection.vignetteAmount, in: -1...1, step: 0.05).controlSize(.small)
                    }
                    HStack {
                        Button {
                            adjustments.geometry.quarterTurns = (adjustments.geometry.quarterTurns + 3) % 4
                        } label: {
                            Label("-90°", systemImage: "rotate.left")
                        }
                        Button {
                            adjustments.geometry.quarterTurns = (adjustments.geometry.quarterTurns + 1) % 4
                        } label: {
                            Label("+90°", systemImage: "rotate.right")
                        }
                        Button("Auto") {
                            if let angle = AutoToneService.detectHorizonAngle(in: photo.url) {
                                adjustments.geometry.straightenAngle = angle
                            }
                        }
                        .help("Auto-raddrizza orizzonte (Vision)")
                        Spacer()
                        Button("Reset") {
                            adjustments.geometry.quarterTurns = 0
                            adjustments.geometry.straightenAngle = 0
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Raddrizza").font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Text(String(format: "%+.1f°", adjustments.geometry.straightenAngle))
                                .font(.system(.caption, design: .monospaced))
                        }
                        Slider(value: $adjustments.geometry.straightenAngle, in: -45...45, step: 0.5).controlSize(.small)
                    }
                    Toggle("Auto-Crop su rotazione", isOn: $adjustments.geometry.autoCropEnabled)
                        .font(.caption)
                }
                .padding(.vertical, 6)
            }
            .font(.subheadline)
        }
    }

    private func colorWheelRow(title: String, wheel: Binding<ColorWheelValue>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption2).foregroundColor(.secondary)
                Spacer()
                Circle()
                    .fill(Color(hue: wheel.wrappedValue.hue, saturation: wheel.wrappedValue.saturation, brightness: 0.9))
                    .frame(width: 10, height: 10)
            }
            HStack(spacing: 6) {
                Text("H").font(.caption2).foregroundColor(.secondary)
                Slider(value: wheel.hue, in: 0...1, step: 0.01).controlSize(.mini)
                Text("S").font(.caption2).foregroundColor(.secondary)
                Slider(value: wheel.saturation, in: 0...1, step: 0.02).controlSize(.mini)
                Text("L").font(.caption2).foregroundColor(.secondary)
                Slider(value: wheel.luminance, in: -0.5...0.5, step: 0.02).controlSize(.mini)
            }
        }
    }
}

struct AIRetouchPanel: View {
    let photo: PhotoItem
    @ObservedObject var photoManager: PhotoManager
    @ObservedObject var aiStore: AISettingsStore
    @Binding var adjustments: AdjustmentSettings

    @State private var prompt: String = ""
    @State private var isRunning = false
    @State private var lastExplanation: String? = nil
    @State private var lastError: String? = nil

    var body: some View {
        DisclosureGroup("Assistente AI (Fotoritocco)") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(aiStore.settings.providerPreset.rawValue)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    SettingsLink {
                        Label("Impostazioni", systemImage: "gearshape")
                            .font(.caption2)
                    }
                    .buttonStyle(.borderless)
                }

                TextField("Descrivi il look o il ritocco...", text: $prompt, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)

                HStack(spacing: 4) {
                    quickChip("Ritratto") { runParametric(with: "Ottimizza ritratto: apri le ombre, proteggi incarnati con vibrance moderata, contrasto morbido.") }
                    quickChip("Pellicola") { runParametric(with: "Look pellicola analogica calda: contrasto morbido, alte luci attenuate, colori ricchi ma naturali.") }
                    quickChip("Cielo") { runParametric(with: "Recupera il cielo bruciato riducendo alte luci e bianchi, aggiungi leggero dehaze.") }
                }

                HStack(spacing: 8) {
                    Button {
                        runParametric(with: prompt.isEmpty ? "Bilancia esposizione, contrasto e colori in modo naturale." : prompt)
                    } label: {
                        if isRunning {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Applica AI", systemImage: "sparkles")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isRunning)

                    Button("Variante Img") {
                        runGenerative()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isRunning || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Usa /v1/images/edits e salva una nuova variante PNG senza modificare l'originale")
                }

                if let lastExplanation {
                    Text(lastExplanation)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(6)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                }

                if let lastError {
                    Text(lastError)
                        .font(.caption2)
                        .foregroundColor(.red)
                }
            }
            .padding(.vertical, 6)
        }
        .font(.subheadline)
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(isRunning)
    }

    private func runParametric(with instruction: String) {
        isRunning = true
        lastError = nil
        lastExplanation = nil
        let cfg = aiStore.settings
        let key = aiStore.apiKey
        let base = adjustments
        let exif = cfg.sendEXIF ? "\(photo.cameraMake ?? "") \(photo.cameraModel ?? "")" : nil

        Task {
            do {
                guard let jpeg = OpenAIClient.encodeJPEGPreview(from: photo.url, maxPixelSize: cfg.maxImageSize) else {
                    throw OpenAIClientError.invalidResponse
                }
                let proposal: AIEditProposal
                if cfg.providerPreset == .liteRT {
                    proposal = try await LiteRTGemmaService.shared.suggestEdits(
                        imageJPEG: jpeg,
                        currentSettings: base,
                        prompt: instruction,
                        exifSummary: exif,
                        settings: cfg
                    )
                } else {
                    proposal = try await OpenAIClient().suggestEdits(
                        imageJPEG: jpeg,
                        currentSettings: base,
                        prompt: instruction,
                        exifSummary: exif,
                        settings: cfg,
                        apiKey: key
                    )
                }
                adjustments = proposal.applying(to: base)
                lastExplanation = proposal.explanation
            } catch {
                lastError = error.localizedDescription
            }
            isRunning = false
        }
    }

    private func runGenerative() {
        isRunning = true
        lastError = nil
        lastExplanation = nil
        let cfg = aiStore.settings
        let key = aiStore.apiKey
        let instruction = prompt

        Task {
            do {
                guard let source = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
                      let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(512, cfg.maxImageSize)
                      ] as CFDictionary) else {
                    throw OpenAIClientError.invalidResponse
                }
                let pngBuffer = NSMutableData()
                guard let dest = CGImageDestinationCreateWithData(pngBuffer, UTType.png.identifier as CFString, 1, nil) else {
                    throw OpenAIClientError.invalidResponse
                }
                CGImageDestinationAddImage(dest, cgImage, nil)
                guard CGImageDestinationFinalize(dest) else {
                    throw OpenAIClientError.invalidResponse
                }

                let outputData = try await OpenAIClient().generateEditedImage(
                    imagePNG: pngBuffer as Data,
                    maskPNG: nil,
                    prompt: instruction,
                    settings: cfg,
                    apiKey: key
                )
                photoManager.saveAIGeneratedVariant(outputData, for: photo) { savedURL in
                    if let savedURL {
                        lastExplanation = "Variante salvata: \(savedURL.lastPathComponent)"
                    }
                }
            } catch {
                lastError = error.localizedDescription
            }
            isRunning = false
        }
    }
}

struct ProWorkstationPanels: View {
    let photo: PhotoItem
    @ObservedObject var photoManager: PhotoManager
    @Binding var adjustments: AdjustmentSettings

    @State private var newMaskKind: MaskComponentKind = .subject
    @State private var newStyleName: String = ""
    @State private var savedStyles: [AlterEgoStyle] = []
    @State private var statusNote: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DisclosureGroup("Pellicole, LUT & Reference Match") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Simulazione", selection: Binding(
                        get: { adjustments.filmLook.flatMap { BuiltInFilmLook(rawValue: $0) } ?? .none },
                        set: { adjustments.filmLook = $0 == .none ? nil : $0.rawValue }
                    )) {
                        ForEach(BuiltInFilmLook.allCases) { look in
                            Text(look.rawValue).tag(look)
                        }
                    }
                    .font(.caption)

                    HStack {
                        Text("Intensità").font(.caption).foregroundColor(.secondary)
                        Slider(value: $adjustments.lutIntensity, in: 0...1, step: 0.05).controlSize(.small)
                    }
                    HStack {
                        Text("Grana").font(.caption).foregroundColor(.secondary)
                        Slider(value: $adjustments.grainAmount, in: 0...1, step: 0.05).controlSize(.small)
                    }
                    HStack {
                        Text("Halation").font(.caption).foregroundColor(.secondary)
                        Slider(value: $adjustments.halationAmount, in: 0...1, step: 0.05).controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        Button("Importa .cube...") { importCubeLUT() }
                        Button("Reference Match...") { runReferenceMatch() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.vertical, 6)
            }
            .font(.subheadline)

            DisclosureGroup("Maschere AI & Locali") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("", selection: $newMaskKind) {
                            ForEach(MaskComponentKind.allCases, id: \.self) { kind in
                                Text(kind.rawValue).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)

                        Button("+ Aggiungi") {
                            let layer = MaskLayer(
                                name: newMaskKind.rawValue,
                                components: [MaskComponent(kind: newMaskKind)],
                                adjustments: LocalAdjustments(exposure: 0.25)
                            )
                            adjustments.masks.append(layer)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    ForEach($adjustments.masks) { $layer in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Toggle(layer.name, isOn: $layer.enabled).font(.caption.weight(.semibold))
                                Spacer()
                                Toggle("Inv", isOn: $layer.inverted).font(.caption2)
                                Button(role: .destructive) {
                                    adjustments.masks.removeAll { $0.id == layer.id }
                                } label: {
                                    Image(systemName: "trash").font(.caption2)
                                }
                                .buttonStyle(.plain)
                            }
                            HStack {
                                Text("EV").font(.caption2).foregroundColor(.secondary)
                                Slider(value: $layer.adjustments.exposure, in: -2...2, step: 0.05).controlSize(.mini)
                                Text("Op").font(.caption2).foregroundColor(.secondary)
                                Slider(value: $layer.opacity, in: 0...1, step: 0.05).controlSize(.mini)
                            }
                        }
                        .padding(6)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                    }
                }
                .padding(.vertical, 6)
            }
            .font(.subheadline)

            DisclosureGroup("Ritocco & Denoise AI") {
                VStack(alignment: .leading, spacing: 8) {
                    let est = DenoiseCensusService.estimateNoise(cameraModel: photo.cameraModel, iso: MetadataService().extractExtended(from: photo.url).iso)
                    HStack {
                        Text(String(format: "Rumore stimato: %d%%", Int(est.sigma * 100)))
                            .font(.caption2).foregroundColor(.secondary)
                        Spacer()
                        Button("Auto Denoise") {
                            adjustments.denoiseAIStrength = est.suggestedStrength
                        }
                        .buttonStyle(.bordered).controlSize(.mini)
                    }
                    HStack {
                        Text("Denoise AI").font(.caption).foregroundColor(.secondary)
                        Slider(value: $adjustments.denoiseAIStrength, in: 0...1, step: 0.05).controlSize(.small)
                    }
                    HStack {
                        Text("Mix").font(.caption).foregroundColor(.secondary)
                        Slider(value: $adjustments.denoiseAIMix, in: 0...1, step: 0.05).controlSize(.small)
                    }

                    Divider()

                    HStack {
                        Text("Spot ritocco: \(adjustments.retouchOperations.count)").font(.caption2).foregroundColor(.secondary)
                        Spacer()
                        Button("+ Heal") {
                            adjustments.retouchOperations.append(
                                RetouchOperation(kind: .heal, x: 0.5, y: 0.5, sourceX: 0.42, sourceY: 0.42)
                            )
                        }
                        Button("+ Remove") {
                            adjustments.retouchOperations.append(
                                RetouchOperation(kind: .contentAware, x: 0.5, y: 0.5, sourceX: 0.5, sourceY: 0.5)
                            )
                        }
                        if !adjustments.retouchOperations.isEmpty {
                            Button("Svuota") { adjustments.retouchOperations.removeAll() }
                        }
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                }
                .padding(.vertical, 6)
            }
            .font(.subheadline)

            DisclosureGroup("Smart Mode & Alter-Ego") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Macro-slider Smart").font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                    smartSlider("Equilibrio", value: $adjustments.smartMacros.balance)
                    smartSlider("Atmosfera", value: $adjustments.smartMacros.atmosphere)
                    smartSlider("Colore", value: $adjustments.smartMacros.color)
                    smartSlider("Presenza", value: $adjustments.smartMacros.presence)
                    Button("Applica Smart Macro") {
                        adjustments = SmartEditService.applyMacros(adjustments.smartMacros, to: adjustments)
                        adjustments.smartMacros = SmartMacroSettings()
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                    .disabled(adjustments.smartMacros.isDefault)

                    Divider()

                    HStack {
                        TextField("Nome stile Alter-Ego", text: $newStyleName)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button("Addestra") { trainAlterEgo() }
                            .buttonStyle(.bordered).controlSize(.mini)
                            .disabled(newStyleName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(savedStyles) { style in
                        HStack {
                            Text("\(style.name) (\(style.sampleCount))").font(.caption2)
                            Spacer()
                            Button("Applica") {
                                if let src = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
                                   let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceThumbnailMaxPixelSize: 256
                                   ] as CFDictionary),
                                   let (analysis, _) = AutoToneService.analyze(cgImage: cg) {
                                    adjustments = AlterEgoService.predict(features: .from(analysis: analysis), style: style, base: adjustments)
                                }
                            }
                            .buttonStyle(.bordered).controlSize(.mini)
                        }
                    }
                }
                .padding(.vertical, 6)
                .onAppear {
                    if let root = photoManager.catalogURL {
                        savedStyles = AlterEgoStore(root: root).loadAll()
                    }
                }
            }
            .font(.subheadline)

            DisclosureGroup("RAW & Profilo DCP") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(RAWDecoderService.isRAWFile(photo.url) ? "File RAW lineare (CIRAWFilter + header parser)" : "File non-RAW (JPEG/PNG/HEIF)")
                        .font(.caption2).foregroundColor(.secondary)
                    if let dcp = adjustments.dcpProfileName {
                        Text("Profilo DCP: \(dcp)").font(.caption2)
                    }
                    Button("Importa profilo .dcp...") { importDCPProfile() }
                        .buttonStyle(.bordered).controlSize(.mini)
                }
                .padding(.vertical, 6)
            }
            .font(.subheadline)

            if let statusNote {
                Text(statusNote).font(.caption2).foregroundColor(.secondary)
            }
        }
    }

    private func smartSlider(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.caption2).foregroundColor(.secondary).frame(width: 65, alignment: .leading)
            Slider(value: value, in: -1...1, step: 0.05).controlSize(.mini)
        }
    }

    private func importCubeLUT() {
        guard let root = photoManager.catalogURL else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let name = try LUTStore(root: root).save(sourceURL: url)
                adjustments.lutName = name
                statusNote = "LUT importata: \(name)"
            } catch {
                statusNote = "Errore LUT: \(error.localizedDescription)"
            }
        }
    }

    private func runReferenceMatch() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let refURL = panel.url {
            if let matched = ReferenceMatchService.match(sourceURL: photo.url, referenceURL: refURL, intensity: 0.8, base: adjustments) {
                adjustments = matched
                statusNote = "Reference Match applicato da \(refURL.lastPathComponent)"
            }
        }
    }

    private func importDCPProfile() {
        guard let root = photoManager.catalogURL else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dcp") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let profile = try DCPStore(root: root).importProfile(from: url)
                adjustments.dcpProfileName = profile.profileName ?? url.deletingPathExtension().lastPathComponent
                statusNote = "Profilo DCP importato."
            } catch {
                statusNote = "Errore DCP: \(error.localizedDescription)"
            }
        }
    }

    private func trainAlterEgo() {
        guard let root = photoManager.catalogURL else { return }
        let store = CatalogStore(root: root)
        var samples: [AlterEgoSample] = []
        for item in photoManager.photos.prefix(40) {
            guard let edit = try? store.load(for: item.url), !edit.isDefault,
                  let src = CGImageSourceCreateWithURL(item.url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 128
                  ] as CFDictionary),
                  let (analysis, _) = AutoToneService.analyze(cgImage: cg) else { continue }
            samples.append(AlterEgoSample(features: .from(analysis: analysis), settings: edit))
        }
        guard let style = AlterEgoService.train(name: newStyleName, samples: samples) else {
            statusNote = "Servono almeno 1 foto già modificata per addestrare."
            return
        }
        try? AlterEgoStore(root: root).save(style)
        savedStyles = AlterEgoStore(root: root).loadAll()
        newStyleName = ""
        statusNote = "Stile '\(style.name)' addestrato su \(style.sampleCount) foto."
    }
}
