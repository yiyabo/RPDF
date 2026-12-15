import test from 'node:test';
import assert from 'node:assert/strict';
import { PDFDocument, StandardFonts } from 'pdf-lib';
import {
  decodePage,
  pageMessages,
  batches,
  repair,
  plateAboveCaption,
  consolidate,
  pairPDF,
  sourceOf,
} from '../web/layout.js';

test('preserve valid blocks, reject empty and unknown responses', () => {
  const data = decodePage(
    '~~~json\n{"blocks":[{"kind":"figure","box":[15,10,800,400]},{"kind":"caption","text":"图 1"}]}\n~~~',
  );
  assert.equal(data.length, 2);
  assert.deepEqual(data[0].box, [15, 10, 800, 400]);
  for (const s of [
    '',
    '{"blocks":[]}',
    '{"blocks":[{"kind":"tex","text":"abc"}]}',
    '{"blocks":[{"kind":"heading","text":""}]}',
    '{"blocks":[',
  ])
    assert.throws(() => decodePage(s));
});
test('translation repair uses stable IDs; reject missing or duplicate snippets', () => {
  const blocks = [
    { kind: 'heading', text: 'Introduction' },
    { kind: 'paragraph', text: '已翻译' },
    { kind: 'paragraph', text: 'This paragraph is written in the source language.' },
  ];
  const [group] = batches(blocks, '简体中文');
  assert.deepEqual(
    group.map((x) => x.id),
    ['0', '2'],
  );
  repair(
    blocks,
    group,
    JSON.stringify({
      items: [
        { id: '0', translation: '错' },
        { id: 0, translation: '重复' },
        { id: 2, translation: '这段原文已经翻译。' },
      ],
    }),
    '简体中文',
  );
  assert.deepEqual(
    blocks.map((x) => x.text),
    ['Introduction', '已翻译', '这段原文已经翻译。'],
  );
});
test('vision prompt includes only the chosen page and explicit glossary', () => {
  const spec = {
    language: 'English',
    pages: 7,
    terms: 'fog = mist',
    key: 'private-marker',
    notes: 'no annotations',
  };
  const text = pageMessages(spec, 4, 'page four', null);
  assert.equal(typeof text[1].content, 'string');
  assert.equal(text[1].content.includes('page four'), true);
  const vision = pageMessages(spec, 4, 'page four', 'data:image/jpeg;base64,eA==');
  assert.equal(vision[1].content[0].type, 'image_url');
  assert.doesNotMatch(JSON.stringify(vision), /private-marker|no annotations/);
  assert.match(vision[0].content, /fog = mist/);
});
test('caption coordinates supersede fragmented figure predictions', () => {
  const vp = {
    rotation: 0,
    width: 1000,
    height: 1000,
    scale: 1,
    convertToViewportPoint: () => [57, 510],
  };
  const b = plateAboveCaption(
    [
      { str: 'Article doi.org/' },
      { str: 'Fig. 1 | caption', transform: [1, 0, 0, 1, 57, 510], height: 11 },
    ],
    vp,
  );
  const plate = consolidate(
    [
      { kind: 'figure' },
      { kind: 'paragraph', text: 'a' },
      { kind: 'figure' },
      { kind: 'caption', text: '图 1' },
    ],
    b,
  );
  assert.equal(plate.length, 2);
  assert.deepEqual(plate[0].box, [46, 54, 954, 496]);
});
test('continuation pages repeat their original page and bad mapping is rejected', async () => {
  async function make(n) {
    const pdf = await PDFDocument.create(),
      font = await pdf.embedFont(StandardFonts.Helvetica);
    for (let i = 0; i < n; i++) pdf.addPage([595, 842]).drawText('page ' + i, { font, x: 30, y: 30 });
    return pdf.save();
  }
  assert.deepEqual(
    [1, 2, 3, 4].map((n) => sourceOf([1, 3, 4], n)),
    [0, 0, 1, 2],
  );
  const a = await make(2),
    b = await make(3);
  const paired = await PDFDocument.load(await pairPDF(a, b, [1, 3]));
  assert.equal(paired.getPageCount(), 3);
  assert.equal(paired.getPage(1).getWidth(), 1196);
  await assert.rejects(() => pairPDF(a, b, [1, 1]), /MAP/);
});
