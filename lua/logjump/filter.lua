local Project  = require("logjump.project")
local Index    = require("logjump.index")
local Resolver = require("logjump.resolver")

local M = {}

M._override = nil

local function resolves(idx, token)
  if not token or token == "" then return false end
  if #Resolver.resolve(idx, token).paths > 0 then return true end
  local outer = token:match("^(.-)%$")
  if outer and outer ~= "" and outer ~= token then
    return #Resolver.resolve(idx, outer).paths > 0
  end
  return false
end

function M.is_project_class(rec)
  if M._override then return M._override(rec) end
  if not rec or not rec.text then return false end
  local root = Project.find_root(vim.fn.getcwd())
  if not root then return false end
  local idx = Index.get(root)
  if not idx then return false end
  return resolves(idx, rec.fqn or rec.text)
end

function M.filter_classes(list)
  if not list or #list == 0 then return list end
  local out = {}
  for _, r in ipairs(list) do
    if M.is_project_class(r) then out[#out + 1] = r end
  end
  return out
end

return M
