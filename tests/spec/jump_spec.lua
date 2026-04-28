local Scanner = require("logjump.scanner")
local Jump    = require("logjump.jump")
local Config  = require("logjump.config")
local Filter  = require("logjump.filter")

describe("jump", function()
  before_each(function()
    Config.setup({ wrap = false })
    Filter._override = function() return true end
  end)
  after_each(function()
    Filter._override = nil
  end)

  it("next moves to next error line", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "ok", "ERROR a", "ok", "ERROR b",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 4)
    vim.api.nvim_win_set_cursor(0, {1, 0})
    Jump.next("error")
    assert.same({2, 0}, vim.api.nvim_win_get_cursor(0))
    Jump.next("error")
    assert.same({4, 0}, vim.api.nvim_win_get_cursor(0))
  end)

  it("prev moves backward", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {"ERROR a", "ok", "ERROR b"})
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 3)
    vim.api.nvim_win_set_cursor(0, {3, 0})
    Jump.prev("error")
    assert.same({1, 0}, vim.api.nvim_win_get_cursor(0))
  end)

  it("no-op past last when wrap is off", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {"ERROR a", "ok"})
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 2)
    vim.api.nvim_win_set_cursor(0, {1, 5})
    local moved = Jump.next("error")
    assert.is_false(moved)
    assert.same({1, 5}, vim.api.nvim_win_get_cursor(0))
  end)

  it("wraps when wrap is enabled", function()
    Config.setup({ wrap = true })
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {"ERROR a", "ok"})
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 2)
    vim.api.nvim_win_set_cursor(0, {1, 5})
    Jump.next("error")
    assert.same({1, 0}, vim.api.nvim_win_get_cursor(0))
  end)

  it("class jump lands on col_start", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "\tat com.foo.bar.MyClass.m(MyClass.java:1)",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 1)
    vim.api.nvim_win_set_cursor(0, {1, 0})
    Jump.next("class")
    local cur = vim.api.nvim_win_get_cursor(0)
    assert.equals(1, cur[1])
    assert.is_true(cur[2] > 0) -- not snapped to 0 for class
  end)

  it("next_any jumps to nearest entry across kinds", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "ok",
      "WARN slow",
      "ERROR boom",
      "\tat com.foo.bar.Baz.m(Baz.java:1)",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 4)
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    Jump.next_any()
    assert.equals(2, vim.api.nvim_win_get_cursor(0)[1])
    Jump.next_any()
    assert.equals(3, vim.api.nvim_win_get_cursor(0)[1])
    Jump.next_any()
    assert.equals(4, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it("prev_any walks backward across kinds", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "WARN a", "ERROR b", "ok",
    })
    vim.api.nvim_set_current_buf(buf)
    Scanner.scan_range(buf, 1, 3)
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    Jump.prev_any()
    assert.equals(2, vim.api.nvim_win_get_cursor(0)[1])
    Jump.prev_any()
    assert.equals(1, vim.api.nvim_win_get_cursor(0)[1])
  end)
end)
