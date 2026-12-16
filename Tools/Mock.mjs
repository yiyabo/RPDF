// Loopback-only fixture. It accepts synthetic tests, never proxies requests.
import http from "node:http";
const server=http.createServer(async(req,res)=>{
    let data="";
    for await (const chunk of req)data+=chunk;
    const body=JSON.parse(data);
    const prompt=body.messages.at(-1).content, system=body.messages[0].content;
    const translating=system.includes("学术译者") || system.startsWith("Translate the supplied passage into ");
    if (req.url!=="/v1/chat/completions" || body.model!=="fixture") {res.writeHead(404);res.end();return}
    if(system.startsWith("Translate one academic PDF page")){
        const img=prompt[0]?.image_url?.url;
        const n=Number(prompt[1]?.text?.match(/^Page (\d+)/)?.[1]);
        if(!n || !img?.startsWith("data:image/jpeg;base64,") || img.length<5000) {
            res.writeHead(400);res.end();return;
        }
        const blocks=[{kind:"heading",text:"连续译文 "+n},
          {kind:"paragraph",text:"选文测试，保留 25% 与 A_B，按原页排列。"},
          {kind:"equation",text:String.raw`x=\frac{a}{b}`},
          {kind:"figure",text:"",box:[100,120,900,375]}];
        await new Promise(resolve=>setTimeout(resolve,n === 1 ? 60 : 1700));
        res.writeHead(200,{"Content-Type":"application/json"});
        res.end(JSON.stringify({choices:[{message:{content:JSON.stringify({blocks})}}]}));return;
    }
    if (prompt==="deny") {res.writeHead(401);res.end();return}
    if (translating && (body.messages.length!==2 || (!prompt.startsWith("For a fixed") && !prompt.startsWith("在山里") && !["沿着其中一条细线","鞋底沾满了松针","半山有一座只剩下石基的亭子"].includes(prompt)))) {
        res.writeHead(400);res.end();return
    }
    let content = String.raw`### 用速度表示时间
文中把手表的刻度与自然变化的节奏放在一起。[第 1 页]

假设一片叶子沿溪流前进，走过距离 \(s\)，速度为 \(v\)，则时间为

\[
t=\frac{s}{v},\qquad v>0
\]

| 符号 | 含义 |
| --- | --- |
| $s$ | 距离 |
| $v$ | 速度 |

这是帮助理解的例子，原文描写的是漂流的叶子。[第 2 页]`;
    if(prompt.includes("公式说明文中") && (!prompt.includes("[第 3 页]") || !prompt.includes("运木道")))content="ERR";
    if(translating)content=(prompt.startsWith("半山")?"Halfway up the mountain, only the stone foundation of a pavilion remained.":"Pine needles covered the soles of my shoes.");
    if(translating && prompt.startsWith("在山里")) content="In the mountains, time moves in two ways. One is marked on a watch. The other lies in how quickly the mist clears. Before dawn, I walked up an abandoned logging trail. Pine needles clung to my soles, making a faint, muted sound with each step.";
    if(translating && prompt.startsWith("沿着")) content="Following one of the fine lines";
    if(translating && prompt.startsWith("For a fixed"))content="当水位变化相同时，海岸线在平缓沙滩上移动的距离比在陡峭沙滩上更远。因此，仅比较水平距离可能产生误导。测量当地的坡度，就能把观测到的水平距离与水位垂直上升的高度联系起来。";
    if(prompt.includes("当前页测试")) content=(!prompt.includes("[第 2 页]") && prompt.includes("[第 1 页]"))?"PAGE OK":"ERR";
    if(prompt.includes("选文测试")) content=(!prompt.includes("运木道") && prompt.includes("鞋底沾满了松针"))?"SELECTION OK":"ERR";
    if(prompt==="text")content="JSON OK";
    if (!body.stream) {
        res.writeHead(200,{"Content-Type":"application/json"});
        res.end(JSON.stringify({choices:[{message:{content}}]}));return;
    }
    res.writeHead(200,{"Content-Type":"text/event-stream; charset=utf-8"});
    for (let i=0;i<content.length;i+=22){
        if(res.destroyed)return;
        res.write("data: "+JSON.stringify({choices:[{delta:{content:content.slice(i,i+22)}}]})+"\n\n");
        await new Promise(resolve=>setTimeout(resolve,(prompt.includes("暂停测试") || prompt.startsWith("沿着"))?260:22));
    }
    res.end("data: [DONE]\n\n");
});
server.listen(0,"127.0.0.1",()=>console.log(server.address().port));
