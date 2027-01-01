#include <windows.h>
#include <assert.h>
#include <wchar.h>
#include <stdio.h>
#include "PluginInterface.h"
#include "Timer.h"
#include "Layout.h"

static void checkLayout(ITMPlugin& plugin,HMODULE dll) {
    assert(FindResourceW(dll,MAKEINTRESOURCEW(201),MAKEINTRESOURCEW(5)));
    wchar_t root[MAX_PATH], temp[MAX_PATH], dir[MAX_PATH], ini[MAX_PATH], config[MAX_PATH];
    assert(GetTempPathW(MAX_PATH,root) && GetTempFileNameW(root,L"wtl",0,temp));
    assert(DeleteFileW(temp) && CreateDirectoryW(temp,nullptr));
    swprintf(dir,MAX_PATH,L"%ls\\plugins\\",temp);
    swprintf(ini,MAX_PATH,L"%lsWorkTimer.ini",dir);
    swprintf(config,MAX_PATH,L"%ls\\config.ini",temp);
    assert(CreateDirectoryW(dir,nullptr));
    FILE* f=_wfopen(config,L"wb");
    assert(f);
    fputs(u8"\xEF\xBB\xBF[task_bar]\r\n[plugin_display_str_taskbar_window]\r\nWorkTimerTitle01 = 测试一下\r\n[other]\r\nWorkTimerSpace01 = ignored\r\n",f);
    fclose(f);
    layout.load(dir,ini,plugin);
    for(auto& row:layout.rows) assert(!row.style);
    assert(!wcscmp(layout.rows[1].text,L"测试一下") && !*layout.rows[2].text);
    HDC dc=CreateCompatibleDC(nullptr);
    HBITMAP bmp=CreateBitmap(240,40,1,1,nullptr);
    assert(dc && bmp);
    auto old=SelectObject(dc,bmp);
    HFONT font=CreateFontW(-20,0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,
        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,NONANTIALIASED_QUALITY,DEFAULT_PITCH,L"Microsoft YaHei UI");
    auto prev=SelectObject(dc,font);
    SetTextColor(dc,RGB(255,255,255));
    auto draw=[&](int i,int mode) {
        auto item=plugin.GetItem(i);
        assert(item->IsCustomDraw() && item->GetItemWidthEx(dc)>0);
        PatBlt(dc,0,0,240,40,BLACKNESS);
        item->DrawItem(dc,10,0,220,40,false);
        int lo=240,hi=-1;
        for(int x=0;x<240;++x) for(int y=0;y<40;++y) if(GetPixel(dc,x,y)!=0) {
            if(x<lo) lo=x;
            if(x>hi) hi=x;
        }
        if (mode<0) { assert(hi==-1); return 0; }
        assert(hi>=lo && lo>=10 && hi<230);
        printf("item %d mode %d pixels %d..%d\n",i,mode,lo,hi);
        if(mode==Left) assert(lo<=14);
        if(mode==Right) assert(hi>=225);
        if(mode==Center) assert(abs(lo+hi-239)<=5);
        return lo+hi;
    };
    plugin.OnExtenedInfo(ITMPlugin::EI_CONFIG_DIR,dir);
    assert(abs(draw(0,Center)-draw(1,Center))<=6);
    for(int i=2;i<=6;++i) draw(i,-1);
    for(int i=0;i<7;++i) layout.rows[i].align=i%4;
    wcscpy_s(layout.rows[2].text,65,L"中文 & ABC");
    assert(layout.save(ini,plugin));
    layout.load(dir,ini,plugin);
    assert(!wcscmp(layout.rows[2].text,L"中文 & ABC"));
    plugin.OnExtenedInfo(ITMPlugin::EI_CONFIG_DIR,dir);
    draw(0,Left); draw(1,Center); draw(2,Right);
    assert(!plugin.GetItem(3)->IsCustomDraw());
    HWND dialog=CreateDialogParamW(dll,MAKEINTRESOURCEW(201),nullptr,Layout::dialog,(LPARAM)&layout);
    assert(dialog);
    const int expected[]={Bold|Italic,Underline,Strikeout,Bold,Italic,0,15};
    for(int i=0;i<7;++i) for(int j=0;j<4;++j) {
        int id=Layout::styleId(i,j);
        assert(GetDlgItem(dialog,id) && !!IsWindowEnabled(GetDlgItem(dialog,id))==(i!=3));
        if (expected[i]&styles[j]) assert(CheckDlgButton(dialog,id,BST_CHECKED));
    }
    SendMessageW(dialog,WM_COMMAND,IDOK,0);
    if (IsWindow(dialog)) DestroyWindow(dialog);
    assert(layout.save(ini,plugin));
    layout.load(dir,ini,plugin);
    for(int i=0;i<7;++i) assert(layout.rows[i].style==expected[i]);
    plugin.OnExtenedInfo(ITMPlugin::EI_CONFIG_DIR,dir);
    assert(plugin.GetItem(0)->GetItemWidthEx(dc)==layout.measure(0,dc,L"88:88:88"));
    draw(0,Left); draw(1,Center); draw(2,Right);
    assert(GetCurrentObject(dc,OBJ_FONT)==font && !plugin.GetItem(3)->IsCustomDraw());
    {
        RowFont styled(dc,layout.rows[6].style);
        LOGFONTW lf{};
        assert(GetObjectW(GetCurrentObject(dc,OBJ_FONT),sizeof(lf),&lf));
        assert(lf.lfWeight>=FW_BOLD && lf.lfItalic && lf.lfUnderline && lf.lfStrikeOut);
    }
    assert(GetCurrentObject(dc,OBJ_FONT)==font);
    layout.rows[1]=Row{};
    layout.rows[0].align=Native;
    assert(layout.save(ini,plugin));
    plugin.OnExtenedInfo(ITMPlugin::EI_CONFIG_DIR,dir);
    draw(1,-1);
    assert(!plugin.GetItem(0)->IsCustomDraw());
    SelectObject(dc,prev); SelectObject(dc,old);
    DeleteObject(font); DeleteObject(bmp); DeleteDC(dc);
    DeleteFileW(ini); DeleteFileW(config); RemoveDirectoryW(dir); RemoveDirectoryW(temp);
}
int main() {
    Timer t(0);
    t.daily=510;
    assert(!t.poll(3599999,1,509));
    assert(t.poll(3600000,1,510)==(Timer::Work|Timer::Daily|Timer::Sound));
    for(int i=1;i<=7;++i) assert(t.poll(3600000+i*4000,1,510)==Timer::Sound);
    assert(!t.poll(3632000,1,510));
    t.reset(4000000);
    t.countdown(4000000,90);
    t.toggle(4001200);
    assert(t.seconds(5000000)==89 && !t.poll(5000000,2,510));
    t.toggle(5000000);
    assert(t.poll(5088800,2,510)==(Timer::Daily|Timer::End|Timer::Sound));
    assert(t.seconds(5088800)==90);
    t.toggle(5088900);
    assert(!t.poll(5092900,2,510));
    HMODULE dll=LoadLibraryW(L".\\WorkTimer.dll");
    assert(dll && FindResourceW(dll,MAKEINTRESOURCEW(101),MAKEINTRESOURCEW(5)));
    auto entry=reinterpret_cast<ITMPlugin*(*)()>(GetProcAddress(dll,"TMPluginGetInstance"));
    assert(entry && entry()->GetAPIVersion()==7 && !entry()->GetItem(7));
    const wchar_t* ids[]={L"WorkTimerTitle01",L"WorkTimerSpace01",L"WorkTimerSpace02",
                          L"WorkTimerSpace03",L"WorkTimerSpace04",L"WorkTimerSpace05"};
    for(int i=1;i<=6;++i) {
        auto s=entry()->GetItem(i);
        wchar_t name[32];
        swprintf(name,32,L"空白占位符 %d",i);
        assert(s && !wcscmp(s->GetItemName(),name) && !wcscmp(s->GetItemId(),ids[i-1]));
        assert(s->IsCustomDraw() && !*s->GetItemLableText() && !*s->GetItemValueText());
        assert(!wcscmp(s->GetItemValueSampleText(),L" "));
        assert(!s->OnMouseEvent(IPluginItem::MT_DBCLICKED,0,0,nullptr,0));
        assert(!s->OnMouseEvent(IPluginItem::MT_RCLICKED,0,0,nullptr,0));
    }
    auto item=entry()->GetItem(0);
    assert(!wcscmp(item->GetItemId(),L"WorkTimerClock01"));
    Sleep(1100);
    entry()->DataRequired();
    assert(wcscmp(item->GetItemValueText(),L"00:00:00"));
    assert(item->OnMouseEvent(IPluginItem::MT_DBCLICKED,0,0,nullptr,0));
    assert(!wcscmp(item->GetItemValueText(),L"00:00:00"));
    checkLayout(*entry(),dll);
    FreeLibrary(dll);
    puts("PASS: timer events, resource, export, six spacers, ticking, reset, alignment pixels, Unicode persistence, row styles");
}