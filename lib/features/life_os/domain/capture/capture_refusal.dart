import 'package:equatable/equatable.dart';

/// Why a text cannot be stored as it is: something only the user can add. Not
/// a failure: nothing was written, and sending it again would not help.
class CaptureRefusal extends Equatable {
  final String message;

  /// The same where there is room for a few words only.
  final String short;

  const CaptureRefusal._(this.message, this.short);

  static const noTitle = CaptureRefusal._(
    'Manca un titolo: scrivi come si chiama. Il testo è ancora qui.',
    'Manca un titolo',
  );

  CaptureRefusal.unknownName(String name)
      : this._(
          'Non trovo una sola entità chiamata "$name": sceglila dalla lista o scrivi un titolo. '
              'Il testo è ancora qui.',
          'Nome non trovato',
        );

  @override
  List<Object?> get props => [message, short];
}

/// Tells the field a text comes from that it was refused.
class CaptureRefused implements Exception {
  final CaptureRefusal refusal;
  const CaptureRefused(this.refusal);

  @override
  String toString() => 'CaptureRefused: ${refusal.message}';
}
