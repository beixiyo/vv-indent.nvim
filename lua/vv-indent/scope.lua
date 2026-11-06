-- 基于缩进的作用域检测
-- 光标所在块 = 以光标行的有效缩进为下限，向上下扩展的最大连续非空白行范围

---@class VVIndentScope
---@field from integer    起始行（1-based，inclusive）
---@field to integer      结束行（1-based，inclusive）
---@field indent integer  作用域缩进（列数）
---@field level integer   作用域深度（indent / shiftwidth，1-based）

local M = {}

---@param bufnr integer
---@return integer
local function get_shiftwidth(bufnr)
  local sw = vim.bo[bufnr].shiftwidth
  if sw == 0 then sw = vim.bo[bufnr].tabstop end
  if sw == 0 then sw = 2 end
  return sw
end

---@class VVIndentContext
---@field indents table<integer, integer> 已请求绘制/有效缩进的非空行及空白邻行
---@field blank? { from: integer, to: integer, indent: integer } 最近查询的连续空白区间

--- 仅供同一 buffer 的同步计算/绘制轮次使用，不跨编辑或选项变化保留
---@return VVIndentContext
function M.new_context()
  return { indents = {} }
end

--- 调用方须已进入目标 buffer 上下文，且 row 是非空行
---@param context VVIndentContext
---@param row integer
---@return integer
local function line_indent(context, row)
  local indent = context.indents[row]
  if indent == nil then
    indent = vim.fn.indent(row)
    context.indents[row] = indent
  end
  return indent
end

--- 有效缩进：空白行用邻近非空行的最大缩进推断
---@param bufnr integer
---@param row integer  1-based
---@param context? VVIndentContext
---@return integer
function M.effective_indent(bufnr, row, context)
  context = context or M.new_context()
  if context.indents[row] ~= nil then return context.indents[row] end
  local blank = context.blank
  if blank and row >= blank.from and row <= blank.to then return blank.indent end

  local line = vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1]
  if not line then return 0 end

  -- 必须在目标 buffer 上下文中调用 vim.fn.indent 等函数，
  -- 否则在未 focus 的窗口中绘制时，会读取 active buffer 的缩进导致算错
  return vim.api.nvim_buf_call(bufnr, function()
    if not line:match('^%s*$') then
      return line_indent(context, row)
    end
    local prev = vim.fn.prevnonblank(row)
    local next_row = vim.fn.nextnonblank(row)
    local prev_i = prev > 0 and line_indent(context, prev) or 0
    local next_i = next_row > 0 and line_indent(context, next_row) or 0
    local indent = math.max(prev_i, next_i)
    -- 只记录区间，不逐行填充；长空白段只在首次消费时向两端查询
    context.blank = {
      from = prev + 1,
      to = next_row > 0 and next_row - 1 or vim.api.nvim_buf_line_count(bufnr),
      indent = indent,
    }
    return indent
  end)
end

---@param bufnr integer
---@param cursor_row integer  1-based
---@param context? VVIndentContext
---@return VVIndentScope|nil
function M.find(bufnr, cursor_row, context)
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  if cursor_row < 1 or cursor_row > line_count then return nil end

  context = context or M.new_context()
  local indent = M.effective_indent(bufnr, cursor_row, context)
  if indent <= 0 then return nil end

  local sw = get_shiftwidth(bufnr)

  local from = cursor_row
  local to = cursor_row

  vim.api.nvim_buf_call(bufnr, function()
    -- 扩展只消费已有行缓存，不把可能遍历全文的 scope 扫描填入缓存
    -- 向上扩展：遇到缩进 < indent 的非空行则停止
    local cur = cursor_row
    while cur > 1 do
      local prev = vim.fn.prevnonblank(cur - 1)
      if prev == 0 then break end
      if (context.indents[prev] or vim.fn.indent(prev)) < indent then break end
      from = prev
      cur = prev
    end

    -- 向下扩展
    cur = cursor_row
    while cur < line_count do
      local next_row = vim.fn.nextnonblank(cur + 1)
      if next_row == 0 or next_row == cur then break end
      if (context.indents[next_row] or vim.fn.indent(next_row)) < indent then break end
      to = next_row
      cur = next_row
    end
  end)

  return {
    from = from,
    to = to,
    indent = indent,
    level = math.floor(indent / sw),
  }
end

M.get_shiftwidth = get_shiftwidth

return M
