# Guida al Server MCP — MyFotoCatalog

**MyFotoCatalog** integra un **server MCP (Model Context Protocol)** nativo in Swift (basato su `Network.framework`, senza dipendenze esterne) che consente ad assistenti AI compatibili (**Claude Code**, **Claude Desktop**, **Cursor**, **Antigravity**, ecc.) di ispezionare, modificare non distruttivamente, classificare ed esportare le foto del catalogo aperto, aggiornando in tempo reale l'interfaccia e la cronologia **Undo/Redo (`⌘Z`)**.

---

## 1. Attivazione e configurazione

1. Apri **MyFotoCatalog** e carica un catalogo.
2. Apri **Impostazioni (`⌘,`) → Server MCP**.
3. Verifica che **Abilita server MCP locale (127.0.0.1)** sia attivo.
4. Scegli la **Porta** (default: **`3847`**) e premi **Applica porta** se la modifichi.
5. Quando il pallino è verde vedrai:
   ```text
   Attivo su http://127.0.0.1:3847/mcp
   ```

### Endpoint esposti
- **`POST http://127.0.0.1:3847/mcp`**: Streamable HTTP JSON-RPC 2.0 (`initialize`, `ping`, `tools/list`, `tools/call`, `resources/list`, `resources/read`, supporto singolo oggetto e batch).
- **`GET http://127.0.0.1:3847/mcp`**: info server (o keep-alive SSE se `Accept: text/event-stream`).
- **`DELETE http://127.0.0.1:3847/mcp`**: chiusura sessione (`Mcp-Session-Id`).
- **`GET http://127.0.0.1:3847/health`**: stato live del server, catalogo aperto, numero foto e tool disponibili.

### Sicurezza
- **Solo loopback (`127.0.0.1`)**: il server non è mai esposto sulla rete locale o su Internet.
- **Protezione DNS rebinding**: le richieste con header `Host` diverso da `localhost`, `127.0.0.1` o `[::1]` vengono rifiutate con **HTTP `403`**.
- **Bearer Token opzionale (Keychain)**: attivando **Richiedi Bearer Token** in Impostazioni, tutte le richieste su `/mcp` richiedono `Authorization: Bearer <token>` (confronto constant-time). Il token è salvato nel macOS Keychain (`com.myfotocatalog.mcp`) e può essere rigenerato con **Genera**.

---

## 2. Collegare i client MCP

Puoi copiare la configurazione pronta direttamente dal riquadro **Configurazione client MCP → Copia JSON** nelle Impostazioni dell'app.

### Claude Code
Da terminale:
```bash
claude mcp add --transport http myfotocatalog http://127.0.0.1:3847/mcp
```
Con Bearer Token attivo:
```bash
claude mcp add --transport http myfotocatalog http://127.0.0.1:3847/mcp \
  --header "Authorization: Bearer IL_TUO_TOKEN"
```

### Cursor / Antigravity / client MCP HTTP standard
Aggiungi nel file di configurazione MCP del client:
```json
{
  "mcpServers": {
    "myfotocatalog": {
      "type": "http",
      "url": "http://127.0.0.1:3847/mcp"
    }
  }
}
```
Se **Richiedi Bearer Token** è attivo:
```json
{
  "mcpServers": {
    "myfotocatalog": {
      "type": "http",
      "url": "http://127.0.0.1:3847/mcp",
      "headers": {
        "Authorization": "Bearer IL_TUO_TOKEN"
      }
    }
  }
}
```

### Claude Desktop (via bridge `mcp-remote`)
Se il tuo client supporta solo server `stdio`, puoi collegarlo con `mcp-remote`:
```json
{
  "mcpServers": {
    "myfotocatalog": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "http://127.0.0.1:3847/mcp"]
    }
  }
}
```

---

## 3. Risorse MCP esposte

| URI | Contenuto |
| --- | --- |
| `myfotocatalog://catalog/summary` | Percorso catalogo, conteggio foto, album, preset e `selectedPhotoID`. |
| `myfotocatalog://catalog/photos` | Elenco sintetico di tutte le foto indicizzate nel catalogo aperto. |

---

## 4. Elenco completo dei 25 tool MCP

> Per quasi tutti i tool `photo_id` è **opzionale**: se omesso, viene usata la foto attualmente selezionata in MyFotoCatalog.

| # | Tool | Descrizione | Parametri principali |
| --- | --- | --- | --- |
| 1 | `list_photos` | Elenca le foto con filtri e paginazione | `search`, `rating_min`, `flag`, `label`, `album_id`, `date_shot`, `limit`, `offset` |
| 2 | `get_photo_info` | Metadati, EXIF, `AdjustmentSettings` v2 e risorse disponibili | `photo_id` |
| 3 | `select_photo` | Seleziona una foto nella UI dell'app | `photo_id` o `filename` |
| 4 | `get_photo_preview` | Renderizza anteprima JPEG base64 (`image/jpeg`) + clipping | `photo_id`, `original`, `max_size` (`256...2048`) |
| 5 | `get_photo_scopes` | Statistiche luminanza, saturazione, incarnato, RGB, scena e orizzonte | `photo_id`, `original` |
| 6 | `set_basic_adjustments` | Tono base, vividezza, dehaze, nitidezza, denoise classico e AI | `exposure`, `contrast`, `saturationGlobal`, `highlights`, `shadows`, `whites`, `blacks`, `vibrance`, `dehaze`, `sharpness`, `noiseReduction`, `denoiseAIStrength`, `denoiseAIMix` |
| 7 | `set_white_balance` | Temperatura Kelvin, tinta e flag `isAsShot` | `temperature` (`2000...50000`), `tint` (`-150...150`), `isAsShot` |
| 8 | `set_hsl_mixer` | Tutti i 24 controlli HSL (8 bande × H/S/L) | Chiavi piatte (`satRed`, `hueBlue`, `lumGreen`, …) o oggetto `channels` |
| 9 | `set_tone_curve` | Curve tonali RGB, Red, Green, Blue o reset | `rgb`, `red`, `green`, `blue` (`[{x, y}]`), `reset` |
| 10 | `set_point_color` | Correzione selettiva Point Color | `enabled`, `targetHue`, `targetSat`, `range`, `hueShift`, `satShift`, `lumShift` |
| 11 | `set_color_grading` | Ruote colore ombre/mezzitoni/alte luci e bilanciamento | `shadows`, `midtones`, `highlights` (`{hue, saturation, luminance}`), `balance` |
| 12 | `set_calibration` | Calibrazione primari fotocamera e tinta ombre | `shadowTint`, `redHue`, `redSat`, `greenHue`, `greenSat`, `blueHue`, `blueSat` |
| 13 | `set_lens_and_geometry` | Lente, distorsione, vignettatura, rotazione, raddrizzamento e crop | `lensCorrectionEnabled`, `distortionAmount`, `vignetteAmount`, `quarterTurns`, `rotateSteps`, `straightenAngle`, `autoStraightenHorizon`, `autoCropEnabled`, `cropX/Y/Width/Height`, `cropAspectRatio`, `applyAspectRatioCrop` |
| 14 | `set_film_lut_and_profile` | Simulazioni pellicola, LUT `.cube`, grana, halation e profilo `.dcp` | `filmLook`, `lutName`, `lutIntensity`, `grainAmount`, `halationAmount`, `dcpProfileName` |
| 15 | `set_smart_macros` | Macro-slider intelligenti con opzione *bake* negli slider base | `balance`, `atmosphere`, `color`, `presence`, `bakeIntoSliders` |
| 16 | `manage_masks` | CRUD completo maschere AI/geometriche e regolazioni locali | `action` (`list`, `add_layer`, `update_layer`, `remove_layer`, `add_component`, `remove_component`, `clear_all`), `kind`, `operation`, coordinate e `adjustments` |
| 17 | `manage_retouch` | Ritocco non distruttivo (Heal, Clone, Content-Aware) | `action` (`list`, `add`, `update`, `remove`, `clear_all`), `kind`, `x`, `y`, `sourceX`, `sourceY`, `radius`, `feather`, `opacity` |
| 18 | `apply_auto_tone` | Auto Tone (Naturale / Dinamico / Editoriale) o anteprima di tutte e 3 | `style`, `preview_all` |
| 19 | `apply_reference_match` | Abbina look colore/esposizione a un'altra foto del catalogo | `reference_photo_id`, `intensity` |
| 20 | `apply_alter_ego_style` | Elenca o applica uno stile locale Alter-Ego | `action` (`list`, `apply`), `style_id` o `style_name` |
| 21 | `manage_presets` | Elenca, salva dalla foto, applica (anche batch) o elimina preset | `action`, `preset_id`/`preset_name`, `groups`, `photo_id`/`photo_ids` |
| 22 | `set_full_adjustments` | Applica o fa deep-merge di un oggetto `AdjustmentSettings` v2 | `adjustments`, `merge` (default `true`) |
| 23 | `reset_adjustments` | Azzera tutto o singole sezioni | `sections` (`all`, `tone`, `white_balance`, `hsl`, `tone_curve`, `point_color`, `color_grading`, `calibration`, `lens`, `geometry`, `crop`, `look`, `masks`, `retouch`, `denoise`, `smart_macros`) |
| 24 | `update_classification` | Rating, flag e color label su una o più foto | `photo_id`/`photo_ids`, `rating` (`0...5`), `flag`, `label` |
| 25 | `export_photo` | Esporta in sottocartella del catalogo senza sovrascrivere file | `format` (`JPEG`, `HEIF`, `PNG`, `TIFF`), `quality`, `bitDepth16`, `colorSpace`, `maxLongEdge`, `borderPercent`, `borderWhite`, `preserveMetadata`, `filenamePattern`, `subfolder` |

---

## 5. Verifica rapida da terminale

Controlla che il server risponda mentre MyFotoCatalog è aperto:
```bash
curl http://127.0.0.1:3847/health
```
Elenca i tool registrati:
```bash
curl -s http://127.0.0.1:3847/mcp \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}' | python3 -m json.tool | head -n 40
```
