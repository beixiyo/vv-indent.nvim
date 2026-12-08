-- 渲染层：decoration provider 按需绘制竖线 extmark
-- on_win: 每次重绘缓存 per-window 状态（scope / leftcol / shiftwidth）
-- on_line: 每行绘制若干 ephemeral extmark
-- CursorMoved 后需要强制整窗重绘，否则未被 nvim 重绘的行会保留上一帧的 scope 着色
-- 动画：scope 变更时通过 vv-utils.animate 逐行展开

local hl = require('vv-indent.hl')
local scope_mod = require('vv-indent.scope')
local animate = require('vv-utils.animate')

local M = {}

local ns = vim.api.nvim_create_namespace('vv-indent')
local augroup = vim.api.nvim_create_augroup('vv-indent.render', { clear = true })
local enabled = false

---@type VVIndent.Config
local config

---@type table<integer, integer> 每个 window 上次光标所在行，用于换行时才刷新
local last_row = {}

---@class VVIndentWinState
---@field scope VVIndentScope|nil
---@field leftcol integer
---@field sw integer
---@field context? VVIndentContext 仅本轮绘制持有

---@type table<integer, VVIndentWinState|nil>
local win_state = {}

---@class VVIndentScopeCache
---@field bufnr integer
---@field row integer
---@field tick integer
---@field tabstop integer
---@field vartabstop string
---@field shiftwidth integer
---@field scope? VVIndentScope

---@type table<integer, VVIndentScopeCache> 每窗只保留最后一次精确查询，不按旧 scope 区间命中
local scope_cache = {}

---@class VVIndentAnim
---@field from integer  当前动画可见的起始行（1-based）
---@field to integer    当前动画可见的结束行（1-based）
---@field scope VVIndentScope  动画目标 scope
---@field origin? integer  out 动画的展开中心行（1-based），同 scope 内移动时实时刷新

---@type table<integer, VVIndentAnim|nil>
local win_anim = {}

---@param bufnr integer
---@return boolean
local function buf_active(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then return false end
  if vim.b[bufnr].vv_indent_disabled then return false end
  local bt = vim.bo[bufnr].buftype
  for _, v in ipairs(config.exclude_bt) do
    if v == bt then return false end
  end
  local ft = vim.bo[bufnr].filetype
  for _, v in ipairs(config.exclude_ft) do
    if v == ft then return false end
  end
  return true
end

---@param winid integer
---@param bufnr integer
---@return VVIndentWinState|nil
local function build_state(winid, bufnr)
  local ok_cur, cursor = pcall(vim.api.nvim_win_get_cursor, winid)
  if not ok_cur then return nil end

  local context = scope_mod.new_context()
  local bo = vim.bo[bufnr]
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)
  local cached = scope_cache[winid]

  if not cached or cached.bufnr ~= bufnr or cached.row ~= cursor[1] or cached.tick ~= tick
    or cached.tabstop ~= bo.tabstop or cached.vartabstop ~= bo.vartabstop
    or cached.shiftwidth ~= bo.shiftwidth
  then
    cached = {
      bufnr = bufnr,
      row = cursor[1],
      tick = tick,
      tabstop = bo.tabstop,
      vartabstop = bo.vartabstop,
      shiftwidth = bo.shiftwidth,
      scope = scope_mod.find(bufnr, cursor[1], context),
    }
    scope_cache[winid] = cached
  end

  local scope = cached.scope
  if scope then
    -- 折叠属于窗口，不能缓存到 buffer 缩进结果或借用当前窗口
    local closed = vim.api.nvim_win_call(winid, function()
      return vim.fn.foldclosed(scope.from)
    end)
    if closed ~= -1 then scope = nil end
  end

  local view = vim.api.nvim_win_call(winid, vim.fn.winsaveview)
  return {
    scope = scope,
    leftcol = view.leftcol or 0,
    sw = scope_mod.get_shiftwidth(bufnr),
    context = context,
  }
end

---@param winid integer
---@param scope VVIndentScope
local function start_anim(winid, scope)
  local anim_cfg = config.animate
  if not anim_cfg.enabled then
    win_anim[winid] = { from = scope.from, to = scope.to, scope = scope }
    return
  end

  local size = scope.to - scope.from
  if size <= 1 then
    win_anim[winid] = { from = scope.from, to = scope.to, scope = scope }
    return
  end

  local ok_cur, cursor = pcall(vim.api.nvim_win_get_cursor, winid)
  local cursor_line = ok_cur and cursor[1] or scope.from

  local id = 'vv_indent_' .. winid
  animate.del(id)

  win_anim[winid] = { from = cursor_line, to = cursor_line, scope = scope, origin = cursor_line }

  animate.add(0, size, function(value, ctx)
    if not vim.api.nvim_win_is_valid(winid) then
      animate.del(id)
      return
    end

    local anim = win_anim[winid]
    if not anim
      or anim.scope.from ~= scope.from
      or anim.scope.to ~= scope.to
      or anim.scope.level ~= scope.level
    then
      animate.del(id)
      return
    end

    local line = math.min(math.max(scope.from, anim.origin or cursor_line), scope.to)
    local style = anim_cfg.style

    if style == 'out' then
      anim.from = math.max(scope.from, line - value)
      anim.to = math.min(scope.to, line + value)
    elseif style == 'down' then
      anim.from = scope.from
      anim.to = math.min(scope.to, scope.from + value)
    elseif style == 'up' then
      anim.from = math.max(scope.from, scope.to - value)
      anim.to = scope.to
    end

    pcall(vim.api.nvim__redraw, {
      win = winid,
      range = { anim.from - 1, anim.to },
      valid = true,
      flush = false,
    })

    if ctx.done then
      anim.from = scope.from
      anim.to = scope.to
      pcall(vim.api.nvim__redraw, { win = winid, valid = false, flush = false })
    end
  end, {
    id = id,
    int = true,
    easing = anim_cfg.easing,
    duration = { step = anim_cfg.step_ms, total = anim_cfg.total_ms },
  })
end

---@param winid integer
local function clear_anim(winid)
  animate.del('vv_indent_' .. winid)
  win_anim[winid] = nil
end

---@class VVIndentPrevScope
---@field bufnr integer
---@field scope? VVIndentScope

---@type table<integer, VVIndentPrevScope|nil>
local prev_scope = {}

---@param a VVIndentScope|nil
---@param b VVIndentScope|nil
---@return boolean
local function same_scope(a, b)
  if a == nil and b == nil then return true end
  if a == nil or b == nil then return false end
  return a.from == b.from and a.to == b.to and a.level == b.level
end

---@param winid integer
---@param bufnr integer
---@param scope VVIndentScope|nil
---@return boolean changed 作用域是否发生变化，需要整窗重绘以清除旧着色
local function on_scope_change(winid, bufnr, scope)
  local prev_entry = prev_scope[winid]
  local prev = prev_entry and prev_entry.bufnr == bufnr and prev_entry.scope or nil
  prev_scope[winid] = { bufnr = bufnr, scope = scope }

  if not scope then
    clear_anim(winid)
    return prev ~= nil
  end

  if prev_entry and prev_entry.bufnr == bufnr and same_scope(prev, scope) then
    -- 同 scope 内移动光标：不重启动画，也不必整窗重绘；若动画进行中只刷新 out 展开中心
    local a = win_anim[winid]
    if a then
      local ok, c = pcall(vim.api.nvim_win_get_cursor, winid)
      if ok then a.origin = c[1] end
    end
    return false
  end

  start_anim(winid, scope)
  return true
end

---@param config_ VVIndent.Config
function M.setup(config_)
  config = config_
end

function M.enable()
  if enabled then return end
  enabled = true

  vim.api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI' }, {
    group = augroup,
    callback = function()
      local winid = vim.api.nvim_get_current_win()
      if not vim.api.nvim_win_is_valid(winid) then return end

      local row = vim.api.nvim_win_get_cursor(winid)[1]
      if last_row[winid] == row then return end
      last_row[winid] = row

      local bufnr = vim.api.nvim_win_get_buf(winid)
      if not buf_active(bufnr) then return end

      local state = build_state(winid, bufnr)
      if state and on_scope_change(winid, bufnr, state.scope) then
        pcall(vim.api.nvim__redraw, { win = winid, valid = false, flush = false })
      end
    end,
  })

  vim.api.nvim_create_autocmd('WinClosed', {
    group = augroup,
    callback = function(args)
      local winid = tonumber(args.match)
      if winid then
        last_row[winid] = nil
        clear_anim(winid)
        prev_scope[winid] = nil
        -- win_state 同样按 winid 持有，须一并清理，否则关窗后陈旧条目永不回收（内存泄漏）
        win_state[winid] = nil
        scope_cache[winid] = nil
      end
    end,
  })

  vim.api.nvim_create_autocmd('BufUnload', {
    group = augroup,
    callback = function(args)
      for winid, cached in pairs(scope_cache) do
        if cached.bufnr == args.buf then
          scope_cache[winid] = nil
          win_state[winid] = nil
        end
      end
    end,
  })

  vim.api.nvim_set_decoration_provider(ns, {
    on_win = function(_, winid, bufnr, _, _)
      if not buf_active(bufnr) then
        win_state[winid] = nil
        scope_cache[winid] = nil
        return false
      end
      win_state[winid] = build_state(winid, bufnr)
      return win_state[winid] ~= nil
    end,
    on_line = function(_, winid, bufnr, row)
      local state = win_state[winid]
      if not state or not state.context then return end

      local sw = state.sw
      local row1 = row + 1
      local eff_indent = scope_mod.effective_indent(bufnr, row1, state.context)
      if eff_indent < sw then return end

      local max_level = math.floor(eff_indent / sw)
      local scope = state.scope

      local scope_col = -1
      local scope_level = 0
      local in_anim_range = true

      if scope and row1 >= scope.from and row1 <= scope.to and scope.level > 0 then
        local anim = win_anim[winid]
        if anim
          and anim.scope.from == scope.from
          and anim.scope.to == scope.to
          and anim.scope.level == scope.level
        then
          in_anim_range = row1 >= anim.from and row1 <= anim.to
        end

        if in_anim_range then
          scope_level = scope.level
          scope_col = (scope_level - 1) * sw
        end
      end

      local scope_hl = scope_level > 0
        and hl.scope_hl(scope_level, #config.colors.scope)
        or nil

      for lvl = 1, max_level do
        local buf_col = (lvl - 1) * sw
        local win_col = buf_col - state.leftcol
        if win_col >= 0 then
          local is_scope = buf_col == scope_col and in_anim_range
          local group = is_scope and scope_hl or hl.INDENT
          local char = is_scope and config.char.scope or config.char.indent
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
            virt_text = { { char, group } },
            virt_text_pos = 'overlay',
            virt_text_win_col = win_col,
            hl_mode = 'combine',
            ephemeral = true,
            priority = is_scope and config.scope_priority or config.priority,
            strict = false,
          })
        end
      end
    end,
    on_end = function()
      -- 行缓存只随本轮按需查询增长，不保留全文或历史版本
      for _, state in pairs(win_state) do
        state.context = nil
      end
    end,
  })
end

function M.disable()
  if not enabled then return end
  enabled = false
  vim.api.nvim_clear_autocmds({ group = augroup })
  vim.api.nvim_set_decoration_provider(ns, {})

  for winid in pairs(win_anim) do
    clear_anim(winid)
  end
  win_state = {}
  scope_cache = {}
  last_row = {}
  prev_scope = {}

  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    end
  end
end

return M
