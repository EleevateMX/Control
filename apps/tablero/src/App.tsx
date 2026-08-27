// Tablero de Control — Eleevate
//
// Dos pantallas y ya: la flota (todos los clientes de un vistazo) y la ficha
// de uno (sus dispositivos, sus alertas, sus módulos).
//
// Lo que NO hace, a propósito: gráficas de latidos históricos. Se miran una
// vez, se ven bonitas, y no cambian ninguna decisión. Lo que cambia
// decisiones es "qué está roto ahora mismo y en qué local".

import { useCallback, useEffect, useState } from 'react'
import type { Session } from '@supabase/supabase-js'
import { sb, type FilaFlota, type Ficha } from './supabase'
import { Acceso } from './componentes/Acceso'
import { Flota } from './componentes/Flota'
import { FichaCliente } from './componentes/FichaCliente'

/** Cada cuánto se refresca la flota. El cron evalúa alertas cada minuto. */
const REFRESCO_MS = 30_000

export function App() {
  const [sesion, setSesion] = useState<Session | null>(null)
  const [cargandoSesion, setCargandoSesion] = useState(true)
  const [esOperador, setEsOperador] = useState<boolean | null>(null)

  const [flota, setFlota] = useState<FilaFlota[] | null>(null)
  const [seleccion, setSeleccion] = useState<string | null>(null)
  const [ficha, setFicha] = useState<Ficha | null>(null)
  const [fallo, setFallo] = useState<string | null>(null)

  useEffect(() => {
    sb.auth.getSession().then(({ data }) => {
      setSesion(data.session)
      setCargandoSesion(false)
    })
    const { data: sub } = sb.auth.onAuthStateChange((_e, s) => setSesion(s))
    return () => sub.subscription.unsubscribe()
  }, [])

  const cargarFlota = useCallback(async () => {
    const { data, error } = await sb.rpc('fn_flota')
    if (error) {
      // 42501 es la negativa de la propia función: autenticado, pero sin fila
      // en `operadores`. No es un fallo, es la respuesta correcta.
      if (error.code === '42501') {
        setEsOperador(false)
        return
      }
      setFallo(error.message)
      return
    }
    setEsOperador(true)
    setFallo(null)
    setFlota((data ?? []) as FilaFlota[])
  }, [])

  useEffect(() => {
    if (!sesion) return
    void cargarFlota()
    const t = setInterval(() => void cargarFlota(), REFRESCO_MS)
    return () => clearInterval(t)
  }, [sesion, cargarFlota])

  const cargarFicha = useCallback(async (clave: string) => {
    const { data, error } = await sb.rpc('fn_cliente', { p_clave: clave })
    if (error) { setFallo(error.message); return }
    setFicha(data as Ficha)
  }, [])

  useEffect(() => {
    if (!seleccion) { setFicha(null); return }
    void cargarFicha(seleccion)
    const t = setInterval(() => void cargarFicha(seleccion), REFRESCO_MS)
    return () => clearInterval(t)
  }, [seleccion, cargarFicha])

  if (cargandoSesion) return <div className="envoltura sutil">Abriendo…</div>

  if (!sesion) return <Acceso />

  if (esOperador === false) {
    return (
      <div className="acceso">
        <h1>Sin acceso</h1>
        <p>
          Tu cuenta entró, pero <strong>{sesion.user.email}</strong> no está en el
          padrón de operadores de Eleevate. Alguien con permiso de dueño tiene
          que invitarte antes.
        </p>
        <p style={{ marginTop: 20 }}>
          <button className="volver" onClick={() => void sb.auth.signOut()}>
            Salir
          </button>
        </p>
      </div>
    )
  }

  return (
    <div className="envoltura">
      <header className="cabecera">
        <h1 className="marca">
          Control <span>· Eleevate</span>
        </h1>
        <div className="sutil">
          {sesion.user.email}{' '}
          <button className="volver" style={{ padding: 0 }} onClick={() => void sb.auth.signOut()}>
            · salir
          </button>
        </div>
      </header>

      {fallo && <div className="aviso malo">{fallo}</div>}

      {seleccion && ficha ? (
        <FichaCliente
          ficha={ficha}
          alVolver={() => setSeleccion(null)}
          alCambiar={() => { void cargarFicha(seleccion); void cargarFlota() }}
        />
      ) : (
        <Flota filas={flota} alAbrir={setSeleccion} />
      )}
    </div>
  )
}
