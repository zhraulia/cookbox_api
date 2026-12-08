/// Normalizes an Indonesian phone number to `+62...` format.
///
/// Trims whitespace, removes spaces and `-`, strips a single leading `+62`,
/// `62`, or `0`, and prepends `+62`. Returns `null` if the result does not
/// match `^\+62\d+$` or exceeds 20 characters in total length.
String? normalizePhone(String input) {
  var cleaned = input.trim().replaceAll(' ', '').replaceAll('-', '');

  if (cleaned.startsWith('+62')) {
    cleaned = cleaned.substring(3);
  } else if (cleaned.startsWith('62')) {
    cleaned = cleaned.substring(2);
  } else if (cleaned.startsWith('0')) {
    cleaned = cleaned.substring(1);
  }

  final normalized = '+62$cleaned';
  if (normalized.length > 20) return null;
  if (!RegExp(r'^\+62\d+$').hasMatch(normalized)) return null;

  return normalized;
}
