# LifeOS: inventario dei campi di testo

Stato al 2026-12-30. Regola: **tutti i form di inserimento di LifeOS usano lo stesso motore di analisi dei simboli**. Cambia solo il bersaglio, cioè chi riceve ciò che si scrive.

| Bersaglio | Che cosa succede |
|---|---|
| **Crea** | Come nel Centro: nasce un seme o un'entità, con tutto ciò che i simboli dicono. |
| **Aggiunge a X** | X è l'entità aperta. Blocchi, task, proprietà, natura, postura, scadenza e collezione vanno su X. `@Nome` crea un collegamento semplice. Una riga con altre righe rientrate sotto diventa un figlio. |
| **Modifica** | Contano solo i simboli **scritti in quel momento**. Quelli già nel testo salvato restano testo. |

## Campi che usano il motore

| Campo | File (`lib/…`) | Prima | Adesso |
|---|---|---|---|
| Barra del Centro | `views/life_os_center_view.dart` | Motore completo | Crea (invariato) |
| Bolla e barra fissa, modo Seme | `widgets/seed_capture_flow.dart` | Motore completo | Crea (invariato) |
| Widget Cattura rapida in home | `widgets/dashboard/widgets/life_os/life_os_capture_widget.dart` | I simboli valevano al salvataggio, ma senza chip né anteprima finché il testo era corto | Crea. Al primo simbolo si apre la barra completa, come già faceva con `@` |
| Pensieri successivi del flusso | `widgets/chained_capture_overlay.dart` | Un seme figlio con il testo così com'era; solo i collegamenti scelti con `@` | Testo: crea un figlio, con i suoi simboli. Solo simboli o righe tipizzate (`? …`, `[ ] …`): vanno sul seme o sul pensiero scelto come destinazione |
| Modifica del seme e dei pensieri nel flusso | `widgets/chained_capture_overlay.dart` | Titolo semplice | Modifica |
| "Aggiungi qualcosa a questa entità" (vetrina) | `views/entity_vitrine_view.dart` | Blocco di testo, senza `@` | Aggiunge a X |
| "Aggiungi pensiero" (panoramica del progetto) | `widgets/project_dashboard_view.dart` | Blocco di testo, senza `@` | Aggiunge a X |
| Nuova domanda, decisione, fonte, task | `views/meta_entity_view.dart` | Un elemento del tipo della pagina, tutto il resto testo | Aggiunge a X. Il tipo della pagina è implicito; un altro simbolo a inizio riga vince |
| Risposta a una domanda | `views/meta_entity_view.dart` | Testo | Modifica. La risposta resta; le righe tipizzate vanno anche sull'entità |
| Modifica di un blocco | `widgets/living_block_card.dart` | Testo con `@` | Modifica. `?`, `=`, `"` a inizio blocco ne cambiano il tipo; id, stato, risposta e collegamenti restano. `[ ]` lo trasforma in task |
| Descrizione | `views/entity_vitrine_view.dart` | Testo con `@` | Modifica |
| Nome dell'entità | `widgets/human_intention_action_sheet.dart` | Testo con `@` | Modifica |
| Nuovo elemento nelle cartelle: titolo e nota | `widgets/project_folder_view.dart` | Titolo e descrizione semplici | Crea dentro la cartella. La natura scelta vale se non c'è `!` |
| Progetto strutturato: titolo e sotto-idee | `widgets/structured_capture_sheet.dart` | Testo semplice | Crea. Le sotto-idee tipizzate vanno sul progetto |
| "Collega a…": nuovo seme o entità | `widgets/entity_connection_capture_sheet.dart` | Titolo semplice, e cerca tra gli esistenti | Crea e collega. La ricerca tra gli esistenti resta |
| Nuova collezione (esploratore) | `views/life_os_explorer_view.dart` | Titolo semplice | Crea, con natura Collezione |
| "Riprendi da qui": il segno | `external_capture/capture_modes.dart` | Testo semplice | Modifica del segno: resta il testo, il resto va sull'entità |

## Campi esclusi

| Campo | File | Perché |
|---|---|---|
| Ricerca dell'esploratore | `views/life_os_explorer_view.dart` | Ricerca: i simboli filtrano già |
| Ricerca in "Collega esistente" delle cartelle | `widgets/project_folder_view.dart` | Solo ricerca |
| Cerca o crea una collezione (pannello Collezioni) | `widgets/entity_membership_panel.dart` | Ricerca per nome: la collezione nuova si chiama esattamente come il testo cercato |
| Nome e valore delle proprietà (due finestre e la riga nella vetrina) | `views/entity_vitrine_view.dart` | Valore singolo |
| Campi e viste dello schema | `widgets/collection_schema_panel.dart` | Nomi e valori dello schema |
| Suggerimenti per natura | `views/customize_life_os_view.dart` | Nomi dello schema |
| Bolla: task, prodotti, spese, entrate, eventi, note, link, asterischi | `capture_kinds/entity_capture_bar.dart` | Non sono LifeOS: vanno negli altri moduli, con un lettore proprio (importi, quantità, date e ore) |
| Bolla: luogo di un evento | `capture_kinds/event_chips.dart` | Valore singolo di un evento, fuori da LifeOS |
| Bolla: titolo di un task in catena | `capture_kinds/task_chain.dart` | Titolo di un task di una lista, non di un'entità |
| Bolla: nome di una lista o cartella nuova | `capture_kinds/capture_list_sheet.dart` | Nome singolo, fuori da LifeOS |

## Codice che nessuno apre

Verificato cercando chi li crea in `lib/`. Non è stato cancellato né collegato.

| Widget | File | Esito |
|---|---|---|
| `UniversalCaptureBar` | `widgets/universal_capture_bar.dart` | Mai creato |
| `UniversalCaptureSheet` | `widgets/universal_capture_sheet.dart` | Solo dal proprio `show`, che nessuno chiama |
| `EntityConnectionsSection` (con la sua ricerca) | `widgets/entity_connections_section.dart` | Mai creato |
| `HumanIntentionActionSheet` | `widgets/human_intention_action_sheet.dart` | Solo dal proprio `show`, che nessuno chiama. Nello stesso file, il foglio del nome è invece usato |


## Regole comuni

- **Testo vecchio.** Il campo sa quali caratteri sono stati scritti adesso. Un simbolo già salvato non diventa una chip e non ha effetti, neanche se si modifica un'altra parte del testo. Aprire e salvare senza modifiche non scrive nulla.
- **Se manca la rete**, il testo resta nel campo con un messaggio. Riprovare aggiunge solo quello che manca.
- **Nomi con `@`.** Il collegamento nasce al salvataggio, non alla scelta del nome: annullando non resta nulla.
- **Figli nuovi** da cartelle, progetto strutturato e "Collega a…" con "Figlio di": hanno anche il loro blocco nel padre, come già accadeva dal Centro. Prima da lì mancava.

## Scelte per l'utente

Ogni punto è già così nell'app; si può cambiare.

| Caso | Proposta applicata | Alternativa |
|---|---|---|
| `[ ]` scritto all'inizio di un blocco esistente | Il blocco diventa un task vero e sparisce dal testo, solo dopo che il task è salvato. Se ha un figlio o una risposta, resta accanto al task | Tenere sempre anche il blocco |
| Più righe semplici in "Aggiungi qualcosa a questa entità" | Un blocco per riga, come nel Centro | Un solo blocco con più righe |
| Pensiero del flusso fatto solo di simboli o righe tipizzate | Va sul seme (o sul pensiero scelto con "Aggiungi dentro"), senza creare un figlio | Creare sempre un figlio, con la prima riga come titolo |
| "Cerca o crea una collezione" nel pannello Collezioni | Il testo resta letterale: è una ricerca per nome | Leggere i simboli quando si crea |
| Task, note, spese, entrate, eventi e liste della bolla | Restano con il loro lettore: vanno negli altri moduli | Una sintassi comune anche lì, come lavoro a parte |

## Liste per scegliere tra ciò che esiste

Tutti i campi che usano il motore aprono la stessa lista (`widgets/choice_picker.dart`, valori in `domain/capture/capture_choices.dart`) appena si scrive il simbolo. La lista non si apre dove il simbolo resterebbe testo.

| Che cosa si sceglie | Si scrive | Prima | Adesso |
|---|---|---|---|
| Entità da collegare | `@`, `@~`, `@!` | Lista | Lista |
| Collezione | `<` | Senza lista | Lista, con "Nuova" se il nome non c'è |
| Collezione dentro un'entità | `@Casa/` | Senza lista | Lista (non limitata a quelle dentro Casa), con "Nuova" se è una parola sola |
| Natura | `!` | Senza lista | Lista |
| Postura | `~` | Senza lista | Lista |
| Stato e priorità | `#` | Senza lista | Lista |
| Campi della collezione | `#` | Solo proposti sotto il campo | In cima alla lista. Solo per ciò che si crea: aggiungendo a un'entità valgono le proprietà già in uso |
| Proprietà ed etichette già in uso | `#` | Senza lista | Lista |
| Valore di stato, priorità, postura | `#Stato:` | Senza lista | Lista |
| Valore di un'altra proprietà | `#Mezzo:` | Senza lista | I valori già usati, i più frequenti prima |

Senza lista restano le date (`^`) e l'avanzamento (`%`), che non si scelgono tra cose esistenti, e la ricerca dell'Esploratore, che filtra già mentre si scrive.

## Una riga sola, senza titolo né `@`

`?`, `=`, `"` o un link e `[ ]` restano ciò che sono. L'elemento vive in un seme suo, con lo stesso testo come nome: si ritrova tra i recenti del Centro, nella ricerca e, se è un task, nell'elenco dei task. "Modifica" nel flusso cambia il nome del seme, non l'elemento dentro.
