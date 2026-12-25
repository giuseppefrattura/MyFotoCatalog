//
//  LeftSidebarView.swift
//  MyFotoCatalog
//

import SwiftUI

struct LeftSidebarView: View {
    @ObservedObject var photoManager: PhotoManager
    @Binding var selectedPhoto: PhotoItem?
    @Binding var selectedIDs: Set<UUID>
    @Binding var visiblePhotos: [PhotoItem]
    
    @State private var searchQuery: String = ""
    @State private var minimumRating = 0
    @State private var selectedFlag = "all"
    @State private var selectedLabel = "all"
    @State private var sort: LibrarySort = .captureDate
    @State private var selectedAlbum: UUID?
    @State private var libraryView = "all"
    @State private var albumPhotoIDs: Set<UUID> = []
    @State private var albumOrderedIDs: [UUID] = []
    @State private var dropTargetedAlbumID: UUID? = nil
    @State private var albumName = ""
    @State private var albumQuery = ""
    @State private var albumKind = "album"
    @State private var albumParent = "root"
    @State private var showCreateAlbum = false
    @State private var editingAlbum: LibraryAlbum?
    @State private var albumToDelete: LibraryAlbum?
    @State private var showDeleteAlbum = false
    @State private var filteredPhotos: [PhotoItem] = []
    @State private var filterGeneration = 0
    @State private var hoveredPhotoId: UUID? = nil
    
    var body: some View {
        VStack(spacing: 0) {
            // Sezione info catalogo e importazione
            catalogHeader
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)
            albumControls
            
            Divider()
            
            // Barra di ricerca
            searchBar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            filters
            
            Divider()
            
            // Lista scrollabile delle foto raggruppate per data
            if photoManager.isLoading && photoManager.photos.isEmpty && photoManager.deletedPhotos.isEmpty {
                VStack {
                    Spacer()
                    ProgressView(photoManager.importProgress ?? "Caricamento...")
                        .controlSize(.small)
                    Spacer()
                }
            } else if photoManager.photos.isEmpty && (libraryView != "deleted" || photoManager.deletedPhotos.isEmpty) {
                emptyStateView
            } else {
                photosList
            }
        }
        .frame(minWidth: 260, maxWidth: 300)
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear { refreshResults() }
        .onChange(of: photoManager.photos) { refreshResults() }
        .onChange(of: photoManager.deletedPhotos) { refreshResults() }
        .onChange(of: photoManager.classificationRevision) { refreshResults() }
        .onChange(of: photoManager.albums) { refreshResults() }
        .onChange(of: searchQuery) { refreshResults() }
        .onChange(of: minimumRating) { refreshResults() }
        .onChange(of: selectedFlag) { refreshResults() }
        .onChange(of: selectedLabel) { refreshResults() }
        .onChange(of: sort) { refreshResults() }
        .onChange(of: libraryView) { refreshResults() }
        .onChange(of: selectedAlbum) { reloadSelectedAlbum() }
        .onChange(of: photoManager.albumContentRevision) { reloadSelectedAlbum() }
        .onChange(of: albumPhotoIDs) { refreshResults() }
        .confirmationDialog("Eliminare la raccolta?", isPresented: $showDeleteAlbum, titleVisibility: .visible) {
            Button("Elimina raccolta", role: .destructive) {
                if let album = albumToDelete, photoManager.deleteAlbum(album), selectedAlbum == album.id {
                    selectedAlbum = nil
                    albumPhotoIDs = []
                }
                albumToDelete = nil
            }
            Button("Annulla", role: .cancel) { albumToDelete = nil }
        } message: {
            Text("Le fotografie e le relative modifiche rimarranno nel catalogo.")
        }
        .sheet(isPresented: $showCreateAlbum) {
            VStack(alignment: .leading, spacing: 12) {
                Text(editingAlbum == nil ? "Nuova raccolta" : "Modifica raccolta").font(.headline)
                TextField("Nome", text: $albumName)
                Picker("Tipo", selection: $albumKind) {
                    Text("Album").tag("album")
                    Text("Cartella").tag("folder")
                    Text("Album intelligente").tag("smart")
                }.disabled(editingAlbum != nil)
                Picker("Cartella", selection: $albumParent) {
                    Text("Nessuna").tag("root")
                    ForEach(photoManager.albums.filter { $0.kind == "folder" }) { folder in
                        Text(folder.name).tag(folder.id.uuidString)
                    }
                }.disabled(editingAlbum != nil)
                if albumKind == "smart" { TextField("Query, es. rating:>3 flag:pick", text: $albumQuery) }
                HStack {
                    Button("Annulla") { showCreateAlbum = false }
                    Spacer()
                    Button(editingAlbum == nil ? "Crea" : "Salva") {
                        if let album = editingAlbum {
                            if photoManager.updateAlbum(album, name: albumName, query: albumQuery) {
                                showCreateAlbum = false
                            }
                        } else {
                            if photoManager.createAlbum(name: albumName, kind: albumKind,
                                                        query: albumKind == "smart" ? albumQuery : nil,
                                                        parentID: UUID(uuidString: albumParent)) {
                                showCreateAlbum = false
                            }
                        }
                    }.disabled(albumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(20).frame(width: 360)
        }
    }
    
    // MARK: - Subviews

    private var albumControls: some View {
        VStack {
        Picker("Vista", selection: $libraryView) {
            Text("Tutte le foto").tag("all")
            Text("Aggiunte di recente").tag("recent")
            Text("Rimosse di recente").tag("deleted")
        }
        HStack {
            Picker("Raccolta", selection: $selectedAlbum) {
                Text("Tutte le foto").tag(UUID?.none)
                ForEach(photoManager.albums.filter { $0.kind != "folder" }) { album in
                    Text(albumPath(album)).tag(Optional(album.id))
                }
            }
            .onChange(of: selectedAlbum) {
                photoManager.activeAlbumID = selectedAlbum
                reloadSelectedAlbum()
            }
            Button { editingAlbum = nil; albumName = ""; albumQuery = ""; albumKind = "album"; albumParent = "root"; showCreateAlbum = true } label: {
                Image(systemName: "plus")
            }.help("Crea album o cartella")
            Menu {
                Menu("Modifica") {
                    ForEach(photoManager.albums) { album in
                        Button(albumPath(album)) {
                            editingAlbum = album
                            albumName = album.name
                            albumKind = album.kind
                            albumQuery = album.query ?? ""
                            albumParent = album.parentID?.uuidString ?? "root"
                            showCreateAlbum = true
                        }
                    }
                }
                Menu("Elimina") {
                    ForEach(photoManager.albums) { album in
                        Button(albumPath(album), role: .destructive) {
                            albumToDelete = album
                            showDeleteAlbum = true
                        }
                    }
                }
            } label: {
                Image(systemName: "pencil")
            }.disabled(photoManager.albums.isEmpty).help("Modifica raccolta")
        }.padding(.horizontal, 10).padding(.bottom, 8)
        let manualAlbums = photoManager.albums.filter { $0.kind == "album" }
        if !manualAlbums.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(manualAlbums) { album in
                        let isSelected = selectedAlbum == album.id
                        let isTargeted = dropTargetedAlbumID == album.id
                        HStack(spacing: 4) {
                            Image(systemName: "rectangle.stack")
                                .font(.caption2)
                            Text(album.name)
                                .font(.caption2)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isTargeted ? Color.accentColor.opacity(0.25) : (isSelected ? Color.accentColor.opacity(0.15) : Color(NSColor.controlBackgroundColor)))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isTargeted ? Color.accentColor : Color.clear, lineWidth: 1.5)
                        )
                        .onTapGesture {
                            selectedAlbum = (selectedAlbum == album.id) ? nil : album.id
                        }
                        .dropDestination(for: String.self) { items, _ in
                            handleDrop(items: items, onto: album)
                        } isTargeted: { targeted in
                            dropTargetedAlbumID = targeted ? album.id : (dropTargetedAlbumID == album.id ? nil : dropTargetedAlbumID)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }
        }
        }.padding(.horizontal, 10)
    }

    private func albumPath(_ album: LibraryAlbum) -> String {
        var names = [album.name]
        var parentID = album.parentID
        var visited: Set<UUID> = [album.id]
        while let id = parentID, visited.insert(id).inserted,
              let parent = photoManager.albums.first(where: { $0.id == id }) {
            names.append(parent.name)
            parentID = parent.parentID
        }
        return names.reversed().joined(separator: " / ")
    }
    
    private var catalogHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let catalogURL = photoManager.catalogURL {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundColor(.accentColor)
                        .font(.title2)
                    
                    VStack(alignment: .leading, spacing: 1) {
                        Text(catalogURL.lastPathComponent)
                            .font(.headline)
                            .lineLimit(1)
                        
                        Text("\(photoManager.photos.count) foto")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    // Menu opzioni rapide
                    Menu {
                        Button(action: {
                            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: catalogURL.path)
                        }) {
                            Label("Apri in Finder", systemImage: "arrow.right.to.line.alt.flyover")
                        }
                        
                        Button(role: .destructive, action: {
                            photoManager.resetCatalog()
                        }) {
                            Label("Scollega cartella", systemImage: "folder.badge.minus")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 24)
                }
            }
            
            // Pulsante di importazione rapida
            Button(action: {
                photoManager.importPhotos { count in
                    print("Importate \(count) foto.")
                }
            }) {
                HStack {
                    Spacer()
                    Image(systemName: "square.and.arrow.down")
                    Text("Importa Foto...")
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
    }
    
    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
                .font(.footnote)
            
            TextField("Cerca foto...", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.callout)
            
            if !searchQuery.isEmpty {
                Button(action: { searchQuery = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(6)
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 36))
                .foregroundColor(.secondary.opacity(0.5))
            Text("Nessuna foto")
                .font(.headline)
                .foregroundColor(.secondary)
            Text("Importa foto dal pulsante in alto per iniziare.")
                .font(.caption)
                .foregroundColor(.secondary.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Spacer()
        }
    }

    private var filters: some View {
        VStack {
            HStack {
                Picker("Stelle", selection: $minimumRating) {
                    Text("Tutte").tag(0)
                    ForEach(1...5, id: \.self) { Text("\($0)★+").tag($0) }
                }
                Picker("Flag", selection: $selectedFlag) {
                    Text("Tutti").tag("all")
                    Text("Scelta").tag(PhotoFlag.pick.rawValue)
                    Text("Scartata").tag(PhotoFlag.reject.rawValue)
                }
            }
            HStack {
                Picker("Colore", selection: $selectedLabel) {
                    Text("Tutti").tag("all")
                    ForEach(PhotoLabel.allCases.filter { $0 != .none }, id: \.self) { label in
                        Text(label.rawValue.capitalized).tag(label.rawValue)
                    }
                }
                Picker("Ordina", selection: $sort) {
                    ForEach(LibrarySort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
        }.font(.caption).padding(.horizontal, 10).padding(.bottom, 8)
    }
    
    private var photosList: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                                ForEach(filteredPhotos) { photo in
                                    photoCard(photo)
                                }
            }
            .padding(14)
        }
    }

    private func reloadSelectedAlbum() {
        guard let album = photoManager.albums.first(where: { $0.id == selectedAlbum }),
              album.kind == "album" else {
            albumOrderedIDs = []
            albumPhotoIDs = []
            refreshResults()
            return
        }
        let ordered = photoManager.orderedPhotoIDs(in: album)
        albumOrderedIDs = ordered
        albumPhotoIDs = Set(ordered)
        refreshResults()
    }

    private func handleDrop(items: [String], onto album: LibraryAlbum) -> Bool {
        let droppedIDs = items.compactMap { UUID(uuidString: $0) }
        guard !droppedIDs.isEmpty else { return false }
        var idsToAdd = Set(droppedIDs)
        if !selectedIDs.isDisjoint(with: idsToAdd) {
            idsToAdd.formUnion(selectedIDs)
        }
        let photosToAdd = photoManager.photos.filter { idsToAdd.contains($0.id) }
        guard !photosToAdd.isEmpty else { return false }
        return photoManager.addPhotos(photosToAdd, to: album)
    }

    private func refreshResults() {
        let album = photoManager.albums.first { $0.id == selectedAlbum }
        let combinedText = [album?.kind == "smart" ? album?.query : nil, searchQuery]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        let query = LibraryQuery(text: combinedText, minimumRating: minimumRating,
                                 flag: PhotoFlag(rawValue: selectedFlag),
                                 label: PhotoLabel(rawValue: selectedLabel), sort: sort,
                                 manualOrder: albumOrderedIDs)
        let sourcePhotos = libraryView == "deleted" ? photoManager.deletedPhotos : photoManager.photos
        let recentThreshold = Date().addingTimeInterval(-30 * 24 * 60 * 60)
        let recentPhotos = libraryView == "recent" ? sourcePhotos.filter { $0.importedAt >= recentThreshold } : sourcePhotos
        let basePhotos = album?.kind == "album" ? recentPhotos.filter { albumPhotoIDs.contains($0.id) } : recentPhotos
        filterGeneration += 1
        let generation = filterGeneration
        DispatchQueue.global(qos: .userInitiated).async {
            let results = query.apply(to: basePhotos)
            DispatchQueue.main.async {
                if generation == filterGeneration {
                    filteredPhotos = results
                    visiblePhotos = libraryView == "deleted" ? [] : results
                }
            }
        }
    }

    private func photoCard(_ photo: PhotoItem) -> some View {
        CompactPhotoCard(
                                        photo: photo,
                                        isSelected: selectedIDs.contains(photo.id),
                                        isHovered: hoveredPhotoId == photo.id,
                                        showsDelete: libraryView != "deleted",
                                        onSelect: {
                                            if libraryView != "deleted" {
                                                selectPhoto(photo, among: filteredPhotos,
                                                            selectedIDs: $selectedIDs, selectedPhoto: $selectedPhoto)
                                            }
                                        },
                                        onDelete: {
                                            photoManager.deletePhoto(photo) { success in
                                                if success {
                                                    selectedIDs.remove(photo.id)
                                                    if selectedPhoto?.id == photo.id { selectedPhoto = nil }
                                                }
                                            }
                                        }
                                    )
                                    .draggable(photo.id.uuidString)
                                    .dropDestination(for: String.self) { items, _ in
                                        guard sort == .manual,
                                              let album = photoManager.albums.first(where: { $0.id == selectedAlbum && $0.kind == "album" }),
                                              let draggedStr = items.first,
                                              let draggedID = UUID(uuidString: draggedStr),
                                              draggedID != photo.id else { return false }
                                        return photoManager.movePhoto(id: draggedID, before: photo.id, in: album) != nil
                                    }
                                    .contextMenu {
                                        if libraryView == "deleted" {
                                            Button("Ripristina nel catalogo") { photoManager.restorePhoto(photo) }
                                        }
                                        if libraryView != "deleted" {
                                        if let album = photoManager.albums.first(where: { $0.id == selectedAlbum && $0.kind == "album" }) {
                                            Button("Rimuovi da questo album") {
                                                if photoManager.removePhoto(photo, from: album) { albumPhotoIDs.remove(photo.id) }
                                            }
                                        }
                                        if !photoManager.albums.filter({ $0.kind == "album" }).isEmpty {
                                            Menu("Aggiungi ad album") {
                                                ForEach(photoManager.albums.filter { $0.kind == "album" }) { album in
                                                    Button(album.name) {
                                                        if photoManager.addPhoto(photo, to: album), selectedAlbum == album.id {
                                                            albumPhotoIDs.insert(photo.id)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Menu("Valutazione") {
                                            ForEach(0...5, id: \.self) { rating in
                                                Button(rating == 0 ? "Nessuna" : String(repeating: "★", count: rating)) {
                                                    photoManager.updateClassification(photo, change: .rating(rating))
                                                }
                                            }
                                        }
                                        Menu("Flag") {
                                            ForEach(PhotoFlag.allCases, id: \.self) { flag in
                                                Button(flag.rawValue.capitalized) {
                                                    photoManager.updateClassification(photo, change: .flag(flag))
                                                }
                                            }
                                        }
                                        Menu("Etichetta") {
                                            ForEach(PhotoLabel.allCases, id: \.self) { label in
                                                Button(label.rawValue.capitalized) {
                                                    photoManager.updateClassification(photo, change: .label(label))
                                                }
                                            }
                                        }
                                        }
                                    }
                                    .onHover { isHovering in
                                        if isHovering {
                                            hoveredPhotoId = photo.id
                                        } else if hoveredPhotoId == photo.id {
                                            hoveredPhotoId = nil
                                        }
                                    }
    }
    
    private func sectionHeader(_ dateStr: String) -> some View {
        HStack {
            Text(formatDateString(dateStr))
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            Spacer()
        }
        .background(Color(NSColor.windowBackgroundColor).opacity(0.95))
    }
    
    private func formatDateString(_ dateStr: String) -> String {
        let inputFormatter = DateFormatter()
        inputFormatter.dateFormat = "yyyy-MM-dd"
        
        guard let date = inputFormatter.date(from: dateStr) else {
            return dateStr
        }
        
        let outputFormatter = DateFormatter()
        outputFormatter.locale = Locale(identifier: "it_IT")
        outputFormatter.dateFormat = "d MMMM yyyy"
        return outputFormatter.string(from: date)
    }
}

// Card di miniatura compatta per la sidebar
struct CompactPhotoCard: View {
    let photo: PhotoItem
    let isSelected: Bool
    let isHovered: Bool
    let showsDelete: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void
    
    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                ThumbnailView(url: photo.url, targetSize: 110)
                    .frame(height: 90)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                    )
                    .shadow(color: Color.black.opacity(isHovered ? 0.2 : 0.08), radius: isHovered ? 4 : 2, x: 0, y: isHovered ? 2 : 1)
                    .scaleEffect(isHovered ? 1.02 : 1.0)
                    .animation(.easeInOut(duration: 0.15), value: isHovered)
                
                if isHovered && showsDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .padding(4)
                            .background(Color.red.opacity(0.85))
                            .foregroundColor(.white)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(4)
                    .transition(.opacity)
                }
            }
            .onTapGesture(perform: onSelect)
            
            Text(photo.name)
                .font(.system(size: 10))
                .fontWeight(.regular)
                .lineLimit(1)
                .foregroundColor(isSelected ? .accentColor : .secondary)
                .padding(.horizontal, 2)
            if photo.rating > 0 || photo.flag != .none || photo.label != .none {
                HStack(spacing: 3) {
                    Text(String(repeating: "★", count: photo.rating) + (photo.flag == .pick ? " ⚑" : photo.flag == .reject ? " ✕" : ""))
                        .foregroundColor(.accentColor)
                    if photo.label != .none { Circle().fill(labelColor).frame(width: 7, height: 7) }
                }.font(.caption2)
            }
        }
    }

    private var labelColor: Color {
        switch photo.label {
        case .red: return .red
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .purple: return .purple
        case .none: return .clear
        }
    }
}

// Generatore di miniature ottimizzato
struct ThumbnailView: View {
    let url: URL
    let targetSize: CGFloat
    @State private var thumbnail: NSImage? = nil
    @State private var loadFailed: Bool = false
    @State private var requestedURL: URL?
    
    var body: some View {
        ZStack {
            if let thumbnail = thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if loadFailed {
                Image(systemName: "photo.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundColor(.secondary.opacity(0.3))
                    .padding(targetSize / 4)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .onAppear {
            loadThumbnail()
        }
        .onChange(of: url) {
            loadThumbnail()
        }
    }
    
    private func loadThumbnail() {
        let sourceURL = url
        requestedURL = sourceURL
        thumbnail = nil
        loadFailed = false
        ThumbnailService.shared.request(url: sourceURL, size: targetSize) { result in
            guard requestedURL == sourceURL else { return }
            thumbnail = result
            loadFailed = result == nil
        }
    }
}

