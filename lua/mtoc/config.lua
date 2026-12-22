local M = {}

---Every option at its default. The README's "Full configuration" section describes each one, and
---the spec fails when that section's values differ from these. It checks a function only for being
---there, so a change to a default function is copied into that section by hand.
---@type mtoc.Config
M.defaults = {
  headings = {
    before_toc = false,
    exclude = {},
    pattern = '^(#+)%s+(.+)$',
    min_level = 1,
    max_level = 6,
  },

  toc_list = {
    markers = { '*' },
    cycle_markers = false,
    indent_size = 2,
    item_format_string = '${indent}${marker} [${name}](#${link})',
    item_formatter = function(item_info, fmtstr)
      local s = fmtstr:gsub([[${([%w_]-)}]], function(key)
        return item_info[key] or ('${' .. key .. '}')
      end)
      return s
    end,
    post_processor = function(lines)
      return lines
    end,
    padding_lines = 1,
    link_formatter = 'gfm',
  },

  fences = {
    enabled = true,
    start_text = 'mtoc-start',
    end_text = 'mtoc-end',
  },

  auto_update = {
    enabled = true,
    events = { 'BufWritePre' },
    pattern = '*.{md,mdown,mkd,mkdn,markdown,mdwn}',
  },
}

---@type mtoc.Config
M.opts = vim.deepcopy(M.defaults)

---Whether `value` is a table keyed only by 1 to n, the empty table included
---@param value any
---@return boolean
local function is_list(value)
  if type(value) ~= 'table' then
    return false
  end
  local count = 0
  for _ in pairs(value) do
    count = count + 1
  end
  return count == #value
end

---Turn each shortcut form in `opts` into the form its default has. Which options take a shortcut
---follows from `defaults`. A section whose default has `enabled` takes a boolean, standing for its
---defaults with `enabled` set to that boolean. An option whose default is a list takes a string,
---standing for a list of that one string. Called after every merge, so `opts` is never empty.
function M.resolve_shortcut_opts()
  ---@type table<string, any>
  local opts = M.opts
  for section, default in pairs(M.defaults) do
    if type(opts[section]) == 'boolean' and default.enabled ~= nil then
      local enabled = opts[section]
      opts[section] = vim.deepcopy(default)
      opts[section].enabled = enabled
    end

    local values = opts[section]
    if type(values) == 'table' then
      for name, default_value in pairs(default) do
        if type(values[name]) == 'string' and is_list(default_value) then
          values[name] = { values[name] }
        end
      end
    end
  end
end

---@param opts mtoc.UserConfig
function M.merge_opts(opts)
  M.opts = vim.tbl_deep_extend('force', vim.deepcopy(M.defaults), opts or {})
  M.resolve_shortcut_opts()
end

---@param opts mtoc.UserConfig
function M.update_opts(opts)
  M.opts = vim.tbl_deep_extend('force', {}, M.opts, opts or {})
  M.resolve_shortcut_opts()
end

return M
