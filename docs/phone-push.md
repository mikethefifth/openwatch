# Phone notifications, session screen and Live Activity pushes

This is the client half of phone notifications and remote Live Activity
updates. The sending half (an APNs sender that reacts to OpenCode events) is
not in this repo yet — see "What the Mac still needs" at the end.

## What the phone does now

- **Notifications page** — opened from the main Settings-style list: asks for
  notification permission, registers with APNs, stores the device token
  (`phone.push.token` in defaults) and can fire a local test notification for
  the session that most needs attention. Tapping any notification with
  `sessionID` (or `sessionId`) in its payload opens that session.
- **Sessions row / chat screen** (`App/PhoneSessionViews.swift`,
  `App/PhoneChatView.swift`) — lists sessions using `SnapshotService`, and
  opens a chat view with Markdown prose, collapsed activity summaries that
  expand into compact thought/tool rows (with command, diff and output bands),
  pending permission cards (Allow once / Always / Reject), question forms
  (single choice, multi-select, boolean, free text), Stop while a run is in
  flight, an Open in OpenCode button, and a composer that sends prompts. It
  polls messages every 2 s while working (5 s idle) and attention
  (permissions/forms) every 5 s while open.
- **Deep links** — URL scheme `ocwatch://`:
  - `ocwatch://session/<id>` opens the in-app chat screen (used by
    notifications and the Sessions widget).
  - `ocwatch://opencode/session/<id>` (and `ocwatch://opencode` without a
    session) is the Live Activity handoff: widgets can only launch their own
    containing app, so OpenWatch receives the URL and opens
    `opencode://session/<id>` (or `opencode://last-session`) in the OpenCode
    app. If OpenCode is not installed, it falls back to the in-app session.
  - The Live Activity mirrored in the Apple Watch Smart Stack still uses
    `ocwatch://session/<id>` to launch the Watch app directly.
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

## The Mac side: extended relay-hook (personal fork)

The sender is the open-source `opencode-relay-hook` OpenCode plugin from
`jakedowns/opencode-helpers`, extended in the fork
`mikethefifth/opencode-helpers` (branch `personal`,
`packages/opencode-relay-hook`). It runs inside OpenCode on the Mac and talks
to APNs directly with your `.p8` key.

- **Config** (`~/.config/opencode/watch-push.json`, or `OPENCODE_APNS_*` env):
  the existing Watch fields plus `phoneToken`, `phoneTopic` (defaults to the
  Watch topic without `.watchkitapp`), `liveActivityStartToken`,
  `liveActivityTokens` (written over RPC) and `serverName`.
- **Alerts**: `permission.asked` and `form.created` go to the Watch (as
  before) and to the phone topic when `phoneToken` is set. The wrist quiet
  window does not mute the phone.
- **Live Activity**: `session.status` (`busy`/`retry`/`idle`), `session.idle`,
  `permission.asked`/`replied` and `form.created`/`replied` update the tracked
  working and needs-you sets and send `update` pushes to every registered
  activity token, `end` when everything is clear, or one push-to-start
  `start` when only `liveActivityStartToken` is known.
- **RPCs** on the same `watch-push` id: `setPhoneToken`, `clearPhoneToken`,
  `setLiveActivity`, `clearLiveActivity`, `testPhone`; `getStatus` also
  reports `hasPhoneToken`, `hasLiveActivityStartToken`, `activities`.
- **App wiring**: when the phone registers its APNs token (or the ActivityKit
  tokens change), `PhoneModel` calls those RPCs on the paired server. The
  Notifications page shows "Ready" and a "Test from Mac" button once the Mac
  has accepted the token.

To use it: point a copy of `packages/opencode-relay-hook` from the fork at the
OpenCode server (plugins are registered by absolute path in
`~/.config/opencode/opencode.json`), put your APNs key path/id/team id, Watch
topic and phone topic in `watch-push.json`, and restart the OpenCode service.
The APNs key must be allowed to push to the watch bundle, the phone bundle
(`com.freddymurrays.ocwatch`) and the Live Activity topic
(`com.freddymurrays.ocwatch.push-type.liveactivity`) — a team-scoped key
covers all three.

## Testing without APNs

- **Local notification**: Notifications → Enable Notifications → Send Test
  Notification. It carries `sessionID` when a session is known.
- **Simulated push**: `xcrun simctl push booted com.freddymurrays.ocwatch
  payload.json` delivers the same payloads to a booted Simulator.
- **Deep link**: `xcrun simctl openurl booted ocwatch://session/ses_123`.
  The Live Activity handoff is `ocwatch://opencode/session/ses_123`.
- **Live Activity tokens**: start an activity (run a session, or
  `OC_DEMO_WIDGETS=1`) and read defaults:
  `phone.liveactivity.startToken` and `phone.liveactivity.activityTokens`.
- There is no mock server checked in; point the app at `opencode serve` or a
  stub of your own (the endpoints it reads are listed in the README).
