import { $, $$, pageLabel } from './ui.js';
import { native, call, load } from './store.js';
import { parse, exported, pageText } from './document.js';
import { pairPDF } from './layout.js';
import { readPDF } from './store.js';
import { send } from './provider.js';
import { prepareReplies } from './richText.js';

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
export async function smoke({ library, reader, ai, write, drawHome, initLang, importFiles }) {
  const checked = [];
  const assert = (test, label) => {
    if (!test) throw Error(label + ' after ' + checked.join(', '));
    checked.push(label);
    console.log('PASS', label);
  };
  async function until(fn, label) {
    for (let i = 0; i < 220; i++) {
      if (fn()) return;
      await wait(65);
    }
    throw Error(
      'Timed out: ' +
        label +
        '; ' +
        ($('#toast').textContent || '') +
        ' ' +
        ($('#paper').innerText || '').slice(0, 120),
    );
  }
  const finish = (report) => {
    document.body.dataset.result = report;
    if (native) call('smoke_status', { report });
  };
  try {
    const hills = library.books.find((b) => b.pages === 3);
    assert(library.books.length === 3 && hills, 'three local PDFs');
    initLang('zh');
    drawHome();
    assert($('#shelf h1').textContent === '全部文档', 'Chinese');
    initLang('en');
    drawHome();
    assert($('#shelf h1').textContent === 'All Documents', 'English');
    await until(() => $('#books .cover img')?.naturalWidth > 0, 'visible library cover');
    assert(!window.renderMathText && !ai.full, 'library does not start rich text or full translation');
    await reader.open(hills);
    await until(() => $('[data-page="1"][data-ready] .textLayer span'), 'PDF rendering');
    const p = reader.pages[0];
    assert(p.el.querySelector('canvas').width > 250, 'page pixels');
    assert(!window.renderMathText && !ai.full, 'plain reading does not load AI rendering');
    const text = await pageText(reader.doc, 1);
    assert(text.includes('时间有两种走法'), 'Chinese text extraction');
    if (hills.marks.length) {
      assert(
        hills.marks[0].note === 'RPDF smoke note' &&
          library.groups.some((g) => g.name === 'Smoke group' && hills.groups.includes(g.id)),
        'persisted marks and groups after restart',
      );
      assert(hills.marks[0].lines.length > 1, 'persisted line geometry');
      const restored = library.groups.find((g) => g.name === 'Archive');
      assert(
        restored && library.groups.some((g) => g.parent === restored.id && hills.groups.includes(g.id)),
        'restored nested folder membership',
      );
      if (native) {
        await ai.translatePDF();
        assert(ai.full.engine?.ready && !ai.full.installing, 'XeLaTeX ready on restart');
        assert(
          ai.full.state?.pages.length === 3 &&
            ai.full.state?.map?.starts.length === 3 &&
            ai.full.spec.mode === 'vision' &&
            ai.full.spec.terms === 'mist = 雾',
          'restored full translation and glossary after restart',
        );
        const bytes = new Uint8Array(await call('read_edition', { spec: ai.full.spec }));
        const reopened = await parse(bytes);
        assert(
          (await pageText(reopened, 1)).replace(/\s/g, '').includes('连续译文'),
          'reopen typeset PDF without API',
        );
        await reopened.loadingTask.destroy();
        $('#full-dialog').close();
      }
      reader.remove(hills.marks[0]);
      $('#sheet form').requestSubmit();
      await wait(150);
      assert(hills.marks.length === 0, 'remove entire annotation');
      await write();
      finish('PASS restart: ' + checked.join(', '));
      return;
    }
    const spans = Array.from(p.el.querySelectorAll('.textLayer span')).filter(
      (e) => e.firstChild?.nodeType === 3,
    );
    const start = spans.find((x) => x.textContent.includes('时间有两种走法'));
    const end = spans.find((x) => x.textContent.includes('鞋底'));
    assert(start && end, 'live text layer');
    if (native) {
      const url = await call('smoke_url');
      ai.settings();
      const f = $('#sheet form');
      f.vendor.value = 'Custom';
      f.vendor.dispatchEvent(new Event('change'));
      f.url.value = url;
      f.model.value = 'fixture';
      f.requestSubmit();
      await until(() => !$('#sheet').open && ai.ready, 'model settings');
      reader.showTab('translate');
      $('#lang').value = 'English';
      $('#lang').dispatchEvent(new Event('change'));
      $('#auto').click();
      assert(ai.config.auto, 'opt-in auto translation');
    }
    const range = new Range();
    range.setStart(start.firstChild, 0);
    range.setEnd(end.firstChild, end.textContent.length);
    const s = window.getSelection();
    s.removeAllRanges();
    s.addRange(range);
    reader.offer();
    assert(reader.selection?.lines.length >= 2 && !$('#palette').hidden, 'multi-line selection');
    const quote = reader.selection.quote;
    if (native) {
      await until(() => ai.translation?.done, 'inline response');
      const card = $('#floating'),
        bar = $('#palette');
      assert(card.textContent.includes('In the mountains') && !card.hidden, 'inline translation text');
      const before = bar.getBoundingClientRect().top;
      $('#scroll').scrollTop += 120;
      await until(
        () => Math.abs(before - bar.getBoundingClientRect().top) > 50,
        'selection follows scrolling',
      );
      const box = range.getBoundingClientRect();
      const visibleAndClear = (el) => {
        const b = el.getBoundingClientRect();
        return (
          !el.hidden &&
          b.height > 0 &&
          (b.bottom <= box.top + 1 ||
            b.top >= box.bottom - 1 ||
            b.right <= box.left ||
            b.left >= box.right)
        );
      };
      assert(
        visibleAndClear(card) && visibleAndClear(bar),
        'translation and toolbar clear of selection after scrolling',
      );
      $('#auto').click();
    }
    $('#palette [data-color="1"]').click();
    assert(hills.marks.length === 1 && hills.marks[0].quote === quote, 'single grouped highlight');
    reader.edit(hills.marks[0]);
    $('#sheet textarea').value = 'RPDF smoke note';
    $('#sheet form').requestSubmit();
    await wait(150);
    assert(hills.marks[0].note === 'RPDF smoke note', 'annotation editor');
    const out = await exported(hills, reader.doc);
    const copy = await parse(out),
      annots = await (await copy.getPage(1)).getAnnotations();
    assert(
      annots.some((a) => a.subtype === 'Highlight' && a.contentsObj?.str === 'RPDF smoke note'),
      'export and reopen annotated PDF',
    );
    await copy.loadingTask.destroy();
    reader.go(2);
    await wait(180);
    assert(reader.page === 2, 'page navigation');
    reader.toggleFocus();
    assert(!library.left && !library.right, 'focus mode');
    reader.toggleFocus();
    reader.find();
    await reader.search('石头', reader.findID);
    assert(reader.findHits.length >= 2, 'document search');
    reader.closeSearch();
    await prepareReplies();
    const html = window.renderMathText('Test \\(x^2\\) [Page 2] <img src=x>');
    assert(
      html.includes('katex') && html.includes('data-page="2"') && !html.includes('<img'),
      'local math and references',
    );
    reader.showTab('chat');
    const sample = { id: 'motion', prompt: 'Test', output: '', hint: 'Sample' };
    ai.history.push(sample);
    ai.transcript();
    const answer = $('#thread .md');
    sample.output = '山间的风 🌊';
    ai.transcript();
    const moving = !document.hidden && !matchMedia('(prefers-reduced-motion: reduce)').matches;
    const animations = answer.getAnimations({ subtree: true });
    assert(
      moving ? animations.length > 1 : animations.length === 0,
      'staggered text respects reduced motion',
    );
    const paragraph = answer.firstChild;
    sample.output += ' \\(x^';
    ai.transcript();
    assert(!answer.textContent.includes('x^'), 'hold a split formula');
    sample.output += '2\\) [Page 2]';
    sample.done = true;
    ai.transcript();
    assert(
      (!moving || paragraph === answer.firstChild) &&
        answer.querySelector('.katex') &&
        !answer.querySelector('.katex [data-rpdf-run]') &&
        answer.querySelector('[data-page="2"]'),
      'stable text, atomic math and clickable citations',
    );
    await until(() => !answer.querySelector('[data-rpdf-run]'), 'animation cleanup');
    const expected = document.createElement('div');
    expected.innerHTML = window.renderMathText(sample.output);
    assert(answer.innerHTML === expected.innerHTML, 'settled text matches Markdown');
    ai.history.pop();
    ai.refresh();
    if (native) {
      reader.showTab('translate');
      $('[data-full]').click();
      await until(() => ai.full, 'on-demand full translator');
      const job = ai.full;
      await until(() => job.state && !job.state.pages.length, 'open full translation');
      await until(() => job.engine && !job.probing, 'engine check');
      if (!job.engine.ready) {
        assert(
          !job.installing && !job.engine.detected && job.engine.bytes > 0,
          'first use requires consent',
        );
        $('#full-dialog [data-act=later-tex]').click();
        assert(!job.installing && job.deferred, 'can postpone setup');
        $('#full-dialog [data-act=install-tex]').click();
        assert(
          job.installing && $('#full-dialog [data-act=start]').disabled,
          'install without sending PDF',
        );
        for (let i = 0; i < 6000 && job.installing; i++) await wait(100);
        assert(
          job.engine.ready && job.engine.managed && job.progress.done > 0,
          'private XeLaTeX install ' + job.setupError,
        );
      }
      assert(job.state.compiler && $('#full-dialog').open, 'XeLaTeX available');
      $('#full-language').value = '简体中文';
      $('#full-language').dispatchEvent(new Event('change'));
      $('#full-terms').value = 'mist = 雾';
      $('#full-terms').dispatchEvent(new Event('input'));
      $('#full-dialog button[data-mode=vision]').click();
      await until(() => job.state, 'select vision');
      const first = job.start();
      await until(() => job.state.pages.length > 0 || !job.busy, 'cache one page ' + job.message);
      job.stop();
      await first;
      assert(
        job.state.pages.length > 0 && job.state.pages.length < 3,
        'pause and persist first page ' + job.message,
      );
      await job.start();
      const spec = job.spec;
      const map = job.state.map;
      assert(
        map?.figures === 3 && map.equations === 3 && map.starts.length === 3,
        'compiled three translated pages, figures and equations ' + job.message,
      );
      const translated = new Uint8Array(await call('read_edition', { spec }));
      const pair = await pairPDF(await readPDF(hills.id), translated, map.starts);
      const check = await parse(pair);
      const line = (await pageText(check, 1)).replace(/\s/g, '');
      assert(
        check.numPages >= 3 && line.includes('连续译文') && line.includes('时间有两种走法'),
        'bilingual PDF with selectable source and translation',
      );
      await check.loadingTask.destroy();
      $('#full-dialog button[data-act=parallel]').click();
      await until(() => $('#edition-paper .textLayer span'), 'bilingual preview');
      assert(!!$('#edition[open] [data-act=parallel][aria-pressed=true]'), 'preview opened');
      $('#edition [data-act=translation]').click();
      await until(
        () => $('#edition [data-act=translation][aria-pressed=true]') && $('#edition .textLayer span'),
        'switch to translation',
      );
      $('#edition [data-act=close]').click();
      await wait(200);
      await job.show();
      await job.start();
      assert(job.state.map?.equations === 3, 'typeset again from cache');
      $('#full-dialog').close();
    }
    reader.home();
    const fixture = (name) => ({
      name: 'copy.PDF',
      webkitRelativePath: 'Archive/' + name + '/copy.PDF',
      arrayBuffer: () => readPDF(hills.id),
    });
    const files = [
      fixture('Theory'),
      fixture('Data'),
      { name: 'ignored.txt', webkitRelativePath: 'Archive/ignored.txt' },
    ];
    await importFiles(files);
    const folders = library.groups.length;
    await importFiles(files);
    const root = library.groups.find((g) => g.name === 'Archive');
    assert(
      root && library.groups.length === folders && library.books.length === 3 && !reader.active,
      'folder reimport is idempotent',
    );
    assert(
      library.groups.filter((g) => g.parent === root.id && hills.groups.includes(g.id)).length === 2 &&
        $('#total').textContent === '1',
      'one PDF in two branches counted once',
    );
    const flip = () => $('#library .folder.active [data-act=collapse]').click();
    flip();
    assert(!$('#library [title="Archive / Data"]'), 'collapse imported folders');
    flip();
    assert(
      $('#library [title="Archive / Data"]') && $('.import-report'),
      'expand imported folders and show report',
    );
    const g = { id: 'smoke', name: 'Smoke group', color: 1 };
    library.groups.push(g);
    hills.groups.push(g.id);
    await write();
    if (native) {
      assert(
        JSON.parse(await call('read_library')).books.find((b) => b.id === hills.id).marks.length === 1,
        'native library write',
      );
      const url = await call('smoke_url');
      if (url) {
        const profile = { model: 'fixture', auth: 'none', url, stream: true };
        const job = { id: 'smoke-chat' };
        const resp = await send(profile, [{ role: 'user', content: 'Test the local connection.' }], job);
        assert(resp.includes('叶子'), 'loopback streaming via native IPC');
        const translated = await send(
          { ...profile, stream: false },
          [
            { role: 'system', content: '学术译者' },
            { role: 'user', content: '鞋底沾满了松针' },
          ],
          { id: 'smoke-translate' },
        );
        assert(translated.includes('Pine needles'), 'loopback JSON translation');
      } else throw Error('Missing fixture URL');
    }
    finish('PASS interactive: ' + checked.join(', '));
  } catch (e) {
    finish(
      'FAIL ' +
        String(e.message || e) +
        ' ' +
        String(e.stack).slice(0, 1700) +
        ' checks: ' +
        checked.join(', '),
    );
  }
}
