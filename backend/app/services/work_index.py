"""Mantiene los campos derivados de `Work` usados para filtrar y listar en SQL."""

from datetime import datetime, timezone

from app.models import Snapshot, Work
from app.utils import normalize_text

LOCATION_NOTES = {
    "investment": (
        "Ubicación aproximada: es el punto georreferenciado de la inversión en GeoInvierte (MEF), "
        "no la ubicación exacta de la obra. Varias obras de una misma inversión comparten el punto."
    ),
}


def split_districts(raw: str | None) -> list[str]:
    if not raw:
        return []
    return [d.strip() for d in str(raw).split("|") if d.strip()]


def refresh_work_search_fields(work: Work, districts: list[str] | None = None) -> None:
    work.search_text = " ".join(
        p for p in (
            work.name_normalized or normalize_text(work.name),
            normalize_text(work.cui),
            normalize_text(work.entity),
            normalize_text(work.contract_id),
        ) if p
    )
    names = districts if districts is not None else split_districts(work.district)
    normalized = [normalize_text(d) for d in names if normalize_text(d)]
    work.districts_norm = f"|{'|'.join(normalized)}|" if normalized else None


def work_district_keys(work: Work) -> set[str]:
    if work.districts_norm:
        return {d for d in work.districts_norm.split("|") if d}
    key = normalize_text(work.district)
    return {key} if key else set()


def _aware(dt: datetime | None) -> datetime | None:
    if dt is None:
        return None
    return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def is_newer_or_equal(candidate: Snapshot, reference: Snapshot | None) -> bool:
    if reference is None:
        return True
    c, r = _aware(candidate.observed_at), _aware(reference.observed_at)
    if c is None or r is None:
        return True
    return c >= r


def apply_snapshot_to_work(work: Work, snap: Snapshot) -> None:
    work.current_snapshot_id = snap.id
    work.current_status = snap.status
    work.current_end_date = snap.end_date
    work.current_physical_planned = snap.physical_planned
    work.current_physical_actual = snap.physical_actual
