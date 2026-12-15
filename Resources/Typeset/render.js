"use strict";
const lang = (zh,en) => document.documentElement.lang === "en" ? en : zh;
const md = window.markdownit({html:false, linkify:false, breaks:true}).disable(["image","link","autolink","reference"]);
const post = message => window.webkit.messageHandlers.reader.postMessage(message);
function markdown(input) {
    // Extract formulas before Markdown can consume underscores or backslashes.
    const saved=[];
    function math(tex,display) {
        try {
            const html = katex.renderToString(tex.trim(),{displayMode:display,throwOnError:true,trust:false,strict:"ignore",maxExpand:600,maxSize:12,output:"htmlAndMathml"});
            return '<span class="'+(display?'formula':'inline')+'">'+html+'</span>';
        } catch (err) {
            return '<code>'+md.utils.escapeHtml(tex)+'</code>';
        }
    }
    const source=input.replace(/[\ue000\ue001]/g,"").replace(
        /\x60\x60\x60(?:math|latex|tex)\s*\n([\s\S]*?)\x60\x60\x60|\x60\x60\x60[\s\S]*?\x60\x60\x60|\x60[^\x60\n]*\x60|\\\[([\s\S]*?)\\\]|\\\(([\s\S]*?)\\\)|\$\$([\s\S]*?)\$\$|(?<!\\)\$(?!\s)([^$\n]+?)(?<!\\)\$|\\begin\{(equation\*?|align\*?|gather\*?|multline\*?)\}([\s\S]*?)\\end\{\6\}|\[(?:第\s*|[Pp]age\s+)(\d{1,6})\s*页?\]/g,
        (v,code,bracket,paren,block,inline,env,body,page) => {
            if (code===undefined && v.startsWith(String.fromCharCode(96))) return v;
            let fragment;
            if (page) { fragment='<button class="ref" data-page="'+Number(page)+'">'+lang('第 '+Number(page)+' 页','Page '+Number(page))+'</button>'; }
            else {
                const tex = env ? (env.startsWith("align") ? "\\begin{aligned}"+body+"\\end{aligned}" : body) : (code??bracket??paren??block??inline);
                fragment=math(tex,!(paren!==undefined || inline!==undefined));
            }
            return "\ue000"+(saved.push(fragment)-1)+"\ue001";
        });
    return md.render(source).replace(/\ue000(\d+)\ue001/g,(_,i)=>saved[i]||"");
}
function node(parent,tag,name,text) {
    const n=document.createElement(tag); n.className=name;
    if(text!==undefined)n.textContent=text;
    parent.appendChild(n); return n;
}
function updateReader(rows,translation,language) {
    const box = document.getElementById("messages");
    if (language !== document.documentElement.lang) {document.documentElement.lang=language;box.replaceChildren()}
    const near = document.documentElement.scrollHeight-window.scrollY-window.innerHeight<110;
    const changed = box.lastElementChild?.dataset.id!==rows.at(-1)?.id;
    while(box.children.length>rows.length)box.lastElementChild.remove();
    rows.forEach((row,i)=>{
        let el=box.children[i];
        if (!el || el.dataset.id !== row.id) {
            if (el)el.remove();
            el=document.createElement('article'); box.insertBefore(el,box.children[i]||null); el.dataset.id=row.id;
            if(translation){
                const d=node(el,'details','');node(d,"summary","",lang("原文 · "+row.prompt.length+" 字符","Original · "+row.prompt.length+" characters"));node(d,'div','',row.prompt);
            } else node(el,'div','question',row.prompt);
            const hint=node(el,'div','hint'); node(hint,'b','',translation?lang('译','Translation'):'✦'); node(hint,'span','label');
            const copy=node(hint,'button','copy',lang('复制','Copy'));
            copy.onclick=()=>{post({copy:el.dataset.id});copy.textContent=lang("已复制","Copied");setTimeout(()=>copy.textContent=lang("复制","Copy"),1000)};
            node(el,'section','answer');node(el,'div','state');
        }
        el.querySelector(".label").textContent=row.hint;
        el.querySelector(".copy").hidden=!row.output;
        if(el.lastSource!==row.output) {
            el.querySelector(".answer").innerHTML=markdown(row.output);
            el.lastSource=row.output;
        }
        const state=el.lastElementChild;
        state.className=row.failure?'err':'pending';
        state.textContent=row.failure || (row.pending ? (row.output?lang('正在生成…','Writing…'):translation?lang('翻译中…','Translating…'):lang('正在分析…','Analyzing…')):'');
    });
    if(document.body.classList.contains("compact")) {
        if(changed)window.scrollTo(0,0);
        const last=rows.at(-1);
        if(last && !last.pending)document.fonts.ready.then(()=>requestAnimationFrame(()=>{
            post({measure:last.id,height:box.getBoundingClientRect().height});
        }));
    }
    else if(translation && changed)window.scrollTo(0,0);
    else if(changed || near)requestAnimationFrame(()=>window.scrollTo(0,document.documentElement.scrollHeight));
}
document.addEventListener('click',e=>{
    const p=e.target.closest(".ref");if(p)post({page:Number(p.dataset.page)});
});
