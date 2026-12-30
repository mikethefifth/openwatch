# CarPlay (voice-based conversational)

OpenWatch's CarPlay experience lets you drive an OpenCode session by voice:
pick a working session, say what the agent should do next, hear the reply,
and keep going without touching the phone.

## What Apple requires

CarPlay apps need a managed entitlement that Apple grants per developer
account after reviewing a request:

| | |
| --- | --- |
| Category | **Voice-based conversational** (iOS 26.4+) |
| Entitlement key | `com.apple.developer.carplay-voice-based-conversation` |
| Request at | https://developer.apple.com/carplay → Contact Us / request an entitlement |
| Must accept | the CarPlay Entitlement Addendum |

Nothing in the app can turn this on by itself. Until it is granted, device and
TestFlight builds cannot show up in CarPlay. The CarPlay Simulator accepts a
**simulated** entitlement in a Simulator build (no approval needed), which is
what `App/OCWatchPhone-CarPlay.entitlements` is for.

Suggested request wording:

> OpenWatch is a personal companion app for OpenCode, a coding agent that runs
> on the user's own computer. The CarPlay experience is voice-first: it
> announces which running coding session it will message, listens for a short
> dictated instruction through the vehicle microphone, sends it to that
> session, speaks the agent's reply, and then listens for a follow-up. The only
> visuals are a voice-control state screen (idle, listening, thinking,
> speaking) with Talk and Sessions action buttons. No text entry, no accounts,
> no browsing, no media. It uses `CPVoiceControlTemplate` and
> `CPListTemplate` only.

## How the project is wired

- **`App/CarPlay/CarPlaySceneDelegate.swift`** — instantiated from
  `App/Info.plist` under `CPTemplateApplicationSceneSessionRoleApplication`.
- **`App/CarPlay/CarPlayVoiceController.swift`** — the conversational flow:
  - Root template is `CPVoiceControlTemplate` with four
    `CPVoiceControlState`s: `idle`, `listening`, `thinking`, `speaking`.
  - On connect it refreshes sessions (`SnapshotService.load`), picks the first
    working session and speaks: "Working on <title>. What should I tell it?"
  - Listening uses `CarPlayVoiceEngine` (Speech + AVAudioEngine, ~1.6 s silence
    ends the turn, 20 s ceiling). The transcript is sent with
    `OpenCodeAPI.prompt(sessionID:text:)`; the controller polls messages until
    the agent writes a new reply and the run settles, then speaks it (trimmed
    to 420 characters) and listens again.
  - Voice commands: "stop" interrupts the current session; "next session"
    cycles working sessions; "sessions" opens a `CPListTemplate` of recent
    sessions; "status" reads the last reply. Anything else is a prompt.
  - iOS 26.4+ action buttons: **Talk** (restart listening) and **Sessions**
    (open the list). See `PhoneShared/OpenWatchDesign.swift` for the design
    tokens that apply when a surface is rebuilt in SwiftUI.
- **`App/CarPlay/CarPlayVoiceEngine.swift`** — TTS (`AVSpeechSynthesizer`) and
  STT (`SFSpeechRecognizer` on-device/online as available) on an
  `.playAndRecord` `AVAudioSession`, so CarPlay routes the car's microphone and
  speakers. Permission prompts are the standard system ones; Info.plist carries
  `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription`.
- **`App/Info.plist`** — now explicit (generated from `project.yml`'s `info:`
  block) because the CarPlay scene must be declared there.
- **Entitlements**:
  - Simulator builds use `App/OCWatchPhone-CarPlay.entitlements` (app group +
    `com.apple.developer.carplay-voice-based-conversation`) via
    `CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]`.
  - Device builds use `App/OCWatchPhone.entitlements` (app group only) until
    Apple grants the entitlement.

## After Apple grants the entitlement

1. In the Apple Developer portal, open the App ID for `com.freddymurrays.ocwatch`
   → Capabilities → enable the CarPlay capability; regenerate the provisioning
   profile (automatic signing does this once the capability exists).
2. Add the key to `App/OCWatchPhone.entitlements`:

   ```xml
   <key>com.apple.developer.carplay-voice-based-conversation</key>
   <true/>
   ```

   and remove the simulator-only override in `project.yml` (or point both SDKs
   at the same file).
3. Set `DEVELOPMENT_TEAM` in `project.yml`, regenerate, build to a device, and
   connect to CarPlay.

## Testing without approval (Simulator)

1. Install **Additional Tools for Xcode** (Apple Developer Downloads) for the
   CarPlay Simulator, and open it.
2. Build and install the phone app on a Simulator
   (`xcodegen generate && xcodebuild … -scheme OCWatchPhone`), open the
   CarPlay Simulator, and choose that simulator. OpenWatch should appear on
   the CarPlay Home screen because the Simulator build carries the simulated
   entitlement.
3. Pair a server first (the CarPlay flow needs a stored `ServerConfig`) and
   have at least one session running.

Not yet exercised on hardware: the audio session, speech permissions and
template presentation were verified by compiling against the iOS 27.3 SDK for
both Simulator and device; the flow has not been run inside CarPlay because
the CarPlay Simulator is not installed on this Mac.
