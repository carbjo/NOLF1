// NOLF1iOS-Bridging-Header.h -- the engine, as the iOS app calls it.
//
// The engine and the game's client code are linked INTO the app (nolf1core,
// -force_load), as in the Mac launcher; the game module is embedded as
// Frameworks/libnolfobject.dylib and dlopened by the engine.

#ifndef NOLF1_IOS_BRIDGING_HEADER_H
#define NOLF1_IOS_BRIDGING_HEADER_H

// The whole game. ⚠️ Once per process, and on iOS never on the main thread.
int NOLF1_Main(int argc, char** argv);
void NOLF1_RequestQuit(void);

#include "ltwindow_ios.h"

#endif
