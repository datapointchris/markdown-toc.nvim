local toc = require('mtoc.toc')
local config = require('mtoc.config')
local utils = require('mtoc.utils')

local empty_or_nil = utils.empty_or_nil
local falsey = utils.falsey

local M = {}

---The fence line for a fence text, which is the same shape at the start and the end of a ToC
---@param fence string
---@return string
local function fmt_fence(fence)
  return '<!-- ' .. fence .. ' -->'
end

---The lines of a ToC placed below line `insert_at` of `buffer`, fenced unless `disable_fence`.
---nil where there are no headings and no fences to insert in their place, with the line the
---scan listed headings below, 0 for the whole buffer.
---@param buffer string[]
---@param insert_at integer
---@param disable_fence boolean|nil
---@return string[]|nil lines
---@return integer|nil list_from
local function render_toc(buffer, insert_at, disable_fence)
  local list_from = insert_at
  if config.opts.headings.before_toc then
    list_from = 0
  end

  local fences = config.opts.fences
  local use_fence = fences.enabled and not disable_fence

  local lines = toc.gen_toc_list(list_from, buffer)
  if empty_or_nil(lines) then
    if not use_fence then
      return nil, list_from
    end
    return { fmt_fence(fences.start_text), '', fmt_fence(fences.end_text) }
  end

  lines = config.opts.toc_list.post_processor(lines)
  if use_fence then
    local pad = config.opts.toc_list.padding_lines
    for _ = 1, pad do
      table.insert(lines, 1, '')
    end
    table.insert(lines, 1, fmt_fence(fences.start_text))
    for _ = 1, pad do
      table.insert(lines, '')
    end
    table.insert(lines, fmt_fence(fences.end_text))
  end
  return lines
end

---Report a scan that found no heading to list: where it looked, and what lists more.
---A scan of the whole buffer is widened only by its filters. One that started lower is also
---widened by `start_higher`, which differs between an insert and a rewrite.
---@param list_from integer The line the scan listed headings below, 0 for the whole buffer
---@param start_higher string What makes the scan start above `list_from`
local function notify_no_headings(list_from, start_higher)
  local headings = config.opts.headings
  local where = list_from == 0 and 'in the buffer' or ('below line %d'):format(list_from)
  local found = ('No markdown headings %s at levels %d to %d that headings.exclude leaves in.'):format(
    where,
    headings.min_level,
    headings.max_level
  )
  local remedy = start_higher
  if list_from == 0 then
    remedy = 'Add a heading, or loosen headings.min_level, headings.max_level or headings.exclude.'
  end
  vim.notify(found .. ' ' .. remedy, vim.log.levels.ERROR)
end

local function insert_toc(opts)
  opts = opts or {}
  local insert_at = opts.line or utils.current_line()
  local lines, list_from = render_toc(vim.api.nvim_buf_get_lines(0, 0, -1, false), insert_at, opts.disable_fence)
  if not lines then
    notify_no_headings(list_from, 'Move the cursor above them, or set headings.before_toc = true to list from the top.')
    return
  end
  utils.insert_lines(insert_at, lines)
end

---Replace lines `s` to `e` (1-based, inclusive) with a ToC generated as though they were gone.
---A ToC equal to those lines leaves the buffer untouched, so it records no change and no undo entry.
---`opts.join` merges the change into the previous undo block where Neovim allows it, which it
---refuses straight after an undo.
---@param s integer
---@param e integer
---@param opts { disable_fence: boolean|nil, join: boolean|nil }
local function replace_toc(s, e, opts)
  local buffer = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local old = vim.list_slice(buffer, s, e)
  local rest = vim.list_extend(vim.list_slice(buffer, 1, s - 1), vim.list_slice(buffer, e + 1))

  local lines, list_from = render_toc(rest, s - 1, opts.disable_fence)
  if not lines then
    notify_no_headings(list_from, 'Set headings.before_toc = true to list from the top.')
    return
  end
  if vim.deep_equal(old, lines) then
    return
  end
  if opts.join then
    pcall(vim.cmd, 'silent undojoin')
  end
  vim.api.nvim_buf_set_lines(0, s - 1, e, true, lines)
end

---Line numbers of the ToC's fences, or nil after reporting why there are none.
---With fences disabled it searches for nothing. `render_toc` writes no fences then, so rewriting a ToC
---found by its fences would strip them.
---@param not_found_ok boolean|nil Stay silent when fences are disabled or neither fence is found
---@return { start: integer, end_: integer }|nil
local function locate_toc(not_found_ok)
  local fences = config.opts.fences
  if not fences.enabled then
    if not not_found_ok then
      vim.notify("Fences are disabled! Select the ToC and run :'<,'>Mtoc to regenerate it unfenced", vim.log.levels.ERROR)
    end
    return
  end
  local fstart, fend = fmt_fence(fences.start_text), fmt_fence(fences.end_text)
  local rewrite_between_fences = " Select the ToC and run :'<,'>Mtoc! to rewrite it between fences"

  local locations = toc.find_fences(fstart, fend)
  if empty_or_nil(locations) or (falsey(locations.start) and falsey(locations.end_)) then
    if not not_found_ok then
      vim.notify(
        "No fences found! Run :Mtoc insert for a new ToC, or select an unfenced one and run :'<,'>Mtoc! to fence it",
        vim.log.levels.ERROR
      )
    end
    return
  end
  if locations.start and falsey(locations.end_) then
    vim.notify('No end fence found!' .. rewrite_between_fences, vim.log.levels.ERROR)
    return
  end
  if falsey(locations.start) and locations.end_ then
    vim.notify('No start fence found!' .. rewrite_between_fences, vim.log.levels.ERROR)
    return
  end
  if locations.start > locations.end_ then
    vim.notify('End fence found before start fence!' .. rewrite_between_fences, vim.log.levels.ERROR)
    return
  end
  return locations
end

local function remove_toc()
  local locations = locate_toc()
  if locations then
    utils.delete_lines(locations.start, locations.end_)
  end
end

local function update_toc(opts, fail_ok)
  if opts.range_start and opts.range_end then
    return replace_toc(opts.range_start, opts.range_end, { disable_fence = not opts.bang, join = opts.join })
  end

  local locations = locate_toc(fail_ok)
  if not locations then
    return
  end
  return replace_toc(locations.start, locations.end_, opts)
end

local function update_or_insert_toc(opts)
  if opts.range_start and opts.range_end then
    return update_toc(opts)
  end

  local locations = locate_toc(true)
  if not locations then
    return insert_toc(opts)
  end
  return replace_toc(locations.start, locations.end_, opts)
end

local function toggle_auto_update()
  local aup = config.opts.auto_update
  aup.enabled = not aup.enabled
  M.register_autocmds()
  vim.notify(('Auto Update: %s'):format(aup.enabled and 'Enabled' or 'Disabled'), vim.log.levels.INFO, { title = 'markdown-toc' })
end

local function _debug_show_headings()
  local line = utils.current_line()
  local lines = toc.gen_toc_list(line)
  utils.insert_lines(line, lines)
end

---Each `:Mtoc` subcommand and what it runs, in the order a typed prefix is matched against them
---@type { name: string, run: fun(opts: table) }[]
local subcommands = {
  { name = 'insert', run = insert_toc },
  {
    name = 'update',
    run = function(opts)
      return update_toc(opts, false)
    end,
  },
  { name = 'remove', run = remove_toc },
  { name = 'toggle', run = toggle_auto_update },
}

---The subcommand names, which are also `:Mtoc`'s completion list
M.commands = vim.tbl_map(function(subcommand)
  return subcommand.name
end, subcommands)

---Run `:Mtoc` with the arguments Neovim passes a user command's callback
---@param opts table
function M.run(opts)
  local fnopts = { bang = opts.bang }
  if opts.range == 2 then
    fnopts.range_start = opts.line1
    fnopts.range_end = opts.line2
  end

  if empty_or_nil(opts.fargs) then
    return update_or_insert_toc(fnopts)
  end

  local typed = opts.fargs[1]
  local cmd = typed
  if cmd == 'debug' then
    return _debug_show_headings()
  end
  if cmd:sub(#cmd, #cmd) == '!' then
    fnopts.bang = true
    cmd = cmd:sub(1, #cmd - 1)
  end

  for _, subcommand in ipairs(subcommands) do
    if vim.startswith(subcommand.name, cmd) then
      return subcommand.run(fnopts)
    end
  end

  vim.notify(('Unknown command %s. The subcommands are %s'):format(typed, table.concat(M.commands, ', ')), vim.log.levels.ERROR)
end

local augroup = 'mtoc'

---Register the auto-update autocmd from the current options, replacing any earlier one
function M.register_autocmds()
  local group = vim.api.nvim_create_augroup(augroup, { clear = true })
  local aup = config.opts.auto_update
  if not aup.enabled then
    return
  end
  vim.api.nvim_create_autocmd(aup.events, {
    group = group,
    pattern = aup.pattern,
    callback = function()
      update_toc({ join = true }, true)
    end,
  })
end

---Remove autocmds that were set up by this plugin
function M.remove_autocmds()
  vim.api.nvim_create_augroup(augroup, { clear = true })
end

---Merge user opts with default opts, and re-register the autocmd on them
---@param opts mtoc.UserConfig
function M.setup(opts)
  config.merge_opts(opts)
  M.register_autocmds()
end

---Merge user opts onto the current opts, and re-register the autocmd on them
---@param opts mtoc.UserConfig
function M.update_config(opts)
  config.update_opts(opts)
  M.register_autocmds()
end

return M
