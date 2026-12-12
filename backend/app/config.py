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

    admin_key: str = "devfest-admin-2026"
    no_auth_demo: bool = True

    gemma_api_key: str = ""
    gemma_model: str = "gemma-3-27b-it"
    gemma_simulated: bool = True

    tol_atraso_pp: float = 10.0
    days_near_deadline: int = 15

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
