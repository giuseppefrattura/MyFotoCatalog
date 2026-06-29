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
    @Binding var isPresented: Bool
    @Binding var adjustments: AdjustmentSettings
    @Binding var isCropModeActive: Bool
    
    @State private var fullImage: NSImage? = nil
    @State private var isLoadingImage = false
    @State private var isSaving = false
    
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
                                    Text("Libero").tag("Free")
                                    Text("Originale").tag("Original")
                                    Text("Instagram 1:1 (Quadrato)").tag("1:1")
                                    Text("Instagram 4:5 (Verticale)").tag("4:5")
                                    Text("Widescreen 16:9").tag("16:9")
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    
                    Divider()
                    
                    // Sezione Regolazioni Foto
                    VStack(alignment: .leading, spacing: 14) {
                        DetailSectionHeader(title: "Regolazioni Foto")
                        
                        // Cursore Esposizione
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Esposizione", systemImage: "sun.max")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text(String(format: "%+.2f EV", adjustments.exposure))
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundColor(.primary)
                            }
                            
                            Slider(value: $adjustments.exposure, in: -2.0...2.0, step: 0.05)
                        }
                        
                        // Cursore Contrasto
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Contrasto", systemImage: "circle.lefthalf.filled")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text(String(format: "%.2fx", adjustments.contrast))
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundColor(.primary)
                            }
                            
                            Slider(value: $adjustments.contrast, in: 0.5...1.5, step: 0.05)
                        }
                        
                        // Cursore Saturazione Globale
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Saturazione", systemImage: "slider.horizontal.3")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text(String(format: "%d%%", Int(adjustments.saturationGlobal * 100)))
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundColor(.primary)
                            }
                            
                            Slider(value: $adjustments.saturationGlobal, in: 0.0...2.0, step: 0.05)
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
                        
                        // Sezione Regolazioni Selettive Colori HSL
                        DisclosureGroup("Saturazione Colori (HSL)") {
                            VStack(spacing: 12) {
                                HSLColorSlider(name: "Rosso", color: .red, value: $adjustments.satRed)
                                HSLColorSlider(name: "Arancione", color: .orange, value: $adjustments.satOrange)
                                HSLColorSlider(name: "Giallo", color: .yellow, value: $adjustments.satYellow)
                                HSLColorSlider(name: "Verde", color: .green, value: $adjustments.satGreen)
                                HSLColorSlider(name: "Acqua", color: Color(red: 0.0, green: 0.8, blue: 0.8), value: $adjustments.satAqua)
                                HSLColorSlider(name: "Blu", color: .blue, value: $adjustments.satBlue)
                                HSLColorSlider(name: "Viola", color: .purple, value: $adjustments.satPurple)
                                HSLColorSlider(name: "Magenta", color: Color(red: 0.8, green: 0.0, blue: 0.8), value: $adjustments.satMagenta)
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 2)
                        }
                        .font(.subheadline)
                        .foregroundColor(.primary)
                        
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
                                    if success {
                                        withAnimation {
                                            adjustments.reset()
                                        }
                                    }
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
                            .disabled(adjustments.isDefault || isSaving)
                        }
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    
                    Spacer(minLength: 16)
                    
                    // Azioni
                    VStack(spacing: 10) {
                        Button(action: {
                            photoManager.exportPhotoAsJPEG(photo, adjustments: adjustments) { success in
                                // Il feedback visivo potrebbe essere aggiunto qui
                            }
                        }) {
                            Label("Esporta come JPEG...", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        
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
                            Label("Sposta nel Cestino", systemImage: "trash")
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
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            loadImage()
        }
        .onChange(of: photo) {
            loadImage()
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
            
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 400, height: 300))
            DispatchQueue.main.async {
                self.fullImage = nsImage
                self.isLoadingImage = false
            }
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

