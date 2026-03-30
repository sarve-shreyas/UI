---@meta

local utils = require("ui.list.utils")

---@class UIState
---@field items any[]
---@field config ListViewConfig|ListBuilderConfig
---@field start_row integer

---@class WindowConfig
---@field buf integer
---@field win integer

---@class ListBuilderConfig : WindowConfig
---@field item_count integer
---@field item_builder fun(index: integer): any
---@field keymaps? table<string, fun(state: UIState)>
---@field item_keymaps? table<string, fun(item: any, index: integer)>

--- Per-buffer UI state (local to this module).
---@type table<integer, UIState>
local state = {}

--- Attach buffer-local keymaps with correct item-index resolution.
---@param buf integer
---@param win integer
---@param config ListBuilderConfig
---@param items any[]
---@param start_row integer
local function attach_keymaps(buf, win, config, items, start_row)
    state[buf] = { items = items, config = config, start_row = start_row }

    if config.keymaps then
        for key, fn in pairs(config.keymaps) do
            vim.keymap.set("n", key, function()
                fn(state[buf])
            end, { buffer = buf, noremap = true, silent = true })
        end
    end

    if config.item_keymaps then
        for key, fn in pairs(config.item_keymaps) do
            vim.keymap.set("n", key, function()
                local row  = vim.api.nvim_win_get_cursor(0)[1]
                local idx  = row - state[buf].start_row
                local item = state[buf].items[idx]
                if item then fn(item, idx) end
            end, { buffer = buf, noremap = true, silent = true })
        end
    end

    vim.keymap.set("n", "q", function()
        vim.api.nvim_win_close(win, true)
    end, { buffer = buf, noremap = true, silent = true })

    vim.api.nvim_create_autocmd("BufWipeout", {
        buffer   = buf,
        callback = function() state[buf] = nil end,
    })
end

local M = {}

--- RecyclerView-style lazy list builder.
---
--- The buffer is pre-filled with `item_count` empty placeholder lines so
--- scrolling and the scroll-bar work correctly from the start.
--- `item_builder` is only called for items that enter the visible viewport
--- (plus an overscan margin). Already-computed items are cached so the
--- builder is never invoked more than once per index.
--- Contiguous dirty ranges are flushed in a single nvim_buf_set_lines call
--- to minimise API overhead.
---@param config ListBuilderConfig
---@return integer buf, integer win
function M.ListBuilder(config)
    local buf, win = utils.resolve_window(config)

    local total     = config.item_count
    local start_row = utils.append_start_row(buf)

    -- Reserve space with placeholder lines so the scrollbar reflects total size
    local placeholders = {}
    for _ = 1, total do placeholders[#placeholders + 1] = "" end

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, start_row, -1, false, placeholders)
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype   = "ui-listbuilder"

    ---@type table<integer, string>
    local text_cache = {}
    ---@type table<integer, boolean>
    local rendered   = {}
    ---@type any[]
    local items      = {}
    local OVERSCAN   = 5

    --- Write unrendered items whose 1-based indices fall in [lo, hi].
    --- Skips already-rendered indices and flushes each contiguous dirty
    --- run with a single nvim_buf_set_lines call (O(visible) API calls).
    ---@param lo integer
    ---@param hi integer
    local function render_range(lo, hi)
        lo = math.max(1, lo)
        hi = math.min(total, hi)
        if lo > hi then return end

        ---@type integer?
        local run_start = nil
        ---@type string[]
        local run_lines = {}

        local function flush()
            if run_start then
                vim.bo[buf].modifiable = true
                vim.api.nvim_buf_set_lines(
                    buf,
                    start_row + run_start - 1,
                    start_row + run_start - 1 + #run_lines,
                    false,
                    run_lines
                )
                vim.bo[buf].modifiable = false
                run_start = nil
                run_lines = {}
            end
        end

        for i = lo, hi do
            if not rendered[i] then
                if not text_cache[i] then
                    local item    = config.item_builder(i)
                    items[i]      = item
                    text_cache[i] = tostring(item)
                end
                rendered[i]               = true
                run_start                 = run_start or i
                run_lines[#run_lines + 1] = text_cache[i]
            else
                flush()
            end
        end
        flush()
    end

    --- Return the visible item-index range [lo, hi] (1-based) for win.
    ---@return integer lo, integer hi
    local function visible_items()
        local info = vim.fn.getwininfo(win)
        if info and info[1] then
            return info[1].topline - start_row, info[1].botline - start_row
        end
        local height = vim.api.nvim_win_get_height(win)
        local cursor = vim.api.nvim_win_get_cursor(win)[1]
        return cursor - start_row, cursor - start_row + height - 1
    end

    local lo, hi = visible_items()
    render_range(lo - OVERSCAN, hi + OVERSCAN)

    vim.api.nvim_create_autocmd("WinScrolled", {
        pattern  = tostring(win),
        callback = function()
            local vlo, vhi = visible_items()
            render_range(vlo - OVERSCAN, vhi + OVERSCAN)
        end,
    })

    attach_keymaps(buf, win, config, items, start_row)
    return buf, win
end

return M
