import 'package:flutter/material.dart';

/// Las 11 categorías de alerta acordadas (spec §6). No añadir más.
enum AlertCategory {
  a01('A01', 'Nueva obra', Icons.add_location_alt),
  a02('A02', 'Obra atrasada', Icons.schedule),
  a03('A03', 'Obra paralizada', Icons.pause_circle),
  a04('A04', 'Obra próxima a vencer', Icons.hourglass_bottom),
  a05('A05', 'Plazo vencido', Icons.event_busy),
  a06('A06', 'Aumento de presupuesto', Icons.trending_up),
  a07('A07', 'Posible inconsistencia', Icons.report_problem),
  a08('A08', 'Obra reactivada', Icons.play_circle),
  a09('A09', 'Obra culminada', Icons.check_circle),
  a10('A10', 'Sin inconsistencias detectadas', Icons.verified),
  a11('A11', 'Obra actualizada', Icons.update);

  const AlertCategory(this.code, this.label, this.icon);
  final String code;
  final String label;
  final IconData icon;

  static AlertCategory? fromCode(String? code) {
    for (final c in values) {
      if (c.code == code) return c;
    }
    return null;
  }
}

/// Observaciones ciudadanas guiadas (spec §4).
class Observation {
  const Observation(this.code, this.label);
  final String code;
  final String label;
}

class Observations {
  Observations._();

  static const all = <Observation>[
    Observation('OBS01', 'Veo personas trabajando'),
    Observation('OBS02', 'Veo maquinaria en funcionamiento'),
    Observation('OBS03', 'Veo materiales de construcción'),
    Observation('OBS04', 'Veo trabajos de construcción en curso'),
    Observation('OBS05', 'No observo actividad en este momento'),
    Observation('OBS06', 'Veo estructuras deterioradas'),
    Observation('OBS07', 'La obra está cerrada o cercada'),
    Observation('OBS08', 'Veo un cartel informativo de la obra'),
    Observation('OBS09', 'Veo elementos aparentemente inconclusos'),
    Observation('OBS10', 'La obra parece terminada'),
    Observation('OBS11', 'Veo personas utilizando la infraestructura'),
    Observation('OBS12', 'No puedo observar el interior de la obra'),
  ];

  static String label(String code) =>
      all.where((o) => o.code == code).map((o) => o.label).firstOrNull ?? code;

  /// Pares que se contradicen: se pide aclaración, no se asume falsedad.
  static const contradictions = <(String, String)>[
    ('OBS05', 'OBS01'),
    ('OBS05', 'OBS02'),
    ('OBS05', 'OBS04'),
    ('OBS10', 'OBS04'),
    ('OBS10', 'OBS09'),
  ];
}
