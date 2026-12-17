# Security Notes

What this deployment does and does not protect against. Written down because several of the
weaknesses are deliberate choices for a demo project, and a reader should be able to tell
those apart from oversights.

## Exposure

The API is reachable at a public HTTPS URL through an ngrok tunnel to a laptop. There is no
server, no firewall of our own, and no WAF.

## Geo restriction — Vietnam only

The tunnel's traffic policy restricts traffic to `conn.geo.country_code == 'VN'`, enforced at
ngrok's edge. A blocked request never reaches the gateway or any service, and costs no
upstream work.

Verified in both directions: inverting the rule to block `VN` returned `403` with the custom
JSON body, and restoring it returned `200`. So the expression genuinely evaluates rather than
silently passing everything.

**What it actually buys you.** It removes background internet noise — opportunistic scanners,
credential-stuffing bots and crawlers, which overwhelmingly originate outside Vietnam. That is
worth having.

**What it does not buy you.** It is not a security control:

- **A VPN defeats it in seconds.** Anyone who wants in picks a Vietnamese exit node.
- **It blocks legitimate users.** Someone travelling, on a corporate VPN that egresses
  abroad, or on a mobile carrier routing through Singapore will get a 403 with no obvious
  explanation. **If anyone reviewing this project is outside Vietnam, they will be
  locked out** — remove the rule before sharing the URL with them.
- **Geo-IP is approximate.** Country attribution from IP is wrong often enough to matter.

Treat it as noise reduction, not as a gate.

## Password reset: proven by email, but not rate limited

`POST /auth/reset-password` needs a 6-digit code mailed to the account's address, so knowing an
email address is no longer enough to take an account over. The code lasts 10 minutes, works once,
is stored only as a BCrypt hash and is deleted after five wrong guesses.

What that does not cover:

- **The guess limit is per code, not per account.** Once a code is used up by wrong guesses, a new
  one can be requested straight away. The 60-second wait applies only while an unexpired code
  exists. With no rate limiting, someone persistent can keep guessing. The geo rule narrows who can
  try; it does not fix it.
- **Account existence is visible.** `check-email` reports it by design, `reset-password` answers 404
  for an unknown address, and a repeated `resend-otp` is refused only for a real account.
- **A reset does not end existing sessions.** Tokens already issued stay valid until they expire.

Consequences to respect while the tunnel is up:

- Register with an address you can read but do not depend on.
- Never reuse a password you use anywhere else.
- Stop the tunnel when you are not demonstrating: `pkill -f ngrok`.

The fix is a limit per account and per IP address on requesting and checking codes.

## The AI assistant sends data to Google

The product assistant calls the Gemini API, so two things leave your infrastructure:

- **Product data** — name, price, category and description from your own catalogue.
- **Whatever the customer types** into the chat.

No account data goes with it: the assistant is given a product and the conversation, never the
user's name, email, cart or order history. The request is authenticated so usage is tied to an
account, but the user's identity is not forwarded to Google.

One detail worth stating: the tool round trip chains with `previous_interaction_id`, which
requires `store: true`, so **Google retains the interaction** on their side. We store nothing —
the app holds the conversation and discards it when the popup closes.

The assistant also has Google Search enabled, so a question about a specification the
catalogue does not carry becomes a real web search performed by Google. That widens what
leaves your infrastructure: the search Google runs is derived from the product name and the
customer's question. Turn it off with `techies.gemini.web-search: false` if that is not
wanted for a given demo.

Grounding is deliberately limited to **manufacturer facts** — battery, RAM, screen, chip. The
system prompt forbids answering price, stock, warranty, promotions, returns or delivery from
the web, because those are Techies' own policy and a plausible web answer that contradicts
checkout is worse than no answer. That is a prompt-level rule, not an enforced one: it
constrains a cooperative model, it does not stop a jailbroken one.

Tell demo users not to type anything personal into the chat. `GEMINI_API_KEY` lives in `.env`,
which is gitignored; a leaked key is someone else spending your quota, not a data breach.

**Quota is both a denial-of-service and a spending surface.** The key has billing enabled, so
a turn that used to fail when the free allowance ran out now costs money instead. A searching
turn is two requests and a comparison up to four. Authentication ties abuse to an account, but
one logged-in user can still run up a bill or hit the project's rate limit in a minute. A
per-user cap is the obvious next step if this is ever left running unattended.

`/ai/review-summary` is not routed by the gateway for the same reason: it was briefly
reachable with any valid token, which let any logged-in user spend the quota by reloading a
product page.

## Other accepted limitations

| | |
|---|---|
| No rate limiting | Login, registration and reset can be hit as fast as the network allows. Only resending a code has a wait |
| JWTs cannot be revoked | 30-day lifetime, no denylist; a password change does not end existing sessions |
| No HTTPS between services | Plain HTTP inside the compose network, which is acceptable only because no service port is published |
| Mock payment | No real provider, no card data, nothing to steal |
| Seeded data only | Nothing real in the database |

## What is actually defended

Worth stating, so the list above is not mistaken for "nothing works":

- **Passwords** are BCrypt hashed, never logged, never returned.
- **Emailed codes** prove ownership of an address before a new account can log in or a password
  can be reset.
- **JWTs** are validated once at the gateway; a bad signature or expiry is rejected at the edge.
- **Identity headers cannot be forged.** The gateway strips any inbound `X-User-*` before
  injecting the authenticated one — pinned by a test.
- **Internal endpoints are unroutable.** `/internal/**`, `/stock/deduct` and `/stock/restore`
  return 404 at the gateway and are reachable only inside the compose network.
- **Ownership is enforced per resource.** Another user's order is a 403, another user's address
  a 404 — never their data.
- **Stock cannot be oversold**, even under concurrent checkout, guarded three ways.
