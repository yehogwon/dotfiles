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
