// Local assets only. Start fetching while the first AI request is in flight.
const pending = new Map();
function asset(path) {
  if (!pending.has(path)) {
    pending.set(
      path,
      new Promise((resolve, reject) => {
        const css = path.endsWith('.css');
        const el = document.createElement(css ? 'link' : 'script');
        if (css) {
          el.rel = 'stylesheet';
          el.href = path;
        } else {
          el.src = path;
        }
        el.onload = () => resolve();
        el.onerror = () => {
          pending.delete(path);
          el.remove();
          reject(new Error('Could not load ' + path));
        };
        document.head.append(el);
      }),
    );
  }
  return pending.get(path);
}

export async function prepareReplies() {
  await Promise.all([
    asset('Typeset/katex.min.css'),
    asset('Typeset/katex.min.js'),
    asset('Typeset/markdown-it.js'),
    asset('Typeset/reveal.js'),
  ]);
  await asset('math.js');
}

export function paintReply(host, row) {
  if (window.renderMathText && window.renderReply) {
    window.renderReply(host, row, window.renderMathText);
  } else {
    // Display the first token without blocking on typesetting or interpreting HTML.
    host.textContent = row.output || '';
  }
}
