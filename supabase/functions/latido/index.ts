// Edge Function: latido
//
// La puerta de entrada de toda la flota. Cada caja, kiosko, pantalla y agente
// de impresión de cada cliente le pega aquí cada minuto.
//
// Por qué push y no pull: si Control anduviera consultando la base de cada
// cliente, tendría que guardar el service_role de todos —cuarenta llaves
// maestras en un solo lugar es exactamente el sitio donde no las quieres— y
// aun así no alcanzaría a la PC del local, que vive detrás del NAT de un
// módem doméstico. Latiendo hacia afuera, Control no necesita alcanzar a
// nadie y no guarda ninguna llave de nadie.
//
// El único secreto que viaja es `token_latido`, que es de escritura y no lee
// nada: sirve para POST /latido y para nada más. Si se filtra, lo peor que
// alguien puede hacer es mentirle al tablero, y se rota con
// fn_rotar_token_latido() sin tocar la base del cliente.
//
// La respuesta trae el estado deseado (qué núcleo y qué módulos le tocan a
// este cliente), así que el latido es también el canal por el que la
// instalación se entera de lo que Control quiere de ella. Una sola llamada.
import { createClient } from 'jsr:@supabase/supabase-js@2'
import { corsHeaders } from '../_shared/cors.ts'

const TIPOS = new Set([
  'caja', 'kiosko', 'cocina', 'pantalla', 'agente-impresion', 'admin', 'backend', 'otro',
])

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const CLAVE = /^[a-z0-9][a-z0-9._-]{1,63}$/i

function responder(cuerpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(cuerpo), {
    status,
    headers: { ...corsHeaders, 'content-type': 'application/json' },
  })
}

function error(codigo: string, mensaje: string, status: number): Response {
  return responder({ ok: false, error: { codigo, mensaje } }, status)
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (req.method !== 'POST') return error('method_not_allowed', 'Solo POST.', 405)

  const url = Deno.env.get('SUPABASE_URL')
  const servicio = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!url || !servicio) {
    return error('not_configured', 'Falta configuración del servidor.', 500)
  }

  let cuerpo: Record<string, unknown>
  try {
    cuerpo = await req.json()
  } catch {
    return error('bad_request', 'JSON inválido.', 400)
  }

  // El token puede venir en la cabecera (lo normal) o en el cuerpo (para
  // probar con curl sin pelearse con las comillas).
  const token = String(
    req.headers.get('x-token-latido') ?? cuerpo.token ?? '',
  ).trim()
  if (!UUID.test(token)) {
    return error('bad_request', 'Falta el token de latido o no es un UUID.', 400)
  }

  const clave = String(cuerpo.dispositivo ?? '').trim()
  if (!CLAVE.test(clave)) {
    return error('bad_request', 'La clave del dispositivo es obligatoria (letras, números, . _ -).', 400)
  }

  const tipo = String(cuerpo.tipo ?? 'otro').trim()
  if (!TIPOS.has(tipo)) {
    return error('bad_request', `Tipo desconocido: ${tipo}.`, 400)
  }

  // Los módulos llegan como lista de ids. Se limpian aquí y no en la base
  // para que un latido malformado no ensucie la tabla.
  const modulos = Array.isArray(cuerpo.modulos)
    ? cuerpo.modulos.map((m) => String(m).trim()).filter((m) => /^[a-z][a-z0-9-]{2,31}$/.test(m))
    : []

  const intervalo = Number(cuerpo.intervalo_seg ?? 60)

  const sb = createClient(url, servicio, { auth: { persistSession: false } })

  const { data, error: fallo } = await sb.rpc('fn_registrar_latido', {
    p_token: token,
    p_clave: clave,
    p_tipo: tipo,
    p_nombre: cuerpo.nombre ? String(cuerpo.nombre) : null,
    p_sucursal: cuerpo.sucursal ? String(cuerpo.sucursal) : null,
    p_version_app: cuerpo.version ? String(cuerpo.version) : null,
    p_version_nucleo: cuerpo.version_nucleo ? String(cuerpo.version_nucleo) : null,
    p_modulos: modulos,
    p_salud: cuerpo.salud ?? null,
    p_metricas: cuerpo.metricas ?? null,
    p_intervalo: Number.isFinite(intervalo) ? Math.min(3600, Math.max(15, Math.round(intervalo))) : 60,
  })

  if (fallo) {
    // 28000 es el código con el que la función rechaza un token desconocido o
    // un cliente dado de baja. Se responde 401 sin decir cuál de los dos fue:
    // distinguirlos le diría a quien prueba tokens que uno existió.
    if (fallo.code === '28000') {
      return error('unauthorized', 'Token no válido.', 401)
    }
    console.error('latido rechazado', { clave, tipo, code: fallo.code, message: fallo.message })
    return error('server_error', 'No se pudo registrar el latido.', 500)
  }

  return responder(data)
})
