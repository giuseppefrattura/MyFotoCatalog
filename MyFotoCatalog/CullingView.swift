import SwiftUI
import ImageIO

enum CullingMode: String, CaseIterable {
    case detail = "Dettaglio"
    case grid = "Griglia"
    case compare = "Confronta"
    case survey = "Selezione"
}

func selectPhoto(_ photo: PhotoItem, among photos: [PhotoItem],
                 selectedIDs: Binding<Set<UUID>>, selectedPhoto: Binding<PhotoItem?>) {
    var selection = CullingSelection(ids: selectedIDs.wrappedValue, primary: selectedPhoto.wrappedValue?.id)
    let extending = NSEvent.modifierFlags.contains(.command)
    let order = extending && selection.primary == photo.id && selection.ids.contains(photo.id) ? photos.map(\.id) : []
    selection.select(photo.id, extending: extending, orderedIDs: order)
    selectedIDs.wrappedValue = selection.ids
    selectedPhoto.wrappedValue = photos.first { $0.id == selection.primary }
}

struct FilmstripView: View {
    let photos: [PhotoItem]
    @Binding var selectedIDs: Set<UUID>
    @Binding var selectedPhoto: PhotoItem?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(photos) { photo in
                    ThumbnailView(url: photo.url, targetSize: 95)
                        .frame(width: 95, height: 70).clipped()
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(selectedIDs.contains(photo.id) ? Color.accentColor : .clear, lineWidth: 3))
                        .contentShape(Rectangle())
                        .onTapGesture { selectPhoto(photo, among: photos, selectedIDs: $selectedIDs, selectedPhoto: $selectedPhoto) }
                        .draggable(photo.id.uuidString)
                        .help(photo.name)
                }
            }.padding(8)
        }.frame(height: 90).background(Color(NSColor.controlBackgroundColor))
    }
}

struct CullingView: View {
    let mode: CullingMode
    let photos: [PhotoItem]
    let catalogURL: URL?
    @Binding var selectedIDs: Set<UUID>
    @Binding var selectedPhoto: PhotoItem?
    var onReorder: ((UUID, UUID) -> Bool)? = nil
    @State private var zoom: Double = 1
    @State private var pan = CullingPan()
    @State private var panStart: CullingPan?

    private var chosen: [PhotoItem] {
        let selected = photos.filter { selectedIDs.contains($0.id) }
        return mode == .compare ? Array(selected.prefix(2)) : selected
    }

    var body: some View {
        VStack {
            if mode == .grid {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                        ForEach(photos) { photo in
                            VStack {
                                ThumbnailView(url: photo.url, targetSize: 180)
                                    .frame(height: 140).clipped()
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(selectedIDs.contains(photo.id) ? Color.accentColor : .clear, lineWidth: 3))
                                Text(photo.name).lineLimit(1).font(.caption)
                            }.contentShape(Rectangle())
                                .onTapGesture { selectPhoto(photo, among: photos, selectedIDs: $selectedIDs, selectedPhoto: $selectedPhoto) }
                                .draggable(photo.id.uuidString)
                                .dropDestination(for: String.self) { items, _ in
                                    guard let onReorder,
                                          let draggedStr = items.first,
                                          let draggedID = UUID(uuidString: draggedStr),
                                          draggedID != photo.id else { return false }
                                    return onReorder(draggedID, photo.id)
                                }
                        }
                    }.padding()
                }
            } else if chosen.isEmpty || (mode == .compare && chosen.count < 2) {
                ContentUnavailableView("Seleziona le foto", systemImage: "photo.on.rectangle",
                                       description: Text(mode == .compare
                                           ? "Seleziona almeno due immagini con ⌘-clic sulle miniature."
                                           : "Usa ⌘-clic sulle miniature per selezionare più immagini."))
            } else {
                HStack {
                    Text("Zoom sincronizzato")
                    Slider(value: $zoom, in: 1...4).frame(width: 160)
                    Text(String(format: "%.1f×", zoom)).monospacedDigit()
                    Spacer()
                    Button("Centra") { pan = CullingPan() }.disabled(pan == CullingPan())
                    Text(mode == .compare ? "Due foto selezionate (ordine catalogo)" : "\(chosen.count) foto").foregroundStyle(.secondary)
                }.padding(10)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: mode == .compare ? 300 : 200), spacing: 8)], spacing: 8) {
                        ForEach(chosen) { photo in
                            VStack {
                                GeometryReader { geometry in
                                    CullingPhotoView(photo: photo, catalogURL: catalogURL)
                                        .frame(width: geometry.size.width, height: geometry.size.height)
                                        .scaleEffect(zoom)
                                        .offset(x: pan.x * geometry.size.width, y: pan.y * geometry.size.height)
                                        .contentShape(Rectangle())
                                        .gesture(DragGesture(minimumDistance: 2)
                                            .onChanged { gesture in
                                                if panStart == nil { panStart = pan }
                                                pan = (panStart ?? CullingPan()).translated(
                                                    dx: gesture.translation.width, dy: gesture.translation.height,
                                                    width: geometry.size.width, height: geometry.size.height, zoom: zoom)
                                            }
                                            .onEnded { _ in panStart = nil })
                                }.frame(height: mode == .compare ? 400 : 240).clipped()
                                Text(photo.name).lineLimit(1).font(.caption)
                            }.padding(4)
                        }
                    }.padding(8)
                }
            }
        }
        .onChange(of: zoom) { pan = pan.clamped(zoom: zoom) }
    }
}

private struct CullingPhotoView: View {
    let photo: PhotoItem
    let catalogURL: URL?
    @State private var image: NSImage?
    @State private var errorMessage: String?
    @State private var requestID = UUID()

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .onAppear { load() }
        .onChange(of: photo.url) { load() }
        .onDisappear { requestID = UUID() }
    }

    private func load() {
        let sourceURL = photo.url
        let root = catalogURL
        let request = UUID()
        requestID = request
        image = nil
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let rendered = try CullingPreviewService().render(photoURL: sourceURL, catalogURL: root)
                let result = NSImage(cgImage: rendered, size: .zero)
                DispatchQueue.main.async {
                    guard requestID == request else { return }
                    image = result
                }
            } catch {
                let message: String
                switch error {
                case CullingPreviewService.Failure.unreadableAdjustments: message = "Modifiche non leggibili"
                case CullingPreviewService.Failure.unreadableImage: message = "Immagine non leggibile"
                default: message = "Anteprima non disponibile"
                }
                DispatchQueue.main.async {
                    guard requestID == request else { return }
                    errorMessage = message
                }
            }
        }
    }
}
