/// Pages meant for signed-out users only.
const _signedOutOnly = {'/', '/login', '/signup', '/confirm_email', '/forgot_password'};

/// Where to send the user instead of [location], or null to let them through.
///
/// `/reset_password` is open to everyone: a valid recovery code signs the user
/// in before the new password is saved, and leaving the page then would leave
/// the old password in place.
String? authRedirect({required bool isAuthenticated, required String location}) {
  if (location == '/reset_password') return null;
  if (isAuthenticated) return _signedOutOnly.contains(location) ? '/home' : null;
  return _signedOutOnly.contains(location) ? null : '/login';
}
