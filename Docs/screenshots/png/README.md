# Screenshots

Real captures of QuackCode running in the simulator, connected to a local
OpenCode v2 server with demo data. Each folder holds the screens for one
device format:

| Folder | Device | Screen | Size (px) |
| --- | --- | --- | --- |
| `iphone/` | iPhone 18 Pro (Dynamic Island, 6.3-inch) | main | 1206 × 2622 |
| `ipad/` | iPad Pro 13-inch (M5), landscape | main | 2752 × 2064 |
| `iphone-duo-open/` | iPhone Duo, open (inner display) | primary | 2853 × 2007 |
| `iphone-duo-closed/` | iPhone Duo, closed (outer display) | primary | 1398 × 2034 |

Each folder has the same two screens:

- `chat.png`: a finished turn in the agent chat, with the tool step, the answer
  with its Markdown code block and the composer.
- `viewer.png`: the file viewer with the syntax-highlighted source and its
  header.

On iPad in landscape and the closed iPhone Duo the app fits the wide format
with the two tabs in the strip; on the open iPhone Duo the inner display shows
the active tab alone. The status bar is set to 9:41 for the captures.

`appstore/` holds the creative assets for App Store Connect's product page
header and search results, in Spanish and English, not device captures: see
[appstore/README.md](appstore/README.md).
