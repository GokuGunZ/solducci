import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

const _channel = MethodChannel('com.gokugunz.solducci/intent');

/// The public page with the download of the app, published from `site/`.
const appPageUrl = 'https://gokugunz.github.io/solducci/';

/// Opens the system share menu. Returns false where there is none, after copying
/// the text to the clipboard instead.
Future<bool> shareText(String text) async {
  try {
    await _channel.invokeMethod<void>('shareText', text);
    return true;
  } on MissingPluginException {
    // Only Android has it
  } on PlatformException {
    // No app can take the text
  }
  await Clipboard.setData(ClipboardData(text: text));
  return false;
}

String inviteMessage({
  required String groupName,
  required String email,
  required DateTime expiresAt,
}) =>
    'Ti ho invitato nel gruppo "$groupName" su Solducci!\n\n'
    "1. Scarica l'app: $appPageUrl\n"
    '2. Accedi o registrati con questa email: $email\n'
    '3. Apri Profilo → Inviti Pendenti\n\n'
    "L'invito vale fino al ${DateFormat('d/M/yyyy').format(expiresAt.toLocal())}.";
