# Privacy policy · QuackCode

Last updated: 22 December 2026

QuackCode is an iPhone, iPad and iPhone Duo client for an OpenCode server
that the user runs on their own computer, with optional local-model servers
on the same network. **The app does not collect, send or share personal
data.** There is no account, no advertising, no analytics, no tracking and
no third-party SDK that reports anything.

## What stays on the device

- **Servers and settings.** The addresses, usernames, folders, tabs, colour
  style, language and connection settings you choose are kept in the app's
  preferences on the device. Server passwords and local-model API keys are
  kept in the iOS Keychain, on this device only. The app's preferences are
  local JSON values; they are not sent to us.
- **Local models and local chat.** Saved local endpoints (Ollama, LM Studio,
  llama.cpp or another OpenAI-compatible server), the selected model, local
  conversations (up to 30) and local run records / activity (up to 100) stay
  on the device. A local chat talks only to the endpoint you configured.
- **Harness board, handoff and relay.** The harness board reads the active
  OpenCode server's open chats and your local conversations on the device.
  Handoff history (up to 50 records: labels, status and size, never the
  message body or API keys) and relay rules (targets, enabled state and last
  delivery status) are stored locally. Text you send or relay goes only to
  the target you chose or saved.
- **Chat cache.** The last messages read for a chat are kept in the app's
  caches folder so the conversation appears at once when the app comes back.
  They are not included in a backup.
- **Permissions and notifications.** Pending permission alerts, notification
  toggles and the demo marker are stored locally. Permission, question and
  end-of-turn notifications are local notifications posted by the app. There is
  no push server. The existing background refresh task checks pending
  permissions and reachability on the device; its state is local.
- **Demo.** The built-in demo runs a small sample server inside the app on
  the loopback interface. Its project, chats, local sample model and terminal
  answer are made-up data and never leave the iPhone.

## Connections

The app talks only to the OpenCode server address you enter (on your local
network, over Tailscale or over a VPN), to the local-model endpoints you
configure, to the targets you choose for Send to… or relay rules, and, in
the built-in browser, to the pages you open. Those servers may keep their own
logs under their own policies; QuackCode does not send them anything else.
The app reads the camera to scan a pair QR code, the microphone and speech
recognition for dictation, and uses the system photo picker to read a QR code
from a photo. None of that data is stored or sent anywhere by QuackCode; the
dictated text is placed in the composer for you to review before sending.

## Changes

Any change to this policy will be published in this file. Questions about it
can be sent to Salvador González Gerpe at salgonger1997@gmail.com.
