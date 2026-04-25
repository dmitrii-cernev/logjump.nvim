local M = {}

local MARKERS = { "pom.xml", "build.gradle", "build.gradle.kts", ".git" }

function M.find_root(start)
  local found = vim.fs.find(MARKERS, { upward = true, path = start, limit = 1 })[1]
  if not found then return nil end
  return vim.fs.dirname(found)
end

return M
