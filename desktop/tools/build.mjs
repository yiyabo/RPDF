import { createHash } from 'node:crypto';
import { build } from 'esbuild';
import { cp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const check = process.argv.includes('--check');
const out = 'dist',
  pdf = 'node_modules/pdfjs-dist',
  res = '../Resources';
await rm(out, { recursive: true, force: true });
await mkdir(out, { recursive: true });
async function copy(src, name) {
  await cp(src, join(out, name), { recursive: true });
}
for (const name of ['index.html', 'style.css']) await copy('web/' + name, name);
for (const [source, name] of [
  ['pdf.min.mjs', 'pdf.js'],
  ['pdf.worker.min.mjs', 'pdf.worker.js'],
  ['pdf.renderer.min.mjs', 'pdf.renderer.js'],
]) {
  await copy(pdf + '/legacy/build/' + source, name);
}
for (const dir of ['cmaps', 'standard_fonts', 'wasm', 'iccs']) await copy(pdf + '/' + dir, dir);
// These three JPEGs come from the same 290 x 400 PDF.js thumbnail routine
// as imported books. Never parse the full sample papers just to draw Home.
const samples = JSON.parse(await readFile('samples/index.json', 'utf8'));
for (const [name, sample] of Object.entries(samples)) {
  const file = name + '.pdf';
  const data = await readFile(join(res, file));
  if (createHash('sha256').update(data).digest('hex') !== sample.sha256)
    throw Error('Refresh the sample cover and metadata for ' + file);
  await copy(join(res, file), file);
  sample.cover =
    'data:image/jpeg;base64,' + (await readFile('samples/' + name + '.jpg')).toString('base64');
}
await writeFile(join(out, 'samples.json'), JSON.stringify(samples));
await copy(join(res, 'Typeset'), 'Typeset');
const render = await readFile(res + '/Typeset/render.js', 'utf8');
const split = render.indexOf('function node(');
if (split < 0) throw Error('Missing Markdown renderer boundary');
await writeFile(out + '/math.js', render.slice(0, split) + '\nwindow.renderMathText=markdown;');
await copy('native/icons/icon.png', 'icon.png');
let legal = await readFile('../THIRD_PARTY_NOTICES.txt', 'utf8');
for (const file of [
  'pdfjs-dist/LICENSE',
  'pdf-lib/LICENSE.md',
  '@pdf-lib/standard-fonts/LICENSE.md',
  '@pdf-lib/upng/LICENSE',
  'tslib/LICENSE.txt',
  'pako/LICENSE',
  'lucide/LICENSE',
  'pdfjs-dist/standard_fonts/LICENSE_FOXIT',
  'pdfjs-dist/standard_fonts/LICENSE_LIBERATION',
  'pdfjs-dist/iccs/LICENSE',
  'pdfjs-dist/cmaps/LICENSE',
  'pdfjs-dist/wasm/LICENSE_JBIG2',
  'pdfjs-dist/wasm/LICENSE_OPENJPEG',
  'pdfjs-dist/wasm/LICENSE_PDFJS_JBIG2',
  'pdfjs-dist/wasm/LICENSE_PDFJS_OPENJPEG',
  'pdfjs-dist/wasm/LICENSE_PDFJS_QCMS',
  'pdfjs-dist/wasm/LICENSE_PDFJS_QUICKJS',
  'pdfjs-dist/wasm/LICENSE_QCMS',
  'pdfjs-dist/wasm/LICENSE_QUICKJS',
]) {
  legal += '\n\n' + file + '\n\n' + (await readFile('node_modules/' + file, 'utf8'));
}
await writeFile(out + '/notices.txt', legal);
await build({
  entryPoints: ['web/app.js'],
  bundle: true,
  format: 'esm',
  outdir: out,
  splitting: true,
  chunkNames: '[name]-[hash]',
  minify: !check,
  target: ['chrome110', 'safari16.4'],
  define: { __CHECK__: String(check) },
  external: ['./pdf.js'],
  legalComments: 'inline',
});
