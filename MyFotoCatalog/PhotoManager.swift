//
//  PhotoManager.swift
//  MyFotoCatalog
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import Combine

@MainActor
class PhotoManager: ObservableObject {
    @Published var catalogURL: URL? = nil
    @Published var photos: [PhotoItem] = []
    @Published var groupedPhotos: [String: [PhotoItem]] = [:] // YYYY-MM-DD -> [PhotoItem]
    @Published var availableDates: [String] = [] // Ordinate decrescente
    @Published var isLoading: Bool = false
    @Published var importProgress: String? = nil
    
    private let bookmarkKey = "SelectedCatalogBookmarkData"
    
    init() {
        loadSavedCatalog()
    }
    
    
    
    // MARK: - Catalog Persistence
    
    func loadSavedCatalog() {
        guard let bookmarkData = UserDefaults.standard.data(forKey: bookmarkKey) else {
            return
        }
        
        do {
            var isStale = false
            let url = try URL(resolvingBookmarkData: bookmarkData,
                              options: .withSecurityScope,
                              relativeTo: nil,
                              bookmarkDataIsStale: &isStale)
            
            if isStale {
                print("Il bookmark è obsoleto, provo a ricrearlo...")
            }
            
            if url.startAccessingSecurityScopedResource() {
                self.catalogURL = url
                scanCatalog()
            } else {
                print("Impossibile accedere alla risorsa con i permessi del sandbox.")
            }
        } catch {
            print("Errore nel risolvere il bookmark: \(error)")
        }
    }
    
    func selectCatalog(completion: @escaping (Bool) -> Void) {
        let openPanel = NSOpenPanel()
        openPanel.title = "Seleziona Cartella Catalogo"
        openPanel.showsHiddenFiles = false
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.allowsMultipleSelection = false
        
        openPanel.begin { [weak self] response in
            guard let self = self else { return }
            if response == .OK, let url = openPanel.url {
                // Rilascia la cartella precedente se presente
                self.catalogURL?.stopAccessingSecurityScopedResource()
                
                // Richiedi l'accesso e salva il bookmark
                if url.startAccessingSecurityScopedResource() {
                    do {
                        let bookmarkData = try url.bookmarkData(options: .withSecurityScope,
                                                                 includingResourceValuesForKeys: nil,
                                                                 relativeTo: nil)
                        UserDefaults.standard.set(bookmarkData, forKey: self.bookmarkKey)
                        
                        DispatchQueue.main.async {
                            self.catalogURL = url
                            self.scanCatalog()
                            completion(true)
                        }
                    } catch {
                        print("Errore nel salvare il bookmark: \(error)")
                        url.stopAccessingSecurityScopedResource()
                        completion(false)
                    }
                } else {
                    completion(false)
                }
            } else {
                completion(false)
            }
        }
    }
    
    func resetCatalog() {
        catalogURL?.stopAccessingSecurityScopedResource()
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        catalogURL = nil
        photos = []
        groupedPhotos = [:]
        availableDates = []
    }
    
    // MARK: - Scan Directory
    
    func scanCatalog() {
        guard let catalogURL = catalogURL else { return }
        
        self.isLoading = true
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let fileManager = FileManager.default
            var loadedPhotos: [PhotoItem] = []
            
            // Definiamo i tipi di file immagine accettati
            let allowedExtensions = ["jpg", "jpeg", "png", "heic", "heif", "tiff", "tif", "gif", "webp", "raw", "dng", "cr2", "cr3", "nef", "arw", "orf", "raf", "rw2", "pef", "srw"]
            
            do {
                let keys: [URLResourceKey] = [.isDirectoryKey]
                let contents = try fileManager.contentsOfDirectory(at: catalogURL,
                                                                   includingPropertiesForKeys: keys,
                                                                   options: [.skipsHiddenFiles])
                
                // Filtriamo solo le cartelle che corrispondono a date (formato AAAA-MM-GG)
                let datePattern = "^\\d{4}-\\d{2}-\\d{2}$"
                let regex = try NSRegularExpression(pattern: datePattern)
                
                for folderURL in contents {
                    let resourceValues = try folderURL.resourceValues(forKeys: Set(keys))
                    guard resourceValues.isDirectory == true else { continue }
                    
                    let folderName = folderURL.lastPathComponent
                    let range = NSRange(location: 0, length: folderName.utf16.count)
                    if regex.firstMatch(in: folderName, options: [], range: range) != nil {
                        // Trovata una cartella di data, scansiamo i file all'interno
                        let fileContents = try fileManager.contentsOfDirectory(at: folderURL,
                                                                               includingPropertiesForKeys: [.fileSizeKey, .creationDateKey],
                                                                               options: [.skipsHiddenFiles])
                        
                        for fileURL in fileContents {
                            let ext = fileURL.pathExtension.lowercased()
                            guard allowedExtensions.contains(ext) else { continue }
                            
                            // Estrazione metadati
                            let (dateShot, make, model, width, height) = self.extractMetadata(from: fileURL)
                            let fileSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
                            
                            let item = PhotoItem(url: fileURL,
                                                 dateShot: dateShot,
                                                 formattedDate: folderName,
                                                 fileSize: fileSize,
                                                 cameraMake: make,
                                                 cameraModel: model,
                                                 width: width,
                                                 height: height)
                            loadedPhotos.append(item)
                        }
                    }
                }
            } catch {
                print("Errore nella scansione del catalogo: \(error)")
            }
            
            // Ordina le foto per data di scatto decrescente
            loadedPhotos.sort { $0.dateShot > $1.dateShot }
            
            // Raggruppa le foto
            let grouped = Dictionary(grouping: loadedPhotos) { $0.formattedDate }
            let sortedDates = grouped.keys.sorted(by: >)
            
            DispatchQueue.main.async {
                self.photos = loadedPhotos
                self.groupedPhotos = grouped
                self.availableDates = sortedDates
                self.isLoading = false
            }
        }
    }
    
    // MARK: - Extract EXIF Metadata
    
    nonisolated private func extractMetadata(from url: URL) -> (dateShot: Date, make: String?, model: String?, width: Int?, height: Int?) {
        var dateShot = Date()
        var make: String? = nil
        var model: String? = nil
        var width: Int? = nil
        var height: Int? = nil
        
        // Data di fallback del file
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let creationDate = attributes[.creationDate] as? Date {
            dateShot = creationDate
        }
        
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return (dateShot, make, model, width, height)
        }
        
        if let imageProperties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any] {
            // Dimensioni pixel
            width = imageProperties[kCGImagePropertyPixelWidth] as? Int
            height = imageProperties[kCGImagePropertyPixelHeight] as? Int
            
            // Fotocamera info
            if let tiff = imageProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                make = tiff[kCGImagePropertyTIFFMake] as? String
                model = tiff[kCGImagePropertyTIFFModel] as? String
                
                if let tiffDateTime = tiff[kCGImagePropertyTIFFDateTime] as? String {
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
                    if let date = formatter.date(from: tiffDateTime) {
                        dateShot = date
                    }
                }
            }
            
            // EXIF info specifica (sovrascrive data se presente)
            if let exif = imageProperties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                if let originalDateTime = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
                    if let date = formatter.date(from: originalDateTime) {
                        dateShot = date
                    }
                }
            }
        }
        
        return (dateShot, make, model, width, height)
    }
    
    // MARK: - Import Photos
    
    func importPhotos(completion: @escaping (Int) -> Void) {
        guard let catalogURL = catalogURL else { return }
        
        let openPanel = NSOpenPanel()
        openPanel.title = "Seleziona le foto da importare"
        openPanel.showsHiddenFiles = false
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = true
        
        // Tipi di file immagine uti standard inclusi i RAW
        let imageTypes: [UTType] = [.image, .jpeg, .png, .heic, .tiff, .gif, .rawImage]
        openPanel.allowedContentTypes = imageTypes
        
        openPanel.begin { [weak self] response in
            guard let self = self else { return }
            if response == .OK && !openPanel.urls.isEmpty {
                let urls = openPanel.urls
                self.isLoading = true
                self.importProgress = "Avvio importazione..."
                
                DispatchQueue.global(qos: .userInitiated).async {
                    let fileManager = FileManager.default
                    var importedCount = 0
                    
                    let folderDateFormatter = DateFormatter()
                    folderDateFormatter.dateFormat = "yyyy-MM-dd"
                    
                    for (index, sourceURL) in urls.enumerated() {
                        DispatchQueue.main.async {
                            self.importProgress = "Importazione foto \(index + 1) di \(urls.count)..."
                        }
                        
                        // Leggi data scatto
                        let (dateShot, _, _, _, _) = self.extractMetadata(from: sourceURL)
                        
                        // Genera nome cartella AAAA-MM-GG
                        let folderName = folderDateFormatter.string(from: dateShot)
                        let targetFolderURL = catalogURL.appendingPathComponent(folderName)
                        
                        do {
                            // Crea la cartella se non esiste
                            if !fileManager.fileExists(atPath: targetFolderURL.path) {
                                try fileManager.createDirectory(at: targetFolderURL,
                                                                 withIntermediateDirectories: true,
                                                                 attributes: nil)
                            }
                            
                            // Determina nome file univoco nel target
                            var fileName = sourceURL.lastPathComponent
                            var targetFileURL = targetFolderURL.appendingPathComponent(fileName)
                            var counter = 1
                            
                            let nameWithoutExt = sourceURL.deletingPathExtension().lastPathComponent
                            let ext = sourceURL.pathExtension
                            
                            while fileManager.fileExists(atPath: targetFileURL.path) {
                                fileName = "\(nameWithoutExt)_\(counter).\(ext)"
                                targetFileURL = targetFolderURL.appendingPathComponent(fileName)
                                counter += 1
                            }
                            
                            // Copia il file nel catalogo
                            try fileManager.copyItem(at: sourceURL, to: targetFileURL)
                            importedCount += 1
                        } catch {
                            print("Errore durante l'importazione di \(sourceURL.lastPathComponent): \(error)")
                        }
                    }
                    
                    // Esegui scansione per rinfrescare la UI su thread principale
                    DispatchQueue.main.async {
                        self.scanCatalog()
                    }
                    
                    DispatchQueue.main.async {
                        self.importProgress = nil
                        completion(importedCount)
                    }
                }
            } else {
                completion(0)
            }
        }
    }
    
    // MARK: - Delete Photo
    
    func deletePhoto(_ photo: PhotoItem, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let fileManager = FileManager.default
            
            do {
                // Sposta nel cestino per sicurezza dell'utente
                var resultingURL: NSURL? = nil
                try fileManager.trashItem(at: photo.url, resultingItemURL: &resultingURL)
                
                // Se la cartella genitore (la cartella data) è vuota, eliminiamola
                let parentFolder = photo.url.deletingLastPathComponent()
                let folderContents = try fileManager.contentsOfDirectory(at: parentFolder,
                                                                         includingPropertiesForKeys: nil,
                                                                         options: [.skipsHiddenFiles])
                if folderContents.isEmpty {
                    try fileManager.removeItem(at: parentFolder)
                }
                
                // Rinfresca il catalogo su thread principale
                DispatchQueue.main.async {
                    self.scanCatalog()
                }
                
                DispatchQueue.main.async {
                    completion(true)
                }
            } catch {
                print("Errore nell'eliminazione del file: \(error)")
                DispatchQueue.main.async {
                    completion(false)
                }
            }
        }
    }
    
    // MARK: - Save Photo Adjustments (Exposure, Contrast & HSL)
    
    func saveAdjustedPhoto(_ photo: PhotoItem, adjustments: AdjustmentSettings, completion: @escaping (Bool) -> Void) {
        let url = photo.url
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            
            let uti = CGImageSourceGetType(imageSource) ?? UTType.jpeg.identifier as CFString
            let success = self.renderAndSaveImage(sourceURL: url, targetURL: url, uti: uti, adjustments: adjustments)
            
            DispatchQueue.main.async {
                if success {
                    self.scanCatalog()
                }
                completion(success)
            }
        }
    }
    
    // MARK: - Export Photo as JPEG
    
    func exportPhotoAsJPEG(_ photo: PhotoItem, adjustments: AdjustmentSettings, completion: @escaping (Bool) -> Void) {
        let savePanel = NSSavePanel()
        savePanel.title = "Esporta come JPEG"
        savePanel.allowedContentTypes = [.jpeg]
        savePanel.nameFieldStringValue = photo.url.deletingPathExtension().lastPathComponent + "_modificata.jpg"
        
        savePanel.begin { [weak self] response in
            guard let self = self else { return }
            if response == .OK, let targetURL = savePanel.url {
                self.isLoading = true
                
                DispatchQueue.global(qos: .userInitiated).async {
                    let success = self.renderAndSaveImage(sourceURL: photo.url, targetURL: targetURL, uti: UTType.jpeg.identifier as CFString, adjustments: adjustments)
                    
                    DispatchQueue.main.async {
                        self.isLoading = false
                        completion(success)
                    }
                }
            } else {
                completion(false)
            }
        }
    }
    
    // MARK: - Core Image Rendering Engine
    
    private func renderAndSaveImage(sourceURL: URL, targetURL: URL, uti: CFString, adjustments: AdjustmentSettings) -> Bool {
        guard let imageSource = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            return false
        }
        
        let ciImage = CIImage(cgImage: cgImage)
        let context = CIContext(options: nil)
        var filteredImage = ciImage
        
        // 1. Esposizione
        if adjustments.exposure != 0.0 {
            let filter = CIFilter(name: "CIExposureAdjust")
            filter?.setValue(filteredImage, forKey: kCIInputImageKey)
            filter?.setValue(Float(adjustments.exposure), forKey: kCIInputEVKey)
            if let output = filter?.outputImage {
                filteredImage = output
            }
        }
        
        // 2. Contrasto
        if adjustments.contrast != 1.0 {
            let filter = CIFilter(name: "CIColorControls")
            filter?.setValue(filteredImage, forKey: kCIInputImageKey)
            filter?.setValue(Float(adjustments.contrast), forKey: kCIInputContrastKey)
            if let output = filter?.outputImage {
                filteredImage = output
            }
        }
        
        // 3. Saturazione globale ed HSL
        if let hslOutput = HSLShader.shared.applyHSL(to: filteredImage, settings: adjustments) {
            filteredImage = hslOutput
        }
        
        // 4. Nitidezza
        if adjustments.sharpness > 0.0 {
            let filter = CIFilter(name: "CIUnsharpMask")
            filter?.setValue(filteredImage, forKey: kCIInputImageKey)
            filter?.setValue(2.5, forKey: kCIInputRadiusKey)
            filter?.setValue(adjustments.sharpness / 100.0 * 1.5, forKey: kCIInputIntensityKey)
            if let output = filter?.outputImage {
                filteredImage = output
            }
        }
        
        // 5. Ritaglio
        if adjustments.cropWidth < 1.0 || adjustments.cropHeight < 1.0 || adjustments.cropX > 0.0 || adjustments.cropY > 0.0 {
            let W = filteredImage.extent.width
            let H = filteredImage.extent.height
            
            let cropPixelX = adjustments.cropX * W
            let cropPixelY = (1.0 - adjustments.cropY - adjustments.cropHeight) * H
            let cropPixelW = adjustments.cropWidth * W
            let cropPixelH = adjustments.cropHeight * H
            
            let cropRect = CGRect(x: cropPixelX, y: cropPixelY, width: cropPixelW, height: cropPixelH)
            filteredImage = filteredImage.cropped(to: cropRect)
        }
        
        guard let renderedCGImage = context.createCGImage(filteredImage, from: filteredImage.extent) else {
            return false
        }
        
        guard let destination = CGImageDestinationCreateWithURL(targetURL as CFURL, uti, 1, nil) else {
            return false
        }
        
        CGImageDestinationAddImage(destination, renderedCGImage, nil)
        return CGImageDestinationFinalize(destination)
    }
}
