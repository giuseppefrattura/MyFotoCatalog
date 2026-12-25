//
//  PhotoDetailView.swift
//  MyFotoCatalog
//

import SwiftUI
import ImageIO

struct PhotoDetailView: View {
    let photo: PhotoItem
    @ObservedObject var photoManager: PhotoManager
    @Binding var selectedPhoto: PhotoItem?
    var selectedIDs: Set<UUID> = []
    var visiblePhotos: [PhotoItem] = []
    @Binding var isPresented: Bool
    @Binding var adjustments: AdjustmentSettings
    @Binding var isCropModeActive: Bool
    var isEyedropperActive: Binding<Bool> = .constant(false)
    var cursorReadout: ColorReadout? = nil

    @State private var hslTab: Int = 1 // 0 = H, 1 = S, 2 = L

    @State private var showSavePreset = false
    @State private var showAutoPreviews = false
    @State private var presetName = ""
    @State private var applyTone = true
    @State private var applyColor = true
    @State private var applyDetail = true
    @State private var applyCrop = false
    @State private var batchPresetMessage: String? = nil
    
    @State private var fullImage: NSImage? = nil
    @State private var scopeData: ScopeData? = nil
    @State private var isLoadingImage = false
    @State private var isSaving = false
    @State private var showSaveError = false
    @State private var showExportError = false
    @State private var showFinderAlert = false
    @State private var exportedFolderURL: URL? = nil
    
    var body: some View {
        VStack(spacing: 0) {
            // Testata con pulsante chiudi
            HStack {
                Text("Dettagli Foto")
                    .font(.headline)
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isPresented = false
                    }
                }) {
                    Image(systemName: "sidebar.trailing")
                        .foregroundColor(.secondary)
                        .font(.title3)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            
            Divider()
            
            ScrollView {
                VStack(spacing: 20) {
                    // Anteprima immagine grande
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(NSColor.controlBackgroundColor))
                            .aspectRatio(4/3, contentMode: .fit)

                        if let img = fullImage {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .cornerRadius(8)
                                .shadow(radius: 4)
                        } else if isLoadingImage {
                            ProgressView()
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 40))
                                .foregroundColor(.secondary.opacity(0.4))
                        }
                    }
                    .frame(maxHeight: 250)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    
                    // Informazioni File
                    VStack(alignment: .leading, spacing: 14) {
                        DetailSectionHeader(title: "Informazioni File")
                        
                        DetailRow(label: "Nome", value: photo.name)
                        DetailRow(label: "Data Scatto", value: formatLongDate(photo.dateShot))
                        DetailRow(label: "Dimensioni", value: photo.dimensionsString)
                        DetailRow(label: "Peso", value: photo.formattedSize)
                        DetailRow(label: "Formato", value: photo.url.pathExtension.uppercased())
                        
                        Divider()
                        
                        DetailSectionHeader(title: "Metadati Fotocamera (EXIF)")
                        
                        DetailRow(label: "Produttore", value: photo.cameraMake ?? "--")
                        DetailRow(label: "Modello", value: photo.cameraModel ?? "--")
                        
                        Divider()
                        
                        DetailSectionHeader(title: "Percorso sul disco")
                        
                        Text(photo.url.path)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(4)
                            .multilineTextAlignment(.leading)
                            .padding(8)
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(6)
                    }
                    .padding(.horizontal, 16)
                    
                    Divider()
                    
                    // Sezione Ritaglio
                    VStack(alignment: .leading, spacing: 10) {
                        DetailSectionHeader(title: "Ritaglio")
                        
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isCropModeActive.toggle()
                            }
                        }) {
                            Label(isCropModeActive ? "Chiudi Ritaglio" : "Strumento Ritaglio", systemImage: "crop")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(isCropModeActive ? .accentColor : .secondary)
                        
                        if isCropModeActive {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Proporzioni")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                
                                Picker("", selection: Binding(
                                    get: { adjustments.cropAspectRatio },
                                    set: { newValue in
                                        withAnimation {
                                            let imgSize = CGSize(width: photo.width ?? 1920, height: photo.height ?? 1080)
                                            adjustments.updateCropForAspectRatio(newValue, imageSize: imgSize)
                                        }
                                    }
                                )) {
                                    Text("Libero").tag(CropAspectRatio.free)
                                    Text("Originale").tag(CropAspectRatio.original)
                                    Text("Instagram 1:1 (Quadrato)").tag(CropAspectRatio.square)
                                    Text("Instagram 4:5 (Verticale)").tag(CropAspectRatio.portrait)
                                    Text("Widescreen 16:9").tag(CropAspectRatio.widescreen)
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    
                    Divider()
                    
                    // Scopes (Istogramma RGB / Waveform) + Color Readout
                    if let scopeData {
                        VStack(alignment: .leading, spacing: 4) {
                            ScopeView(data: scopeData)
                            if let ro = cursorReadout {
                                Text(String(format: "R %.0f%%  G %.0f%%  B %.0f%%   ·   L* %.0f  a* %+.0f  b* %+.0f", ro.r, ro.g, ro.b, ro.l, ro.a, ro.bLab))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Sezione Regolazioni Foto
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            DetailSectionHeader(title: "Regolazioni Foto")
                            Spacer()
                            Button {
                                runAutoTone()
                            } label: {
                                Label("Auto", systemImage: "wand.and.stars")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Bilanciamento automatico stile Lightroom (⌘U)")
                        }

                        AutoSliderRow(
                            label: "Esposizione", systemImage: "sun.max",
                            valueText: String(format: "%+.2f EV", adjustments.exposure),
                            value: $adjustments.exposure, range: -2.0...2.0, step: 0.05
                        ) { applySingleAuto(.exposure) }

                        AutoSliderRow(
                            label: "Contrasto", systemImage: "circle.lefthalf.filled",
                            valueText: String(format: "%.2fx", adjustments.contrast),
                            value: $adjustments.contrast, range: 0.5...1.5, step: 0.05
                        ) { applySingleAuto(.contrast) }

                        AutoSliderRow(
                            label: "Alte luci", systemImage: "sun.haze",
                            valueText: String(format: "%+d", Int(adjustments.tone.highlights * 100)),
                            value: $adjustments.tone.highlights, range: -1.0...1.0, step: 0.05
                        ) { applySingleAuto(.highlights) }

                        AutoSliderRow(
                            label: "Ombre", systemImage: "moon.haze",
                            valueText: String(format: "%+d", Int(adjustments.tone.shadows * 100)),
                            value: $adjustments.tone.shadows, range: -1.0...1.0, step: 0.05
                        ) { applySingleAuto(.shadows) }

                        AutoSliderRow(
                            label: "Bianchi", systemImage: "circle.fill",
                            valueText: String(format: "%+d", Int(adjustments.tone.whites * 100)),
                            value: $adjustments.tone.whites, range: -1.0...1.0, step: 0.05
                        ) { applySingleAuto(.whites) }

                        AutoSliderRow(
                            label: "Neri", systemImage: "circle",
                            valueText: String(format: "%+d", Int(adjustments.tone.blacks * 100)),
                            value: $adjustments.tone.blacks, range: -1.0...1.0, step: 0.05
                        ) { applySingleAuto(.blacks) }

                        AutoSliderRow(
                            label: "Vividezza", systemImage: "sparkles",
                            valueText: String(format: "%+d", Int(adjustments.tone.vibrance * 100)),
                            value: $adjustments.tone.vibrance, range: -1.0...1.0, step: 0.05
                        ) { applySingleAuto(.vibrance) }

                        AutoSliderRow(
                            label: "Saturazione", systemImage: "slider.horizontal.3",
                            valueText: String(format: "%d%%", Int(adjustments.saturationGlobal * 100)),
                            value: $adjustments.saturationGlobal, range: 0.0...2.0, step: 0.05
                        ) { applySingleAuto(.saturation) }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Dehaze", systemImage: "cloud.fog")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text(String(format: "%+d", Int(adjustments.dehaze * 100)))
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundColor(.primary)
                            }
                            Slider(value: $adjustments.dehaze, in: -1.0...1.0, step: 0.05)
                        }
                        
                        // Cursore Riduzione Rumore
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Riduzione Rumore", systemImage: "dot.circle.and.hand.point.up.left")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text(String(format: "%d%%", Int(adjustments.noiseReduction * 100)))
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundColor(.primary)
                            }

                            Slider(value: $adjustments.noiseReduction, in: 0.0...1.0, step: 0.01)
                        }

                        // Cursore Nitidezza (Sharpening)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Nitidezza", systemImage: "diamond")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text(String(format: "%d", Int(adjustments.sharpness)))
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundColor(.primary)
                            }

                            Slider(value: $adjustments.sharpness, in: 0.0...100.0, step: 1.0)
                        }
                        
                        Divider()
                        
                        // Sezione Regolazioni Selettive Colori HSL (8 bande × H / S / L)
                        DisclosureGroup("Color Mixer (H / S / L)") {
                            VStack(spacing: 10) {
                                Picker("", selection: $hslTab) {
                                    Text("Tonalità (H)").tag(0)
                                    Text("Saturazione (S)").tag(1)
                                    Text("Luminanza (L)").tag(2)
                                }
                                .pickerStyle(.segmented)
                                .controlSize(.mini)

                                if hslTab == 0 {
                                    HSLColorSlider(name: "Rosso", color: .red, value: $adjustments.hueRed)
                                    HSLColorSlider(name: "Arancione", color: .orange, value: $adjustments.hueOrange)
                                    HSLColorSlider(name: "Giallo", color: .yellow, value: $adjustments.hueYellow)
                                    HSLColorSlider(name: "Verde", color: .green, value: $adjustments.hueGreen)
                                    HSLColorSlider(name: "Acqua", color: Color(red: 0.0, green: 0.8, blue: 0.8), value: $adjustments.hueAqua)
                                    HSLColorSlider(name: "Blu", color: .blue, value: $adjustments.hueBlue)
                                    HSLColorSlider(name: "Viola", color: .purple, value: $adjustments.huePurple)
                                    HSLColorSlider(name: "Magenta", color: Color(red: 0.8, green: 0.0, blue: 0.8), value: $adjustments.hueMagenta)
                                } else if hslTab == 1 {
                                    HSLColorSlider(name: "Rosso", color: .red, value: $adjustments.satRed)
                                    HSLColorSlider(name: "Arancione", color: .orange, value: $adjustments.satOrange)
                                    HSLColorSlider(name: "Giallo", color: .yellow, value: $adjustments.satYellow)
                                    HSLColorSlider(name: "Verde", color: .green, value: $adjustments.satGreen)
                                    HSLColorSlider(name: "Acqua", color: Color(red: 0.0, green: 0.8, blue: 0.8), value: $adjustments.satAqua)
                                    HSLColorSlider(name: "Blu", color: .blue, value: $adjustments.satBlue)
                                    HSLColorSlider(name: "Viola", color: .purple, value: $adjustments.satPurple)
                                    HSLColorSlider(name: "Magenta", color: Color(red: 0.8, green: 0.0, blue: 0.8), value: $adjustments.satMagenta)
                                } else {
                                    HSLColorSlider(name: "Rosso", color: .red, value: $adjustments.lumRed)
                                    HSLColorSlider(name: "Arancione", color: .orange, value: $adjustments.lumOrange)
                                    HSLColorSlider(name: "Giallo", color: .yellow, value: $adjustments.lumYellow)
                                    HSLColorSlider(name: "Verde", color: .green, value: $adjustments.lumGreen)
                                    HSLColorSlider(name: "Acqua", color: Color(red: 0.0, green: 0.8, blue: 0.8), value: $adjustments.lumAqua)
                                    HSLColorSlider(name: "Blu", color: .blue, value: $adjustments.lumBlue)
                                    HSLColorSlider(name: "Viola", color: .purple, value: $adjustments.lumPurple)
                                    HSLColorSlider(name: "Magenta", color: Color(red: 0.8, green: 0.0, blue: 0.8), value: $adjustments.lumMagenta)
                                }
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 2)
                        }
                        .font(.subheadline)
                        .foregroundColor(.primary)

                        AdvancedDevelopPanels(
                            photo: photo,
                            adjustments: $adjustments,
                            isEyedropperActive: isEyedropperActive,
                            onSingleAuto: applySingleAuto
                        )

                        AIRetouchPanel(
                            photo: photo,
                            photoManager: photoManager,
                            aiStore: AISettingsStore.shared,
                            adjustments: $adjustments
                        )

                        ProWorkstationPanels(
                            photo: photo,
                            photoManager: photoManager,
                            adjustments: $adjustments
                        )
                        
                        // Pulsanti regolazione
                        HStack(spacing: 12) {
                            Button("Ripristina") {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    adjustments.reset()
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(adjustments.isDefault)
                            
                            Spacer()
                            
                            Button(action: {
                                isSaving = true
                                photoManager.saveAdjustedPhoto(photo, adjustments: adjustments) { success in
                                    isSaving = false
                                    if !success { showSaveError = true }
                                }
                            }) {
                                if isSaving {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Text("Salva Modifiche")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isSaving)
                        }
                        .padding(.top, 4)

                        Divider()

                        presetsSection
                    }
                    .padding(.horizontal, 16)
                    
                    Spacer(minLength: 16)
                    
                    // Azioni
                    VStack(spacing: 10) {
                        Button(action: {
                            photoManager.exportPhotoAsJPEG(photo, adjustments: adjustments) { success in
                                if !success { showExportError = true }
                            }
                        }) {
                            Label("Esporta come JPEG...", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        
                        Button(action: {
                            photoManager.exportInstagramCarousel(photo, adjustments: adjustments) { success, folderURL in
                                if success, let folderURL = folderURL {
                                    exportedFolderURL = folderURL
                                    showFinderAlert = true
                                } else if !success {
                                    showExportError = true
                                }
                            }
                        }) {
                            Label("Esporta Carosello IG...", systemImage: "rectangle.split.3x1")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .alert("Carosello esportato", isPresented: $showFinderAlert) {
                            Button("Apri nel Finder") {
                                if let url = exportedFolderURL {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            Button("OK", role: .cancel) {}
                        } message: {
                            Text("Il carosello è stato salvato con successo. Vuoi aprire la cartella nel Finder?")
                        }

                        Button(action: {
                            NSWorkspace.shared.selectFile(photo.url.path, inFileViewerRootedAtPath: photo.url.deletingLastPathComponent().path)
                        }) {
                            Label("Mostra nel Finder", systemImage: "arrow.right.to.line.alt.flyover")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        
                        Button(action: {
                            photoManager.deletePhoto(photo) { success in
                                if success {
                                    selectedPhoto = nil
                                }
                            }
                        }) {
                            Label("Rimuovi dal catalogo", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(minWidth: 260, maxWidth: 350)
        .alert("Impossibile salvare le modifiche", isPresented: $showSaveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Controlla i permessi e lo spazio disponibile nel catalogo.")
        }
        .alert("Esportazione non completata", isPresented: $showExportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Scegli un nome o una cartella senza file esistenti e controlla i permessi.")
        }
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            loadImage()
        }
        .onChange(of: photo) {
            loadImage()
        }
        .sheet(isPresented: $showAutoPreviews) {
            AutoPreviewSheet(
                photo: photo,
                baseAdjustments: adjustments,
                onApply: { chosen in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        adjustments = chosen
                    }
                }
            )
        }
        .sheet(isPresented: $showSavePreset) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Nuova ricetta di sviluppo").font(.headline)
                TextField("Nome ricetta, es. Ritratto Caldo", text: $presetName)
                HStack {
                    Button("Annulla") { showSavePreset = false }
                    Spacer()
                    Button("Salva") {
                        if photoManager.savePreset(name: presetName, adjustments: adjustments) {
                            presetName = ""
                            showSavePreset = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 320)
        }
    }

    private var selectedPresetGroups: PresetGroups {
        var groups: PresetGroups = []
        if applyTone { groups.insert(.tone) }
        if applyColor { groups.insert(.color) }
        if applyDetail { groups.insert(.detail) }
        if applyCrop { groups.insert(.crop) }
        return groups
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                DetailSectionHeader(title: "Ricette (Preset)")
                Spacer()
                Button {
                    presetName = ""
                    showSavePreset = true
                } label: {
                    Label("Salva", systemImage: "plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(adjustments.isDefault)
            }

            HStack(spacing: 8) {
                Toggle("Tono", isOn: $applyTone)
                Toggle("Colore", isOn: $applyColor)
                Toggle("Dettaglio", isOn: $applyDetail)
                Toggle("Ritaglio", isOn: $applyCrop)
            }
            .toggleStyle(.checkbox)
            .font(.caption2)

            if photoManager.presets.isEmpty {
                Text("Nessuna ricetta salvata.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                let batchTargets = visiblePhotos.filter { selectedIDs.contains($0.id) }
                ForEach(photoManager.presets) { preset in
                    HStack(spacing: 6) {
                        Text(preset.name)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Button("Applica") {
                            let groups = selectedPresetGroups
                            guard !groups.isEmpty else { return }
                            adjustments = adjustments.applying(preset.adjustments, groups: groups)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(selectedPresetGroups.isEmpty)

                        if batchTargets.count > 1 {
                            Button("Tutte (\(batchTargets.count))") {
                                let groups = selectedPresetGroups
                                guard !groups.isEmpty else { return }
                                photoManager.applyPreset(preset, groups: groups, to: batchTargets) { count in
                                    adjustments = adjustments.applying(preset.adjustments, groups: groups)
                                    batchPresetMessage = "Ricetta applicata a \(count) foto."
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(selectedPresetGroups.isEmpty)
                        }

                        Button(role: .destructive) {
                            _ = photoManager.deletePreset(preset)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                    }
                }
            }

            if let batchPresetMessage {
                Text(batchPresetMessage)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
    
    private func loadImage() {
        self.isLoadingImage = true
        self.fullImage = nil
        
        DispatchQueue.global(qos: .userInteractive).async {
            // Carica un'anteprima di medie dimensioni per il dettaglio (es. max 600px) per risparmiare memoria
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 800,
                kCGImageSourceShouldCache: true
            ]
            
            guard let source = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
                  let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                DispatchQueue.main.async {
                    self.isLoadingImage = false
                }
                return
            }
            
            let computedScope = ScopeData.compute(from: cgImage)
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 400, height: 300))
            DispatchQueue.main.async {
                self.fullImage = nsImage
                self.scopeData = computedScope
                self.isLoadingImage = false
            }
        }
    }

    private func runAutoTone() {
        let targets = visiblePhotos.filter { selectedIDs.contains($0.id) }
        if targets.count > 1 {
            photoManager.applyAutoTone(to: targets) { updatedMap in
                if let currentUpdated = updatedMap[photo.id] {
                    adjustments = currentUpdated
                }
            }
            return
        }
        showAutoPreviews = true
    }

    private func applySingleAuto(_ slider: AutoSliderKind) {
        guard let source = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 512
              ] as CFDictionary),
              let (analysis, scene) = AutoToneService.analyze(cgImage: cgImage) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            adjustments = AutoToneService.computeSingleSlider(slider, analysis: analysis, scene: scene, base: adjustments)
        }
    }
    
    private func formatLongDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateStyle = .long
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }
}

// Cursore personalizzato per ciascun colore HSL
struct HSLColorSlider: View {
    let name: String
    let color: Color
    @Binding var value: Double
    
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                    Text(name)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text(String(format: "%+d%%", Int(value * 100)))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            
            Slider(value: $value, in: -1.0...1.0, step: 0.05)
                .controlSize(.small)
        }
    }
}

struct DetailSectionHeader: View {
    let title: String
    
    var body: some View {
        Text(title)
            .font(.caption)
            .fontWeight(.bold)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }
}

struct DetailRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .frame(width: 85, alignment: .leading)
            
            Text(value)
                .font(.subheadline)
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
        }
    }
}

