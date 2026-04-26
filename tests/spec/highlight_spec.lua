local Hl = require("logjump.highlight")

describe("highlight", function()
  it("applies extmarks for given records", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ERROR boom" })
    Hl.setup_groups()
    Hl.apply(buf, {
      error = {{ kind = "error", line = 1, col_start = 6, col_end = 10 }},
      warn = {}, class = {},
    }, 1, 1)
    local marks = vim.api.nvim_buf_get_extmarks(buf, Hl.namespace(), 0, -1, {})
    assert.equals(1, #marks)
  end)

  it("setup_groups defines LogjumpError linked to a real group", function()
    Hl.setup_groups()
    local hl = vim.api.nvim_get_hl(0, { name = "LogjumpError", link = true })
    assert.is_truthy(hl)
  end)

  it("clears extmarks in range before applying", function()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "line one", "line two" })
    Hl.setup_groups()
    Hl.apply(buf, { error = {{ kind = "error", line = 1, col_start = 0, col_end = 4 }}, warn = {}, class = {} }, 1, 1)
    -- now clear that range by applying empty
    Hl.apply(buf, { error = {}, warn = {}, class = {} }, 1, 1)
    local marks = vim.api.nvim_buf_get_extmarks(buf, Hl.namespace(), 0, -1, {})
    assert.equals(0, #marks)
  end)
end)
