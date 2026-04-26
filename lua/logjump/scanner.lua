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
  s.ranges[#s.ranges + 1] = { lo, hi }
end

local function insert_sorted(list, rec)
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
  if already_scanned(s, lo, hi) then
    vim.b[bufnr].logjump_state = s
    return
  end

  local lines = vim.api.nvim_buf_get_lines(bufnr, lo - 1, hi, false)
  for i, line in ipairs(lines) do
    local lnum = lo + i - 1
    for _, m in ipairs(Patterns.scan_line(line)) do
      local rec = {
        kind = m.kind,
        line = lnum,
        col_start = m.s - 1,
        col_end = m.e - 1,
        text = m.text,
        fqn = m.fqn,
      }
      insert_sorted(s.records[m.kind], rec)
    end
  end
  add_range(s, lo, hi)
  vim.b[bufnr].logjump_state = s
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

function M.records(bufnr)
  return state(bufnr).records
end

function M.reset(bufnr)
  vim.b[bufnr].logjump_state = nil
end

return M
