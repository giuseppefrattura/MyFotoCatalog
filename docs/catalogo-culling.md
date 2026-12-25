# Catalogo e selezione

Le foto nelle cartelle data vengono indicizzate nel database
`.myfotocatalog/library.sqlite`. Valutazioni, flag, etichette, album e
album intelligenti sono memorizzati lì. Conservare l'intera cartella
`.myfotocatalog` insieme alle foto quando si copia o si esegue il backup
del catalogo; le modifiche fotografiche restano nelle ricette della fase 0.

La barra laterale permette di creare cartelle, album e album intelligenti,
aggiungere o rimuovere foto dagli album e filtrare per stelle, flag e colore.
La ricerca combina termini come `rating:>3 flag:pick camera:X`; sono
supportati anche `label:`, `date:` e `name:`.

La rimozione dal catalogo è reversibile: la foto resta sul disco e compare
in “Rimosse di recente”, da cui si ripristina con il menu contestuale.
“Aggiunte di recente” mostra gli ultimi 30 giorni. Per le foto presenti
prima dell'introduzione dell'indice, la data di acquisizione iniziale
corrisponde alla prima scansione del nuovo catalogo.

La griglia e la filmstrip selezionano le immagini; ⌘-clic aggiunge o rimuove
una foto dalla selezione. “Confronta” mostra le prime due foto selezionate
nell'ordine del catalogo; “Selezione” mostra la selezione intera. Zoom e
trascinamento sono condivisi fra le immagini della vista.

Il menu “Classifica” applica alla foto attiva le stelle con ⌘⌥0–5 e i flag
scelta, scartata o nessun flag rispettivamente con ⌘⌥P, ⌘⌥X e ⌘⌥U.

La scansione avviene in background; la cache dei metadati evita di rileggere
gli EXIF per file invariati. Le miniature usano una cache limitata e al più
quattro decodifiche simultanee. Il test `tests/LibraryScanPerformanceTests.swift`
usa 40.000 voci temporanee hard link allo stesso file: misura scansione e
riapertura, non sostituisce una prova di fluidità grafica con foto diverse.

Da macOS con Xcode installato, eseguire `bash tests/run-phase1.sh` per i
test del catalogo oppure aggiungere `--performance` per la scansione di
40.000 voci. I binari temporanei vengono creati in una nuova cartella in
`/tmp`.
