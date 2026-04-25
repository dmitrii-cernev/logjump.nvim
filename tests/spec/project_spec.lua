local Project = require("logjump.project")

local function mkproject(markers)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/sub/deep", "p")
  for _, name in ipairs(markers) do
    local f = io.open(dir .. "/" .. name, "w"); f:write(""); f:close()
  end
  return dir
end

describe("project.find_root", function()
  it("finds pom.xml from nested dir", function()
    local root = mkproject({"pom.xml"})
    assert.same(root, Project.find_root(root .. "/sub/deep"))
  end)
  it("finds build.gradle", function()
    local root = mkproject({"build.gradle"})
    assert.same(root, Project.find_root(root .. "/sub"))
  end)
  it("finds build.gradle.kts", function()
    local root = mkproject({"build.gradle.kts"})
    assert.same(root, Project.find_root(root))
  end)
  it("falls back to .git", function()
    local root = mkproject({".git"})
    assert.same(root, Project.find_root(root .. "/sub/deep"))
  end)
  it("returns nil when no marker", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    assert.is_nil(Project.find_root(dir))
  end)
end)
