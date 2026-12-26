" autoload/lspkit/lint.vim - run the linters of a buffer and read what they
" say
" License: MIT (see LICENSE)
"
" A diagnostic, here and in autoload/lspkit/diag.vim, is a dictionary:
"   lnum, col          start (1-based, col in bytes)
"   end_lnum, end_col  end, excluded (col in bytes)
"   severity           1 error, 2 warning, 3 information, 4 hint
"   message, code, source

let s:save_cpo = &cpo
set cpo&vim

let s:runs = {}       " bufnr -> {linter name: run}

" Run the linters of buffer {buf} (those of servers that run on it are
" skipped).
function! lspkit#lint#run(buf) abort
  if !bufexists(a:buf) || !lspkit#enabled(a:buf)
    return
  endif
  " The servers that run or start on the buffer.
  let running = map(filter(lspkit#server#clients(), 'has_key(v:val.docs, a:buf)'
        \ . ' && (v:val.status ==# "running" || v:val.status ==# "starting")'), 'v:val.name')
  let active = {}
  let runs = get(s:runs, a:buf, {})
  for [name, tool, exe] in lspkit#registry#for_buffer(a:buf, 'linter')
    if index(running, get(tool, 'server', '')) >= 0
      " A run on its way says nothing.
      if has_key(runs, name)
        call s:drop(remove(runs, name))
      endif
      continue
    endif
    let active[name] = 1
    call s:start(a:buf, name, tool, exe)
  endfor
  " Linters that no longer apply: forget what they said.
  for source in lspkit#diag#sources(a:buf)
    if source =~# '^lint:' && !has_key(active, source[5:])
      call lspkit#diag#set(a:buf, source, [])
    endif
  endfor
endfunction

" Forget buffer {buf} (it is deleted).
function! lspkit#lint#forget(buf) abort
  for run in values(get(s:runs, a:buf, {}))
    call s:drop(run)
  endfor
  if has_key(s:runs, a:buf)
    call remove(s:runs, a:buf)
  endif
endfunction

" The linters that ran on buffer {buf}: {name: {'status': .., 'cmd': ..}}.
function! lspkit#lint#status(buf) abort
  return deepcopy(get(s:runs, a:buf, {}))
endfunction

function! s:drop(run) abort
  if a:run.status ==# 'running' && type(a:run.job) == v:t_job
    call job_stop(a:run.job)
  endif
endfunction

function! s:start(buf, name, tool, exe) abort
  let runs = get(s:runs, a:buf, {})
  let s:runs[a:buf] = runs
  " A run still going: stop it, its result would be old.
  let old = get(runs, a:name, {})
  if !empty(old) && get(old, 'status', '') ==# 'running' && type(old.job) == v:t_job
    call job_stop(old.job)
  endif
  let path = fnamemodify(bufname(a:buf), ':p')
  let cwd = lspkit#registry#root(a:tool, path)
  let lines = getbufline(a:buf, 1, '$')
  let tmp = ''
  let cmd = []
  for arg in a:tool.cmd
    if arg ==# '%t' || arg =~# '%t'
      if tmp ==# ''
        let tmp = s:temp_copy(path, lines)
      endif
      let arg = substitute(arg, '%t', escape(tmp, '\&'), 'g')
    endif
    let arg = substitute(arg, '%s', escape(s:relative(path, cwd), '\&'), 'g')
    call add(cmd, arg)
  endfor
  let cmd[0] = a:exe
  let run = {'buf': a:buf, 'name': a:name, 'tool': a:tool, 'tick': getbufvar(a:buf, 'changedtick'),
        \ 'out': '', 'err': '', 'tmp': tmp, 'exited': 0, 'closed': 0, 'status': 'running',
        \ 'cmd': cmd, 'cwd': cwd, 'job': v:null, 'lines': lines}
  let runs[a:name] = run
  " Raw: in Vim 8.0 the "nl" mode may cut a long line in two.
  let opts = {'in_mode': 'raw', 'out_mode': 'raw', 'err_mode': 'raw',
        \ 'out_cb': function('s:on_text', [run, 'out']),
        \ 'err_cb': function('s:on_text', [run, 'err']),
        \ 'close_cb': function('s:on_close', [run]),
        \ 'exit_cb': function('s:on_exit', [run])}
  if !get(a:tool, 'stdin', 0)
    let opts.in_io = 'null'
  endif
  let job_cmd = cmd
  if has('patch-8.0.0902')
    let opts.cwd = cwd
  elseif has('unix')
    let job_cmd = ['/bin/sh', '-c', 'cd "$0" && exec "$@"', cwd] + cmd
  endif
  call lspkit#log#write(a:name . ': ' . join(cmd))
  try
    let run.job = job_start(job_cmd, opts)
  catch
    let run.status = 'cannot start'
    return
  endtry
  if job_status(run.job) !=# 'run'
    let run.status = 'cannot start'
    return
  endif
  if get(a:tool, 'stdin', 0)
    let channel = job_getchannel(run.job)
    let text = join(lines, "\n") . (empty(lines) ? '' : "\n")
    try
      call ch_sendraw(channel, text)
      call ch_close_in(channel)
    catch
    endtry
  endif
endfunction

" {path} relative to {dir} when it is inside it.
function! s:relative(path, dir) abort
  let dir = substitute(a:dir, '/$', '', '') . '/'
  return stridx(a:path, dir) == 0 ? strpart(a:path, strlen(dir)) : a:path
endfunction

" A copy of {lines} in a temporary file with the same name as {path}, for
" linters that read a file.
function! s:temp_copy(path, lines) abort
  let dir = tempname()
  call mkdir(dir, 'p')
  let file = dir . '/' . fnamemodify(a:path, ':t')
  call writefile(a:lines, file)
  return file
endfunction

function! s:on_text(run, kind, channel, text) abort
  let a:run[a:kind] .= a:text
endfunction

function! s:on_close(run, channel) abort
  let a:run.closed = 1
  " Vim 8.0 calls exit_cb only when job_status() looks at the job.
  if !a:run.exited
    call s:check_exit(a:run, -1)
  endif
  call s:finish(a:run)
endfunction

function! s:check_exit(run, timer) abort
  if a:run.exited || type(a:run.job) != v:t_job
    return
  endif
  if job_status(a:run.job) ==# 'run'
    call timer_start(50, function('s:check_exit', [a:run]))
  elseif !a:run.exited
    " exit_cb did not come (old Vims): finish without it.
    let a:run.exited = 1
    let a:run.exit_status = job_info(a:run.job).exitval
    call s:finish(a:run)
  endif
endfunction

function! s:on_exit(run, job, status) abort
  let a:run.exited = 1
  let a:run.exit_status = a:status
  call s:finish(a:run)
endfunction

" When the program has exited and all its output is read.
function! s:finish(run) abort
  let run = a:run
  if !run.exited || !run.closed || run.status !=# 'running'
    return
  endif
  if run.tmp !=# ''
    call delete(fnamemodify(run.tmp, ':h'), 'rf')
  endif
  " A newer run took its place, or the buffer is gone.
  if get(get(s:runs, run.buf, {}), run.name, {}) isnot run || !bufexists(run.buf)
    let run.status = 'replaced'
    return
  endif
  let output = get(run.tool, 'output', 'stdout')
  let text = output ==# 'stderr' ? run.err : output ==# 'both' ? run.out . "\n" . run.err : run.out
  let lines = split(text, '\r\=\n')
  try
    let diags = lspkit#lint#parse(run.tool, lines, run.lines)
    let run.status = 'done'
  catch
    let diags = []
    let run.status = 'cannot read the output: ' . v:exception
    call lspkit#log#write(run.name . ': ' . v:exception . ' at ' . v:throwpoint)
  endtry
  let run.count = len(diags)
  call map(diags, 'extend(v:val, {"source": get(v:val, "source", run.name)}, "keep")')
  call lspkit#diag#set(run.buf, 'lint:' . run.name, diags)
  let run.out = ''
  let run.err = ''
  let run.lines = []
endfunction

" ------------------------------------------------------------- parsing

" The diagnostics in {output} (a list of lines) of linter {tool}; {lines}:
" the lines of the file, to turn character columns into byte columns.
function! lspkit#lint#parse(tool, output, lines) abort
  let Parse = get(a:tool, 'parse', '')
  if type(Parse) == v:t_func
    let diags = Parse(a:output, a:lines)
  elseif Parse =~# '^json:'
    let text = join(a:output, "\n")
    let data = text =~# '^\s*$' ? [] : json_decode(text)
    let diags = s:json_{Parse[5:]}(data)
  elseif Parse =~# '^regex:'
    let diags = s:regex(a:tool, Parse[6:], a:output)
  else
    let diags = []
  endif
  return map(filter(diags, 'type(v:val) == v:t_dict'), 's:normalize(v:val, a:lines)')
endfunction

" Character columns (1-based) of a linter to byte columns, and the missing
" fields.
function! s:normalize(d, lines) abort
  let d = a:d
  let d.lnum = max([1, get(d, 'lnum', 1)])
  let d.col = max([1, get(d, 'col', 1)])
  let d.end_lnum = max([d.lnum, get(d, 'end_lnum', d.lnum)])
  let line = get(a:lines, d.lnum - 1, '')
  let d.col = lspkit#pos#from_server(line, d.col - 1, 'utf-32') + 1
  if has_key(d, 'end_col') && d.end_col > 0
    let end_line = get(a:lines, d.end_lnum - 1, '')
    let d.end_col = lspkit#pos#from_server(end_line, d.end_col - 1, 'utf-32') + 1
  else
    let d.end_col = d.col + 1
  endif
  if d.end_lnum == d.lnum && d.end_col <= d.col
    let d.end_col = d.col + 1
  endif
  let d.severity = get(d, 'severity', 1)
  let d.message = substitute(get(d, 'message', ''), '\n\+$', '', '')
  let d.code = string(get(d, 'code', '')) ==# "''" ? '' : get(d, 'code', '')
  if type(d.code) != v:t_string
    let d.code = string(d.code)
  endif
  return d
endfunction

let s:levels = {'error': 1, 'fatal': 1, 'warning': 2, 'warn': 2, 'info': 3,
      \ 'information': 3, 'convention': 3, 'refactor': 4, 'style': 4, 'hint': 4}

function! s:level(name) abort
  return get(s:levels, tolower(a:name), 2)
endfunction

" puppet-lint-rs --format json: [{line, column, end_line, end_column,
" severity, code, message}]
function! s:json_puppet_lint_rs(data) abort
  return map(copy(a:data), '{"lnum": v:val.line, "col": v:val.column,'
        \ . ' "end_lnum": get(v:val, "end_line", v:val.line),'
        \ . ' "end_col": get(v:val, "end_column", 0),'
        \ . ' "severity": s:level(v:val.severity), "code": get(v:val, "code", ""),'
        \ . ' "message": v:val.message}')
endfunction

" puppet-lint --json: [[{line, column, kind, check, message}]]
function! s:json_puppet_lint(data) abort
  let res = []
  for file in a:data
    for p in (type(file) == v:t_list ? file : [file])
      call add(res, {'lnum': p.line, 'col': get(p, 'column', 1),
            \ 'severity': s:level(get(p, 'kind', 'warning')), 'code': get(p, 'check', ''),
            \ 'message': p.message})
    endfor
  endfor
  return res
endfunction

" shellcheck --format=json1: {comments: [{line, endLine, column, endColumn,
" level, code, message}]}
function! s:json_shellcheck(data) abort
  let comments = type(a:data) == v:t_dict ? get(a:data, 'comments', []) : a:data
  return map(copy(comments), '{"lnum": v:val.line, "col": v:val.column,'
        \ . ' "end_lnum": v:val.endLine, "end_col": v:val.endColumn,'
        \ . ' "severity": s:level(v:val.level), "code": "SC" . v:val.code,'
        \ . ' "message": v:val.message}')
endfunction

" ruff check --output-format=json: [{location: {row, column}, end_location,
" code, message}]
function! s:json_ruff(data) abort
  return map(copy(a:data), '{"lnum": v:val.location.row, "col": v:val.location.column,'
        \ . ' "end_lnum": v:val.end_location.row, "end_col": v:val.end_location.column,'
        \ . ' "severity": v:val.code is v:null || v:val.code =~# "^E9\\|^F82" ? 1 : 2,'
        \ . ' "code": v:val.code is v:null ? "" : v:val.code, "message": v:val.message}')
endfunction

" eslint --format json: [{messages: [{line, column, endLine, endColumn,
" severity (1 warning, 2 error), ruleId, message}]}]
function! s:json_eslint(data) abort
  let res = []
  for file in a:data
    for m in get(file, 'messages', [])
      call add(res, {'lnum': get(m, 'line', 1), 'col': get(m, 'column', 1),
            \ 'end_lnum': get(m, 'endLine', get(m, 'line', 1)), 'end_col': get(m, 'endColumn', 0),
            \ 'severity': get(m, 'severity', 2) == 2 ? 1 : 2,
            \ 'code': get(m, 'ruleId', '') is v:null ? '' : get(m, 'ruleId', ''),
            \ 'message': m.message})
    endfor
  endfor
  return res
endfunction

" hadolint --format json: [{line, column, level, code, message}]
function! s:json_hadolint(data) abort
  return map(copy(a:data), '{"lnum": v:val.line, "col": get(v:val, "column", 1),'
        \ . ' "severity": s:level(v:val.level), "code": v:val.code, "message": v:val.message}')
endfunction

" vint --json: [{line_number, column_number, severity, policy_name,
" description}]
function! s:json_vint(data) abort
  return map(copy(a:data), '{"lnum": v:val.line_number, "col": v:val.column_number,'
        \ . ' "severity": s:level(v:val.severity), "code": v:val.policy_name,'
        \ . ' "message": v:val.description}')
endfunction

" rubocop --format json: {files: [{offenses: [{severity, cop_name, message,
" location: {start_line, start_column, last_line, last_column}}]}]}
function! s:json_rubocop(data) abort
  let res = []
  for file in get(a:data, 'files', [])
    for o in get(file, 'offenses', [])
      let l = o.location
      call add(res, {'lnum': l.start_line, 'col': l.start_column,
            \ 'end_lnum': get(l, 'last_line', l.start_line), 'end_col': get(l, 'last_column', 0) + 1,
            \ 'severity': s:level(o.severity), 'code': o.cop_name, 'message': o.message})
    endfor
  endfor
  return res
endfunction

" A regular expression for each line of the output: 'regex:PATTERN', and
" 'fields', the names of its groups \(\) in order: lnum, col, end_col,
" end_col_incl (an end column that is included), type (error, warning,
" E, W, I, N...), code, message. Lines that do not match are skipped.
function! s:regex(tool, pattern, output) abort
  let fields = get(a:tool, 'fields', ['lnum', 'col', 'message'])
  let res = []
  for line in a:output
    let m = matchlist(line, a:pattern)
    if empty(m)
      continue
    endif
    let d = {}
    for i in range(len(fields))
      let value = get(m, i + 1, '')
      let field = fields[i]
      if value ==# ''
        continue
      elseif field ==# 'lnum' || field ==# 'col' || field ==# 'end_col'
        let d[field] = str2nr(value)
      elseif field ==# 'end_col_incl'
        let d.end_col = str2nr(value) + 1
      elseif field ==# 'type'
        let d.severity = s:type(value)
      else
        let d[field] = value
      endif
    endfor
    if has_key(d, 'lnum')
      call add(res, d)
    endif
  endfor
  return res
endfunction

" The severity of a type: a word (error, warning...) or a letter (E W I N).
function! s:type(value) abort
  if strlen(a:value) == 1
    return get({'E': 1, 'F': 1, 'W': 2, 'I': 3, 'N': 4, 'C': 3, 'R': 4}, toupper(a:value), 2)
  endif
  return s:level(a:value)
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
