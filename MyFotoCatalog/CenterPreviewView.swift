//
//  CenterPreviewView.swift
//  MyFotoCatalog
//

import SwiftUI
import ImageIO


struct CenterPreviewView: View {
    let selectedPhoto: PhotoItem?
    let catalogURL: URL?
    @Binding var adjustments: AdjustmentSettings
    @Binding var isCropModeActive: Bool
    @Binding var showBefore: Bool
    @Binding var isEyedropperActive: Bool
    @Binding var cursorReadout: ColorReadout?
    
    @State private var originalImage: NSImage? = nil
    @State private var image: NSImage? = nil
    @State private var isLoading = false
    @State private var errorMsg: String? = nil
    @State private var previewWrite: DispatchWorkItem?
    @State private var loadingURL: URL?
    
    var body: some View {
        ZStack {
            // Sfondo scuro professionale neutrale
            Color(NSColor.darkGray).opacity(0.12)
                .ignoresSafeArea()
            
            if let photo = selectedPhoto {
                GeometryReader { containerGeometry in
                    ZStack {
                        if let displayed = (showBefore ? originalImage : image) ?? image {
                            let imgFrame = calculateImageFrame(imageSize: displayed.size == .zero ? CGSize(width: 1, height: 1) : displayed.size, containerSize: containerGeometry.size)
                            Image(nsImage: displayed)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .padding(24)
                                .transition(.opacity.combined(with: .scale(scale: 0.98)))
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let pt):
                                        let localX = (pt.x + 24 - imgFrame.origin.x) / max(1, imgFrame.width)
                                        let localY = (pt.y + 24 - imgFrame.origin.y) / max(1, imgFrame.height)
                                        if (0...1).contains(localX), (0...1).contains(localY),
                                           let cg = displayed.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                                            cursorReadout = PreviewInteractionService.samplePixel(in: cg, normalizedPoint: CGPoint(x: localX, y: localY))
                                        }
                                    case .ended:
                                        cursorReadout = nil
                                    }
                                }
                                .onTapGesture { location in
                                    guard isEyedropperActive,
                                          let cg = (originalImage ?? displayed).cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                                    let localX = (location.x + 24 - imgFrame.origin.x) / max(1, imgFrame.width)
                                    let localY = (location.y + 24 - imgFrame.origin.y) / max(1, imgFrame.height)
                                    if (0...1).contains(localX), (0...1).contains(localY),
                                       let sample = PreviewInteractionService.samplePixel(in: cg, normalizedPoint: CGPoint(x: localX, y: localY)) {
                                        adjustments.whiteBalance = PreviewInteractionService.computeWhiteBalanceFromNeutralSample(
                                            r: sample.r / 100.0,
                                            g: sample.g / 100.0,
                                            b: sample.b / 100.0
                                        )
                                        isEyedropperActive = false
                                    }
                                }

                            if isEyedropperActive {
                                VStack {
                                    HStack {
                                        Label("Clicca su un punto neutro per WB", systemImage: "eyedropper")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(.ultraThinMaterial, in: Capsule())
                                            .padding(16)
                                        Spacer()
                                    }
                                    Spacer()
                                }
                            }

                            // Interactive retouch spot overlays
                            if !showBefore && !isCropModeActive && !adjustments.retouchOperations.isEmpty {
                                ForEach($adjustments.retouchOperations) { $op in
                                    let px = imgFrame.origin.x + op.x * imgFrame.width
                                    let py = imgFrame.origin.y + op.y * imgFrame.height
                                    let rad = max(10, op.radius * min(imgFrame.width, imgFrame.height))
                                    Circle()
                                        .stroke(op.kind == .contentAware ? Color.orange : Color.cyan, lineWidth: 1.5)
                                        .frame(width: rad * 2, height: rad * 2)
                                        .position(x: px, y: py)
                                        .gesture(DragGesture().onChanged { val in
                                            op.x = min(1, max(0, (val.location.x - imgFrame.origin.x) / max(1, imgFrame.width)))
                                            op.y = min(1, max(0, (val.location.y - imgFrame.origin.y) / max(1, imgFrame.height)))
                                        })
                                }
                            }

                            if showBefore {
                                VStack {
                                    HStack {
                                        Text("ORIGINALE")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.ultraThinMaterial, in: Capsule())
                                            .padding(16)
                                        Spacer()
                                    }
                                    Spacer()
                                }
                            }
                            
                            if isCropModeActive, !showBefore, let original = originalImage {
                                let imgFrame = calculateImageFrame(imageSize: original.size, containerSize: containerGeometry.size)
                                CropOverlayView(
                                    imageFrame: imgFrame,
                                    adjustments: $adjustments,
                                    imageSize: original.size
                                )
                                .frame(width: containerGeometry.size.width, height: containerGeometry.size.height)
                            }
                        } else if isLoading {
                            ProgressView()
                                .controlSize(.large)
                                .colorScheme(.dark)
                                .position(x: containerGeometry.size.width / 2, y: containerGeometry.size.height / 2)
                        } else if let error = errorMsg {
                            VStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.system(size: 32))
                                    .foregroundColor(.red)
                                Text(error)
                                    .foregroundColor(.secondary)
                            }
                            .position(x: containerGeometry.size.width / 2, y: containerGeometry.size.height / 2)
                        }
                    }
                }
                .onAppear {
                    loadImage(for: photo)
                }
                .onChange(of: photo) {
                    loadImage(for: photo)
                }
                .onChange(of: adjustments) {
                    applyAdjustments()
                }
                .onChange(of: isCropModeActive) {
                    applyAdjustments()
                }
            } else {
                emptyStateView
            }
        }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: 48))
                .foregroundColor(.secondary.opacity(0.3))
            
            Text("Nessuna foto selezionata")
                .font(.title3)
                .fontWeight(.medium)
                .foregroundColor(.secondary)
            
            Text("Seleziona un elemento nella colonna di sinistra per visualizzare la foto a schermo intero.")
                .font(.callout)
                .foregroundColor(.secondary.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
    }
    
    private func calculateImageFrame(imageSize: CGSize, containerSize: CGSize) -> CGRect {
        let padding: CGFloat = 24
        let availW = max(10, containerSize.width - padding * 2)
        let availH = max(10, containerSize.height - padding * 2)
        
        let imgAspect = imageSize.width / imageSize.height
        let availAspect = availW / availH
        
        var w: CGFloat = 0
        var h: CGFloat = 0
        
        if imgAspect > availAspect {
            w = availW
            h = w / imgAspect
        } else {
            h = availH
            w = h * imgAspect
        }
        
        let x = (containerSize.width - w) / 2
        let y = (containerSize.height - h) / 2
        
        return CGRect(x: x, y: y, width: w, height: h)
    }
    
    private func loadImage(for photo: PhotoItem) {
        previewWrite?.cancel()
        loadingURL = photo.url
        isLoading = true
        originalImage = nil
        image = nil
        errorMsg = nil

        if !isCropModeActive, let root = catalogURL,
           let cacheURL = try? CatalogStore(root: root).previewURL(for: photo.url, adjustments: adjustments),
           let cached = NSImage(contentsOf: cacheURL) {
            image = cached
        }
        
        DispatchQueue.global(qos: .userInteractive).async {
            // Per l'anteprima centrale, carichiamo a 1800px per eccellente nitidezza Retina
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1800,
                kCGImageSourceShouldCache: true
            ]
            
            guard let source = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
                  let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                DispatchQueue.main.async {
                    guard self.loadingURL == photo.url else { return }
                    self.errorMsg = "Errore nel caricamento del file"
                    self.isLoading = false
                }
                return
            }
            
            let nsImage = NSImage(cgImage: cgImage, size: .zero)
            DispatchQueue.main.async {
                guard self.loadingURL == photo.url else { return }
                self.originalImage = nsImage
                self.applyAdjustments()
                self.isLoading = false
            }
        }
    }
    
    private func applyAdjustments() {
        guard let original = originalImage else { return }
        
        let hasNonCropAdjustments = adjustments.hasNonCropAdjustments
                                    
        let shouldApplyCrop = !isCropModeActive && (
            adjustments.cropWidth < 1.0 ||
            adjustments.cropHeight < 1.0 ||
            adjustments.cropX > 0.0 ||
            adjustments.cropY > 0.0
        )
        
        if !hasNonCropAdjustments && !shouldApplyCrop {
            withAnimation(.easeOut(duration: 0.15)) {
                self.image = original
            }
            schedulePreview(original)
            return
        }
        
        // Applica la pipeline unificata Core Image / Metal (Linear Wide-Gamut 16-bit)
        guard let tiffRepresentation = original.tiffRepresentation,
              let ciImage = CIImage(data: tiffRepresentation) else {
            self.image = original
            return
        }

        if let cgImage = RenderPipeline.shared.renderCGImage(
            from: ciImage,
            adjustments: adjustments,
            isCropModeActive: isCropModeActive
        ) {
            let filteredNSImage = NSImage(cgImage: cgImage, size: .zero)
            withAnimation(.easeOut(duration: 0.15)) {
                self.image = filteredNSImage
            }
            if !isCropModeActive { schedulePreview(filteredNSImage) }
        } else {
            self.image = original
        }
    }

    private func schedulePreview(_ preview: NSImage) {
        guard let photo = selectedPhoto, let root = catalogURL, !isCropModeActive else { return }
        previewWrite?.cancel()
        let settings = adjustments
        let work = DispatchWorkItem {
            guard let tiff = preview.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let data = bitmap.representation(using: .png, properties: [:]) else { return }
            let store = CatalogStore(root: root)
            DispatchQueue.global(qos: .utility).async {
                do { try store.savePreview(data, for: photo.url, adjustments: settings) }
                catch { print("Impossibile salvare l'anteprima: \(error)") }
            }
        }
        previewWrite = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

}
