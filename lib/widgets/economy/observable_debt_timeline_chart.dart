import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/group.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/expense_service.dart';
import 'package:solducci/service/group_service_cached.dart';
import 'package:solducci/service/profile_service_cached.dart';
import 'package:solducci/utils/app_image_helper.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Livelli di zoom discreti della timeline
enum TimelineZoomLevel {
  months('Mesi'),
  weeks('Settimane'),
  days('Giorni'),
  transactions('Transazioni');

  final String label;
  const TimelineZoomLevel(this.label);
}

/// Dati bilaterali del singolo membro a un punto temporale
class MemberBilateralShare {
  final String userId;
  final String displayName;
  final String? avatarUrl;
  final double amount; // > 0: deve all'utente (debitore), < 0: l'utente deve a lui (creditore)
  final double weight; // Proporzione rispetto al totale della polarità (0..1)

  const MemberBilateralShare({
    required this.userId,
    required this.displayName,
    this.avatarUrl,
    required this.amount,
    required this.weight,
  });
}

/// Snapshot del saldo a un dato punto della timeline
class ObservableDebtTimelinePoint {
  final DateTime date;
  final double netBalance; // > 0: credito, < 0: debito, 0: pareggio
  final Map<String, double> memberBalances; // Debiti/crediti bilaterali per utente
  final List<MemberBilateralShare> memberShares; // Quote combinate
  final List<MemberBilateralShare> creditorShares; // Quote creditori (metà superiore)
  final List<MemberBilateralShare> debtorShares; // Quote debitori (metà inferiore)
  final List<Expense> dayExpenses;
  final String label;

  const ObservableDebtTimelinePoint({
    required this.date,
    required this.netBalance,
    this.memberBalances = const {},
    this.memberShares = const [],
    this.creditorShares = const [],
    this.debtorShares = const [],
    required this.dayExpenses,
    this.label = '',
  });

  bool get isCredit => netBalance > 0.001;
  bool get isDebt => netBalance < -0.001;
  bool get isSettled => netBalance.abs() <= 0.001;
}

class ObservableDebtTimelineChart extends StatefulWidget {
  final List<Expense> expenses;
  final String? groupId;

  const ObservableDebtTimelineChart({
    super.key,
    required this.expenses,
    this.groupId,
  });

  @override
  State<ObservableDebtTimelineChart> createState() => _ObservableDebtTimelineChartState();
}

class _ObservableDebtTimelineChartState extends State<ObservableDebtTimelineChart>
    with SingleTickerProviderStateMixin {
  TimelineZoomLevel _zoomLevel = TimelineZoomLevel.days;

  // Cache dei punti per ciascun livello di zoom
  final Map<TimelineZoomLevel, List<ObservableDebtTimelinePoint>> _zoomPoints = {};

  List<ObservableDebtTimelinePoint> _currentPoints = [];

  List<GroupMember> _groupMembers = [];
  bool _isLoading = true;
  int? _selectedIndex;

  // Morphing animation
  late AnimationController _morphController;
  late Animation<double> _morphAnimation;

  // Vertical Zoom Carousel
  bool _isZoomCarouselOpen = false;
  late FixedExtentScrollController _zoomWheelController;
  bool _isAnimatingZoomWheel = false;

  @override
  void initState() {
    super.initState();
    _zoomWheelController = FixedExtentScrollController(initialItem: _zoomLevel.index);
    _morphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _morphAnimation = CurvedAnimation(
      parent: _morphController,
      curve: Curves.easeInOutCubic,
    );
    _loadGroupAndCompute();
  }

  @override
  void didUpdateWidget(covariant ObservableDebtTimelineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expenses != widget.expenses || oldWidget.groupId != widget.groupId) {
      _loadGroupAndCompute();
    }
  }

  @override
  void dispose() {
    _zoomWheelController.dispose();
    _morphController.dispose();
    super.dispose();
  }

  Future<void> _loadGroupAndCompute() async {
    final currentUserId = AuthService().currentUserId;
    if (currentUserId == null || widget.expenses.isEmpty) {
      if (mounted) {
        setState(() {
          _currentPoints = [];
          _isLoading = false;
        });
      }
      return;
    }

    try {
      if (widget.groupId != null) {
        _groupMembers = await GroupServiceCached().getGroupMembers(widget.groupId!);
      }

      // Precarica gli split salvati da database per la massima coerenza con i saldi reali
      final splitsByExpense = <int, List<Map<String, dynamic>>>{};
      try {
        final expenseIds = widget.expenses.map((e) => e.id).toList();
        if (expenseIds.isNotEmpty) {
          final res = await Supabase.instance.client
              .from('expense_splits')
              .select('expense_id, user_id, amount, is_paid')
              .inFilter('expense_id', expenseIds);
          for (final row in res as List) {
            final expId = (row['expense_id'] as num).toInt();
            splitsByExpense.putIfAbsent(expId, () => []).add(Map<String, dynamic>.from(row));
          }
        }
      } catch (e) {
        debugPrint('[ObservableDebtTimelineChart] Fallback calculateSplits locale: $e');
      }

      _buildAllZoomLevels(currentUserId, splitsByExpense);

      if (mounted) {
        setState(() {
          _currentPoints = _zoomPoints[_zoomLevel] ?? [];
          _selectedIndex = _currentPoints.isNotEmpty ? _currentPoints.length - 1 : null;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[ObservableDebtTimelineChart] Error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _buildAllZoomLevels(
    String currentUserId,
    Map<int, List<Map<String, dynamic>>> splitsByExpense,
  ) {
    _zoomPoints.clear();

    // 1. Ordina le spese in ordine cronologico crescente
    final chronological = List<Expense>.from(widget.expenses)
      ..sort((a, b) => a.date.compareTo(b.date));

    // Mappa identità membri
    final memberMap = <String, GroupMember>{
      for (final m in _groupMembers) m.userId: m,
    };

    // 2. Calcola i bilanci bilaterali progressivi
    final runningMemberBalances = <String, double>{
      for (final m in _groupMembers)
        if (m.userId != currentUserId) m.userId: 0.0,
    };

    // Mappatura per ogni spesa cronologica
    final transactionPoints = <ObservableDebtTimelinePoint>[];
    final expensesByDay = <String, List<Expense>>{};
    final dateByDay = <String, DateTime>{};

    for (final exp in chronological) {
      final String? rawPaidBy = exp.paidBy ?? exp.userId;
      if (rawPaidBy == null || rawPaidBy.isEmpty) continue;
      final String paidBy = rawPaidBy;

      final expenseSplits = splitsByExpense[exp.id];
      final splits = (expenseSplits != null && expenseSplits.isNotEmpty)
          ? expenseSplits
          : ExpenseService.calculateSplits(
              expenseId: exp.id,
              expense: exp,
              members: _groupMembers,
            );

      for (final split in splits) {
        final splitUserId = split['user_id'] as String;
        final splitAmount = (split['amount'] as num).toDouble();
        final isPaid = split['is_paid'] as bool? ?? (splitUserId == paidBy);

        // Se è la quota del pagatore stesso, skip
        if (splitUserId == paidBy || (isPaid && splitUserId == paidBy)) continue;

        if (paidBy == currentUserId && splitUserId != currentUserId) {
          // L'utente corrente ha anticipato per splitUserId -> credito verso splitUserId
          runningMemberBalances[splitUserId] =
              (runningMemberBalances[splitUserId] ?? 0.0) + splitAmount;
        } else if (paidBy != currentUserId && splitUserId == currentUserId) {
          // paidBy ha anticipato per l'utente corrente -> debito verso paidBy
          runningMemberBalances[paidBy] =
              (runningMemberBalances[paidBy] ?? 0.0) - splitAmount;
        }
      }

      final netBalance = runningMemberBalances.values.fold(0.0, (s, b) => s + b);
      final (creditors, debtors) = _buildBilateralShares(runningMemberBalances, memberMap);

      transactionPoints.add(ObservableDebtTimelinePoint(
        date: exp.date,
        netBalance: netBalance,
        memberBalances: Map.from(runningMemberBalances),
        memberShares: [...creditors, ...debtors],
        creditorShares: creditors,
        debtorShares: debtors,
        dayExpenses: [exp],
        label: exp.description,
      ));

      final dayKey = DateFormat('yyyy-MM-dd').format(exp.date);
      expensesByDay.putIfAbsent(dayKey, () => []).add(exp);
      dateByDay.putIfAbsent(dayKey, () => DateTime(exp.date.year, exp.date.month, exp.date.day));
    }

    _zoomPoints[TimelineZoomLevel.transactions] = transactionPoints;

    // 3. Costruisci il livello GIORNI (aggregazione a fine giornata)
    final dayPoints = <ObservableDebtTimelinePoint>[];

    for (final entry in expensesByDay.entries) {
      final date = dateByDay[entry.key]!;
      final dayExpenses = entry.value;

      // Recupera l'ultimo snapshot del giorno
      final lastPoint = transactionPoints.lastWhere(
        (p) => DateFormat('yyyy-MM-dd').format(p.date) == entry.key,
      );

      dayPoints.add(ObservableDebtTimelinePoint(
        date: date,
        netBalance: lastPoint.netBalance,
        memberBalances: Map.from(lastPoint.memberBalances),
        memberShares: lastPoint.memberShares,
        creditorShares: lastPoint.creditorShares,
        debtorShares: lastPoint.debtorShares,
        dayExpenses: dayExpenses,
        label: DateFormat('dd MMM').format(date),
      ));
    }

    // Continuità temporale: se non ci sono nuove spese negli ultimi 14 giorni, estendiamo a oggi
    final today = DateTime.now();
    final todayTrunc = DateTime(today.year, today.month, today.day);
    if (dayPoints.isNotEmpty && dayPoints.last.date.isBefore(todayTrunc)) {
      final last = dayPoints.last;
      dayPoints.add(ObservableDebtTimelinePoint(
        date: todayTrunc,
        netBalance: last.netBalance,
        memberBalances: Map.from(last.memberBalances),
        memberShares: last.memberShares,
        creditorShares: last.creditorShares,
        debtorShares: last.debtorShares,
        dayExpenses: const [],
        label: 'Oggi',
      ));
    }

    _zoomPoints[TimelineZoomLevel.days] = dayPoints;

    // 4. Costruisci il livello SETTIMANE
    final weekPoints = <ObservableDebtTimelinePoint>[];
    final weeksMap = <String, ObservableDebtTimelinePoint>{};

    for (final p in dayPoints) {
      final weekKey = '${p.date.year}-W${((p.date.difference(DateTime(p.date.year, 1, 1)).inDays) / 7).ceil()}';
      weeksMap[weekKey] = p;
    }
    weekPoints.addAll(weeksMap.values);
    _zoomPoints[TimelineZoomLevel.weeks] = weekPoints;

    // 5. Costruisci il livello MESI
    final monthPoints = <ObservableDebtTimelinePoint>[];
    final monthsMap = <String, ObservableDebtTimelinePoint>{};

    for (final p in dayPoints) {
      final monthKey = DateFormat('yyyy-MM').format(p.date);
      monthsMap[monthKey] = p;
    }
    monthPoints.addAll(monthsMap.values);
    _zoomPoints[TimelineZoomLevel.months] = monthPoints;
  }

  (List<MemberBilateralShare>, List<MemberBilateralShare>) _buildBilateralShares(
    Map<String, double> memberBalances,
    Map<String, GroupMember> memberMap,
  ) {
    final creditors = <MemberBilateralShare>[];
    final debtors = <MemberBilateralShare>[];

    // 1. Chi ha credito nei nostri confronti (runningMemberBalances < -0.001 -> l'utente deve a lui) -> Metà superiore
    final credEntries = memberBalances.entries.where((e) => e.value < -0.001).toList();
    final totalCred = credEntries.fold(0.0, (s, e) => s + e.value.abs());

    for (final c in credEntries) {
      final member = memberMap[c.key];
      final name = member?.nickname ?? member?.email?.split('@').first ?? 'Membro';
      final weight = totalCred > 0 ? c.value.abs() / totalCred : 0.0;
      creditors.add(MemberBilateralShare(
        userId: c.key,
        displayName: name,
        avatarUrl: member?.avatarUrl ?? ProfileServiceCached().getAvatarUrl(c.key),
        amount: c.value, // negativo: credito dell'altro verso di noi
        weight: weight,
      ));
    }
    creditors.sort((a, b) => b.amount.abs().compareTo(a.amount.abs()));

    // 2. Chi ha debito nei nostri confronti (runningMemberBalances > 0.001 -> lui deve all'utente) -> Metà inferiore
    final debEntries = memberBalances.entries.where((e) => e.value > 0.001).toList();
    final totalDeb = debEntries.fold(0.0, (s, e) => s + e.value);

    for (final d in debEntries) {
      final member = memberMap[d.key];
      final name = member?.nickname ?? member?.email?.split('@').first ?? 'Membro';
      final weight = totalDeb > 0 ? d.value / totalDeb : 0.0;
      debtors.add(MemberBilateralShare(
        userId: d.key,
        displayName: name,
        avatarUrl: member?.avatarUrl ?? ProfileServiceCached().getAvatarUrl(d.key),
        amount: d.value, // positivo: debito verso di noi
        weight: weight,
      ));
    }
    debtors.sort((a, b) => b.amount.compareTo(a.amount));

    return (creditors, debtors);
  }

  void _switchZoom(TimelineZoomLevel newLevel, {bool animateWheel = true}) {
    if (_zoomLevel == newLevel) return;

    HapticFeedback.selectionClick();
    final nextPoints = _zoomPoints[newLevel] ?? [];

    setState(() {
      _zoomLevel = newLevel;
      _currentPoints = nextPoints;
      _selectedIndex = nextPoints.isNotEmpty ? nextPoints.length - 1 : null;
    });

    _morphController.forward(from: 0.0);

    if (animateWheel && _zoomWheelController.hasClients) {
      _isAnimatingZoomWheel = true;
      _zoomWheelController
          .animateToItem(
            newLevel.index,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
        if (mounted) {
          _isAnimatingZoomWheel = false;
        }
      });
    }
  }

  bool _zoomTriggeredInGesture = false;

  void _handleScaleStart(ScaleStartDetails details) {
    _zoomTriggeredInGesture = false;
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _zoomTriggeredInGesture = false;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details, double width) {
    if (details.pointerCount >= 2) {
      if (_zoomTriggeredInGesture) return;
      final scale = details.scale;
      if (scale > 1.25) {
        _zoomTriggeredInGesture = true;
        if (_zoomLevel == TimelineZoomLevel.months) {
          _switchZoom(TimelineZoomLevel.weeks);
        } else if (_zoomLevel == TimelineZoomLevel.weeks) {
          _switchZoom(TimelineZoomLevel.days);
        } else if (_zoomLevel == TimelineZoomLevel.days) {
          _switchZoom(TimelineZoomLevel.transactions);
        }
      } else if (scale < 0.80) {
        _zoomTriggeredInGesture = true;
        if (_zoomLevel == TimelineZoomLevel.transactions) {
          _switchZoom(TimelineZoomLevel.days);
        } else if (_zoomLevel == TimelineZoomLevel.days) {
          _switchZoom(TimelineZoomLevel.weeks);
        } else if (_zoomLevel == TimelineZoomLevel.weeks) {
          _switchZoom(TimelineZoomLevel.months);
        }
      }
    } else {
      // 1 dito: Pan o Scrubbing puntuale
      if (_currentPoints.length < 2 || width <= 0) return;
      final step = width / (_currentPoints.length - 1);
      final index = (details.localFocalPoint.dx / step).round().clamp(0, _currentPoints.length - 1);
      if (_selectedIndex != index) {
        HapticFeedback.selectionClick();
        setState(() {
          _selectedIndex = index;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        height: 240,
        alignment: Alignment.center,
        child: const CircularProgressIndicator(color: Color(0xFF10B981), strokeWidth: 2),
      );
    }

    if (_currentPoints.isEmpty) {
      return Container(
        height: 180,
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF141418),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white10),
        ),
        alignment: Alignment.center,
        child: const Text(
          'Nessuna spesa sufficiente per visualizzare la cronologia del debito.',
          style: TextStyle(color: Colors.white54, fontSize: 13),
        ),
      );
    }

    final selectedPoint = (_selectedIndex != null && _selectedIndex! < _currentPoints.length)
        ? _currentPoints[_selectedIndex!]
        : _currentPoints.last;

    final isCredit = selectedPoint.isCredit;
    final isDebt = selectedPoint.isDebt;

    // Profilo utente corrente
    final currentUser = Supabase.instance.client.auth.currentUser;
    final currentMember = currentUser != null
        ? _groupMembers.where((m) => m.userId == currentUser.id).firstOrNull
        : null;
    final currentUserName = currentMember?.nickname ??
        currentUser?.userMetadata?['full_name'] as String? ??
        currentUser?.email?.split('@').first ??
        'Tu';
    final currentUserAvatar = (currentUser != null
            ? (ProfileServiceCached().getAvatarUrl(currentUser.id) ??
                currentMember?.avatarUrl)
            : null) ??
        currentUser?.userMetadata?['avatar_url'] as String?;

    const bannerHeight = 380.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Intestazione grafico
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Icon(Icons.auto_graph_rounded, size: 18, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text(
                'Andamento Debito & Credito',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ],
          ),
        ),

        // Banner a tutta ampiezza dello schermo (Full-Width Edge-to-Edge)
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final stepX = _currentPoints.length > 1 ? width / (_currentPoints.length - 1) : width;
            final selectedX = (_selectedIndex ?? 0) * stepX;

            return GestureDetector(
              onTap: () {
                if (_isZoomCarouselOpen) {
                  setState(() => _isZoomCarouselOpen = false);
                }
              },
              onScaleStart: _handleScaleStart,
              onScaleUpdate: (d) => _handleScaleUpdate(d, width),
              onScaleEnd: _handleScaleEnd,
              child: Container(
                width: width,
                height: bannerHeight,
                color: const Color(0xFF09090B),
                child: Stack(
                  children: [
                    // 1. Canvas Speculare: Asse Y=0, fasce proporzionali membri e step curve
                    AnimatedBuilder(
                      animation: _morphAnimation,
                      builder: (context, _) {
                        return CustomPaint(
                          size: Size(width, bannerHeight),
                          painter: _SpecularTimelinePainter(
                            points: _currentPoints,
                            selectedIndex: _selectedIndex,
                            selectedPoint: selectedPoint,
                            morphProgress: _morphAnimation.value,
                          ),
                        );
                      },
                    ),

                    // 2. Metà Superiore: Avatar Utente Loggato (se in Credito) & Badge Angolo Destro
                    if (isCredit) ...[
                      // Avatar Utente (Top-Left, Neon Verde)
                      Positioned(
                        top: 14,
                        left: 14,
                        child: _buildAvatarWithNeon(
                          imageUrl: currentUserAvatar,
                          name: currentUserName,
                          neonColor: const Color(0xFF10B981),
                          subtitle: 'In Credito',
                          isPositive: true,
                        ),
                      ),
                      // Badge Angolo Destro Superiore (FrecciaSu Credito)
                      Positioned(
                        top: 14,
                        right: 14,
                        child: _buildCornerBadge(
                          icon: Icons.arrow_upward_rounded,
                          title: 'CREDITO',
                          amount: selectedPoint.netBalance,
                          color: const Color(0xFF10B981),
                        ),
                      ),
                    ],

                    // 3. Metà Inferiore: Avatar Utente Loggato (se in Debito) & Badge Angolo Destro
                    if (isDebt) ...[
                      // Avatar Utente (Bottom-Left, Neon Rosso)
                      Positioned(
                        bottom: 14,
                        left: 14,
                        child: _buildAvatarWithNeon(
                          imageUrl: currentUserAvatar,
                          name: currentUserName,
                          neonColor: const Color(0xFFEF4444),
                          subtitle: 'In Debito',
                          isPositive: false,
                        ),
                      ),
                      // Badge Angolo Destro Inferiore (sopra al selettore zoom fisso)
                      Positioned(
                        bottom: 48,
                        right: 14,
                        child: _buildCornerBadge(
                          icon: Icons.arrow_downward_rounded,
                          title: 'DEBITO',
                          amount: selectedPoint.netBalance.abs(),
                          color: const Color(0xFFEF4444),
                        ),
                      ),
                    ],

                    // 4. Se in Pareggio esatto (Net balance = 0)
                    if (selectedPoint.isSettled) ...[
                      Positioned(
                        top: 14,
                        right: 14,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.balance_rounded, size: 14, color: Colors.white70),
                              SizedBox(width: 5),
                              Text(
                                'In Pareggio (0.00 €)',
                                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    // 5. Overlay Membri nella Metà Superiore (Creditori)
                    _buildUpperHalfMembersOverlay(
                      width: width,
                      height: bannerHeight,
                      selectedPoint: selectedPoint,
                      isCredit: isCredit,
                    ),

                    // 6. Overlay Membri nella Metà Inferiore (Debitori)
                    _buildLowerHalfMembersOverlay(
                      width: width,
                      height: bannerHeight,
                      selectedPoint: selectedPoint,
                      isDebt: isDebt,
                    ),

                    // 7. Chip fluttuante posizionata sul punto selezionato
                    _buildSelectedPointFloatingChip(
                      width: width,
                      height: bannerHeight,
                      selectedX: selectedX,
                      selectedPoint: selectedPoint,
                    ),

                    // 8. Selettore Zoom Verticale in basso a destra (fisso, trasparente, merged)
                    Positioned(
                      bottom: 12,
                      right: 14,
                      child: _buildZoomCarouselOverlay(),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        // Dettaglio contestuale giorno / transazioni in basso
        _buildBottomContextPanel(selectedPoint),
      ],
    );
  }

  /// Carosello verticale trasparente e fuso nella UI per lo zoom in basso a destra
  Widget _buildZoomCarouselOverlay() {
    const double itemExtent = 30.0;
    final double targetHeight = _isZoomCarouselOpen ? 124.0 : itemExtent;

    final wheel = ListWheelScrollView.useDelegate(
      controller: _zoomWheelController,
      itemExtent: itemExtent,
      diameterRatio: 1.35,
      perspective: 0.004,
      physics: _isZoomCarouselOpen
          ? const FixedExtentScrollPhysics()
          : const NeverScrollableScrollPhysics(),
      onSelectedItemChanged: (index) {
        if (_isAnimatingZoomWheel) return;
        final lvl = TimelineZoomLevel.values[index];
        _switchZoom(lvl, animateWheel: false);
      },
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: TimelineZoomLevel.values.length,
        builder: (context, index) {
          final lvl = TimelineZoomLevel.values[index];
          final isSel = lvl == _zoomLevel;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (!_isZoomCarouselOpen) {
                HapticFeedback.selectionClick();
                setState(() => _isZoomCarouselOpen = true);
              } else {
                if (lvl != _zoomLevel) {
                  _switchZoom(lvl);
                }
                setState(() => _isZoomCarouselOpen = false);
              }
            },
            child: SizedBox(
              height: itemExtent,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    lvl.label,
                    style: TextStyle(
                      color: isSel
                          ? const Color(0xFF10B981)
                          : Colors.white.withValues(alpha: 0.55),
                      fontSize: isSel ? 12.5 : 11.5,
                      fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                      letterSpacing: 0.3,
                      shadows: const [
                        Shadow(color: Colors.black87, blurRadius: 6),
                      ],
                    ),
                  ),
                  if (isSel) ...[
                    const SizedBox(width: 4),
                    Icon(
                      _isZoomCarouselOpen
                          ? Icons.unfold_less_rounded
                          : Icons.unfold_more_rounded,
                      size: 14,
                      color: const Color(0xFF10B981).withValues(alpha: 0.85),
                    ),
                  ] else
                    const SizedBox(width: 18),
                ],
              ),
            ),
          );
        },
      ),
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      width: 142,
      height: targetHeight,
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(color: Colors.transparent),
      child: _isZoomCarouselOpen
          ? ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0.0, 0.22, 0.78, 1.0],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: wheel,
            )
          : wheel,
    );
  }

  /// Avatar circolare con anello neon
  Widget _buildAvatarWithNeon({
    required String? imageUrl,
    required String name,
    required Color neonColor,
    required String subtitle,
    required bool isPositive,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF141418).withOpacity(0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: neonColor.withOpacity(0.8), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: neonColor.withOpacity(0.35),
            blurRadius: 12,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Builder(
            builder: (context) {
              final imageProvider = AppImageHelper.getImageProvider(imageUrl);
              return CircleAvatar(
                radius: 14,
                backgroundColor: neonColor.withValues(alpha: 0.2),
                backgroundImage: imageProvider,
                child: imageProvider == null
                    ? Text(
                        name.isNotEmpty ? name[0].toUpperCase() : '?',
                        style: TextStyle(color: neonColor, fontSize: 11, fontWeight: FontWeight.bold),
                      )
                    : null,
              );
            },
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
              ),
              Text(
                subtitle,
                style: TextStyle(color: neonColor, fontSize: 9.5, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Badge negli angoli destri (FrecciaSu Credito / FrecciaGiu Debito)
  Widget _buildCornerBadge({
    required IconData icon,
    required String title,
    required double amount,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.7), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.25),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(
            '$title ${amount.toStringAsFixed(2)} €',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  /// Overlay dei creditori nella metà superiore (chi vanta credito / a chi dobbiamo soldi)
  Widget _buildUpperHalfMembersOverlay({
    required double width,
    required double height,
    required ObservableDebtTimelinePoint selectedPoint,
    required bool isCredit,
  }) {
    if (selectedPoint.creditorShares.isEmpty) return const SizedBox.shrink();

    final halfHeight = height / 2;
    // Se l'utente è in credito, il suo badge è a top: 14. I creditori sono visualizzati sotto
    final startTop = isCredit ? 60.0 : 14.0;
    final availableHeight = (halfHeight - startTop).clamp(40.0, halfHeight);

    return Positioned(
      top: startTop,
      left: 12,
      child: SizedBox(
        width: width - 24,
        height: availableHeight,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: selectedPoint.creditorShares.take(3).map((share) {
            const shareColor = Color(0xFF10B981);
            return _buildMemberShareChip(share, shareColor, '- ');
          }).toList(),
        ),
      ),
    );
  }

  /// Overlay dei debitori nella metà inferiore (chi deve soldi a noi)
  Widget _buildLowerHalfMembersOverlay({
    required double width,
    required double height,
    required ObservableDebtTimelinePoint selectedPoint,
    required bool isDebt,
  }) {
    if (selectedPoint.debtorShares.isEmpty) return const SizedBox.shrink();

    final halfHeight = height / 2;
    final availableHeight = isDebt ? (halfHeight - 65.0) : (halfHeight - 20.0);

    return Positioned(
      top: halfHeight + 10,
      left: 12,
      child: SizedBox(
        width: width - 24,
        height: math.max(40.0, availableHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: selectedPoint.debtorShares.take(3).map((share) {
            const shareColor = Color(0xFFEF4444);
            return _buildMemberShareChip(share, shareColor, '+ ');
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildMemberShareChip(MemberBilateralShare share, Color shareColor, String prefix) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: shareColor.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(color: shareColor.withValues(alpha: 0.2), blurRadius: 6),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Builder(
            builder: (context) {
              final imageProvider = AppImageHelper.getImageProvider(share.avatarUrl);
              return CircleAvatar(
                radius: 12,
                backgroundColor: shareColor.withValues(alpha: 0.2),
                backgroundImage: imageProvider,
                child: imageProvider == null
                    ? Text(
                        share.displayName.isNotEmpty ? share.displayName[0].toUpperCase() : '?',
                        style: TextStyle(color: shareColor, fontSize: 10, fontWeight: FontWeight.bold),
                      )
                    : null,
              );
            },
          ),
          const SizedBox(width: 6),
          Text(
            share.displayName,
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: shareColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$prefix${share.amount.abs().toStringAsFixed(2)} €',
              style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  /// Chip fluttuante posizionata sul punto selezionato lungo la curva
  Widget _buildSelectedPointFloatingChip({
    required double width,
    required double height,
    required double selectedX,
    required ObservableDebtTimelinePoint selectedPoint,
  }) {
    final centerY = height / 2;
    final maxScale = _calculateMaxScale();
    final pointY = selectedPoint.netBalance >= 0
        ? centerY - (selectedPoint.netBalance / maxScale) * (centerY - 36)
        : centerY + (selectedPoint.netBalance.abs() / maxScale) * (centerY - 36);

    final isCredit = selectedPoint.isCredit;
    final chipBgColor = isCredit
        ? const Color(0xFF10B981)
        : (selectedPoint.isDebt ? const Color(0xFFEF4444) : Colors.white24);
    final sign = isCredit ? '+' : (selectedPoint.isDebt ? '-' : '');
    final text = '$sign${selectedPoint.netBalance.abs().toStringAsFixed(2)} €';

    // Clamp orizzontale per non uscire dallo schermo
    final chipLeft = (selectedX - 35).clamp(10.0, width - 85.0);
    final chipTop = (pointY - 32).clamp(10.0, height - 36.0);

    return Positioned(
      left: chipLeft,
      top: chipTop,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: chipBgColor,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: chipBgColor.withOpacity(0.5),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          text,
          style: const TextStyle(color: Colors.black, fontSize: 11, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  double _calculateMaxScale() {
    double maxVal = 1.0;
    for (final p in _currentPoints) {
      if (p.netBalance.abs() > maxVal) maxVal = p.netBalance.abs();
    }
    return maxVal * 1.15;
  }

  /// Pannellino contestuale inferiore con data e lista spese del giorno
  Widget _buildBottomContextPanel(ObservableDebtTimelinePoint selectedPoint) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.calendar_today_rounded, size: 14, color: Color(0xFF10B981)),
                  const SizedBox(width: 6),
                  Text(
                    DateFormat('EEEE dd MMMM yyyy', 'it_IT').format(selectedPoint.date),
                    style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Text(
                'Saldo: ${selectedPoint.netBalance >= 0 ? "+" : ""}${selectedPoint.netBalance.toStringAsFixed(2)} €',
                style: TextStyle(
                  color: selectedPoint.isCredit
                      ? const Color(0xFF10B981)
                      : (selectedPoint.isDebt ? const Color(0xFFEF4444) : Colors.white70),
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          if (selectedPoint.dayExpenses.isNotEmpty) ...[
            const Divider(color: Colors.white10, height: 16),
            ...selectedPoint.dayExpenses.take(3).map((exp) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        exp.description,
                        style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${exp.amount.toStringAsFixed(2)} €',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// CustomPainter per il disegno speculare del canvas a due metà
class _SpecularTimelinePainter extends CustomPainter {
  final List<ObservableDebtTimelinePoint> points;
  final int? selectedIndex;
  final ObservableDebtTimelinePoint selectedPoint;
  final double morphProgress;

  _SpecularTimelinePainter({
    required this.points,
    required this.selectedIndex,
    required this.selectedPoint,
    required this.morphProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final centerY = size.height / 2;

    // 1. Calcola maxScale per la mappatura verticale
    double maxScale = 1.0;
    for (final p in points) {
      if (p.netBalance.abs() > maxScale) maxScale = p.netBalance.abs();
    }
    maxScale *= 1.15;

    final stepX = points.length > 1 ? size.width / (points.length - 1) : size.width;

    double getY(double balance) {
      if (balance >= 0) {
        return centerY - (balance / maxScale) * (centerY - 36);
      } else {
        return centerY + (balance.abs() / maxScale) * (centerY - 36);
      }
    }

    // 2. Disegna le fasce proporzionali dello sfondo nella metà opposta
    _paintProportionalMemberStripes(canvas, size, centerY);

    // 3. Linea Asse Zero (Tratteggiata al centro)
    final zeroPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1.0;
    const dashWidth = 5.0;
    const dashSpace = 4.0;
    double startX = 0.0;
    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, centerY),
        Offset(math.min(startX + dashWidth, size.width), centerY),
        zeroPaint,
      );
      startX += dashWidth + dashSpace;
    }

    // 4. Costruisci il path a step continuo dei punti
    final renderedOffsets = <Offset>[];
    final linePath = Path();
    final fillAbovePath = Path()..moveTo(0, centerY);
    final fillBelowPath = Path()..moveTo(0, centerY);

    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final y = getY(points[i].netBalance);
      renderedOffsets.add(Offset(x, y));

      if (i == 0) {
        linePath.moveTo(x, y);
      } else {
        final prevY = getY(points[i - 1].netBalance);
        linePath.lineTo(x, prevY);
        linePath.lineTo(x, y);
      }
    }

    // Path di riempimento speculare
    for (int i = 0; i < renderedOffsets.length; i++) {
      final cur = renderedOffsets[i];
      if (i == 0) {
        fillAbovePath.lineTo(cur.dx, cur.dy);
        fillBelowPath.lineTo(cur.dx, cur.dy);
      } else {
        final prev = renderedOffsets[i - 1];
        fillAbovePath.lineTo(cur.dx, prev.dy);
        fillAbovePath.lineTo(cur.dx, cur.dy);

        fillBelowPath.lineTo(cur.dx, prev.dy);
        fillBelowPath.lineTo(cur.dx, cur.dy);
      }
    }

    fillAbovePath.lineTo(size.width, centerY);
    fillAbovePath.close();

    fillBelowPath.lineTo(size.width, centerY);
    fillBelowPath.close();

    // Gradiente verde per area di credito (superiore)
    final greenGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        const Color(0xFF10B981).withOpacity(0.30),
        const Color(0xFF10B981).withOpacity(0.0),
      ],
    );
    canvas.drawPath(
      fillAbovePath,
      Paint()
        ..shader = greenGradient.createShader(Rect.fromLTRB(0, 0, size.width, centerY))
        ..style = PaintingStyle.fill,
    );

    // Gradiente rosso/ambra per area di debito (inferiore)
    final redGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        const Color(0xFFEF4444).withOpacity(0.0),
        const Color(0xFFEF4444).withOpacity(0.30),
      ],
    );
    canvas.drawPath(
      fillBelowPath,
      Paint()
        ..shader = redGradient.createShader(Rect.fromLTRB(0, centerY, size.width, size.height))
        ..style = PaintingStyle.fill,
    );

    // 5. Disegna la linea principale della timeline
    final linePaint = Paint()
      ..color = const Color(0xFFA78BFA)
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(linePath, linePaint);

    // 6. Cursore verticale del giorno selezionato
    if (selectedIndex != null && selectedIndex! < renderedOffsets.length) {
      final sel = renderedOffsets[selectedIndex!];
      final selPt = points[selectedIndex!];

      // Linea guida verticale
      final cursorPaint = Paint()
        ..color = Colors.white38
        ..strokeWidth = 1.0;
      canvas.drawLine(Offset(sel.dx, 0), Offset(sel.dx, size.height), cursorPaint);

      // Cerchio neon del punto selezionato
      final dotColor = selPt.isCredit
          ? const Color(0xFF10B981)
          : (selPt.isDebt ? const Color(0xFFEF4444) : Colors.white);

      final glowPaint = Paint()
        ..color = dotColor.withOpacity(0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      canvas.drawCircle(sel, 9, glowPaint);

      final corePaint = Paint()
        ..color = dotColor
        ..style = PaintingStyle.fill;
      canvas.drawCircle(sel, 5, corePaint);

      final whiteCenter = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;
      canvas.drawCircle(sel, 2.5, whiteCenter);
    }
  }

  /// Disegna le fasce colorate proporzionali per membro nella metà superiore (creditori) e inferiore (debitori)
  void _paintProportionalMemberStripes(Canvas canvas, Size size, double centerY) {
    // 1. Fasce per i creditori (Metà superiore: Y da 0 a centerY)
    final creditors = selectedPoint.creditorShares;
    if (creditors.isNotEmpty) {
      double currentY = 0.0;
      final credColors = [
        const Color(0xFF10B981).withValues(alpha: 0.14),
        const Color(0xFF059669).withValues(alpha: 0.10),
        const Color(0xFF047857).withValues(alpha: 0.12),
        const Color(0xFF065F46).withValues(alpha: 0.08),
      ];
      for (int i = 0; i < creditors.length; i++) {
        final share = creditors[i];
        final stripeHeight = (share.weight * centerY).clamp(18.0, centerY);
        final color = credColors[i % credColors.length];

        final rect = Rect.fromLTWH(0, currentY, size.width, stripeHeight);
        final stripePaint = Paint()
          ..color = color
          ..style = PaintingStyle.fill;
        canvas.drawRect(rect, stripePaint);

        final borderPaint = Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.18)
          ..strokeWidth = 0.8;
        canvas.drawLine(Offset(0, currentY), Offset(size.width, currentY), borderPaint);
        currentY += stripeHeight;
      }
    }

    // 2. Fasce per i debitori (Metà inferiore: Y da centerY a size.height)
    final debtors = selectedPoint.debtorShares;
    if (debtors.isNotEmpty) {
      double currentY = centerY;
      final debColors = [
        const Color(0xFFEF4444).withValues(alpha: 0.14),
        const Color(0xFFDC2626).withValues(alpha: 0.10),
        const Color(0xFFB91C1C).withValues(alpha: 0.12),
        const Color(0xFF991B1B).withValues(alpha: 0.08),
      ];
      for (int i = 0; i < debtors.length; i++) {
        final share = debtors[i];
        final stripeHeight = (share.weight * centerY).clamp(18.0, centerY);
        final color = debColors[i % debColors.length];

        final rect = Rect.fromLTWH(0, currentY, size.width, stripeHeight);
        final stripePaint = Paint()
          ..color = color
          ..style = PaintingStyle.fill;
        canvas.drawRect(rect, stripePaint);

        final borderPaint = Paint()
          ..color = const Color(0xFFEF4444).withValues(alpha: 0.18)
          ..strokeWidth = 0.8;
        canvas.drawLine(Offset(0, currentY), Offset(size.width, currentY), borderPaint);
        currentY += stripeHeight;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SpecularTimelinePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.selectedPoint != selectedPoint ||
        oldDelegate.morphProgress != morphProgress;
  }
}
