# Phone notifications, session screen and Live Activity pushes

This is the client half of phone notifications and remote Live Activity
updates. The sending half (an APNs sender that reacts to OpenCode events) is
not in this repo yet — see "What the Mac still needs" at the end.

## What the phone does now

- **PHONE NOTIFICATIONS card** — asks for notification permission, registers
  with APNs, stores the device token (`phone.push.token` in defaults) and can
  fire a local test notification for the session that most needs attention.
  Tapping any notification with `sessionID` (or `sessionId`) in its payload
  opens that session.
- **SESSIONS card / session screen** (`App/PhoneSessionViews.swift`) — lists
  sessions using `SnapshotService`, and opens a detail view with the
  transcript, pending permission cards (Allow once / Always / Reject),
  question forms (single choice, multi-select, boolean, free text), Stop while
  a run is in flight, and a composer that sends prompts. It polls messages
  every 2.5 s and attention (permissions/forms) every ~5 s while open.
- **Deep links** — URL scheme `ocwatch://`:
  - `ocwatch://session/<id>` opens the session screen (used by notifications,
    the Sessions widget and the Live Activity).
  - Home/Lock Screen widgets and the Live Activity lock-screen view link to
    the session that needs attention first, then the newest working one.
- **Background refresh** — `BGAppRefreshTask` id
  `com.freddymurrays.ocwatch.refresh` (scheduled when the app backgrounds,
  earliest 15 min). It runs the same glance refresh as the foreground poll and
  refreshes Token Pass usage when connected, then re-schedules itself.
- **Live Activity push tokens** (`App/LiveActivityController.swift`,
  `PhoneShared/LiveActivityTokens.swift`):
  - Activities are requested with `pushType: .token`.
  - The push-to-start token is stored in defaults under
    `phone.liveactivity.startToken`.
  - Each activity's update token is stored in
    `phone.liveactivity.activityTokens` (dictionary keyed by activity id).
  - Tokens are refreshed automatically as ActivityKit rotates them
    (`pushTokenUpdates` / `pushToStartTokenUpdates`).
- **Silent push** — `didReceiveRemoteNotification` runs `refreshNow()` and
  completes with `.newData`, so a content-available push updates the glance,
  widgets and Live Activity.
- **Entitlements / Info.plist** — `aps-environment: development` (generated
  `App/OCWatchPhone.entitlements`), `UIBackgroundModes` (`fetch`,
  `remote-notification`), `BGTaskSchedulerPermittedIdentifiers`,
  `CFBundleURLTypes` (`ocwatch`), `App/Info.plist` (explicit, generated from
  `project.yml`).

## Push payloads the phone accepts

Bundle ID / APNs topic for alerts: `com.freddymurrays.ocwatch`
(`apns-push-type: alert`). Include `sessionID` at the top level of the payload
so a tap routes to that session:

```json
{
  "aps": { "alert": { "title": "Upgrade billing API needs you", "body": "bash npm run build" }, "sound": "default" },
  "sessionID": "ses_abc123"
}
```

Silent refresh (`apns-push-type: background`, `apns-priority: 5`):

```json
{ "aps": { "content-available": 1 }, "sessionID": "ses_abc123" }
```

### Live Activity updates

Topic: `com.freddymurrays.ocwatch.push-type.liveactivity`,
`apns-push-type: liveactivity`, device token: an entry from
`phone.liveactivity.activityTokens`.

```json
{
  "aps": {
    "timestamp": 1767225600,
    "event": "update",
    "content-state": {
      "needsYou": [{ "id": "ses_abc123", "title": "Upgrade billing API", "request": "bash npm run build" }],
      "working": [{ "id": "ses_def456", "title": "Watch complications", "preview": "Compiling…" }],
      "updatedAt": 788000000,
      "connected": true
    },
    "stale-date": 1767225780
  }
}
```

`content-state` must decode as `SessionActivityAttributes.ContentState`.
With Swift's default `Codable` dates, `updatedAt` is seconds since the Apple
reference date (2001-01-01 UTC) — encode with a plain `JSONEncoder()` to get
the right number. `stale-date` and `timestamp` are Unix seconds.

### Push-to-start

Device token: `phone.liveactivity.startToken`. Same topic and push type:

```json
{
  "aps": {
    "timestamp": 1767225600,
    "event": "start",
    "attributes-type": "SessionActivityAttributes",
    "attributes": { "serverName": "Mikes-MacBook-Pro" },
    "content-state": { "needsYou": [], "working": [{ "id": "ses_def456", "title": "Watch complications", "preview": "Compiling…" }], "updatedAt": 788000000, "connected": true },
    "stale-date": 1767225780,
    "alert": { "title": "OpenWatch", "body": "Watch complications is working" }
  }
}
```

`event` can also be `end` (the activity dismisses).

## What the Mac still needs

The phone can receive, but nothing sends yet. An APNs sender needs to:

1. Hold an APNs auth key (`.p8`), key ID and team ID for the developer
   account, and the tokens above (push tokens are not secrets; the `.p8` key
   is).
2. React to OpenCode events — permission asked (`permission.asked`), form
   created, session finished, session started — and send an alert to the phone
   token with `sessionID`, e.g. `Upgrade billing API needs you`.
3. For the Live Activity, send an `update` push whenever sessions start, move
   to needs-you, or finish (and `start`/`end` if the app is closed).
4. Expose the phone token and Live Activity tokens to the sender. Today they
   live only on the phone (`phone.push.token`, `phone.liveactivity.*`). A
   minimal sender could read them from a small RPC the phone calls on the
   paired server, mirroring `watch-push`.

OpenCode's plugin API (`@opencode-ai/plugin`) exposes an `event` hook and
tools but no custom RPC route, which is why the existing `watch-push` plugin
is not reusable as-is. A separate relay or a small server plugin is the next
piece to build once APNs credentials are available.

## Testing without APNs

- **Local notification**: PHONE NOTIFICATIONS → Enable notifications → Send
  test notification. It carries `sessionID` when a session is known.
- **Simulated push**: `xcrun simctl push booted com.freddymurrays.ocwatch
  payload.json` delivers the same payloads to a booted Simulator.
- **Deep link**: `xcrun simctl openurl booted ocwatch://session/ses_123`.
- **Live Activity tokens**: start an activity (run a session, or
  `OC_DEMO_WIDGETS=1`) and read defaults:
  `phone.liveactivity.startToken` and `phone.liveactivity.activityTokens`.
- There is no mock server checked in; point the app at `opencode serve` or a
  stub of your own (the endpoints it reads are listed in the README).
