# Task List - MyFotoCatalog Improvements

## PRIO-Critical (Immediate)

### 1. [x] Rimuovi il codice CoreData non utilizzato  
**Status:** Pending  
**Priority:** Critical  
**Files:** Persistence.swift  
**Impact:** Rimuove codice non utilizzato che aggiunge complessità  
**Descrizione:** Eliminare Persistence.swift e tutta la gestione CoreData poiché non è mai utilizzata dalla codebase.

### 2. [ ] Proteggi file originali con backup prima del salvataggio  
**Status:** Pending  
**Priority:** Critical  
**Files:** PhotoManager.swift  
**Impact:** Previene perdita accidentale di dati irreversibile  
**Descrizione:** Modificare saveAdjustedPhoto per creare backup del file originale in una cartella 'backups'. Il backup deve includere metadati EXIF.

### 3. [ ] Rifattorizza cropAspectRatio stringly-typed in un enum sicuro  
**Status:** Pending  
**Priority:** Critical  
**Files:** AdjustmentSettings.swift, CropOverlayView.swift, PhotoDetailView.swift  
**Impact:** Previene bug silenziosi e centralizza logica delle proporzioni  
**Descrizione:** Sostituire stringhe di aspect ratio con enum tipizzato: free, original, square1_1, instagram4_5, widescreen16_9. Eliminare duplicazioni.

## PRIO-High (Prima dell'unificazione)

### 4. [ ] Unifica logica di applicazione dei filtri Core Image  
**Status:** Pending  
**Priority:** High  
**Files:** CenterPreviewView.swift, HSLShader.swift  
**Impact:** Riduce codice duplicato e centralizza logica dei filtri  
**Descrizione:** Centralizzare filtri di esposizione, contrasto e riduzione rumore in classe utility. Sostituire duplicazioni.

## PRIO-Medium (Dopo priorità critiche)

### 5. [ ] Aggiungi cache per chiamate API  
**Status:** Pending  
**Priority:** Medium  
**Files:** RepositorySettingsResource.swift  
**Impact:** Ottimizza prestazioni di fetch API  
**Descrizione:** Implementare cache per API responses (mantenere cache per 15 minuti).

## Stato della Pila di Task

**Totale:** 5  
**Critical:** 3 (66%)  
**High:** 1 (20%)  
**Medium:** 1 (20%)  

**Note:**
- RIFARE i backup prima di iniziare modifiche importanti
- Verificare compatibilità con testo in italiano durante refattorizzazioni
- Mantenere vincoli di accesso alla sicurezza di sicurezza scoped di iOS