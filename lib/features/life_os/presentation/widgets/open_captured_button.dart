import 'package:flutter/material.dart';

/// "Apri" after something was captured: the same wherever it was captured,
/// right before what closes the capture.
class OpenCapturedButton extends StatelessWidget {
  final VoidCallback? onPressed;

  /// Waiting for the last changes to be stored.
  final bool isBusy;

  const OpenCapturedButton({super.key, required this.onPressed, this.isBusy = false});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: isBusy ? null : onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white70,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isBusy)
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
            )
          else
            const Icon(Icons.open_in_new_rounded, size: 16),
          const SizedBox(width: 6),
          const Text('Apri', style: TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
