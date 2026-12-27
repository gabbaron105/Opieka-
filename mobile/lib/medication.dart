import 'recipient.dart';

const units = ['tabl.', 'kaps.', 'ml', 'krople', 'sasz.', 'szt.'];
const allDays = [1, 2, 3, 4, 5, 6, 7];
const dayNames = ['pn', 'wt', 'śr', 'czw', 'pt', 'sb', 'nd'];

enum StockStatus { inactive, asNeeded, unknown, noSchedule, ok, low, out }

/// Calculated only by the server; the app never does this math itself.
class Stock {
  const Stock({
    required this.status,
    this.quantity,
    this.runsOutOn,
    this.daysLeft,
  });

  factory Stock.fromRow(Map<String, dynamic> row) => Stock(
    status: switch (row['status']) {
      'inactive' => StockStatus.inactive,
      'as_needed' => StockStatus.asNeeded,
      'no_schedule' => StockStatus.noSchedule,
      'ok' => StockStatus.ok,
      'low' => StockStatus.low,
      'out' => StockStatus.out,
      _ => StockStatus.unknown,
    },
    quantity: row['quantity'] as num?,
    runsOutOn: row['runs_out_on'] as String?,
    daysLeft: row['days_left'] as int?,
  );

  final StockStatus status;
  final num? quantity;
  final String? runsOutOn;
  final int? daysLeft;

  bool get isEnding => status == StockStatus.low || status == StockStatus.out;

  String? get message => switch (status) {
    StockStatus.unknown => 'Wpisz, ile masz, a policzymy, kiedy zabraknie.',
    StockStatus.out => 'Zapas się skończył.',
    StockStatus.ok || StockStatus.low => switch (daysLeft) {
      null => 'Zapasu wystarczy do końca kuracji.',
      <= 0 => 'Zabraknie dzisiaj.',
      1 => 'Zabraknie jutro.',
      final days => 'Zabraknie za $days dni (${formatDate(runsOutOn!)}).',
    },
    _ => null,
  };
}

class ScheduleEntry {
  const ScheduleEntry({
    required this.time,
    required this.quantity,
    this.days = allDays,
  });

  factory ScheduleEntry.fromRow(Map<String, dynamic> row) => ScheduleEntry(
    time: (row['time_of_day'] as String).substring(0, 5),
    quantity: row['dose_quantity'] as num,
    days: (row['days_of_week'] as List).cast<int>().toList()..sort(),
  );

  /// HH:mm
  final String time;
  final num quantity;
  final List<int> days;

  Map<String, dynamic> toJson() => {
    'time': time,
    'quantity': quantity,
    'days': [...days]..sort(),
  };

  String describe(String unit) =>
      '$time – ${formatQuantity(quantity)} $unit, '
      '${days.length == 7 ? 'codziennie' : days.map((d) => dayNames[d - 1]).join(', ')}';
}

class Medication {
  const Medication({
    required this.id,
    required this.name,
    this.strength,
    this.unit = 'tabl.',
    this.instructions,
    this.endDate,
    this.warningDays = 7,
    this.isAsNeeded = false,
    this.isActive = true,
    this.entries = const [],
    this.stock = const Stock(status: StockStatus.unknown),
  });

  factory Medication.fromRow(Map<String, dynamic> row, Stock? stock) =>
      Medication(
        id: row['id'] as String,
        name: row['name'] as String,
        strength: row['strength'] as String?,
        unit: row['unit'] as String,
        instructions: row['instructions'] as String?,
        endDate: row['end_date'] as String?,
        warningDays: row['warning_days'] as int,
        isAsNeeded: row['is_as_needed'] as bool,
        isActive: row['is_active'] as bool,
        // The newest version only; it may start tomorrow.
        entries:
            (row['medication_schedules'] as List)
                .cast<Map<String, dynamic>>()
                .where((s) => s['valid_to'] == null)
                .map(ScheduleEntry.fromRow)
                .toList()
              ..sort((a, b) => a.time.compareTo(b.time)),
        stock: stock ?? const Stock(status: StockStatus.unknown),
      );

  /// Chosen by the app before saving, so a retry does not add it twice.
  final String id;
  final String name;
  final String? strength;
  final String unit;
  final String? instructions;
  final String? endDate;
  final int warningDays;
  final bool isAsNeeded;
  final bool isActive;
  final List<ScheduleEntry> entries;
  final Stock stock;

  String get fullName => [name, strength].nonNulls.join(' ');

  Map<String, dynamic> toDetails() => {
    'name': name,
    'strength': strength,
    'unit': unit,
    'instructions': instructions,
    'end_date': endDate,
    'warning_days': warningDays,
    'is_as_needed': isAsNeeded,
  };
}

class Dose {
  const Dose({
    required this.medicationName,
    required this.unit,
    required this.scheduleId,
    required this.localDate,
    required this.localTime,
    required this.quantity,
    this.status,
    this.canMarkTaken = true,
  });

  factory Dose.fromRow(Map<String, dynamic> row) => Dose(
    medicationName: [
      row['medication_name'] as String?,
      row['medication_strength'] as String?,
    ].nonNulls.join(' '),
    unit: row['unit'] as String,
    scheduleId: row['schedule_id'] as String,
    localDate: row['local_date'] as String,
    localTime: row['local_time'] as String,
    quantity: row['quantity'] as num,
    status: row['status'] as String?,
    canMarkTaken: row['can_mark_taken'] as bool,
  );

  final String medicationName;
  final String unit;
  final String scheduleId;
  final String localDate;
  final String localTime;
  final num quantity;

  /// taken, skipped or null
  final String? status;
  final bool canMarkTaken;
}

/// A dose close to now; only the user knows if it is still in the box.
class DoseToConfirm {
  const DoseToConfirm({required this.plannedAt, required this.localTime});

  final String plannedAt;
  final String localTime;
}

/// Accepts "0,5" and "0.5". Null when it is not a number with up to 3 decimals.
num? parseQuantity(String text) {
  final value = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,5}(\.\d{1,3})?$').hasMatch(value)) return null;
  return num.parse(value);
}

String formatQuantity(num n) {
  final text = n == n.roundToDouble() ? n.toStringAsFixed(0) : '$n';
  return text.replaceAll('.', ',');
}
