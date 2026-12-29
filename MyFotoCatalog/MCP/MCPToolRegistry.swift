//
//  MCPToolRegistry.swift
//  MyFotoCatalog
//

import Foundation

nonisolated enum MCPToolRegistry {
    private static func schema(
        properties: [String: JSONValue],
        required: [String] = []
    ) -> JSONValue {
        var obj: [String: JSONValue] = [
            "type": .string("object"),
            "properties": .object(properties)
        ]
        if !required.isEmpty {
            obj["required"] = .array(required.map { .string($0) })
        }
        return .object(obj)
    }

    private static func stringProp(_ description: String, enumValues: [String]? = nil) -> JSONValue {
        var obj: [String: JSONValue] = [
            "type": .string("string"),
            "description": .string(description)
        ]
        if let enumValues {
            obj["enum"] = .array(enumValues.map { .string($0) })
        }
        return .object(obj)
    }

    private static func numberProp(_ description: String, min: Double? = nil, max: Double? = nil) -> JSONValue {
        var obj: [String: JSONValue] = [
            "type": .string("number"),
            "description": .string(description)
        ]
        if let min { obj["minimum"] = .double(min) }
        if let max { obj["maximum"] = .double(max) }
        return .object(obj)
    }

    private static func intProp(_ description: String, min: Int? = nil, max: Int? = nil) -> JSONValue {
        var obj: [String: JSONValue] = [
            "type": .string("integer"),
            "description": .string(description)
        ]
        if let min { obj["minimum"] = .int(min) }
        if let max { obj["maximum"] = .int(max) }
        return .object(obj)
    }

    private static func boolProp(_ description: String) -> JSONValue {
        .object([
            "type": .string("boolean"),
            "description": .string(description)
        ])
    }

    private static let photoIDProp = stringProp("UUID della foto. Se omesso, usa la foto attualmente selezionata in MyFotoCatalog.")

    private static let curvePointsProp: JSONValue = .object([
        "type": .string("array"),
        "description": .string("Punti di controllo ordinati [{x, y}] con coordinate in 0...1 (minimo 2 punti)."),
        "items": schema(
            properties: [
                "x": numberProp("Coordinata ingresso", min: 0, max: 1),
                "y": numberProp("Coordinata uscita", min: 0, max: 1)
            ],
            required: ["x", "y"]
        )
    ])

    private static let colorWheelProp: JSONValue = schema(
        properties: [
            "hue": numberProp("Tonalità (0...1)", min: 0, max: 1),
            "saturation": numberProp("Saturazione (0...1)", min: 0, max: 1),
            "luminance": numberProp("Luminanza (-0.5...0.5)", min: -0.5, max: 0.5)
        ]
    )

    private static let hslBandProp: JSONValue = schema(
        properties: [
            "hue": numberProp("Tonalità (-1...1)", min: -1, max: 1),
            "saturation": numberProp("Saturazione (-1...1)", min: -1, max: 1),
            "luminance": numberProp("Luminanza (-1...1)", min: -1, max: 1)
        ]
    )

    private static let localAdjustmentsProp: JSONValue = schema(
        properties: [
            "exposure": numberProp("Esposizione locale (-2...2 EV)", min: -2, max: 2),
            "contrast": numberProp("Contrasto locale (0.5...1.5)", min: 0.5, max: 1.5),
            "shadows": numberProp("Ombre locali (-1...1)", min: -1, max: 1),
            "highlights": numberProp("Alte luci locali (-1...1)", min: -1, max: 1),
            "saturation": numberProp("Saturazione locale (0...2)", min: 0, max: 2),
            "sharpness": numberProp("Nitidezza locale (0...100)", min: 0, max: 100),
            "dehaze": numberProp("Dehaze locale (-1...1)", min: -1, max: 1)
        ]
    )

    static let allTools: [MCPToolDefinition] = [
        // 1. list_photos
        MCPToolDefinition(
            name: "list_photos",
            description: "Elenca le foto del catalogo aperto con filtri opzionali per nome, rating, flag, etichetta colore, album o data di scatto.",
            inputSchema: schema(properties: [
                "search": stringProp("Filtro testuale su nome file o fotocamera."),
                "rating_min": intProp("Rating minimo (0...5).", min: 0, max: 5),
                "flag": stringProp("Filtro flag.", enumValues: ["none", "pick", "reject"]),
                "label": stringProp("Filtro etichetta colore.", enumValues: ["none", "red", "yellow", "green", "blue", "purple"]),
                "album_id": stringProp("UUID di un album per filtrare solo le sue foto."),
                "date_shot": stringProp("Filtro data YYYY-MM-DD."),
                "limit": intProp("Numero massimo di risultati (default 50, max 500).", min: 1, max: 500),
                "offset": intProp("Offset paginazione (default 0).", min: 0)
            ])
        ),

        // 2. get_photo_info
        MCPToolDefinition(
            name: "get_photo_info",
            description: "Restituisce metadati, EXIF, stato AdjustmentSettings completo v2, stato hasEdits e la lista di film look, LUT .cube, profili .dcp, preset e stili Alter-Ego disponibili.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp
            ])
        ),

        // 3. select_photo
        MCPToolDefinition(
            name: "select_photo",
            description: "Seleziona una foto nella finestra principale di MyFotoCatalog tramite UUID o nome file.",
            inputSchema: schema(properties: [
                "photo_id": stringProp("UUID della foto da selezionare."),
                "filename": stringProp("Nome file esatto della foto (usato se photo_id è omesso).")
            ])
        ),

        // 4. get_photo_preview
        MCPToolDefinition(
            name: "get_photo_preview",
            description: "Renderizza l'anteprima della foto (modificata o originale) tramite RenderPipeline e la restituisce come immagine JPEG base64 più statistiche di clipping.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "original": boolProp("Se true renderizza l'originale senza modifiche (default false)."),
                "max_size": intProp("Lato lungo massimo in pixel (default 1024, range 256...2048).", min: 256, max: 2048)
            ])
        ),

        // 5. get_photo_scopes
        MCPToolDefinition(
            name: "get_photo_scopes",
            description: "Calcola scopes e statistiche tecniche (percentili luminanza, gamma dinamica, saturazione media, frazione incarnato, clipping ombre/alte luci, contesto scena e angolo orizzonte).",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "original": boolProp("Se true analizza l'originale senza modifiche (default false).")
            ])
        ),

        // 6. set_basic_adjustments
        MCPToolDefinition(
            name: "set_basic_adjustments",
            description: "Aggiorna parzialmente i controlli base di tono, colore, nitidezza, dehaze e riduzione rumore (incluso denoise AI).",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "exposure": numberProp("Esposizione in EV (-2.0...2.0).", min: -2.0, max: 2.0),
                "contrast": numberProp("Contrasto (0.5...1.5, neutro 1.0).", min: 0.5, max: 1.5),
                "saturationGlobal": numberProp("Saturazione globale (0.0...2.0, neutro 1.0).", min: 0.0, max: 2.0),
                "highlights": numberProp("Alte luci (-1.0...1.0).", min: -1.0, max: 1.0),
                "shadows": numberProp("Ombre (-1.0...1.0).", min: -1.0, max: 1.0),
                "whites": numberProp("Bianchi (-1.0...1.0).", min: -1.0, max: 1.0),
                "blacks": numberProp("Neri (-1.0...1.0).", min: -1.0, max: 1.0),
                "vibrance": numberProp("Vividezza (-1.0...1.0).", min: -1.0, max: 1.0),
                "dehaze": numberProp("Dehaze / Rimozione foschia (-1.0...1.0).", min: -1.0, max: 1.0),
                "sharpness": numberProp("Nitidezza (0...100).", min: 0.0, max: 100.0),
                "noiseReduction": numberProp("Riduzione rumore classica (0.0...1.0).", min: 0.0, max: 1.0),
                "denoiseAIStrength": numberProp("Intensità Denoise AI (0.0...1.0).", min: 0.0, max: 1.0),
                "denoiseAIMix": numberProp("Mix Denoise AI (0.0...1.0).", min: 0.0, max: 1.0)
            ])
        ),

        // 7. set_white_balance
        MCPToolDefinition(
            name: "set_white_balance",
            description: "Imposta bilanciamento del bianco (Temperatura in Kelvin, Tinta e modalità As Shot). Se temperature o tint sono forniti senza isAsShot=true, disattiva As Shot automaticamente.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "temperature": numberProp("Temperatura colore in Kelvin (2000...50000).", min: 2000, max: 50000),
                "tint": numberProp("Tinta verde/magenta (-150...150).", min: -150, max: 150),
                "isAsShot": boolProp("Se true ripristina il bilanciamento come scattato.")
            ])
        ),

        // 8. set_hsl_mixer
        MCPToolDefinition(
            name: "set_hsl_mixer",
            description: "Imposta i 24 controlli HSL (8 bande: red, orange, yellow, green, aqua, blue, purple, magenta × hue, saturation, luminance in -1...1). Supporta sia chiavi piatte (es. satRed, hueBlue, lumGreen) sia oggetto annidato channels.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "satRed": numberProp("Saturazione rosso (-1...1).", min: -1, max: 1),
                "satOrange": numberProp("Saturazione arancione (-1...1).", min: -1, max: 1),
                "satYellow": numberProp("Saturazione giallo (-1...1).", min: -1, max: 1),
                "satGreen": numberProp("Saturazione verde (-1...1).", min: -1, max: 1),
                "satAqua": numberProp("Saturazione ciano/aqua (-1...1).", min: -1, max: 1),
                "satBlue": numberProp("Saturazione blu (-1...1).", min: -1, max: 1),
                "satPurple": numberProp("Saturazione viola (-1...1).", min: -1, max: 1),
                "satMagenta": numberProp("Saturazione magenta (-1...1).", min: -1, max: 1),
                "hueRed": numberProp("Tonalità rosso (-1...1).", min: -1, max: 1),
                "hueOrange": numberProp("Tonalità arancione (-1...1).", min: -1, max: 1),
                "hueYellow": numberProp("Tonalità giallo (-1...1).", min: -1, max: 1),
                "hueGreen": numberProp("Tonalità verde (-1...1).", min: -1, max: 1),
                "hueAqua": numberProp("Tonalità ciano/aqua (-1...1).", min: -1, max: 1),
                "hueBlue": numberProp("Tonalità blu (-1...1).", min: -1, max: 1),
                "huePurple": numberProp("Tonalità viola (-1...1).", min: -1, max: 1),
                "hueMagenta": numberProp("Tonalità magenta (-1...1).", min: -1, max: 1),
                "lumRed": numberProp("Luminanza rosso (-1...1).", min: -1, max: 1),
                "lumOrange": numberProp("Luminanza arancione (-1...1).", min: -1, max: 1),
                "lumYellow": numberProp("Luminanza giallo (-1...1).", min: -1, max: 1),
                "lumGreen": numberProp("Luminanza verde (-1...1).", min: -1, max: 1),
                "lumAqua": numberProp("Luminanza ciano/aqua (-1...1).", min: -1, max: 1),
                "lumBlue": numberProp("Luminanza blu (-1...1).", min: -1, max: 1),
                "lumPurple": numberProp("Luminanza viola (-1...1).", min: -1, max: 1),
                "lumMagenta": numberProp("Luminanza magenta (-1...1).", min: -1, max: 1),
                "channels": schema(properties: [
                    "red": hslBandProp,
                    "orange": hslBandProp,
                    "yellow": hslBandProp,
                    "green": hslBandProp,
                    "aqua": hslBandProp,
                    "blue": hslBandProp,
                    "purple": hslBandProp,
                    "magenta": hslBandProp
                ])
            ])
        ),

        // 9. set_tone_curve
        MCPToolDefinition(
            name: "set_tone_curve",
            description: "Imposta i punti di controllo delle curve tonali (RGB, Red, Green, Blue) oppure ripristina le curve lineari.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "rgb": curvePointsProp,
                "red": curvePointsProp,
                "green": curvePointsProp,
                "blue": curvePointsProp,
                "reset": boolProp("Se true riporta tutte le curve alla diagonale identità.")
            ])
        ),

        // 10. set_point_color
        MCPToolDefinition(
            name: "set_point_color",
            description: "Configura la correzione selettiva Point Color (colore target, intervallo e shift H/S/L).",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "enabled": boolProp("Attiva o disattiva Point Color."),
                "targetHue": numberProp("Tonalità target (0...1).", min: 0, max: 1),
                "targetSat": numberProp("Saturazione target (0...1).", min: 0, max: 1),
                "range": numberProp("Ampiezza selezione (0.05...0.5).", min: 0.05, max: 0.5),
                "hueShift": numberProp("Shift tonalità (-0.25...0.25).", min: -0.25, max: 0.25),
                "satShift": numberProp("Shift saturazione (-1...1).", min: -1, max: 1),
                "lumShift": numberProp("Shift luminanza (-1...1).", min: -1, max: 1)
            ])
        ),

        // 11. set_color_grading
        MCPToolDefinition(
            name: "set_color_grading",
            description: "Imposta le ruote colore di Color Grading (shadows, midtones, highlights) e il bilanciamento.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "shadows": colorWheelProp,
                "midtones": colorWheelProp,
                "highlights": colorWheelProp,
                "balance": numberProp("Bilanciamento ombre/alte luci (-1...1).", min: -1, max: 1)
            ])
        ),

        // 12. set_calibration
        MCPToolDefinition(
            name: "set_calibration",
            description: "Imposta i controlli di Calibrazione fotocamera (shadowTint e hue/sat per primari rosso, verde e blu).",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "shadowTint": numberProp("Tinta ombre (-1...1).", min: -1, max: 1),
                "redHue": numberProp("Tonalità primario rosso (-1...1).", min: -1, max: 1),
                "redSat": numberProp("Saturazione primario rosso (-1...1).", min: -1, max: 1),
                "greenHue": numberProp("Tonalità primario verde (-1...1).", min: -1, max: 1),
                "greenSat": numberProp("Saturazione primario verde (-1...1).", min: -1, max: 1),
                "blueHue": numberProp("Tonalità primario blu (-1...1).", min: -1, max: 1),
                "blueSat": numberProp("Saturazione primario blu (-1...1).", min: -1, max: 1)
            ])
        ),

        // 13. set_lens_and_geometry
        MCPToolDefinition(
            name: "set_lens_and_geometry",
            description: "Applica correzioni lente (distorsione, vignettatura), rotazione, raddrizzamento orizzonte (manuale o automatico) e ritaglio (crop normalizzato e aspect ratio).",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "lensCorrectionEnabled": boolProp("Abilita correzione lente Lensfun."),
                "distortionAmount": numberProp("Moltiplicatore distorsione (0...1.5).", min: 0, max: 1.5),
                "vignetteAmount": numberProp("Vignettatura (-1...1).", min: -1, max: 1),
                "quarterTurns": intProp("Rotazione assoluta in scatti da 90° (normalizzata mod 4)."),
                "rotateSteps": intProp("Delta di rotazione in scatti da 90° (es. 1 o -1)."),
                "straightenAngle": numberProp("Angolo di raddrizzamento in gradi (-45...45).", min: -45, max: 45),
                "autoStraightenHorizon": boolProp("Rileva automaticamente l'orizzonte con Vision e imposta straightenAngle."),
                "autoCropEnabled": boolProp("Abilita auto-crop dopo raddrizzamento."),
                "cropX": numberProp("Origine X del crop normalizzato (0...1).", min: 0, max: 1),
                "cropY": numberProp("Origine Y del crop normalizzato (0...1).", min: 0, max: 1),
                "cropWidth": numberProp("Larghezza del crop normalizzato (0.05...1).", min: 0.05, max: 1),
                "cropHeight": numberProp("Altezza del crop normalizzato (0.05...1).", min: 0.05, max: 1),
                "cropAspectRatio": stringProp("Proporzione crop.", enumValues: ["Free", "Original", "1:1", "4:5", "16:9"]),
                "applyAspectRatioCrop": boolProp("Se true ricalcola il crop centrato usando le dimensioni reali della foto.")
            ])
        ),

        // 14. set_film_lut_and_profile
        MCPToolDefinition(
            name: "set_film_lut_and_profile",
            description: "Applica simulazioni pellicola integrate, LUT .cube, grana, halation e profilo fotocamera DCP.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "filmLook": stringProp("Nome BuiltInFilmLook (es. 'Portra 400', 'Velvia 50', 'Ricoh Positive Film', 'Ricoh Hi-Contrast B&W', 'Tri-X 400', 'Cinematic Teal/Orange') oppure ''/'Nessuno' per rimuovere."),
                "lutName": stringProp("Nome LUT .cube presente nel catalogo (senza estensione) oppure '' per rimuovere."),
                "lutIntensity": numberProp("Intensità LUT / Film Look (0...1).", min: 0, max: 1),
                "grainAmount": numberProp("Grana pellicola (0...1).", min: 0, max: 1),
                "halationAmount": numberProp("Halation luci rosse (0...1).", min: 0, max: 1),
                "dcpProfileName": stringProp("Nome profilo .dcp presente nel catalogo (senza estensione) oppure '' per rimuovere.")
            ])
        ),

        // 15. set_smart_macros
        MCPToolDefinition(
            name: "set_smart_macros",
            description: "Imposta i macro-slider intelligenti (balance, atmosphere, color, presence in -1...1) con opzione di consolidamento negli slider base.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "balance": numberProp("Bilanciamento esposizione/ombre/alte luci (-1...1).", min: -1, max: 1),
                "atmosphere": numberProp("Atmosfera dehaze/contrasto (-1...1).", min: -1, max: 1),
                "color": numberProp("Colore vibrance/saturazione (-1...1).", min: -1, max: 1),
                "presence": numberProp("Presenza nitidezza/bianchi/neri (-1...1).", min: -1, max: 1),
                "bakeIntoSliders": boolProp("Se true applica le macro agli slider base e azzera smartMacros.")
            ])
        ),

        // 16. manage_masks
        MCPToolDefinition(
            name: "manage_masks",
            description: "Gestisce i livelli di maschera AI/geometriche e le relative regolazioni locali (subject, background, person, sky, faceParts, samClick, linearGradient, radialGradient, luminanceRange, colorRange, depthRange, brush).",
            inputSchema: schema(
                properties: [
                    "photo_id": photoIDProp,
                    "action": stringProp("Operazione da eseguire.", enumValues: ["list", "add_layer", "update_layer", "remove_layer", "add_component", "remove_component", "clear_all"]),
                    "layer_id": stringProp("UUID del livello di maschera (richiesto per update_layer, remove_layer, add_component, remove_component)."),
                    "component_id": stringProp("UUID del componente (richiesto per remove_component)."),
                    "name": stringProp("Nome del livello."),
                    "enabled": boolProp("Stato attivo/disattivo del livello."),
                    "inverted": boolProp("Inversione del livello o del componente."),
                    "opacity": numberProp("Opacità livello (0...1).", min: 0, max: 1),
                    "adjustments": localAdjustmentsProp,
                    "kind": stringProp("Tipo componente maschera (accetta anche etichette italiane).", enumValues: [
                        "subject", "background", "person", "sky", "faceParts", "samClick",
                        "linearGradient", "radialGradient", "luminanceRange", "colorRange", "depthRange", "brush",
                        "Soggetto", "Sfondo", "Persona", "Cielo", "Volto", "Click-to-Select",
                        "Gradiente Lineare", "Gradiente Radiale", "Range Luminanza", "Range Colore", "Range Profondità", "Pennello"
                    ]),
                    "operation": stringProp("Operazione booleana componente.", enumValues: ["add", "subtract", "intersect", "Aggiungi", "Sottrai", "Interseca"]),
                    "startX": numberProp("Coordinata X iniziale / centro (0...1).", min: 0, max: 1),
                    "startY": numberProp("Coordinata Y iniziale / centro (0...1).", min: 0, max: 1),
                    "endX": numberProp("Coordinata X finale (0...1).", min: 0, max: 1),
                    "endY": numberProp("Coordinata Y finale (0...1).", min: 0, max: 1),
                    "radius": numberProp("Raggio (0.01...1).", min: 0.01, max: 1),
                    "rangeMin": numberProp("Estremo inferiore range (0...1).", min: 0, max: 1),
                    "rangeMax": numberProp("Estremo superiore range (0...1).", min: 0, max: 1),
                    "feather": numberProp("Sfumatura bordo (0...1).", min: 0, max: 1)
                ],
                required: ["action"]
            )
        ),

        // 17. manage_retouch
        MCPToolDefinition(
            name: "manage_retouch",
            description: "Gestisce le operazioni di ritocco non distruttivo (Heal, Clone, Content-Aware).",
            inputSchema: schema(
                properties: [
                    "photo_id": photoIDProp,
                    "action": stringProp("Operazione da eseguire.", enumValues: ["list", "add", "update", "remove", "clear_all"]),
                    "operation_id": stringProp("UUID operazione (richiesto per update e remove)."),
                    "kind": stringProp("Tipo di ritocco.", enumValues: ["heal", "clone", "contentAware", "Heal", "Clone", "Content-Aware"]),
                    "x": numberProp("Coordinata X bersaglio normalizzata (0...1).", min: 0, max: 1),
                    "y": numberProp("Coordinata Y bersaglio normalizzata (0...1, alto→basso).", min: 0, max: 1),
                    "sourceX": numberProp("Coordinata X sorgente per heal/clone (0...1).", min: 0, max: 1),
                    "sourceY": numberProp("Coordinata Y sorgente per heal/clone (0...1).", min: 0, max: 1),
                    "radius": numberProp("Raggio pennello (0.002...0.5).", min: 0.002, max: 0.5),
                    "feather": numberProp("Sfumatura (0...1).", min: 0, max: 1),
                    "opacity": numberProp("Opacità (0...1).", min: 0, max: 1)
                ],
                required: ["action"]
            )
        ),

        // 18. apply_auto_tone
        MCPToolDefinition(
            name: "apply_auto_tone",
            description: "Esegue Auto Tone (stile Lightroom / Apple Photos) generando 3 proposte (Naturale, Dinamico, Editoriale). Può applicarne una o restituirle tutte in anteprima senza salvare.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "style": stringProp("Stile da applicare.", enumValues: ["natural", "dynamic", "editorial", "Naturale", "Dinamico", "Editoriale"]),
                "preview_all": boolProp("Se true restituisce le 3 proposte complete senza modificare la foto.")
            ])
        ),

        // 19. apply_reference_match
        MCPToolDefinition(
            name: "apply_reference_match",
            description: "Abbina esposizione, contrasto, bilanciamento del bianco e vividezza della foto a una foto di riferimento del catalogo.",
            inputSchema: schema(
                properties: [
                    "photo_id": photoIDProp,
                    "reference_photo_id": stringProp("UUID della foto di riferimento nel catalogo."),
                    "intensity": numberProp("Intensità abbinamento (0...1, default 0.8).", min: 0, max: 1)
                ],
                required: ["reference_photo_id"]
            )
        ),

        // 20. apply_alter_ego_style
        MCPToolDefinition(
            name: "apply_alter_ego_style",
            description: "Elenca o applica uno stile personale locale Alter-Ego salvato nel catalogo.",
            inputSchema: schema(
                properties: [
                    "photo_id": photoIDProp,
                    "action": stringProp("Operazione da eseguire.", enumValues: ["list", "apply"]),
                    "style_id": stringProp("UUID dello stile Alter-Ego."),
                    "style_name": stringProp("Nome dello stile Alter-Ego (se style_id è omesso).")
                ],
                required: ["action"]
            )
        ),

        // 21. manage_presets
        MCPToolDefinition(
            name: "manage_presets",
            description: "Gestisce le ricette (preset): list, save_from_photo, apply (su una o più foto con selezione gruppi), delete.",
            inputSchema: schema(
                properties: [
                    "action": stringProp("Operazione da eseguire.", enumValues: ["list", "save_from_photo", "apply", "delete"]),
                    "photo_id": photoIDProp,
                    "photo_ids": .object([
                        "type": .string("array"),
                        "description": .string("Elenco di UUID foto per applicazione batch."),
                        "items": .object(["type": .string("string")])
                    ]),
                    "preset_id": stringProp("UUID del preset."),
                    "preset_name": stringProp("Nome del preset (per save_from_photo, apply o delete)."),
                    "groups": .object([
                        "type": .string("array"),
                        "description": .string("Gruppi da applicare (default: tone, color, detail)."),
                        "items": .object([
                            "type": .string("string"),
                            "enum": .array([.string("tone"), .string("color"), .string("detail"), .string("crop")])
                        ])
                    ])
                ],
                required: ["action"]
            )
        ),

        // 22. set_full_adjustments
        MCPToolDefinition(
            name: "set_full_adjustments",
            description: "Applica un oggetto AdjustmentSettings v2 completo oppure un deep-merge parziale sulle impostazioni correnti della foto.",
            inputSchema: schema(
                properties: [
                    "photo_id": photoIDProp,
                    "adjustments": .object([
                        "type": .string("object"),
                        "description": .string("Oggetto JSON conforme ad AdjustmentSettings v2.")
                    ]),
                    "merge": boolProp("Se true (default) effettua un deep-merge sull'AdjustmentSettings esistente; se false lo sostituisce interamente.")
                ],
                required: ["adjustments"]
            )
        ),

        // 23. reset_adjustments
        MCPToolDefinition(
            name: "reset_adjustments",
            description: "Ripristina tutte le modifiche oppure singole sezioni della foto.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "sections": .object([
                    "type": .string("array"),
                    "description": .string("Sezioni da azzerare (default ['all'])."),
                    "items": .object([
                        "type": .string("string"),
                        "enum": .array([
                            "all", "tone", "white_balance", "hsl", "tone_curve",
                            "point_color", "color_grading", "calibration", "lens",
                            "geometry", "crop", "look", "masks", "retouch",
                            "denoise", "smart_macros"
                        ].map { .string($0) })
                    ])
                ])
            ])
        ),

        // 24. update_classification
        MCPToolDefinition(
            name: "update_classification",
            description: "Aggiorna classificazione (rating 0...5, flag none/pick/reject, etichetta colore) su una o più foto.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "photo_ids": .object([
                    "type": .string("array"),
                    "description": .string("Elenco di UUID foto per classificazione batch."),
                    "items": .object(["type": .string("string")])
                ]),
                "rating": intProp("Stelle (0...5).", min: 0, max: 5),
                "flag": stringProp("Flag selezione.", enumValues: ["none", "pick", "reject"]),
                "label": stringProp("Etichetta colore.", enumValues: ["none", "red", "yellow", "green", "blue", "purple"])
            ])
        ),

        // 25. export_photo
        MCPToolDefinition(
            name: "export_photo",
            description: "Esporta la foto renderizzata dentro una sottocartella del catalogo (default 'Exports') senza sovrascrivere file esistenti.",
            inputSchema: schema(properties: [
                "photo_id": photoIDProp,
                "format": stringProp("Formato immagine.", enumValues: ["JPEG", "HEIF", "PNG", "TIFF"]),
                "quality": numberProp("Qualità compressione JPEG/HEIF (0.1...1.0).", min: 0.1, max: 1.0),
                "bitDepth16": boolProp("Esportazione 16 bit per PNG/TIFF."),
                "colorSpace": stringProp("Spazio colore.", enumValues: ["sRGB", "Display P3", "Adobe RGB (1998)"]),
                "maxLongEdge": intProp("Lato lungo massimo in pixel (opzionale).", min: 64),
                "borderPercent": numberProp("Bordo decorativo in percentuale (0...20).", min: 0, max: 20),
                "borderWhite": boolProp("Se true bordo bianco, altrimenti nero."),
                "preserveMetadata": boolProp("Preserva metadati EXIF/TIFF/GPS/IPTC (default true)."),
                "filenamePattern": stringProp("Pattern nome file con {nome}, {data}, {indice} (default '{nome}_modificata')."),
                "subfolder": stringProp("Sottocartella relativa dentro la root del catalogo (default 'Exports').")
            ])
        )
    ]
}
