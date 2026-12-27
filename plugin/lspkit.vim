" vim-lspkit - linters and language servers in Vim: diagnostics, completion,
" documentation, definitions, renaming, formatting
" Maintainer: Alexiisgrd
" License: MIT (see LICENSE)

if exists('g:loaded_lspkit') || &compatible || v:version < 800
      \ || !has('job') || !has('channel') || !has('timers') || !has('lambda')
  finish
endif
let g:loaded_lspkit = 1

let s:save_cpo = &cpo
set cpo&vim

" No colors of its own: the standard groups, so the color theme decides.
function! s:highlights() abort
  highlight default link LspkitErrorSign ErrorMsg
  highlight default link LspkitWarningSign WarningMsg
  highlight default link LspkitInfoSign Directory
  highlight default link LspkitHintSign Comment
  highlight default link LspkitErrorText SpellBad
  highlight default link LspkitWarningText SpellCap
  highlight default link LspkitInfoText SpellRare
  highlight default link LspkitHintText SpellLocal
endfunction
call s:highlights()

augroup lspkit
  autocmd!
  autocmd ColorScheme * call s:highlights()
  autocmd BufEnter,BufWinEnter * call lspkit#on_enter(str2nr(expand('<abuf>')))
  autocmd FileType * call lspkit#on_filetype(str2nr(expand('<abuf>')))
  autocmd WinEnter * call lspkit#diag#refresh_window()
  autocmd TextChanged * call lspkit#on_change(bufnr('%'))
  autocmd TextChangedI * call lspkit#on_change(bufnr('%')) | call lspkit#complete#changed()
  autocmd InsertLeave * call lspkit#on_insert_leave(bufnr('%'))
  autocmd CompleteDone * call lspkit#complete#done()
  autocmd InsertCharPre * call lspkit#complete#char()
  autocmd CursorMoved * call lspkit#diag#echo()
  autocmd BufWritePre * call lspkit#actions#format_on_save()
  autocmd BufWritePost * call lspkit#on_write(str2nr(expand('<abuf>')))
  autocmd BufDelete,BufWipeout * call lspkit#on_delete(str2nr(expand('<abuf>')))
  autocmd VimLeavePre * call lspkit#server#stop('')
augroup END

command! -bar LspkitInfo call lspkit#info()
command! -bar LspkitLog call lspkit#log()
command! -bar LspkitHover call lspkit#actions#hover()
command! -bar LspkitDefinition call lspkit#actions#jump('definition')
command! -bar LspkitDeclaration call lspkit#actions#jump('declaration')
command! -bar LspkitTypeDefinition call lspkit#actions#jump('typeDefinition')
command! -bar LspkitImplementation call lspkit#actions#jump('implementation')
command! -bar LspkitReferences call lspkit#actions#references()
command! -bar -nargs=? LspkitRename call lspkit#actions#rename(<q-args>)
command! -bar -range=% LspkitFormat call lspkit#actions#format(<line1>, <line2>)
command! -bar LspkitSignature call lspkit#complete#signature(1)
command! -bar LspkitDiagnostics call lspkit#diag#list(1)
command! -bar LspkitDetail call lspkit#diag#detail()
command! -bar LspkitNext call lspkit#diag#jump(1)
command! -bar LspkitPrevious call lspkit#diag#jump(0)
command! -bar LspkitLint call lspkit#lint#run(bufnr('%'))
command! -bar LspkitRestart call lspkit#server#restart(bufnr('%'))
command! -bar -nargs=? LspkitStop call lspkit#server#stop(<q-args>)
command! -bar -bang LspkitEnable call lspkit#set_enabled(1, <bang>0)
command! -bar -bang LspkitDisable call lspkit#set_enabled(0, <bang>0)
command! -bar -bang LspkitToggle call lspkit#set_enabled(-1, <bang>0)

" No mapping by default: <Plug> mappings to map your keys to (see
" :help lspkit-mappings).
nnoremap <silent> <Plug>(lspkit-hover) :<C-u>LspkitHover<CR>
nnoremap <silent> <Plug>(lspkit-definition) :<C-u>LspkitDefinition<CR>
nnoremap <silent> <Plug>(lspkit-declaration) :<C-u>LspkitDeclaration<CR>
nnoremap <silent> <Plug>(lspkit-type-definition) :<C-u>LspkitTypeDefinition<CR>
nnoremap <silent> <Plug>(lspkit-implementation) :<C-u>LspkitImplementation<CR>
nnoremap <silent> <Plug>(lspkit-references) :<C-u>LspkitReferences<CR>
nnoremap <silent> <Plug>(lspkit-rename) :<C-u>LspkitRename<CR>
nnoremap <silent> <Plug>(lspkit-format) :<C-u>LspkitFormat<CR>
xnoremap <silent> <Plug>(lspkit-format) :LspkitFormat<CR>
nnoremap <silent> <Plug>(lspkit-next) :<C-u>LspkitNext<CR>
nnoremap <silent> <Plug>(lspkit-previous) :<C-u>LspkitPrevious<CR>
nnoremap <silent> <Plug>(lspkit-detail) :<C-u>LspkitDetail<CR>
nnoremap <silent> <Plug>(lspkit-diagnostics) :<C-u>LspkitDiagnostics<CR>
inoremap <silent> <Plug>(lspkit-signature) <C-o>:LspkitSignature<CR>
" Used by the completion shown as you type.
inoremap <silent> <Plug>(lspkit-complete-show) <C-r>=lspkit#complete#show()<CR>
" <Tab> completes (g:lspkit_complete_tab), unless you mapped it yourself.
call lspkit#complete#map_tab()

" The number of errors and warnings in vim-status-quo, if it is there. This
" only fills a dictionary.
if !exists('g:statusquo_parts')
  let g:statusquo_parts = {}
endif
if type(g:statusquo_parts) == type({}) && !has_key(g:statusquo_parts, 'problems')
  let g:statusquo_parts['problems'] = {'text': 'lspkit#statusquo', 'side': 'left', 'priority': 42}
endif

" Options shown in vim-tuner (:Tuner). vim-tuner is not needed: this only
" fills a dictionary.
if !exists('g:tuner_registry')
  let g:tuner_registry = {}
endif
let g:tuner_registry['vim-lspkit'] = {
      \ 'description': 'Linters and language servers: diagnostics, completion, documentation, definitions.',
      \ 'options': [
      \   {'name': 'lspkit_enabled', 'type': 'bool', 'default': 1,
      \    'description': 'Run the linters and the language servers.'},
      \   {'name': 'lspkit_complete', 'type': 'bool', 'default': 1,
      \    'description': 'Show the completion of the server as you type (0: only with CTRL-X CTRL-O).'},
      \   {'name': 'lspkit_complete_tab', 'type': 'bool', 'default': 1, 'on_change': 'lspkit#complete#map_tab',
      \    'description': '<Tab> completes: asks the server after a word, accepts the only item, else goes to the next.'},
      \   {'name': 'lspkit_complete_select_single', 'type': 'bool', 'default': 1,
      \    'description': 'When one item is left in the menu, highlight it (<Tab> or CTRL-Y puts it in).'},
      \   {'name': 'lspkit_complete_delay', 'type': 'number', 'default': 100,
      \    'description': 'Milliseconds of pause in typing before the completion is asked.'},
      \   {'name': 'lspkit_complete_min_chars', 'type': 'number', 'default': 2,
      \    'description': 'Characters of a word typed before the completion shows by itself.'},
      \   {'name': 'lspkit_signature', 'type': 'bool', 'default': 1,
      \    'description': 'Show the parameters of the function after ( and , as you type.'},
      \   {'name': 'lspkit_signs', 'type': 'bool', 'default': 1, 'on_change': 'lspkit#refresh',
      \    'description': 'Signs (E> W> I> H>) next to the lines with diagnostics.'},
      \   {'name': 'lspkit_highlights', 'type': 'bool', 'default': 1, 'on_change': 'lspkit#refresh',
      \    'description': 'Highlight the text of the diagnostics.'},
      \   {'name': 'lspkit_echo', 'type': 'bool', 'default': 1,
      \    'description': 'Show the message of the diagnostic of the cursor line.'},
      \   {'name': 'lspkit_lint_on_change', 'type': 'bool', 'default': 1,
      \    'description': 'Run the linters as the text changes (0: when the file is opened and written).'},
      \   {'name': 'lspkit_format_on_save', 'type': 'bool', 'default': 0,
      \    'description': 'Format the file with its language server before writing it.'},
      \ ]}

let &cpo = s:save_cpo
unlet s:save_cpo
