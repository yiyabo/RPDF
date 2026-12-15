import {
  createElement,
  Library,
  BookOpen,
  PanelLeft,
  PanelRight,
  ChevronLeft,
  ChevronRight,
  ChevronDown,
  ChevronsUpDown,
  ArrowRight,
  ArrowUp,
  ArrowUpRight,
  Folder,
  FolderPlus,
  Star,
  StarOff,
  Plus,
  Minus,
  Search,
  Highlighter,
  Check,
  SquarePen,
  MessageSquare,
  Languages,
  Copy,
  Trash2,
  Ellipsis,
  X,
  ZoomIn,
  ZoomOut,
  Maximize2,
  Minimize2,
  Pencil,
  Globe,
  SlidersHorizontal,
  Grid2X2,
  List,
  FileText,
  Sparkles,
  ArrowUpDown,
  Clipboard,
  Download,
  Lock,
  FileSearch,
  AlignLeft,
  Sigma,
  Square,
  NotebookPen,
  Eraser,
  Scan,
  ChevronUp,
  Settings2,
} from 'lucide';

const icons = {
  Library,
  BookOpen,
  PanelLeft,
  PanelRight,
  ChevronLeft,
  ChevronRight,
  ChevronDown,
  ChevronsUpDown,
  ArrowRight,
  ArrowUp,
  ArrowUpRight,
  Folder,
  FolderPlus,
  Star,
  StarOff,
  Plus,
  Minus,
  Search,
  Highlighter,
  Check,
  SquarePen,
  MessageSquare,
  Languages,
  Copy,
  Trash2,
  Ellipsis,
  X,
  ZoomIn,
  ZoomOut,
  Maximize2,
  Minimize2,
  Pencil,
  Globe,
  SlidersHorizontal,
  Grid2X2,
  List,
  FileText,
  Sparkles,
  ArrowUpDown,
  Clipboard,
  Download,
  Lock,
  FileSearch,
  AlignLeft,
  Sigma,
  Square,
  NotebookPen,
  Eraser,
  Scan,
  ChevronUp,
  Settings2,
};
const cache = {};
export function icon(name) {
  return (cache[name] ??= createElement(icons[name], {
    width: 18,
    height: 18,
    'stroke-width': 1.8,
    'aria-hidden': 'true',
  }).outerHTML);
}
export const $ = (sel) => document.querySelector(sel);
export const $$ = (sel) => Array.from(document.querySelectorAll(sel));
export const esc = (s) =>
  String(s ?? '').replace(
    /[&<>"']/g,
    (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c],
  );
export const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
export const t = (cn, en) => (document.documentElement.lang === 'en' ? en : cn);
export function locale(pref) {
  document.documentElement.lang = (
    pref === 'system' ? navigator.language.startsWith('zh') : pref === 'zh'
  )
    ? 'zh-Hans'
    : 'en';
}
export const pageLabel = (p) => t('第 ' + p + ' 页', 'Page ' + p);
export const count = (n, cn, singular) => t(n + ' ' + cn, n + ' ' + singular + (n === 1 ? '' : 's'));
export const palette = ['#f3ca54', '#79c8a4', '#83b8ed', '#f19c92', '#b4a0e2'];
export const shades = ['#688ac1', '#cf925f', '#5e9d88', '#a385be', '#d47c85', '#7797a7'];
export function swatches(current, items = palette) {
  return items
    .map(
      (color, i) =>
        '<button data-color="' +
        i +
        '" style="--tone:' +
        color +
        '" class="dot ' +
        (current === i ? 'on' : '') +
        '" aria-label="' +
        t('颜色 ', 'Color ') +
        (i + 1) +
        '"></button>',
    )
    .join('');
}
export const tool = (id, image, label, on = false) =>
  '<button class="tool ' +
  (on ? 'on' : '') +
  '" data-act="' +
  id +
  '" title="' +
  esc(label) +
  '" aria-label="' +
  esc(label) +
  '">' +
  icon(image) +
  '</button>';
export const option = (id, image, name, detail = '') =>
  '<button data-opt="' +
  id +
  '">' +
  icon(image) +
  '<span>' +
  esc(name) +
  '</span>' +
  detail +
  '</button>';
export function menu(where, html, select) {
  const pop = $('#popup');
  const rect = where.getBoundingClientRect?.() || {
    left: where.clientX,
    bottom: where.clientY,
    top: where.clientY,
  };
  pop.innerHTML = html;
  pop.hidden = false;
  pop.style.left = clamp(rect.left, 8, window.innerWidth - pop.offsetWidth - 8) + 'px';
  pop.style.top = clamp(rect.bottom + 5, 8, window.innerHeight - pop.offsetHeight - 8) + 'px';
  pop.onclick = (e) => {
    const b = e.target.closest('[data-opt]');
    if (!b) return;
    pop.hidden = true;
    select(b.dataset.opt);
  };
}
let timer;
export function toast(message, delay = 3300) {
  const el = $('#toast');
  clearTimeout(timer);
  el.textContent = message;
  el.hidden = false;
  timer = setTimeout(() => (el.hidden = true), delay);
}
export function problem(e) {
  console.error(e);
  toast(
    t('操作失败，请重试。', 'Could not complete this action. ') + String(e?.message || e).slice(0, 180),
    5500,
  );
}
export const uid = () =>
  Array.from(crypto.getRandomValues(new Uint8Array(16)), (n) => n.toString(16).padStart(2, '0')).join(
    '',
  );
export function modal(title, fields, accept, submit, init = () => {}, extra = '') {
  const sheet = $('#sheet');
  if (sheet.open) sheet.close();
  $('#popup').hidden = true;
  sheet.innerHTML =
    '<form><header><h2>' +
    esc(title) +
    '</h2>' +
    tool('close', 'X', t('关闭', 'Close')) +
    '</header><section>' +
    fields +
    '</section><footer>' +
    extra +
    '<i></i><button type="button" data-close>' +
    t('取消', 'Cancel') +
    '</button><button class="primary" type="submit">' +
    esc(accept) +
    '</button></footer></form>';
  const form = sheet.querySelector('form');
  form.querySelectorAll('button:not([type])').forEach((b) => (b.type = 'button'));
  form
    .querySelectorAll('[data-close],[data-act="close"]')
    .forEach((b) => (b.onclick = () => sheet.close()));
  form.onsubmit = async (e) => {
    e.preventDefault();
    const b = form.querySelector('[type=submit]');
    b.disabled = true;
    try {
      if ((await submit(new FormData(form), form)) !== false && form.isConnected) sheet.close();
    } catch (e) {
      const error = form.querySelector('.error') || document.createElement('p');
      error.className = 'error';
      error.textContent = String(e.message || e);
      form.querySelector('section').append(error);
    } finally {
      b.disabled = false;
    }
  };
  init(form);
  sheet.showModal();
  form.querySelector('input[autofocus],textarea[autofocus]')?.focus();
}
export function confirmAction(title, message, fn) {
  modal(title, '<p>' + esc(message) + '</p>', t('确认移除', 'Remove'), fn, (f) =>
    f.querySelector('[type=submit]').classList.add('danger'),
  );
}
export function copy(text) {
  const temp = document.createElement('textarea');
  temp.value = text;
  temp.style.position = 'fixed';
  temp.style.left = '-5000px';
  document.body.append(temp);
  temp.select();
  const ok = document.execCommand('copy');
  temp.remove();
  if (!ok) navigator.clipboard?.writeText(text).catch(problem);
}
export function hills(canvas) {
  const w = (canvas.width = 1800),
    h = (canvas.height = 400);
  const c = canvas.getContext('2d');
  const sky = c.createLinearGradient(0, 0, 0, h);
  sky.addColorStop(0, '#daeae4');
  sky.addColorStop(1, '#fff1d8');
  c.fillStyle = sky;
  c.fillRect(0, 0, w, h);
  c.fillStyle = '#ed996a';
  c.beginPath();
  c.ellipse(1390, 152, (44 * (w / h) * canvas.clientHeight) / canvas.clientWidth, 44, 0, 0, Math.PI * 2);
  c.fill();
  for (const [i, color] of [
    '#ceded2',
    '#b4cfc4',
    '#90afa6',
    '#648e88',
    '#416f69',
    '#254e4c',
  ].entries()) {
    const level = (x) => {
      const t = x / w;
      return (
        h *
        (0.534 +
          i * 0.103 +
          0.099 * Math.sin(t * 12.6 + i * 2.2) +
          0.04 * Math.cos(t * 24 - i * 0.8) +
          0.021 * Math.sin(t * 56 + i) +
          0.009 * Math.cos(x * 0.125 - i) +
          0.005 * Math.sin(x * 0.75 + i * 2) -
          (t - 0.7) ** 2 * (1.3 + i * 0.6))
      );
    };
    c.fillStyle = color;
    c.beginPath();
    c.moveTo(0, h);
    for (let x = 0; x <= w; x++) c.lineTo(x, level(x));
    c.lineTo(w, h);
    c.fill();
    if (i >= 3)
      for (let x = 0; x <= w; x += 3) {
        const y = level(x),
          height = (1 + Math.abs(Math.sin(x * 83.1 + i)) ** 5 * 4) * (i - 2) * 3;
        c.beginPath();
        c.moveTo(x - 0.15 * height, y + 4);
        c.lineTo(x, y - height);
        c.lineTo(x + 0.15 * height, y + 4);
        c.fill();
      }
  }
  c.lineWidth = 1.8;
  c.strokeStyle = '#3d6159';
  for (let [x, y, s] of [
    [1116, 124, 12],
    [1170, 100, 9],
    [1200, 120, 7],
    [1235, 108, 6],
  ]) {
    c.beginPath();
    c.moveTo(x - s, y - s * 0.37);
    c.quadraticCurveTo(x - 0.32 * s, y - 0.31 * s, x, y + 0.2 * s);
    c.quadraticCurveTo(x + 0.3 * s, y - 0.36 * s, x + s, y - 0.5 * s);
    c.stroke();
  }
  const fog = c.createLinearGradient(0, 0, w, 0);
  fog.addColorStop(0.22, '#edf3ec');
  fog.addColorStop(0.4, 'rgba(237,243,236,.91)');
  fog.addColorStop(0.7, 'rgba(237,243,236,0)');
  c.fillStyle = fog;
  c.fillRect(0, 0, w, h);
}
