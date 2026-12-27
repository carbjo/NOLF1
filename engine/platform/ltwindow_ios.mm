// ----------------------------------------------------------------------- //
//
// MODULE  : ltwindow_ios.mm
//
// PURPOSE : ltwindow.h for iOS: the same functions ltwindow.mm implements for
//           macOS. The view, the touches and the controls drawn over the game
//           are the app's (ios/); this file is only the seam between them and
//           the engine's thread -- see ltwindow_ios.h.
//
// ----------------------------------------------------------------------- //

#include <TargetConditionals.h>
#if TARGET_OS_IPHONE

#include "ltwindow.h"
#include "ltwindow_ios.h"
#include "ltinput.h"
#include "ltcomp.h"

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

namespace
{
    CAMetalLayer*               g_pLayer = nil;
    std::atomic<float>          g_fW(0.0f), g_fH(0.0f), g_fScale(1.0f);     // points
    std::atomic<bool>           g_bOpen(false);
    std::atomic<bool>           g_bShouldClose(false);
    std::atomic<bool>           g_bLook(false);
    std::atomic<bool>           g_bCinematic(false);
    std::atomic<int>            g_nView(NOLF1IOS_VIEW_POINTER);
    std::atomic<void (*)(int)>  g_fnView(0);
    LTWindowPointMapFn          g_fnPointMap = 0;       // the engine's thread only

    // ---- what the app posted, waiting for the engine's thread ---- //
    struct Post
    {
        enum Kind { kKey, kChar, kPointer, kPointerBy, kLook, kButton, kWheel, kCommand, kRelease };
        Kind    m_Kind;
        int     m_Code;
        bool    m_bDown;
        float   m_X, m_Y;
    };
    std::mutex                  g_PostLock;
    std::deque<Post>            g_Posts;

    void AddPost(Post::Kind k, int nCode, bool bDown, float x, float y)
    {
        std::lock_guard<std::mutex> l(g_PostLock);
        // One finger sends up to 120 moves a second; while a level loads nobody
        // reads them. They add up instead of piling up.
        if (!g_Posts.empty() && g_Posts.back().m_Kind == k)
        {
            Post& p = g_Posts.back();
            if (k == Post::kLook || k == Post::kPointerBy) { p.m_X += x; p.m_Y += y; return; }
            if (k == Post::kPointer) { p.m_X = x; p.m_Y = y; return; }
        }
        // Old input is worse than none -- but never drop the letting-go.
        if (g_Posts.size() >= 256 && bDown) return;
        const Post p = { k, nCode, bDown, x, y };
        g_Posts.push_back(p);
    }

    // ---- pausing ---- //
    std::mutex                  g_PauseLock;
    std::condition_variable     g_PauseChanged;
    bool                        g_bPaused = false;
    bool                        g_bParked = false;
    void                        (*g_fnSuspend)(bool) = 0;

    int                         g_nPtrX = 0, g_nPtrY = 0;   // surface pixels
    float                       g_fPtrX = 0, g_fPtrY = 0;   // the same, for slow fingers

    void Push(int nKind, int nCode, int nButton)
    {
        LTInputEvent ev;
        memset(&ev, 0, sizeof(ev));
        ev.m_Kind = nKind;
        ev.m_Code = nCode;
        ev.m_Button = nButton;
        ev.m_X = g_nPtrX;
        ev.m_Y = g_nPtrY;
        LTInput_Push(ev);
    }

    void Deliver(const Post& p)
    {
        switch (p.m_Kind)
        {
            case Post::kKey:     Push(p.m_bDown ? LTInputEvent::kKeyDown : LTInputEvent::kKeyUp, p.m_Code, 0); break;
            case Post::kChar:    Push(LTInputEvent::kChar, p.m_Code, 0); break;
            case Post::kButton:  Push(p.m_bDown ? LTInputEvent::kMouseDown : LTInputEvent::kMouseUp, 0, p.m_Code); break;
            case Post::kCommand: Push(LTInputEvent::kCommand, p.m_Code, p.m_bDown ? 1 : 0); break;
            case Post::kRelease: Push(LTInputEvent::kFocusLost, 0, 0); break;
            case Post::kWheel:
            {
                LTInputEvent ev;
                memset(&ev, 0, sizeof(ev));
                ev.m_Kind = LTInputEvent::kWheel;
                ev.m_DY = p.m_Code > 0 ? 1 : -1;
                for (int i = abs(p.m_Code); i > 0; --i) LTInput_Push(ev);
                break;
            }
            case Post::kLook:
                // ⚠️ NOT AN EVENT WITH m_DX/m_DY: those are whole mouse counts,
                // and one is 0.18 degrees -- a slow finger would stand still.
                LTInput_AddLook(p.m_X, p.m_Y);
                break;
            case Post::kPointer:
            {
                const float sc = g_fScale.load();
                int x = 0, y = 0;
                // The mapper is the compositor's and reads its last frame, so
                // it is asked here, on the engine's thread, never by a touch.
                if (g_fnPointMap && g_fnPointMap(p.m_X * sc, p.m_Y * sc, &x, &y))
                { g_nPtrX = x; g_nPtrY = y; g_fPtrX = (float)x; g_fPtrY = (float)y; }
                Push(LTInputEvent::kMouseMove, 0, 0);
                break;
            }
            case Post::kPointerBy:
            {
                const float sc = g_fScale.load();
                if (!LTComp_MoveOnSurface(p.m_X * sc, p.m_Y * sc, &g_fPtrX, &g_fPtrY)) break;
                g_nPtrX = (int)g_fPtrX; g_nPtrY = (int)g_fPtrY;
                Push(LTInputEvent::kMouseMove, 0, 0);
                break;
            }
        }
    }
}


// ----------------------------------------------------------------------- //
// The app's side.
// ----------------------------------------------------------------------- //

extern "C" void NOLF1iOS_SetLayer(void* p) { g_pLayer = (__bridge CAMetalLayer*)p; }

extern "C" void NOLF1iOS_SetSize(float w, float h, float sc)
{
    if (w <= 0 || h <= 0 || sc <= 0) return;
    g_fW = w; g_fH = h; g_fScale = sc;
}

extern "C" void NOLF1iOS_Key(int nVK, bool b)         { if (nVK) AddPost(Post::kKey, nVK, b, 0, 0); }
extern "C" void NOLF1iOS_Char(int c)                  { if (c >= 32 && c < 127) AddPost(Post::kChar, c, true, 0, 0); }
extern "C" void NOLF1iOS_Pointer(float x, float y)    { AddPost(Post::kPointer, 0, true, x, y); }
extern "C" void NOLF1iOS_PointerBy(float dx, float dy) { AddPost(Post::kPointerBy, 0, true, dx, dy); }
extern "C" void NOLF1iOS_Look(float dx, float dy)     { AddPost(Post::kLook, 0, true, dx, dy); }
extern "C" void NOLF1iOS_MouseButton(int n, bool b)   { AddPost(Post::kButton, n, b, 0, 0); }
extern "C" void NOLF1iOS_Wheel(int n)                 { if (n) AddPost(Post::kWheel, n, true, 0, 0); }
extern "C" void NOLF1iOS_Command(int n, bool b)       { AddPost(Post::kCommand, n, b, 0, 0); }
extern "C" void NOLF1iOS_ReleaseAll(void)             { AddPost(Post::kRelease, 0, false, 0, 0); }

extern "C" int  NOLF1iOS_View(void)                   { return g_nView.load(); }
extern "C" void NOLF1iOS_SetViewCallback(void (*pFn)(int)) { g_fnView = pFn; }

extern "C" void NOLF1iOS_SetPaused(bool b)
{
    std::lock_guard<std::mutex> l(g_PauseLock);
    g_bPaused = b;
    g_PauseChanged.notify_all();
}

extern "C" bool NOLF1iOS_WaitParked(double fSeconds)
{
    std::unique_lock<std::mutex> l(g_PauseLock);
    return g_PauseChanged.wait_for(l, std::chrono::duration<double>(fSeconds),
                                   [] { return g_bParked || !g_bOpen.load() || !g_bPaused; });
}

extern "C" void NOLF1_RequestQuit(void) { LTWindow_RequestClose(); }


// ----------------------------------------------------------------------- //
// The engine's side.
// ----------------------------------------------------------------------- //

void LTWindow_SetSuspendHook(void (*pFn)(bool)) { g_fnSuspend = pFn; }

void LTWindow_ParkIfPaused()
{
    {
        std::lock_guard<std::mutex> l(g_PauseLock);
        if (!g_bPaused) return;
    }
    // Everything held is let go: the finger's "up" may never arrive.
    {
        std::lock_guard<std::mutex> l(g_PostLock);
        g_Posts.clear();
    }
    Push(LTInputEvent::kFocusLost, 0, 0);
    if (g_fnSuspend) g_fnSuspend(true);
    {
        std::unique_lock<std::mutex> l(g_PauseLock);
        g_bParked = true;
        g_PauseChanged.notify_all();
        g_PauseChanged.wait(l, [] { return !g_bPaused; });
        g_bParked = false;
    }
    if (g_fnSuspend) g_fnSuspend(false);
}

bool LTWindow_PixelSize(int* pW, int* pH)
{
    const float sc = g_fScale.load();
    const int w = (int)lroundf(g_fW.load() * sc), h = (int)lroundf(g_fH.load() * sc);
    if (w <= 0 || h <= 0) return false;
    *pW = w; *pH = h;
    return true;
}

bool LTWindow_Wanted()
{
    static const bool s_b = []() {
        const char* p = getenv("LT_WINDOW");
        return p && p[0] && p[0] != '0';
    }();
    return s_b;
}

bool LTWindow_Open(int nWidth, int nHeight, const char*)
{
    if (!LTWindow_Wanted()) return false;
    if (g_bOpen) return true;
    if (!g_pLayer) { fprintf(stderr, "[LTWINDOW] no layer to draw into\n"); return false; }
    g_bShouldClose = false;
    g_bOpen = true;
    fprintf(stderr, "[LTWINDOW] surface %dx%d on a %.0fx%.0f point layer @%.1fx\n",
            nWidth, nHeight, g_fW.load(), g_fH.load(), g_fScale.load());
    return true;
}

// The CoreGraphics path, for LT_SOFTWARE=1. The Metal layer is the only one the
// app shows, so there is nothing here to draw it with.
void LTWindow_Present(const unsigned char*, int, int)
{
    static bool s_bSaid = false;
    if (!s_bSaid) { s_bSaid = true; fprintf(stderr, "[LTWINDOW] the software present does not exist on iOS\n"); }
}

// ⚠️ EVERYTHING WAITING, NOT ONLY THE KEYS as on the Mac: what the app posted is
// one queue, and a "let go of everything" in it must not overtake the press
// before it. LTInput_Clear, called next, drops the keys and commands and leaves
// the clicks to the menus. PumpEvents' one-frame rule does not apply: a tap that
// is already over never happened.
void LTWindow_PumpKeys()
{
    if (!g_bOpen) return;
    std::deque<Post> now;
    {
        std::lock_guard<std::mutex> l(g_PostLock);
        now.swap(g_Posts);
    }
    for (size_t i = 0; i < now.size(); ++i) Deliver(now[i]);
}

void LTWindow_PumpEvents()
{
    if (!g_bOpen) return;
    LTWindow_ParkIfPaused();

    // ⚠️ A PRESS IS SEEN FOR AT LEAST ONE FRAME. A quick tap can go down and up
    // between two frames, and what the game polls (Duck, Jump) would never have
    // been down. So the "up" of something that went down in this very pump
    // waits for the next one, with everything after it -- the order holds.
    std::deque<Post> now;
    {
        std::lock_guard<std::mutex> l(g_PostLock);
        size_t n = 0;
        for (; n < g_Posts.size(); ++n)
        {
            const Post& p = g_Posts[n];
            const bool bHold = p.m_Kind == Post::kKey || p.m_Kind == Post::kButton || p.m_Kind == Post::kCommand;
            if (!bHold || p.m_bDown) continue;
            bool bFresh = false;
            for (size_t i = 0; i < n && !bFresh; ++i)
                bFresh = g_Posts[i].m_Kind == p.m_Kind && g_Posts[i].m_Code == p.m_Code && g_Posts[i].m_bDown;
            if (bFresh) break;
        }
        now.assign(g_Posts.begin(), g_Posts.begin() + (long)n);
        g_Posts.erase(g_Posts.begin(), g_Posts.begin() + (long)n);
    }
    // The pointer starts in the middle of the picture: a finger moves it from
    // where it is, and the corner it starts in otherwise is a long way off.
    static bool s_bPlaced = false;
    float fX = 0, fY = 0;
    if (!s_bPlaced && LTComp_MoveOnSurface(0, 0, &fX, &fY))
    {
        s_bPlaced = true;
        const Post p = { Post::kPointer, 0, true, g_fW.load() / 2, g_fH.load() / 2 };
        Deliver(p);
    }
    for (size_t i = 0; i < now.size(); ++i) Deliver(now[i]);
}

bool LTWindow_ShouldClose()     { return g_bShouldClose.load(); }
void LTWindow_RequestClose()    { g_bShouldClose = true; }
void* LTWindow_GetContentView() { return g_bOpen ? (__bridge void*)g_pLayer : 0; }

void LTWindow_SetTitle(const char* p)
{
    // There is no title bar; LT_TITLETRACE=1 shows the frame rate in the log.
    static const bool s_b = getenv("LT_TITLETRACE") != 0;
    if (s_b && p) { printf("[WINDOW] title: %s\n", p); fflush(stdout); }
}

static void ReportView()
{
    const int n = !g_bLook.load() ? NOLF1IOS_VIEW_POINTER
                : g_bCinematic.load() ? NOLF1IOS_VIEW_CINEMATIC : NOLF1IOS_VIEW_PLAY;
    if (g_nView.exchange(n) == n || !g_fnView.load()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        // What it is NOW: two quick changes must not end on the first one.
        if (void (*fn)(int) = g_fnView.load()) fn(g_nView.load());
    });
}

void LTWindow_SetCinematic(bool b) { g_bCinematic = b; }
bool LTWindow_GetCinematic() { return g_bCinematic.load(); }
void LTWindow_SetMouseLook(bool b) { g_bLook = b; ReportView(); }   // the host, every frame
bool LTWindow_GetMouseLook() { return g_bLook.load(); }
void LTWindow_SetOwnPointer(bool) {}     // iOS has no arrow to hide

float LTWindow_ScreenAspect()
{
    const float h = g_fH.load();
    return h > 0.0f ? g_fW.load() / h : 0.0f;
}

bool LTWindow_ScreenSize(int* pW, int* pH)
{
    if (!pW || !pH) return false;
    *pW = (int)g_fW.load(); *pH = (int)g_fH.load();
    return *pW > 0 && *pH > 0;
}

bool LTWindow_IsFullScreen()                        { return true; }
void LTWindow_SetPointMapper(LTWindowPointMapFn fn) { g_fnPointMap = fn; }
void LTWindow_SetContentSize(int, int)              {}


// ----------------------------------------------------------------------- //
// Pacing by the display -- see ltwindow.h; the same as ltwindow.mm's.
// ----------------------------------------------------------------------- //

@interface LTRefreshTicker : NSObject
- (void)tick:(CADisplayLink*)link;
@end

static dispatch_semaphore_t             g_semTick = nil;
static std::atomic<unsigned long long>  g_nTicks(0);
static std::atomic<double>              g_fTickPeriod(0.0);
static unsigned long long               g_nTickSeen = 0;
static CADisplayLink*                   g_pLink = nil;
static NSThread*                        g_pTickThread = nil;
static bool                             g_bTickTried = false;

@implementation LTRefreshTicker
- (void)tick:(CADisplayLink*)link
{
    const double d = [link targetTimestamp] - [link timestamp];
    if (d > 0.0) g_fTickPeriod.store(d);
    g_nTicks.fetch_add(1);
    dispatch_semaphore_signal(g_semTick);
}
@end

static void LTWindow_StartTicker()
{
    if (g_bTickTried) return;
    g_bTickTried = true;
    g_semTick = dispatch_semaphore_create(0);

    float fMax = 60.0f;
    if (const char* p = getenv("LT_MAXFPS")) fMax = (float)atof(p);
    if (fMax < 10.0f) fMax = 60.0f;

    dispatch_semaphore_t ready = dispatch_semaphore_create(0);
    g_pTickThread = [[NSThread alloc] initWithBlock:^{
        @autoreleasepool
        {
            g_pLink = [CADisplayLink displayLinkWithTarget:[[LTRefreshTicker alloc] init] selector:@selector(tick:)];
            [g_pLink setPreferredFrameRateRange:CAFrameRateRangeMake(fMax < 30.0f ? fMax : 30.0f, fMax, fMax)];
            [g_pLink addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
            dispatch_semaphore_signal(ready);
        }
        for (;;) @autoreleasepool
        {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
        }
    }];
    [g_pTickThread setName:@"NOLF display refresh"];
    [g_pTickThread setQualityOfService:NSQualityOfServiceUserInteractive];
    [g_pTickThread start];
    dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
    printf("[WINDOW] paced by the display: up to %.0f Hz\n", fMax);
    fflush(stdout);
}

bool LTWindow_WaitForRefresh()
{
    if (!g_bOpen) return false;
    LTWindow_StartTicker();

    unsigned long long n = g_nTicks.load();
    if (n == g_nTickSeen)
    {
        while (dispatch_semaphore_wait(g_semTick, DISPATCH_TIME_NOW) == 0) {}
        n = g_nTicks.load();
        if (n == g_nTickSeen)
        {
            if (dispatch_semaphore_wait(g_semTick, dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC)) != 0)
                return false;
            n = g_nTicks.load();
        }
    }
    g_nTickSeen = n;
    return true;
}

double LTWindow_RefreshInterval() { return g_fTickPeriod.load(); }

void LTWindow_Close()
{
    LTWindow_SetMouseLook(false);
    if (!g_bOpen) return;
    {
        std::lock_guard<std::mutex> l(g_PauseLock);
        g_bOpen = false;
        g_PauseChanged.notify_all();
    }
    fprintf(stderr, "[LTWINDOW] closed\n");
}

#endif // TARGET_OS_IPHONE
