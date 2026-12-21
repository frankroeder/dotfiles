local utils = require "utils"

---@type vim.lsp.Config
return {
  -- uv tool install (comp_python); Mason's ty venv has system site-packages, which shadow the project .venv
  cmd = { vim.fn.expand "~/.local/bin/ty", "server" },
  filetypes = { "python" },
  -- no marker (loose script): file's dir, else ty falls back to nvim's cwd and skips the file; unnamed buffer: the cwd
  -- (dirname "" is ".", which ty refuses and quits)
  root_dir = function(bufnr, on_dir)
    local markers = vim.list_extend({ "ty.toml" }, utils.root_markers["python"])
    local name = vim.api.nvim_buf_get_name(bufnr)
    on_dir(vim.fs.root(bufnr, markers) or (name ~= "" and vim.fs.dirname(name) or vim.fn.getcwd()))
  end,
  init_options = {
    logLevel = "info",
    logFile = vim.fn.stdpath "log" .. "/lsp.ty.log",
    -- PEP 723 scripts (`uv add --script`) get their own env with the declared deps (needs uv >= 0.12.3)
    experimental = { useUv = "scripts" },
  },
  settings = {
    ty = {
      diagnosticMode = "openFilesOnly", -- openFilesOnly, workspace, off
    },
  },
}
