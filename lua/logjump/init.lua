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
    timer = (vim.uv or vim.loop).new_timer()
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
  if hi >= lo then
    Highlight.apply(bufnr, Scanner.records(bufnr), lo, hi)
  end
end

local refresh_debounced = debounce(refresh, 150)

local KEYMAPS = {
  "]e", "[e", "]w", "[w", "]c", "[c",
  "]]", "[[",
  "gd", "go", "gf", "gF",
}

local KEY_DESC = {
  ["]e"] = "Logjump: next error",
  ["[e"] = "Logjump: prev error",
  ["]w"] = "Logjump: next warning",
  ["[w"] = "Logjump: prev warning",
  ["]c"] = "Logjump: next class",
  ["[c"] = "Logjump: prev class",
  ["]]"] = "Logjump: next entry (any kind)",
  ["[["] = "Logjump: prev entry (any kind)",
  ["gd"] = "Logjump: open class under cursor",
  ["go"] = "Logjump: open class under cursor",
  ["gf"] = "Logjump: open class under cursor (fallback to built-in gf)",
  ["gF"] = "Logjump: open class under cursor at line",
}

local function attach(bufnr)
  if vim.b[bufnr].logjump_attached then return end
  vim.b[bufnr].logjump_attached = true
  if Config.options.keymaps then
    local handlers = {
      ["]e"] = function() Jump.next("error") end,
      ["[e"] = function() Jump.prev("error") end,
      ["]w"] = function() Jump.next("warn")  end,
      ["[w"] = function() Jump.prev("warn")  end,
      ["]c"] = function() Jump.next("class") end,
      ["[c"] = function() Jump.prev("class") end,
      ["]]"] = function() Jump.next_any() end,
      ["[["] = function() Jump.prev_any() end,
      ["gd"] = function() Open.under_cursor() end,
      ["go"] = function() Open.under_cursor() end,
      ["gf"] = function()
        if not Open.under_cursor() then vim.cmd("normal! gf") end
      end,
      ["gF"] = function() Open.under_cursor({ with_line = true }) end,
    }
    for _, lhs in ipairs(KEYMAPS) do
      vim.keymap.set("n", lhs, handlers[lhs], {
        buffer = bufnr, silent = true, desc = KEY_DESC[lhs],
      })
    end
  end
  refresh(bufnr)
end

function M.next(kind) return Jump.next(kind) end
function M.prev(kind) return Jump.prev(kind) end
function M.next_any() return Jump.next_any() end
function M.prev_any() return Jump.prev_any() end
function M.open_under_cursor(opts) return Open.under_cursor(opts) end

local function refresh_all_terminals()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf)
      and vim.bo[buf].buftype == "terminal"
      and vim.b[buf].logjump_attached then
      Scanner.reset(buf)
      for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        vim.api.nvim_win_call(win, function() refresh(buf) end)
      end
    end
  end
end

local in_flight = {}

local function maybe_auto_index(start_path)
  if not Config.options.auto_index then return end
  if not start_path or start_path == "" then return end
  local root = Project.find_root(start_path)
  if not root then return end
  if not Project.is_java_root(root) then return end
  if Index.get(root) or in_flight[root] then return end
  in_flight[root] = true
  Index.build(root, function(r)
    in_flight[root] = nil
    vim.notify("logjump: auto-indexed " .. r.count .. " java files")
    refresh_all_terminals()
  end)
end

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
    group = grp, callback = function(ev)
      attach(ev.buf)
      maybe_auto_index(vim.fn.getcwd())
    end,
  })
  vim.api.nvim_create_autocmd("VimEnter", {
    group = grp, callback = function()
      maybe_auto_index(vim.fn.getcwd())
    end,
  })
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = grp, pattern = "*.java",
    callback = function(ev)
      maybe_auto_index(vim.api.nvim_buf_get_name(ev.buf))
    end,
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
      local path = vim.api.nvim_buf_get_name(ev.buf)
      local root = Project.find_root(path)
      if root then Index.refresh_file(root, path) end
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
      refresh_all_terminals()
    end) end)
  end, { desc = "Logjump: build the project Java class index" })

  vim.api.nvim_create_user_command("LogjumpReindex", function()
    with_root(function(root) Index.build(root, function(r)
      vim.notify("logjump: reindexed " .. r.count .. " java files")
      refresh_all_terminals()
    end) end)
  end, { desc = "Logjump: rebuild the project Java class index" })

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
  end, { desc = "Logjump: show project root, index size, and current buffer match counts" })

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
      if Config.options.keymaps then
        for _, lhs in ipairs(KEYMAPS) do
          pcall(vim.keymap.del, "n", lhs, { buffer = buf })
        end
      end
    else
      attach(buf)
    end
  end, { desc = "Logjump: attach/detach plugin in the current terminal buffer" })
end

return M
