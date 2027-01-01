#define UNICODE
#include <windows.h>
#include <mmsystem.h>
#include <wchar.h>
#include "PluginInterface.h"
#include "Timer.h"
#include "Layout.h"

extern "C" IMAGE_DOS_HEADER __ImageBase;
namespace {
const wchar_t* files[] = { L"chimes.wav", L"tada.wav", L"Windows Notify System Generic.wav" };
void play(int index) {
    wchar_t path[MAX_PATH];
    GetWindowsDirectoryW(path, MAX_PATH);
    wcscat_s(path, MAX_PATH, L"\\Media\\");
    wcscat_s(path, MAX_PATH, files[index]);
    if (!PlaySoundW(path, nullptr, SND_FILENAME | SND_ASYNC | SND_NODEFAULT)) MessageBeep(MB_OK);
}

struct Input {
    const wchar_t* prompt;
    wchar_t value[32];
    static INT_PTR CALLBACK proc(HWND h, UINT msg, WPARAM w, LPARAM l) {
        if (msg == WM_INITDIALOG) {
            SetWindowLongPtrW(h, DWLP_USER, l);
            auto p = reinterpret_cast<Input*>(l);
            SetDlgItemTextW(h,102,p->prompt);
            SendDlgItemMessageW(h,103,EM_SETLIMITTEXT,20,0);
            SetDlgItemTextW(h,103,p->value);
            return TRUE;
        }
        if (msg != WM_COMMAND || (LOWORD(w)!=IDOK && LOWORD(w)!=IDCANCEL)) return FALSE;
        auto p = reinterpret_cast<Input*>(GetWindowLongPtrW(h,DWLP_USER));
        GetDlgItemTextW(h,103,p->value,32);
        EndDialog(h, LOWORD(w));
        return TRUE;
    }
    bool ask(HWND owner, int& result, bool clock, bool duration) {
        while (DialogBoxParamW((HINSTANCE)&__ImageBase,MAKEINTRESOURCEW(101),owner,proc,(LPARAM)this)==IDOK) {
            wchar_t* tail;
            long n = wcstol(value,&tail,10);
            if (tail != value && n >= 0 && n <= 359999) {
                if (*tail == L':' && (clock || duration) && n <= (clock ? 23 : 5999)) {
                    auto s = tail+1;
                    long part = wcstol(s,&tail,10);
                    if (*tail==0 && tail-s==2 && *s>=L'0' && *s<=L'5' && (clock || n || part)) {
                        result = int(n*60+part); return true;
                    }
                } else if (!*tail && !clock && n && (duration || n<=99999)) {
                    result = int(n); return true;
                }
            }
            MessageBoxW(owner,prompt,L"格式或范围不正确",MB_ICONWARNING);
        }
        return false;
    }
};

// TrafficMonitor can request data on a worker thread while the UI handles a click.
SRWLOCK mutex = SRWLOCK_INIT;
struct Guard {
    Guard() { AcquireSRWLockExclusive(&mutex); }
    ~Guard() { ReleaseSRWLockExclusive(&mutex); }
};
struct Plugin final : ITMPlugin, IPluginItem {
    Timer timer{GetTickCount64()};
    ITrafficMonitor* host = nullptr;
    int sound = 0;
    wchar_t ini[MAX_PATH]{};
    // In two-row mode the host pairs consecutive visible items into a column.
    // Append only: the host stores display order by index and visibility by ID.
    struct Spacer final : IPluginItem {
        const wchar_t *name, *id;
        int index;
        Spacer(int i,const wchar_t* n,const wchar_t* key) : name(n), id(key), index(i) {}
        bool IsCustomDraw() const override { return layout.rows[index].align!=Native; }
        int GetItemWidth() const override { return 4; }
        int GetItemWidthEx(void* dc) const override { return layout.measure(index,(HDC)dc,L""); }
        void DrawItem(void* dc,int x,int y,int w,int h,bool) override {
            layout.draw(index,(HDC)dc,x,y,w,h,L"");
        }
        const wchar_t* GetItemName() const override { return name; }
        const wchar_t* GetItemId() const override { return id; }
        const wchar_t* GetItemLableText() const override { return L""; }
        const wchar_t* GetItemValueText() const override { return L""; }
        const wchar_t* GetItemValueSampleText() const override { return L" "; }
    } spacers[6] = {
        {1,L"空白占位符 1",L"WorkTimerTitle01"},
        {2,L"空白占位符 2",L"WorkTimerSpace01"},
        {3,L"空白占位符 3",L"WorkTimerSpace02"},
        {4,L"空白占位符 4",L"WorkTimerSpace03"},
        {5,L"空白占位符 5",L"WorkTimerSpace04"},
        {6,L"空白占位符 6",L"WorkTimerSpace05"}
    };
    IPluginItem* GetItem(int i) override {
        if (i==0) return this;
        return i>0 && i<=int(_countof(spacers)) ? &spacers[i-1] : nullptr;
    }
    const wchar_t* GetItemName() const override { return L"久坐提醒"; }
    const wchar_t* GetItemId() const override { return L"WorkTimerClock01"; }
    const wchar_t* GetItemLableText() const override { return L""; }
    const wchar_t* GetItemValueSampleText() const override { return L"888:88:88"; }
    bool IsCustomDraw() const override { return layout.rows[0].align!=Native; }
    int GetItemWidth() const override { return 72; }
    int GetItemWidthEx(void* dc) const override {
        auto text=GetItemValueText();
        return layout.measure(0,(HDC)dc,wcslen(text)==8 ? L"88:88:88" : text);
    }
    void DrawItem(void* dc,int x,int y,int w,int h,bool) override {
        layout.draw(0,(HDC)dc,x,y,w,h,GetItemValueText());
    }
    const wchar_t* GetItemValueText() const override {
        static thread_local wchar_t text[32];
        Guard lock;
        auto s = timer.seconds(GetTickCount64());
        swprintf(text,32,L"%02u:%02u:%02u",s/3600,s/60%60,s%60);
        return text;
    }
    const wchar_t* GetTooltipInfo() override {
        static thread_local wchar_t tip[128];
        Guard lock;
        swprintf(tip,128,L"%ls%ls · 第 %d 分钟提醒 · 双击重置，右键设置",
            timer.deadline ? L"倒计时" : L"久坐计时",timer.paused ? L"（已暂停）" : L"",timer.minutes);
        return tip;
    }
    const wchar_t* GetInfo(PluginInfoIndex i) override {
        switch(i) {
        case TMI_NAME: return GetItemName();
        case TMI_VERSION: return L"1.5";
        case TMI_DESCRIPTION: return L"工作计时、每日提醒与倒计时。双击重置，右键设置。";
        default: return L"";
        }
    }
    void OnInitialize(ITrafficMonitor* p) override { host = p; }
    void OnExtenedInfo(ExtendedInfoIndex i,const wchar_t* dir) override {
        if (!dir) return;
        if (i==EI_LABEL_TEXT_COLOR) { layout.label=wcstoul(dir,nullptr,10); return; }
        if (i==EI_VALUE_TEXT_COLOR) { layout.value=wcstoul(dir,nullptr,10); return; }
        if (i!=EI_CONFIG_DIR || !dir || wcslen(dir)+16>=MAX_PATH) return;
        swprintf(ini,MAX_PATH,L"%lsWorkTimer.ini",dir);
        layout.load(dir,ini,*this);
        auto read = [&](const wchar_t* key,int def){return int(GetPrivateProfileIntW(L"Timer",key,def,ini));};
        int m=read(L"Minutes",60), d=read(L"Daily",-1), s=read(L"Sound",0);
        timer.minutes=m>0 && m<=99999 ? m : 60;
        timer.daily=d>=0 && d<1440 ? d : -1;
        sound=s>=0 && s<3 ? s : 0;
    }
    void save(const wchar_t* key,int n,HWND owner) {
        wchar_t str[24];
        swprintf(str,24,L"%d",n);
        if (!*ini || !WritePrivateProfileStringW(L"Timer",key,str,ini))
            MessageBoxW(owner,L"本次已生效，但无法保存到 WorkTimer.ini。",GetItemName(),MB_ICONWARNING);
    }
    void DataRequired() override {
        SYSTEMTIME t; GetLocalTime(&t);
        int events, tone, minutes;
        {
            Guard lock;
            events=timer.poll(GetTickCount64(),t.wYear*10000+t.wMonth*100+t.wDay,t.wHour*60+t.wMinute);
            tone=sound; minutes=timer.minutes;
        }
        if (events & Timer::Sound) play(tone);
        if (!host || !(events & 7)) return;
        wchar_t msg[128]{};
        if (events & Timer::Work) swprintf(msg,128,L"已工作 %d 分钟，起来活动一下吧！",minutes);
        if (events & Timer::End) wcscat_s(msg,128,L"倒计时结束。");
        if (events & Timer::Daily) wcscat_s(msg,128,L"每日提醒：起来活动一下吧！");
        host->ShowNotifyMessage(msg);
    }
    bool menu(HWND owner) {
        Timer state(0); int tone;
        { Guard lock; state=timer; tone=sound; }
        HMENU m=CreatePopupMenu();
        if (!m) return false;
        auto add=[&](int id,const wchar_t* label,bool checked=false){
            AppendMenuW(m,checked ? MF_CHECKED : MF_STRING,id,label);
        };
        add(1,L"重新开始"); add(2,state.paused ? L"继续计时" : L"暂停计时");
        add(3,L"启动倒计时…"); if(state.deadline) add(4,L"停止倒计时");
        add(8,L"显示设置（文字、对齐与样式）…");
        AppendMenuW(m,MF_SEPARATOR,0,nullptr);
        add(30,L"第 30 分钟提醒",state.minutes==30);
        add(60,L"第 60 分钟提醒",state.minutes==60);
        add(90,L"第 90 分钟提醒",state.minutes==90);
        add(5,L"自定义分钟数…");
        Input daily{L"每日提醒（HH:MM，例如 09:05）",L"09:00"};
        wchar_t label[64]=L"设置每日提醒…";
        if(state.daily>=0) {
            swprintf(daily.value,32,L"%02d:%02d",state.daily/60,state.daily%60);
            swprintf(label,64,L"每日提醒 %ls…",daily.value);
        }
        add(6,label); if(state.daily>=0) add(7,L"取消每日提醒");
        AppendMenuW(m,MF_SEPARATOR,0,nullptr);
        add(10,L"风铃",tone==0); add(11,L"登场音",tone==1); add(12,L"系统通知音",tone==2);
        POINT pt; GetCursorPos(&pt);
        int id=TrackPopupMenu(m,TPM_RETURNCMD|TPM_NONOTIFY|TPM_RIGHTBUTTON,pt.x,pt.y,0,owner,nullptr);
        DestroyMenu(m);
        if (!id) return false;
        if (id==8) {
            auto result=DialogBoxParamW((HINSTANCE)&__ImageBase,MAKEINTRESOURCEW(201),owner,Layout::dialog,(LPARAM)&layout);
            if (result!=IDOK) return false;
            if (!layout.save(ini,*this)) MessageBoxW(owner,L"显示设置已生效，但未能完整保存。",GetItemName(),MB_ICONWARNING);
            if (owner) InvalidateRect(owner,nullptr,FALSE);
            return true;
        }
        Input duration{L"秒数或分:秒（1 秒至 99:59:59）",L"25:00"};
        Input minutes{L"久坐提醒分钟数（1–99999）",{}};
        swprintf(minutes.value,32,L"%d",state.minutes);
        int n=id;
        if (id==3 && !duration.ask(owner,n,false,true)) return false;
        if (id==5 && !minutes.ask(owner,n,false,false)) return false;
        if (id==6 && !daily.ask(owner,n,true,false)) return false;
        const wchar_t* key=nullptr;
        {
            Guard lock; auto now=GetTickCount64();
            switch(id) {
            case 1: timer.reset(now); break;
            case 2: timer.toggle(now); break;
            case 3: timer.countdown(now,n); break;
            case 4: timer.deadline=0; timer.until=0; break;
            case 6: case 7:
                if(id==7) n=-1;
                timer.daily=n; timer.lastDay=0; key=L"Daily"; break;
            case 10: case 11: case 12: sound=n=id-10; key=L"Sound"; break;
            default: timer.minutes=n; timer.notified=false; key=L"Minutes";
            }
        }
        if (key) save(key,n,owner);
        if (id>=10 && id<=12) play(n);
        return true;
    }
    OptionReturn ShowOptionsDialog(void* h) override {
        return menu((HWND)h) ? OR_OPTION_CHANGED : OR_OPTION_UNCHANGED;
    }
    int OnMouseEvent(MouseEventType type,int,int,void* h,int) override {
        if (type==MT_DBCLICKED) { Guard lock; timer.reset(GetTickCount64()); return 1; }
        if (type==MT_RCLICKED) { menu((HWND)h); return 1; }
        return 0;
    }
};
Plugin instance;
}
extern "C" __declspec(dllexport) ITMPlugin* TMPluginGetInstance() { return &instance; }