import { $, t, tool, icon, clamp } from './ui.js';
import { parse, canvasFor } from './document.js';
import { call, readPDF, native } from './store.js';
import { pairPDF, sourceOf } from './layout.js';

export async function openPreview(spec, map, first, parallel) {
  const el = $('#edition');
  const bytes = new Uint8Array(await call('read_edition', { spec }));
  let paired,
    doc,
    pageIndex = map.starts[first - 1] - 1,
    zoom = 1,
    loading = false;
  let revision = 0,
    watch,
    resize,
    frame,
    scrollTimer;
  const tasks = new Map();
  el.innerHTML =
    '<header>' +
    tool('close', 'ChevronLeft', t('返回原文', 'Back to reader')) +
    '<div class="choice"><button data-act="translation">' +
    t('译文', 'Translation') +
    '</button>' +
    '<button data-act="parallel">' +
    t('双语对照', 'Side by side') +
    '</button></div><i></i>' +
    tool('prev', 'ChevronLeft', t('上一页', 'Previous page')) +
    '<input id="edition-number" aria-label="' +
    t('页码', 'Page') +
    '"><span></span>' +
    tool('next', 'ChevronRight', t('下一页', 'Next page')) +
    '<s></s>' +
    tool('minus', 'Minus', t('缩小', 'Zoom out')) +
    tool('fit', 'Maximize2', t('适合宽度', 'Fit width')) +
    tool('plus', 'Plus', t('放大', 'Zoom in')) +
    '<i></i><button data-act="tex">' +
    icon('Folder') +
    'LaTeX</button><button data-act="export" class="primary">' +
    icon('Download') +
    t('导出 PDF', 'Export PDF') +
    '</button></header>' +
    '<div id="edition-paper" tabindex="0"></div><div id="edition-status" role="status"></div>';
  const status = $('#edition-status'),
    scroll = $('#edition-paper'),
    input = $('#edition-number');
  function note(s) {
    clearTimeout(scrollTimer);
    status.textContent = s;
    if (!loading)
      scrollTimer = setTimeout(() => {
        status.textContent = '';
      }, 4500);
  }
  function recycle(el) {
    const task = tasks.get(el);
    if (task) {
      task.cancel();
      task.canvas.width = task.canvas.height = 0;
      tasks.delete(el);
    }
    el.replaceChildren();
  }
  function clear() {
    revision++;
    watch?.disconnect();
    for (const el of tasks.keys()) recycle(el);
    scroll.replaceChildren();
  }
  function update() {
    if (document.activeElement !== input) input.value = pageIndex + 1;
    input.nextElementSibling.textContent =
      '/ ' + doc.numPages + ' · ' + t('原页 ', 'Source ') + (sourceOf(map.starts, pageIndex + 1) + 1);
    for (const b of el.querySelectorAll('button')) {
      const action = b.dataset.act;
      b.disabled =
        (loading && action !== 'close') ||
        (action === 'prev' && pageIndex === 0) ||
        (action === 'next' && pageIndex >= doc.numPages - 1);
      if (['translation', 'parallel'].includes(action))
        b.setAttribute('aria-pressed', String((action === 'parallel') === parallel));
    }
  }
  function go(index) {
    if (!doc || !scroll.children.length || !Number.isFinite(index)) return;
    pageIndex = clamp(Math.round(index), 0, doc.numPages - 1);
    scroll.scrollTop = scroll.children[pageIndex].offsetTop - 18;
    update();
  }
  function layout() {
    if (!el.open || !doc || loading) return;
    clear();
    const renderId = revision;
    const width = parallel ? 1196 : 595,
      scale = (Math.min(scroll.clientWidth - 54, parallel ? 1580 : 856) * zoom) / width;
    const height = Math.round(842 * scale);
    const frag = document.createDocumentFragment();
    watch = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          const target = entry.target;
          if (!entry.isIntersecting) {
            recycle(target);
            continue;
          }
          doc
            .getPage(+target.dataset.index + 1)
            .then(async (page) => {
              if (!target.isConnected || revision !== renderId || tasks.has(target)) return;
              const job = canvasFor(page, scale);
              tasks.set(target, job);
              target.replaceChildren(job.canvas, job.layer);
              await job.ready;
            })
            .catch((err) => {
              if (revision === renderId && !/cancel|abort/i.test(String(err))) note(String(err));
            });
        }
      },
      { root: scroll, rootMargin: '520px 0px' },
    );
    for (let i = 0; i < doc.numPages; i++) {
      const area = document.createElement('div');
      area.className = 'pdf-page';
      area.dataset.index = i;
      area.style.width = Math.round(scale * width) + 'px';
      area.style.height = height + 'px';
      frag.append(area);
      watch.observe(area);
    }
    scroll.replaceChildren(frag);
    go(pageIndex);
    scroll.onscroll = () => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(() => {
        if (!doc || loading || !el.open) return;
        pageIndex = clamp(
          Math.floor((scroll.scrollTop + Math.min(145, scroll.clientHeight * 0.28)) / (height + 18)),
          0,
          doc.numPages - 1,
        );
        update();
      });
    };
  }
  async function load(both) {
    if (loading) return;
    loading = true;
    note(t('正在打开译本…', 'Opening translation…'));
    if (doc) update();
    try {
      if (both && !paired) paired = await pairPDF(await readPDF(spec.id), bytes, map.starts);
      const next = await parse(both ? paired : bytes);
      if (!el.open) {
        await next.loadingTask.destroy();
        return;
      }
      clear();
      doc?.loadingTask.destroy().catch(() => {});
      doc = next;
      parallel = both;
      zoom = 1;
      loading = false;
      layout();
      note('');
      scroll.focus();
    } catch (e) {
      loading = false;
      note(t('无法打开译本。', 'Could not open translation. ') + String(e));
      if (doc) update();
    }
  }
  input.onfocus = () => input.select();
  input.onkeydown = (e) => {
    if (e.key === 'Enter') {
      go(Number(input.value) - 1);
      input.blur();
      update();
    }
  };
  input.onblur = () => {
    input.value = pageIndex + 1;
  };
  el.onclick = async (e) => {
    const action = e.target.closest('[data-act]')?.dataset.act;
    if (action === 'close') {
      el.close();
      return;
    }
    if (loading || !action) return;
    try {
      if (action === 'translation' || action === 'parallel') return await load(action === 'parallel');
      if (!doc) return;
      if (action === 'prev' || action === 'next') return go(pageIndex + (action === 'prev' ? -1 : 1));
      if (action === 'export') {
        const kind = parallel ? 'parallel' : 'translation';
        if (
          await native.invoke('export_pdf', parallel ? paired : bytes, {
            headers: { 'x-rpdf-kind': kind },
          })
        )
          note(t('PDF 已导出', 'PDF saved'));
        return;
      }
      if (action === 'tex') {
        if (await call('export_edition', { spec, kind: 'tex' }))
          note(t('LaTeX 源码和配图已导出', 'LaTeX source and figures exported'));
        return;
      }
      zoom = action === 'fit' ? 1 : clamp(zoom * (action === 'plus' ? 1.16 : 1 / 1.16), 0.4, 3.2);
      layout();
    } catch (err) {
      note(
        String(err) === 'EXISTS'
          ? t('目标文件夹已存在，请换一个位置。', 'Folder already exists. Choose a different location.')
          : String(err),
      );
    }
  };
  const observer = new ResizeObserver(() => {
    clearTimeout(resize);
    resize = setTimeout(layout, 100);
  });
  el.onclose = () => {
    observer.disconnect();
    clearTimeout(resize);
    clearTimeout(scrollTimer);
    cancelAnimationFrame(frame);
    clear();
    doc?.loadingTask.destroy().catch(() => {});
    doc = null;
    el.replaceChildren();
    el.onclick = null;
    el.onclose = null;
  };
  el.showModal();
  observer.observe(scroll);
  await load(parallel);
}
