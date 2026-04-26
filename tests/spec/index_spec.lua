local Index = require("logjump.index")
local fixture = vim.fn.fnamemodify("tests/fixtures/sample-project", ":p")

describe("index", function()
  it("indexes Java files by FQN and simple name", function()
    local done, result = false, nil
    Index.build(fixture, function(r) result = r; done = true end)
    vim.wait(5000, function() return done end)
    assert.is_true(done)
    assert.is_truthy(result.by_fqn["com.foo.bar.MyClass"])
    assert.is_truthy(result.by_fqn["com.foo.Other"])
    assert.is_truthy(result.by_fqn["com.baz.MyClass"])
    assert.equals(2, #result.by_simple["MyClass"])
    assert.equals(1, #result.by_simple["Other"])
  end)

  it("refresh_file updates a single entry", function()
    local done = false
    Index.build(fixture, function() done = true end)
    vim.wait(5000, function() return done end)
    local path = fixture .. "/src/main/java/com/foo/Other.java"
    Index.refresh_file(fixture, path)
    assert.is_truthy(Index.get(fixture).by_fqn["com.foo.Other"])
  end)

  it("refresh_file removes stale entries when package changes", function()
    -- Use a temp file we can rewrite, since fixtures are read-only-ish committed files
    local tmp_root = vim.fn.tempname()
    vim.fn.mkdir(tmp_root .. "/a", "p")
    local fpath = tmp_root .. "/a/Repkg.java"
    local f = io.open(fpath, "w")
    f:write("package one;\npublic class Repkg {}\n")
    f:close()

    local done = false
    Index.build(tmp_root, function() done = true end)
    vim.wait(5000, function() return done end)
    assert.is_truthy(Index.get(tmp_root).by_fqn["one.Repkg"])

    -- rewrite with a different package
    f = io.open(fpath, "w")
    f:write("package two;\npublic class Repkg {}\n")
    f:close()
    Index.refresh_file(tmp_root, fpath)

    local idx = Index.get(tmp_root)
    assert.is_nil(idx.by_fqn["one.Repkg"])
    assert.is_truthy(idx.by_fqn["two.Repkg"])
    assert.equals(1, #idx.by_simple["Repkg"])
  end)
end)
