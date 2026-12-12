from datetime import date

import pytest
from fastapi.testclient import TestClient

from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import Notification, Snapshot, Work
from app.services.work_index import apply_snapshot_to_work, refresh_work_search_fields
from app.utils import normalize_text

ADMIN = {"X-Admin-Key": "test-admin-key"}


@pytest.fixture(scope="module")
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as c:
        yield c


@pytest.fixture(scope="module")
def work_id(client) -> str:
    db = SessionLocal()
    try:
        w = Work(name="Estadio Prueba Panel", district="Chorrillos", cui="2341531", entity="MUNI", geo_quality="valid",
                 lat=-12.17, lon=-77.02)
        w.name_normalized = normalize_text(w.name)
        refresh_work_search_fields(w)
        db.add(w)
        db.flush()
        snap = Snapshot(work_id=w.id, status="en_ejecucion", start_date=date(2013, 1, 1), end_date=date(2018, 1, 19),
                        source_id="src_test", hash="h_panel")
        db.add(snap)
        db.flush()
        apply_snapshot_to_work(w, snap)
        db.commit()
        wid = w.id
    finally:
        db.close()
    r = client.put("/api/v1/me/subscription", json={"enabled": True, "follow_enabled": True, "work_ids": [wid],
                                                    "channels": ["push"], "frequency": "immediate"})
    assert r.status_code == 200
    return wid


def test_page_is_served_and_actions_need_key(client, work_id):
    r = client.get("/demo")
    assert r.status_code == 200 and "Panel de demo" in r.text and "X-Admin-Key" in r.text
    assert client.get("/api/v1/admin/demo/status?cui=2341531").status_code == 401
    assert client.post("/api/v1/admin/demo/trigger", json={"cui": "2341531", "scenario": "avance"}).status_code == 401


def test_status_shows_follower(client, work_id):
    d = client.get("/api/v1/admin/demo/status?cui=2341531", headers=ADMIN).json()
    assert d["work"]["id"] == work_id and d["followers"] == ["u_demo"]
    assert d["can"] == {"paralizar": True, "reanudar": False, "avance": True}
    assert client.get("/api/v1/admin/demo/status?cui=999", headers=ADMIN).status_code == 404


def test_each_press_creates_a_new_alert_for_the_follower(client, work_id):
    def press(scenario):
        return client.post("/api/v1/admin/demo/trigger", json={"cui": "2341531", "scenario": scenario}, headers=ADMIN)

    d = press("paralizar").json()
    assert [e["type"] for e in d["events_created"]] == ["A03"] and d["work"]["status"] == "paralizada"
    assert d["can"]["reanudar"] and not d["can"]["paralizar"]
    assert press("paralizar").status_code == 409
    assert [e["type"] for e in press("reanudar").json()["events_created"]] == ["A08"]
    first = press("avance").json()
    second = press("avance").json()
    assert first["events_created"] and second["events_created"]  # cada clic = alerta nueva
    assert second["work"]["physical_actual"] == 10.0
    assert press("explotar").status_code == 422

    from app.models import Event
    db = SessionLocal()
    try:
        ev_ids = [e.id for e in db.query(Event).filter(Event.work_id == work_id).all()]
        types = sorted(e.type for e in db.query(Event).filter(Event.work_id == work_id).all())
        inbox = db.query(Notification).filter(Notification.event_id.in_(ev_ids), Notification.user_id == "u_demo",
                                               Notification.channel == "inbox").count()
    finally:
        db.close()
    assert types == ["A03", "A08", "A11", "A11"]
    assert inbox == 4  # cada alerta llega a la bandeja del seguidor
