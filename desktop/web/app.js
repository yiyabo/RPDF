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
import { load, save, forget, call, native, loadExamples, libraryBook } from './store.js';

import {
  groupTree,
  shelfSections,
  ensurePath,
  sameName,
  moveChildrenUp,
  droppedFiles,
  selectedFiles,
} from './folders.js';

const home = $('#library');
const collapsed = new Set();
let summary = null;
const collapsedSections = new Set();
let library,
  reader,
  ai,
  scope = 'all',
  query = '',
  busy = false,
  requested = false,
  dragID = '';
// Install the reader's global handlers only once, even for overlapping opens.
let activating;
let initialized = false;
function activateReader() {
  return (activating ??= Promise.all([import('./reader.js'), import('./assistant.js')])
    .then(([{ Reader }, { Assistant }]) => {
      ai = new Assistant(library, write);
      reader = new Reader(library, write, ai, drawHome, bookMenu);
      ai.reader = reader;
    })
    .catch((err) => {
      activating = null;
      throw err;
    }));
}
const settings = () =>
  activateReader()
    .then(() => ai.settings())
    .catch(problem);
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
      reader?.localize();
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
      if (
        !book &&
        library.groups.some((g) => g !== item && g.parent === item?.parent && sameName(g.name, name))
      )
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
      reader?.title();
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
        t(
          '子分组会上移一级，文档和标注都会保留。',
          'Subgroups move up one level. Documents and annotations are kept.',
        ),
        async () => {
          for (const b of library.books) b.groups = b.groups.filter((id) => id !== g.id);
          moveChildrenUp(library.groups, g);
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
  const tree = groupTree(library.groups);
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
      .map((g) => option(g.id, book.groups.includes(g.id) ? 'Check' : 'Folder', tree.label(g.id)))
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
    else if (act === 'export')
      activateReader()
        .then(() => reader.export(book))
        .catch(problem);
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
      if (books.includes(reader?.book)) reader?.home();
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
        await ai?.full?.forget(book.id);
        ai?.forget(book.id);
        await forget(book.id);
      }
    },
  );
}
function open(book, initialPassword) {
  if (!book) return;
  activateReader()
    .then(() => reader.open(book, initialPassword))
    .then(write)
    .catch((e) => {
      if (e.message !== 'Cancelled') problem(e);
    });
}
function nav(id, label, symbol, num, color, depth = 0, branch = false, path = label) {
  const disclosure = branch
    ? '<button class="disclosure" data-act="collapse" aria-expanded="' +
      !collapsed.has(id) +
      '" aria-label="' +
      esc(t('展开或折叠 ', 'Expand or collapse ') + label) +
      '">' +
      icon(collapsed.has(id) ? 'ChevronRight' : 'ChevronDown') +
      '</button>'
    : '';
  return (
    '<div data-scope="' +
    id +
    '" class="folder ' +
    (id === scope ? 'active' : '') +
    '" style="--depth:' +
    Math.min(depth, 5) +
    '" title="' +
    esc(path) +
    '">' +
    disclosure +
    '<button class="row" ' +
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
function card(b, tree) {
  const membership = b.groups.find((id) => tree.contains(scope, id)) ?? b.groups[0];
  const meta = [
    count(b.pages, '页', 'page'),
    group(membership)?.name,
    b.marks.length && count(b.marks.length, '条标注', 'annotation'),
  ].filter(Boolean);
  return (
    '<article class="book" tabindex="0" role="button" data-id="' +
    b.id +
    '" draggable="true" title="' +
    esc(b.title) +
    '"><div class="cover">' +
    (b.cover ? '<img draggable="false" alt="" decoding="async" hidden>' : icon('Lock')) +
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
function filtered(tree) {
  let books = library.books.filter(
    (b) =>
      (scope === 'all' ||
        (scope === 'starred' ? b.star : b.groups.some((id) => tree.contains(scope, id)))) &&
      b.title.toLowerCase().includes(query.trim().toLowerCase()),
  );
  if (library.byName) books.sort((a, b) => a.title.localeCompare(b.title));
  return books;
}
// Avoid embedding every base64 cover in the HTML. Keep a small scroll margin.
let covers;
function mountCovers(books) {
  covers?.disconnect();
  const sources = new Map(books.map((book) => [book.id, book.cover]));
  covers = new IntersectionObserver(
    (entries, observer) => {
      if (observer !== covers) return;
      for (const { target: container, isIntersecting } of entries) {
        const target = container.querySelector('img');
        if (!target) continue;
        if (isIntersecting) {
          const data = sources.get(target.closest('.book').dataset.id);
          if (data && target.getAttribute('src') !== data) target.src = data;
          target.hidden = false;
        } else {
          target.hidden = true;
          target.removeAttribute('src');
        }
      }
    },
    { root: $('#shelf'), rootMargin: '420px 0px' },
  );
  for (const el of $$('#books .cover')) covers.observe(el);
}
function renderShelf() {
  const tree = groupTree(library.groups),
    books = filtered(tree),
    sections = shelfSections(library.groups, books, scope),
    b = current();
  $('#total').textContent = books.length;
  $('#resume').hidden = !b || scope !== 'all' || !!query;
  $('#books').innerHTML = sections.length
    ? sections.map((section) => sectionMarkup(section, tree)).join('')
    : '<div class="noBooks">' +
      icon('Library') +
      '<p>' +
      (query
        ? t('没有匹配的文档', 'No matching documents')
        : scope === 'starred'
          ? t('右键文档可添加星标', 'Right-click a document to star it')
          : t('拖入 PDF 或文件夹，按原目录整理', 'Drop PDFs or folders here to keep their structure')) +
      '</p></div>';
  mountCovers(books);
}

function sectionMarkup(section, tree) {
  const isCollapsed = collapsedSections.has(section.id);
  return (
    '<section class="bookSection" data-section="' +
    esc(section.id) +
    '">' +
    '<div class="sectionHeading" data-scope="' +
    esc(section.folder?.id || '') +
    '">' +
    '<button class="sectionDisclosure" data-act="collapse-section" aria-expanded="' +
    !isCollapsed +
    '">' +
    icon(isCollapsed ? 'ChevronRight' : 'ChevronDown') +
    '</button><div class="sectionFolderIcon">' +
    icon(section.folder ? 'Folder' : 'Library') +
    '</div><div class="sectionHeadingText"><b>' +
    esc(section.title) +
    '</b>' +
    (section.path && section.path !== section.title ? '<small>' + esc(section.path) + '</small>' : '') +
    '</div><span>' +
    section.books.length +
    '</span></div>' +
    '<div class="sectionBooks ' +
    (library.list ? 'rows' : 'tiles') +
    (isCollapsed ? ' collapsed' : '') +
    '">' +
    (isCollapsed ? '' : section.books.map((book) => card(book, tree)).join('')) +
    '</div></section>'
  );
}
const heroResize = new ResizeObserver((entries) => {
  for (const { target, contentRect } of entries) if (contentRect.width > 0) hills(target);
});
function importReport() {
  if (!summary) return '';
  const { added, reused, created, failed } = summary;
  const line =
    added + reused === 0 && !failed.length
      ? t('文件夹中没有 PDF', 'No PDFs in this folder')
      : t(
          '新增 ' + added + ' 篇　·　重复 ' + reused + ' 次　·　新建 ' + created + ' 个分组',
          added +
            (added === 1 ? ' new PDF · ' : ' new PDFs · ') +
            reused +
            (reused === 1 ? ' duplicate · ' : ' duplicates · ') +
            created +
            (created === 1 ? ' new group' : ' new groups'),
        );
  const errors = failed.length
    ? '<details><summary>' +
      t(failed.length + ' 项未导入', failed.length + ' skipped') +
      '</summary><div>' +
      failed.map(esc).join('<br>') +
      '</div></details>'
    : '';
  return (
    '<aside class="import-report" role="status">' +
    icon(failed.length ? 'FileSearch' : 'Check') +
    '<div>' +
    line +
    errors +
    '</div>' +
    tool('dismiss-import', 'X', t('关闭', 'Dismiss')) +
    '</aside>'
  );
}
function drawHome() {
  const tree = groupTree(library.groups, library.books, collapsed);
  const navScroll = $('#library nav')?.scrollTop || 0;
  const b = current(),
    all = t('全部文档', 'All Documents'),
    starred = t('星标文档', 'Starred');
  const name = tree.label(scope) || (scope === 'starred' ? starred : all);
  const top = $('#shelf')?.scrollTop || 0;
  const libraryWidth = Math.min(420, Math.max(180, Number(library.libraryWidth) || 222));
  library.libraryWidth = libraryWidth;
  home.innerHTML =
    '<aside class="libraryRail" style="--library-width:' +
    libraryWidth +
    'px"><div class="brand"><img src="icon.png" alt="">RPDF</div><nav>' +
    nav('all', all, 'Library', library.books.length) +
    nav('starred', starred, 'Star', library.books.filter((x) => x.star).length) +
    '<hr><div class="sectionTitle">' +
    t('分组', 'Groups') +
    tool('newGroup', 'Plus', t('新建分组', 'New group')) +
    '</div>' +
    tree.visible
      .map(({ group: g, depth, branch }) =>
        nav(
          g.id,
          g.name,
          'Folder',
          tree.counts.get(g.id) || 0,
          shades[g.color],
          depth,
          branch,
          tree.label(g.id),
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
    '<i></i><small>Ctrl+,</small></button></div></aside><div id="library-grip" title="' +
    esc(t('拖动调整文库栏宽度', 'Drag to resize library sidebar')) +
    '"></div>' +
    '<section id="shelf"><header><h1>' +
    esc(name) +
    '</h1><span id="total"></span><i></i><label class="search">' +
    icon('Search') +
    '<input id="query" placeholder="' +
    t('搜索文库', 'Search library') +
    '" value="' +
    esc(query) +
    '"><small>Ctrl K</small></label>' +
    tool('import-folder', 'FolderPlus', t('导入文件夹  Ctrl+Shift+O', 'Import folder  Ctrl+Shift+O')) +
    '<button class="primary" data-act="import">' +
    icon('Plus') +
    t('导入 PDF', 'Import PDF') +
    '</button></header>' +
    importReport() +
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
  const grip = $('#library-grip');
  let startX = 0;
  let startWidth = libraryWidth;
  grip?.addEventListener('pointerdown', (e) => {
    startX = e.clientX;
    startWidth = library.libraryWidth;
    grip.setPointerCapture(e.pointerId);
    grip.classList.add('dragging');
    e.preventDefault();
  });
  grip?.addEventListener('pointermove', (e) => {
    if (!grip.hasPointerCapture(e.pointerId)) return;
    library.libraryWidth = Math.min(420, Math.max(180, startWidth + e.clientX - startX));
    home.querySelector('.libraryRail').style.setProperty('--library-width', library.libraryWidth + 'px');
  });
  grip?.addEventListener('pointerup', (e) => {
    if (!grip.hasPointerCapture(e.pointerId)) return;
    grip.releasePointerCapture(e.pointerId);
    grip.classList.remove('dragging');
    write();
  });
  grip?.addEventListener('pointercancel', (e) => {
    if (grip.hasPointerCapture(e.pointerId)) grip.releasePointerCapture(e.pointerId);
    grip.classList.remove('dragging');
  });
  heroResize.disconnect();
  heroResize.observe($('#resume canvas'));
  renderShelf();
  $('#shelf').scrollTop = top;
  $('#library nav').scrollTop = navScroll;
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
    if (b?.dataset.act === 'collapse-section') {
      const sectionID = e.target.closest('[data-section]')?.dataset.section;
      if (sectionID) {
        if (collapsedSections.has(sectionID)) collapsedSections.delete(sectionID);
        else collapsedSections.add(sectionID);
        renderShelf();
      }
      return;
    }
    if (b?.dataset.act === 'collapse') {
      if (collapsed.has(id)) collapsed.delete(id);
      else {
        collapsed.add(id);
        if (groupTree(library.groups).contains(id, scope)) {
          scope = id;
          query = '';
        }
      }
      drawHome();
      return;
    }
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
      return settings();
    case 'newGroup':
      return nameForm(null, 'group');
    case 'dismiss-import':
      summary = null;
      $('.import-report')?.remove();
      return;
    case 'import-folder':
      return $('#folders').click();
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
  if (!busy && !$('dialog[open]')) importFiles(droppedFiles(e.dataTransfer), id);
});
document.addEventListener('pointerdown', (e) => {
  if (!e.target.closest('#popup')) $('#popup').hidden = true;
});
window.addEventListener('blur', () => ($('#popup').hidden = true));
window.addEventListener('resize', () => ($('#popup').hidden = true));
document.addEventListener('keydown', (e) => {
  if (!initialized || $('dialog[open]')) return;
  if (e.key === 'Escape' && !$('#popup').hidden) {
    $('#popup').hidden = true;
    return;
  }
  const k = e.key.toLowerCase();
  if (e.ctrlKey || e.metaKey) {
    const always = {
      o: () => $(e.shiftKey ? '#folders' : '#files').click(),
      ',': settings,
      k: () => {
        reader?.home();
        $('#query').focus();
      },
      b: () => (home.hidden ? reader.home() : open(current())),
    };
    if (e.shiftKey && k === 'n') {
      e.preventDefault();
      reader?.home();
      nameForm(null, 'group');
      return;
    }
    if (Object.hasOwn(always, k)) {
      e.preventDefault();
      always[k]();
      return;
    }
  }
  if (home.hidden) reader?.key(e);
});

async function importFiles(input, folder = scope) {
  if (!library || busy) return;
  busy = true;
  try {
    toast(t('正在整理文档…', 'Organizing documents…'), 30000);
    const { items, directory, failed } = Array.isArray(input) ? selectedFiles(input) : await input;
    const { importBook } = await import('./document.js');
    const results = [];
    let processed = 0;
    let firstPassword;
    for (const { file, path } of items) {
      try {
        const bytes = new Uint8Array(await file.arrayBuffer());
        const added = await importBook(bytes, file.name.replace(/\.pdf$/i, ''), async (wrong) => {
          await activateReader();
          const pass = await reader.password(wrong);
          if (!results.length) firstPassword = pass;
          return pass;
        });
        results.push({ added, path });
      } catch (e) {
        if (directory || e.message !== 'Cancelled') failed.push([...path, file.name].join('/'));
      }
      processed++;
      if (items.length > 5 && (processed === 1 || processed % 5 === 0))
        toast(t('正在导入 ', 'Importing ') + processed + ' / ' + items.length, 30000);
    }
    $('#toast').hidden = true;
    const oldGroups = library.groups.slice(),
      oldBooks = library.books.slice();
    const prior = new Map(),
      books = new Map(oldBooks.map((book) => [book.id, book]));
    const roots = new Set(),
      fresh = [];
    for (const { added, path } of results) {
      let book = books.get(added.id);
      if (!book) {
        book = added;
        books.set(book.id, book);
        fresh.push(book);
      } else if (!prior.has(book))
        prior.set(book, { groups: [...book.groups], star: book.star, sample: book.sample });
      if (book.sample && directory) book.sample = false;
      let destination = folder;
      if (path.length) {
        const { root, leaf } = ensurePath(library.groups, path, (name, parent) => ({
          id: uid(),
          name,
          parent,
          color: group(parent)?.color ?? library.groups.length % shades.length,
        }));
        roots.add(root);
        destination = leaf;
      }
      if (group(destination) && !book.groups.includes(destination)) book.groups.push(destination);
      if (!path.length && folder === 'starred') book.star = true;
    }
    library.books = fresh.concat(oldBooks);
    if (results.length) {
      try {
        await write();
      } catch (e) {
        library.books = oldBooks;
        library.groups = oldGroups;
        for (const [book, values] of prior) Object.assign(book, values);
        throw e;
      }
    }
    if (directory) {
      summary = {
        added: fresh.length,
        reused: results.length - fresh.length,
        created: library.groups.length - oldGroups.length,
        failed,
      };
      for (const root of roots) collapsed.delete(root);
      scope = roots.size === 1 && results.every((r) => r.path.length) ? [...roots][0] : 'all';
      query = '';
      reader?.home();
      drawHome();
      $('#shelf').scrollTop = 0;
      $('#library .active')?.scrollIntoView({ block: 'nearest' });
    } else {
      if (results.length) {
        summary = null;
        query = '';
        scope = folder || 'all';
        drawHome();
        open(books.get(results[0].added.id), firstPassword);
      }
      if (failed.length) toast(t('无法导入 ', 'Unable to import ') + failed.join(', '), 4500);
    }
  } catch (e) {
    problem(e);
  } finally {
    busy = false;
    if (requested) receivePDFs();
  }
}
$('#folders').onchange = (e) => {
  const files = [...e.target.files];
  if (files.length) importFiles(selectedFiles(files, true));
  e.target.value = '';
};
$('#files').onchange = (e) => {
  importFiles([...e.target.files]);
  e.target.value = '';
};
async function receivePDFs() {
  if (!native) return;
  requested = true;
  if (!initialized || busy || $('dialog[open]')) return;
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
    const examples = await loadExamples();
    for (const [file, title, g] of [
      ['Hills', t('山的另一种时间', 'Another Measure of Time'), 1],
      ['Space', t('留白与阅读节奏', 'White Space and Reading'), 0],
      ['Sea', t('潮汐来信', 'Letters from the Shore'), 1],
    ]) {
      const item = examples[file];
      const book = libraryBook(item.sha256, title, item.pages, item.cover);
      book.sample = true;
      book.groups = [library.groups[g].id];
      library.books.push(book);
    }
    library.current = library.books[0].id;
    await write();
  }
  initLang(library.language);
  $('#drop span').textContent = t('放开以导入 PDF 或文件夹', 'Drop to import PDFs or folders');
  drawHome();
  initialized = true;
  await receivePDFs();
  if (__CHECK__) {
    if (
      window.renderMathText ||
      reader ||
      performance
        .getEntriesByType('resource')
        .some((r) => /\/(pdf(\.worker)?|math|markdown-it|katex\.min)\.js$/.test(r.name))
    )
      throw Error('Unexpected eager reader assets');
    await activateReader();
    const { smoke } = await import('./smoke.js');
    await smoke({ library, reader, ai, open, write, importFiles, drawHome, initLang });
  }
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
