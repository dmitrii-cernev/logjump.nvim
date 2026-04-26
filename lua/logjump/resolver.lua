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
