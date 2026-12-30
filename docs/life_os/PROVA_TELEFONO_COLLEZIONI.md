# Prova sul telefono: collezioni, MetaEntità, cattura e ricerca

App: **Solducci Test** (APK della CI da `test`), Motorola razr 50 ultra.
Durata indicativa: 20 minuti. Segna solo ciò che non va, con uno screenshot.

## Prima di iniziare
- [ ] La migrazione `20261228_entity_relations_member_of.sql` è applicata. Senza, saltare i passi segnati **(M)**: catalogare fallisce.
- [ ] Il database è lo stesso dell'app normale. Usare solo un progetto nuovo, **Prova collezioni**, e alla fine cancellarlo.
- [ ] Durante la prova **non modificare queste entità dall'app normale** (1.08): trasformerebbe le collezioni in semi e perderebbe tipo, stato e risposta di domande e decisioni.

## 1. Quello che c'era prima (3 min)
- [ ] Il Centro LifeOS si apre, con i semi recenti e i preferiti di sempre.
- [ ] Un progetto esistente mostra gli stessi pensieri e collegamenti.
- [ ] Un pensiero semplice si cattura come prima.
- [ ] Nel flusso di cattura, trascinare un pensiero sotto un altro lo sposta.
- [ ] Modificando un pensiero, `@` propone le entità; anche `@~` e `@!`.

## 2. Cattura con i simboli (5 min)
Creare il progetto **Prova collezioni**, poi catturare:

    @"Prova collezioni" !idea ~esplorazione #Alta ^ven
    Ricerca veloce
    ? Serve un indice?
    = Si parte dal titolo
    [ ] Scrivere il parser
      [ ] Coprire i casi limite
    "https://example.com

- [ ] La barra dei simboli sta sopra la tastiera e non copre il testo (**telefono aperto e chiuso**).
- [ ] L'anteprima dice cosa verrà creato prima di salvare.
- [ ] È nata un'idea "Ricerca veloce" dentro Prova collezioni, con postura, priorità e scadenza.
- [ ] Domanda, decisione, fonte e task non sono finiti nel testo semplice; "Coprire i casi limite" è un sotto-task.

## 3. MetaEntità (3 min)
- [ ] In "Ricerca veloce" ci sono i contatori; un tocco apre le Domande.
- [ ] Rispondere alla domanda: risulta risolta e la risposta resta dopo aver riaperto la pagina.
- [ ] In Prova collezioni, "Anche figli e collezioni" mostra la stessa domanda.

## 4. Collezioni (5 min) (M)
- [ ] Nell'esploratore, "Nuova collezione": **Moduli prova**.
- [ ] Da "Ricerca veloce", aggiungerla a Moduli prova; il collegamento resta dopo "Ricarica".
- [ ] Catturare `<"Moduli prova" #InCorso` e, a capo, `Modulo uno`: finisce nella collezione.
- [ ] Nello schema della collezione aggiungere un campo; "Modulo uno" lo mostra tra quelli da completare.
- [ ] Vista "Radici" e vista "In linea": si vedono entrambe, con il percorso giusto.
- [ ] Togliere un membro dalla collezione non cancella l'entità.

## 5. Ricerca (4 min)
Nell'esploratore:
- [ ] `parser` trova come prima.
- [ ] `<"Moduli prova" #InCorso` trova Modulo uno. (M)
- [ ] `@"Prova collezioni"` trova ciò che contiene.
- [ ] `@"Prova collezioni" ?` trova la domanda, se riaperta.
- [ ] `[ ]` mostra i task, anche "Coprire i casi limite". **Punto più a rischio**: legge il database in un modo provato finora solo con dati finti. Guardare anche quanto ci mette.
- [ ] `@Inesistente` dice che il nome non esiste.

## Alla fine
- [ ] Cancellare Prova collezioni, Moduli prova, Ricerca veloce e Modulo uno.

## Non sono errori
- Un `@Nome` sconosciuto non crea nulla. Un `<Nome` sconosciuto crea la collezione.
- I task salvati come testo dalla bolla prima della sesta prova restano testo.
- I simboli in un testo salvato prima restano testo, anche se lo si apre e lo si risalva. Contano solo quelli scritti in quel momento.
- Importi, valori delle proprietà, nomi dei campi e ricerche non leggono i simboli (elenco in `INVENTARIO_CAMPI_TESTO.md`).
- La ricerca dentro la cartella di un progetto cerca solo testo.

## Seconda prova, dopo le correzioni (5 min)
- [ ] In "Ricerca veloce", Task: "Coprire i casi limite" compare rientrato sotto "Scrivere il parser", **senza ricatturarlo** (era salvato, ma non mostrato). Il contatore dice 2 task.
- [ ] Barra dei simboli sotto il campo sia nel Centro LifeOS sia nella bolla, con l'icona della bolla in alto e in basso, a telefono aperto e chiuso.
- [ ] In "Prova collezioni", Domande con "Anche figli e collezioni": la domanda ha la chip "da Ricerca veloce" e la risposta ha la freccia verde. Lo stesso filtro c'è ora anche nei Task.
- [ ] Cercare `[ ]` e `?` e toccare un risultato: si apre l'elenco giusto, con la voce evidenziata e in vista. Indietro torna alla ricerca; l'icona in alto a destra apre l'entità.

## Terza prova, barra e colori dei simboli (5 min)
Come deve apparire: `images/simboli_barra.png` e `images/simboli_tutti.png`.
- [ ] Centro LifeOS, bolla sopra un'altra app, barra fissa in basso e ricerca dell'Esploratore: la barra dei simboli è attaccata alla tastiera, a tutta larghezza. Sale, scende e sparisce con lei, anche passando alla tastiera delle emoji.
- [ ] Bolla con l'icona in basso, a telefono aperto e chiuso: campo e icona restano sopra la barra dei simboli.
- [ ] Toccare ogni simbolo: il tasto si accende del suo colore e la chip sopra il campo ha lo stesso simbolo, colore e alone.
- [ ] Nella vetrina di "Ricerca veloce" e nella ricerca di `?`, `=` e `[ ]`: gli stessi colori.
- [ ] Le collezioni ora sono ciano ovunque (prima erano di un verde quasi uguale a quello dei task).

## Quarta prova, a capo e guida (5 min)
Come deve apparire: `images/simboli_barra.png` e `images/guida.png`.
- [ ] Centro LifeOS, bolla e barra fissa in basso: a destra nella barra dei simboli c'è ↵, fermo anche scorrendo i simboli. Nella ricerca dell'Esploratore non c'è.
- [ ] ↵ a metà di una parola va a capo lì, con la tastiera ancora aperta. Su una riga rientrata, la nuova riga parte con lo stesso rientro. Poi si continua a scrivere normalmente.
- [ ] Con più righe, Invio salva ancora.
- [ ] La bolla (i) è a destra sopra la barra. Non copre campo, chip, invio o icona della bolla, a telefono aperto e chiuso, con l'icona in alto e in basso. Su uno schermo molto basso diventa un tasto della barra.
- [ ] Scrivere due righe, mettere il cursore a metà, aprire la guida e chiuderla con la X e poi con Indietro: tornano testo, cursore e tastiera. **Da guardare nella bolla sopra un'altra app**: Indietro deve chiudere solo la guida.
- [ ] Scorrere la guida: si legge bene anche a telefono chiuso.

## Quinta prova, Tab e (i) nella barra fissa (3 min)
Come deve apparire: `images/barra_fissa.png` e `images/simboli_barra.png`.
- [ ] Barra fissa in basso: la (i) è sopra il cerchio con l'infinito e il campo poggia sulla barra dei simboli, senza lo spazio vuoto. Anche con molte righe la (i) non copre nulla.
- [ ] Bolla sopra un'altra app: la (i) è ancora a destra, appena sopra la barra dei simboli.
- [ ] Tab, accanto a ↵: rientra la riga di due spazi con il cursore all'inizio, a metà e alla fine. Con più righe selezionate le rientra tutte. La tastiera resta aperta.
- [ ] A telefono chiuso: l'ultimo simbolo visibile è tagliato a metà, e scorrendo si arriva a `^` senza toccare Tab per sbaglio.
- [ ] Nella ricerca dell'Esploratore non ci sono né Tab né ↵.

## Sesta prova, task veri e collezioni nuove (8 min)
Come deve apparire: `images/barra_fissa.png`. Usare nomi di prova e cancellarli alla fine.
- [ ] Dalla bolla sopra un'altra app, e poi dalla barra fissa in basso: `@"Prova collezioni" <"Prova nuova"`, a capo `Seme task`, a capo `[ ] Primo ^ven`, a capo e rientrato `[x] Secondo`, a capo e rientrato `[ ] Terzo`. Nella vetrina del seme i task sono 3, rientrati, con la scadenza e "Secondo" già fatto.
- [ ] Prima di salvare: la chip dice "Nuova: Prova nuova" e l'anteprima che verrà creata in Prova collezioni. Dopo, la collezione è lì dentro e contiene il seme. Dalla seconda cattura la chip "Nuova" non c'è più.
- [ ] Togliere la chip "Nuova" prima di salvare: la collezione non nasce.
- [ ] `<"prova  NUOVA"` usa quella esistente. `<"Prova nuov"` propone prima "Prova nuova".
- [ ] Creare un'altra "Prova nuova" al primo livello dall'Esploratore, poi catturare con `<"Prova nuova"` senza `@`: la barra chiede "In quale?" e non salva finché non si sceglie.
- [ ] Due semi separati da `---` con la stessa collezione nuova: ne nasce una sola.
- [ ] Modalità aereo, dalla bolla: il testo resta con un messaggio. Tornata la rete, "Riprova": un solo seme, task non doppi.
- [ ] Con destinazione un gruppo: seme, task e collezione sono nel gruppo e non in Personale.
- [ ] La guida (i) dice le stesse cose in "Collezione" e "Buono a sapersi".
- [ ] Cancellare ciò che è stato creato.

## Settima prova, gli stessi simboli in ogni campo (10 min)
Usare un progetto di prova, "Prova campi", e cancellarlo alla fine. In ogni campo: barra dei simboli sulla tastiera, chip e anteprima mentre si scrive.
- [ ] Prima cosa, un'entità **vecchia** con `#`, `?` o `@` nel testo: aprire la descrizione, un blocco e il nome, e salvare senza cambiare nulla. Non cambia niente. Aggiungere una parola: cambia solo il testo.
- [ ] Vetrina, "Aggiungi qualcosa": `?Una domanda`, a capo `[ ] Un task`, a capo `^ven`. L'anteprima dice "Aggiunta a Prova campi…". Domanda, task e scadenza sono sull'entità.
- [ ] Vetrina, modifica di un blocco: `?` all'inizio lo fa diventare una domanda, `=` una decisione. `[ ]` all'inizio lo sposta tra i task.
- [ ] Descrizione e nome: aggiungere `#Alta`. Il tag finisce tra le proprietà; il nome resta pulito.
- [ ] Pagina Domande: una riga senza simbolo è una domanda, una con `=` è una decisione. Una risposta già data si apre e si salva senza cambiare.
- [ ] Flusso: un pensiero `!progetto Titolo` con `[ ] Un task` sotto diventa un figlio con il suo task. Poi solo `?Una domanda`: va sul seme, e sotto il seme compare "Aggiunta a…".
- [ ] Flusso dalla bolla sopra un'altra app: le stesse due cose. In modalità aereo compare "Riprova", che poi completa senza doppioni.
- [ ] Cartelle, "Aggiungi elemento": titolo con una domanda sotto, e una nota. Scegliere una natura: vale se nel testo non c'è `!`.
- [ ] Progetto strutturato (pressione lunga sull'invio): una sotto-idea normale e una che inizia con `?`. La prima è un figlio, la seconda una domanda del progetto.
- [ ] "Collega a…": creare un'entità nuova con una domanda sotto. Cercarne una esistente funziona come prima.
- [ ] Esploratore, "Nuova collezione": nome e, a capo, una domanda.
- [ ] Bolla, "Riprendi da qui": un segno con `[ ] Un task` a capo. Il segno resta, il task va sul progetto.
- [ ] Widget in home: scrivendo un simbolo si apre la barra completa.
- [ ] A telefono chiuso: con la tastiera aperta, nella vetrina e nella finestra della risposta si vedono sempre campo e pulsante per salvare.

## Ottava prova, dopo la cattura: contenuti e "Apri" (8 min)
Come deve apparire: `images/flusso_nuovo_dopo.png`, `images/flusso_dopo.png`, `images/flusso_aggiunta_dopo.png` e `images/flusso_telefono_chiuso_dopo.png`. Prima era `images/flusso_prima.png`. Usare un seme di prova e cancellarlo alla fine.
- [ ] Dal Centro: `!progetto Prova flusso #Alta ^ven`, a capo `?Una domanda`, a capo e rientrato `La risposta`, a capo `=Una decisione`, a capo `[ ] Un task ^ven`, a capo e rientrato `[x] Fatto`. Sotto il titolo ci sono natura, priorità, scadenza, domanda con la risposta, decisione e task, con i colori della vetrina.
- [ ] Aggiungere un pensiero con una domanda e un task sotto: si vedono nel pensiero. Poi solo `?Altra domanda`: compare sul seme.
- [ ] Toccare una domanda e poi un task: si apre il loro elenco, con la voce evidenziata.
- [ ] Trascinare un pensiero e modificarne il testo: come prima.
- [ ] "Apri" dal Centro, dal widget in home, dalla barra fissa e dalla **bolla sopra un'altra app**: si apre la pagina del seme. Dalla bolla provarlo con Solducci già aperta e con Solducci chiusa, e provare anche a toccare una domanda.
- [ ] `@"Prova flusso"`, a capo `?Ancora una`: "Apri" porta su Prova flusso.
- [ ] Scrivere un pensiero senza inviarlo e premere "Apri". Dal Centro: tornando indietro il testo è ancora lì. Dalla barra fissa e dalla bolla: il testo è nella barra, con la chip "Prova flusso".
- [ ] Modalità aereo dopo aver salvato il seme: aggiungere un pensiero e premere "Apri". Dice che non è tutto salvato. Tornata la rete, "Riprova" salva e apre.
- [ ] A telefono chiuso, con molte voci: "Apri", "Fatto" e il campo restano sempre visibili; "Mostra tutto" apre il resto.
- [ ] Bolla, task e link: "Apri" ha lo stesso aspetto.

## Nona prova, una riga sola, aggiunte in evidenza e liste (8 min)
Come deve apparire: `images/aggiunta_progetto_dopo.png`, `images/aggiunta_progetto_ancora_dopo.png`, `images/aggiunta_progetto_chiuso_dopo.png`, `images/una_riga_dopo.png` e `images/lista_*_dopo.png`. Accanto ci sono le stesse con `_prima`. Usare nomi di prova e cancellarli alla fine.
- [ ] Dal Centro, da solo: `?Quanto costa`. Dopo la cattura c'è "DOMANDA" e la domanda, una volta sola. "Apri" porta alla sua pagina, dove è una domanda aperta. Lo stesso con `[ ] Comprare le pile ^ven` (task), `=Si parte` (decisione) e `"Un libro` (fonte).
- [ ] Il task di prima è anche nell'elenco dei task, e si ritrova dal Centro tra i recenti.
- [ ] A un progetto che ha già contenuti: `@Progetto`, a capo `?Una domanda`, a capo e rientrato `La risposta`, a capo `[ ] Un task`, a capo e rientrato `[ ] Un sotto-task`. Il progetto compare **una volta sola**, in alto. Sotto c'è il riquadro "Appena aggiunti (3)", con risposta e sotto-task rientrati.
- [ ] Ciò che c'era già è in "Altri N elementi che c'erano già". Toccandolo si apre, più tenue, e si richiude.
- [ ] Nello stesso overlay, aggiungere `=Una decisione` e poi un pensiero normale. La decisione entra nel riquadro, il pensiero ha il segno "Nuovo".
- [ ] Un progetto che sta dentro un altro dice "Dentro …" sotto il nome.
- [ ] Un seme nuovo con `@Progetto` nella riga del titolo: sopra al seme c'è una sola riga "Dentro", con il progetto.
- [ ] Scrivere solo `<`, `!`, `~`, `#`, `@`: la lista si apre subito, senza lettere. Scrivendo si restringe, toccando completa il testo.
- [ ] `#Stato:` e `#Priorità:` aprono i loro valori. Una proprietà già usata altrove propone i valori già usati.
- [ ] `<Viaggi`, a capo un titolo e `#`: i campi della collezione sono in cima.
- [ ] `<"Nome mai usato"`: la lista propone "Nuova", e salvando nasce. `#parolamaiusata`: nessuna lista, e si salva lo stesso.
- [ ] Le stesse liste nella bolla, nella barra fissa, in "Aggiungi qualcosa a questa entità" e in una descrizione.
- [ ] A telefono chiuso, con la tastiera aperta: lista e campo si vedono insieme. La lista è bassa, circa una riga, e scorre.

## Decima prova, titolo mancante e testo non inviato (6 min)
Usare nomi di prova e cancellarli alla fine.
- [ ] Dal Centro, solo `!idea`: compare "Manca un titolo: scrivi come si chiama". Non parla di rete, il testo resta e la tastiera è aperta. Aggiungere un titolo a capo e inviare: il messaggio sparisce e il seme nasce.
- [ ] Lo stesso con `<Viaggi`, scritto e anche scelto dalla lista, e con `#Stato:Pausa`. Provarlo anche dalla bolla e dalla barra fissa.
- [ ] `@Nomechenonesiste`: dice quale nome non trova.
- [ ] `@Progetto #Stato:Pausa`, con un progetto vero: cambia il progetto, come prima.
- [ ] Modalità aereo, un titolo normale: qui il messaggio parla di rete.
- [ ] Dal Centro: catturare `Prova testo`, scrivere `?Una domanda` senza inviarla e premere "Fatto". Il testo è nella barra del Centro, con la chip "Prova testo". Inviandolo, la domanda va su Prova testo e non nasce un altro seme.
- [ ] Lo stesso con il tasto indietro e toccando fuori.
- [ ] Lo stesso dalla barra fissa e dalla **bolla sopra un'altra app**: il testo si ritrova riaprendole. Dalla bolla provare anche a chiudere toccando l'icona.
- [ ] Dal widget in home: il testo torna nel widget, con accanto `@Prova testo`. Toccandolo si apre la barra completa con la chip.
- [ ] Inviare un pensiero e poi premere "Fatto": la barra è vuota.
- [ ] Bolla: lasciare un testo nella barra, aprire un seme dalla ruota e scrivere anche lì, poi "Fatto". Non si chiude e dice di inviare o cancellare quel testo, perché la barra ne ha già uno.
