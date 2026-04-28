local Scanner = require("logjump.scanner")
local Jump    = require("logjump.jump")
local Filter  = require("logjump.filter")
local Config  = require("logjump.config")

describe("filter: class records limited to project", function()
  before_each(function()
    Config.setup({ wrap = false })
  end)
  after_each(function()
    Filter._override = nil
  end)

  it("filter_classes drops records that don't resolve", function()
    local in_proj = { text = "com.foo.bar.MyClass", fqn = "com.foo.bar.MyClass" }
    local out = { text = "com.elsewhere.Other", fqn = "com.elsewhere.Other" }
    Filter._override = function(rec) return rec.text == in_proj.text end
    local kept = Filter.filter_classes({ in_proj, out })
    assert.equals(1, #kept)
    assert.equals(in_proj.text, kept[1].text)
  end)

  it("class jump skips classes not in project", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "\tat com.elsewhere.Foreign.m(Foreign.java:1)",
      "\tat com.foo.bar.MyClass.m(MyClass.java:1)",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 2)
    Filter._override = function(rec)
      return rec.fqn == "com.foo.bar.MyClass" or rec.text == "MyClass.java"
    end
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    Jump.next("class")
    assert.equals(2, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it("with no index built, no class records are jumped", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "\tat com.foo.bar.MyClass.m(MyClass.java:1)",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 1)
    Filter._override = function() return false end
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    local moved = Jump.next("class")
    assert.is_false(moved)
  end)
end)
