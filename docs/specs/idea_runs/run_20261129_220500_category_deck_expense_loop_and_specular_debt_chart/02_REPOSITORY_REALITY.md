# 02 — Repository Reality

## 1. Environment & Branch State
- **Workspace:** `C:\Users\Aless\Documents\Projects\Solducci`
- **Active Git Branch:** `test`
- **Current HEAD Commit:** `c502378c171cb166318c678ee08ea5b52f95dbad` (`fix(economy): resolve missing Tipologia import and fix unclosed InkWell in group_debts_section`)
- **Remote Tracking:** Fully aligned with `origin/test`
- **Flutter Framework Version:** Flutter 3.38.5 / Dart 3.10.4 (Local development SDK); Flutter 3.24.5 pinned in CI pipeline ([build_test_apk.yaml](file:///C:/Users/Aless/Documents/Projects/Solducci/.github/workflows/build_test_apk.yaml)).

---

## 2. Codebase Inspection & Root Cause Analysis

### A. Bug Categorie Nascoste / Transazioni Vecchie Omesse
- **File:** `lib/widgets/economy/category_breakdown_deck.dart` (lines 19–26)
- **Concrete Code Inspection:**
  ```dart
  final now = DateTime.now();
  final monthExpenses = expenses
      .where((e) => e.date.year == now.year && e.date.month == now.month)
      .toList();

  if (monthExpenses.isEmpty) {
    return const SizedBox.shrink();
  }
  ```
- **Conferma Causale:**
  Il widget filtra rigido su `now.year && now.month`. In un gruppo in cui non c'erano spese registrate nel mese corrente, `monthExpenses` risultava vuoto e il widget collassava in `SizedBox.shrink()` rendendo la riga invisibile. Quando l'utente ha inserito una spesa per "cibo" datata oggi, solo quella è rientrata nel filtro del mese corrente.
- **Risoluzione Richiesta:**
  Nel contesto di gruppo, la ripartizione per categoria non deve essere limitata rigidamente al mese corrente ma deve calcolare lo storico rilevante (oppure estendersi a tutte le spese del gruppo o permettere selezione periodo), mantenendo sempre visibili le categorie popolate.

### B. Bug Loop Riaggiornamento in Lista Spese
- **File:** `lib/views/expense_list.dart` (lines 143–169)
- **Concrete Code Inspection:**
  ```dart
  body: StreamBuilder<List<Expense>>(
    stream: _expenseService.stream,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return Center(child: CircularProgressIndicator(color: primaryColor, strokeWidth: 2));
      }
      ...
      // Calcolo ottimizzato saldi debito in background
      if (filteredExpenses.isNotEmpty && _balances.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          try {
            final bulk = await _expenseService.calculateBulkUserBalances(filteredExpenses);
            if (mounted) setState(() => _balances = bulk);
          } catch (_) {}
        });
      }
  ```
- **Conferma Causale:**
  1. Se `calculateBulkUserBalances` restituisce una mappa vuota `{}` (es. per spese senza split o debiti già azzerati), `_balances` rimane vuota (`_balances.isEmpty == true`).
  2. Ad ogni frame di build riattivato da `setState(() => _balances = bulk)`, la condizione `_balances.isEmpty` è di nuovo vera, rischedulando `addPostFrameCallback` all'infinito.
  3. Inoltre, ogni volta che lo stream emette un evento o un reload temporaneo, `snapshot.connectionState == ConnectionState.waiting` mostrava `CircularProgressIndicator` a centro pagina anche se la lista era già precedentemente popolata.

### C. Architettura Attuale del Grafico Debiti
- **File Esistenti:**
  - `lib/views/economy/group_debt_detail_view.dart`: Contenitore della pagina con AppBar, `GroupDebtsSection(isDetailMode: true)` e `ObservableDebtTimelineChart`.
  - `lib/widgets/economy/observable_debt_timeline_chart.dart`: Implementazione con `CustomPainter`, $Y=0$ centrato verticalmente a metà altezza, tap scrubbing e card fluttuante.
- **Limitazioni Attuali rispetto all'Intento:**
  1. Il grafico ha un'altezza fissa (260dp) racchiusa in un container con padding, anziché essere un banner immersivo edge-to-edge a tutta larghezza schermo.
  2. Non possiede la suddivisione speculare proprietaria con fasce proporzionali dei debitori/creditori nella metà opposta.
  3. Non possiede i marker avatar con contorno neon verde/rosso e chip posizionate direttamente sui punti e sulle fasce.
  4. La navigazione temporale è limitata a uno scrubber su coordinate fisse, senza supporto per zoom discreto (Mesi, Settimane, Giorni, Transazioni singole) né pan orizzontale o morphing continuo.

---

## 3. Conclusione Analitica
Le cause dei bug sono circoscritte e direttamente verificabili nel codice sorgente. La nuova specifica del grafico richiede un'evoluzione architetturale del `CustomPainter` e della gestione degli eventi touch (GestureDetector con pinch e drag).
