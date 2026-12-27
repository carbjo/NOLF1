// ----------------------------------------------------------------------- //
//
// enginetest_clock.cpp -- GetTickCount, as the game's interface effects see it.
//
// ⚠️ CWinUtil::GetTime() is `(float)GetTickCount() / 1000.0f`. Counted from
// 1970 the ticks were past what a float can hold to the millisecond, the clock
// moved in 250 ms steps, and the menus' flower turned in jerks. Only a run in
// real time shows it: the fixed timestep has a tick source of its own.
//
// ----------------------------------------------------------------------- //

#include "windows.h"
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

// The keyboard's half of windows_compat.c lives in the window layer.
unsigned int LTPlatform_MapVirtualKey(unsigned int, unsigned int) { return 0; }

static int g_nPass = 0, g_nFail = 0;
static void check(bool b, const char* p)
{ printf("  %s  %s\n", b ? "ok  " : "FAIL", p); if (b) ++g_nPass; else ++g_nFail; }

static DWORD Fixed(void) { return 1234u; }

int main()
{
    int nStill = 0; float fMax = 0.0f;
    const DWORD n0 = GetTickCount();
    float fPrev = (float)n0 / 1000.0f;
    for (int i = 0; i < 60; ++i)
    {
        usleep(16000);
        const float f = (float)GetTickCount() / 1000.0f;    // CWinUtil::GetTime
        if (f <= fPrev) ++nStill;
        if (f - fPrev > fMax) fMax = f - fPrev;
        fPrev = f;
    }
    const DWORD nRan = GetTickCount() - n0;
    printf("        60 frames of 16 ms: %d without movement, longest step %.1f ms, %u ms in all\n",
           nStill, fMax * 1000.0f, (unsigned)nRan);
    check(n0 < 60000u, "the ticks count from the program's start");
    check(nStill == 0, "the game's float clock moves every frame");
    check(nRan >= 960u && nRan < 10000u, "and at the speed of real time");
    LTCompat_SetTickSource(Fixed);
    check(GetTickCount() == 1234u, "the engine's own tick source still wins");
    LTCompat_SetTickSource(0);
    printf("\n=== %d passed, %d failed ===\n", g_nPass, g_nFail);
    return g_nFail ? 1 : 0;
}
