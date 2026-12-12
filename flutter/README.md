# ObraCheck — App Flutter (MVVM)

App móvil del subgrupo **frontend**. Contrato con el backend: [`../docs/backend-api-spec.md`](../docs/backend-api-spec.md).

## Ejecutar

```bash
flutter pub get
flutter run                     # datos de ejemplo (sin backend)
flutter run --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://<ip>:8000/api/v1
flutter test
```

En Windows, activa el Modo de desarrollador (`start ms-settings:developers`), porque los plugins lo necesitan para compilar.

## Flujo de la demo

Abrir la app → permisos de ubicación y cámara → mapa con obras cercanas (carrusel con las más próximas)
→ ficha → seguir / verificar con foto y observaciones → resultado → alertas → reporte.
No hay inicio de sesión.

## Arquitectura (MVVM con `provider`)

```
lib/
  app.dart                 composición de dependencias (Mock | Api)
  config/                  AppConfig (USE_MOCK, API_BASE_URL)
  core/                    catálogos A01–A11 y OBS01–OBS12, formato de fechas y montos, helpers JSON
  data/
    models/                modelos con fromJson según el contrato
    repositories/          interfaces + implementación Api*
    mock/                  repositorios en memoria y datos de ejemplo (mismo JSON del contrato)
    services/              ApiClient (HTTP), LocationService, PhotoService, PermissionService
  ui/<pantalla>/           *_view.dart (View) + *_viewmodel.dart (ViewModel)
    startup/ explore/ work_detail/ zone/ verify/ alerts/ report/ profile/ home/ shared/
```

Reglas: la **View** solo pinta y delega en su **ViewModel** (`ChangeNotifier`). El ViewModel usa
**repositorios** (interfaces) y nunca llama HTTP directamente. Cambiar de mock a API real es solo un flag.

Las pruebas en `test/` cubren los criterios T01–T03 y T06–T09 de la especificación.
