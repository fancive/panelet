# Contributing to Panelet

Use macOS 15 or later with Xcode Command Line Tools. Run commands from the repository root. The scripts target macOS 15.0, use Swift 5 language mode and treat compiler warnings as errors.

## Reproduce CI locally

Pull requests and pushes to `main` run the following checks on a macOS 15 runner with read-only repository access. No signing credentials, Accessibility permission or running copy of Panelet are needed.

```sh
sw_vers
swiftc --version
bash -n scripts/test.sh
bash -n scripts/test-live-ax.sh
bash -n scripts/build.sh
./scripts/test.sh --ci
./scripts/test-live-ax.sh --compile-only
UNIVERSAL=1 CODE_SIGN_IDENTITY=- ./scripts/build.sh
```

- `test.sh --ci` checks that English and Simplified Chinese have matching keys and nonempty strings. It compiles the standard suites and runs localization in both languages, core geometry, simulated Accessibility, isolated preferences and simulated multi-display workflows.
- Each `SKIP` from `test.sh --ci` means compilation succeeded and execution still needs a desktop session. App and Settings register real Carbon shortcuts. Settings and Panel create windows using WindowServer. CI never takes panel snapshots.
- `test-live-ax.sh --compile-only` builds the standalone smoke test without launching it or checking Accessibility trust. Live execution is opt-in.
- The build checks the staged bundle's identity, executable, version fields, minimum system, menu bar configuration, icon and both string tables. It requires arm64 and x86_64 and verifies the ad-hoc signature across all architectures before replacing `dist/Panelet.app`. It does not install or publish the app. For a faster native build, use `./scripts/build.sh` with the default environment.

## Desktop checks

In a logged-in, unlocked macOS test session, run **one full suite at a time**. The registration tests need ⌃⌥⇧⌘F7 and ⌃⌥⇧⌘F8 for App, plus ⌃⌥⇧⌘P and ⌃⌥⇧⌘I for Settings.

```sh
./scripts/test.sh
```

To capture the panel in both languages during a full run, use this invocation instead. The first variable selects the Simplified Chinese output and the second selects English.

```sh
PANELET_PANEL_SNAPSHOT="$PWD/.build/panel-zh.png" \
PANELET_PANEL_SNAPSHOT_EN="$PWD/.build/panel-en.png" \
  ./scripts/test.sh
```

Each language produces the initial panel plus three files with `-selected`, `-error` and `-remapped` suffixes. The README images use the `-selected` captures, which show the result of pressing ← and ↑.

To compare appearances after a full run, set `PANELET_PANEL_APPEARANCE` to `light` or `dark` for the panel test process. Leave it unset to follow the system. Use `'(zh-Hans)'` for Simplified Chinese.

```sh
for mode in light dark; do
  PANELET_PANEL_APPEARANCE="$mode" PANELET_PANEL_SNAPSHOT="$PWD/.build/panel-$mode-en.png" \
    .build/PanelTests -AppleLanguages '(en)'
done
```

For manual testing, use a disposable account with sample windows and no other copy of Panelet running. Launch the local build with `open dist/Panelet.app`. The app can move real windows and save preferences. A rebuild may require granting Accessibility again.

| Area | Try | Expected result |
| --- | --- | --- |
| Permissions | Start without Accessibility, then allow the test build and check again. | Clear guidance while denied, no window changes until allowed. |
| Panel and undo | Focus a resizable window. Press and release ⌃⇧M, then ←, ↑, Z and Esc. | Left half, top-left quarter, back to left half. Esc dismisses the panel and keeps the layout. |
| Focus and unsupported windows | Switch targets mid-adjustment. Try a full-screen window. | The new target stays untouched. Unsupported actions leave the window intact. |
| Shortcut recording | Cancel with Esc, try a reserved shortcut, then set a free one and relaunch. | Cancel and rejection preserve the old binding. The accepted shortcut persists and opens the panel once. |
| Reading and presets | Resize Reading, use Tab, then save, rename and bind a custom preset. Reopen and delete it. | Reading stays centered. The saved layout and key survive relaunch. Deletion frees the key. |
| Multiple displays | Apply a preset on displays of different sizes, including one left of the primary. Undo on each. | Relative placement respects usable bounds. Undo affects only the selected window. |
| Languages | Repeat in English and Simplified Chinese. Inspect the menu, settings, panel, errors and a custom preset name. | No raw keys, wrong-language labels or clipping. User-entered names remain unchanged. |

## Optional live Accessibility smoke test

Run `./scripts/test-live-ax.sh` separately in a desktop session. Without existing Accessibility trust it prints `SKIP` and exits 77 without prompting. With trust it briefly orders a disposable AppKit window behind other windows, checks left-half layout and undo against the child's frame, and probes the window before and after the child exits. Timings include fixture identity checks.

The test substitutes the child window for frontmost lookup. It covers real Accessibility IPC only for this fixture. Frontmost focus checks, compatibility with other apps and end-to-end panel behavior still need manual testing.

## Preparing a change

Keep changes focused. Add regression coverage alongside the relevant tests. Register new suites once in `scripts/test.sh`, using `headless` only for deterministic fixtures that need no desktop or real shortcuts. Update both `Resources/en.lproj` and `Resources/zh-Hans.lproj` together, keeping format arguments compatible.

Run `git diff --check` and review the diff. In the pull request, describe the behavior, list your macOS and Swift versions, and report automated and manual checks separately. Identify skipped cases, including unavailable hardware, and include both languages for visual changes.
