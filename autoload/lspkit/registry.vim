" autoload/lspkit/registry.vim - the language servers and linters vim-lspkit
" knows, and the ones you add
" License: MIT (see LICENSE)
"
" A tool is a dictionary:
"   'type'        'server' (Language Server Protocol) or 'linter' (a program
"                 whose output is read)
"   'filetypes'   the file types it works on
"   'cmd'         the command, a list; for a linter, '%s' is the file name
"                 (relative to 'cwd') and '%t' a temporary copy of the buffer
"   'executable'  the program to look for (default: cmd[0])
"   'paths'       other directories where it is often installed
"   'root'        files or directories (ending in /) that mark the root of a
"                 project, looked for upwards from the file
"   'files'       optional: a pattern the file name must match (puppet-ls
"                 only reads the YAML files of Hiera)
" Servers:
"   'language_id' optional: {filetype: languageId} when it is not the file type
"   'init_options', 'settings'  sent to the server
"   'encoding'    optional: 'utf-8' when the server counts bytes but does not
"                 say so
" Linters:
"   'stdin'       1: the buffer is sent on the standard input
"   'output'      'stdout' (default), 'stderr' or 'both'
"   'parse'       how to read the output: 'json:NAME' (a parser of
"                 autoload/lspkit/lint.vim), 'regex:PATTERN' with 'fields'
"                 (the names of its groups: lnum, col, end_col,
"                 end_col_incl, type, code, message), or a Funcref
"                 function(output, lines) that returns diagnostics
"   'server'      optional: the server that already gives these diagnostics;
"                 the linter does not run when this server runs on the file

let s:save_cpo = &cpo
set cpo&vim

let s:home = expand('~')
let s:paths_cargo = [s:home . '/.cargo/bin']
let s:paths_go = [s:home . '/go/bin']
let s:paths_local = [s:home . '/.local/bin']
let s:paths_gem = [s:home . '/.gem/bin', '/opt/puppetlabs/pdk/bin', '/opt/puppetlabs/bin']

let s:tools = {}

" ------------------------------------------------------------- servers

let s:tools['puppet-ls'] = {'type': 'server',
      \ 'filetypes': ['puppet', 'epuppet', 'eruby', 'yaml', 'json'],
      \ 'cmd': ['puppet-ls', '--stdio'], 'paths': s:paths_cargo,
      \ 'root': ['environment.conf', 'Puppetfile', 'metadata.json', 'manifests/'],
      \ 'files': '\.\%(pp\|epp\)$\|/templates/.*\.erb$\|/\%(data\|hieradata\)/.*\.ya\=ml$\|hiera\.ya\=ml$\|metadata\.json$',
      \ 'init_options': {'positionEncoding': 'bytes'}, 'encoding': 'utf-8'}
let s:tools['clangd'] = {'type': 'server', 'filetypes': ['c', 'cpp', 'objc', 'objcpp', 'cuda'],
      \ 'cmd': ['clangd', '--background-index'],
      \ 'root': ['compile_commands.json', 'compile_flags.txt', '.clangd', '.git/']}
let s:tools['pyright'] = {'type': 'server', 'filetypes': ['python'],
      \ 'cmd': ['pyright-langserver', '--stdio'],
      \ 'root': ['pyproject.toml', 'setup.py', 'setup.cfg', 'pyrightconfig.json', '.git/'],
      \ 'settings': {'python': {'analysis': {'autoSearchPaths': v:true}}}}
let s:tools['pylsp'] = {'type': 'server', 'filetypes': ['python'], 'cmd': ['pylsp'],
      \ 'paths': s:paths_local, 'root': ['pyproject.toml', 'setup.py', 'setup.cfg', '.git/']}
let s:tools['rust-analyzer'] = {'type': 'server', 'filetypes': ['rust'],
      \ 'cmd': ['rust-analyzer'], 'paths': s:paths_cargo, 'root': ['Cargo.toml', '.git/']}
let s:tools['gopls'] = {'type': 'server', 'filetypes': ['go', 'gomod'], 'cmd': ['gopls'],
      \ 'paths': s:paths_go, 'root': ['go.work', 'go.mod', '.git/']}
let s:tools['typescript-language-server'] = {'type': 'server',
      \ 'filetypes': ['javascript', 'javascriptreact', 'typescript', 'typescriptreact'],
      \ 'cmd': ['typescript-language-server', '--stdio'],
      \ 'root': ['tsconfig.json', 'jsconfig.json', 'package.json', '.git/']}
let s:tools['bash-language-server'] = {'type': 'server', 'filetypes': ['sh', 'bash'],
      \ 'cmd': ['bash-language-server', 'start'], 'root': ['.git/']}
let s:tools['vim-language-server'] = {'type': 'server', 'filetypes': ['vim'],
      \ 'cmd': ['vim-language-server', '--stdio'], 'root': ['.git/'],
      \ 'init_options': {'isNeovim': v:false, 'vimruntime': $VIMRUNTIME, 'runtimepath': &runtimepath}}
let s:tools['lua-language-server'] = {'type': 'server', 'filetypes': ['lua'],
      \ 'cmd': ['lua-language-server'], 'root': ['.luarc.json', '.git/']}
let s:tools['yaml-language-server'] = {'type': 'server', 'filetypes': ['yaml'],
      \ 'cmd': ['yaml-language-server', '--stdio'], 'root': ['.git/']}
let s:tools['vscode-json-language-server'] = {'type': 'server', 'filetypes': ['json', 'jsonc'],
      \ 'cmd': ['vscode-json-language-server', '--stdio'], 'root': ['.git/']}
let s:tools['solargraph'] = {'type': 'server', 'filetypes': ['ruby'],
      \ 'cmd': ['solargraph', 'stdio'], 'paths': s:paths_gem, 'root': ['Gemfile', '.git/']}
let s:tools['intelephense'] = {'type': 'server', 'filetypes': ['php'],
      \ 'cmd': ['intelephense', '--stdio'], 'root': ['composer.json', '.git/']}
let s:tools['terraform-ls'] = {'type': 'server', 'filetypes': ['terraform', 'terraform-vars', 'hcl'],
      \ 'cmd': ['terraform-ls', 'serve'], 'root': ['.terraform/', '.git/']}
let s:tools['dockerfile-language-server'] = {'type': 'server', 'filetypes': ['dockerfile'],
      \ 'cmd': ['docker-langserver', '--stdio'], 'root': ['.git/']}
let s:tools['marksman'] = {'type': 'server', 'filetypes': ['markdown'],
      \ 'cmd': ['marksman', 'server'], 'root': ['.marksman.toml', '.git/']}
let s:tools['zls'] = {'type': 'server', 'filetypes': ['zig'], 'cmd': ['zls'],
      \ 'root': ['build.zig', '.git/']}

" ------------------------------------------------------------- linters

let s:tools['puppet-lint-rs'] = {'type': 'linter',
      \ 'filetypes': ['puppet', 'epuppet', 'eruby', 'yaml', 'json'],
      \ 'cmd': ['puppet-lint-rs', '--format', 'json', '--stdin-filename', '%s', '-'],
      \ 'paths': s:paths_cargo, 'stdin': 1, 'parse': 'json:puppet_lint_rs', 'server': 'puppet-ls',
      \ 'root': ['environment.conf', 'Puppetfile', 'metadata.json', 'manifests/'],
      \ 'files': '\.\%(pp\|epp\)$\|/templates/.*\.erb$\|/\%(data\|hieradata\)/.*\.ya\=ml$\|hiera\.ya\=ml$\|metadata\.json$'}
let s:tools['puppet-lint'] = {'type': 'linter', 'filetypes': ['puppet'],
      \ 'cmd': ['puppet-lint', '--json', '%t'], 'paths': s:paths_gem, 'parse': 'json:puppet_lint',
      \ 'root': ['.puppet-lint.rc', 'metadata.json', 'Puppetfile', '.git/']}
let s:tools['shellcheck'] = {'type': 'linter', 'filetypes': ['sh', 'bash'],
      \ 'cmd': ['shellcheck', '--format=json1', '--external-sources', '-'], 'stdin': 1,
      \ 'parse': 'json:shellcheck', 'root': ['.shellcheckrc', '.git/']}
let s:tools['ruff'] = {'type': 'linter', 'filetypes': ['python'],
      \ 'cmd': ['ruff', 'check', '--output-format=json', '--stdin-filename', '%s', '-'],
      \ 'paths': s:paths_local + s:paths_cargo, 'stdin': 1, 'parse': 'json:ruff',
      \ 'root': ['pyproject.toml', 'ruff.toml', '.ruff.toml', 'setup.cfg', '.git/']}
let s:tools['flake8'] = {'type': 'linter', 'filetypes': ['python'],
      \ 'cmd': ['flake8', '--format=%(row)d:%(col)d: %(code)s %(text)s', '--stdin-display-name', '%s', '-'],
      \ 'paths': s:paths_local, 'stdin': 1,
      \ 'parse': 'regex:^\(\d\+\):\(\d\+\): \(\(\a\)\d\+\) \(.*\)$',
      \ 'fields': ['lnum', 'col', 'code', 'type', 'message'],
      \ 'root': ['setup.cfg', 'tox.ini', '.flake8', '.git/']}
let s:tools['yamllint'] = {'type': 'linter', 'filetypes': ['yaml'],
      \ 'cmd': ['yamllint', '--format', 'parsable', '-'], 'paths': s:paths_local, 'stdin': 1,
      \ 'parse': 'regex:^[^:]*:\(\d\+\):\(\d\+\): \[\(\a\+\)\] \(.\{-}\)\%( (\(\S\+\))\)\=$',
      \ 'fields': ['lnum', 'col', 'type', 'message', 'code'],
      \ 'root': ['.yamllint', '.yamllint.yaml', '.git/']}
let s:tools['eslint'] = {'type': 'linter',
      \ 'filetypes': ['javascript', 'javascriptreact', 'typescript', 'typescriptreact'],
      \ 'cmd': ['eslint', '--format', 'json', '--stdin', '--stdin-filename', '%s'], 'stdin': 1,
      \ 'parse': 'json:eslint', 'root': ['package.json', '.git/']}
let s:tools['hadolint'] = {'type': 'linter', 'filetypes': ['dockerfile'],
      \ 'cmd': ['hadolint', '--format', 'json', '-'], 'stdin': 1, 'parse': 'json:hadolint',
      \ 'root': ['.hadolint.yaml', '.git/']}
let s:tools['vint'] = {'type': 'linter', 'filetypes': ['vim'],
      \ 'cmd': ['vint', '--json', '%t'], 'paths': s:paths_local, 'parse': 'json:vint',
      \ 'root': ['.vintrc.yaml', '.git/']}
let s:tools['rubocop'] = {'type': 'linter', 'filetypes': ['ruby'],
      \ 'cmd': ['rubocop', '--format', 'json', '--force-exclusion', '--stdin', '%s'], 'stdin': 1,
      \ 'paths': s:paths_gem, 'parse': 'json:rubocop', 'root': ['.rubocop.yml', 'Gemfile', '.git/']}
let s:tools['luacheck'] = {'type': 'linter', 'filetypes': ['lua'],
      \ 'cmd': ['luacheck', '--formatter', 'plain', '--codes', '--ranges', '--filename', '%s', '-'],
      \ 'stdin': 1, 'parse': 'regex:^.\{-}:\(\d\+\):\(\d\+\)-\(\d\+\): (\(\(\a\)\d\+\)) \(.*\)$',
      \ 'fields': ['lnum', 'col', 'end_col_incl', 'code', 'type', 'message'],
      \ 'root': ['.luacheckrc', '.git/']}
let s:tools['markdownlint'] = {'type': 'linter', 'filetypes': ['markdown'],
      \ 'cmd': ['markdownlint', '--stdin'], 'stdin': 1, 'output': 'stderr',
      \ 'parse': 'regex:^[^:]*:\(\d\+\)\%(:\(\d\+\)\)\= \(\S\+\) \(.*\)$',
      \ 'fields': ['lnum', 'col', 'code', 'message'], 'root': ['.markdownlint.json', '.git/']}

" ------------------------------------------------------------- access

" All the tools: the ones above, then g:lspkit_tools (yours, added or
" replacing one of the same name).
function! lspkit#registry#all() abort
  let all = copy(s:tools)
  for [name, tool] in items(get(g:, 'lspkit_tools', {}))
    let all[name] = has_key(all, name) ? extend(copy(all[name]), tool) : tool
  endfor
  return all
endfunction

function! lspkit#registry#get(name) abort
  return get(lspkit#registry#all(), a:name, {})
endfunction

" The full path of the program of tool {tool}, or ''.
function! lspkit#registry#executable(name, tool) abort
  let custom = get(get(g:, 'lspkit_executables', {}), a:name, '')
  if custom !=# ''
    let custom = expand(custom)
    return executable(custom) ? custom : ''
  endif
  let program = get(a:tool, 'executable', get(a:tool, 'cmd', [''])[0])
  if program ==# ''
    return ''
  endif
  if executable(program)
    return exepath(program)
  endif
  for dir in get(a:tool, 'paths', [])
    let path = dir . '/' . program
    if executable(path)
      return path
    endif
  endfor
  return ''
endfunction

" The tools of {type} for buffer {buf}, in the order of g:lspkit_servers or
" g:lspkit_linters for its file type, else every known one that is installed
" (servers: only the first one, so that two servers do not answer twice).
" Return a list of [name, tool, executable].
function! lspkit#registry#for_buffer(buf, type) abort
  let ft = getbufvar(a:buf, '&filetype')
  if ft ==# ''
    return []
  endif
  let fts = split(ft, '\.')
  let path = fnamemodify(bufname(a:buf), ':p')
  let all = lspkit#registry#all()
  let chosen = get(g:, a:type ==# 'server' ? 'lspkit_servers' : 'lspkit_linters', {})
  let names = []
  let explicit = 0
  for f in fts
    if has_key(chosen, f)
      let explicit = 1
      let names += type(chosen[f]) == v:t_list ? chosen[f] : [chosen[f]]
    endif
  endfor
  if !explicit
    let names = sort(filter(keys(all), 'get(all[v:val], "type", "") ==# a:type'))
    " The tools of this plugin first, in the order above.
    call sort(names, function('s:by_order'))
  endif
  let res = []
  for name in names
    let tool = get(all, name, {})
    if empty(tool) || get(tool, 'type', '') !=# a:type
      continue
    endif
    if empty(filter(copy(fts), 'index(get(tool, "filetypes", []), v:val) >= 0'))
      continue
    endif
    if has_key(tool, 'files') && path !~# tool.files
      continue
    endif
    let exe = lspkit#registry#executable(name, tool)
    if exe ==# ''
      continue
    endif
    call add(res, [name, tool, exe])
    if a:type ==# 'server' && !explicit
      break
    endif
  endfor
  return res
endfunction

let s:order = ['puppet-ls', 'clangd', 'pyright', 'pylsp', 'rust-analyzer', 'gopls',
      \ 'typescript-language-server', 'bash-language-server', 'vim-language-server',
      \ 'lua-language-server', 'yaml-language-server', 'vscode-json-language-server',
      \ 'solargraph', 'intelephense', 'terraform-ls', 'dockerfile-language-server', 'marksman',
      \ 'zls']

function! s:by_order(a, b) abort
  let a = index(s:order, a:a)
  let b = index(s:order, a:b)
  let a = a < 0 ? 999 : a
  let b = b < 0 ? 999 : b
  return a == b ? (a:a ># a:b) - (a:a <# a:b) : a - b
endfunction

" The root of the project of {path} for {tool}: the closest directory above
" it that holds one of the markers, else the directory of the file.
function! lspkit#registry#root(tool, path) abort
  let dir = fnamemodify(a:path, ':p:h')
  let best = ''
  for marker in get(a:tool, 'root', [])
    if marker =~# '/$'
      let found = finddir(marker[:-2], fnameescape(dir) . ';')
      let found = found ==# '' ? '' : fnamemodify(found, ':p:h:h')
    else
      let found = findfile(marker, fnameescape(dir) . ';')
      let found = found ==# '' ? '' : fnamemodify(found, ':p:h')
    endif
    " The closest one wins: the longest path.
    if found !=# '' && strlen(found) > strlen(best)
      let best = found
    endif
  endfor
  return best ==# '' ? dir : substitute(best, '/$', '', '')
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
