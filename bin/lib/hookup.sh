# The managed blocks that hook this repo's configs into the user's own config files. Needs ui.sh.
# install writes them with hook_up_configs; pull only compares them with check_configs.

SHELL_BEGIN="# >>> dotfiles >>>"
SHELL_END="# <<< dotfiles <<<"
VIM_BEGIN="\" >>> dotfiles >>>"
VIM_END="\" <<< dotfiles <<<"
LUA_BEGIN="-- >>> dotfiles >>>"
LUA_END="-- <<< dotfiles <<<"
GIT_BEGIN="; >>> dotfiles >>>"
GIT_END="; <<< dotfiles <<<"

HOOKUP_CHECK=0     # 1: compare only, write nothing
HOOKUP_IN_PLACE=0
HOOKUP_CHANGED=0
HOOKUP_STALE=()    # labels of files whose block is missing or out of date (check only)

ghostty_config_file() {
    if [[ "$(uname -s)" == "Darwin" ]]; then
        printf '%s\n' "$HOME/Library/Application Support/com.mitchellh.ghostty/config.ghostty"
    else
        printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/ghostty/config.ghostty"
    fi
}

ensure_trailing_newline() {
    local file="$1"

    if [[ -s "$file" && -n "$(tail -c 1 "$file" 2>/dev/null)" ]]; then
        printf '\n' >> "$file"
    fi
}

write_managed_block() {
    local begin_marker="$1"
    local end_marker="$2"
    local payload="$3"

    printf '%s\n' "$begin_marker"
    while IFS= read -r line; do
        printf '%s\n' "$line"
    done <<< "$payload"
    printf '%s\n\n' "$end_marker"
}

# The file with its first managed block replaced where it stands, and any later copies dropped.
replace_managed_block() {
    local input_file="$1"
    local output_file="$2"
    local begin_marker="$3"
    local end_marker="$4"
    local payload="$5"

    BLOCK_TEXT="$begin_marker"$'\n'"$payload"$'\n'"$end_marker" awk -v begin_marker="$begin_marker" -v end_marker="$end_marker" '
        $0 == begin_marker {if (!done) print ENVIRON["BLOCK_TEXT"]; done = 1; skip = 1; next}
        skip && $0 == end_marker {skip = 0; next}
        !skip {print}
    ' "$input_file" > "$output_file"
}

reset_broken_symlink() {
    local file="$1"
    local label="$2"
    local link_target

    [[ -L "$file" && ! -e "$file" ]] || return 0

    link_target="$(readlink "$file")"
    if ! rm -f "$file"; then
        warn "$label links to $link_target, which does not exist, and the link could not be removed; skipped"
        return 1
    fi

    warn "$label linked to $link_target, which does not exist; replaced it with a new file"
    return 0
}

# Readies the file for writing; when checking, a broken link only counts as out of date.
prepare_target() {
    local file="$1"
    local label="$2"

    if (( HOOKUP_CHECK )); then
        if [[ -L "$file" && ! -e "$file" ]]; then
            HOOKUP_STALE+=("$label")
            return 1
        fi
        return 0
    fi

    reset_broken_symlink "$file" "$label" || return 1
    mkdir -p "$(dirname "$file")"
    touch "$file"
}

# Puts the new content in place only when it differs; when checking, notes that it differs.
put_if_changed() {
    local new_file="$1"
    local file="$2"
    local label="$3"

    if cmp -s "$new_file" "$file"; then
        HOOKUP_IN_PLACE=$((HOOKUP_IN_PLACE + 1))
    elif (( HOOKUP_CHECK )); then
        HOOKUP_STALE+=("$label")
    else
        cat "$new_file" > "$file"    # in place, so the file keeps its mode and stays a link if it is one
        ok "updated $label"
        HOOKUP_IN_PLACE=$((HOOKUP_IN_PLACE + 1))
        HOOKUP_CHANGED=$((HOOKUP_CHANGED + 1))
    fi
    rm -f "$new_file"
}

append_block() {
    local file="$1"
    local begin_marker="$2"
    local end_marker="$3"
    local payload="$4"
    local label="$5"
    local src
    local begin_count
    local end_count
    local tmp_file

    prepare_target "$file" "$label" || return 0
    src="$file"
    [[ -e "$src" ]] || src=/dev/null

    begin_count="$(grep -Fxc -e "$begin_marker" "$src" || true)"
    end_count="$(grep -Fxc -e "$end_marker" "$src" || true)"

    if [[ "$begin_count" -ne "$end_count" ]]; then
        warn "$label has mismatched markers; skipped"
        return 0
    fi

    tmp_file="$(mktemp)"
    if [[ "$begin_count" -gt 0 ]]; then
        replace_managed_block "$src" "$tmp_file" "$begin_marker" "$end_marker" "$payload"
    else
        cat "$src" > "$tmp_file"
        ensure_trailing_newline "$tmp_file"
        write_managed_block "$begin_marker" "$end_marker" "$payload" >> "$tmp_file"
    fi

    put_if_changed "$tmp_file" "$file" "$label"
}

insert_block() {
    local file="$1"
    local begin_marker="$2"
    local end_marker="$3"
    local payload="$4"
    local label="$5"
    local insertion_pattern="$6"
    local src
    local begin_count
    local end_count
    local tmp_file
    local block_file
    local first_match_line=""

    prepare_target "$file" "$label" || return 0
    src="$file"
    [[ -e "$src" ]] || src=/dev/null

    begin_count="$(grep -Fxc -e "$begin_marker" "$src" || true)"
    end_count="$(grep -Fxc -e "$end_marker" "$src" || true)"

    if [[ "$begin_count" -ne "$end_count" ]]; then
        warn "$label has mismatched markers; skipped"
        return 0
    fi

    if [[ "$begin_count" -gt 0 ]]; then
        tmp_file="$(mktemp)"
        replace_managed_block "$src" "$tmp_file" "$begin_marker" "$end_marker" "$payload"
        put_if_changed "$tmp_file" "$file" "$label"
        return 0
    fi

    block_file="$(mktemp)"
    write_managed_block "$begin_marker" "$end_marker" "$payload" > "$block_file"

    first_match_line="$(grep -n -m1 -E "$insertion_pattern" "$src" | cut -d: -f1 || true)"
    tmp_file="$(mktemp)"

    if [[ -n "$first_match_line" ]]; then
        if (( first_match_line > 1 )); then
            sed -n "1,$((first_match_line - 1))p" "$src" > "$tmp_file"
        else
            : > "$tmp_file"
        fi

        cat "$block_file" >> "$tmp_file"
        sed -n "${first_match_line},\$p" "$src" >> "$tmp_file"
    else
        cat "$src" > "$tmp_file"
        ensure_trailing_newline "$tmp_file"
        cat "$block_file" >> "$tmp_file"
    fi

    rm -f "$block_file"
    put_if_changed "$tmp_file" "$file" "$label"
}

# Every block, for the checkout at $1. bin/uninstall keeps its own list of these files.
config_blocks() {
    local dir="$1"
    local nvim_dir
    local nvim_payload
    local git_payload

    # bash shell
    append_block "$HOME/.bashrc" "$SHELL_BEGIN" "$SHELL_END" "[ -f \"$dir/shell/shellenv\" ] && eval \"\$(bash '$dir/shell/shellenv' --emit bashrc)\"" "~/.bashrc"
    append_block "$HOME/.bash_profile" "$SHELL_BEGIN" "$SHELL_END" "[ -f \"$dir/shell/shellenv\" ] && eval \"\$(bash '$dir/shell/shellenv' --emit bash_profile)\"" "~/.bash_profile"
    append_block "$HOME/.inputrc" "$SHELL_BEGIN" "$SHELL_END" "\$include $dir/shell/bash/inputrc" "~/.inputrc"

    # zsh shell
    append_block "$HOME/.zshrc" "$SHELL_BEGIN" "$SHELL_END" "[ -f \"$dir/shell/shellenv\" ] && eval \"\$(bash '$dir/shell/shellenv' --emit zshrc)\"" "~/.zshrc"
    append_block "$HOME/.zprofile" "$SHELL_BEGIN" "$SHELL_END" "[ -f \"$dir/shell/shellenv\" ] && eval \"\$(bash '$dir/shell/shellenv' --emit zprofile)\"" "~/.zprofile"
    append_block "$HOME/.zlogin" "$SHELL_BEGIN" "$SHELL_END" "[ -f \"$dir/shell/shellenv\" ] && eval \"\$(bash '$dir/shell/shellenv' --emit zlogin)\"" "~/.zlogin"
    append_block "$HOME/.zlogout" "$SHELL_BEGIN" "$SHELL_END" "[ -f \"$dir/shell/shellenv\" ] && eval \"\$(bash '$dir/shell/shellenv' --emit zlogout)\"" "~/.zlogout"
    append_block "$HOME/.zshenv" "$SHELL_BEGIN" "$SHELL_END" "[ -f \"$dir/shell/shellenv\" ] && eval \"\$(bash '$dir/shell/shellenv' --emit zshenv)\"" "~/.zshenv"

    # vim
    append_block "$HOME/.vimrc" "$VIM_BEGIN" "$VIM_END" "if filereadable(expand(\"$dir/vim/vimrc\")) | execute \"source \" . fnameescape(expand(\"$dir/vim/vimrc\")) | endif" "~/.vimrc"

    # neovim (its own config in nvim/, independent of vim/vimrc); nvim refuses to start with both init.vim and init.lua
    nvim_dir="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
    if [[ -f "$nvim_dir/init.vim" ]]; then
        warn "$nvim_dir/init.vim exists; move it aside and run dot install to hook up the neovim config"
    else
        nvim_payload="local dotfiles_nvim = \"$dir/nvim\"
if vim.uv.fs_stat(dotfiles_nvim .. \"/init.lua\") then
    vim.opt.runtimepath:prepend(dotfiles_nvim)
    dofile(dotfiles_nvim .. \"/init.lua\")
end"
        append_block "$nvim_dir/init.lua" "$LUA_BEGIN" "$LUA_END" "$nvim_payload" "neovim init.lua"
    fi

    # git
    git_payload="[include]
    path = \"$dir/git/gitconfig\""
    append_block "$HOME/.gitconfig" "$GIT_BEGIN" "$GIT_END" "$git_payload" "~/.gitconfig"

    # ssh
    insert_block "$HOME/.ssh/config" "$SHELL_BEGIN" "$SHELL_END" "Include \"$dir/ssh/config\"" "~/.ssh/config" '^(Host|Match)[[:space:]]'

    # tmux
    append_block "$HOME/.tmux.conf" "$SHELL_BEGIN" "$SHELL_END" "if-shell \"[ -f '$dir/tmux/tmux.conf' ]\" \"source-file '$dir/tmux/tmux.conf'\"" "~/.tmux.conf"

    # ghostty
    append_block "$(ghostty_config_file)" "$SHELL_BEGIN" "$SHELL_END" "config-file = ?$dir/ghostty/config" "ghostty config"
}

# install: write every block that is missing or out of date.
hook_up_configs() {
    HOOKUP_CHECK=0 HOOKUP_IN_PLACE=0 HOOKUP_CHANGED=0 HOOKUP_STALE=()
    config_blocks "$1"
    ok "config files: $HOOKUP_IN_PLACE hooked up, $HOOKUP_CHANGED updated"
}

# pull: name the files install would write, without writing them.
check_configs() {
    local stale

    HOOKUP_CHECK=1 HOOKUP_IN_PLACE=0 HOOKUP_CHANGED=0 HOOKUP_STALE=()
    config_blocks "$1"
    if (( ${#HOOKUP_STALE[@]} == 0 )); then
        ok "config files: $HOOKUP_IN_PLACE hooked up"
        return 0
    fi
    stale="$(printf ', %s' "${HOOKUP_STALE[@]}")"
    warn "config files: $HOOKUP_IN_PLACE hooked up, ${#HOOKUP_STALE[@]} not; run dot install"
    note "${stale:2}"
}
