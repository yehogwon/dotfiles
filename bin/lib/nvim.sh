# nvim plugins: headless nvim runs the checkout's nvim/init.lua, whose vim.pack.add downloads missing plugins.
# Installed plugins stay at their commit.

# Plugin directories in $1; 0 before the first install has made it.
count_plugins() {
    [[ -d "$1" ]] || { echo 0; return 0; }
    find "$1" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' '
}

# Install the plugins nvim/init.lua in checkout $1 asks for, as one line.
install_nvim_plugins() {
    local dir="$1" pack_dir before after out

    if ! command -v nvim >/dev/null 2>&1; then
        skip "neovim not found; plugins skipped"
        return 0
    fi
    pack_dir="$(nvim --headless -u NONE --cmd 'lua io.stdout:write(vim.fn.stdpath("data") .. "/site/pack/core/opt")' +qa 2>/dev/null)"
    before="$(count_plugins "$pack_dir")"
    # v:errmsg is set when init.lua errors, e.g. a plugin that failed to download
    if ! out="$(DOTFILES_NVIM="$dir/nvim" GIT_TERMINAL_PROMPT=0 nvim --headless \
            --cmd 'lua vim.opt.runtimepath:prepend(vim.env.DOTFILES_NVIM)' -u "$dir/nvim/init.lua" \
            -c 'if v:errmsg != "" | cquit | endif' +qa 2>&1 < /dev/null)"; then
        warn "nvim plugins: install failed"
        err_output "$out"
        return 0
    fi
    after="$(count_plugins "$pack_dir")"
    ok "nvim plugins: $before in place, $(( after - before )) installed"
}
