#include <windows.h>
BOOL WINAPI _DllMainCRTStartup(HINSTANCE h, DWORD reason, LPVOID reserved){return TRUE;}
LRESULT CALLBACK Observe(int code, WPARAM action, LPARAM data){
 if(code==HC_ACTION && action==PM_REMOVE){
  MSG *m=(MSG*)data;
  if(m->message==WM_HOTKEY){
   HWND sink=FindWindowW(NULL,L"HotkeyProbe | 7A9C26");
   if(sink) PostMessageW(sink,WM_APP+82,GetCurrentProcessId(),m->lParam);
  }
 }
 return CallNextHookEx(NULL,code,action,data);
}
int _tls_index;
