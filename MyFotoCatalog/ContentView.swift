//
//  ContentView.swift
//  MyFotoCatalog
//

import SwiftUI

struct ContentView: View {
    @ObservedObject var photoManager: PhotoManager
    @State private var selectedPhoto: PhotoItem? = nil
    @State private var selectedIDs: Set<UUID> = []
    @State private var visiblePhotos: [PhotoItem] = []
    @State private var libraryMode: CullingMode = .detail
    @State private var showInfoSidebar = true
    @StateObject private var editHistory = EditHistory()
    @State private var isCropModeActive = false
    @State private var showBefore = false
    @State private var isEyedropperActive = false
    @State private var cursorReadout: ColorReadout? = nil
    @State private var showExportSheet = false
    @State private var keyMonitor: Any? = nil
    @State private var loadError = false
    @State private var saveError = false
    
    var body: some View {
        if photoManager.catalogURL == nil {
            OnboardingView(photoManager: photoManager)
                .onAppear {
                    selectedPhoto = nil
                    selectedIDs.removeAll()
                    visiblePhotos.removeAll()
                    editHistory.load(AdjustmentSettings())
                    isCropModeActive = false
                }
        } else {
            HStack(spacing: 0) {
                // Colonna sinistra: Elenco delle foto raggruppate per data di scatto
                LeftSidebarView(
                    photoManager: photoManager,
                    selectedPhoto: $selectedPhoto,
                    selectedIDs: $selectedIDs,
                    visiblePhotos: $visiblePhotos
                )
                
                Divider()
                
                // Area centrale: Foto a schermo intero
                VStack(spacing: 0) {
                    if libraryMode == .detail {
                        CenterPreviewView(
                            selectedPhoto: selectedPhoto,
                            catalogURL: photoManager.catalogURL,
                            adjustments: adjustmentBinding,
                            isCropModeActive: $isCropModeActive,
                            showBefore: $showBefore,
                            isEyedropperActive: $isEyedropperActive,
                            cursorReadout: $cursorReadout
                        )
                    } else {
                        CullingView(mode: libraryMode, photos: visiblePhotos,
                                    catalogURL: photoManager.catalogURL,
                                    selectedIDs: $selectedIDs, selectedPhoto: $selectedPhoto,
                                    onReorder: { draggedID, targetID in
                                        guard let albumID = photoManager.activeAlbumID,
                                              let album = photoManager.albums.first(where: { $0.id == albumID && $0.kind == "album" }) else {
                                            return false
                                        }
                                        return photoManager.movePhoto(id: draggedID, before: targetID, in: album) != nil
                                    })
                    }
                    if libraryMode != .grid {
                        FilmstripView(photos: visiblePhotos, selectedIDs: $selectedIDs, selectedPhoto: $selectedPhoto)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                // Colonna destra: Informazioni della foto (collassabile)
                if showInfoSidebar {
                    Divider()
                    
                    if let photo = selectedPhoto {
                        PhotoDetailView(
                            photo: photo,
                            photoManager: photoManager,
                            selectedPhoto: $selectedPhoto,
                            selectedIDs: selectedIDs,
                            visiblePhotos: visiblePhotos,
                            isPresented: $showInfoSidebar,
                            adjustments: adjustmentBinding,
                            isCropModeActive: $isCropModeActive,
                            isEyedropperActive: $isEyedropperActive,
                            cursorReadout: cursorReadout
                        )
                        .transition(.move(edge: .trailing))
                    } else {
                        rightSidebarPlaceholder
                            .transition(.move(edge: .trailing))
                    }
                }
            }
            .navigationTitle(navigationTitleText)
            .onChange(of: photoManager.catalogURL) {
                selectedPhoto = nil
                selectedIDs.removeAll()
                visiblePhotos.removeAll()
                editHistory.load(AdjustmentSettings())
                isCropModeActive = false
            }
            .onChange(of: selectedPhoto) {
                MCPServerManager.shared.currentSelectedPhotoID = selectedPhoto?.id
                do {
                    editHistory.load(try selectedPhoto.map { try photoManager.loadAdjustments(for: $0) } ?? AdjustmentSettings())
                } catch {
                    editHistory.load(AdjustmentSettings())
                    loadError = true
                }
                isCropModeActive = false
            }
            .alert("Impossibile leggere le modifiche", isPresented: $loadError) {
                Button("OK", role: .cancel) { selectedPhoto = nil }
            } message: {
                Text("Il file delle modifiche è illeggibile o non supportato. Non salvarlo finché il problema non è stato risolto.")
            }
            .alert("Impossibile salvare le modifiche", isPresented: $saveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Controlla i permessi e lo spazio disponibile nel catalogo.")
            }
            .alert("Errore del catalogo", isPresented: Binding(
                get: { photoManager.libraryError != nil },
                set: { if !$0 { photoManager.libraryError = nil } }
            )) {
                Button("OK", role: .cancel) { photoManager.libraryError = nil }
            } message: {
                Text(photoManager.libraryError ?? "")
            }
            .toolbar {
                ToolbarItemGroup {
                    Picker("Vista", selection: $libraryMode) {
                        ForEach(CullingMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }.frame(width: 160)
                    Menu {
                        ForEach(0...5, id: \.self) { rating in
                            Button(rating == 0 ? "Rimuovi stelle" : "\(rating) stelle") {
                                if let photo = selectedPhoto {
                                    photoManager.updateClassification(photo, change: .rating(rating))
                                }
                            }.keyboardShortcut(KeyEquivalent(Character(String(rating))), modifiers: [.command, .option])
                        }
                        Divider()
                        Button("Segna come scelta") {
                            if let photo = selectedPhoto { photoManager.updateClassification(photo, change: .flag(.pick)) }
                        }.keyboardShortcut("p", modifiers: [.command, .option])
                        Button("Segna come scartata") {
                            if let photo = selectedPhoto { photoManager.updateClassification(photo, change: .flag(.reject)) }
                        }.keyboardShortcut("x", modifiers: [.command, .option])
                        Button("Rimuovi flag") {
                            if let photo = selectedPhoto { photoManager.updateClassification(photo, change: .flag(.none)) }
                        }.keyboardShortcut("u", modifiers: [.command, .option])
                    } label: {
                        Label("Classifica", systemImage: "star")
                    }.disabled(selectedPhoto == nil)
                    Button(action: { showExportSheet = true }) {
                        Label("Stampa / Esporta", systemImage: "square.and.arrow.up")
                    }
                    .help("Esportazione avanzata, batch e Contact Sheet PDF")
                    .disabled(visiblePhotos.isEmpty)
                    Button(action: applyAutoToCurrentOrSelection) {
                        Label("Auto", systemImage: "wand.and.stars")
                    }
                    .keyboardShortcut("u", modifiers: .command)
                    .help("Regolazione automatica stile Lightroom (⌘U)")
                    .disabled(selectedPhoto == nil)
                    Button(action: { showBefore.toggle() }) {
                        Label("Originale", systemImage: showBefore ? "eye.fill" : "eye")
                    }
                    .help("Mostra/Nascondi originale (\\)")
                    .disabled(selectedPhoto == nil || libraryMode != .detail)
                    Button(action: undo) { Label("Annulla", systemImage: "arrow.uturn.backward") }
                        .keyboardShortcut("z", modifiers: .command)
                        .disabled(!editHistory.canUndo)
                    Button(action: redo) { Label("Ripristina", systemImage: "arrow.uturn.forward") }
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                        .disabled(!editHistory.canRedo)
                }
                ToolbarItem(placement: .navigation) {
                    Button(action: {
                        photoManager.scanCatalog()
                    }) {
                        Label("Rinfresca", systemImage: "arrow.clockwise")
                    }
                    .help("Rinfresca catalogo da disco")
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showInfoSidebar.toggle()
                        }
                    }) {
                        Label("Mostra Info", systemImage: "sidebar.trailing")
                    }
                    .help("Mostra/Nascondi pannello informazioni")
                }
            }
            .onAppear { installKeyMonitor() }
            .onDisappear { removeKeyMonitor() }
            .onReceive(NotificationCenter.default.publisher(for: .closeCatalogCommand)) { _ in
                photoManager.resetCatalog()
            }
            .onReceive(NotificationCenter.default.publisher(for: .openCatalogCommand)) { note in
                if note.object is Data {
                    photoManager.loadSavedCatalog()
                } else {
                    photoManager.selectCatalog { _ in }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .mcpDidUpdatePhotoAdjustments)) { note in
                guard let photoID = note.userInfo?["photoID"] as? UUID,
                      let adjustments = note.userInfo?["adjustments"] as? AdjustmentSettings,
                      photoID == selectedPhoto?.id,
                      adjustments != editHistory.value else {
                    return
                }
                editHistory.change(adjustments)
            }
            .onReceive(NotificationCenter.default.publisher(for: .mcpDidSelectPhoto)) { note in
                guard let photoID = note.userInfo?["photoID"] as? UUID,
                      let match = photoManager.photos.first(where: { $0.id == photoID }) else {
                    return
                }
                selectedPhoto = match
                selectedIDs = [match.id]
                MCPServerManager.shared.currentSelectedPhotoID = match.id
            }
            .sheet(isPresented: $showExportSheet) {
                let targets = CullingKeyboardRouter.targetPhotos(selectedIDs: selectedIDs, selectedPhoto: selectedPhoto, visiblePhotos: visiblePhotos)
                ExportSheetView(
                    photos: targets.isEmpty ? visiblePhotos : targets,
                    currentPhoto: selectedPhoto,
                    currentAdjustments: editHistory.value,
                    catalogURL: photoManager.catalogURL
                )
            }
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard photoManager.catalogURL != nil,
                  NSApp.keyWindow?.attachedSheet == nil,
                  !(NSApp.keyWindow?.firstResponder is NSTextView),
                  let action = CullingKeyboardRouter.action(
                      characters: event.charactersIgnoringModifiers,
                      keyCode: event.keyCode,
                      modifiers: event.modifierFlags
                  ) else {
                return event
            }
            handleKeyAction(action)
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func handleKeyAction(_ action: CullingKeyAction) {
        switch action {
        case .toggleGrid:
            libraryMode = (libraryMode == .grid ? .detail : .grid)
        case .toggleBefore:
            if libraryMode == .detail && selectedPhoto != nil {
                showBefore.toggle()
            }
        case .step(let delta):
            if let next = CullingKeyboardRouter.steppedPhoto(from: selectedPhoto?.id, in: visiblePhotos, delta: delta) {
                selectedPhoto = next
                selectedIDs = [next.id]
            }
        case .classify(let classification, let advance):
            let targets = CullingKeyboardRouter.targetPhotos(
                selectedIDs: selectedIDs,
                selectedPhoto: selectedPhoto,
                visiblePhotos: visiblePhotos
            )
            guard !targets.isEmpty else { return }
            for photo in targets {
                photoManager.updateClassification(photo, change: classification.databaseChange)
            }
            if advance, let next = CullingKeyboardRouter.steppedPhoto(from: selectedPhoto?.id, in: visiblePhotos, delta: 1) {
                selectedPhoto = next
                selectedIDs = [next.id]
            }
        }
    }

    private var adjustmentBinding: Binding<AdjustmentSettings> {
        Binding(get: { editHistory.value }, set: { settings in
            guard settings != editHistory.value, let photo = selectedPhoto else { return }
            photoManager.saveAdjustedPhoto(photo, adjustments: settings) { success in
                if success { editHistory.change(settings) } else { saveError = true }
            }
        })
    }

    private func applyAutoToCurrentOrSelection() {
        let targets = CullingKeyboardRouter.targetPhotos(
            selectedIDs: selectedIDs,
            selectedPhoto: selectedPhoto,
            visiblePhotos: visiblePhotos
        )
        guard !targets.isEmpty else { return }

        if targets.count == 1, let photo = targets.first,
           AISettingsStore.shared.settings.useAIForAutoButton {
            let aiSettings = AISettingsStore.shared.settings
            let apiKey = AISettingsStore.shared.apiKey
            let base = editHistory.value
            Task {
                guard let jpeg = OpenAIClient.encodeJPEGPreview(from: photo.url, maxPixelSize: aiSettings.maxImageSize) else {
                    return
                }
                let exif = aiSettings.sendEXIF ? "\(photo.cameraMake ?? "") \(photo.cameraModel ?? "")" : nil
                let autoPrompt = "Applica un bilanciamento automatico professionale in stile Lightroom Auto (esposizione, contrasto, alte luci, ombre, bianchi, neri, vibrance) mantenendo i colori naturali."
                let proposal: AIEditProposal?
                if aiSettings.providerPreset == .liteRT {
                    proposal = try? await LiteRTGemmaService.shared.suggestEdits(
                        imageJPEG: jpeg,
                        currentSettings: base,
                        prompt: autoPrompt,
                        exifSummary: exif,
                        settings: aiSettings
                    )
                } else {
                    proposal = try? await OpenAIClient().suggestEdits(
                        imageJPEG: jpeg,
                        currentSettings: base,
                        prompt: autoPrompt,
                        exifSummary: exif,
                        settings: aiSettings,
                        apiKey: apiKey
                    )
                }
                if let proposal {
                    let updated = proposal.applying(to: base)
                    adjustmentBinding.wrappedValue = updated
                }
            }
            return
        }

        if targets.count == 1, let photo = targets.first {
            if let autoSettings = AutoToneService.analyzeAndCompute(imageURL: photo.url, base: editHistory.value) {
                adjustmentBinding.wrappedValue = autoSettings
            }
        } else {
            photoManager.applyAutoTone(to: targets) { updatedMap in
                if let current = selectedPhoto, let currentUpdated = updatedMap[current.id] {
                    editHistory.change(currentUpdated)
                }
            }
        }
    }

    private func undo() {
        editHistory.undo()
        persistHistoryChange(rollback: editHistory.redo)
    }

    private func redo() {
        editHistory.redo()
        persistHistoryChange(rollback: editHistory.undo)
    }

    private func persistHistoryChange(rollback: @escaping () -> Void) {
        guard let photo = selectedPhoto else { rollback(); return }
        photoManager.saveAdjustedPhoto(photo, adjustments: editHistory.value) { success in
            if !success { rollback(); saveError = true }
        }
    }
    
    private var rightSidebarPlaceholder: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Dettagli Foto")
                    .font(.headline)
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showInfoSidebar = false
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
            
            Spacer()
            Image(systemName: "info.circle")
                .font(.system(size: 36))
                .foregroundColor(.secondary.opacity(0.3))
            
            Text("Seleziona una foto")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text("Clicca su una foto nella colonna sinistra per vederne i dettagli e i metadati EXIF.")
                .font(.caption)
                .foregroundColor(.secondary.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(width: 280)
        .background(Color(NSColor.windowBackgroundColor))
    }
    
    private var navigationTitleText: String {
        if let photo = selectedPhoto {
            return "MyFotoCatalog - \(photo.name)"
        }
        return "MyFotoCatalog"
    }
}

#Preview {
    ContentView(photoManager: PhotoManager())
}

