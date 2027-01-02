using System;
using System.IO;
using System.Drawing;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Forms;

class Probe : Form {
 const string Sink="HotkeyProbe | 7A9C26";
 static string Root=AppDomain.CurrentDomain.BaseDirectory;
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr LoadLibrary(string path);
 [DllImport("kernel32.dll",ExactSpelling=true,SetLastError=true)] static extern IntPtr GetProcAddress(IntPtr module,string name);
 [DllImport("user32.dll",SetLastError=true)] static extern IntPtr SetWindowsHookExW(int id,IntPtr proc,IntPtr module,uint thread);
 [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr hook);
 [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr window,int msg,IntPtr w,IntPtr l);
 [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out int pid);
 const int Report=0x8052;
 [DllImport("user32.dll",SetLastError=true)]
 static extern bool ChangeWindowMessageFilterEx(IntPtr window,uint message,uint action,IntPtr change);
 protected override void OnHandleCreated(EventArgs e){
  base.OnHandleCreated(e);
  // Only accept the numeric hotkey report from lower-integrity desktop apps.
  if(!ChangeWindowMessageFilterEx(Handle,Report,1,IntPtr.Zero))
   throw new System.ComponentModel.Win32Exception();
 }
 static IntPtr hook;
 static void StartHook(uint thread){
  if(lib==IntPtr.Zero) lib=LoadLibrary(Path.Combine(Root,IntPtr.Size==8?"Observe64.dll":"Observe32.dll"));
  IntPtr fn=lib==IntPtr.Zero?IntPtr.Zero:GetProcAddress(lib,"Observe");
  if(fn!=IntPtr.Zero) hook=SetWindowsHookExW(3,fn,lib,thread);
  if(hook==IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
 }
 static void StopHook(){if(hook!=IntPtr.Zero) UnhookWindowsHookEx(hook);hook=IntPtr.Zero;}
 // Observe only selected chords. Keep ordinary text out of the UI and reports.
 delegate IntPtr KeyboardProc(int code,IntPtr action,IntPtr data);
 [DllImport("user32.dll",EntryPoint="SetWindowsHookExW",SetLastError=true)]
 static extern IntPtr Install(int id,KeyboardProc callback,IntPtr module,uint thread);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
 [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h,int code,IntPtr action,IntPtr data);
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
 [DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
 [DllImport("user32.dll")] static extern IntPtr GetClipboardOwner();
 [DllImport("user32.dll",SetLastError=true)] static extern bool RegisterHotKey(IntPtr w,int id,uint mods,uint key);
 [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr w,int id);
 const string Common="常用组合（自动识别）";
 static readonly string[] options={Common,"Ctrl+C","Ctrl+V","Ctrl+X","Ctrl+Shift+X","Shift","Ctrl+Space","Shift+Space","Ctrl+.","Ctrl+Shift","Alt+Shift","Ctrl+Shift+F","Win+Space","Win+L","Ctrl+Alt+Del","Alt+Tab","Win+D","Win+E","Win+R","Win+Shift+S","Ctrl+Shift+Esc","Alt+F4","Ctrl+A","Ctrl+Z","Ctrl+Y","Ctrl+S","Ctrl+F","Ctrl+P","Ctrl+W","Ctrl+T","Ctrl+Insert","Shift+Insert","Shift+Delete","Ctrl+Shift+V","Win+V","Win+Tab","Win+I","Win+X","Win+PrtSc","Ctrl+Esc","Alt+Space","Win+."};
 static readonly System.Collections.Generic.HashSet<int> presets=new System.Collections.Generic.HashSet<int>();
 static int Parse(string s){
  int mods=0,key=0;
  foreach(string raw in s.Split('+')){
   string part=raw.Trim().ToUpperInvariant();
   if(part=="CTRL")mods|=2;
   else if(part=="ALT")mods|=1;
   else if(part=="SHIFT")mods|=4;
   else if(part=="WIN")mods|=8;
   else{
    if(key!=0)return -1;
    if(part==".")key=190;
    else if(part==",")key=188;
    else if(part=="ESC")key=27;
    else if(part=="DEL")key=46;
    else if(part=="PRTSC")key=44;
    else if(part.Length==1 && part[0]>='0' && part[0]<='9')key=part[0];
    else{
     Keys parsed;
     if(!Enum.TryParse<Keys>(part,true,out parsed) || !Enum.IsDefined(typeof(Keys),parsed))return -1;
     key=(int)parsed;
    }
   }
  }
  if(key==0)return mods==4||mods==6||mods==5?mods:-1;
  if(key<8 || key>254 || Modifier(key)!=0 || (mods==0 && (key<112 || key>135) && key!=44))return -1;
  return key<<16|mods;
 }
 static string Caption(int v){
  int k=v>>16;
  string name=k==190?".":k==188?",":k>=48&&k<=57?((char)k).ToString():k==0?"":((Keys)k).ToString();
  return (((v&2)!=0?"Ctrl + ":"")+((v&1)!=0?"Alt + ":"")+((v&4)!=0?"Shift + ":"")+((v&8)!=0?"Win + ":"")+name).TrimEnd(' ','+');
 }
 static string SystemHint(int v){
  switch(v){
   case 76<<16|8:return "系统锁屏";
   case 46<<16|3:return "Windows 安全屏幕";
   case 9<<16|1:return "系统切换窗口";
   case 32<<16|8:return "系统切换输入法";
   case 27<<16|6:return "任务管理器";
   case 27<<16|2:return "开始菜单";
   case 68<<16|8:return "显示桌面";
   case 69<<16|8:return "文件资源管理器";
   case 82<<16|8:return "运行";
   case 83<<16|12:return "系统截图";
   case 115<<16|1:return "关闭窗口";
   case 86<<16|8:return "剪贴板历史";
   case 9<<16|8:return "任务视图";
   case 73<<16|8:return "系统设置";
   case 88<<16|8:return "快速链接菜单";
   case 44<<16|8:return "全屏截图";
   case 32<<16|1:return "窗口菜单";
   case 190<<16|8:return "表情面板";
  }
  return "";
 }
 static string Check(int v){
  string system=SystemHint(v);
  if(system!="")return "Windows 默认功能 · "+system;
  if(v<65536)return "仅修饰键，不能按普通热键测试";
  if((v>>16)==123)return "F12 由调试器保留";
  if((v&8)!=0)return "Win 组合可能由系统保留";
  if(!RegisterHotKey(IntPtr.Zero,0x5721,(uint)(v&15),(uint)(v>>16))){
   int error=Marshal.GetLastWin32Error();
   return error==1409?"已有全局注册":"注册测试失败 · "+error;
  }
  return UnregisterHotKey(IntPtr.Zero,0x5721)?"可注册，已释放（仍可能有应用内部响应）":"释放失败，请退出工具";
 }
 static int Modifier(int k){
  if(k==16||k==160||k==161)return 4;
  if(k==17||k==162||k==163)return 2;
  if(k==18||k==164||k==165)return 1;
  return k==91||k==92?8:0;
 }
 class Chords{
  int mods,tap,held;
  readonly bool[] down=new bool[256];
  public int Feed(int key,bool up){
   int bit=Modifier(key);
   if(bit!=0){
    if(!up){if((mods&bit)==0){mods|=bit;tap=mods;}return 0;}
    int result=tap;tap=0;mods&=~bit;
    return result==4||result==5||result==6?result:0;
   }
   if(up){if(held==key)held=0;return 0;}
   tap=0;
   if(mods==0 && (key<112||key>135) && key!=44)return 0;
   if(held==key)return 0;
   held=key;return (key<<16)|mods;
  }
 }
 Chords chords;
 KeyboardProc callback;
 IntPtr keyboard;
 int selected,generation;
 ComboBox choice=new ComboBox{Left=163,Top=21,Width=208,DropDownStyle=ComboBoxStyle.DropDown};
 Button query=new Button{Left=380,Top=18,Width=105,Height=38,Text="查询组合"};
 Button clear=new Button{Left=492,Top=18,Width=75,Height=38,Text="清空"};
 void Setup(){
  choice.Items.AddRange(options);choice.SelectedIndex=0;
  for(int i=1;i<options.Length;i++)presets.Add(Parse(options[i]));
  query.Click+=delegate{
   int v=Parse(choice.Text);
   if(v<0){MessageBox.Show("请选择或输入具体组合，例如 Ctrl+Shift+X。单键仅支持 Shift、F1–F24 和 PrtSc。");return;}
   Row(v,0,"手动查询",Check(v));
  };
  clear.Click+=delegate{list.Items.Clear();};
  callback=ObserveChord;
 }
 void StartChords(){
  selected=choice.Text==Common?0:Parse(choice.Text);
  if(selected<0)throw new ArgumentException("请输入有效组合，例如 Ctrl+Shift+X，或选择常用组合。");
  chords=new Chords();
  keyboard=Install(13,callback,GetModuleHandle(null),0);
  if(keyboard==IntPtr.Zero)throw new System.ComponentModel.Win32Exception();
  choice.Enabled=query.Enabled=false;
 }
 void StopChords(){
  generation++;
  if(keyboard!=IntPtr.Zero)UnhookWindowsHookEx(keyboard);
  keyboard=IntPtr.Zero;choice.Enabled=query.Enabled=true;
 }
 IntPtr ObserveChord(int code,IntPtr action,IntPtr data){
  int v=0,pid=0;uint thread=0,seq=0;IntPtr layout=IntPtr.Zero;
  if(code==0 && helperMonitor.Enabled){
   int key=Marshal.ReadInt32(data);
   v=chords.Feed(key,(action.ToInt32()&1)!=0);
   if(v!=0 && (selected==0?presets.Contains(v):v==selected)){
    thread=GetWindowThreadProcessId(GetForegroundWindow(),out pid);
    if(thread!=0)layout=GetKeyboardLayout(thread);
    if(v==ParseCopy || v==ParseCut)seq=GetClipboardSequenceNumber();
   }else v=0;
  }
  IntPtr result=CallNextHookEx(IntPtr.Zero,code,action,data);
  if(v!=0 && !IsDisposed && IsHandleCreated){
   int run=generation;
   BeginInvoke((Action)delegate{
    if(run==generation && helperMonitor.Enabled)ShowChord(v,pid,thread,layout,seq,result!=IntPtr.Zero);
   });
  }
  return result;
 }
 const int ParseCopy=67<<16|2,ParseCut=88<<16|2;
 void ShowChord(int v,int pid,uint thread,IntPtr layout,uint seq,bool blocked){
  string hint=SystemHint(v);
  string detail=blocked?"后续钩子返回非零，可能拦截":"仅观察到按键";
  if(hint!="")detail+=" · 默认"+hint;
  if(layout!=IntPtr.Zero){
   try{detail+=" · "+System.Globalization.CultureInfo.GetCultureInfo((int)(layout.ToInt64()&65535)).DisplayName;}
   catch(ArgumentException){}
  }
  ListViewItem row=Row(v,pid,"按键时前台",detail);
  int run=generation;
  var delay=new Timer{Interval=550};
  delay.Tick+=delegate{
   delay.Dispose();
   if(run!=generation || row.ListView==null)return;
   if(thread!=0 && layout!=IntPtr.Zero){
    IntPtr after=GetKeyboardLayout(thread);
    if(after!=IntPtr.Zero && after!=layout)detail+=" · 输入布局已变化";
   }
   if(seq!=0 && GetClipboardSequenceNumber()!=seq){
    detail+=" · 剪贴板已更新";
    int owner;
    if(GetWindowThreadProcessId(GetClipboardOwner(),out owner)!=0 && owner>0)
     Row(v,owner,"剪贴板所有者","检测到剪贴板更新，可能来自其他操作");
   }
   row.SubItems[4].Text=detail;row.ToolTipText=detail;
  };
  delay.Start();
 }
 ListViewItem Row(int v,int pid,string source,string detail){
  string name=pid==0?"—":"未知",path=pid==0?"":"无法读取";
  if(pid>0)try{using(Process p=Process.GetProcessById(pid)){name=p.ProcessName+".exe";path=p.MainModule.FileName;}}catch{}
  var item=new ListViewItem(new[]{DateTime.Now.ToString("HH:mm:ss"),Caption(v),source,name,detail,pid==0?"":pid.ToString(),path});
  item.ToolTipText=detail;
  if(source=="热键接收者")item.ForeColor=Color.Teal;
  list.Items.Insert(0,item);
  if(list.Items.Count>100)list.Items.RemoveAt(100);
  list.EnsureVisible(0);
  return item;
 }


 Timer helperMonitor=new Timer{Interval=1000};
 Button toggle=new Button{Text="开始检测",Left=20,Top=18,Width=126,Height=38};
 Label state=new Label{Text="准备就绪",Left=580,Top=26,AutoSize=true};
 ListView list=new ListView{View=View.Details,FullRowSelect=true,Left=20,Top=106,Width=1040,Height=306,ShowItemToolTips=true,Anchor=AnchorStyles.Top|AnchorStyles.Bottom|AnchorStyles.Left|AnchorStyles.Right};
 Process helper;
 bool test;
 Probe(){
  Text=Sink;Font=new Font("Microsoft YaHei UI",10);ClientSize=new Size(1080,465);MinimumSize=new Size(905,340);
  StartPosition=FormStartPosition.CenterScreen;BackColor=Color.White;
  list.Columns.Add("时间",85);list.Columns.Add("快捷键",170);list.Columns.Add("证据来源",110);list.Columns.Add("进程",155);list.Columns.Add("诊断结果",406);list.Columns.Add("PID",77);list.Columns.Add("程序路径",400);
  Setup();
  Controls.AddRange(new Control[]{toggle,state,list,choice,query,clear,
   new Label{Text="选择常用组合或输入快捷键，再开始检测。原操作仍会触发。锁屏等快捷键请直接点「查询组合」。",AutoSize=true,Left=20,Top=70},
   new Label{Text="热键接收者来自 WM_HOTKEY 消息。前台进程仅供参考，无法据此确定是谁处理了按键。双击行复制。",AutoSize=true,Left=20,Top=427,Anchor=AnchorStyles.Left|AnchorStyles.Bottom}});
  list.DoubleClick+=delegate{if(list.SelectedItems.Count>0){string s="";foreach(ListViewItem.ListViewSubItem x in list.SelectedItems[0].SubItems)s+=x.Text+"\t";try{Clipboard.SetText(s.Trim());}catch{MessageBox.Show("剪贴板忙，请重试");}}};
  toggle.Click+=delegate{
   if(helperMonitor.Enabled){Stop();return;}
   try{
    StartChords();StartHook(0);
    helper=Process.Start(Path.Combine(Root,"Probe32.exe"),Process.GetCurrentProcess().Id.ToString());
    toggle.Text="停止检测";helperMonitor.Start();UpdateStatus();
   }catch(Exception e){Stop();MessageBox.Show(e.Message);}
  };
  helperMonitor.Tick+=delegate{UpdateStatus();};
  FormClosing+=delegate{Stop();};
 }
 void UpdateStatus(){
  state.Text="正在检测"+(helper.HasExited?"   32 位模块未运行":"");
 }
 void Stop(){
  helperMonitor.Stop();StopChords();StopHook();
  if(helper!=null){try{if(!helper.HasExited){helper.Kill();helper.WaitForExit(1000);}}catch{}helper.Dispose();helper=null;}
  toggle.Text="开始检测";state.Text="已停止";
 }
 protected override void WndProc(ref Message m){
  if(m.Msg==Report && (helperMonitor.Enabled||test)){
   int pid=unchecked((int)m.WParam.ToInt64()), v=unchecked((int)m.LParam.ToInt64());
   if(pid<=0 || (v & 0xff00fff0)!=0 || (v>>16)==0)return;
   if(!test && (pid==Process.GetCurrentProcess().Id || (helper!=null && pid==helper.Id)))return;
   Row(v,pid,"热键接收者","收到 WM_HOTKEY");
   return;
  }
  base.WndProc(ref m);
 }
 [STAThread] static int Main(string[] args){
  if(IntPtr.Size==4 || (args.Length==1 && args[0]=="target"))return Run(args);
  Root=Path.Combine(Path.GetTempPath(),"HotkeyProbe-"+Guid.NewGuid().ToString("N"));
  try{
   Directory.CreateDirectory(Root);
   foreach(string item in new[]{"Observe64.dll","Observe32.dll","Probe32.exe"}){
    using(var input=typeof(Probe).Assembly.GetManifestResourceStream(item))
    using(var output=new FileStream(Path.Combine(Root,item),FileMode.CreateNew,FileAccess.Write,FileShare.None))
     input.CopyTo(output);
   }
   if(args.Length==1 && args[0]=="test32"){
    using(var child=Process.Start(Path.Combine(Root,"Probe32.exe"),"test")){
     child.WaitForExit();return child.ExitCode;
    }
   }
   return Run(args);
  }catch(Exception e){MessageBox.Show(e.Message,"HotkeyProbe");return 1;}
  finally{
   StopHook();
   if(lib!=IntPtr.Zero)FreeLibrary(lib);
   for(int i=0;i<6;i++){
    try{
     foreach(string item in new[]{"Observe64.dll","Observe32.dll","Probe32.exe"})File.Delete(Path.Combine(Root,item));
     Directory.Delete(Root);break;
    }catch(IOException){System.Threading.Thread.Sleep(100);}catch(UnauthorizedAccessException){break;}
   }
  }
 }
 static IntPtr lib;
 [DllImport("kernel32.dll")] static extern bool FreeLibrary(IntPtr h);
 static int Run(string[] args){
  Application.EnableVisualStyles();
  if(args.Length==1 && args[0]=="target"){
   var target=new Form{Text="Probe test",ShowInTaskbar=true,Opacity=0};
   var timeout=new Timer{Interval=6000};timeout.Tick+=delegate{target.Close();};timeout.Start();
   Application.Run(target);GC.KeepAlive(timeout);return 0;
  }
  if(args.Length==1 && args[0]=="test"){
   using(Probe p=new Probe()){
    p.test=true;IntPtr sink=p.Handle;
    foreach(string preset in options)if(preset!=Common && Parse(preset)<0)return 4;
    Chords c=new Chords();
    if(c.Feed(65,false)!=0 || c.Feed(65,true)!=0)return 5;
    c.Feed(162,false);
    if(c.Feed(67,false)!=Parse("Ctrl+C") || c.Feed(67,false)!=0)return 6;
    c.Feed(67,true);c.Feed(160,false);
    if(c.Feed(88,false)!=Parse("Ctrl+Shift+X"))return 7;
    c.Feed(88,true);if(c.Feed(160,true)!=0 || c.Feed(162,true)!=0)return 8;
    c.Feed(161,false);if(c.Feed(161,true)!=4)return 9;
    if(Check(Parse("Win+L")).IndexOf("锁屏")<0 || Parse("A")!=-1)return 10;
    p.ShowChord(Parse("Ctrl+V"),0,0,IntPtr.Zero,0,true);
    if(!p.list.Items[0].SubItems[4].Text.Contains("可能拦截"))return 11;
    p.list.Items.Clear();
    if(!presets.Contains(Parse("Ctrl+Shift+X")) || !presets.Contains(Parse("Ctrl+C")))return 12;
    c.Feed(162,false);c.Feed(160,false);
    if(c.Feed(162,true)!=6 || c.Feed(160,true)!=0)return 13;
    if(!Check(Parse("Ctrl+Alt+F9")).Contains("已释放") && !Check(Parse("Ctrl+Alt+F9")).Contains("已有全局注册"))return 14;
    using(Process child=Process.Start(Application.ExecutablePath,"target")){
     try{
      child.WaitForInputIdle(3000);
      for(int i=0;i<50 && child.MainWindowHandle==IntPtr.Zero;i++){System.Threading.Thread.Sleep(30);child.Refresh();}
      IntPtr hwnd=child.MainWindowHandle;int pid;
      uint thread=GetWindowThreadProcessId(hwnd,out pid);
      if(thread==0 || pid!=child.Id)return 3;
      StartHook(thread);
      PostMessageW(hwnd,0x312,(IntPtr)1,(IntPtr)((65<<16)|3));
      for(int i=0;i<100 && p.list.Items.Count==0;i++){Application.DoEvents();System.Threading.Thread.Sleep(15);}
      return p.list.Items.Count==1 && p.list.Items[0].SubItems[1].Text=="Ctrl + Alt + A" && p.list.Items[0].SubItems[5].Text==child.Id.ToString() && p.list.Items[0].SubItems[6].Text==Application.ExecutablePath?0:2;
     }finally{StopHook();child.CloseMainWindow();child.WaitForExit(1500);}
    }
   }
  }  if(IntPtr.Size==4){
   if(args.Length!=1)return 1;
   try{using(Process parent=Process.GetProcessById(int.Parse(args[0]))){
    StartHook(0);var t=new Timer{Interval=250};
    t.Tick+=delegate{if(parent.HasExited)Application.ExitThread();};t.Start();Application.Run();GC.KeepAlive(t);
   }}catch{return 1;}finally{StopHook();}return 0;
  }
  using(var mutex=new System.Threading.Mutex(false,"Local\\HotkeyProbe7A9C26")){
   if(!mutex.WaitOne(0)){MessageBox.Show("检测工具已打开");return 1;}
   Application.Run(new Probe());
  }return 0;
 }
}






