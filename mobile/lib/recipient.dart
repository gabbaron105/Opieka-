/// A person under care.
class Recipient {
  const Recipient({
    this.id,
    required this.fullName,
    this.birthDate,
    this.allergies,
    this.notes,
    this.emergencyContactName,
    this.emergencyContactPhone,
  });

  factory Recipient.fromRow(Map<String, dynamic> row) => Recipient(
    id: row['id'] as String,
    fullName: row['full_name'] as String,
    birthDate: row['birth_date'] as String?,
    allergies: row['allergies'] as String?,
    notes: row['notes'] as String?,
    emergencyContactName: row['emergency_contact_name'] as String?,
    emergencyContactPhone: row['emergency_contact_phone'] as String?,
  );

  /// Null until saved.
  final String? id;
  final String fullName;

  /// ISO date (yyyy-MM-dd), without time, so it can never shift by a day.
  final String? birthDate;
  final String? allergies;
  final String? notes;
  final String? emergencyContactName;
  final String? emergencyContactPhone;

  Map<String, dynamic> toRow() => {
    'full_name': fullName,
    'birth_date': birthDate,
    'allergies': allergies,
    'notes': notes,
    'emergency_contact_name': emergencyContactName,
    'emergency_contact_phone': emergencyContactPhone,
  };
}

/// Converts "1.05.1948" to "1948-05-01". Returns null for an impossible date.
String? parsePolishDate(String text, {DateTime? today}) {
  final iso = parseFutureDate(text);
  if (iso == null) return null;
  final date = DateTime.parse(iso);
  if (date.year < 1900 || date.isAfter(today ?? DateTime.now())) return null;
  return iso;
}

/// Like [parsePolishDate], but later dates are allowed.
String? parseFutureDate(String text) {
  final match = RegExp(r'^(\d{1,2})[.\-/ ](\d{1,2})[.\-/ ](\d{4})$')
      .firstMatch(text.trim());
  if (match == null) return null;
  final day = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final year = int.parse(match[3]!);
  final date = DateTime(year, month, day);
  // DateTime silently turns 31.02 into 3.03.
  if (date.day != day || date.month != month) return null;
  if (year < 1900) return null;
  String pad(int n) => n.toString().padLeft(2, '0');
  return '$year-${pad(month)}-${pad(day)}';
}

String formatDate(String iso) => iso.split('-').reversed.join('.');
