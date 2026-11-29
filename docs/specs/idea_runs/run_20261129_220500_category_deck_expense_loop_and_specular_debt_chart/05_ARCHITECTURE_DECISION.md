# 05 — Architecture Decision

## 1. Context & Problems to Solve
1. **Category Deck:** Rendere `CategoryBreakdownDeck` agnostico dal filtro rigido mensile nel contesto di gruppo, garantendo che le transazioni storiche vengano valorizzate.
2. **Expense List Loop:** Eliminare i continui re-rendering e il loading bloccante causati da chiamate non idempotenti in `addPostFrameCallback`.
3. **Timeline Chart Speculare:** Realizzare un'esperienza a 60/120 FPS che combini:
   - Layout speculare polarizzato (sopra/sotto lo zero).
   - Fasce proporzionali dei membri con avatar e chip.
   - Zoom discreto (4 livelli) con morphing continuo.
   - Pan orizzontale e gesture pinch-to-zoom.

---

## 2. Alternatives Considered

### Alternative A: Integrazione libreria di terze parti (es. `fl_chart`)
- *Pro:* Componenti grafici pre-costruiti.
- *Contro:* `fl_chart` non supporta nativamente layout speculari con partizione proporzionale dello sfondo a fasce per membro, avatar agganciati alle fasce con neon shader, né morphing continuo custom tra 4 livelli di aggregazione su pinch. Risulterebbe rigido e richiederebbe hack pesanti.

### Alternative B: `CustomPainter` dedicato esteso con controller di animazione e gesture multiplexer (Scelta Raccomandata)
- *Pro:*
  - Controllo assoluto al pixel su $Y=0$, gradienti neon, fasce proporzionali, badge degli angoli e disegno speculare.
  - Prestazioni native via Canvas senza overhead di widget innestati durante lo scrub/drag.
  - Implementazione del morphing continuo tra livelli di zoom tramite un fattore di interpolazione `t \in [0.0, 3.0]` pilotato dal controller di animazione o dal pinch recognizer.
- *Contro:*
  - Maggiore codice matematico/geometrico per il calcolo delle coordinate e il rendering delle fasce.
- *Verdetto:* **Alternative B approvata.**

---

## 3. Gestione Gesture Multiplexing
Per evitare conflitti tra lo scrub del punto, il pan orizzontale e il pinch-zoom:
- Utilizzo di `RawGestureDetector` con `ScaleGestureRecognizer` custom o `GestureDetector(onScaleStart, onScaleUpdate, onScaleEnd)`:
  - Quando `scale == 1.0` (o con 1 puntatore), l'interazione viene interpretata come pan orizzontale della timeline (se la timeline è zoomata) o scrub se si tocca vicino ai punti dati.
  - Quando `scale != 1.0` (2 puntatori), viene calcolato il fattore di zoom continuo con snap magnetico al rilascio verso il livello discreto più vicino (`months`, `weeks`, `days`, `transactions`), attivando un `CurvedAnimation` di morphing finale.

---

## 4. Cache & Stabilità Stato in `expense_list.dart`
- Creazione di una classe o record di memoization:
  ```dart
  class _BalanceCacheKey {
    final int count;
    final int latestExpenseId;
    final DateTime latestDate;
  }
  ```
- Un flag `bool _isCalculatingBalances = false` impedisce chiamate concorrenti.
- Se `filteredExpenses.isEmpty` o `_balances` è già calcolato per la chiave corrente, non viene eseguito alcun `addPostFrameCallback`.
