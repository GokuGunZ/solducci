/// Checks shared by the pages that ask for an email address or a password.
const passwordRulesText =
    'Almeno 8 caratteri, con 1 numero, 1 minuscola e 1 maiuscola.';

bool isPasswordSafe(String password) =>
    password.length >= 8 &&
    password.contains(RegExp('[0-9]')) &&
    password.contains(RegExp('[a-z]')) &&
    password.contains(RegExp('[A-Z]'));

bool isEmailValid(String email) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email);

String? validateEmail(String? value) =>
    isEmailValid((value ?? '').trim()) ? null : "Inserisci un'email valida";

String? validateNewPassword(String? value) =>
    isPasswordSafe(value ?? '') ? null : passwordRulesText;

/// Supabase lets the project choose between 6 and 10 digits.
String? validateCode(String? value) =>
    RegExp(r'^\d{6,10}$').hasMatch(value ?? '')
        ? null
        : 'Inserisci il codice ricevuto via email';
