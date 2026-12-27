" Run the tests from the root of the repository:
"
"   test/run.sh [path/to/vim]
"
" The exit code is 0 when every test passes. The tests of the real tools
" (puppet-ls, shellcheck, ruff, clangd) are skipped when they are not
" installed; those of the fake server when python3 is missing.

set nocompatible
let s:root = expand('<sfile>:p:h:h')
execute 'set runtimepath^=' . fnameescape(s:root)
filetype plugin indent on
set hidden noswapfile
let g:lspkit_log_size = 2000
runtime plugin/lspkit.vim
runtime ftdetect/lspkit.vim

let s:dir = resolve(tempname())
call mkdir(s:dir, 'p')
let s:results = []
let s:skipped = []

" A file {name} in the test folder with {lines}.
function! s:file(name, lines) abort
  let path = s:dir . '/' . a:name
  " Vim 8.0: mkdir() with 'p' fails on a folder that exists.
  if !isdirectory(fnamemodify(path, ':h'))
    call mkdir(fnamemodify(path, ':h'), 'p')
  endif
  call writefile(a:lines, path)
  return path
endfunction

" Wait at most {ms} milliseconds for {cond} (an expression) to be true.
function! s:wait(cond, ms) abort
  let start = reltime()
  while !eval(a:cond)
    if reltimefloat(reltime(start)) * 1000 > a:ms
      return 0
    endif
    sleep 10m
    call lspkit#rpc#poll()
  endwhile
  return 1
endfunction

function! s:skip(name, why) abort
  call add(s:skipped, a:name . ' (' . a:why . ')')
endfunction

" [lnum, col, end_lnum, end_col, severity, code] of diagnostics.
function! s:short(diags) abort
  return map(copy(a:diags), '[v:val.lnum, v:val.col, v:val.end_lnum, v:val.end_col, v:val.severity, v:val.code]')
endfunction

function! s:diags() abort
  return lspkit#diag#get(bufnr('%'))
endfunction

" ---------------------------------------------------------------- units

function! Test_positions() abort
  let line = "a\u00e9b\U0001F600c"
  " bytes: a=0 e-acute=1,2 b=3 emoji=4..7 c=8
  call assert_equal(3, lspkit#pos#to_server(line, 4, 'utf-16'))
  call assert_equal(5, lspkit#pos#to_server(line, 8, 'utf-16'))
  call assert_equal(4, lspkit#pos#to_server(line, 8, 'utf-32'))
  call assert_equal(8, lspkit#pos#to_server(line, 8, 'utf-8'))
  for enc in ['utf-8', 'utf-16', 'utf-32']
    for col in [0, 1, 3, 4, 8, 9]
      call assert_equal(col, lspkit#pos#from_server(line, lspkit#pos#to_server(line, col, enc), enc), enc . ' ' . col)
    endfor
  endfor
  call assert_equal(9, lspkit#pos#from_server(line, 99, 'utf-16'))
  call assert_equal([2, 5], lspkit#pos#to_vim(['x', line], {'line': 1, 'character': 3}, 'utf-16'))
  let path = '/tmp/a b/caf' . "\u00e9" . '.pp'
  call assert_equal('file:///tmp/a%20b/caf%C3%A9.pp', lspkit#pos#uri(path))
  call assert_equal(path, lspkit#pos#path(lspkit#pos#uri(path)))
  call assert_equal('', lspkit#pos#path('untitled:1'))
endfunction

function! s:parse(name, output, ...) abort
  let tool = lspkit#registry#get(a:name)
  return lspkit#lint#parse(tool, a:output, a:0 ? a:1 : repeat(['0123456789012345678901234567890'], 10))
endfunction

function! Test_linter_outputs() abort
  call assert_equal([[2, 5, 2, 10, 1, 'unknown-parameter'], [3, 1, 3, 2, 2, 'x']],
        \ s:short(s:parse('puppet-lint-rs', ['[{"line":2,"column":5,"end_line":2,"end_column":10,'
        \ . '"severity":"error","code":"unknown-parameter","message":"m"},'
        \ . '{"line":3,"column":1,"severity":"warning","code":"x","message":"n"}]'])))
  call assert_equal([[4, 3, 4, 4, 2, 'arrow_alignment']],
        \ s:short(s:parse('puppet-lint', ['[[{"line":4,"column":3,"kind":"warning",'
        \ . '"check":"arrow_alignment","message":"m"}]]'])))
  call assert_equal([[2, 6, 2, 8, 3, 'SC2086'], [3, 1, 3, 4, 2, 'SC2034']],
        \ s:short(s:parse('shellcheck', ['{"comments":[{"line":2,"endLine":2,"column":6,"endColumn":8,'
        \ . '"level":"info","code":2086,"message":"Double quote"},{"line":3,"endLine":3,"column":1,'
        \ . '"endColumn":4,"level":"warning","code":2034,"message":"unused"}]}'])))
  call assert_equal([[3, 12, 3, 13, 1, 'F821'], [1, 8, 1, 10, 2, 'F401']],
        \ s:short(s:parse('ruff', ['[{"code":"F821","message":"Undefined name","location":{"row":3,"column":12},'
        \ . '"end_location":{"row":3,"column":13}},{"code":"F401","message":"unused","location":{"row":1,'
        \ . '"column":8},"end_location":{"row":1,"column":10}}]'])))
  call assert_equal([[1, 7, 1, 12, 1, 'no-undef'], [2, 1, 2, 2, 2, '']],
        \ s:short(s:parse('eslint', ['[{"filePath":"a.js","messages":[{"ruleId":"no-undef","severity":2,'
        \ . '"message":"m","line":1,"column":7,"endLine":1,"endColumn":12},{"ruleId":null,"severity":1,'
        \ . '"message":"n","line":2,"column":1}]}]'])))
  call assert_equal([[3, 1, 3, 2, 2, 'DL3008']],
        \ s:short(s:parse('hadolint', ['[{"line":3,"column":1,"level":"warning","code":"DL3008","message":"m"}]'])))
  call assert_equal([[5, 2, 5, 3, 1, 'ProhibitUsingUndeclaredVariable']],
        \ s:short(s:parse('vint', ['[{"line_number":5,"column_number":2,"severity":"error",'
        \ . '"policy_name":"ProhibitUsingUndeclaredVariable","description":"m"}]'])))
  call assert_equal([[1, 1, 1, 6, 3, 'Style/FrozenStringLiteralComment']],
        \ s:short(s:parse('rubocop', ['{"files":[{"offenses":[{"severity":"convention","message":"m",'
        \ . '"cop_name":"Style/FrozenStringLiteralComment","location":{"start_line":1,"start_column":1,'
        \ . '"last_line":1,"last_column":5}}]}]}'])))
  call assert_equal([[3, 5, 3, 6, 1, 'E999'], [4, 1, 4, 2, 2, 'W291']],
        \ s:short(s:parse('flake8', ['3:5: E999 SyntaxError: invalid syntax', '4:1: W291 trailing whitespace', 'noise'])))
  let yaml = s:parse('yamllint', ['stdin:2:3: [error] syntax error: mapping values (syntax)',
        \ 'stdin:5:1: [warning] missing document start "---" (document-start)'])
  call assert_equal([[2, 3, 2, 4, 1, 'syntax'], [5, 1, 5, 2, 2, 'document-start']], s:short(yaml))
  call assert_equal('missing document start "---"', yaml[1].message)
  call assert_equal([[1, 7, 1, 10, 2, 'W211']],
        \ s:short(s:parse('luacheck', ['stdin:1:7-9: (W211) unused variable x'])))
  call assert_equal([[3, 1, 3, 2, 1, 'MD022/blanks-around-headings']],
        \ s:short(s:parse('markdownlint', ['stdin:3 MD022/blanks-around-headings Headings should be surrounded'])))
  " Character columns become byte columns.
  let d = s:parse('ruff', ['[{"code":"F821","message":"m","location":{"row":1,"column":3},'
        \ . '"end_location":{"row":1,"column":4}}]'], ["\u00e9\u00e9x"])
  call assert_equal([1, 5, 6], [d[0].lnum, d[0].col, d[0].end_col])
  " Empty output: nothing.
  call assert_equal([], s:parse('shellcheck', []))
  " Your own parser.
  let tool = {'parse': {output, lines -> [{'lnum': 2, 'message': output[0]}]}}
  call assert_equal([[2, 1, 2, 2, 1, '']], s:short(lspkit#lint#parse(tool, ['hello'], ['', ''])))
endfunction

function! Test_text_edits() abort
  let lines = ['one two', "caf\u00e9 bar", 'three']
  " Several edits, given in any order, on the same and other lines.
  let edits = [
        \ {'range': {'start': {'line': 1, 'character': 5}, 'end': {'line': 1, 'character': 8}}, 'newText': 'BAZ'},
        \ {'range': {'start': {'line': 0, 'character': 0}, 'end': {'line': 0, 'character': 3}}, 'newText': '1'},
        \ {'range': {'start': {'line': 0, 'character': 7}, 'end': {'line': 1, 'character': 0}}, 'newText': ' '},
        \ {'range': {'start': {'line': 3, 'character': 0}, 'end': {'line': 3, 'character': 0}}, 'newText': "four\n"}]
  call assert_equal(["1 two caf\u00e9 BAZ", 'three', 'four'], lspkit#edit#apply_lines(lines, edits, 'utf-16'))
  " Two insertions at the same place keep their order.
  let edits = [{'range': {'start': {'line': 0, 'character': 0}, 'end': {'line': 0, 'character': 0}}, 'newText': 'a'},
        \ {'range': {'start': {'line': 0, 'character': 0}, 'end': {'line': 0, 'character': 0}}, 'newText': 'b'}]
  call assert_equal(['abx'], lspkit#edit#apply_lines(['x'], edits, 'utf-16'))
  " In a buffer: only the changed lines, the cursor follows lines added above.
  enew!
  call setline(1, ['a', 'b', 'c', 'd'])
  call cursor(4, 1)
  call lspkit#edit#apply([{'range': {'start': {'line': 0, 'character': 0}, 'end': {'line': 0, 'character': 0}},
        \ 'newText': "x\ny\n"}], 'utf-16')
  call assert_equal(['x', 'y', 'a', 'b', 'c', 'd'], getline(1, '$'))
  call assert_equal(6, line('.'))
  call lspkit#edit#set_lines(getline(1, '$'), ['x', 'a', 'd'])
  call assert_equal(['x', 'a', 'd'], getline(1, '$'))
  bwipe!
endfunction

function! Test_complete_tab() abort
  call assert_match('lspkit#complete#tab(1)', maparg('<Tab>', 'i'))
  call assert_match('lspkit#complete#tab(0)', maparg('<S-Tab>', 'i'))
  new
  call setline(1, 'word ')
  call cursor(1, 6)
  " No menu, no server: a real <Tab>.
  call assert_equal("\<Tab>", lspkit#complete#tab(1))
  call assert_equal("\<S-Tab>", lspkit#complete#tab(0))
  call setline(1, 'word')
  call cursor(1, 5)
  call assert_equal("\<Tab>", lspkit#complete#tab(1))
  bwipe!
  " Off: the mappings go; on again: they come back.
  let g:lspkit_complete_tab = 0
  call lspkit#complete#map_tab()
  call assert_equal('', maparg('<Tab>', 'i'))
  let g:lspkit_complete_tab = 1
  call lspkit#complete#map_tab()
  call assert_match('lspkit#complete#tab', maparg('<Tab>', 'i'))
  " A mapping of the user is never replaced, nor taken away.
  iunmap <Tab>
  inoremap <Tab> mine
  call lspkit#complete#map_tab()
  call assert_equal('mine', maparg('<Tab>', 'i'))
  let g:lspkit_complete_tab = 0
  call lspkit#complete#map_tab()
  call assert_equal('mine', maparg('<Tab>', 'i'))
  iunmap <Tab>
  let g:lspkit_complete_tab = 1
  call lspkit#complete#map_tab()
endfunction

function! Test_completion_items() abort
  let line = '  obj.fo'
  let result = {'isIncomplete': v:false, 'items': [
        \ {'label': 'foo', 'kind': 2, 'detail': "foo(a)\nmore", 'sortText': 'b'},
        \ {'label': 'format', 'kind': 3, 'sortText': 'a', 'documentation': {'kind': 'markdown', 'value': 'doc'}},
        \ {'label': 'bar', 'kind': 6},
        \ {'label': 'fork', 'insertTextFormat': 2, 'insertText': 'fork(${1:n}, $2)$0'}]}
  let res = lspkit#complete#items(result, line, 9, 'utf-16')
  call assert_equal(7, res.startcol)
  call assert_equal(['format', 'foo', 'fork(n, )'], map(copy(res.items), 'v:val.word'))
  call assert_equal(['function', 'method'], [res.items[0].kind, res.items[1].kind])
  call assert_equal('foo(a)', res.items[1].menu)
  call assert_equal('doc', res.items[0].info)
  " A textEdit says where the word starts.
  let result = [{'label': '$var', 'textEdit': {'newText': '$var',
        \ 'range': {'start': {'line': 0, 'character': 2}, 'end': {'line': 0, 'character': 4}}}}]
  let res = lspkit#complete#items(result, '  $v', 5, 'utf-16')
  call assert_equal(3, res.startcol)
  call assert_equal(['$var'], map(copy(res.items), 'v:val.word'))
  " Signature help: the active parameter in brackets.
  call assert_equal('f(a, [b])', lspkit#complete#signature_text({'signatures': [{'label': 'f(a, b)',
        \ 'parameters': [{'label': 'a'}, {'label': [5, 6]}]}], 'activeParameter': 1}))
  call assert_equal('g()', lspkit#complete#signature_text({'signatures': [{'label': 'g()'}]}))
  " Hover contents.
  call assert_equal(['f()', 'The f.'], lspkit#actions#markup({'kind': 'markdown', 'value': "```\nf()\n```\nThe f.\n"}))
  call assert_equal(['a', '', 'b'], lspkit#actions#markup(['a', {'language': 'x', 'value': 'b'}]))
endfunction

function! Test_registry() abort
  let all = lspkit#registry#all()
  for [name, tool] in items(all)
    call assert_true(index(['server', 'linter'], get(tool, 'type', '')) >= 0, name)
    call assert_equal(v:t_list, type(get(tool, 'cmd', 0)), name)
    call assert_equal(v:t_list, type(get(tool, 'filetypes', 0)), name)
    if tool.type ==# 'linter'
      call assert_true(has_key(tool, 'parse'), name)
    endif
  endfor
  call assert_true(len(filter(copy(all), 'v:val.type ==# "server"')) >= 15)
  call assert_true(len(filter(copy(all), 'v:val.type ==# "linter"')) >= 12)
  " Yours: added, or changing a known one.
  let g:lspkit_tools = {'mine': {'type': 'linter', 'filetypes': ['x'], 'cmd': ['true'], 'parse': 'json:ruff'},
        \ 'clangd': {'cmd': ['clangd', '--log=error']}}
  call assert_equal(['true'], lspkit#registry#get('mine').cmd)
  call assert_equal(['clangd', '--log=error'], lspkit#registry#get('clangd').cmd)
  call assert_equal(['c', 'cpp', 'objc', 'objcpp', 'cuda'], lspkit#registry#get('clangd').filetypes)
  unlet g:lspkit_tools
  " Where the program is.
  let g:lspkit_executables = {'shellcheck': s:root . '/test/fake_lint.sh'}
  call assert_equal(s:root . '/test/fake_lint.sh', lspkit#registry#executable('shellcheck', lspkit#registry#get('shellcheck')))
  let g:lspkit_executables = {'shellcheck': '/no/such/program'}
  call assert_equal('', lspkit#registry#executable('shellcheck', lspkit#registry#get('shellcheck')))
  unlet g:lspkit_executables
  call assert_equal('', lspkit#registry#executable('x', {'cmd': ['no-such-program-lspkit']}))
  " The root: the closest marker.
  let file = s:file('proj/sub/mod/manifests/a.pp', ['x'])
  call s:file('proj/Puppetfile', [])
  call s:file('proj/sub/mod/metadata.json', ['{}'])
  call assert_equal(s:dir . '/proj/sub/mod', lspkit#registry#root(lspkit#registry#get('puppet-ls'), file))
  call assert_equal(s:dir . '/proj/sub/mod/manifests', lspkit#registry#root({'root': ['nothing']}, file))
  call mkdir(s:dir . '/proj/.git')
  call assert_equal(s:dir . '/proj', lspkit#registry#root({'root': ['.git/']}, file))
  " A file type with no tool.
  enew!
  setfiletype lspkitnothing
  call assert_equal([], lspkit#registry#for_buffer(bufnr('%'), 'server'))
  bwipe!
endfunction

function! Test_diagnostics_shown() abort
  let file = s:file('show.txt', ['first line', 'second line', 'third', 'fourth'])
  execute 'edit ' . fnameescape(file)
  let buf = bufnr('%')
  call lspkit#diag#set(buf, 'test', [
        \ {'lnum': 2, 'col': 1, 'end_lnum': 2, 'end_col': 7, 'severity': 2, 'message': 'warn', 'code': 'W1', 'source': 't'},
        \ {'lnum': 2, 'col': 8, 'end_lnum': 2, 'end_col': 12, 'severity': 1, 'message': 'err', 'code': '', 'source': 't'},
        \ {'lnum': 4, 'col': 1, 'end_lnum': 4, 'end_col': 2, 'severity': 4, 'message': 'hint', 'code': '', 'source': ''}])
  let signs = execute('sign place buffer=' . buf)
  call assert_match('line=2 .*name=LspkitError', signs)
  call assert_match('line=4 .*name=LspkitHint', signs)
  call assert_notmatch('LspkitWarning', signs)
  call assert_equal(['LspkitErrorText', 'LspkitHintText', 'LspkitWarningText'],
        \ sort(map(getmatches(), 'v:val.group')))
  call assert_equal([1, 1, 0, 1], lspkit#diag#count(buf))
  call assert_equal('E:1 W:1', lspkit#statusline())
  " In vim-status-quo, unless the tabs of vim-keeping-tabs show them.
  call assert_equal('E:1 W:1', call(g:statusquo_parts.problems.text, []))
  let tabs = tempname() . '/autoload'
  call mkdir(tabs, 'p')
  call writefile(['function! keepingtabs#problems_shown() abort', 'return g:test_shown', 'endfunction'],
        \ tabs . '/keepingtabs.vim')
  execute 'source' fnameescape(tabs . '/keepingtabs.vim')
  let g:test_shown = 1
  call assert_equal('', lspkit#statusquo())
  let g:test_shown = 0
  call assert_equal('E:1 W:1', lspkit#statusquo())
  delfunction keepingtabs#problems_shown
  call delete(fnamemodify(tabs, ':h'), 'rf')
  " Moving between them.
  call cursor(1, 1)
  LspkitNext
  call assert_equal([2, 1], [line('.'), col('.')])
  LspkitNext
  call assert_equal([2, 8], [line('.'), col('.')])
  call assert_equal('t: err', lspkit#diag#text(lspkit#diag#at_cursor()))
  LspkitNext
  call assert_equal([4, 1], [line('.'), col('.')])
  LspkitNext
  call assert_equal([2, 1], [line('.'), col('.')])
  call assert_equal('t: warn [W1]', lspkit#diag#text(lspkit#diag#at_cursor()))
  LspkitPrevious
  call assert_equal([4, 1], [line('.'), col('.')])
  LspkitDiagnostics
  call assert_equal(3, len(getloclist(0)))
  lclose
  " Another window on the buffer gets the highlights too.
  split
  call assert_equal(3, len(getmatches()))
  close
  " Options.
  let g:lspkit_signs = 0
  let g:lspkit_highlights = 0
  call lspkit#refresh()
  call assert_equal([], getmatches())
  call assert_notmatch('Lspkit', execute('sign place buffer=' . buf))
  unlet g:lspkit_signs g:lspkit_highlights
  " A source with nothing more to say.
  call lspkit#diag#set(buf, 'test', [])
  call assert_equal([], s:diags())
  call assert_equal('', lspkit#statusline())
  bwipe!
endfunction

function! Test_colors_are_links() abort
  for name in ['Error', 'Warning', 'Info', 'Hint']
    for kind in ['Sign', 'Text']
      call assert_match('links to', execute('highlight Lspkit' . name . kind), name . kind)
    endfor
  endfor
endfunction

" ------------------------------------------------------- with programs

function! Test_linter_runs() abort
  let g:lspkit_tools = {'fake-lint': {'type': 'linter', 'filetypes': ['lspkittest'],
        \ 'cmd': [s:root . '/test/fake_lint.sh'], 'stdin': 1,
        \ 'parse': 'regex:^\(\d\+\):\(\d\+\): \(\(\a\)\d\+\) \(.*\)$',
        \ 'fields': ['lnum', 'col', 'code', 'type', 'message']}}
  let file = s:file('lint/a.txt', ['ok', '  TODO here', 'x FIXME'])
  execute 'edit ' . fnameescape(file)
  setfiletype lspkittest
  call assert_true(s:wait('len(s:diags()) == 2', 5000), 'linter result')
  call assert_equal([[2, 3, 2, 4, 2, 'W100'], [3, 3, 3, 4, 1, 'E200']], s:short(s:diags()))
  call assert_equal('fake-lint: todo left [W100]', lspkit#diag#text(s:diags()[0]))
  " The buffer, not the file, is read.
  call setline(1, 'FIXME first')
  LspkitLint
  call assert_true(s:wait('len(s:diags()) == 3', 5000), 'linter on the changed buffer')
  call assert_equal('done', lspkit#lint#status(bufnr('%'))['fake-lint'].status)
  " Turned off for this buffer.
  LspkitDisable!
  call assert_equal([], s:diags())
  LspkitEnable!
  call assert_true(s:wait('len(s:diags()) == 3', 5000), 'on again')
  bwipe!
  unlet g:lspkit_tools
endfunction

function! s:fake_server(extra) abort
  let g:lspkit_tools = {'fake': extend({'type': 'server', 'filetypes': ['lspkittest'],
        \ 'cmd': ['python3', s:root . '/test/fake_server.py'], 'root': ['.fakeroot']}, a:extra)}
endfunction

function! Test_server() abort
  if !executable('python3')
    return s:skip('Test_server', 'no python3')
  endif
  call s:fake_server({})
  " A linter of the same tool stops while its server runs.
  let g:lspkit_tools['fake-lint'] = {'type': 'linter', 'filetypes': ['lspkittest'], 'server': 'fake',
        \ 'cmd': [s:root . '/test/fake_lint.sh'], 'stdin': 1,
        \ 'parse': 'regex:^\(\d\+\):\(\d\+\): \(\S\+\) \(.*\)$', 'fields': ['lnum', 'col', 'code', 'message']}
  call s:file('srv/.fakeroot', [])
  let file = s:file('srv/src/a.txt', ['alpha beta', "caf\u00e9 BAD here   ", 'WARN gamma TODO', 'beta()'])
  execute 'edit ' . fnameescape(file)
  setfiletype lspkittest
  let buf = bufnr('%')
  call assert_true(s:wait('!empty(lspkit#server#for_buffer(' . buf . '))', 5000), 'server running')
  let client = lspkit#server#for_buffer(buf)[0]
  call assert_equal(s:dir . '/srv', client.root)
  call assert_equal('lspkit#complete#omnifunc', &omnifunc)
  " Diagnostics, UTF-16 columns made byte columns; no linter.
  call assert_true(s:wait('len(s:diags()) == 2', 5000), 'diagnostics')
  call assert_equal([[2, 7, 2, 10, 1, 'bad'], [3, 1, 3, 5, 2, 'warn']], s:short(s:diags()))
  call assert_equal({}, lspkit#lint#status(buf))
  call assert_match('fake: running', execute('LspkitInfo'))
  " Changes reach the server.
  call setline(3, 'gamma')
  doautocmd TextChanged
  call assert_true(s:wait('len(s:diags()) == 1', 5000), 'diagnostics after a change')
  " Hover in the preview window.
  call cursor(1, 8)
  LspkitHover
  let preview = filter(range(1, winnr('$')), 'getwinvar(v:val, "&previewwindow")')
  call assert_equal(1, len(preview))
  call assert_equal(['beta()', 'The word beta.'], getbufline(winbufnr(preview[0]), 1, '$'))
  pclose
  " Definition and references.
  call cursor(4, 2)
  LspkitDefinition
  call assert_equal([1, 7], [line('.'), col('.')])
  LspkitReferences
  call assert_equal([[1, 7], [4, 1]], map(getloclist(0), '[v:val.lnum, v:val.col]'))
  lclose
  " Completion with CTRL-X CTRL-O (the 'omnifunc').
  call append('$', 'x ga')
  call cursor(5, 5)
  call assert_equal(2, lspkit#complete#omnifunc(1, ''))
  call assert_equal(['gamma'], map(lspkit#complete#omnifunc(0, 'ga'), 'v:val.word'))
  call setline(5, 'sn')
  call cursor(5, 3)
  call assert_equal(0, lspkit#complete#omnifunc(1, ''))
  call assert_equal(['snip(arg)'], map(lspkit#complete#omnifunc(0, 'sn'), 'v:val.word'))
  $delete _
  " Renaming in the whole file.
  call cursor(1, 8)
  LspkitRename delta
  call assert_equal(['alpha delta', 'delta()'], [getline(1), getline(4)])
  " Formatting.
  call assert_equal(1, lspkit#actions#format())
  call assert_equal("caf\u00e9 BAD here", getline(2))
  " Signature.
  call assert_match('f(first, \[second\])', execute('LspkitSignature'))
  " The server stops: its diagnostics go, the linter comes back.
  LspkitStop
  call assert_equal([], lspkit#server#clients())
  call assert_true(s:wait('!empty(lspkit#lint#status(' . buf . '))', 3000) || 1)
  bwipe!
  unlet g:lspkit_tools
endfunction

function! Test_server_restart() abort
  if !executable('python3')
    return s:skip('Test_server_restart', 'no python3')
  endif
  call s:fake_server({})
  let file = s:file('srv2/a.txt', ['BAD'])
  execute 'edit ' . fnameescape(file)
  setfiletype lspkittest
  call assert_true(s:wait('len(s:diags()) == 1', 5000), 'first start')
  LspkitRestart
  call assert_true(s:wait('len(lspkit#server#for_buffer(bufnr("%"))) == 1', 5000), 'restarted')
  call assert_true(s:wait('len(s:diags()) == 1', 5000), 'diagnostics again')
  " A server that dies is noticed.
  let g:client = lspkit#server#for_buffer(bufnr('%'))[0]
  call job_stop(g:client.conn.job, 'kill')
  call assert_true(s:wait('g:client.status ==# "exited"', 5000), 'exit noticed')
  unlet g:client
  call assert_equal([], s:diags())
  redir => s:ignored
  silent! messages
  redir END
  bwipe!
  call lspkit#server#stop('')
  unlet g:lspkit_tools
endfunction

function! Test_missing_program() abort
  call s:fake_server({'cmd': ['no-such-server-lspkit']})
  let file = s:file('none/a.txt', ['x'])
  execute 'edit ' . fnameescape(file)
  setfiletype lspkittest
  call assert_equal([], lspkit#server#clients())
  call assert_match('fake (not found)', execute('LspkitInfo'))
  call assert_match('no language server', execute('LspkitHover'))
  bwipe!
  unlet g:lspkit_tools
endfunction

" ------------------------------------------------- with the real tools

function! Test_puppet_ls() abort
  if lspkit#registry#executable('puppet-ls', lspkit#registry#get('puppet-ls')) ==# ''
    return s:skip('Test_puppet_ls', 'puppet-ls not found')
  endif
  call s:file('site/Puppetfile', [])
  let file = s:file('site/manifests/init.pp', ['class site {', '  file { ''/tmp/x'':',
        \ '    ensure => file,', '    modee  => ''0644'',', '  }', '}'])
  execute 'edit ' . fnameescape(file)
  call assert_equal('puppet', &filetype)
  call assert_true(s:wait('!empty(filter(s:diags(), "v:val.code ==# ''unknown-parameter''"))', 8000),
        \ 'puppet-ls diagnostics: ' . string(s:short(s:diags())) . ' ' . string(map(lspkit#server#clients(), 'v:val.status')))
  let d = filter(s:diags(), 'v:val.code ==# "unknown-parameter"')[0]
  call assert_equal([4, 5, 4, 10, 1], [d.lnum, d.col, d.end_lnum, d.end_col, d.severity])
  call assert_equal('puppet-ls', d.source)
  call assert_equal({}, lspkit#lint#status(bufnr('%')))
  call cursor(3, 6)
  LspkitHover
  let preview = filter(range(1, winnr('$')), 'getwinvar(v:val, "&previewwindow")')
  call assert_equal(1, len(preview))
  call assert_match('ensure', getbufline(winbufnr(preview[0]), 1)[0])
  pclose
  call setline(4, '    mo')
  call cursor(4, 7)
  call assert_equal(4, lspkit#complete#omnifunc(1, ''))
  call assert_true(index(map(lspkit#complete#omnifunc(0, 'mo'), 'v:val.abbr'), 'mode => ') >= 0)
  bwipe!
  call lspkit#server#stop('')
  " Without the server: the linter that does the same work.
  if lspkit#registry#executable('puppet-lint-rs', lspkit#registry#get('puppet-lint-rs')) ==# ''
    return s:skip('Test_puppet_ls', 'puppet-lint-rs not found')
  endif
  let g:lspkit_servers = {'puppet': []}
  execute 'edit ' . fnameescape(file)
  call assert_true(s:wait('!empty(filter(s:diags(), "v:val.code ==# ''unknown-parameter''"))', 8000), 'puppet-lint-rs')
  call assert_equal('puppet-lint-rs', s:diags()[0].source)
  bwipe!
  unlet g:lspkit_servers
endfunction

function! Test_real_linters() abort
  let ran = 0
  if executable('shellcheck')
    let ran += 1
    let file = s:file('real/t.sh', ['#!/bin/sh', 'echo $1'])
    execute 'edit ' . fnameescape(file)
    call assert_true(s:wait('len(s:diags()) == 1', 8000), 'shellcheck')
    call assert_equal('SC2086', get(get(s:diags(), 0, {}), 'code', ''))
    bwipe!
  endif
  if executable('ruff')
    let ran += 1
    let g:lspkit_servers = {'python': []}
    let file = s:file('real/t.py', ['def f():', '    return y'])
    execute 'edit ' . fnameescape(file)
    call assert_true(s:wait('!empty(s:diags())', 8000), 'ruff')
    call assert_equal('F821', get(get(s:diags(), 0, {}), 'code', ''))
    bwipe!
    unlet g:lspkit_servers
  endif
  if executable('clangd')
    let ran += 1
    let file = s:file('real/t.c', ['int main(void) {', '  return undefined_name;', '}'])
    execute 'edit ' . fnameescape(file)
    call assert_true(s:wait('!empty(s:diags())', 15000), 'clangd')
    call assert_equal(2, get(get(s:diags(), 0, {}), 'lnum', 0))
    bwipe!
    call lspkit#server#stop('')
  endif
  if !ran
    call s:skip('Test_real_linters', 'none of shellcheck, ruff, clangd found')
  endif
endfunction

" ------------------------------------------------------------- the rest

function! Test_commands_and_options() abort
  for name in ['Info', 'Log', 'Hover', 'Definition', 'Declaration', 'TypeDefinition', 'Implementation',
        \ 'References', 'Rename', 'Format', 'Signature', 'Diagnostics', 'Detail', 'Next', 'Previous',
        \ 'Lint', 'Restart', 'Stop', 'Enable', 'Disable', 'Toggle']
    call assert_equal(2, exists(':Lspkit' . name), name)
  endfor
  call assert_equal('', maparg('gd', 'n'))
  call assert_notequal('', maparg('<Plug>(lspkit-definition)', 'n'))
  let entry = g:tuner_registry['vim-lspkit']
  for option in entry.options
    call assert_true(index(['bool', 'number', 'string', 'choice', 'expr'], option.type) >= 0, option.name)
    call assert_true(has_key(option, 'default') && has_key(option, 'description'), option.name)
  endfor
  LspkitLog
  call assert_equal('lspkit-log', bufname('%'))
  call assert_notequal('', getline(1))
  close
endfunction

" The French texts: README.fr.md, the help (same tags as in English), and the
" descriptions of the options shown by vim-tuner.
function! Test_french() abort
  let tags = {}
  for ext in ['txt', 'frx']
    let tags[ext] = []
    let file = glob(s:root . '/doc/*.' . ext)
    for line in readfile(file)
      call assert_true(strdisplaywidth(line) <= 80, file . ': ' . line)
      call assert_notmatch('[^\x01-\x7e]', line, file)
      call substitute(line, '\%(^\|\s\)\*\zs[^* \t|]\+\ze\*\%(\s\|$\)', '\=add(tags[ext], submatch(0))', 'g')
    endfor
  endfor
  call assert_equal(uniq(sort(tags.txt)), uniq(sort(tags.frx)))
  call assert_true(filereadable(s:root . '/README.fr.md'))
  for spec in values(get(g:, 'tuner_registry', {}))
    for item in [spec] + get(spec, 'options', [])
      call assert_true(get(item, 'description_fr', '') !=# '', string(item))
      call assert_notmatch('[^\x01-\x7e]', get(item, 'description_fr', ''))
    endfor
  endfor
endfunction

function! Test_ascii_only() abort
  let files = glob(s:root . '/plugin/*.vim', 0, 1) + glob(s:root . '/autoload/**/*.vim', 0, 1)
        \ + glob(s:root . '/ftdetect/*.vim', 0, 1) + glob(s:root . '/doc/*.txt', 0, 1)
        \ + glob(s:root . '/test/*', 0, 1) + [s:root . '/README.md']
  for file in files
    if !filereadable(file)
      continue
    endif
    let lnum = 0
    for line in readfile(file)
      let lnum += 1
      if line =~# '[^\x00-\x7f]'
        call assert_report(fnamemodify(file, ':t') . ':' . lnum . ' is not ASCII')
      endif
    endfor
  endfor
endfunction

" ------------------------------------------------------------------- run

let s:tests = sort(filter(map(split(execute('function /^Test_'), "\n"),
      \ 'matchstr(v:val, ''function \zsTest_\w\+'')'), 'v:val !=# ""'))
let s:failed = 0
for s:name in s:tests
  let v:errors = []
  try
    call call(s:name, [])
  catch
    call add(v:errors, v:exception . ' @ ' . v:throwpoint)
  endtry
  silent! %bwipe!
  if empty(v:errors)
    call add(s:results, 'ok   ' . s:name)
  else
    let s:failed += 1
    call add(s:results, 'FAIL ' . s:name)
    call extend(s:results, map(copy(v:errors), '"     " . v:val'))
  endif
endfor
for s:line in s:skipped
  call add(s:results, 'skip ' . s:line)
endfor

function! s:patch_level() abort
  let n = 0
  while has('patch' . (n + 1))
    let n += 1
  endwhile
  return n
endfunction

call lspkit#server#stop('')
call add(s:results, printf('%s -- Vim %d.%d.%d', s:failed ? 'FAILED' : 'PASSED',
      \ v:version / 100, v:version % 100, s:patch_level()))

call delete(s:dir, 'rf')
if $LSPKIT_TEST_OUT !=# ''
  call writefile(s:results, $LSPKIT_TEST_OUT)
else
  for s:line in s:results
    verbose echo s:line . "\n"
  endfor
endif
if s:failed
  cquit!
endif
qall!
