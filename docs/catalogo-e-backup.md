# Catalogo e backup

Le regolazioni vengono salvate automaticamente nella cartella nascosta
`.myfotocatalog/edits` del catalogo. Ogni file JSON contiene una versione
del formato e una ricetta di modifica. Il salvataggio sostituisce
atomicamente la ricetta e non modifica la foto.

Prima della prima modifica viene conservata una copia byte per byte della
foto in `.myfotocatalog/original-backups`. I nomi dei file sono SHA-256 del
percorso relativo UTF-8 della foto all'interno del catalogo. Per individuare
la copia, calcolare il digest del percorso relativo, ad esempio:

```sh
printf %s '2026-01-01/immagine.jpg' | shasum -a 256
```

Non eliminare questa cartella quando si esegue il backup del catalogo.
L'operazione conserva anche i vecchi file nella cartella `backups`.

Le versioni precedenti dell'app potevano sovrascrivere la foto. Quando si
apre un catalogo esistente, il file attualmente presente viene trattato
come immagine di partenza; non è possibile ricostruire automaticamente
quali regolazioni precedenti siano state applicate. I vecchi backup possono
essere confrontati manualmente con le foto correnti. Per recuperare un file,
copiarlo in un'altra posizione e verificare il contenuto prima di effettuare
qualsiasi sostituzione.

Se un JSON è danneggiato o appartiene a una versione futura, l'app segnala
l'errore e non lo sovrascrive. Conservare una copia del catalogo e
ripristinare la ricetta da un backup affidabile.
