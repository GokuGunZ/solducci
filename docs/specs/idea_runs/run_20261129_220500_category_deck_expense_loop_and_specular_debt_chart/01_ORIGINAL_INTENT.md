# 01 — Original Intent

## 1. Verbatim User Request
```text
Sembra esserci un bug per il quale le vecchie transazioni non vengono considerate nella riga delle categorie (subito sopra la lista di transazioni). Infatti, all'inizio non c'era la riga, poi ho creato una spesa cibo ed è apparsa con solo la categoria cibo.  Inoltre la lista della spesa prima era andata in un loop di riaggiornamento che rendeva la pagina inutilizzabile, nonostante dietro si vedeva una lista caricata che non cambiava tra i vari numerosi aggiornamenti (bloccati dal loading circle in mezzo alla pagina). Poi alcuni appunti sul grafico dell'andamento del debito nel tempo: Vorrei un esperienza UI che renda chiara e visibile lo scompartimento della spesa tra le persone: Vorrei che il grafico fosse concettualmente diviso nelle due metà orizzontali, e ci sia una logicha che assegna la proprietà della meta nel quale si trova il punto nel giorno g all'utente loggato. Quindi in un giorno in cui l'utente loggato è in credito, il punto è sopra la metà, quindi quella metà superiore logicamente apparterrà all'utente loggato, e ci viene messo un pallino con l'immagine di profilo con un contorno neon verde perché è in guadagno. La metà sotto, in cui non ci sotto si colora di fasce verticali di ampiezza diversa proporzionale a quanto ti deve ogni persona rispetto al credito di quel giorno. Con anche lì alla sinistra pallini delle immagini profilo degli altri utenti debitori del gruppo, nelle rispettive fasce colorate e con neon colorato accordingly. L'idea sarebbe avere colori nella tonalità del rosso per indicare debito. Di fianco chip con quantità di soldi, tutte con colore rosso come sfondo. E sul punto selezionato appare una chip con +Soldi per il creditore. Tutto questo al contrario quando siamo in debito: tu sei sotto con il tuo cerchietto, nel punto c'è il totale che devi in debito, e sopra la metà il grafico ha uno sfondo con strisce orizzontali di altezza proporzionale al credito che gli altri utenti hanno per l'utente loggato. UI Speculare, che cambia in base al giorno selezionato. Metterei i pallini con immagini sulla sinistra, allineati verso l'esterno per l'utente loggato (sopra se sopra, sotto se sotto). Mentre le scritte (fracciaSu Credito, fecciaGiu Debito) le sposterei sugli angoli destri, Credito su e Debito giù, ma che sono visibili solo in corrispondenza del dato (per giorni in credito appare credito, per debito appare debito). Vorrei poi trasformare il  box del grafico in un banner a tutta ampiezza dello schermo, che rende tutto più immersivo con un altezza più grande, e con un interfaccia navigabile e zoomabile: Livello mesi, settimane, giorni, dettaglio di tutte le transazioni in sequenza. Questo deve essere fatto con cambi di zoom discreti tramite pinch in pinch out, ma con transizione con morphing mergiato e continuo. Questo impone anche una nuova navigazione laterale del grafico per navigare avanti indetro nel tempo. Bisogna pensare anche ad una logioca per mostrare le spese vecchie se non ce ne sono di nuove per gli ultimi n giorni e sarebbero indietro.
```

---

## 2. Intent Deconstruction

### Core Goals (Explicit)
1. **Bug A — Ripartizione Categorie sopra Transazioni (`CategoryBreakdownDeck`):**
   - Le transazioni passate/storiche non venivano conteggiate; la riga era invisibile all'inizio e mostrava solo la categoria appena inserita (`cibo`).
   - L'intento esplicito è che la riga categorie mostri l'effettiva ripartizione delle spese disponibili (storiche e recenti) senza scomparire se non ci sono spese nel mese solare corrente.
2. **Bug B — Loop di Riaggiornamento Lista Spesa (`expense_list.dart`):**
   - La lista spese entrava in un loop continuo di re-rendering (`setState` / stream) con spinner di caricamento bloccante in mezzo allo schermo.
   - L'intento esplicito è rendere la pagina perfettamente stabile, fluida e reattiva senza loop o blocchi intermittenti di caricamento.
3. **Redesign Immersivo Grafico Debiti nel Tempo (`ObservableDebtTimelineChart`):**
   - **Banner a tutta ampiezza (Edge-to-Edge):** Il grafico deve diventare un banner a schermo intero (full-width), con un'altezza più generosa ed immersiva.
   - **Architettura Speculare basata sulla Polarità (Credito vs Debito):**
     - Il grafico è diviso concettualmente in due metà orizzontali separate dall'asse zero.
     - La metà in cui risiede il punto del giorno selezionato $g$ appartiene all'utente loggato.
     - **Caso Credito ($> 0$):**
       - Punto nella metà superiore.
       - Metà superiore: riservata all'utente loggato, con avatar/immagine profilo dell'utente allineato a sinistra con contorno neon verde smeraldo (indicatore di guadagno) e chip `+€ X.XX` posizionata sul punto dati.
       - Metà inferiore: appartiene ai debitori. Divisa in fasce proporzionali a quanto ogni membro deve all'utente rispetto al totale di quel giorno. Sulla sinistra, avatar dei debitori con neon accordato su tonalità di rosso e chip con importo su sfondo rosso.
     - **Caso Debito ($< 0$):**
       - Punto nella metà inferiore.
       - Metà inferiore: appartiene all'utente loggato, cerchietto avatar allineato a sinistra verso l'esterno (in basso a sinistra) con totale del debito sul punto.
       - Metà superiore: fasce proporzionali al credito che ciascun altro utente vanta verso l'utente loggato, con avatar dei creditori a sinistra e relative chip di importo.
   - **Indicatori Angoli Destri:**
     - `↑ Credito` in alto a destra, visibile **solo** quando il punto selezionato è a credito.
     - `↓ Debito` in basso a destra, visibile **solo** quando il punto selezionato è a debito.
   - **Zoom Discreto a 4 Livelli con Morphing Continuo:**
     - Livello 1: Mesi
     - Livello 2: Settimane
     - Livello 3: Giorni
     - Livello 4: Dettaglio di tutte le transazioni in sequenza
     - Cambio livello discreto azionato da gesture **Pinch-In / Pinch-Out**, ma animato con transizione di morphing fusa e continua (nessuno scatto brusco).
   - **Navigazione Orizzontale Pan/Drag:**
     - Possibilità di scorrere avanti e indietro nel tempo lungo la timeline.
   - **Viewport Continuity per Spese Passate:**
     - Se negli ultimi $n$ giorni non sono presenti nuove spese, il viewport non deve mostrare un vuoto o spingere le spese fuori vista, ma deve ancorare la visualizzazione sull'ultimo periodo attivo estendendo il valore di saldo in continuità.

---

## 3. Inferred Needs
- **Calcolo Dinamico dei Sottomembri per Data:** Per ogni giorno o transazione selezionata lungo la timeline, è necessario risalire allo stato dei singoli debiti verso/da ciascun membro del gruppo a quella precisa data, per disegnare le fasce proporzionali.
- **Gesture Multiplexing (Pinch vs Pan vs Scrub):** Servono gesture recognition distinte per consentire contemporaneamente:
  - Scrubbing a singolo tocco per selezionare la data.
  - Pan orizzontale a singolo tocco o trascinamento quando la timeline è più ampia del viewport.
  - Pinch a due dita (scalatura) per cambiare livello di zoom.
- **Performance a 60/120 FPS:** Il morphing continuo tra livelli di aggregazione (es. giorni $\to$ settimane) e il rendering delle fasce proporzionali con shader/gradienti deve essere eseguito interamente in `CustomPainter` per garantire fluidità.

---

## 4. Open Questions & Proactive Extensions
- *Proactive Extension 1:* In assenza di avatar salvati su Supabase/Google per un utente, generare un fallback chic con monogramma e gradiente basato sull'ID utente.
- *Proactive Extension 2:* Aggiungere indicatori aptici (HapticFeedback.selectionClick) quando lo zoom scatta tra un livello discreto e il successivo durante il morphing.
