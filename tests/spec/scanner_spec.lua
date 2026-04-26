local Scanner = require("logjump.scanner")

describe("scanner", function()
  it("scans a buffer range and returns kind-bucketed records", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "hello",
      "12:00 ERROR boom",
      "    at com.foo.bar.MyClass.x(MyClass.java:1)",
      "WARN slow",
    })
    Scanner.scan_range(buf, 1, 4)
    local r = Scanner.records(buf)
    assert.equals(2, #r.error)
    assert.equals(1, #r.warn)
    assert.equals(2, #r.class)
  end)

  it("dedupes within same changedtick", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ERROR x" })
    Scanner.scan_range(buf, 1, 1)
    Scanner.scan_range(buf, 1, 1)
    assert.equals(1, #Scanner.records(buf).error)
  end)

  it("re-scans after content changes (changedtick advances)", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ERROR a" })
    Scanner.scan_range(buf, 1, 1)
    vim.api.nvim_buf_set_lines(buf, 1, 1, false, { "ERROR b" })
    Scanner.scan_range(buf, 1, 2)
    assert.equals(2, #Scanner.records(buf).error)
  end)

  it("does not duplicate records on overlapping scans", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "ERROR a", "ERROR b", "ERROR c", "ERROR d", "ERROR e",
    })
    Scanner.scan_range(buf, 1, 3)
    Scanner.scan_range(buf, 2, 5)
    assert.equals(5, #Scanner.records(buf).error)
  end)

  it("scans gaps when new range straddles a covered range", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "ERROR 1", "ERROR 2", "ERROR 3", "ERROR 4", "ERROR 5",
    })
    Scanner.scan_range(buf, 3, 3)
    Scanner.scan_range(buf, 1, 5)
    assert.equals(5, #Scanner.records(buf).error)
  end)

  it("reset clears state", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ERROR x" })
    Scanner.scan_range(buf, 1, 1)
    Scanner.reset(buf)
    assert.equals(0, #Scanner.records(buf).error)
  end)
end)
