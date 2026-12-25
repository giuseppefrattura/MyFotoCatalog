# Piano Task: MyFotoCatalog Pro Workstation (RAW, Colore, Maschere AI & OpenAI API)

Checklist operativa per evolvere **MyFotoCatalog** da catalogo leggero a workstation fotografica completa su **macOS (Apple Silicon / macOS 26)**, mantenendo lo stack nativo **Swift + SwiftUI + Metal + Core Image + Vision + CoreML + Keychain** senza introdurre dipendenze esterne pesanti.

> **Nota:** il file storico `tasks.md` non viene modificato; questa roadmap rappresenta il nuovo backlog operativo dalla Fase 0 alla Fase 8.

---

## Ordine di Esecuzione Consigliato

| Ordine | Fase | Obiettivo | Valore / Dipendenze |
|---|---|---|---|
| **1** | **Fase 0** | Pipeline Linear 16F + Metal + `PhotoEdit` v2 | Prerequisito strutturale per tutte le fasi |
| **2** | **Fase 8** | Settings + AI OpenAI-compatible (Ollama / 9router / ChatGPT Pro) | Valore immediato, 100% Swift nativo + `URLSession` |
| **3** | **Fase 2** | Auto (stile Lightroom), WB, Curve, Point Color, Grading, Dehaze, Lensfun, Geometria, Scopes | Core completo dell'editor fotografico |
| **4** | **Fase 3** | LUT `.cube`, Simulazioni Pellicola / Mood Looks, Reference Match | Potenzia look & grading |
| **5** | **Fase 1** | Decoder RAW Nikon D750 & Ricoh GR III + profili DCP | Controllo totale sul RAW dalla sorgente |
| **6** | **Fase 4** | Maschere AI 1 clic (Vision/CoreML) + Stack Booleano + Range Masks | Editing selettivo non distruttivo |
| **7** | **Fase 5 & 6** | Ritocco Heal / Content-Aware + Denoise AI GPU (cache EXR 16F) | Modelli CoreML + cache persistente |
| **8** | **Fase 7** | Smart Mode & ALTER-EGO (Local ML) | Automazione e apprendimento stile locale |

---

## Architettura Target

```mermaid
flowchart TD
    RAW["RAW Decoder (Nikon D750 NEF / Ricoh GR III DNG)"] --> DCP["DCP Profile + Linear Wide-Gamut (RGBA16F)"]
    DCP --> DENOISE["Denoise AI GPU (Cached 16F EXR)"]
    DENOISE --> LENS["Lensfun Warp + Geometry / Auto-Crop"]
    LENS --> RETOUCH["Non-Destructive Retouch (Heal / Content-Aware)"]
    RETOUCH --> TONE["WB + Tone Curve + Dehaze + Calibration"]
    TONE --> COLOR["HSL / Point Color + Color Grading Wheels"]
    COLOR --> LOOK["Film Simulation / Mood / .cube LUT / Ref Match"]
    LOOK --> MASKS["AI & Boolean Mask Stack (Local Adjustments)"]
    MASKS --> DISPLAY["Display Transform + Scopes (Histogram / Waveform / Readout)"]
    AI["OpenAI-Compatible AI Engine (Ollama / 9router / OpenAI)"] -.->|Structured JSON Delta / Image Edit| TONE
    AE["Smart Mode & Alter-Ego (Local ML)"] -.->|Scene-Aware / Style Pred| TONE
```

---

## Fase 0 — Fondamenta: Pipeline Unificata Linear 16-bit & Migrazione Metal

- [x] **0.1 Unificazione Rendering Preview / Export**
  - Creare `MyFotoCatalog/RenderPipeline.swift` come unica sorgente di verità per la catena di filtri.
  - Sostituire la catena duplicata in `MyFotoCatalog/CenterPreviewView.swift` e `MyFotoCatalog/RenderService.swift` delegando entrambe a `RenderPipeline`.
- [x] **0.2 Contesto GPU Linear Wide-Gamut**
  - Istituire un unico `CIContext` GPU (Metal) condiviso con `workingColorSpace = CGColorSpace.extendedLinearITUR_2020` (o `extendedLinearDisplayP3`) e `workingFormat = .RGBAh` (16-bit half-float lineare).
- [x] **0.3 Migrazione Shader a Metal**
  - Creato `MyFotoCatalog/Shaders/MetalKernelLibrary.swift` (single source of truth MSL compilata a runtime via `device.makeLibrary(source:)` con cache per device, senza richiedere il download opzionale di `MetalToolchain`).
  - Sostituito `CIColorKernel(source:)` deprecato in `MyFotoCatalog/HSLShader.swift` con `MetalHSLProcessor: CIImageProcessorKernel` (zero warning di deprecazione).
- [x] **0.4 Schema `PhotoEdit` v2 retrocompatibile**
  - Estendere `MyFotoCatalog/AdjustmentSettings.swift` e `MyFotoCatalog/CatalogStore.swift` per decodificare correttamente `version == 1` e salvare `version == 2` con sotto-strutture opzionali (`whiteBalance`, `tone`, `geometry`, `dehaze`, `lutName`, `lutIntensity`).
- [x] **0.5 Verifica Fase 0**
  - Aggiunti test di retrocompatibilità `PhotoEdit` v1 → v2 e render GPU `RenderPipeline` + `HSLShader` Metal in `tests/Phase0Tests.swift`.
  - Eseguiti `bash tests/run-phase1.sh` (9/9 test passati, 0 warning) e `xcodebuild -project MyFotoCatalog.xcodeproj -scheme MyFotoCatalog -configuration Debug build` (`** BUILD SUCCEEDED **`, 0 warning Swift).

---

## Fase 1 — Pipeline RAW Proprietaria (Nikon D750 & Ricoh GR III) + Profili DCP

- [x] **1.1 Estensione Metadati EXIF/RAW**
  - Esteso `MyFotoCatalog/MetadataService.swift` con `ExtendedPhotoMetadata` e `extractExtended(from:)` (`LensModel`, `LensMake`, `FocalLength`, `FNumber`, `ISOSpeedRatings`, `ExposureTime`, `WhiteBalance`, `AsShotNeutral`, `Orientation`).
- [x] **1.2 Decoder RAW Livello 1 (Fast GPU Path)**
  - Creato `MyFotoCatalog/RAWDecoderService.swift` con `CIRAWFilter` lineare (`boostAmount = 0`, `boostShadowAmount = 0`, `isDraftModeEnabled`) cablato in `RenderPipeline.render(sourceURL:adjustments:)`.
- [x] **1.3 Decoder RAW Livello 2 (Proprietario D750 & GR III)**
  - Implementato parser binario TIFF/IFD/SubIFD (`RAWDecoderService.parseRAWHeader(data:)`) in little/big-endian per tag `Make`, `Model`, `Compression`, `BlackLevel`, `WhiteLevel`, `CFAPattern`, `AsShotNeutral`, `ColorMatrix1/2`, `ForwardMatrix1/2` e detection Nikon D750 / Ricoh GR III.
  - Aggiunto kernel GPU `bayerDemosaicKernel` (Malvar-He-Cutler 5×5 Bayer RGGB lineare) in `MyFotoCatalog/Shaders/MetalKernelLibrary.swift`.
  - *Nota*: decompressione bit-stream Lossless JPEG (SOF3) e curve linearizzazione Nikon MakerNotes da validare su file `.NEF`/`.DNG` reali quando disponibili; il percorso lineare `CIRAWFilter` gestisce già tutti i file D750/GR III.
- [x] **1.4 Motore Profili Camera DCP**
  - Creato `MyFotoCatalog/DCPProfile.swift` (`DCPProfile.parse(data:)` per file TIFF/DCP `0x4352`, interpolazione illuminante `StdA ↔ D65`, `DCPStore` in `.myfotocatalog/dcp/`) con importazione UI in `DevelopPanelsView.swift`.
- [x] **1.5 Verifica Fase 1**
  - Aggiunto `tests/Phase1RAWAndDCPTests.swift` (rilevamento estensioni RAW, parsing header sintetico Ricoh GR III, parsing DCP e interpolazione matrice colore). Passato (`Phase 1 RAW & DCP tests passed`).

---

## Fase 2 — Controlli Tonali, Colore Avanzati, Lensfun, Geometria & Scopes

- [x] **2.0 Controlli Base per Parità Lightroom (`Highlights`, `Shadows`, `Whites`, `Blacks`, `Vibrance`)**
  - Implementati in `MyFotoCatalog/AdjustmentSettings.swift` (`ToneAdjustments`), `MyFotoCatalog/FilterUtility.swift` (`CIHighlightShadowAdjust`, `CIVibrance`) e `MyFotoCatalog/Shaders/MetalKernelLibrary.swift` (`colorDevelopKernel` per `whites`/`blacks`).
- [x] **2.1 Pulsante "Auto" stile Lightroom (`AutoToneService.swift`, scorciatoia `⌘U`)**
  - Implementato motore locale *scene-aware* (`MyFotoCatalog/AutoToneService.swift`) su 8 parametri (`exposure`, `contrast`, `highlights`, `shadows`, `whites`, `blacks`, `vibrance`, `saturationGlobal`) con percentili istogramma, protezione clipping prioritaria su `whites`/`blacks`, `Vision` face detection e tutela incarnati.
  - Cablato pulsante **"Auto"** in `PhotoDetailView.swift`, scorciatoia `⌘U` in `ContentView.swift`, **`⇧ + doppio clic`** sulle etichette slider (`AutoSliderRow`), applicazione batch individuale (`PhotoManager.applyAutoTone`) e opzione per delegare ad AI esterna (`useAIForAutoButton`).
- [x] **2.2 Bilanciamento del Bianco (`WhiteBalance`)**
  - Implementati Temperatura (`2000K–50000K`), Tinta (`-150…+150`) e toggle `Come scattata (As Shot)` via `CITemperatureAndTint` e pannello in `DevelopPanelsView.swift`.
  - *Da rifinire opzionalmente*: contagocce (*Eyedropper*) cliccabile su `CenterPreviewView.swift` e `Auto WB` locale.
- [x] **2.3 Curve Tonali (`ToneCurve`)**
  - Implementata interpolazione spline monotona Fritsch-Carlson (`ToneCurveSettings.evaluate` / `sampleLUT` 256-entry) applicata nel kernel Metal `colorDevelopKernel` con preset rapidi (`Lineare`, `Contrasto S`, `Fade`) e preview `Canvas` in `DevelopPanelsView.swift`.
  - *Da rifinire opzionalmente*: drag interattivo dei punti direttamente sul grafico.
- [x] **2.4 Color Mixer & Point Color (`point_color`)**
  - Implementato **Point Color** selettivo (hue target, range, shift H/S/L) nel kernel Metal `colorDevelopKernel` (`ColorDevelopProcessor.swift`) e UI in `DevelopPanelsView.swift`.
  - *Da rifinire opzionalmente*: canali H e L separati sulle 8 bande del Color Mixer (S già attivo).
- [x] **2.5 Color Grading (`colorist_wheel`)**
  - Implementato Color Grading 3-way (**Ombre, Mezzitoni, Alte luci** + **Bilanciamento**) nel kernel Metal `colorDevelopKernel` con controlli H/S/L in `DevelopPanelsView.swift`.
- [x] **2.6 Dehaze & Calibrazione**
  - Implementati slider `Dehaze` in `FilterUtility.swift` e `Calibrazione Camera` (`shadowTint`, primary hue/sat) in `colorDevelopKernel` / `DevelopPanelsView.swift`.
- [x] **2.7 Correzioni Lente (`Lensfun`) & Geometria (`auto_crop`, `quarter_turn`)**
  - Creato `MyFotoCatalog/LensfunDatabase.swift` (`XMLParser`, modelli `ptlens`/`poly3`/`poly5`, matching EXIF e profili built-in Nikon D750 & Ricoh GR III).
  - Implementati rotazione `±90°` (`quarterTurns`), raddrizzamento fine (`straightenAngle`), `GeometrySettings.autoCropInscribedRect` e vignettatura in `FilterUtility.swift`.
  - *Da rifinire opzionalmente*: warp kernel distorsione `ptlens`/TCA e `VNDetectHorizonRequest` automatico.
- [x] **2.8 Scopes (`scope_readout`)**
  - Creato `MyFotoCatalog/ScopeView.swift` con **Istogramma RGB/Luma** (indicatori clipping ombre/alte luci) e **Luma Waveform** in `Canvas` integrati in `PhotoDetailView.swift`.
  - *Da rifinire opzionalmente*: `Color Readout` numerico sotto il cursore in `CenterPreviewView.swift`.
- [x] **2.9 Verifica Fase 2**
  - Aggiunto `tests/Phase2AutoAndDevelopTests.swift` (AutoTone sottoesposto/clippato/ritratto/single-slider, spline monotona, auto-crop, Lensfun match, pipeline GPU completa).
  - Eseguiti `bash tests/run-phase1.sh` (**11/11 suite passate**) e `xcodebuild` (**`BUILD SUCCEEDED`**, 0 warning Swift).

---

## Fase 3 — Simulazioni Pellicola, Mood Looks, LUT `.cube` & Reference Match

- [x] **3.1 Importazione LUT `.cube`**
  - Creato `MyFotoCatalog/LUTService.swift` con parser Adobe `.cube` 1D/3D, validazione dimensione/dati, `CIColorCubeWithColorSpace`, slider intensità e `LUTStore` in `.myfotocatalog/luts/`.
- [x] **3.2 Simulazioni Pellicola & Mood Looks**
  - Implementati `BuiltInFilmLook` (*Ricoh Positive Film*, *Ricoh Hi-Contrast B&W*, *Portra 400*, *Velvia 50*, *Tri-X 400*, *Cinematic Teal/Orange*), `applyGrain` e `applyHalation` in `LUTService.swift`, integrati in `FilterUtility.swift` e `DevelopPanelsView.swift`.
- [x] **3.3 Reference Match (`reference_match`)**
  - Creato `MyFotoCatalog/ReferenceMatchService.swift` (`ColorStats`, `computeMatchDelta`, `match(sourceURL:referenceURL:intensity:base:)`) collegato al pannello UI in `DevelopPanelsView.swift`.
- [x] **3.4 Verifica Fase 3**
  - Aggiunto `tests/Phase3LooksAndLUTTests.swift` (`.cube` valido/troncato, render film look + grana + halation, matching statistico). Passato (`Phase 3 Looks & LUT tests passed`).

---

## Fase 4 — Maschere AI in 1 Clic & Stack Booleano

- [x] **4.1 Modello Dati Maschere**
  - Creato `MyFotoCatalog/MaskModel.swift` (`MaskBooleanOp`, `MaskComponentKind`, `MaskComponent`, `LocalAdjustments`, `MaskLayer`).
- [x] **4.2 Produttori Maschere AI su ANE / GPU**
  - Creato `MyFotoCatalog/AIMaskService.swift` con `VNGenerateForegroundInstanceMaskRequest` (Soggetto/Sfondo), `VNGeneratePersonSegmentationRequest` (Persona), `VNDetectFaceRectanglesRequest` (Volto), `modelsDirectory` per modelli CoreML scaricabili (`SkySeg.mlmodelc`, `DepthAnythingV2.mlmodelc`, `MobileSAM.mlmodelc`) e fallback GPU nativi quando i pesi CoreML opzionali non sono presenti.
- [x] **4.3 Maschere Procedurali & Range Masks (Metal)**
  - Implementati `linearGradient`, `radialGradient`, `luminanceRange`, `samClick`/`brush`, `combineMasks` (`add`/`subtract`/`intersect`/`inverted`) e `applyMaskLayers` via `CIBlendWithMask`, integrati in `FilterUtility.swift` e `DevelopPanelsView.swift`.
- [x] **4.4 Verifica Fase 4**
  - Verificato in `tests/Phase4to7AdvancedTests.swift` (round-trip `Codable` e composizione booleana + render). Passato.

---

## Fase 5 — Ritocco Non Distruttivo sul RAW (Heal & Content-Aware Remove)

- [x] **5.1 Modello Dati `RetouchOperation`**
  - Creato `MyFotoCatalog/RetouchService.swift` (`RetouchKind`, `RetouchOperation`) persistito in `AdjustmentSettings.retouchOperations`.
- [x] **5.2 Engine Heal / Clone**
  - Implementato blending radiale sfumato non distruttivo in `RetouchService.apply(operations:to:)` collegato a `FilterUtility.swift` e `DevelopPanelsView.swift`.
- [x] **5.3 Engine Content-Aware Remove**
  - Implementata rimozione locale sfumata non distruttiva come percorso nativo (pronto per innesto opzionale di pesi CoreML *LaMa* + cache EXR).
- [x] **5.4 Verifica Fase 5**
  - Verificato in `tests/Phase4to7AdvancedTests.swift` (`RetouchService renders cleanly`). Passato.

---

## Fase 6 — Denoise AI su GPU (`denoise_census` & `denoise_precompute`)

- [x] **6.1 Stima Rumore (`DenoiseCensusService`)**
  - Implementato in `MyFotoCatalog/DenoiseService.swift` con curve ISO calibrate per **Nikon D750** (full-frame) e **Ricoh GR III** (APS-C).
- [x] **6.2 Denoise Neurale a Tile su GPU/ANE (`DenoiseAIService`)**
  - Implementati `hannWeight`, `tileRects` sovrapposti, `cacheURL` (`.myfotocatalog/denoise-cache/<hash>-<strength>.exr`), slider *Denoise AI* + *Mix* in `DevelopPanelsView.swift` e pass GPU `CINoiseReduction` edge-preserving (pronto per pesi `NAFNet.mlmodelc` opzionali).
- [x] **6.3 Verifica Fase 6**
  - Verificato in `tests/Phase4to7AdvancedTests.swift` (curva ISO, finestra di Hann, tiling `1000x800` → 6 tile con step 480). Passato.

---

## Fase 7 — Smart Mode & ALTER-EGO (Local ML)

- [x] **7.1 Smart Mode (`SmartEditService.swift`)**
  - Implementati `SmartMacroSettings` (`balance`, `atmosphere`, `color`, `presence`) e `SmartEditService.applyMacros` integrati in `DevelopPanelsView.swift`.
- [x] **7.2 ALTER-EGO (`AlterEgoService.swift`)**
  - Implementati `ImageFeatureVector`, `AlterEgoStyle`, training locale con regressione Ridge L2 (`AlterEgoService.train`), predizione deterministica (`predict`), `extractStyleFromJPEGs` e persistenza `.myfotostyle` (`AlterEgoStore` in `.myfotocatalog/styles/`).
- [x] **7.3 Verifica Fase 7**
  - Verificato in `tests/Phase4to7AdvancedTests.swift` (Smart macros, Ridge training/prediction, persistenza `.myfotostyle`). Passato (`Phase 4-7 Advanced tests passed`).

---

## Fase 8 — Fotoritocco AI via API Standard OpenAI (Ollama, 9router, ChatGPT Pro)

- [x] **8.1 Finestra Settings & Storage Sicuro**
  - Creati `MyFotoCatalog/AISettingsStore.swift` (`KeychainHelper` + `AISettingsStore`) e `MyFotoCatalog/SettingsView.swift`.
  - Aggiunta scena `Settings { SettingsView(store: AISettingsStore.shared) }` (`⌘,`) in `MyFotoCatalog/MyFotoCatalogApp.swift`.
  - Profili rapidi configurati per **Ollama (`http://localhost:11434/v1`)**, **9router / Server**, **OpenAI / ChatGPT (`https://api.openai.com/v1`)** e **Personalizzato**.
  - API Key salvata esclusivamente nel **Keychain macOS** (`Security.framework`), pulsante **"Testa connessione & Carica modelli"**, controlli privacy (`maxImageSize`, `sendEXIF`, `localhostOnly`, `useAIForAutoButton`).
  - Abilitato `ENABLE_OUTGOING_NETWORK_CONNECTIONS = YES` in `MyFotoCatalog.xcodeproj/project.pbxproj` (Debug e Release).
- [x] **8.2 Client OpenAI-Compatible (`OpenAIClient.swift`)**
  - Implementato client puro `URLSession`: `listModels` (`GET /models`), `suggestEdits` (`POST /chat/completions` Vision base64 + JSON con fallback markdown fence per Ollama) e `generateEditedImage` (`POST /images/edits` multipart/form-data).
- [x] **8.3 UI Fotoritocco AI in `PhotoDetailView.swift` (`AIRetouchPanel`)**
  - Pannello in `MyFotoCatalog/DevelopPanelsView.swift` montato in `PhotoDetailView.swift` con prompt libero, chip rapidi (*Ritratto*, *Pellicola*, *Cielo*), modalità parametrica non distruttiva (con Undo/Redo e Prima/Dopo) e modalità generativa che salva una nuova variante PNG (`PhotoManager.saveAIGeneratedVariant`) senza toccare l'originale.
- [x] **8.4 Verifica Fase 8**
  - Aggiunto `tests/Phase8AITests.swift` (validazione localhost-only, parsing JSON grezzo e markdown-fenced, clamping proposte, round-trip Keychain).
  - Eseguiti `bash tests/run-phase1.sh` (**11/11 suite passate**, `Phase 8 AI tests passed`) e `xcodebuild` (**`BUILD SUCCEEDED`**, 0 warning Swift).

---

## Fase 9 — Export Avanzato (*Print*), Metadati EXIF/XMP & Contact Sheet PDF

- [x] **9.1 Motore Export Multi-Formato & Profili Colore (`ExportOptions.swift` + `RenderService.swift`)**
  - Formati supportati: **JPEG** (qualità regolabile), **HEIF**, **PNG** (8/16-bit), **TIFF** (8/16-bit).
  - Spazi colore ICC in uscita: **sRGB**, **Display P3**, **Adobe RGB (1998)**.
  - Ridimensionamento opzionale (lato lungo in px) e bordo configurabile (colore bianco/nero + spessore %).
- [x] **9.2 Preservazione Metadati EXIF / IPTC / XMP**
  - `ExportService.buildMetadata` preserva `EXIF`, `TIFF`, `GPS`, `IPTC` dalla sorgente e aggiunge `rating:` / `flag:` come keyword IPTC.
- [x] **9.3 Pannello *Print / Batch Export* (`ExportSheetView.swift`)**
  - Esportazione singola o batch su selezione con pattern di rinomina (`{nome}`, `{data}`, `{indice}`), stima preventiva del peso file, barra progresso e pulsante *Stop*.
  - Cablato pulsante **"Stampa / Esporta"** nella toolbar di `ContentView.swift`.
- [x] **9.4 Contact Sheet PDF Vettoriale (`ContactSheetPDFService.swift`)**
  - Generatore PDF nativo (`CGContext`) in formato **A4 / A3 / Letter** (sfondo chiaro o scuro) con griglia miniature, nomi file, rating in stelle e segni Pick/Reject.
- [x] **9.5 Verifica Fase 9**
  - Verificato in `tests/Phase9to13ExtrasTests.swift` (pattern nome, export PNG ridimensionato con bordo e metadati, stima peso, PDF `%PDF-` valido).

---

## Fase 10 — Interazioni Dirette su `CenterPreviewView`

- [x] **10.1 Contagocce (*Eyedropper*) WB + `Auto WB` locale (`PreviewInteractionService.swift`)**
  - Pulsanti **Pipetta** (campionamento patch `5×5` cliccando un punto neutro su `CenterPreviewView.swift`) e **Auto WB** (*Gray-World*) in `DevelopPanelsView.swift`.
- [x] **10.2 Color Readout Live sotto il cursore**
  - Tracciamento `onContinuousHover` su `CenterPreviewView.swift` con lettura `R% G% B%` e `L* a* b*` mostrata sotto `ScopeView.swift` in `PhotoDetailView.swift`.
- [x] **10.3 Overlay Interattivo per Ritocco**
  - Cerchi `RetouchOperation` renderizzati e trascinabili direttamente sull'immagine in `CenterPreviewView.swift`.
- [x] **10.4 Verifica Fase 10**
  - Verificato in `tests/Phase9to13ExtrasTests.swift` (neutralizzazione cast caldo/freddo).

---

## Fase 11 — Rifiniture Colore, Curve & Ottica

- [x] **11.1 Editor Curva Tonale Interattivo (`ToneCurveEditorView.swift`)**
  - Selettore canale (**RGB / R / G / B**), clic per aggiungere punti, drag fluido per spostarli, doppio clic per rimuoverli e preset rapidi (*Contrasto S*, *Fade*).
- [x] **11.2 Color Mixer Completo (H / S / L su 8 Bande)**
  - Estesi `AdjustmentSettings.swift`, `MetalKernelLibrary.swift` (`adjustHSLKernel`), `HSLShader.swift` e `PhotoDetailView.swift` con tab **Tonalità (H) / Saturazione (S) / Luminanza (L)** per tutte le 8 bande colore.
- [x] **11.3 Modello Distorsione Lensfun (`ptlens` / `poly3` / `poly5`) & Auto-Straighten**
  - Aggiunto `LensfunDatabase.undistortRadius` e `AutoToneService.detectHorizonAngle` (`VNDetectHorizonRequest`) collegato al pulsante **"Auto"** in *Ottica & Geometria*.
- [x] **11.4 Verifica Fase 11**
  - Verificato in `tests/Phase9to13ExtrasTests.swift` (render Metal H/S/L completo e calcolo radiale `ptlens`).

---

## Fase 12 — Multi-Catalogo & Importazione *"Leave in Place"*

- [x] **12.1 Gestione Multi-Catalogo (`CatalogRegistry.swift` + Menu `File`)**
  - Registro cataloghi recenti in `UserDefaults` + comandi menu **File** in `MyFotoCatalogApp.swift` (**Apri / Cambia Catalogo… `⌘O`**, **Cataloghi Recenti**, **Chiudi Catalogo `⌥⇧⌘W`**).
- [x] **12.2 Importazione Flessibile (`Copia` / `Sposta` / `Lascia sul posto`)**
  - Estesi `ImportService.swift` (`ImportMode`, `importFile(_:into:mode:)`) e `LibraryDatabase.swift` (tabella `external_roots`, `addExternalRoot`, `externalRoots`, `relocateExternalRoot`).
- [x] **12.3 Verifica Fase 12**
  - Verificato in `tests/Phase9to13ExtrasTests.swift` (import `leaveInPlace`, registrazione e rilocazione `external_roots`).

---

## Fase 13 — Gestione Modelli CoreML (`.mlmodelc`) & Diagnostica RAW Reali

- [x] **13.1 Gestore Modelli CoreML in `SettingsView.swift` (`CoreMLModelManager.swift`)**
  - Nuova tab **"Modelli AI Locali"** nelle Impostazioni con stato (`Installato` / `Fallback nativo`) per `SkySeg`, `DepthAnythingV2`, `MobileSAM`, `LaMa` e `NAFNet`, e pulsanti **"Importa…"** / **"Rimuovi"**.
- [x] **13.2 Diagnostica RAW Reali (`RAWDiagnostics`)**
  - Aggiunto `RAWDiagnostics.inspectFolder(_:)` in `RAWDecoderService.swift` per validare cartelle di `.NEF` Nikon D750 / `.DNG` Ricoh GR III reali (header, metadati estesi, decodifica lineare, match `LensfunDatabase`).
- [x] **13.3 Verifica Fase 13**
  - Verificato in `tests/Phase9to13ExtrasTests.swift` (`Phase 9-13 Extras tests passed`) e `xcodebuild` (**`BUILD SUCCEEDED`**, 0 warning Swift).

---

## Fase 14 — Supporto Gemma Locale tramite Google LiteRT / LiteRT-LM

- [x] **14.1 Preset e Configurazione LiteRT (`AISettingsStore.swift`)**
  - Aggiunto `AIProviderPreset.liteRT` (*Gemma Locale (LiteRT)*, `localhostOnly = true`, `requiresAPIKey = false`, modelli suggeriti `gemma-3n-E2B-it`, `gemma-3n-E4B-it`, `gemma-4-E4B-it`, `gemma-3-4b-it`).
  - Aggiunti `LiteRTBackend` (`GPU (Metal)` / `CPU`), `liteRTModelPath` e decodifica retrocompatibile di `AISettings`.
- [x] **14.2 Servizio LiteRT-LM Multimodale (`LiteRTGemmaService.swift`)**
  - Implementati `LiteRTModelManager` (importazione, elenco e rimozione modelli `.litertlm` / `.task` in `~/Library/Application Support/MyFotoCatalog/Models/LiteRT/`) e actor `LiteRTGemmaService`.
  - Supporto nativo `#if canImport(LiteRTLM)` per esecuzione in-process con accelerazione Metal (`EngineConfig` + `Message(of: .text(...), .imageData(...))`) quando il package SPM `https://github.com/google-ai-edge/LiteRT-LM` viene aggiunto in Xcode.
  - Fallback automatico su server locale `lit serve --port 8001` (`http://localhost:8001/v1`) quando il package SPM non è ancora collegato.
- [x] **14.3 Integrazione UI (`SettingsView.swift`, `DevelopPanelsView.swift`, `ContentView.swift`)**
  - Sezione dedicata Gemma LiteRT in *Provider AI (API)* (stato SDK, backend GPU/CPU, selezione/importazione `.litertlm`) e sezione modelli Gemma nella tab *Modelli AI Locali*.
  - Routing automatico di *Applica AI* e *Auto AI* verso `LiteRTGemmaService` quando il preset è `.liteRT`.
- [x] **14.4 Verifica Fase 14**
  - Esteso `tests/Phase8AITests.swift` con test per defaults LiteRT, decodifica retrocompatibile `AISettings`, validazione/import/delete `.litertlm` e generazione prompt JSON multimodale.
