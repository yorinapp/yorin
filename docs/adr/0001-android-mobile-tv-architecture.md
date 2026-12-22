# ADR 0001: Unified Android Mobile, Android TV & Gamepad Architecture (Single APK)

- **Status:** Accepted; Unified Foundation Implemented
- **Date:** 2026-12-21
- **Scope:** `apps/android` (Yorin Android phones, tablets, handhelds, and Android TV)

## 1. Context & Diagnosis

Yorin ships one APK for handheld devices, tablets, Android gaming handhelds, and Android TV. Touch and D-pad users need different browsing layouts, navigation, and media HUDs, while sharing business logic, utility screens, and full gamepad support across every form factor.

Before unification, screens and ViewModels detected TV independently via `LocalIsTv` and `isTelevision()`, mobile and TV themes competed over focus tokens, speculative unused primitives duplicated legacy adaptive components, cross-shell navigation relied on raw Voyager screen pushes, and gamepad remapping was gated behind TV checks.

## 2. Decision

Use two independent UI shells (`:shell-mobile` and `:shell-tv`) in one APK, backed by:

- **One capability & input-profile contract (`:core-capabilities`):** `DeviceCapabilities` and `InputProfile` (`TOUCH` / `DPAD`), probed once at app bootstrap. `LocalIsTv` is completely retired repo-wide.
- **One canonical adaptive design system (`:design-system`):** `YorinTheme`, `YorinFocusTokens`, `LocalAppNavigator`, canonical adaptive controls (`YorinButton`, `YorinRow`, `YorinTextField`, `YorinSlider`, `YorinDropdownMenu`, `YorinDropdownMenuItem`, `YorinSheet`, `YorinQrLinkFallback`, `AdaptiveSheet`, `AdaptiveReorderHandle`, `AlertDialog`/`TvPanelDialog`, `Scaffold`, `SegmentedPicker`, `IosSearchField`, `TwoPanelBox`), and input primitives (`GamepadInputHandler`, `GamepadMaps`, `TvWebCursor`).
- **One typed cross-shell navigation contract (`:navigation`):** `Route`, `RouteRegistry`, and `AppNavigator`, with one `VoyagerAppNavigator` in `:feature-runtime` backed by `MobileRouteRegistry` or `TvRouteRegistry`. `TvRouteRegistry` wraps `isUtilityRoute` destinations in `TvUtilityHostScreen`. `TvEmbeddedUtilityHost` scopes `LocalAppNavigator` so utility-to-utility pushes stay in the same focus host while hero routes push on the root stack.
- **Unconditional gamepad parity:** `BaseActivity` centralizes `GamepadInputHandler` dispatch (`gamepadMap` defaulting to `GamepadMaps.BROWSE`, overridden to `GamepadMaps.PLAYER`/`GamepadMaps.READER` in player/reader activities and `null` in biometric/OAuth activities) with analog trigger hysteresis (`0.55f` press / `0.30f` release), batched motion history sampling, dual key+axis deduplication, `FLAG_CANCELED` handling, and lifecycle resets on `onStop()` and focus loss. `TvWebCursor` sustains held analog/hat movement via `postOnAnimation` and activates lazily on gamepad input on touch devices.

### 2.1 Gradle Module Graph

Selected direct dependencies from `apps/android` (hollow `:feature-shared-ui` removed):

```text
:app             -> :shell-mobile, :shell-tv, :feature-runtime, :design-system, :navigation, :core-capabilities
:shell-mobile    -> :feature-runtime, :design-system, :navigation, :core-capabilities
:shell-tv        -> :feature-runtime, :design-system, :navigation, :core-capabilities
:feature-runtime -> :design-system, :navigation, :core-capabilities
:design-system   -> :navigation, :core-capabilities
```

Neither shell depends on the other. `:design-system` adds `:navigation` alongside `:core-capabilities`, `:core:common`, `:i18n`, and `:icons:material-symbols`, keeping the graph strictly acyclic. `:test:arch` inspects Kotlin sources and Gradle build scripts independently.

### 2.2 Module Responsibilities

| Module | Responsibility |
|---|---|
| `:app` | APK assembly, Metro `AppGraph`, launcher activities (`MainActivity`, `TvMainActivity`), `DeepLinkRouterActivity`, `AndroidDeviceCapabilitiesFactory`, `AppRouteRegistries`, and HUD renderer bindings. |
| `:core-capabilities` | Kotlin/JVM `InputProfile` (`TOUCH` or `DPAD`), `DeviceCapabilities`, and defaults. |
| `:navigation` | Pure Kotlin/JVM `Route`, `SettingsSection`, `AppSection`, `RouteRegistry`, and `AppNavigator`. Zero Compose or Voyager dependency. |
| `:design-system` | `YorinTheme`, `YorinFocusTokens`, `LocalDeviceCapabilities`, `LocalAppNavigator`, canonical adaptive components, `AdaptiveReorderHandle`, `GamepadInputHandler`/`GamepadMaps`, and `TvWebCursor`. |
| `:feature-runtime` | Shared services, engines, ViewModels (returning pure data, e.g. `Int` column counts instead of Compose `GridCells`), shared utility screens, media/reader/WebView activities, and HUD contracts. |
| `:shell-mobile` | `MobileNavigationRoot`, `MobileRouteRegistry`, handheld home/tabs/detail screens, `TouchPlayerControls`, `TouchReaderOverlay`, and `MobileTouchRuntimeTest`. |
| `:shell-tv` | `TvNavigationRoot`, `TvRouteRegistry`, TV rail and hero screens, `TvUtilityHostScreen`/`TvEmbeddedUtilityHost`, `DpadPlayerControls`, `DpadReaderOverlay`, and `TvDpadRuntimeTest`. |
| `:test:arch` | Konsist source and Gradle dependency invariants (`ArchitectureInvariantsTest`). |

### 2.3 Entry Points, Focus & Navigation

- `MainActivity` handles `LAUNCHER`; `TvMainActivity` handles `LEANBACK_LAUNCHER`. `DeepLinkRouterActivity` and `AndroidDeviceCapabilitiesFactory` are the only `:app` callers of `Context.isTelevision()`.
- `YorinTheme` provides both Material 3 and TV Material 3 from shared adapted `ColorScheme` and `Typography` extension functions (`forDpad` / `toTvColors` / `toTvTypography`) and `YorinFocusTokens` (`SafeHorizontal = 48.dp`, `SafeVertical = 27.dp`, `CardFocusScale = 1.1f`, `RowFocusScale = 1.05f`, `SidePanelWidth = 640.dp`). `:shell-tv`'s `TvDimens` holds only TV-browse layout dimensions (`PosterWidth`, `HeroHeight`, etc.).
- `AppRouteRegistries` maps every `Route` for both mobile and TV (`GlobalSearch.extensionFilter` applies on mobile; TV global search scopes by `SearchScope.MANGA`). Utility routes (`Sources`, `Settings`, `CatalogInfo`, `Categories`, `BingeQueue`, `LibrarySections`, `Account`, `MigrationConfig`, `ManageSources`, `Contributors`, `NovelDetail`, `WebView`) wrap in `TvUtilityHostScreen` on TV. Inside `TvEmbeddedUtilityHost`, `LocalAppNavigator` pushes utility routes onto the nested navigator (preserving rail offset, `TvFocusMemory` restoration, and Back) and delegates hero routes (`Home`, `MangaDetail`, `MediaDetail`, `Search`, `GlobalSearch`, `DownloadQueue`, `History`, `Updates`) to the root navigator.

## 3. Rejected Alternatives

| Alternative | Why rejected |
|---|---|
| Separate APKs | Duplicate distribution, signing, and update pipelines. |
| Scale handheld UI for TV | Does not solve viewing distance, remote navigation, or spatial focus. |
| Duplicate settings and utility screens | Forces every feature and bug fix to be implemented twice. |
| Gate gamepad input behind TV detection | Breaks Bluetooth/USB controllers on phones, tablets, and Android handhelds. |
| Parallel `Yorin*` + legacy component APIs | Splits adoption and creates dead, speculative primitives. |

## 4. How to Add a Feature for Mobile + TV + Gamepad Together

1. **Shared utility screen or dialog:**
   - Build it once in `:feature-runtime` using canonical `:design-system` primitives (`Scaffold`, `AlertDialog`, `AdaptiveSheet`, `AdaptiveReorderHandle`, `YorinRow`, `YorinTextField`, `YorinSlider`, `YorinDropdownMenu`, `YorinDropdownMenuItem`, `YorinButton`, `YorinQrLinkFallback`, `SegmentedPicker`, `IosSearchField`).
   - Never check `InputProfile`, `.isDpad`, or `isTelevision()` in feature UI; express real capabilities (`hasBrowser`, `hasFilePicker`, `supportsOrientationLock`, `supportsPipOnLeave`, `supportsBackgroundPlay`, `supportsNotifications`) only when hardware differs.
   - Use `adaptiveKeyboardOptions(...)`, `TvRowFocus.observe()`, `tvMenuKey(onLongClick)`, `focusRing()`, `onDpadFocusChanged`, and `rememberAdaptiveListState(...)` from `:design-system` instead of inline D-pad styling or keyboard suppression.
2. **Cross-shell navigation:**
   - Add or reuse a typed `Route` in `:navigation` with accurate `isUtilityRoute` classification (`true` for shared screens hosted in `TvUtilityHostScreen` on TV; `false` for shell-specific hero screens).
   - Wire both `mobileRouteRegistry` and `tvRouteRegistry` in `AppRouteRegistries.kt`.
   - Navigate via `LocalAppNavigator.current` (`push`, `replace`, `pop`) — never construct shell-owned or routed Voyager screens directly in `:feature-runtime`.
3. **Player or reader controls & gamepad bindings:**
   - Extend `PlayerHudAction` / `ReaderHudAction` and implement both `:shell-mobile` and `:shell-tv` renderers.
   - Keep business logic and preference mutations inside shared ViewModels (`MediaDetailViewModel`, `LibraryViewModel`, `MangaViewModel`, etc.) — never mutate repositories or preferences directly from shell Composables.
   - Wire gamepad input unconditionally through `GamepadInputHandler` and `GamepadMaps`, honoring `event.isCanceled` on key-up and `repeatCount == 0` on toggle actions.
4. **Verification before PR:**
   - Run `./gradlew check` (includes `:test:arch:test`, `spotlessCheck`, and unit tests) plus `./gradlew :design-system:verifyRoborazziDebug :shell-mobile:verifyRoborazziDebug :shell-tv:verifyRoborazziDebug` for snapshot verification.
   - Run both `./gradlew -Pshiori.social=false :app:assembleDebug` and `./gradlew -Pshiori.social=true :app:assembleDebug`.

## 5. Automated Guardrails & Symmetric Verification

### 5.1 Konsist Guardrails (`:test:arch`, `ArchitectureInvariantsTest`)

1. **`LocalIsTv` retired:** Zero `LocalIsTv` references anywhere in `src/main` (including `:design-system`).
2. **TV detection isolation:** `isTelevision` is restricted strictly to `Tv.kt`, `DeepLinkRouterActivity.kt`, and `AndroidDeviceCapabilitiesFactory.kt`.
3. **Input-profile isolation:** `InputProfile` and `isTouch` are banned in `:feature-runtime`; `isDpad` is restricted to an explicit allowlist of runtime files (activities, engines, preferences, ViewModels, and remaining reader/settings/account surfaces), and stale allowlist entries fail the test.
4. **Canonical overlays & inputs:** Raw `androidx.compose.material3` `AlertDialog`, `ModalBottomSheet`, `ExposedDropdownMenuBox`, `DropdownMenu`, `TextField`, `OutlinedTextField`, and `Slider` imports stay inside `:design-system`.
5. **Shell & route isolation:** No cross-shell imports or Gradle dependencies; `:feature-runtime` cannot import shell-owned or routed screens (`GlobalSearchScreen`, `DownloadQueueScreen`, `HomeScreen`, `MangaScreen`, `MediaDetailScreen`, `WebViewScreen`, `NovelDetailScreen`).
6. **ViewModel purity & legacy shim removal:** ViewModels cannot import `androidx.compose.ui`, `android.view`, `LocalIsTv`, or `isTelevision`; `TvPhoneScreen` and `TvPhonePage` remain banned repo-wide.

### 5.2 Symmetric Runtime & Visual Verification

- **`:design-system`:** `YorinPrimitivesScreenshotTest` (touch + D-pad Roborazzi goldens capturing real `AlertDialog`, `YorinSheet`, and `YorinDropdownMenu`), `YorinFocusBehaviorTest` (slider stepping/escape, segmented tab focus, disabled skip, panel focus containment, two-pane navigation, QR round-trip), `GamepadInputTest` (all 3 maps, hysteresis, batched motion, `ACTION_CANCEL`, dual key+axis dedup, multi-controller, lifecycle reset), and `TvWebCursorTest` (D-pad, `BUTTON_A`, `BUTTON_Y`/`START`, held analog/hat animation + cancel/detach/focus-loss stop, top-edge hold guard, lazy handheld activation & touch dismissal).
- **`:shell-mobile`:** `MobileTouchRuntimeTest` (touch player HUD, touch reader HUD, `MobileNavigationRoot` + Roborazzi goldens at `w411dp-h891dp-xxhdpi`) and `MobileRouteRegistryTest`.
- **`:shell-tv`:** `TvDpadRuntimeTest` (`DpadPlayerControls` focus & dispatch, `DpadReaderOverlay` zero layout jump & dispatch, `TvNavigationRoot` + `TvUtilityHostScreen` nested navigation, focus restoration & real `OnBackPressedDispatcher`/`Key.Back` (`tvBackKey`) dispatch + Roborazzi goldens at `w1280dp-h720dp-xhdpi`), `TvRouteRegistryTest`, and `TvMangaSearchTest`.
