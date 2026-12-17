# Spec: order

Module id `order` · port 8084 · schema `orders` · depends on: identity, catalog, inventory
Covers sheet rows 17–18 (Cart), 19–21 (Order), the `/checkout` reference in column I, and the
ORDER-03 Cancel Order screen.

## Objective

Own the cart, the checkout saga, mock payment, and order history. This is the only module with
real distributed complexity; it is where the project earns its grade.

## Data Model

The domain classes of this service, as `Hình 3.2` of the report. Composition is used where
the child cannot exist on its own: an `OrderItem` belongs to exactly one `Order` and dies
with it, and `ShippingAddress` is an `@Embeddable` whose columns sit in the `orders` row
rather than a table of its own. `ProductReview` points at an `OrderItem` rather than a
product, because the right to review comes from one specific purchase.

```mermaid
%% name: order-class-diagram
classDiagram
    direction TB

    class Cart {
        +UUID userId
        +addItem(productId, quantity)
        +removeItem(item)
        +clear()
    }
    class CartItem {
        +UUID productId
        +int quantity
        +Instant addedAt
    }

    class Order {
        +String orderRef
        +OrderStatus status
        +BigDecimal subtotal
        +BigDecimal discount
        +BigDecimal total
        +awaitPayment()
        +confirm(paymentRef)
        +complete()
        +fail(code)
        +cancel()
    }
    class OrderItem {
        +UUID productId
        +String productName
        +BigDecimal unitPrice
        +int quantity
        +BigDecimal lineTotal
    }
    class ShippingAddress {
        <<Embeddable>>
        +String recipientName
        +String phone
        +String line1, ward, district, province
    }

    class Coupon {
        +String code
        +BigDecimal discountAmount
        +discountFor(subtotal)
    }
    class ProductReview {
        +UUID orderItemId
        +short rating
        +String comment
    }

    class OrderStatus {
        <<enumeration>>
        PENDING
        AWAITING_PAYMENT
        CONFIRMED
        COMPLETED
        FAILED
        CANCELLED
    }

    Cart "1" *-- "0..*" CartItem : items
    Cart ..> Order : đặt hàng

    Order "1" *-- "0..*" OrderItem : items
    Order "1" *-- "1" ShippingAddress : địa chỉ lưu trên đơn
    Order --> OrderStatus : trạng thái
    Order ..> Coupon : couponCode
    OrderItem <.. ProductReview : chỉ dòng đã mua mới được đánh giá
```


**carts** — id (uuid), user_id (uuid, UNIQUE — one cart per user), created_at, updated_at.

**cart_items** — id, cart_id FK, product_id, quantity (≥1), added_at.
UNIQUE (cart_id, product_id). Carts store *no* price: price is read live for display and
snapshotted only at checkout.

**orders**

| Column | Type | Notes |
|---|---|---|
| id | uuid PK | |
| order_ref | varchar(20) | UNIQUE, human-readable e.g. `ORD-100001` |
| user_id | uuid | indexed |
| status | varchar | see state machine |
| failure_code | varchar | null unless FAILED |
| subtotal, shipping_fee, total | numeric(19,2) | |
| ship_recipient, ship_phone, ship_line1, ship_ward, ship_district, ship_province | varchar | **snapshot** — never re-read from identity |
| payment_method | varchar | `COD` \| `MOCK_CARD` |
| payment_status | varchar | `PENDING` \| `PAID` \| `DECLINED` |
| created_at, updated_at | timestamptz | |

**order_items** — id, order_id FK, product_id, product_name, unit_price, quantity, line_total,
thumbnail_url. Name, price and image are **snapshots**: a later change in the catalogue must
not alter a past order. `thumbnail_url` is null on orders placed before it was recorded —
backfilling would mean reading `catalog.products` from the orders schema, which the service
boundary forbids.

**saga_steps** — id, order_id FK, step_name, status (`STARTED`/`SUCCESS`/`FAILED`/`COMPENSATED`),
detail (text), created_at. Written at every saga step. This table exists so the saga can be
*shown*, not just described, during the demo.

## Order State Machine

```
           ┌──────────────────────────────┐
PENDING ───┤ stock deducted + payment paid  ├──► CONFIRMED ──► CANCELLED
           └──────────────────────────────┘         (user cancels, stock restored)
   │
   ├── stock deduction failed ────► FAILED (failure_code = OUT_OF_STOCK)
   ├── payment declined ──────────► FAILED (failure_code = PAYMENT_FAILED)   [stock restored]
   └── downstream unreachable ────► FAILED (failure_code = SERVICE_UNAVAILABLE) [stock restored]
```

`COMPLETED`, `FAILED` and `CANCELLED` are terminal.

**`COMPLETED` is only reachable through `PUT /orders/{id}/status`.** With no management app
there is no actor to move an order on from `CONFIRMED`, so the transition has no business
trigger; that endpoint stands in for the actor so the lifecycle can be shown end to end in a
demo. It is still treated as terminal: cancelling a `COMPLETED` order returns 409, which
matters because its stock was already deducted and must not be returned twice.

There is still no `SHIPPED`/`DELIVERED`: those need a fulfilment process that does not exist
here, and unreachable states that look like features are worse than absent ones.

## Endpoints

All require a JWT. `userId` always comes from the token, never from the request body.

**Cart** (rows 17–18, plus the two gaps flagged in review):

| Method | Path | Body | Success |
|---|---|---|---|
| GET | `/cart` | — | 200 `{items:[{id, productId, name, unitPrice, quantity, lineTotal, available}], subtotal, itemCount}` |
| POST | `/cart/items` | `{productId, quantity}` | 201 — **gap #2**, required by Order Flow "Add to Cart" |
| PUT | `/cart/items/{itemId}` | `{quantity}` | 200 — row 18 |
| DELETE | `/cart/items/{itemId}` | — | 204 — **gap #2** |

`GET /cart` enriches items from `catalog` (batch) and `inventory` (stock) so the Cart screen can
grey out unavailable lines. If either service is down, it degrades: items return with
`available: null` rather than the whole cart erroring.

**Checkout & Orders:**

| Method | Path | Body | Success |
|---|---|---|---|
| POST | `/checkout` | `{addressId, paymentMethod, simulatePayment?}` | 200 `{order, paymentResult}` — also 200 on business failure; read `order.status` |
| GET | `/orders` | `?page=&size=&status=` | 200 paginated, newest first — row 21 |
| GET | `/orders/{id}` | — | 200 with items + shipping snapshot — row 20; 403 if not owner |
| POST | `/orders/{id}/cancel` | — | 200 — **gap #3**, required by screen ORDER-03 |
| PUT | `/orders/{id}/status` | `{status}` | 200 — demo only, no screen. Rewrites the order and never touches stock; `PENDING` is refused |

`POST /checkout` returns **200 with a FAILED order**, not a 4xx, when stock or payment fails.
The mobile app needs the order id in both branches to drive the Payment Result screen and its
loop back to Checkout. Transport-level failures still return 5xx.

## The Checkout Saga

Orchestrated in `CheckoutSagaOrchestrator`. Every step writes a `saga_steps` row.

| # | Step | Call | On failure |
|---|---|---|---|
| 1 | Load cart | local | 409 `EMPTY_CART` (no order created) |
| 2 | Snapshot address | `GET identity /internal/addresses/{id}?userId=` | 404 `ADDRESS_NOT_FOUND` (no order created) |
| 3 | Snapshot products | `POST catalog /internal/products/batch` | 409 `PRODUCT_UNAVAILABLE` if any inactive |
| 4 | Persist order `PENDING` | local | — |
| 5 | Deduct stock | `POST inventory /stock/deduct` (orderRef = order_ref) | → `FAILED(OUT_OF_STOCK)`, **stop, no payment attempted** |
| 6 | Charge payment | mock, in-process | → **compensate: `POST inventory /stock/restore`** → `FAILED(PAYMENT_FAILED)` |
| 7 | Clear cart, `CONFIRMED` | local | — |

Seven steps, not eight: with the reservation lifecycle dropped there is no separate commit —
step 5's deduct *is* the commit, and step 6's compensation is what undoes it.

**Steps 1–3 happen before the order row exists** so that trivially invalid checkouts do not
litter order history. From step 4 onward every outcome is a persisted order the app can display.

**The cart is only cleared on success (step 8).** Order Flow shows Payment Result looping back
to Checkout — that retry is impossible if the cart was already emptied. This is deliberate and
is test case #2 in SPEC.md.

**Feign settings:** connect timeout 2s, read timeout 5s. Step 5 retries once on timeout —
safe because `deduct` is idempotent on `order_ref`. Step 6 does not retry.

**Compensation failure is recorded, not swallowed.** If the `restore` call in step 6 itself
fails, the order is still marked `FAILED` and a `saga_steps` row is written with status
`FAILED` naming the stranded `orderRef`. Because `restore` is idempotent on `(order_ref,
RESTORE)`, it is safe to replay by hand from `docs/DEMO.md`.

Documented limitation, and the honest answer if asked: there is no outbox and no retry queue,
so a restore that fails leaves stock understated until someone replays it. Fixing that properly
means an outbox table plus a background publisher — out of scope for this project, and noted in
`docs/EXTENSIONS.md`.

## Mock Payment

`PaymentSimulator` in-process. No external call, no card data, ever.

- `paymentMethod: "COD"` → always succeeds immediately, `payment_status = PAID`.
- `paymentMethod: "MOCK_CARD"` → outcome driven by the optional `simulatePayment` field:

| `simulatePayment` | Behaviour |
|---|---|
| `SUCCESS` (default) | approved after ~200ms |
| `DECLINED` | declined → triggers compensation path |
| `TIMEOUT` | sleeps past the step timeout → treated as declined, compensation path |

A request field, not a config flag, so the lecturer can see both branches back-to-back without
restarting anything.

## Cancellation

`POST /orders/{id}/cancel` — allowed only from `CONFIRMED`, and only by the owner.
1. Guard status; anything else → 409 `ORDER_NOT_CANCELLABLE`.
2. `POST inventory /stock/restore` with the order's items.
3. Mock refund if `payment_status = PAID`.
4. Status → `CANCELLED`.

Cancelling a `FAILED` order is a 409, not a silent success: its stock was already restored by
the saga, and restoring again would invent inventory. Inventory rejects the second restore
anyway (`NOTHING_TO_RESTORE`), so this is guarded on both sides.

## Rules

- `order_ref` format `ORD-NNNNNN` from one global `order_ref_seq`, starting at 100001. It was
  numbered per day until V9, which restarted the counter every morning so a customer's order
  list never read as an ascending list. Orders placed before V9 keep their old references:
  `inventory.stock_movements` links to an order by this string, so rewriting them would break
  the idempotency key that stops stock being restored twice.
- Shipping fee: flat 30,000 VND, free at subtotal ≥ 500,000 VND. Hardcoded constant; no
  shipping service exists and inventing one is out of scope.
- `total = subtotal + shipping_fee`. No tax, no discounts.
- Max 50 distinct lines per cart, max quantity 99 per line.
- Adding a product already in the cart increments quantity; it does not duplicate the line.
- `PUT /cart/items/{id}` with `quantity: 0` deletes the line.
- Cart never validates stock on add — only checkout does. Stock can change between the two, and
  that race is exactly what step 5 exists to resolve.

## Acceptance Criteria

- [ ] Add → update → remove cart item; subtotal recomputes correctly each time.
- [ ] Adding the same product twice yields one line with summed quantity.
- [ ] Happy checkout → `CONFIRMED`, stock down, cart empty, 7 `saga_steps` rows all `SUCCESS`.
- [ ] `simulatePayment=DECLINED` → `FAILED(PAYMENT_FAILED)`, **stock restored exactly**, cart intact,
      a `saga_steps` row with status `COMPENSATED`, and a `RESTORE` movement in inventory.
- [ ] Checkout of a 0-stock product → `FAILED(OUT_OF_STOCK)` and **no payment step recorded**.
- [ ] Checkout with another user's `addressId` → 404, no order row created.
- [ ] Inventory container stopped mid-test → `FAILED(SERVICE_UNAVAILABLE)`, no partial state.
- [ ] `GET /orders/{id}` for another user's order → 403.
- [ ] Cancel a `CONFIRMED` order → stock restored, status `CANCELLED`.
- [ ] Cancel a `FAILED` order → 409, and inventory stock is unchanged.
- [ ] Cancel an already-`CANCELLED` order → 409.
- [ ] A product's price changed after an order was placed → the order still shows the old price.

## Product reviews

Only a customer who bought the product may review it, and a review is keyed on the **order
line**, not the product: buying the same thing twice earns two reviews. One-per-product was
rejected because it leaves a repeat order permanently un-reviewable while the app shows it as
"not reviewed yet" — the badge would lie.

Reviews live here rather than in `catalog-service`, which is the less obvious choice. Both
directions were considered:

| | catalog-service | order-service |
|---|---|---|
| eligibility check | Feign call to order | local |
| `reviewed` badge on the order list | **Feign call on every list** | local |
| rating on the product payload | local | not available |

The badge decided it. Catalog-owned reviews would force order-service to call catalog on the
most-visited screen in the app just to render a flag — a dependency cycle on a read path. Here
everything eligibility needs is already local and there are **no service-to-service calls at
all**; the gateway routes `/api/products/{id}/reviews` to this service. The cost is that a
product's rating is not part of the catalog payload, so the app fetches it separately.

`author_name` is the order's own recipient name, snapshotted. A review keeps the name it was
written under, and rendering one needs no call to identity-service.

Reviews are immutable. With one per line there is nothing to edit — the next purchase is the
next review.

## AI review summary

A short brief of what customers say about a product, shown as its own section on the product
page so a shopper does not have to read twenty reviews to learn that the battery is good and
the thing is heavy.

The summary is owned here, not in `ai-service`, because everything it summarises is already
local. `ai-service` holds no schema by design (SPEC-ai.md, Data Model) and that property is
worth keeping, so this service stores the cache and calls out only to have the text written.

**product_review_summaries**

| Column | Type | Notes |
|---|---|---|
| product_id | uuid PK | mirrors `catalog.products.id`; no FK, different schema |
| pros | jsonb | short phrases, rendered as chips |
| cons | jsonb | same |
| verdict | varchar(500) | one or two sentences |
| review_count | int | **the count this summary was generated from** |
| generated_at | timestamptz | |

`review_count` is the cache key, not a timestamp. A summary is stale when the product's live
review count no longer matches it, which is precisely when the input changed — a TTL would
either regenerate identical text on a schedule or serve a summary that is missing yesterday's
reviews.

| Method | Path | Body | Success | Failure |
|---|---|---|---|---|
| GET | `/products/{productId}/review-summary` | — | 200 `{pros, cons, verdict, reviewCount, generatedAt}` or 200 `null` | — |

**Its own endpoint, deliberately.** Folding it into `GET /products/{id}/reviews` would make the
review list wait on a Gemini round trip the first time anyone opens a product. The app renders
reviews immediately and fills this section when it arrives, which is also how the summary
sections customers already recognise behave.

**`null` is a normal answer**, returned for a product with fewer than three reviews. A
"summary" of one review is that review again, and two is not a consensus. The app shows nothing
rather than a section that restates what is directly below it.

**It never fails the product page.** If `ai-service` is unreachable, out of quota or slow, the
response is the previous summary when one is cached and `null` otherwise. A rate-limited
assistant is expected on this project (SPEC-ai.md, Quota), so a summary that cannot be
regenerated must degrade to a slightly stale one rather than an error — the reviews underneath
it are the real content.

**Generation is bounded by review volume, not by traffic.** A product whose review count has
not changed costs nothing however many times its page is opened, which is what makes this
affordable against a daily request quota at all. The first read after a new review pays for one
request.

## Coupons

Fixed amount off the subtotal, gated on an optional minimum order value, with an active flag
and an expiry. No percentages, no stacking, no per-customer limits: one code per order.

`total = subtotal + shippingFee - discount`

The code and the amount are both snapshotted onto the order, for the same reason prices and
names are — withdrawing or editing a coupon later must not change what a past order charged. A
CHECK constraint keeps `discount` between zero and the subtotal, so no logic bug can write a
negative total.

An unusable coupon is rejected **before the order row is created**, alongside the other input
problems: it is a mistake to correct on the checkout screen, not a failed order in someone's
history.
