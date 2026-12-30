import 'dart:async';

import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/presentation/widgets/open_captured_button.dart';

/// Says what has just been stored and lets it be taken back, for a few seconds.
class CaptureReceiptStrip extends StatefulWidget {
  final CaptureController controller;
  final CaptureReceipt receipt;

  CaptureReceiptStrip({required this.controller, required this.receipt})
      : super(key: ObjectKey(receipt.plan));

  @override
  State<CaptureReceiptStrip> createState() => _CaptureReceiptStripState();
}

class _CaptureReceiptStripState extends State<CaptureReceiptStrip> {
  static const _shownFor = Duration(seconds: 6);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // With a screen reader six seconds are not enough to get there
    if (MediaQuery.accessibleNavigationOf(context)) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer(_shownFor, () => widget.controller.dismissReceipt(widget.receipt.plan));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final receipt = widget.receipt;
    final open = widget.controller.openStored;
    // Beside large buttons there would be no room for what was stored
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final message = [
      Icon(
        receipt.undoFailed ? Icons.error_outline_rounded : Icons.check_rounded,
        size: 16,
        color: receipt.undoFailed ? const Color(0xFFF87171) : const Color(0xFF34D399),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            receipt.message,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12.5),
          ),
        ),
      ),
    ];
    final actions = [
      if (open != null && receipt.plan.kind.canOpen)
        OpenCapturedButton(onPressed: receipt.undoing ? null : () => open(receipt.plan)),
      TextButton(
        onPressed: receipt.undoing
            ? null
            : () {
                _timer?.cancel(); // until it is known how it went
                widget.controller.undoStored();
              },
        child: const Text('Annulla', style: TextStyle(fontSize: 12.5)),
      ),
    ];
    return Container(
      padding: const EdgeInsets.only(left: 12, right: 4),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: const Color(0xFF27272A),
        borderRadius: BorderRadius.circular(14),
      ),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: Row(children: message),
                ),
                Wrap(alignment: WrapAlignment.end, children: actions),
              ],
            )
          : Row(children: [...message, ...actions]),
    );
  }
}
