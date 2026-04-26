describe("integration: terminal buffer", function()
  it("attaches to :terminal, scans, and ]e jumps to ERROR line", function()
    require("logjump").setup({})
    local fixture_log = vim.fn.tempname()
    local f = io.open(fixture_log, "w")
    f:write("line one\n")
    f:write("12:00 ERROR boom\n")
    f:write("line three\n")
    f:write("WARN slow\n")
    f:close()

    vim.cmd("terminal cat " .. fixture_log)
    local buf = vim.api.nvim_get_current_buf()

    -- Wait for output to populate
    vim.wait(2000, function()
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      for _, l in ipairs(lines) do if l:find("WARN") then return true end end
      return false
    end)

    -- Enter terminal-normal mode
    vim.cmd("stopinsert")
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-\\><C-n>", true, false, true), "x", false)

    -- Trigger refresh manually (autocmd may have fired already)
    require("logjump.scanner").scan_range(buf, 1, vim.api.nvim_buf_line_count(buf))
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    require("logjump").next("error")
    local cur = vim.api.nvim_win_get_cursor(0)
    local line = vim.api.nvim_buf_get_lines(buf, cur[1] - 1, cur[1], false)[1]
    assert.is_truthy(line:find("ERROR"))
  end)
end)
