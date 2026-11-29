# 04 — Domain and Data Model

## 1. Domain Entities & State Models

```
┌────────────────────────────────────────────────────────┐
│                   TimelinePointSnapshot                │
├────────────────────────────────────────────────────────┤
│ - timestamp: DateTime                                  │
│ - netBalance: double (positivo = credito, neg = debito)│
│ - memberBalances: Map<String, double>                  │
│   (ID membro -> importo dare/avere relativo all'utente)│
│ - sourceExpenseId: int? (se a livello transazione)     │
│ - label: String                                        │
└────────────────────────────────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│                    TimelineZoomLevel                   │
├────────────────────────────────────────────────────────┤
│ enum TimelineZoomLevel {                               │
│   months,                                              │
│   weeks,                                               │
│   days,                                                │
│   transactions,                                        │
│ }                                                      │
└────────────────────────────────────────────────────────┘
```

---

## 2. Dynamic Member Balance Partitioning

Per qualsiasi istante o giorno $t$ sulla timeline:
- **Net Balance Utente:**
  $$B(t) = \sum_{k \le t} \Delta_{me}(k)$$
- **Scomposizione per Membro:**
  Per ciascun membro $m \in \text{GroupMembers} \setminus \{me\}$:
  $$B_m(t) = \sum_{k \le t} \Delta_{me, m}(k)$$
  dove $\Delta_{me, m}(k)$ è l'impatto della spesa o split $k$ sul bilancio bilaterale tra l'utente loggato e il membro $m$.
  Vale sempre l'identità contabile:
  $$B(t) = \sum_{m} B_m(t)$$

### Calcolo delle Fasce Proporzionali
- Nel giorno selezionato $t^*$:
  - Se $B(t^*) > 0$ (Utente a Credito):
    - I debitori sono i membri con $B_m(t^*) > 0$ (o comunque chi contribuisce al credito netto).
    - Per ciascun debitore $m$, la quota proporzionale è:
      $$w_m = \frac{|B_m(t^*)|}{\sum_{j} |B_j(t^*)|}$$
    - Nella metà inferiore, l'area viene suddivisa in fasce di ampiezza $w_m \times \text{AltezzaMetà}$.
  - Se $B(t^*) < 0$ (Utente a Debito):
    - I creditori sono i membri verso cui l'utente ha un debito ($B_m(t^*) < 0$).
    - Ciascun creditore $m$ occupa una fascia proporzionale di ampiezza $w_m$ nella metà superiore.

---

## 3. Zoom Aggregation Logic

1. **Livello Transactions:**
   - Ogni spesa di gruppo genera un nodo esatto all'ora/minuto di registrazione.
2. **Livello Days:**
   - Raggruppamento per data solare (YYYY-MM-DD), prendendo il saldo consolidato a fine giornata (23:59:59).
3. **Livello Weeks:**
   - Raggruppamento per settimana (Lunedì–Domenica), con saldo consolidato a fine settimana.
4. **Livello Months:**
   - Raggruppamento per mese (YYYY-MM), con saldo consolidato all'ultimo giorno del mese.

---

## 4. Continuity & Fallback Viewport Model
Se $\text{now} - t_{\text{last\_expense}} > 14 \text{ giorni}$:
- Il punto terminale della timeline è impostato a $\text{now}$ con il saldo $B(t_{\text{last\_expense}})$ prolungato in orizzontale.
- Il viewport iniziale inquadra un intervallo che include sempre almeno le ultime $K$ transazioni (default: ultime 5 transazioni o ultimi 30 giorni attivi) evitando di centrare un vuoto temporale.
