from fastapi import APIRouter, Depends
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.database import get_db
from app.enums import ALERT_CATEGORIES_CATALOG, LIMA_DISTRICTS, OBSERVATIONS_CATALOG, GeoQuality
from app.models import Work
from app.utils import normalize_text

router = APIRouter(prefix="/catalogs", tags=["Catálogos"])

LIMA_CENTER = {"lat": -12.046, "lon": -77.043}


@router.get("/districts")
def list_districts(db: Session = Depends(get_db)):
    counts = (
        db.query(Work.district, func.max(Work.province), func.max(Work.department), func.count(Work.id))
        .filter(Work.district.isnot(None))
        .group_by(Work.district)
        .all()
    )
    # Centro: catálogo curado si existe; si no, el promedio de las obras ubicadas del distrito.
    centers = {
        normalize_text(d): {"lat": round(lat, 5), "lon": round(lon, 5)}
        for d, lat, lon in (
            db.query(Work.district, func.avg(Work.lat), func.avg(Work.lon))
            .filter(Work.geo_quality == GeoQuality.VALID.value, Work.district.isnot(None))
            .group_by(Work.district)
            .all()
        )
        if lat is not None and lon is not None
    }

    merged: dict[str, dict] = {}
    for district, province, department, n in counts:
        key = normalize_text(district)
        if not key:
            continue
        if key not in merged:
            info = LIMA_DISTRICTS.get(key)
            merged[key] = {
                "name": info["name"] if info else district,
                "province": info["province"] if info else (province or "Lima"),
                "department": info["department"] if info else (department or "Lima"),
                "works_count": 0,
                "center": {"lat": info["lat"], "lon": info["lon"]} if info else centers.get(key, LIMA_CENTER),
            }
        merged[key]["works_count"] += n

    items = sorted(merged.values(), key=lambda x: (-x["works_count"], x["name"]))
    return {"items": items}


@router.get("/alert-categories")
def list_alert_categories():
    return {"items": ALERT_CATEGORIES_CATALOG}


@router.get("/observations")
def list_observations():
    return {"items": OBSERVATIONS_CATALOG}
