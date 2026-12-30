# LifeOS — Collezioni, MetaEntità e sintassi di cattura (v0.1)

Stato: **specifica di brainstorming**, nessuna parte è ancora implementata.
Data: 2026-12-20.
Origine: conversazione "LifeOS: Complichiamo le entità".

---

## 1. Obiettivo

Rendere l'entità di LifeOS più ricca e più strutturata, e dare all'utente un modo rapido di sfruttarla **scrivendo testo**:

- aggiungere le **Collezioni**, cioè cartelle di entità simili che col tempo possono diventare archetipi;
- aggiungere le **MetaEntità**, cioè raccolte di parti tipizzate di un'entità (domande, decisioni, task, fonti);
- definire una **grammatica di simboli** (`@ # < ! ~ ? = ...`) che, scrivendo un seme, crea entità, collegamenti, proprietà e blocchi.

Principi che la specifica rispetta:
- **L'assenza di struttura è struttura valida** (Amendment A): ogni simbolo è facoltativo e un seme senza simboli resta valido.
- **La struttura cresce col tempo**: cartella → schema → archetipo → natura.
- **Una sola sintassi** per catturare e per cercare.

---

## 2. L'entità oggi (punto di partenza)

| Concetto | Nel codice | File |
|---|---|---|
| Titolo e definizione | `title`, `description` | `domain/models/life_entity.dart` |
| Natura | `SemanticRole` (seed, idea, project, practice, concept, entity) | `domain/models/enums.dart` |
| Postura operativa | `OperationMode` (exploration, execution, practice, reflection), può mancare | `enums.dart` |
| Stato del ciclo di vita | `LifecycleState` (active, paused, completed, archived) | `enums.dart` |
| Proprietà | `EntityProperty` (chiave, etichetta, valore, tipo) | `domain/models/entity_property.dart` |
| Contenuto | `EntityBlock` (testo, posizione, date, `linkedEntityId`) | `domain/models/entity_block.dart` |
| Collegamenti | `EntityRelation` (`partOf`, `relatesTo`, ...; stato `blocker`, ...) | `domain/models/entity_relation.dart` |
| Menzioni `@` | `SeedMention` | `domain/models/seed_mention.dart` |

Fatti rilevanti:
- `SemanticRole` è letto in **34 file Dart**: aggiungere una natura ha un costo diffuso.
- Proprietà e blocchi sono salvati come JSON dentro i metadati dell'entità (`life_entity_mapper.dart`): aggiungere campi con un valore predefinito **non richiede migrazioni**.
- `PropertyType.collection` esiste già, con il significato di "valore a lista". Il nome si scontra con le Collezioni e va rinominato (es. `list`).
- Il centro LifeOS (`life_os_center_cubit.dart`, `loadEntities`) carica i genitori solo per **i primi 40 semi e le prime 40 entità** e tiene **un solo genitore** per figlio.

---

## 3. Collezioni

### 3.1 Decisioni prese
1. **Una collezione è un'entità** con natura `collection`. Ha quindi titolo, descrizione, proprietà, blocchi, preferiti, archiviazione e condivisione di gruppo.
2. **L'appartenenza è una relazione dedicata `memberOf`**, distinta da `partOf`:
   - `partOf` = "è un pezzo di";
   - `memberOf` = "è catalogato in".
3. **Una sola collezione "casa" per entità**, più eventuali appartenenze secondarie. La casa fa da percorso principale.
4. **Le collezioni possono essere archetipiche o organizzative:**
   - *archetipica*: ha un **tipo** (es. "User persona", "Modulo") e i membri ne sono esemplari;
   - *organizzativa*: solo raggruppamento (es. "Da leggere", "Archivio 2026").
   L'archetipo appartiene alla **collezione**, non all'arco. Il tipo di un membro si deduce: membro → collezione → tipo.
5. **Due livelli:**
   - *tipo di collezione*, valido in tutto il sistema ("User persona");
   - *collezione*, il tipo dentro un proprietario ("User persona di Solducci").
6. **Le collezioni Base** (Idee, Progetti, Entità...) sono **calcolate** filtrando per natura, non salvate come cartelle.
7. Una collezione dentro un progetto implica che i membri appartengano al progetto (LifeOS in "Moduli di Solducci" → LifeOS è parte di Solducci).

### 3.2 Crescita: cartella → schema → natura
- **Cartella**: la collezione raggruppa e basta.
- **Schema**: quando i membri condividono chiavi di proprietà, la collezione propone uno schema, cioè l'elenco delle proprietà attese. Lo schema vive nelle proprietà o nei metadati della collezione.
- **Natura**: uno schema maturo e usato in più progetti può diventare una natura vera (passo futuro, costoso per i 34 file).

### 3.3 Viste
- **Vista predefinita "radici"**: mostra solo le entità senza collezione casa e senza `partOf` verso un'altra entità. I figli si trovano entrando nel genitore.
- **Vista "in linea"**: tutte le entità in una sola lista, **senza le collezioni**.

Da chiudere:
- [ ] Le collezioni Base calcolate compaiono come cartelle virtuali nella vista radici?
- [ ] Nella vista in linea compaiono anche i semi?
- [ ] Ogni riga in linea mostra il percorso (`Solducci › Moduli`)?
- [ ] I filtri per natura e stato restano attivi in entrambe le viste?

### 3.4 Rischi e prerequisiti
1. **Mappa dei genitori completa**: va tolto il limite dei 40 elementi e vanno gestiti più genitori. Altrimenti un'entità oltre la quarantesima sembra senza genitore e compare per errore tra le radici.
2. **Cicli**: se A `partOf` B e B `partOf` A, nessuno dei due è radice e spariscono. Serve un controllo alla creazione dell'arco, più una sezione "orfani" di sicurezza.
3. **Semi catturati con `@` in testa**: oggi creano un `partOf`, quindi escono dalla vista radici. Il punto "recenti" (o "Dove ho lasciato") deve continuare a mostrarli.
4. **Liste esistenti** (centro, selettore `@`, ricerca, preferiti, grafo): ognuna va controllata e deve escludere le collezioni dove non servono.
5. **Unicità della casa**: va garantita, se possibile con un vincolo nel database (il DB di test e quello di produzione sono lo stesso: migrazioni con cura).

### 3.5 Persone (solo le basi)
Le persone sono, per ora, membri di un **tipo di collezione archetipica "Persone"**, non una natura nuova. `<Persone` crea una persona, `@Marco` la collega. La promozione a natura avverrà con la milestone social (prima le persone, poi i gruppi).

---

## 4. MetaEntità

### 4.1 Concetto
Una MetaEntità è **l'elenco delle parti di un certo tipo di un'entità**: le sue domande aperte, decisioni, task, fonti.

- Una collezione raggruppa **entità**; una MetaEntità raggruppa **parti di un'entità**.
- Il nome "MetaEntità" è provvisorio.

### 4.2 Modello
1. **Ogni blocco ha un tipo** (`kind`): `text` (predefinito), `question`, `decision`, `source`. Più uno **stato** quando serve: una domanda è `open` o `answered`.
   - Sono campi nuovi nel JSON dei blocchi, con valore predefinito: i dati esistenti restano validi.
2. **Una MetaEntità è una vista calcolata, non una collezione salvata.** "Domande aperte di LifeOS" = i blocchi `question` aperti di LifeOS. Compare al primo blocco di quel tipo e scompare quando non ce ne sono più.
3. **Fonti dei dati:**
   - Domande, Decisioni, Fonti → blocchi tipizzati;
   - Task → task veri del modulo task, collegati con una relazione (`TargetType.task` esiste già).
   Per l'utente la vista è identica.
4. **Promozione**: una domanda (o una decisione) che cresce diventa un seme figlio. Il blocco resta come collegamento tramite `linkedEntityId`.

### 4.3 Interfaccia
- **Vetrina dell'entità**: una fila di accessi rapidi con contatore, es. `? 3 aperte · = 5 decisioni · [ ] 2 task · 4 fonti`. Un tocco apre la pagina della MetaEntità.
- **Pagina della MetaEntità**: elenco navigabile; per le domande, filtro aperte / risolte e risposta in linea.
- **Vista su un sottoalbero**: "tutte le domande aperte di Solducci" raccoglie quelle di Solducci, dei figli e dei membri delle sue collezioni.

### 4.4 MetaEntità iniziali
| MetaEntità | Simbolo | Sorgente | Stati |
|---|---|---|---|
| Domande aperte | `?` | blocco `question` | aperta, risolta |
| Decisioni | `=` | blocco `decision` (con il perché) | — (si superano, non si modificano) |
| Task | `[ ]` | task collegati | aperto, fatto |
| Fonti | link o `"` | blocco `source` | — |

### 4.5 Storia della definizione (minima)
Nessuna funzione visibile per ora. Si **registrano** soltanto i cambi di titolo e definizione (valore precedente + data), perché la storia non registrata oggi non si recupera domani.

---

## 5. Grammatica di cattura

### 5.1 Tre ambiti
- **Intestazione**: le righe iniziali che cominciano con un simbolo. Valgono per tutta la cattura.
- **Titolo**: la prima riga senza simbolo.
- **Corpo**: il resto.
  - un simbolo **a inizio riga** crea un blocco tipizzato;
  - un simbolo **dentro una frase** collega senza cambiare il tipo del blocco.

### 5.2 Simboli

| Simbolo | Ambito | Significato | Esempio |
|---|---|---|---|
| `@` | ovunque | collegamento; in testa = proprietario (`partOf`) | `@Solducci` |
| `@X/Y` | intestazione | scorciatoia per `@X` + `<Y` | `@Solducci/Moduli` |
| `<` | intestazione | collezione casa (`memberOf`); si lega all'ultimo `@` precedente | `<Moduli` |
| `#` | ovunque | proprietà: etichetta, `#chiave:valore`, o alias di un campo | `#Importante`, `#Priorità:Alta`, `#InCorso` |
| `!` | intestazione | natura | `!idea`, `!progetto` |
| `~` | intestazione | postura | `~esplorazione` |
| `%` | intestazione | avanzamento | `%40` |
| `?` | riga | domanda aperta | `?Come gestisco l'offline` |
| `=` | riga | decisione, il testo è la motivazione | `=Uso Supabase perché è già lì` |
| `[ ]` `[x]` | riga | task aperto / fatto | `[ ] Scrivere il parser` |
| link nudo o `"` | riga | fonte | `https://...` |
| `^` | ovunque | data | `^domani`, `^ven`, `^+3g`, `^2027-01` |
| `$` | riga | spesa collegata | `$12.50 hosting` |
| `/` | inizio riga | comando leggibile | `/domanda`, `/decisione`, `/task`, `/fonte` |
| `\` | ovunque | annulla il simbolo | `\#non-proprietà` |

### 5.3 Proprietà con `#`
Risoluzione, nell'ordine:
1. **Alias di un campo esistente** (dizionario): `#InCorso` → stato `active`; `#Pausa` → `paused`; `#Esplorazione` → postura; ecc.
2. **Valore di una scala nota**: `#Importante` → `Priorità: Importante`, se "Importante" è un valore della scala Priorità.
3. **Chiave e valore espliciti**: `#Priorità:Alta`.
4. **Etichetta libera** altrimenti.

Più parole: CamelCase (`#InCorso`), trattino basso (`#in_corso`) o virgolette (`#"in corso"`).

### 5.4 Modificatori dei collegamenti
| Forma | Relazione |
|---|---|
| `@Solducci` (in testa) | `partOf` |
| `@Solducci` (in linea) | `relatesTo` |
| `@~Solducci` | `relatesTo` (debole, esplicito) |
| `@!Solducci` | collegamento con stato `blocker` |

Sostituiscono, per chi scrive veloce, il pannello di scelta della relazione (`seed_relation_switcher_sheet.dart`).

### 5.5 Catture strutturate
- **Rientro = figli**: le righe rientrate sotto una riga diventano semi figli di quella riga.
- **Rientro sotto `?` = risposta**: chiude la domanda e collega la risposta.
- **Rientro sotto `[ ]` = sotto-task.**
- **Rientro sotto `=` = motivazione aggiuntiva** della decisione.
- **`---` = più semi**: ogni parte eredita l'intestazione.
- **Senza titolo = aggiunta**: se dopo l'intestazione non c'è una riga di titolo, i blocchi **si aggiungono all'entità del primo `@`** invece di creare un seme nuovo.

### 5.6 Schemi che guidano la cattura
Se la collezione indicata con `<` ha uno schema, la cattura propone già le righe `#Chiave:` da compilare.

### 5.7 La stessa grammatica per cercare
Nella ricerca i simboli **filtrano** invece di creare:
- `<Moduli #InCorso` → membri attivi di Moduli;
- `@Solducci ?` → domande aperte di Solducci e del suo sottoalbero;
- `!idea ~esplorazione` → idee in esplorazione.

### 5.8 Conflitti e casi limite
- **Markdown**: `# Titolo` con lo spazio è un titolo di sezione, `#Tag` senza spazio è una proprietà. `*`, `-`, `>` a inizio riga non sono simboli di LifeOS. `~~` (doppio) resta barrato.
- **`?` in frasi normali**: vale solo come primo carattere della riga.
- **Collezione ambigua** (`<Moduli` in due progetti, senza `@`): selettore sopra il campo; prima di scegliere non si salva.
- **Collezione inesistente**: creazione al volo. La chip "Nuova: Moduli" è la conferma: salvando si crea, togliendola no. Nasce dentro l'`@` proprietario, o al primo livello. Se ce n'è una con un nome simile, è proposta prima. Un `@Nome` inesistente non crea nulla.
- **`@Solducci/Moduli` con una Moduli solo in un altro progetto**: se ne crea una in Solducci, e l'altra è proposta prima.
- **Più `@` in testa**: `<` si lega all'ultimo `@` che lo precede; gli altri sono collegamenti semplici.
- **Simbolo non riconosciuto**: resta testo.

### 5.9 Riscontro e apprendimento
- Ogni simbolo diventa un **chip** mentre scrivi, annullabile.
- **Anteprima**: una riga sopra il campo riassume cosa verrà creato ("Nuovo progetto in Solducci › Moduli, 1 domanda, 2 figli").
- **Barra dei simboli** sopra la tastiera (`@ # < ! ~ ? = [ ]`). Su Gboard `<` sta nella seconda pagina dei simboli. Tenendo premuto un simbolo se ne vede la spiegazione.
- **Comandi `/`** come alternativa leggibile.

### 5.10 Esempi

Nuova entità in una collezione:
```
@Solducci
<Moduli
LifeOS
#InCorso #Importante
Altro contenuto vario
```
→ entità "LifeOS", membro di "Moduli di Solducci", stato attivo, priorità importante, un blocco di testo.

Cattura completa:
```
@Solducci/Moduli
!progetto ~esecuzione
LifeOS
#Priorità:Alta ^2027-02
?Come convivono collezioni e nature
=Collezioni come entità, perché devono poter crescere
[ ] Mappa genitori completa
  Vista radici
  Vista in linea
```
→ progetto LifeOS in Moduli di Solducci, in esecuzione, con priorità, scadenza, una domanda, una decisione, un task e due semi figli.

Aggiunta a un'entità esistente:
```
@LifeOS
?Le MetaEntità si vedono anche nel grafo?
=Blocchi tipizzati, non collezioni salvate
  perché si creano e spariscono da sole
[ ] Aggiungere il tipo ai blocchi ^ven
https://example.com/riferimento
```
→ a LifeOS si aggiungono una domanda, una decisione con motivazione, un task con scadenza e una fonte. Nessun seme nuovo.

Più semi con una sola intestazione:
```
@Solducci/Moduli
Spese
---
Tempo
---
LifeOS
```

---

### 5.11 La stessa grammatica in ogni campo (2026-12-30)
Ogni form di inserimento di LifeOS usa lo stesso lettore, le stesse chip e lo stesso percorso di scrittura (`SymbolInput` → `SeedSubmission` → `SeedCaptureService`). Cambia il bersaglio: **crea** (come il Centro), **aggiunge** all'entità aperta, oppure **modifica** un testo salvato. In una modifica valgono solo i simboli scritti in quel momento: il testo salvato prima non viene mai reinterpretato. Elenco dei campi, esclusi compresi, in `INVENTARIO_CAMPI_TESTO.md`.

## 6. Architettura proposta

1. **Un unico lettore della cattura** nel dominio, puro e testabile: testo → bozza strutturata (`CaptureDraft` esteso) con intestazione, titolo, blocchi tipizzati, figli, collegamenti, proprietà, date. Sostituisce la lettura attuale delle sole `@`.
2. **Un risolutore** che trasforma la bozza in operazioni: risolve nomi in entità o collezioni (con selettore se ambiguo), applica il dizionario degli alias, decide tra "nuovo seme" e "aggiunta".
3. **Uno scrittore** che esegue le operazioni (estende `seed_flow_writer.dart`).
4. **La ricerca** usa lo stesso lettore, con un risolutore che produce filtri invece di operazioni.

---

## 7. Fasi

| Fase | Contenuto | Dipende da |
|---|---|---|
| 0 | Mappa genitori completa e più genitori; controllo dei cicli; rinomina di `PropertyType.collection` | — |
| 1 | Lettore della cattura (puro, con test) per `@ # <` e intestazione/titolo/corpo | — |
| 2 | Natura `collection`, relazione `memberOf`, casa unica, vista radici e vista in linea | 0 |
| 3 | `#` con dizionario di alias e scale | 1 |
| 4 | Blocchi tipizzati, MetaEntità Domande/Decisioni/Fonti/Task, accessi nella vetrina | 1 |
| 5 | Simboli `! ~ ? = [ ] ^ $ %`, modificatori `@~` `@!`, rientro, `---`, aggiunta senza titolo | 1, 4 |
| 6 | Barra dei simboli, anteprima, comandi `/` | 5 |
| 7 | Schemi delle collezioni e cattura guidata | 2 |
| 8 | Ricerca con la stessa grammatica | 1, 2, 4 |

---

## 8. Fuori scope (backlog)

Idee approvate come direzione ma rimandate:
- **Tempo e attenzione**: risveglio dei semi dormienti (`lastMeaningfulActivityAt`), rituale di revisione settimanale (`CommitmentWeight`), ponte entità ↔ scenari di tempo.
- **Storia della definizione** come funzione visibile (per ora solo registrazione, §4.5).
- **Prossimo passo**: per ora basta "Dove ho lasciato"; in futuro un segno "prossimi ad alta priorità" sui task.
- **Persone e social**: oltre le basi del §3.5.
- **Segnale personale** (attrazione, peso) verso un nodo.
- **Perché / intenzione**: escluso, si sovrappone all'obiettivo.

---

## 9. Domande aperte

1. Nomi definitivi: "MetaEntità", `memberOf`, natura `collection`.
2. Le collezioni Base calcolate compaiono nella vista radici?
3. La vista in linea include i semi? Mostra il percorso?
4. Dove vive lo schema di una collezione: proprietà della collezione o metadati dedicati?
5. Dove vive il tipo di collezione (es. "User persona" condiviso tra progetti): un'entità a sé o un valore nei metadati?
6. `@Collezione` può collegare a una collezione come a un'entità qualsiasi?
7. Dizionario degli alias di `#`: fisso, personalizzabile, o imparato dall'uso?
8. Le MetaEntità compaiono anche nel grafo?
9. `$` crea davvero una spesa nel modulo spese o solo un blocco con importo?

### Decisioni (2026-12-21)
- Domanda 1: confermati "MetaEntità", `memberOf` (salvata come `member_of`, migrazione `20261228_entity_relations_member_of.sql`) e la natura `collection`.
- Domanda 2: sì, le collezioni Base compaiono come cartelle virtuali in fondo alla vista radici; aprirne una mostra la vista in linea filtrata per natura.
- Domanda 3: la vista in linea include i semi (si possono nascondere) e mostra il percorso.
- Domande 4 e 5: schema e tipo di collezione vivono nei metadati della collezione.
- Casa unica: garantita dal codice (`CollectionService`), nessun vincolo nel database per ora.
- Domanda 7 (provvisoria, fase 3): dizionario degli alias di `#` fisso nel codice (`TagResolver`), con la sola scala Priorità (Bassa, Media, Alta, Importante, Urgente); le etichette libere finiscono nella proprietà `labels` ("Etichette").
- Ricerca (fase 8): `@X` cerca dentro X a ogni profondità, `@~X` e `@!X` tra i collegati e i bloccati da X; `?`, `=`, `[ ]`, `[x]`, `"` mostrano gli elementi e non le entità; `%40` vale "almeno 40"; `^data` vale "entro"; i nomi si completano mentre scrivi (titolo esatto, poi inizio, poi contenuto) e un nome ambiguo li comprende tutti.
