local Index = require("logjump.index")
local Resolver = require("logjump.resolver")
local fixture = vim.fn.fnamemodify("tests/fixtures/sample-project", ":p")

describe("resolver", function()
  local idx
  before_each(function()
    local done = false
    Index.build(fixture, function(r) idx = r; done = true end)
    vim.wait(5000, function() return done end)
  end)

  it("resolves FQN uniquely", function()
    local r = Resolver.resolve(idx, "com.foo.bar.MyClass")
    assert.equals(1, #r.paths)
    assert.is_false(r.ambiguous)
  end)

  it("resolves simple name with ambiguity", function()
    local r = Resolver.resolve(idx, "MyClass")
    assert.equals(2, #r.paths)
    assert.is_true(r.ambiguous)
  end)

  it("resolves File.java form", function()
    local r = Resolver.resolve(idx, "Other.java")
    assert.equals(1, #r.paths)
  end)

  it("returns empty for unknown", function()
    local r = Resolver.resolve(idx, "Nope")
    assert.equals(0, #r.paths)
  end)
end)
