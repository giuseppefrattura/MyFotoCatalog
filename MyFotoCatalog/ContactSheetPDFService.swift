//
//  ContactSheetPDFService.swift
//  MyFotoCatalog
//

import Foundation
import CoreGraphics
import ImageIO
import AppKit

enum ContactSheetPageSize: String, CaseIterable, Identifiable {
    case a4 = "A4"
    case a3 = "A3"
    case letter = "Letter"

    var id: String { rawValue }

    var cgSize: CGSize {
        switch self {
        case .a4: return CGSize(width: 595.28, height: 841.89)
        case .a3: return CGSize(width: 841.89, height: 1190.55)
        case .letter: return CGSize(width: 612, height: 792)
        }
    }
}

enum ContactSheetPDFService {
    static func generatePDF(photos: [PhotoItem],
                            outputURL: URL,
                            pageSize: ContactSheetPageSize = .a4,
                            darkBackground: Bool = false,
                            columns: Int = 3,
                            title: String = "MyFotoCatalog — Contact Sheet") -> Bool {
        guard !photos.isEmpty else { return false }
        let safeCols = max(1, min(6, columns))
        var mediaBox = CGRect(origin: .zero, size: pageSize.cgSize)
        guard let context = CGContext(outputURL as CFURL, mediaBox: &mediaBox, nil) else { return false }

        let margin: CGFloat = 36
        let headerHeight: CGFloat = 34
        let gap: CGFloat = 14
        let captionHeight: CGFloat = 24
        let usableW = mediaBox.width - margin * 2
        let usableH = mediaBox.height - margin * 2 - headerHeight
        let cellW = (usableW - gap * CGFloat(safeCols - 1)) / CGFloat(safeCols)
        let imgH = cellW * 0.72
        let cellH = imgH + captionHeight
        let rowsPerPage = max(1, Int((usableH + gap) / (cellH + gap)))
        let perPage = safeCols * rowsPerPage

        let bgColor = darkBackground ? NSColor(white: 0.08, alpha: 1).cgColor : NSColor.white.cgColor
        let fgColor = darkBackground ? NSColor.white : NSColor.black
        let subColor = darkBackground ? NSColor(white: 0.75, alpha: 1) : NSColor.darkGray

        for pageStart in stride(from: 0, to: photos.count, by: perPage) {
            let slice = Array(photos[pageStart..<min(photos.count, pageStart + perPage)])
            context.beginPage(mediaBox: &mediaBox)
            context.setFillColor(bgColor)
            context.fill(mediaBox)

            let nsCtx = NSGraphicsContext(cgContext: context, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx

            // Title header
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 13),
                .foregroundColor: fgColor
            ]
            (title as NSString).draw(at: NSPoint(x: margin, y: mediaBox.height - margin - 18), withAttributes: titleAttrs)

            let pageText = "Pagina \(pageStart / perPage + 1)"
            let pageAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10),
                .foregroundColor: subColor
            ]
            (pageText as NSString).draw(at: NSPoint(x: mediaBox.width - margin - 60, y: mediaBox.height - margin - 16), withAttributes: pageAttrs)

            for (idx, photo) in slice.enumerated() {
                let col = idx % safeCols
                let row = idx / safeCols
                let x = margin + CGFloat(col) * (cellW + gap)
                let topY = mediaBox.height - margin - headerHeight - CGFloat(row) * (cellH + gap)
                let imgRect = CGRect(x: x, y: topY - imgH, width: cellW, height: imgH)

                // Thumbnail frame
                context.setStrokeColor(darkBackground ? NSColor(white: 0.25, alpha: 1).cgColor : NSColor(white: 0.85, alpha: 1).cgColor)
                context.setLineWidth(0.75)
                context.stroke(imgRect)

                if let src = CGImageSourceCreateWithURL(photo.url as CFURL, nil),
                   let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 480
                   ] as CFDictionary) {
                    let iw = CGFloat(thumb.width)
                    let ih = CGFloat(thumb.height)
                    let scale = min((imgRect.width - 4) / max(1, iw), (imgRect.height - 4) / max(1, ih))
                    let dw = iw * scale
                    let dh = ih * scale
                    let drawRect = CGRect(x: imgRect.midX - dw / 2, y: imgRect.midY - dh / 2, width: dw, height: dh)
                    context.draw(thumb, in: drawRect)
                }

                // Pick / Reject badge
                if photo.flag == .pick {
                    context.setStrokeColor(NSColor.systemGreen.cgColor)
                    context.setLineWidth(2.0)
                    context.strokeEllipse(in: CGRect(x: imgRect.maxX - 16, y: imgRect.maxY - 16, width: 11, height: 11))
                } else if photo.flag == .reject {
                    context.setStrokeColor(NSColor.systemRed.cgColor)
                    context.setLineWidth(2.0)
                    context.move(to: CGPoint(x: imgRect.maxX - 15, y: imgRect.maxY - 15))
                    context.addLine(to: CGPoint(x: imgRect.maxX - 5, y: imgRect.maxY - 5))
                    context.move(to: CGPoint(x: imgRect.maxX - 5, y: imgRect.maxY - 15))
                    context.addLine(to: CGPoint(x: imgRect.maxX - 15, y: imgRect.maxY - 5))
                    context.strokePath()
                }

                // Caption & stars
                let nameAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 8.5),
                    .foregroundColor: fgColor
                ]
                (photo.name as NSString).draw(in: NSRect(x: x, y: imgRect.minY - 13, width: cellW, height: 11), withAttributes: nameAttrs)

                if photo.rating > 0 {
                    let stars = String(repeating: "★", count: photo.rating)
                    let starAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 8),
                        .foregroundColor: NSColor.systemOrange
                    ]
                    (stars as NSString).draw(at: NSPoint(x: x, y: imgRect.minY - 22), withAttributes: starAttrs)
                }
            }

            NSGraphicsContext.restoreGraphicsState()
            context.endPage()
        }

        context.closePDF()
        return FileManager.default.fileExists(atPath: outputURL.path)
    }
}
