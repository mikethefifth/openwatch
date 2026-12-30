# Vercel Token Pass usage (phone widgets)

The iPhone app shows Token Pass usage from
`GET https://ai-gateway.vercel.sh/v1/credits`:

- 5-hour window: `token_pass.window.{used, limit, started_at, resets_at}`
- monthly allowance: `token_pass.{granted, remaining, resets_at}`
- fallback: AI Gateway credit `balance` when no Token Pass is active

The phone fetches it, stores the non-secret numbers in the app group and
reloads widget timelines. Widgets and the Live Activity never call Vercel.

## Two ways to authenticate

### 1. Sign in with Vercel (OAuth 2.0 / OIDC, PKCE)

A Vercel **access token** is accepted by `/v1/credits` when the request carries
`?teamId=<team>` (verified live: HTTP 200 with the OAuth token; HTTP 401
without `teamId`). The app therefore uses "Sign in with Vercel" directly —
no API key is pasted or minted.

Registered OAuth App (team North Star, slug `openwatch`):

| Field | Value |
| --- | --- |
| Client ID | `cl_QGbyx56m5ZffiJ3SVWZSbLPDvrl7Jh4p` (public, in `PhoneShared/VercelOAuth.swift`) |
| Client authentication | `none` — public client, PKCE only, no client secret |
| Redirect URI | `http://127.0.0.1:49555/callback` (Vercel allows http only on loopback) |
| Scopes | `openid email profile offline_access` |
| Sign-in access | members of the owning team only |
| Grant types | `authorization_code`, `refresh_token` |

Flow (`PhoneShared/VercelOAuth.swift`, `PhoneShared/OAuthLoopbackListener.swift`,
`App/VercelSignIn.swift`):

1. Generate `code_verifier` (43 chars) and S256 `code_challenge`, plus `state`.
2. Start a one-shot HTTP listener on `127.0.0.1:49555`.
3. Open `https://vercel.com/oauth/authorize?...` in the system browser.
4. Vercel redirects to `/callback?code=…&state=…`; the listener answers with a
   small page and resolves the code after checking `state`.
5. `POST https://api.vercel.com/login/oauth/token` with
   `grant_type=authorization_code`, `client_id`, `code`, `code_verifier`,
   `redirect_uri` (no secret).
6. `GET https://api.vercel.com/v2/teams` → adopt the only team or show a picker.
7. Store access token (1 h), refresh token (30 days, rotated on every refresh),
   expiry and team ID in the Keychain (`VercelCredentialStore`).
8. Refresh with `grant_type=refresh_token` when expired or on a 401.

The OAuth App was created and made a public client through the API:

```sh
POST /v1/apps?teamId=<team>            # name OpenWatch, slug openwatch, redirectUris, scopes
PATCH /v1/apps/<clientId>?teamId=<team> # {"clientAuthenticationMethods":{"none":true,"client_secret_basic":false,"client_secret_post":false}}
```

### 2. AI Gateway API key (manual, kept as fallback)

Paste a key from the Vercel dashboard (AI Gateway → API Keys). Stored in the
Keychain as `VercelCredential(kind: .apiKey)`. The key infers its team, so no
`teamId` is sent.

## Loopback on a real iPhone

The listener binds to the phone's own loopback interface, so the redirect
works on device as well as in the Simulator. After approving in Safari, return
to OpenWatch; the token exchange finishes in the background.
