local H = dofile(vim.env.VV_TEST_REPO .. '/tests/helpers.lua')
local T, child = H.new_set({ setup = 'render_fixture.lua' })

T['连续空行保留邻行最大缩进且同轮扫描摊销'] = function()
  child.lua_func(function()
    local F = _G.F
    local lines = { 'root', '  first' }
    for _ = 1, 200 do lines[#lines + 1] = '' end
    lines[#lines + 1] = '    last'
    lines[#lines + 1] = 'root'
    F.setup(lines)
    F.move(100)
    local first = F.draw()
    F.eq(#first, 403, '空行须继承较大的四列缩进，两侧非空行各自保留缩进')
    local active = F.active(first)
    F.eq({ #active, active[1].row, active[#active].row, active[1].col },
      { 104, 100, 203, 2 }, '光标空行的 scope 边界不可被空白区间缓存扩展')
    F.eq(F.draw(), first, '重复绘制不得改变 extmark 输出')
    F.eq(F.draw(), first, '第三轮绘制不得改变 extmark 输出')
    assert(F.counts.prevnonblank < 20 and F.counts.nextnonblank < 20,
      '连续空白区间应共享邻行查询，不能每个空行重新向两端扫描：' .. vim.inspect(F.counts))
    F.eq(F.counts.find, 1, '移动事件和随后相同状态的绘制应复用一次真实 scope 计算')
  end)
end

T['首尾全空白与纯空白文件不改变引导线'] = function()
  child.lua_func(function()
    local F = _G.F
    F.setup({ '', '\t ', '    body', '', ' ' })
    F.move(2)
    local marks = F.draw()
    F.eq(#marks, 10, '首尾空白必须继承唯一邻行的四列缩进')
    local active = F.active(marks)
    F.eq({ #active, active[1].row, active[#active].row }, { 2, 2, 3 },
      '首部空行 scope 从光标扩展到非空行而非整个空白区间')
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { '', '\t ', '  ' })
    F.eq(F.draw(), {}, '纯空白文件没有有效缩进，不应残留旧引导线')
  end)
end

T['光标进入旧区间内的二四二嵌套必须切换作用域'] = function()
  child.lua_func(function()
    local F = _G.F
    F.setup({ 'root', '  outer', '    inner', '  outer', 'root' })
    F.move(2)
    local outer = F.active(F.draw())
    F.eq({ #outer, outer[1].row, outer[3].row, outer[1].col }, { 3, 2, 4, 0 },
      '外层作用域覆盖整个二四二区域')
    F.move(3)
    local inner = F.active(F.draw())
    F.eq({ #inner, inner[1].row, inner[1].col }, { 1, 3, 2 },
      '光标仍在旧 scope 范围并不代表 scope 相同，内层必须用第二列引导线')
    F.move(4)
    F.eq(F.active(F.draw()), outer, '回到二列行必须恢复外层作用域')
  end)
end

T['同光标文本编辑和缩进选项变化不得复用陈旧结果'] = function()
  child.lua_func(function()
    local F = _G.F
    F.setup({ 'root', '\t  first', '', '\t  last', 'root' })
    F.move(2)
    local function expect(level, col)
      local marks = F.draw()
      F.eq(#marks, level * 3, '每行引导线数量须跟随实际缩进和 shiftwidth')
      local active = F.active(marks)
      F.eq({ #active, active[1].col, active[1].hl },
        { 3, col, 'VVIndentScope' .. level }, '作用域颜色和列须随选项或内容更新')
    end
    expect(5, 8)
    vim.bo.tabstop = 4
    expect(3, 4)
    vim.bo.vartabstop = '3,5'
    expect(2, 2)
    vim.bo.shiftwidth = 1
    expect(5, 4)
    vim.bo.shiftwidth = 0
    expect(1, 0) -- 保留插件既有 sw=0 回退 tabstop 语义，不改用 shiftwidth()
    vim.bo.shiftwidth = 2
    vim.api.nvim_buf_set_lines(0, 1, 4, false, { ' \t\t first', '', ' \t\t last' })
    expect(4, 6)
    vim.bo.vartabstop = '4,7'
    expect(6, 10)
    vim.bo.tabstop = 6
    expect(6, 10) -- vartabstop 生效时实际 tab 列宽不由 tabstop 决定
    vim.bo.shiftwidth = 0
    expect(2, 6)
    vim.bo.softtabstop = 3
    vim.bo.expandtab = true
    expect(2, 6) -- 插入选项不改变既有文本的显示缩进
    vim.bo.vartabstop = ''
    vim.bo.shiftwidth = 2
    vim.api.nvim_buf_set_lines(0, 1, 4, false, { '  first', '', '  last' })
    expect(1, 0)
    vim.api.nvim_buf_set_lines(0, 1, 4, false, { 'first', '', 'last' })
    F.eq(F.draw(), {}, '同一光标位置去除缩进必须清除全部引导线')
  end)
end

T['非当前窗口按自己的折叠状态隐藏作用域'] = function()
  child.lua_func(function()
    local F = _G.F
    F.setup({ 'root', '  first', '  middle', '  last', 'root' })
    F.move(2)
    local open_win = vim.api.nvim_get_current_win()
    vim.cmd('vsplit')
    local folded_win = vim.api.nvim_get_current_win()
    vim.wo.foldmethod = 'manual'
    vim.cmd('2,4fold')
    vim.api.nvim_set_current_win(open_win)
    F.eq(#F.active(F.draw(folded_win)), 0,
      '同 buffer 的非当前窗口已折叠，不能使用当前窗口未折叠的 scope')
    F.eq(#F.active(F.draw(open_win)), 3, '未折叠窗口仍应显示自己的 scope')
    vim.api.nvim_win_call(folded_win, function() vim.cmd('normal! zR') end)
    F.eq(#F.active(F.draw(folded_win)), 3, '无文本变化展开折叠后须立即恢复 scope')
  end)
end

T['不同窗口缓冲区与切换缓冲区保持缩进隔离'] = function()
  child.lua_func(function()
    local F = _G.F
    F.setup({ 'root', '\tbody', 'root' })
    F.move(2)
    local first_win = vim.api.nvim_get_current_win()
    local first_buf = vim.api.nvim_get_current_buf()
    local first = F.draw()
    vim.cmd('vnew')
    vim.bo.shiftwidth = 2
    vim.bo.tabstop = 4
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'root', '  body', 'root' })
    F.move(2)
    F.eq(#F.draw(), 1, '当前窗口使用自身 buffer 的两列缩进')
    F.eq(F.draw(first_win), first, '非当前窗口必须读取其 buffer 的 tabstop 和缩进')
    vim.api.nvim_win_set_buf(first_win, vim.api.nvim_get_current_buf())
    vim.api.nvim_win_set_cursor(first_win, { 2, 0 })
    F.eq(#F.draw(first_win), 1, '同窗口切换 buffer 不能复用旧 scope')
    vim.api.nvim_buf_delete(first_buf, { force = true })
    require('vv-indent').setup({ animate = { enabled = false }, char = { scope = '!' } })
    local marks = F.draw(first_win)
    F.eq({ #marks, marks[1].char }, { 1, '!' }, '卸载与重配置后不能恢复旧绘制状态')
  end)
end

T['动画中间帧局部重绘与终帧完整作用域不变'] = function()
  child.lua_func(function()
    local F = _G.F
    F.setup({ 'root', '  a', '  b', '  c', '  d', '  e', 'root' }, true)
    F.move(4)
    local win = vim.api.nvim_get_current_win()
    local tick = assert(F.animations['vv_indent_' .. win], '移动必须启动动画')
    tick(1, { done = false })
    local active = F.active(F.draw())
    F.eq({ #active, active[1].row, active[#active].row }, { 3, 3, 5 },
      '动画中间帧只高亮展开范围')
    F.eq(F.redraws[#F.redraws].range, { 2, 5 }, '中间帧保留已有局部 redraw 范围')
    tick(4, { done = true })
    active = F.active(F.draw())
    F.eq({ #active, active[1].row, active[#active].row }, { 5, 2, 6 },
      '动画终态须覆盖完整目标 scope')
    F.eq(F.redraws[#F.redraws].valid, false, '终帧仍需整窗刷新以清除旧着色')
    F.eq(F.counts.find, 1, '动画重绘不能重复扫描未变化的作用域')
    require('vv-indent').disable()
    F.eq(next(F.animations), nil, '关闭必须取消所有在途动画')

    -- 再走真实共享 timer 动画，捕获调度到生产 renderer 的终帧
    package.loaded['vv-utils.animate'] = nil
    package.loaded['vv-indent.render'] = nil
    require('vv-indent').setup({ animate = { enabled = true, step_ms = 10, total_ms = 40 } })
    F.move(4)
    F.redraws = {}
    assert(vim.wait(1000, function()
      local last = F.redraws[#F.redraws]
      return #F.redraws > 1 and last.valid == false
    end, 5), '真实动画必须在预算内到达终帧')
    active = F.active(F.draw())
    F.eq({ #active, active[1].row, active[#active].row }, { 5, 2, 6 },
      '真实 timer 动画结束后的生产绘制须覆盖完整 scope')
    require('vv-indent').disable()
  end)
end

T['同作用域内连续移动不触发整窗重绘，切出与切入各重绘一次'] = function()
  child.lua_func(function()
    local F = _G.F
    F.setup({ 'root', '  a', '  b', '  c', '  d', 'root', 'root2' }, false)
    F.move(2)
    F.eq(#F.redraws, 1, '首次进入作用域应触发一次整窗重绘')
    F.redraws = {}

    F.move(3)
    F.move(4)
    F.move(5)
    F.eq(#F.redraws, 0, '同作用域内上下移动不应触发整窗重绘：' .. vim.inspect(F.redraws))

    F.move(6)
    F.eq(#F.redraws, 1, '离开作用域回到无缩进行应只触发一次整窗重绘')
    F.redraws = {}

    F.move(7)
    F.eq(#F.redraws, 0, '无作用域之间移动不应触发整窗重绘')
  end)
end

return T
