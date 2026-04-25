# logjump.nvim Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a Neovim plugin (`logjump.nvim`) that, in any terminal buffer in normal mode, lets the user jump between Java error/warning/class log entries with `]e`/`[e`, `]w`/`[w`, `]c`/`[c`, and open project class files via `gd`/`gf`/`gF`/`go` with IntelliJ-style highlighting.

**Architecture:** Pure Lua plugin organized as small focused modules under `lua/logjump/`. Highlights are applied per-buffer extmarks on terminal-normal mode entry, scanning only viewport+margin to stay fast on huge logs. A project index of Java files (built via `rg`, refreshed on save) backs lazy class resolution on `gd`.

**Tech Stack:** Lua, Neovim 0.10+ API (`vim.api`, `vim.uv`, `vim.system`, extmarks, namespaces), `ripgrep` (with `vim.fs.find` fallback), `plenary.nvim` for tests, lazy.nvim for distribution.

**Design reference:** `docs/plans/2026-04-25-logjump-nvim-design.md`

---

## Conventions

- Every module returns a single table `M`. No globals.
- Tests live under `tests/spec/` and load with plenary's busted runner.
- All tests run via:
  ```bash
  nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/spec/ {minimal_init = 'tests/minimal_init.lua'}"
  ```
- Commit after each task. Commit messages use Conventional Commits (`feat:`, `test:`, `chore:`, `refactor:`).
- Use TDD where feasible: failing test → minimal impl → green → commit.

---

## Task 1: Project scaffolding

**Files:**
- Create: `lua/logjump/init.lua`
- Create: `lua/logjump/config.lua`
- Create: `tests/minimal_init.lua`
- Create: `tests/spec/smoke_spec.lua`
- Create: `Makefile`
- Create: `.gitignore`
- Create: `README.md` (minimal — title + one-paragraph description)

**Step 1: Create `.gitignore`**

```
.tests/
*.log
```

**Step 2: Create `tests/minimal_init.lua`**

This bootstraps plenary into Neovim's runtimepath for headless tests. It clones plenary into `.tests/plenary.nvim/` if missing.

```lua
local plenary_path = vim.fn.stdpath("data") .. "/site/pack/vendor/start/plenary.nvim"
if vim.fn.isdirectory(plenary_path) == 0 then
  plenary_path = vim.fn.getcwd() .. "/.tests/plenary.nvim"
  if vim.fn.isdirectory(plenary_path) == 0 then
    vim.fn.system({
      "git", "clone", "--depth=1",
      "https://github.com/nvim-lua/plenary.nvim",
      plenary_path,
    })
  end
end

vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(plenary_path)
vim.cmd("runtime plugin/plenary.vim")
```

**Step 3: Create `Makefile`**

```makefile
.PHONY: test
test:
	nvim --headless -u tests/minimal_init.lua \
		-c "PlenaryBustedDirectory tests/spec/ {minimal_init = 'tests/minimal_init.lua'}"
```

**Step 4: Create `lua/logjump/config.lua` (minimal stub)**

```lua
local M = {}

M.defaults = {
  keymaps = true,
  wrap = false,
  highlights = {
    error = "DiagnosticError",
    warn = "DiagnosticWarn",
    class = nil, -- resolved at runtime: @markup.link or Underlined
  },
  patterns = nil, -- reserved for future
}

M.options = vim.deepcopy(M.defaults)

function M.setup(user)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), user or {})
  return M.options
end

return M
```

**Step 5: Create `lua/logjump/init.lua` (minimal stub)**

```lua
local M = {}

function M.setup(opts)
  require("logjump.config").setup(opts)
end

return M
```

**Step 6: Write failing smoke test `tests/spec/smoke_spec.lua`**

```lua
describe("logjump", function()
  it("loads and exposes setup", function()
    local ok, mod = pcall(require, "logjump")
    assert.is_true(ok)
    assert.is_function(mod.setup)
  end)

  it("merges user config", function()
    local config = require("logjump.config")
    config.setup({ wrap = true })
    assert.is_true(config.options.wrap)
  end)
end)
```

**Step 7: Run tests**

Run: `make test`
Expected: 2 passing.

**Step 8: Commit**

```bash
git add -A
git commit -m "chore: scaffold plugin layout and plenary test harness"
```

---

## Task 2: Patterns module — error/warn/stack-trace matchers

**Files:**
- Create: `lua/logjump/patterns.lua`
- Create: `tests/spec/patterns_spec.lua`

**Goal:** Single combined matcher: given a line, return a list of `{kind, s, e, text, fqn?}`.

- `kind = "error"`: line contains `ERROR|SEVERE|FATAL` token, OR matches stack-trace structural lines.
- `kind = "warn"`: line contains `WARN|WARNING`.
- `kind = "class"`: stack-trace style — FQN (`com.foo.Bar`) inside a stack frame, OR `MyClass.java` in `at …(MyClass.java:42)`.

**Stack-trace structural lines** (whole-line match → emits one `error` record at col 0):
- `^%s*at%s+[%w%._$]+%(.-%)$`
- `^%s*Caused by:%s+`
- `^Exception in thread%s+`
- `^%s*%.%.%.%s+%d+%s+more%s*$`

**Class extraction (only inside an `at` frame line, to stay strictly stack-trace style):**
- FQN: capture `[a-z][%w_]*(%.[a-z][%w_]*)*%.[A-Z][%w_$]*` before `(` — i.e. `com.foo.bar.MyClass`.
- File-form: capture `[A-Z][%w_]*%.java` between `(` and `:` — i.e. `MyClass.java`.

**Step 1: Write failing tests `tests/spec/patterns_spec.lua`**

```lua
local P = require("logjump.patterns")

describe("patterns.scan_line", function()
  it("matches ERROR level", function()
    local r = P.scan_line("2026-04-25 12:00:00 ERROR  o.s.Foo - boom")
    assert.same("error", r[1].kind)
  end)

  it("matches SEVERE and FATAL", function()
    assert.same("error", P.scan_line("SEVERE: x")[1].kind)
    assert.same("error", P.scan_line("FATAL ouch")[1].kind)
  end)

  it("matches WARN and WARNING", function()
    assert.same("warn", P.scan_line("12:00 WARN x")[1].kind)
    assert.same("warn", P.scan_line("WARNING: x")[1].kind)
  end)

  it("matches stack-trace 'at' frame as error and extracts FQN + file", function()
    local r = P.scan_line("\tat com.foo.bar.MyClass.method(MyClass.java:42)")
    local kinds = {}
    for _, m in ipairs(r) do kinds[#kinds+1] = m.kind end
    assert.is_true(vim.tbl_contains(kinds, "error"))
    assert.is_true(vim.tbl_contains(kinds, "class"))
    -- FQN class record carries fqn
    local fqn
    for _, m in ipairs(r) do if m.kind == "class" and m.fqn then fqn = m.fqn end end
    assert.same("com.foo.bar.MyClass", fqn)
  end)

  it("matches Caused by:", function()
    local r = P.scan_line("Caused by: java.lang.RuntimeException: x")
    assert.same("error", r[1].kind)
  end)

  it("matches Exception in thread", function()
    local r = P.scan_line('Exception in thread "main" java.lang.NullPointerException')
    assert.same("error", r[1].kind)
  end)

  it("matches ... N more", function()
    assert.same("error", P.scan_line("\t... 12 more")[1].kind)
  end)

  it("does not match plain text", function()
    assert.same({}, P.scan_line("hello world"))
  end)

  it("caps very long lines at 1000 chars", function()
    local long = string.rep("x", 2000) .. " ERROR boom"
    assert.same({}, P.scan_line(long))
  end)
end)
```

**Step 2: Run — expect failure**

Run: `make test`
Expected: FAIL — `module 'logjump.patterns' not found`.

**Step 3: Implement `lua/logjump/patterns.lua`**

```lua
local M = {}

local MAX_LINE = 1000

-- Whole-line "structural" stack-trace markers (kind = "error", col 0..#line).
local STRUCT = {
  "^%s*at%s+[%w_%$%.]+%(.-%)%s*$",
  "^%s*Caused by:%s+",
  "^Exception in thread%s+",
  "^%s*%.%.%.%s+%d+%s+more%s*$",
}

-- Substring "level" markers. Word boundary approximated via surrounding non-word chars.
local LEVEL_PATTERNS = {
  { kind = "error", pat = "()ERROR()" },
  { kind = "error", pat = "()SEVERE()" },
  { kind = "error", pat = "()FATAL()" },
  { kind = "warn",  pat = "()WARNING()" },
  { kind = "warn",  pat = "()WARN()" },
}

local function is_word_boundary(line, s, e)
  local before = s == 1 or line:sub(s-1, s-1):match("[^%w_]")
  local after  = e > #line or line:sub(e, e):match("[^%w_]")
  return before and after
end

-- Scan a single line, return an array of match records:
-- { kind = "error"|"warn"|"class", s = 1-based start col,
--   e = exclusive end col, text = string, fqn = string|nil }
function M.scan_line(line)
  if not line or line == "" then return {} end
  if #line > MAX_LINE then return {} end

  local out = {}

  -- 1) Structural stack-trace lines (always error).
  local is_struct_at = false
  for _, pat in ipairs(STRUCT) do
    if line:match(pat) then
      out[#out+1] = { kind = "error", s = 1, e = #line + 1, text = line }
      if pat:sub(1, 7) == "^%s*at%s" then is_struct_at = true end
      break
    end
  end

  -- 2) Level markers (only if not already a structural error line).
  if #out == 0 then
    for _, lp in ipairs(LEVEL_PATTERNS) do
      local s, e = line:find(lp.pat)
      if s then
        -- s/e from () captures: s == match start, e == one past end
        if is_word_boundary(line, s, e - 1) then
          out[#out+1] = { kind = lp.kind, s = s, e = e, text = line:sub(s, e - 1) }
          break
        end
      end
    end
  end

  -- 3) Class extraction — only inside an "at" frame.
  if is_struct_at then
    -- FQN: longest `lower.lower….Upper` before `(`
    local paren = line:find("%(")
    if paren then
      -- match within the slice before `(`
      local slice = line:sub(1, paren - 1)
      -- iterate and pick the rightmost FQN-shaped token
      local fqn_pat = "([a-z][%w_]*(?:%.[a-z][%w_]*)*%.[A-Z][%w_%$]*)"
      -- Lua patterns lack non-capturing groups; do a manual find:
      local i = 1
      local last_s, last_e, last_text
      while i <= #slice do
        local s = slice:find("[a-z]", i)
        if not s then break end
        -- try to extend as lower(.lower)*.Upper[id]
        local e = s
        local cur = s
        local valid = false
        local last_dot = nil
        while true do
          local seg_s, seg_e = slice:find("^[a-z][%w_]*", cur)
          if not seg_s then break end
          cur = seg_e + 1
          if slice:sub(cur, cur) == "." then
            local up_s, up_e = slice:find("^[A-Z][%w_%$]*", cur + 1)
            if up_s then
              -- could be the final component; record candidate
              valid = true
              last_dot = cur
              e = up_e
              cur = up_e + 1
              break
            else
              cur = cur + 1
              -- continue lower segment chain
            end
          else
            break
          end
        end
        if valid then
          last_s, last_e, last_text = s, e, slice:sub(s, e)
        end
        i = (last_e or s) + 1
      end
      if last_s then
        out[#out+1] = {
          kind = "class", s = last_s, e = last_e + 1,
          text = last_text, fqn = last_text,
        }
      end
    end

    -- File-form: MyClass.java between `(` and `:` or `)`
    local fs, fe, fname = line:find("(%u[%w_]*%.java)")
    if fs then
      out[#out+1] = { kind = "class", s = fs, e = fe + 1, text = fname }
    end
  end

  return out
end

return M
```

> **Note:** Lua patterns have no non-capturing groups; the FQN extraction is implemented as a manual walk picking the rightmost valid token. Keep this loop tight — it runs per-line.

**Step 4: Run tests**

Run: `make test`
Expected: all patterns_spec tests pass.

**Step 5: Commit**

```bash
git add lua/logjump/patterns.lua tests/spec/patterns_spec.lua
git commit -m "feat(patterns): match error/warn levels and stack-trace classes"
```

---

## Task 3: Project root detection

**Files:**
- Create: `lua/logjump/project.lua`
- Create: `tests/spec/project_spec.lua`

**Step 1: Write failing tests**

```lua
local Project = require("logjump.project")

local function mkproject(markers)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/sub/deep", "p")
  for _, name in ipairs(markers) do
    local f = io.open(dir .. "/" .. name, "w"); f:write(""); f:close()
  end
  return dir
end

describe("project.find_root", function()
  it("finds pom.xml from nested dir", function()
    local root = mkproject({"pom.xml"})
    assert.same(root, Project.find_root(root .. "/sub/deep"))
  end)
  it("finds build.gradle", function()
    local root = mkproject({"build.gradle"})
    assert.same(root, Project.find_root(root .. "/sub"))
  end)
  it("finds build.gradle.kts", function()
    local root = mkproject({"build.gradle.kts"})
    assert.same(root, Project.find_root(root))
  end)
  it("falls back to .git", function()
    local root = mkproject({".git"})
    assert.same(root, Project.find_root(root .. "/sub/deep"))
  end)
  it("returns nil when no marker", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    assert.is_nil(Project.find_root(dir))
  end)
end)
```

**Step 2: Run — expect failure**

**Step 3: Implement `lua/logjump/project.lua`**

```lua
local M = {}

local MARKERS = { "pom.xml", "build.gradle", "build.gradle.kts", ".git" }

function M.find_root(start)
  local found = vim.fs.find(MARKERS, { upward = true, path = start, limit = 1 })[1]
  if not found then return nil end
  return vim.fs.dirname(found)
end

return M
```

**Step 4: Run tests** — expect green.

**Step 5: Commit**

```bash
git add lua/logjump/project.lua tests/spec/project_spec.lua
git commit -m "feat(project): detect project root by maven/gradle/git markers"
```

---

## Task 4: Project index

**Files:**
- Create: `lua/logjump/index.lua`
- Create: `tests/spec/index_spec.lua`
- Create: `tests/fixtures/sample-project/pom.xml`
- Create: `tests/fixtures/sample-project/src/main/java/com/foo/bar/MyClass.java`
- Create: `tests/fixtures/sample-project/src/main/java/com/foo/Other.java`
- Create: `tests/fixtures/sample-project/src/main/java/com/baz/MyClass.java` (same simple name as above — for ambiguity tests)

**Sample java file content** — minimal but valid-looking, e.g.:
```java
package com.foo.bar;
public class MyClass {}
```
(Adjust package per directory.)

**Index API:**

- `index.build(root, cb)` — async, calls `cb({by_fqn = {...}, by_simple = {...}, count = N})`.
- `index.refresh_file(path)` — re-derive FQN from package declaration; update both maps.
- `index.get(root)` — sync getter; returns nil if not built yet.

FQN derivation: read first ~30 lines, find `^%s*package%s+([%w%._]+)%s*;`. FQN = `package + "." + basename(file, ".java")`. If no package line, FQN = basename only.

**Step 1: Create fixture files** (commit them with the test).

**Step 2: Write failing tests**

```lua
local Index = require("logjump.index")
local fixture = vim.fn.fnamemodify("tests/fixtures/sample-project", ":p")

describe("index", function()
  it("indexes Java files by FQN and simple name", function()
    local done, result = false, nil
    Index.build(fixture, function(r) done, result = true, r end)
    vim.wait(5000, function() return done end)
    assert.is_true(done)
    assert.is_truthy(result.by_fqn["com.foo.bar.MyClass"])
    assert.is_truthy(result.by_fqn["com.foo.Other"])
    assert.is_truthy(result.by_fqn["com.baz.MyClass"])
    assert.equals(2, #result.by_simple["MyClass"]) -- ambiguous
    assert.equals(1, #result.by_simple["Other"])
  end)

  it("refresh_file updates a single entry", function()
    local done = false
    Index.build(fixture, function() done = true end)
    vim.wait(5000, function() return done end)
    local path = fixture .. "/src/main/java/com/foo/Other.java"
    Index.refresh_file(fixture, path)
    assert.is_truthy(Index.get(fixture).by_fqn["com.foo.Other"])
  end)
end)
```

**Step 3: Run — expect failure**

**Step 4: Implement `lua/logjump/index.lua`**

```lua
local M = {}

local cache = {} -- root -> { by_fqn, by_simple, count }

local function fqn_for(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local pkg
  for _ = 1, 30 do
    local line = f:read("*l")
    if not line then break end
    pkg = line:match("^%s*package%s+([%w_%.]+)%s*;")
    if pkg then break end
  end
  f:close()
  local base = path:match("([^/]+)%.java$")
  if not base then return nil end
  if pkg then return pkg .. "." .. base, base end
  return base, base
end

local function add(idx, fqn, simple, path)
  idx.by_fqn[fqn] = path
  idx.by_simple[simple] = idx.by_simple[simple] or {}
  table.insert(idx.by_simple[simple], path)
  idx.count = idx.count + 1
end

local function ingest_paths(root, paths, cb)
  local idx = { by_fqn = {}, by_simple = {}, count = 0 }
  for _, p in ipairs(paths) do
    if p ~= "" then
      local fqn, simple = fqn_for(p)
      if fqn then add(idx, fqn, simple, p) end
    end
  end
  cache[root] = idx
  if cb then cb(idx) end
end

local function fallback_walk(root, cb)
  local paths = {}
  for name, type_ in vim.fs.dir(root, { depth = 64 }) do
    if type_ == "file" and name:sub(-5) == ".java" then
      paths[#paths+1] = root .. "/" .. name
    end
  end
  ingest_paths(root, paths, cb)
end

function M.build(root, cb)
  if vim.fn.executable("rg") == 0 then
    vim.notify("logjump: rg not found, using slow fallback", vim.log.levels.WARN)
    return fallback_walk(root, cb)
  end
  local out = {}
  vim.system(
    { "rg", "--files", "-g", "*.java", root },
    { text = true },
    function(res)
      vim.schedule(function()
        local lines = vim.split(res.stdout or "", "\n", { plain = true })
        ingest_paths(root, lines, cb)
      end)
    end
  )
end

function M.get(root) return cache[root] end

function M.refresh_file(root, path)
  local idx = cache[root]
  if not idx then return end
  local fqn, simple = fqn_for(path)
  if not fqn then return end
  -- remove old entries pointing at this path
  for k, v in pairs(idx.by_fqn) do
    if v == path then idx.by_fqn[k] = nil end
  end
  for _, list in pairs(idx.by_simple) do
    for i = #list, 1, -1 do
      if list[i] == path then table.remove(list, i) end
    end
  end
  add(idx, fqn, simple, path)
end

return M
```

**Step 5: Run tests** — expect green.

**Step 6: Commit**

```bash
git add lua/logjump/index.lua tests/spec/index_spec.lua tests/fixtures/
git commit -m "feat(index): build async Java FQN index via ripgrep"
```

---

## Task 5: Resolver

**Files:**
- Create: `lua/logjump/resolver.lua`
- Create: `tests/spec/resolver_spec.lua`

API:
- `resolver.resolve(idx, token)` — returns `{ paths = {...}, ambiguous = bool }`. Token can be FQN or simple name or `MyClass.java`.

**Step 1: Failing tests**

```lua
local Index = require("logjump.index")
local Resolver = require("logjump.resolver")
local fixture = vim.fn.fnamemodify("tests/fixtures/sample-project", ":p")

describe("resolver", function()
  local idx
  before_each(function()
    local done = false
    Index.build(fixture, function(r) idx, done = r, true end)
    vim.wait(5000, function() return done end)
  end)

  it("resolves FQN uniquely", function()
    local r = Resolver.resolve(idx, "com.foo.bar.MyClass")
    assert.equals(1, #r.paths)
    assert.is_false(r.ambiguous)
  end)

  it("resolves simple name with ambiguity", function()
    local r = Resolver.resolve(idx, "MyClass")
    assert.equals(2, #r.paths)
    assert.is_true(r.ambiguous)
  end)

  it("resolves File.java form", function()
    local r = Resolver.resolve(idx, "Other.java")
    assert.equals(1, #r.paths)
  end)

  it("returns empty for unknown", function()
    local r = Resolver.resolve(idx, "Nope")
    assert.equals(0, #r.paths)
  end)
end)
```

**Step 2: Implement**

```lua
local M = {}

function M.resolve(idx, token)
  if not idx or not token then return { paths = {}, ambiguous = false } end
  if token:find("%.") and not token:find("%.java$") then
    local p = idx.by_fqn[token]
    return { paths = p and { p } or {}, ambiguous = false }
  end
  local simple = token:gsub("%.java$", "")
  local list = idx.by_simple[simple] or {}
  return { paths = vim.deepcopy(list), ambiguous = #list > 1 }
end

return M
```

**Step 3: Run tests, then commit**

```bash
git add lua/logjump/resolver.lua tests/spec/resolver_spec.lua
git commit -m "feat(resolver): resolve FQN and simple names against index"
```

---

## Task 6: Scanner

**Files:**
- Create: `lua/logjump/scanner.lua`
- Create: `tests/spec/scanner_spec.lua`

**API:**
- `scanner.scan_range(bufnr, lo, hi)` — scans `[lo, hi]` (1-based, inclusive), returns array of match records `{kind, line, col_start, col_end, text, fqn?}` (1-based line numbers).
- `scanner.scan_window(bufnr)` — derives `[w0-200, w$+200]` from current window for `bufnr`, calls `scan_range`, dedups against per-buffer `_scanned` ranges keyed by `b:changedtick`. Stores all records in `vim.b[bufnr].logjump_records` (kept sorted by `(line, col_start)`).
- `scanner.records(bufnr)` — get records table; ensures `{error = {}, warn = {}, class = {}}` shape.
- `scanner.reset(bufnr)` — clear records and scanned ranges (used after `clear`/wipeout).

Use `nvim_buf_get_lines` once per scan; iterate; call `patterns.scan_line` per line.

**Step 1: Failing tests**

```lua
local Scanner = require("logjump.scanner")

describe("scanner", function()
  it("scans a buffer range and returns kind-bucketed records", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "hello",
      "12:00 ERROR boom",
      "    at com.foo.bar.MyClass.x(MyClass.java:1)",
      "WARN slow",
    })
    Scanner.scan_range(buf, 1, 4)
    local r = Scanner.records(buf)
    assert.equals(2, #r.error) -- ERROR line + 'at' line
    assert.equals(1, #r.warn)
    assert.equals(1, #r.class) -- FQN match (file-form match too — adjust if both)
  end)

  it("dedupes within same changedtick", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ERROR x" })
    Scanner.scan_range(buf, 1, 1)
    Scanner.scan_range(buf, 1, 1) -- second call no-ops
    assert.equals(1, #Scanner.records(buf).error)
  end)
end)
```

> **Note:** Adjust the `class` count assertion to match what `patterns.scan_line` actually emits for that line (FQN + file-form ⇒ 2). Run once, then update.

**Step 2: Implement `lua/logjump/scanner.lua`**

```lua
local Patterns = require("logjump.patterns")
local M = {}

local function state(bufnr)
  local s = vim.b[bufnr].logjump_state
  if not s then
    s = { tick = -1, ranges = {}, records = { error = {}, warn = {}, class = {} } }
    vim.b[bufnr].logjump_state = s
  end
  return s
end

local function reset_if_stale(s, tick)
  if s.tick ~= tick then
    s.tick = tick
    s.ranges = {}
    s.records = { error = {}, warn = {}, class = {} }
  end
end

local function already_scanned(s, lo, hi)
  for _, r in ipairs(s.ranges) do
    if lo >= r[1] and hi <= r[2] then return true end
  end
  return false
end

local function add_range(s, lo, hi)
  s.ranges[#s.ranges+1] = { lo, hi }
end

local function insert_sorted(list, rec)
  -- linear insertion; logs are append-mostly so usually appends at end
  local i = #list
  while i > 0 and (list[i].line > rec.line or
                   (list[i].line == rec.line and list[i].col_start > rec.col_start)) do
    i = i - 1
  end
  table.insert(list, i + 1, rec)
end

function M.scan_range(bufnr, lo, hi)
  local s = state(bufnr)
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)
  reset_if_stale(s, tick)
  if already_scanned(s, lo, hi) then return end

  local lines = vim.api.nvim_buf_get_lines(bufnr, lo - 1, hi, false)
  for i, line in ipairs(lines) do
    local lnum = lo + i - 1
    for _, m in ipairs(Patterns.scan_line(line)) do
      local rec = {
        kind = m.kind, line = lnum,
        col_start = m.s - 1, col_end = m.e - 1,
        text = m.text, fqn = m.fqn,
      }
      insert_sorted(s.records[m.kind], rec)
    end
  end
  add_range(s, lo, hi)
end

function M.scan_window(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_buf(win) ~= bufnr then return end
  local total = vim.api.nvim_buf_line_count(bufnr)
  local w0 = vim.fn.line("w0")
  local w1 = vim.fn.line("w$")
  local lo = math.max(1, w0 - 200)
  local hi = math.min(total, w1 + 200)
  if hi >= lo then M.scan_range(bufnr, lo, hi) end
end

function M.records(bufnr) return state(bufnr).records end

function M.reset(bufnr)
  vim.b[bufnr].logjump_state = nil
end

return M
```

**Step 3: Run tests, adjust class-count assertion if needed, then green, then commit**

```bash
git add lua/logjump/scanner.lua tests/spec/scanner_spec.lua
git commit -m "feat(scanner): viewport+margin range scan with per-tick dedup"
```

---

## Task 7: Highlights

**Files:**
- Create: `lua/logjump/highlight.lua`
- Create: `tests/spec/highlight_spec.lua`

**API:**
- `highlight.setup_groups()` — defines `LogjumpError`, `LogjumpWarn`, `LogjumpClass` with `default = true` link to configured targets. For class default, prefer `@markup.link` if it has any styling, else `Underlined`.
- `highlight.namespace()` — returns `nvim_create_namespace("logjump")` (cached).
- `highlight.apply(bufnr, records, lo, hi)` — clears namespace in `[lo-1, hi]` rows, then sets one extmark per record in that range.
- Autocmd on `ColorScheme` re-runs `setup_groups()`.

**Step 1: Failing test**

```lua
local Hl = require("logjump.highlight")

describe("highlight", function()
  it("applies extmarks for given records", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ERROR boom" })
    Hl.setup_groups()
    Hl.apply(buf, {
      error = {{ kind = "error", line = 1, col_start = 6, col_end = 10 }},
      warn = {}, class = {},
    }, 1, 1)
    local marks = vim.api.nvim_buf_get_extmarks(buf, Hl.namespace(), 0, -1, {})
    assert.equals(1, #marks)
  end)

  it("setup_groups defines LogjumpError linked to a real group", function()
    Hl.setup_groups()
    local hl = vim.api.nvim_get_hl(0, { name = "LogjumpError", link = true })
    assert.is_truthy(hl)
  end)
end)
```

**Step 2: Implement `lua/logjump/highlight.lua`**

```lua
local M = {}

local NS_NAME = "logjump"
local ns

function M.namespace()
  ns = ns or vim.api.nvim_create_namespace(NS_NAME)
  return ns
end

local function class_default()
  local hl = vim.api.nvim_get_hl(0, { name = "@markup.link" })
  if hl and next(hl) then return "@markup.link" end
  return "Underlined"
end

function M.setup_groups()
  local cfg = require("logjump.config").options.highlights
  vim.api.nvim_set_hl(0, "LogjumpError", { link = cfg.error or "DiagnosticError", default = true })
  vim.api.nvim_set_hl(0, "LogjumpWarn",  { link = cfg.warn  or "DiagnosticWarn",  default = true })
  vim.api.nvim_set_hl(0, "LogjumpClass", { link = cfg.class or class_default(),    default = true })
end

local KIND_TO_HL = {
  error = "LogjumpError",
  warn  = "LogjumpWarn",
  class = "LogjumpClass",
}

function M.apply(bufnr, records, lo, hi)
  local nsid = M.namespace()
  vim.api.nvim_buf_clear_namespace(bufnr, nsid, lo - 1, hi)
  for kind, list in pairs(records) do
    local hl = KIND_TO_HL[kind]
    for _, r in ipairs(list) do
      if r.line >= lo and r.line <= hi then
        pcall(vim.api.nvim_buf_set_extmark, bufnr, nsid, r.line - 1, r.col_start, {
          end_col = r.col_end,
          hl_group = hl,
        })
      end
    end
  end
end

return M
```

**Step 3: Run tests, commit**

```bash
git add lua/logjump/highlight.lua tests/spec/highlight_spec.lua
git commit -m "feat(highlight): theme-driven highlight groups with extmark application"
```

---

## Task 8: Jump module

**Files:**
- Create: `lua/logjump/jump.lua`
- Create: `tests/spec/jump_spec.lua`

**API:**
- `jump.next(kind)` / `jump.prev(kind)` — binary search records sorted list for first record after/before cursor; move cursor (`nvim_win_set_cursor`) to its `(line, col_start)`. For `kind ~= "class"` snap col to 0. If no record and `wrap` enabled, wrap.

**Step 1: Failing test**

```lua
local Scanner = require("logjump.scanner")
local Jump    = require("logjump.jump")

describe("jump", function()
  it("moves to next error", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "ok", "ERROR a", "ok", "ERROR b",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 4)
    vim.api.nvim_win_set_cursor(0, {1, 0})
    Jump.next("error")
    assert.same({2, 0}, vim.api.nvim_win_get_cursor(0))
    Jump.next("error")
    assert.same({4, 0}, vim.api.nvim_win_get_cursor(0))
  end)

  it("prev moves backward", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {"ERROR a", "ok", "ERROR b"})
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 3)
    vim.api.nvim_win_set_cursor(0, {3, 0})
    Jump.prev("error")
    assert.same({1, 0}, vim.api.nvim_win_get_cursor(0))
  end)
end)
```

**Step 2: Implement `lua/logjump/jump.lua`**

```lua
local Scanner = require("logjump.scanner")
local Config  = require("logjump.config")
local M = {}

local function lower_bound(list, line, col)
  local lo, hi = 1, #list + 1
  while lo < hi do
    local mid = (lo + hi) // 2
    local r = list[mid]
    if r.line < line or (r.line == line and r.col_start <= col) then
      lo = mid + 1
    else
      hi = mid
    end
  end
  return lo
end

local function upper_bound_before(list, line, col)
  local lo, hi = 0, #list
  while lo < hi do
    local mid = (lo + hi + 1) // 2
    local r = list[mid]
    if r.line < line or (r.line == line and r.col_start < col) then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return lo -- 0 means none
end

local function move(bufnr, list, idx, kind)
  if idx < 1 or idx > #list then return false end
  local r = list[idx]
  local col = (kind == "class") and r.col_start or 0
  vim.api.nvim_win_set_cursor(0, { r.line, col })
  return true
end

function M.next(kind)
  local bufnr = vim.api.nvim_get_current_buf()
  Scanner.scan_window(bufnr)
  local list = Scanner.records(bufnr)[kind]
  local cur = vim.api.nvim_win_get_cursor(0)
  local idx = lower_bound(list, cur[1], cur[2])
  if idx > #list and Config.options.wrap then idx = 1 end
  return move(bufnr, list, idx, kind)
end

function M.prev(kind)
  local bufnr = vim.api.nvim_get_current_buf()
  Scanner.scan_window(bufnr)
  local list = Scanner.records(bufnr)[kind]
  local cur = vim.api.nvim_win_get_cursor(0)
  local idx = upper_bound_before(list, cur[1], cur[2])
  if idx == 0 and Config.options.wrap then idx = #list end
  return move(bufnr, list, idx, kind)
end

return M
```

**Step 3: Run tests, commit**

```bash
git add lua/logjump/jump.lua tests/spec/jump_spec.lua
git commit -m "feat(jump): binary-search next/prev navigation across kinds"
```

---

## Task 9: Open module

**Files:**
- Create: `lua/logjump/open.lua`
- Create: `tests/spec/open_spec.lua`

**Behavior:**
- `open.under_cursor({with_line = bool})`:
  1. Find class match record at current cursor position; if none, fall back to `<cWORD>` token.
  2. Resolve via index. If empty: notify and return false. If multiple: `vim.ui.select`. If single: open directly.
  3. Open: prefer `wincmd p` non-terminal window; if current window is the only window, `:vsplit`.
  4. `:edit` resolved path. If `with_line`, parse `:<digits>` after the token on the same line and `:<line>` jump.
  5. Returns true if a file was opened.

**Step 1: Failing test (uses fixture project)**

```lua
local Index    = require("logjump.index")
local Resolver = require("logjump.resolver")
local Open     = require("logjump.open")
local Scanner  = require("logjump.scanner")

local fixture = vim.fn.fnamemodify("tests/fixtures/sample-project", ":p")

describe("open.under_cursor", function()
  it("opens FQN class in another window", function()
    local done, idx = false, nil
    Index.build(fixture, function(r) idx, done = r, true end)
    vim.wait(5000, function() return done end)
    Open._set_index_for_test(fixture, idx)

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "    at com.foo.bar.MyClass.x(MyClass.java:1)",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 1)
    -- Place cursor on the FQN
    vim.api.nvim_win_set_cursor(0, { 1, 12 }) -- inside com.foo.bar.MyClass
    local opened = Open.under_cursor({ root = fixture })
    assert.is_true(opened)
    local cur_buf_name = vim.api.nvim_buf_get_name(0)
    assert.is_truthy(cur_buf_name:match("MyClass.java$"))
  end)
end)
```

**Step 2: Implement `lua/logjump/open.lua`**

```lua
local Scanner  = require("logjump.scanner")
local Resolver = require("logjump.resolver")
local Index    = require("logjump.index")
local Project  = require("logjump.project")

local M = {}

local _test_index_override -- table[root] = idx

function M._set_index_for_test(root, idx) _test_index_override = { [root] = idx } end

local function get_index(root)
  if _test_index_override and _test_index_override[root] then
    return _test_index_override[root]
  end
  return Index.get(root)
end

local function class_at_cursor(bufnr)
  local cur = vim.api.nvim_win_get_cursor(0)
  local line, col = cur[1], cur[2]
  local recs = Scanner.records(bufnr).class
  for _, r in ipairs(recs) do
    if r.line == line and col >= r.col_start and col < r.col_end then
      return r
    end
  end
  -- fallback: cWORD on this line
  local cword = vim.fn.expand("<cWORD>")
  if cword and cword ~= "" then
    return { text = cword:gsub("[^%w_%.%$]", ""), line = line }
  end
  return nil
end

local function pick_target_win()
  -- Prefer last accessed non-terminal window
  local cur = vim.api.nvim_get_current_win()
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if w ~= cur then
      local b = vim.api.nvim_win_get_buf(w)
      if vim.bo[b].buftype ~= "terminal" then return w end
    end
  end
  vim.cmd("vsplit")
  return vim.api.nvim_get_current_win()
end

local function line_after(bufnr, line, col_end)
  local lines = vim.api.nvim_buf_get_lines(bufnr, line - 1, line, false)
  if not lines[1] then return nil end
  local tail = lines[1]:sub(col_end + 1, col_end + 16)
  return tonumber(tail:match("^:(%d+)") or tail:match("^%(.-:(%d+)%)"))
end

function M.under_cursor(opts)
  opts = opts or {}
  local bufnr = vim.api.nvim_get_current_buf()
  local rec = class_at_cursor(bufnr)
  if not rec or not rec.text then
    vim.notify("logjump: no class under cursor", vim.log.levels.INFO)
    return false
  end
  local root = opts.root or Project.find_root(vim.fn.getcwd())
  if not root then
    vim.notify("logjump: project root not found", vim.log.levels.WARN)
    return false
  end
  local idx = get_index(root)
  if not idx then
    vim.notify("logjump: index not built — run :LogjumpIndex", vim.log.levels.WARN)
    return false
  end
  local res = Resolver.resolve(idx, rec.text)
  if #res.paths == 0 then
    vim.notify("logjump: " .. rec.text .. " not found in project", vim.log.levels.INFO)
    return false
  end
  local function open_path(path)
    local stat = vim.uv.fs_stat(path)
    if not stat then
      Index.refresh_file(root, path) -- drops stale entry
      vim.notify("logjump: file vanished: " .. path, vim.log.levels.WARN)
      return false
    end
    local target = pick_target_win()
    vim.api.nvim_set_current_win(target)
    vim.cmd.edit(vim.fn.fnameescape(path))
    if opts.with_line and rec.col_end then
      local ln = line_after(bufnr, rec.line, rec.col_end)
      if ln then vim.api.nvim_win_set_cursor(0, { ln, 0 }) end
    end
    return true
  end
  if #res.paths == 1 then return open_path(res.paths[1]) end
  vim.ui.select(res.paths, { prompt = "Open " .. rec.text }, function(choice)
    if choice then open_path(choice) end
  end)
  return true
end

return M
```

**Step 3: Run tests, commit**

```bash
git add lua/logjump/open.lua tests/spec/open_spec.lua
git commit -m "feat(open): resolve and open class file in non-terminal window"
```

---

## Task 10: Public init — setup, autocmds, keymaps, commands

**Files:**
- Modify: `lua/logjump/init.lua`
- Create: `plugin/logjump.lua` (lazy-friendly: defers to `require("logjump").setup` if user hasn't called it)
- Create: `tests/spec/init_spec.lua`

**Behavior:**
- `setup(opts)` merges config, calls `highlight.setup_groups()`, registers autocmds:
  - `TermOpen` → attach: set `b:logjump_attached`, install buffer-local keymaps, call `Scanner.scan_window`, `Highlight.apply`.
  - `ModeChanged *:nt` (entering terminal-normal mode) → `Scanner.scan_window` + `Highlight.apply` over the scanned range.
  - `WinScrolled` (debounced 150ms) → same, only when `mode() == 'nt'`.
  - `BufWritePost *.java` → `Index.refresh_file`.
  - `ColorScheme` → `Highlight.setup_groups`.
  - `BufWipeout` → `Scanner.reset`.
- Keymaps (only on attached buffers, terminal-normal mode):
  - `]e`/`[e`/`]w`/`[w`/`]c`/`[c` → `jump.next/prev`.
  - `gd`/`go` → `open.under_cursor()`.
  - `gf`  → `open.under_cursor()`; if it returns false, run built-in `gf` (`vim.cmd.normal({"\\gf", bang=true})`).
  - `gF`  → `open.under_cursor({with_line=true})`.
- Commands:
  - `:LogjumpIndex` — build index for `Project.find_root(cwd)`.
  - `:LogjumpReindex` — same as Index but force.
  - `:LogjumpInfo` — print root, indexed count, attached buffer count, current buffer record counts.
  - `:LogjumpToggle` — flip `b:logjump_attached`; clear/redraw on toggle.

**Debounce helper** — small util in `init.lua` using `vim.defer_fn` + tick guard.

**Step 1: Implement `lua/logjump/init.lua` (full)**

```lua
local Config    = require("logjump.config")
local Highlight = require("logjump.highlight")
local Scanner   = require("logjump.scanner")
local Jump      = require("logjump.jump")
local Open      = require("logjump.open")
local Index     = require("logjump.index")
local Project   = require("logjump.project")

local M = {}

local function debounce(fn, ms)
  local timer
  return function(...)
    local args = { ... }
    if timer then timer:stop(); timer:close() end
    timer = vim.uv.new_timer()
    timer:start(ms, 0, vim.schedule_wrap(function()
      timer:close(); timer = nil
      fn(unpack(args))
    end))
  end
end

local function refresh(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then return end
  if vim.bo[bufnr].buftype ~= "terminal" then return end
  Scanner.scan_window(bufnr)
  local total = vim.api.nvim_buf_line_count(bufnr)
  local lo = math.max(1, vim.fn.line("w0") - 200)
  local hi = math.min(total, vim.fn.line("w$") + 200)
  Highlight.apply(bufnr, Scanner.records(bufnr), lo, hi)
end

local refresh_debounced = debounce(refresh, 150)

local function map(bufnr, lhs, fn, desc)
  vim.keymap.set("n", lhs, fn, { buffer = bufnr, silent = true, desc = desc })
end

local function attach(bufnr)
  if vim.b[bufnr].logjump_attached then return end
  vim.b[bufnr].logjump_attached = true
  if Config.options.keymaps then
    map(bufnr, "]e", function() Jump.next("error") end, "logjump: next error")
    map(bufnr, "[e", function() Jump.prev("error") end, "logjump: prev error")
    map(bufnr, "]w", function() Jump.next("warn")  end, "logjump: next warn")
    map(bufnr, "[w", function() Jump.prev("warn")  end, "logjump: prev warn")
    map(bufnr, "]c", function() Jump.next("class") end, "logjump: next class")
    map(bufnr, "[c", function() Jump.prev("class") end, "logjump: prev class")
    map(bufnr, "gd", function() Open.under_cursor() end, "logjump: open class")
    map(bufnr, "go", function() Open.under_cursor() end, "logjump: open class")
    map(bufnr, "gf", function()
      if not Open.under_cursor() then
        vim.cmd("normal! gf")
      end
    end, "logjump: open class or gf")
    map(bufnr, "gF", function() Open.under_cursor({ with_line = true }) end, "logjump: open class:line")
  end
  refresh(bufnr)
end

function M.next(kind) return Jump.next(kind) end
function M.prev(kind) return Jump.prev(kind) end
function M.open_under_cursor(opts) return Open.under_cursor(opts) end

local function with_root(fn)
  local root = Project.find_root(vim.fn.getcwd())
  if not root then
    vim.notify("logjump: project root not found", vim.log.levels.WARN)
    return
  end
  fn(root)
end

function M.setup(opts)
  Config.setup(opts)
  Highlight.setup_groups()

  local grp = vim.api.nvim_create_augroup("logjump", { clear = true })
  vim.api.nvim_create_autocmd("TermOpen", {
    group = grp, callback = function(ev) attach(ev.buf) end,
  })
  vim.api.nvim_create_autocmd("ModeChanged", {
    group = grp, pattern = "*:nt",
    callback = function(ev) refresh(ev.buf) end,
  })
  vim.api.nvim_create_autocmd("WinScrolled", {
    group = grp,
    callback = function()
      local buf = vim.api.nvim_get_current_buf()
      if vim.bo[buf].buftype == "terminal" and vim.api.nvim_get_mode().mode == "nt" then
        refresh_debounced(buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = grp, pattern = "*.java",
    callback = function(ev)
      local root = Project.find_root(vim.api.nvim_buf_get_name(ev.buf))
      if root then Index.refresh_file(root, vim.api.nvim_buf_get_name(ev.buf)) end
    end,
  })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = grp, callback = function() Highlight.setup_groups() end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = grp, callback = function(ev) Scanner.reset(ev.buf) end,
  })

  vim.api.nvim_create_user_command("LogjumpIndex", function()
    with_root(function(root) Index.build(root, function(r)
      vim.notify("logjump: indexed " .. r.count .. " java files")
    end) end)
  end, {})

  vim.api.nvim_create_user_command("LogjumpReindex", function()
    with_root(function(root) Index.build(root, function(r)
      vim.notify("logjump: reindexed " .. r.count .. " java files")
    end) end)
  end, {})

  vim.api.nvim_create_user_command("LogjumpInfo", function()
    local root = Project.find_root(vim.fn.getcwd())
    local idx = root and Index.get(root)
    local buf = vim.api.nvim_get_current_buf()
    local r = vim.bo[buf].buftype == "terminal" and Scanner.records(buf) or nil
    print(vim.inspect({
      root = root,
      indexed = idx and idx.count or 0,
      buftype = vim.bo[buf].buftype,
      records = r and { error = #r.error, warn = #r.warn, class = #r.class } or nil,
    }))
  end, {})

  vim.api.nvim_create_user_command("LogjumpToggle", function()
    local buf = vim.api.nvim_get_current_buf()
    if vim.bo[buf].buftype ~= "terminal" then
      vim.notify("logjump: not a terminal buffer", vim.log.levels.WARN)
      return
    end
    if vim.b[buf].logjump_attached then
      vim.b[buf].logjump_attached = false
      Scanner.reset(buf)
      vim.api.nvim_buf_clear_namespace(buf, Highlight.namespace(), 0, -1)
    else
      attach(buf)
    end
  end, {})
end

return M
```

**Step 2: Create `plugin/logjump.lua`**

```lua
if vim.g.loaded_logjump then return end
vim.g.loaded_logjump = true
-- No-op: setup is opt-in via require("logjump").setup({...}).
```

**Step 3: Add `tests/spec/init_spec.lua`**

```lua
describe("logjump.setup", function()
  it("registers user commands", function()
    require("logjump").setup({})
    local cmds = vim.api.nvim_get_commands({})
    assert.is_truthy(cmds.LogjumpIndex)
    assert.is_truthy(cmds.LogjumpInfo)
    assert.is_truthy(cmds.LogjumpToggle)
  end)
end)
```

**Step 4: Run tests, commit**

```bash
git add lua/logjump/init.lua plugin/logjump.lua tests/spec/init_spec.lua
git commit -m "feat: wire setup, autocmds, keymaps, and user commands"
```

---

## Task 11: Integration test — real `:terminal`

**File:** Create `tests/spec/integration_spec.lua`

**Step 1: Test**

```lua
describe("integration: terminal buffer", function()
  it("attaches to :terminal, scans, and ]e jumps to ERROR line", function()
    require("logjump").setup({})
    -- Open a terminal that just cats a fixture
    local fixture_log = vim.fn.tempname()
    local f = io.open(fixture_log, "w")
    f:write("line one\n")
    f:write("12:00 ERROR boom\n")
    f:write("line three\n")
    f:write("WARN slow\n")
    f:close()

    vim.cmd("terminal cat " .. fixture_log)
    local buf = vim.api.nvim_get_current_buf()

    -- Wait for output to populate
    vim.wait(2000, function()
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      for _, l in ipairs(lines) do if l:find("WARN") then return true end end
      return false
    end)

    -- Enter terminal-normal mode
    vim.cmd("stopinsert")
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-\\><C-n>", true, false, true), "x", false)

    -- Trigger refresh manually (autocmd may have fired already)
    require("logjump.scanner").scan_range(buf, 1, vim.api.nvim_buf_line_count(buf))
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    require("logjump").next("error")
    local cur = vim.api.nvim_win_get_cursor(0)
    local line = vim.api.nvim_buf_get_lines(buf, cur[1] - 1, cur[1], false)[1]
    assert.is_truthy(line:find("ERROR"))
  end)
end)
```

**Step 2: Run, commit**

```bash
git add tests/spec/integration_spec.lua
git commit -m "test: integration test against real :terminal buffer"
```

---

## Task 12: Performance test — huge log

**Files:**
- Create: `tests/spec/perf_spec.lua`

**Step 1: Test**

```lua
describe("perf", function()
  it("scans a 60k-line buffer viewport under 50ms", function()
    local buf = vim.api.nvim_create_buf(false, true)
    local lines = {}
    for i = 1, 60000 do
      if i % 100 == 0 then lines[i] = "12:00 ERROR boom " .. i
      elseif i % 50 == 0 then lines[i] = "WARN slow " .. i
      else lines[i] = "info line " .. i end
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_win_set_cursor(0, { 30000, 0 })

    local Scanner = require("logjump.scanner")
    local t0 = vim.uv.hrtime()
    Scanner.scan_window(buf)
    local elapsed_ms = (vim.uv.hrtime() - t0) / 1e6
    assert.is_true(elapsed_ms < 50, "viewport scan too slow: " .. elapsed_ms .. "ms")
  end)
end)
```

**Step 2: Run** — if it fails on a slow machine, the budget is the lever to investigate (likely the FQN walk loop in `patterns.lua`).

**Step 3: Commit**

```bash
git add tests/spec/perf_spec.lua
git commit -m "test: viewport-scan performance budget on 60k-line buffer"
```

---

## Task 13: Lazy.nvim usage docs

**Files:**
- Modify: `README.md`

Add a usage block:

````markdown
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
| `gd` `go` | open class file |
| `gf` | open class, fallback built-in `gf` |
| `gF` | open class at line |

## Commands

`:LogjumpIndex`, `:LogjumpReindex`, `:LogjumpInfo`, `:LogjumpToggle`
````

**Commit:**

```bash
git add README.md
git commit -m "docs: usage and keymap reference"
```

---

## Done

At this point: all unit tests, an integration test, and a perf gate are green; the plugin works under LazyVim with default keymaps; class resolution and file-open work via `gd`/`gf`/`gF`/`go`; highlights track theme.

**Out of scope (future):** live highlighting while logs stream, non-Java languages, treesitter parsing, "known vs unknown" class differentiation.
