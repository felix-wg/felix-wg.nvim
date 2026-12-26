-- Ask a question about the current visual selection in an OpenCode session.
--
-- The selection, its file and line range open an interactive OpenCode session
-- in a terminal split next to the code, with the question as its first message.
-- The session stays live for follow-ups: `<C-w>l` focuses the panel and `<C-w>h`
-- returns to the code, from terminal mode as well. Asking keeps the cursor and
-- the visual selection in the code window, so the panel never interrupts editing.

local M = {}

M.config = {
  cmd = { 'opencode', 'mini', '--model', 'claude-agent/haiku' },
  width = 0.4,
}

local function selection()
  local from, to = vim.fn.getpos "'<", vim.fn.getpos "'>"
  local file = vim.fn.expand '%:.'

  return {
    code = table.concat(vim.fn.getregion(from, to, { type = vim.fn.visualmode() }), '\n'),
    file = file ~= '' and file or '[unsaved buffer]',
    filetype = vim.bo.filetype,
    first = from[2],
    last = to[2],
  }
end

local function prompt(context, question)
  return table.concat({
    ('Question about %s, lines %d-%d:'):format(context.file, context.first, context.last),
    '',
    '```' .. context.filetype,
    context.code,
    '```',
    '',
    question,
    '',
    'Answer concisely, as plain prose. Only read other files if the selection'
      .. ' alone cannot answer it. Do not change any files unless I ask.',
  }, '\n')
end

local function open_session(text)
  if vim.fn.executable(M.config.cmd[1]) == 0 then
    vim.notify(('ask.nvim: %s not found in PATH'):format(M.config.cmd[1]), vim.log.levels.ERROR)
    return
  end

  local origin = vim.api.nvim_get_current_win()

  -- Reuse the panel from the previous question rather than stacking splits.
  if M.win and vim.api.nvim_win_is_valid(M.win) then
    vim.api.nvim_set_current_win(M.win)
  else
    vim.cmd 'botright vsplit'
    vim.api.nvim_win_set_width(0, math.floor(vim.o.columns * M.config.width))
    M.win = vim.api.nvim_get_current_win()
  end

  local previous = vim.api.nvim_win_get_buf(0)
  vim.api.nvim_win_set_buf(0, vim.api.nvim_create_buf(false, true))
  if vim.bo[previous].buftype == 'terminal' then
    vim.api.nvim_buf_delete(previous, { force = true })
  end

  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.winfixwidth = true

  local cmd = vim.list_extend(vim.deepcopy(M.config.cmd), { '--prompt', text })
  vim.fn.jobstart(cmd, { term = true, cwd = vim.fn.getcwd() })

  -- Terminal mode sends <C-w> to the session, so window commands need to be
  -- mapped back out of it explicitly.
  local buf = vim.api.nvim_win_get_buf(0)
  for _, key in ipairs { 'h', 'j', 'k', 'l', 'w', 'W', 'p', 'c', 'q', 'o' } do
    vim.keymap.set('t', '<C-w>' .. key, '<C-\\><C-n><C-w>' .. key, { buffer = buf })
  end

  -- Hand the cursor back to the code and restore the selection. Feeding the
  -- keys instead of running them keeps visual mode active once this returns.
  vim.api.nvim_set_current_win(origin)
  vim.api.nvim_feedkeys('gv', 'n', false)
end

--- Prompts for a question about the current visual selection and answers it in
--- a split to the right.
function M.ask()
  local context = selection()
  vim.ui.input({ prompt = 'Ask: ' }, function(question)
    if not question or question == '' then
      return
    end
    open_session(prompt(context, question))
  end)
end

function M.setup(opts)
  M.config = vim.tbl_extend('force', M.config, opts or {})

  vim.keymap.set('x', '<leader>aa', function()
    -- Leave visual mode first so the '< and '> marks are set.
    vim.api.nvim_feedkeys(vim.keycode '<Esc>', 'nx', false)
    M.ask()
  end, { desc = '[A]sk about selection' })
end

return M
