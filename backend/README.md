# Backend — ObraCheck

Espacio del subgrupo **backend** (API Python, ingesta del CSV unificado, motor de eventos A01–A11,
integración con Gemma y notificaciones).

👉 La especificación completa y el contrato que consume la app están en
[`../docs/backend-api-spec.md`](../docs/backend-api-spec.md).

Puntos clave para la demo:

- Base URL: `/api/v1`, JSON en snake_case, instantes en UTC, dato faltante = `null`.
- **Sin autenticación:** todo se asocia a un usuario demo implícito `u_demo`.
- La app Flutter, en modo real, apunta a `http://<ip>:8000/api/v1`.
