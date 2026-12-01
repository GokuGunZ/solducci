import 'package:flutter/material.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/debt_simplification_service.dart';
import 'package:solducci/utils/app_image_helper.dart';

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
  State<VirtualDebtSimplificationSheet> createState() =>
      _VirtualDebtSimplificationSheetState();
}

class _VirtualDebtSimplificationSheetState
    extends State<VirtualDebtSimplificationSheet> {
  bool _isLoading = true;
  bool _isApplying = false;
  DebtSimplificationPlan? _plan;

  @override
  void initState() {
    super.initState();
    _loadSimplification();
  }

  Future<void> _loadSimplification() async {
    final plan = await DebtSimplificationService.computeSimplificationPlan(
      groupId: widget.groupId,
      fallbackExpenses: widget.expenses,
    );
    if (mounted) {
      setState(() {
        _plan = plan;
        _isLoading = false;
      });
    }
  }

  Future<void> _handleApply() async {
    final plan = _plan;
    if (plan == null || !plan.hasSimplification) return;

    setState(() => _isApplying = true);
    final error = await DebtSimplificationService.applySimplification(
      groupId: widget.groupId,
      virtualAdjustments: plan.virtualAdjustments,
    );

    if (mounted) {
      setState(() => _isApplying = false);
      Navigator.pop(context);

      final success = error == null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Saldo Debito Virtuale applicato (${plan.virtualAdjustments.length} movimenti virtuali)'
                : 'Errore durante l\'applicazione: $error',
          ),
          backgroundColor:
              success ? const Color(0xFF10B981) : const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  String _formatUserLabel(String userId, String name, String? currentUserId) {
    if (currentUserId != null && userId == currentUserId) {
      return 'Tu ($name)';
    }
    return name;
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = AuthService().currentUserId;
    final plan = _plan;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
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
                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.auto_fix_high_rounded,
                    color: Color(0xFF8B5CF6),
                    size: 22,
                  ),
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
                        'Confronto prima/dopo e riduzione dei passaggi di denaro',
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
                    child: CircularProgressIndicator(
                      color: Color(0xFF8B5CF6),
                      strokeWidth: 2,
                    ),
                  )
                : (plan == null || plan.previousPairwise.isEmpty)
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                size: 48,
                                color: Colors.white.withValues(alpha: 0.3),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Nessun debito da semplificare',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Tutti i saldi sono già in pareggio.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.white38, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 16),
                        children: [
                          // Riepilogo risparmio movimenti e totale movimentato
                          _buildComparisonSummary(plan),
                          const SizedBox(height: 18),

                          // Sezione 1: Situazione Precedente (Prima)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'SITUAZIONE ATTUALE (PRIMA)',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.white54,
                                  letterSpacing: 1.1,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Totale: ${plan.totalMovedBefore.toStringAsFixed(2)} €',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFF59E0B),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...plan.previousPairwise.map(
                            (tx) => _buildPairwiseCard(
                              tx,
                              currentUserId: currentUserId,
                              accentColor: const Color(0xFFF59E0B),
                              isPrevious: true,
                            ),
                          ),

                          const SizedBox(height: 18),

                          // Sezione 2: Dopo Semplificazione (Risultato)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'DOPO SEMPLIFICAZIONE (RISULTATO)',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF10B981),
                                  letterSpacing: 1.1,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Totale: ${plan.totalMovedAfter.toStringAsFixed(2)} €',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF10B981),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (plan.simplifiedPairwise.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: 0.3),
                                ),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.check_circle_rounded,
                                      color: Color(0xFF10B981), size: 18),
                                  SizedBox(width: 10),
                                  Text(
                                    'Tutti i debiti si annullano a vicenda!',
                                    style: TextStyle(
                                      color: Color(0xFF10B981),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...plan.simplifiedPairwise.map(
                              (tx) => _buildPairwiseCard(
                                tx,
                                currentUserId: currentUserId,
                                accentColor: const Color(0xFF10B981),
                                isPrevious: false,
                              ),
                            ),

                          if (!plan.hasSimplification) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.info_outline_rounded,
                                      color: Colors.white54, size: 18),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'I saldi sono già ottimizzati al minimo: nessuna catena di debito da semplificare.',
                                      style: TextStyle(
                                          color: Colors.white60, fontSize: 11.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
          ),

          // Bottom Action
          if (!_isLoading && plan != null && plan.hasSimplification)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: ElevatedButton.icon(
                onPressed: _isApplying ? null : _handleApply,
                icon: _isApplying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded,
                        color: Colors.white, size: 20),
                label: Text(
                  _isApplying
                      ? 'Applicazione in corso...'
                      : 'Applica Semplificazione Virtuale',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF8B5CF6),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  elevation: 0,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildComparisonSummary(DebtSimplificationPlan plan) {
    final savedAmount = (plan.totalMovedBefore - plan.totalMovedAfter)
        .clamp(0.0, double.infinity);
    final beforeCount = plan.previousPairwise.length;
    final afterCount = plan.simplifiedPairwise.length;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF8B5CF6).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          const Icon(Icons.compare_arrows_rounded,
              color: Color(0xFF8B5CF6), size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$beforeCount ${beforeCount == 1 ? 'movimento' : 'movimenti'} → $afterCount ${afterCount == 1 ? 'movimento' : 'movimenti'}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  savedAmount > 0.01
                      ? 'Denaro movimentato ridotto di ${savedAmount.toStringAsFixed(2)} €'
                      : 'Verifica il riepilogo bilaterale prima e dopo',
                  style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPairwiseCard(
    SimplifiedDebtTransaction tx, {
    required String? currentUserId,
    required Color accentColor,
    required bool isPrevious,
  }) {
    final fromLabel =
        _formatUserLabel(tx.fromUserId, tx.fromUserName, currentUserId);
    final toLabel = _formatUserLabel(tx.toUserId, tx.toUserName, currentUserId);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isPrevious ? const Color(0xFF18181D) : const Color(0xFF1C1C22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isPrevious
              ? Colors.white.withValues(alpha: 0.06)
              : accentColor.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          // Debitore (chi deve dare)
          Builder(
            builder: (context) {
              final fromImg = AppImageHelper.getImageProvider(tx.fromAvatarUrl);
              return CircleAvatar(
                radius: 14,
                backgroundColor: const Color(0xFFEF4444).withValues(alpha: 0.2),
                backgroundImage: fromImg,
                child: fromImg == null
                    ? Text(
                        tx.fromUserName.isNotEmpty
                            ? tx.fromUserName[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                          color: Color(0xFFEF4444),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : null,
              );
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              fromLabel,
              style: TextStyle(
                color: isPrevious ? Colors.white70 : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          // Freccia e importo
          Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accentColor.withValues(alpha: 0.35)),
                ),
                child: Text(
                  '${tx.amount.toStringAsFixed(2)} €',
                  style: TextStyle(
                    color: accentColor,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              const Icon(Icons.arrow_forward_rounded,
                  color: Colors.white38, size: 13),
            ],
          ),

          // Creditore (chi riceve)
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              toLabel,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: isPrevious ? Colors.white70 : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Builder(
            builder: (context) {
              final toImg = AppImageHelper.getImageProvider(tx.toAvatarUrl);
              return CircleAvatar(
                radius: 14,
                backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.2),
                backgroundImage: toImg,
                child: toImg == null
                    ? Text(
                        tx.toUserName.isNotEmpty
                            ? tx.toUserName[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                          color: Color(0xFF10B981),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : null,
              );
            },
          ),
        ],
      ),
    );
  }
}
