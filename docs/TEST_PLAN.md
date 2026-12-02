# Validation plan

## Automated coverage

- URL validation, conservative account normalization, canonical identity and tombstones.
- Atomic JSON persistence, reload, unsupported schemas and write-failure preservation.
- Exact/absent/ambiguous account matching, browser disappearance, local overrides and fallbacks.
- Browser metadata missing-file versus actual temporary-directory read denial.
- Transient Chromium URL/CrProfile launch routing and default-browser fallback.
- Portable icon normalization/hash/size limits, embedded assets, invalid imports and offline restore.
- Replace/Merge restore, Pre-Restore/Pre-Sync snapshots and device-binding exclusion.
- Folder synchronization, timestamp/tombstone merge, actual loopback HTTP GET/PUT/ETag/412,
  icon transfer, damaged response, service failure and local state preservation.
- ICNS persistence/reset, invalid/storage-failure preservation and portable-backup exclusion.
- Hotkey persistence/disabled restart, recording cancellation, failed replacement rollback,
  stale callbacks, startup retry, corrupt preference fallback and native exclusive registration/release.
- Deferred Dock/global activation state ordering and preservation across late resign notifications.
- Local App library reload and corrupt-file preservation, literal launch arguments, environment and
  Chromium proxy presets, missing and conflicting presets, portable snapshot exclusion, and
  decisions for fresh, existing and independently managed processes, including across WebDock restarts.
- Actual script processes verify argument and environment values, working directory, exit code,
  bounded stdout/stderr, missing App references, and App launch only after successful exit.
- Launcher category filtering, same-name shortcut captions and website group membership with a mixed library.
- Late argument/environment text-field reads and writes after deleting a row, including the final row.
- Launch preset localization, argument token boundaries, needed values, environment-key
  updates and exclusion of options already supplied by managed Chromium/proxy settings.
- Language and time zone preset validation, target-specific values, preservation of existing
  overrides and positional arguments, confirmed replacement and selective Follow System reset.
  Check continent and territory grouping, local-time ordering in both seasons, and a city with
  an unavailable POSIX locale.
- English/Chinese localization and placeholder integrity.

## Source and package contracts

Generate with XcodeGen. Build/test against macOS 13.0 and build universal arm64 + x86_64 Release.
Check source/built Info.plist, minimum OS, icon stack/legacy resources, standalone ICNS alpha
representations, localization and absence of shortcut-file/HTTP(S) handlers or restricted entitlements.
Verify strict signature, ZIP integrity, read-only DMG mounting, extracted app byte correspondence,
tagged-source archive correspondence and SHA-256 checksums. Verify published downloads as well.

## Real-Mac checklist

Use a separate diagnostic library and public test websites. Keep normal user data protected.

- Launch, Dock toggle/reopen, near-Dock placement and default icon on supported macOS versions.
- Search, groups, keyboard navigation, context actions, create/edit/duplicate/delete/reorder and restart.
- Switch between All, each category and a website group. Check search follows the selected
  view, and click the blank padding of sidebar rows.
- In both local editors, switch Basic → Advanced → Basic with unsaved input, add/remove arguments
  and environment variables, and check aligned controls and fixed footer in light and dark mode.
- In both editors, remove a row with an active text field, including the final row, and check
  remaining values. Insert a mix of environment presets with and without values and verify that names,
  values, warnings and remove buttons stay aligned. In Launcher, check same-name captions and icons at each density.
- In each local editor, choose a continent, country or region, and city on Basic. Inspect the
  preview, apply it and change a value on Advanced. Reopen the saved shortcut and check its values.
  Check conflict opt-in, cancellation and Follow System in a shortcut with custom values, then
  verify what a test app or script receives.
- Unsaved draft preservation and repeated-command protection in Launcher, Library and Settings.
- Settings sidebar icons are centered and labels start in the same column. Entire rows, including
  blank padding, respond to mouse clicks.
- Settings → About opens in English and Simplified Chinese, shows the version and build from
  the app bundle, and lists how to add, find, launch and configure shortcuts.
- Global shortcut from another foreground app; custom recording, conflict, cancellation, reset,
  disabled state, real restart retention and existing modal-sheet behavior.
- Follow System/Chinese/English, live content update and native menus after restart.
- Light/dark/system appearance, density, subtitles, badges and sidebar preferences.
- Native ICNS picker, runtime Dock/app-switcher change, real restart, reset and signature invariance.
- Actual macOS browser metadata permission and profile-specific launch on each native platform.
- Missing account/browser fallbacks and device-only overrides.
- Portable export, both restore modes, safety snapshots and restart/offline behavior.
- Two Macs: same email resolves to different local profile directories; create/order/delete/icon sync.
- Actual selected WebDAV server: read AND write, conditional conflict, offline recovery and TLS behavior.
- VoiceOver labels and native keyboard focus.

- In a diagnostic library, create a Local App from +, verify a test app's received argument and
  environment values, repeat the same launch, change its settings while running, and retry
  after it quits. For an independent Chromium launch, check the separate data directory and
  confirm a target-origin request is observed by the configured proxy.
- Create a Script from + and run it from Launcher and Library. Verify Last Run, then associate the
  script with a Local App and exercise both a nonzero and a zero exit code.

Package checks, loopback HTTP, emulation and user-reported acceptance have distinct evidence
boundaries. Do not infer native Intel or real two-device/provider results from an Apple Silicon build.
Record results outside product documentation; see DEVICE_ACCEPTANCE.md for collection instructions.
