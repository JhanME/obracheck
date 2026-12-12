import io
import math
import unicodedata
from datetime import date, datetime, timezone
from zoneinfo import ZoneInfo

from PIL import Image

from app.enums import LIMA_DISTRICTS, GeoQuality

LIMA_TZ = ZoneInfo("America/Lima")


def lima_today() -> date:
    return datetime.now(LIMA_TZ).date()


def to_utc_iso(dt: datetime | None) -> str | None:
    if dt is None:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    else:
        dt = dt.astimezone(timezone.utc)
    return dt.strftime("%Y-%m-%dT%H:%M:%SZ")


def normalize_text(value: str | None) -> str:
    if not value:
        return ""
    nfkd = unicodedata.normalize("NFKD", value)
    without_accents = "".join(ch for ch in nfkd if not unicodedata.combining(ch))
    return " ".join(without_accents.lower().strip().split())


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371.0
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def validate_geo(lat: float | None, lon: float | None, district: str | None) -> str:
    if lat is None or lon is None:
        return GeoQuality.INVALID.value
    if abs(lat) < 1e-6 and abs(lon) < 1e-6:
        return GeoQuality.INVALID.value
    # Bounding box de Perú: lat -18.4 .. -0.03, lon -81.4 .. -68.6
    if not (-18.4 <= lat <= -0.03 and -81.4 <= lon <= -68.6):
        return GeoQuality.INVALID.value

    if district:
        d_info = LIMA_DISTRICTS.get(normalize_text(district))
        if d_info:
            dist = haversine_km(lat, lon, d_info["lat"], d_info["lon"])
            if dist > 15.0:
                return GeoQuality.DOUBTFUL.value
    return GeoQuality.VALID.value


def calc_time_elapsed_pct(start_date: date | None, end_date: date | None) -> float | None:
    if not start_date or not end_date or end_date <= start_date:
        return None
    today = lima_today()
    total_days = (end_date - start_date).days
    elapsed_days = (today - start_date).days
    pct = (elapsed_days / total_days) * 100.0
    return round(max(0.0, min(100.0, pct)), 1)


ALLOWED_IMAGE_FORMATS = {"JPEG": "jpg", "PNG": "png", "WEBP": "webp"}


def inspect_and_strip_exif(raw_bytes: bytes) -> tuple[bytes, str]:
    """Valida tipo real por magic bytes/Pillow y elimina EXIF (incl. GPS) al re-serializar."""
    img = Image.open(io.BytesIO(raw_bytes))
    fmt = (img.format or "").upper()
    if fmt not in ALLOWED_IMAGE_FORMATS:
        raise ValueError(f"Formato no permitido: {fmt}")
    ext = ALLOWED_IMAGE_FORMATS[fmt]

    # Re-renderizar sin metadatos EXIF
    clean_img = Image.new(img.mode, img.size)
    clean_img.putdata(list(img.getdata()))
    out = io.BytesIO()
    save_kwargs = {"format": fmt}
    if fmt == "JPEG":
        if clean_img.mode in ("RGBA", "P"):
            clean_img = clean_img.convert("RGB")
        save_kwargs["quality"] = 90
    clean_img.save(out, **save_kwargs)
    return out.getvalue(), ext
