"""Create the three original, selectable samples used on first launch."""
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics as fonts
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.colors import HexColor as hx, Color
from pathlib import Path
from math import sin,cos,pi,exp
import random
root=Path(__file__).resolve().parent.parent/'Resources'
fontsDir=Path('/System/Library/Fonts')
for name,file,idx in [('body','Supplemental/Songti.ttc',6),('title','Supplemental/Songti.ttc',0),('bold','Supplemental/Songti.ttc',1),('sans','STHeiti Light.ttc',1),('en','Supplemental/Georgia.ttf',0),('it','Supplemental/Georgia Italic.ttf',0),('label','Supplemental/Arial Bold.ttf',0)]:
    fonts.registerFont(TTFont(name,str(fontsDir/file),subfontIndex=idx))
W,H=560,794
ink='#222D2E';green='#35665E';grey='#677574'; black='#1D2B2C'
def text(x,y,t,size=13,f='body',c=ink,align='left'):
    b.setFont(f,size)
    b.setFillColor(hx(c))
    (b.drawString if align=='left' else b.drawRightString)(x,H-y,t)
def rule(x1,y1,x2,y2,c='#A4B8B2',width=.5):
    b.setLineWidth(width);b.setStrokeColor(hx(c));b.line(x1,H-y1,x2,H-y2)
def start(file,title):
    global b,doc
    doc=title
    b=canvas.Canvas(str(root/(file+'.pdf')),pagesize=(W,H),pageCompression=1)
    b.setTitle(title);b.setAuthor('纸间编辑室')
def head(i,n,cn,en,c=green):
    b.bookmarkPage(str(i))
    b.addOutlineEntry(doc if i==1 else cn,str(i))
    text(52,44,cn,9,'sans',c);text(508,44,en,8,'label',c,'right')
    rule(52,55,508,55)
    rule(52,735,508,735,'#CCD5D0')
    text(52,754,doc,9,'body',grey);text(508,754,'%02d   /   %02d'%(i,n),8,'en',grey,'right')
def heading(y,title,sub,c=green):
    text(52,y,title,32,'title',black)
    text(53,y+25,sub,12,'it',c)
def section(y,num,title,c=green):
    text(52,y,num,13,'it',c);rule(76,y-13,76,y+1,c,1)
    text(87,y,title,16,'bold',black)
def para(y,lines,space=23):
    for t in lines:
        assert fonts.stringWidth(t,'body',13.25)<=457,(t,len(t))
        text(52,y,t,13.25)
        y+=space
    return y+9
def landscape(y,night=False):
    b.saveState()
    b.translate(52,H-y-158)
    clip=b.beginPath();clip.rect(0,0,456,158);b.clipPath(clip,stroke=0)
    R=random.Random(3124 if not night else 849)
    def polygon(points,col):
        p=b.beginPath();p.moveTo(*points[0])
        for xy in points[1:]:p.lineTo(*xy)
        p.close();b.setFillColor(hx(col));b.drawPath(p,stroke=0,fill=1)
    def sky(top,bottom):
        b.linearGradient(0,158,0,24,[hx(top),hx(bottom)])
    sky('#DBE8E3' if not night else '#3A6577','#FFF4E0' if not night else '#C1D3D4')
    b.setFillColor(hx('#EA9160' if not night else '#FBF0D0'));b.circle(316,109,18,stroke=0,fill=1)
    if night:
        b.setFillColor(hx('#FCF9DB'))
        for _ in range(80):
            b.circle(R.random()*456,60+R.random()*98,R.random()*.55,stroke=0,fill=1)
    colors=['#D0DAD0','#B0C7BD','#86A8A2','#588885','#356663','#1E484A','#103238']
    if night:colors=['#8FABB4','#7997A4','#516F83','#37586E','#224358','#173446','#102935']
    def noise(n,amplitude):
        a=[0]*913
        for scale in [128,64,32,16,8,4,2,1]:
            seq=[R.uniform(-1,1) for _ in range(915//scale+2)]
            for k in range(len(a)):
                t=k%scale/scale
                a[k]+=amplitude*(scale/128)**.73*(seq[k//scale]*(1-t)+seq[k//scale+1]*t)
        return a
    for layer,col in enumerate(colors):
        val=noise(layer,10 if layer<5 else 6)
        pts=[]
        for k in range(913):
            x=k/2
            z=[92+30*exp(-((x-122)/65)**2)+13*cos(x/31),
               76+36*exp(-((x-198)/39)**2)+13*cos(x/36),
               55+41*exp(-((x-65)/70)**2)+30*exp(-((x-469)/75)**2),
               41+50*exp(-((x-445)/113)**2)+12*cos(x/37),
               22+61*exp(-((x-0)/111)**2)+12*sin(x/63),
               -19+75*exp(-((x-462)/133)**2),
               -29+67*exp(-((x-8)/137)**2)][layer]+val[k]
            pts.append((x,z))
        polygon([(0,-50)]+pts+[(456,-50)],col)
        if layer>=3:
            for x,z in pts[::2]:
                if z<-18:continue
                size=R.uniform(.6,1.9)*(layer-2)**1.45
                if layer>=5 and R.random()>.85:size*=R.uniform(1.4,2.9)
                w=size*.14; points=[(x,z+size)]
                for sign,ir in [(-1,range(1,8)),(1,range(7,0,-1))]:
                    for step in ir:
                        points.append((x+sign*w*R.uniform(.65,1.25)*step/7,z+size*(1-step/7)))
                        points.append((x+sign*w*.34*step/7,z+size*(1-step/7+.065)))
                polygon(points,col)
        if layer<5:
            b.saveState()
            base=[65,57,30,12,1][layer]
            for k in range(55):
                b.setFillColor(hx('#F8F6E7' if not night else '#CDDEE3'),alpha=.018*(1-k/55))
                b.rect(0,0,456,base+k,stroke=0,fill=1)
            b.restoreState()
    for x,z,sz in [(246,96,4),(259,92,3),(267,99,2.5),(283,95,1.8),(239,90,1.8)]:
        b.setLineWidth(.58);b.setStrokeColor(hx('#344B48'))
        b.bezier(x-sz,z+sz*.36,x-sz*.52,z+sz*.4,x-sz*.24,z+sz*.2,x,z-sz*.15)
        b.bezier(x,z-sz*.15,x+sz*.2,z+sz*.24,x+sz*.65,z+sz*.5,x+sz,z+sz*.5)
    b.restoreState()
start('Hills','山的另一种时间')
head(1,3,'山  野  笔  记     /     立  秋','F I E L D   N O T E S      •      V O L .   0 1')
heading(104,'山的另一种时间','Another Measure of Time')
landscape(150)
section(348,'01','雾起时')
para(380,['在山里，时间有两种走法。一种写在手表上，另一种，藏在雾气散开的速','度里。天还没亮，我就沿着一条废弃的运木道往上走。鞋底沾满了松针，','每走一步，都有一些很细的、并不清脆的声响。'])
para(464,['半山有一座只剩下石基的亭子。我坐下来，等对面的山露出来。先是一棵','树的梢头，接着是几块裸露的灰岩，最后，两条原本毫不相干的山脊，在','晨光里慢慢接到了一起。'])
section(562,'02','石头的记忆')
para(594,['路边有一处新鲜的断面。雨水洗去浮土，留下深浅相间的纹路。我用指尖','沿着其中一条细线，摸到了几粒嵌在石头里的沙。'])
para(655,['岩层把一次次短暂的变化，叠成了山的年轮。就在我低头看石头的这几分','钟里，谷底的雾已经退到了溪流两岸。'])
b.showPage()
head(2,3,'溪  流  与  山  谷','F I E L D   N O T E S      •      V O L .   0 1')
heading(104,'沿着水声走','Following the Stream')
section(187,'03','小径')
para(222,['穿过一片杉木林，道路忽然收窄，只够一个人侧身通过。脚下是一段段用','旧枕木铺成的台阶，最下一阶早已没进溪水。'])
para(287,['我蹲在岸边，看一片黄叶在石头背后打转。水面像一张有折痕的纸，每一','道褶皱都朝着不同的方向。一阵风吹过，叶子转了半圈，忽然从我眼前消','失了。等我找到它时，它已经漂到了下一个弯道。'])
text(82,422,'水只带走了叶子，把那个漩涡留在原地。',19,'bold',green)
rule(53,391,53,438,green,2)
section(511,'04','渡口')
para(546,['旧地图上标着一座桥。走到那里，才发现桥只剩下了两端的石墩，新的木','桥架在上游一百米外。一个背竹篓的人从对岸走来，他说，小时候这里的','水只到脚踝，放学回来可以一路踩着石头过河。'])
para(639,['过了桥再回头看，石墩上坐着一只灰色的鸟。它也在等，也许等的只是水','面下游来的一条鱼。'])
b.showPage()
head(3,3,'回  到  林  中','F I E L D   N O T E S      •      V O L .   0 1')
heading(104,'暮色的刻度','At the Edge of Dusk')
landscape(150,True)
section(353,'05','归途')
para(389,['黄昏我又经过那座亭子。来时看见的两条山脊，如今只剩下一条。低处的','那条隐进了影子里，远处的那条反而明亮，像一笔还没有干透的墨。'])
para(455,['山脚下亮起了灯。四点五十，第一盏。五点零六，第二盏。第三盏亮起时，','我没有再看表。'])
para(524,['下山的路很短。到最后一个转弯处，我从口袋里掏出早上捡来的松果。原','来紧紧合着的鳞片，已经在衣袋里悄悄张开了。'])
text(52,660,'山野笔记  ·  完',11,'sans',green)
b.showPage();b.save()
start('Space','留白与阅读节奏')
blue='#38547B'
head(1,2,'设  计  研  究    /    写  作  样  例','D E S I G N    R E S E A R C H       01',blue)
heading(110,'留白与阅读节奏','White Space and the Rhythm of Reading',blue)
text(52,175,'版式研究札记    ·    纸间编辑室',10,'sans',grey)
rule(52,193,508,193,blue)
text(52,226,'摘 要',14,'bold',blue)
para(255,['本文以一段文字的三种排版为例，讨论行距、行宽与段落间距如何改变一','页文字的节奏。读者在行末换行、辨认段落和寻找小标题时，空白为视线','提供了不同尺度的参照。文末给出一个可以在纸面上复现的比较方法。'])
for i in range(3):
    x=52+i*158
    b.setFillColor(hx(['#E8EDF7','#D6E2EF','#BACFE5'][i]));b.rect(x,H-483,140,134,fill=1,stroke=0)
    for j in range([16,12,9][i]):
        z=367+[6.4,8.7,11][i]*j+(4 if j>5 else 0)
        rule(x+17,z,x+(96 if j in [5,15,11,8] else 122),z,blue,2)
    text(x,503,['A   紧凑','B   适中','C   疏朗'][i],10,'sans',blue)
section(562,'1','从一次换行开始',blue)
para(594,['读到一行的末尾，视线需要回到下一行的开头。若把相邻两行挤得很近，','句子之间的轮廓就会变得含混。反过来，当行距接近段距，每一行看起来','又都像一个独立的段落。'])
para(677,['图中三种排列保持了相同的栏宽。试着后退一步，观察文字形成的灰度，','再靠近纸面，看看目光在哪里停留。'])
b.showPage()
head(2,2,'设  计  研  究    /    写  作  样  例','D E S I G N    R E S E A R C H       02',blue)
section(120,'2','比较方法',blue)
para(158,['选一段约三百字的散文，保留原有的分段和标点。在同样大小的三张纸上','分别排版，只改变行距，保持字号和每行字数一致。给样张编上号码，打','乱顺序。'])
para(251,['先把每张样张读一遍，在需要回头寻找行首的地方做一个小记号。接着把','它们并排放在一起，指出每个段落的起点。记录时把观察和偏好分开写，','例如，先记下在哪里读串了行，再写自己最喜欢哪一种。'])
section(367,'3','讨论',blue)
para(405,['阅读的目的也参与了版面的形成。查找术语时，眼睛先寻找显眼的词；逐','句推敲时，视线更频繁地在前后两行之间移动。两种任务所需要的间隔或','许并不相同。'])
para(500,['把这组比较移到屏幕上，还要考虑缩放。将页面一下子缩到能看清整张纸','的大小，原本足够清楚的段落分界也可能消失。'])
rule(52,619,508,619,blue)
text(52,650,'说明',12,'bold',blue)
para(677,['本文是排版与批注练习用的示例短文，未收集受试者数据。'])
b.showPage();b.save()
start('Sea','潮汐来信')
rust='#A24E35'
head(1,1,'海  边  手  记    /    第  一  封','L E T T E R S    B Y    T H E    S E A',rust)
heading(107,'潮汐来信','Letters from the Shore',rust)
b.saveState();b.translate(52,H-320)
clip=b.beginPath();clip.rect(0,0,456,160);b.clipPath(clip,stroke=0)
b.linearGradient(0,160,0,44,[hx('#EDD8C4'),hx('#FDEDD5')])
b.setFillColor(hx('#DB704B'));b.circle(138,73,49,stroke=0,fill=1)
for i,c in enumerate(['#C3947B','#BD7863','#9E5C50','#713F39','#472F33']):
    p=b.beginPath();p.moveTo(0,0)
    for x in range(457):
        p.lineTo(x,64-12*i+sin(x/40+i)*7+sin(x/22+i*3)*4+.075*(x-210))
    p.lineTo(456,0);p.close();b.setFillColor(hx(c));b.drawPath(p,fill=1,stroke=0)
b.restoreState()
text(52,375,'阿远，',15,'bold',rust)
para(415,['今天海水退得很远。我从防波堤一直走到搁浅的小船旁，才听见脚下细小','的气泡声。沙滩被晒成了两种颜色，靠近海的那一半，倒映着整片天空。'])
para(493,['你还记得小时候埋在这里的那只铁盒吗？我找到了那块像鲸鱼的礁石，也','找到了两棵歪脖子的木麻黄。它们之间多了一条通向灯塔的小路。'])
para(570,['回来的时候，风把岸边的晾衣绳吹得嗡嗡作响。我捡了几枚薄薄的贝壳，','其中一枚夹在了这封信里。你打开信封的时候，记得轻一点。'])
text(508,674,'小满  于东岬',13,'body',rust,'right')
b.showPage();b.save()
