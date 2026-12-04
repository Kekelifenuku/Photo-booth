# Photo Booth App Store Creative Assets

Three creative directions for review, built from ImageGen backgrounds, the app's existing icon, and authentic screenshots from the current app.

## Directions

1. **Benefit-focused — “Good nights, kept close.”** Shows the real live camera screen and frames the app as a way to keep a shared moment.
2. **Premium product-focused — “Your pocket photo booth.”** Shows the real themed-strip editor and its filter/style controls.
3. **Problem to solution — “More than another selfie.”** Shows the completed four-frame strip with its real save/share controls.

## Export placements

Each direction folder contains:

- `Search-Results-3840x2560.png` — 3840 × 2560
- `Product-Page-Header-3840x1646.png` — 3840 × 1646
- `Universal-5244x2950.png` — 5244 × 2950
- `Generated-Background.png` — original ImageGen background used for the compositions

The final artwork is PNG, RGB, and has no transparency. The principal artwork is positioned within Apple's placement-specific central art safe area. Final crops should still be reviewed in App Store Connect before upload.

## Previews

- `Previews/Search-Results-Preview-Board.png`
- `Previews/Product-Page-Preview-Board.png`

The boards are illustrative mockups, not App Store Connect screenshots. They contain no fabricated ratings or reviews.

## Reproduction

`_working/compose_creatives.py` deterministically combines the generated backgrounds, actual app assets, and exact copy. Run it with Pillow installed to recreate the full set; use `--previews-only` to regenerate the mockup boards.

## Reference

Apple's [Creative assets specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications) describe placement dimensions, central art safe areas, supported formats, and the requirement to use opaque images.
