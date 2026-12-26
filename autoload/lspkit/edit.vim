" autoload/lspkit/edit.vim - apply the changes a server asks for: text
" edits (formatting, completion) and workspace edits (rename, code actions)
" License: MIT (see LICENSE)

let s:save_cpo = &cpo
set cpo&vim

" The lines {lines} with the TextEdits {edits} of a server applied.
" {encoding}: how the server counts columns.
function! lspkit#edit#apply_lines(lines, edits, encoding) abort
  let text = join(a:lines, "\n") . "\n"
  " The byte offset where each line starts.
  let starts = [0]
  for line in a:lines
    call add(starts, starts[-1] + strlen(line) + 1)
  endfor
  let changes = []
  let i = 0
  for e in a:edits
    let changes += [[s:offset(a:lines, starts, e.range.start, a:encoding),
          \ s:offset(a:lines, starts, e.range.end, a:encoding), get(e, 'newText', ''), i]]
    let i += 1
  endfor
  " From the end, so that the offsets stay right; at the same place, in the
  " order given.
  call sort(changes, {a, b -> a[0] != b[0] ? b[0] - a[0] : b[3] - a[3]})
  for [start, end, new, idx] in changes
    let new = substitute(new, '\r\n\=', '\n', 'g')
    let text = strpart(text, 0, start) . new . strpart(text, end)
  endfor
  let res = split(text, "\n", 1)
  " The newline that ends the last line.
  if len(res) > 1 && res[-1] ==# ''
    call remove(res, -1)
  endif
  return res
endfunction

function! s:offset(lines, starts, pos, encoding) abort
  let lnum = a:pos.line
  if lnum >= len(a:lines)
    return a:starts[-1]
  endif
  let line = a:lines[lnum]
  return a:starts[lnum] + lspkit#pos#from_server(line, a:pos.character, a:encoding)
endfunction

" Apply TextEdits {edits} to the current buffer, changing only the lines
" that differ (the marks, the folds and the undo stay good). Return 1 when
" the text changed.
function! lspkit#edit#apply(edits, encoding) abort
  if empty(a:edits)
    return 0
  endif
  let old = getline(1, '$')
  let new = lspkit#edit#apply_lines(old, a:edits, a:encoding)
  return lspkit#edit#set_lines(old, new)
endfunction

" Turn the lines {old} of the current buffer into {new}.
function! lspkit#edit#set_lines(old, new) abort
  let old = a:old
  let new = a:new
  if old ==# new
    return 0
  endif
  let first = 0
  let last_old = len(old) - 1
  let last_new = len(new) - 1
  while first <= last_old && first <= last_new && old[first] ==# new[first]
    let first += 1
  endwhile
  while last_old >= first && last_new >= first && old[last_old] ==# new[last_new]
    let last_old -= 1
    let last_new -= 1
  endwhile
  let view = winsaveview()
  " Lines first..last_old become new[first..last_new].
  let replace = last_new >= first ? new[first : last_new] : []
  let common = min([len(replace), last_old - first + 1])
  if common > 0
    call setline(first + 1, replace[0 : common - 1])
  endif
  if last_old - first + 1 > common
    silent execute (first + common + 1) . ',' . (last_old + 1) . 'delete _'
  elseif len(replace) > common
    call append(first + common, replace[common :])
  endif
  " Lines added or removed above the cursor move it.
  if last_old + 1 < view.lnum
    let view.lnum = max([1, view.lnum + len(new) - len(old)])
    let view.topline = max([1, view.topline + len(new) - len(old)])
  endif
  call winrestview(view)
  return 1
endfunction

" Apply WorkspaceEdit {edit}: 'changes' or 'documentChanges' (text edits;
" files created, renamed and deleted are not supported). The files not
" loaded are opened in hidden buffers and left modified. Return 1 when it
" worked.
function! lspkit#edit#workspace(edit, encoding) abort
  let by_uri = []
  if type(get(a:edit, 'documentChanges', v:null)) == v:t_list
    for change in a:edit.documentChanges
      if has_key(change, 'kind')
        call lspkit#log#write('workspace edit: ' . change.kind . ' is not supported')
        return 0
      endif
      call add(by_uri, [change.textDocument.uri, change.edits])
    endfor
  elseif type(get(a:edit, 'changes', v:null)) == v:t_dict
    for [uri, edits] in items(a:edit.changes)
      call add(by_uri, [uri, edits])
    endfor
  endif
  let cur = bufnr('%')
  let view = winsaveview()
  let changed = 0
  try
    for [uri, edits] in by_uri
      let buf = lspkit#server#buffer(uri)
      if buf < 0
        let path = lspkit#pos#path(uri)
        if path ==# ''
          continue
        endif
        execute 'badd ' . fnameescape(path)
        let buf = bufnr(path)
      endif
      if buf != bufnr('%')
        execute 'silent keepalt keepjumps hide buffer ' . buf
      endif
      let changed += lspkit#edit#apply(edits, a:encoding)
    endfor
  finally
    if bufnr('%') != cur
      execute 'silent keepalt keepjumps hide buffer ' . cur
      call winrestview(view)
    endif
  endtry
  return 1
endfunction

let &cpo = s:save_cpo
unlet s:save_cpo
