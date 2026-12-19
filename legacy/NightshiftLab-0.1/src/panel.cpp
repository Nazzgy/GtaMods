#include "panel.hpp"
#include "skyline.hpp"
namespace lab {
namespace {
using namespace Gdiplus;
constexpr DWORD ink=0x100e20, base=0x151327, panel=0x211e38, edge=0x393553;
constexpr DWORD cream=0xf9f6fc, dim=0xb3afce, violet=0xcdabff, pink=0xff719f;
constexpr DWORD mint=0x64edce, peach=0xffbc8c;
const Text sites[]={L"Stará garáž",L"Dílna u přístavu",L"Průmyslová hala"};
const Text menu[]={L"Výroba",L"Zásobování",L"Prodej",L"Vybavení",L"Prostory",L"Nábor",L"Směna"};
const Text gear[]={L"Bazarový stůl",L"Pracovní pult",L"Výrobní linka"};
Color rgb(DWORD c){return Color(0xff000000|c);}
struct Canvas {
    Graphics& g;
    void box(int x,int y,int w,int h,DWORD c){
        if(w<=0 || h<=0) return;
        SolidBrush b(rgb(c)); g.FillRectangle(&b,x,y,w,h);
    }
    void label(int x,int y,int w,int h,const Text& t,int px,DWORD c,int style=FontStyleRegular,
               bool mono=false,bool right=false,const wchar_t* type=nullptr) {
        SolidBrush b(rgb(c));
        Font font(type?type:(mono?L"Consolas":L"Segoe UI"),REAL(px),style,UnitPixel);
        StringFormat f;
        f.SetAlignment(right?StringAlignmentFar:StringAlignmentNear);
        f.SetLineAlignment(StringAlignmentCenter);
        f.SetFormatFlags(StringFormatFlagsNoWrap|StringFormatFlagsNoClip);
        f.SetTrimming(StringTrimmingEllipsisCharacter);
        g.DrawString(t.c_str(),-1,&font,RectF(REAL(x),REAL(y),REAL(w),REAL(h)),&f,&b);
    }
    void tag(int x,int y,const Text& t,DWORD color=dim) {
        label(x,y,540,22,t,15,color,FontStyleBold,true);
    }
    void key(int x,int y,const Text& text,DWORD fg=cream,DWORD bg=edge) {
        box(x,y,38,28,bg);label(x+8,y,33,28,text,18,fg,FontStyleBold,true);
    }
    void stat(int x,int width,const Text& field,const Text& val,DWORD accent) {
        tag(x,191,field);
        label(x,212,width,36,val,val.size()>10?22:27,accent,FontStyleBold,true);
    }
    void line(int y,const Text& field,const Text& val,DWORD accent=cream) {
        label(282,y,280,32,field,18,dim);
        label(561,y,303,32,val,19,accent,FontStyleBold,true,true);
    }
};
Text reason(Issue i) {
    switch(i){
    case NoKits: return L"Chybí sady. Otevři Zásobování.";
    case NoRoom: return L"Málo místa. Nejdřív prodej zásoby.";
    case Full: return L"Sklad sad je plný.";
    case Empty: return L"Nejdřív dokonči várku.";
    case Maxed: return L"Už máš nejvyšší úroveň.";
    case Small: return L"Potřebuješ větší prostory.";
    case Broke: return L"Nemáš dost peněz.";
    case Reserve: return L"Nech si $80 na další sadu.";
    case Alone: return L"Nejdřív někoho najmi.";
    case Capped: return L"Limit profilu.";
    default:return L"";
    }
}
Text fraction(int n,int d){return num(n)+L" / "+num(d);}
Text percent(int n){return n?num(n)+L" %":L"---";}
Text shiftState(const Session& p){
    const auto& s=p.s;
    if(!s.workers) return L"Bez týmu";
    if(!s.autoOn) return L"Volno";
    if(p.playing() || p.error) return L"Pauza";
    if(!s.kits) return L"Chybí sady";
    if(s.stock+units(s)>capacity(s)) return L"Plný sklad";
    if(s.cash<wage) return L"Chybí mzda";
    return num(std::max(0,(period(s)-p.workerMs+999)/1000))+L" s";
}
void content(Canvas& c,const Session& p) {
    const State& s=p.s;
    const auto section=[&](Text title,Text desc,Text action) {
        c.label(279,300,594,52,title,34,cream,FontStyleBold);
        c.label(282,355,594,32,desc,18,dim);
        Issue warn=allowed(s,p.page);
        if(warn==lab::Ok && !p.locked) {
            c.box(282,521,582,52,mint);
            c.key(296,533,L"F3",mint,ink);
            c.label(348,521,510,52,action,20,ink,FontStyleBold);
        } else {
            c.box(282,521,582,52,panel);
            auto hint=purchaseHint(s,p.page);
            if(hint.empty()) hint=reason(warn);
            c.label(298,521,554,52,p.locked?L"Profil je zamčený.":hint,19,peach,FontStyleBold);
        }
    };
    if(p.playing()){
        c.tag(282,278,L"RUČNÍ VÝROBA    /    "+fraction(p.step+1,3),pink);
        c.label(279,300,594,52,L"Chyť signál",34,cream,FontStyleBold);
        c.label(282,355,592,32,L"Stiskni F3, když je bílá ryska v zeleném poli.",19,dim);
        for(int i=0;i<3;i++) c.box(282+i*196,403,190,5,i<p.step?mint:(i==p.step?pink:edge));
        c.box(282,434,582,40,edge);
        c.box(282+(p.aim()-80)*582/1000,434,160*582/1000,40,mint);
        int x=282+p.cursor()*582/1000;
        c.box(x-5,428,11,52,ink);c.box(x-2,425,5,58,cream);
        c.line(486,L"Průměr zásahů",percent(p.step?p.points/p.step:0),mint);
        c.box(282,521,582,52,mint);c.key(296,533,L"F3",mint,ink);
        c.label(348,521,500,52,p.step==2?L"Dokončit várku":L"Zachytit signál",20,ink,FontStyleBold);
        return;
    }
    c.tag(282,278,L"DRUG LAB    /    0"+num(int(p.page)+1),pink);
    switch(p.page) {
    case Cook:
        section(L"Neon",L"Třikrát tref zelené pole. Přesnost určí jakost várky.",L"Začít vařit   /   1 sada");
        c.line(401,L"Vybavení",gear[s.level],violet);
        c.line(435,L"Výstup za várku",num(units(s))+L" ks");
        c.line(469,L"Poslední jakost",percent(s.lastQuality),mint);
        break;
    case Buy:
        section(L"Dodávka materiálu",L"Jedna sada obsahuje Flux a Nyx. Dodání je okamžité.",
            L"Objednat "+num(order(s))+(order(s)==1?L" sadu":L" sady")+L"   /   "+price(order(s)*kitPrice));
        c.line(401,L"Cena za sadu",price(kitPrice),peach);
        c.line(435,L"Volné místo pro sady",num(maxKits(s)-s.kits));
        c.line(469,L"Po nákupu zbude",price(s.cash-order(s)*kitPrice),mint);
        break;
    case Sell:
        section(L"Výkup Neonu",L"Od průměrné jakosti 85 % dostaneš za celý sklad o 15 % víc.",
                L"Prodat vše   /   +"+price(value(s)));
        c.line(401,L"Průměrná jakost",percent(quality(s)),violet);
        c.line(435,L"Bonus",quality(s)>=85?L"+15 %":L"0 %");
        c.line(469,L"Nabídka za celý sklad",price(value(s)),mint);
        break;
    case Upgrade:
        section(gear[s.level],L"Lepší stanoviště zvýší výnos i jakost práce týmu.",L"Vylepšit   /   "+price(equipPrice(s)));
        c.line(401,L"Stávající výnos",num(units(s))+L" ks");
        c.line(435,L"Další vybavení",s.level==2?L"Maximum":gear[s.level+1],violet);
        c.line(469,L"Po vylepšení",s.level==2?L"Maximum":num(units(s)+1)+L" ks za várku",mint);
        break;
    case Move: {
        State next=s; next.site=std::min(s.site+1,2);
        section(sites[next.site],s.site==2?L"Tady už máš pro svůj tým nejvíc místa.":L"Vybavení, zásoby i tým se přestěhují s tebou.",L"Přestěhovat se   /   "+price(movePrice(s)));
        c.line(401,L"Kapacita sad",num(maxKits(next)),violet);
        c.line(435,L"Kapacita Neonu",num(capacity(next))+L" ks");
        c.line(469,L"Místa pro zaměstnance",num(next.site),mint);
        break;
    }
    case Hire:
        section(s.workers==2?L"Mia a Leo":s.workers==1?L"Leo  /  druhá posila":L"Mia  /  první posila",
                L"Po náboru zapni směnu. Platíš jen za dokončenou várku.", L"Najmout   /   "+price(hirePrice(s)));
        c.line(401,L"Obsazená místa",fraction(s.workers,s.site),violet);
        c.line(435,L"Mzda týmu za várku",price(wage));
        c.line(469,L"Čas po náboru",s.workers?L"30 s":L"60 s",mint);
        break;
    case Shift:
        section(L"Automatická výroba",L"Směna běží i se skrytým panelem, dokud jsi ve hře.",
               s.autoOn?L"Pozastavit směnu":L"Spustit směnu");
        c.line(401,L"Na směně",!s.workers?L"Nikdo":s.workers==1?L"Mia":L"Mia a Leo",violet);
        c.line(435,L"Jakost týmu",percent(64+7*s.level));
        c.line(469,L"Další várka",shiftState(p),mint);
        c.box(282,506,582,4,edge);
        c.box(282,506,std::min(582,p.workerMs*582/period(s)),4,mint);
        break;
    default:break;
    }
}
}

void drawPanel(Gdiplus::Graphics& g,const Session& p) {
    const State& s=p.s;
    Canvas c{g};
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    c.box(0,0,panelW,panelH,base);
    drawSkyline(g,s.site);
    c.box(32,34,22,4,pink);
    c.label(64,22,306,28,L"D R U G   L A B     /     0"+num(s.site+1),16,pink,Gdiplus::FontStyleBold,true);
    c.label(26,41,409,78,L"NIGHTSHIFT",50,cream,Gdiplus::FontStyleItalic,false,false,L"Arial Black");
    c.label(32,116,362,31,sites[s.site],22,peach,Gdiplus::FontStyleBold);
    c.box(0,178,900,2,pink);
    c.box(0,180,900,82,ink);
    c.stat(32,214,L"HOTOVOST",price(s.cash),mint);
    c.stat(275,175,L"SADY",fraction(s.kits,maxKits(s)),cream);
    c.stat(488,176,L"NEON  /  KS",fraction(s.stock,capacity(s)),cream);
    c.stat(698,193,L"SMĚNA",shiftState(p),s.autoOn?mint:violet);
    for(int x:{251,463,673}) c.box(x,200,1,44,edge);
    c.box(0,261,900,1,edge);c.box(246,262,1,331,edge);
    for(int i=0;i<Count;++i) {
        int y=275+i*44;
        bool active=(p.page==i);
        if(active) {
            c.box(16,y,213,40,0x382339);
            c.box(16,y,4,40,pink);
        }
        c.label(32,y,38,40,L"0"+num(i+1),16,active?pink:dim,Gdiplus::FontStyleBold,true);
        c.label(70,y,160,40,menu[i],19,active?cream:dim,active?Gdiplus::FontStyleBold:Gdiplus::FontStyleRegular);
    }
    content(c,p);
    c.box(0,593,900,1,edge);c.box(0,594,900,46,panel);
    c.box(31,614,7,7,p.error || p.locked?peach:mint);
    Text info=p.playing()?L"F4 zruší pokus. Sada se odečte až po třetím zásahu.":p.message;
    if(info.empty()) info=s.batches?L"Dokončené várky   /   "+num(s.batches):L"První várku spustíš v položce Výroba.";
    c.label(49,594,837,46,info,17,p.error || p.locked?peach:cream);
    c.box(0,640,900,60,ink);
    if(!p.playing()){
        c.key(31,656,L"F1");c.key(74,656,L"F2");
        c.label(122,650,160,40,L"Výběr",18,dim);
    }
    c.key(282,656,L"F3",mint);
    c.label(330,650,239,40,p.playing()?L"Zásah":L"Potvrdit",18,dim);
    c.key(704,656,L"F4",pink);
    c.label(752,650,145,40,p.playing()?L"Zrušit":L"Skrýt",18,dim);
}
}
