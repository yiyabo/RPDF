// Browser mode exists for interaction tests. Desktop persists copies and an atomic index in Rust.
export const native = globalThis.__TAURI__?.core;
const pdfs = new Map();
export const call = (name, payload) => native.invoke(name, payload);
export async function storePDF(data) {
  if (native) return call('store_pdf', new Uint8Array(data));
  const id = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', data)), (n) =>
    n.toString(16).padStart(2, '0'),
  ).join('');
  pdfs.set(id, data.slice());
  return id;
}
// Keep the on-disk library format identical to imported books (including cover).
export async function loadExamples() {
  const response = await fetch('samples.json');
  if (!response.ok) throw Error('Missing sample metadata');
  const samples = await response.json();
  if (native) {
    await call('seed_samples');
  } else {
    // Browser-only tests have no native documents folder.
    for (const [file, sample] of Object.entries(samples)) {
      const data = new Uint8Array(await (await fetch(file + '.pdf')).arrayBuffer());
      if ((await storePDF(data)) !== sample.sha256) throw Error('Sample mismatch');
    }
  }
  return samples;
}
export function libraryBook(id, title, pages, cover) {
  return { id, title, pages, groups: [], page: 1, offset: 0, zoom: null, marks: [], star: false, cover };
}
export async function readPDF(id) {
  if (native) return new Uint8Array(await call('read_pdf', { id }));
  return pdfs.get(id).slice();
}
export async function forget(id) {
  if (native) await call('forget_pdf', { id });
  else pdfs.delete(id);
}
export async function load() {
  const data = native ? await call('read_library') : null;
  if (!data) return null;
  const parsed = JSON.parse(data);
  if (!Array.isArray(parsed.books) || !Array.isArray(parsed.groups) || parsed.version !== 1)
    throw Error('Invalid library');
  return parsed;
}
let chain = Promise.resolve();
export function save(library) {
  const data = JSON.stringify(library);
  const next = chain.then(() => (native ? call('save_library', { data }) : undefined));
  chain = next.catch(() => {});
  return next;
}
export async function saveAs(data, name) {
  if (native) return call('export_pdf', data);
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([data], { type: 'application/pdf' }));
  a.download = name + '.pdf';
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 30000);
  return true;
}
