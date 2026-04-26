local Index    = require("logjump.index")
local Open     = require("logjump.open")
local Scanner  = require("logjump.scanner")

local fixture = vim.fn.fnamemodify("tests/fixtures/sample-project", ":p")

describe("open.under_cursor", function()
  it("opens FQN class in another window", function()
    local done, idx = false, nil
    Index.build(fixture, function(r) idx = r; done = true end)
    vim.wait(5000, function() return done end)
    Open._set_index_for_test(fixture, idx)

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "    at com.foo.bar.MyClass.x(MyClass.java:1)",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 1)
    vim.api.nvim_win_set_cursor(0, { 1, 12 })
    local opened = Open.under_cursor({ root = fixture })
    assert.is_true(opened)
    local cur_buf_name = vim.api.nvim_buf_get_name(0)
    assert.is_truthy(cur_buf_name:match("MyClass.java$"))
  end)

  it("returns false when no class under cursor", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "no class here" })
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    Open._set_index_for_test(fixture, { by_fqn = {}, by_simple = {}, count = 0 })
    local opened = Open.under_cursor({ root = fixture })
    assert.is_false(opened)
  end)
end)
