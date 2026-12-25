//
//  CropOverlayView.swift
//  MyFotoCatalog
//

import SwiftUI

struct CropOverlayView: View {
    let imageFrame: CGRect
    @Binding var adjustments: AdjustmentSettings
    let imageSize: CGSize
    
    // Stati per memorizzare i valori iniziali del drag
    @State private var dragStartCropX: Double = 0
    @State private var dragStartCropY: Double = 0
    @State private var dragStartCropWidth: Double = 0
    @State private var dragStartCropHeight: Double = 0
    @State private var activeDrag: DragType? = nil
    
    enum DragType {
        case center
        case topLeft, topRight, bottomLeft, bottomRight
    }
    
    var body: some View {
        ZStack {
            // 1. Sfondo scuro semitrasparente con ritaglio/cutout per il box attivo
            CropOverlayShape(cropRect: CGRect(
                x: adjustments.cropX,
                y: adjustments.cropY,
                width: adjustments.cropWidth,
                height: adjustments.cropHeight
            ))
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .frame(width: imageFrame.width, height: imageFrame.height)
            .position(x: imageFrame.midX, y: imageFrame.midY)
            
            // Calcolo dimensioni fisiche del box sul display
            let boxW = adjustments.cropWidth * imageFrame.width
            let boxH = adjustments.cropHeight * imageFrame.height
            let boxX = imageFrame.origin.x + adjustments.cropX * imageFrame.width
            let boxY = imageFrame.origin.y + adjustments.cropY * imageFrame.height
            
            // 2. Il rettangolo di ritaglio attivo con griglia ed angoli interattivi
            ZStack {
                // Sfondo impercettibile per ricevere i drag al centro del box
                Color.black.opacity(0.01)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { gesture in
                                handleDrag(type: .center, gesture: gesture)
                            }
                            .onEnded { _ in
                                activeDrag = nil
                            }
                    )
                
                // Bordo esterno bianco
                Rectangle()
                    .stroke(Color.white, lineWidth: 1.5)
                
                // Griglia dei Terzi (stile Lightroom)
                VStack {
                    Spacer()
                    Divider().background(Color.white.opacity(0.4))
                    Spacer()
                    Divider().background(Color.white.opacity(0.4))
                    Spacer()
                }
                
                HStack {
                    Spacer()
                    Divider().background(Color.white.opacity(0.4))
                    Spacer()
                    Divider().background(Color.white.opacity(0.4))
                    Spacer()
                }
                
                // Angoli visualizzati a forma di "L"
                LCornerShape(corner: .topLeft)
                    .fill(Color.white)
                LCornerShape(corner: .topRight)
                    .fill(Color.white)
                LCornerShape(corner: .bottomLeft)
                    .fill(Color.white)
                LCornerShape(corner: .bottomRight)
                    .fill(Color.white)
            }
            .frame(width: boxW, height: boxH)
            .position(x: boxX + boxW / 2, y: boxY + boxH / 2)
            
            // 3. Maniglie trascinabili invisibili ma grandi (30x30pt) posizionate ai 4 angoli
            // Top-Left Handle
            makeInvisibleHandle(position: CGPoint(x: boxX, y: boxY), type: .topLeft)
            
            // Top-Right Handle
            makeInvisibleHandle(position: CGPoint(x: boxX + boxW, y: boxY), type: .topRight)
            
            // Bottom-Left Handle
            makeInvisibleHandle(position: CGPoint(x: boxX, y: boxY + boxH), type: .bottomLeft)
            
            // Bottom-Right Handle
            makeInvisibleHandle(position: CGPoint(x: boxX + boxW, y: boxY + boxH), type: .bottomRight)
        }
    }
    
    // Helper per creare hit target generosi per il drag
    private func makeInvisibleHandle(position: CGPoint, type: DragType) -> some View {
        Color.black.opacity(0.001) // Invisibile ma capta i tocchi
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
            .position(position)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        handleDrag(type: type, gesture: gesture)
                    }
                    .onEnded { _ in
                        activeDrag = nil
                    }
            )
    }
    
    // Gestore unico del trascinamento
    private func handleDrag(type: DragType, gesture: DragGesture.Value) {
        if activeDrag == nil {
            activeDrag = type
            dragStartCropX = adjustments.cropX
            dragStartCropY = adjustments.cropY
            dragStartCropWidth = adjustments.cropWidth
            dragStartCropHeight = adjustments.cropHeight
        }
        
        let deltaX = gesture.translation.width / imageFrame.width
        let deltaY = gesture.translation.height / imageFrame.height
        
        let isFree = adjustments.cropAspectRatio == .free
        
        // Calcolo del rapporto d'aspetto target per vincolare il ritaglio
        let R: Double
        if adjustments.cropAspectRatio == .original {
            R = imageSize.width / imageSize.height
        } else if adjustments.cropAspectRatio == .square {
            R = 1.0
        } else if adjustments.cropAspectRatio == .portrait {
            R = 0.8
        } else if adjustments.cropAspectRatio == .widescreen {
            R = 16.0 / 9.0
        } else {
            R = 1.0 // Fallback
        }
        
        // Rapporto normalizzato rispetto a larghezza/altezza fisiche
        let R_norm = R * (imageSize.height / imageSize.width)
        let minSize = 0.1 // Dimensione minima del crop (10%)
        
        switch type {
        case .center:
            let newX = max(0.0, min(1.0 - dragStartCropWidth, dragStartCropX + deltaX))
            let newY = max(0.0, min(1.0 - dragStartCropHeight, dragStartCropY + deltaY))
            adjustments.cropX = newX
            adjustments.cropY = newY
            
        case .topLeft:
            if isFree {
                let newX = max(0.0, min(dragStartCropX + deltaX, dragStartCropX + dragStartCropWidth - minSize))
                let newWidth = (dragStartCropX + dragStartCropWidth) - newX
                let newY = max(0.0, min(dragStartCropY + deltaY, dragStartCropY + dragStartCropHeight - minSize))
                let newHeight = (dragStartCropY + dragStartCropHeight) - newY
                
                adjustments.cropX = newX
                adjustments.cropWidth = newWidth
                adjustments.cropY = newY
                adjustments.cropHeight = newHeight
            } else {
                let maxW_x = dragStartCropX + dragStartCropWidth
                let maxW_y = (dragStartCropY + dragStartCropHeight) * R_norm
                let newWidth = max(minSize, min(dragStartCropWidth - deltaX, min(maxW_x, maxW_y)))
                let newHeight = newWidth / R_norm
                
                adjustments.cropX = (dragStartCropX + dragStartCropWidth) - newWidth
                adjustments.cropWidth = newWidth
                adjustments.cropY = (dragStartCropY + dragStartCropHeight) - newHeight
                adjustments.cropHeight = newHeight
            }
            
        case .topRight:
            if isFree {
                let newWidth = max(minSize, min(1.0 - dragStartCropX, dragStartCropWidth + deltaX))
                let newY = max(0.0, min(dragStartCropY + deltaY, dragStartCropY + dragStartCropHeight - minSize))
                let newHeight = (dragStartCropY + dragStartCropHeight) - newY
                
                adjustments.cropWidth = newWidth
                adjustments.cropY = newY
                adjustments.cropHeight = newHeight
            } else {
                let maxW_x = 1.0 - dragStartCropX
                let maxW_y = (dragStartCropY + dragStartCropHeight) * R_norm
                let newWidth = max(minSize, min(dragStartCropWidth + deltaX, min(maxW_x, maxW_y)))
                let newHeight = newWidth / R_norm
                
                adjustments.cropWidth = newWidth
                adjustments.cropY = (dragStartCropY + dragStartCropHeight) - newHeight
                adjustments.cropHeight = newHeight
            }
            
        case .bottomLeft:
            if isFree {
                let newX = max(0.0, min(dragStartCropX + deltaX, dragStartCropX + dragStartCropWidth - minSize))
                let newWidth = (dragStartCropX + dragStartCropWidth) - newX
                let newHeight = max(minSize, min(1.0 - dragStartCropY, dragStartCropHeight + deltaY))
                
                adjustments.cropX = newX
                adjustments.cropWidth = newWidth
                adjustments.cropHeight = newHeight
            } else {
                let maxW_x = dragStartCropX + dragStartCropWidth
                let maxW_y = (1.0 - dragStartCropY) * R_norm
                let newWidth = max(minSize, min(dragStartCropWidth - deltaX, min(maxW_x, maxW_y)))
                let newHeight = newWidth / R_norm
                
                adjustments.cropX = (dragStartCropX + dragStartCropWidth) - newWidth
                adjustments.cropWidth = newWidth
                adjustments.cropHeight = newHeight
            }
            
        case .bottomRight:
            if isFree {
                let newWidth = max(minSize, min(1.0 - dragStartCropX, dragStartCropWidth + deltaX))
                let newHeight = max(minSize, min(1.0 - dragStartCropY, dragStartCropHeight + deltaY))
                
                adjustments.cropWidth = newWidth
                adjustments.cropHeight = newHeight
            } else {
                let maxW_x = 1.0 - dragStartCropX
                let maxW_y = (1.0 - dragStartCropY) * R_norm
                let newWidth = max(minSize, min(dragStartCropWidth + deltaX, min(maxW_x, maxW_y)))
                let newHeight = newWidth / R_norm
                
                adjustments.cropWidth = newWidth
                adjustments.cropHeight = newHeight
            }
        }
    }
}

// Disegna l'overlay scuro con cutout trasparente
struct CropOverlayShape: Shape {
    let cropRect: CGRect // Coordinate normalizzate (0...1)
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Rettangolo esterno
        path.addRect(rect)
        
        // Rettangolo interno da ritagliare via (Cutout)
        let innerRect = CGRect(
            x: rect.origin.x + cropRect.origin.x * rect.width,
            y: rect.origin.y + cropRect.origin.y * rect.height,
            width: cropRect.width * rect.width,
            height: cropRect.height * rect.height
        )
        path.addRect(innerRect)
        return path
    }
}

// Disegna gli angoli grafici a "L"
struct LCornerShape: Shape {
    let corner: Corner
    
    enum Corner {
        case topLeft, topRight, bottomLeft, bottomRight
    }
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let length: CGFloat = 16
        let thickness: CGFloat = 3
        
        switch corner {
        case .topLeft:
            path.addRect(CGRect(x: 0, y: 0, width: length, height: thickness))
            path.addRect(CGRect(x: 0, y: 0, width: thickness, height: length))
        case .topRight:
            path.addRect(CGRect(x: rect.width - length, y: 0, width: length, height: thickness))
            path.addRect(CGRect(x: rect.width - thickness, y: 0, width: thickness, height: length))
        case .bottomLeft:
            path.addRect(CGRect(x: 0, y: rect.height - thickness, width: length, height: thickness))
            path.addRect(CGRect(x: 0, y: rect.height - length, width: thickness, height: length))
        case .bottomRight:
            path.addRect(CGRect(x: rect.width - length, y: rect.height - thickness, width: length, height: thickness))
            path.addRect(CGRect(x: rect.width - thickness, y: rect.height - length, width: thickness, height: length))
        }
        return path
    }
}
