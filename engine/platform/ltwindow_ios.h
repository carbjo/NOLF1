// ----------------------------------------------------------------------- //
//
// MODULE  : ltwindow_ios.h
//
// PURPOSE : What the iOS app (ios/) and the engine say to each other. Plain C,
//           so the app's Swift can call it through the bridging header.
//
// ⚠️ TWO THREADS, UNLIKE macOS
//
//   On the Mac the engine owns the main thread and pumps AppKit itself. UIKit
//   cannot be pumped like that, so on iOS the main thread belongs to UIKit and
//   NOLF1_Main runs on a thread of its own. Everything the app posts below may
//   be called from the main thread at any time; it is queued, and handed to
//   the engine on ITS thread, in order, inside LTWindow_PumpEvents.
//
// ----------------------------------------------------------------------- //

#ifndef __LT_WINDOW_IOS_H__
#define __LT_WINDOW_IOS_H__

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// The CAMetalLayer the game draws into. Main thread, before NOLF1_Main; the
// layer must outlive the game.
void NOLF1iOS_SetLayer(void* pCAMetalLayer);

// The layer's size in points and its scale. Main thread, before NOLF1_Main and
// at every layout after it.
void NOLF1iOS_SetSize(float fWidth, float fHeight, float fScale);

// ---- input ---- //

// A Windows virtual key (what the game's key handler takes).
void NOLF1iOS_Key(int nVK, bool bDown);
// Typed text, one printable ASCII character.
void NOLF1iOS_Char(int c);
// The pointer, in points from the layer's top left: menus.
void NOLF1iOS_Pointer(float x, float y);

// The same from where the pointer is now: a distance in points.
void NOLF1iOS_PointerBy(float dx, float dy);
// The view turned by this many mouse counts: gameplay. Fractions are kept.
void NOLF1iOS_Look(float dx, float dy);
// 0 left, 1 right, 2 middle; at the pointer's last position.
void NOLF1iOS_MouseButton(int nButton, bool bDown);
// Notches: +1 away from the player (zoom in), -1 towards.
void NOLF1iOS_Wheel(int nNotches);
// A game command (NOLF/Shared/CommandIDs.h), whatever keys are bound to it.
void NOLF1iOS_Command(int nCommand, bool bOn);
// Lets go of everything held.
void NOLF1iOS_ReleaseAll(void);

// ---- the game's state ---- //

// What the player looks at. The callback runs on the main thread at every change.
enum
{
    NOLF1IOS_VIEW_POINTER   = 0,    // menus, dialogue choices: point and click
    NOLF1IOS_VIEW_PLAY      = 1,    // the player flies the camera
    NOLF1IOS_VIEW_CINEMATIC = 2,    // nobody does; Space skips it
};
int  NOLF1iOS_View(void);
void NOLF1iOS_SetViewCallback(void (*pFn)(int nView));

// ---- lifecycle ---- //

// ⚠️ THE GPU MAY NOT BE USED IN THE BACKGROUND: iOS ends an app that does.
// Pausing parks the engine's thread at its next frame, with everything held
// let go, the settings saved and the sound stopped; false lets it run on.
void NOLF1iOS_SetPaused(bool bPaused);
// Waits until the engine is parked (or not running). False after fSeconds.
bool NOLF1iOS_WaitParked(double fSeconds);

#ifdef __cplusplus
}

// ---- the engine's side ---- //

// Called on the engine's thread as it parks (true) and runs on (false).
void LTWindow_SetSuspendHook(void (*pFn)(bool bSuspended));

// Parks here while the app is paused; returns at once otherwise. Called every
// frame by PumpEvents, and by the renderer before it opens a command buffer.
void LTWindow_ParkIfPaused();

// The game shows a cinematic (CInterfaceMgr::UpdateLetterBox).
void LTWindow_SetCinematic(bool bOn);
bool LTWindow_GetCinematic();

// The output's size in pixels.
bool LTWindow_PixelSize(int* pW, int* pH);

#endif // __cplusplus

#endif // __LT_WINDOW_IOS_H__
