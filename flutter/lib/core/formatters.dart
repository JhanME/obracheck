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

  static String text(String? s) => (s == null || s.trim().isEmpty) ? noData : s;

  static String distance(double? km) {
    if (km == null) return '';
    return km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1)} km';
  }
}
