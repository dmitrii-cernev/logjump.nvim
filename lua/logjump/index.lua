local M = {}

local cache = {} -- root -> { by_fqn, by_simple, count }

local function fqn_for(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local pkg
  for _ = 1, 30 do
    local line = f:read("*l")
    if not line then break end
    pkg = line:match("^%s*package%s+([%w_%.]+)%s*;")
    if pkg then break end
  end
  f:close()
  local base = vim.fs.basename(path):match("^(.+)%.java$")
  if not base then return nil end
  if pkg then return pkg .. "." .. base, base end
  return base, base
end

local function add(idx, fqn, simple, path)
  idx.by_fqn[fqn] = path
  idx.by_simple[simple] = idx.by_simple[simple] or {}
  table.insert(idx.by_simple[simple], path)
  idx.count = idx.count + 1
end

local function ingest_paths(root, paths, cb)
  local idx = { by_fqn = {}, by_simple = {}, count = 0 }
  for _, p in ipairs(paths) do
    if p ~= "" then
      local fqn, simple = fqn_for(p)
      if fqn then add(idx, fqn, simple, p) end
    end
  end
  cache[root] = idx
  if cb then cb(idx) end
end

local function fallback_walk(root, cb)
  local paths = {}
  for name, type_ in vim.fs.dir(root, { depth = 64 }) do
    if type_ == "file" and name:sub(-5) == ".java" then
      paths[#paths + 1] = vim.fs.joinpath(root, name)
    end
  end
  ingest_paths(root, paths, cb)
end

function M.build(root, cb)
  if vim.fn.executable("rg") == 0 then
    vim.notify("logjump: rg not found, using slow fallback", vim.log.levels.WARN)
    return fallback_walk(root, cb)
  end
  vim.system(
    { "rg", "--files", "-g", "*.java", root },
    { text = true },
    function(res)
      vim.schedule(function()
        local lines = vim.split(res.stdout or "", "\n", { plain = true })
        ingest_paths(root, lines, cb)
      end)
    end
  )
end

function M.get(root) return cache[root] end

function M.refresh_file(root, path)
  local idx = cache[root]
  if not idx then return end
  local fqn, simple = fqn_for(path)
  if not fqn then return end
  for k, v in pairs(idx.by_fqn) do
    if v == path then idx.by_fqn[k] = nil end
  end
  for _, list in pairs(idx.by_simple) do
    for i = #list, 1, -1 do
      if list[i] == path then table.remove(list, i) end
    end
  end
  add(idx, fqn, simple, path)
end

return M
