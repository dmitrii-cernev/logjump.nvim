local M = {}

local MAX_LINE = 1000

-- Structural stack-trace patterns. Order matters only for the `at` form,
-- which is detected separately so we can still extract classes from it.
-- The `()` capture marks the byte position right after `at%s+`, i.e. the
-- start of the FQN. We reuse that position later to extract the class.
local AT_FRAME = "^%s*at%s+()[%w%._$]+%(.-%)$"

local STRUCTURAL = {
  "^%s*Caused by:%s+",
  "^Exception in thread%s+",
  "^%s*%.%.%.%s+%d+%s+more%s*$",
}

-- Level tokens. We require word boundaries (start/end of line or non-word
-- chars) so that e.g. "ERRORED" or "WARNED" do not match.
local LEVELS = {
  { kind = "error", word = "ERROR" },
  { kind = "error", word = "SEVERE" },
  { kind = "error", word = "FATAL" },
  { kind = "warn",  word = "WARNING" }, -- check WARNING before WARN to prefer the longer span
  { kind = "warn",  word = "WARN" },
}

local function is_word_char(c)
  if not c then return false end
  return c:match("[%w_]") ~= nil
end

-- Find the first occurrence of `word` in `line` that is bounded by
-- non-word characters (or string ends). Returns 1-based start, exclusive end.
local function find_word(line, word)
  local from = 1
  while true do
    local s, e = line:find(word, from, true)
    if not s then return nil end
    local before = s > 1 and line:sub(s - 1, s - 1) or nil
    local after = e < #line and line:sub(e + 1, e + 1) or nil
    if not is_word_char(before) and not is_word_char(after) then
      return s, e + 1
    end
    from = e + 1
  end
end

-- Extract the rightmost FQN-shaped class token in `prefix` (the substring
-- before the `(` of an `at` frame). The shape is:
--   lower_segment ( "." lower_segment )* "." Upper_segment
-- where lower_segment starts with a lowercase ASCII letter and Upper_segment
-- starts with an uppercase ASCII letter. Both segments may contain word
-- chars and `$`. The walked frame body is `<FQN>.<method>`, so we want the
-- FQN — i.e. trim the trailing `.method` (which itself starts lowercase or
-- with `<` for `<init>`/`<clinit>`). We return the FQN substring and its
-- 1-based [s,e) span in the original line.
--
-- Edge cases:
--   `at $Lambda$.run(Lambda.java:1)` -> no FQN (no lower-prefixed package).
--   `at com.foo.Outer$Inner.method(...)` -> FQN `com.foo.Outer$Inner`
--     (the rightmost Upper segment is `Outer$Inner`, which contains `$`).
--   `at sun.reflect.Foo.bar(Native Method)` -> FQN `sun.reflect.Foo`.
local function extract_fqn(line, at_kw_end, paren_pos)
  -- Scan tokens separated by `.` between `at_kw_end+1` and `paren_pos-1`.
  -- A token is a maximal run of [%w_$].
  local i = at_kw_end + 1
  -- skip whitespace after `at`
  while i < paren_pos and line:sub(i, i):match("%s") do i = i + 1 end

  local tokens = {} -- list of { s, e, text, first_char }
  local cur_s = i
  while i < paren_pos do
    local c = line:sub(i, i)
    if c == "." then
      if cur_s < i then
        local text = line:sub(cur_s, i - 1)
        tokens[#tokens + 1] = { s = cur_s, e = i, text = text, first = text:sub(1, 1) }
      end
      cur_s = i + 1
    elseif not c:match("[%w_$]") then
      -- unexpected char; bail
      return nil
    end
    i = i + 1
  end
  if cur_s < paren_pos then
    local text = line:sub(cur_s, paren_pos - 1)
    tokens[#tokens + 1] = { s = cur_s, e = paren_pos, text = text, first = text:sub(1, 1) }
  end

  if #tokens < 2 then return nil end

  -- The frame body is `<FQN>.<method>`. The method is the last token; drop it.
  -- Then the FQN's last segment must start with uppercase, and there must be
  -- at least one preceding lowercase-prefixed segment (the package).
  local last = tokens[#tokens - 1]
  if not last.first:match("[A-Z]") then return nil end

  -- Find the start segment: walk backwards from `last - 1` while segments
  -- start with lowercase ASCII. We need at least one such segment.
  local start_idx = #tokens - 1
  local saw_lower = false
  for j = #tokens - 2, 1, -1 do
    local t = tokens[j]
    if t.first:match("[a-z]") then
      start_idx = j
      saw_lower = true
    else
      break
    end
  end
  if not saw_lower then return nil end

  local s = tokens[start_idx].s
  local e = last.e
  return line:sub(s, e - 1), s, e
end

local function is_structural(line)
  for _, p in ipairs(STRUCTURAL) do
    if line:find(p) then return true end
  end
  return false
end

function M.scan_line(line)
  if not line or #line == 0 or #line > MAX_LINE then return {} end

  local out = {}
  local fqn_start = line:match(AT_FRAME)
  local is_at = fqn_start ~= nil
  local structural = is_at or is_structural(line)

  if structural then
    out[#out + 1] = {
      kind = "error",
      s = 1,
      e = #line + 1,
      text = line,
    }
  else
    -- Level token scan: emit only the first match.
    local best_s, best_e, best_kind
    for _, lv in ipairs(LEVELS) do
      local s, e = find_word(line, lv.word)
      if s and (not best_s or s < best_s) then
        best_s, best_e, best_kind = s, e, lv.kind
      end
    end
    if best_s then
      out[#out + 1] = {
        kind = best_kind,
        s = best_s,
        e = best_e,
        text = line:sub(best_s, best_e - 1),
      }
    end
  end

  -- Class extraction: only on `at` frame lines.
  if is_at then
    -- `fqn_start` is the byte position right after the `at ` keyword
    -- (captured by AT_FRAME). Use `at_kw_end = fqn_start - 1` so it
    -- behaves like the previous "end of keyword" index expected by
    -- extract_fqn (which scans starting at `at_kw_end + 1`).
    local at_kw_end = fqn_start - 1
    local paren_pos = line:find("(", at_kw_end + 1, true)
    if paren_pos then
      local fqn, fs, fe = extract_fqn(line, at_kw_end, paren_pos)
      if fqn then
        out[#out + 1] = {
          kind = "class",
          s = fs,
          e = fe,
          text = fqn,
          fqn = fqn,
        }
      end
      -- File-form: `[A-Z][%w_]*%.java` between `(` and the next `:` or `)`.
      local close = line:find("[:%)]", paren_pos + 1)
      local segment_end = close or (#line + 1)
      local fseg = line:sub(paren_pos + 1, segment_end - 1)
      local rs, re, fname = fseg:find("([A-Z][%w_]*%.java)")
      if rs then
        local abs_s = paren_pos + rs
        local abs_e = paren_pos + re + 1
        out[#out + 1] = {
          kind = "class",
          s = abs_s,
          e = abs_e,
          text = fname,
        }
      end
    end
  end

  return out
end

return M
