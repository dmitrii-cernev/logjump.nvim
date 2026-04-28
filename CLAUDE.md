# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

`logjump.nvim` — a Neovim plugin (Lua) that turns any `buftype=terminal` buffer into a navigable Java log viewer: jump between errors/warnings/class mentions, and resolve FQNs in stack traces to project source files. Targets Neovim 0.10+.

## Commands

```bash
make test    # headless Neovim + plenary.busted, runs tests/spec/*.lua
```

There is no lint step. Tests use `tests/minimal_init.lua`, which auto-clones plenary into `.tests/plenary.nvim` if missing (gitignored).

Run a single spec file:

```bash
nvim --headless -u tests/minimal_init.lua \
  -c "PlenaryBustedFile tests/spec/<name>_spec.lua"
```

`tests/fixtures/sample-project/` is a tiny Maven project used by index/resolver/integration specs — tests rely on its layout (e.g. duplicate `MyClass` under `com.foo.bar` and `com.baz`), don't reshape it casually.

## Architecture

Public surface is `require("logjump")` (`lua/logjump/init.lua`) — `setup()` wires autocmds and user commands; everything else is delegated. `plugin/logjump.lua` is intentionally a no-op guard; setup is opt-in.

The pipeline is roughly **terminal buffer → scanner → records → {jump, highlight, open}**, with a separate **project → index → resolver** chain for `gd`/`gf` class resolution.

Modules in `lua/logjump/`:

- **`config.lua`** — defaults + `setup()` merge; consumed everywhere via `Config.options`.
- **`patterns.lua`** — pure Lua patterns and classifiers: log-level word boundaries, structural stack-trace lines (`at …(File.java:42)`, `Caused by:`, `Exception in thread`, `... N more`), method-signature FQN extraction. Has a `MAX_LINE` guard. **All log-format knowledge lives here.** Adding a new log shape = extend this file + add a spec.
- **`scanner.lua`** — per-buffer cache keyed on `b:changedtick`. `scan_window` lazily fills uncovered line ranges (`ranges` interval list) and produces `records = { error=[...], warn=[...], class=[...] }`. Buffers > ~50k lines are scanned viewport-only by design (see README "Limitations"). `reset(buf)` is called on `BufWipeout` and on toggle-off.
- **`highlight.lua`** — owns the plugin namespace; redraws extmarks for the visible window ± 200 lines. `setup_groups()` re-links to theme groups on `ColorScheme`.
- **`jump.lua`** — `next/prev(kind)` and `next_any/prev_any` over `Scanner.records`, honoring `Config.options.wrap`.
- **`open.lua`** — `under_cursor({ with_line })`: extracts a token at the cursor via `patterns`, asks `resolver` for paths, opens in a non-terminal split (multi-window aware) so the terminal stays visible. Falls back to `vim.ui.select` on ambiguity.
- **`project.lua`** — walks upward for `pom.xml` / `build.gradle{,.kts}` / `.git`. Single source of truth for "project root."
- **`index.lua`** — async Java class index per project root, cached in-module. Builds via `ripgrep` when present, falls back to `vim.fs.dir` recursion. Reads `package` declarations from each file's first ~30 lines to compute FQN. `refresh_file` is hooked from `BufWritePost *.java` for incremental updates.
- **`resolver.lua`** — pure: given an `index` and a token (FQN or simple name, with/without `.java`), returns `{ paths, ambiguous }`. No I/O, easy to spec.
- **`filter.lua`** — gates `class` records to ones that resolve in the project index (handles inner-class `Outer$Inner` by falling back to the outer FQN). Used by `highlight.apply` and `jump.lua`. When no index is built, all class records are filtered out — that's intentional: "project classes only" means `:LogjumpIndex` must run first. Test hook: `Filter._override = function(rec) ... end`.

### Cross-cutting things to know

- **The plugin only acts inside `buftype=terminal` buffers.** `attach()` is idempotent via `b:logjump_attached` and is driven by `TermOpen`. `LogjumpToggle` flips that flag and tears down keymaps + highlights + scanner state.
- **Refresh triggers**: `ModeChanged *:nt` (entering terminal-normal mode) does an immediate refresh; `WinScrolled` is debounced 150 ms. There is no live refresh while output streams — that's intentional.
- **Default keymaps** (`]e [e ]w [w ]c [c ]] [[ gd go gf gF`) are buffer-local to terminal buffers and registered in `init.lua`'s `attach()`. `Config.options.keymaps = false` opts out — when changing defaults, update both the `KEYMAPS` list and `KEY_DESC` table, and reflect in README.
- **User commands**: `LogjumpIndex`, `LogjumpReindex`, `LogjumpInfo`, `LogjumpToggle` (defined in `init.lua`'s `setup`).
- **Highlight groups** link to `DiagnosticError` / `DiagnosticWarn` / `@markup.link`; never hardcode colors.

### Adding behavior

- New log line shape → extend `patterns.lua` (+ spec in `tests/spec/patterns_spec.lua`); scanner/jump/highlight pick it up automatically if you add it to `records`.
- New jump kind → add to the `records` table shape in `scanner.lua`, extend `jump.lua`, and wire a keymap in `init.lua`.
- New project layout marker → `project.lua` `MARKERS`.
