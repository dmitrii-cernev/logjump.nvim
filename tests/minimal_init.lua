local plenary_path = vim.fn.stdpath("data") .. "/site/pack/vendor/start/plenary.nvim"
if vim.fn.isdirectory(plenary_path) == 0 then
  plenary_path = vim.fn.getcwd() .. "/.tests/plenary.nvim"
  if vim.fn.isdirectory(plenary_path) == 0 then
    vim.fn.system({
      "git", "clone", "--depth=1",
      "https://github.com/nvim-lua/plenary.nvim",
      plenary_path,
    })
  end
end

vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(plenary_path)
vim.cmd("runtime plugin/plenary.vim")
