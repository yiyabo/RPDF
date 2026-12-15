import {
  $,
  $$,
  esc,
  t,
  locale,
  icon,
  tool,
  option,
  swatches,
  shades,
  hills,
  uid,
  count,
  menu,
  modal,
  confirmAction,
  toast,
  problem,
} from './ui.js';
import { load, save, readPDF, forget, call, native } from './store.js';
import { parse, importBook } from './document.js';
import { Reader } from './reader.js';
import { Assistant } from './assistant.js';

const home = $('#library');
let library,
  reader,
  ai,
  scope = 'all',
  query = '',
  busy = false,
  requested = false,
  dragID = '';
const current = () => library.books.find((b) => b.id === library.current);
const group = (id) => library.groups.find((g) => g.id === id);
function write() {
  return save(library).catch((e) => {
    problem(e);
    throw e;
  });
}
function initLang(value) {
  library.language = value;
  locale(value);
  document.title = 'RPDF';
}
function langMenu(target) {
  const choices = { system: t('跟随系统', 'System'), zh: '简体中文', en: 'English' };
  menu(
    target,
    Object.entries(choices)
      .map(([key, name]) => option(key, library.language === key ? 'Check' : 'Globe', name))
      .join(''),
    (key) => {
      initLang(key);
      write();
      drawHome();
      reader.localize();
    },
  );
}
function nameForm(item, kind, assign) {
  const book = kind === 'book';
  const old = book ? item.title : item?.name || '';
  let shade = item?.color ?? library.groups.length % shades.length;
  modal(
    book
      ? t('重命名文档', 'Rename document')
      : item
        ? t('编辑分组', 'Edit group')
        : t('新建分组', 'New group'),
    '<input id="name" name="title" maxlength="180" required autofocus value="' +
      esc(old) +
      '" placeholder="' +
      (book ? t('文档名称', 'Document name') : t('分组名称', 'Group name')) +
      '">' +
      (book ? '' : '<div class="swatches">' + swatches(shade, shades) + '</div>'),
    t('保存', 'Save'),
    async (form) => {
      const name = form.get('title').trim();
      if (!name) throw Error(t('名称不能为空。', 'Enter a name.'));
      if (!book && library.groups.some((g) => g !== item && g.name === name))
        throw Error(t('已有同名分组。', 'This group already exists.'));
      if (book) item.title = name;
      else if (item) Object.assign(item, { name, color: shade });
      else {
        const id = uid();
        library.groups.push({ id, name, color: shade });
        if (assign) assign.groups.push(id);
        scope = id;
        query = '';
      }
      await write();
      drawHome();
      reader.title();
    },
    (f) => {
      const dots = f.querySelector('.swatches');
      if (dots)
        dots.onclick = (e) => {
          const n = e.target.closest('[data-color]');
          if (n) {
            shade = +n.dataset.color;
            dots.querySelectorAll('button').forEach((b) => b.classList.toggle('on', b === n));
          }
        };
    },
  );
  $('#name').select();
}
function toggleGroup(book, id, on) {
  const groups = new Set(book.groups);
  if (on === true || !groups.has(id)) groups.add(id);
  else groups.delete(id);
  book.groups = Array.from(groups);
  write();
  drawHome();
}
function groupMenu(target, g) {
  menu(
    target,
    option('edit', 'Pencil', t('编辑分组', 'Edit group')) +
      option('remove', 'Trash2', t('删除分组', 'Delete group')),
    (act) => {
      if (act === 'edit') return nameForm(g, 'group');
      confirmAction(
        t('删除分组', 'Delete group') + ' “' + g.name + '”',
        t('组内文档会保留在「全部文档」中。', 'Your documents will remain in All Documents.'),
        async () => {
          for (const b of library.books) b.groups = b.groups.filter((id) => id !== g.id);
          library.groups = library.groups.filter((x) => x !== g);
          if (scope === g.id) scope = 'all';
          await write();
          drawHome();
        },
      );
    },
  );
}
function bookMenu(target, book) {
  const html =
    option(
      'star',
      book.star ? 'StarOff' : 'Star',
      book.star ? t('取消星标', 'Unstar') : t('添加星标', 'Star'),
    ) +
    option('rename', 'Pencil', t('重命名', 'Rename')) +
    option('export', 'Download', t('导出含标注的 PDF', 'Export annotated PDF')) +
    '<hr><small>' +
    t('添加到分组', 'Groups') +
    '</small>' +
    library.groups
      .map((g) => option(g.id, book.groups.includes(g.id) ? 'Check' : 'Folder', g.name))
      .join('') +
    option('add', 'FolderPlus', t('新建分组…', 'New group…')) +
    '<hr>' +
    option('remove', 'Trash2', t('从文库移除…', 'Remove from library…'));
  menu(target, html, (act) => {
    if (act === 'star') {
      book.star = !book.star;
      write();
      drawHome();
    } else if (act === 'rename') nameForm(book, 'book');
    else if (act === 'add') nameForm(null, 'group', book);
    else if (act === 'export') reader.export(book);
    else if (act === 'remove') removeBooks([book]);
    else toggleGroup(book, act);
  });
}
function removeBooks(books) {
  confirmAction(
    books.length === 1
      ? t('移除', 'Remove') + ' “' + books[0].title + '”'
      : t('移除示例文档？', 'Remove samples?'),
    t(
      '文库副本和相关标注将一起移除，原始 PDF 不受影响。',
      'Removes the local copies and their annotations. Original files stay unchanged.',
    ),
    async () => {
      if (books.includes(reader.book)) reader.home();
      const old = library.books,
        active = library.current;
      library.books = old.filter((b) => !books.includes(b));
      if (!current()) library.current = library.books[0]?.id;
      try {
        await write();
      } catch (e) {
        library.books = old;
        library.current = active;
        drawHome();
        throw e;
      }
      drawHome();
      for (const book of books) {
        await ai.full.forget(book.id);
        ai.forget(book.id);
        await forget(book.id);
      }
    },
  );
}
function open(book, initialPassword) {
  if (!book) return;
  reader
    .open(book, initialPassword)
    .then(write)
    .catch((e) => {
      if (e.message !== 'Cancelled') problem(e);
    });
}
function nav(id, label, symbol, num, color) {
  return (
    '<div data-scope="' +
    id +
    '" class="folder ' +
    (id === scope ? 'active' : '') +
    '"><button class="row" ' +
    (color ? 'style="--folder:' + color + '"' : '') +
    '>' +
    icon(symbol) +
    '<span>' +
    esc(label) +
    '</span><small>' +
    num +
    '</small></button>' +
    (color ? tool('manage', 'Ellipsis', t('编辑分组', 'Group options')) : '') +
    '</div>'
  );
}
function card(b) {
  const meta = [
    count(b.pages, '页', 'page'),
    group(b.groups[0])?.name,
    b.marks.length && count(b.marks.length, '条标注', 'annotation'),
  ].filter(Boolean);
  return (
    '<article class="book" tabindex="0" role="button" data-id="' +
    b.id +
    '" draggable="true" title="' +
    esc(b.title) +
    '"><div class="cover">' +
    (b.cover ? '<img draggable="false" alt="" src="' + esc(b.cover) + '">' : icon('Lock')) +
    '</div>' +
    '<div class="caption"><div class="bookTitle">' +
    (b.star ? icon('Star') : '') +
    '<b>' +
    esc(b.title) +
    '</b>' +
    tool('manage', 'Ellipsis', t('管理文档', 'Document options')) +
    '</div>' +
    '<small>' +
    esc(meta.join(' · ')) +
    '</small></div></article>'
  );
}
function filtered() {
  let books = library.books.filter(
    (b) =>
      (scope === 'all' || (scope === 'starred' ? b.star : b.groups.includes(scope))) &&
      b.title.toLowerCase().includes(query.trim().toLowerCase()),
  );
  if (library.byName) books.sort((a, b) => a.title.localeCompare(b.title));
  return books;
}
function renderShelf() {
  const books = filtered(),
    b = current();
  $('#total').textContent = books.length;
  $('#resume').hidden = !b || scope !== 'all' || !!query;
  $('#books').innerHTML = books.length
    ? books.map(card).join('')
    : '<div class="noBooks">' +
      icon('Library') +
      '<p>' +
      (query
        ? t('没有匹配的文档', 'No matching documents')
        : scope === 'starred'
          ? t('右键文档可添加星标', 'Right-click a document to star it')
          : t('拖入 PDF，或按 Ctrl+O 导入', 'Drop PDFs here or press Ctrl+O to import')) +
      '</p></div>';
}
const heroResize = new ResizeObserver((entries) => {
  for (const { target, contentRect } of entries) if (contentRect.width > 0) hills(target);
});
function drawHome() {
  const b = current(),
    all = t('全部文档', 'All Documents'),
    starred = t('星标文档', 'Starred');
  const name = group(scope)?.name || (scope === 'starred' ? starred : all);
  const top = $('#shelf')?.scrollTop || 0;
  home.innerHTML =
    '<aside class="libraryRail"><div class="brand"><img src="icon.png" alt="">RPDF</div><nav>' +
    nav('all', all, 'Library', library.books.length) +
    nav('starred', starred, 'Star', library.books.filter((x) => x.star).length) +
    '<hr><div class="sectionTitle">' +
    t('分组', 'Groups') +
    tool('newGroup', 'Plus', t('新建分组', 'New group')) +
    '</div>' +
    library.groups
      .map((g) =>
        nav(
          g.id,
          g.name,
          'Folder',
          library.books.filter((x) => x.groups.includes(g.id)).length,
          shades[g.color],
        ),
      )
      .join('') +
    '</nav><div class="railBottom"><button data-act="lang">' +
    icon('Globe') +
    t('语言', 'Language') +
    '<i></i><small>' +
    { system: t('跟随系统', 'System'), zh: '中文', en: 'EN' }[library.language] +
    '</small>' +
    icon('ChevronsUpDown') +
    '</button>' +
    '<button data-act="settings">' +
    icon('SlidersHorizontal') +
    t('AI 模型设置', 'AI Settings') +
    '<i></i><small>Ctrl+,</small></button></div></aside>' +
    '<section id="shelf"><header><h1>' +
    esc(name) +
    '</h1><span id="total"></span><i></i><label class="search">' +
    icon('Search') +
    '<input id="query" placeholder="' +
    t('搜索文库', 'Search library') +
    '" value="' +
    esc(query) +
    '"><small>Ctrl K</small></label>' +
    '<button class="primary" data-act="import">' +
    icon('Plus') +
    t('导入 PDF', 'Import PDF') +
    '</button></header>' +
    '<button id="resume" data-act="resume"><canvas></canvas>' +
    (b
      ? '<div><span>' +
        icon('BookOpen') +
        t('继续阅读', 'Continue reading') +
        '</span><strong>' +
        esc(b.title) +
        '</strong><small>' +
        t('第 ' + b.page + ' / ' + b.pages + ' 页', 'Page ' + b.page + ' of ' + b.pages) +
        '　·　' +
        count(b.marks.length, '条标注', 'annotation') +
        '</small><b>' +
        t('接着读', 'Resume') +
        icon('ArrowRight') +
        '</b></div>'
      : '') +
    '</button>' +
    '<div class="shelfTools"><button data-act="sort">' +
    (library.byName ? t('按名称', 'By name') : t('最近导入', 'Recently added')) +
    icon('ChevronDown') +
    '</button><i></i>' +
    tool('grid', 'Grid2X2', t('网格', 'Grid'), !library.list) +
    tool('list', 'List', t('列表', 'List'), !!library.list) +
    tool('more', 'Ellipsis', t('更多', 'More')) +
    '</div>' +
    '<div id="books" class="' +
    (library.list ? 'rows' : 'tiles') +
    '"></div></section>';
  heroResize.disconnect();
  heroResize.observe($('#resume canvas'));
  renderShelf();
  $('#shelf').scrollTop = top;
  $('#query').oninput = (e) => {
    query = e.target.value;
    renderShelf();
  };
  $('#query').onkeydown = (e) => {
    if (e.key === 'Escape') {
      query = '';
      e.target.value = '';
      renderShelf();
    }
  };
}
home.onclick = (e) => {
  const b = e.target.closest('[data-act]'),
    region = e.target.closest('[data-scope]'),
    tile = e.target.closest('[data-id]');
  if (region) {
    const id = region.dataset.scope;
    if (b) return groupMenu(b, group(id));
    scope = id;
    query = '';
    drawHome();
    $('#shelf').scrollTop = 0;
    return;
  }
  if (tile) {
    const book = library.books.find((x) => x.id === tile.dataset.id);
    if (b) bookMenu(b, book);
    else open(book);
    return;
  }
  if (!b) return;
  switch (b.dataset.act) {
    case 'lang':
      return langMenu(b);
    case 'settings':
      return ai.settings();
    case 'newGroup':
      return nameForm(null, 'group');
    case 'import':
      return $('#files').click();
    case 'resume':
      return open(current());
    case 'sort':
      return menu(
        b,
        option('recent', 'ArrowUpDown', t('最近导入', 'Recently added')) +
          option('name', 'List', t('按名称', 'By name')),
        (x) => {
          library.byName = x === 'name';
          write();
          drawHome();
        },
      );
    case 'grid':
    case 'list':
      library.list = b.dataset.act === 'list';
      write();
      drawHome();
      break;
    case 'more':
      return menu(
        b,
        option('new', 'FolderPlus', t('新建分组…', 'New group…')) +
          (library.books.some((b) => b.sample)
            ? option('samples', 'Trash2', t('移除示例文档…', 'Remove samples…'))
            : ''),
        (x) =>
          x === 'samples' ? removeBooks(library.books.filter((b) => b.sample)) : nameForm(null, 'group'),
      );
  }
};
home.oncontextmenu = (e) => {
  const tile = e.target.closest('[data-id]'),
    folder = group(e.target.closest('[data-scope]')?.dataset.scope);
  if (tile || folder) e.preventDefault();
  if (tile)
    bookMenu(
      e,
      library.books.find((x) => x.id === tile.dataset.id),
    );
  if (folder) groupMenu(e, folder);
};
home.ondragstart = (e) => {
  dragID = e.target.closest('[data-id]')?.dataset.id || '';
  e.dataTransfer.setData('text/plain', dragID);
};
home.ondragend = () => {
  dragID = '';
  $$('.target').forEach((x) => x.classList.remove('target'));
};
home.onkeydown = (e) => {
  if (e.key === 'Enter' && e.target.matches('article')) e.target.click();
};
document.addEventListener('dragover', (e) => {
  e.preventDefault();
  const folder = e.target.closest('[data-scope]');
  $$('.target').forEach((x) => {
    if (x !== folder) x.classList.remove('target');
  });
  if (folder) folder.classList.add('target');
  if (!dragID) $('#drop').hidden = false;
});
document.addEventListener('dragleave', (e) => {
  if (!e.relatedTarget) $('#drop').hidden = true;
});
document.addEventListener('drop', (e) => {
  e.preventDefault();
  $('#drop').hidden = true;
  $$('.target').forEach((x) => x.classList.remove('target'));
  const id = e.target.closest('[data-scope]')?.dataset.scope;
  if (dragID) {
    const b = library.books.find((b) => b.id === dragID);
    if (b && group(id)) toggleGroup(b, id, true);
    if (b && id === 'starred') {
      b.star = true;
      write();
      drawHome();
    }
    dragID = '';
    return;
  }
  if (!$('dialog[open]')) importFiles([...e.dataTransfer.files], id);
});
document.addEventListener('pointerdown', (e) => {
  if (!e.target.closest('#popup')) $('#popup').hidden = true;
});
window.addEventListener('blur', () => ($('#popup').hidden = true));
window.addEventListener('resize', () => ($('#popup').hidden = true));
document.addEventListener('keydown', (e) => {
  if (!reader || $('dialog[open]')) return;
  if (e.key === 'Escape' && !$('#popup').hidden) {
    $('#popup').hidden = true;
    return;
  }
  const k = e.key.toLowerCase();
  if (e.ctrlKey || e.metaKey) {
    const always = {
      o: () => $('#files').click(),
      ',': () => ai.settings(),
      k: () => {
        reader.home();
        $('#query').focus();
      },
      b: () => (home.hidden ? reader.home() : open(current())),
    };
    if (e.shiftKey && k === 'n') {
      e.preventDefault();
      reader.home();
      nameForm(null, 'group');
      return;
    }
    if (Object.hasOwn(always, k)) {
      e.preventDefault();
      always[k]();
      return;
    }
  }
  if (home.hidden) reader.key(e);
});

async function importFiles(files, folder = scope) {
  if (!library || busy || !files.length) return;
  busy = true;
  let first = null,
    firstPassword;
  const failed = [];
  try {
    toast(t('正在导入 PDF…', 'Importing PDFs…'), 30000);
    for (const file of files) {
      try {
        if (!/\.pdf$/i.test(file.name)) throw Error('PDF only');
        const bytes = new Uint8Array(await file.arrayBuffer());
        const added = await importBook(bytes, file.name.replace(/\.pdf$/i, ''), async (wrong) => {
          const pass = await reader.password(wrong);
          if (!first) firstPassword = pass;
          return pass;
        });
        let b = library.books.find((b) => b.id === added.id);
        if (!b) {
          b = added;
          library.books.unshift(b);
        }
        if (group(folder) && !b.groups.includes(folder)) b.groups.push(folder);
        if (folder === 'starred') b.star = true;
        first ??= b;
      } catch (e) {
        if (e.message !== 'Cancelled') failed.push(file.name);
      }
    }
    $('#toast').hidden = true;
    if (first) {
      await write();
      query = '';
      scope = folder || 'all';
      drawHome();
      open(first, firstPassword);
    }
    if (failed.length) toast(t('无法导入 ', 'Unable to import ') + failed.join(', '), 4500);
  } catch (e) {
    problem(e);
  } finally {
    busy = false;
    if (requested) receivePDFs();
  }
}
$('#files').onchange = (e) => {
  importFiles([...e.target.files]);
  e.target.value = '';
};
async function receivePDFs() {
  if (!native) return;
  requested = true;
  if (!reader || busy || $('dialog[open]')) return;
  requested = false;
  const files = [];
  for (let name; (name = await call('pending_name')); ) {
    try {
      const data = await call('pending_pdf');
      files.push({ name, arrayBuffer: async () => data });
    } catch (e) {
      problem(e);
    }
  }
  if (files.length) await importFiles(files, 'all');
}
window.receivePDFs = receivePDFs;
document.querySelectorAll('dialog').forEach((el) =>
  el.addEventListener('close', () => {
    if (requested) receivePDFs();
  }),
);
async function startup() {
  library = await load();
  if (!library) {
    library = {
      version: 1,
      language: 'system',
      groups: [],
      books: [],
      current: null,
      left: true,
      right: true,
      panel: 'chat',
      config: { vendor: 'DeepSeek', profiles: {}, lang: '简体中文', auto: false },
    };
    initLang('system');
    library.groups = [
      { id: uid(), name: t('论文', 'Papers'), color: 0 },
      { id: uid(), name: t('随笔', 'Essays'), color: 1 },
    ];
    for (const [file, title, g] of [
      ['Hills', t('山的另一种时间', 'Another Measure of Time'), 1],
      ['Space', t('留白与阅读节奏', 'White Space and Reading'), 0],
      ['Sea', t('潮汐来信', 'Letters from the Shore'), 1],
    ]) {
      const res = await fetch(file + '.pdf');
      const book = await importBook(new Uint8Array(await res.arrayBuffer()), title);
      book.sample = true;
      book.groups = [library.groups[g].id];
      library.books.push(book);
    }
    library.current = library.books[0].id;
    await write();
  }
  initLang(library.language);
  $('#drop span').textContent = t('放开以导入 PDF', 'Drop to import PDFs');
  ai = new Assistant(library, write);
  reader = new Reader(library, write, ai, drawHome, bookMenu);
  ai.reader = reader;
  drawHome();
  await receivePDFs();
  if (__CHECK__)
    await import('./smoke.js').then((m) =>
      m.smoke({ library, reader, ai, open, write, importFiles, drawHome, initLang }),
    );
}
startup().catch((e) => {
  const detail = String(e) + ' ' + String(e.stack || '');
  if (__CHECK__ && native) call('smoke_status', { report: 'FAIL ' + detail });
  home.innerHTML =
    '<section class="boot-error"><h1>RPDF</h1><p>' +
    esc(t('文库加载失败，原有数据已保留。', 'Could not load the library. Existing data is preserved.')) +
    '</p><pre>' +
    esc(detail.slice(0, 400)) +
    '</pre><button class="primary">' +
    t('重试', 'Retry') +
    '</button></section>';
  home.querySelector('button').onclick = () => location.reload();
});
