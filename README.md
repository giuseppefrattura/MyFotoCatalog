# MyFotoCatalog

**MyFotoCatalog** è un'applicazione nativa per macOS sviluppata in **SwiftUI** che consente di importare, organizzare e regolare le tue fotografie in modo professionale, offrendo un'esperienza fluida e immediata in stile Adobe Lightroom.
 
---

## Funzionalità Principali

1. **Gestione del Catalogo e Organizzazione**:
   - Importazione di immagini tramite selezione file con copia automatica nella cartella del catalogo.
   - Organizzazione automatica delle foto in sottocartelle nominate in base alla data di scatto ricavata dai metadati (`AAAA-MM-GG`).
   - Navigazione immediata tramite una colonna laterale sinistra con anteprime rapide raggruppate cronologicamente.

2. **Workspace a Tre Colonne**:
   - **Sinistra**: Elenco cronologico delle miniature raggruppate per data.
   - **Centro**: Anteprima della foto selezionata a schermo intero con sfondo grigio neutro professionale.
   - **Destra**: Pannello informazioni a comparsa (collassabile) che mostra metadati del file, informazioni EXIF della fotocamera (produttore, modello) e strumenti di regolazione.

3. **Regolazioni Foto Professionali (Core Image GPU)**:
   - **Esposizione e Contrasto**: Regolazione fluida e rendering in tempo reale.
   - **Saturazione Globale**: Slider da `0%` (bianco e nero completo) a `200%`.
   - **Saturazione Selettiva HSL (Stile Lightroom)**: 8 canali di colore indipendenti (Rosso, Arancione, Giallo, Verde, Acqua, Blu, Viola, Magenta) regolati tramite un kernel Core Image personalizzato (`CIColorKernel` scritto in GLSL) eseguito direttamente sulla GPU per desaturare o accendere selettivamente singole tonalità.

4. **Strumento di Ritaglio Interattivo (Crop)**:
   - Modalità di ritaglio con griglia dei terzi e maniglie angolari trascinabili direttamente sull'anteprima centrale.
   - Supporto per **Ritaglio Libero**, mantenimento delle proporzioni dell'immagine **Originale**, o formati vincolati tra cui **Instagram 1:1 (Quadrato)**, **Instagram 4:5 (Verticale)** e **Widescreen 16:9**.
   - Mascheramento scuro semitrasparente delle zone esterne al ritaglio.

5. **Modifiche non distruttive e protezione degli originali**:
   - Regolazioni e ritaglio sono salvati automaticamente nel catalogo come ricette versionate; la foto non viene sovrascritta.
   - Una copia della foto esistente viene conservata alla prima modifica. Annulla e ripristina permettono di navigare nella cronologia della sessione.
   - L'esportazione JPEG produce un nuovo file. Le istruzioni per backup e cataloghi precedenti sono in [catalogo-e-backup.md](docs/catalogo-e-backup.md).

---

## Screenshot dell'Applicazione

### Interfaccia Principale e Regolazioni HSL
![Interfaccia Principale](screenshots/main_ui.png)

### Strumento di Ritaglio Interattivo (Instagram & Griglia dei Terzi)
![Strumento Ritaglio](screenshots/crop_ui.png)

---

## Architettura del Codice

L'applicazione è strutturata in moduli SwiftUI e Core Image riutilizzabili:

- [ContentView.swift](MyFotoCatalog/ContentView.swift): Coordina il layout generale a tre colonne e lo stato dell'applicazione.
- [LeftSidebarView.swift](MyFotoCatalog/LeftSidebarView.swift): Gestisce l'elenco cronologico delle miniature ed i filtri per cartella.
- [CenterPreviewView.swift](MyFotoCatalog/CenterPreviewView.swift): Rendering dell'anteprima centrale con applicazione dei filtri ed inserimento dell'overlay di ritaglio.
- [CropOverlayView.swift](MyFotoCatalog/CropOverlayView.swift): Disegna l'overlay grafico con griglia dei terzi, sfondo `evenOdd` e gestisce le gesture di trascinamento e ridimensionamento degli angoli.
- [PhotoDetailView.swift](MyFotoCatalog/PhotoDetailView.swift): Barra laterale destra con metadati EXIF, slider HSL, pulsanti di ritaglio e azioni di salvataggio.
- [AdjustmentSettings.swift](MyFotoCatalog/AdjustmentSettings.swift): Struttura dati unificata che memorizza tutti i parametri di regolazione e ritaglio normalizzati.
- [HSLShader.swift](MyFotoCatalog/HSLShader.swift): Singleton per la compilazione e applicazione a GPU del kernel personalizzato Core Image.
- [PhotoManager.swift](MyFotoCatalog/PhotoManager.swift): Gestore del catalogo (scansione cartelle, lettura metadati EXIF, importazione, eliminazione e salvataggio modifiche a piena risoluzione).

---

## Compilazione locale su Mac Apple Silicon

Il progetto richiede macOS 26.5 o successivo. Lo script usa Xcode completo, verificato con Xcode 27.3 su macOS 27.2.1.

Fai doppio clic su [build-macos.command](build-macos.command) nel Finder oppure esegui dalla radice del progetto

```bash
./build-macos.command --open
```

Senza `--open` lo script compila e verifica la firma locale senza avviare l'app. Il risultato è `build/Local/Build/Products/Release/MyFotoCatalog.app`. Puoi copiarlo in Applicazioni. La firma ad hoc è destinata all'uso locale. La cartella build contiene anche i file intermedi di Xcode.

Per eseguire i test principali usa `bash tests/run-phase1.sh` da Terminale sul Mac. I test delle anteprime richiedono un ambiente in cui Core Image possa effettuare il rendering.
