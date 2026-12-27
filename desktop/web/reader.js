import {
  $,
  $$,
  t,
  esc,
  tool,
  icon,
  option,
  menu,
  swatches,
  palette,
  count,
  pageLabel,
  clamp,
  uid,
  modal,
  confirmAction,
  problem,
  toast,
  copy,
} from './ui.js';
import {
  parse,
  canvasFor,
  thumb,
  exported,
  snapLineEnd,
  selectionInfo,
  makeMark,
  pageText,
} from './document.js';
import { readPDF, saveAs } from './store.js';
import { paintReply } from './richText.js';

const scroll = $('#scroll'),
  paper = $('#paper'),
  rail = $('#pages'),
  selbar = $('#palette'),
  floating = $('#floating');
const position = (el, x, y) => {
  el.style.left = x + 'px';
  el.style.top = y + 'px';
};
const inputTarget = (e) => e.target.closest('input,textarea,select,[contenteditable]');
const fit = (el, w, h) => {
  el.style.width = w + 'px';
  el.style.height = h + 'px';
};

const hasSelection = () => !window.getSelection()?.isCollapsed;
const percent = (v) => v * 100 + '%';

export class Reader {
  constructor(library, save, assistant, renderHome, bookMenu) {
    Object.assign(this, {
      library,
      save,
      ai: assistant,
      renderHome,
      bookMenu,
      gen: 0,
      scale: 1,
      marker: false,
      color: 0,
      pages: [],
      findHits: [],
      findIndex: 0,
      findID: 0,
      focusState: [true, true],
      turn: 0,
      tab: 'chat',
      opening: 0,
    });
    this.password = (wrong) =>
      new Promise((resolve) => {
        modal(
          wrong
            ? t('密码有误，请重试', 'Incorrect password. Try again')
            : t('此文档需要密码', 'Password required'),
          '<input name="password" type="password" autocomplete="off" autofocus required>',
          t('打开', 'Open'),
          (data) => resolve(data.get('password')),
        );
        $('#sheet').addEventListener('close', () => resolve(null), { once: true });
      });
    $('#tools').onclick = (e) => this.action(e);
    $('#rail-tools').onclick = (e) => this.action(e);
    $('#reader').onmousedown = (e) => {
      if (e.target.closest('#palette,#floating')) return;
      if (e.target.closest('button') && !e.target.closest('#panel')) e.preventDefault();
    };
    $('#inking').onclick = () => this.toggleMarker();
    scroll.addEventListener(
      'scroll',
      () => {
        if (this.frame) return;
        this.frame = requestAnimationFrame(() => {
          this.frame = 0;
          if (!this.active || !this.pages.length) return;
          const top = scroll.scrollTop + Math.min(scroll.clientHeight * 0.32, 175);
          let i = this.pages.findIndex((p) => p.top + p.height >= top);
          if (i < 0) i = this.pages.length - 1;
          this.setPage(i + 1);
          this.remember();
          this.follow();
        });
      },
      { passive: true },
    );
    scroll.addEventListener(
      'wheel',
      (e) => {
        if (!e.ctrlKey) return;
        e.preventDefault();
        this.setZoom(this.scale * (e.deltaY > 0 ? 1 / 1.1 : 1.1));
      },
      { passive: false },
    );
    let timer;
    new ResizeObserver(() => {
      clearTimeout(timer);
      timer = setTimeout(() => {
        if (this.active && this.pages.length && scroll.clientWidth && this.width !== scroll.clientWidth)
          this.layout();
      }, 65);
    }).observe(scroll);
    paper.onpointerdown = (e) => {
      if (e.button === 0) {
        this.start = [e.clientX, e.clientY];
        this.dismiss(false);
      }
    };
    document.addEventListener('pointerup', (e) => {
      if (e.button !== 0 || !this.start || !this.active) return;
      const [x, y] = this.start;
      this.start = null;
      const target = this.hit(e);
      setTimeout(() => {
        if (!this.active) return;
        if (hasSelection()) {
          if (Math.hypot(x - e.clientX, y - e.clientY) > 3)
            snapLineEnd(window.getSelection(), e.target, e.clientX, e.clientY);
          this.offer();
        } else if (target && Math.hypot(x - e.clientX, y - e.clientY) < 4) this.edit(target);
      }, 18);
    });
    document.addEventListener('pointercancel', () => {
      this.start = null;
    });
    paper.oncontextmenu = (e) => {
      const m = this.hit(e);
      if (!m) return;
      e.preventDefault();
      this.markMenu(e, m);
    };
    selbar.onmousedown = (e) => e.preventDefault();
    selbar.onclick = (e) => {
      const dot = e.target.closest('[data-color]');
      if (dot) {
        this.color = +dot.dataset.color;
        this.highlight();
        return;
      }
      switch (e.target.closest('[data-act]')?.dataset.act) {
        case 'translate':
          this.translate(false);
          break;
        case 'explain':
          this.ai.explain(this.selection);
          break;
        case 'note':
          this.note();
          break;
        case 'copy':
          copy(this.selection.quote);
          this.dismiss();
      }
    };
    floating.onclick = (e) => {
      const act = e.target.closest('[data-act]')?.dataset.act;
      if (act === 'close') this.dismiss();
      if (act === 'expand') {
        floating.hidden = true;
        this.showTab('translate');
      }
      if (act === 'copy') copy(this.ai.translation?.output || '');
      if (act === 'retry') this.translate(true);
    };
    $('#grip').onpointerdown = (e) => {
      const g = $('#grip');
      g.setPointerCapture(e.pointerId);
      g.onpointermove = (e) => {
        this.library.sideWidth = clamp(
          window.innerWidth - e.clientX,
          300,
          Math.min(window.innerWidth * 0.45, 570),
        );
        this.panels();
      };
      g.onpointerup = () => {
        g.onpointermove = null;
        this.save();
      };
    };
    $('#tabs').onclick = (e) => {
      const b = e.target.closest('[data-tab]');
      if (b) this.showTab(b.dataset.tab);
    };
    window.addEventListener('beforeunload', () => {
      if (this.active) this.remember(true);
    });
  }
  get active() {
    return !$('#reader').hidden && !!this.book;
  }
  get page() {
    return this.book?.page || 1;
  }
  async open(book, initialPassword) {
    const op = ++this.opening;
    if (this.book === book && this.doc && this.active) return;
    const data = await readPDF(book.id);
    const next = await parse(data, (wrong) =>
      !wrong && initialPassword != null ? initialPassword : this.password(wrong),
    );
    initialPassword = null;
    const first = await next.getPage(1);
    if (op !== this.opening) {
      next.loadingTask.destroy();
      return;
    }
    this.release();
    this.library.current = book.id;
    this.doc = next;
    this.book = book;
    this.marker = false;
    this.tab = this.library.panel || 'chat';
    this.ai.setBook(book.id);
    this.firstSize = first.getViewport({ scale: 1 });
    this.pages = Array.from({ length: next.numPages }, (_, idx) => ({
      no: idx + 1,
      w: this.firstSize.width,
      h: this.firstSize.height,
    }));
    $('#reader').hidden = false;
    $('#library').hidden = true;
    // The library is drawn again on return. Release its large backing store.
    const scenery = $('#resume canvas');
    if (scenery) scenery.width = scenery.height = 0;
    this.localize();
    this.panels();
    const dest = book.page,
      offset = book.offset;
    this.layout(dest, offset);
    this.buildThumbs();
    this.setPage(dest, true);
    this.place(dest, offset);
    const token = this.gen;
    this.measure(next, token).catch(problem);
    this.renderPage(this.pages[dest - 1]);
  }
  async measure(doc, token) {
    // Resolve mixed page sizes in small batches, without rendering their canvases.
    for (let n = 1; n < this.pages.length; n += 10) {
      await new Promise((ok) => setTimeout(ok, 30));
      if (this.gen !== token) return;
      const part = this.pages.slice(n, n + 10);
      let changed = false;
      await Promise.all(
        part.map(async (p) => {
          const page = await doc.getPage(p.no);
          const vp = page.getViewport({ scale: 1 });
          if (p.w !== vp.width || p.h !== vp.height) {
            p.w = vp.width;
            p.h = vp.height;
            changed = true;
          }
        }),
      );
      if (this.gen !== token) return;
      if (changed) this.layout();
    }
  }
  release() {
    if (this.book) this.remember(true);
    this.start = null;
    this.gen++;
    this.turn++;
    this.dismiss();
    this.closeSearch();
    this.watcher?.disconnect();
    this.miniWatch?.disconnect();
    for (const p of this.pages) this.recycle(p);
    this.pages = [];
    paper.replaceChildren();
    rail.replaceChildren();
    this.doc?.loadingTask.destroy().catch(() => {});
    this.doc = null;
    this.book = null;
    $('#inking').hidden = true;
  }
  home() {
    if (!this.active) return;
    this.release();
    this.ai.cancel();
    this.opening++;
    $('#reader').hidden = true;
    $('#panel').replaceChildren();
    $('#panel').onclick = $('#panel').oncontextmenu = null;
    $('#library').hidden = false;
    this.renderHome();
  }
  setPage(n, force = false) {
    if (!this.book || (!force && this.page === n)) return;
    this.book.page = n;
    const input = $('#page-number');
    if (input && document.activeElement !== input) input.value = n;
    rail.querySelector('.current')?.classList.remove('current');
    const button = rail.querySelector('[data-p="' + n + '"]');
    if (button) {
      button.classList.add('current');
      if (
        button.offsetTop < rail.scrollTop ||
        button.offsetTop + button.offsetHeight > rail.scrollTop + rail.clientHeight
      )
        rail.scrollTop = Math.max(0, button.offsetTop - rail.clientHeight * 0.25);
    }
    if (this.tab === 'chat') this.ai.pageChanged();
  }
  remember(flush = false) {
    const p = this.pages[this.page - 1];
    if (!p || !p.height) return;
    this.book.offset = clamp((scroll.scrollTop - p.top) / p.height, 0, 1);
    clearTimeout(this.saveTimer);
    if (flush) this.save();
    else this.saveTimer = setTimeout(() => this.save(), 290);
  }
  place(n, offset = 0) {
    const p = this.pages[n - 1];
    if (!p) return;
    scroll.scrollTop = Math.round(p.top + (offset ? offset * p.height : -20));
    this.setPage(n);
    this.remember();
  }
  go(n, offset = 0) {
    if (!this.active || !Number.isFinite(n)) return;
    this.dismiss();
    n = clamp(Math.round(n), 1, this.pages.length);
    this.place(n, offset);
    this.renderPage(this.pages[n - 1]);
  }
  setZoom(z) {
    if (!this.active) return;
    this.book.zoom = z == null ? null : clamp(z, 0.16, 5);
    this.layout();
    this.save();
  }
  layout(n = this.page, offset = this.book?.offset || 0) {
    if (!this.active || !this.pages.length) return;
    this.dismiss();
    this.turn++;
    this.watcher?.disconnect();
    const ratio = scroll.scrollWidth ? scroll.scrollLeft / scroll.scrollWidth : 0;
    this.width = scroll.clientWidth;
    const max = this.firstSize.width;
    this.scale = this.book.zoom ?? clamp(Math.min(this.width - 54, Math.max(844, max)) / max, 0.16, 5);
    this.paperWidth = Math.max(...this.pages.map((p) => p.w * this.scale)) + 40;
    let top = 20;
    const block = document.createDocumentFragment();
    for (const p of this.pages) {
      this.recycle(p);
      const el = document.createElement('section');
      el.className = 'pdf-page';
      el.dataset.page = p.no;
      p.el = el;
      p.height = Math.round(p.h * this.scale);
      p.width = Math.round(p.w * this.scale);
      p.top = top;
      fit(el, p.width, p.height);
      top += p.height + 20;
      block.append(el);
    }
    paper.style.width = Math.max(this.width, this.paperWidth) + 'px';
    paper.replaceChildren(block);
    scroll.scrollLeft = this.book.zoom ? ratio * scroll.scrollWidth : 0;
    this.place(n, offset);
    this.watcher = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          const p = this.pages[+entry.target.dataset.page - 1];
          if (!p || p.el !== entry.target) continue;
          if (entry.isIntersecting) this.renderPage(p);
          else if (!this.start) this.recycle(p);
        }
      },
      { root: scroll, rootMargin: '620px 0px' },
    );
    for (const p of this.pages) this.watcher.observe(p.el);
    $('#zoom-label').textContent = Math.round(this.scale * 100) + '%';
  }
  recycle(p) {
    p.task?.cancel();
    p.task = null;
    p.job = null;
    const canvas = p.el?.querySelector('canvas');
    if (canvas) canvas.width = canvas.height = 0;
    p.el?.replaceChildren();
  }
  async renderPage(p) {
    if (!p?.el || p.job || !this.doc) return;
    const job = (p.job = uid());
    try {
      const page = await this.doc.getPage(p.no);
      if (job !== p.job) return;
      const task = (p.task = canvasFor(page, this.scale));
      p.el.replaceChildren(task.canvas, task.layer);
      await task.ready;
      if (p.job !== job) return;
      this.drawMarks(p);
      this.paintFind(p);
      p.el.dataset.ready = 'true';
    } catch (e) {
      if (job !== p.job || e?.name?.includes('Cancel')) return;
      p.el.textContent = t('此页无法显示。', 'Could not render this page.');
      console.error(e);
    }
  }
  buildThumbs() {
    this.miniWatch?.disconnect();
    rail.innerHTML = this.pages
      .map(
        (p) =>
          '<button data-p="' +
          p.no +
          '"><div class="mini"><img alt="" hidden></div><span>' +
          p.no +
          '</span></button>',
      )
      .join('');
    rail.onclick = (e) => {
      const b = e.target.closest('[data-p]');
      if (b) this.go(+b.dataset.p);
    };
    const doc = this.doc;
    // Bound thumbnail memory by the viewport rather than the number of pages visited.
    const pending = new Set();
    let running = 0;
    const pump = () => {
      while (running < 2 && pending.size && this.doc === doc) {
        const target = pending.values().next().value;
        pending.delete(target);
        const image = target.querySelector('img');
        running++;
        doc
          .getPage(+target.dataset.p)
          .then((page) => (target.inRange ? thumb(page) : null))
          .then((url) => {
            if (this.doc === doc && target.inRange && url) {
              image.src = url;
              image.hidden = false;
            }
          })
          .catch(() => {})
          .finally(() => {
            running--;
            pump();
          });
      }
    };
    this.miniWatch = new IntersectionObserver(
      (entries, observer) => {
        if (this.miniWatch !== observer || this.doc !== doc) return;
        for (const { target, isIntersecting } of entries) {
          target.inRange = isIntersecting;
          if (isIntersecting) pending.add(target);
          else {
            pending.delete(target);
            const image = target.querySelector('img');
            image.hidden = true;
            image.removeAttribute('src');
          }
        }
        pump();
      },
      { root: rail, rootMargin: '360px' },
    );
    Array.from(rail.children).forEach((el) => this.miniWatch.observe(el));
  }
  title() {
    if (this.book && $('#book-name')) $('#book-name').textContent = this.book.title;
  }
  localize() {
    if (!this.active) return;
    const n = this.pages.length;
    $('#rail-tools').innerHTML =
      '<button data-act="back">' +
      icon('ChevronLeft') +
      t('文库', 'Library') +
      '</button><i></i>' +
      tool('left', 'PanelLeft', t('收起页面', 'Hide pages') + ' · Ctrl+1');
    $('#tools').innerHTML =
      '<div class="hidden-left">' +
      tool('back', 'Library', t('返回文库', 'Back to library')) +
      tool('left', 'PanelLeft', t('页面', 'Pages')) +
      '</div>' +
      '<button data-act="book" id="doc-menu"><span id="book-name"></span>' +
      icon('ChevronDown') +
      '</button><i></i>' +
      tool('prev', 'ChevronLeft', t('上一页', 'Previous page')) +
      '<input id="page-number" aria-label="' +
      t('页码', 'Page number') +
      '" value="' +
      this.page +
      '"><span class="of">/　' +
      n +
      '</span>' +
      tool('next', 'ChevronRight', t('下一页', 'Next page')) +
      '<s></s>' +
      tool('minus', 'Minus', t('缩小', 'Zoom out')) +
      '<button id="zoom-label" data-act="zoom">' +
      Math.round(this.scale * 100) +
      '%</button>' +
      tool('plus', 'Plus', t('放大', 'Zoom in')) +
      '<i></i>' +
      tool('marker', 'Highlighter', t('连续高亮', 'Highlighter') + ' · Ctrl+Shift+H', this.marker) +
      tool('colors', 'ChevronDown', t('高亮颜色', 'Colors')) +
      tool('note', 'SquarePen', t('写批注', 'New note') + ' · Ctrl+N') +
      '<s></s>' +
      tool(
        'full-translation',
        'FileSearch',
        t('全文翻译', 'Translate PDF') + ' · Ctrl+Shift+D',
        this.ai.full?.busy,
      ) +
      tool('find', 'Search', t('查找', 'Find') + ' · Ctrl+F') +
      tool('focus', 'Maximize2', t('专注阅读', 'Focus mode') + ' · Ctrl+Shift+F') +
      tool('right', 'PanelRight', t('侧栏', 'Inspector') + ' · Ctrl+2', this.library.right);
    this.title();
    this.markerState();
    const input = $('#page-number');
    input.onfocus = () => input.select();
    input.onkeydown = (e) => {
      if (e.key === 'Enter') {
        this.go(Number(input.value));
        input.blur();
      }
      if (e.key === 'Escape') input.blur();
    };
    input.onblur = () => (input.value = this.page);
    this.panels();
    this.panel();
  }
  panels() {
    const { left, right, sideWidth } = this.library;
    $('#rail').hidden = !left;
    $('#inspector').hidden = !right;
    $('.hidden-left').hidden = left;
    $('[data-act=right]').classList.toggle('on', right);
    $('#inspector').style.width =
      Math.min(sideWidth || 338, window.innerWidth - (left ? 585 : 420)) + 'px';
  }
  toggleFocus() {
    const s = this.library;
    if (s.left || s.right) {
      this.focusState = [s.left, s.right];
      s.left = s.right = false;
    } else [s.left, s.right] = this.focusState;
    this.panels();
    this.save();
  }
  action(e) {
    const b = e.target.closest('[data-act]');
    if (!b) return;
    const action = b.dataset.act;
    switch (action) {
      case 'back':
        return this.home();
      case 'book':
        return this.bookMenu(b, this.book);
      case 'prev':
        return this.go(this.page - 1);
      case 'next':
        return this.go(this.page + 1);
      case 'minus':
        return this.setZoom(this.scale / 1.15);
      case 'plus':
        return this.setZoom(this.scale * 1.15);
      case 'zoom':
        return menu(
          b,
          option('auto', 'Scan', t('自动缩放', 'Automatic')) +
            option('width', 'Maximize2', t('适合宽度', 'Fit width')) +
            option('page', 'FileText', t('显示整页', 'Fit page')) +
            '<hr>' +
            [75, 100, 125, 150, 200, 300].map((p) => option(p, 'ZoomIn', p + '%')).join(''),
          (val) => {
            const p = this.pages[this.page - 1],
              width = (scroll.clientWidth - 44) / p.w;
            this.setZoom(
              val === 'auto'
                ? null
                : val === 'width'
                  ? width
                  : val === 'page'
                    ? Math.min(width, (scroll.clientHeight - 40) / p.h)
                    : Number(val) / 100,
            );
            if (val === 'page') this.go(p.no);
          },
        );
      case 'marker':
        return this.selection ? this.highlight() : this.toggleMarker();
      case 'colors':
        return menu(
          b,
          palette
            .map((c, i) =>
              option(
                i,
                this.color === i ? 'Check' : 'Highlighter',
                t(
                  ['杏黄', '薄荷', '晴蓝', '珊瑚', '丁香'][i],
                  ['Honey', 'Mint', 'Sky', 'Coral', 'Lilac'][i],
                ),
                '<b style="background:' + c + '"></b>',
              ),
            )
            .join(''),
          (n) => {
            this.color = +n;
            this.markerState();
            if (this.selection) this.highlight();
          },
        );
      case 'note':
        return this.note();
      case 'focus':
        return this.toggleFocus();
      case 'full-translation':
        return this.ai.translatePDF();
      case 'find':
        return this.find();
      case 'left':
      case 'right':
        this.library[action] = !this.library[action];
        this.panels();
        this.save();
    }
  }
  key(e) {
    if (e.key === 'Escape') {
      if (!$('#find').hidden) this.closeSearch();
      else if (this.selection) this.dismiss();
      else if (this.marker) this.toggleMarker();
      return;
    }
    if (!e.ctrlKey && !e.metaKey) {
      if (!inputTarget(e)) {
        if (e.key === 'ArrowLeft') this.go(this.page - 1);
        if (e.key === 'ArrowRight') this.go(this.page + 1);
        if (e.key === 'PageDown' || e.key === 'PageUp') {
          e.preventDefault();
          scroll.scrollBy(0, (e.key === 'PageDown' ? 1 : -1) * scroll.clientHeight * 0.86);
        }
      }
      return;
    }
    const k = e.key.toLowerCase();
    const cmd = {
      1: 'left',
      2: 'right',
      f: e.shiftKey ? 'focus' : 'find',
      n: 'note',
      h: e.shiftKey ? 'marker' : null,
      '=': '+',
      '+': '+',
      '-': 'minus',
      arrowleft: 'prev',
      arrowright: 'next',
    };
    if (cmd[k]) {
      e.preventDefault();
      $('[data-act="' + (cmd[k] === '+' ? 'plus' : cmd[k]) + '"]:not(.absent)')?.click();
      return;
    }
    const actions = {
      l: () => $('#page-number').focus(),
      j: () => this.showTab('chat'),
      g: () => this.nextHit(e.shiftKey ? -1 : 1),
      0: () => this.setZoom((scroll.clientWidth - 44) / this.pages[this.page - 1].w),
    };
    if (e.shiftKey) {
      actions.d = () => this.ai.translatePDF();
      actions.t = () => this.translate(false);
      actions.e = () => this.export(this.book);
    }
    if (Object.hasOwn(actions, k)) {
      e.preventDefault();
      actions[k]();
    }
  }
  markerState() {
    const b = $('[data-act=marker]');
    if (!b) return;
    b.style.setProperty('--tone', palette[this.color]);
    b.classList.toggle('on', this.marker);
    $('#inking').hidden = !this.marker;
    $('#inking').innerHTML =
      '<b style="background:' +
      palette[this.color] +
      '"></b>' +
      t('连续高亮', 'Highlighter') +
      icon('X');
  }
  toggleMarker() {
    this.marker = !this.marker;
    this.dismiss();
    this.markerState();
  }
  dismiss(clear = true) {
    clearTimeout(this.autoTimer);
    this.selection = null;
    selbar.hidden = true;
    floating.hidden = true;
    if (floating.firstChild) window.clearReply?.(floating.querySelector('.md'));
    if (clear) window.getSelection()?.removeAllRanges();
  }
  offer() {
    const selection = window.getSelection();
    if (
      !selection.rangeCount ||
      !paper.contains(selection.anchorNode) ||
      !paper.contains(selection.focusNode)
    )
      return;
    const info = selectionInfo(
      selection.getRangeAt(0),
      this.pages.map((p) => p.el),
    );
    if (!info) return;
    this.selection = info;
    if (this.marker) {
      this.highlight();
      return;
    }
    selbar.innerHTML =
      swatches(-1) +
      '<s></s>' +
      tool('translate', 'Languages', t('翻译', 'Translate'), true) +
      tool('explain', 'Sparkles', t('解释', 'Explain')) +
      tool('note', 'SquarePen', t('批注', 'Note')) +
      tool('copy', 'Copy', t('拷贝', 'Copy'));
    selbar.hidden = false;
    this.follow();
    if (this.library.config.auto)
      this.autoTimer = setTimeout(() => {
        if (this.selection === info) this.translate(true);
      }, 380);
  }
  follow() {
    if (!this.selection || selbar.hidden) return;
    const frame = $('#stage').getBoundingClientRect(),
      w = frame.width,
      h = frame.height;
    let top = Infinity,
      left = Infinity,
      bottom = -Infinity,
      right = -Infinity;
    const seen = new Map();
    for (const line of this.selection.lines) {
      if (!seen.has(line.p)) seen.set(line.p, this.pages[line.p - 1].el.getBoundingClientRect());
      const b = seen.get(line.p);
      top = Math.min(top, b.top - frame.top + line.y * b.height);
      bottom = Math.max(bottom, b.top - frame.top + (line.y + line.h) * b.height);
      left = Math.min(left, b.left - frame.left + line.x * b.width);
      right = Math.max(right, b.left - frame.left + (line.x + line.w) * b.width);
    }
    top = clamp(top, 0, h - 1);
    bottom = clamp(bottom, 1, h);
    const cx = (left + right) / 2,
      bw = selbar.offsetWidth,
      bh = selbar.offsetHeight;
    const by = top >= bh + 18 ? top - bh - 10 : bottom + 10;
    position(selbar, clamp(cx - bw / 2, 8, w - bw - 8), clamp(by, 6, h - bh - 6));
    if (floating.hidden) return;
    const fw = Math.min(w - 24, 536, Math.max(410, right - left + 26));
    floating.style.width = fw + 'px';
    const below = Math.max(bottom, by + bh) + 10,
      above = Math.min(by, top) - 10;
    if (h - below < 100 && above < 100) {
      const leftRoom = left - 20,
        rightRoom = w - right - 20;
      const side = Math.min(fw, Math.max(leftRoom, rightRoom));
      if (side >= bw) {
        const x = leftRoom >= rightRoom ? 10 : w - side - 10;
        floating.style.width = side + 'px';
        position(selbar, x + (side - bw) / 2, 12);
        position(floating, x, 25 + bh);
      } else {
        floating.hidden = true;
        selbar.hidden = true;
        this.showTab('translate');
      }
      return;
    }
    const down = h - below >= 100,
      space = down ? h - below : above;
    floating.querySelector('.md').style.maxHeight = Math.min(240, space - 56) + 'px';
    position(
      floating,
      clamp(cx - fw / 2, 12, w - fw - 12),
      down ? below : above - floating.offsetHeight,
    );
  }
  async translate(auto) {
    clearTimeout(this.autoTimer);
    if (!this.selection) {
      this.showTab('translate');
      return;
    }
    const sel = this.selection;
    if (!auto) {
      selbar.hidden = true;
      floating.hidden = true;
      this.showTab('translate');
    }
    await this.ai.translate(sel, auto);
  }
  float(job) {
    if (!this.selection || selbar.hidden) return;
    floating.hidden = false;
    if (!floating.firstChild)
      floating.innerHTML =
        '<header>' +
        icon('Languages') +
        '<strong></strong><i></i>' +
        tool('copy', 'Copy', t('复制', 'Copy')) +
        tool('expand', 'PanelRight', t('展开', 'Expand')) +
        tool('close', 'X', t('关闭', 'Close')) +
        '</header><div class="md"></div>';
    floating.querySelector('strong').textContent = this.library.config.lang;
    const answer = floating.querySelector('.md');
    if (job.failure) {
      window.clearReply?.(answer);
      answer.innerHTML =
        esc(job.failure) + ' <button data-act="retry">' + t('重试', 'Retry') + '</button>';
    } else {
      answer.dataset.placeholder = job.done ? '' : t('正在翻译…', 'Translating…');
      paintReply(answer, { id: job.id, output: job.output, pending: !job.done });
    }
    this.follow();
  }
  highlight() {
    if (!this.selection) return;
    const mark = makeMark(this.selection, this.color);
    this.commit(mark);
  }
  note() {
    const sel = this.selection || { page: this.page, quote: '', lines: [] };
    this.edit(makeMark(sel, this.color));
  }
  edit(mark) {
    const exists = this.book.marks.some((m) => m.id === mark.id);
    let color = mark.tint;
    this.dismiss();
    modal(
      (mark.lines.length ? t('文字标注', 'Annotation') : t('页面批注', 'Page note')) +
        ' · ' +
        pageLabel(mark.page),
      (mark.quote ? '<blockquote>' + esc(mark.quote) + '</blockquote>' : '') +
        '<div class="swatches">' +
        swatches(color) +
        '</div>' +
        '<textarea autofocus name="note" rows="5" placeholder="' +
        t('写下你的想法…', 'Write a note…') +
        '">' +
        esc(mark.note) +
        '</textarea>',
      t('保存', 'Save'),
      (data) => {
        const note = data.get('note').trim();
        if (!note && !mark.lines.length) throw Error(t('请填写批注。', 'Enter a note.'));
        this.commit({ ...mark, note, tint: color });
      },
      (f) => {
        f.querySelector('.swatches').onclick = (e) => {
          const dot = e.target.closest('[data-color]');
          if (dot) {
            color = +dot.dataset.color;
            f.querySelectorAll('.dot').forEach((el) => el.classList.toggle('on', el === dot));
          }
        };
        f.querySelector('textarea').onkeydown = (e) => {
          if ((e.ctrlKey || e.metaKey) && e.key === 'Enter') f.requestSubmit();
        };
        if (exists) f.querySelector('[data-delete]').onclick = () => this.remove(mark);
      },
      exists
        ? '<button data-delete class="text-danger">' + t('删除标注', 'Delete annotation') + '</button>'
        : '',
    );
  }
  commit(mark) {
    this.dismiss();
    this.book.marks = this.book.marks.filter((m) => m.id !== mark.id);
    this.book.marks.push(mark);
    this.save();
    this.refreshMarks();
    this.tab = 'notes';
    this.panel();
    $('#panel [data-mark="' + mark.id + '"]')?.scrollIntoView({ block: 'nearest' });
  }
  remove(mark) {
    const remove = () => {
      this.dismiss();
      this.book.marks = this.book.marks.filter((m) => m.id !== mark.id);
      this.save();
      this.refreshMarks();
      this.panel();
    };
    if (mark.note)
      confirmAction(
        t('删除标注？', 'Remove annotation?'),
        t(
          '这次划选的高亮和附带的批注将一起移除。',
          'This removes the selected annotation and its note.',
        ),
        remove,
      );
    else remove();
  }
  markMenu(target, m) {
    menu(
      target,
      option('edit', 'SquarePen', t('编辑批注', 'Edit note')) +
        (m.quote ? option('copy', 'Copy', t('拷贝摘录', 'Copy excerpt')) : '') +
        '<hr>' +
        option(
          'delete',
          'Eraser',
          !m.lines.length ? t('删除批注', 'Delete note') : t('移除本次高亮', 'Remove entire highlight'),
        ),
      (act) => {
        if (act === 'copy') copy(m.quote);
        if (act === 'edit') this.edit(m);
        if (act === 'delete') this.remove(m);
      },
    );
  }
  hit(e) {
    const page = e.target.closest('[data-page]');
    if (!page) return null;
    const note = e.target.closest('[data-note]');
    if (note) return this.book.marks.find((m) => m.id === note.dataset.note);
    const r = page.getBoundingClientRect(),
      x = (e.clientX - r.left) / r.width,
      y = (e.clientY - r.top) / r.height;
    return [...this.book.marks]
      .reverse()
      .find((m) =>
        m.lines.some(
          (b) => b.p === +page.dataset.page && x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h,
        ),
      );
  }
  drawMarks(p) {
    if (!p.el?.querySelector('canvas')) return;
    p.el.querySelector('.marks')?.remove();
    const holder = document.createElement('div');
    holder.className = 'marks';
    let row = 0;
    for (const m of this.book.marks) {
      for (const box of m.lines.filter((b) => b.p === p.no)) {
        const rect = document.createElement('div');
        Object.assign(rect.style, {
          left: percent(box.x),
          top: percent(box.y),
          width: percent(box.w),
          height: percent(box.h),
          backgroundColor: palette[m.tint],
        });
        holder.append(rect);
      }
      if (!m.lines.length && m.page === p.no) {
        const note = document.createElement('button');
        note.dataset.note = m.id;
        note.innerHTML = icon('MessageSquare');
        note.title = m.note;
        note.style.background = palette[m.tint];
        note.style.top = 12 + row++ * 29 + 'px';
        holder.append(note);
      }
    }
    p.el.append(holder);
  }
  refreshMarks() {
    for (const p of this.pages) if (p.task) this.drawMarks(p);
  }
  showTab(name) {
    this.tab = this.library.panel = name;
    this.library.right = true;
    this.panels();
    this.panel();
    this.save();
  }
  panel() {
    if (!this.active) return;
    $('#tabs').innerHTML = [
      ['chat', 'Sparkles', t('AI 问答', 'Chat')],
      ['translate', 'Languages', t('翻译', 'Translate')],
      ['notes', 'Highlighter', t('标注', 'Notes') + ' ' + this.book.marks.length],
    ]
      .map(
        ([id, symbol, label]) =>
          '<button data-tab="' +
          id +
          '" class="' +
          (this.tab === id ? 'selected' : '') +
          '">' +
          icon(symbol) +
          label +
          '</button>',
      )
      .join('');
    const area = $('#panel');
    area.onclick = null;
    area.oncontextmenu = null;
    if (this.tab !== 'notes') return this.ai.panel(this.tab, area);
    const marks = [...this.book.marks].sort(
      (a, b) => a.page - b.page || (a.lines[0]?.y || 0) - (b.lines[0]?.y || 0),
    );
    area.innerHTML =
      '<div class="noteList">' +
      (marks.length
        ? marks
            .map(
              (m) =>
                '<article data-mark="' +
                m.id +
                '" style="--tone:' +
                palette[m.tint] +
                '"><header><b></b>' +
                pageLabel(m.page) +
                '<i></i>' +
                tool('more', 'Ellipsis', t('更多', 'More')) +
                '</header>' +
                (m.quote ? '<blockquote>' + esc(m.quote) + '</blockquote>' : '') +
                (m.note ? '<p>' + esc(m.note) + '</p>' : '') +
                '</article>',
            )
            .join('')
        : '<div class="empty">' +
          icon('Highlighter') +
          '<h3>' +
          t('还没有标注', 'No annotations yet') +
          '</h3>' +
          t('选中文字划重点，或按 Ctrl+N 写批注。', 'Select text or press Ctrl+N to add a note.') +
          '</div>') +
      '</div><button id="newNote">' +
      icon('SquarePen') +
      t('写批注', 'New note') +
      '<i></i><small>Ctrl N</small></button>';
    area.onclick = (e) => {
      if (e.target.closest('#newNote')) return this.note();
      const a = e.target.closest('[data-mark]');
      if (!a) return;
      const m = marks.find((m) => m.id === a.dataset.mark);
      if (e.target.closest('button')) return this.markMenu(e.target.closest('button'), m);
      if (e.target.closest('p')) return this.edit(m);
      this.go(m.page, Math.max(0, (m.lines[0]?.y || 0) - 0.15));
    };
    area.oncontextmenu = (e) => {
      const a = e.target.closest('[data-mark]');
      if (!a) return;
      e.preventDefault();
      this.markMenu(
        e,
        marks.find((m) => m.id === a.dataset.mark),
      );
    };
  }
  async export(book) {
    try {
      const doc = book === this.book ? this.doc : await parse(await readPDF(book.id), this.password);
      let data;
      try {
        data = await exported(book, doc);
      } finally {
        if (doc !== this.doc) await doc.loadingTask.destroy();
      }
      if (await saveAs(data, book.title + '-annotated'))
        toast(t('已导出含标注的副本', 'Annotated PDF exported'));
    } catch (e) {
      if (e.message !== 'Cancelled')
        toast(
          t(
            '导出失败。请检查 PDF 是否加密或只读。',
            'Export failed. Check file permissions or encryption.',
          ),
          5200,
        );
    }
  }
  find() {
    this.dismiss();
    const el = $('#find');
    if (el.hidden) {
      el.innerHTML =
        icon('Search') +
        '<input placeholder="' +
        t('在文档中查找', 'Find in document') +
        '"><small></small>' +
        tool('prev', 'ChevronUp', t('上一处', 'Previous')) +
        tool('next', 'ChevronDown', t('下一处', 'Next')) +
        tool('close', 'X', t('关闭', 'Close'));
      el.hidden = false;
      el.onclick = (e) => {
        const act = e.target.closest('[data-act]')?.dataset.act;
        if (act === 'close') this.closeSearch();
        else if (act) this.nextHit(act === 'next' ? 1 : -1);
      };
      const input = el.querySelector('input');
      input.oninput = () => {
        const n = ++this.findID;
        clearTimeout(this.findTimer);
        this.findTimer = setTimeout(() => this.search(input.value, n).catch(problem), 200);
      };
      input.onkeydown = (e) => {
        if (e.key === 'Enter') this.nextHit(e.shiftKey ? -1 : 1);
      };
    }
    el.querySelector('input').focus();
    el.querySelector('input').select();
  }
  closeSearch() {
    this.findID++;
    clearTimeout(this.findTimer);
    this.findHits = [];
    this.findIndex = 0;
    this.needle = '';
    $('#find').hidden = true;
    $$('.findmark').forEach((x) => x.remove());
  }
  async search(raw, n) {
    const term = raw.trim().toLowerCase();
    this.needle = term;
    this.findHits = [];
    this.findIndex = 0;
    $$('.findmark').forEach((x) => x.remove());
    const label = $('#find small');
    label.textContent = term ? '…' : '';
    if (!term) return;
    for (let p = 1; p <= this.doc.numPages; p++) {
      const text = (await pageText(this.doc, p)).toLowerCase().replaceAll('\n', '');
      if (this.findID !== n) return;
      let idx = text.indexOf(term),
        order = 0;
      while (idx !== -1) {
        this.findHits.push({ p, order: order++ });
        if (this.findHits.length === 1) this.nextHit(0);
        idx = text.indexOf(term, idx + term.length);
      }
      label.textContent = this.findHits.length ? this.findIndex + 1 + ' / ' + this.findHits.length : '…';
    }
    if (!this.findHits.length) label.textContent = '0';
  }
  nextHit(step) {
    const n = this.findHits.length;
    if (!n) return;
    this.findIndex = (this.findIndex + step + n) % n;
    $('#find small').textContent = this.findIndex + 1 + ' / ' + n;
    const hit = this.findHits[this.findIndex];
    $$('.findmark').forEach((x) => x.remove());
    this.go(hit.p);
    this.paintFind(this.pages[hit.p - 1]);
  }
  paintFind(p) {
    const hit = this.findHits[this.findIndex];
    if (!hit || hit.p !== p.no || !this.needle) return;
    const layer = p.el.querySelector('.textLayer');
    if (!layer) return;
    const nodes = [],
      walker = document.createTreeWalker(layer, NodeFilter.SHOW_TEXT);
    let text = '',
      node;
    while ((node = walker.nextNode())) {
      nodes.push([node, text.length]);
      text += node.nodeValue;
    }
    const low = text.toLowerCase();
    let from = -this.needle.length;
    for (let i = 0; i <= hit.order; i++) {
      from = low.indexOf(this.needle, from + this.needle.length);
      if (from < 0) return;
    }
    const end = from + this.needle.length,
      a = nodes.filter((n) => n[1] <= from).at(-1),
      b = nodes.filter((n) => n[1] < end).at(-1);
    if (!a || !b) return;
    const range = new Range();
    range.setStart(a[0], from - a[1]);
    range.setEnd(b[0], end - b[1]);
    const frame = p.el.getBoundingClientRect();
    let first;
    for (const box of range.getClientRects()) {
      const el = document.createElement('div');
      el.className = 'findmark';
      fit(el, box.width, box.height);
      position(el, box.left - frame.left, box.top - frame.top);
      p.el.append(el);
      first ??= el;
    }
    if (first) scroll.scrollTop = p.top + first.offsetTop - scroll.clientHeight * 0.3;
  }
}
