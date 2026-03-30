---@meta

local M = {}

--- Validate and return the required buffer + window pair from config.
--- Both `buf` and `win` must be provided; an error is thrown if either is missing.
---@param config WindowConfig
---@return integer buf, integer win
function M.resolve_window(config)
    if not config.buf then
        error("UI: 'buf' is required in config but was not provided", 2)
    end
    if not config.win then
        error("UI: 'win' is required in config but was not provided", 2)
    end
    return config.buf, config.win
end

--- Returns the 0-based row at which new content should be written.
--- A brand-new buffer always contains one empty line; this helper reuses
--- that line so lists start at row 0 instead of row 1.
---@param buf integer
---@return integer
function M.append_start_row(buf)
    local n = vim.api.nvim_buf_line_count(buf)
    if n == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
        return 0
    end
    return n
end

return M
