// Windows presentation host. The embedded game owns simulation, camera and draw order.
#define NOMINMAX
#include <windows.h>
#include <windowsx.h>
#include <mmsystem.h>
#include <shlobj.h>
#include <algorithm>
#include <chrono>
#include <fstream>
#include <string>
#include "lua.h"
#include "lualib.h"
#include "Luau/CodeGen.h"

constexpr int W=640, H=360;
static DWORD pixels[H][W];
static BITMAPINFO bitmap{};
static unsigned char keys[256], taps[256];
static bool focused=true, fullscreen=false, running=true;
static RECT oldWindow{};
static int scale=2, left=0, top=0;
static std::wstring status;

// Keep absolute aiming, including at the edges of a letterboxed viewport.
static bool clipped=false, playing=false, sizing=false;
static void freePointer() {
    if(clipped) ClipCursor(nullptr);
    clipped=false;
}
static void updatePointer(HWND win) {
    if(!playing || !focused || sizing || IsIconic(win) || GetForegroundWindow()!=win) {
        freePointer();
        return;
    }
    RECT bounds{left,top,left+W*scale,top+H*scale};
    MapWindowPoints(win,nullptr,reinterpret_cast<POINT*>(&bounds),2);
    if(ClipCursor(&bounds)) {
        clipped=true;
        SetCursor(nullptr);
    }
}
static void paint(HDC dc) {
    SetStretchBltMode(dc,COLORONCOLOR);
    StretchDIBits(dc,left,top,W*scale,H*scale,0,0,W,H,pixels,&bitmap,DIB_RGB_COLORS,SRCCOPY);
}
static bool capture(const std::wstring& path) {
    BITMAPFILEHEADER f{};
    f.bfType=0x4d42; f.bfOffBits=sizeof(f)+sizeof(BITMAPINFOHEADER);
    f.bfSize=f.bfOffBits+sizeof(pixels);
    std::ofstream out(path.c_str(),std::ios::binary);
    out.write((char*)&f,sizeof(f)).write((char*)&bitmap.bmiHeader,sizeof(bitmap.bmiHeader))
       .write((char*)pixels,sizeof(pixels));
    return out.good();
}
static void screenshot() {
    wchar_t dir[MAX_PATH], name[100];
    SYSTEMTIME t; GetLocalTime(&t);
    swprintf_s(name,L"\\SlimeArena-%04d%02d%02d-%02d%02d%02d-%03d.bmp",t.wYear,t.wMonth,t.wDay,t.wHour,t.wMinute,t.wSecond,t.wMilliseconds);
    bool ok=SUCCEEDED(SHGetFolderPathW(nullptr,CSIDL_MYPICTURES,nullptr,0,dir)) &&
            capture(std::wstring(dir)+name);
    status=ok?L"Saved in Pictures":L"Capture failed";
}
static void key(int k,bool down) {
    if(k<0 || k>255) return;
    if(down && !keys[k]) taps[k]=1;
    keys[k]=down;
}
static LRESULT CALLBACK events(HWND win,UINT msg,WPARAM wp,LPARAM lp) {
    switch(msg) {
    case WM_DESTROY: freePointer(); running=false; return 0;
    case WM_KILLFOCUS:
        freePointer();
        if(GetCapture()==win) ReleaseCapture();
        focused=false; ZeroMemory(keys,sizeof(keys)); ZeroMemory(taps,sizeof(taps)); return 0;
    case WM_SETFOCUS: focused=true; updatePointer(win); return 0;
    case WM_ENTERSIZEMOVE: sizing=true; freePointer(); return 0;
    case WM_EXITSIZEMOVE: sizing=false; updatePointer(win); return 0;
    case WM_MOVE: updatePointer(win); return 0;
    case WM_SIZE:
        scale=std::max(1,std::min(LOWORD(lp)/W,HIWORD(lp)/H));
        left=(LOWORD(lp)-scale*W)/2; top=(HIWORD(lp)-scale*H)/2;
        updatePointer(win); InvalidateRect(win,nullptr,TRUE); return 0;
    case WM_GETMINMAXINFO: {
        auto* info=(MINMAXINFO*)lp;
        RECT r{0,0,W,H}; AdjustWindowRect(&r,WS_OVERLAPPEDWINDOW,FALSE);
        info->ptMinTrackSize={r.right-r.left,r.bottom-r.top}; return 0;
    }
    case WM_PAINT: {
        PAINTSTRUCT p; HDC dc=BeginPaint(win,&p); paint(dc); EndPaint(win,&p); return 0;
    }
    case WM_KEYDOWN:
        if(!(lp & (1<<30))) {
            if(wp==VK_F8) screenshot();
            if(wp==VK_F11) {
                MONITORINFO monitor{sizeof(monitor)};
                GetMonitorInfo(MonitorFromWindow(win,MONITOR_DEFAULTTONEAREST),&monitor);
                if(!fullscreen) GetWindowRect(win,&oldWindow);
                fullscreen=!fullscreen;
                auto r=fullscreen?monitor.rcMonitor:oldWindow;
                SetWindowLongPtr(win,GWL_STYLE,(fullscreen?WS_POPUP:WS_OVERLAPPEDWINDOW)|WS_VISIBLE);
                SetWindowPos(win,nullptr,r.left,r.top,r.right-r.left,r.bottom-r.top,SWP_NOZORDER|SWP_FRAMECHANGED);
            }
        }
        key(int(wp),true); return 0;
    case WM_KEYUP: key(int(wp),false); return 0;
    case WM_LBUTTONDOWN: case WM_RBUTTONDOWN:
        SetCapture(win); key(msg==WM_LBUTTONDOWN?1:2,true); return 0;
    case WM_LBUTTONUP: case WM_RBUTTONUP:
        key(msg==WM_LBUTTONUP?1:2,false);
        if(!keys[1]&&!keys[2]) ReleaseCapture(); return 0;
    case WM_SETCURSOR:
        if(LOWORD(lp)==HTCLIENT) { SetCursor(clipped?nullptr:LoadCursor(nullptr,IDC_ARROW)); return TRUE; }
    }
    return DefWindowProcW(win,msg,wp,lp);
}

static int rect(lua_State* L) {
    int x=luaL_checkinteger(L,1), y=luaL_checkinteger(L,2);
    int x2=std::min(W,x+luaL_checkinteger(L,3)), y2=std::min(H,y+luaL_checkinteger(L,4));
    DWORD rgb=luaL_checkinteger(L,5);
    x=std::max(x,0);
    if(x<x2) for(int j=std::max(0,y);j<y2;j++) std::fill(pixels[j]+x,pixels[j]+x2,rgb);
    return 0;
}
static int blit(lua_State* L) {
    size_t size;
    auto data=(unsigned char*)luaL_checkbuffer(L,1,&size);
    int stride=luaL_checkinteger(L,2), x=luaL_checkinteger(L,3), y=luaL_checkinteger(L,4);
    int sx=luaL_checkinteger(L,5), sy=luaL_checkinteger(L,6);
    int w=luaL_checkinteger(L,7), h=luaL_checkinteger(L,8), zoom=luaL_checkinteger(L,9);
    int tint=luaL_optinteger(L,10,-1);
    if(stride<1||sx<0||sy<0||w<0||h<0||sx+w>stride||size_t(sy+h)>size/4/stride||zoom<1||zoom>4)
        luaL_error(L,"Invalid sprite bounds");
    for(int j=std::max(0,-y);j<h*zoom && y+j<H;j++) {
        auto row=data+4*((sy+j/zoom)*stride+sx);
        for(int i=std::max(0,-x);i<w*zoom && x+i<W;i++) {
            auto p=row+4*(i/zoom);
            unsigned a=p[3]; if(!a) continue;
            DWORD rgb=tint>=0?tint:(p[0]<<16)|(p[1]<<8)|p[2];
            auto& d=pixels[y+j][x+i];
            if(a==255) d=rgb;
            else {
                auto mix=[&](int shift){return ((((rgb>>shift)&255)*a+((d>>shift)&255)*(255-a)+127)/255)<<shift;};
                d=mix(16)|mix(8)|mix(0);
            }
        }
    }
    return 0;
}

int WINAPI WinMain(HINSTANCE app,HINSTANCE,LPSTR args,int) {
    SetProcessDPIAware();
    bool test=std::string(args)=="--test";
    bool smoke=std::string(args)=="--window-test";
    auto& b=bitmap.bmiHeader;
    b.biSize=sizeof(b); b.biWidth=W; b.biHeight=-H; b.biPlanes=1; b.biBitCount=32;
    lua_State* L=luaL_newstate();
    luaL_openlibs(L);
    lua_pushcfunction(L,rect,"rect"); lua_setglobal(L,"rect");
    lua_pushcfunction(L,blit,"blit"); lua_setglobal(L,"blit");
    auto err=[&](){
        freePointer();
        const char* reason=lua_tostring(L,-1);
        if(test || smoke) std::ofstream("error.txt")<<reason;
        else MessageBoxA(nullptr,reason,"Slime Arena",MB_ICONERROR);
        lua_close(L); return 1;
    };
    bool native=Luau::CodeGen::isSupported();
    if(native) Luau::CodeGen::create(L);
    auto res=FindResourceA(app,MAKEINTRESOURCEA(101),RT_RCDATA);
    if(!res) return 2;
    auto data=(const char*)LockResource(LoadResource(app,res));
    if(luau_load(L,"SlimeArena",data,SizeofResource(app,res),0)) return err();
    if(native) Luau::CodeGen::compile(L,-1,0);
    if(lua_pcall(L,0,1,0)) return err();
    HWND win=nullptr;
    if(!test) {
        WNDCLASSW wc{}; wc.hInstance=app; wc.lpfnWndProc=events; wc.lpszClassName=L"SlimeArena";
        wc.hbrBackground=(HBRUSH)GetStockObject(BLACK_BRUSH); RegisterClassW(&wc);
        RECT area; SystemParametersInfo(SPI_GETWORKAREA,0,&area,0);
        int z=std::clamp(std::min((int(area.right-area.left)-16)/W,(int(area.bottom-area.top)-44)/H),1,2);
        RECT r{0,0,W*z,H*z}; AdjustWindowRect(&r,WS_OVERLAPPEDWINDOW,FALSE);
        win=CreateWindowW(wc.lpszClassName,L"Slime Arena",WS_OVERLAPPEDWINDOW|(smoke?0:WS_VISIBLE),
            CW_USEDEFAULT,CW_USEDEFAULT,r.right-r.left,r.bottom-r.top,nullptr,nullptr,app,nullptr);
        if(!win) return 3;
        if(smoke) {
            PostMessage(win,WM_KEYDOWN,'2',0);
            PostMessage(win,WM_KEYUP,'2',0);
            PostMessage(win,WM_KEYDOWN,'D',0);
        }
    }
    using Clock=std::chrono::steady_clock;
    const auto tick=std::chrono::nanoseconds(1000000000/60);
    auto next=Clock::now(), start=next;
    int frames=0,fps=60;
    timeBeginPeriod(1);
    for(int i=1;running;) {
        MSG msg;
        while(PeekMessage(&msg,nullptr,0,0,PM_REMOVE)) {TranslateMessage(&msg); DispatchMessage(&msg);}
        if(!running) break;
        if(!test && !smoke && (!focused || IsIconic(win))) {Sleep(40); next=Clock::now(); continue;}
        auto now=Clock::now();
        if(!test && now<next) {Sleep(1); continue;}
        if(now-next>tick*4) next=now;
        next+=tick;
        POINT pt{}; GetCursorPos(&pt); if(win) ScreenToClient(win,&pt);
        lua_pushvalue(L,1);
        lua_pushlstring(L,(char*)keys,256); lua_pushlstring(L,(char*)taps,256);
        lua_pushinteger(L,(pt.x-left)/scale); lua_pushinteger(L,(pt.y-top)/scale);
        lua_pushinteger(L,fps); lua_pushinteger(L,test?i:0);
        ZeroMemory(taps,sizeof(taps));
        if(lua_pcall(L,6,1,0)) return err();
        bool paused=lua_toboolean(L,-1);
        if(test && paused!=(i==540)) return 5;
        bool active=!test && !smoke && !paused;
        lua_pop(L,1);
        if(active!=playing) {
            playing=active;
            updatePointer(win);
            if(!active && focused) SetCursor(LoadCursor(nullptr,IDC_ARROW));
        } else if(active && !clipped) updatePointer(win);
        if(test) {
            if(i%90==0 && !capture(L"scene"+std::to_wstring(i)+L".bmp")) return 4;
            if(i==1440) break;
        } else {
            HDC dc=GetDC(win); paint(dc); ReleaseDC(win,dc);
            if(smoke && i==60) {
                if(!capture(L"window.bmp")) return 4;
                DestroyWindow(win);
            }
            frames++;
            if(now-start>=std::chrono::seconds(1)) {
                fps=int(frames/std::chrono::duration<double>(now-start).count()+0.5);
                auto title=L"Slime Arena   |   "+std::to_wstring(fps)+L" FPS   "+status;
                SetWindowTextW(win,title.c_str()); status.clear(); frames=0; start=now;
            }
        }
        i++;
    }
    freePointer(); timeEndPeriod(1); lua_close(L);
    return 0;
}
