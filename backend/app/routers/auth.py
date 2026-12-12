from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.database import get_db
from app.deps import ApiException, ensure_demo_user, get_current_user
from app.services.email_delivery import is_deliverable, is_valid_email, smtp_configured
from app.models import Device, User, utcnow
from app.schemas import DeviceRegister, UserPatch
from app.utils import to_utc_iso

router = APIRouter(tags=["Usuario y Demo"])


@router.post("/auth/demo")
def auth_demo(db: Session = Depends(get_db)):
    user = ensure_demo_user(db)
    return {
        "user": {"id": user.id, "email": user.email, "display_name": user.display_name},
        "access_token": f"demo:{user.id}",
        "refresh_token": f"demo-refresh:{user.id}",
        "expires_in": 86400,
    }


@router.get("/me")
def get_me(user: User = Depends(get_current_user)):
    return {
        "id": user.id,
        "email": user.email,
        "display_name": user.display_name,
        "consent": user.consent,
        "created_at": to_utc_iso(user.created_at),
        "preferences": user.preferences or {},
        "email_deliverable": is_deliverable(user.email),
        "email_delivery_available": smtp_configured(),
    }


@router.patch("/me")
def patch_me(
    body: UserPatch,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if body.display_name is not None:
        user.display_name = body.display_name
    if body.email is not None:
        email = body.email.strip().lower()
        if not is_valid_email(email):
            raise ApiException(422, "validation_error", "Correo no válido.")
        taken = db.query(User).filter(User.email == email, User.id != user.id).first()
        if taken:
            raise ApiException(409, "conflict", "Ese correo ya está registrado.")
        user.email = email
    if body.consent is not None:
        user.consent = body.consent
    if body.preferences is not None:
        user.preferences = {**(user.preferences or {}), **body.preferences}
    db.commit()
    db.refresh(user)
    return {
        "id": user.id,
        "email": user.email,
        "display_name": user.display_name,
        "consent": user.consent,
        "created_at": to_utc_iso(user.created_at),
        "preferences": user.preferences or {},
        "email_deliverable": is_deliverable(user.email),
        "email_delivery_available": smtp_configured(),
    }


@router.post("/me/devices", status_code=204)
def register_device(
    body: DeviceRegister,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    dev = db.query(Device).filter(Device.fcm_token == body.fcm_token).first()
    if dev:
        dev.user_id = user.id
        dev.platform = body.platform
        dev.last_seen_at = utcnow()
    else:
        db.add(Device(user_id=user.id, fcm_token=body.fcm_token, platform=body.platform))
    db.commit()


@router.delete("/me/devices/{token}", status_code=204)
def delete_device(
    token: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    db.query(Device).filter(Device.user_id == user.id, Device.fcm_token == token).delete()
    db.commit()
