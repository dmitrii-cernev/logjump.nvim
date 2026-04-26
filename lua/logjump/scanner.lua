local Patterns = require("logjump.patterns")
local M = {}

local state_by_buf = {}

local function state(bufnr)
  local s = state_by_buf[bufnr]
  if not s then
    s = { tick = -1, ranges = {}, records = { error = {}, warn = {}, class = {} } }
    state_by_buf[bufnr] = s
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

local function uncovered(ranges, lo, hi)
  local gaps, cursor = {}, lo
  for _, r in ipairs(ranges) do
    if r[2] < cursor then
      -- entirely before; skip
    elseif r[1] > hi then
      break
    else
      if cursor < r[1] then gaps[#gaps + 1] = { cursor, r[1] - 1 } end
      cursor = math.max(cursor, r[2] + 1)
      if cursor > hi then break end
    end
  end
  if cursor <= hi then gaps[#gaps + 1] = { cursor, hi } end
  return gaps
end

local function merge_range(ranges, lo, hi)
  local merged, inserted = {}, false
  for _, r in ipairs(ranges) do
    if r[2] + 1 < lo then
      merged[#merged + 1] = r
    elseif hi + 1 < r[1] then
      if not inserted then
        merged[#merged + 1] = { lo, hi }
        inserted = true
      end
      merged[#merged + 1] = r
    else
      lo = math.min(lo, r[1])
      hi = math.max(hi, r[2])
    end
  end
  if not inserted then merged[#merged + 1] = { lo, hi } end
  return merged
end

local function insert_sorted(list, rec)
  local lo, hi = 1, #list + 1
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    local r = list[mid]
    if r.line < rec.line or (r.line == rec.line and r.col_start <= rec.col_start) then
      lo = mid + 1
    else
      hi = mid
    end
  end
  table.insert(list, lo, rec)
end

function M.scan_range(bufnr, lo, hi)
  local s = state(bufnr)
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)
  reset_if_stale(s, tick)

  local gaps = uncovered(s.ranges, lo, hi)
  for _, g in ipairs(gaps) do
    local lines = vim.api.nvim_buf_get_lines(bufnr, g[1] - 1, g[2], false)
    for i, line in ipairs(lines) do
      local lnum = g[1] + i - 1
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
  end
  s.ranges = merge_range(s.ranges, lo, hi)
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
  state_by_buf[bufnr] = nil
end

return M
