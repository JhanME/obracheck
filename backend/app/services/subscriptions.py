from sqlalchemy.orm import Session

from app.enums import Channel, DeliveryStatus, Frequency, GeoQuality, Priority
from app.models import Event, Notification, Subscription, Work, utcnow
from app.services.work_index import work_district_keys
from app.utils import haversine_km, normalize_text

PRIORITY_ORDER = {
    Priority.INFORMATIVA.value: 0,
    Priority.SEGUIMIENTO.value: 1,
    Priority.ATENCION.value: 2,
    Priority.ATENCION_PRIORITARIA.value: 3,
}


def _priority_meets(event_priority: str, filter_priority: str | None) -> bool:
    if not filter_priority:
        return True
    return PRIORITY_ORDER.get(event_priority, 0) >= PRIORITY_ORDER.get(filter_priority, 0)


def _create_notif_if_missing(
    db: Session,
    event_id: str,
    user_id: str,
    channel: str,
    status: str,
    matched_by: list[str],
) -> None:
    existing = (
        db.query(Notification)
        .filter(
            Notification.event_id == event_id,
            Notification.user_id == user_id,
            Notification.channel == channel,
        )
        .first()
    )
    if existing:
        return
    notif = Notification(
        event_id=event_id,
        user_id=user_id,
        channel=channel,
        status=status,
        matched_by=matched_by,
        sent_at=utcnow() if status == DeliveryStatus.SENT.value else None,
    )
    db.add(notif)


def dispatch_event_notifications(db: Session, event: Event, work: Work) -> int:
    """Evalúa suscripciones y crea notificaciones sin duplicar por (event_id, user_id, channel)."""
    created_count = 0

    # A10: Sin inconsistencias -> solo al autor de la evidencia
    if event.type == "A10" and event.target_user_id:
        _create_notif_if_missing(
            db,
            event.id,
            event.target_user_id,
            Channel.INBOX.value,
            DeliveryStatus.SENT.value,
            ["author"],
        )
        return 1

    subs = db.query(Subscription).filter(Subscription.enabled.is_(True)).all()
    work_districts = work_district_keys(work)

    for sub in subs:
        if event.type not in (sub.categories or []):
            continue
        if not _priority_meets(event.priority, sub.priority_filter):
            continue

        matched_by: list[str] = []

        if sub.follow_enabled and work.id in (sub.work_ids or []):
            matched_by.append("follow")

        if (
            sub.radius_enabled
            and sub.center
            and work.geo_quality == GeoQuality.VALID.value
            and work.lat is not None
            and work.lon is not None
        ):
            c_lat = sub.center.get("lat")
            c_lon = sub.center.get("lon")
            if c_lat is not None and c_lon is not None:
                if haversine_km(work.lat, work.lon, c_lat, c_lon) <= (sub.radius_km or 2):
                    matched_by.append("radius")

        if sub.districts_enabled and work_districts:
            sub_districts_norm = {normalize_text(d) for d in (sub.districts or [])}
            if work_districts & sub_districts_norm:
                matched_by.append("district")

        if not matched_by:
            continue

        # Siempre crear notificación en inbox
        _create_notif_if_missing(
            db,
            event.id,
            sub.user_id,
            Channel.INBOX.value,
            DeliveryStatus.SENT.value,
            matched_by,
        )
        created_count += 1

        # Encolar canales externos (push / email)
        for ch in sub.channels or []:
            if ch in (Channel.PUSH.value, Channel.EMAIL.value):
                # En modo demo/inmediato quedan pending para el worker o sent si no hay proveedor
                status = (
                    DeliveryStatus.PENDING.value
                    if sub.frequency == Frequency.IMMEDIATE.value
                    else DeliveryStatus.PENDING.value
                )
                _create_notif_if_missing(db, event.id, sub.user_id, ch, status, matched_by)

    return created_count
