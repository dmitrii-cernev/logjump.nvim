local M = {}

local MARKERS = { "pom.xml", "build.gradle", "build.gradle.kts", ".git" }
local JAVA_MARKERS = { "pom.xml", "build.gradle", "build.gradle.kts" }

function M.find_root(start)
  local found = vim.fs.find(MARKERS, { upward = true, path = start, limit = 1 })[1]
  if not found then return nil end
  return vim.fs.dirname(found)
end

function M.is_java_root(root)
  if not root then return false end
  return vim.fs.find(JAVA_MARKERS, { path = root, limit = 1, type = "file" })[1] ~= nil
end

return M
