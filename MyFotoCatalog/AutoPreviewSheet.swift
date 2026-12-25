//
//  AutoPreviewSheet.swift
//  MyFotoCatalog
//

import SwiftUI
import ImageIO

struct AutoPreviewSheet: View {
    let photo: PhotoItem
    let baseAdjustments: AdjustmentSettings
    let onApply: (AdjustmentSettings) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var originalImage: NSImage? = nil
    @State private var renderedPreviews: [AutoStylePreset: NSImage] = [:]
    @State private var proposals: [AutoProposal] = []
    @State private var isLoading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Scegli il miglioramento automatico")
                        .font(.headline)
                    Text("Confronta tre interpretazioni calcolate su questa foto: Apple Auto, Lightroom Dinamico ed Editoriale.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Chiudi") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Divider()

            if isLoading {
                VStack {
                    Spacer()
                    ProgressView("Analisi foto e generazione anteprime...")
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 340)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                    // Original reference card
                    previewCard(
                        title: "Originale",
                        subtitle: "Immagine di partenza senza regolazioni automatiche.",
                        image: originalImage,
                        tags: ["Riferimento"],
                        isPrimary: false,
                        actionTitle: "Mantieni",
                        onSelect: { dismiss() }
                    )

                    // 3 Auto proposals
                    ForEach(proposals) { proposal in
                        previewCard(
                            title: proposal.title,
                            subtitle: proposal.subtitle,
                            image: renderedPreviews[proposal.preset],
                            tags: proposal.summaryTags,
                            isPrimary: true,
                            actionTitle: "Applica",
                            onSelect: {
                                onApply(proposal.adjustments)
                                dismiss()
                            }
                        )
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 780, height: 610)
        .onAppear(perform: generatePreviews)
    }

    private func previewCard(title: String,
                             subtitle: String,
                             image: NSImage?,
                             tags: [String],
                             isPrimary: Bool,
                             actionTitle: String,
                             onSelect: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(NSColor.controlBackgroundColor))
                    .frame(height: 170)

                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 164)
                        .cornerRadius(6)
                } else {
                    ProgressView().controlSize(.small)
                }
            }

            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if isPrimary {
                    Button(actionTitle, action: onSelect)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                } else {
                    Button(actionTitle, action: onSelect)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }

            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(2)

            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 10, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(NSColor.windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }

    private func generatePreviews() {
        let url = photo.url
        let base = baseAdjustments
        DispatchQueue.global(qos: .userInitiated).async {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 640
                  ] as CFDictionary) else {
                DispatchQueue.main.async { self.isLoading = false }
                return
            }

            let origNS = NSImage(cgImage: cgImage, size: .zero)
            let generated = AutoToneService.generateThreeProposals(for: cgImage, base: base)
            let inputCI = CIImage(cgImage: cgImage)
            var rendered: [AutoStylePreset: NSImage] = [:]

            for proposal in generated {
                if let outCG = RenderPipeline.shared.renderCGImage(
                    from: inputCI,
                    adjustments: proposal.adjustments,
                    isCropModeActive: false
                ) {
                    rendered[proposal.preset] = NSImage(cgImage: outCG, size: .zero)
                } else {
                    rendered[proposal.preset] = origNS
                }
            }

            DispatchQueue.main.async {
                self.originalImage = origNS
                self.proposals = generated
                self.renderedPreviews = rendered
                self.isLoading = false
            }
        }
    }
}
