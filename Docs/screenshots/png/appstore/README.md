# App Store creative assets

Images to upload in App Store Connect as creative assets, for the product page
header and the search results. They follow Apple's creative asset specifications:

| File | Placement | Size (px) | Aspect | Language |
| --- | --- | --- | --- | --- |
| `encabezado.png` | Product page header | 3840 × 1646 | 21:9 | Spanish (primary) |
| `resultados-de-busqueda.png` | Search results | 3840 × 2560 | 3:2 | Spanish (primary) |
| `encabezado-en.png` | Product page header | 3840 × 1646 | 21:9 | English |
| `resultados-de-busqueda-en.png` | Search results | 3840 × 2560 | 3:2 | English |

## Specifications

- PNG, RGB, 8-bit, sRGB, no alpha channel or transparency.
- **Product page header**: fixed 3840 × 1646; art safe area 1646 × 661 at
  (1097, 493).
- **Search results**: 3:2, between 1920 × 1280 and 3840 × 2560; here the maximum
  3840 × 2560, with its art safe area 2168 × 1030 at (836, 765).
- Each safe area is centered in its canvas. All copy and the app icon stay inside
  it; the surrounding phones, network and gradients are auxiliary art that can be
  cropped on other devices and orientations.
- The images are drawn from the app's icon, its real simulator screenshots in
  `Docs/screenshots/png/iphone/` and the copy in `Docs/appstore/`, not App Store
  screen captures. They include no prices, discounts, URLs, other platforms or
  Apple recognitions.

## Uploading

1. In App Store Connect, open the app, then **Asset Library** in the sidebar and
   **+ → Upload Creative Assets**, or open the version page under **Product Page
   Information → Header and Search Results**.
2. Choose the files for the localization on the top right (Spanish or English) and
   drop them into **Header** and **Search Results**.
3. Use **Preview** to check how they appear on iPhone and iPad in both
   orientations. For a version already on the App Store, pick an approved asset in
   **Header** or **Search Results** and click **Publish**.
