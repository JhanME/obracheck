from datetime import date, datetime, timedelta
from sqlalchemy.orm import Session

from app.config import get_settings
from app.enums import AlertCategory, Priority, WorkStatus
from app.models import Event, Extension, Snapshot, Work, utcnow
from app.services.subscriptions import dispatch_event_notifications
from app.utils import lima_today


def _format_pen(amount: float | None) -> str:
    if amount is None:
        return "No disponible"
    return f"S/ {amount:,.2f}".replace(",", " ")


def _create_event(
    db: Session,
    work: Work,
    event_type: str,
    dedup_key: str,
    what_changed: str,
    changes: list[dict],
    priority: str = Priority.INFORMATIVA.value,
    old_snapshot_id: str | None = None,
    new_snapshot_id: str | None = None,
    analysis_id: str | None = None,
    target_user_id: str | None = None,
    simulated: bool = False,
    disclaimer: str | None = None,
    orientation: dict | None = None,
) -> Event | None:
    if db.query(Event).filter(Event.dedup_key == dedup_key).first():
        return None

    payload = {
        "what_changed": what_changed,
        "changes": changes,
        "documented_causes": [],
        "possible_impacts": [],
        "suggested_actions": ["Revisar la ficha de la obra para mayor detalle."],
        "orientation": orientation
        or {
            "what_happened": what_changed,
            "why": "Información registrada en las fuentes oficiales consultadas.",
            "how_it_affects_me": "Puede afectar los plazos o condiciones de la obra en tu zona.",
            "what_can_i_do": "Puedes seguir la obra o verificarla con una foto en campo.",
        },
        "disclaimer": disclaimer,
        "event_date": lima_today().isoformat(),
    }

    ev = Event(
        work_id=work.id,
        type=event_type,
        old_snapshot_id=old_snapshot_id,
        new_snapshot_id=new_snapshot_id,
        analysis_id=analysis_id,
        payload=payload,
        priority=priority,
        detected_at=utcnow(),
        dedup_key=dedup_key,
        target_user_id=target_user_id,
        simulated=simulated,
    )
    db.add(ev)
    db.flush()
    dispatch_event_notifications(db, ev, work)
    return ev


def evaluate_snapshot_transition(
    db: Session,
    work: Work,
    prev: Snapshot | None,
    cur: Snapshot,
    simulated: bool = False,
) -> list[Event]:
    """Motor determinista A01–A11 comparando snapshot previo y nuevo."""
    settings = get_settings()
    events: list[Event] = []
    today = lima_today()

    # A01: Nueva obra
    if prev is None:
        ev = _create_event(
            db,
            work,
            AlertCategory.A01.value,
            f"A01:{work.id}",
            f"Se registró la obra '{work.name}' en el monitoreo.",
            [{"field": "status", "label": "Estado", "old": None, "new": cur.status}],
            priority=Priority.INFORMATIVA.value,
            new_snapshot_id=cur.id,
            simulated=simulated,
        )
        if ev:
            events.append(ev)
        # También evaluar A04/A05 si aplica en el primer snapshot
        events.extend(evaluate_deadlines_for_work(db, work, cur, today, simulated=simulated))
        return events

    specific_triggered = False

    # A02: Obra atrasada
    if cur.physical_actual is not None and cur.physical_planned is not None:
        cur_behind = cur.physical_actual < (cur.physical_planned - settings.tol_atraso_pp)
        prev_behind = (
            prev.physical_actual is not None
            and prev.physical_planned is not None
            and prev.physical_actual < (prev.physical_planned - settings.tol_atraso_pp)
        )
        if cur_behind and not prev_behind:
            specific_triggered = True
            ev = _create_event(
                db,
                work,
                AlertCategory.A02.value,
                f"A02:{work.id}:{cur.observed_at:%Y-%m}",
                f"Avance físico real ({cur.physical_actual}%) por debajo del programado ({cur.physical_planned}%).",
                [
                    {
                        "field": "physical_actual",
                        "label": "Avance físico real",
                        "old": prev.physical_actual,
                        "new": cur.physical_actual,
                    }
                ],
                priority=Priority.ATENCION.value,
                old_snapshot_id=prev.id,
                new_snapshot_id=cur.id,
                simulated=simulated,
            )
            if ev:
                events.append(ev)

    # A03: Obra paralizada
    if prev.status != WorkStatus.PARALIZADA.value and cur.status == WorkStatus.PARALIZADA.value:
        specific_triggered = True
        ev = _create_event(
            db,
            work,
            AlertCategory.A03.value,
            f"A03:{work.id}:{cur.id}",
            "El estado oficial de la obra cambió a paralizada.",
            [{"field": "status", "label": "Estado", "old": prev.status, "new": cur.status}],
            priority=Priority.ATENCION_PRIORITARIA.value,
            old_snapshot_id=prev.id,
            new_snapshot_id=cur.id,
            simulated=simulated,
        )
        if ev:
            events.append(ev)

    # A08: Obra reactivada
    if prev.status == WorkStatus.PARALIZADA.value and cur.status == WorkStatus.EN_EJECUCION.value:
        specific_triggered = True
        ev = _create_event(
            db,
            work,
            AlertCategory.A08.value,
            f"A08:{work.id}:{cur.id}",
            "La obra pasó de paralizada a en ejecución.",
            [{"field": "status", "label": "Estado", "old": prev.status, "new": cur.status}],
            priority=Priority.INFORMATIVA.value,
            old_snapshot_id=prev.id,
            new_snapshot_id=cur.id,
            simulated=simulated,
        )
        if ev:
            events.append(ev)

    # A09: Obra culminada
    if prev.status != WorkStatus.CULMINADA.value and cur.status == WorkStatus.CULMINADA.value:
        specific_triggered = True
        ev = _create_event(
            db,
            work,
            AlertCategory.A09.value,
            f"A09:{work.id}",
            "La obra figura como culminada en la fuente oficial.",
            [{"field": "status", "label": "Estado", "old": prev.status, "new": cur.status}],
            priority=Priority.INFORMATIVA.value,
            old_snapshot_id=prev.id,
            new_snapshot_id=cur.id,
            simulated=simulated,
        )
        if ev:
            events.append(ev)

    # A06: Aumento de presupuesto
    if (
        prev.budget_current is not None
        and cur.budget_current is not None
        and cur.budget_current > prev.budget_current
    ):
        specific_triggered = True
        pct = ((cur.budget_current - prev.budget_current) / prev.budget_current) * 100 if prev.budget_current > 0 else 0
        ev = _create_event(
            db,
            work,
            AlertCategory.A06.value,
            f"A06:{work.id}:{cur.budget_current}",
            f"El presupuesto vigente pasó de {_format_pen(prev.budget_current)} a {_format_pen(cur.budget_current)} (+{pct:.1f}%).",
            [
                {
                    "field": "budget_current",
                    "label": "Presupuesto vigente",
                    "old": prev.budget_current,
                    "new": cur.budget_current,
                }
            ],
            priority=Priority.SEGUIMIENTO.value,
            old_snapshot_id=prev.id,
            new_snapshot_id=cur.id,
            simulated=simulated,
            disclaimer="Un aumento de presupuesto no implica por sí mismo una irregularidad.",
        )
        if ev:
            events.append(ev)

    # A04 / A05
    deadline_events = evaluate_deadlines_for_work(db, work, cur, today, simulated=simulated)
    if deadline_events:
        specific_triggered = True
        events.extend(deadline_events)

    # A11: Obra actualizada (cambio relevante no cubierto por otro tipo)
    if not specific_triggered:
        changes = []
        if prev.end_date != cur.end_date:
            changes.append(
                {
                    "field": "end_date",
                    "label": "Plazo vigente",
                    "old": prev.end_date.isoformat() if prev.end_date else None,
                    "new": cur.end_date.isoformat() if cur.end_date else None,
                }
            )
        if prev.status != cur.status:
            changes.append({"field": "status", "label": "Estado", "old": prev.status, "new": cur.status})
        if prev.physical_actual != cur.physical_actual:
            changes.append(
                {
                    "field": "physical_actual",
                    "label": "Avance físico real",
                    "old": prev.physical_actual,
                    "new": cur.physical_actual,
                }
            )
        if changes:
            ev = _create_event(
                db,
                work,
                AlertCategory.A11.value,
                f"A11:{work.id}:{cur.id}",
                "Se actualizaron datos oficiales de la obra.",
                changes,
                priority=Priority.INFORMATIVA.value,
                old_snapshot_id=prev.id,
                new_snapshot_id=cur.id,
                simulated=simulated,
            )
            if ev:
                events.append(ev)

    return events


def evaluate_deadlines_for_work(
    db: Session,
    work: Work,
    cur: Snapshot,
    today: date | None = None,
    simulated: bool = False,
) -> list[Event]:
    """Evalúa A04 (próxima a vencer) y A05 (plazo vencido sin ampliación posterior, T04)."""
    settings = get_settings()
    today = today or lima_today()
    events: list[Event] = []

    if cur.status == WorkStatus.CULMINADA.value or cur.end_date is None:
        return events

    # T04: Verificar si existe una ampliación posterior o un snapshot más reciente con nueva end_date
    newer_ext = (
        db.query(Extension)
        .filter(Extension.work_id == work.id, Extension.new_end_date > cur.end_date)
        .first()
    )
    if newer_ext:
        return events

    days_left = (cur.end_date - today).days

    if 0 <= days_left <= settings.days_near_deadline:
        ev = _create_event(
            db,
            work,
            AlertCategory.A04.value,
            f"A04:{work.id}:{cur.end_date.isoformat()}",
            f"El plazo vigente vence en {days_left} días ({cur.end_date.isoformat()}).",
            [{"field": "end_date", "label": "Plazo vigente", "old": None, "new": cur.end_date.isoformat()}],
            priority=Priority.SEGUIMIENTO.value,
            new_snapshot_id=cur.id,
            simulated=simulated,
        )
        if ev:
            events.append(ev)
    elif -settings.a05_max_days_overdue <= days_left < 0:
        ev = _create_event(
            db,
            work,
            AlertCategory.A05.value,
            f"A05:{work.id}:{cur.end_date.isoformat()}",
            f"El plazo vigente ({cur.end_date.isoformat()}) venció hace {-days_left} días sin ampliación registrada.",
            [{"field": "end_date", "label": "Plazo vigente", "old": None, "new": cur.end_date.isoformat()}],
            priority=Priority.ATENCION.value,
            new_snapshot_id=cur.id,
            simulated=simulated,
        )
        if ev:
            events.append(ev)

    return events


def run_deadline_check_all(db: Session) -> int:
    """Job diario A04/A05. Solo revisa obras cuyo plazo vigente cae en la ventana evaluable."""
    settings = get_settings()
    today = lima_today()
    window_start = today - timedelta(days=settings.a05_max_days_overdue)
    window_end = today + timedelta(days=settings.days_near_deadline)
    works = (
        db.query(Work)
        .filter(
            Work.current_snapshot_id.isnot(None),
            Work.current_end_date.isnot(None),
            Work.current_end_date >= window_start,
            Work.current_end_date <= window_end,
            Work.current_status != WorkStatus.CULMINADA.value,
        )
        .all()
    )
    count = 0
    for w in works:
        latest = db.get(Snapshot, w.current_snapshot_id)
        if latest:
            count += len(evaluate_deadlines_for_work(db, w, latest, today))
    db.commit()
    return count
