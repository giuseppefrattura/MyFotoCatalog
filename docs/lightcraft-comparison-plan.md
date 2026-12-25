# Confronto MyFotoCatalog / LightCraft e piano d'integrazione

Data del confronto: 9 novembre 2026.

## Fonti e metodo

- MyFotoCatalog: `README.md` e codice Swift in `MyFotoCatalog/` del repository locale.
- LightCraft: [repository ufficiale](https://github.com/storytold/lightcraft), in particolare README e tabella di stato delle feature.
- Le feature LightCraft sono descritte come stato corrente del progetto; `✅`, `🚧` e `⬜` sono mantenuti come indicati dall'autore.

## Sintesi

MyFotoCatalog copre bene un flusso macOS semplice di importazione, catalogazione per data, anteprima, regolazioni base/HSL, crop e salvataggio/export. Il modello attuale è però **distruttivo**: `PhotoManager.saveAdjustedPhoto` sovrascrive il file originale. LightCraft è invece una libreria/editor non distruttivo, con pipeline RAW, catalogo persistente, editing locale tramite maschere, gestione avanzata del colore, automazione e moduli di stampa/slideshow.

La strategia consigliata è non tentare un porting del codice Rust. Conviene adottare progressivamente i concetti di prodotto e introdurre in Swift/Core Image/Metal un motore di sviluppo indipendente dalla UI, mantenendo MyFotoCatalog macOS-first.

## Feature matrix

| Area | MyFotoCatalog oggi | LightCraft | Gap / decisione |
|---|---|---|---|
| Catalogo | Cartella scelta dall'utente; copia in sottocartelle `YYYY-MM-DD`; scansione e refresh | All Photos, Recently Added, Picks, date, album/cartelle annidati, smart album, stack, virtual copy, Recently Deleted | Gap grande: introdurre catalogo persistente e livelli di organizzazione senza rompere il filesystem attuale |
| Culling | Selezione singola, ricerca per nome, raggruppamento cronologico | Rating 0–5, flag pick/reject/unflag, label colore, Compare/Survey, auto-advance | Priorità alta per workflow fotografico |
| Ricerca e ordinamento | Ricerca filename; ordinamento per data | Query su rating/flag/ISO/camera/date/keyword/person; sort per capture/import/edit/name/rating/size/random; griglie virtualizzate | Estendere il modello metadati e il motore query |
| Metadata | EXIF base: data, marca/modello, dimensioni, formato, peso, percorso | Info panel esteso: titolo, caption, copyright, camera; XMP read/write, preset XMP e `crs:` | Aggiungere modello metadata separato dagli adjustment |
| Editing base | Esposizione, contrasto, saturazione globale | Light: exposure, contrast, highlights, shadows, whites, blacks, tone mapping locale | Estendere `AdjustmentSettings` e pipeline in ordine non distruttivo |
| Colore | HSL: solo saturazione su 8 bande | WB temperatura/tinta/auto/eyedropper, vibrance, saturation, mixer H/S/L, point color, color grading 3-way, calibration, B&W | Gap molto grande; procedere per incrementi |
| Effetti/detail | Noise reduction e sharpness | Texture, clarity, dehaze, vignette, grain; noise luminanza/colore, AI denoise in progresso | Aggiungere prima effetti deterministici, lasciare AI a fase separata |
| Curve | Assenti | Parametric curve e point curve RGB/R/G/B monotone | Nuovo editor + rappresentazione serializzabile |
| Maschere | Assenti | Brush, linear/radial gradient, luminance/color range, add/subtract/intersect, invert, Subject/Sky/Background, Object/Describe | Richiede modello maschere, UI canvas e compositing locale |
| Crop/geometria | Crop interattivo, terzi, Free/Original/1:1/4:5/16:9 | Aspect ratio più ampi, straighten, auto-straighten, flip, rotazioni, griglie/terzi/golden ratio, trasformazioni e constrain crop | Estensione naturale del codice esistente; enum invece di stringhe |
| B&W | Saturazione a zero possibile, nessun mix B&W dedicato | Monochrome + mix B&W a 8 bande + color grading | Aggiungere flag/modalità e 8 canali di luminanza |
| Preset/versioni/history | Reset; adjustment in memoria per la selezione | 41 preset, preset utente, amount 0–200%, profili, versioni, history, copy/paste/sync | Dipende dal catalogo non distruttivo |
| Import | Selezione file; copia; tipi immagine incl. RAW UTType | In-place/copy/move, rename/folder template, devices, duplicate detection, watched folders, local browsing | Import pipeline da riscrivere in job asincroni |
| Formati | JPEG/PNG/HEIC/TIFF/GIF/RAW accettati dall'import, rendering Core Image | Decoder RAW proprietari per molti formati, JPEG/PNG/TIFF/WebP/PSD/JXL/GIF/BMP/HEIF | Non implementare decoder RAW da zero nella prima fase; valutare framework/libreria e fallback preview |
| Export | Sovrascrittura formato originale; export JPEG; Instagram carousel | JPEG/PNG/TIFF/PSD/WebP/AVIF/JXL/DNG/raw/original, sizing, naming template, batch, metadata policy, sharpening, watermark | Prima correggere non-distruttività, poi export job/batch |
| Merge | Assente | HDR, panorama, HDR panorama → DNG | Feature avanzata, bassa priorità iniziale |
| Persistenza | `UserDefaults`/filesystem e scansione; Core Data rimosso/non usato | Append-only operation log, snapshot, compaction, thumbnail cache, crash-safe saves | Fondazione necessaria per quasi tutte le feature |
| Performance | Thumbnail/preview e salvataggio in background; Core Image GPU per HSL | Pipeline wgpu GPU/CPU fallback, cache preview, prefetch next/previous, batch rendering | Introdurre `RenderService`, cache e cancellation |
| Undo | Non evidente nel codice attuale | Undo per ogni azione, incluse azioni agent | Aggiungere command/history stack |
| Automazione | Nessuna API pubblica | Command registry, CLI, JSON-lines control channel, MCP, widget addressable | Fase finale, ma progettare ora comandi stabili |
| Print/contact sheet | Assenti | Contact Sheet PDF, print layout/picture package/custom package, PDF colore gestito | Modulo indipendente, dopo export robusto |
| Slideshow | Assente | Playback, layout/template/background/overlay/title screen, PDF/JPEG/AV1 export | Fase prodotto separata |
| People/geo | Assenti | People/faces, GPX auto-tag, reverse geocoding offline; Map non ancora disponibile | Non portare prima della stabilizzazione metadata |
| Web/multipiattaforma | macOS SwiftUI | macOS/Windows/Linux/WebAssembly | Fuori scope attuale |

Fonti LightCraft per il confronto: [editing e masking](https://github.com/storytold/lightcraft#edit-like-you-mean-it), [organizzazione](https://github.com/storytold/lightcraft#organize-everything), [automazione, stampa e slideshow](https://github.com/storytold/lightcraft#built-for-agents), [tabella stato feature](https://github.com/storytold/lightcraft#feature-status), [architettura](https://github.com/storytold/lightcraft#how-its-built).

## Piano d'integrazione proposto

### Fase 0 — Fondazioni e sicurezza

1. Sostituire `AdjustmentSettings` con un modello Codable versionato (`PhotoEdit`, `AdjustmentSettings`, `CropAspectRatio` enum).
2. Smettere di sovrascrivere l'originale: salvare edit e preview in un catalogo locale, con backup/migrazione per i file già modificati.
3. Aggiungere undo/redo a comandi e test per round-trip Codable.
4. Separare `PhotoManager` in `CatalogStore`, `ImportService`, `MetadataService`, `RenderService`, `ExportService`.

**Accettazione:** riaprendo l'app gli originali sono invariati, le modifiche ricompaiono, undo/redo funziona e un salvataggio interrotto non corrompe catalogo o foto.

### Fase 1 — Catalogo e culling

1. Persistenza SQLite/SwiftData o file log strutturato; migrazione degli elementi scoperti dalla scansione attuale.
2. Album/cartelle, smart album, Recently Added/Deleted, duplicate detection.
3. Rating, flag e color label; filtri combinabili e ordinamento configurabile.
4. Grid virtualizzata, filmstrip, Compare e Survey con zoom sincronizzato.

**Accettazione:** 40.000 elementi navigabili senza bloccare UI; query come `rating:>3 flag:pick camera:X` funzionanti.

### Fase 2 — Pipeline di sviluppo e colore

1. Centralizzare la pipeline già duplicata tra `CenterPreviewView` e `FilterUtility`.
2. Aggiungere highlights/shadows/whites/blacks e tone curve parametriche/point RGB.
3. Aggiungere white balance, vibrance, mixer H/S/L completo e B&W mix.
4. Aggiungere texture, clarity, dehaze, vignette e grain.
5. Usare Metal/Core Image con rendering preview a bassa risoluzione e full-res su commit.

**Accettazione:** tutte le regolazioni sono non distruttive, serializzabili, riproducibili tra preview ed export e misurabili con immagini golden.

### Fase 3 — Crop, geometria e maschere

1. Completare crop con straighten, rotazione, flip, golden ratio e nuovi aspect ratio.
2. Modellare `Mask` come albero di componenti con Add/Subtract/Intersect/Invert.
3. Implementare prima brush, linear/radial gradient, luminance/color range.
4. Compositare gli adjustment locali nella stessa pipeline globale.
5. Valutare Subject/Sky/Object solo dopo una decisione esplicita su modelli opzionali e distribuzione pesi.

**Accettazione:** una maschera può essere modificata, disattivata, duplicata e renderizzata ugualmente in preview/export; l'app resta utilizzabile senza modelli AI.

### Fase 4 — Preset, profili, metadata ed export

1. Preset built-in e utente con amount; profili e versioni dell'edit.
2. Copy/paste/sync per selezione multipla.
3. Metadata estesi e XMP sidecar read/write, con policy esplicita.
4. Export job asincrono con batch, naming template, dimensionamento, output sharpening, watermark e cancellazione.
5. Supportare JPEG/PNG/TIFF/WebP prima di AVIF/JXL/DNG; aggiungere RAW solo con una dipendenza mantenibile.

**Accettazione:** export batch riproducibile, cancellabile e senza perdita dell'originale; gli sidecar restano coerenti.

### Fase 5 — Workflow avanzati

1. Contact sheet PDF e print layout.
2. Slideshow playback/export.
3. HDR/merge panorama come moduli separati.
4. People/face metadata e GPX/reverse geocoding come estensioni opzionali.
5. Command registry interno; solo dopo stabilizzazione, CLI/JSON-lines/MCP.

## Decisioni tecniche consigliate

- **Non copiare l'architettura Rust:** adottare il principio engine-first di LightCraft, ma con moduli Swift testabili e UI SwiftUI sottile.
- **Non usare sovrascrittura come modello di persistenza:** è il rischio principale dell'attuale applicazione e impedisce preset, history, virtual copy e undo robusti.
- **Non partire da AI/RAW/merge:** il massimo valore immediato è catalogo + culling + pipeline non distruttiva.
- **Compatibilità:** mantenere l'import esistente e introdurre migrazioni incrementali; ogni nuova feature deve avere un default neutro e non cambiare l'aspetto delle foto esistenti.
- **Licenze:** LightCraft dichiara licenze Apache-2.0 e MIT nel repository; prima di riusare codice/assets va verificato il file preciso e mantenuta l'attribuzione richiesta. Il piano qui proposto riusa idee e contratti di prodotto, non codice Rust o asset.

## Backlog ordinato

1. Modello edit Codable + enum crop + backup/migrazione originali.
2. RenderService unico + test golden preview/export.
3. CatalogStore persistente + rating/flag/label + query/ordinamento.
4. Grid/filmstrip + Compare/Survey.
5. Highlights/shadows/whites/blacks + tone curve.
6. Preset, history, undo/redo e copy/paste/sync.
7. Metadata/XMP e export batch non distruttivo.
8. Crop/geometry avanzati.
9. Maschere locali base.
10. Print/contact sheet/slideshow.
11. RAW avanzato, AI, HDR/panorama, People/GPX, CLI/MCP.
