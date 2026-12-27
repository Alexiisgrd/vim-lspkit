# vim-lspkit

English | [French](README.fr.md)

Linters and language servers in Vim, with nothing else to install: errors
and warnings as you work, completion as you type, documentation,
definitions, references, renaming and formatting.

vim-lspkit only connects Vim to the tools. It knows the usual language
servers (puppet-ls, clangd, pyright, rust-analyzer, gopls...) and linters
(shellcheck, ruff, eslint, puppet-lint...), starts them when you open a
file they handle, and shows what they say. It brings no color theme, no
syntax file and no key mapping, and works on **Vim 8.0** and later.

![Diagnostics of puppet-ls, with the default colors of Vim](assets/diagnostics.png)

Its colors are the standard groups of Vim, so it follows your color theme,
here a theme of [vim-coolor](https://github.com/Alexiisgrd/vim-coolor):

![The same file with a vim-coolor theme](assets/with-coolor.png)

Completion shows by itself as you type, and nothing is inserted until you
pick an item:

![Completion as you type](assets/completion.png)

`:LspkitHover` shows the documentation of the word under the cursor, and
`:LspkitInfo` what runs on the buffer:

![The documentation in the preview window](assets/hover.png)

![What runs on the buffer](assets/info.png)

## Known tools

| Language | Language servers | Linters |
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

puppet-ls and puppet-lint-rs: see
[Alexiisgrd/puppet-ls](https://github.com/Alexiisgrd/puppet-ls) to install
them (release binaries or `cargo install`).

Install the ones you use: vim-lspkit finds them in `$PATH`, and in the usual
places of their installers (`~/.cargo/bin`, `~/go/bin`, `~/.local/bin`...).
The first server installed of a file type is used; every linter installed
runs, except one that does the same work as the running server
(`puppet-lint-rs` waits while `puppet-ls` runs). Any other server or linter can be added
in a few lines (see [Adding a tool](#adding-a-tool)).

## Installation

The repository follows the standard plugin layout, so any method works. Vim
needs `+job`, `+channel`, `+timers` and `+lambda` (`vim --version` lists
them; all the usual builds of Vim 8 have them).

### [Pathogen](https://github.com/tpope/vim-pathogen)

```sh
cd ~/.vim/bundle
git clone https://github.com/Alexiisgrd/vim-lspkit.git
```

Then run `:Helptags` once to build the help tags.

### Vim 8 native packages

No plugin manager needed (see `:help packages`):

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

Then `:PlugInstall`.

### [Vundle](https://github.com/VundleVim/Vundle.vim)

```vim
Plugin 'Alexiisgrd/vim-lspkit'
```

Then `:PluginInstall`.

### [minpac](https://github.com/k-takata/minpac)

```vim
call minpac#add('Alexiisgrd/vim-lspkit')
```

Then `:call minpac#update()`.

### [dein.vim](https://github.com/Shougo/dein.vim)

```vim
call dein#add('Alexiisgrd/vim-lspkit')
```

Then `:call dein#install()`.

### Manually

Copy `plugin/`, `autoload/`, `ftdetect/` and `doc/` into `~/.vim/` (or
`vimfiles\` on Windows), then run `:helptags ~/.vim/doc`.

Your vimrc needs `filetype plugin on` (most vimrc files have it already).

## Usage

Open a file: its servers and linters start, and what they find shows next
to the lines (`E>` error, `W>` warning, `I>` information, `H>` hint), in
the text, and below the status line for the cursor line.

| Command | Action |
| --- | --- |
| `:LspkitInfo` | what runs on the buffer, what is known for its file type and not installed |
| `:LspkitHover` | the documentation of the word under the cursor |
| `:LspkitDefinition` | go to its definition (also `:LspkitDeclaration`, `:LspkitTypeDefinition`, `:LspkitImplementation`) |
| `:LspkitReferences` | where it is used, in the location list |
| `:LspkitRename [name]` | rename it everywhere |
| `:[range]LspkitFormat` | format the buffer or the lines |
| `:LspkitSignature` | the parameters of the function being called |
| `:LspkitNext`, `:LspkitPrevious` | go to the next or previous diagnostic |
| `:LspkitDetail` | the whole message of the diagnostic under the cursor |
| `:LspkitDiagnostics` | the diagnostics in the location list |
| `:LspkitLint` | run the linters now |
| `:LspkitRestart`, `:LspkitStop [name]` | restart the servers of the buffer, stop servers |
| `:LspkitEnable[!]`, `:LspkitDisable[!]`, `:LspkitToggle[!]` | turn it on or off (`!`: this buffer only) |
| `:LspkitLog` | what was said with the servers |

Completion shows by itself as you type, and `CTRL-X CTRL-O` asks the server
too. `<Tab>` completes:

- with the menu, it puts in the only item left, else goes to the next one
  (`<S-Tab>`: the previous one); when one item is left, it is highlighted;
- after a word, it asks the server at once (a real tab if it has nothing);
- elsewhere, it is a real tab.

`CTRL-N`/`CTRL-P` and the arrow keys work too. Apart from `<Tab>` and
`<S-Tab>` in Insert mode (`let g:lspkit_complete_tab = 0` to keep them, and a
mapping of yours is never replaced), no key is mapped. Map the ones you want
in your vimrc:

```vim
nmap K  <Plug>(lspkit-hover)
nmap gd <Plug>(lspkit-definition)
nmap gr <Plug>(lspkit-references)
nmap [d <Plug>(lspkit-previous)
nmap ]d <Plug>(lspkit-next)
nmap <Leader>rn <Plug>(lspkit-rename)
nmap <Leader>f  <Plug>(lspkit-format)
```

For the number of errors in the status line:

```vim
set statusline=%f\ %{lspkit#statusline()}
```

With [vim-status-quo](https://github.com/Alexiisgrd/vim-status-quo) or
[vim-keeping-tabs](https://github.com/Alexiisgrd/vim-keeping-tabs), there is
nothing to set: the numbers are in the tabs, or in the status line when there
are no tabs.

## Configuration

| Option | Default | Meaning |
| --- | --- | --- |
| `g:lspkit_enabled` | `1` | run the servers and linters (`b:lspkit_enabled` for one buffer) |
| `g:lspkit_servers` | | the servers of a file type: `{'python': ['pylsp'], 'puppet': []}` (`[]`: none) |
| `g:lspkit_linters` | | the linters of a file type: `{'sh': ['shellcheck']}` |
| `g:lspkit_executables` | | the path of a program: `{'puppet-ls': '~/bin/puppet-ls'}` |
| `g:lspkit_tools` | | your own tools, or changes to known ones |
| `g:lspkit_complete` | `1` | completion as you type (`0`: only with `CTRL-X CTRL-O`) |
| `g:lspkit_complete_delay` | `100` | milliseconds of pause before it is asked |
| `g:lspkit_complete_min_chars` | `2` | characters typed before it shows |
| `g:lspkit_complete_tab` | `1` | `<Tab>` and `<S-Tab>` complete in Insert mode |
| `g:lspkit_complete_select_single` | `1` | the only item left is highlighted (`<Tab>` puts it in) |
| `g:lspkit_signature` | `1` | the parameters of the function after `(` and `,` |
| `g:lspkit_signs` | `1` | signs next to the lines |
| `g:lspkit_highlights` | `1` | highlight the text of the diagnostics |
| `g:lspkit_echo` | `1` | the message of the cursor line below the status line |
| `g:lspkit_lint_on_change` | `1` | run the linters as the text changes (`0`: on open and write) |
| `g:lspkit_format_on_save` | `0` | format with the server before writing |
| `g:lspkit_timeout` | `3000` | milliseconds to wait for an answer |

The others are in `:help lspkit-options`. With
[vim-tuner](https://github.com/Alexiisgrd/vim-tuner), `:Tuner` shows the
main ones.

### Colors

vim-lspkit has no colors of its own: its groups are linked to standard
groups (`ErrorMsg`, `WarningMsg`, `SpellBad`, `SpellCap`...), so it looks
like the rest of Vim and takes the colors of your theme. To change one,
after your theme:

```vim
highlight LspkitErrorText cterm=underline gui=undercurl guisp=Red
```

### Adding a tool

A server:

```vim
let g:lspkit_tools = {'my-ls': {
      \ 'type': 'server',
      \ 'filetypes': ['mylang'],
      \ 'cmd': ['my-ls', '--stdio'],
      \ 'root': ['my.project', '.git/'],
      \ }}
```

A linter that prints `LINE:COLUMN: E12 message`:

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

A known name changes only the keys given:
`{'clangd': {'cmd': ['clangd', '--log=error']}}`. All the keys are in
`:help lspkit-add-tool`.

## Running the tests

```sh
test/run.sh                 # with the vim in $PATH
test/run.sh /path/to/vim    # with another Vim, e.g. Vim 8.0
```

The tests run a small fake language server (`test/fake_server.py`, needs
`python3`) and a fake linter, and the real tools when they are installed
(puppet-ls, shellcheck, ruff, clangd). The exit code is 0 when all pass.

## License

MIT, see [LICENSE](LICENSE).
