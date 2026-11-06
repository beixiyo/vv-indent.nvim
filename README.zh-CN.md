<div align="center">
  <h1>vv-indent.nvim</h1>
  <p><a href="./README.md">English</a> | 中文</p>
  <img src="https://github.com/beixiyo/vv-indent.nvim/releases/download/assets-2026-07-25/vv-indent.png" alt="vv-indent 演示" width="900" />
  <p>想要我的 Neovim 配置？查看 <a href="https://github.com/beixiyo/dotfiles">dotfiles</a></p>
  <em>轻量级缩进参考线 — 当前作用域彩虹色、光标移动实时更新</em>
  <p>
  <img src="https://img.shields.io/badge/Neovim-0.10+-57A143?style=flat-square&logo=neovim&logoColor=white" alt="Requires Neovim 0.10+" />
  <img src="https://img.shields.io/badge/Lua-2C2D72?style=flat-square&logo=lua&logoColor=white" alt="Lua" />
  </p>
</div>

---

## 为什么要这个插件

`indent-blankline.nvim` 基于 treesitter 检测作用域 — 整个函数/块是一个 scope，光标在函数体内上下移动时颜色不变

vv-indent 基于**缩进级别**检测作用域，光标一移动颜色就跟着换，体验更接近 VSCode。依赖 [vv-utils.nvim](https://github.com/beixiyo/vv-utils.nvim) 提供动画与高亮，不要求 treesitter parser，基于 `nvim_set_decoration_provider` 按需渲染，不保留全文缩进缓存

## 安装

```lua
{
  'beixiyo/vv-indent.nvim',
  dependencies = { 'beixiyo/vv-utils.nvim' },
  event = { 'BufReadPost', 'BufNewFile' },
  ---@type VVIndent.Config
  opts = {
    enabled = true,
    style = {
      scope  = 'solid',    -- 当前作用域竖线：'dashed' | 'solid'（→ │ / ┆）
      indent = 'dashed',   -- 非作用域缩进线：'dashed' | 'solid'
    },
    char = {
      scope  = nil,        -- 自定义字符，设置后优先于 style.scope
      indent = nil,        -- 自定义字符，设置后优先于 style.indent
    },
    priority = 1,          -- 非作用域 extmark 优先级
    scope_priority = 200,  -- 作用域 extmark 优先级
    exclude_ft = {
      'help', 'dashboard', 'neo-tree', 'Trouble', 'lazy', 'mason',
      'notify', 'toggleterm', 'lazyterm', 'gitcommit', 'man',
    },
    exclude_bt = { 'nofile', 'terminal', 'prompt', 'quickfix' },
    animate = {
      enabled = true,      -- 是否启用 scope 展开动画
      step_ms = 20,        -- 每步间隔（ms）
      total_ms = 500,      -- 最大动画时长（ms）
      style = 'out',       -- 展开方向：'out' | 'down' | 'up'
      easing = 'linear',   -- 缓动函数：linear / outQuad / outCubic / inQuad / inOutQuad
    },
    colors = {
      indent = '#3B4048',  -- 非作用域缩进线颜色
      scope = {            -- 作用域按深度循环的彩虹色
        '#E06C75', '#E5C07B', '#61AFEF', '#D19A66',
        '#98C379', '#C678DD', '#56B6C2',
      },
    },
  },
}
```

## 配置

| 选项 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `enabled` | `boolean` | `true` | 全局开关 |
| `style.scope` | `'dashed' \| 'solid'` | `'solid'` | 作用域竖线样式（`solid` → `│`，`dashed` → `┆`） |
| `style.indent` | `'dashed' \| 'solid'` | `'dashed'` | 非作用域缩进线样式 |
| `char.scope` | `string?` | `nil` | 自定义字符，设置后优先于 `style.scope` |
| `char.indent` | `string?` | `nil` | 自定义字符，设置后优先于 `style.indent` |
| `priority` | `integer` | `1` | 非作用域 extmark 优先级 |
| `scope_priority` | `integer` | `200` | 作用域 extmark 优先级 |
| `exclude_ft` | `string[]` | `{ 'help', 'dashboard', ... }` | 排除的 filetype |
| `exclude_bt` | `string[]` | `{ 'nofile', 'terminal', ... }` | 排除的 buftype |
| `animate.enabled` | `boolean` | `true` | 是否启用 scope 展开动画 |
| `animate.step_ms` | `number` | `20` | 每步间隔（ms） |
| `animate.total_ms` | `number` | `500` | 最大动画时长（ms） |
| `animate.style` | `'out' \| 'down' \| 'up'` | `'out'` | 展开方向（out=从光标向两端） |
| `animate.easing` | `string` | `'linear'` | 缓动函数（linear / outQuad / outCubic / inQuad / inOutQuad） |
| `colors.indent` | `string` | `'#3B4048'` | 非作用域缩进线颜色 |
| `colors.scope` | `string[]` | *7 色彩虹* | 作用域按深度循环的颜色列表 |

## 开发测试

```sh
./tests/run.sh [literal-filter]
```

要求 Unix-like 系统、Neovim 0.12+、Git、POSIX shell，以及包含 `dev/test/` 的已有 vv-utils.nvim 源码。入口发现开发集合或已安装源码；`VV_UTILS` 可覆盖路径，`NVIM_BIN` 可指定 Neovim。不读取个人配置，不下载 vv 插件

套件在独立 child 中驱动生产光标/自动命令与 decoration provider 链，捕获 extmark 输出，并验证连续空白扫描次数、嵌套 scope、编辑/缩进选项失效、多窗 buffer/折叠和动画终态。不要求 parser；headless 数据验证不代表真实 TUI 绘制性能或视觉验收

过滤为字面子串，无匹配非零退出。依赖发现、mini.test 准备与隔离契约见 [共享测试说明](https://github.com/beixiyo/vv-utils.nvim/blob/main/dev/test/README.zh-CN.md)
