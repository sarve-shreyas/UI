---@meta

---@class AutoWindowManagerConfig
---@field max_windows?       integer          Hard cap on window count (default 4); error thrown when already at this limit
---@field not_split_windows? integer[]        Window ids that must never be chosen as a split target
---@field on_enter?          fun(win: integer) Called whenever a managed window gains focus (WinEnter)
---@field on_exit?           fun(win: integer) Called once when a managed window is closed (WinClosed)

---@class AutoWindowManager
---@field open_new_window   fun(self: AutoWindowManager): integer, integer  Open a new optimally-placed window; returns buf, win
---@field close_win         fun(self: AutoWindowManager, win_id: integer)   Close a specific managed window by id
---@field close_first_win   fun(self: AutoWindowManager)                    Close the earliest-opened managed window still alive
---@field close_last_win    fun(self: AutoWindowManager)                    Close the most-recently-opened managed window still alive
---@field close_all_windows fun(self: AutoWindowManager)                    Close every managed window and reset internal state

local M = {}

--- Initialise a manager instance.
---
--- Algorithm used by open_new_window
--- ──────────────────────────────────
--- 1. Candidate set: all non-floating windows.
--- 2. Target: the window with the largest area (width × height).
---    Splitting the biggest cell minimises proportional disruption to every
---    other pane — greedy optimum for preserving readable neighbours.
--- 3. Direction — terminal cells are visually ≈ 2× taller than wide.
---    Scale height by CELL_ASPECT=2 to compare axes in the same visual unit:
---      width > height × 2  →  vsplit  (wide window  → add a column)
---      otherwise           →  split   (tall/square  → add a row)
---    Both halves trend toward a visually square shape (ergonomic optimum).
---@param config AutoWindowManagerConfig
---@return AutoWindowManager
function M.AutoWindowManager(config)
    config = config or {}
    local max_wins        = config.max_windows or 4

    -- Build a fast lookup set for windows that must never be split
    local no_split = {}
    for _, w in ipairs(config.not_split_windows or {}) do
        no_split[w] = true
    end

    --- Ordered list of windows opened by this manager (insertion order = open order).
    ---@type integer[]
    local managed_wins = {}

    --- Pick the best window to split and open a scratch buffer there.
    --- Errors if already at max_windows.
    ---@return integer buf, integer win
    local function do_open()
        local wins = {}
        for _, w in ipairs(vim.api.nvim_list_wins()) do
            if vim.api.nvim_win_get_config(w).relative == "" and not no_split[w] then
                wins[#wins + 1] = w
            end
        end

        if #wins == 0 then
            error("UI: AutoWindowManager has no splittable windows (all are in not_split_windows)", 3)
        end

        -- Count all real windows (including protected ones) for the cap check
        local total_wins = 0
        for _, w in ipairs(vim.api.nvim_list_wins()) do
            if vim.api.nvim_win_get_config(w).relative == "" then
                total_wins = total_wins + 1
            end
        end
        if total_wins >= max_wins then
            error(("UI: AutoWindowManager reached max_windows (%d); cannot open another window"):format(max_wins), 3)
        end

        -- Step 1: largest-area window
        local target_win = wins[1]
        local best_area  = 0
        for _, w in ipairs(wins) do
            local area = vim.api.nvim_win_get_width(w) * vim.api.nvim_win_get_height(w)
            if area > best_area then
                best_area  = area
                target_win = w
            end
        end

        -- Step 2: split direction via visual aspect ratio
        local tw          = vim.api.nvim_win_get_width(target_win)
        local th          = vim.api.nvim_win_get_height(target_win)
        local CELL_ASPECT = 2
        local split_cmd   = (tw > th * CELL_ASPECT) and "vsplit" or "split"

        -- Step 3: split and replace the duplicated buffer with a fresh scratch buf
        local prev_win = vim.api.nvim_get_current_win()
        vim.api.nvim_set_current_win(target_win)
        vim.cmd(split_cmd)
        local new_win = vim.api.nvim_get_current_win()
        local new_buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_win_set_buf(new_win, new_buf)
        vim.api.nvim_set_current_win(prev_win)

        return new_buf, new_win
    end

    --- Wire WinEnter / WinClosed autocmds for a newly opened window.
    --- Removes the window from managed_wins on close.
    ---@param new_win integer
    local function attach_lifecycle(new_win)
        local augroup = vim.api.nvim_create_augroup("UIAutoWinManager_" .. new_win, { clear = true })

        if config.on_enter then
            vim.api.nvim_create_autocmd("WinEnter", {
                group    = augroup,
                callback = function()
                    if vim.api.nvim_get_current_win() == new_win then
                        config.on_enter(new_win)
                    end
                end,
            })
        end

        vim.api.nvim_create_autocmd("WinClosed", {
            group   = augroup,
            pattern = tostring(new_win),
            once    = true,
            callback = function()
                -- Remove from tracking list
                for i, w in ipairs(managed_wins) do
                    if w == new_win then
                        table.remove(managed_wins, i)
                        break
                    end
                end

                if config.on_exit then config.on_exit(new_win) end
                vim.api.nvim_del_augroup_by_id(augroup)
            end,
        })
    end

    -- ── Public manager object ────────────────────────────────────────────────

    ---@type AutoWindowManager
    local mgr = {}

    --- Open a new optimally-placed scratch window.
    --- Returns the new buf and win so they can be passed to ListView / ListBuilder.
    ---@return integer buf, integer win
    function mgr:open_new_window()
        local buf, win = do_open()
        managed_wins[#managed_wins + 1] = win
        attach_lifecycle(win)
        return buf, win
    end

    --- Close a specific window by its id.
    --- Errors if the window is not valid.
    ---@param win_id integer
    function mgr:close_win(win_id)
        if not vim.api.nvim_win_is_valid(win_id) then
            error(("UI: window %d is not valid"):format(win_id), 2)
        end
        vim.api.nvim_win_close(win_id, true)
    end

    --- Close the earliest-opened managed window that is still alive.
    function mgr:close_first_win()
        for _, w in ipairs(managed_wins) do
            if vim.api.nvim_win_is_valid(w) then
                vim.api.nvim_win_close(w, true)
                return
            end
        end
        error("UI: AutoWindowManager has no open managed windows to close", 2)
    end

    --- Close the most-recently-opened managed window that is still alive.
    function mgr:close_last_win()
        for i = #managed_wins, 1, -1 do
            if vim.api.nvim_win_is_valid(managed_wins[i]) then
                vim.api.nvim_win_close(managed_wins[i], true)
                return
            end
        end
        error("UI: AutoWindowManager has no open managed windows to close", 2)
    end

    --- Close every window opened by this manager and reset internal tracking.
    --- Already-closed windows are skipped silently.
    function mgr:close_all_windows()
        for i = #managed_wins, 1, -1 do
            local w = managed_wins[i]
            if vim.api.nvim_win_is_valid(w) then
                vim.api.nvim_win_close(w, true)
            end
        end
        -- Clear the list; WinClosed autocmds may have already removed entries,
        -- but we reset unconditionally to guarantee a clean slate.
        managed_wins = {}
    end

    return mgr
end

return M
