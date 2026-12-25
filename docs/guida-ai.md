# Guida alla configurazione AI (Locale e Remota) — MyFotoCatalog

Questa guida spiega come configurare e utilizzare correttamente le funzioni di fotoritocco AI di **MyFotoCatalog** sia con modelli **locali** sul Mac (**Ollama**, **Google LiteRT / Gemma**) sia con provider/gateway **remoti o self-hosted** (**9router**, **OpenRouter**, **Claude**, **Codex / OpenAI / ChatGPT**).

---

## 1. Come funziona l'AI in MyFotoCatalog

Tutte le impostazioni si aprono dalla barra dei menu oppure con **`⌘,`** (**Impostazioni**), divise in due schede:

- **Provider AI (API)**: configura il backend principale (profilo rapido, `Base URL`, `API Key`, modello Vision/Edit, opzioni privacy).
- **Modelli AI Locali**: gestisce i modelli **Gemma LiteRT** (`.litertlm` / `.task`) e i modelli **CoreML** opzionali per maschere e denoise (`SkySeg.mlmodelc`, `DepthAnythingV2.mlmodelc`, `MobileSAM.mlmodelc`, `LaMa.mlmodelc`, `NAFNet.mlmodelc`), salvati in:
  ```text
  ~/Library/Application Support/MyFotoCatalog/Models/
  ```
  I modelli Gemma LiteRT vengono copiati nella sottocartella:
  ```text
  ~/Library/Application Support/MyFotoCatalog/Models/LiteRT/
  ```

### Standard di comunicazione
MyFotoCatalog usa le API standard **OpenAI-compatible**:
- `GET {baseURL}/models` → verifica connessione e caricamento elenco modelli (**Testa connessione & Carica modelli**).
- `POST {baseURL}/chat/completions` → fotoritocco **parametrico non distruttivo** con immagine codificata JPEG base64 (`image_url`) e richiesta di risposta JSON (`response_format: { "type": "json_object" }`).
- `POST {baseURL}/images/edits` → generazione **variante immagine** (`multipart/form-data`, supporta risposte `b64_json` o `url`).

> **Nota importante:** L'unica eccezione nativa è **Gemma Locale (LiteRT)** quando il package SPM `LiteRTLM` è collegato in Xcode: in quel caso l'inferenza parametrica gira *in-process* su Metal senza passare da HTTP.

### Due modalità di fotoritocco nel pannello *Assistente AI (Fotoritocco)*

| Modalità | Pulsante | Endpoint | Comportamento |
| --- | --- | --- | --- |
| **Parametrica (Non distruttiva)** | **Applica AI** (oppure chip rapidi *Ritratto*, *Pellicola*, *Cielo*) | `/chat/completions` (o `LiteRTGemmaService` nativo) | Analizza la foto e restituisce un JSON di slider (`exposure`, `contrast`, `highlights`, `shadows`, `whites`, `blacks`, `vibrance`, `saturationGlobal`, `temperature`, `tint`, `dehaze`, `sharpness`, `noiseReduction`, saturazione per canale HSL) limitati automaticamente ai range validi. Supporta **Undo/Redo (`⌘Z`)**, **Prima/Dopo (`\`)** e salvataggio come preset. |
| **Generativa (Nuovo file)** | **Variante Img** | `/images/edits` | Richiede un prompt non vuoto e un endpoint/modello che supporti l'editing immagini OpenAI (es. `gpt-image-1`). Salva una nuova immagine `<nome>_ai_YYYYMMDD_HHMMSS.png` nella stessa cartella, **senza modificare il file originale**, e aggiorna il catalogo. |

### Integrazione con il pulsante Auto (`⌘U`)
- Nella scheda **Provider AI (API)** trovi il toggle **Usa AI esterna per il pulsante "Auto"**.
- Quando è **disattivato** (default), `⌘U` applica il motore locale deterministico.
- Quando è **attivo** ed è selezionata **una sola foto**, `⌘U` interroga il provider AI configurato (LiteRT nativo se il profilo è `Gemma Locale (LiteRT)`, altrimenti `OpenAIClient`) per calcolare un bilanciamento automatico in stile Lightroom Auto.

### Sicurezza e Privacy
- **macOS Keychain**: le API Key **non** vengono mai salvate in `UserDefaults`. Sono memorizzate nel Keychain di sistema (servizio `com.myfotocatalog.ai`), una chiave distinta per ciascun profilo rapido (`Ollama (Locale)`, `9router / Server`, `OpenAI / ChatGPT`, `Personalizzato`).
- **Solo localhost (blocca host remoti)**: se attivo, consente richieste solo verso `localhost`, `127.0.0.1`, `::1` o `[::1]`. Si attiva automaticamente quando scegli `Ollama (Locale)` o `Gemma Locale (LiteRT)` e si disattiva sugli altri profili.
- **Risoluzione max anteprima inviata**: `512 px (veloce)`, `1024 px (bilanciata)` (default) o `1600 px (dettagliata)`. La qualità JPEG inviata è 0.85. Per **Variante Img** viene inviato un PNG con lato massimo `max(512, maxImageSize)`.
- **Invia metadati EXIF (fotocamera, lente, ISO)**: se attivo, allega al prompt marca e modello della fotocamera disponibili nei metadati della foto.

> **Nota App Sandbox:** Il target macOS ha `ENABLE_APP_SANDBOX = YES` e `ENABLE_OUTGOING_NETWORK_CONNECTIONS = YES`, quindi le connessioni HTTP/HTTPS verso server locali o remoti funzionano out-of-the-box.

---

## 2. Ollama (Locale su Mac)

Ideale per lavorare **100% offline** con modelli Vision su Apple Silicon, senza costi API.

### Prerequisiti
1. Installa e avvia [Ollama](https://ollama.com).
2. Scarica un modello **con supporto Vision** (i modelli solo testo non possono analizzare le foto):
   ```bash
   ollama pull qwen2.5vl
   # Alternative valide:
   ollama pull gemma3
   ollama pull llama3.2-vision
   ollama pull llava
   ```
3. Verifica che il server locale risponda:
   ```bash
   ollama list
   curl http://localhost:11434/v1/models
   ```

### Configurazione in MyFotoCatalog (`⌘,`)
- **Profilo rapido**: `Ollama (Locale)`
- **Base URL**: `http://localhost:11434/v1` (precompilato)
- **API Key**: lascia **vuoto** (non richiesta)
- **Modello Vision / Edit**: `qwen2.5vl` (o `gemma3`, `llama3.2-vision`, `llava`)
- **Solo localhost**: **ON**
- Premi **Testa connessione & Carica modelli** per verificare la lista dei modelli installati.

### Limiti
- Supporta la modalità **Parametrica (`Applica AI`)** e `⌘U` con AI.
- **Non** supporta la modalità **Generativa (`Variante Img`)** perché Ollama non espone `/v1/images/edits`.
- I modelli Vision più piccoli possono talvolta aggiungere testo extra o blocchi ```` ```json ````: MyFotoCatalog ripulisce automaticamente sia i blocchi Markdown sia eventuale testo attorno all'oggetto JSON.

---

## 3. Google LiteRT / LiteRT-LM (Gemma Locale su Metal)

Ideale per eseguire modelli **Gemma** multimodali localmente su macOS tramite il runtime LiteRT-LM di Google.

In **MyFotoCatalog** sono supportate due modalità:

### Opzione A — Esecuzione nativa *in-process* (Metal)
1. Apri il progetto in **Xcode**.
2. Vai in **File → Add Package Dependencies…** e aggiungi:
   ```text
   https://github.com/google-ai-edge/LiteRT-LM
   ```
   collegando il prodotto **`LiteRTLM`** al target `MyFotoCatalog`.
3. Ricompila e avvia l'app: nelle Impostazioni (`⌘,`) comparirà la scritta verde **`SDK LiteRTLM nativo attivo (accelerazione Metal).`**.
4. Procura un modello Gemma compatibile in formato **`.litertlm`** o **`.task`** (es. `gemma-3n-E2B-it`, `gemma-3n-E4B-it`, `gemma-4-E4B-it`, `gemma-3-4b-it`).
5. In **Impostazioni → Provider AI (API)** seleziona:
   - **Profilo rapido**: `Gemma Locale (LiteRT)`
   - **Backend LiteRT**: `GPU (Metal)` (consigliato) oppure `CPU`
   - Premi **Importa…** accanto a *File modello (.litertlm / .task)* (oppure usa la scheda **Modelli AI Locali → Importa .litertlm…**).
6. In **Modelli AI Locali** puoi vedere la dimensione dei modelli importati, attivarne uno con **Usa** o eliminarlo con **Rimuovi**.

> Nota tecnica: nel codice attuale l'engine usa il backend selezionato (`GPU (Metal)` o `CPU`) per il modello linguistico e `.cpu()` per `visionBackend`, mantenendo una cache dell'engine attivo per riutilizzarlo tra una foto e l'altra.

### Opzione B — Modalità server locale (`lit serve`)
Se **non** hai collegato il package SPM `LiteRTLM` in Xcode, MyFotoCatalog invia automaticamente le richieste al server locale OpenAI-compatibile sulla porta `8001`:

1. Avvia il server LiteRT-LM locale:
   ```bash
   lit serve --port 8001
   ```
2. In **Impostazioni → Provider AI (API)**:
   - **Profilo rapido**: `Gemma Locale (LiteRT)`
   - **Base URL**: `http://localhost:8001/v1` (precompilato)
   - **Modello Vision / Edit**: nome del modello servito (es. `gemma-3n-E4B-it`)
   - **Solo localhost**: **ON**
   - *(Il campo API Key viene nascosto automaticamente per questo profilo.)*
3. Premi **Testa connessione & Carica modelli** per verificare `GET http://localhost:8001/v1/models`.

### Limiti
- Supporta la modalità **Parametrica (`Applica AI`)** e `⌘U` con AI.
- **Non** supporta **Variante Img** (richiede `/v1/images/edits`).

---

## 4. 9router (Proxy / Server personale)

Ideale se gestisci un server **9router** (locale sul Mac, su LAN o su VPS remoto) che unifica più provider dietro una singola API OpenAI-compatibile (**OpenAI / ChatGPT**, **Codex**, **Claude**, **Gemini**, ecc.).

### Configurazione in MyFotoCatalog (`⌘,`)
- **Profilo rapido**: `9router / Server`
- **Base URL**:
  - Se 9router gira sul Mac: `http://localhost:20128/v1` (default del profilo)
  - Se gira su un altro server: es. `https://ai.tuodominio.it/v1` oppure `http://192.168.1.x:20128/v1`
- **API Key**: inserisci il token/chiave generata da 9router (salvata nel Keychain).
- **Solo localhost**:
  - **ON** se usi `localhost` / `127.0.0.1`
  - **OFF** se usi un IP LAN o un dominio remoto *(impostazione già disattivata di default quando scegli il profilo `9router / Server`)*
- **Modello Vision / Edit**: scegli uno dei suggeriti (`gpt-4o`, `gpt-4.1`, `claude-3.5-sonnet`, `gemini-2.5-pro`) oppure premi **Testa connessione & Carica modelli** per popolare il menu **Scegli** con gli ID esatti esposti dal tuo 9router.

> **Consiglio:** Se il tuo 9router usa alias o prefissi specifici (es. `provider/modello`), usa sempre **Testa connessione & Carica modelli** e seleziona l'ID dal menu **Scegli** per evitare errori `404`.

---

## 5. OpenRouter

OpenRouter permette di usare decine di modelli Vision (Claude, GPT, Gemini, ecc.) con un'unica API Key in formato OpenAI-compatibile.

### Configurazione in MyFotoCatalog (`⌘,`)
- **Profilo rapido**: `Personalizzato`
- **Base URL**: `https://openrouter.ai/api/v1`
- **API Key**: la tua chiave OpenRouter (`sk-or-...`), salvata nel Keychain sotto il profilo `Personalizzato`.
- **Solo localhost**: **OFF** *(assicurati che sia disattivato, altrimenti la connessione a `openrouter.ai` verrà bloccata).*
- **Modello Vision / Edit**: usa l'ID esatto con prefisso provider, ad esempio:
  - `anthropic/claude-sonnet-4` (oppure la versione Claude Vision disponibile su OpenRouter)
  - `openai/gpt-4o`
  - `google/gemini-2.5-pro`
- Premi **Testa connessione & Carica modelli** per caricare l'elenco aggiornato di modelli OpenRouter.

### Limiti
- Supporta pienamente **Applica AI** (parametrico) e `⌘U` con AI.
- `Variante Img` richiede un endpoint `/v1/images/edits` nativo (non disponibile in modo uniforme su tutti i modelli OpenRouter).

---

## 6. Claude (Anthropic)

MyFotoCatalog **non** parla direttamente l'API proprietaria Anthropic (`/v1/messages` con header `x-api-key`), ma lo standard OpenAI (`/v1/chat/completions` con header `Authorization: Bearer ...`).

Per utilizzare **Claude** dentro MyFotoCatalog hai **tre** strade:

1. **Tramite OpenRouter (la più rapida)**  
   Segui la sezione [5. OpenRouter](#5-openrouter) e seleziona un modello Vision di Anthropic (es. `anthropic/claude-sonnet-4`).
2. **Tramite 9router (consigliata se hai già il server)**  
   Segui la sezione [4. 9router](#4-9router-proxy--server-personale) e scegli il modello Claude esposto dal tuo server (es. `claude-3.5-sonnet` o l'ID restituito da `/models`).
3. **Tramite proxy OpenAI-compatibile locale/remoto** (es. LiteLLM)  
   Configura il profilo `Personalizzato` puntando al `Base URL` del proxy che traduce `/v1/chat/completions` verso Anthropic.

> Verifica sempre che il modello Claude scelto supporti input immagine (Vision) e risposte JSON.

---

## 7. Codex / OpenAI (ChatGPT)

### Distinzione importante tra abbonamenti e API
- L'abbonamento web **ChatGPT Plus/Pro** o l'uso interattivo di **Codex** **non** fornisce direttamente una API Key valida su `https://api.openai.com/v1`: le chiamate dirette verso l'API ufficiale OpenAI richiedono una chiave creata su **OpenAI Platform** con **crediti API** attivi.
- Se invece vuoi riutilizzare un routing/autenticazione gestita dal tuo gateway **9router** (dove configuri i provider OpenAI/Codex), usa la sezione [4. 9router](#4-9router-proxy--server-personale) invece dell'endpoint ufficiale OpenAI.

### Configurazione diretta OpenAI API (`⌘,`)
- **Profilo rapido**: `OpenAI / ChatGPT`
- **Base URL**: `https://api.openai.com/v1` (precompilato)
- **API Key**: chiave API OpenAI (`sk-...`), salvata nel Keychain.
- **Solo localhost**: **OFF** (disattivato automaticamente dal profilo)
- **Modello Vision / Edit**:
  - Per **Applica AI** (parametrico) e **`⌘U` Auto AI**: `gpt-4o`, `gpt-4.1`, `gpt-5` (modelli Vision con ottimo rispetto di `response_format: json_object`).
  - Per **Variante Img** (`/v1/images/edits`): seleziona `gpt-image-1` prima di premere **Variante Img**.
- Premi **Testa connessione & Carica modelli** per validare la chiave e popolare il menu **Scegli**.

---

## 8. Tabella comparativa rapida

| Provider | Esecuzione | Profilo rapido | Base URL predefinito | API Key | Solo localhost | Vision (`Applica AI`) | Edit (`Variante Img`) | Privacy |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Ollama** | Locale (Mac) | `Ollama (Locale)` | `http://localhost:11434/v1` | No | ON | Sì (`qwen2.5vl`, `gemma3`, `llama3.2-vision`, `llava`) | No | Massima (100% offline) |
| **Google LiteRT (Gemma)** | Locale (Metal / `lit serve`) | `Gemma Locale (LiteRT)` | `http://localhost:8001/v1` *(usato solo se SDK nativo non collegato)* | No | ON | Sì (`gemma-3n-E4B-it`, `.litertlm`/`.task`) | No | Massima (100% offline) |
| **9router** | Locale o remoto (self-hosted) | `9router / Server` | `http://localhost:20128/v1` | Sì (Keychain) | ON se locale, OFF se remoto | Sì (in base al modello instradato) | Dipende dal backend configurato | Dipende dal server/provider finale |
| **OpenRouter** | Remoto (Cloud) | `Personalizzato` | `https://openrouter.ai/api/v1` | Sì (`sk-or-...`) | OFF | Sì (es. `anthropic/claude-sonnet-4`, `openai/gpt-4o`, `google/gemini-2.5-pro`) | No (o limitato) | Immagine inviata al cloud |
| **Claude (Anthropic)** | Remoto via gateway | `9router / Server` o `Personalizzato` (OpenRouter / proxy) | Dipende dal gateway | Sì (gateway) | OFF se remoto | Sì (modelli Claude Vision) | No | Immagine inviata al cloud |
| **OpenAI / Codex** | Remoto (Cloud) | `OpenAI / ChatGPT` (o `9router / Server`) | `https://api.openai.com/v1` | Sì (Keychain) | OFF | Sì (`gpt-4o`, `gpt-4.1`, `gpt-5`) | Sì (`gpt-image-1`) | Immagine inviata a OpenAI |

---

## 9. Risoluzione problemi (Troubleshooting)

### `Connessione bloccata verso '<host>': l'opzione 'Solo localhost' è attiva nelle Impostazioni.`
Stai puntando a un host remoto (es. `api.openai.com`, `openrouter.ai`, IP LAN o VPS 9router) ma **Solo localhost** è ancora attivo. Disattiva il toggle in **Impostazioni → Provider AI (API) → Comportamento e Privacy**.

### `Errore HTTP 401`
API Key mancante, errata, scaduta o appartenente a un altro profilo rapido. Ricorda che ogni profilo memorizza la propria chiave separatamente nel Keychain: verifica di averla inserita mentre è selezionato il profilo corretto.

### `Errore HTTP 404`
- Controlla che il `Base URL` termini con **`/v1`** (es. `http://localhost:11434/v1`, `https://openrouter.ai/api/v1`, `https://api.openai.com/v1`). Non aggiungere `/chat/completions` al Base URL: l'app lo aggiunge automaticamente.
- Verifica l'ID del modello usando **Testa connessione & Carica modelli** e scegliendo dal menu **Scegli**.

### Il modello risponde ma ignora la foto o fallisce
Assicurati di aver scelto un modello con supporto **Vision**. I modelli solo testo rifiutano il payload `image_url` oppure non vedono l'immagine.

### `Impossibile interpretare la risposta AI: ...`
Il modello non ha restituito un JSON valido con la chiave obbligatoria `"explanation"`. Succede soprattutto con modelli locali molto piccoli:
- Prova un modello più capace (es. `qwen2.5vl` o `gemma3` su Ollama, `gemma-3n-E4B-it` su LiteRT).
- Riduci la complessità del prompt o usa uno dei chip rapidi (*Ritratto*, *Pellicola*, *Cielo*).
- Assicurati che il proxy/server non tronchi la risposta o non alteri `response_format`.

### `LiteRT-LM non raggiungibile (...)`
- Se vuoi la modalità nativa in-process, verifica di aver aggiunto il package SPM `https://github.com/google-ai-edge/LiteRT-LM` (`LiteRTLM`) in Xcode e ricompilato.
- Altrimenti avvia il server locale prima di usare l'AI:
  ```bash
  lit serve --port 8001
  ```
- Verifica che in **Impostazioni → Provider AI (API)** sia selezionato un file `.litertlm` o `.task` esistente (per la modalità nativa).

### Errore su **Variante Img** (`/v1/images/edits`)
- Verifica che il prompt testuale non sia vuoto.
- Assicurati che il provider/modello supporti `/v1/images/edits` (es. `OpenAI / ChatGPT` con modello `gpt-image-1`). Ollama e LiteRT non supportano questo endpoint.
- La richiesta ha un timeout minimo di `120` secondi per lasciare tempo alla generazione dell'immagine.

### Timeout o lentezza con modelli locali
- Riduci **Risoluzione max anteprima inviata** da `1024 px` / `1600 px` a **`512 px (veloce)`**.
- Per LiteRT verifica che **Backend LiteRT** sia impostato su **`GPU (Metal)`** e non `CPU`.
- Il timeout predefinito per `/models` e `/chat/completions` è `60` secondi (`timeoutSeconds`).

### `Testa connessione & Carica modelli` non elenca i modelli su LiteRT nativo
Il pulsante **Testa connessione & Carica modelli** interroga sempre `GET {baseURL}/models`. Quando usi LiteRT in modalità **SDK nativo** senza `lit serve` attivo, questo pulsante segnalerà che la porta `8001` non risponde, ma **Applica AI** continuerà a funzionare normalmente tramite il motore Metal in-process.

### Come rimuovere o resettare un'API Key
Apri **Impostazioni (`⌘,`) → Provider AI (API)**, seleziona il profilo interessato e **svuota** il campo **API Key (salvata nel Keychain)**: la voce verrà eliminata automaticamente dal Keychain (`com.myfotocatalog.ai`). In alternativa puoi cercare `com.myfotocatalog.ai` nell'app **Accesso Portachiavi** di macOS.
