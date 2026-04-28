local Filter = require("logjump.filter")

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
        if kind ~= "class" or Filter.is_project_class(r) then
          pcall(vim.api.nvim_buf_set_extmark, bufnr, nsid, r.line - 1, r.col_start, {
            end_col = r.col_end,
            hl_group = hl,
          })
        end
      end
    end
  end
end

return M
