# ObraCheck (Vigía de Obras)

Plataforma ciudadana para conocer, verificar y monitorear obras públicas del Perú,
con alertas comprensibles y análisis multimodal con Gemma.
Hackathon **DevFest Lima 2026**.

## Monorepo

| Carpeta | Contenido | Subgrupo |
|---|---|---|
| [`flutter/`](flutter/) | App móvil Flutter (patrón MVVM) | Frontend |
| [`backend/`](backend/) | API Python, ingesta, motor de eventos, Gemma, notificaciones | Backend |
| [`docs/`](docs/) | Especificación funcional y contrato de la API | Todos |

## Documentos clave

- [`docs/Vigia_de_Obras_Especificacion.docx`](docs/Vigia_de_Obras_Especificacion.docx): especificación funcional y técnica.
- [`docs/backend-api-spec.md`](docs/backend-api-spec.md): **contrato de la API** entre la app y el backend, catálogo de endpoints, modelo de datos y formato del CSV unificado.

## Flujo de datos

```
Fuentes públicas ──► CSV unificado ──► backend/ (ingesta, eventos, Gemma, API REST) ──► flutter/ (app)
```

## Inicio rápido (app)

```bash
cd flutter
flutter pub get
flutter run                       # datos de ejemplo, sin backend
flutter run --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://<ip>:8000/api/v1
```

La demo no tiene inicio de sesión: la app pide permisos de ubicación y cámara y abre el mapa con las obras cercanas.
