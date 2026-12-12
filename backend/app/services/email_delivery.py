"""Entrega de alertas por correo (SMTP, p. ej. Gmail con contraseña de aplicación).

Las notificaciones del canal `email` se crean en estado `pending` y este módulo las envía desde el
scheduler. Nunca se marca `sent` sin haber enviado de verdad: sin SMTP configurado o sin correo del
usuario quedan `failed` con el motivo en `last_error`.
"""

import logging
import re
import smtplib
from email.message import EmailMessage
from email.utils import formataddr

from sqlalchemy.orm import Session

from app.config import get_settings
from app.enums import ALERT_LABELS, Channel, DeliveryStatus
from app.models import Event, Notification, User, Work, utcnow

logger = logging.getLogger(__name__)

MAX_ATTEMPTS = 3
BATCH_SIZE = 20  # Gmail limita a ~500 correos/día por cuenta
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$")
# Correos que no son de personas reales: el usuario demo nace con uno de estos.
UNDELIVERABLE_DOMAINS = ("obracheck.pe", "example.com", "example.org", "localhost", "test")


def smtp_configured() -> bool:
    s = get_settings()
    return bool(s.smtp_host and s.smtp_user and s.smtp_password)


def is_valid_email(email: str | None) -> bool:
    return bool(email) and bool(EMAIL_RE.match(email))


def is_deliverable(email: str | None) -> bool:
    if not is_valid_email(email):
        return False
    domain = email.rsplit("@", 1)[1].lower()
    return not any(domain == d or domain.endswith("." + d) for d in UNDELIVERABLE_DOMAINS)


def _sender() -> str:
    s = get_settings()
    # Gmail reescribe el remitente si no es la propia cuenta: usar la cuenta autenticada.
    address = s.smtp_from if is_deliverable(s.smtp_from) else s.smtp_user
    return formataddr(("ObraCheck – Vigía de Obras", address))


def send_message(msg: EmailMessage) -> None:
    s = get_settings()
    if s.smtp_port == 465:
        server = smtplib.SMTP_SSL(s.smtp_host, s.smtp_port, timeout=20)
    else:
        server = smtplib.SMTP(s.smtp_host, s.smtp_port, timeout=20)
    with server:
        if s.smtp_port != 465:
            server.starttls()
        server.login(s.smtp_user, s.smtp_password)
        server.send_message(msg)


def build_alert_email(to: str, event: Event, work: Work) -> EmailMessage:
    payload = event.payload or {}
    label = ALERT_LABELS.get(event.type, "Alerta")
    what = payload.get("what_changed") or "Hubo un cambio en los datos oficiales de esta obra."
    lines = [
        f"{label}: {work.name}",
        "",
        what,
    ]
    changes = payload.get("changes") or []
    if changes:
        lines += ["", "Cambios:"]
        for c in changes[:5]:
            if isinstance(c, dict):
                old, new = (c.get(k) if c.get(k) not in (None, "") else "—" for k in ("old", "new"))
                lines.append(f"- {c.get('label') or c.get('field', '')}: {old} → {new}")
    actions = payload.get("suggested_actions") or []
    if actions:
        lines += ["", "Acciones sugeridas:"] + [f"- {a}" for a in actions[:3]]
    if work.district:
        lines += ["", f"Distrito: {work.district}"]
    show_label = event.simulated and get_settings().email_simulated_label
    if show_label:
        lines += ["", "[SIMULADO] Esta alerta se generó en modo demostración."]
    lines += [
        "",
        "Esta alerta se basa en datos oficiales y no implica por sí misma una irregularidad.",
        "Recibes este correo porque sigues esta obra o su zona en ObraCheck. "
        "Puedes desactivar los correos en la app (Perfil › Alertas).",
    ]

    msg = EmailMessage()
    msg["Subject"] = f"{'[SIMULADO] ' if show_label else ''}{label}: {work.name[:90]}"
    msg["From"] = _sender()
    msg["To"] = to
    msg.set_content("\n".join(lines))
    return msg


def build_test_email(to: str) -> EmailMessage:
    msg = EmailMessage()
    msg["Subject"] = "ObraCheck: correo de prueba"
    msg["From"] = _sender()
    msg["To"] = to
    msg.set_content("Si lees esto, el envío de alertas por correo de ObraCheck funciona.")
    return msg


def _fail(notif: Notification, reason: str) -> None:
    notif.status = DeliveryStatus.FAILED.value
    notif.last_error = reason


def deliver_pending_emails(db: Session, limit: int = BATCH_SIZE) -> dict:
    pending = (
        db.query(Notification)
        .filter(Notification.channel == Channel.EMAIL.value, Notification.status == DeliveryStatus.PENDING.value)
        .order_by(Notification.created_at)
        .limit(limit)
        .all()
    )
    stats = {"sent": 0, "failed": 0, "retry": 0}
    if not pending:
        return stats
    configured = smtp_configured()
    for notif in pending:
        user = db.get(User, notif.user_id)
        event = db.get(Event, notif.event_id)
        work = db.get(Work, event.work_id) if event else None
        if not configured:
            _fail(notif, "smtp_not_configured")
        elif not user or not is_deliverable(user.email):
            _fail(notif, "no_recipient_email")
        elif not event or not work:
            _fail(notif, "event_not_found")
        else:
            notif.attempts += 1
            try:
                send_message(build_alert_email(user.email, event, work))
                notif.status = DeliveryStatus.SENT.value
                notif.sent_at = utcnow()
                notif.last_error = None
                stats["sent"] += 1
                continue
            except Exception as exc:  # solo el tipo: nunca volcar credenciales ni respuestas del servidor
                logger.warning("Fallo SMTP para %s: %s", notif.id, type(exc).__name__)
                if notif.attempts >= MAX_ATTEMPTS:
                    _fail(notif, f"smtp_error:{type(exc).__name__}")
                else:
                    notif.last_error = f"smtp_error:{type(exc).__name__}"
                    stats["retry"] += 1
                    continue
        stats["failed"] += 1
    db.commit()
    return stats
