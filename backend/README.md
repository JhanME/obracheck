# ObraCheck (Vigía de Obras) — Backend MVP

Backend FastAPI + SQLite para la Hackathon DevFest Lima 2026.

## Levantar el servidor

```powershell
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

- Documentación interactiva (Swagger): `http://localhost:8000/docs`
- Healthcheck: `http://localhost:8000/api/v1/health`
- Desde emulador Android (Flutter): `http://10.0.2.2:8000/api/v1`

## Pruebas automatizadas

```powershell
.\.venv\Scripts\python.exe -m pytest -v
```
Las pruebas usan una base temporal propia (`tests/conftest.py`): no tocan `DATABASE_URL`, así que es seguro
ejecutarlas también dentro del contenedor.

## Cargar el dataset real (`data/obras_lima`)

```bash
python -m app.cli load-lima data/obras_lima                # local
docker compose exec api python -m app.cli load-lima data/obras_lima --purge-seed   # EC2
```
Carga obras (11 488), contratos e informes de Contraloría en ~10 s. La primera carga es línea base (sin alertas);
volver a ejecutarla es idempotente y solo genera eventos por cambios. `--purge-seed` elimina las 13 obras ficticias
del seed y, en cascada, sus evidencias, alertas y reportes de prueba.
Los archivos pesados del dataset (`trazabilidad_datos_oficiales.csv`, `registros_oficiales.csv`, `originales/`)
no van en git ni en la imagen Docker; no los necesita el backend.

## Menciones en medios (`GET /api/v1/works/{id}/media`)

- Prensa y canales de TV: Google News RSS (sin clave), con caché de 24 h por obra y máximo 3 consultas por búsqueda.
- Consultas con los términos distintivos del nombre (palabras raras en el catálogo) + distrito; se descartan notas
  que solo mencionan el lugar sin hablar de una obra.
- Si `GEMMA_API_KEY` está configurada (y `GEMMA_SIMULATED=false`), Gemma confirma qué titulares son de la obra.
- Redes sociales: apagadas por defecto. Para activarlas, `SOCIAL_SEARCH_ENABLED=true` y `BRAVE_API_KEY`
  (Brave Search API, crédito mensual con tarjeta). Solo se consultan en obras paralizadas, con plazo vencido o con
  informe de control, y se marcan como no verificadas.
- Google News RSS es un servicio no oficial pensado para uso personal/no comercial: adecuado para la demo; para
  producción conviene un proveedor con licencia.

## Despliegue (EC2)

1. `git pull` y `docker compose up -d --build`. Al arrancar, la base existente se migra sola
   (columnas e índices nuevos, sin borrar datos).
2. En `.env` del servidor: `ADMIN_KEY` larga y aleatoria (vacía = `/admin/*` deshabilitado),
   `ALLOW_USER_HEADER=false`.
3. Cargar el dataset con el comando de arriba.

## Conectar Gemma (Google AI Studio)

En `.env`:
```env
GEMMA_API_KEY=tu_api_key
GEMMA_MODEL=gemma-3-27b-it
GEMMA_SIMULATED=false
```
Mientras `GEMMA_SIMULATED=true`, los análisis devuelven respuestas simuladas (`"simulated": true`) respetando las reglas T07, T08, T09 y T10.
