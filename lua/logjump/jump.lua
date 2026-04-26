local Scanner = require("logjump.scanner")
local Config  = require("logjump.config")
local M = {}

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
