# fork of crcandy-nougat: creamy blue (256-color 110, #87afd7) instead of green, no clock
PROMPT=''

if [[ -n "$SLURM_JOB_ID" ]]; then
  PROMPT+='%{$fg_bold[yellow]%}%n@%m '
else
  PROMPT+='$FX[bold]$FG[110]%n@%m '
fi

PROMPT+='%{$fg[white]%}[%~]%{$reset_color%} '
PROMPT+='$(git_prompt_info)'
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

PROMPT+='%{$fg[blue]%}->%{$fg_bold[blue]%} %#%{$reset_color%} '

ZSH_THEME_GIT_PROMPT_PREFIX="$FG[110]["
ZSH_THEME_GIT_PROMPT_SUFFIX="]%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_DIRTY=" %{$fg[red]%}*$FG[110]"
ZSH_THEME_GIT_PROMPT_CLEAN=""
