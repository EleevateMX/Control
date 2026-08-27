/** Formateo. Nada de librerías de fechas para cuatro funciones. */

export function haceCuanto(iso: string | null): string {
  if (!iso) return 'nunca'
  const seg = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 1000))
  if (seg < 45) return 'hace un momento'
  const min = Math.round(seg / 60)
  if (min < 60) return `hace ${min} min`
  const hrs = Math.round(min / 60)
  if (hrs < 24) return `hace ${hrs} h`
  const dias = Math.round(hrs / 24)
  return `hace ${dias} d`
}

export function hora(iso: string | null): string {
  if (!iso) return '—'
  return new Date(iso).toLocaleString('es-MX', {
    day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit',
  })
}

export function pesos(n: number): string {
  return n.toLocaleString('es-MX', { style: 'currency', currency: 'MXN', maximumFractionDigits: 0 })
}

/**
 * El texto que acompaña al semáforo. Se escribe una vez aquí porque es lo
 * único que se lee de verdad: el color dice que pasa algo, la frase dice qué.
 */
export function leyenda(f: {
  semaforo: string
  estado: string
  abierto: boolean
  rojas: number
  ambares: number
  dispositivos_vivos: number
  dispositivos: number
}): string {
  if (f.estado === 'implementacion') return 'En implementación'
  if (f.estado === 'pausado') return 'Pausado'
  if (f.estado === 'prospecto') return 'Prospecto'
  if (!f.abierto) return 'Cerrado ahora'
  if (f.rojas > 0) return `${f.rojas} ${f.rojas === 1 ? 'problema' : 'problemas'} que impiden vender`
  if (f.ambares > 0) return `${f.ambares} ${f.ambares === 1 ? 'pendiente' : 'pendientes'}`
  return `Vendiendo · ${f.dispositivos_vivos} de ${f.dispositivos} en línea`
}
