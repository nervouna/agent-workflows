# Icon Composer documents (`.icon`)

Reference for the `app-icon-design` workflow: what an `.icon` contains, how its appearances behave, and how to render, check and wire it into an app.

Verified with Xcode 27 (ictool 27.1) on iOS renditions. Icon Composer ships inside Xcode, and so does its command-line renderer `ictool`; both are macOS only.

## The document

An `.icon` is a folder:

```
AppIcon.icon/
  icon.json
  Assets/          # the layer images: SVG or PNG, drawn on a 1024×1024 canvas
```

icon.json lists `groups` front to back (the first group is on top). Each group holds `layers`, also front to back, and carries the group's `shadow` (`{"kind": "neutral" | "layer-color" | "none", "opacity": 0.5}`), `translucency` (`{"enabled": bool, "value": 0–1}`) and `specular` (bool). Each layer has `name`, `image-name` and `glass` (bool), plus optional overrides such as `fill` and `opacity`. The background is the top-level `fill`:

- `{"solid": "extended-srgb:r,g,b,a"}`;
- `{"automatic-gradient": "extended-srgb:..."}`, a gradient Icon Composer derives from one colour;
- `{"linear-gradient": ["extended-srgb:...", "extended-srgb:..."], "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}`.

`"supported-platforms": {"squares": "shared"}` covers iPhone, iPad and Mac. Add `"circles": ["watchOS"]` for the watch.

## Appearances

There are three appearance names: `light` (the default), `dark` and `tinted`. `tinted` covers both the clear and the tinted home-screen styles. Any property can vary by appearance through a `<key>-specializations` list that replaces the plain key:

```json
"fill-specializations": [
  { "value": { "solid": "extended-srgb:0.48627,0.02353,0.10196,1.00000" } },
  { "appearance": "dark", "value": { "solid": "extended-srgb:0.24000,0.01500,0.05500,1.00000" } }
]
```

Found by testing:
- `image-name-specializations` is ignored unless the list also has the default entry (no `appearance`), used in place of `image-name`. `fill-specializations` works with only the dark entry.
- In `dark`, Icon Composer tints white layers with the fill colour by default: a white shirt on a red icon turns red. Keep a layer white with a layer-level `fill-specializations` entry for `dark`.
- `"hidden-specializations": [{"appearance": "tinted", "value": true}]` drops a layer from the clear and tinted styles. Use it for a background image plate, so the system tints only the subject over the fill.
- The renderer lays a soft light over the fill, so a solid or gradient fill comes out lighter and greyer than its input. To match a reference colour exactly, put the background in as an image layer with `glass: false`, and hide it in `tinted`.

## Flat layers or rendered layers

- **Flat vector layers with `glass: true`** are the native style. The system draws the glass, highlights and shadows, and every appearance comes out right. The look stays restrained, though: a rendered concept with rich glass, satin or bright rim light loses that character when it is redrawn this way.
- **Rendered image layers with `glass: false`** keep the artwork's own rendering. Cut the subject out as a transparent PNG; un-mix the background colour from the edge pixels, or it leaves a fringe. Put the background in as its own plate, with a darker plate for `dark` and the plate hidden in `tinted`.

When the user approved a rendered concept, don't flatten it on your own: show a render of the flat version first. The user once rejected a flattened icon on sight because it lost the concept's look.

## Render and check

`bin/icon-render <doc.icon> <out-dir> [size]` (in this skill's folder) writes the six iOS renditions as `<out-dir>/<Rendition>.png`: `Default`, `Dark`, `ClearLight`, `ClearDark`, `TintedLight` and `TintedDark`. It then checks the document with `actool` and exits non-zero on any warning or error. ictool can also render one rendition directly:

```bash
"$(dirname "$(xcode-select -p)")/Applications/Icon Composer.app/Contents/Executables/ictool" AppIcon.icon --export-image --output-file out.png --platform iOS --rendition TintedDark --width 1024 --height 1024 --scale 1 [--tint-color 0.25 --tint-strength 0.75]
```

Before showing a candidate, judge it at home-screen sizes: a contact sheet of each rendition at 120, 60 and 29 px, on light and dark wallpapers. Detail that vanishes at 29 px doesn't matter.

## Wiring it into an app

- Put `AppIcon.icon` among the app target's sources and set `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`.
- XcodeGen (2.46) picks a `.icon` up from a source folder as a resource (`wrapper.icon`); only the build setting needs adding.
- After a build, `xcrun assetutil --info <App>.app/Assets.car` lists the icon's `UIAppearanceLight`, `UIAppearanceDark` and `ISAppearanceTintable` variants, and the app's Info.plist names the icon under `CFBundleIcons`.
- To see it on a home screen: boot a simulator (inside `simq run` when the machine queues simulator runs), `xcrun simctl install <udid> <App>.app`, then `xcrun simctl io <udid> screenshot <file>`.
