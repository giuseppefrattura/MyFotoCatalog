//
//  LeftSidebarView.swift
//  MyFotoCatalog
//

import SwiftUI

struct LeftSidebarView: View {
    @ObservedObject var photoManager: PhotoManager
    @Binding var selectedPhoto: PhotoItem?
    
    @State private var searchQuery: String = ""
    @State private var hoveredPhotoId: UUID? = nil
    
    var body: some View {
        VStack(spacing: 0) {
            // Sezione info catalogo e importazione
            catalogHeader
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)
            
            Divider()
            
            // Barra di ricerca
            searchBar
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            
            Divider()
            
            // Lista scrollabile delle foto raggruppate per data
            if photoManager.isLoading {
                VStack {
                    Spacer()
                    ProgressView(photoManager.importProgress ?? "Caricamento...")
                        .controlSize(.small)
                    Spacer()
                }
            } else if photoManager.photos.isEmpty {
                emptyStateView
            } else {
                photosList
            }
        }
        .frame(minWidth: 260, maxWidth: 300)
        .background(Color(NSColor.windowBackgroundColor))
    }
    
    // MARK: - Subviews
    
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
    
    private var photosList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, pinnedViews: [.sectionHeaders]) {
                ForEach(photoManager.availableDates, id: \.self) { dateStr in
                    let photosForDate = photoManager.groupedPhotos[dateStr] ?? []
                    let filtered = photosForDate.filter {
                        searchQuery.isEmpty || $0.name.localizedCaseInsensitiveContains(searchQuery)
                    }
                    
                    if !filtered.isEmpty {
                        Section(header: sectionHeader(dateStr)) {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                                ForEach(filtered) { photo in
                                    CompactPhotoCard(
                                        photo: photo,
                                        isSelected: selectedPhoto?.id == photo.id,
                                        isHovered: hoveredPhotoId == photo.id,
                                        onSelect: {
                                            selectedPhoto = photo
                                        },
                                        onDelete: {
                                            photoManager.deletePhoto(photo) { success in
                                                if success && selectedPhoto?.id == photo.id {
                                                    selectedPhoto = nil
                                                }
                                            }
                                        }
                                    )
                                    .onHover { isHovering in
                                        if isHovering {
                                            hoveredPhotoId = photo.id
                                        } else if hoveredPhotoId == photo.id {
                                            hoveredPhotoId = nil
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                    }
                }
            }
            .padding(.vertical, 10)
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
                
                if isHovered {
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
        }
    }
}

// Generatore di miniature ottimizzato
struct ThumbnailView: View {
    let url: URL
    let targetSize: CGFloat
    @State private var thumbnail: NSImage? = nil
    @State private var loadFailed: Bool = false
    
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
        DispatchQueue.global(qos: .userInteractive).async {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: targetSize * 2, // Risoluzione Retina
                kCGImageSourceShouldCache: false
            ]
            
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                DispatchQueue.main.async {
                    self.loadFailed = true
                }
                return
            }
            
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: targetSize, height: targetSize))
            DispatchQueue.main.async {
                self.thumbnail = nsImage
                self.loadFailed = false
            }
        }
    }
}

