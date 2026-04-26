describe("perf", function()
  it("scans a 60k-line buffer viewport under 50ms", function()
    local buf = vim.api.nvim_create_buf(false, true)
    local lines = {}
    for i = 1, 60000 do
      if i % 100 == 0 then
        lines[i] = "12:00 ERROR boom " .. i
      elseif i % 50 == 0 then
        lines[i] = "WARN slow " .. i
      else
        lines[i] = "info line " .. i
      end
    end
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_win_set_cursor(0, { 30000, 0 })

    local Scanner = require("logjump.scanner")
    local hrtime = (vim.uv or vim.loop).hrtime
    local t0 = hrtime()
    Scanner.scan_window(buf)
    local elapsed_ms = (hrtime() - t0) / 1e6
    assert.is_true(elapsed_ms < 50, "viewport scan too slow: " .. elapsed_ms .. "ms")
  end)
end)
