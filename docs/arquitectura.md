# Por qué está armado así

Las decisiones de fondo de Control, y el problema real que cada una resuelve.
Copiar la estructura sin esto es copiar la mitad.

---

## El problema

Al 27 de agosto de 2026, Eleevate tiene dos clientes con POS: **Shakeaholic**
(juguería, The Harbor, Mérida) y **Hojaldras Lily** (panadería). Cada uno con
su proyecto de Supabase y su repo.

Sus esquemas comparten 57 tablas prácticamente idénticas. El historial de
migraciones explica por qué: Lily arrastra las ~140 migraciones completas de
Shakeaholic —`doble_scoop_por_marca`, `mancuernas`, `wifi_portal`— y encima
trae una cola de doce propias del 26 de agosto: `categorias_de_panaderia`,
`menu_real_de_lily`, `produccion_del_dia` y, la que lo delata todo,
`quitar_categorias_del_motor_original`.

Tres síntomas de lo mismo:

- En Lily, `app_data.id = 'hojaldraslily'` pero sus llaves siguen siendo
  `shakeIngs`, `shakeRecipes`, `proteins`. La panadería carga el modelo de
  datos de la juguería.
- `produccion` existe solo en Lily. `_respaldo_pruebas_28jul` y
  `_respaldo_pruebas_30jul` existen solo en Shakeaholic. Ya divergieron en
  ambas direcciones.
- El método de crear un POS nuevo era **clonar todo y podar**.

Eso funciona para el cliente 2. Con cinco hay cinco verdades distintas de qué
es "el sistema"; con quince ya no se puede arreglar un bug sin repetirlo
quince veces a mano.

Y una segunda mitad del problema: **enterarse de que un local está caído
porque el cliente escribe por WhatsApp.**

---

## Un proyecto Supabase por cliente, y un plano de control aparte

La alternativa era una sola base multi-tenant con `tenant_id` en todo. Se
descartó, y no por gusto:

- Reescribir ~140 migraciones de RLS con dos clientes ya vendiendo es un costo
  enorme por un beneficio que a esta escala no hace falta.
- El aislamiento vale más: un cliente no puede tumbar a otro, se respalda y se
  restaura individualmente, y "tu base de datos es tuya" es argumento de venta.

Reconsiderarlo cerca de los treinta clientes, cuando el costo por proyecto
empiece a pesar más que el aislamiento.

Lo que sí cambia: **Control no es una base de datos más.** No guarda las
ventas de nadie. Guarda quién tiene qué, en qué versión, y si está vivo.

---

## Push, no pull

Cada instalación le reporta a Control. Control no consulta la base de nadie.

Si fuera al revés, Control tendría que guardar el `service_role` de los
cuarenta clientes —cuarenta llaves maestras en un solo lugar es exactamente
el sitio donde no las quieres— y aun así no alcanzaría a la PC del local, que
vive detrás del NAT de un módem doméstico.

Latiendo hacia afuera, Control no necesita alcanzar a nadie y no guarda
ninguna llave de nadie. El único secreto que viaja es `token_latido`, que es
de escritura y no lee nada.

---

## Estado deseado, no comandos

El tablero no ejecuta migraciones por SSH. Publica una **intención**:

```json
{ "canal": "estable", "nucleo": "1.0.0", "modulos": { "lealtad": {...} } }
```

Cada instalación la recibe en la respuesta de su propio latido y se encarga de
parecerse a eso. Es el modelo de reconciliación.

La consecuencia práctica importa: activar un módulo desde el tablero **no
puede romper nada en el instante**. Escribe una fila. El cliente la recoge en
su siguiente latido y reporta si pudo.

---

## Núcleo + módulos, no forks

Deja de existir "el sistema de Lily". Existe núcleo 1.x y una lista de
módulos activos.

El catálogo de `modulos` no está inventado: sale de partir el sistema que ya
corre. Cada módulo agrupa tablas que existen de verdad hoy. `produccion` —lo
horneado del día— es lo único que Lily tiene y Shakeaholic no. Eso no es otro
sistema: es el mismo núcleo con un módulo distinto activo. **Escrito así, se
vende dos veces.**

Un **giro** (juguería, panadería, cafetería, mostrador) es un preset de
módulos más semillas. Vender a la siguiente panadería deja de ser "clonar la
juguería y quitarle los scoops": es elegir un renglón.

Cuando un cliente pida algo nuevo, la pregunta es siempre la misma —
**¿lo va a querer alguien más?**

- Sí → es un módulo del catálogo, y lo cobras N veces.
- No → va en la capa de extensión de ese cliente, y lo cobras como desarrollo.

Lo que nunca vuelve a pasar es que la petición de un cliente entre al tronco
común.

---

## El semáforo se define una sola vez

En `fn_flota()`, en la base. Si se calculara en el navegador, el día que
agregues una regla tendrías dos verdades.

- **rojo** — algo impide vender AHORA
- **ámbar** — algo está mal pero el local sigue operando
- **verde** — abierto, latiendo, sin pendientes
- **gris** — cerrado, pausado o en implementación. No es una falla.

El gris no es un detalle estético: sin él, el tablero pasa la noche en rojo y
deja de mirarse. Un tablero que grita cuando no pasa nada no sirve.

---

## Toda alerta se cierra sola

Ninguna alerta cuenta historia vieja e irremediable. `fn_evaluar_alertas()`
corre cada minuto, abre lo que falta y **cierra lo que ya se arregló**.

Esto viene de algo que ya costó caro en la operación de Shakeaholic: un
contador de "comandas que fallaron: 21" que sumaba un mes de historia
irreimprimible consiguió que nadie mirara ese número nunca más.

> Un indicador que no puede volver a verde deja de leerse.

---

## Autenticado no es lo mismo que operador

El tablero entra por magic link. Cualquiera puede pedir uno y quedar
autenticado; eso solo abre la puerta.

**Ver algo** exige una fila en `operadores`, y esa fila la crea un trigger
únicamente si el correo estaba en `invitaciones` de antemano. Quien no fue
invitado entra a una pantalla que le dice que no tiene acceso y no puede leer
una sola fila de nada.

---

## Trampas de Postgres que ya cobraron su cuota

Todas se encontraron construyendo esto, en este orden:

**`plpgsql` resuelve todas las referencias a `NEW`/`OLD` antes de evaluar un
`CASE`.** Un trigger compartido con
`case tg_table_name when 'cliente_modulos' then new.cliente_id ... end`
revienta al dispararse sobre una tabla que no tiene esa columna, aunque esa
rama nunca se tome. Se arma el identificador desde `to_jsonb(new)`.

**`x = any ((select arreglo from ...))` compara `text` contra `text[]`.**
Postgres lee la subconsulta como un *conjunto de arreglos*, no como un
arreglo de textos. Hay que traer el arreglo a una variable primero.

**Ordenar por número de dependencias no es un orden topológico.**
`catalogo-publicado` y `costeo` tienen una dependencia cada uno, y
alfabéticamente el primero va antes — justo cuando depende del segundo. Hace
falta la *profundidad* en el grafo, no el grado. Lo cazó el propio trigger de
validación al dar de alta el primer cliente, que es exactamente para lo que
está.

**Una llave foránea desde la bitácora inmoviliza a la gente.** `bitacora.actor`
con `on delete restrict` impedía dar de baja a un operador: su propio
historial lo retenía para siempre, y borrar la bitácora para poder borrarlo a
él es justo lo que una bitácora no debe permitir. Va con `on delete set null`
y el correo congelado en `actor_texto`: el enlace se suelta, el hecho no.

---

## Lo que Control NO hace (todavía)

- **No crea proyectos de Supabase.** `fn_alta_cliente()` deja el cliente
  declarado con su token y sus módulos; crear el proyecto y correr las
  migraciones es la Fase 2.
- **No aplica migraciones.** Escribe el estado deseado; nadie lo reconcilia
  todavía. Fase 3.
- **No cobra.** El catálogo tiene columna de precio y va vacía a propósito:
  el modelo de cobro es tuyo. Fase 4.
- **No guarda gráficas de latidos.** Se miran una vez, se ven bonitas y no
  cambian ninguna decisión. Lo que cambia decisiones es qué está roto ahora y
  en qué local.
