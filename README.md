# Techies — E-Commerce Mobile Backend

The backend for an Android shopping app: eight Spring Boot services reached through a
single gateway, covering accounts, catalogue, stock, cart, checkout, loyalty points and an AI product assistant. The
interesting part is checkout, a distributed transaction that undoes itself when a step fails.

Built for a university group project. I wrote the backend in this repository.

Java 21 · Spring Boot 3.5 · Spring Cloud 2025.0 · PostgreSQL 16 · Docker Compose.

There is no admin site by design, so catalog, category and stock data are seeded by migration.

## Architecture

```mermaid
%% name: architecture
flowchart TB
    mobile["Android app<br/><i>Java</i>"]
    gw["<b>api-gateway</b> :8080<br/><i>the only published port</i><br/>routes · validates the JWT once · injects X-User-Id"]

    subgraph internal["Internal services — reachable only on the compose network"]
        direction LR
        identity["<b>identity-service</b> :8081<br/>accounts · JWT issuer<br/>addresses"]
        catalog["<b>catalog-service</b> :8082<br/>categories · products<br/>search"]
        inventory["<b>inventory-service</b> :8083<br/>stock truth<br/>deduct / restore"]
        order["<b>order-service</b> :8084<br/>cart · orders<br/><b>CHECKOUT SAGA</b>"]
        ai["<b>ai-service</b> :8085<br/>product assistant<br/>Gemini + tool calling"]
        loyalty["<b>loyalty-service</b> :8086<br/>points · tiers<br/>gifts · vouchers"]
    end

    subgraph pg["PostgreSQL 16 — one container, one private schema per service"]
        direction LR
        sid[("identity")]
        scat[("catalog")]
        sinv[("inventory")]
        sord[("orders")]
        sloy[("loyalty")]
    end

    eureka["<b>discovery-server</b> :8761<br/>Eureka registry"]

    mobile ==> gw
    gw --> identity
    gw --> catalog
    gw --> inventory
    gw --> order
    gw --> ai
    gw --> loyalty

    order -. "address snapshot" .-> identity
    order -. "price snapshot" .-> catalog
    order -. "deduct / restore" .-> inventory
    order -. "voucher hold / release" .-> loyalty
    ai -. "product + search" .-> catalog

    identity --- sid
    catalog --- scat
    inventory --- sinv
    order --- sord
    loyalty --- sloy

    internal -. "all services register · gateway resolves" .-> eureka

    %% Stroke-only styling so it stays legible in both light and dark GitHub themes.
    classDef saga stroke:#c2410c,stroke-width:3px
    classDef edge stroke:#1d4ed8,stroke-width:2px
    class order saga
    class ai svc
    class gw edge

    %% The checkout saga's service-to-service calls. These indices count EVERY edge above,
    %% in source order, so inserting an edge earlier silently recolours the wrong ones —
    %% re-count after any change to the arrows above.
    linkStyle 7,8,9,10 stroke:#c2410c,stroke-width:2px
```

> A PNG of this diagram for slides or a written report is at
> [`docs/images/architecture.png`](docs/images/architecture.png). The markdown above is the source
> of truth, so export the PNG again after editing it.

**Black arrows** are client traffic routed by the gateway. **Orange dotted arrows** are the
service-to-service calls that make up the checkout saga — the part of this project that is
actually hard. Plain lines to the cylinders are each service's own database schema.

Three things the diagram is meant to show:

1. **One way in.** Of the services, only `api-gateway` publishes a port. The rest are reachable
   solely on the compose network, which is what makes the `X-User-Id` header it injects safe
   for the other services to trust.
2. **Checkout depends on four services; none of them depend on `order`.** The dependency arrows
   point one way, so there are no cycles. (`order` also asks `ai` to write review summaries, but
   checkout never waits on it.)
3. **No shared database.** One Postgres container, but each service owns a private schema and
   never reads another's. Cross-service data is fetched over HTTP, not by joining tables.

## The problem this project actually solves

Two hard problems, both concentrated in checkout. Everything else is deliberately thin CRUD.

**1. A distributed transaction with compensation.** Checkout spans four services. Stock is
deducted before payment is settled, so when payment fails that deduction must be undone:

```
1. load cart            (local)
2. snapshot address     (identity)
3. snapshot prices      (catalog)
4. create order PENDING (local, after spending a loyalty voucher if one was submitted)
5. deduct stock         (inventory)  ──fail──► FAILED(OUT_OF_STOCK), voucher returned
6. settle payment       (mock)       ──fail──► COMPENSATE: restore stock, return voucher
                                                FAILED(PAYMENT_FAILED), items back in the cart
7. order CONFIRMED
```

Cash on delivery runs straight through. Any other method stops at step 6 as `AWAITING_PAYMENT`
until the app reports the result to `POST /orders/{id}/payment`. A scheduled sweeper releases the
stock of orders nobody comes back to pay for.

Every step writes a row to `orders.saga_steps`, so the rollback can be *shown*, not just
claimed. `docs/DEMO.md` §5 walks through it.

**2. Oversell prevention under concurrency.** Two buyers, one unit left. Guarded three ways:
an atomic `UPDATE ... WHERE available >= qty`, `@Version` optimistic locking, and a
`CHECK (available >= 0)` constraint. Proven by a 10-thread test.

## Run it

Needs Docker with Compose.

```bash
cp .env.example .env               # first time only
docker compose up -d --build       # the first build takes a while
docker compose ps                  # wait until all nine containers are healthy
curl http://localhost:8080/api/categories
```

That is Postgres, Eureka, the gateway and six business services. Each has a health check, and
Compose starts them in dependency order.

```bash
docker compose up -d --build order-service   # rebuild one service
docker compose down                          # stop everything, keep data
docker compose down -v                       # also drop the database, reseeds next start
```

[`docs/DEMO.md`](docs/DEMO.md) is a full walkthrough with commands to copy.

The gateway on **port 8080** is the only way into the services, which is what makes its identity
injection safe to trust. Compose also publishes Postgres on 5432 for local `psql` access;
`docker-compose.prod.yml` binds that to loopback.

The assistant needs `GEMINI_API_KEY` and emailed codes need the `MAIL_*` settings in `.env`.
Without mail, log in with the seeded demo account from `docs/DEMO.md`: a new account cannot log in
until its emailed code is entered.

After a restart the gateway can answer `503` for 10-20 seconds while it refreshes its Eureka
registry. That is normal; retry rather than debugging it.

## Build and test

```bash
./mvnw clean install               # build and run every test
./mvnw -pl order-service -am test  # one module
```

| Module | Test methods | Covers |
|---|---:|---|
| `common` | 19 | Error envelope, correlation id filter, problem logging |
| `api-gateway` | 15 | Routing, JWT validation, header-forgery defence |
| `identity-service` | 66 | Register/login/reset, emailed codes, JWT, profile, addresses |
| `catalog-service` | 15 | Categories, search, detail, seeding |
| `inventory-service` | 10 | Deduct, restore, idempotency, **oversell proof** |
| `order-service` | 128 | Cart, **checkout saga**, payment, cancel, coupons, reviews |
| `loyalty-service` | 77 | Points, tiers, vouchers, gift claims |
| `ai-service` | 60 | Chat stream, tool calling, review summaries |

> **Use JDK 21.** If `./mvnw -version` reports another one, point `JAVA_HOME` at a JDK 21 first.

> **Docker must be running before you test.** Most tests use Testcontainers for a real
> Postgres. With the daemon down they fail with `Could not find a valid Docker environment`,
> which looks like a code fault but is not one.

## Logging and diagnosing a failure

Every service writes two files to `logs/` on the host (mounted into each container):

```
logs/<service>.log         everything at INFO and above
logs/<service>-error.log   WARN and above only -- read this one first
```

Configured once in `common/src/main/resources/logback-spring.xml`, so all services log
identically. Rolls at 10 MB, gzipped into `logs/archive/`, errors kept 30 days.

**Every failed request is recorded.** `GlobalExceptionHandler` is the single place that logs
problems, so no handler can forget: 5xx at ERROR with a stack trace, 4xx at WARN without one
(a stack trace per declined payment would bury the real faults). Both land in the error file.

Two failure paths sit outside that handler and log themselves:

- The gateway logs `AUTH REJECTED` and `GATEWAY PROBLEM`, which catches problems no service
  sees: an unrouted path (404) and an unreachable service (502).
- A failed checkout answers HTTP **200** with a `FAILED` order, so it never reaches the
  exception handler. `OrderWriter` logs `ORDER FAILED` at WARN instead.

### Tracing one user action across services

Every line carries a correlation id and the caller:

```
2026-09-22 14:24:59 WARN [order-service] [TRACE23f] [8a9118de-...] ... ORDER FAILED ORD-100042 -> PAYMENT_FAILED
                            ^service        ^request   ^user
```

The gateway mints the id, forwards it as `X-Request-Id`, and echoes it on the response so a
client can quote it. `FeignTracingConfig` carries it onto every service-to-service call, so a
checkout spanning four services stays on one id.

To reconstruct a whole distributed transaction:

```bash
grep -h "<request-id>" logs/*.log | sort          # every service, in time order
grep -rn "API PROBLEM\|API FAILURE" logs/*-error.log | tail -20
grep -rn "ORDER FAILED\|Compensat" logs/order-service*.log
```

You can also pin your own id to make a demo easy to find afterwards:

```bash
curl -H 'X-Request-Id: MYDEMO1' ...
```


## Endpoints

All public paths are prefixed `/api` at the gateway.

| Area | Endpoints |
|---|---|
| Auth (public) | `POST /auth/register` · `/auth/login` · `/auth/verify-email` · `/auth/resend-otp` · `/auth/check-email` · `/auth/reset-password` |
| User | `GET /users/me` · `GET /users/{id}` · `PUT /users/me` · `PUT /users/me/password` · `POST·DELETE /users/me/avatar` · `GET /users/{id}/avatar` (public) |
| Address | `GET·POST /addresses` · `PUT·DELETE /addresses/{id}` |
| Catalog (public) | `GET /categories` · `GET /products` · `GET /products/{id}` |
| Reviews (public) | `GET /products/{id}/reviews` · `GET /products/{id}/review-summary` |
| Stock (public) | `GET /stock/{productId}` |
| Cart | `GET /cart` · `POST /cart/items` · `PUT·DELETE /cart/items/{id}` |
| Checkout | `POST /checkout` |
| Orders | `GET /orders` · `GET /orders/{id}` · `POST /orders/{id}/payment` · `POST /orders/{id}/cancel` · `POST /orders/{id}/reviews` · `PUT /orders/{id}/status` (demo only) |
| Loyalty | `GET /loyalty/me` · `/loyalty/vouchers` · `/loyalty/gifts` · `/loyalty/claimed-gifts` · `POST /loyalty/gifts/{id}/claim` |
| Assistant | `POST /ai/chat` (server-sent events) |

`POST /checkout` returns **200 even when the order fails** — read `order.status`. The mobile
app needs the order id for both the Success and the Payment Result screen.

Not routed by the gateway, and unreachable from the host: `/internal/**` on any service,
`/stock/deduct`, `/stock/restore`, `/loyalty/points`, voucher consume and release, and
`/ai/review-summary`.

## Documentation

| Document | What it covers |
|---|---|
| `docs/CAPABILITY-MAP.md` | Module boundaries, dependency direction, decisions taken |
| `docs/SPEC.md` | Stack, commands, structure, error model, testing bar, boundaries |
| `docs/SPEC-<module>.md` | Per-module contract and acceptance criteria |
| `docs/DEMO.md` | Copy-pasteable walkthrough, including both checkout branches |
| `docs/SEED-IDS.md` | Fixed UUIDs shared by the catalog and stock seed migrations |
| `docs/EXTENSIONS.md` | What was deliberately left out, why, and what adding it would cost |
| `logs/` | Runtime log output, gitignored |
| `docs/images/` | PNG exports of the diagrams, for reports and slides |
| `docs/DEPLOY.md` | Deploying to a free Oracle Cloud ARM VM, and why not Render |
| `docs/API.md` | **API reference for the mobile team** — generated from real responses |
| `docs/SECURITY-NOTES.md` | What the deployment does and does not protect against |
| `docs/postman/` | **Importable Postman collection** with real saved examples |
| `ai-service/` | Gemini-backed product assistant, streamed over SSE, with catalogue search and web grounding |

## Known limitations

All deliberate, most recorded in `docs/EXTENSIONS.md`:

- **No rate limiting** beyond the 60-second wait between emailed codes. `check-email` also reveals
  whether an account exists.
- **JWTs cannot be revoked** — 30-day lifetime, no denylist, no logout endpoint. Changing a
  password does not end existing sessions.
- **No reservation lifecycle** — checkout deducts stock outright and restores it if the order is
  not paid for.
- **Compensation has no retry queue** — a failed restore is logged to `saga_steps` and must be
  replayed by hand. Inventory's idempotency makes replay safe.
- **Search covers name and description only**, not the category a product belongs to.
- **No shipping states** — with no admin site nothing could drive them. `COMPLETED` is set only by
  the demo status endpoint.
