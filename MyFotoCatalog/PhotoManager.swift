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
    @Published var isLoading: Bool = false
    @Published var importProgress: String? = nil
    @Published var libraryError: String? = nil
    @Published var albums: [LibraryAlbum] = []
    @Published var deletedPhotos: [PhotoItem] = []
    @Published var classificationRevision = 0
    @Published var activeAlbumID: UUID? = nil
    @Published var albumContentRevision = 0
    @Published var presets: [AdjustmentPreset] = []
    
    private let bookmarkKey = "SelectedCatalogBookmarkData"
    private var scanGeneration = 0
    private var catalogRevision = 0
    private let classificationQueue = DispatchQueue(label: "MyFotoCatalog.classification", qos: .userInitiated)
    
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
                        CatalogRegistry.shared.record(url: url, bookmarkData: bookmarkData)
                        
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
        scanGeneration += 1
        catalogURL?.stopAccessingSecurityScopedResource()
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        catalogURL = nil
        photos = []
        deletedPhotos = []
        albums = []
        presets = []
        activeAlbumID = nil
        isLoading = false
        importProgress = nil
        libraryError = nil
    }
    
    // MARK: - Scan Directory
    
    func scanCatalog() {
        guard let catalogURL = catalogURL else { return }
        scanGeneration += 1
        let generation = scanGeneration
        let revision = catalogRevision
        
        self.isLoading = true
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let result: LibraryScanResult
            do {
                result = try LibraryScanService().scan(root: catalogURL)
            } catch {
                DispatchQueue.main.async {
                    guard self.catalogURL == catalogURL, self.scanGeneration == generation else { return }
                    self.libraryError = "Impossibile completare la scansione: \(error.localizedDescription)"
                    self.isLoading = false
                }
                return
            }

            DispatchQueue.main.async {
                guard self.catalogURL == catalogURL, self.scanGeneration == generation else { return }
                guard self.catalogRevision == revision else {
                    self.scanCatalog()
                    return
                }
                self.albums = result.albums
                self.deletedPhotos = result.deleted
                self.photos = result.photos
                self.presets = (try? PresetStore(root: catalogURL).loadAll()) ?? []
                self.classificationRevision += 1
                self.isLoading = false
            }
        }
    }

    func updateClassification(_ photo: PhotoItem, change: ClassificationChange) {
        guard let catalogURL else { return }
        classificationQueue.async { [weak self] in
            do {
                try LibraryDatabase(root: catalogURL).update(id: photo.id, change: change)
                DispatchQueue.main.async {
                    guard let self, self.catalogURL == catalogURL else { return }
                    self.catalogRevision += 1
                    guard let index = self.photos.firstIndex(where: { $0.id == photo.id }) else { return }
                    switch change {
                    case .rating(let rating): self.photos[index].rating = rating
                    case .flag(let flag): self.photos[index].flag = flag
                    case .label(let label): self.photos[index].label = label
                    }
                    self.classificationRevision += 1
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.catalogURL == catalogURL else { return }
                    self.libraryError = "Impossibile salvare la classificazione: \(error.localizedDescription)"
                }
            }
        }
    }

    func createAlbum(name: String, kind: String, query: String? = nil, parentID: UUID? = nil) -> Bool {
        guard let catalogURL else { return false }
        do {
            let db = try LibraryDatabase(root: catalogURL)
            _ = try db.createAlbum(name: name, parentID: parentID, kind: kind, query: query)
            catalogRevision += 1
            albums = try db.albums()
            return true
        } catch {
            libraryError = "Impossibile creare l'album: \(error.localizedDescription)"
            return false
        }
    }

    func updateAlbum(_ album: LibraryAlbum, name: String, query: String?) -> Bool {
        guard let catalogURL else { return false }
        do {
            let db = try LibraryDatabase(root: catalogURL)
            try db.updateAlbum(id: album.id, name: name, query: query)
            catalogRevision += 1
            albums = try db.albums()
            return true
        } catch {
            libraryError = "Impossibile aggiornare la raccolta: \(error.localizedDescription)"
            return false
        }
    }

    func deleteAlbum(_ album: LibraryAlbum) -> Bool {
        guard let catalogURL else { return false }
        do {
            let db = try LibraryDatabase(root: catalogURL)
            try db.deleteAlbum(id: album.id)
            catalogRevision += 1
            albums = try db.albums()
            return true
        } catch {
            libraryError = "Impossibile eliminare la raccolta. Se è una cartella, rimuovi prima le raccolte contenute."
            return false
        }
    }

    func addPhoto(_ photo: PhotoItem, to album: LibraryAlbum) -> Bool {
        addPhotos([photo], to: album)
    }

    func addPhotos(_ items: [PhotoItem], to album: LibraryAlbum) -> Bool {
        guard let catalogURL, !items.isEmpty else { return false }
        do {
            try LibraryDatabase(root: catalogURL).add(photoIDs: items.map(\.id), to: album.id)
            albumContentRevision += 1
            return true
        } catch {
            libraryError = "Impossibile aggiungere le foto: \(error.localizedDescription)"
            return false
        }
    }

    func removePhoto(_ photo: PhotoItem, from album: LibraryAlbum) -> Bool {
        guard let catalogURL else { return false }
        do {
            try LibraryDatabase(root: catalogURL).remove(photoID: photo.id, from: album.id)
            albumContentRevision += 1
            return true
        } catch {
            libraryError = "Impossibile rimuovere la foto dall'album: \(error.localizedDescription)"
            return false
        }
    }

    func photoIDs(in album: LibraryAlbum) -> Set<UUID> {
        guard let catalogURL else { return [] }
        do { return try LibraryDatabase(root: catalogURL).photoIDs(in: album.id) }
        catch { libraryError = "Impossibile leggere l'album: \(error.localizedDescription)"; return [] }
    }

    func orderedPhotoIDs(in album: LibraryAlbum) -> [UUID] {
        guard let catalogURL else { return [] }
        do { return try LibraryDatabase(root: catalogURL).orderedPhotoIDs(in: album.id) }
        catch { libraryError = "Impossibile leggere l'ordine dell'album: \(error.localizedDescription)"; return [] }
    }

    func movePhoto(id: UUID, before targetID: UUID?, in album: LibraryAlbum) -> [UUID]? {
        guard let catalogURL else { return nil }
        do {
            let updated = try LibraryDatabase(root: catalogURL).movePhoto(id: id, before: targetID, in: album.id)
            albumContentRevision += 1
            return updated
        } catch {
            libraryError = "Impossibile riordinare l'album: \(error.localizedDescription)"
            return nil
        }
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
                    var importedCount = 0
                    var duplicateCount = 0
                    
                    for (index, sourceURL) in urls.enumerated() {
                        DispatchQueue.main.async {
                            self.importProgress = "Importazione foto \(index + 1) di \(urls.count)..."
                        }
                        
                        do {
                            _ = try ImportService().copy(sourceURL, into: catalogURL)
                            importedCount += 1
                        } catch ImportService.ImportError.duplicate {
                            duplicateCount += 1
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
                        if duplicateCount > 0 { self.libraryError = "\(duplicateCount) duplicati identici non importati." }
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
        guard let catalogURL else { completion(false); return }
        do {
            try LibraryDatabase(root: catalogURL).setDeleted(true, id: photo.id)
            catalogRevision += 1
            photos.removeAll { $0.id == photo.id }
            deletedPhotos.append(photo)
            completion(true)
        } catch {
            libraryError = "Impossibile rimuovere la foto: \(error.localizedDescription)"
            completion(false)
        }
    }

    func restorePhoto(_ photo: PhotoItem) {
        guard let catalogURL else { return }
        do {
            guard FileManager.default.fileExists(atPath: photo.url.path) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            try LibraryDatabase(root: catalogURL).setDeleted(false, id: photo.id)
            catalogRevision += 1
            deletedPhotos.removeAll { $0.id == photo.id }
            photos.append(photo)
        } catch { libraryError = "Impossibile ripristinare la foto: \(error.localizedDescription)" }
    }
    
    // MARK: - Save Photo Adjustments (Exposure, Contrast & HSL)

    func saveAdjustedPhoto(_ photo: PhotoItem, adjustments: AdjustmentSettings, completion: @escaping (Bool) -> Void) {
        guard let catalogURL else { completion(false); return }
        do {
            try CatalogStore(root: catalogURL).save(adjustments, for: photo.url)
            completion(true)
        } catch {
            print("Errore nel salvataggio: \(error)")
            completion(false)
        }
    }

    func loadAdjustments(for photo: PhotoItem) throws -> AdjustmentSettings {
        guard let catalogURL else { throw CocoaError(.fileReadNoSuchFile) }
        return try CatalogStore(root: catalogURL).load(for: photo.url)
    }

    // MARK: - Presets (Ricette)

    func savePreset(name: String, adjustments: AdjustmentSettings) -> Bool {
        guard let catalogURL else { return false }
        do {
            let store = PresetStore(root: catalogURL)
            try store.save(AdjustmentPreset(name: name, adjustments: adjustments))
            presets = try store.loadAll()
            return true
        } catch {
            libraryError = "Impossibile salvare la ricetta: \(error.localizedDescription)"
            return false
        }
    }

    func deletePreset(_ preset: AdjustmentPreset) -> Bool {
        guard let catalogURL else { return false }
        do {
            let store = PresetStore(root: catalogURL)
            try store.delete(id: preset.id)
            presets = try store.loadAll()
            return true
        } catch {
            libraryError = "Impossibile eliminare la ricetta: \(error.localizedDescription)"
            return false
        }
    }

    func applyPreset(_ preset: AdjustmentPreset, groups: PresetGroups, to targetPhotos: [PhotoItem], completion: @escaping (Int) -> Void) {
        guard let catalogURL, !targetPhotos.isEmpty else { completion(0); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let store = CatalogStore(root: catalogURL)
            var applied = 0
            for photo in targetPhotos {
                do {
                    let current = try store.load(for: photo.url)
                    let updated = current.applying(preset.adjustments, groups: groups)
                    try store.save(updated, for: photo.url)
                    applied += 1
                } catch {
                    print("Errore nell'applicare la ricetta a \(photo.name): \(error)")
                }
            }
            DispatchQueue.main.async {
                completion(applied)
            }
        }
    }

    // MARK: - Auto Tone Batch & AI Variants

    func applyAutoTone(to targetPhotos: [PhotoItem], completion: @escaping ([UUID: AdjustmentSettings]) -> Void) {
        guard let catalogURL, !targetPhotos.isEmpty else { completion([:]); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let store = CatalogStore(root: catalogURL)
            var updatedMap: [UUID: AdjustmentSettings] = [:]
            for photo in targetPhotos {
                do {
                    let current = try store.load(for: photo.url)
                    if let autoSettings = AutoToneService.analyzeAndCompute(imageURL: photo.url, base: current) {
                        try store.save(autoSettings, for: photo.url)
                        updatedMap[photo.id] = autoSettings
                    }
                } catch {
                    print("Errore Auto Tone su \(photo.name): \(error)")
                }
            }
            DispatchQueue.main.async {
                completion(updatedMap)
            }
        }
    }

    func saveAIGeneratedVariant(_ imageData: Data, for photo: PhotoItem, completion: @escaping (URL?) -> Void) {
        let folder = photo.url.deletingLastPathComponent()
        let baseName = photo.url.deletingPathExtension().lastPathComponent
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: Date())
        let targetURL = folder.appendingPathComponent("\(baseName)_ai_\(stamp).png")

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try imageData.write(to: targetURL, options: .atomic)
                DispatchQueue.main.async {
                    self.scanCatalog()
                    completion(targetURL)
                }
            } catch {
                DispatchQueue.main.async {
                    self.libraryError = "Impossibile salvare la variante AI: \(error.localizedDescription)"
                    completion(nil)
                }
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
                // Export must never replace any existing file, including hard links
                // or photos that have not yet been scanned into the catalog.
                guard !FileManager.default.fileExists(atPath: targetURL.path) else {
                    completion(false)
                    return
                }
                self.isLoading = true
                
                DispatchQueue.global(qos: .userInitiated).async {
                    let success = ExportService().export(sourceURL: photo.url, targetURL: targetURL, uti: UTType.jpeg.identifier as CFString, adjustments: adjustments)
                    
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
    
    // MARK: - Export Instagram Carousel
    
    func exportInstagramCarousel(_ photo: PhotoItem, adjustments: AdjustmentSettings, completion: @escaping (Bool, URL?) -> Void) {
        let openPanel = NSOpenPanel()
        openPanel.title = "Seleziona cartella per il Carosello Instagram"
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false
        openPanel.allowsMultipleSelection = false
        openPanel.canCreateDirectories = true
        openPanel.prompt = "Esporta Qui"
        openPanel.message = "Scegli dove salvare le foto del carosello. Puoi creare una nuova cartella con il pulsante in basso."

        openPanel.begin { [weak self] response in
            guard let self = self else { return }
            if response == .OK, let targetFolderURL = openPanel.url {
                self.isLoading = true

                DispatchQueue.global(qos: .userInitiated).async {
                    guard let filteredImage = RenderService().render(sourceURL: photo.url, adjustments: adjustments) else {
                        DispatchQueue.main.async {
                            self.isLoading = false
                            completion(false, nil)
                        }
                        return
                    }

                    let context = CIContext(options: nil)

                    let W = filteredImage.extent.width
                    let H = filteredImage.extent.height

                    // Instagram supporta aspect ratio da 0.8 (4:5) a 1.91 (orizzontale)
                    // Calcoliamo quante slice verticali ottimali (vicine a 4:5) possiamo ottenere.
                    let optimalRatio = W / H
                    let optimalSlices = Int(round(optimalRatio / 0.8))
                    let numSlices = max(1, min(10, optimalSlices))

                    // Dividiamo l'intera larghezza in parti uguali per non perdere nessun pixel
                    let sliceW = W / CGFloat(numSlices)

                    let startX = filteredImage.extent.origin.x
                    let startY = filteredImage.extent.origin.y

                    var allSuccess = true
                    let baseName = photo.url.deletingPathExtension().lastPathComponent
                    let uti = UTType.jpeg.identifier as CFString

                    let outputURLs = (0..<numSlices).map {
                        targetFolderURL.appendingPathComponent("\(baseName)_carousel_\($0 + 1).jpg")
                    }
                    guard outputURLs.allSatisfy({ !FileManager.default.fileExists(atPath: $0.path) }) else {
                        DispatchQueue.main.async {
                            self.isLoading = false
                            completion(false, nil)
                        }
                        return
                    }

                    for i in 0..<numSlices {
                        let sliceRect = CGRect(x: startX + CGFloat(i) * sliceW, y: startY, width: sliceW, height: H)
                        let slicedImage = filteredImage.cropped(to: sliceRect)

                        let targetURL = outputURLs[i]

                        if FileManager.default.fileExists(atPath: targetURL.path) {
                            allSuccess = false
                            break
                        }

                        if let renderedCGImage = context.createCGImage(slicedImage, from: slicedImage.extent) {
                            if !ExportService().write(renderedCGImage, targetURL: targetURL, uti: uti) {
                                allSuccess = false
                                break
                            }
                        } else {
                            allSuccess = false
                        }
                    }

                    DispatchQueue.main.async {
                        self.isLoading = false
                        completion(allSuccess, allSuccess ? targetFolderURL : nil)
                    }
                }
            } else {
                completion(false, nil)
            }
        }
    }

}
