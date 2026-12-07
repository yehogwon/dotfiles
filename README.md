# `.dotfiles`

*A git-based manager for synchronizing dotfiles.*

## Installation

```sh
curl -fsSL https://raw.githubusercontent.com/yehogwon/dotfiles/main/bin/install | bash
source ~/.bashrc  # (or ~/.zshrc)
```

## Usage

```sh
dot pull           # fetch all branches, pull, update submodules, install new nvim plugins and reapply permissions; says when to rerun install
dot pull <commit>  # same, at a branch (switch to it and pull) or a commit hash; `dot pull main` goes back
dot install        # hook up config files added or changed since the last install
dot push           # push committed changes upstream (commit them yourself first)
dot version        # show the checked-out commit and how far it is from upstream main (fetches first)
dot version --log  # also list the commits a pull would bring in and those not yet pushed (the last 10 when up to date)
```

## Uninstallation

```sh
~/.dotfiles/bin/uninstall
source ~/.bashrc  # (or ~/.zshrc)
```

You can also uninstall with a remote script and remove the dir manually:

```sh
curl -fsSL https://raw.githubusercontent.com/yehogwon/dotfiles/main/bin/uninstall | bash
rm -dr ~/.dotfiles
source ~/.bashrc  # (or ~/.zshrc)
```

Running the uninstall script also removes the dotfiles checkout that contains that script.
