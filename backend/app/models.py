from datetime import date, datetime, timezone
from uuid import uuid4

from sqlalchemy import (
    JSON,
    Boolean,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    Text,
    Index,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base


def gen_id(prefix: str) -> str:
    return f"{prefix}_{uuid4().hex[:10]}"


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class User(Base):
    __tablename__ = "users"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("u"))
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(255), default="")
    display_name: Mapped[str] = mapped_column(String(120), default="Ciudadano Demo")
    consent: Mapped[bool] = mapped_column(Boolean, default=True)
    consent_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    preferences: Mapped[dict] = mapped_column(JSON, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    subscription: Mapped["Subscription | None"] = relationship(back_populates="user", uselist=False)


class Device(Base):
    __tablename__ = "devices"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("dev"))
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    fcm_token: Mapped[str] = mapped_column(String(512), unique=True)
    platform: Mapped[str] = mapped_column(String(32), default="android")
    last_seen_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class Source(Base):
    __tablename__ = "sources"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    url: Mapped[str | None] = mapped_column(String(512), nullable=True)
    institution: Mapped[str] = mapped_column(String(200))
    published_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    fetched_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    checksum: Mapped[str | None] = mapped_column(String(64), nullable=True)


class Ingestion(Base):
    __tablename__ = "ingestions"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("ing"))
    file_name: Mapped[str] = mapped_column(String(255))
    source_label: Mapped[str] = mapped_column(String(120), default="csv")
    status: Mapped[str] = mapped_column(String(32), default="processing")
    stats: Mapped[dict] = mapped_column(JSON, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class Work(Base):
    __tablename__ = "works"
    __table_args__ = (Index("ix_works_geo_lat_lon", "geo_quality", "lat", "lon"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("w"))
    cui: Mapped[str | None] = mapped_column(String(32), index=True, nullable=True)
    contract_id: Mapped[str | None] = mapped_column(String(64), index=True, nullable=True)
    name: Mapped[str] = mapped_column(String(500))
    name_normalized: Mapped[str] = mapped_column(String(500), index=True)
    entity: Mapped[str | None] = mapped_column(String(255), nullable=True)
    department: Mapped[str | None] = mapped_column(String(100), nullable=True)
    province: Mapped[str | None] = mapped_column(String(100), nullable=True)
    district: Mapped[str | None] = mapped_column(String(100), index=True, nullable=True)
    address: Mapped[str | None] = mapped_column(String(500), nullable=True)
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    geo_quality: Mapped[str] = mapped_column(String(16), default="invalid", index=True)
    first_seen_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    last_updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    # Identificador estable en el dataset de origen (p. ej. id_obra_interno de obras_lima).
    external_id: Mapped[str | None] = mapped_column(String(64), index=True, nullable=True)
    # Procedencia del punto: "work" (coordenada propia de la obra) | "investment" (punto de la
    # inversión en GeoInvierte, aproximado) | None (sin ubicación).
    location_source: Mapped[str | None] = mapped_column(String(16), nullable=True)
    # monto_obra de INFOBRAS: no equivale a presupuesto inicial ni a monto contratado.
    reported_amount: Mapped[float | None] = mapped_column(Float, nullable=True)
    # Atributos descriptivos de la fuente (tipo de obra, contratista, url de ficha...).
    extra: Mapped[dict | None] = mapped_column(JSON, nullable=True)

    # Campos derivados para filtrar en SQL sin recorrer obras en Python.
    search_text: Mapped[str | None] = mapped_column(Text, nullable=True)
    districts_norm: Mapped[str | None] = mapped_column(String(500), nullable=True)  # "|ate|la molina|"
    current_snapshot_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    current_status: Mapped[str | None] = mapped_column(String(32), index=True, nullable=True)
    current_end_date: Mapped[date | None] = mapped_column(Date, index=True, nullable=True)
    current_physical_planned: Mapped[float | None] = mapped_column(Float, nullable=True)
    current_physical_actual: Mapped[float | None] = mapped_column(Float, nullable=True)

    snapshots: Mapped[list["Snapshot"]] = relationship(
        back_populates="work", order_by="desc(Snapshot.observed_at)"
    )
    extensions: Mapped[list["Extension"]] = relationship(back_populates="work")
    incidents: Mapped[list["Incident"]] = relationship(back_populates="work")
    documents: Mapped[list["Document"]] = relationship(back_populates="work")
    control_reports: Mapped[list["ControlReport"]] = relationship(back_populates="work")


class Snapshot(Base):
    __tablename__ = "snapshots"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("s"))
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    ingestion_id: Mapped[str | None] = mapped_column(
        ForeignKey("ingestions.id", ondelete="SET NULL"), nullable=True
    )
    status: Mapped[str] = mapped_column(String(32), default="desconocido")
    budget_initial: Mapped[float | None] = mapped_column(Float, nullable=True)
    budget_current: Mapped[float | None] = mapped_column(Float, nullable=True)
    start_date: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    end_date: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    original_end_date: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    physical_planned: Mapped[float | None] = mapped_column(Float, nullable=True)
    physical_actual: Mapped[float | None] = mapped_column(Float, nullable=True)
    financial_progress: Mapped[float | None] = mapped_column(Float, nullable=True)
    source_id: Mapped[str] = mapped_column(String(64), default="src_csv")
    field_sources: Mapped[dict] = mapped_column(JSON, default=dict)
    observed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
    hash: Mapped[str] = mapped_column(String(64), index=True)

    work: Mapped["Work"] = relationship(back_populates="snapshots")


class Extension(Base):
    __tablename__ = "extensions"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("ext"))
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    days: Mapped[int] = mapped_column(Integer)
    new_end_date: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    approved_at: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    source_id: Mapped[str] = mapped_column(String(64))

    work: Mapped["Work"] = relationship(back_populates="extensions")


class Incident(Base):
    __tablename__ = "incidents"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("inc"))
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    date: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    type: Mapped[str] = mapped_column(String(120))
    description: Mapped[str] = mapped_column(Text)
    source_id: Mapped[str] = mapped_column(String(64))

    work: Mapped["Work"] = relationship(back_populates="incidents")


class Document(Base):
    __tablename__ = "documents"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("doc"))
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(255))
    type: Mapped[str] = mapped_column(String(64))
    url: Mapped[str | None] = mapped_column(String(512), nullable=True)
    published_at: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    source_id: Mapped[str] = mapped_column(String(64))

    work: Mapped["Work"] = relationship(back_populates="documents")


class ControlReport(Base):
    __tablename__ = "control_reports"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("cr"))
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(255))
    situation: Mapped[str] = mapped_column(Text)
    url: Mapped[str | None] = mapped_column(String(512), nullable=True)
    published_at: Mapped[datetime | None] = mapped_column(Date, nullable=True)
    source_id: Mapped[str] = mapped_column(String(64))

    work: Mapped["Work"] = relationship(back_populates="control_reports")


class Evidence(Base):
    __tablename__ = "evidences"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("ev"))
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    photo_key: Mapped[str] = mapped_column(String(255))
    photo_subject: Mapped[str | None] = mapped_column(String(32), nullable=True)
    captured_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    lat: Mapped[float | None] = mapped_column(Float, nullable=True)
    lon: Mapped[float | None] = mapped_column(Float, nullable=True)
    location_accuracy_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    observations: Mapped[list] = mapped_column(JSON, default=list)
    notes: Mapped[str | None] = mapped_column(Text, nullable=True)
    visibility: Mapped[str] = mapped_column(String(16), default="private")
    distance_to_work_m: Mapped[float | None] = mapped_column(Float, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class Analysis(Base):
    __tablename__ = "analyses"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("an"))
    evidence_id: Mapped[str] = mapped_column(ForeignKey("evidences.id", ondelete="CASCADE"), index=True)
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    snapshot_id: Mapped[str | None] = mapped_column(
        ForeignKey("snapshots.id", ondelete="SET NULL"), nullable=True
    )
    status: Mapped[str] = mapped_column(String(16), default="pending")
    result: Mapped[str | None] = mapped_column(String(32), nullable=True)
    summary: Mapped[str | None] = mapped_column(Text, nullable=True)
    findings: Mapped[list] = mapped_column(JSON, default=list)
    limitations: Mapped[list] = mapped_column(JSON, default=list)
    documented_causes: Mapped[list] = mapped_column(JSON, default=list)
    possible_impacts: Mapped[list] = mapped_column(JSON, default=list)
    suggested_actions: Mapped[list] = mapped_column(JSON, default=list)
    priority_suggestion: Mapped[str | None] = mapped_column(String(32), nullable=True)
    observations_used: Mapped[list] = mapped_column(JSON, default=list)
    notes_used: Mapped[bool] = mapped_column(Boolean, default=False)
    model_version: Mapped[str | None] = mapped_column(String(64), nullable=True)
    raw_output: Mapped[str | None] = mapped_column(Text, nullable=True)
    error: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    simulated: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class Subscription(Base):
    __tablename__ = "subscriptions"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("sub"))
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), unique=True)
    enabled: Mapped[bool] = mapped_column(Boolean, default=True)
    follow_enabled: Mapped[bool] = mapped_column(Boolean, default=True)
    work_ids: Mapped[list] = mapped_column(JSON, default=list)
    radius_enabled: Mapped[bool] = mapped_column(Boolean, default=False)
    center: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    radius_km: Mapped[int] = mapped_column(Integer, default=2)
    districts_enabled: Mapped[bool] = mapped_column(Boolean, default=True)
    districts: Mapped[list] = mapped_column(JSON, default=lambda: ["San Juan de Lurigancho"])
    categories: Mapped[list] = mapped_column(
        JSON,
        default=lambda: ["A01", "A02", "A03", "A04", "A05", "A06", "A07", "A08", "A09", "A10", "A11"],
    )
    priority_filter: Mapped[str | None] = mapped_column(String(32), nullable=True)
    channels: Mapped[list] = mapped_column(JSON, default=lambda: ["push"])
    frequency: Mapped[str] = mapped_column(String(16), default="immediate")
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    user: Mapped["User"] = relationship(back_populates="subscription")


class Event(Base):
    __tablename__ = "events"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("evt"))
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    type: Mapped[str] = mapped_column(String(8), index=True)
    old_snapshot_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    new_snapshot_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    analysis_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    payload: Mapped[dict] = mapped_column(JSON, default=dict)
    priority: Mapped[str] = mapped_column(String(32), default="informativa")
    detected_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
    dedup_key: Mapped[str] = mapped_column(String(128), unique=True)
    target_user_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    simulated: Mapped[bool] = mapped_column(Boolean, default=False)


class Notification(Base):
    __tablename__ = "notifications"
    __table_args__ = (
        UniqueConstraint("event_id", "user_id", "channel", name="uq_notif_event_user_channel"),
        Index("ix_notifications_user_read", "user_id", "read_at"),
    )

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("n"))
    event_id: Mapped[str] = mapped_column(ForeignKey("events.id", ondelete="CASCADE"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    channel: Mapped[str] = mapped_column(String(16), default="inbox")
    status: Mapped[str] = mapped_column(String(16), default="sent")
    matched_by: Mapped[list] = mapped_column(JSON, default=list)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    sent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    last_error: Mapped[str | None] = mapped_column(Text, nullable=True)


class Report(Base):
    __tablename__ = "reports"

    id: Mapped[str] = mapped_column(String(32), primary_key=True, default=lambda: gen_id("rep"))
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    event_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    analysis_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    evidence_ids: Mapped[list] = mapped_column(JSON, default=list)
    fields: Mapped[dict] = mapped_column(JSON, default=dict)
    status: Mapped[str] = mapped_column(String(16), default="draft")
    pdf_key: Mapped[str | None] = mapped_column(String(255), nullable=True)
    generated_by: Mapped[str] = mapped_column(String(64), default="template")
    simulated: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class MediaSearch(Base):
    """Estado de la búsqueda de menciones en medios de una obra (caché + polling)."""

    __tablename__ = "media_searches"

    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), primary_key=True)
    status: Mapped[str] = mapped_column(String(16), default="pending")  # pending|running|done|failed
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    searched_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    algo_version: Mapped[str | None] = mapped_column(String(16), nullable=True)
    queries: Mapped[list] = mapped_column(JSON, default=list)
    social_checked: Mapped[bool] = mapped_column(Boolean, default=False)
    social_reason: Mapped[str | None] = mapped_column(String(64), nullable=True)
    ai_checked: Mapped[bool] = mapped_column(Boolean, default=False)
    error: Mapped[str | None] = mapped_column(Text, nullable=True)


class MediaMention(Base):
    """Nota de prensa / TV o publicación en redes relacionada (no verificada) con una obra."""

    __tablename__ = "media_mentions"

    id: Mapped[str] = mapped_column(String(40), primary_key=True)
    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), index=True)
    kind: Mapped[str] = mapped_column(String(16))  # news | social
    source_type: Mapped[str] = mapped_column(String(16))  # medio | oficial | red_social
    source_name: Mapped[str | None] = mapped_column(String(200), nullable=True)
    source_domain: Mapped[str | None] = mapped_column(String(200), nullable=True)
    title: Mapped[str] = mapped_column(String(500))
    url: Mapped[str] = mapped_column(String(1000))
    published_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    snippet: Mapped[str | None] = mapped_column(Text, nullable=True)
    image_url: Mapped[str | None] = mapped_column(String(1000), nullable=True)
    relevance: Mapped[str] = mapped_column(String(16))  # alta | media
    score: Mapped[float] = mapped_column(Float, default=0.0)
    match_terms: Mapped[list] = mapped_column(JSON, default=list)
    contains_allegations: Mapped[bool] = mapped_column(Boolean, default=False)
    provider: Mapped[str] = mapped_column(String(32))
    fetched_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class WorkExplanation(Base):
    """Explicación generada en el servidor; se reutiliza mientras los datos de la obra no cambien."""

    __tablename__ = "work_explanations"

    work_id: Mapped[str] = mapped_column(ForeignKey("works.id", ondelete="CASCADE"), primary_key=True)
    context_hash: Mapped[str] = mapped_column(String(64))
    prompt_version: Mapped[str] = mapped_column(String(32))
    payload: Mapped[dict] = mapped_column(JSON, default=dict)
    model_version: Mapped[str | None] = mapped_column(String(64), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
