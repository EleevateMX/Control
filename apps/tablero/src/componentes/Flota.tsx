import type { FilaFlota } from '../supabase'
import { haceCuanto, leyenda, pesos } from '../util'

/**
 * La pantalla que se mira de reojo.
 *
 * Ordenada por urgencia, no alfabéticamente: lo que arde va arriba. Si un día
 * tienes cuarenta clientes, los tres que importan siguen estando en la
 * primera pantalla sin hacer scroll.
 */
export function Flota({
  filas,
  alAbrir,
}: {
  filas: FilaFlota[] | null
  alAbrir: (clave: string) => void
}) {
  if (!filas) return <div className="sutil">Cargando la flota…</div>

  if (filas.length === 0) {
    return (
      <div className="vacio">
        Todavía no hay clientes dados de alta. El primero se crea con{' '}
        <code className="mono">fn_alta_cliente()</code>.
      </div>
    )
  }

  const rojos = filas.filter((f) => f.semaforo === 'rojo').length
  const ambares = filas.filter((f) => f.semaforo === 'ambar').length
  const abiertos = filas.filter((f) => f.abierto && f.estado === 'activo').length
  const ventas = filas.reduce((s, f) => s + Number(f.ventas_hoy || 0), 0)

  return (
    <>
      <div className="resumen">
        <div className="dato">
          <b>{filas.length}</b>
          <small>clientes</small>
        </div>
        <div className="dato">
          <b>{abiertos}</b>
          <small>abiertos ahora</small>
        </div>
        <div className="dato" style={{ color: rojos ? 'var(--rojo)' : undefined }}>
          <b>{rojos}</b>
          <small>sin poder vender</small>
        </div>
        <div className="dato" style={{ color: ambares ? 'var(--ambar)' : undefined }}>
          <b>{ambares}</b>
          <small>con pendientes</small>
        </div>
        <div className="dato">
          <b>{pesos(ventas)}</b>
          <small>vendido hoy</small>
        </div>
      </div>

      <div className="rejilla">
        {filas.map((f) => (
          <button
            key={f.clave}
            className={`tarjeta ${f.semaforo}`}
            onClick={() => alAbrir(f.clave)}
          >
            <h2>
              <span className={`punto ${f.semaforo}`} />
              {f.nombre}
            </h2>
            <div className="sutil">
              {f.giro}
              {f.ciudad ? ` · ${f.ciudad}` : ''}
            </div>

            <div className="renglon">
              <span>{leyenda(f)}</span>
            </div>

            <div className="renglon">
              <span>
                Último latido <b>{haceCuanto(f.ultimo_latido)}</b>
              </span>
              <span>
                Hoy <b>{pesos(Number(f.ventas_hoy || 0))}</b>
              </span>
            </div>

            <div className="etiquetas">
              {f.rojas > 0 && <span className="etiqueta rojo">{f.rojas} rojas</span>}
              {f.ambares > 0 && <span className="etiqueta ambar">{f.ambares} ámbar</span>}
              {f.silenciadas > 0 && <span className="etiqueta">{f.silenciadas} silenciadas</span>}
              <span className="etiqueta">{f.modulos} módulos</span>
              {f.version && <span className="etiqueta">v{f.version}</span>}
              {f.canal === 'beta' && <span className="etiqueta ambar">beta</span>}
            </div>
          </button>
        ))}
      </div>
    </>
  )
}
