# App Store publication

App Store Connect copy and references for publishing QuackCode, in Spanish
(primary) and English (localization).

- [`encabezado.md`](encabezado.md): the product page header — app name,
  subtitle, promotional text, description, What's New and category — with the
  character limits App Store Connect enforces.
- [`resultados-de-busqueda.md`](resultados-de-busqueda.md): what the App Store
  search results show (icon, name, subtitle, developer), the keyword list and
  the search terms the copy is built around.
- [`notas-de-revision.md`](notas-de-revision.md): the App Review notes for
  App Store Connect — what the built-in demo is, how to test the current
  feature set with no computer, the permissions and their reason, the reply
  for Guideline 5.6 — in English with a Spanish translation.
- [`review-audit.md`](review-audit.md): the external App Store review skill
  record, scanner command/output, findings triage, export-compliance notes and
  the manual/Xcode/App Store Connect checklist.
- [`../../PRIVACY.md`](../../PRIVACY.md): the privacy policy (no data is
  collected; no account, ads, analytics or tracking).

## Limits

Actual character counts in `encabezado.md` and `resultados-de-busqueda.md`;
the tables and fenced copy are checked by the Linux source tests.

| Field | Limit | Spanish | English |
| --- | --- | --- | --- |
| App name | 30 | 9 | 9 |
| Subtitle | 30 | 28 | 26 |
| Promotional text | 170 | 164 | 144 |
| Keywords | 100 | 88 | 85 |
| Description | 4000 | 2609 | 2459 |
| What's New | 4000 | 575 | 521 |

## Screenshots

The real captures in `Docs/screenshots/png/` are the source for the App Store
screenshots:

| Folder | Device | Size (px) | Screens |
| --- | --- | --- | --- |
| `iphone/` | iPhone 18 Pro (Dynamic Island, 6.3-inch medium screen) | 1206 × 2622 | `chat.png`, `viewer.png` |
| `ipad/` | iPad Pro 13-inch (M5), landscape | 2752 × 2064 | `chat.png`, `viewer.png` |
| `iphone-duo-open/` | iPhone Duo, open (inner display) | 2853 × 2007 | `chat.png`, `viewer.png` |
| `iphone-duo-closed/` | iPhone Duo, closed (outer display) | 1398 × 2034 | `chat.png`, `viewer.png` |

The iPhone set is captured on the 6.3-inch iPhone with the Dynamic Island, not
on the 6.9-inch Max. App Store Connect lists the required size for each
screenshot slot when uploading; the PNGs here are the devices' native sizes, so
if a slot asks for another size, resize them before uploading.

## Creative assets

The product page header and search results images for App Store Connect live in
[`Docs/screenshots/png/appstore/`](../screenshots/png/appstore/README.md):
3840 × 1646 (21:9) for the header and 3840 × 2560 (3:2) for search results,
in Spanish and English, PNG with no alpha channel.

## Before submitting

- Bundle id: `com.salva.QuackCode` (primary language Spanish; English
  localization optional). Version 1.0 (1).
- Category: Developer Tools.
- Support URL and marketing URL: the repository is
  `https://github.com/Salva5297/QuackCode`; confirm it is reachable without an
  account or replace it with your own page.
- Privacy policy URL (required to submit):
  `https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md`.
- App Review notes: paste the English text of
  [`notas-de-revision.md`](notas-de-revision.md) in App Review Information.
  For Guideline 5.6 it starts with what changed (the built-in demo on the
  first screen) and how to test every demo-verifiable feature with no computer.
- Privacy and age rating questionnaires are answered in App Store Connect. The
  app has a built-in web browser, which its age rating questionnaire counts as
  unrestricted web access; the final rating is the one App Store Connect assigns.
  Answer the newer fields (`datingAndRelationships`, `sharedLocation`,
  `socialMedia`, `messagingAndChat`, `userGeneratedContent`, `advertising`) and
  set **demo account = false** (no login).
- Version 1.0 and its "What's new" text are in
  [`encabezado.md`](encabezado.md).

## Manual / Xcode / App Store Connect boundary

Source tests and the external preflight scanner verify only in-repo source,
plists, privacy manifest, metadata copy, review notes and audit evidence. The
macOS re-audit of 2026-12-27 built the simulator app with Xcode 27.2, ran the
preflight with `--app-bundle` and OCR over the device captures, and removed the
unused `group.com.salva.QuackCode.shared` App Group entitlement (`ENT_USE`).
Still **manual / unverified** and to be done by the owner with Xcode and App
Store Connect: signed device build and provisioning, `codesign` entitlements on
the signed build, iPad testing and screenshots, iPhone Duo screenshots from
April 2027, App Store Connect metadata/URLs/App Privacy answers/age rating/
build attachment/export compliance, `asc --asc-app` metadata checks, and the
manual VoiceOver/tap-target/UI audit. See [`review-audit.md`](review-audit.md)
for the complete list and scanner limitations.
