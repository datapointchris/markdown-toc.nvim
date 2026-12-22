-- Run: nvim --headless -u NONE -l tests/mtoc_spec.lua

local repo_root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.runtimepath:prepend(repo_root)
vim.cmd.runtime('plugin/mtoc.lua')
local mtoc = require('mtoc')
local config = require('mtoc.config')

local failures = {}
local function check(name, ok)
  if not ok then
    table.insert(failures, name)
  end
  print((ok and 'ok   ' or 'FAIL ') .. name)
end

local function buffer_lines()
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local function scratch(lines, cursor)
  vim.cmd('enew!')
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { cursor, 0 })
end

local function events()
  local found = {}
  for _, autocmd in ipairs(vim.api.nvim_get_autocmds({ group = 'mtoc' })) do
    table.insert(found, autocmd.event)
  end
  return found
end

local document = { '# Title', '', '## One', 'text', '### Sub', '#### Deep', '## Two' }

local function fenced(items)
  local lines = { '<!-- mtoc-start -->', '' }
  vim.list_extend(lines, items)
  vim.list_extend(lines, { '', '<!-- mtoc-end -->' })
  return lines
end

local function with_toc(items)
  local lines = { '# Title', '' }
  vim.list_extend(lines, fenced(items))
  vim.list_extend(lines, vim.list_slice(document, 3))
  return lines
end

check(':Mtoc exists without setup()', vim.fn.exists(':Mtoc') == 2)
check('the auto-update autocmd exists without setup()', vim.deep_equal(events(), { 'BufWritePre' }))

local default_toc = { '* [One](#one)', '  * [Sub](#sub)', '    * [Deep](#deep)', '* [Two](#two)' }

scratch(document, 2)
vim.cmd('Mtoc insert')
check('insert writes a fenced ToC of the headings below the cursor', vim.deep_equal(buffer_lines(), with_toc(default_toc)))

vim.api.nvim_buf_set_lines(0, -1, -1, false, { '## Three' })
vim.cmd('Mtoc update')
check('update regenerates the ToC in place', vim.tbl_contains(buffer_lines(), '* [Three](#three)'))

vim.cmd('Mtoc remove')
local removed = vim.list_extend(vim.deepcopy(document), { '## Three' })
check('remove deletes the ToC and its fences', vim.deep_equal(buffer_lines(), removed))

local quoting = vim.list_extend({ 'It sits between `<!-- mtoc-start -->` and `<!-- mtoc-end -->`.' }, with_toc(default_toc))
scratch(quoting, 1)
vim.cmd('Mtoc update')
check('update leaves a sentence that quotes both fences as written', vim.deep_equal(buffer_lines(), quoting))

scratch(document, 2)
vim.cmd('Mtoc insert')
vim.api.nvim_buf_set_lines(0, -1, -1, false, { '## Three' })
vim.cmd('Mtoc u')
local by_prefix = buffer_lines()
pcall(vim.cmd, 'Mtoc .')
check(
  'a subcommand runs from a literal prefix of its name, and no other word',
  vim.tbl_contains(by_prefix, '* [Three](#three)') and vim.deep_equal(buffer_lines(), by_prefix)
)

local saved = vim.fn.tempname() .. '.md'
vim.cmd.edit(saved)
vim.api.nvim_buf_set_lines(0, 0, -1, false, document)
vim.api.nvim_win_set_cursor(0, { 2, 0 })
vim.cmd('Mtoc insert')
vim.api.nvim_buf_set_lines(0, -1, -1, false, { '## Later' })
vim.cmd('silent write')
check('saving a markdown file updates its ToC without setup()', vim.tbl_contains(buffer_lines(), '* [Later](#later)'))
vim.cmd('bwipeout!')
vim.fn.delete(saved)

local function close_undo_block()
  vim.cmd('let &undolevels = &undolevels')
end
local function undo_seq()
  return vim.fn.undotree().seq_last
end

local undone = vim.fn.tempname() .. '.md'
vim.cmd.edit(undone)
vim.api.nvim_buf_set_lines(0, 0, -1, false, document)
vim.api.nvim_win_set_cursor(0, { 2, 0 })
vim.cmd('Mtoc insert')
vim.cmd('silent write')
close_undo_block()
local seq, tick = undo_seq(), vim.b.changedtick
vim.cmd('silent write')
check('saving with the ToC current leaves no undo entry', undo_seq() == seq and vim.b.changedtick == tick)
vim.cmd('Mtoc update')
check(':Mtoc update with the ToC current changes nothing', vim.b.changedtick == tick)

local before_edit = buffer_lines()
vim.api.nvim_buf_set_lines(0, -1, -1, false, { '## Later' })
close_undo_block()
local edit_seq = undo_seq()
vim.cmd('silent write')
check(
  'saving joins the ToC change to the edit that caused it',
  undo_seq() == edit_seq and vim.tbl_contains(buffer_lines(), '* [Later](#later)')
)
vim.cmd('silent undo')
check('one undo takes back the edit and its ToC change together', vim.deep_equal(buffer_lines(), before_edit))

vim.api.nvim_buf_set_lines(0, -1, -1, false, { '## Again' })
close_undo_block()
vim.cmd('Mtoc update')
close_undo_block()
vim.cmd('silent undo')
vim.cmd('silent write')
check('a save straight after an undo still updates the ToC', vim.tbl_contains(buffer_lines(), '* [Again](#again)'))
vim.cmd('bwipeout!')
vim.fn.delete(undone)

-- The list `:Mtoc insert` writes for these headings, read from between its fences and their padding.
local function toc_of(lines)
  scratch(vim.list_extend({ '' }, lines), 1)
  vim.cmd('Mtoc insert')
  local inserted = buffer_lines()
  local end_fence = vim.fn.index(inserted, '<!-- mtoc-end -->') + 1
  local pad = config.opts.toc_list.padding_lines
  return vim.list_slice(inserted, 3 + pad, end_fence - pad - 1)
end

mtoc.setup({})
check(
  'two h3s with no h2 above them are siblings',
  vim.deep_equal(toc_of({ '### First H3', '### Second H3' }), { '* [First H3](#first-h3)', '* [Second H3](#second-h3)' })
)
check(
  'two h3s under an h2 nest once',
  vim.deep_equal(
    toc_of({ '## Section', '### Subsection 1', '### Subsection 2' }),
    { '* [Section](#section)', '  * [Subsection 1](#subsection-1)', '  * [Subsection 2](#subsection-2)' }
  )
)
check(
  'mixed levels nest by the headings above them',
  vim.deep_equal(toc_of({ '# Title', '## Section 1', '### Subsection 1.1', '### Subsection 1.2', '## Section 2', '### Subsection 2.1' }), {
    '* [Title](#title)',
    '  * [Section 1](#section-1)',
    '    * [Subsection 1.1](#subsection-11)',
    '    * [Subsection 1.2](#subsection-12)',
    '  * [Section 2](#section-2)',
    '    * [Subsection 2.1](#subsection-21)',
  })
)
check(
  'a skipped level nests one deeper, and its sibling stays beside it',
  vim.deep_equal(toc_of({ '## A', '#### B', '#### C', '### D' }), { '* [A](#a)', '  * [B](#b)', '  * [C](#c)', '  * [D](#d)' })
)
check(
  'a shallower heading after a deeper first one sits at the top',
  vim.deep_equal(toc_of({ '### A', '## B' }), { '* [A](#a)', '* [B](#b)' })
)

local release = { '## Version 1.29.0 (2022-05-21)' }
check(
  'gfm drops the dots in a version heading',
  vim.deep_equal(toc_of(release), { '* [Version 1.29.0 (2022-05-21)](#version-1290-2022-05-21)' })
)
mtoc.setup({ toc_list = { link_formatter = 'forgejo' } })
check(
  'forgejo turns each run of punctuation into one dash',
  vim.deep_equal(toc_of(release), { '* [Version 1.29.0 (2022-05-21)](#version-1-29-0-2022-05-21)' })
)
check(
  'forgejo keeps underscores, and suffixes a repeat',
  vim.deep_equal(toc_of({ '## snake_case name', '## A', '## A' }), { '* [snake_case name](#snake_case-name)', '* [A](#a)', '* [A](#a-1)' })
)
check('forgejo names an empty slug heading', vim.deep_equal(toc_of({ '## !!!' }), { '* [!!!](#heading)' }))

check(
  'a wiki link in a heading is reduced to its text, or to its alias',
  vim.deep_equal(
    toc_of({ '## [[Note]]', '## See [[Other|the other]] page' }),
    { '* [Note](#note)', '* [See the other page](#see-the-other-page)' }
  )
)

mtoc.setup({ headings = { max_level = 3 } })
check(
  'max_level drops deeper headings, which still count toward repeated slugs',
  vim.deep_equal(toc_of({ '## A', '### B', '#### A', '## A' }), { '* [A](#a)', '  * [B](#b)', '* [A](#a-2)' })
)
mtoc.setup({ headings = { min_level = 2 } })
check(
  'min_level drops shallower headings, and the next level sits at the top',
  vim.deep_equal(toc_of({ '# Title', '## A', '### B' }), { '* [A](#a)', '  * [B](#b)' })
)
mtoc.setup({})

local repeated = vim.list_extend({ '# A', '' }, fenced({ '* [A](#a-1)' }))
table.insert(repeated, '## A')
scratch({ '# A', '', '## A' }, 2)
vim.cmd('Mtoc insert')
check('a heading above the ToC still counts toward repeated slugs', vim.deep_equal(buffer_lines(), repeated))

mtoc.setup({ headings = { exclude = { '^Sub$' } } })
scratch(document, 2)
vim.cmd('Mtoc insert')
local excluded = { '* [One](#one)', '  * [Deep](#deep)', '* [Two](#two)' }
check('headings.exclude drops a match, which opens no level to nest under', vim.deep_equal(buffer_lines(), with_toc(excluded)))

mtoc.setup({
  headings = {
    exclude = function(heading)
      return heading == 'Deep'
    end,
  },
})
scratch(document, 2)
vim.cmd('Mtoc insert')
local by_function = { '* [One](#one)', '  * [Sub](#sub)', '* [Two](#two)' }
check('headings.exclude takes a function', vim.deep_equal(buffer_lines(), with_toc(by_function)))

mtoc.setup({ headings = { before_toc = true } })
scratch(document, 2)
vim.cmd('Mtoc insert')
local with_title = { '* [Title](#title)', '  * [One](#one)', '    * [Sub](#sub)', '      * [Deep](#deep)', '  * [Two](#two)' }
check('before_toc lists the title and inserts at the cursor', vim.deep_equal(buffer_lines(), with_toc(with_title)))
vim.api.nvim_buf_set_lines(0, -1, -1, false, { '## Three' })
vim.cmd('Mtoc update')
check(
  'before_toc updates the ToC where it is',
  buffer_lines()[3] == '<!-- mtoc-start -->' and vim.tbl_contains(buffer_lines(), '  * [Three](#three)')
)

mtoc.setup({ toc_list = { markers = { '*', '+', '-' }, cycle_markers = true } })
scratch(document, 2)
vim.cmd('Mtoc insert')
local cycled = { '* [One](#one)', '  + [Sub](#sub)', '    - [Deep](#deep)', '* [Two](#two)' }
check('cycle_markers picks each marker by level', vim.deep_equal(buffer_lines(), with_toc(cycled)))

mtoc.setup({ toc_list = { markers = '-' } })
mtoc.update_config({ toc_list = { indent_size = 4 } })
scratch(document, 2)
vim.cmd('Mtoc insert')
check('update_config merges onto the current options', vim.tbl_contains(buffer_lines(), '    - [Sub](#sub)'))

local defaults = vim.deepcopy(config.defaults)
mtoc.setup({ fences = true, auto_update = true })
config.opts.fences.start_text = 'changed'
table.insert(config.opts.headings.exclude, 'changed')
table.insert(config.opts.auto_update.events, 'changed')
check('setup() leaves defaults unwritten', vim.deep_equal(config.defaults, defaults))

mtoc.setup({ auto_update = { events = { 'BufWritePost' } } })
check('setup() re-registers the autocmd on its events', vim.deep_equal(events(), { 'BufWritePost' }))
mtoc.setup({ auto_update = false })
check('auto_update = false leaves no autocmd', #events() == 0)

mtoc.setup({})
vim.cmd('Mtoc toggle')
check(':Mtoc toggle turns auto-update off', #events() == 0)
scratch(document, 2)
vim.cmd('Mtoc insert')
check(':Mtoc insert still works with auto-update off', vim.deep_equal(buffer_lines(), with_toc(default_toc)))
vim.cmd('Mtoc toggle')
check(':Mtoc toggle turns auto-update back on', vim.deep_equal(events(), { 'BufWritePre' }))

mtoc.setup({ fences = false })
local unfenced = vim.fn.tempname() .. '.md'
vim.cmd.edit(unfenced)
local stale = vim.list_extend(with_toc(default_toc), { '## Later' })
vim.api.nvim_buf_set_lines(0, 0, -1, false, stale)
vim.cmd('silent write')
check('saving with fences off leaves a fenced ToC as it is', vim.deep_equal(buffer_lines(), stale))
vim.cmd('bwipeout!')
vim.fn.delete(unfenced)

-- A function compares by its presence, since the README's copy is a different closure.
local function comparable(value)
  if type(value) == 'function' then
    return 'function'
  end
  if type(value) ~= 'table' then
    return value
  end
  local copy = {}
  for key, item in pairs(value) do
    copy[key] = comparable(item)
  end
  return copy
end

local readme_block = {}
local in_section, in_block = false, false
for _, line in ipairs(vim.fn.readfile(repo_root .. '/README.md')) do
  if in_block and line == '```' then
    break
  elseif in_block then
    table.insert(readme_block, line)
  elseif vim.startswith(line, '## ') then
    in_section = vim.startswith(line, '## Full configuration')
  elseif in_section and line == '```lua' then
    in_block = true
  end
end
local readme_config = load('return ' .. table.concat(readme_block, '\n'))
check(
  "the README's full configuration lists every default at its value",
  readme_config ~= nil and vim.deep_equal(comparable(readme_config()), comparable(config.defaults))
)

local slash_copies = {}
for name in pairs(package.loaded) do
  if name:match('^mtoc/') then
    table.insert(slash_copies, name)
  end
end
check('every module is loaded once, by its dotted name', #slash_copies == 0)

if #failures > 0 then
  print('FAILED: ' .. table.concat(failures, ', '))
  vim.cmd('cquit')
end
print('all mtoc tests passed')
vim.cmd('qall!')
