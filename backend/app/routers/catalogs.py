from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.database import get_db
from app.enums import ALERT_CATEGORIES_CATALOG, LIMA_DISTRICTS, OBSERVATIONS_CATALOG
from app.models import Work
from app.utils import normalize_text

router = APIRouter(prefix="/catalogs", tags=["Catálogos"])


@router.get("/districts")
def list_districts(db: Session = Depends(get_db)):
    works = db.query(Work).all()
    counts: dict[str, dict] = {}

    for w in works:
        if not w.district:
            continue
        key = normalize_text(w.district)
        if key not in counts:
            info = LIMA_DISTRICTS.get(key)
            counts[key] = {
                "name": info["name"] if info else w.district,
                "province": info["province"] if info else (w.province or "Lima"),
                "department": info["department"] if info else (w.department or "Lima"),
                "works_count": 0,
                "center": {"lat": info["lat"], "lon": info["lon"]} if info else {"lat": -12.046, "lon": -77.043},
            }
        counts[key]["works_count"] += 1

    items = sorted(counts.values(), key=lambda x: (-x["works_count"], x["name"]))
    return {"items": items}


@router.get("/alert-categories")
def list_alert_categories():
    return {"items": ALERT_CATEGORIES_CATALOG}


@router.get("/observations")
def list_observations():
    return {"items": OBSERVATIONS_CATALOG}
