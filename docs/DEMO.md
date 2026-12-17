# Demo Walkthrough

Everything a marker needs to see, in order. Every command is copy-pasteable.

## Start the stack

```bash
cd techies
cp .env.example .env          # first time only
docker compose up --build -d

# wait for all six services to report healthy
docker compose ps
```

Only **port 8080** is published. Every other service is reachable solely on the compose
network — that is what makes the gateway's identity injection trustworthy.

One-command version of everything below:

```bash
python3 scripts/demo.py
```

## Fixtures

From `docs/SEED-IDS.md`. Chosen so each branch is reproducible:

| Purpose | Product | Seeded stock |
|---|---|---|
| Normal purchase | iPhone 15 Pro Max 256GB | 120 |
| **Oversell race** | Xiaomi 14 Ultra · Acer Nitro V 15 · Marshall Major V · Keychron K2 Pro | **1** |
| **OUT_OF_STOCK branch** | MSI Modern 14 C13M · Lenovo Tab P12 | **0** |
| 404-on-detail | Nothing Phone (2a) · Amazfit GTR 4 | inactive |

## 1. Log in

`demo@techies.vn` is seeded already verified (identity `V3`), because `techies.vn` is not a real
domain and no code could ever arrive for it. Section 1b walks the verification flow with an
address that can actually receive mail.

```bash
API=http://localhost:8080/api

TOKEN=$(curl -s -X POST $API/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"demo@techies.vn","password":"password1"}' | python3 -c 'import sys,json;print(json.load(sys.stdin)["accessToken"])')
echo $TOKEN
```

The token lasts 30 days. There is no refresh endpoint and no logout — the client simply
discards it.

## 1b. Email verification — use an address you can read

Needs `MAIL_USERNAME` and `MAIL_PASSWORD` (a Google **app password**) in `.env`. Substitute your
own address; the code arrives within a few seconds.

```bash
MINE=you@gmail.com

# Registering mails a 6-digit code and leaves the account unverified.
curl -s -X POST $API/auth/register -H 'Content-Type: application/json' -d '{
  "email":"'$MINE'","password":"password1",
  "fullName":"Nguyen Van A","phone":"0901234567"}'
# -> {"userId":"...","email":"...","verificationRequired":true}

# Logging in now is refused, even though the password is right.
curl -s -X POST $API/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"'$MINE'","password":"password1"}'
# -> 403 EMAIL_NOT_VERIFIED

# A wrong password on the same account reports INVALID_CREDENTIALS instead, so the 403 above
# cannot be used to find out which addresses have accounts.
curl -s -X POST $API/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"'$MINE'","password":"wrongpassword1"}'
# -> 401 INVALID_CREDENTIALS

# Read the code from the inbox, then verify. This returns a token directly: no second login.
curl -s -X POST $API/auth/verify-email -H 'Content-Type: application/json' \
  -d '{"email":"'$MINE'","code":"482913"}'

# Guess five times and the code is burned — the real one stops working too, and the way back
# is a new code, not waiting.
for i in 1 2 3 4 5; do
  curl -s -o /dev/null -w '%{http_code} ' -X POST $API/auth/verify-email \
    -H 'Content-Type: application/json' -d '{"email":"'$MINE'","code":"000000"}'
done; echo        # 400 400 400 400 429

# Asking again inside 60 seconds is refused; the previous code still works meanwhile.
curl -s -X POST $API/auth/resend-otp -H 'Content-Type: application/json' \
  -d '{"email":"'$MINE'","purpose":"REGISTRATION"}'
# -> 429 VERIFICATION_CODE_REQUESTED_TOO_SOON

# Forgot password is the same code with a different purpose.
curl -s -o /dev/null -w '%{http_code}\n' -X POST $API/auth/resend-otp \
  -H 'Content-Type: application/json' \
  -d '{"email":"'$MINE'","purpose":"PASSWORD_RESET"}'          # 204
curl -s -X POST $API/auth/reset-password -H 'Content-Type: application/json' \
  -d '{"email":"'$MINE'","code":"931204","newPassword":"newpassword9"}'
```

Only the BCrypt hash of the code is stored, so reading the table gets you nothing:

```bash
docker exec techies-postgres psql -U techies -d techies \
  -c "SELECT purpose, code_hash, attempts, expires_at FROM identity.verification_codes;"
```

## 2. Browse (no token needed)

```bash
curl -s "$API/categories"
curl -s "$API/products?keyword=iphone&size=5"
curl -s "$API/products?keyword=bao%20hanh"     # accent-insensitive: matches "bảo hành"
curl -s "$API/products?sort=PRICE_ASC&size=5"
```

## 3. Address and cart

```bash
ADDR=$(curl -s -X POST $API/addresses -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{
    "recipientName":"Nguyen Van Demo","phone":"0901234567","line1":"12 Nguyen Hue",
    "ward":"Ben Nghe","district":"Quan 1","province":"Ho Chi Minh","isDefault":true}' \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["id"])')

PRODUCT=$(curl -s "$API/products?keyword=iphone%2015%20Pro" | python3 -c 'import sys,json;print(json.load(sys.stdin)["content"][0]["id"])')

curl -s -X POST $API/cart/items -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d "{\"productId\":\"$PRODUCT\",\"quantity\":2}"

curl -s "$API/stock/$PRODUCT"        # note the number before checking out
```

## 4. Successful checkout

```bash
curl -s -X POST $API/checkout -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"addressId\":\"$ADDR\",\"paymentMethod\":\"MOCK_CARD\",\"simulatePayment\":\"SUCCESS\"}"

curl -s "$API/stock/$PRODUCT"        # down by 2
curl -s $API/cart -H "Authorization: Bearer $TOKEN"   # empty
```

Expect `status: CONFIRMED`, stock reduced by 2, cart cleared.

## 5. The compensation demo — the one that matters

```bash
curl -s -X POST $API/cart/items -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d "{\"productId\":\"$PRODUCT\",\"quantity\":3}"

curl -s "$API/stock/$PRODUCT"        # record this number

curl -s -X POST $API/checkout -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"addressId\":\"$ADDR\",\"paymentMethod\":\"MOCK_CARD\",\"simulatePayment\":\"DECLINED\"}"

curl -s "$API/stock/$PRODUCT"        # IDENTICAL to the number above
curl -s $API/cart -H "Authorization: Bearer $TOKEN"   # cart still has the items
```

Three things to point out:

1. **HTTP 200 with `status: FAILED`**, not a 4xx. The app needs the order id to render the
   Payment Result screen and loop back to Checkout.
2. **Stock is exactly what it was before.** Step 5 deducted it; the compensating restore in
   step 6 put it back.
3. **The cart survives.** Clearing it would make the Order Flow retry loop impossible.

### Show the saga trail

```bash
docker compose exec -T postgres psql -U techies -d techies -c \
  "SELECT s.step_name, s.status, s.detail
     FROM orders.saga_steps s
     JOIN orders.orders o ON o.id = s.order_id
    WHERE o.status = 'FAILED'
    ORDER BY s.created_at;"
```

Look for `5-DEDUCT_STOCK | COMPENSATED`. That row is the distributed transaction rolling back.

And the matching inventory movements:

```bash
docker compose exec -T postgres psql -U techies -d techies -c \
  "SELECT order_ref, type, created_at FROM inventory.stock_movements ORDER BY created_at DESC LIMIT 6;"
```

One `DEDUCT` and one `RESTORE` for the same `order_ref`.

## 6. Out of stock — no payment is ever attempted

```bash
DEAD=$(curl -s "$API/products?keyword=MSI%20Modern" | python3 -c 'import sys,json;print(json.load(sys.stdin)["content"][0]["id"])')
curl -s "$API/stock/$DEAD"           # 0

curl -s -X POST $API/cart/items -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d "{\"productId\":\"$DEAD\",\"quantity\":1}"
curl -s -X POST $API/checkout -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d "{\"addressId\":\"$ADDR\",\"paymentMethod\":\"COD\"}"
```

`failureCode: OUT_OF_STOCK`, and the saga trail contains **no** `6-CHARGE_PAYMENT` row —
the saga stopped before payment because there was nothing to compensate.

## 7. Orders and cancellation

```bash
curl -s "$API/orders" -H "Authorization: Bearer $TOKEN"
ORDER=$(curl -s "$API/orders?status=CONFIRMED" -H "Authorization: Bearer $TOKEN" | python3 -c 'import sys,json;print(json.load(sys.stdin)["content"][0]["id"])')

curl -s -X POST "$API/orders/$ORDER/cancel" -H "Authorization: Bearer $TOKEN"
curl -s "$API/stock/$PRODUCT"        # stock returned

curl -s -X POST "$API/orders/$ORDER/cancel" -H "Authorization: Bearer $TOKEN"   # 409
```

## 8. The oversell race

Use one of the 1-unit products. Ten simultaneous checkouts, one winner:

```bash
./mvnw -pl inventory-service test -Dtest=StockServiceTest#concurrentDeductsCannotOversell
```

Ten threads contend for the last unit; exactly one succeeds, nine get 409, and stock lands
at 0 — never negative. Three overlapping guards make that true: the atomic
`UPDATE ... WHERE available >= qty`, `@Version` optimistic locking, and a
`CHECK (available >= 0)` constraint.

## 9. Loyalty: tier 0 to tier 3 in three orders

Three orders of the same real product, because at 29.990.000d it credits 29.990 points and the
thresholds are 10.000, 30.000 and 60.000: each order crosses exactly one tier. No demo-only
product is involved, so the walk exercises the real catalogue.

Use a **fresh account** — the walk is about watching the tier climb from nothing.

```bash
# Samsung Galaxy S24 Ultra 256GB, 29.990.000d. Any product over 10 million does the job;
# this one happens to step one tier per order. Check stock first if you repeat the walk.
PRODUCT=34354145-85e1-5538-b6e5-a46656eebaf3

curl -s "$API/loyalty/me" -H "Authorization: Bearer $TOKEN"
# tier 0, lifetimePoints 0, pointsToNextTier 10000, and the whole ladder attached
```

Each order has to be pushed to `COMPLETED` by hand. Nothing else sets it — that is the same
missing-actor gap `COMPLETED` has always had, not a new one.

```bash
buy_and_complete() {
  curl -s -X POST $API/cart/items -H "Authorization: Bearer $TOKEN" \
    -H 'Content-Type: application/json' -d "{\"productId\":\"$1\",\"quantity\":1}" > /dev/null
  OID=$(curl -s -X POST $API/checkout -H "Authorization: Bearer $TOKEN" \
    -H 'Content-Type: application/json' \
    -d "{\"addressId\":\"$ADDR\",\"paymentMethod\":\"COD\"}" \
    | python3 -c 'import sys,json;print(json.load(sys.stdin)["order"]["id"])')
  curl -s -X PUT "$API/orders/$OID/status" -H "Authorization: Bearer $TOKEN" \
    -H 'Content-Type: application/json' -d '{"status":"COMPLETED"}' > /dev/null
  curl -s "$API/loyalty/me" -H "Authorization: Bearer $TOKEN" \
    | python3 -c 'import sys,json;d=json.load(sys.stdin);print("tier",d["tier"],"| lifetime",d["lifetimePoints"],"| balance",d["balance"],"| toNext",d["pointsToNextTier"])'
}

buy_and_complete $PRODUCT   # tier 1 | lifetime 29990 | balance 29990 | toNext 10
buy_and_complete $PRODUCT   # tier 2 | lifetime 59980 | balance 59980 | toNext 20
buy_and_complete $PRODUCT   # tier 3 | lifetime 89970 | balance 89970 | toNext None
```

One voucher per tier crossed, issued in the same transaction as the points:

```bash
curl -s "$API/loyalty/vouchers" -H "Authorization: Bearer $TOKEN" \
  | python3 -c 'import sys,json;[print(v["code"], str(v["discountPercent"])+"%") for v in json.load(sys.stdin)]'
# TIER1-XXXXXXXX 10%
# TIER2-XXXXXXXX 30%
# TIER3-XXXXXXXX 50%
```

Spend one at checkout as `couponCode`, exactly like a coupon. Coupons are resolved locally
first and an unknown code falls through to loyalty, so the app never has to tell them apart:

```bash
VOUCHER=$(curl -s "$API/loyalty/vouchers" -H "Authorization: Bearer $TOKEN" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["code"])')

curl -s -X POST $API/cart/items -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d "{\"productId\":\"$DEMO_A\",\"quantity\":1}" > /dev/null
curl -s -X POST $API/checkout -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d "{\"addressId\":\"$ADDR\",\"paymentMethod\":\"COD\",\"couponCode\":\"$VOUCHER\"}" \
  | python3 -c 'import sys,json;d=json.load(sys.stdin)["order"];print("subtotal",d["subtotal"],"discount",d["discount"],"total",d["total"])'
# discount is 10% of the subtotal, snapshotted onto the order like a coupon's
```

Cancel that order and the voucher comes back unconsumed. This is the third release path, and
the one that is easy to miss: nothing went wrong, the customer simply changed their mind, so
destroying a reward they earned would be the wrong answer.

```bash
VOUCHER_ORDER=$(curl -s "$API/orders?status=CONFIRMED" -H "Authorization: Bearer $TOKEN" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["content"][0]["id"])')
curl -s -X POST "$API/orders/$VOUCHER_ORDER/cancel" -H "Authorization: Bearer $TOKEN" > /dev/null
curl -s "$API/loyalty/vouchers" -H "Authorization: Bearer $TOKEN" \
  | python3 -c 'import sys,json;[print(v["code"], "consumedAt:", v["consumedAt"]) for v in json.load(sys.stdin)]'
# consumedAt back to None -- spendable again
```

## 10. Claiming a gift

```bash
curl -s "$API/loyalty/gifts" -H "Authorization: Bearer $TOKEN" \
  | python3 -c 'import sys,json;[print(g["pointsCost"], "t"+str(g["minTier"]), "stock="+str(g["inStock"]), "eligible="+str(g["eligible"]), g["name"]) for g in json.load(sys.stdin)]'
```

`eligible` is the whole claim rule answered in advance, so the app greys a card out without
re-implementing it. The seeded catalogue reaches every refusal on purpose: a tier 3 gift, one
with no stock, and one priced past any reachable balance.

```bash
GIFT=ce2eb2ca-a432-5d29-9755-1f4f1abf2a14        # Op lung silicon, 500 points, tier 0
curl -s -X POST "$API/loyalty/gifts/$GIFT/claim" -H "Authorization: Bearer $TOKEN"
# {"redemptionId":"...","code":"GIFT-XXXX-XXXX","giftName":"Op lung silicon","pointsSpent":500,...}
```

Claiming is the whole transaction. The code is read at a counter and **nothing in the app
tracks that** — there is no status to poll. Claim again and it is refused, by a UNIQUE rather
than a read-then-write, so a double tap cannot slip through:

```bash
curl -s -X POST "$API/loyalty/gifts/$GIFT/claim" -H "Authorization: Bearer $TOKEN"
# 409 GIFT_ALREADY_CLAIMED
```

The other three refusals. Two work from any tier:

```bash
curl -s -X POST "$API/loyalty/gifts/e20b380a-f62c-56eb-9ba4-f7cbf404ee5c/claim" -H "Authorization: Bearer $TOKEN"  # 409 GIFT_OUT_OF_STOCK
curl -s -X POST "$API/loyalty/gifts/378bdc0f-8cea-57b3-a646-86b07ac39296/claim" -H "Authorization: Bearer $TOKEN"  # 409 INSUFFICIENT_POINTS
```

`TIER_TOO_LOW` needs an account that has **not** reached tier 3 yet — at tier 3 nothing in the
seeded catalogue is out of reach, which is rather the point of climbing. Run it between the
first and the second order above, or from a second fresh account:

```bash
curl -s -X POST "$API/loyalty/gifts/5a895aa7-839d-5f07-9729-7f3a68806ac1/claim" -H "Authorization: Bearer $TOKEN"  # 409 TIER_TOO_LOW
```

The code stays readable indefinitely, and claiming never touched the lifetime total, so the
tier is unchanged:

```bash
curl -s "$API/loyalty/claimed-gifts" -H "Authorization: Bearer $TOKEN"
curl -s "$API/loyalty/me" -H "Authorization: Bearer $TOKEN" \
  | python3 -c 'import sys,json;d=json.load(sys.stdin);print("tier",d["tier"],"lifetime",d["lifetimePoints"],"balance",d["balance"])'
# balance fell by 500, lifetime and tier did not move
```

## 11. The AI review summary

```bash
# Any product with at least three reviews. V7 and V12 seed 30 of them.
PID=$(curl -s "$API/products?size=40" | python3 -c '
import sys,json,urllib.request
for p in json.load(sys.stdin)["content"]:
    with urllib.request.urlopen("http://localhost:8080/api/products/%s/reviews?size=1" % p["id"]) as r:
        if json.load(r)["total"] >= 3:
            print(p["id"]); break')

time curl -s "$API/products/$PID/review-summary"     # ~10s if the count changed since last time
time curl -s "$API/products/$PID/review-summary"     # cached, milliseconds
```

Caching is keyed on the review count, not a clock, so a product nobody has reviewed since
costs nothing however often its page is opened. Write a new review and the next read
regenerates.

A product with fewer than three reviews answers **200 with an empty body**, which is a normal
answer and not an error:

```bash
curl -s -o /dev/null -w 'status=%{http_code} bytes=%{size_download}\n' \
  "$API/products/$DEMO_A/review-summary"      # status=200 bytes=0
```

## 12. Security checks

```bash
curl -s -o /dev/null -w '%{http_code}\n' $API/cart                      # 401
curl -s -o /dev/null -w '%{http_code}\n' -X POST $API/stock/deduct      # 404, not routed
curl -s -o /dev/null -w '%{http_code}\n' $API/internal/addresses/x      # 404, not routed

# Loyalty's internal half is not routed either: a customer must never award themselves points,
# and releasing their own voucher mid-checkout would hand them the discount twice.
curl -s -o /dev/null -w '%{http_code}\n' -X POST $API/loyalty/points -H "Authorization: Bearer $TOKEN"                   # 404
curl -s -o /dev/null -w '%{http_code}\n' -X POST $API/loyalty/vouchers/X/consume -H "Authorization: Bearer $TOKEN"       # 404
curl -s -o /dev/null -w '%{http_code}\n' -X POST $API/loyalty/vouchers/X/release -H "Authorization: Bearer $TOKEN"       # 404

# And neither is the review summary generator, which would otherwise let any logged-in user
# spend the Gemini quota by reloading a product page.
curl -s -o /dev/null -w '%{http_code}\n' -X POST $API/ai/review-summary -H "Authorization: Bearer $TOKEN"                # 404

# An unknown address gets the same 204 as a real one, so resend-otp is not an account
# enumerator either. Nothing is mailed.
curl -s -o /dev/null -w '%{http_code}\n' -X POST $API/auth/resend-otp \
  -H 'Content-Type: application/json' \
  -d '{"email":"nobody-at-all@example.com","purpose":"REGISTRATION"}'    # 204

# Forged identity header without a token gets nowhere:
curl -s -o /dev/null -w '%{http_code}\n' $API/cart -H 'X-User-Id: 00000000-0000-0000-0000-000000000001'   # 401
```

## API documentation

Each service serves its own Swagger UI inside the network:

```bash
docker compose exec -T catalog-service wget -qO- http://localhost:8082/v3/api-docs | head -c 200
```

To open one in a browser, publish its port temporarily:

```bash
docker compose run --rm --service-ports catalog-service
# then http://localhost:8082/swagger-ui.html
```
