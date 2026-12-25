//
//  ExportSheetView.swift
//  MyFotoCatalog
//

import SwiftUI
import UniformTypeIdentifiers

struct ExportSheetView: View {
    let photos: [PhotoItem]
    let currentPhoto: PhotoItem?
    let currentAdjustments: AdjustmentSettings
    let catalogURL: URL?
    @Environment(\.dismiss) private var dismiss

    @State private var options = ExportOptions()
    @State private var resizeEnabled = false
    @State private var longEdge: Double = 2048
    @State private var isExporting = false
    @State private var progress: Double = 0
    @State private var cancelRequested = false
    @State private var statusMessage: String? = nil
    @State private var estimatedBytes: Int64? = nil
    @State private var pdfPageSize: ContactSheetPageSize = .a4
    @State private var pdfDark = false
    @State private var pdfColumns = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(photos.count > 1 ? "Esportazione Batch (\(photos.count) foto)" : "Esporta / Stampa Foto")
                    .font(.headline)
                Spacer()
                Button("Chiudi") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Form {
                Section("Formato & Colore") {
                    Picker("Formato", selection: $options.format) {
                        ForEach(ExportFormat.allCases) { f in Text(f.rawValue).tag(f) }
                    }
                    if options.format.supportsQuality {
                        HStack {
                            Text("Qualità (\(Int(options.quality * 100))%)")
                            Slider(value: $options.quality, in: 0.5...1.0, step: 0.02)
                        }
                    }
                    if options.format.supports16Bit {
                        Toggle("Profondità 16-bit", isOn: $options.bitDepth16)
                    }
                    Picker("Spazio colore ICC", selection: $options.colorSpace) {
                        ForEach(ExportColorSpace.allCases) { cs in Text(cs.rawValue).tag(cs) }
                    }
                }

                Section("Dimensione, Bordo & Metadati") {
                    Toggle("Ridimensiona lato lungo", isOn: $resizeEnabled)
                    if resizeEnabled {
                        HStack {
                            Text("\(Int(longEdge)) px").monospacedDigit()
                            Slider(value: $longEdge, in: 800...6000, step: 100)
                        }
                    }
                    HStack {
                        Text("Bordo (\(String(format: "%.1f%%", options.borderPercent)))")
                        Slider(value: $options.borderPercent, in: 0...10, step: 0.5)
                        Toggle("Bianco", isOn: $options.borderWhite)
                            .disabled(options.borderPercent == 0)
                    }
                    Toggle("Preserva metadati EXIF / IPTC (rating & flag)", isOn: $options.preserveMetadata)
                    TextField("Pattern nome", text: $options.filenamePattern, prompt: Text("{nome}_{data}_{indice}"))
                }

                Section("Contact Sheet PDF") {
                    HStack {
                        Picker("Pagina", selection: $pdfPageSize) {
                            ForEach(ContactSheetPageSize.allCases) { p in Text(p.rawValue).tag(p) }
                        }
                        Stepper("Colonne: \(pdfColumns)", value: $pdfColumns, in: 1...6)
                        Toggle("Scuro", isOn: $pdfDark)
                        Button("Genera PDF…") { exportContactSheetPDF() }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                if let estimatedBytes {
                    Text("Stima peso: \(ByteCountFormatter.string(fromByteCount: estimatedBytes, countStyle: .file))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Button("Stima peso") { estimateSize() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                Spacer()

                if isExporting {
                    ProgressView(value: progress).frame(width: 140)
                    Button("Stop") { cancelRequested = true }
                } else {
                    Button("Esporta…") { runExport() }
                        .buttonStyle(.borderedProminent)
                        .disabled(photos.isEmpty)
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(20)
        .frame(width: 580, height: 540)
    }

    private var effectiveOptions: ExportOptions {
        var opt = options
        opt.maxLongEdge = resizeEnabled ? Int(longEdge) : nil
        return opt
    }

    private func estimateSize() {
        guard let photo = currentPhoto ?? photos.first else { return }
        let opt = effectiveOptions
        let adj = currentAdjustments
        DispatchQueue.global(qos: .userInitiated).async {
            let bytes = ExportService().estimateFileSize(sourceURL: photo.url, adjustments: adj, options: opt)
            DispatchQueue.main.async { self.estimatedBytes = bytes }
        }
    }

    private func runExport() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Esporta qui"
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        let opt = effectiveOptions
        let targets = photos
        let root = catalogURL
        isExporting = true
        cancelRequested = false
        progress = 0
        statusMessage = nil

        DispatchQueue.global(qos: .userInitiated).async {
            var exported = 0
            let store = root.map { CatalogStore(root: $0) }
            let exporter = ExportService()
            for (idx, photo) in targets.enumerated() {
                if cancelRequested { break }
                let adj: AdjustmentSettings
                if photo.id == currentPhoto?.id {
                    adj = currentAdjustments
                } else {
                    adj = (try? store?.load(for: photo.url)) ?? AdjustmentSettings()
                }
                let filename = ExportOptions.resolvedFilename(
                    pattern: opt.filenamePattern,
                    photoName: photo.name,
                    dateString: photo.formattedDate,
                    index: idx,
                    ext: opt.format.fileExtension
                )
                let outURL = folder.appendingPathComponent(filename)
                if !FileManager.default.fileExists(atPath: outURL.path),
                   exporter.export(sourceURL: photo.url, targetURL: outURL, adjustments: adj, options: opt, rating: photo.rating, flag: photo.flag) {
                    exported += 1
                }
                DispatchQueue.main.async {
                    self.progress = Double(idx + 1) / Double(max(1, targets.count))
                }
            }
            DispatchQueue.main.async {
                self.isExporting = false
                self.statusMessage = cancelRequested
                    ? "Esportazione interrotta (\(exported) file salvati)."
                    : "Esportate \(exported) di \(targets.count) foto."
            }
        }
    }

    private func exportContactSheetPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "ContactSheet.pdf"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }

        let targets = photos
        let pageSize = pdfPageSize
        let dark = pdfDark
        let cols = pdfColumns
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = ContactSheetPDFService.generatePDF(
                photos: targets,
                outputURL: outURL,
                pageSize: pageSize,
                darkBackground: dark,
                columns: cols
            )
            DispatchQueue.main.async {
                self.statusMessage = ok ? "Contact Sheet PDF salvato: \(outURL.lastPathComponent)" : "Errore nella generazione del PDF."
            }
        }
    }
}
