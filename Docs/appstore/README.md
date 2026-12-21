# App Store publication

App Store Connect copy and references for publishing QuackCode, in Spanish
(primary) and English (localization).

- [`encabezado.md`](encabezado.md): the product page header — app name,
  subtitle, promotional text, description and category — with the character
  limits App Store Connect enforces.
- [`resultados-de-busqueda.md`](resultados-de-busqueda.md): what the App Store
  search results show (icon, name, subtitle, developer), the keyword list and
  the search terms the copy is built around.
- [`notas-de-revision.md`](notas-de-revision.md): the App Review notes for
  App Store Connect — what the built-in demo is, how to test every feature
  with no computer, the permissions and their reason, the reply for Guideline
  5.6 — in English with a Spanish translation.
- [`../../PRIVACY.md`](../../PRIVACY.md): the privacy policy (no data is
  collected; no account, ads, analytics or tracking).

## Limits

| Field | Limit | Spanish | English |
| --- | --- | --- | --- |
| App name | 30 | 9 | 9 |
| Subtitle | 30 | 28 | 26 |
| Promotional text | 170 | 141 | 129 |
| Keywords | 100 | 93 | 78 |
| Description | 4000 | see file | see file |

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
  localization optional).
- Category: Developer Tools.
- Support URL and marketing URL: the repository is
  `https://github.com/Salva5297/QuackCode`; confirm it is reachable without an
  account or replace it with your own page.
- Privacy policy URL (required to submit):
  `https://github.com/Salva5297/QuackCode/blob/main/PRIVACY.md`.
- App Review notes: paste the English text of
  [`notas-de-revision.md`](notas-de-revision.md) in App Review Information.
  For Guideline 5.6 it starts with what changed (the built-in demo on the
  first screen) and how to test every feature with no computer.
- Privacy and age rating questionnaires are answered in App Store Connect. The
  app has a built-in web browser, which its age rating questionnaire counts as
  unrestricted web access; the final rating is the one App Store Connect assigns.
- Version 1.0 and its "What's new" text are in
  [`encabezado.md`](encabezado.md).
