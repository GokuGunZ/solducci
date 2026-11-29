# 03 — Product Behavior Spec

## 1. Actor Stories

### Story 1: Ripartizione Categorie Affidabile nei Gruppi
- **Come:** Membro di un gruppo Solducci con storico di spese passate.
- **Voglio:** Vedere sempre la riga delle categorie popolata con tutte le spese pertinenti al gruppo.
- **Affinché:** Possa navigare e filtrare per categoria anche se nel mese solare in corso non sono state ancora create nuove spese.
- **Criteri di Accettazione:**
  - `CategoryBreakdownDeck` aggrega tutte le spese fornite (o il periodo selezionato/ultimi 90 giorni se non filtrato) anziché forzare rigidamente `month == now.month`.
  - Se ci sono spese nel gruppo, la riga compare sempre con le categorie presenti ordinate per totale decrescente.
  - La riga scompare solo se l'intero set di spese del gruppo è vuoto.

---

### Story 2: Lista Spese Fluida Senza Loop di Aggiornamento
- **Come:** Utente che consulta o filtra la lista spese.
- **Voglio:** Una lista stabile e interattiva che carica i saldi asincroni in modo trasparente.
- **Affinché:** La schermata non entri in loop infiniti di rebuild né mostri spinner bloccanti se i dati sono già visualizzati in background.
- **Criteri di Accettazione:**
  - Il calcolo dei saldi asincroni è protetto da un flag di stato (`_isCalculatingBalances`) e da un memoization hash delle spese visualizzate.
  - Se il calcolo restituisce una mappa vuota, il sistema non re-innesca `addPostFrameCallback`.
  - Lo spinner a tutto schermo viene mostrato **soltanto** quando lo stream è in attesa iniziale e non ci sono ancora dati caricati (`snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData`).

---

### Story 3: Grafico Timeline Speculare Immersivo (Edge-to-Edge)
- **Come:** Membro di un gruppo che osserva l'andamento del debito/credito nel tempo.
- **Voglio:** Un banner a tutta larghezza con una metà riservata al mio profilo (con neon verde o rosso) e l'altra metà suddivisa nelle quote dei membri debitori o creditori con chip di importo e avatar.
- **Affinché:** Sia immediatamente percepibile "chi deve quanto a chi" per qualsiasi momento storico selezionato.
- **Criteri di Accettazione:**
  - Il banner occupa l'intera larghezza dello schermo (nessun padding laterale esterno) con altezza generosa (360–400dp).
  - L'asse $Y=0$ divide il banner in due metà orizzontali esatte:
    - **Se Saldo Giorno $g > 0$ (Credito Utente):**
      - Metà superiore: riservata all'utente loggato.
      - Avatar utente loggato a sinistra con alone neon verde smeraldo (`#10B981`).
      - Punto selezionato sulla timeline sormontato da chip `+€ X.XX` (sfondo verde/emerald).
      - Metà inferiore: divisa in fasce proporzionali relative ai membri debitori.
      - Sulla sinistra della metà inferiore: avatar dei debitori con alone neon rosso/ambra e chip rosse con l'importo dovuto.
      - Angolo in alto a destra: badge `↑ Credito` visibile; angolo in basso a destra vuoto/nascosto.
    - **Se Saldo Giorno $g < 0$ (Debito Utente):**
      - Metà inferiore: riservata all'utente loggato.
      - Avatar utente loggato a sinistra verso il basso con alone neon ambra/rosso (`#EF4444`).
      - Punto selezionato sulla timeline con chip `-€ X.XX` (sfondo rosso).
      - Metà superiore: divisa in fasce proporzionali relative ai membri creditori, con avatar a sinistra e chip con l'importo dovuto.
      - Angolo in basso a destra: badge `↓ Debito` visibile; angolo in alto a destra vuoto/nascosto.
    - **Se Saldo Giorno $g = 0$ (Pareggio):**
      - Punto sull'asse zero; entrambi i settori a riposo con badge "In pareggio".

---

### Story 4: Navigazione a Zoom Discreto con Morphing Continuo
- **Come:** Utente che esplora la storia finanziaria del gruppo.
- **Voglio:** Eseguire pinch-in e pinch-out per passare fluidamente tra visione per Mesi, Settimane, Giorni e Singole Transazioni.
- **Affinché:** Possa passare da una panoramica macroscopica al dettaglio della singola spesa senza perdere il contesto visivo.
- **Criteri di Accettazione:**
  - 4 livelli discreti:
    1. **Mesi:** Punti aggregati al saldo di fine mese.
    2. **Settimane:** Punti aggregati per settimana di calendario.
    3. **Giorni:** Punti giornalieri con saldo a fine giornata.
    4. **Dettaglio Transazioni:** Ogni singola spesa/movimento rappresentato come step point sequenziale.
  - La transizione tra livelli durante il pinch è interpolata con morphing continuo (le posizioni $X$ e $Y$ dei punti si animano fluidamente tra gli stati discreti).
  - Feedback aptico leggero allo scatto del livello discreto.

---

### Story 5: Pan Temporale e Continuità delle Spese Passate
- **Come:** Utente con gruppo inattivo negli ultimi $n$ giorni.
- **Voglio:** Aprire il grafico e visualizzare subito le ultime transazioni registrate con la linea di saldo continua fino ad oggi.
- **Affinché:** Il grafico non si apra su una schermata vuota o schiacci le spese passate in un angolo.
- **Criteri di Accettazione:**
  - Il viewport temporale default centra l'ultimo periodo di attività se non ci sono nuove transazioni da più di 14 giorni, estendendo la linea orizzontale a gradino fino alla data odierna.
  - È possibile scorrere (pan orizzontale / drag) verso sinistra per vedere lo storico anteriore o verso destra per tornare a oggi.
