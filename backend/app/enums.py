from enum import StrEnum


class WorkStatus(StrEnum):
    POR_INICIAR = "por_iniciar"
    EN_EJECUCION = "en_ejecucion"
    PARALIZADA = "paralizada"
    CULMINADA = "culminada"
    DESCONOCIDO = "desconocido"


class GeoQuality(StrEnum):
    VALID = "valid"
    DOUBTFUL = "doubtful"
    INVALID = "invalid"


class AlertCategory(StrEnum):
    A01 = "A01"
    A02 = "A02"
    A03 = "A03"
    A04 = "A04"
    A05 = "A05"
    A06 = "A06"
    A07 = "A07"
    A08 = "A08"
    A09 = "A09"
    A10 = "A10"
    A11 = "A11"


class ObservationCode(StrEnum):
    OBS01 = "OBS01"
    OBS02 = "OBS02"
    OBS03 = "OBS03"
    OBS04 = "OBS04"
    OBS05 = "OBS05"
    OBS06 = "OBS06"
    OBS07 = "OBS07"
    OBS08 = "OBS08"
    OBS09 = "OBS09"
    OBS10 = "OBS10"
    OBS11 = "OBS11"
    OBS12 = "OBS12"


class AnalysisStatus(StrEnum):
    PENDING = "pending"
    RUNNING = "running"
    DONE = "done"
    FAILED = "failed"


class AnalysisResult(StrEnum):
    COMPATIBLE = "compatible"
    POSSIBLE_INCONSISTENCY = "possible_inconsistency"
    INSUFFICIENT = "insufficient"


class Priority(StrEnum):
    INFORMATIVA = "informativa"
    SEGUIMIENTO = "seguimiento"
    ATENCION = "atencion"
    ATENCION_PRIORITARIA = "atencion_prioritaria"


class Channel(StrEnum):
    INBOX = "inbox"
    PUSH = "push"
    EMAIL = "email"


class Frequency(StrEnum):
    IMMEDIATE = "immediate"
    DAILY = "daily"
    WEEKLY = "weekly"


class DeliveryStatus(StrEnum):
    PENDING = "pending"
    SENT = "sent"
    FAILED = "failed"


class ReportStatus(StrEnum):
    DRAFT = "draft"
    CONFIRMED = "confirmed"


class EvidenceVisibility(StrEnum):
    PRIVATE = "private"
    COMMUNITY = "community"


VALID_RADIUS_KM = {1, 2, 5, 10}

ALERT_CATEGORIES_CATALOG = [
    {"code": "A01", "label": "Nueva obra"},
    {"code": "A02", "label": "Obra atrasada"},
    {"code": "A03", "label": "Obra paralizada"},
    {"code": "A04", "label": "Obra próxima a vencer"},
    {"code": "A05", "label": "Plazo vencido"},
    {"code": "A06", "label": "Aumento de presupuesto"},
    {"code": "A07", "label": "Posible inconsistencia"},
    {"code": "A08", "label": "Obra reactivada"},
    {"code": "A09", "label": "Obra culminada"},
    {"code": "A10", "label": "Sin inconsistencias detectadas"},
    {"code": "A11", "label": "Obra actualizada"},
]

ALERT_LABELS = {item["code"]: item["label"] for item in ALERT_CATEGORIES_CATALOG}

OBSERVATIONS_CATALOG = [
    {"code": "OBS01", "label": "Veo personas trabajando"},
    {"code": "OBS02", "label": "Veo maquinaria en funcionamiento"},
    {"code": "OBS03", "label": "Veo materiales de construcción"},
    {"code": "OBS04", "label": "Veo trabajos de construcción en curso"},
    {"code": "OBS05", "label": "No observo actividad en este momento"},
    {"code": "OBS06", "label": "Veo estructuras deterioradas"},
    {"code": "OBS07", "label": "La obra está cerrada o cercada"},
    {"code": "OBS08", "label": "Veo un cartel informativo de la obra"},
    {"code": "OBS09", "label": "Veo elementos aparentemente inconclusos"},
    {"code": "OBS10", "label": "La obra parece terminada"},
    {"code": "OBS11", "label": "Veo personas utilizando la infraestructura"},
    {"code": "OBS12", "label": "No puedo observar el interior de la obra"},
]

OBSERVATION_LABELS = {item["code"]: item["label"] for item in OBSERVATIONS_CATALOG}

LIMA_DISTRICTS = {
    "san juan de lurigancho": {"name": "San Juan de Lurigancho", "province": "Lima", "department": "Lima", "lat": -11.985, "lon": -77.003},
    "comas": {"name": "Comas", "province": "Lima", "department": "Lima", "lat": -11.938, "lon": -77.058},
    "ate": {"name": "Ate", "province": "Lima", "department": "Lima", "lat": -12.025, "lon": -76.918},
    "villa el salvador": {"name": "Villa El Salvador", "province": "Lima", "department": "Lima", "lat": -12.213, "lon": -76.937},
    "san martin de porres": {"name": "San Martín de Porres", "province": "Lima", "department": "Lima", "lat": -11.995, "lon": -77.081},
    "lima": {"name": "Lima", "province": "Lima", "department": "Lima", "lat": -12.046, "lon": -77.043},
    "miraflores": {"name": "Miraflores", "province": "Lima", "department": "Lima", "lat": -12.119, "lon": -77.029},
    "san isidro": {"name": "San Isidro", "province": "Lima", "department": "Lima", "lat": -12.097, "lon": -77.037},
    "surco": {"name": "Santiago de Surco", "province": "Lima", "department": "Lima", "lat": -12.145, "lon": -76.991},
    "santiago de surco": {"name": "Santiago de Surco", "province": "Lima", "department": "Lima", "lat": -12.145, "lon": -76.991},
    "los olivos": {"name": "Los Olivos", "province": "Lima", "department": "Lima", "lat": -11.961, "lon": -77.071},
    "callao": {"name": "Callao", "province": "Callao", "department": "Callao", "lat": -12.052, "lon": -77.125},
    "chorrillos": {"name": "Chorrillos", "province": "Lima", "department": "Lima", "lat": -12.178, "lon": -77.015},
    "san miguel": {"name": "San Miguel", "province": "Lima", "department": "Lima", "lat": -12.077, "lon": -77.089},
    "jesus maria": {"name": "Jesús María", "province": "Lima", "department": "Lima", "lat": -12.075, "lon": -77.049},
    "la molina": {"name": "La Molina", "province": "Lima", "department": "Lima", "lat": -12.083, "lon": -76.942},
    "villa maria del triunfo": {"name": "Villa María del Triunfo", "province": "Lima", "department": "Lima", "lat": -12.163, "lon": -76.943},
    "san juan de miraflores": {"name": "San Juan de Miraflores", "province": "Lima", "department": "Lima", "lat": -12.159, "lon": -76.970},
    "el agustino": {"name": "El Agustino", "province": "Lima", "department": "Lima", "lat": -12.043, "lon": -77.001},
    "santa anita": {"name": "Santa Anita", "province": "Lima", "department": "Lima", "lat": -12.044, "lon": -76.971},
    "independencia": {"name": "Independencia", "province": "Lima", "department": "Lima", "lat": -11.991, "lon": -77.054},
    "rimac": {"name": "Rímac", "province": "Lima", "department": "Lima", "lat": -12.025, "lon": -77.035},
    "puente piedra": {"name": "Puente Piedra", "province": "Lima", "department": "Lima", "lat": -11.866, "lon": -77.077},
    "lurigancho": {"name": "Lurigancho", "province": "Lima", "department": "Lima", "lat": -11.943, "lon": -76.697},
}
