//
//  ContentView.swift
//  MyFotoCatalog
//

import SwiftUI

struct ContentView: View {
    @StateObject private var photoManager = PhotoManager()
    @State private var selectedPhoto: PhotoItem? = nil
    @State private var showInfoSidebar = true
    @State private var adjustments = AdjustmentSettings()
    @State private var isCropModeActive = false
    
    var body: some View {
        if photoManager.catalogURL == nil {
            OnboardingView(photoManager: photoManager)
        } else {
            HStack(spacing: 0) {
                // Colonna sinistra: Elenco delle foto raggruppate per data di scatto
                LeftSidebarView(
                    photoManager: photoManager,
                    selectedPhoto: $selectedPhoto
                )
                
                Divider()
                
                // Area centrale: Foto a schermo intero
                CenterPreviewView(
                    selectedPhoto: selectedPhoto,
                    adjustments: $adjustments,
                    isCropModeActive: $isCropModeActive
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                // Colonna destra: Informazioni della foto (collassabile)
                if showInfoSidebar {
                    Divider()
                    
                    if let photo = selectedPhoto {
                        PhotoDetailView(
                            photo: photo,
                            photoManager: photoManager,
                            selectedPhoto: $selectedPhoto,
                            isPresented: $showInfoSidebar,
                            adjustments: $adjustments,
                            isCropModeActive: $isCropModeActive
                        )
                        .transition(.move(edge: .trailing))
                    } else {
                        rightSidebarPlaceholder
                            .transition(.move(edge: .trailing))
                    }
                }
            }
            .navigationTitle(navigationTitleText)
            .onChange(of: selectedPhoto) {
                // Ripristina le regolazioni quando si cambia la foto selezionata
                adjustments.reset()
                isCropModeActive = false
            }
            .toolbar {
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
    ContentView()
}

