import { useState } from 'react'
import { sb, type Ficha, type Modulo } from '../supabase'
import { haceCuanto, hora } from '../util'

/**
 * La ficha de un cliente: qué está roto, qué corre, y qué módulos tiene.
 *
 * El interruptor de módulos es el "Creador" en su forma más chica. No aplica
 * migraciones: escribe la intención. La instalación la recoge en su siguiente
 * latido y reporta si pudo. Por eso el interruptor se pone en su sitio al
 * instante pero la etiqueta dice "pendiente" hasta que el cliente confirma
 * que ya lo tiene.
 */
export function FichaCliente({
  ficha,
  alVolver,
  alCambiar,
}: {
  ficha: Ficha
  alVolver: () => void
  alCambiar: () => void
}) {
  const [moviendo, setMoviendo] = useState<string | null>(null)
  const [fallo, setFallo] = useState<string | null>(null)

  const c = ficha.cliente

  async function mover(m: Modulo) {
    setMoviendo(m.id)
    setFallo(null)
    const { error } = await sb.rpc('fn_activar_modulo', {
      p_cliente: c.clave,
      p_modulo: m.id,
      p_activo: !m.activo,
    })
    setMoviendo(null)
    if (error) {
      // La base rechaza dependencias faltantes y apagar el núcleo. El mensaje
      // que manda ya está escrito para leerse, así que se muestra tal cual.
      setFallo(error.message)
      return
    }
    alCambiar()
  }

  const porCategoria = ficha.modulos.reduce<Record<string, Modulo[]>>((acc, m) => {
    ;(acc[m.categoria] ??= []).push(m)
    return acc
  }, {})

  return (
    <>
      <button className="volver" onClick={alVolver}>
        ← Todos los clientes
      </button>

      <header className="cabecera">
        <div>
          <h1 className="marca">{c.nombre}</h1>
          <div className="sutil">
            {ficha.giro.nombre}
            {c.ciudad ? ` · ${c.ciudad}` : ''} · {c.estado} · canal {c.canal}
            {ficha.abierto ? ' · abierto ahora' : ' · cerrado ahora'}
          </div>
        </div>
        <div className="sutil">
          {c.proyecto_ref && (
            <a
              href={`https://supabase.com/dashboard/project/${c.proyecto_ref}`}
              target="_blank"
              rel="noreferrer"
            >
              Su Supabase ↗
            </a>
          )}
          {c.repositorio && (
            <>
              {' · '}
              <a href={`https://github.com/${c.repositorio}`} target="_blank" rel="noreferrer">
                Su repo ↗
              </a>
            </>
          )}
        </div>
      </header>

      {fallo && <div className="aviso malo">{fallo}</div>}

      <section className="seccion">
        <h3>Qué está pasando</h3>
        {ficha.alertas.length === 0 ? (
          <div className="vacio">Nada abierto. Todo lo que se detectó, se arregló.</div>
        ) : (
          <div className="lista">
            {ficha.alertas.map((a) => (
              <div className="fila" key={a.id}>
                <span className={`punto ${a.severidad === 'roja' ? 'rojo' : 'ambar'}`} />
                <div className="crece">
                  <div className="nombre">{a.titulo}</div>
                  <div className="abajo">
                    {a.dispositivo ? `${a.dispositivo} · ` : ''}
                    desde {haceCuanto(a.abierta_en)}
                    {a.detalle?.ayuda ? ` — ${String(a.detalle.ayuda)}` : ''}
                  </div>
                </div>
              </div>
            ))}
          </div>
        )}
      </section>

      <section className="seccion">
        <h3>Dispositivos</h3>
        {ficha.dispositivos.length === 0 ? (
          <div className="vacio">
            Ninguno ha latido todavía. Falta ponerle <code className="mono">@eleevate/latido</code>{' '}
            a sus apps.
          </div>
        ) : (
          <div className="lista">
            {ficha.dispositivos.map((d) => (
              <div className="fila" key={d.id}>
                <span className={`punto ${d.vivo ? 'verde' : 'rojo'}`} />
                <div className="crece">
                  <div className="nombre">{d.nombre || d.clave}</div>
                  <div className="abajo">
                    {d.tipo}
                    {d.sucursal ? ` · ${d.sucursal}` : ''} · {haceCuanto(d.visto_en)}
                    {d.version_app ? ` · v${d.version_app}` : ''}
                  </div>
                </div>
                <div className="sutil mono">{hora(d.visto_en)}</div>
              </div>
            ))}
          </div>
        )}
      </section>

      <section className="seccion">
        <h3>Módulos</h3>
        <p className="sutil" style={{ marginTop: -4, marginBottom: 12 }}>
          Prender uno escribe la intención; la instalación la aplica en su siguiente
          latido. El núcleo no se apaga, y nada se prende sin lo que necesita.
        </p>
        {Object.entries(porCategoria).map(([categoria, modulos]) => (
          <div key={categoria} style={{ marginBottom: 18 }}>
            <div className="sutil" style={{ marginBottom: 6, textTransform: 'capitalize' }}>
              {categoria}
            </div>
            <div className="lista">
              {modulos.map((m) => (
                <div className="fila" key={m.id}>
                  <div className="crece">
                    <div className="nombre">
                      {m.nombre}
                      {m.estado === 'beta' && <span className="etiqueta ambar" style={{ marginLeft: 8 }}>beta</span>}
                    </div>
                    <div className="abajo">{m.descripcion}</div>
                    {m.requiere.length > 0 && (
                      <div className="abajo mono">necesita: {m.requiere.join(', ')}</div>
                    )}
                  </div>
                  <button
                    className="interruptor"
                    role="switch"
                    aria-checked={m.activo}
                    aria-label={`${m.activo ? 'Apagar' : 'Prender'} ${m.nombre}`}
                    disabled={m.obligatorio || moviendo === m.id}
                    onClick={() => void mover(m)}
                  />
                </div>
              ))}
            </div>
          </div>
        ))}
      </section>
    </>
  )
}
