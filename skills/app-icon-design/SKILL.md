---
name: app-icon-design
description: Design, make and integrate platform app icons at the requested stage, especially macOS/iOS icons finished as Apple Icon Composer documents (`.icon`, the layered Liquid Glass icons of iOS/macOS 26 and later). Use when asked to design an app icon, generate icon concepts, choose icon style or subject, prepare 1024 square artwork, create or edit an `.icon`, `AppIcon.icon` or icon.json (layers, dark, clear and tinted appearances), render or check it with ictool and actool, avoid manual rounded-corner masking, export review PNGs, or wire icons into Xcode, XcodeGen or app bundles; also for 做图标、App 图标、改图标、Icon Composer、Liquid Glass 图标、深色/染色图标. Not for in-app SF Symbols.
---

# App Icon Design

Use this skill to turn an app icon request into a reusable design and production workflow.

Identify the current deliverable: concept exploration, production assets, or project
integration. Enter at the required stage and run only applicable steps. Reuse any direction
already specified or accepted by the user; honor delegated design choices and existing
authorization. Stop when the requested deliverable meets its applicable checks below.

## Workflow

1. Clarify the product signal.
   - Identify the app name, category, primary object/metaphor, target platform, and desired tone.
   - Ask only for missing decisions that materially affect visual direction.
   - Prefer concrete visual anchors over abstract brand adjectives.

2. Explore style when needed.
   - Generate alternatives when requested or needed to resolve a material visual choice. Otherwise reuse the established direction.
   - Vary subject treatment, material, perspective, background, and accent color.
   - Present options as style candidates, not production-ready assets.
   - Judge concepts in likely real contexts: Dock, Finder, Launchpad, Home Screen, or app store listings when relevant.

3. Resolve the direction for production.
   - Proceed with the specified or accepted direction. Ask about remaining material choices only when the user has not delegated them.
   - Resolve scale, whitespace, contrast, recognizability at small sizes, and whether the icon reads beside system icons.
   - If the icon looks too large beside system icons, adjust subject scale and padding rather than corner radius.

4. Prepare production inputs when applicable.
   - Output square artwork at 1024 x 1024 px for macOS, iOS, and iPadOS unless the target platform requires another size.
   - Do not bake in macOS/iOS rounded corners for Icon Composer or asset catalog inputs.
   - Use full square canvas artwork with appropriate edge-safe padding.
   - Use transparent layers only when intentionally creating layered artwork; for a flattened icon input, prefer an opaque square image.
   - Keep source inputs named clearly, such as `app-icon-input-1024.png`.

5. Build the Icon Composer document for Apple app icons when applicable.
   - Read [references/icon-composer.md](references/icon-composer.md) before creating or changing an `.icon`: the bundle and its `icon.json`, appearance specializations and their gotchas, flat vector layers versus rendered image layers, rendering, checking and wiring.
   - An `.icon` is a folder with `icon.json` and its layer images, so write and edit it directly. The Icon Composer app (Xcode > Open Developer Tool > Icon Composer) is optional, for previewing and fine-tuning; drive it only with GUI automation the agent actually has, and otherwise give the user exact Icon Composer steps instead of claiming a GUI step happened.
   - Render every appearance with `bin/icon-render <doc.icon> <out-dir>` (Xcode's `ictool`, macOS only; it renders existing documents and does not create them), which also checks that `actool` compiles the document. Judge the renders at home-screen sizes.
   - Keep rendered bitmap artwork as image layers with `glass: false`, so Icon Composer effects do not recolor or distort it; when the user approved a rendered concept, show a render of any flattened version before switching to it.
   - Save the `.icon` document as the editable source of truth.
   - Export static PNGs only for review, handoff, or custom build pipelines that cannot consume `.icon`.

6. Avoid double masking.
   - Do not feed a rounded-corner PNG into a pipeline that will apply system masking again.
   - If a static exported PNG already contains a mask, treat it as a final rendered asset for contexts that expect alpha, not as a new source image for another masked pipeline.
   - When using Xcode asset catalogs or Icon Composer directly, prefer unmasked square sources.

7. Integrate when authorized, based on project shape.
   - For Xcode projects that support Icon Composer, add the `.icon` file to the project and configure the target to use it (the reference's wiring section covers Xcode, XcodeGen and checking the built app).
   - For projects using asset catalogs, provide the required unmasked square app icon assets.
   - For custom macOS `.app` bundling, generate `.icns` from the chosen production source and ensure `Info.plist` points to it with `CFBundleIconFile`.
   - Add a build or packaging check when feasible so app bundles do not silently lose their icon.

## Apple-Specific Guidance

For Apple platform icons, verify current guidance from official Apple sources when exact behavior matters:

- https://developer.apple.com/design/human-interface-guidelines/app-icons
- https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer
- https://developer.apple.com/design/resources/

Use Apple templates or Icon Composer previews for shape, scale, and platform fit. Do not manually approximate the system corner radius unless the target output explicitly requires a pre-rendered static icon and no later system masking will occur.

## Output Checklist

Before declaring the requested deliverable complete, verify only its applicable checks:

- For concept exploration, deliver the requested style candidates and explain their tradeoffs; production approval and assets are not required.
- For production, the visual direction matches the user's request, prior approval, or delegated choice.
- Any production input meets the target platform's required dimensions and is square and unmasked when intended for Icon Composer or system masking.
- Production artwork has been reviewed at realistic small sizes and beside neighboring system/app icons.
- The `.icon` source file is saved when Icon Composer is used for production, and `bin/icon-render` renders every appearance and reports no `actool` problems.
- Any exported PNG or `.icns` has a clear role and is not being reused in a way that causes double masking.
- The app build or packaging path has been verified when the task includes integration.
