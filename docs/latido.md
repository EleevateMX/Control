# El latido

Cómo hacer que un cliente que ya vendiste aparezca en el tablero. Son quince
minutos por cliente y no hay que tocar su base de datos.

---

## 1. Saca su token

En el tablero, ficha del cliente. O directo:

```sql
select clave, token_latido from public.clientes;
```

El `token_latido` es de **escritura y nada más**: sirve para `POST /latido` y
no lee ni una fila. Si se filtra, lo peor que alguien puede hacer es mentirle
al tablero, y se rota con `fn_rotar_token_latido('clave')` sin tocar nada del
cliente.

## 2. Ponlo en su `.env`

En el repo del cliente (`ventashake`, `hojaldraslily`, el que sea):

```
VITE_LATIDO_URL=https://bqkykkizajsnbiaptfae.supabase.co/functions/v1/latido
VITE_LATIDO_TOKEN=7726cad7-...
```

## 3. Engánchalo

Una vez por app. En el arranque, después de que exista el cliente de Supabase:

```ts
import { iniciarLatido } from '@eleevate/latido'
import { supabase } from '@shake/supabase'

iniciarLatido({
  url: import.meta.env.VITE_LATIDO_URL,
  token: import.meta.env.VITE_LATIDO_TOKEN,

  dispositivo: 'caja-1',            // estable entre reinicios
  tipo: 'caja',
  nombre: 'Caja principal',
  sucursal: 'the-harbor',
  version: __APP_VERSION__,

  // fn_salud_sistema() ya devuelve exactamente lo que Control espera.
  salud: async () => {
    const { data } = await supabase.rpc('fn_salud_sistema')
    return data?.[0] ?? null
  },

  metricas: async () => {
    const { data } = await supabase
      .from('ventas')
      .select('creada_en, total')
      .order('creada_en', { ascending: false })
      .limit(1)
    return {
      ultima_venta_en: data?.[0]?.creada_en ?? null,
      ventas_hoy: /* suma del día */ 0,
    }
  },
})
```

Para el agente de impresión (Node) es idéntico, con `tipo: 'agente-impresion'`
e `intervaloSeg: 30`.

Y ya. El dispositivo se da de alta solo con el primer latido: no hay que
capturar nada en Control antes.

---

## Qué se manda

```jsonc
{
  "dispositivo": "caja-1",
  "tipo": "caja",
  "nombre": "Caja principal",
  "sucursal": "the-harbor",
  "version": "1.0.0",
  "version_nucleo": "1.0.0",     // solo si este dispositivo lo sabe
  "modulos": ["nucleo", "..."],  // solo el backend suele saberlo
  "intervalo_seg": 60,
  "salud":    { "pagos_pendientes": 0, "trabajos_impresion_fallidos": 0 },
  "metricas": { "ventas_hoy": 1840, "ultima_venta_en": "2026-08-27T21:35:00Z" }
}
```

El token va en la cabecera `x-token-latido`.

## Qué se recibe

```jsonc
{
  "ok": true,
  "cliente": "shakeaholic",
  "dispositivo": "caja-1",
  "deseado": {
    "canal": "estable",
    "nucleo": "1.0.0",
    "modulos": { "lealtad": { "version": "1.0.0", "ajustes": {} } }
  }
}
```

Ese `deseado` es el otro medio latido: por ahí la instalación se entera de que
Control le activó un módulo. Hoy solo se reporta; en la Fase 3 el cliente lo
aplica solo.

---

## Reglas que no se negocian

**Esto nunca puede tumbar el POS.** Un sistema de monitoreo que rompe lo que
vigila es peor que no tener monitoreo. Por eso `@eleevate/latido` no lanza
excepciones hacia afuera, no bloquea nada, y si Control está caído el POS ni
se entera.

**La salud se pide con límite de tiempo.** Si la base del cliente va lenta, el
latido sale igual sin ella. Un latido sin salud dice "estoy vivo"; ningún
latido dice "estoy muerto", y son cosas muy distintas.

**Los latidos van con jitter.** Sin eso, veinte pantallas que arrancan juntas
cuando vuelve la luz le pegan a Control en el mismo segundo, y seguirán
haciéndolo cada minuto para siempre.

**Con Control caído, el latido se espacia** hasta cinco minutos y se recupera
solo al primer éxito. No insistir cada minuto contra algo que no responde.

---

## Cuándo grita el tablero

Las cinco reglas que evalúa `fn_evaluar_alertas()` cada minuto:

| Regla | Color | Cuándo |
|---|---|---|
| `sin_latido` | roja | Un dispositivo lleva 3 intervalos sin latir, **con el local abierto** |
| `sin_ventas` | roja | Lleva 3 h abierto y no hay una sola venta del día |
| `salud_*` | según | Un contador de `senales_salud` pasó su umbral |
| `version_atrasada` | ámbar | Corre una versión distinta a la que Control declara para su canal |
| `deriva_modulos` | ámbar | Los módulos que corre no son los asignados: alguien parchó a mano |

`sin_ventas` es la más útil de todas. Un ping dice que la máquina está
prendida; esta dice que **no están cobrando**, que es el problema que de
verdad le cuesta dinero al cliente y por el que te llama enojado.

Todas se cierran solas cuando su causa desaparece. Eso no es un detalle: un
indicador que no puede volver a verde deja de leerse, y ya pasó una vez —
"comandas que fallaron: 21" contando historia de un mes irreimprimible
consiguió que nadie mirara ese número nunca más.

### Los contadores que sí importan

`fn_salud_sistema()` devuelve nueve contadores y **no todos son malos**:
`impresoras_conectadas: 2` es la mejor noticia del día. Alertar sobre todo lo
que sea mayor que cero sería exactamente el contador que miente.

La tabla `senales_salud` dice cuáles importan y desde qué umbral. Agregar una
señal nueva es un `INSERT`, no un despliegue.

### Los horarios

`clientes.horario` es lo que evita que el tablero pase la noche en rojo:

```json
{"lun":["11:00","21:00"], "dom":null}
```

`null` en un día es cerrado. Sin horario declarado se asume abierto siempre —
más ruido, pero nunca un silencio falso.

> Los horarios que trae la semilla para Shakeaholic y Lily son una suposición
> razonable, **no un dato**. Corrígelos antes de fiarte de las alertas.
