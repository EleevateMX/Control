# Control · Eleevate

El plano de control de los sistemas POS que Eleevate vende. No guarda las
ventas de nadie: guarda **quién tiene qué, en qué versión, y si está vivo**.

```
┌──────────────┐   latido cada 60 s   ┌────────────────────┐
│  Shakeaholic │ ───────────────────▶ │                    │
│  (su propio  │ ◀─────────────────── │   Eleevate Control │
│   Supabase)  │    estado deseado    │                    │
└──────────────┘                      │  · quién tiene qué │
┌──────────────┐                      │  · qué está roto   │
│ Hojaldras    │ ───────────────────▶ │  · qué versión     │
│ Lily         │ ◀─────────────────── │                    │
└──────────────┘                      └─────────┬──────────┘
                                                │
                                        apps/tablero
```

## Qué hay aquí

| Carpeta | Qué es |
|---|---|
| `supabase/migrations` | El esquema de Control |
| `supabase/functions/latido` | Recibe los latidos de toda la flota |
| `packages/latido-cliente` | `@eleevate/latido` — el pedacito que se le pega a cada POS |
| `apps/tablero` | El tablero (React + Vite) |
| `docs/` | Por qué está armado así, y cómo enganchar un cliente |

## Arrancar

```bash
pnpm install
cp .env.example apps/tablero/.env    # y pon la anon key
pnpm dev                             # http://localhost:5180
```

La llave publicable sale de **Supabase → Project Settings → API**. Es pública
por diseño: viaja en el bundle del navegador de todas formas. Lo que da acceso
no es la llave, es estar en la tabla `operadores` — y ahí solo se llega por
invitación.

El `service_role` **nunca** va en este repo.

## Entrar

Magic link. Escribes tu correo, te llega un enlace.

Autenticarse no es tener acceso: hace falta una fila en `operadores`, que un
trigger crea solo si tu correo estaba en `invitaciones`. Para invitar a
alguien más:

```sql
insert into public.invitaciones (correo, nombre, rol)
values ('quien@eleevate.mx', 'Su Nombre', 'operador');
```

## Aplicar el esquema

```bash
supabase link --project-ref bqkykkizajsnbiaptfae
supabase db push
supabase functions deploy latido --no-verify-jwt
```

`--no-verify-jwt` es a propósito: los POS de los clientes no tienen sesión de
Supabase en Control. Se autentican con su `token_latido`, que la función
valida por dentro.

## Enganchar un cliente

Ver [`docs/latido.md`](docs/latido.md). Son quince minutos y no hay que tocar
su base de datos.

## Cómo va

- [x] **Fase 0** — Registro, latido, alertas y tablero. Es lo que hay aquí.
- [ ] **Fase 1** — Partir las ~140 migraciones de Shakeaholic en núcleo y
      módulos de verdad. El trabajo pesado; se hace una sola vez.
- [ ] **Fase 2** — El provisionador: crear el proyecto, correr el núcleo,
      sembrar el giro. Un cliente nuevo pasa de ser un proyecto a ser un alta.
- [ ] **Fase 3** — Reconciliación: que cada instalación aplique sola el estado
      deseado, con canales `estable` / `beta`.
- [ ] **Fase 4** — Portal del cliente y cobro por módulo.

## Para entender las decisiones

[`docs/arquitectura.md`](docs/arquitectura.md) — por qué un proyecto por
cliente, por qué push y no pull, por qué el estado deseado no es un comando, y
las trampas de Postgres que ya cobraron su cuota.
