import 'package:intl/intl.dart';

/// Formateo para presentación. Instantes llegan en UTC; se muestran en
/// America/Lima (UTC-5 fijo, sin horario de verano).
class Fmt {
  Fmt._();

  static const noData = 'No disponible';
  static const _limaOffset = Duration(hours: -5);

  static final _pen =
      NumberFormat.currency(locale: 'es_PE', symbol: 'S/ ', decimalDigits: 2);
  static final _date = DateFormat('dd/MM/yyyy');
  static final _dateTime = DateFormat('dd/MM/yyyy HH:mm');

  static DateTime toLima(DateTime dt) => dt.toUtc().add(_limaOffset);

  static String money(num? v) => v == null ? noData : _pen.format(v);

  static String percent(num? v) =>
      v == null ? noData : '${v.toStringAsFixed(v % 1 == 0 ? 0 : 1)} %';

  /// Fecha de calendario (YYYY-MM-DD) — no se convierte de zona.
  static String date(DateTime? d) => d == null ? noData : _date.format(d);

  /// Instante UTC → hora de Lima.
  static String instant(DateTime? d) =>
      d == null ? noData : _dateTime.format(toLima(d));

  /// "hace 3 meses", "hace 2 días", "hoy".
  static String relative(DateTime? d, {DateTime? now}) {
    if (d == null) return 'Sin fecha';
    final diff = (now ?? DateTime.now()).toUtc().difference(d.toUtc());
    if (diff.isNegative || diff.inHours < 24) return 'hoy';
    String n(int v, String one, String many) => 'hace $v ${v == 1 ? one : many}';
    final days = diff.inDays;
    if (days < 7) return n(days, 'día', 'días');
    if (days < 30) return n(days ~/ 7, 'semana', 'semanas');
    if (days < 365) return n(days ~/ 30, 'mes', 'meses');
    return n(days ~/ 365, 'año', 'años');
  }

  static String text(String? s) => (s == null || s.trim().isEmpty) ? noData : s;

  static String distance(double? km) {
    if (km == null) return '';
    return km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1)} km';
  }
}
