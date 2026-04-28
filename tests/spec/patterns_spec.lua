local P = require("logjump.patterns")

describe("patterns.scan_line", function()
  it("matches ERROR level", function()
    local r = P.scan_line("2026-04-25 12:00:00 ERROR  o.s.Foo - boom")
    assert.same("error", r[1].kind)
  end)

  it("matches SEVERE and FATAL", function()
    assert.same("error", P.scan_line("SEVERE: x")[1].kind)
    assert.same("error", P.scan_line("FATAL ouch")[1].kind)
  end)

  it("matches WARN and WARNING", function()
    assert.same("warn", P.scan_line("12:00 WARN x")[1].kind)
    assert.same("warn", P.scan_line("WARNING: x")[1].kind)
  end)

  it("matches stack-trace 'at' frame as error and extracts FQN + file", function()
    local r = P.scan_line("\tat com.foo.bar.MyClass.method(MyClass.java:42)")
    local kinds = {}
    for _, m in ipairs(r) do kinds[#kinds+1] = m.kind end
    assert.is_true(vim.tbl_contains(kinds, "error"))
    assert.is_true(vim.tbl_contains(kinds, "class"))
    -- FQN class record carries fqn
    local fqn
    for _, m in ipairs(r) do if m.kind == "class" and m.fqn then fqn = m.fqn end end
    assert.same("com.foo.bar.MyClass", fqn)
  end)

  it("matches Caused by:", function()
    local r = P.scan_line("Caused by: java.lang.RuntimeException: x")
    assert.same("error", r[1].kind)
  end)

  it("matches Exception in thread", function()
    local r = P.scan_line('Exception in thread "main" java.lang.NullPointerException')
    assert.same("error", r[1].kind)
  end)

  it("matches ... N more", function()
    assert.same("error", P.scan_line("\t... 12 more")[1].kind)
  end)

  it("does not match plain text", function()
    assert.same({}, P.scan_line("hello world"))
  end)

  it("caps very long lines at 1000 chars", function()
    local long = string.rep("x", 2000) .. " ERROR boom"
    assert.same({}, P.scan_line(long))
  end)

  -- Additional edge cases
  it("does not match ERRORED (word boundary)", function()
    assert.same({}, P.scan_line("the build ERRORED out"))
  end)

  it("does not extract classes on non-stack-trace lines", function()
    local r = P.scan_line("ERROR com.foo.Bar exploded in MyClass.java")
    for _, m in ipairs(r) do
      assert.not_equal("class", m.kind)
    end
  end)

  it("extracts FQN with $ inner class", function()
    local r = P.scan_line("\tat com.foo.Outer$Inner.method(Outer.java:1)")
    local fqn
    for _, m in ipairs(r) do if m.kind == "class" and m.fqn then fqn = m.fqn end end
    assert.same("com.foo.Outer$Inner", fqn)
  end)

  it("handles 'Native Method' (no .java file form)", function()
    local r = P.scan_line("\tat sun.reflect.Foo.bar(Native Method)")
    local fqn, has_file = nil, false
    for _, m in ipairs(r) do
      if m.kind == "class" and m.fqn then fqn = m.fqn end
      if m.kind == "class" and not m.fqn then has_file = true end
    end
    assert.same("sun.reflect.Foo", fqn)
    assert.is_false(has_file)
  end)

  it("handles $Lambda$ frame without false FQN", function()
    local r = P.scan_line("\tat $Lambda$.run(Lambda.java:1)")
    -- structural error record present
    assert.same("error", r[1].kind)
    -- no FQN class record (no lowercase package prefix)
    for _, m in ipairs(r) do
      if m.kind == "class" then assert.is_nil(m.fqn) end
    end
  end)

  it("extracts FQN with single-package-prefix", function()
    local r = P.scan_line("\tat com.Foo.bar(Foo.java:1)")
    local fqn
    for _, m in ipairs(r) do if m.kind == "class" and m.fqn then fqn = m.fqn end end
    assert.same("com.Foo", fqn)
  end)

  it("FQN class record span is exclusive-end and matches substring exactly", function()
    local line = "\tat com.foo.bar.MyClass.method(MyClass.java:42)"
    local r = P.scan_line(line)
    local rec
    for _, m in ipairs(r) do if m.kind == "class" and m.fqn then rec = m end end
    assert.is_not_nil(rec)
    assert.same("com.foo.bar.MyClass", line:sub(rec.s, rec.e - 1))
  end)

  it("emits only one level record per line (first match)", function()
    local r = P.scan_line("ERROR then WARN later")
    local levels = 0
    for _, m in ipairs(r) do
      if m.kind == "error" or m.kind == "warn" then levels = levels + 1 end
    end
    assert.same(1, levels)
    assert.same("error", r[1].kind)
  end)

  it("extracts FQNs from method-signature lines (return type + method)", function()
    local line = "public md.cernev.hibernate.entity.Issue md.cernev.hibernate.entity.controller.IssueController.create(md.cernev.hibe"
    local r = P.scan_line(line)
    local fqns = {}
    for _, m in ipairs(r) do
      if m.kind == "class" and m.fqn then fqns[m.fqn] = true end
    end
    assert.is_true(fqns["md.cernev.hibernate.entity.Issue"])
    assert.is_true(fqns["md.cernev.hibernate.entity.controller.IssueController"])
  end)

  it("does not extract FQNs from prose lines lacking method-signature shape", function()
    local r = P.scan_line("see com.example.foo for details")
    for _, m in ipairs(r) do
      assert.not_equal("class", m.kind)
    end
  end)

  it("method-signature span exclusive-end matches FQN exactly", function()
    local line = "public md.cernev.foo.Bar md.cernev.foo.Svc.run(args)"
    local r = P.scan_line(line)
    for _, m in ipairs(r) do
      if m.kind == "class" and m.fqn then
        assert.same(m.fqn, line:sub(m.s, m.e - 1))
      end
    end
  end)
end)
