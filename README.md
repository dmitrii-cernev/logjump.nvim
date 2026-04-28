# logjump.nvim

Navigate Java logs in any Neovim terminal buffer. Jump between errors, warnings, and class mentions, and open the corresponding source files without leaving Neovim — IntelliJ-style clickable classes for build/test/server output.

Tested on Neovim 0.10+ and LazyVim. Works in any `buftype=terminal` buffer (`:terminal`, Snacks, toggleterm, etc.).

## Features

- `]e` / `[e` — jump between **error** lines (`ERROR`, `SEVERE`, `FATAL`, stack-trace frames, `Caused by:`, `Exception in thread`).
- `]w` / `[w` — jump between **warning** lines (`WARN`, `WARNING`).
- `]c` / `[c` — jump between **class mentions** in stack traces and method-signature lines (Spring/reflection dumps too).
- `]]` / `[[` — jump between entries of any kind.
- `gd` / `go` / `gf` / `gF` — open the project source file for the class under cursor (multi-window aware: opens in a non-terminal split, terminal stays visible).
- Theme-aware highlights — error and warn link to your `DiagnosticError` / `DiagnosticWarn`; classes link to `@markup.link` (blue + underline in most themes).

## Install (lazy.nvim)

```lua
{
  "dmitrii-cernev/logjump.nvim",
  event = "VeryLazy",
  opts = {},
}
```

`event = "VeryLazy"` ensures the plugin is loaded before any `:terminal` is opened. If you only ever open terminals manually after startup, `cmd = { "LogjumpIndex" }` plus `keys = { ... }` also works.

## Usage

1. Open a terminal in Neovim and run something that produces Java log output (`mvn test`, `./gradlew run`, a Spring Boot server, etc.).
2. Press `<C-\><C-n>` to enter terminal-normal mode.
3. Use the keymaps below to navigate. To open a class file, run `:LogjumpIndex` once in the project root, then `gd` on a highlighted class.

## Default keymaps (terminal-normal mode)

| Key       | Action |
|-----------|--------|
| `]e` `[e` | Next/prev error |
| `]w` `[w` | Next/prev warning |
| `]c` `[c` | Next/prev class mention |
| `]]` `[[` | Next/prev entry of any kind |
| `gd` `go` | Open class under cursor in another window |
| `gf`      | Open class; falls back to built-in `gf` if no class match |
| `gF`      | Open class at the line number from `(File.java:42)` |

To opt out of defaults and bind your own:

```lua
{ "dmitrii-cernev/logjump.nvim",
  opts = { keymaps = false },
  keys = {
    { "]e", function() require("logjump").next("error") end, mode = "n",
      desc = "Next error" },
    { "[e", function() require("logjump").prev("error") end, mode = "n",
      desc = "Prev error" },
    -- ...
  },
}
```

## User commands

| Command | Description |
|---------|-------------|
| `:LogjumpIndex`   | Build the project Java class index (run once per project) |
| `:LogjumpReindex` | Rebuild the index from scratch |
| `:LogjumpInfo`    | Show project root, indexed file count, current buffer match counts |
| `:LogjumpToggle`  | Attach/detach the plugin in the current terminal buffer |

The index is built async via `ripgrep` (with a `vim.fs.dir` fallback if `rg` is missing). Saving any `*.java` file inside the project refreshes its entry incrementally.

## Configuration

Defaults:

```lua
require("logjump").setup({
  keymaps = true,            -- false to skip default mappings
  wrap = false,              -- wrap-around at first/last entry
  auto_index = true,         -- auto-build the class index on VimEnter,
                             -- TermOpen, or *.java BufReadPost when a
                             -- Java project (pom.xml / build.gradle) is
                             -- detected. Set false to require :LogjumpIndex.
  highlights = {
    error = "DiagnosticError",
    warn  = "DiagnosticWarn",
    class = nil,             -- defaults to @markup.link (or Underlined)
  },
})
```

## How class resolution works

The plugin recognizes two contexts on a log line:

1. **Stack-trace frames** — `at com.foo.bar.MyClass.method(MyClass.java:42)`. Both the FQN and the file form are extracted.
2. **Method-signature lines** — anything containing `<id>.<UpperClass>.<lowerMethod>(`, e.g. Spring's request-mapping logs or reflection dumps. All FQN-shaped tokens (return type, method owner, parameter types) are highlighted.

Plain prose with dots (`see com.example.foo for details`) is intentionally ignored — there's no method-signature anchor.

`gd` / `gf` resolve the FQN against the project index. If the FQN is unique, the file opens immediately; if multiple files share a simple name, you get a `vim.ui.select` picker.

## Limitations / out of scope

- Java only.
- Highlights refresh on terminal-normal mode entry and on debounced `WinScrolled` — not while output is actively streaming.
- Buffers larger than 50k lines are scanned viewport-only (no full-buffer fallback).

## Development

```bash
make test    # runs all specs via plenary in headless Neovim
```

The plugin has no runtime dependencies beyond Neovim. `ripgrep` is recommended for fast indexing on large projects but isn't required.

## License

MIT.
