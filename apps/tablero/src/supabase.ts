import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const llave = import.meta.env.VITE_SUPABASE_ANON_KEY

if (!url || !llave) {
  // Falla ruidosamente y temprano. Un tablero que arranca sin configuración y
  // muestra cero clientes se lee como "todo apagado", que es la mentira más
  // cara que puede decir esta pantalla.
  throw new Error(
    'Faltan VITE_SUPABASE_URL o VITE_SUPABASE_ANON_KEY. Copia .env.example a .env.',
  )
}

export const sb = createClient(url, llave)

/** Tipos de lo que devuelven las funciones de la base. */

export interface FilaFlota {
  clave: string
  nombre: string
  giro: string
  ciudad: string | null
  estado: string
  canal: string
  abierto: boolean
  proyecto_ref: string | null
  dispositivos: number
  dispositivos_vivos: number
  ultimo_latido: string | null
  ultima_venta: string | null
  ventas_hoy: number
  version: string | null
  rojas: number
  ambares: number
  silenciadas: number
  modulos: number
  semaforo: 'verde' | 'ambar' | 'rojo' | 'gris'
}

export interface Dispositivo {
  id: string
  clave: string
  tipo: string
  nombre: string | null
  sucursal: string | null
  vivo: boolean
  visto_en: string | null
  version_app: string | null
  salud: Record<string, number> | null
  metricas: Record<string, unknown> | null
}

export interface Alerta {
  id: number
  regla: string
  severidad: 'roja' | 'ambar'
  titulo: string
  detalle: Record<string, unknown> | null
  abierta_en: string
  dispositivo: string | null
}

export interface Modulo {
  id: string
  nombre: string
  descripcion: string
  categoria: string
  obligatorio: boolean
  requiere: string[]
  estado: string
  precio_mensual: number | null
  activo: boolean
  version: string
}

export interface Ficha {
  cliente: {
    clave: string
    nombre: string
    giro: string
    ciudad: string | null
    estado: string
    canal: string
    proyecto_ref: string | null
    repositorio: string | null
    dominio: string | null
    zona_horaria: string
  }
  giro: { clave: string; nombre: string; descripcion: string | null }
  abierto: boolean
  deseado: { canal: string; nucleo: string | null; modulos: Record<string, unknown> }
  dispositivos: Dispositivo[]
  alertas: Alerta[]
  modulos: Modulo[]
}
