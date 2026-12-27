let s:suite = themis#suite('robustness')
let s:assert = themis#helper('assert')
let s:start = getcwd()

" Make a vault in a temporary directory and move into it.
function! s:vault(files, ...) abort
  let root = tempname() . get(a:000, 0, '')
  call mkdir(root . '/.obsidian', 'p')
  for [name, lines] in items(a:files)
    call mkdir(fnamemodify(root . '/' . name, ':h'), 'p')
    call writefile(lines, root . '/' . name)
  endfor
  execute 'cd' fnameescape(root)
  let s:root = getcwd()
endfunction

function! s:edit(name) abort
  execute 'edit' fnameescape(s:root . '/' . a:name)
endfunction

" Jump from a new buffer that has only this link.
function! s:jump(link) abort
  enew!
  call setline(1, 'x [[' . a:link . ']] y')
  call cursor(1, 5)
  VimsidianJump
  return expand('%:p')[len(s:root) + 1 :]
endfunction

function! s:suite.before_each() abort
  set nohidden
  let s:path = $PATH
endfunction

function! s:suite.after_each() abort
  let $PATH = s:path
  set hidden& ignorecase& wildignore& errorformat&
  silent! only!
  silent! %bwipeout!
  execute 'cd' fnameescape(s:start)
endfunction

function! s:suite.jump_keeps_unsaved_changes() abort
  for hidden in [0, 1]
    let &hidden = hidden
    call s:vault({'A.md': ['[[B]]'], 'B.md': ['b']})
    call s:edit('A.md')
    call append('$', 'not saved')
    call cursor(1, 3)
    VimsidianJump
    call s:assert.equals(expand('%:t'), 'B.md')
    call s:assert.equals(getbufline('A.md', 1, '$'), ['[[B]]', 'not saved'])
    call s:assert.equals(readfile('A.md'), ['[[B]]'])
    %bwipeout!
  endfor
endfunction

function! s:suite.jump_to_a_note_that_has_unsaved_changes() abort
  set hidden
  call s:vault({'A.md': ['[[B]]'], 'B.md': ['b']})
  call s:edit('B.md')
  call setline(1, 'not saved')
  call s:edit('A.md')
  VimsidianJump
  call s:assert.equals([expand('%:t'), getline(1, '$')], ['B.md', ['not saved']])
endfunction

function! s:suite.jump_inside_this_note_keeps_unsaved_changes() abort
  call s:vault({'A.md': ['x'], 'sub/A.md': ['# H', '']})
  call s:edit('sub/A.md')
  for link in ['[[#H]]', '[[sub/A#H]]']
    call setline(2, link)
    call cursor(2, 3)
    VimsidianJump
    call s:assert.equals(getline(1, '$'), ['# H', link])
    call s:assert.equals(line('.'), 1)
    call s:assert.equals(expand('%:p'), s:root . '/sub/A.md')
    execute "normal! \<C-o>"
    call s:assert.equals(line('.'), 2)
  endfor
endfunction

function! s:suite.new_note_keeps_unsaved_changes() abort
  call s:vault({'A.md': ['[[New]]']})
  call s:edit('A.md')
  call append('$', 'not saved')
  VimsidianNewNote .
  call s:assert.equals(expand('%:t'), 'New.md')
  call s:assert.equals(getbufline('A.md', 1, '$'), ['[[New]]', 'not saved'])
endfunction

function! s:suite.search_words_do_not_run_in_the_shell() abort
  let words = ["';touch pwned;'", '$(touch pwned)', '`touch pwned`', "don't", '-dash', '--files', 'a & b; c', '100%', '"q"', 'back\slash']
  call s:vault({'A.md': words})
  for word in words
    call s:assert.equals(vimsidian#utils#RgNotes(word), [s:root . '/A.md'], word)
    execute 'VimsidianSearchLinks' word
    call s:assert.equals(getqflist()[0].text, word)
  endfor
  call s:assert.equals(filereadable('pwned'), 0)
endfunction

function! s:suite.vault_path_with_special_chars() abort
  for name in [' my vault', " it's (1)", ' $1 `touch pwned` #%&;']
    call s:vault({'A.md': ['[[B]] [[No]]'], 'B.md': ['[[A]]']}, name)
    call s:assert.equals(s:jump('B'), 'B.md', name)
    call s:edit('A.md')
    call s:assert.equals(vimsidian#utils#BrokenLinksInNote(), ['No'])
    call s:assert.equals(vimsidian#command#CompleteNotes(0, 'A'), ['A'])
    VimsidianFindBacklinks
    call s:assert.equals(map(getqflist(), 'bufname(v:val.bufnr)'), ['B.md'])
    call s:assert.equals(glob(s:start . '/pwned') . glob('*pwned*'), '')
  endfor
endfunction

function! s:suite.shell_that_is_not_posix() abort
  let shell = &shell
  set shell=/usr/local/bin/fish
  let escaped = vimsidian#utils#ShellCommand(['rg', 'a\b'])
  let &shell = shell
  call s:assert.equals(escaped, "'rg' 'a\\\\b'")
endfunction

function! s:suite.outside_of_a_vault_the_current_directory_is_used() abort
  call s:vault({'A.md': ['[[B]]'], 'B.md': ['b']})
  call delete('.obsidian', 'd')
  call s:assert.equals(s:jump('B'), 'B.md')
  VimsidianSearchNotes b
  call s:assert.equals(getcwd(), s:root)
endfunction

function! s:suite.special_names_and_wildignore() abort
  set wildignore=*.md
  call s:vault({'A.md': ['[[#Nope]]', '# H'], '[x] {y}.md': ['# In x']})
  call s:edit('A.md')
  call s:assert.equals(vimsidian#utils#LinksInNote(), ['#Nope'])
  call s:assert.equals(vimsidian#utils#InternalLinkHeaders(s:root . '/[x] {y}.md'), ['In x'])
  VimsidianNewNote ./
  call s:assert.equals(expand('%:t'), 'A.md')
endfunction

function! s:suite.links_in_a_new_buffer() abort
  call s:vault({})
  call s:edit('New.md')
  call setline(1, '[[#H]]')
  call s:assert.equals(vimsidian#utils#LinksInNote(), ['#H'])
endfunction
