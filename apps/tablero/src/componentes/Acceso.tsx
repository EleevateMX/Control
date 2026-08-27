import { useState } from 'react'
import { sb } from '../supabase'

/**
 * Magic link y nada más.
 *
 * Sin contraseñas que rotar ni compartir entre quienes den soporte. Y entrar
 * no da acceso: la sesión solo abre la puerta, ver algo exige estar en el
 * padrón de operadores, que se llena por invitación.
 */
export function Acceso() {
  const [correo, setCorreo] = useState('')
  const [estado, setEstado] = useState<'listo' | 'enviando' | 'enviado'>('listo')
  const [fallo, setFallo] = useState<string | null>(null)

  async function enviar(e: React.FormEvent) {
    e.preventDefault()
    setEstado('enviando')
    setFallo(null)

    const { error } = await sb.auth.signInWithOtp({
      email: correo.trim().toLowerCase(),
      options: { emailRedirectTo: window.location.origin },
    })

    if (error) {
      setFallo(error.message)
      setEstado('listo')
      return
    }
    setEstado('enviado')
  }

  return (
    <div className="acceso">
      <h1>Control</h1>
      <p>El tablero de los sistemas POS de Eleevate.</p>

      {estado === 'enviado' ? (
        <div className="aviso bueno" style={{ marginTop: 24 }}>
          Te mandamos un enlace a <strong>{correo}</strong>. Ábrelo en este mismo
          dispositivo.
        </div>
      ) : (
        <form onSubmit={enviar}>
          <input
            type="email"
            required
            autoComplete="email"
            placeholder="tu@correo.com"
            value={correo}
            onChange={(e) => setCorreo(e.target.value)}
          />
          <button className="principal" type="submit" disabled={estado === 'enviando'}>
            {estado === 'enviando' ? 'Mandando…' : 'Mandarme el enlace'}
          </button>
          {fallo && <div className="aviso malo">{fallo}</div>}
        </form>
      )}
    </div>
  )
}
