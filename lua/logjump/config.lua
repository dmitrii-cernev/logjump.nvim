local M = {}

M.defaults = {
  keymaps = true,
  wrap = false,
  auto_index = true,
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
