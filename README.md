<div align="center">

<img src="flutter/assets/branding/icon.png" alt="ObraCheck" width="110" />

# ObraCheck — Vigía de Obras

**Plataforma ciudadana para conocer, verificar y vigilar las obras públicas del Perú.**

Datos oficiales explicados en lenguaje simple, alertas cuando una obra cambia y verificación en campo con foto e inteligencia artificial (Gemma).

![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.13-0175C2?logo=dart&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.12-3776AB?logo=python&logoColor=white)
![FastAPI](https://img.shields.io/badge/FastAPI-0.115-009688?logo=fastapi&logoColor=white)
![SQLite](https://img.shields.io/badge/SQLite-SQLAlchemy_2-003B57?logo=sqlite&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Gemma](https://img.shields.io/badge/IA-Gemma-4285F4?logo=google&logoColor=white)

Proyecto de la hackathon **DevFest Lima 2026**

</div>

---

## Índice

- [El problema](#el-problema)
- [La solución](#la-solución)
- [Capturas](#capturas)
- [Funcionalidades](#funcionalidades)
- [Arquitectura](#arquitectura)
- [Datos abiertos utilizados](#datos-abiertos-utilizados)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Puesta en marcha](#puesta-en-marcha)
- [API](#api)
- [Pruebas](#pruebas)
- [Despliegue](#despliegue)
- [Privacidad y uso responsable](#privacidad-y-uso-responsable)
- [Documentación](#documentación)
- [Equipo](#equipo)

---

## El problema

En Lima hay más de **11 000 obras públicas** registradas, pero la información está dispersa entre varios portales del Estado (INFOBRAS, Contraloría, MEF, SEACE), en formatos técnicos y difíciles de cruzar. Un vecino que pasa todos los días frente a una obra detenida no tiene una forma sencilla de saber:

- qué se está construyendo, quién lo ejecuta y cuánto cuesta;
- si la obra está atrasada, paralizada o con el plazo vencido;
- si la Contraloría ya la observó;
- cómo y dónde denunciar si algo no cuadra.

## La solución

**ObraCheck** reúne esas fuentes en una sola app móvil:

1. **Explora** las obras cercanas en un mapa y abre su ficha con datos oficiales.
2. **Entiende** cada obra con explicaciones en lenguaje simple generadas por IA (con modo sin conexión).
3. **Sigue** las obras que te interesan y recibe **alertas** cuando cambian de estado, presupuesto o plazo.
4. **Verifica** en campo: toma una foto, marca lo que observas y Gemma compara la evidencia con los datos oficiales.
5. **Denuncia** con un asistente que recomienda el canal adecuado y prepara el texto por ti.

## Capturas

<p align="center">
  <img src="docs/capturas/01_pantalla_principal.png" alt="Pantalla principal con mapa de obras" width="260" />
  &nbsp;
  <img src="docs/capturas/02_noticias_con_portada_san_genaro.png" alt="Noticias sobre una obra" width="260" />
  &nbsp;
  <img src="docs/capturas/03_noticias_ver_mas.png" alt="Más noticias de la obra" width="260" />
</p>

## Funcionalidades

### App móvil

| Módulo | Qué hace |
|---|---|
| **Explorar** | Mapa con las obras cercanas a tu ubicación, carrusel con las más próximas y búsqueda por distrito. |
| **Ficha de obra** | Estado, avance, monto, plazos, entidad ejecutora, contratos e informes de Contraloría. |
| **Explícame esta obra** | Resumen en lenguaje simple generado por Gemma en el servidor; si no hay conexión, usa un modelo local en el teléfono o una plantilla. Las respuestas se validan y se guardan en caché. |
| **Noticias y medios** | Menciones en prensa y TV sobre la obra, filtradas para descartar notas que no hablan de ella. |
| **Seguir obras y alertas** | Suscripción por obra o por zona, bandeja de alertas y contador de no leídas. |
| **Verificar** | Foto + observaciones guiadas (OBS01–OBS12) + análisis multimodal con Gemma. Si no hay señal, la evidencia queda en cola y se envía sola al recuperar conexión. |
| **Reporte ciudadano** | Genera un reporte con la evidencia y los datos oficiales, descargable en PDF. |
| **Asistente de denuncias** | Recomienda el canal (Contraloría, Defensoría, PCM, Libro de Reclamaciones, medios), prellena sus campos y enlaza a la entidad en gob.pe. |

### Motor de alertas

Cada carga de datos se compara con la anterior y genera eventos de **11 categorías fijas**:

| Código | Alerta | Código | Alerta |
|---|---|---|---|
| A01 | Nueva obra | A07 | Posible inconsistencia |
| A02 | Obra atrasada | A08 | Obra reactivada |
| A03 | Obra paralizada | A09 | Obra culminada |
| A04 | Obra próxima a vencer | A10 | Sin inconsistencias detectadas |
| A05 | Plazo vencido | A11 | Obra actualizada |
| A06 | Aumento de presupuesto | | |

Las alertas se entregan dentro de la app y por correo. Los umbrales (tolerancia de atraso, días antes del vencimiento) se configuran por variables de entorno.

## Arquitectura

```mermaid
flowchart LR
    subgraph Fuentes["Fuentes oficiales"]
        INF[INFOBRAS]
        CGR[Contraloría / SPIC]
        GEO[GeoInvierte · MEF]
        SSI[SSI · MEF]
        SEACE[SEACE / OECE]
    end

    subgraph Datos["Dataset"]
        ETL[ETL + cruce de fuentes]
        CSV[(CSV unificado)]
    end

    subgraph Backend["Backend · FastAPI"]
        ING[Ingesta]
        EVT[Motor de eventos A01–A11]
        DB[(SQLite)]
        API[API REST /api/v1]
        GEM[Gemma]
        MED[Noticias · Google News RSS]
        NOT[Correo · notificaciones]
        SCH[Agente programado]
    end

    subgraph App["App · Flutter (MVVM)"]
        UI[Pantallas]
        VM[ViewModels]
        REPO[Repositorios]
        LLM[IA local en el teléfono]
        Q[Cola offline de evidencias]
    end

    INF & CGR & GEO & SSI & SEACE --> ETL --> CSV --> ING
    ING --> DB --> EVT --> NOT
    SCH --> ING
    API <--> DB
    API <--> GEM
    API <--> MED
    UI --> VM --> REPO <--> API
    VM --> LLM
    REPO --> Q
```

### Stack

| Capa | Tecnologías |
|---|---|
| **App** | Flutter · Dart · `provider` (MVVM) · `flutter_map` · `geolocator` · `image_picker` · `connectivity_plus` · `flutter_edge_ai` (LLM en el dispositivo) |
| **Backend** | Python 3.12 · FastAPI · Pydantic 2 · SQLAlchemy 2 · SQLite · APScheduler · pandas · ReportLab (PDF) · httpx |
| **IA** | Gemma vía Google AI Studio (verificación multimodal, explicaciones, filtrado de noticias); modelo local LiteRT en el teléfono |
| **Infraestructura** | Docker Compose · AWS EC2 |

## Datos abiertos utilizados

El dataset de `backend/data/obras_lima` cubre **11 488 obras de la provincia de Lima** (captura del 12/12/2026), con contratos e informes de control. Se construye cruzando:

| Fuente | Aporte |
|---|---|
| **INFOBRAS** (Contraloría) | Catálogo de obras, estado, avance y montos |
| **Contraloría — anexos de obras paralizadas y SPIC** | Obras paralizadas e informes de servicios de control |
| **GeoInvierte** (MEF) | Ubicación de las inversiones |
| **SSI** (MEF) | Seguimiento anual de la inversión |
| **SEACE / OECE** | Contratos vinculados a cada obra |

El cruce entre fuentes usa coincidencia difusa de nombres con reglas estrictas por fuente. La metodología, los límites y las advertencias de uso están en [`backend/data/obras_lima/README.md`](backend/data/obras_lima/README.md).

## Estructura del repositorio

```
obracheck/
├── flutter/                  App móvil (MVVM con provider)
│   ├── lib/
│   │   ├── config/           AppConfig: USE_MOCK, API_BASE_URL
│   │   ├── core/             Catálogos A01–A11 y OBS01–OBS12, formatos, validadores
│   │   ├── data/
│   │   │   ├── models/       Modelos según el contrato de la API
│   │   │   ├── repositories/ Interfaces + implementación sobre la API
│   │   │   ├── mock/         Datos de ejemplo para trabajar sin backend
│   │   │   └── services/     HTTP, ubicación, cámara, conectividad, IA local, cola offline
│   │   └── ui/               Una carpeta por pantalla: *_view.dart + *_viewmodel.dart
│   └── test/
├── backend/                  API FastAPI
│   ├── app/
│   │   ├── routers/          Endpoints por dominio
│   │   ├── services/         Ingesta, motor de eventos, Gemma, medios, PDF, correo, agente
│   │   └── static/           Panel web de demo
│   ├── data/                 Dataset de obras de Lima + seed
│   ├── tests/                Pruebas de aceptación (pytest)
│   ├── Dockerfile
│   └── docker-compose.yml
└── docs/                     Especificación, contrato de la API y capturas
```

## Puesta en marcha

### Requisitos

- Flutter 3.x (Dart ≥ 3.13) con Android Studio o Xcode
- Python 3.12, o Docker con Docker Compose
- *(Opcional)* Una API key de Google AI Studio para Gemma

### 1. Backend

```bash
cd backend
cp .env.example .env            # completa las variables que necesites
```

**Con Docker (recomendado):**

```bash
docker compose up -d --build
docker compose exec api python -m app.cli load-lima data/obras_lima --purge-seed
```

**Local:**

```bash
python -m venv .venv
source .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python -m app.cli load-lima data/obras_lima
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

- Documentación interactiva (Swagger): <http://localhost:8000/docs>
- Healthcheck: <http://localhost:8000/api/v1/health>

La primera carga del dataset toma unos 10 segundos y sirve como línea base (no genera alertas). Volver a ejecutarla es idempotente y solo genera eventos por los cambios.

#### Variables de entorno principales

| Variable | Descripción |
|---|---|
| `GEMMA_API_KEY` / `GEMMA_MODEL` | Credencial y modelo de Google AI Studio |
| `GEMMA_SIMULATED` | `true` devuelve análisis simulados (útil sin API key) |
| `ADMIN_KEY` | Clave para `/admin/*`; vacía deshabilita esas rutas |
| `MEDIA_SEARCH_ENABLED` | Búsqueda de noticias sobre la obra |
| `SOCIAL_SEARCH_ENABLED` / `BRAVE_API_KEY` | Búsqueda en redes sociales (opcional) |
| `SMTP_*` | Envío de alertas por correo |
| `TOL_ATRASO_PP`, `DAYS_NEAR_DEADLINE`, `A05_MAX_DAYS_OVERDUE` | Umbrales del motor de eventos |

La lista completa está en [`backend/.env.example`](backend/.env.example).

### 2. App móvil

```bash
cd flutter
flutter pub get
flutter run                                                    # backend desplegado (por defecto)
flutter run --dart-define=USE_MOCK=true                        # datos de ejemplo, sin red
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1   # backend local desde el emulador Android
```

> En Windows, activa el **Modo de desarrollador** (`start ms-settings:developers`); algunos plugins lo necesitan para compilar.

La demo no tiene inicio de sesión: al abrirla, la app pide permisos de ubicación y cámara y muestra el mapa con las obras cercanas.

## API

API REST versionada en `/api/v1`, con un formato de error único. Resumen de los recursos:

| Recurso | Endpoints principales |
|---|---|
| **Salud y sesión** | `GET /health` · `POST /auth/demo` · `GET/PATCH /me` |
| **Catálogos** | `GET /catalogs/districts` · `/alert-categories` · `/observations` · `/report-channels` |
| **Obras** | `GET /works` · `GET /works/map` · `GET /works/{id}` · `/events` · `/snapshots` |
| **IA y medios** | `POST /works/{id}/explain` · `POST /works/{id}/chat` · `GET /works/{id}/media` |
| **Seguimiento** | `POST/DELETE /works/{id}/follow` · `GET /me/followed-works` · `GET/PUT /me/subscription` |
| **Verificación** | `POST /evidence` · `POST /evidence/{id}/analyze` · `GET /analyses/{id}` |
| **Alertas** | `GET /notifications` · `GET /notifications/unread-count` · `POST /notifications/read-all` |
| **Reportes** | `POST /reports` · `GET /reports/{id}/pdf` · `POST /works/{id}/report-assistant` |
| **Administración** | `/admin/*` (ingestas, simulación de eventos, agente, panel de demo) — requiere `X-Admin-Key` |

El contrato completo, con modelos de datos y ejemplos, está en [`docs/backend-api-spec.md`](docs/backend-api-spec.md).

## Pruebas

```bash
# Backend: pruebas de aceptación T01–T12, ingesta, medios, explicaciones, correo y asistente
cd backend && python -m pytest -v

# App: ViewModels, cola offline, validación de explicaciones y asistente de denuncias
cd flutter && flutter test
```

Las pruebas del backend usan una base de datos temporal propia, así que no tocan los datos reales.

## Despliegue

El backend corre en **AWS EC2** con Docker Compose:

1. Copiar el código al servidor y ejecutar `docker compose up -d --build`. Al arrancar, la base existente se migra sola (columnas e índices nuevos, sin borrar datos).
2. En el `.env` del servidor: `ADMIN_KEY` larga y aleatoria, `ALLOW_USER_HEADER=false`.
3. Cargar el dataset con `python -m app.cli load-lima`.

La base SQLite vive en un volumen de Docker (`obracheck_db`) y las fotos de evidencia en `backend/storage/`.

## Privacidad y uso responsable

- **Sin cuentas ni datos personales**: la demo funciona sin registro.
- **Datos oficiales, no acusaciones**: la app muestra lo que publican las fuentes y marca las diferencias como *posibles* inconsistencias; no califica hechos como infracciones.
- **IA con límites claros**: las respuestas de Gemma se validan con esquemas estrictos, citan los datos usados y se marcan cuando son simuladas.
- **Redes sociales apagadas por defecto**: cuando se activan, solo se consultan en casos críticos y se marcan como no verificadas.

## Documentación

| Documento | Contenido |
|---|---|
| [`docs/backend-api-spec.md`](docs/backend-api-spec.md) | Contrato de la API, modelo de datos, motor de eventos, integración con Gemma y pruebas de aceptación |
| [`docs/Vigia_de_Obras_Especificacion.docx`](docs/Vigia_de_Obras_Especificacion.docx) | Especificación funcional y técnica |
| [`docs/obracheck_denuncias.pdf`](docs/obracheck_denuncias.pdf) | Canales de denuncia ciudadana |
| [`backend/README.md`](backend/README.md) | Detalles del backend |
| [`flutter/README.md`](flutter/README.md) | Detalles de la app |
| [`backend/data/obras_lima/README.md`](backend/data/obras_lima/README.md) | Metodología del dataset |

## Equipo

Proyecto desarrollado para **DevFest Lima 2026**.

| Integrante | GitHub |
|---|---|
| Jhan Mocaico | [@JhanME](https://github.com/JhanME) |
| sebastianherrera77 | [@sebastianherrera77](https://github.com/sebastianherrera77) |
