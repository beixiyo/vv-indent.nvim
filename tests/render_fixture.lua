-- 在独立 child 内捕获生产 provider 的输出；不替换 scope/缩进算法
local F = { counts = {}, marks = {}, redraws = {}, animations = {} }
_G.F = F
vim.api.nvim_set_decoration_provider = function(_, provider) F.provider = provider end
vim.api.nvim_buf_set_extmark = function(buf, _, row, _, opts)
  F.marks[#F.marks + 1] = { buf = buf, row = row + 1, col = opts.virt_text_win_col,
    char = opts.virt_text[1][1], hl = opts.virt_text[1][2], priority = opts.priority }
  return 1
end
vim.api.nvim__redraw = function(opts) F.redraws[#F.redraws + 1] = opts end
package.loaded['vv-utils.animate'] = {
  add = function(_, _, callback, opts) F.animations[opts.id] = callback end,
  del = function(id) F.animations[id] = nil end,
}
for _, name in ipairs({ 'indent', 'prevnonblank', 'nextnonblank' }) do
  local original = vim.fn[name]
  vim.fn[name] = function(...)
    F.counts[name] = (F.counts[name] or 0) + 1
    return original(...)
  end
end
local scope = require('vv-indent.scope')
local find = scope.find
scope.find = function(...)
  F.counts.find = (F.counts.find or 0) + 1
  return find(...)
end
function F.setup(lines, animate)
  vim.bo.shiftwidth = 2
  vim.bo.tabstop = 8
  vim.bo.vartabstop = ''
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  require('vv-indent').setup({ animate = { enabled = animate == true } })
  F.counts = {}
end
function F.move(row)
  vim.api.nvim_win_set_cursor(0, { row, 0 })
  vim.api.nvim_exec_autocmds('CursorMoved', { modeline = false })
end
function F.draw(win)
  win = win or vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local count = vim.api.nvim_buf_line_count(buf)
  F.marks = {}
  if F.provider.on_start then F.provider.on_start() end
  if F.provider.on_win(nil, win, buf, 0, count) then
    for row = 0, count - 1 do F.provider.on_line(nil, win, buf, row) end
  end
  if F.provider.on_end then F.provider.on_end() end
  return vim.deepcopy(F.marks)
end
function F.active(marks)
  return vim.tbl_filter(function(mark) return mark.char == '│' end, marks)
end
function F.eq(actual, expected, message)
  assert(vim.deep_equal(actual, expected), message .. '\n实际: ' .. vim.inspect(actual)
    .. '\n预期: ' .. vim.inspect(expected))
end
return F
