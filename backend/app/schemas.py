from pydantic import BaseModel, Field, model_validator

from app.enums import VALID_RADIUS_KM

VALID_CATEGORIES = {f"A{i:02d}" for i in range(1, 12)}
VALID_CHANNELS = {"push", "email"}
VALID_FREQUENCIES = {"immediate", "daily", "weekly"}


class PointSchema(BaseModel):
    lat: float
    lon: float


class SubscriptionUpdate(BaseModel):
    enabled: bool = True
    follow_enabled: bool = True
    work_ids: list[str] = Field(default_factory=list)
    radius_enabled: bool = False
    center: PointSchema | None = None
    radius_km: int = 2
    districts_enabled: bool = False
    districts: list[str] = Field(default_factory=list)
    categories: list[str] = Field(default_factory=lambda: sorted(VALID_CATEGORIES))
    priority_filter: str | None = None
    channels: list[str] = Field(default_factory=lambda: ["push"])
    frequency: str = "immediate"

    @model_validator(mode="after")
    def validate_rules(self) -> "SubscriptionUpdate":
        if self.radius_km not in VALID_RADIUS_KM:
            raise ValueError("El radio debe ser 1, 2, 5 o 10 km.")
        if self.radius_enabled and self.center is None:
            raise ValueError("El centro (lat, lon) es obligatorio cuando radius_enabled es true.")
        if self.districts_enabled and not self.districts:
            raise ValueError("Debes indicar al menos un distrito cuando districts_enabled es true.")
        if not set(self.categories).issubset(VALID_CATEGORIES):
            raise ValueError("Categorías inválidas. Solo se permiten A01–A11.")
        if not set(self.channels).issubset(VALID_CHANNELS):
            raise ValueError("Canales inválidos. Solo se permiten push o email.")
        if self.frequency not in VALID_FREQUENCIES:
            raise ValueError("Frecuencia inválida. Usa immediate, daily o weekly.")
        return self


class UserPatch(BaseModel):
    display_name: str | None = None
    email: str | None = None  # correo para recibir alertas
    consent: bool | None = None
    preferences: dict | None = None


class DeviceRegister(BaseModel):
    fcm_token: str
    platform: str = "android"


class NotificationPatch(BaseModel):
    read: bool


class ReportCreate(BaseModel):
    work_id: str
    event_id: str | None = None
    analysis_id: str | None = None
    evidence_ids: list[str] = Field(default_factory=list)

    @model_validator(mode="after")
    def at_least_one_ref(self) -> "ReportCreate":
        if not self.event_id and not self.analysis_id and not self.evidence_ids:
            raise ValueError("Debes incluir al menos event_id, analysis_id o evidence_ids.")
        return self


class ReportPatch(BaseModel):
    fields: dict | None = None
    evidence_ids: list[str] | None = None


class SimulateEventRequest(BaseModel):
    work_id: str
    changes: dict
    note: str | None = None


class ChatRequest(BaseModel):
    question: str
    history: list[dict] = Field(default_factory=list)
