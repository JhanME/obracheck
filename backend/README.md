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

## Conectar Gemma (Google AI Studio)

En `.env`:
```env
GEMMA_API_KEY=tu_api_key
GEMMA_MODEL=gemma-3-27b-it
GEMMA_SIMULATED=false
```
Mientras `GEMMA_SIMULATED=true`, los análisis devuelven respuestas simuladas (`"simulated": true`) respetando las reglas T07, T08, T09 y T10.
