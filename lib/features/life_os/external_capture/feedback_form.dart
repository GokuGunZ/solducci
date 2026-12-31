import 'package:flutter/material.dart';
import 'package:solducci/features/feedback/feedback.dart';
import 'package:solducci/features/feedback/feedback_origin.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';

/// Writes and sends a feedback. What is written stays in the controller, so
/// that looking at another mode or closing the window does not lose it.
class FeedbackForm extends StatefulWidget {
  final CaptureController controller;
  final Color color;

  /// With the keyboard open there is nothing above it, and the button may be
  /// covered: there is another one in the field.
  final bool typing;

  const FeedbackForm({
    super.key,
    required this.controller,
    required this.color,
    this.typing = false,
  });

  @override
  State<FeedbackForm> createState() => _FeedbackFormState();
}

class _FeedbackFormState extends State<FeedbackForm> {
  late final _text = TextEditingController(text: _controller.feedbackDraft.message);

  /// What goes with the message, once asked to see it.
  Future<Map<String, Object?>>? _details;

  CaptureController get _controller => widget.controller;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (await _controller.sendFeedback() && mounted) {
      _text.clear();
      setState(() => _details = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, widget.typing ? 12 : 0, 16, 12),
      child: _controller.feedbackSent ? _buildThanks() : _buildForm(),
    );
  }

  Widget _buildThanks() {
    return Row(
      children: [
        Icon(Icons.check_circle_outline_rounded, color: widget.color, size: 20),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'Inviato, grazie!',
            style: TextStyle(color: Colors.white, fontSize: 14),
          ),
        ),
        TextButton(
          onPressed: _controller.writeAnotherFeedback,
          child: Text('Scrivine un altro', style: TextStyle(color: widget.color)),
        ),
      ],
    );
  }

  Widget _buildForm() {
    final draft = _controller.feedbackDraft;
    final sending = _controller.sendingFeedback;
    final failure = _controller.feedbackFailure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final kind in FeedbackKind.values)
              ChoiceChip(
                avatar: Icon(kind.icon, size: 16, color: kind.color),
                label: Text(kind.label, style: const TextStyle(color: Colors.white)),
                showCheckmark: false,
                selectedColor: kind.color.withOpacity(0.25),
                side: BorderSide(
                  color: draft.kind == kind ? kind.color : Colors.white.withOpacity(0.15),
                ),
                selected: draft.kind == kind,
                onSelected:
                    sending ? null : (_) => _controller.changeFeedback(draft.changed(kind: kind)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('feedback_field'),
          controller: _text,
          enabled: !sending,
          minLines: 3,
          maxLines: widget.typing ? 4 : 6,
          maxLength: FeedbackDraft.maxLength,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(color: Colors.white, fontSize: 14),
          onChanged: (text) =>
              _controller.changeFeedback(_controller.feedbackDraft.changed(message: text)),
          decoration: InputDecoration(
            hintText: switch (draft.kind) {
              FeedbackKind.problem => 'Che cosa stavi facendo? Che cosa è successo?',
              FeedbackKind.idea => 'Che cosa vorresti poter fare?',
              FeedbackKind.other => 'Scrivi quello che vuoi',
            },
            hintStyle: const TextStyle(color: Colors.white38),
            counterText: '',
            suffixIcon: widget.typing
                ? IconButton(
                    onPressed: sending || draft.isEmpty ? null : _send,
                    tooltip: 'Invia il feedback',
                    icon: const Icon(Icons.send_rounded, size: 20),
                    color: widget.color,
                  )
                : null,
            filled: true,
            fillColor: Colors.white.withOpacity(0.05),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        if (failure != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(failure, style: const TextStyle(color: Color(0xFFF87171), fontSize: 13)),
          ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: () {
                final details = _details == null ? _controller.describeFeedback() : null;
                setState(() {
                  _details = details;
                });
              },
              child: Text(
                _details == null ? 'Quali dati invio?' : 'Nascondi i dati',
                style: const TextStyle(color: Colors.white54),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: widget.color),
              onPressed: sending || draft.isEmpty ? null : _send,
              child: Text(sending ? 'Invio…' : 'Invia'),
            ),
          ],
        ),
        if (_details != null)
          FutureBuilder(
            future: _details,
            builder: (context, snapshot) => FeedbackDetails(snapshot.data ?? const {}),
          ),
      ],
    );
  }
}

/// The details that go with a feedback.
class FeedbackDetails extends StatelessWidget {
  final Map<String, Object?> details;
  const FeedbackDetails(this.details, {super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in feedbackDetails(details))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 104,
                  child: Text(label, style: const TextStyle(color: Colors.white38, fontSize: 12)),
                ),
                Expanded(
                  child: Text(value, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
