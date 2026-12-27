# vim-lspkit

[English](README.md) | Français

Les linters et les serveurs de langage dans Vim, sans rien d'autre à
installer : erreurs et alertes pendant que vous travaillez, complétion pendant
la saisie, documentation, définitions, références, renommage et mise en forme.

vim-lspkit ne fait que relier Vim aux outils. Il connaît les serveurs de
langage habituels (puppet-ls, clangd, pyright, rust-analyzer, gopls...) et les
linters (shellcheck, ruff, eslint, puppet-lint...), les démarre quand vous
ouvrez un fichier qu'ils gèrent, et montre ce qu'ils disent. Il n'apporte ni
thème de couleurs, ni fichier de syntaxe, ni raccourci, et marche sur **Vim
8.0** et plus.

![Diagnostics de puppet-ls, avec les couleurs par défaut de Vim](assets/diagnostics.png)

Ses couleurs sont les groupes standard de Vim : il suit donc votre thème, ici
un thème de [vim-coolor](https://github.com/Alexiisgrd/vim-coolor) :

![Le même fichier avec un thème de vim-coolor](assets/with-coolor.png)

La complétion s'affiche toute seule pendant la saisie, et rien n'est inséré
tant que vous ne choisissez pas un élément :

![Complétion pendant la saisie](assets/completion.png)

`:LspkitHover` montre la documentation du mot sous le curseur, et `:LspkitInfo`
ce qui tourne sur le tampon :

![La documentation dans la fenêtre d'aperçu](assets/hover.png)

![Ce qui tourne sur le tampon](assets/info.png)

## Outils connus

| Langage | Serveurs de langage | Linters |
| --- | --- | --- |
| Puppet | puppet-ls | puppet-lint-rs, puppet-lint |
| C, C++, Objective-C, CUDA | clangd | |
| Python | pyright, pylsp | ruff, flake8 |
| Rust | rust-analyzer | |
| Go | gopls | |
| JavaScript, TypeScript | typescript-language-server | eslint |
| Shell | bash-language-server | shellcheck |
| Vim script | vim-language-server | vint |
| Lua | lua-language-server | luacheck |
| YAML | yaml-language-server | yamllint |
| JSON | vscode-json-language-server | |
| Ruby | solargraph | rubocop |
| PHP | intelephense | |
| Terraform | terraform-ls | |
| Dockerfile | dockerfile-language-server | hadolint |
| Markdown | marksman | markdownlint |
| Zig | zls | |

puppet-ls et puppet-lint-rs : voir
[Alexiisgrd/puppet-ls](https://github.com/Alexiisgrd/puppet-ls) pour les
installer (binaires des versions publiées ou `cargo install`).

Installez ceux que vous utilisez : vim-lspkit les trouve dans `$PATH`, et aux
endroits habituels de leurs installeurs (`~/.cargo/bin`, `~/go/bin`,
`~/.local/bin`...). Le premier serveur installé d'un type de fichier est
utilisé ; tous les linters installés tournent, sauf celui qui fait le même
travail que le serveur en marche (`puppet-lint-rs` attend pendant que
`puppet-ls` tourne). N'importe quel autre serveur ou linter s'ajoute en
quelques lignes (voir [Ajouter un outil](#ajouter-un-outil)).

## Installation

Le dépôt suit l'organisation habituelle des plugins : toutes les méthodes
conviennent.

### [Pathogen](https://github.com/tpope/vim-pathogen)

```sh
cd ~/.vim/bundle
git clone https://github.com/Alexiisgrd/vim-lspkit.git
```

Lancez ensuite `:Helptags` une fois pour créer les index de l'aide.

### Paquets natifs de Vim 8

Aucun gestionnaire de plugins n'est nécessaire (voir `:help packages`) :

```sh
mkdir -p ~/.vim/pack/plugins/start
cd ~/.vim/pack/plugins/start
git clone https://github.com/Alexiisgrd/vim-lspkit.git
vim -u NONE -c 'helptags vim-lspkit/doc' -c q
```

### [vim-plug](https://github.com/junegunn/vim-plug)

```vim
Plug 'Alexiisgrd/vim-lspkit'
```

Puis `:PlugInstall`.

### [Vundle](https://github.com/VundleVim/Vundle.vim)

```vim
Plugin 'Alexiisgrd/vim-lspkit'
```

Puis `:PluginInstall`.

### [minpac](https://github.com/k-takata/minpac)

```vim
call minpac#add('Alexiisgrd/vim-lspkit')
```

Puis `:call minpac#update()`.

### [dein.vim](https://github.com/Shougo/dein.vim)

```vim
call dein#add('Alexiisgrd/vim-lspkit')
```

Puis `:call dein#install()`.

### À la main

Copiez `plugin/`, `autoload/`, `ftdetect/` et `doc/` dans `~/.vim/` (ou
`vimfiles\` sous Windows), puis lancez `:helptags ~/.vim/doc`.

Vim a besoin de `+job`, `+channel`, `+timers` et `+lambda` (`vim --version` les
liste ; toutes les versions habituelles de Vim 8 les ont). Votre vimrc a besoin
de `filetype plugin on` (la plupart l'ont déjà).

## Utilisation

Ouvrez un fichier : ses serveurs et ses linters démarrent, et ce qu'ils
trouvent s'affiche à côté des lignes (`E>` erreur, `W>` alerte, `I>`
information, `H>` conseil), dans le texte, et sous la barre d'état pour la
ligne du curseur.

| Commande | Action |
| --- | --- |
| `:LspkitInfo` | ce qui tourne sur le tampon, ce qui est connu pour son type de fichier et pas installé |
| `:LspkitHover` | la documentation du mot sous le curseur |
| `:LspkitDefinition` | aller à sa définition (aussi `:LspkitDeclaration`, `:LspkitTypeDefinition`, `:LspkitImplementation`) |
| `:LspkitReferences` | où il est utilisé, dans la liste d'emplacements |
| `:LspkitRename [nom]` | le renommer partout |
| `:[range]LspkitFormat` | mettre en forme le tampon ou les lignes |
| `:LspkitSignature` | les paramètres de la fonction appelée |
| `:LspkitNext`, `:LspkitPrevious` | aller au diagnostic suivant ou précédent |
| `:LspkitDetail` | le message entier du diagnostic sous le curseur |
| `:LspkitDiagnostics` | les diagnostics dans la liste d'emplacements |
| `:LspkitLint` | lancer les linters maintenant |
| `:LspkitRestart`, `:LspkitStop [nom]` | relancer les serveurs du tampon, arrêter des serveurs |
| `:LspkitEnable[!]`, `:LspkitDisable[!]`, `:LspkitToggle[!]` | activer ou désactiver (`!` : ce tampon seulement) |
| `:LspkitLog` | ce qui a été dit avec les serveurs |

La complétion s'affiche toute seule pendant la saisie, et `CTRL-X CTRL-O`
interroge aussi le serveur. `<Tab>` complète :

- avec le menu, il insère le seul élément qui reste, sinon va au suivant
  (`<S-Tab>` : au précédent) ; quand il ne reste qu'un élément, il est
  surligné ;
- après un mot, il interroge le serveur tout de suite (une vraie tabulation
  s'il n'a rien) ;
- ailleurs, c'est une vraie tabulation.

`CTRL-N`/`CTRL-P` et les flèches marchent aussi. À part `<Tab>` et `<S-Tab>` en
mode insertion (`let g:lspkit_complete_tab = 0` pour les garder ; un raccourci
à vous n'est jamais remplacé), aucune touche n'est prise. Réglez celles que
vous voulez dans votre vimrc :

```vim
nmap K  <Plug>(lspkit-hover)
nmap gd <Plug>(lspkit-definition)
nmap gr <Plug>(lspkit-references)
nmap [d <Plug>(lspkit-previous)
nmap ]d <Plug>(lspkit-next)
nmap <Leader>rn <Plug>(lspkit-rename)
nmap <Leader>f  <Plug>(lspkit-format)
```

Pour le nombre d'erreurs dans la barre d'état :

```vim
set statusline=%f\ %{lspkit#statusline()}
```

Avec [vim-status-quo](https://github.com/Alexiisgrd/vim-status-quo) ou
[vim-keeping-tabs](https://github.com/Alexiisgrd/vim-keeping-tabs), il n'y a
rien à régler : les nombres sont dans les onglets, ou dans la barre d'état
quand il n'y a pas d'onglets.

## Configuration

| Option | Défaut | Rôle |
| --- | --- | --- |
| `g:lspkit_enabled` | `1` | lancer les serveurs et les linters (`b:lspkit_enabled` pour un tampon) |
| `g:lspkit_servers` | | les serveurs d'un type de fichier : `{'python': ['pylsp'], 'puppet': []}` (`[]` : aucun) |
| `g:lspkit_linters` | | les linters d'un type de fichier : `{'sh': ['shellcheck']}` |
| `g:lspkit_executables` | | le chemin d'un programme : `{'puppet-ls': '~/bin/puppet-ls'}` |
| `g:lspkit_tools` | | vos propres outils, ou des changements aux outils connus |
| `g:lspkit_complete` | `1` | complétion pendant la saisie (`0` : seulement avec `CTRL-X CTRL-O`) |
| `g:lspkit_complete_delay` | `100` | millisecondes de pause avant de la demander |
| `g:lspkit_complete_min_chars` | `2` | caractères tapés avant qu'elle s'affiche |
| `g:lspkit_complete_tab` | `1` | `<Tab>` et `<S-Tab>` complètent en mode insertion |
| `g:lspkit_complete_select_single` | `1` | le seul élément qui reste est surligné (`<Tab>` l'insère) |
| `g:lspkit_signature` | `1` | les paramètres de la fonction après `(` et `,` |
| `g:lspkit_signs` | `1` | des signes à côté des lignes |
| `g:lspkit_highlights` | `1` | surligner le texte des diagnostics |
| `g:lspkit_echo` | `1` | le message de la ligne du curseur sous la barre d'état |
| `g:lspkit_lint_on_change` | `1` | lancer les linters quand le texte change (`0` : à l'ouverture et à l'écriture) |
| `g:lspkit_format_on_save` | `0` | mettre en forme avec le serveur avant d'écrire |
| `g:lspkit_timeout` | `3000` | millisecondes d'attente d'une réponse |

Les autres sont dans `:help lspkit-options@fr`. Avec
[vim-tuner](https://github.com/Alexiisgrd/vim-tuner), `:Tuner` montre les
principales.

### Couleurs

vim-lspkit n'a aucune couleur à lui : ses groupes sont liés à des groupes
standard (`ErrorMsg`, `WarningMsg`, `SpellBad`, `SpellCap`...). Il ressemble
donc au reste de Vim et prend les couleurs de votre thème. Pour en changer une,
après votre thème :

```vim
highlight LspkitErrorText cterm=underline gui=undercurl guisp=Red
```

### Ajouter un outil

Un serveur :

```vim
let g:lspkit_tools = {'my-ls': {
      \ 'type': 'server',
      \ 'filetypes': ['mylang'],
      \ 'cmd': ['my-ls', '--stdio'],
      \ 'root': ['my.project', '.git/'],
      \ }}
```

Un linter qui affiche `LIGNE:COLONNE: E12 message` :

```vim
let g:lspkit_tools = {'my-lint': {
      \ 'type': 'linter',
      \ 'filetypes': ['mylang'],
      \ 'cmd': ['my-lint', '-'],
      \ 'stdin': 1,
      \ 'parse': 'regex:^\(\d\+\):\(\d\+\): \(\(\a\)\d\+\) \(.*\)$',
      \ 'fields': ['lnum', 'col', 'code', 'type', 'message'],
      \ }}
```

Un nom connu ne change que les clés données : `{'clangd': {'cmd': ['clangd',
'--log=error']}}`. Toutes les clés sont dans `:help lspkit-add-tool@fr`.

## Lancer les tests

```sh
test/run.sh                 # avec le vim de votre PATH
test/run.sh /path/to/vim    # avec un autre Vim, par exemple un Vim 8.0.0000
```

Les tests lancent un petit faux serveur de langage (`test/fake_server.py`, qui
a besoin de `python3`) et un faux linter, et les vrais outils quand ils sont
installés (puppet-ls, shellcheck, ruff, clangd). Le code de sortie est 0 quand
tout passe.

## Licence

MIT, voir [LICENSE](LICENSE).
