---@meta

local utils = require("ui.list.utils")

---@class UIState
---@field items any[]
---@field config ListViewConfig|ListBuilderConfig
---@field start_row integer

---@class WindowConfig
---@field buf integer
---@field win integer

---@class ListViewConfig : WindowConfig
---@field children? (string|any)[]
---@field keymaps? table<string, fun(state: UIState)>
---@field item_keymaps? table<string, fun(item: any, index: integer)>

--- Per-buffer UI state (local to this module).
---@type table<integer, UIState>
local state = {}

--- Attach buffer-local keymaps with correct item-index resolution.
--- start_row is the 0-based buffer row where the list begins, so that
--- pressing a key while the cursor is on row R maps to item (R - start_row).
---@param buf integer
---@param win integer
---@param config ListViewConfig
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

--- Append a static list of items to a buffer.
--- Content is always appended after whatever lines already exist so the
--- caller can pre-populate the buffer with headers or other UI elements.
---@param config ListViewConfig
---@return integer buf, integer win
function M.ListView(config)
    local buf, win = utils.resolve_window(config)

    local items = config.children or {}
    ---@type string[]
    local lines = {}
    for _, item in ipairs(items) do
        lines[#lines + 1] = tostring(item)
    end

    local start_row = utils.append_start_row(buf)

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, start_row, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype   = "ui-listview"

    attach_keymaps(buf, win, config, items, start_row)
    return buf, win
end

return M
