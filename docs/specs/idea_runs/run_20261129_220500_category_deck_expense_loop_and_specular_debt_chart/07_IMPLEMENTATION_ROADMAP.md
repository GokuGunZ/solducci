# 07 — Implementation Roadmap

## 1. Milestones Overview

```
Milestone 1: Bug Fix Categorie Nascoste & Loop Lista Spese (P0)
   │
   ▼
Milestone 2: Motore di Calcolo Bilanci Bilaterali Storici (P1)
   │
   ▼
Milestone 3: CustomPainter Timeline Speculare & Fasce Membri (P1)
   │
   ▼
Milestone 4: Zoom a 4 Livelli con Morphing Continuo & Pan Orizzontale (P2)
   │
   ▼
Milestone 5: Banner Full-Width, Fallback Storico & Integrazione View (P2)
```

---

## 2. Milestone Details

### Milestone 1: Bug Fix Categorie Nascoste & Loop Lista Spese (P0)
- **Obiettivo:** Risolvere immediatamente i due bug bloccanti.
- **File Coinvolti:**
  - `lib/widgets/economy/category_breakdown_deck.dart`: Rimuovere il filtro rigido sul mese solare; calcolare le categorie su tutte le spese fornite o sull'ultimo periodo attivo se presenti.
  - `lib/views/expense_list.dart`: Proteggere il calcolo saldi con flag `_isCalculatingBalances` e chiave di memoization; evitare spinner a centro pagina quando i dati sono già disponibili nello stream snapshot.
- **Test:** Unit test sul deck categorie e test di stabilità di `expense_list`.

### Milestone 2: Motore di Calcolo Bilanci Bilaterali Storici (P1)
- **Obiettivo:** Creare il modello e i calcoli per determinare lo split debito/credito verso ogni singolo membro del gruppo per ciascun giorno/transazione lungo la timeline.
- **File Coinvolti:**
  - `lib/models/timeline_member_balance.dart` (Nuovo)
  - `lib/service/expense_service_cached.dart` o helper dedicato: Metodo per ricostruire i debiti cumulativi bilaterali a qualsiasi timestamp $t$.

### Milestone 3: CustomPainter Timeline Speculare & Fasce Membri (P1)
- **Obiettivo:** Ridisegnare il `CustomPainter` per supportare la polarità speculare:
  - Asse zero al centro.
  - Metà utente con avatar e alone neon verde (credito) o rosso (debito).
  - Metà opposta suddivisa in fasce orizzontali/verticali proporzionali per debitore/creditore, con avatar a sinistra e chip con importo.
  - Badge angolari destri `↑ Credito` / `↓ Debito`.
- **File Coinvolti:**
  - `lib/widgets/economy/observable_debt_timeline_chart.dart`

### Milestone 4: Zoom a 4 Livelli con Morphing Continuo & Pan Orizzontale (P2)
- **Obiettivo:** Introdurre i livelli `months`, `weeks`, `days`, `transactions` azionati da pinch-in/pinch-out con interpolazione continua (morphing) e pan orizzontale.
- **File Coinvolti:**
  - `lib/widgets/economy/observable_debt_timeline_chart.dart`

### Milestone 5: Banner Full-Width, Fallback Storico & Integrazione View (P2)
- **Obiettivo:** Integrare il nuovo banner a tutta larghezza (senza padding esterni) in `group_debt_detail_view.dart`, implementare la logica di fallback per spese passate (estensione orizzontale del saldo a oggi se inattivo da $>14$ giorni) e test visivi.
- **File Coinvolti:**
  - `lib/views/economy/group_debt_detail_view.dart`
  - `test/widgets/specular_debt_timeline_chart_test.dart`
