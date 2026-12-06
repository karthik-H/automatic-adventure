# automatic-adventure

A TypeScript e-commerce API with products, users and inventory. Customers buy products;
admins manage products and restock inventory.

**Stack:** Node 20+, TypeScript, Express 5, Zod, Prisma (SQLite), JWT, Vitest + Supertest.

## Getting started

```bash
npm install
cp .env.example .env        # then set JWT_SECRET and the admin credentials
npm run db:migrate          # creates prisma/dev.db and seeds the admin user
npm run dev                 # http://localhost:3000
```

| Script | What it does |
|---|---|
| `npm run dev` | Start with reload on change |
| `npm run build` / `npm start` | Compile to `dist/` and run it |
| `npm test` | Run the test suite (uses its own `prisma/test.db`) |
| `npm run typecheck` | Type-check without emitting |
| `npm run db:seed` | Create the admin from `ADMIN_EMAIL` / `ADMIN_PASSWORD` if missing |

## Roles

| Role | How you get it | Can |
|---|---|---|
| `CUSTOMER` | `POST /auth/register` (public sign-up always makes customers) | Browse products, buy, see own purchases |
| `ADMIN` | The seed script | Create, edit and delete products, restock, see all purchases. Admins cannot buy. |

## API

Send `Authorization: Bearer <token>` on everything except `/health` and `/auth/*`.

| Method & path | Who | Body | Result |
|---|---|---|---|
| `GET /health` | public | | `{ "status": "ok" }` |
| `POST /auth/register` | public | `{ name, email, password }` (password ≥ 8 chars) | `201 { token, user }` |
| `POST /auth/login` | public | `{ email, password }` | `{ token, user }` |
| `GET /products` | signed in | | Products with `quantityAvailable` |
| `GET /products/:id` | signed in | | One product |
| `POST /products` | admin | `{ name, description }` | `201`, stock starts at 0 |
| `PATCH /products/:id` | admin | `{ name?, description? }` | Updated product |
| `DELETE /products/:id` | admin | | `204`; `409 PRODUCT_HAS_PURCHASES` if it was ever bought |
| `POST /products/:id/restock` | admin | `{ quantity }` | Product with new stock |
| `POST /purchases` | customer | `{ productId, quantity }` | `201` purchase; `409 INSUFFICIENT_STOCK` if not enough |
| `GET /purchases` | signed in | | Customers: their own. Admins: all. |

Quantities are positive whole numbers. Errors always look like
`{ "error": { "code": "...", "message": "..." } }` with status 400 (invalid input),
401 (no or bad token), 403 (wrong role), 404, or 409.

## How stock stays correct

A purchase takes stock in one conditional update (`quantityAvailable >= n`) inside the same
transaction that records the purchase, so the last unit can't be sold twice. The test suite
fires 25 simultaneous purchases at 5 units and checks that exactly 5 succeed.

With SQLite the app uses a single database connection so concurrent purchases queue instead
of timing out on SQLite's write lock (`src/db.ts`). Point `DATABASE_URL` at Postgres
(and change the `provider` in `prisma/schema.prisma`) to scale beyond that.
