# Guía para Frontend: Conectar Ramas con belo y el Agente IA

> **Para quién es esta guía:** para el equipo de Flutter, explicada sin jerga de backend.  
> Complementa [`docs/api.md`](./api.md) con **los nuevos endpoints de belo y del Agente IA**.  
> **Regla de oro:** Flutter sigue haciendo **cero cálculos** de dinero; solo muestra JSON en pantalla y llama endpoints.

---

## 1. Cómo funciona (versión simple en 30 segundos)

Antes tenías solo el **modo demo** (saldos inventados de ejemplo). Ahora el usuario puede alternar entre:

- **`mode: "demo"`:** cuenta de ejemplo (anónima, "Probar sin cuenta"): saldos de ejemplo + `DemoPanel`. Es el **único** modo con simulador.
- **`mode: "live"`:** cuenta registrada sin belo: arranca en US$0, sin plan. El simulador responde `403`.
- **`mode: "belo"`:** el backend lee la cuenta **real** del usuario en **belo** y, cuando el usuario toca **"Aprobar"**, ejecuta la operación real en belo. Al desconectar, vuelve a `live` (registrada) o a `demo` (anónima).

Para entrar a modo `belo`, el usuario tiene que autorizar a Ramas en la web de belo **una sola vez** (como *"Continuar con Google"*). Después de eso, el backend guarda sus credenciales y las renueva solo.

---

## 2. Cómo probar el backend en tu compu en 2 minutos (sin Supabase ni configurar bases)

Podés levantar el servidor local listo para probar desde el navegador o conectar Flutter en desarrollo:

1. Abrí una terminal en la raíz del proyecto (`ramas-repo`) y corré:
   ```powershell
   # Opcional: si querés que responda el Agente con DeepSeek real
   $env:DEEPSEEK_API_KEY="sk-tu-api-key"

   python -m api.local_dev
   ```
   *(Si alguna vez no tenés sesión local de belo guardada, primero corré `python -m belo_mcp.example` una sola vez; te abre el navegador para autorizar tu cuenta belo).*

2. Abrí en tu navegador:
   - **`http://127.0.0.1:8000/api/docs`** -> Ahí ves todos los endpoints con botón **"Try it out"** para probar request y response en vivo sin escribir una línea de código.

3. **Si querés probar Flutter apuntando a ese backend local:**
   En desarrollo (`app/`), recordá que [`Env.hasApi`](../app/lib/core/env.dart#L21-L22) requiere `SUPABASE_URL`, `SUPABASE_ANON_KEY` y `API_BASE`:
   ```bash
   flutter run -d chrome \
     --dart-define=API_BASE=http://127.0.0.1:8000/api \
     --dart-define=SUPABASE_URL=https://tu-proyecto.supabase.co \
     --dart-define=SUPABASE_ANON_KEY=tu-anon-key
   ```
   *(En `api.local_dev`, el backend ignora la validación de JWT y usa un usuario fijo `local-dev-user`, pero Flutter igual necesita `SUPABASE_URL` / `SUPABASE_ANON_KEY` para entrar en modo API en vez de caer al `DemoRepository` local).*

---

## 3. Paso a paso: flujo para conectar a un usuario real de belo desde Flutter

Este es el orden exacto de llamadas cuando el usuario toca **"Conectar mi belo"**:

```
1. GET /api/belo/status
   ├─ si connected == true  ────────────────────────────────► listo, ir a /inicio
   ├─ si has_tokens == true ──► POST /api/belo/connect ─────► listo, ir a /inicio
   └─ si has_tokens == false:
        │
        ▼
2. GET /api/belo/oauth/start  ──► devuelve { "auth_url": "https://..." }
        │
        ▼
3. Flutter abre auth_url en el navegador / otra pestaña (`url_launcher`)
   (El usuario inicia sesión en belo y toca Autorizar)
        │
        ▼
4. belo redirige esa pestaña al backend (`/api/belo/oauth/callback`)
   El backend guarda los tokens y pasa la cuenta a mode = "belo".
        │
        ▼
5. Flutter detecta que volvió (haciendo polling cada 2 s a GET /api/belo/status
   hasta ver `has_tokens == true` o `connected == true`)
        │
        ▼
6. POST /api/belo/sync + refreshAll(ref) ───────────────────► ir a /inicio
```

> **Tip importante sobre `DemoPanel` y timeouts (`Dio`):**  
> En [`api_repository.dart`](../app/lib/data/api_repository.dart#L58), `receiveTimeout` global es de `25s`. Como **`POST /api/belo/sync`**, **`POST /api/agent/analyze`** y **`POST /api/agent/ask`** llaman a belo + DeepSeek en vivo, el backend está acotado a `22s`, pero por seguridad conviene usar `Options(receiveTimeout: Duration(seconds: 30))` en esos endpoints puntuales.

---

## 4. Contrato exacto de cada endpoint nuevo

> **Auth:** todos llevan `Authorization: Bearer <supabase_jwt>` salvo `/api/belo/oauth/callback` (al que vuelve el navegador desde belo).  
> **Errores (`400`, `401`, `409`, `429`, `502`):** igual que el resto de la app, traen `{ "detail": "Mensaje corto en español para mostrar en pantalla" }`. Tu `AppError` actual ya lo lee automáticamente.

### 4.1 Ver estado de conexión: `GET /api/belo/status`
Usalo al arrancar o mientras esperás que el usuario termine de autorizar en el navegador.
```json
// Response 200 OK
{
  "connected": false,
  "mode": "demo",          // "demo" | "belo"
  "belotag": null,
  "has_tokens": true,      // true si ya hay sesión autorizada (puede conectar sin abrir navegador)
  "token_source": "user_db" // "user_db" | "env" | "local_file" | "none"
}
```

### 4.2 Pedir link de autorización: `GET /api/belo/oauth/start`
```json
// Response 200 OK
{
  "auth_url": "https://bifrost.belo.app/oauth/authorize?...",
  "state": "token_opaco_de_sesion"
}
```
- **Qué hacés en Flutter:** abrís `auth_url` en el navegador (`url_launcher`). No necesitás usar `state` para nada (lo usa el backend cuando belo vuelve).

### 4.3 Callback de vuelta: `GET /api/belo/oauth/callback`
- **No lo llama Flutter.** Lo abre el navegador cuando belo redirige al usuario después de aprobar.
- Redirige (`303`) de vuelta a la app: **`{APP_PUBLIC_URL}/#/belo?estado=conectado`**, o `estado=error&motivo=...` si algo falló. La pantalla `/belo` de Flutter lee esos parámetros. El motivo nunca se pinta como HTML.

### 4.4 Conectar cuenta (si ya tiene tokens): `POST /api/belo/connect`
```json
// Request (belotag es opcional, puede ir {})
{ "belotag": "@usuario" }
```
```json
// Response 200 OK
{
  "status": "connected",
  "account": {
    "pesos": 1000,
    "dolares": 500,
    "rendimiento": 150,
    "rate": 1280,
    "mode": "belo",
    "belotag": "@usuario"
  },
  "profile": {
    "income": 1200,
    "income_every": "una vez por mes",
    "spend": 300,
    "rate": 1280
  }
}
```
- Si devuelve **HTTP `401`**: el usuario todavía no autorizó o venció su sesión -> mandalo al flujo `oauth/start`.

### 4.5 Sincronizar cuenta y ejecutar agente: `POST /api/belo/sync`
Usalo al **hacer pull-to-refresh** en `InicioScreen` o al tocar *"Sincronizar"* cuando `mode == "belo"`. Trae saldos reales, evalúa el plan activo y crea una propuesta si corresponde.
```json
// Request: {}
// Response 200 OK
{
  "account": { "pesos": 1000, "dolares": 500, "rendimiento": 150, "rate": 1280, "mode": "belo", "belotag": "@usuario" },
  "profile": { "income": 1200, "income_every": "una vez por mes", "spend": 300, "rate": 1280 },
  "proposals_created": 1,
  "message": "Detecté tu cobro de US$1.200 y preparé una propuesta para guardar US$360.",
  "agent_used": true,
  "tools_used": [
    { "tool": "belo_get_balances", "ok": true, "summary": "12 monedas consultadas" },
    { "tool": "belo_list_transactions", "ok": true, "summary": "4 movimientos leídos" }
  ]
}
```
- Después de llamarlo, corré `refreshAll(ref)` para que se actualicen las tarjetas de propuestas e historial.

### 4.6 Preguntarle al agente en lenguaje natural: `POST /api/agent/ask`
Sirve para una pantalla/hoja de *"Preguntarle a mi agente"* usando los datos vivos de la cuenta belo del usuario.
```json
// Request ("question": 1..500 chars)
{ "question": "¿Cuánto saldo y rendimiento anual tengo hoy en belo?" }
```
```json
// Response 200 OK
{
  "reply": "Hoy tenés US$500 en USDT (rindiendo 10,00% anual) y $1.280.000 en ARGt (19,00% anual).",
  "agent_used": true,
  "tools_used": [
    { "tool": "belo_get_balances", "ok": true, "summary": "12 monedas consultadas" },
    { "tool": "belo_list_vaults", "ok": true, "summary": "1 bóvedas consultadas" }
  ]
}
```
- Si no hay DeepSeek configurado o hay timeout, igual responde **`200 OK`** con un resumen real armado desde belo y `"agent_used": false` (nunca rompe la pantalla).

### 4.7 Analizar sin resincronizar perfil completo: `POST /api/agent/analyze`
Igual que `sync`, pero pensado si solo querés la decisión del agente:
```json
// Response 200 OK
{
  "decision": "propose",    // "propose" | "wait"
  "message": "...",
  "proposals_created": 1,
  "proposal": { ... },      // Objeto Proposal completo o null si decision == "wait"
  "agent_used": true,
  "tools_used": [...]
}
```

### 4.8 Desconectar belo y volver a demo: `POST /api/belo/disconnect`
```json
// Request: {}
// Response 200 OK
{
  "status": "disconnected",
  "mode": "demo"
}
```

---

## 5. Cambios en endpoints que ya usabas cuando `mode == "belo"`

1. **`GET /api/account`** ahora incluye dos campos opcionales al final:
   ```json
   {
     "pesos": 1000,
     "dolares": 500,
     "rendimiento": 150,
     "rate": 1280,
     "mode": "belo",
     "belotag": "@usuario"
   }
   ```
   *(Podés leer `mode` en `Account` para saber si mostrar el badge `"Conectado a belo"` en vez del `"MODO DEMO"`).*

2. **`POST /api/proposals/{id}/approve`** se llama **exactamente igual** que antes, pero cuando está en `mode == "belo"` puede devolver estos errores nuevos ya listos para UI:
   - **`409 Conflict` (`awaiting_approval`):** la operación quedó pendiente de aprobación biométrica/PIN dentro de la app de belo:
     ```json
     {
       "status": "awaiting_approval",
       "message": "Aprobá la operación en la app de belo y volvé a tocar Aprobar.",
       "approval_url": "https://...",
       "detail": "Aprobá la operación en la app de belo y volvé a tocar Aprobar."
     }
     ```
   - **`409 Conflict` (`cancelled_rate_changed`)** y **`409 Conflict` (`expired`)**: igual que en demo (ya devuelve `detail` + `replacement_proposal_id` si cambió > 1%).
   - **`400 Bad Request`**: si no alcanza el saldo en belo o si la propuesta era de mover a bóveda (`vaults` en belo MCP son solo lectura, no permite mover fondos desde afuera).
   - **`401 Unauthorized`**: venció la autorización con belo -> redirigir a `GET /api/belo/oauth/start`.
   - **`429 Too Many Requests`** o **`502 Bad Gateway`**: error temporal de belo, con `detail` en español y sin haber movido dinero.

---

## 6. Checklist exacto de qué tocar en `app/lib/`

1. **`pubspec.yaml`**: sumar [`url_launcher`](https://pub.dev/packages/url_launcher) para abrir `auth_url` (y `approval_url` si llega).
2. **`app/lib/data/models.dart`**:
   - Agregar `final String mode;` (`'demo'`) y `final String? belotag;` en `Account`.
   - Crear clases `BeloStatus` y `AgentAskReply`.
3. **`app/lib/data/repository.dart`**:
   - Agregar `beloStatus()`, `startBeloOAuth()`, `syncBelo()`, `disconnectBelo()` y `askAgent(String)` al `abstract class Repository` (y devolver valores dummy en `DemoRepository` para no romper tests locales).
4. **`app/lib/data/api_repository.dart`**:
   - Leer `mode` y `belotag` en `accountFromJson`.
   - Implementar los 5 métodos nuevos usando `_get(...)` y `_post(...)`.
5. **`app/lib/state/providers.dart`**:
   - Agregar `beloStatusProvider` e invalidarlo dentro de `refreshAll(ref)`.
6. **Pantallas (`app/lib/ui/`):**
   - [`welcome_screen.dart`](../app/lib/ui/screens/welcome_screen.dart#L200-L212): habilitar el botón **"Conectar mi belo"** siguiendo el flujo de la sección 3.
   - [`inicio_screen.dart`](../app/lib/ui/screens/inicio_screen.dart#L106-L109): en el `onRefresh`, si `a.mode == 'belo'`, llamar `syncBelo()` antes de `refreshAll(ref)`. Sumar botón/sheet para `askAgent(...)`.
   - [`demo_panel.dart`](../app/lib/ui/components/demo_panel.dart): si `account.mode == 'belo'`, mostrar *"Sincronizar con belo"* y *"Desconectar belo"* en vez de eventos demo (o junto a ellos).

---

## 7. Checklist rápido para probar sin tocar Flutter todavía

1. Levantá el server: `python -m api.local_dev`.
2. Abrí `http://127.0.0.1:8000/api/docs`.
3. Probá en orden con **"Try it out" -> "Execute"**:
   - `GET /api/belo/status` -> ves `has_tokens: true` si ya autorizaste en tu PC, o `false` si no.
   - *(Si `has_tokens` es `false`)*: `GET /api/belo/oauth/start` -> copiá la `auth_url`, abrila en otra pestaña, autorizá en belo, y esperá a ver `"Cuenta belo conectada con Ramas"`.
   - `POST /api/belo/connect` (body `{}`) -> ves tus saldos reales en modo `"belo"`.
   - `POST /api/agent/ask` (body `{"question": "¿Cuánto saldo y rendimiento anual tengo en belo?"}`) -> ves la respuesta real del Agente y qué tools de belo consultó en `tools_used`.
   - `POST /api/belo/sync` -> ves la sincronización + evaluación de propuestas de tu plan activo.

---

## 8. Seguridad y configuración (agregado en la integración)

- **Tokens cifrados:** `access_token`/`refresh_token` de belo se guardan cifrados (Fernet, prefijo `enc:v1:`) con `BELO_TOKEN_KEY`. Si falta, se deriva de la service role key. Generar una clave propia: `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`.
- **Migraciones:** `0002_user_registration.sql` y después `0003_belo_connections.sql` (antes las dos eran 0002).
- **Cron:** queda solo el de GitHub Actions (`agent-cron.yml`, cada 15 min, con `RAMAS_API_URL` + `CRON_SECRET`). Se quitó el cron diario de `vercel.json` para no correr el agente dos veces.
- **`APP_PUBLIC_URL`:** URL de la app web a la que vuelve el callback (en local, `http://localhost:8080`).
