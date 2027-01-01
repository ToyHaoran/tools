#pragma once
#include <windows.h>
#include <wchar.h>

namespace {
enum Alignment { Left, Center, Right, Native };
struct Row {
    int align=Center;
    wchar_t text[65]{};
};
struct Layout {
    Row rows[7];
    COLORREF label=CLR_INVALID, value=CLR_INVALID;
    static int width(HDC dc,const wchar_t* text) {
        SIZE size{};
        if (*text) GetTextExtentPoint32W(dc,text,int(wcslen(text)),&size);
        return size.cx;
    }
    int measure(int i,HDC dc,const wchar_t* sample) const {
        int n=width(dc,rows[i].text);
        if (!i) n+=width(dc,sample);
        return n>0 ? n : 4;
    }
    void draw(int i,HDC dc,int x,int y,int w,int h,const wchar_t* time) const {
        const Row& r=rows[i];
        if (r.align==Native || (i && !*r.text) || w<=0 || h<=0) return;
        int a=width(dc,r.text), b=width(dc,time);
        int gap=w-a-b;
        if (gap<0) gap=0;
        int start=x+(r.align==Left ? 0 : r.align==Center ? gap/2 : gap);
        int saved=SaveDC(dc);
        if (!saved) return;
        SetBkMode(dc,TRANSPARENT);
        COLORREF original=GetTextColor(dc);
        auto paint=[&](const wchar_t* str,int l,int end,COLORREF color){
            if (!*str || end<=l) return;
            RECT rect{l,y,end,y+h};
            SetTextColor(dc,color==CLR_INVALID ? original : color);
            DrawTextW(dc,str,-1,&rect,DT_SINGLELINE|DT_LEFT|DT_VCENTER|DT_NOPREFIX);
        };
        int split=start+a;
        if (split>x+w-b) split=x+w-b;
        if (split<x) split=x;
        paint(r.text,start,split,label);
        paint(time,split,x+w,value);
        RestoreDC(dc,saved);
    }
    // TrafficMonitor 1.86 saves UTF-8 with BOM; Win32 profile APIs assume ANSI.
    void importLabels(const wchar_t* dir,ITMPlugin& plugin) {
        wchar_t path[MAX_PATH];
        swprintf(path,MAX_PATH,L"%ls..\\config.ini",dir);
        HANDLE file=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
                                nullptr,OPEN_EXISTING,0,nullptr);
        if (file==INVALID_HANDLE_VALUE) return;
        DWORD n=GetFileSize(file,nullptr), got=0;
        char* buf=n && n<=4194304 ? (char*)HeapAlloc(GetProcessHeap(),0,n+1) : nullptr;
        bool ok=buf && ReadFile(file,buf,n,&got,nullptr) && got==n;
        CloseHandle(file);
        if (!buf) return;
        if (ok) {
            buf[n]=0;
            char* p=strstr(buf,"[plugin_display_str_taskbar_window]");
            while (p && (p=strchr(p,'\n'))!=nullptr) {
                ++p;
                if (*p=='[') break;
                size_t len=strcspn(p,"\r\n");
                if (!len || len>512) continue;
                wchar_t line[513];
                int count=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,p,int(len),line,512);
                line[count]=0;
                for(int i=0;i<7;++i) {
                    auto id=plugin.GetItem(i)->GetItemId();
                    size_t k=wcslen(id);
                    if (wcsncmp(line,id,k)) continue;
                    auto s=line+k;
                    s+=wcsspn(s,L" \t");
                    if (*s!=L'=') continue;
                    ++s; s+=wcsspn(s,L" \t");
                    wcsncpy_s(rows[i].text,65,s,_TRUNCATE);
                }
            }
        }
        HeapFree(GetProcessHeap(),0,buf);
    }
    void load(const wchar_t* dir,const wchar_t* ini,ITMPlugin& plugin) {
        for(auto& row:rows) row=Row{};
        importLabels(dir,plugin);
        for(int i=0;i<7;++i) {
            auto key=plugin.GetItem(i)->GetItemId();
            int mode=GetPrivateProfileIntW(L"Alignment",key,Center,ini);
            rows[i].align=mode>=Left && mode<=Native ? mode : Center;
            // Binary profile entries preserve Unicode and distinguish empty from unset.
            wchar_t text[65]{};
            if (GetPrivateProfileStructW(L"Labels",key,text,sizeof(text),ini)) {
                text[64]=0;
                wcscpy_s(rows[i].text,65,text);
            }
        }
    }
    bool save(const wchar_t* ini,ITMPlugin& plugin) {
        if (!*ini) return false;
        for(int i=0;i<7;++i) {
            auto key=plugin.GetItem(i)->GetItemId();
            wchar_t mode[]={wchar_t(L'0'+rows[i].align),0};
            if (!WritePrivateProfileStringW(L"Alignment",key,mode,ini) ||
                !WritePrivateProfileStructW(L"Labels",key,rows[i].text,sizeof(rows[i].text),ini)) return false;
        }
        return true;
    }
    static INT_PTR CALLBACK dialog(HWND h,UINT msg,WPARAM w,LPARAM l) {
        if (msg==WM_INITDIALOG) {
            SetWindowLongPtrW(h,DWLP_USER,l);
            auto self=(Layout*)l;
            for(int i=0;i<7;++i) {
                SendDlgItemMessageW(h,210+i,EM_SETLIMITTEXT,64,0);
                SetDlgItemTextW(h,210+i,self->rows[i].text);
                const wchar_t* modes[]={L"左对齐",L"居中",L"右对齐",L"跟随 TrafficMonitor"};
                for(auto name:modes) SendDlgItemMessageW(h,220+i,CB_ADDSTRING,0,(LPARAM)name);
                SendDlgItemMessageW(h,220+i,CB_SETCURSEL,self->rows[i].align,0);
                EnableWindow(GetDlgItem(h,210+i),self->rows[i].align!=Native);
            }
            return TRUE;
        }
        if (msg!=WM_COMMAND) return FALSE;
        int id=LOWORD(w);
        if (id>=220 && id<=226 && HIWORD(w)==CBN_SELCHANGE) {
            EnableWindow(GetDlgItem(h,id-10),SendDlgItemMessageW(h,id,CB_GETCURSEL,0,0)!=Native);
        } else if (id==230) {
            int mode=int(SendDlgItemMessageW(h,220,CB_GETCURSEL,0,0));
            for(int i=1;i<7;++i) {
                SendDlgItemMessageW(h,220+i,CB_SETCURSEL,mode,0);
                EnableWindow(GetDlgItem(h,210+i),mode!=Native);
            }
        } else if (id==IDOK || id==IDCANCEL) {
            if (id==IDOK) {
                auto self=(Layout*)GetWindowLongPtrW(h,DWLP_USER);
                for(int i=0;i<7;++i) {
                    auto& row=self->rows[i];
                    row=Row{};
                    row.align=int(SendDlgItemMessageW(h,220+i,CB_GETCURSEL,0,0));
                    GetDlgItemTextW(h,210+i,row.text,65);
                }
            }
            EndDialog(h,id);
        } else return FALSE;
        return TRUE;
    }
};
Layout layout;
}