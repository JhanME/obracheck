// DATOS DE EJEMPLO — ficticios, solo para desarrollo y demo sin backend.
// Tienen la misma forma JSON que `docs/backend-api-spec.md`.

final sampleSources = <Map<String, dynamic>>[
  {
    'id': 'src_mef_12b',
    'institution': 'MEF – Formato 12-B',
    'url': 'https://www.mef.gob.pe',
    'published_at': '2026-12-09T00:00:00Z',
    'fetched_at': '2026-12-10T05:00:00Z',
  },
  {
    'id': 'src_infobras',
    'institution': 'INFOBRAS',
    'url': 'https://infobras.contraloria.gob.pe',
    'published_at': '2026-12-05T00:00:00Z',
    'fetched_at': '2026-12-10T05:00:00Z',
  },
  {
    'id': 'src_seace',
    'institution': 'SEACE',
    'url': 'https://prod2.seace.gob.pe',
    'published_at': '2026-10-15T00:00:00Z',
    'fetched_at': '2026-12-10T05:00:00Z',
  },
  {
    'id': 'src_oece_cuaderno',
    'institution': 'OECE – Cuaderno de Incidencias de Obras',
    'url': 'https://www.gob.pe/oece',
    'published_at': '2026-11-20T00:00:00Z',
    'fetched_at': '2026-12-10T05:00:00Z',
  },
];

Map<String, dynamic> _w(
  String id,
  String name,
  String district,
  double? lat,
  double? lon,
  String status, {
  String geo = 'valid',
  String? cui,
  String? entity,
  double? planned,
  double? actual,
  double? financial,
  double? budgetInitial,
  double? budgetCurrent,
  String? start,
  String? end,
  String? originalEnd,
  String? locationSource = 'investment',
}) =>
    {
      'id': id,
      'cui': cui,
      'name': name,
      'entity': entity ?? 'Municipalidad Distrital de $district',
      'district': district,
      'lat': lat,
      'lon': lon,
      'geo_quality': geo,
      'status': status,
      'physical_planned': planned,
      'physical_actual': actual,
      'financial_progress': financial,
      'budget_initial': budgetInitial,
      'budget_current': budgetCurrent,
      'start_date': start,
      'end_date': end,
      'original_end_date': originalEnd,
      'last_updated_at': '2026-12-10T05:00:00Z',
      'location_source': geo == 'invalid' ? null : locationSource,
    };

final sampleWorks = <Map<String, dynamic>>[
  _w('w_001', 'Mejoramiento de pistas y veredas en la Av. Próceres', 'San Juan de Lurigancho',
      -11.9852, -77.0031, 'en_ejecucion',
      cui: '2456789', planned: 60, actual: 42.5, financial: 48,
      budgetInitial: 4500000, budgetCurrent: 5120000,
      start: '2026-03-01', end: '2027-03-31', originalEnd: '2027-01-31'),
  _w('w_002', 'Construcción del parque zonal Los Jardines', 'San Juan de Lurigancho',
      -11.9721, -76.9934, 'paralizada',
      cui: '2398112', planned: 75, actual: 31, financial: 40,
      budgetInitial: 2800000, budgetCurrent: 2800000,
      start: '2025-08-15', end: '2026-08-15'),
  _w('w_003', 'Instalación de sistema de agua potable en AA.HH. Collique', 'Comas',
      -11.9293, -77.0416, 'en_ejecucion',
      cui: '2501447', entity: 'SEDAPAL', planned: 35, actual: 33, financial: 30,
      budgetInitial: 7600000, budgetCurrent: 7600000,
      start: '2026-06-01', end: '2026-12-24'),
  _w('w_004', 'Rehabilitación del mercado municipal N.º 2', 'Comas',
      -11.9441, -77.0592, 'culminada',
      cui: '2333908', planned: 100, actual: 100, financial: 97,
      budgetInitial: 1900000, budgetCurrent: 2050000,
      start: '2025-02-01', end: '2026-05-30'),
  _w('w_005', 'Ampliación de la I.E. N.º 1182 El Bosque', 'Ate',
      -12.0258, -76.9221, 'en_ejecucion',
      cui: '2477230', entity: 'Gobierno Regional de Lima Metropolitana',
      planned: 80, actual: null, financial: 55,
      budgetInitial: 3300000, budgetCurrent: null,
      start: '2026-01-10', end: '2026-11-30'),
  _w('w_006', 'Creación de ciclovía en la Av. Revolución', 'Villa El Salvador',
      -12.2101, -76.9372, 'por_iniciar',
      cui: '2519006', planned: 0, actual: 0,
      budgetInitial: 1250000, budgetCurrent: 1250000,
      start: '2027-01-15', end: '2027-07-15'),
  _w('w_007', 'Mejoramiento del servicio de salud del C.S. Condevilla', 'San Martín de Porres',
      -12.0198, -77.0812, 'en_ejecucion',
      cui: '2440071', entity: 'Ministerio de Salud', planned: 50, actual: 47, financial: 49,
      budgetInitial: 12400000, budgetCurrent: 12400000,
      start: '2026-02-01', end: '2027-06-30'),
  _w('w_008', 'Recuperación de la Alameda Chabuca Granda', 'Lima',
      -12.0432, -77.0301, 'en_ejecucion',
      cui: '2486655', entity: 'Municipalidad Metropolitana de Lima',
      planned: 90, actual: 88, financial: 85,
      budgetInitial: 5600000, budgetCurrent: 6100000,
      start: '2025-11-01', end: '2027-01-10', locationSource: 'work'),
  _w('w_009', 'Construcción de muro de contención en Morro Solar', 'Chorrillos',
      -12.1771, -77.0291, 'en_ejecucion',
      cui: '2510333', planned: 40, actual: 22, financial: 35,
      budgetInitial: 980000, budgetCurrent: 1150000,
      start: '2026-04-01', end: '2026-12-01'),
  _w('w_010', 'Mejoramiento de losa deportiva Pro', 'Los Olivos',
      -11.9640, -77.0705, 'en_ejecucion',
      cui: '2522190', planned: 25, actual: 28, financial: 20,
      budgetInitial: 450000, budgetCurrent: 450000,
      start: '2026-10-01', end: '2027-02-28'),
  // Misma inversión que w_001: comparte el punto (marcadores agrupados).
  _w('w_013', 'Mejoramiento de bermas centrales en la Av. Próceres', 'San Juan de Lurigancho',
      -11.9852, -77.0031, 'en_ejecucion',
      cui: '2456789', planned: 45, actual: 40, financial: 38,
      budgetInitial: 980000, budgetCurrent: 980000,
      start: '2026-05-01', end: '2027-02-28'),
  // Coordenada inválida (0,0): no debe aparecer en el mapa (T02).
  _w('w_011', 'Pavimentación del Jr. Las Magnolias', 'Independencia',
      0, 0, 'en_ejecucion', geo: 'invalid',
      cui: '2499812', planned: 55, actual: 50, financial: 52,
      budgetInitial: 870000, budgetCurrent: 870000,
      start: '2026-05-01', end: '2027-01-31'),
  // Ubicación dudosa: solo búsqueda.
  _w('w_012', 'Construcción de puente peatonal Huarangal', 'Carabayllo',
      -12.0464, -77.0428, 'paralizada', geo: 'doubtful',
      cui: '2388420', planned: 70, actual: 45, financial: 60,
      budgetInitial: 1600000, budgetCurrent: 1720000,
      start: '2025-09-01', end: '2026-09-30'),
];

/// Extras de ficha por obra (ampliaciones, incidencias, documentos).
final sampleDetailExtras = <String, Map<String, dynamic>>{
  'w_001': {
    'address': 'Av. Próceres de la Independencia cdras. 20-28',
    'location_note':
        'Ubicación aproximada: es el punto georreferenciado de la inversión en GeoInvierte (MEF); '
        'varias obras de la misma inversión comparten este punto.',
    'reported_amount': 5050000.0,
    'details': {
      'codigo_infobras': '128734',
      'work_type': 'Transportes',
      'modality': 'Contrata',
      'contractor': 'CONSORCIO VIAL PRÓCERES (dato de ejemplo)',
      'source_url': 'https://infobras.contraloria.gob.pe',
    },
    'extensions': [
      {'days': 59, 'approved_at': '2026-10-15', 'reason': 'Interferencias con redes de agua', 'source_id': 'src_seace'}
    ],
    'incidents': [
      {'date': '2026-11-20', 'type': 'Cuaderno de obra', 'description': 'Retraso en la entrega de mezcla asfáltica.', 'source_id': 'src_oece_cuaderno'}
    ],
    'documents': [
      {'title': 'Adenda N.º 1 – Ampliación de plazo', 'type': 'adenda', 'url': 'https://prod2.seace.gob.pe', 'published_at': '2026-10-15', 'source_id': 'src_seace'}
    ],
  },
  'w_002': {
    'incidents': [
      {'date': '2026-07-02', 'type': 'Cuaderno de obra', 'description': 'Suspensión por falta de expediente de adicional.', 'source_id': 'src_oece_cuaderno'}
    ],
    'control_reports': [
      {'title': 'Informe de control concurrente', 'situation': 'Situación adversa en el plazo de ejecución', 'published_at': '2026-09-10', 'url': 'https://www.gob.pe/contraloria', 'source_id': 'src_infobras'}
    ],
  },
  'w_005': {
    'data_notes': ['El avance físico reportado no está disponible en la última actualización.'],
  },
};

final sampleNotifications = <Map<String, dynamic>>[
  {
    'id': 'n_001',
    'category': 'A06',
    'work_id': 'w_001',
    'created_at': '2026-12-10T05:12:00Z',
    'read_at': null,
    'event': {
      'id': 'evt_001',
      'type': 'A06',
      'event_date': '2026-12-09',
      'what_changed': 'El presupuesto vigente pasó de S/ 4 500 000,00 a S/ 5 120 000,00 (+13,8 %).',
      'changes': [
        {'field': 'budget_current', 'label': 'Presupuesto vigente', 'old': 4500000, 'new': 5120000}
      ],
      'documented_causes': ['Ampliación por interferencias con redes de agua (SEACE, Adenda N.º 1).'],
      'possible_impacts': ['Mayor gasto público en la obra.'],
      'suggested_actions': ['Revisar la adenda publicada.', 'Solicitar aclaración a la entidad si la causa no está documentada.'],
      'orientation': {
        'what_happened': 'Se registró un aumento del presupuesto de la obra.',
        'why': 'Según la adenda publicada, por interferencias con redes de agua.',
        'how_it_affects_me': 'Podría implicar más tiempo de trabajos en la avenida.',
        'what_can_i_do': 'Puedes seguir la obra o pedir información a la municipalidad.'
      },
      'disclaimer': 'Un aumento de presupuesto no implica por sí mismo una irregularidad.',
    },
    'sources': ['src_seace', 'src_mef_12b'],
    'actions': ['open_work', 'verify', 'prepare_report'],
  },
  {
    'id': 'n_002',
    'category': 'A04',
    'work_id': 'w_003',
    'created_at': '2026-12-09T11:00:00Z',
    'read_at': null,
    'event': {
      'id': 'evt_002',
      'type': 'A04',
      'event_date': '2026-12-09',
      'what_changed': 'El plazo vigente vence el 24/12/2026 y la obra no figura como culminada.',
      'changes': [],
      'documented_causes': [],
      'possible_impacts': ['Si no culmina a tiempo, podría solicitarse una ampliación de plazo.'],
      'suggested_actions': ['Seguir la obra para enterarte si se amplía el plazo.'],
      'orientation': {
        'what_happened': 'Faltan 15 días para el fin del plazo.',
        'why': 'No hay causa documentada: es un aviso preventivo.',
        'how_it_affects_me': 'El servicio de agua podría demorar si hay retrasos.',
        'what_can_i_do': 'Puedes verificar la obra con una foto desde un lugar público.'
      },
    },
    'sources': ['src_mef_12b'],
    'actions': ['open_work', 'follow', 'verify'],
  },
  {
    'id': 'n_003',
    'category': 'A02',
    'work_id': 'w_009',
    'created_at': '2026-12-08T05:10:00Z',
    'read_at': '2026-12-08T14:00:00Z',
    'event': {
      'id': 'evt_003',
      'type': 'A02',
      'event_date': '2026-12-08',
      'what_changed': 'Avance físico reportado 22 % frente a 40 % programado.',
      'changes': [
        {'field': 'physical_actual', 'label': 'Avance físico real', 'old': 18, 'new': 22}
      ],
      'documented_causes': [],
      'possible_impacts': ['La obra podría no terminar en el plazo vigente.'],
      'suggested_actions': ['Solicitar a la entidad información sobre el cronograma.'],
      'orientation': {
        'what_happened': 'La obra avanza más lento de lo programado.',
        'why': 'No hay una causa documentada en las fuentes revisadas.',
        'how_it_affects_me': 'El muro de contención podría demorar en estar listo.',
        'what_can_i_do': 'Puedes pedir aclaración a la municipalidad o preparar un reporte.'
      },
      'disclaimer': 'Un retraso no constituye por sí mismo una irregularidad.',
    },
    'sources': ['src_mef_12b'],
    'actions': ['open_work', 'verify', 'prepare_report'],
  },
];
