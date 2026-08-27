# Control — memoria del proyecto

Para quien retome esto en otra sesión. Qué está vivo, qué decisión ya se tomó
y por qué, y qué trampas ya costaron caro.

**Este repo NO es un POS.** Es el plano de control de los POS que Eleevate
vende. No guarda ventas de nadie.

---

## 1. El mapa

| Pieza | Dónde | Estado |
|---|---|---|
| Esquema de Control | `supabase/migrations/` | Aplicado en `bqkykkizajsnbiaptfae` |
| Edge function `latido` | `supabase/functions/latido/` | Desplegada, `verify_jwt: false` |
| `@eleevate/latido` | `packages/latido-cliente/` | Escrita; **falta engancharla en los clientes** |
| Tablero | `apps/tablero/` | Compila; falta desplegar a Cloudflare Pages |

Proyecto Supabase: **`bqkykkizajsnbiaptfae`** (Eleevate Control, us-east-2).

Los dos clientes que existen hoy:

| Clave | Nombre | Giro | Su Supabase | Su repo |
|---|---|---|---|---|
| `shakeaholic` | Shakeaholic | juguería | `zyjtnaystsporbuzcmqk` | `EleevateMX/ventashake` |
| `hojaldraslily` | Hojaldras Lily | panadería | `fzkdgqqvfkogmxdgqsxj` | `EleevateMX/hojaldraslily` |

---

## 2. Las cuatro cosas que hay que entender

### 2.1 Un proyecto Supabase por cliente. Control es aparte.

No se migró a una sola base multi-tenant y no fue por gusto: reescribir ~140
migraciones de RLS con dos clientes ya vendiendo cuesta mucho más de lo que
aporta a esta escala, y el aislamiento vale más (un cliente no tumba a otro,
se respalda individualmente, "tu base es tuya" vende). Reconsiderarlo cerca de
los treinta clientes.

### 2.2 Push, no pull

Cada instalación le reporta a Control. Control **nunca** consulta la base de un
cliente y **nunca** guarda su `service_role`. El único secreto que viaja es
`clientes.token_latido`, que es de escritura y no lee nada.

Si algún día te ves escribiendo código que se conecta a la base de un cliente
desde aquí, para y relee `docs/arquitectura.md`.

### 2.3 El estado deseado es una intención, no un comando

El tablero no ejecuta migraciones. `fn_activar_modulo()` escribe una fila; la
instalación la recoge en la respuesta de su siguiente latido. Por eso activar
un módulo no puede romper nada en el instante.

### 2.4 Núcleo + módulos, no forks

`produccion` (lo horneado del día) es lo único que Lily tiene y Shakeaholic
no. Eso no es otro sistema: es el mismo núcleo con un módulo distinto activo.

Cuando un cliente pida algo, la pregunta es **¿lo va a querer alguien más?**
Sí → módulo del catálogo, se cobra N veces. No → capa de extensión del
cliente, se cobra como desarrollo. Nunca al tronco común.

---

## 3. Las trampas que ya costaron caro

**`plpgsql` resuelve todas las referencias a `NEW`/`OLD` antes de evaluar un
`CASE`.** Un trigger compartido con `case tg_table_name when 'x' then
new.columna_que_solo_existe_ahi end` revienta al dispararse sobre otra tabla,
aunque esa rama nunca se tome. Arma el identificador desde `to_jsonb(new)`.

**`x = any ((select arreglo from ...))` compara `text` contra `text[]`.**
Postgres lee la subconsulta como un conjunto de arreglos. Trae el arreglo a
una variable primero.

**Ordenar por `cardinality(requiere)` no es un orden topológico.**
`catalogo-publicado` y `costeo` tienen una dependencia cada uno, y
alfabéticamente el primero va antes — justo cuando depende del segundo. Usa
`fn_modulos_en_orden()`, que calcula profundidad en el grafo.

**Una llave foránea desde la bitácora inmoviliza a la gente.** `bitacora.actor`
va con `on delete set null` y el correo congelado en `actor_texto`. Borrar la
bitácora para poder dar de baja a alguien es justo lo que una bitácora no debe
permitir.

**No todo contador mayor que cero es una alerta.** `impresoras_conectadas: 2`
es la mejor noticia del día. Solo alertan las claves declaradas en
`senales_salud`, y desde su umbral.

**Sin `clientes.horario`, el tablero amanece en rojo.** A las 6 am ningún local
vende y ninguna caja está prendida, y eso no es una falla. Los horarios que
trae la semilla son una **suposición**, no un dato: corrígelos.

---

## 4. Reglas de esta base

- **Toda alerta se cierra sola** cuando su causa desaparece. Un indicador que
  no puede volver a verde deja de leerse. Esto ya pasó en Shakeaholic con
  "comandas que fallaron: 21" contando un mes irreimprimible.
- **El semáforo se define una sola vez**, en `fn_flota()`. Nunca en el
  navegador.
- **Autenticado ≠ operador.** El magic link solo abre la puerta; ver algo
  exige fila en `operadores`, que nace de `invitaciones`.
- **Todas las tablas con RLS**, todas las funciones con `set search_path`, y
  las `SECURITY DEFINER` verifican `fn_es_operador()` por dentro porque se
  saltan RLS.
- **El latido nunca puede tumbar el POS.** `@eleevate/latido` no lanza hacia
  afuera, no bloquea, y con Control caído el POS ni se entera.

---

## 5. Lo siguiente

**Fase 0 está completa pero no enganchada.** El tablero muestra latidos de
prueba que se mandaron a mano. El siguiente paso real es poner
`@eleevate/latido` en las apps de `ventashake` y `hojaldraslily` — ver
`docs/latido.md`. Hasta que eso pase, el tablero no dice la verdad.

Después: Fase 1 (partir las ~140 migraciones en núcleo y módulos de verdad),
que es el trabajo pesado y se hace una sola vez.

---

## 6. Convenciones

Español en todo: código, comentarios, nombres de tabla y de función. Prefijo
`fn_` para funciones, `tg_` para triggers. Los `.bat` y `.ps1`, si algún día
los hay, en ASCII puro.
