# fork of crcandy

# The tmux session or hc terminal this shell runs in. tmux wins when both are
# set, since it is the inner one.
_nougat_term() {
  local name
  if [[ -n $TMUX ]]; then
    name=$(tmux display-message -p '#S' 2>/dev/null)
    if [[ -n $name ]]; then
      print -rn -- " %{$fg[cyan]%}[tmux:${name//\%/%%}]%{$reset_color%}"
    fi
  elif [[ -n $HC_TERMINAL_ID ]]; then
    print -rn -- " %{$fg[cyan]%}[hc:$HC_TERMINAL_ID]%{$reset_color%}"
  fi
}

# GPUs pinned by an exported CUDA_VISIBLE_DEVICES.
_nougat_cuda() {
  if [[ -n $CUDA_VISIBLE_DEVICES ]]; then
    print -rn -- " %{$fg[magenta]%}[cuda:${CUDA_VISIBLE_DEVICES//\%/%%}]%{$reset_color%}"
  fi
}

# Fetch the dotfiles main, over HTTPS for a GitHub SSH remote so no key or passphrase is asked for.
_nougat_dot_fetch() {
  local remote url
  remote=$(git -C $DOTFILES_HOME config branch.main.remote 2>/dev/null || echo origin)
  url=$(git -C $DOTFILES_HOME remote get-url $remote 2>/dev/null)
  export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=10'
  if [[ $url =~ '^(ssh://)?git@github\.com[:/](.+)$' ]]; then
    git -C $DOTFILES_HOME fetch --quiet "https://github.com/$match[2]" "+refs/heads/main:refs/remotes/$remote/main" && return
  fi
  git -C $DOTFILES_HOME fetch --quiet $remote main
}

# Dotfiles commits not yet pulled; main is fetched in the background at most once an hour.
_nougat_dot() {
  local stamp=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/prompt-fetch n
  local -a fresh=($stamp(Nmh-1))
  if (( ! $#fresh )); then
    mkdir -p ${stamp:h} && touch $stamp
    _nougat_dot_fetch </dev/null &>/dev/null &!
  fi
  n=$(git -C $DOTFILES_HOME rev-list --count 'HEAD..main@{u}' 2>/dev/null)
  if (( n > 0 )); then
    print -rn -- " %{$fg[blue]%}[dot:↓$n]%{$reset_color%}"
  fi
}

PROMPT=''

if [[ -n "$SLURM_JOB_ID" ]]; then
  PROMPT+='%{$fg_bold[yellow]%}%n@%m '
else
  PROMPT+='%{$fg_bold[green]%}%n@%m '
fi

# Each segment brings its own leading space, so empty ones leave no gap.
PROMPT+='%{$fg[white]%}[%~]%{$reset_color%}'
PROMPT+='$(git_prompt_info)'
PROMPT+='$(_nougat_term)'
PROMPT+='$(_nougat_cuda)'
PROMPT+='%(1j. %{$fg[yellow]%}[jobs:%j]%{$reset_color%}.)'
PROMPT+='$(_nougat_dot)'
PROMPT+=$'\n'

if [[ -n "$SLURM_JOB_ID" ]]; then
  PROMPT+='%{$fg[yellow]%}[$SLURM_JOB_ID]%{$reset_color%} '

  if [[ -n "$SLURM_GPUS_ON_NODE" ]]; then
    PROMPT+="%{$fg[yellow]%}[gpu:${SLURM_GPUS_ON_NODE}]%{$reset_color%} "
  fi

  if [[ -n "$SLURM_CPUS_PER_TASK" ]]; then
    PROMPT+="%{$fg[yellow]%}[cpu:${SLURM_CPUS_PER_TASK}]%{$reset_color%} "
  elif [[ -n "$SLURM_JOB_CPUS_PER_NODE" ]]; then
    PROMPT+="%{$fg[yellow]%}[cpu:${${SLURM_JOB_CPUS_PER_NODE%%,*}%%\(*}]%{$reset_color%} "
  fi

  PROMPT+=$'\n'
fi

# Exit code of the last command, only when it failed.
PROMPT+='%(?..%{$fg[red]%}[%?]%{$reset_color%} )'
PROMPT+='%{$fg[blue]%}->%{$fg_bold[blue]%} %#%{$reset_color%} '

ZSH_THEME_GIT_PROMPT_PREFIX=" %{$fg[green]%}["
ZSH_THEME_GIT_PROMPT_SUFFIX="]%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_DIRTY=" %{$fg[red]%}*%{$fg[green]%}"
ZSH_THEME_GIT_PROMPT_CLEAN=""
