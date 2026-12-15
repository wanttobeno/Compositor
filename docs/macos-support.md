# macOS support floor

This note records the minimum macOS version Compositor can target while keeping current features working. The conclusion is based on a source scan and a build against the macOS 15.1 SDK with `-target arm64-apple-macos14.0`; it is not a full runtime verification on a macOS 14 machine.

## Current state after the change

- App/test deployment target: **macOS 14.0 (Sonoma)**. All `MACOSX_DEPLOYMENT_TARGET` values in `Compositor.xcodeproj/project.pbxproj` were unified to `14.0`.
- External dependency: Sparkle 2 (`minimumVersion 2.10.0`). Sparkle is not the limiting factor.
- macOS 26-only enhancements remain behind `#available(macOS 26.0, *)` and fall back on older systems.

## Why not lower than macOS 14

These are structural dependencies in the current codebase:

- Observation (`@Observable`, `@Bindable`, `import Observation`) is used throughout core state (`EditorSession`, `ProjectWorkspace`, settings/controllers). Replacing it with `ObservableObject`/`@Published` would be a large refactor.
- macOS 14 SwiftUI APIs are already used: `onKeyPress` (command palette) and the macOS 14 `onChange` forms (including `initial:`).
- Object Selection uses Vision foreground-instance APIs guarded for macOS 14 (`VNGenerateForegroundInstanceMaskRequest` in `Compositor/Document/ObjectSelection.swift`); below 14 this feature would need to be disabled or rewritten.

## macOS 15 APIs found during implementation

The initial scan found only `onGeometryChange`/`onScrollGeometryChange`. Lowering the deployment target exposed these additional 15+ APIs, all of which have now been replaced or guarded:

| API | Where | macOS 14 handling |
| --- | --- | --- |
| `onGeometryChange` | `ContentView`, `LayersPanel`, `ProjectTabs` | `GeometryReader` + shared `PreferenceKey`s (`FramePreferenceKey`, `CGFloatPreferenceKey`) |
| `onScrollGeometryChange`, `ScrollPosition`, `scrollPosition`, `scrollTo(point:)` | `JPEGPreview` in `ExportAsSheet` | A clipped, offset-based drag preview with clamped panning and preserved zoom centering/double-click behavior. Native scroll indicators are replaced by custom draggable/clickable scrollbars. |
| `NSCursor.FrameResizePosition`, `frameResize(position:directions:)` | `EditorCanvas`, `InlineTextEditor`, `TransformOverlay` | `NSCursor.compatResize(position:)`: full cursor on 15+, standard resize/crosshair cursor on 14 |
| `pointerStyle` | `NavigatorMinimap`, `AppSlider`, `PanelResizeEdge`, export preview | `_PointerCursorModifier`: applied on 15+, default cursor on 14 |
| `Synchronization.Mutex` | `MetalCameraRawLookup`, `GIFPreviewPlaybackTests` | Small `NSLock`-backed `withLock` wrappers |
| `Group(subviews:)` | `ToolHeaderPill` | Segments are passed as `[AnyView]`; dividers are inserted by the pill |
| `toolbar(removing: .title)`, `toolbarBackgroundVisibility` | `CompositorSettingsView` | Applied on 15+ only; the custom `PanelTitleBar` still supplies the title |
| `defaultWindowPlacement`, `WindowPlacement` | `CompositorApp` | The first editor window is sized to the screen's visible frame by `CompositorApplicationDelegate` (skipped in tests); later launches keep the saved frame |
| `CGPoint: Hashable` | `GPUCanvas` tile cache | A plain `TileOrigin` struct with two doubles is used as the dictionary key |

## Recommendation

- **Supported floor: macOS 14.0 (Sonoma).**
- **macOS 13 (Ventura) is not realistic** without a broad rewrite of the app's state layer and selection features.
- If no code changes are wanted, the previous floor was **macOS 15.0**; the project had an inconsistent `15.5` at the project level.

## Validation done

- `xcodebuild -project Compositor.xcodeproj -scheme Compositor -configuration Release -destination 'platform=macOS' build`: **BUILD SUCCEEDED** with the 14.0 deployment target.
- Debug test target compiles with signing disabled after replacing the test clock's `Mutex`; focused reruns of file-change and layer-effects tests passed. A full unsigned local test run had failures from the ad-hoc signing/result-bundle environment, so a normal signed CI run is still needed.
- No runtime check has been made on a real macOS 14 machine.

## Validation checklist (on macOS 14)

- Build and run the app.
- Open/create a project, import an image, undo/redo, save.
- Command Palette: Up/Down/Return/Esc.
- Export As: drag to pan, use the custom horizontal/vertical scrollbars, zoom in/out, double-click to switch Fit/100%, format switching.
- Layers panel: resize edge, layer drag/drop, controls layout.
- Project tabs: overflow/pill layout, tab drag reorder, new-tab drop slot.
- First launch fills the screen; a relaunch reopens at the saved frame.
- Settings: General/Shortcuts/Updates tabs, custom title, language switch and restart prompt.
- Crop/text/transform resize cursors and Object Selection availability message/behavior.
