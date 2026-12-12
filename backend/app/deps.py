import secrets

from fastapi import Depends, Header
from sqlalchemy.orm import Session

from app.config import get_settings
from app.database import get_db
from app.models import Subscription, User


class ApiException(Exception):
    def __init__(self, status_code: int, code: str, message: str, details: dict | None = None):
        self.status_code = status_code
        self.code = code
        self.message = message
        self.details = details


def ensure_demo_user(db: Session, user_id: str = "u_demo", email: str = "demo@obracheck.pe", display_name: str = "Ciudadano Demo") -> User:
    user = db.query(User).filter(User.id == user_id).first()
    if not user:
        user = User(
            id=user_id,
            email=email,
            display_name=display_name,
            consent=True,
            preferences={"home_district": "San Juan de Lurigancho"},
        )
        db.add(user)
        db.flush()
    sub = db.query(Subscription).filter(Subscription.user_id == user.id).first()
    if not sub:
        sub = Subscription(
            user_id=user.id,
            enabled=True,
            follow_enabled=True,
            work_ids=[],
            radius_enabled=False,
            center={"lat": -11.985, "lon": -77.003},
            radius_km=2,
            districts_enabled=True,
            districts=["San Juan de Lurigancho"],
            categories=["A01", "A02", "A03", "A04", "A05", "A06", "A07", "A08", "A09", "A10", "A11"],
            channels=["push"],
            frequency="immediate",
        )
        db.add(sub)
        db.commit()
        db.refresh(user)
    return user


def get_current_user(
    db: Session = Depends(get_db),
    x_user_id: str | None = Header(default=None, alias="X-User-Id"),
    authorization: str | None = Header(default=None, alias="Authorization"),
) -> User:
    """Modo sin autenticación estricta para hackathon: usa u_demo por defecto.
    Si se envía X-User-Id o Bearer demo:<id>, resuelve ese usuario (útil para probar T12).
    """
    uid = "u_demo"
    if not get_settings().allow_user_header:
        return ensure_demo_user(db)
    if x_user_id:
        uid = x_user_id.strip()
    elif authorization and authorization.lower().startswith("bearer "):
        token = authorization.split(" ", 1)[1].strip()
        if token.startswith("demo:"):
            uid = token.split(":", 1)[1].strip() or "u_demo"

    if uid == "u_demo":
        return ensure_demo_user(db)

    user = db.query(User).filter(User.id == uid).first()
    if not user:
        return ensure_demo_user(db, user_id=uid, email=f"{uid}@obracheck.pe", display_name=f"Usuario {uid}")
    return user


def get_optional_user(
    db: Session = Depends(get_db),
    x_user_id: str | None = Header(default=None, alias="X-User-Id"),
    authorization: str | None = Header(default=None, alias="Authorization"),
) -> User | None:
    if x_user_id or authorization:
        return get_current_user(db, x_user_id, authorization)
    return ensure_demo_user(db)


def require_admin_key(x_admin_key: str | None = Header(default=None, alias="X-Admin-Key")):
    settings = get_settings()
    if not settings.admin_key:
        raise ApiException(403, "forbidden", "Administración deshabilitada: configura ADMIN_KEY en el servidor.")
    if not x_admin_key or not secrets.compare_digest(x_admin_key, settings.admin_key):
        raise ApiException(401, "unauthorized", "X-Admin-Key inválida o ausente.")
