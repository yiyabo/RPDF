// One renderer for the Mac WebView and the Windows/Linux reader.
// Source text is always available for copying. Only the newest glyphs fade in.
(() => {
    "use strict";
    const replies = new WeakMap();
    const reduced = matchMedia("(prefers-reduced-motion: reduce)");
    const graphemes = typeof Intl.Segmenter === "function"
        ? new Intl.Segmenter(undefined, {granularity:"grapheme"}) : null;
    const active = new Set();
    const atomic = ".inline,.formula,.ref,pre,code";
    const run = "data-rpdf-run";

    // Hold an unfinished formula across network chunks. A final answer always
    // goes through the unmodified Markdown renderer, including unmatched input.
    function readyPrefix(text) {
        const opens = /\x60{3}|\x60|\\\(|\\\[|\\begin\{(?:equation\*?|align\*?|gather\*?|multline\*?)\}|(?<!\\)\$\$|(?<!\\)\$(?![\s\d])/g;
        for (let m; (m = opens.exec(text));) {
            const token = m[0];
            const close = token === "\\(" ? "\\)" : token === "\\[" ? "\\]" : token.replace("begin","end");
            const end = text.indexOf(close,opens.lastIndex);
            if (end < 0) {
                if (token.startsWith("\x60")) return text;
                if (token === "$" && text.slice(m.index).includes("\n")) continue;
                return text.slice(0,m.index);
            }
            opens.lastIndex = end + close.length;
        }
        return text.endsWith("\\") ? text.slice(0,-1) : text;
    }

    // Preserve completed blocks and running animations when a new delta lands.
    // A temporary span represents one text node until all its fragments settle.
    function patch(parent, template, additions) {
        let old = parent.firstChild;
        for (const next of Array.from(template.childNodes)) {
            const after = old?.nextSibling;
            if (old?.isEqualNode(next)) { old = after; continue; }
            const replace = node => old ? old.replaceWith(node) : parent.appendChild(node);
            if (next.nodeType === Node.TEXT_NODE) {
                const prior = old?.textContent || "";
                const tail = next.data.slice(prior.length);
                // A network boundary can fall inside an emoji or combining sequence.
                const joined = prior && tail && (/^[\p{M}\p{Emoji_Modifier}\u200d]/u.test(tail) || prior.endsWith("\u200d"));
                const wasText = !old || old.nodeType === Node.TEXT_NODE || old.hasAttribute(run);
                if (!wasText || joined || !next.data.startsWith(prior) || !next.data.trim()) {
                    replace(next);
                } else if (tail) {
                    let container = old;
                    if (!old?.hasAttribute?.(run)) {
                        container = document.createElement("span");
                        container.setAttribute(run,"");
                        container.textContent = prior;
                        replace(container);
                    }
                    additions.push({node:container,tail});
                }
            } else if (next.matches(atomic)) {
                replace(next);
                if (!old) additions.push({node:next});
            } else {
                let block = old;
                if (!old || !old.cloneNode(false).isEqualNode(next.cloneNode(false))) {
                    block = next.cloneNode(false);
                    replace(block);
                }
                patch(block,next,additions);
            }
            old = after;
        }
        while (old) {
            const after = old.nextSibling;
            old.remove();
            old = after;
        }
    }

    function settle(state) {
        clearTimeout(state.cleanup);
        for (const animation of state.animations) animation.cancel();
        state.animations.clear();
        active.delete(state);
        for (const span of state.host.querySelectorAll('['+run+']')) span.replaceWith(span.textContent);
        state.next = 0;
    }

    function reveal(state, additions) {
        if (!additions.length) return;
        const now = performance.now();
        const length = additions.reduce((n,a)=>n+(a.tail?.length || 1),0);
        // Individual graphemes at normal speeds, small groups for a burst.
        // Keep the animation backlog bounded even for non-streaming providers.
        const stride = Math.max(1,Math.ceil(length/48));
        const pieces = [];
        // Bound work for a large paste or an entire formatted table in one packet.
        const skip = Math.max(0, additions.length - 48);
        for (const [index,{node,tail}] of additions.entries()) {
            if (index < skip) {
                if (tail) node.append(tail);
                continue;
            }
            if (!tail) { pieces.push(node); continue; }
            const fragment = document.createDocumentFragment();
            let group = "";
            function append() {
                const span = document.createElement("span");
                span.textContent = group;
                fragment.appendChild(span);
                pieces.push(span);
                group = "";
            }
            if (graphemes && tail.length <= 8192) {
                for (const {segment} of graphemes.segment(tail)) {
                    group += segment;
                    if (group.length >= stride) append();
                }
            } else group = tail;
            if (group) append();
            node.appendChild(fragment);
        }
        const start = Math.max(now,state.next);
        const step = Math.min(22, Math.max(0,now+280-start)/pieces.length);
        state.next = start + step*pieces.length;
        active.add(state);
        // WebViews can suspend finish callbacks while switching tabs or closing cards.
        clearTimeout(state.cleanup);
        state.cleanup = setTimeout(() => settle(state),650);
        for (const [i,node] of pieces.entries()) {
            const delay = start-now+i*step;
            const animation = node.animate(
                [{opacity:delay < 1 ? 0.24 : 0},{opacity:1}],
                {duration:210, delay, easing:"cubic-bezier(.25,.65,.35,1)", fill:"backwards"}
            );
            state.animations.add(animation);
            animation.onfinish = () => {
                if (!state.animations.delete(animation)) return;
                // Coalesce finished pieces, even during a very long paragraph.
                const parent = node.parentNode;
                if (parent?.hasAttribute?.(run)) {
                    const previous = node.previousSibling;
                    if (previous?.nodeType === Node.TEXT_NODE) {
                        previous.appendData(node.textContent);
                        node.remove();
                    } else node.replaceWith(node.textContent);
                }
                if (!state.animations.size) settle(state);
            };
        }
    }

    function stopAll() {
        for (const state of active) settle(state);
    }
    reduced.addEventListener("change",stopAll);
    document.addEventListener("visibilitychange",()=>{ if (document.hidden) stopAll(); });

    window.clearReply = host => {
        const state = replies.get(host);
        if (state) settle(state);
        replies.delete(host);
        host.replaceChildren();
    };

    window.renderReply = (host,row,format) => {
        let state = replies.get(host);
        const fresh = state?.id !== row.id;
        if (fresh) {
            window.clearReply(host);
            state = {id:row.id,host,next:0,animations:new Set()};
            replies.set(host,state);
        }
        const pending = !!row.pending;
        const text = row.output || "";
        if (state.text === text && state.pending === pending && !row.failure) return;
        const animate = !row.failure && !reduced.matches && !document.hidden && !!Element.prototype.animate
            && (pending || state.pending || (fresh && row.intro)) && text.startsWith(state.text || "");
        state.text = text;
        state.pending = pending;
        const source = pending ? readyPrefix(text) : text;
        if (!animate) settle(state);
        if (state.source === source) return;
        state.source = source;
        const html = format(source);
        if (!animate) {
            host.innerHTML = html;
            return;
        }
        const template = document.createElement("template");
        template.innerHTML = html;
        const additions = [];
        patch(host,template.content,additions);
        reveal(state,additions);
    };
})();
