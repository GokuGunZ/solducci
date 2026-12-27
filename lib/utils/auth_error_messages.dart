import 'package:solducci/service/auth_service.dart';
import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

const _messages = {
  'invalid_credentials': 'Email o password non corretti.',
  'email_not_confirmed': "Devi ancora confermare l'email.",
  'user_already_exists': 'Esiste già un account con questa email: prova ad accedere.',
  'email_exists': 'Questa email è già usata da un altro account.',
  'email_address_invalid': 'Questo indirizzo email non è accettato.',
  'email_address_not_authorized':
      "Al momento non possiamo inviare email a questo indirizzo. Contatta chi gestisce l'app.",
  'weak_password': 'Password troppo debole: scegline una più lunga o meno comune.',
  'same_password': 'La nuova password deve essere diversa da quella attuale.',
  'otp_expired': 'Codice sbagliato o scaduto. Controllalo o chiedine uno nuovo.',
  'over_email_send_rate_limit':
      'Troppe email richieste. Aspetta un po\' prima di chiederne un\'altra.',
  'over_request_rate_limit': 'Troppi tentativi. Riprova tra qualche minuto.',
  'signup_disabled': 'Le registrazioni sono chiuse in questo momento.',
  'user_banned': 'Questo account non è più attivo.',
  'reauthentication_needed': 'Per sicurezza, usa un codice via email per cambiare la password.',
  'session_not_found': 'Sessione scaduta: accedi di nuovo.',
};

/// What to tell the user when an account operation fails.
String authErrorMessage(Object error) {
  if (error is AuthRetryableFetchException ||
      error is SocketException ||
      error is TimeoutException) {
    return 'Connessione assente o instabile. Controlla la rete e riprova.';
  }
  if (error is AuthSessionMissingException) return _messages['session_not_found']!;
  if (error is AuthWeakPasswordException) return _messages['weak_password']!;
  if (error is AuthException) {
    final known = _messages[error.code];
    if (known != null) return known;
    if (error.statusCode == '429') return _messages['over_request_rate_limit']!;
  }
  if (error is PasswordNotSavedException) {
    return 'Email confermata, ma password non salvata: usa "Password dimenticata".';
  }
  if (error is PostgrestException) {
    if (error.message.contains('recent_sign_in_required')) {
      return 'È passato troppo tempo: inserisci di nuovo la password.';
    }
    // The app is newer than the database
    if (error.code == 'PGRST202') return 'Funzione non ancora disponibile. Riprova più avanti.';
  }
  return 'Qualcosa è andato storto. Riprova tra poco.';
}
