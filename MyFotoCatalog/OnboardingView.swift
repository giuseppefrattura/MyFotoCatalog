//
//  OnboardingView.swift
//  MyFotoCatalog
//

import SwiftUI

struct OnboardingView: View {
    @ObservedObject var photoManager: PhotoManager
    @State private var isHovering = false
    
    var body: some View {
        VStack(spacing: 30) {
            Spacer()
            
            // Icona stilizzata premium
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.blue.opacity(0.15), Color.purple.opacity(0.15)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 140, height: 140)
                
                Image(systemName: "photo.on.rectangle.angled")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 65, height: 65)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.blue, .purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .shadow(color: Color.blue.opacity(0.15), radius: 10, x: 0, y: 5)
            
            // Testo
            VStack(spacing: 12) {
                Text("Benvenuto in MyFotoCatalog")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                
                Text("Seleziona una cartella sul tuo Mac per iniziare a gestire e organizzare il tuo catalogo fotografico. Le foto importate verranno automaticamente divise in cartelle organizzate per data di scatto.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 480)
                    .lineSpacing(4)
            }
            
            // Pulsante di selezione
            Button(action: {
                photoManager.selectCatalog { success in
                    if success {
                        print("Catalogo impostato con successo!")
                    }
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.headline)
                    Text("Seleziona Cartella Catalogo...")
                        .font(.headline)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isHovering ? Color.accentColor.opacity(0.9) : Color.accentColor)
                )
                .foregroundColor(.white)
                .shadow(color: Color.accentColor.opacity(0.3), radius: 5, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.2)) {
                    isHovering = hovering
                }
            }
            
            Spacer()
            
            // Informazioni a piè di pagina
            Text("L'applicazione necessita dell'accesso in lettura/scrittura alla cartella selezionata per organizzare le foto.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 20)
        }
        .padding(40)
        .frame(minWidth: 600, minHeight: 450)
        .background(
            Color(NSColor.windowBackgroundColor)
        )
    }
}

#Preview {
    OnboardingView(photoManager: PhotoManager())
}
