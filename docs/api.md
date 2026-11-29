# Contrato de API · Ramas (Flutter ↔ FastAPI)

> **Base URL:** `/api` (mismo dominio en Vercel; en local `http://localhost:8000/api`)  
> **Auth:** `Authorization: Bearer <supabase_jwt>` en todos los endpoints salvo `GET /api/health` y `GET /api/auth/username-available`.  
> **Formato:** `Content-Type: application/json; charset=utf-8` · Fechas en **ISO-8601 UTC** (`"2026-11-28T03:00:00Z"`) · Claves JSON en **`snake_case`**.  
> **Regla de oro:** Flutter **nunca recalcula dinero ni historial**; solo renderiza lo que devuelve el backend.

---

## 1. Mapa rápido: Pantalla → Endpoints

| Pantalla / Ruta Flutter | Archivo | Endpoints que consume | Cuándo los llama |
|---|---|---|---|
| `/` (`WelcomeScreen`) | `welcome_screen.dart` | Supabase Auth anónima + (opcional) `GET /api/health` | Al tocar **"Probar con cuenta de ejemplo"** |
| `/inicio` (`InicioScreen`) | `inicio_screen.dart` | `GET /api/account`<br>`GET /api/proposals?status=pending` | Al entrar y tras cualquier `mutate()` |
| `/plan/sugeridos` (`PlanSugeridosScreen`) | `plan_opciones_screen.dart` | `GET /api/profile` | Al abrir (Flutter arma las 5 sugerencias con `profile`) |
| `/plan/objetivo` (`PlanObjetivoScreen`) | `plan_objetivo_screen.dart` | `GET /api/profile` | Al abrir (al elegir un camino navega a `/plan/rama`, paso 2, y desde ahí a `/plan/resultado`) |
| `/plan/personalizar` (`PlanPersonalizarScreen`) | `plan_opciones_screen.dart` | *Ninguno* (catálogo local de 7 `RuleKind`) | Navega a `/plan/rama` o `/plan/nuevo` |
| `/plan/nuevo` (`PlanNuevoScreen`) | `plan_nuevo_screen.dart` | *Ninguno* | Solo captura texto (máx 280 chars) y pasa a `/plan/entendido` |
| `/plan/entendido` (`PlanEntendidoScreen`) | `plan_entendido_screen.dart` | `POST /api/plans/interpret` | Al cargar la pantalla con el texto libre |
| `/plan/rama` (`PlanRamaScreen`) | `plan_entendido_screen.dart` | *Ninguno* | Edición local de `value`, `limit`, `cushion`, `goal` |
| `/plan/resultado` (`PlanResultadoScreen`) | `plan_resultado_screen.dart` | `POST /api/plans/simulate` (×1 a ×3 si compara)<br>`GET /api/plans/active` · `GET /api/plans/past`<br>`POST /api/plans/activate` | Al cargar resultado, al abrir picker de ramas, y al confirmar en `ActivationSheet` |
| `/planes` (`PlanesScreen`) | `planes_screen.dart` | `GET /api/plans/active`<br>`GET /api/plans/past`<br>`POST /api/plans/simulate` (si hay plan activo)<br>`POST /api/plans/active/pause` | Al abrir la pestaña y al tocar Pausar / Reanudar |
| `/aprobar` (`AprobarScreen`) | `aprobar_screen.dart` | `GET /api/proposals?status=pending`<br>`POST /api/proposals/{id}/approve`<br>`POST /api/proposals/{id}/reject` | Al abrir la pestaña y al tocar Aprobar / Ahora no |
| `/aprobar/:id` (`PropuestaScreen`) | `propuesta_screen.dart` | `GET /api/proposals/{id}` (o cache de `proposals`)<br>`POST /api/proposals/{id}/approve`<br>`POST /api/proposals/{id}/reject` | Al abrir el detalle y al decidir |
| `/historial` (`HistorialScreen`) | `historial_screen.dart` | `GET /api/history`<br>`GET /api/proposals?status=pending`<br>`GET /api/plans/active`<br>`POST /api/proposals/{id}/approve` · `reject`<br>`POST /api/plans/active/pause` | Al abrir y al aprobar/rechazar/pausar desde una fila |
| Hoja `Simular` (`DemoPanel`) | `demo_panel.dart` | `POST /api/events/income`<br>`POST /api/events/rate`<br>`POST /api/events/tick`<br>`POST /api/demo/reset` | Al tocar los 4 eventos demo o **"Reiniciar demo"** |

---

## 2. Enums y modelos compartidos (contrato exacto con `models.dart`)

### `RuleKind` (`kind`)
| Valor en JSON (`snake_case`) | Enum en Flutter | Significado de `value` | Usa `goal` |
|---|---|---|---|
| `"save_pct"` | `RuleKind.savePct` | Porcentaje (`5`..`80`) de cada cobro a USD | No (`0`) |
| `"save_fixed"` | `RuleKind.saveFixed` | Monto fijo en USD (`10`..`500`) de cada cobro | No (`0`) |
| `"yield_idle"` | `RuleKind.yieldIdle` | Días sin usar (`1`..`30`) para pasar a rendimiento | No (`0`) |
| `"convert_on_rate"` | `RuleKind.convertOnRate` | Cotización ARS/USD (`1000`..`1500`) bajo la cual pasa a pesos | No (`0`) |
| `"buy_on_rate"` | `RuleKind.buyOnRate` | Cotización ARS/USD (`1000`..`1500`) bajo la cual compra USD | No (`0`) |
| `"buy_monthly"` | `RuleKind.buyMonthly` | Monto mensual en USD (`10`..`500`) para compra periódica | No (`0`) |
| `"save_goal"` | `RuleKind.saveGoal` | Porcentaje (`5`..`80`) de cada cobro hasta juntar `goal` | **Sí** (`500`..`10000` USD) |

### Objeto `PlanRule`
```json
{
  "kind": "save_pct",
  "value": 30,
  "limit": 500,
  "cushion": 200000,
  "goal": 0
}
```
- `limit`: máximo por movimiento en **US$** (`100`..`1000`, default `500`).
- `cushion`: piso que nunca se toca en **pesos ARS** (`0`..`1000000`, default `200000`).
- `goal`: meta en **US$** (solo `save_goal`, `0` en los demás).

### `HistoryStatus` y `HistoryIcon`
- `status`: `"waiting"` | `"done"` | `"rejected"` | `"expired"` | `"plan"`
- `icon`: `"guardar"` | `"rend"` | `"no"` | `"espera"` | `"plan"` | `"pesos"`

---

## 3. Detalle pantalla por pantalla (Requests y Responses)

### 3.0 Health Check
**`GET /api/health`** *(sin JWT)*
```json
// Response 200
{
  "ok": true,
  "version": "0.1.0",
  "mode": "demo"
}
```

---

### 3.1 Pantalla `/` (`WelcomeScreen`) y Autenticación

#### A) Modo demo ("Probar sin cuenta")
1. El usuario toca **"Probar con cuenta de ejemplo"** / **"Probar sin cuenta"**.
2. Flutter ejecuta `supabase.auth.signInAnonymously()` y obtiene el JWT.
3. Navega a `/inicio`, que dispara `GET /api/account`. Si es un `user_id` nuevo, el backend crea automáticamente su perfil `demo`, los saldos iniciales de ejemplo (`$788` en pesos eq, `$871` en dólares, `$415` en rendimiento), el plan demo activo, el historial inicial y 1 propuesta pendiente para que la demo arranque lista.

#### B) Registro y Login (Supabase Auth nativo)
- **Disponibilidad de `username` (en tiempo real):** `GET /api/auth/username-available?username=juan_perez` *(sin JWT)*
  - Normaliza a minúsculas y valida el formato `^[a-z0-9_]{3,20}$`.
  - **Response `200 OK`:**
```json
{
  "username": "juan_perez",
  "available": true,
  "reason": null
}
```
  *(Si es inválido o ya existe, devuelve `"available": false` y un `"reason"` listo para mostrar en pantalla.)*
- **Registro desde Flutter:**
  ```dart
  await supabase.auth.signUp(
    email: email,
    password: password, // mín. 8 caracteres
    data: {'username': username.trim().toLowerCase()},
  );
  ```
  - La confirmación de email está desactivada (`enable_confirmations = false`): Supabase devuelve sesión activa de inmediato.
  - Un trigger atómico en PostgreSQL (`handle_new_registered_user`) crea la fila en `public.accounts` con saldos limpios en **`$0`**, `mode: "live"`, `username` único y sin plan/propuestas/historial. Si el `username` falta, no cumple el formato o ya existe, el `signUp` falla y revierte el alta automáticamente.
- **Login desde Flutter:** `supabase.auth.signInWithPassword(email: email, password: password)` (solo email + password).
- **Cerrar sesión:** `supabase.auth.signOut()`.

---

### 3.2 Pantalla `/inicio` (`InicioScreen`)

#### A) Saldos y cotización: `GET /api/account`
- **Request:** sin body (`Authorization: Bearer <jwt>`).
- **Response `200 OK`:**
  > **Importante (`models.dart`):** `pesos`, `dolares` y `rendimiento` están todos expresados **en dólares (US$)** para poder sumarse (`total = pesos + dolares + rendimiento`). Flutter calcula pesos reales multiplicando `pesos * rate`.
```json
{
  "pesos": 788,
  "dolares": 871,
  "rendimiento": 415,
  "rate": 1280,
  "mode": "demo",
  "belotag": null,
  "username": null
}
```
  *(Para cuentas registradas, `mode` es `"live"`, `username` trae el handle registrado y los saldos iniciales arrancan en `0`.)*

#### B) Aviso amarillo "Tu agente espera tu OK": `GET /api/proposals?status=pending`
- **Request:** sin body.
- **Response `200 OK`:** lista de propuestas pendientes (puede venir `[]`).
```json
{
  "proposals": [
    {
      "id": "p_1764",
      "title": "Llegó tu cobro de US$1.200",
      "action": "Guardar US$360 en dólares",
      "done_title": "Guardaste US$360 en dólares",
      "rejected_title": "No guardaste US$360",
      "lines": [
        {
          "label": "Queda en pesos",
          "sub": "unos $1.075.200 para tus gastos",
          "amount": 840,
          "main": false
        },
        {
          "label": "Pasar a dólares",
          "sub": "lo que dice tu plan",
          "amount": 360,
          "main": true
        }
      ],
      "reason": "Tu plan dice: **guardar el 30 % de cada cobro**.",
      "rate": 1280,
      "expires_at": "2026-11-28T11:12:44Z",
      "d_pesos": -360,
      "d_dolares": 360,
      "d_rend": 0
    }
  ]
}
```

---

### 3.3 Pantallas `/plan/sugeridos` y `/plan/objetivo`

#### Perfil de ingresos y gastos: `GET /api/profile`
- **Request:** sin body.
- **Response `200 OK`:**
```json
{
  "income": 1200,
  "income_every": "una vez por mes",
  "spend": 840,
  "rate": 1280
}
```
- Con esto Flutter calcula las 5 sugerencias en `suggestedPlans(profile)` y los 3 caminos en `goalOptions(...)`.
- Al elegir un camino y pulsar **"Ajustar este camino"** en `/plan/objetivo`, navega al paso 2 (`/plan/rama`) para ajustar números, límite por movimiento y colchón; al confirmar (**"Probar y comparar opciones"**) navega a `/plan/resultado` pasando la regla ajustada + las otras opciones a comparar (dispara `POST /api/plans/simulate` para cada una).

---

### 3.4 Pantalla `/plan/entendido` (`PlanEntendidoScreen`)

#### Traducir texto libre a regla: `POST /api/plans/interpret`
*(También se acepta alias `/api/plans/translate` si lo prefieren, pero `repository.dart` apunta a `/api/plans/interpret`.)*

- **Request:**
```json
{
  "text": "Guardar el 30 % de lo que cobro en dólares"
}
```
- **Response `200 OK` (regla entendida):**
```json
{
  "understood": true,
  "rule": {
    "kind": "save_pct",
    "value": 30,
    "limit": 500,
    "cushion": 200000,
    "goal": 0
  },
  "warnings": []
}
```
- **Response `200 OK` (no entendida / ambigua):**
  > En Flutter (`Future<PlanRule?> interpret(String text)`), cuando no se entiende o es ambigua devuelve `null` y muestra `_NotUnderstood` con los 4 ejemplos. También puede responder `422` si quieren mostrar una pregunta concreta:
```json
{
  "understood": false,
  "rule": null,
  "reason": "ambiguous",
  "ask": "¿Qué porcentaje querés guardar de cada cobro?"
}
```

---

### 3.5 Pantalla `/plan/resultado` (`PlanResultadoScreen`) + Hoja `ActivationSheet`

#### A) Simular plan contra los últimos 6 meses: `POST /api/plans/simulate`
> Si el usuario compara ramas en la misma gráfica (hasta 3 en total), Flutter llama este endpoint por cada `PlanRule` (o en paralelo).

- **Request:**
```json
{
  "rule": {
    "kind": "save_pct",
    "value": 30,
    "limit": 500,
    "cushion": 200000,
    "goal": 0
  }
}
```
- **Response `200 OK`:**
  > Nota: `hecho` y `con_plan` son arrays del mismo largo que `months`, representando el patrimonio **acumulado** mes a mes en US$. Flutter calcula `diff` y `monthly` automáticamente desde ellos.
```json
{
  "simulation_hash": "sim_9f82c1a0",
  "months": ["jun", "jul", "ago", "sep", "oct", "nov"],
  "hecho": [1320, 1450, 1530, 1650, 1770, 1890],
  "con_plan": [1362, 1510, 1578, 1759, 1914, 2074],
  "scenarios": [
    { "label": "El dólar sube 10 %", "delta": 95 },
    { "label": "El dólar queda igual", "delta": 22 },
    { "label": "El dólar baja 15 %", "delta": -48 }
  ],
  "baseline_label": "Lo que hiciste",
  "data_source": "Cuenta de ejemplo · jun–nov",
  "rate_source": "Dólar MEP · jun–nov"
}
```

#### B) Activar el plan (al confirmar en `ActivationSheet`): `POST /api/plans/activate`
- **Request:**
```json
{
  "rule": {
    "kind": "save_pct",
    "value": 30,
    "limit": 500,
    "cushion": 200000,
    "goal": 0
  },
  "simulation_hash": "sim_9f82c1a0"
}
```
- **Response `200 OK`:**
```json
{
  "plan": {
    "rule": {
      "kind": "save_pct",
      "value": 30,
      "limit": 500,
      "cushion": 200000,
      "goal": 0
    },
    "since": "hoy",
    "paused": false
  }
}
```
- **Error `400 Bad Request`** si `simulation_hash` no corresponde a esa regla (evita activar sin haber simulado).

---

### 3.6 Pantalla `/planes` (`PlanesScreen`)

#### A) Plan activo actual: `GET /api/plans/active`
- **Response `200 OK` (con plan):**
```json
{
  "plan": {
    "rule": {
      "kind": "save_pct",
      "value": 30,
      "limit": 500,
      "cushion": 200000,
      "goal": 0
    },
    "since": "1 oct",
    "paused": false
  }
}
```
- **Response `200 OK` (sin plan):** `{ "plan": null }`

#### B) Ramas pasadas (historial de planes anteriores): `GET /api/plans/past`
- **Response `200 OK`:**
```json
{
  "past_plans": [
    {
      "rule": {
        "kind": "save_pct",
        "value": 20,
        "limit": 500,
        "cushion": 200000,
        "goal": 0
      },
      "since": "1 jun",
      "until": "30 sep"
    }
  ]
}
```

#### C) Pausar o reanudar plan activo: `POST /api/plans/active/pause`
- **Request:**
```json
{
  "paused": true
}
```
- **Response `200 OK`:**
```json
{
  "plan": {
    "rule": {
      "kind": "save_pct",
      "value": 30,
      "limit": 500,
      "cushion": 200000,
      "goal": 0
    },
    "since": "1 oct",
    "paused": true
  }
}
```
- **Efecto en backend:** si `paused: true`, cancela propuestas `pending` del plan y agrega un registro en `audit_log` (`"Pausaste tu plan"` / `"Reanudaste tu plan"`).

---

### 3.7 Pantallas `/aprobar` y `/aprobar/:id` (`AprobarScreen`, `PropuestaScreen`)

#### A) Obtener lista o detalle de propuestas
- `GET /api/proposals?status=pending` *(ver §3.2 B)*
- `GET /api/proposals/{id}` *(mismo objeto `Proposal`; `404` si no existe o ya no está pendiente)*

#### B) Aprobar una propuesta: `POST /api/proposals/{id}/approve`
- **Request:**
  > `idempotency_key` evita doble ejecución si la persona toca dos veces o reintenta por red lenta.
```json
{
  "idempotency_key": "550e8400-e29b-41d4-a716-446655440000"
}
```
- **Response `200 OK` (ejecutada o idempotente):**
```json
{
  "status": "executed",
  "message": "Listo: guardaste US$360 en dólares.",
  "account": {
    "pesos": 428,
    "dolares": 1231,
    "rendimiento": 415,
    "rate": 1280
  }
}
```
- **Response `409 Conflict` (vencida o cotización se movió > 1 %):**
```json
{
  "status": "cancelled_rate_changed",
  "message": "El precio del dólar cambió más de 1 %. Te preparé una propuesta nueva.",
  "replacement_proposal_id": "p_1890"
}
```
  *(O `"status": "expired"`, `"message": "Esta propuesta venció. No se movió plata."`)*

#### C) Rechazar una propuesta ("Ahora no"): `POST /api/proposals/{id}/reject`
- **Request:** `{}` (sin body requerido).
- **Response `200 OK`:**
```json
{
  "status": "rejected",
  "message": "No se movió plata. Queda anotado en tu historial."
}
```

---

### 3.8 Pantalla `/historial` (`HistorialScreen`)

#### Listar movimientos y auditoría: `GET /api/history`
*(Además de `GET /api/proposals?status=pending`, ya que Flutter fusiona pendientes arriba del historial y aplica filtros `Todo`, `Esperando`, `Hechos`, `Rechazados` en cliente o vía `?status=`)*

- **Request:** sin body (opcional `?status=done|rejected|expired|plan`).
- **Response `200 OK`:** ordenados del **más reciente al más antiguo**.
```json
{
  "items": [
    {
      "id": "h2",
      "day": "10 nov",
      "time": "08:00",
      "title": "Ganaste por rendimiento",
      "sub": "Tus dólares guardados rindieron",
      "amount": 2.4,
      "status": "done",
      "icon": "rend",
      "why": "Tu plan dice: **poner a rendir lo que no uses en 7 días**. Tus US$360 pasaron una semana sin usarse.",
      "kv": [
        { "key": "Cuánto", "value": "+US$2,40 este mes" },
        { "key": "Aprobado por", "value": "Vos, 10 nov 07:58" },
        { "key": "Resultado", "value": "Listo en belo" }
      ],
      "tech": "account.yields + transaction.approve · op 9e41b02"
    },
    {
      "id": "h4",
      "day": "15 oct",
      "time": "18:42",
      "title": "No pasaste US$200 a pesos",
      "sub": "El dólar bajó y tu plan lo propuso",
      "amount": 200,
      "status": "rejected",
      "icon": "no",
      "why": "Tu agente lo propuso porque **el dólar bajó de 1.250**. Vos dijiste **\"Ahora no\"**. No se movió plata.",
      "kv": [
        { "key": "Cuánto", "value": "US$0 movidos" },
        { "key": "Decidido por", "value": "Vos, 15 oct 18:44" }
      ],
      "tech": "propuesta p_52c1 · cancelada por el usuario"
    }
  ]
}
```
*(Nota: el botón `"Pausar mi plan"` al pie de `HistorialScreen` debe llamar `POST /api/plans/active/pause` igual que en `PlanesScreen`.)*

---

### 3.9 Hoja flotante Simulador (`DemoPanel`)
> **Solo modo demo:** estos 4 endpoints devuelven **`403 Forbidden`** (`{ "detail": "Solo disponible en modo demo." }`) para cuentas registradas (`mode: "live"`).

#### 1) Entra un cobro: `POST /api/events/income`
- **Request:** `{ "amount_usd": 1200 }`
- **Response `200 OK`:**
```json
{
  "message": "Llegó tu cobro de US$1.200. Tu agente te pide OK para guardar US$360.",
  "proposals_created": 1
}
```

#### 2) Cambio de cotización: `POST /api/events/rate`
- **Request:** `{ "delta_pct": -0.05 }` *(o `0.05` para +5 %)*
- **Response `200 OK`:**
```json
{
  "message": "El dólar bajó a 1.216. Tu agente te pide OK para comprar US$148.",
  "rate": 1216,
  "proposals_created": 1
}
```

#### 3) Pasan N días: `POST /api/events/tick`
- **Request:** `{ "days": 7 }`
- **Response `200 OK`:**
```json
{
  "message": "Pasaron 7 días: venció 1 propuesta sin mover plata, ganaste +US$1,66 de rendimiento.",
  "proposals_expired": 1,
  "proposals_created": 0
}
```

#### 4) Reiniciar demo: `POST /api/demo/reset`
- **Request:** `{}`
- **Response `200 OK`:** `{ "ok": true }` *(restaura cuenta de ejemplo, historial inicial, plan demo y 1 propuesta pendiente).*

---

## 4. Endpoints P1 (Multi-fuente, si entran el sábado)

| Método y ruta | Request | Response `200 OK` |
|---|---|---|
| `POST /api/movements/upload` | `multipart/form-data`: `file` (CSV), `bank_hint`? | `{ "bank_detected": "banesco", "count": 47, "date_range": ["2026-06-01", "2026-11-27"], "profile": { "income": 1200, "income_every": "una vez por mes", "spend": 840, "rate": 72.5 }, "warnings": [] }` |
| `GET /api/rates/current?pair=USD_VES` | – | `{ "pair": "USD_VES", "rate": 72.50, "source": "Monitor Dólar (PyDolarVe)", "updated_at": "2026-11-28T14:00:00Z" }` |
| `POST /api/belo/connect` | `{ "belotag": "@usuario" }` | `{ "status": "connected" }` |
| `POST /api/binance/connect` | `{ "api_key": "...", "api_secret": "..." }` | `{ "status": "connected", "balances": { "usdt": 420.5 } }` *(400 si tiene permiso de retiro)* |

---

## 5. Checklist de alineación Flutter ↔ Backend
1. **`Account` en US$:** El backend devuelve `pesos`, `dolares` y `rendimiento` en equivalentes USD + `rate`, igual que `models.dart`.
2. **Los 7 `RuleKind`:** Backend debe soportar los 7 (`save_pct`, `save_fixed`, `yield_idle`, `convert_on_rate`, `buy_on_rate`, `buy_monthly`, `save_goal`), no solo 4.
3. **Pares en `lines` y `kv`:** En JSON enviamos objetos `{"label", "sub", "amount", "main"}` y `{"key", "value"}` en lugar de tuplas posicionales para facilitar Pydantic/Dart `fromJson`.
4. **Formato de errores HTTP:** Para `400`, `401`, `409`, `422`, `500` devolver siempre `{ "detail": "Mensaje corto en español para mostrar en pantalla" }`.
