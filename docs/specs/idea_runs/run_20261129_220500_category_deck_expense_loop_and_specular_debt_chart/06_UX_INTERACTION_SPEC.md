# 06 — UX Interaction Spec

## 1. Visual Hierarchy & Specular Canvas Layout

```
┌────────────────────────────────────────────────────────────────────────┐
│ [Avatar Utente] (Neon Verde Smeraldo)           [↑ CREDITO +125.00€]  │
│                                                                        │
│                                  ● [+50.00€] (Giorno Selezionato)      │
│  ──────────────────────────── Asse Zero (Y=0) ───────────────────────  │
│                                                                        │
│  [Avatar Debitore 1] ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓ [ -30.00€ ]             │
│  [Avatar Debitore 2] ▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒ [ -20.00€ ]             │
│                      (Fasce Proporzionali Debito - Tonalità Rosse)     │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Polarità Speculare e Regole di Visualizzazione

### Stato 1: Utente in Credito Netto ($> 0$)
1. **Metà Superiore (Area Utente Loggato):**
   - Sfondo: gradiente scuro OLED con sfumatura verde tenue (`#10B981` con opacità 0.08 $\to$ 0.0).
   - In alto a sinistra: avatar circolare dell'utente loggato con contorno neon brillante verde smeraldo (`#10B981`, glow blur 8px).
   - In alto a destra: badge dinamico `↑ Credito` con importo totale cumulativo del giorno.
   - Sul punto selezionato lungo la curva: cerchietto attivo bianco con alone verde e chip fluttuante `+€ X.XX` (sfondo `#10B981`).
2. **Metà Inferiore (Area Sottomembri Debitori):**
   - Sfondo: suddiviso orizzontalmente in fasce proporzionali calcolate sulle quote dovute da ciascun debitore.
   - Ciascuna fascia ha una tonalità di rosso/bordeaux differenziata (`#EF4444`, `#DC2626`, `#B91C1C`).
   - Sul bordo sinistro di ciascuna fascia: avatar circolare del debitore con contorno neon coordinato.
   - Sul lato destro o interno della fascia: chip con il debito del singolo utente `€ -YY.YY` con sfondo rosso.

---

### Stato 2: Utente in Debito Netto ($< 0$)
1. **Metà Inferiore (Area Utente Loggato):**
   - Sfondo: sfumatura ambra/rossa tenue (`#EF4444` opacità 0.08).
   - In basso a sinistra: avatar circolare dell'utente loggato con contorno neon rosso/arancio.
   - In basso a destra: badge dinamico `↓ Debito` con importo dovuto.
   - Sul punto selezionato: chip `-€ X.XX` con sfondo rosso.
2. **Metà Superiore (Area Sottomembri Creditori):**
   - Suddivisa in fasce proporzionali relative ai creditori verso cui l'utente ha un debito.
   - Avatar a sinistra dei rispettivi creditori e chip con il relativo importo.

---

## 3. Gestures & Interazioni

1. **Tap & Drag (Scrubbing Dati):**
   - Toccando o scorrendo orizzontalmente con un dito lungo la timeline, l'indicatore verticale si sposta istantaneamente sul giorno/transazione più vicino.
   - La ripartizione delle fasce e i badge si aggiornano in tempo reale al frame di tocco.
2. **Pinch-In / Pinch-Out (Zoom Discreto con Morphing):**
   - Zoom in allarga l'asse temporale passando tra i 4 livelli discreti:
     - `Mesi` $\leftrightarrow$ `Settimane` $\leftrightarrow$ `Giorni` $\leftrightarrow$ `Transazioni`.
   - Durante il gesto, la timeline non compie salti discreti bruschi ma interpola le posizioni dei punti tramite un morphing continuo.
   - Al rilascio delle dita, un'animazione con curva elastica (snap) conduce la visualizzazione al livello discreto più vicino con un leggero feedback aptico.
3. **Pan Orizzontale a Scorrimento:**
   - Quando la timeline eccede la larghezza del display (es. a livello Giorni o Transazioni), un drag con un dito a partire dal bordo o uno swipe prolungato scorre la finestra temporale avanti e indietro.

---

## 4. Banner a Tutta Larghezza (Full Width)
- In [group_debt_detail_view.dart](file:///C:/Users/Aless/Documents/Projects/Solducci/lib/views/economy/group_debt_detail_view.dart), il contenitore del grafico viene espanso a larghezza intera dello schermo (`MediaQuery.of(context).size.width`) eliminando i padding laterali della vista, per creare un effetto "Hero Finanziario" immersivo.
- Altezza del banner impostata tra 360 e 400 dp per accogliere agevolmente le due metà, gli avatar a sinistra e i badge angolari.
