// @eleevate/latido — el pedacito que se le pega a cada POS
//
// Corre en el navegador (kiosko, caja, pantallas) y en Node (el agente de
// impresión). Sin dependencias: solo `fetch` y `setTimeout`.
//
// La regla que manda sobre todas las demás:
//
//   Esto NUNCA puede tumbar el POS.
//
// Un sistema de monitoreo que rompe lo que vigila es peor que no tener
// monitoreo. Por eso aquí nada lanza excepciones hacia afuera, nada bloquea,
// y si Control está caído el POS ni se entera: sigue vendiendo y los latidos
// se pierden, que es exactamente lo que debe pasar.

/** Lo que el latido reporta. Todo opcional salvo quién es. */
export interface OpcionesLatido {
  /** URL de la edge function. Ej: https://xxx.supabase.co/functions/v1/latido */
  url: string
  /** El `token_latido` del cliente. Va en el .env, no en el código. */
  token: string

  /** Clave estable de este dispositivo. Debe sobrevivir a un reinicio. */
  dispositivo: string
  tipo:
    | 'caja' | 'kiosko' | 'cocina' | 'pantalla'
    | 'agente-impresion' | 'admin' | 'backend' | 'otro'
  nombre?: string
  /** Clave de la sucursal. Se da de alta sola la primera vez. */
  sucursal?: string

  /** Versión de esta app. Lo normal es inyectarla en el build. */
  version?: string
  /** Versión del núcleo que corre la base, si este dispositivo la conoce. */
  versionNucleo?: string
  /** Módulos que este dispositivo ve activos. Solo el backend suele saberlo. */
  modulos?: string[]

  /** Cada cuánto latir. Por debajo de 15 s Control lo recorta. */
  intervaloSeg?: number

  /**
   * Salud del sistema. Lo normal es devolver `fn_salud_sistema()` tal cual.
   * Si tarda o truena, se manda null y el latido igual sale: saber que el
   * dispositivo está vivo importa más que saber su salud.
   */
  salud?: () => Promise<Record<string, unknown> | null>

  /** Métricas. Las que Control usa hoy: `ventas_hoy` y `ultima_venta_en`. */
  metricas?: () => Promise<Record<string, unknown> | null>

  /**
   * Se llama con el estado deseado que Control devuelve en cada latido:
   * qué núcleo y qué módulos le tocan a este cliente. Aquí es donde una
   * instalación se entera de que le activaron algo.
   */
  alRecibirDeseado?: (deseado: EstadoDeseado) => void

  /** Para depurar. Por defecto no imprime nada: la consola del POS no es tuya. */
  registrar?: (nivel: 'info' | 'error', mensaje: string, extra?: unknown) => void
}

export interface EstadoDeseado {
  canal: 'estable' | 'beta'
  nucleo: string | null
  modulos: Record<string, { version: string; ajustes: Record<string, unknown> }>
}

export interface Latido {
  /** Manda uno ahora mismo, sin esperar al siguiente turno. */
  ahora: () => Promise<void>
  /** Apaga el latido. Para el `beforeunload` o el cierre del agente. */
  detener: () => void
}

const TIEMPO_LIMITE_MS = 8000
const ESPERA_MAX_MS = 5 * 60 * 1000

/**
 * Reparte los latidos en el tiempo. Sin esto, veinte pantallas que arrancan
 * juntas cuando vuelve la luz le pegan a Control en el mismo segundo, y
 * seguirán haciéndolo cada minuto para siempre.
 */
function conJitter(ms: number): number {
  return Math.round(ms * (0.85 + Math.random() * 0.3))
}

async function conLimite<T>(promesa: Promise<T>, ms: number): Promise<T | null> {
  let temporizador: ReturnType<typeof setTimeout> | undefined
  try {
    return await Promise.race([
      promesa,
      new Promise<null>((resolver) => {
        temporizador = setTimeout(() => resolver(null), ms)
      }),
    ])
  } catch {
    return null
  } finally {
    if (temporizador) clearTimeout(temporizador)
  }
}

export function iniciarLatido(op: OpcionesLatido): Latido {
  const intervaloMs = Math.max(15, op.intervaloSeg ?? 60) * 1000
  const registrar = op.registrar ?? (() => {})

  let vivo = true
  let turno: ReturnType<typeof setTimeout> | undefined
  let fallosSeguidos = 0

  async function armarCuerpo() {
    // La salud y las métricas se piden con límite de tiempo: si la base del
    // cliente está lenta, el latido sale igual sin ellas. Un latido sin salud
    // dice "estoy vivo"; ningún latido dice "estoy muerto", y son cosas muy
    // distintas.
    const [salud, metricas] = await Promise.all([
      op.salud ? conLimite(op.salud().catch(() => null), 3000) : Promise.resolve(null),
      op.metricas ? conLimite(op.metricas().catch(() => null), 3000) : Promise.resolve(null),
    ])

    return {
      dispositivo: op.dispositivo,
      tipo: op.tipo,
      nombre: op.nombre,
      sucursal: op.sucursal,
      version: op.version,
      version_nucleo: op.versionNucleo,
      modulos: op.modulos ?? [],
      intervalo_seg: Math.round(intervaloMs / 1000),
      salud,
      metricas,
    }
  }

  async function latir(): Promise<void> {
    if (!vivo) return
    try {
      const respuesta = await conLimite(
        fetch(op.url, {
          method: 'POST',
          headers: {
            'content-type': 'application/json',
            'x-token-latido': op.token,
          },
          body: JSON.stringify(await armarCuerpo()),
        }),
        TIEMPO_LIMITE_MS,
      )

      if (!respuesta || !respuesta.ok) {
        fallosSeguidos++
        registrar('error', `latido rechazado (${respuesta?.status ?? 'sin respuesta'})`)
        return
      }

      fallosSeguidos = 0
      const datos = await respuesta.json().catch(() => null)
      if (datos?.deseado && op.alRecibirDeseado) {
        try {
          op.alRecibirDeseado(datos.deseado as EstadoDeseado)
        } catch (e) {
          // Que el POS se equivoque leyendo el estado deseado no puede
          // apagar el latido.
          registrar('error', 'alRecibirDeseado lanzó', e)
        }
      }
    } catch (e) {
      fallosSeguidos++
      registrar('error', 'latido falló', e)
    }
  }

  function programar() {
    if (!vivo) return
    // Con Control caído no tiene sentido insistir cada minuto: se va
    // espaciando hasta cinco minutos y se recupera solo al primer éxito.
    const espera = Math.min(intervaloMs * Math.max(1, fallosSeguidos), ESPERA_MAX_MS)
    turno = setTimeout(async () => {
      await latir()
      programar()
    }, conJitter(espera))
  }

  // El primer latido no es inmediato: si el kiosko arranca junto con toda la
  // tienda, unos segundos de arranque evitan competir con lo que sí importa.
  turno = setTimeout(async () => {
    await latir()
    programar()
  }, conJitter(5000))

  return {
    ahora: latir,
    detener() {
      vivo = false
      if (turno) clearTimeout(turno)
    },
  }
}
