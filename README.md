# logjump.nvim

A Neovim plugin that adds error, warning, and class navigation to terminal buffers for Java logs, letting you jump between diagnostics and class references in build/test output without leaving Neovim.

## Install (lazy.nvim)

```lua
{
  "yourname/logjump.nvim",
  event = "TermOpen",
  opts = {},
}
```

## Default keymaps (terminal-normal mode)

| Key | Action |
|---|---|
| `]e` `[e` | next/prev error |
| `]w` `[w` | next/prev warning |
| `]c` `[c` | next/prev class |
| `]]` `[[` | next/prev entry of any kind |
| `gd` `go` | open class file |
| `gf` | open class, fallback to built-in `gf` |
| `gF` | open class at line |

## Commands

`:LogjumpIndex`, `:LogjumpReindex`, `:LogjumpInfo`, `:LogjumpToggle`
