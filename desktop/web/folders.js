// Group membership lives on the direct folder only. Derive the ancestor
// counts from those memberships so a paper in two branches counts once.
export function groupTree(groups, books = [], collapsed = new Set()) {
  const byId = new Map(groups.map((g) => [g.id, g]));
  const children = new Map();
  const paths = new Map();
  const counts = new Map();
  const visible = [];
  for (const g of groups) {
    const parent = byId.has(g.parent) ? g.parent : null;
    if (!children.has(parent)) children.set(parent, []);
    children.get(parent).push(g);
  }
  const stack = (children.get(null) || []).map((group) => ({ group, path: [], show: true })).reverse();
  while (stack.length) {
    const { group, path, show } = stack.pop();
    if (paths.has(group.id)) continue;
    const ids = path.concat(group.id);
    paths.set(group.id, ids);
    const nested = children.get(group.id) || [];
    if (show) visible.push({ group, depth: path.length, branch: nested.length > 0 });
    for (let i = nested.length - 1; i >= 0; i--)
      stack.push({ group: nested[i], path: ids, show: show && !collapsed.has(group.id) });
  }
  for (const book of books) {
    const seen = new Set();
    for (const id of book.groups) for (const parent of paths.get(id) || []) seen.add(parent);
    for (const id of seen) counts.set(id, (counts.get(id) || 0) + 1);
  }
  return {
    visible,
    counts,
    children(parent) {
      return children.get(parent) || [];
    },
    label(id) {
      return (paths.get(id) || []).map((p) => byId.get(p).name).join(' / ');
    },
    contains(scope, id) {
      return paths.get(id)?.includes(scope) || false;
    },
  };
}

export function shelfSections(groups, books, scope) {
  const tree = groupTree(groups, books);
  if (scope === 'starred') return books.length ? [{ id:'starred', folder:null, title:'Starred', path:'', books }] : [];
  const current = groups.find((g) => g.id === scope);
  const targets = current ? tree.children(current.id) : groups.filter((g) => !g.parent);
  const remaining = [...books], sections = [];
  if (current && books.some((book) => book.groups.includes(current.id))) {
    const direct = books.filter((book) => book.groups.includes(current.id));
    const ids = new Set(direct.map((book) => book.id));
    remaining.splice(0, remaining.length, ...remaining.filter((book) => !ids.has(book.id)));
    sections.push({ id:current.id+'-direct', folder:current, title:current.name, path:tree.label(current.id), books:direct });
  }
  for (const folder of targets) {
    const selected = remaining.filter((book) => book.groups.some((id) => tree.contains(folder.id, id)));
    if (!selected.length) continue;
    const ids = new Set(selected.map((book) => book.id));
    remaining.splice(0, remaining.length, ...remaining.filter((book) => !ids.has(book.id)));
    sections.push({ id:folder.id, folder, title:folder.name, path:tree.label(folder.id), books:selected });
  }
  if (remaining.length) sections.push({ id:'uncategorized', folder:null, title:'Uncategorized', path:'', books:remaining });
  return sections;
}

export const sameName = (a, b) => a.normalize() === b.normalize();

export function moveChildrenUp(groups, parent) {
  for (const g of groups.filter((item) => item.parent === parent.id)) {
    g.parent = parent.parent;
    const name = g.name;
    let suffix = 2;
    while (
      groups.some(
        (other) =>
          other !== parent && other !== g && other.parent === g.parent && sameName(other.name, g.name),
      )
    )
      g.name = name + ' (' + suffix++ + ')';
  }
}

export function ensurePath(groups, parts, create) {
  let parent, root;
  for (const name of parts) {
    let group = groups.find((g) => g.parent === parent && sameName(g.name, name));
    if (!group) {
      group = create(name, parent);
      groups.push(group);
    }
    parent = group.id;
    root ??= parent;
  }
  return { root, leaf: parent };
}

const pdfName = (name) => /\.pdf$/i.test(name);
const hidden = (name) => !name || name.startsWith('.') || name === '__MACOSX';
export function selectedFiles(files, directory = false) {
  const result = { items: [], directory, failed: [] };
  for (const file of files) {
    const path = (file.webkitRelativePath || '').split('/').slice(0, -1);
    if (path.length) result.directory = true;
    if (path.some(hidden) || hidden(file.name)) continue;
    if (pdfName(file.name)) result.items.push({ file, path });
    else if (!path.length && !directory) result.failed.push(file.name);
  }
  return result;
}

// Capture every handle before the synchronous drop handler returns.
// A directory reader can split its children into several batches.
export async function droppedFiles(transfer) {
  const handles = Array.from(transfer.items || [])
    .filter((item) => item.kind === 'file')
    .map((item) => {
      const entry = item.webkitGetAsEntry?.() || item.getAsEntry?.();
      return { entry, file: entry?.isDirectory ? null : item.getAsFile?.() };
    });
  if (!handles.length) return selectedFiles(Array.from(transfer.files || []));
  const result = { items: [], directory: false, failed: [] };
  async function visit(entry, path, file) {
    const name = entry?.name || file?.name;
    if (hidden(name)) return;
    try {
      if (entry?.isDirectory) {
        result.directory = true;
        const dir = entry.createReader();
        const children = [];
        for (;;) {
          const page = await new Promise((resolve, reject) => dir.readEntries(resolve, reject));
          if (!page.length) break;
          children.push(...page);
        }
        children.sort((a, b) => a.name.localeCompare(b.name));
        for (const child of children) await visit(child, path.concat(name));
      } else if (pdfName(name)) {
        // Read one document at a time, releasing its bytes before the next.
        const source = file || {
          name,
          async arrayBuffer() {
            const f = await new Promise((resolve, reject) => entry.file(resolve, reject));
            return f.arrayBuffer();
          },
        };
        result.items.push({ file: source, path });
      } else if (!path.length) result.failed.push(name);
    } catch {
      result.failed.push([...path, name].join('/'));
    }
  }
  for (const { entry, file } of handles) await visit(entry, [], file);
  return result;
}
