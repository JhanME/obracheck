from datetime import datetime, timezone
from apscheduler.schedulers.background import BackgroundScheduler
from sqlalchemy.orm import Session

from app.database import SessionLocal
from app.enums import Channel, DeliveryStatus
from app.models import Notification, utcnow
from app.services.email_delivery import deliver_pending_emails
from app.services.event_engine import run_deadline_check_all

scheduler = BackgroundScheduler(timezone="America/Lima")


def job_deadline_check():
    db: Session = SessionLocal()
    try:
        run_deadline_check_all(db)
    finally:
        db.close()


def job_deliver_queue():
    """Envía correos pendientes por SMTP. Push: sin FCM en el MVP se marca como sent (pendiente)."""
    db: Session = SessionLocal()
    try:
        deliver_pending_emails(db)
        pending = (
            db.query(Notification)
            .filter(
                Notification.channel == Channel.PUSH.value,
                Notification.status == DeliveryStatus.PENDING.value,
            )
            .limit(50)
            .all()
        )
        for notif in pending:
            notif.attempts += 1
            notif.status = DeliveryStatus.SENT.value
            notif.sent_at = utcnow()
        if pending:
            db.commit()
    finally:
        db.close()


def start_scheduler():
    if not scheduler.running:
        scheduler.add_job(job_deadline_check, "cron", hour=6, minute=0, id="deadline_check", replace_existing=True)
        scheduler.add_job(job_deliver_queue, "interval", minutes=1, id="deliver_queue", replace_existing=True)
        scheduler.start()


def stop_scheduler():
    if scheduler.running:
        scheduler.shutdown(wait=False)
