from functools import lru_cache
from pathlib import Path
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_env: str = "development"
    app_mode: str = "demo"
    app_version: str = "0.1.0"
    database_url: str = "sqlite:///./obracheck.db"
    upload_dir: str = "storage/uploads"

    admin_key: str = ""  # vacío = endpoints /admin deshabilitados
    no_auth_demo: bool = True
    # Permite elegir usuario con X-User-Id / Bearer demo:<id>. Solo para pruebas: en un
    # despliegue abierto deja que cualquiera lea evidencias y reportes ajenos (rompe T12).
    allow_user_header: bool = False

    gemma_api_key: str = ""
    gemma_model: str = "gemma-4-26b-a4b-it"
    gemma_timeout_s: float = 60.0
    # Gemma 4 "piensa" antes de responder: minimal baja la latencia de ~45 s a ~9 s. "" = sin configurar.
    gemma_thinking_level: str = "minimal"
    gemma_simulated: bool = True

    tol_atraso_pp: float = 10.0
    days_near_deadline: int = 15
    # A05 solo para plazos vencidos hace como máximo N días: un plazo vencido hace años en una
    # ficha desactualizada no es una novedad que deba notificarse.
    a05_max_days_overdue: int = 30

    # Explicación de obras (servidor; el teléfono usa su Gemma local si el servidor no responde)
    explain_timeout_s: float = 25.0

    # Menciones en medios (GET /works/{id}/media)
    media_search_enabled: bool = True
    media_cache_hours: int = 24
    media_max_news: int = 10
    media_fetch_images: bool = True  # portada (og:image) de las noticias más relevantes
    media_max_images: int = 4
    # Marca [SIMULADO] en correos de alertas simuladas. Apagarla solo en demos donde el destinatario sabe que es simulación.
    email_simulated_label: bool = True
    entity_lookup_enabled: bool = True  # enlace de la entidad en gob.pe (asistente de denuncias)
    # Redes sociales: apagado salvo clave de Brave Search y activación explícita.
    social_search_enabled: bool = False
    brave_api_key: str = ""
    media_max_social: int = 5

    smtp_host: str = ""
    smtp_port: int = 587
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_from: str = "alertas@obracheck.pe"
    fcm_credentials_path: str = ""

    @property
    def upload_path(self) -> Path:
        path = Path(self.upload_dir)
        path.mkdir(parents=True, exist_ok=True)
        return path


@lru_cache
def get_settings() -> Settings:
    return Settings()
