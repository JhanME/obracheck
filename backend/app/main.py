from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.config import get_settings
from app.database import Base, SessionLocal, engine
from app.deps import ApiException, ensure_demo_user
from app.migrations import add_missing_columns_and_indexes, backfill_work_fields
from app.models import Work
from app.routers import (
    admin,
    auth,
    catalogs,
    evidence,
    demo_panel,
    explain,
    report_assistant,
    health,
    media,
    notifications,
    reports,
    subscriptions,
    works,
)
from app.services.ingestion import ingest_csv_bytes
from app.services.scheduler import start_scheduler, stop_scheduler

settings = get_settings()


@asynccontextmanager
async def lifespan(_app: FastAPI):
    Base.metadata.create_all(bind=engine)
    add_missing_columns_and_indexes(engine)
    db = SessionLocal()
    try:
        ensure_demo_user(db)
        backfill_work_fields(db)
        if db.query(Work).count() == 0:
            seed_path = Path("data/seed_obras.csv")
            if seed_path.exists():
                ingest_csv_bytes(db, seed_path.read_bytes(), seed_path.name, source_label="seed")
    finally:
        db.close()

    start_scheduler()
    yield
    stop_scheduler()


app = FastAPI(
    title="ObraCheck (Vigía de Obras) API",
    version=settings.app_version,
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(ApiException)
async def api_exception_handler(_request: Request, exc: ApiException):
    return JSONResponse(
        status_code=exc.status_code,
        content={"error": {"code": exc.code, "message": exc.message, "details": exc.details}},
    )


@app.exception_handler(RequestValidationError)
async def validation_exception_handler(_request: Request, exc: RequestValidationError):
    errors = exc.errors()
    first = errors[0] if errors else {}
    msg = first.get("msg", "Datos de entrada inválidos.")
    field = ".".join(str(x) for x in first.get("loc", []) if x != "body")
    return JSONResponse(
        status_code=422,
        content={
            "error": {
                "code": "validation_error",
                "message": msg,
                "details": {"field": field} if field else None,
            }
        },
    )


API_PREFIX = "/api/v1"
app.include_router(health.router, prefix=API_PREFIX)
app.include_router(auth.router, prefix=API_PREFIX)
app.include_router(catalogs.router, prefix=API_PREFIX)
app.include_router(media.router, prefix=API_PREFIX)
app.include_router(explain.router, prefix=API_PREFIX)
app.include_router(works.router, prefix=API_PREFIX)
app.include_router(subscriptions.router, prefix=API_PREFIX)
app.include_router(evidence.router, prefix=API_PREFIX)
app.include_router(notifications.router, prefix=API_PREFIX)
app.include_router(reports.router, prefix=API_PREFIX)
app.include_router(report_assistant.router, prefix=API_PREFIX)
app.include_router(admin.router, prefix=API_PREFIX)
app.include_router(demo_panel.router, prefix=API_PREFIX)
app.include_router(demo_panel.page_router)
