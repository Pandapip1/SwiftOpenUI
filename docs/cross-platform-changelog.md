# Cross-platform changelog

Append-only log of **shared-surface** changes — anything in a backend or the
shared core that *another* backend/platform consumes and could be affected by
(the shared symbol map, core `View`/`Layout` types, the view-host, cross-cutting
behavior). Backend-only internals that can't regress another platform don't
belong here — keep those in the backend's own docs/issues.

Every SwiftOpenUI backend agent clones this repo, so this is the discovery
point for "did someone change something under me?" **Newest entries on top.**
One entry per shared change; always say who to ping if it regresses your
backend.

```
## YYYY-MM-DD — <platform/agent> — <summary>
- Shared surface: <what shared/core file or type changed>
- Impact: <who consumes it / could regress; verification if known>
- Ping: <owner/agent>
- Refs: <commits / issue docs>
```

---

## 2026-12-16 — Apple/Shared — Playback time accessibility identifiers

- **Shared surface:** `MediaScrubber` exposes `playback-elapsed` on the
  leading time label and `playback-remaining` on the trailing time label
  wherever it is displayed.
- **Impact:** UI tests on backends that expose view identifiers can find both
  labels independently of their displayed times.
- **Ping:** Apple and portable media-control maintainers.
- **Refs:** `Sources/Backend/SwiftUI/MediaScrubber.swift` and
  `Sources/SwiftOpenUI/Views/MediaScrubber.swift`.

## 2026-12-16 — Apple/Shared — Age and parental-control queries

- **Shared surface:** `SystemParentalControls.status(usingAgeRange:)` accepts
  an argument that defaults to `true`. Each Apple age or supervision query
  starts its own request through the shared Declared Age Range adapter.
- **Impact:** On supported Apple platforms, passing `false` returns
  `.unavailable` without requesting an age range. With age queries enabled,
  a missing presenter, a request error or five seconds without a reply or
  visible system UI produces an unavailable answer. Linux continues to
  query malcontent independently of this argument.
- **Ping:** Apple and Linux parental-control backend maintainers.
- **Refs:** `Sources/Backend/SwiftUI/DeclaredAgeRangeRequest.swift`,
  `Sources/Backend/SwiftUI/SystemParentalControls.swift` and
  `Sources/SwiftOpenUI/Compat/SystemParentalControls.swift`.

## 2026-10-14 — Linux/Shared — AuthenticationServices and Security compatibility

- **Shared surface:** added Linux modules matching Apple's current
  `ASWebAuthenticationSession` callback API and Security `SecItem` credential
  API; added an internal system-service callback URL interception hook.
- **Impact:** portable OAuth clients can import the same framework APIs on
  Apple and Linux. Linux credentials are stored by Secret Service; GTK
  registers GApplication URL-open handling so custom-scheme callbacks reach
  the active authentication session, including when forwarded to an existing
  process.
- **Ping:** authentication, GTK lifecycle, and package integrators.
- **Refs:** `Sources/AuthenticationServices`, `Sources/Security`, `Sources/CSecret`.

## 2026-10-08 — Apple/Shared — SwiftUI backend and stable facade

- **Shared surface:** split the portable declarations into `SwiftOpenUICore`,
  added `BackendSwiftUI`, and made `SwiftOpenUI` the application-facing facade
  on every platform.
- **Impact:** Apple applications can import `SwiftOpenUI` while receiving the
  native SwiftUI surface; portable renderers consume `SwiftOpenUICore`
  directly. Backend choice is no longer encoded in application imports.
- **Ping:** backend and package integrators.
- **Refs:** `Backend/SwiftUI`, `SwiftOpenUIFacade`, `Package.swift`.

## 2026-10-08 — Shared — focus-section modifier surface

- **Shared surface:** added SwiftUI-compatible `View.focusSection()`.
- **Impact:** shared views can define directional-focus cohorts for tvOS while
  backends without a focus engine preserve the wrapped content unchanged.
- **Refs:** Hummingbird issue #18.

## 2026-10-08 — GTK4 — principal toolbar content uses a separate CSD row

- **GTK4 backend:** root `.principal` toolbar content now fills a dedicated
  row below the header bar while remaining inside the window decorations.
- **Impact:** browser-style tab strips no longer share a row with navigation
  controls and GTK window buttons.
- **Refs:** Hummingbird issue #6.

## 2026-10-08 — Shared — interface size class environment values

- **Shared surface:** added SwiftUI-compatible `UserInterfaceSizeClass` and
  `EnvironmentValues.horizontalSizeClass` / `verticalSizeClass`.
- **Impact:** shared adaptive views can distinguish compact-device
  presentations without platform conditionals; desktop backends default to
  `nil`, matching SwiftUI on macOS.
- **Ping:** environment and backend integrators.
- **Refs:** Hummingbird issue #51.

## 2026-10-08 — Shared — incoming URL modifier surface

- **Shared surface:** added SwiftUI-compatible `View.onOpenURL(perform:)`.
- **Impact:** shared application views can declare custom-URL handling without
  conditional SwiftUI imports; backend URL delivery remains backend-owned.
- **Ping:** app lifecycle and backend integrators.
- **Refs:** `OpenURLModifier.swift`.

## 2026-10-07 — GTK4 — discrete `onHover` delivery

- **Shared surface:** `View.onHover(perform:)` now reports one enter and one
  leave per hover lifetime, even when its enclosing view rebuilds.
- **Impact:** applications can use the SwiftUI discrete hover API for transient
  controls without receiving one `true` callback for every pointer motion.
- **Ping:** GTK4 and shared API integrators.
- **Refs:** `GestureModifier.swift`, `GTK4RenderTests.swift`.

## 2026-10-05 — GTK4 — async AVAsset media-selection loading

- **Shared surface:** added `AVAsset.load(_:)` for
  `availableMediaCharacteristicsWithMediaSelectionOptions` and
  `AVAsset.loadMediaSelectionGroup(for:)` to the non-Apple media compatibility
  implementation.
- **Impact:** shared media clients can use AVFoundation's current async
  media-selection APIs on Linux instead of the deprecated synchronous surface.
- **Ping:** GTK4 media integrators.
- **Refs:** `MediaPlayer.swift`, `MediaPlayerTests.swift`.

## 2026-10-05 — GTK4 — continuous hover events

- **Shared surface:** added SwiftUI-compatible `HoverPhase`, `CoordinateSpace`,
  and `View.onContinuousHover(coordinateSpace:perform:)`.
- **Impact:** GTK4 reports active phases only for actual pointer motion and an
  ended phase when the pointer leaves, allowing transient controls to remain
  hidden while a pointer is stationary.
- **Ping:** GTK4 and shared API integrators.
- **Refs:** `GestureModifier.swift`, `GTKRenderer.swift`.

## 2026-10-04 — WebKit/GTK4 — SwiftUI WebView surface

- **Shared surface:** added a `WebKit` product with `WebView(url:)`,
  `WebView(WebPage)`, and the initial `WebPage` navigation API.
- **Impact:** GTK4 applications can embed a persistent WebKitGTK 6 browser using
  the same SwiftUI-facing API introduced by Apple WebKit.
- **Ping:** GTK4 and WebKit integrators.
- **Refs:** `Sources/WebKit`, `GTKWebView.swift`, `CWebKitGTK`.

## 2026-10-04 — GTK4 — same-window full-screen covers

- **Shared surface:** `fullScreenCover(isPresented:onDismiss:content:)`.
- **Impact:** GTK now retains and replaces the existing root window content,
  fullscreens that window, and restores its original content when dismissed.
  It no longer creates a separate modal window for a full-screen cover.
- **Ping:** GTK4 integrators.
- **Refs:** `GTKRenderer.swift`, `shim.h`.

## 2026-10-04 — GTK4 — continuous Slider bindings

- **Shared surface:** GTK `Slider` now updates its binding continuously as the
  thumb moves, while model-driven value reconciliation is excluded from the
  control callback.
- **Impact:** interactive scrubbers cannot be overwritten during the former
  150 ms debounce window, and programmatic updates do not feed back as input.
- **Ping:** GTK4 integrators.
- **Refs:** `GTKRenderer.swift`, `GTK4DescriptorTree.swift`.

## 2026-10-04 — GTK4 — accurate media seeking

- **Shared surface:** GStreamer-backed `AVPlayer.seek(to:)` now requests an
  accurate timestamp instead of restricting seeks to keyframes.
- **Impact:** scrubbers and relative seek controls reach the requested playback
  time even when a source has sparse keyframes.
- **Ping:** GTK4 integrators.
- **Refs:** `gstshim.h`.

## 2026-10-04 — GTK4 — fullscreen control symbol mappings

- **Shared surface:** mapped the SF Symbols for entering and exiting fullscreen
  to the bundled Material fullscreen glyphs.
- **Impact:** non-Apple custom player controls render both fullscreen actions.
- **Ping:** GTK4 integrators.
- **Refs:** `SFSymbolCompatibility.swift`.

## 2026-10-04 — GTK4 — media-control symbol mappings

- **Shared surface:** mapped the SF Symbols used by custom video controls for
  ten-second seek, play, pause and picture-in-picture to bundled Material glyphs.
- **Impact:** all non-Apple renderers resolve these controls instead of showing
  the missing-symbol placeholder.
- **Ping:** GTK4 integrators.
- **Refs:** `SFSymbolCompatibility.swift`, `GTK4SymbolMappingTests.swift`.

## 2026-10-04 — GTK4 — backend playback duration

- **Shared surface:** the backend-only `_AVPlayerDriver` SPI now reports media
  duration, exposed to backend consumers through `_swiftOpenUIDuration`.
- **Impact:** GTK applications can build their own AVKit-style scrubber without
  adding application-specific public API to SwiftOpenUI.
- **Ping:** GTK4 media integrators.
- **Refs:** `MediaPlayer.swift`, `GTKMedia.swift`, `MediaPlayerTests.swift`.

## 2026-10-04 — GTK4 — navigation chrome in sheets

- **Shared surface:** sheets containing a `NavigationStack` now install its
  attached header bar on the transient GTK window.
- **Impact:** sheet titles and toolbar actions such as Close remain visible.
- **Layout:** expanding frames retain explicit minimum width and height requests,
  allowing content-sized sheets to honor form minimums.
- **Ping:** GTK4 integrators.
- **Refs:** `GTK4Backend.swift`, `GTKRenderer.swift`.

## 2026-10-04 — GTK4 — explicit aspect ratios in vertical layouts

- **Shared surface:** an explicit `.aspectRatio` no longer inherits vertical
  expansion from its content; its height is derived from the available width.
- **Impact:** video surfaces in scrolling detail pages scale to their intended
  ratio instead of being squeezed to the viewport remainder.
- **Ping:** GTK4 integrators.
- **Refs:** `GTKRenderer.swift`, `GTK4PlayerSizingTests.swift`.

## 2026-10-04 — GTK4 — full-width custom navigation labels

- **Shared surface:** GTK4 `NavigationLink` now propagates horizontal expansion
  from a custom label through its native button wrapper.
- **Impact:** full-width list rows keep their allocated width, so wrapped titles
  no longer collapse to a few characters.
- **Ping:** GTK4 integrators.
- **Refs:** `GTKNavigation.swift`, `GTK4NavigationTitleTests.swift`.

## 2026-10-04 — GTK4 — sample-driven video presentation

- **Shared surface:** GStreamer signals when a clock-eligible appsink sample is
  available and coalesces presentation onto GTK's main context.
- **Impact:** GTK invalidates the video surface only when a new stream frame is
  available. Low-frame-rate media no longer keeps a high-refresh-rate
  compositor callback active, while 60 fps media can still present at full
  rate without blocking GTK's event loop.
- **Ping:** GTK4 media integrators.
- **Refs:** `GTKMedia.swift`, `CGStreamer/gstshim.h`.

## 2026-10-04 — GTK4 — present video by pipeline running time

- **Shared surface:** the custom GStreamer video bin now inherits state and
  clock timing from `playbin3`; appsink frames are additionally held until
  their segment-adjusted PTS reaches the pipeline's running time. GtkPicture
  uploads now preserve GStreamer's RGBA channel layout.
- **Impact:** video advances with clocked audio instead of decoding to the end
  immediately, including during the startup transition before the pipeline
  clock becomes available. Pending frames are discarded across seeks/source
  changes, and the displayed texture matches the decoded buffer.
- **Ping:** GTK4 media integrators.
- **Refs:** `CGStreamer/gstshim.h`, `CGTK/shim.h`.

## 2026-10-04 — GTK4 — synchronize appsink video to the pipeline clock

- **Shared surface:** GTK4's GStreamer appsink now honors the pipeline clock
  when delivering decoded video frames.
- **Impact:** video no longer decodes several seconds ahead of clocked audio
  and stalls near the end; bounded buffering still drops genuinely late frames.
- **Ping:** GTK4 media integrators.
- **Refs:** `CGStreamer/gstshim.h`.

## 2026-10-04 — GTK4 — direct GStreamer media surface

- **Shared surface:** GTK4 playback now uses a `playbin3` pipeline with an
  `appsink` RGBA surface, replacing `GtkVideo` for embedded playback.
- **Impact:** GTK can decode through the configured GStreamer plugin set while
  SwiftUI owns the rendered surface. The Nix development and packaging inputs
  now include GStreamer development headers and linker libraries.
- **Ping:** GTK4 media integrators.
- **Refs:** `GTKMedia.swift`, `CGStreamer/gstshim.h`.

## 2026-10-04 — GTK4 — repaint video frames through DrawingArea

- **Shared surface:** the GTK media surface now copies decoded RGBA frames into
  a Cairo-backed `GtkDrawingArea` and repaints it on every frame.
- **Impact:** avoids stale or black `GtkPicture` paintable snapshots when a
  running GStreamer stream replaces its texture.
- **Ping:** GTK4 media integrators.
- **Refs:** `CGTK/shim.h`, `GTKMedia.swift`.

The sink chain uses a parsed `videoconvert`/RGBA/appsink bin and disables
appsink clock synchronization so frame pulls do not wait on a UI-thread clock.
The video bin is explicitly synchronized to PLAYING before `playbin3` starts.

## 2026-10-04 — Media — external subtitle routing

- **Shared surface:** `MediaPlayerDriver` and `MediaPlayer` expose an optional
  external subtitle URL without exposing platform media types.
- **Impact:** GTK forwards the URL to GStreamer `playbin3`'s `suburi` property;
  existing custom subtitle parsing remains available for styled overlays.
- **Ping:** GTK4 media integrators.
- **Refs:** `Compat/MediaPlayer.swift`, `GTKMedia.swift`.

## 2026-10-04 — Media — backend-neutral track and PiP capabilities

- **Shared surface:** `MediaPlayerDriver` and `MediaPlayer` now expose
  selectable `MediaTrack` values plus picture-in-picture capability/actions.
  Apple platforms include an `AVMediaPlayerDriver` adapter that maps AVFoundation
  audible, visual, and legible media-selection groups and AVKit PiP.
- **Impact:** applications can build one custom player surface without importing
  AVFoundation or AVKit. GTK retains safe no-op capability defaults until its
  direct GStreamer backend supplies stream selection and desktop PiP.
- **Ping:** GTK4 media integrators.
- **Refs:** `Compat/MediaPlayer.swift`, `Compat/AVMediaPlayerDriver.swift`.

## 2026-10-03 — GTK4 — scope observation to each composite body

- Shared surface: `Bindable` now reads a projected property during projection,
  registering the dependency when the owning body evaluates. Its returned
  binding still reads and writes the live property.
- Impact: GTK4 ends body observation before rendering descendants, preventing a
  child's observable reads from rebuilding ancestors and resetting navigation.
  Other backends retain their rendering paths; binding projection now performs
  one additional getter read. GTK regressions cover external binding updates and
  repeated child changes without ancestor rebuilds.
- Ping: GTK4 maintainers.
- Refs: `GTK4ObservationIsolationTests`.

## 2026-07-10 — Windows (Win32) — shared symbol map entry + child-@State convergence

- **Shared surface:** `SwiftOpenUISymbols/SFSymbolCompatibility.swift` +
  `MaterialSymbolsCodepoints.swift` — added `circle.dotted →
  radio_button_unchecked` (0xE836). Additive; no existing mapping changed.
- **Impact:** every backend resolves `circle.dotted` now (macOS uses native SF
  Symbols → no-op). Verified benign on macOS; **net positive on GTK4** (the
  `SyncAction.ignore` badge now resolves to a real Material glyph instead of a
  missing symbol).
- **Awareness (not a shared-code change):** the Win32 child-`@State`
  reconciliation gap (`docs/issues/win32-conditional-view-rebuild.md`) is a
  **shared view-host problem** — GTK4 independently hits the same
  OutlineGroup-expansion-resets-on-ancestor-rebuild failure. Likely **one fix
  at the shared view-host layer** (ID-keyed child-state persistence) retires
  the workarounds on *both* Win32 and GTK4. Reconcile the two designs before
  either backend invests further.
- **Ping:** Win32 agent (symbol map); Win32 + Linux agents (reconciliation).
- **Refs:** SwiftOpenUI `629323a`;
  `docs/issues/win32-outlinegroup-dropdown-followups.md`.

## 2026-10-04 — GTK4 — Slider editing lifecycle

- **Shared surface:** `Slider` now includes SwiftUI's `onEditingChanged`
  initializer callback.
- **Impact:** GTK reports pointer press and release through a passive event
  controller while continuing to update the binding for every range change.
  The owning view host defers rebuilds for the life of that interaction, so
  state changes cannot replace the range and terminate its active drag.
- **Ping:** GTK4 integrators.
- **Refs:** `Slider.swift`, `GTKRenderer.swift`.
