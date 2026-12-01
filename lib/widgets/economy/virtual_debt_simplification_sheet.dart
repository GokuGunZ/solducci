import 'package:flutter/material.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/service/debt_simplification_service.dart';

class VirtualDebtSimplificationSheet extends StatefulWidget {
  final String groupId;
  final List<Expense> expenses;

  const VirtualDebtSimplificationSheet({
    super.key,
    required this.groupId,
    required this.expenses,
  });

  static Future<void> show(
    BuildContext context, {
    required String groupId,
    required List<Expense> expenses,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => VirtualDebtSimplificationSheet(
        groupId: groupId,
        expenses: expenses,
      ),
    );
  }

  @override
  State<VirtualDebtSimplificationSheet> createState() => _VirtualDebtSimplificationSheetState();
}

class _VirtualDebtSimplificationSheetState extends State<VirtualDebtSimplificationSheet> {
  bool _isLoading = true;
  bool _isApplying = false;
  List<SimplifiedDebtTransaction> _transactions = [];

  @override
  void initState() {
    super.initState();
    _loadSimplification();
  }

  Future<void> _loadSimplification() async {
    final txs = await DebtSimplificationService.computeSimplification(
      groupId: widget.groupId,
      expenses: widget.expenses,
    );
    if (mounted) {
      setState(() {
        _transactions = txs;
        _isLoading = false;
      });
    }
  }

  Future<void> _handleApply() async {
    if (_transactions.isEmpty) return;

    setState(() => _isApplying = true);
    final success = await DebtSimplificationService.applySimplification(
      groupId: widget.groupId,
      transactions: _transactions,
    );

    if (mounted) {
      setState(() => _isApplying = false);
      Navigator.pop(context);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Saldo Debito Virtuale applicato (${_transactions.length} transazioni create)'
                : 'Errore durante l\'applicazione del saldo virtuale',
          ),
          backgroundColor: success ? const Color(0xFF10B981) : const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF141418),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withOpacity(0.18),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.auto_fix_high_rounded, color: Color(0xFF8B5CF6), size: 22),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Semplifica Debiti Virtualmente',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Minimizza il numero di pagamenti diretti tra membri',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1, color: Colors.white10),

          // Content
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFF8B5CF6), strokeWidth: 2),
                  )
                : _transactions.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle_outline_rounded, size: 48, color: Colors.white.withOpacity(0.3)),
                              const SizedBox(height: 12),
                              const Text(
                                'Nessun debito da semplificare',
                                style: TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Tutti i saldi sono già in pareggio o minimizzati.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white38, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF8B5CF6).withOpacity(0.1),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFF8B5CF6).withOpacity(0.25)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.info_outline_rounded, color: Color(0xFF8B5CF6), size: 18),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Applicando la semplificazione, le catene di debito incrociate vengono risolte con sole ${_transactions.length} transazioni dirette.',
                                    style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.3),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'MOVIMENTI SEMPLIFICATI PROPOSTI',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: Colors.white38,
                              letterSpacing: 1.1,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ..._transactions.map((tx) => _buildTransactionCard(tx)),
                        ],
                      ),
          ),

          // Bottom Action
          if (!_isLoading && _transactions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: ElevatedButton.icon(
                onPressed: _isApplying ? null : _handleApply,
                icon: _isApplying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_rounded, color: Colors.white, size: 20),
                label: Text(
                  _isApplying ? 'Applicazione in corso...' : 'Applica Semplificazione Virtuale',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF8B5CF6),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 0,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTransactionCard(SimplifiedDebtTransaction tx) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C22),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Row(
        children: [
          // Debitore
          CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFEF4444).withOpacity(0.2),
            backgroundImage: (tx.fromAvatarUrl != null && tx.fromAvatarUrl!.isNotEmpty)
                ? NetworkImage(tx.fromAvatarUrl!)
                : null,
            child: (tx.fromAvatarUrl == null || tx.fromAvatarUrl!.isEmpty)
                ? Text(
                    tx.fromUserName.isNotEmpty ? tx.fromUserName[0].toUpperCase() : '?',
                    style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12, fontWeight: FontWeight.bold),
                  )
                : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tx.fromUserName,
              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          // Freccia e importo
          Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF10B981).withOpacity(0.3)),
                ),
                child: Text(
                  '${tx.amount.toStringAsFixed(2)} €',
                  style: const TextStyle(
                    color: Color(0xFF10B981),
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              const Icon(Icons.arrow_forward_rounded, color: Colors.white38, size: 14),
            ],
          ),

          // Creditore
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tx.toUserName,
              textAlign: TextAlign.end,
              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFF10B981).withOpacity(0.2),
            backgroundImage: (tx.toAvatarUrl != null && tx.toAvatarUrl!.isNotEmpty)
                ? NetworkImage(tx.toAvatarUrl!)
                : null,
            child: (tx.toAvatarUrl == null || tx.toAvatarUrl!.isEmpty)
                ? Text(
                    tx.toUserName.isNotEmpty ? tx.toUserName[0].toUpperCase() : '?',
                    style: const TextStyle(color: Color(0xFF10B981), fontSize: 12, fontWeight: FontWeight.bold),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}
