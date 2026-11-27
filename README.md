# Ramas

Prueba tu plan antes de usar tu plata. Monorepo: `app/` (Flutter) · `api/` (FastAPI, pendiente) · `supabase/` (pendiente).

## App

```
cd app
flutter pub get
flutter run -d chrome \
  --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=... --dart-define=API_BASE=/api
flutter analyze && flutter test
```

Estructura: `lib/core` (tema, router, env, money) · `lib/ui/{components,screens}`. Falta: `data/` y `state/` (Riverpod) al conectar la API.
