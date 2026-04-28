local Scanner = require("logjump.scanner")
local Config  = require("logjump.config")
local Filter  = require("logjump.filter")
local M = {}

local function records_for(bufnr, kind)
  local list = Scanner.records(bufnr)[kind]
  if kind == "class" then return Filter.filter_classes(list) end
  return list
end

local function lower_bound(list, line, col)
  local lo, hi = 1, #list + 1
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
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
    local mid = math.floor((lo + hi + 1) / 2)
    local r = list[mid]
    if r.line < line or (r.line == line and r.col_start < col) then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return lo
end

local function move(_bufnr, list, idx, kind)
  if idx < 1 or idx > #list then return false end
  local r = list[idx]
  local col = (kind == "class") and r.col_start or 0
  vim.api.nvim_win_set_cursor(0, { r.line, col })
  return true
end

function M.next(kind)
  local bufnr = vim.api.nvim_get_current_buf()
  Scanner.scan_window(bufnr)
  local list = records_for(bufnr, kind)
  local cur = vim.api.nvim_win_get_cursor(0)
  local idx = lower_bound(list, cur[1], cur[2])
  if idx > #list and Config.options.wrap then idx = 1 end
  return move(bufnr, list, idx, kind)
end

function M.prev(kind)
  local bufnr = vim.api.nvim_get_current_buf()
  Scanner.scan_window(bufnr)
  local list = records_for(bufnr, kind)
  local cur = vim.api.nvim_win_get_cursor(0)
  local idx = upper_bound_before(list, cur[1], cur[2])
  if idx == 0 and Config.options.wrap then idx = #list end
  return move(bufnr, list, idx, kind)
end

local KINDS = { "error", "warn", "class" }

function M.next_any()
  local bufnr = vim.api.nvim_get_current_buf()
  Scanner.scan_window(bufnr)
  local recs = Scanner.records(bufnr)
  local cur = vim.api.nvim_win_get_cursor(0)
  local cline, ccol = cur[1], cur[2]
  local best
  for _, kind in ipairs(KINDS) do
    local list = (kind == "class") and Filter.filter_classes(recs.class) or recs[kind]
    local idx = lower_bound(list, cline, ccol)
    if idx > #list and Config.options.wrap then idx = 1 end
    local r = list[idx]
    if r then
      if not best or r.line < best.r.line
        or (r.line == best.r.line and r.col_start < best.r.col_start) then
        best = { r = r, kind = kind }
      end
    end
  end
  if not best then return false end
  local col = (best.kind == "class") and best.r.col_start or 0
  vim.api.nvim_win_set_cursor(0, { best.r.line, col })
  return true
end

function M.prev_any()
  local bufnr = vim.api.nvim_get_current_buf()
  Scanner.scan_window(bufnr)
  local recs = Scanner.records(bufnr)
  local cur = vim.api.nvim_win_get_cursor(0)
  local cline, ccol = cur[1], cur[2]
  local best
  for _, kind in ipairs(KINDS) do
    local list = (kind == "class") and Filter.filter_classes(recs.class) or recs[kind]
    local idx = upper_bound_before(list, cline, ccol)
    if idx == 0 and Config.options.wrap then idx = #list end
    local r = list[idx]
    if r then
      if not best or r.line > best.r.line
        or (r.line == best.r.line and r.col_start > best.r.col_start) then
        best = { r = r, kind = kind }
      end
    end
  end
  if not best then return false end
  local col = (best.kind == "class") and best.r.col_start or 0
  vim.api.nvim_win_set_cursor(0, { best.r.line, col })
  return true
end

return M
