# Guía para Frontend: Conectar Ramas con belo y el Agente IA

> **Para quién es esta guía:** para el equipo de Flutter, explicada sin jerga de backend.  
> Complementa [`docs/api.md`](./api.md) con **los nuevos endpoints de belo y del Agente IA**.  
> **Regla de oro:** Flutter sigue haciendo **cero cálculos** de dinero; solo muestra JSON en pantalla y llama endpoints.

---

## 1. Cómo funciona (versión simple en 30 segundos)

Antes tenías solo el **modo demo** (saldos inventados de ejemplo). Ahora el usuario puede alternar entre:

- **`mode: "demo"`:** todo igual que antes (saldos de ejemplo + `DemoPanel`).
- **`mode: "belo"`:** el backend lee la cuenta **real** del usuario en **belo** y, cuando el usuario toca **"Aprobar"**, ejecuta la operación real en belo.

Para entrar a modo `belo`, el usuario tiene que autorizar a Ramas en la web de belo **una sola vez** (como *"Continuar con Google"*). Después de eso, el backend guarda sus credenciales y las renueva solo.

---

## 2. Cómo instalar, configurar variables y probarlo en 2 minutos

### 2.1 Entorno Python (`.venv`) — solo la primera vez

Si nunca corriste Python/FastAPI en tu compu (especialmente en Linux/Mac), creá un entorno virtual en la raíz del repo (`ramas-repo`):

**Linux / macOS:**
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r api/requirements.txt
# Opcional: si querés cargar un archivo .env automáticamente
pip install python-dotenv
```

**Windows (PowerShell):**
```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r api/requirements.txt
# Opcional: si querés cargar un archivo .env automáticamente
pip install python-dotenv
```

### 2.2 Qué variables de entorno necesita cada escenario

#### A) Probar el backend local (`python -m api.local_dev` + Swagger)
No hace falta configurar Supabase, base de datos ni `CRON_SECRET`. **Solo necesitás:**

| Variable | Obligatoria | Ejemplo / Para qué sirve |
|---|---|---|
| `DEEPSEEK_API_KEY` | Opcional *(recomendada)* | `"sk-tu-api-key"` — Activa el Agente IA real (`agent_used: true`) y el intérprete LLM. Sin ella, responde igual con fallback local. |
| `AGENT_TIMEOUT_SECONDS` | Opcional | `"30.0"` — Timeout total del Agente (default `"22.0"`). |

```powershell
# PowerShell (Windows)
$env:DEEPSEEK_API_KEY="sk-tu-api-key"
python -m api.local_dev
```
```bash
# Bash (Linux / macOS)
export DEEPSEEK_API_KEY="sk-tu-api-key"
python -m api.local_dev
```
*(Si querés usar archivo `.env`, copiá `.env.example` a `.env` —sin subirlo nunca a Git— y completá `DEEPSEEK_API_KEY=...`, asegurándote de tener `python-dotenv` instalado. Si todavía no autorizaste tu cuenta belo en esa compu, corré `python -m belo_mcp.example` una sola vez o usá `/api/belo/oauth/start`).*

Abrí **`http://127.0.0.1:8000/api/docs`** en tu navegador para probar todos los endpoints con **"Try it out"**.

#### B) Probar Flutter apuntando al backend local (`local_dev`)
Aunque `local_dev` no valida JWT (usa el usuario fijo `local-dev-user`), [`Env.hasApi`](../app/lib/core/env.dart#L21-L22) exige `API_BASE`, `SUPABASE_URL` y `SUPABASE_ANON_KEY` para que Flutter salga del modo demo:

```bash
cd app
flutter run -d chrome \
  --dart-define=API_BASE=http://127.0.0.1:8000/api \
  --dart-define=SUPABASE_URL=https://tu-proyecto.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=tu-anon-key
```
> **Ojo:** en Flutter **solo** van `SUPABASE_URL` y `SUPABASE_ANON_KEY` (públicas). **Nunca** pongas `DEEPSEEK_API_KEY`, `SUPABASE_SERVICE_ROLE_KEY` ni `CRON_SECRET` en `--dart-define`.

#### C) Variables para Producción (Vercel + Supabase + Cron)
Referencia completa en [`.env.example`](../.env.example). En Vercel -> *Environment Variables* cargás:

| Variable | Dónde va | Para qué sirve |
|---|---|---|
| `SUPABASE_URL` | Vercel + Flutter (`--dart-define`) | URL de tu proyecto Supabase |
| `SUPABASE_ANON_KEY` | Solo Flutter (`--dart-define`) | Clave pública anon de Supabase |
| `SUPABASE_SERVICE_ROLE_KEY` | Solo Vercel (secreta) | Permite al backend leer/escribir tablas (`accounts`, `belo_connections`, etc.) |
| `SUPABASE_JWT_SECRET` | Solo Vercel *(opcional)* | Solo si el proyecto Supabase usa JWT legacy HS256 (proyectos nuevos usan JWKS automático) |
| `DEEPSEEK_API_KEY` | Solo Vercel (secreta) | Clave del LLM para `/api/plans/interpret`, `/api/agent/*` y `/api/belo/sync` |
| `DEEPSEEK_MODEL` | Solo Vercel *(opcional)* | Default `"deepseek-chat"` |
| `BELO_PUBLIC_BASE_URL` | Solo Vercel | URL pública HTTPS del deploy (ej: `https://ramas.vercel.app`) para armar el `redirect_uri` de OAuth |
| `CRON_SECRET` | Vercel + GitHub Secrets | Token secreto para proteger `/api/cron/agent-tick` (junto con `RAMAS_API_URL` en GitHub Secrets si usás `.github/workflows/agent-cron.yml`) |
| `BELO_ACCESS_TOKEN`, `BELO_REFRESH_TOKEN`, `BELO_CLIENT_ID` | Solo Vercel *(opcionales)* | **No hacen falta** en producción multiusuario (cada usuario conecta su belo vía OAuth Web); solo sirven para fijar una cuenta única headless |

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
- Hoy devuelve una página HTML simple que dice *"Cuenta belo conectada con Ramas. Ya podés volver a la app."*
- *(Si en Flutter Web prefieren que vuelva solo a la app en la misma pestaña, avisen al equipo de backend para cambiar esa respuesta a un redirect automático hacia `/#/inicio`).*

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
