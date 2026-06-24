//
//  CenterPreviewView.swift
//  MyFotoCatalog
//

import SwiftUI
import ImageIO


struct CenterPreviewView: View {
    let selectedPhoto: PhotoItem?
    @Binding var adjustments: AdjustmentSettings
    @Binding var isCropModeActive: Bool
    
    @State private var originalImage: NSImage? = nil
    @State private var image: NSImage? = nil
    @State private var isLoading = false
    @State private var errorMsg: String? = nil
    
    var body: some View {
        ZStack {
            // Sfondo scuro professionale neutrale
            Color(NSColor.darkGray).opacity(0.12)
                .ignoresSafeArea()
            
            if let photo = selectedPhoto {
                GeometryReader { containerGeometry in
                    ZStack {
                        if let img = image {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .padding(24)
                                .transition(.opacity.combined(with: .scale(scale: 0.98)))
                            
                            if isCropModeActive, let original = originalImage {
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
        isLoading = true
        originalImage = nil
        image = nil
        errorMsg = nil
        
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
                    self.errorMsg = "Errore nel caricamento del file"
                    self.isLoading = false
                }
                return
            }
            
            let nsImage = NSImage(cgImage: cgImage, size: .zero)
            DispatchQueue.main.async {
                self.originalImage = nsImage
                self.applyAdjustments()
                self.isLoading = false
            }
        }
    }
    
    private func applyAdjustments() {
        guard let original = originalImage else { return }
        
        let hasNonCropAdjustments = adjustments.exposure != 0.0 ||
                                    adjustments.contrast != 1.0 ||
                                    adjustments.saturationGlobal != 1.0 ||
                                    adjustments.sharpness != 0.0 ||
                                    adjustments.satRed != 0.0 ||
                                    adjustments.satOrange != 0.0 ||
                                    adjustments.satYellow != 0.0 ||
                                    adjustments.satGreen != 0.0 ||
                                    adjustments.satAqua != 0.0 ||
                                    adjustments.satBlue != 0.0 ||
                                    adjustments.satPurple != 0.0 ||
                                    adjustments.satMagenta != 0.0
                                    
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
            return
        }
        
        // Applica filtri Core Image
        guard let tiffRepresentation = original.tiffRepresentation,
              let ciImage = CIImage(data: tiffRepresentation) else {
            self.image = original
            return
        }
        
        var filteredImage = ciImage
        
        // 1. Esposizione (CIExposureAdjust)
        if adjustments.exposure != 0.0 {
            let filter = CIFilter(name: "CIExposureAdjust")
            filter?.setValue(filteredImage, forKey: kCIInputImageKey)
            filter?.setValue(Float(adjustments.exposure), forKey: kCIInputEVKey)
            if let output = filter?.outputImage {
                filteredImage = output
            }
        }
        
        // 2. Contrasto (CIColorControls)
        if adjustments.contrast != 1.0 {
            let filter = CIFilter(name: "CIColorControls")
            filter?.setValue(filteredImage, forKey: kCIInputImageKey)
            filter?.setValue(Float(adjustments.contrast), forKey: kCIInputContrastKey)
            if let output = filter?.outputImage {
                filteredImage = output
            }
        }
        
        // 3. Saturazione globale ed HSL (via HSLShader)
        if let hslOutput = HSLShader.shared.applyHSL(to: filteredImage, settings: adjustments) {
            filteredImage = hslOutput
        }
        
        // 4. Nitidezza (CIUnsharpMask)
        if adjustments.sharpness > 0.0 {
            let filter = CIFilter(name: "CIUnsharpMask")
            filter?.setValue(filteredImage, forKey: kCIInputImageKey)
            filter?.setValue(2.5, forKey: kCIInputRadiusKey)
            filter?.setValue(adjustments.sharpness / 100.0 * 1.5, forKey: kCIInputIntensityKey)
            if let output = filter?.outputImage {
                filteredImage = output
            }
        }
        
        // 5. Ritaglio (Crop) - solo se NON siamo in Crop Mode
        if shouldApplyCrop {
            let W = filteredImage.extent.width
            let H = filteredImage.extent.height
            
            let cropPixelX = adjustments.cropX * W
            let cropPixelY = (1.0 - adjustments.cropY - adjustments.cropHeight) * H
            let cropPixelW = adjustments.cropWidth * W
            let cropPixelH = adjustments.cropHeight * H
            
            let cropRect = CGRect(x: cropPixelX, y: cropPixelY, width: cropPixelW, height: cropPixelH)
            filteredImage = filteredImage.cropped(to: cropRect)
        }
        
        let context = CIContext(options: nil)
        if let cgImage = context.createCGImage(filteredImage, from: filteredImage.extent) {
            let filteredNSImage = NSImage(cgImage: cgImage, size: .zero)
            withAnimation(.easeOut(duration: 0.15)) {
                self.image = filteredNSImage
            }
        } else {
            self.image = original
        }
    }

}
