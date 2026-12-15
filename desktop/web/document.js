import * as pdfjs from './pdf.js';
import { PDFDocument, PDFHexString, PDFString } from 'pdf-lib';
import { uid, palette, clamp } from './ui.js';
import { readPDF, storePDF } from './store.js';

const url = (path) => new URL(path, location.href).href;
pdfjs.GlobalWorkerOptions.workerSrc = url('pdf.worker.js');
export async function parse(data, askPassword) {
  const loading = pdfjs.getDocument({
    data: new Uint8Array(data),
    cMapUrl: url('cmaps/'),
    cMapPacked: true,
    standardFontDataUrl: url('standard_fonts/'),
    wasmUrl: url('wasm/'),
    iccUrl: url('iccs/'),
    disableWorkerRendering: true,
    useWorkerFetch: false,
    enableXfa: false,
    verbosity: 0,
  });
  if (askPassword)
    loading.onPassword = async (reply, reason) => {
      const pass = await askPassword(reason === pdfjs.PasswordResponses.INCORRECT_PASSWORD);
      if (pass === null) reply(new Error('Cancelled'));
      else reply(pass);
    };
  try {
    return await loading.promise;
  } catch (e) {
    await loading.destroy().catch(() => {});
    throw e;
  }
}
export async function thumb(page) {
  const canvas = document.createElement('canvas');
  const size = page.getViewport({ scale: 1 });
  const vp = page.getViewport({ scale: Math.min(290 / size.width, 400 / size.height) });
  canvas.width = Math.ceil(vp.width);
  canvas.height = Math.ceil(vp.height);
  await page.render({ canvas, viewport: vp }).promise;
  return canvas.toDataURL('image/jpeg', 0.8);
}

export async function importBook(bytes, title, askPassword) {
  let locked = false;
  const doc = await parse(
    bytes,
    askPassword &&
      ((wrong) => {
        locked = true;
        return askPassword(wrong);
      }),
  );
  try {
    const page = await doc.getPage(1);
    const cover = locked ? null : await thumb(page);
    const id = await storePDF(bytes);

    return {
      id,
      title,
      pages: doc.numPages,
      groups: [],
      page: 1,
      offset: 0,
      zoom: null,
      marks: [],
      star: false,
      cover,
    };
  } finally {
    await doc.loadingTask.destroy();
  }
}
export async function pageText(doc, no) {
  const page = await doc.getPage(no);
  const { items } = await page.getTextContent();
  return items
    .map((i) => i.str + (i.hasEOL ? '\n' : ''))
    .join('')
    .trim();
}
// In the gaps between absolutely positioned PDF spans Chromium can place the
// focus at the bottom of the page. Keep the drag on the closest visible line.
export function snapLineEnd(selection, target, x, y) {
  const layer = target.closest('.textLayer');
  if (!layer || target.closest('span') || selection.isCollapsed || !selection.anchorNode) return;
  let edge,
    distance = Infinity;
  for (const span of layer.querySelectorAll('span')) {
    if (span.firstChild?.nodeType !== 3) continue;
    const r = span.getBoundingClientRect();
    if (!r.width || y < r.top - 2 || y > r.bottom + 2) continue;
    if (x >= r.left && x <= r.right) return;
    const delta = Math.min(Math.abs(x - r.left), Math.abs(x - r.right));
    if (delta >= distance) continue;
    distance = delta;
    const end = x > r.right !== (span.dir === 'rtl');
    edge = [span.firstChild, end ? span.firstChild.length : 0];
  }
  if (edge) selection.extend(...edge);
}
export function selectionInfo(range, pages) {
  const selected = [];
  for (const el of pages) {
    const layer = el.querySelector('.textLayer');
    if (!layer || !range.intersectsNode(layer)) continue;
    const bounds = el.getBoundingClientRect();
    const part = range.cloneRange();
    if (!layer.contains(range.startContainer)) part.setStart(layer, 0);
    if (!layer.contains(range.endContainer)) part.setEnd(layer, layer.childNodes.length);
    const boxes = [];
    // Range.getClientRects() on a fully selected span can return both its
    // border box and its text. Only collect glyph rectangles, once per run.
    const rects = [];
    const walker = document.createTreeWalker(layer, NodeFilter.SHOW_TEXT);
    const run = document.createRange();
    for (let node; (node = walker.nextNode()); ) {
      if (!part.intersectsNode(node)) continue;
      run.setStart(node, node === part.startContainer ? part.startOffset : 0);
      run.setEnd(node, node === part.endContainer ? part.endOffset : node.length);
      if (!run.collapsed) rects.push(...run.getClientRects());
    }
    for (const r of rects) {
      if (r.width < 0.6 || r.height < 2 || r.bottom < bounds.top || r.top > bounds.bottom) continue;
      const l = clamp((r.left - bounds.left) / bounds.width, 0, 1),
        top = clamp((r.top - bounds.top) / bounds.height, 0, 1);
      const right = clamp((r.right - bounds.left) / bounds.width, 0, 1),
        bottom = clamp((r.bottom - bounds.top) / bounds.height, 0, 1);
      if (right <= l || bottom <= top) continue;
      const last = boxes.at(-1);
      if (
        last &&
        Math.abs(last.y - top) < 0.003 &&
        l >= last.x - 0.002 &&
        l <= last.x + last.w + 0.008
      ) {
        last.w = Math.max(last.w, right - last.x);
      } else boxes.push({ p: +el.dataset.page, x: l, y: top, w: right - l, h: bottom - top });
    }
    if (boxes.length) selected.push({ boxes, quote: part.toString().trim() });
  }
  const lines = selected.flatMap((x) => x.boxes);
  const quote = selected
    .map((x) => x.quote)
    .join('\n')
    .trim();
  return lines.length && quote ? { lines, page: lines[0].p, quote } : null;
}
export const makeMark = (sel, tint, note = '') => ({
  id: uid(),
  page: sel.page,
  lines: sel.lines,
  quote: sel.quote,
  tint,
  note,
});

export async function exported(book, doc) {
  const out = await PDFDocument.load(await readPDF(book.id), { updateMetadata: false });
  const ctx = out.context,
    used = new Map();
  for (const mark of book.marks) {
    const groups = new Map();
    for (const line of mark.lines) {
      if (!groups.has(line.p)) groups.set(line.p, []);
      groups.get(line.p).push(line);
    }
    if (!groups.size) groups.set(mark.page, []);
    for (const [pageNo, lines] of groups) {
      const vp = (await doc.getPage(pageNo)).getViewport({ scale: 1 });
      const transform = (x, y) => vp.convertToPdfPoint(x * vp.width, y * vp.height);
      const quads = lines.flatMap(({ x, y, w, h }) => [
        ...transform(x, y),
        ...transform(x + w, y),
        ...transform(x, y + h),
        ...transform(x + w, y + h),
      ]);
      let points = quads;
      if (!lines.length) {
        const row = (used.get(pageNo) || 0) % Math.max(1, Math.floor((vp.height - 30) / 25));
        used.set(pageNo, row + 1);
        points = [
          ...vp.convertToPdfPoint(vp.width - 28, 15 + row * 25),
          ...vp.convertToPdfPoint(vp.width - 8, 35 + row * 25),
        ];
      }
      const xs = points.filter((_, i) => i % 2 === 0),
        ys = points.filter((_, i) => i % 2);
      const rect = [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)];
      const c = palette[mark.tint]
        .slice(1)
        .match(/../g)
        .map((x) => parseInt(x, 16) / 255);
      const annotation = {
        Type: 'Annot',
        Subtype: lines.length ? 'Highlight' : 'Text',
        Rect: rect,
        C: c,
        Contents: PDFHexString.fromText(mark.note || ''),
        T: PDFString.of('RPDF'),
        NM: PDFString.of(mark.id + '-' + pageNo),
        F: 4,
      };
      if (lines.length) {
        annotation.QuadPoints = quads;
        annotation.CA = 0.58;
      } else annotation.Name = 'Comment';
      out.getPage(pageNo - 1).node.addAnnot(ctx.register(ctx.obj(annotation)));
    }
  }
  return out.save();
}
export function canvasFor(page, scale) {
  const vp = page.getViewport({ scale });
  const canvas = document.createElement('canvas');
  const dpr = Math.min(
    window.devicePixelRatio || 1,
    Math.sqrt(12e6 / (vp.width * vp.height)),
    10000 / Math.max(vp.width, vp.height),
  );
  canvas.width = Math.ceil(vp.width * dpr);
  canvas.height = Math.ceil(vp.height * dpr);
  canvas.className = 'pageCanvas';
  const layer = document.createElement('div');
  layer.className = 'textLayer';
  layer.style.setProperty('--total-scale-factor', String(scale));
  layer.style.setProperty('--scale-factor', String(scale));
  const render = page.render({ canvas, viewport: vp, transform: [dpr, 0, 0, dpr, 0, 0] });
  const text = new pdfjs.TextLayer({
    textContentSource: page.streamTextContent(),
    container: layer,
    viewport: vp,
  });
  return {
    canvas,
    layer,
    cancel() {
      render.cancel();
      text.cancel();
    },
    ready: Promise.all([render.promise, text.render()]),
  };
}
