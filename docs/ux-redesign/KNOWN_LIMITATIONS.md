# Known Limitations & Unverified Manual Checks

1. **Physical Android Device / Emulator TalkBack & Live Gesture Verification**:
   - Status: `NOT TESTED` in this session (no live Android emulator or physical device was attached for manual TalkBack screen-reader traversal or predictive-back gesture animation inspection).
   - Verified automatically via `flutter test` widget/layout tests at `390x844`, `700x900`, `1200x800`, and `1.5x` text scaling.
2. **Full Tauri Native WebView2 End-to-End Recording**:
   - Desktop UI screenshots and interactions were verified in Chromium via Playwright against Vite dev (`mockTauri.ts`) and via Vitest + `@testing-library/svelte` + `axe-core`. Live Rust IPC execution through the Tauri WebView2 window was not driven interactively with Playwright; Rust backend integrity is verified via `cargo check` / `cargo test` if run.
3. **Mobile Favorites Persistence**:
   - Tool pin/favorite toggles in `ToolsScreen` are currently stateful in-memory during the session (not yet persisted to `SharedPreferences`). Desktop favorites persist in `localStorage`.
