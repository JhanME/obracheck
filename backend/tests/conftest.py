"""Aísla las pruebas: base y fotos en un directorio temporal.

Las pruebas hacen drop_all/create_all. Sin esto apuntarían a DATABASE_URL del .env y, dentro
del contenedor de la EC2, borrarían la base de producción. Debe ejecutarse antes de importar
`app` (pytest carga conftest.py primero).
"""

import os
import tempfile
from pathlib import Path

_TMP = Path(tempfile.mkdtemp(prefix="obracheck-tests-"))

os.environ["DATABASE_URL"] = f"sqlite:///{(_TMP / 'test.db').as_posix()}"
os.environ["UPLOAD_DIR"] = (_TMP / "uploads").as_posix()
os.environ["ADMIN_KEY"] = "test-admin-key"
os.environ["GEMMA_API_KEY"] = ""
os.environ["GEMMA_SIMULATED"] = "true"
os.environ["ALLOW_USER_HEADER"] = "true"  # T12 prueba con X-User-Id
os.environ["MEDIA_FETCH_IMAGES"] = "false"  # nunca descargar páginas reales en pruebas
os.environ["ENTITY_LOOKUP_ENABLED"] = "false"  # nunca descargar páginas reales en pruebas
os.environ["MEDIA_SEARCH_ENABLED"] = "false"  # sin red en pruebas; test_media lo activa con proveedores falsos
os.environ["SOCIAL_SEARCH_ENABLED"] = "false"
os.environ["BRAVE_API_KEY"] = ""

from app.config import get_settings  # noqa: E402

get_settings.cache_clear()
