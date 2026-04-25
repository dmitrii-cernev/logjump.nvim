# logjump.nvim — Design

**Date:** 2026-04-25
**Status:** Approved (brainstorming)

## Goal

A Neovim plugin for LazyVim that turns terminal buffers into navigable log views.
In terminal-normal mode, the user can jump between error lines, warning lines, and
Java class mentions, and open the corresponding project file with `gd`/`gf`/`gF`/`go`.
Class mentions are highlighted in an IntelliJ-like clickable style (theme-driven
blue + underline by default).

Java-only for v1; stack-trace style class detection only.

## Scope

- Works in any `buftype=terminal` buffer (`:terminal`, Snacks, toggleterm, etc.).
- Activates only on terminal-normal mode entry (no live streaming highlight in v1).
- Java projects only; root detected via `pom.xml`, `build.gradle`, `build.gradle.kts`, `.git`.

## Recognized patterns

- **Error:** lines containing `ERROR`, `SEVERE`, `FATAL`; stack-trace lines
  (`at <FQN>(<File>.java:<line>)`, `Caused by:`, `Exception in thread`, nested
  `... N more`).
- **Warning:** lines containing `WARN` or `WARNING`.
- **Class (stack-trace style):**
  - Fully-qualified: `com.foo.bar.MyClass` (dotted path with PascalCase tail).
  - File-form: `MyClass.java:42` from `at …(MyClass.java:42)` frames.

## Architecture

Single Lua plugin, modular layout:

```
lua/logjump/
  init.lua        -- setup(), public API
  config.lua      -- defaults + user overrides
  patterns.lua    -- compiled patterns; one combined pass per line
  scanner.lua     -- viewport-first incremental scan
  highlight.lua   -- extmarks, highlight groups, ColorScheme reapply
  jump.lua        -- ]e [e ]w [w ]c [c
  index.lua       -- async project index (rg + fs.find fallback)
  resolver.lua    -- FQN / simpleName -> path
  open.lua        -- gd/gf/gF/go handler
  project.lua     -- root detection
```

Attachment via `TermOpen` autocmd: marks `b:logjump_attached`, sets buffer-local
keymaps in terminal-normal mode, registers `BufWipeout` cleanup.

## Data flow & performance

**Match record** (per buffer, kind-bucketed list sorted by `(line, col)`):

```lua
{ kind, line, col_start, col_end, text, fqn?, extmark_id }
```

Binary search drives `]e`/`[e`/`]w`/`[w`/`]c`/`[c` (O(log n)).

**Scan triggers:**
- `ModeChanged *:nt` (entering terminal-normal mode)
- Debounced `WinScrolled` (~150ms) while in normal mode

**Scan range:** viewport `[line('w0') - 200, line('w$') + 200]`. Per-buffer
`scanned_ranges` interval set keyed by `b:changedtick` skips already-scanned lines.
Terminal append-only ⇒ ranges remain valid until clear.

**Pattern pass:** one iteration per line via combined matcher in `patterns.lua`.

**Class resolution:** lazy. Stack-trace class tokens highlight uniformly in v1;
project-index lookup happens only on `gd`. (Avoids paying resolution cost for
classes the user never inspects.)

**Project index:**
- Built async on first `gd` or via `:LogjumpIndex`.
- `vim.system({"rg","--files","-g","*.java"}, …)`; falls back to `vim.fs.find`
  if `rg` is missing (warn once).
- Stored as `{ by_fqn = {[fqn]=path}, by_simple = {[name]={paths}} }`.
- Refresh: `BufWritePost *.java` updates one entry; `:LogjumpReindex` rebuilds.

**Big-log guard:** buffers with >50k lines disable any full-buffer fallback;
`]e`/`]w`/`]c` extend the scanned range outward in 1000-line chunks until a
match or buffer end.

**Per-line cap:** pattern scan limited to first 1000 chars/line.

## Highlight groups

Defined with `default = true` so colorschemes/users can override.

| Group | Default link | Notes |
|---|---|---|
| `LogjumpError` | `DiagnosticError` | |
| `LogjumpWarn`  | `DiagnosticWarn`  | |
| `LogjumpClass` | `@markup.link` (fallback `Underlined`) | IntelliJ-style blue + underline in most themes |

Re-applied on `ColorScheme` autocmd. Override via `setup({ highlights = {...} })`.

Extmarks live in a single namespace (`logjump`); cleared per re-scanned range
with `nvim_buf_clear_namespace`.

## Keymaps & commands

Buffer-local, terminal-normal mode only, on attached buffers.

| Key | Action |
|---|---|
| `]e` / `[e` | Next/prev error line (cursor → col 0) |
| `]w` / `[w` | Next/prev warning line (cursor → col 0) |
| `]c` / `[c` | Next/prev class mention (cursor → match start) |
| `gd` / `go` | Open class under cursor in another window |
| `gf` | Open class under cursor; falls back to built-in `gf` if no match |
| `gF` | Like `gf` + jump to `:line` if present (e.g. `MyClass.java:42`) |

Wrap-around configurable, default off.

`setup({ keymaps = false })` disables defaults; users wire their own to:

```lua
require("logjump").next("error" | "warn" | "class")
require("logjump").prev("error" | "warn" | "class")
require("logjump").open_under_cursor()
```

**User commands:**

- `:LogjumpIndex` — build/refresh project index
- `:LogjumpReindex` — full rebuild
- `:LogjumpInfo` — root, indexed file count, attached buffers, match counts
- `:LogjumpToggle` — attach/detach current terminal buffer

## Open behavior

`open_under_cursor()`:
1. Read class token under cursor (use match record at position; fall back to
   word-under-cursor if user invoked outside a known match).
2. Resolve via `resolver`:
   - FQN → `by_fqn[fqn]`.
   - Simple name → `by_simple[name]`; if multiple, `vim.ui.select`.
3. `wincmd p` to last non-terminal window; `:edit <path>`. If no other window,
   `:vsplit` then edit. Terminal buffer stays open.
4. If `gF` invoked and the match is followed by `:<digits>` or `(File.java:<digits>)`,
   `:<line>` jump after edit.
5. `vim.uv.fs_stat` guard before edit; on miss, drop from index and re-resolve.

## Edge cases

- No project root → highlights still work; `gd` warns and no-ops.
- `rg` missing → `vim.fs.find` fallback, one-time `vim.notify` WARN.
- Ambiguous simple name → `vim.ui.select`.
- Terminal cleared (`clear`/`<C-l>`) → `TextChanged` hook prunes records below `line('$')`.
- Plugin loaded but buffer is not terminal → autocmd guard on `buftype`.
- `BufWipeout` → clears records, timers; extmarks die with the buffer.
- Index in flight on `gd` → notify "indexing…", queue and run on completion.

## Testing

`plenary.nvim` busted runner. (CI deferred.)

```
tests/
  fixtures/
    sample-project/        -- mini Maven layout
    logs/                  -- stacktrace, mixed-level, 60k-line huge.log
  spec/
    patterns_spec.lua
    scanner_spec.lua
    index_spec.lua
    resolver_spec.lua
    jump_spec.lua
    open_spec.lua
    integration_spec.lua   -- real :terminal, chansend, drive keys
    perf_spec.lua          -- viewport scan budget on huge.log
```

## Out of scope (v1)

- Live highlighting while logs stream (deferred; design supports adding this
  via `TermRequest`/debounced `TextChanged`).
- Non-Java languages.
- Quickfix integration.
- Treesitter-based parsing.
- Highlighting "known vs unknown" classes differently (resolution stays lazy).
