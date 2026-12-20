import test from 'node:test';
import assert from 'node:assert/strict';
import {
  groupTree,
  shelfSections,
  ensurePath,
  moveChildrenUp,
  selectedFiles,
  droppedFiles,
} from '../web/folders.js';

test('a group path is relative to its parent and counts distinct papers', () => {
  const groups = [{ id: 'old', name: 'Existing' }];
  const create = (name, parent) => ({ id: String(groups.length), name, parent });
  const first = ensurePath(groups, ['Papers', 'A', 'Review'], create);
  const second = ensurePath(groups, ['Papers', 'B', 'Review'], create);
  assert.notEqual(first.leaf, second.leaf);
  assert.deepEqual(first, ensurePath(groups, ['Papers', 'A', 'Review'], create));
  const books = [
    { id: 'one', groups: [first.leaf, second.leaf] },
    { id: 'two', groups: [first.root] },
  ];
  const tree = groupTree(groups, books);
  assert.equal(tree.counts.get(first.root), 2);
  assert.equal(tree.counts.get(first.leaf), 1);
  assert.equal(tree.label(second.leaf), 'Papers / B / Review');
  assert.equal(tree.contains(first.root, second.leaf), true);
  assert.equal(groupTree(groups, books, new Set([first.root])).visible.length, 2);
  assert.equal(tree.label('old'), 'Existing');
  const sections = shelfSections(
    groups,
    [
      { id: 'one', groups: [first.leaf] },
      { id: 'two', groups: [second.leaf] },
    ],
    first.root,
  );
  assert.deepEqual(
    sections.map((s) => s.title),
    ['A', 'B'],
  );
  const parent = groups.find((g) => g.name === 'A');
  ensurePath(groups, ['Papers', 'Review'], create);
  moveChildrenUp(groups, parent);
  assert.equal(groupTree(groups).label(first.leaf), 'Papers / Review (2)');
});

test('folder sections show a paper once and keep uncategorized entries visible', () => {
  const groups = [
    { id: 'p', name: 'Papers', parent: null },
    { id: 'a', name: 'A', parent: 'p' },
    { id: 'b', name: 'B', parent: 'p' },
  ];
  const sections = shelfSections(
    groups,
    [
      { id: '1', groups: ['a'] },
      { id: '2', groups: ['b'] },
      { id: '3', groups: [] },
    ],
    'p',
  );
  assert.deepEqual(
    sections.map((s) => [s.title, s.books.length]),
    [
      ['A', 1],
      ['B', 1],
      ['Uncategorized', 1],
    ],
  );
});

test('a dropped directory is drained in batches and can contain unreadable subfolders', async () => {
  let calls = 0;
  const file = (name) => ({ name, isFile: true, file: (cb) => cb({ arrayBuffer: () => name }) });
  function dir(name, batches) {
    return {
      name,
      isDirectory: true,
      createReader: () => ({
        readEntries(ok) {
          calls++;
          ok(batches.shift() || []);
        },
      }),
    };
  }
  const entry = dir('论文', [
    Array.from({ length: 100 }, (_, i) => file(i + '.PDF')),
    [
      file('x.txt'),
      file('.hidden.pdf'),
      dir('Reviews', [[file('test.pdf')]]),
      {
        name: 'denied',
        isDirectory: true,
        createReader() {
          throw Error();
        },
      },
    ],
  ]);
  const result = await droppedFiles({ items: [{ kind: 'file', webkitGetAsEntry: () => entry }] });
  assert.equal(calls, 5);
  assert.equal(result.items.length, 101);
  assert.equal(result.directory, true);
  assert.deepEqual(result.failed, ['论文/denied']);
  const nested = result.items.find((x) => x.path.length === 2);
  assert.deepEqual(nested.path, ['论文', 'Reviews']);
  assert.equal(await nested.file.arrayBuffer(), 'test.pdf');
});

test('picker and plain file fallback preserve relative locations', async () => {
  const pdf = { name: 'x.Pdf', webkitRelativePath: '研究/Review/x.Pdf' };
  const files = selectedFiles([pdf, { name: 'y.pdf', webkitRelativePath: '研究/.private/y.pdf' }], true);
  assert.deepEqual(files.items, [{ file: pdf, path: ['研究', 'Review'] }]);
  assert.deepEqual(await droppedFiles({ items: [], files: [pdf] }), files);
  assert.equal(selectedFiles([{ name: 'one.pdf' }]).directory, false);
});
