local Scanner  = require("logjump.scanner")
local Resolver = require("logjump.resolver")
local Index    = require("logjump.index")
local Project  = require("logjump.project")

local M = {}

local _test_index_override

function M._set_index_for_test(root, idx)
  _test_index_override = { [root] = idx }
end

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
  local cword = vim.fn.expand("<cWORD>")
  if cword and cword ~= "" then
    local cleaned = cword:gsub("[^%w_%.%$]", "")
    if cleaned ~= "" then
      return { text = cleaned, line = line }
    end
  end
  return nil
end

local function pick_target_win()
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

local uv = vim.uv or vim.loop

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
    local stat = uv.fs_stat(path)
    if not stat then
      Index.refresh_file(root, path)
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
