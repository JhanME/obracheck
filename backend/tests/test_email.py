import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import Event, Notification, User, Work
from app.services import email_delivery
from app.services.email_delivery import deliver_pending_emails, is_deliverable


@pytest.fixture(scope="module")
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as c:
        yield c


def _settings(monkeypatch, **kw):
    s = Settings(**kw)
    monkeypatch.setattr("app.services.email_delivery.get_settings", lambda: s)
    return s


SMTP_OK = dict(smtp_host="smtp.gmail.com", smtp_port=587, smtp_user="bot@gmail.com", smtp_password="x" * 16)


def _pending_email(user_id="u_demo", simulated=False) -> str:
    db = SessionLocal()
    try:
        w = Work(name="Pistas y veredas Prueba Correo", name_normalized="pistas y veredas prueba correo",
                 district="Comas", entity="MUNI", geo_quality="invalid")
        db.add(w)
        db.flush()
        ev = Event(work_id=w.id, type="A05", payload={"what_changed": "Venció el plazo vigente.",
                   "changes": [{"field": "end_date", "label": "Plazo", "old": None, "new": "2026-11-30"}],
                   "suggested_actions": ["Seguir la obra."]},
                   dedup_key=f"t:{w.id}", simulated=simulated)
        db.add(ev)
        db.flush()
        n = Notification(event_id=ev.id, user_id=user_id, channel="email", status="pending")
        db.add(n)
        db.commit()
        return n.id
    finally:
        db.close()


def _notif(nid):
    db = SessionLocal()
    try:
        return db.get(Notification, nid)
    finally:
        db.close()


def test_deliverable_rules():
    assert is_deliverable("ana@gmail.com")
    assert not is_deliverable("demo@obracheck.pe")
    assert not is_deliverable("no-es-correo")


def test_patch_me_email_and_flags(client, monkeypatch):
    _settings(monkeypatch)
    me = client.get("/api/v1/me").json()
    assert me["email_deliverable"] is False and me["email_delivery_available"] is False
    assert client.patch("/api/v1/me", json={"email": "malo"}).status_code == 422
    r = client.patch("/api/v1/me", json={"email": " Vecina@Gmail.com "}).json()
    assert r["email"] == "vecina@gmail.com" and r["email_deliverable"] is True


def test_not_configured_marks_failed_not_sent(client, monkeypatch):
    _settings(monkeypatch)
    nid = _pending_email()
    deliver_pending_emails(SessionLocal())
    n = _notif(nid)
    assert n.status == "failed" and n.last_error == "smtp_not_configured"


def test_sends_real_message_with_content(client, monkeypatch):
    _settings(monkeypatch, **SMTP_OK)
    sent = []
    monkeypatch.setattr(email_delivery, "send_message", lambda msg: sent.append(msg))
    db = SessionLocal()
    db.get(User, "u_demo").email = "vecina@gmail.com"
    db.commit()
    db.close()
    nid = _pending_email(simulated=True)
    stats = deliver_pending_emails(SessionLocal())
    assert stats["sent"] == 1 and _notif(nid).status == "sent"
    msg = sent[0]
    assert msg["To"] == "vecina@gmail.com" and msg["Subject"].startswith("[SIMULADO]")
    body = msg.get_content()
    assert "Venció el plazo vigente." in body and "— → 2026-11-30" in body and "None" not in body


def test_smtp_error_retries_then_fails(client, monkeypatch):
    _settings(monkeypatch, **SMTP_OK)

    def boom(msg):
        raise OSError("connection refused")
    monkeypatch.setattr(email_delivery, "send_message", boom)
    nid = _pending_email()
    for _ in range(3):
        deliver_pending_emails(SessionLocal())
    n = _notif(nid)
    assert n.status == "failed" and n.attempts == 3 and n.last_error == "smtp_error:OSError"


def test_undeliverable_recipient(client, monkeypatch):
    _settings(monkeypatch, **SMTP_OK)
    db = SessionLocal()
    db.get(User, "u_demo").email = "demo@obracheck.pe"
    db.commit()
    db.close()
    nid = _pending_email()
    deliver_pending_emails(SessionLocal())
    assert _notif(nid).last_error == "no_recipient_email"


def test_simulated_label_can_be_turned_off(client, monkeypatch):
    _settings(monkeypatch, email_simulated_label=False, **SMTP_OK)
    sent = []
    monkeypatch.setattr(email_delivery, "send_message", lambda msg: sent.append(msg))
    db = SessionLocal()
    db.get(User, "u_demo").email = "vecina@gmail.com"
    db.commit()
    db.close()
    _pending_email(simulated=True)
    deliver_pending_emails(SessionLocal())
    msg = sent[-1]
    assert "SIMULADO" not in msg["Subject"] and "SIMULADO" not in msg.get_content()
