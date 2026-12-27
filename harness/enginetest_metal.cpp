// ----------------------------------------------------------------------- //
//
// enginetest_metal.cpp -- does the GPU backend draw the same picture?
//
// ⚠️ WHY THIS EXISTS AND WHAT IT CAN AND CANNOT SAY. A GPU renderer will never
// match a software rasteriser bit for bit: different fill rules on shared
// edges, different filtering, different interpolation precision. So the check
// cannot be equality, and a check that cannot be equality needs a threshold --
// which is exactly the kind of check that passes anything if nobody proves it
// discriminates.
//
// So this asserts THREE things, and the third is the one that matters:
//
//   1. the GPU frame is not blank (it drew something at all);
//   2. it agrees with the software frame within a tolerance;
//   3. NEGATIVE CONTROL -- the same comparison against a DIFFERENT view scores
//      far worse. Without that, a loose tolerance would pass two arbitrary
//      pictures and the suite would be decorative.
//
// ⚠️ Skips rather than fails when no Metal device is present. A headless build
// machine having no GPU is not a defect in the renderer.
//
// ----------------------------------------------------------------------- //

#include "windows.h"
#include "lithtech.h"
#include "mfcstub.h"

#include "ltworldrender.h"
#include "ltmetal.h"
#include "ltfilemgr.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <vector>

// ⚠️ The window layer is linked for its NSView, and its event handlers call
// into the input layer -- which needs the Win32 compat shim. Stubbing these
// symbols keeps this suite about the RENDERER: it never opens a window, so no
// event can reach them. Pulling the shim in instead would make a graphics test
// depend on the input stack, which is how test suites become unmaintainable.
struct LTInputEvent;
void LTInput_Push(const LTInputEvent&) {}
int  LTInput_MacKeyToVK(int) { return 0; }
int  LTInput_MacModifierToVK(int, unsigned long, bool*, bool*) { return 0; }   // flagsChanged

// One run-time sprite, for the FLAG_ROTATEABLESPRITE check (5em).
struct OneSprite : public ILTWorldDynamicObjects
{
    LTDynamicSprite m_S;
    bool            m_bOn = true;
    unsigned int Count() const override { return 0; }
    bool         Get(unsigned int, LTDynamicModel&) const override { return false; }
    unsigned int SpriteCount() const override { return m_bOn ? 1u : 0u; }
    bool         GetSprite(unsigned int i, LTDynamicSprite& out) const override
    { if (i || !m_bOn) return false; out = m_S; return true; }
};

// One game model, for the model-chrome check (5en).
struct OneModel : public ILTWorldDynamicObjects
{
    LTDynamicModel m_M;
    unsigned int Count() const override { return 1; }
    bool         Get(unsigned int i, LTDynamicModel& out) const override
    { if (i) return false; out = m_M; return true; }
};

static int g_nPass = 0, g_nFail = 0;
static void ok(const char* w)            { printf("  ok    %s\n", w); ++g_nPass; }
static void bad(const char* w)           { printf("  FAIL  %s\n", w); ++g_nFail; }
static void check(bool b, const char* w) { b ? ok(w) : bad(w); }

// Mean absolute difference per channel, and the share of pixels that agree
// closely. Two renderings of the SAME view differ at edges and on filtered
// texels; two renderings of DIFFERENT views disagree nearly everywhere.
struct Diff { double m_fMean; double m_fCloseShare; };

static Diff Compare(const std::vector<unsigned char>& a,
                    const std::vector<unsigned char>& b)
{
    Diff d; d.m_fMean = 0; d.m_fCloseShare = 0;
    if (a.size() != b.size() || a.empty()) return d;

    double sum = 0; long long nClose = 0, nPix = 0;
    for (size_t i = 0; i < a.size(); i += 4)
    {
        int dr = abs((int)a[i]   - (int)b[i]);
        int dg = abs((int)a[i+1] - (int)b[i+1]);
        int db = abs((int)a[i+2] - (int)b[i+2]);
        sum += dr + dg + db;
        if (dr <= 40 && dg <= 40 && db <= 40) ++nClose;
        ++nPix;
    }
    d.m_fMean = sum / (double)(nPix * 3);
    d.m_fCloseShare = (double)nClose / (double)nPix;
    return d;
}

int main(int argc, char** argv)
{
    std::vector<const char*> dirs;
    for (int i = 1; i < argc; ++i) dirs.push_back(argv[i]);
    if (dirs.empty()) { fprintf(stderr, "usage: enginetest_metal <dirs...>\n"); return 2; }

    printf("\n--- Metal backend ---\n");

    char err[256] = { 0 };
    if (!LTMetal_SelfTest(err, sizeof err))
    {
        printf("        no usable Metal device (%s) -- SKIPPED\n", err[0] ? err : "?");
        printf("\n=== %d passed, %d failed ===\n", g_nPass, g_nFail);
        return 0;
    }
    ok("the device, shaders, vertex layout and pipeline all come up");

    CLTFileMgr fm;
    if (fm.InitFromGameDirs(&dirs[0], (int)dirs.size()) == 0)
    { fprintf(stderr, "no game data\n"); return 2; }

    CLTWorldScene scene;
    check(scene.Load(&fm, "WORLDS\\M01S01.DAT"), "M01S01 loads");
    if (!scene.IsLoaded()) { printf("\n=== %d passed, %d failed ===\n", g_nPass, g_nFail); return 1; }

    const int W = 320, H = 240;
    float pos[3], yaw = 0.0f;
    scene.GetSpawn(pos, &yaw);
    float eye[3] = { pos[0], pos[1] + CLTWorldScene::EyeHeight(), pos[2] };

    // ⚠️ Down the corridor, not at the spawn's own facing: a view of one flat
    // wall would agree between any two renderers that got the colour roughly
    // right, and would prove nothing about geometry.
    const float y2 = yaw + 3.14159265f * 1.5f;
    float at[3] = { eye[0] + sinf(y2), eye[1], eye[2] + cosf(y2) };

    std::vector<unsigned char> soft((size_t)W*H*4, 0), gpu((size_t)W*H*4, 0);
    std::vector<float>         depth((size_t)W*H, 0.0f);

    scene.Render(&soft[0], &depth[0], W, H, eye, at, 1.4f);

    check(scene.RenderMetalOffscreen(&gpu[0], W, H, eye, at, 1.4f),
          "the GPU backend renders offscreen and reads back");

    long long nLit = 0;
    for (size_t i = 0; i < gpu.size(); i += 4)
        if (gpu[i] > 24 || gpu[i+1] > 24 || gpu[i+2] > 24) ++nLit;
    printf("        GPU frame: %lld of %d pixels above the clear colour\n",
           nLit, W*H);
    check(nLit > (long long)(W*H) / 4, "and the GPU frame is not blank");

    // ⚠️ A dump switch, because "0.1% of pixels agree" says a picture is wrong
    // and nothing about HOW. Set LT_METAL_DUMP to a directory to write both.
    if (const char* pDir = getenv("LT_METAL_DUMP"))
    {
        char nm[512];
        for (int k = 0; k < 2; ++k)
        {
            const std::vector<unsigned char>& b = k ? gpu : soft;
            snprintf(nm, sizeof nm, "%s/%s.ppm", pDir, k ? "gpu" : "soft");
            if (FILE* f = fopen(nm, "wb"))
            {
                fprintf(f, "P6\n%d %d\n255\n", W, H);
                for (int i = 0; i < W*H; ++i) fwrite(&b[(size_t)i*4], 1, 3, f);
                fclose(f);
            }
        }
    }

    Diff same = Compare(soft, gpu);
    printf("        same view : mean |diff| %.2f, %.1f%% of pixels agree closely\n",
           same.m_fMean, 100.0 * same.m_fCloseShare);

    // A DIFFERENT view, rendered in software, as the control.
    const float y3 = y2 + 2.2f;
    float at3[3] = { eye[0] + sinf(y3), eye[1], eye[2] + cosf(y3) };
    std::vector<unsigned char> other((size_t)W*H*4, 0);
    scene.Render(&other[0], &depth[0], W, H, eye, at3, 1.4f);
    Diff diffView = Compare(other, gpu);
    printf("        other view: mean |diff| %.2f, %.1f%% of pixels agree closely\n",
           diffView.m_fMean, 100.0 * diffView.m_fCloseShare);

    // ⚠️ 0.95, AND THE NUMBER IS EVIDENCE-BASED. The achievable figure is 99.7%
    // with a mean difference of 1.39 levels, once the GPU is told to interpolate
    // the vertex colour affinely like the software path. A threshold loose
    // enough to pass the state this backend was in an hour ago -- upside down,
    // at 64% -- would not be a guard, it would be decoration.
    check(same.m_fCloseShare > 0.95,
          "the GPU picture matches the software picture");
    check(same.m_fMean < 4.0,
          "and the mean difference is within rasterisation noise, not structural");
    // ⚠️ BY THE MEAN, NOT THE "CLOSE" SHARE (HANDOVER 5ej). The share counts a
    // pixel within 40 levels as agreeing, so it measures BRIGHTNESS as much as
    // agreement: when the world light went from x1/128 to the original's
    // x1/255 the wrong view's share rose from below 2/3 to 84.7% -- dim
    // pixels of any two views sit within 40 of each other -- while the means
    // still parted 0.28 against 18.43. A wrong view must differ ten times more.
    check(diffView.m_fMean > same.m_fMean * 10.0 && diffView.m_fMean > 4.0,
          "NEGATIVE CONTROL: and it matches the RIGHT view much better than a wrong one");

    // ---- THE WORLD'S ENVIRONMENT MAP (HANDOVER 5el) --------------------- //
    //
    // ⚠️ A SEPARATE GPU PATH: the static world leaves env-mapped polygons out
    // and the frame draws them through a two-texture pipeline. So the same
    // agreement is asked of a view full of them -- T01S02's metal pillar and
    // window frames -- and the CONTROL is the option switched off: if the env
    // term were silently missing in both renderers, they would still agree.
    {
        CLTWorldScene envScene;
        check(envScene.Load(&fm, "WORLDS\\T01S02.DAT"), "T01S02 loads");
        const float eE[3] = { 200.0f, 40.0f, -420.0f }, aE[3] = { 352.0f, 50.0f, -520.0f };
        std::vector<unsigned char> sOn((size_t)W*H*4, 0), gOn((size_t)W*H*4, 0), sOff((size_t)W*H*4, 0);
        LTWorldSetEnvMaps(true, 1.0f);
        envScene.Render(&sOn[0], &depth[0], W, H, eE, aE, 1.4f);
        check(envScene.RenderMetalOffscreen(&gOn[0], W, H, eE, aE, 1.4f),
              "the GPU renders the env-mapped view");
        LTWorldSetEnvMaps(false, 1.0f);
        envScene.Render(&sOff[0], &depth[0], W, H, eE, aE, 1.4f);
        LTWorldSetEnvMaps(true, 1.0f);

        Diff envSame = Compare(sOn, gOn), envCtl = Compare(sOff, sOn), envGpuCtl = Compare(sOff, gOn);
        printf("        env on, GPU vs software: mean |diff| %.2f, %.1f%% agree closely\n",
               envSame.m_fMean, 100.0 * envSame.m_fCloseShare);
        printf("        env off vs on (software %.2f, GPU %.2f mean |diff|)\n",
               envCtl.m_fMean, envGpuCtl.m_fMean);
        check(envSame.m_fCloseShare > 0.95 && envSame.m_fMean < 4.0,
              "the GPU's environment maps match the software's");
        check(envCtl.m_fMean > envSame.m_fMean * 3.0 && envGpuCtl.m_fMean > envSame.m_fMean * 3.0,
              "CONTROL: and both pictures differ from the same view with the option off");
        // ⚠️ ADDED SIGNED: an env map darkens as well as brightens. The rule the
        // port had first (EnvMapAlpha's) could only add light.
        size_t nUp = 0, nDown = 0, gUp = 0, gDown = 0;
        for (size_t i = 1; i < sOn.size(); i += 4)
        {
            if (sOn[i] > sOff[i] + 4) ++nUp;   if (sOn[i] + 4 < sOff[i]) ++nDown;
            if (gOn[i] > sOff[i] + 12) ++gUp;  if (gOn[i] + 12 < sOff[i]) ++gDown;
        }
        printf("        brighter / darker with it: software %zu / %zu, GPU %zu / %zu pixels\n", nUp, nDown, gUp, gDown);
        check(nUp > 100 && nDown > 100 && gUp > 100 && gDown > 100, "the reflection brightens in places and darkens in others");
        // DetailTextureAdd 0: multiplied, so it can only darken.
        LTWorldSetDetailTextures(true, false, 1.0f);
        std::vector<unsigned char> sMul((size_t)W*H*4, 0), gMul((size_t)W*H*4, 0), sMul0((size_t)W*H*4, 0);
        envScene.Render(&sMul[0], &depth[0], W, H, eE, aE, 1.4f);
        envScene.RenderMetalOffscreen(&gMul[0], W, H, eE, aE, 1.4f);
        LTWorldSetEnvMaps(false, 1.0f);
        envScene.Render(&sMul0[0], &depth[0], W, H, eE, aE, 1.4f);
        LTWorldSetEnvMaps(true, 1.0f);
        LTWorldSetDetailTextures(true, true, 1.0f);
        size_t mUp = 0, mDown = 0;
        for (size_t i = 1; i < sMul.size(); i += 4) { if (sMul[i] > sMul0[i] + 1) ++mUp; if (sMul[i] + 4 < sMul0[i]) ++mDown; }
        const Diff mSame = Compare(sMul, gMul);
        printf("        DetailTextureAdd 0: %zu brighter, %zu darker; GPU vs software %.2f\n", mUp, mDown, mSame.m_fMean);
        check(mUp == 0 && mDown > 100 && mSame.m_fCloseShare > 0.95, "DetailTextureAdd 0 multiplies it instead, on both");
    }

    // ---- THE WORLD'S DETAIL TEXTURES ------------------------------------- //
    //
    // The stone corner of M01S02's first courtyard, close up: the grain must be
    // there (CONTROL: the option off) and be the same grain on both renderers.
    {
        CLTWorldScene detScene;
        check(detScene.Load(&fm, "WORLDS\\M01S02.DAT"), "M01S02 loads for its detail textures");
        const float eD[3] = { 4256.0f, -1540.0f, 3120.0f }, aD[3] = { 4256.0f, -1600.0f, 3041.0f };
        std::vector<unsigned char> sOn((size_t)W*H*4, 0), gOn(sOn), sOff(sOn), gOff(sOn);
        LTWorldSetDetailTextures(true, true, 1.0f);
        detScene.Render(&sOn[0], &depth[0], W, H, eD, aD, 1.4f);
        check(detScene.RenderMetalOffscreen(&gOn[0], W, H, eD, aD, 1.4f), "the GPU renders the detailed view");
        LTWorldSetDetailTextures(false, true, 1.0f);
        detScene.Render(&sOff[0], &depth[0], W, H, eD, aD, 1.4f);
        detScene.RenderMetalOffscreen(&gOff[0], W, H, eD, aD, 1.4f);
        LTWorldSetDetailTextures(true, true, 1.0f);

        // The grain alone: what switching it on changes, software and GPU.
        double dSize = 0.0, dTerm = 0.0; size_t n = 0;
        for (size_t i = 0; i < sOn.size(); ++i)
        {
            if ((i & 3) == 3) continue;
            const int s = (int)sOn[i] - sOff[i], g = (int)gOn[i] - gOff[i];
            dSize += abs(s); dTerm += abs(s - g); ++n;
        }
        printf("        detail changes the picture by %.2f (software); the GPU's differs from it by %.2f\n",
               dSize / n, dTerm / n);
        check(dSize / n > 1.0, "CONTROL: detail textures change the picture");
        check(dTerm * 3.0 < dSize, "and the GPU adds the same detail the software does");
    }

    // ---- AN ANIMATED `.spr` SURFACE (HANDOVER 5em) ----------------------- //
    //
    // ⚠️ THE GPU DRAWS IT THROUGH A BORROWED HANDLE: the static world's runs
    // are keyed by the sprite's alias, which takes its current frame's
    // texture handle each frame. M01S02's EXIT sign (Spr0027: 40 frames at 15
    // fps, ESign013 glowing at 0 s, ESign012 at 0.5 s). The comparison is
    // over the pixels the sign CHANGES between the two times -- 1.4% of the
    // frame, which a whole-frame mean would drown -- and the control is frame
    // 0: a GPU stuck there would match the 0 s picture instead.
    {
        CLTWorldScene sprScene;
        check(sprScene.Load(&fm, "WORLDS\\M01S02.DAT"), "M01S02 loads");
        const float eS[3] = { 1990.0f, -1344.0f, 1968.0f }, aS[3] = { 2080.0f, -1344.0f, 1968.0f };
        std::vector<unsigned char> s0((size_t)W*H*4, 0), s5((size_t)W*H*4, 0), g5((size_t)W*H*4, 0);
        LTWorldSetSpriteClock(0.0);
        sprScene.Render(&s0[0], &depth[0], W, H, eS, aS, 1.4f);
        LTWorldSetSpriteClock(0.5);
        sprScene.Render(&s5[0], &depth[0], W, H, eS, aS, 1.4f);
        check(sprScene.RenderMetalOffscreen(&g5[0], W, H, eS, aS, 1.4f),
              "the GPU renders the animated surface");
        LTWorldSetSpriteClock(0.0);

        long long nRegion = 0; double dNow = 0.0, dThen = 0.0;
        for (size_t i = 0; i < s0.size(); i += 4)
        {
            if (s0[i] == s5[i] && s0[i+1] == s5[i+1] && s0[i+2] == s5[i+2]) continue;
            ++nRegion;
            for (int k = 0; k < 3; ++k)
            {
                dNow  += abs((int)g5[i+k] - (int)s5[i+k]);
                dThen += abs((int)g5[i+k] - (int)s0[i+k]);
            }
        }
        if (nRegion) { dNow /= (double)(nRegion * 3); dThen /= (double)(nRegion * 3); }
        printf("        animated sign: %lld pixels change 0 s -> 0.5 s; GPU at 0.5 s differs %.2f from that frame, %.2f from frame 0\n",
               nRegion, dNow, dThen);
        check(nRegion > 300, "the sign's frame changes between 0 s and 0.5 s (software)");
        check(dNow * 3.0 < dThen, "CONTROL: the GPU shows the frame of the moment, not frame 0");
    }

    // ---- A PANNING SURFACE (LTSurfacePan) -------------------------------- //
    //
    // ⚠️ TWO SURFACES, BECAUSE THE GPU HAS TWO PATHS. T01S02's waterfall is
    // see-through and rebuilt every frame; M11S01's Door86 is opaque, so its
    // triangles would be baked into the static world and stand still. The GPU
    // is therefore drawn at 0 s FIRST, which is when it bakes. Each is seen
    // from straight in front of its biggest panning polygon.
    {
        struct Case { const char* m_pWorld; const char* m_pModel; const char* m_pWhat; };
        const Case kCases[2] = {
            { "WORLDS\\T01S02.DAT", "Door57", "waterfall (blended)" },
            { "WORLDS\\M11S01.DAT", "Door86", "opaque surface" },
        };
        for (int c = 0; c < 2; ++c)
        {
            printf("        %s %s, the %s:\n", kCases[c].m_pWorld, kCases[c].m_pModel, kCases[c].m_pWhat);
            CLTWorld w;
            check(w.LoadThroughFileMgr(&fm, kCases[c].m_pWorld), "the world loads");
            const LTWorldSurface* pS = 0;
            float eP[3] = { 0, 0, 0 }, aP[3] = { 0, 0, 0 }, fBest = 0.0f;
            const std::vector<LTWorldModelHeader>& mdl = w.GetModels();
            for (size_t i = 0; i < mdl.size(); ++i)
            {
                const LTWorldModelHeader& M = mdl[i];
                if (M.m_sName != kCases[c].m_pModel) continue;
                for (size_t q = 0; q < M.m_Polys.size(); ++q)
                {
                    const LTWorldPoly& po = M.m_Polys[q];
                    const LTWorldSurface& sf = M.m_Surfaces[po.m_nSurface];
                    const LTWorldPlane& pl = M.m_Planes[sf.m_nPlane];
                    // Drawn, panning, and upright (the camera's up is world up).
                    if (!LTSurfacePans(sf) || (sf.m_nFlags & 0x14) || fabsf(pl.m_Normal[1]) > 0.5f) continue;
                    float mn[3] = { 1e9f, 1e9f, 1e9f }, mx[3] = { -1e9f, -1e9f, -1e9f }, d2 = 0.0f;
                    for (size_t k = 0; k < po.m_Verts.size(); ++k)
                        for (int r = 0; r < 3; ++r)
                        {
                            const float f = M.m_Points[po.m_Verts[k].m_nPoint].m_Pos[r];
                            if (f < mn[r]) mn[r] = f;
                            if (f > mx[r]) mx[r] = f;
                        }
                    for (int r = 0; r < 3; ++r) d2 += (mx[r] - mn[r]) * (mx[r] - mn[r]);
                    if (d2 <= fBest) continue;
                    fBest = d2; pS = &sf;
                    for (int r = 0; r < 3; ++r)
                    { aP[r] = 0.5f * (mn[r] + mx[r]); eP[r] = aP[r] + 60.0f * pl.m_Normal[r]; }
                }
            }
            check(pS != 0, "and has an upright panning polygon");
            if (!pS) continue;

            CLTWorldScene scene;
            scene.Load(&fm, kCases[c].m_pWorld);
            std::vector<unsigned char> s0((size_t)W*H*4, 0), s5((size_t)W*H*4, 0), g0((size_t)W*H*4, 0), g5((size_t)W*H*4, 0);
            LTWorldSetSpriteClock(0.0);
            scene.Render(&s0[0], &depth[0], W, H, eP, aP, 1.2f);
            scene.RenderMetalOffscreen(&g0[0], W, H, eP, aP, 1.2f);
            LTWorldSetSpriteClock(0.7);
            scene.Render(&s5[0], &depth[0], W, H, eP, aP, 1.2f);
            scene.RenderMetalOffscreen(&g5[0], W, H, eP, aP, 1.2f);
            LTWorldSetSpriteClock(0.0);

            long long nRegion = 0; double dNow = 0.0, dThen = 0.0;
            for (size_t i = 0; i < s0.size(); i += 4)
            {
                if (s0[i] == s5[i] && s0[i+1] == s5[i+1] && s0[i+2] == s5[i+2]) continue;
                ++nRegion;
                for (int k = 0; k < 3; ++k)
                {
                    dNow  += abs((int)g5[i+k] - (int)s5[i+k]);
                    dThen += abs((int)g5[i+k] - (int)g0[i+k]);
                }
            }
            if (nRegion) { dNow /= (double)(nRegion * 3); dThen /= (double)(nRegion * 3); }
            printf("        %lld pixels change 0 s -> 0.7 s; GPU at 0.7 s differs %.2f from the software, %.2f from itself at 0 s\n",
                   nRegion, dNow, dThen);
            check(nRegion > 1000, "the surface moves (software)");
            check(dThen > 1.0 && dNow * 2.0 < dThen, "and the GPU moves it to the same place");

            if (c == 0)
            {
                // ⚠️ THE RATE BY HAND: "Pan 0 2000" on |Q| 0.128 is 2000 x
                // 0.128 x 0.128 = 32.768 texels a second, all of it along V,
                // and DOWN the wall: Q points down and v falls.
                float u = 1.0f, v = 1.0f;
                LTWorldSetSpriteClock(1.0);
                LTSurfacePan(*pS, 256, 256, &u, &v);
                LTWorldSetSpriteClock(0.0);
                check(fabsf(u) < 1e-4f && fabsf(v + 32.768f) < 0.01f && pS->m_Q[1] < 0.0f,
                      "Pan 0 2000 moves the waterfall 32.768 texels a second, downwards");
            }
        }
    }

    // ---- THE SKY'S OWN RULES: UNFOGGED OBJECTS, AND LIGHT ---------------- //
    //
    // ⚠️ M07S02's sky fog is solid from the first unit, and its clouds, sun and
    // flare are the ones with FLAG_FOGDISABLE: with the flag unread the whole
    // sky is one flat colour. Its flare's texture has an EMPTY alpha channel --
    // read as "shows nothing", it was never drawn at all. Seen from high above
    // the level, straight at the sun (yaw 40, pitch 30).
    {
        struct SkyXform : ILTWorldModelXform
        {
            bool m_bUnfogged; float m_fTint;
            bool  GetModelTransform(const std::string&, float*) const override { return false; }
            bool  IsModelUnfogged(const std::string& n) const override
            { return m_bUnfogged && (n == "Clouds1" || n == "Moon" || n == "MoonFlare"); }
            bool GetModelColor(const std::string& n, float* p) const override
            { if (n != "MoonFlare" || m_fTint >= 1.0f) return false; p[0] = p[1] = p[2] = m_fTint; return true; }
        };
        printf("        WORLDS\\M07S02.DAT, the sky:\n");
        CLTWorldScene scene;
        check(scene.Load(&fm, "WORLDS\\M07S02.DAT"), "the world loads");
        const float eP[3] = { 0.0f, 20000.0f, 0.0f };
        const float aP[3] = { 0.5567f, 20000.5f, 0.6634f };
        // The level's own numbers; in the game they arrive as console variables.
        LTFogState fw, fs;
        fs.m_bOn = true; fs.m_fNear = -1000.0f; fs.m_fFar = 100.0f;
        fs.m_RGB[0] = 160.0f; fs.m_RGB[1] = 180.0f; fs.m_RGB[2] = 200.0f;
        scene.SetFog(fw, fs);
        // 0 every object fogged, 1 the flag read, 2 the flare turned off.
        std::vector<unsigned char> sw[3], gp[3];
        for (int c = 0; c < 3; ++c)
        {
            SkyXform x; x.m_bUnfogged = (c != 0); x.m_fTint = (c == 2) ? 0.0f : 1.0f;
            sw[c].assign((size_t)W*H*4, 0); gp[c].assign((size_t)W*H*4, 0);
            scene.Render(&sw[c][0], &depth[0], W, H, eP, aP, 1.2f, &x);
            scene.RenderMetalOffscreen(&gp[c][0], W, H, eP, aP, 1.2f, &x);
        }
        double dFog[2] = { 0, 0 }, dAgree = 0; long long nLit[2] = { 0, 0 }, nDark[2] = { 0, 0 };
        for (size_t i = 0; i < sw[0].size(); i += 4)
            for (int k = 0; k < 3; ++k)
            {
                dFog[0] += abs((int)sw[1][i+k] - (int)sw[0][i+k]);
                dFog[1] += abs((int)gp[1][i+k] - (int)gp[0][i+k]);
                dAgree  += abs((int)gp[1][i+k] - (int)sw[1][i+k]);
                const int a = (int)sw[1][i+k] - (int)sw[2][i+k], b = (int)gp[1][i+k] - (int)gp[2][i+k];
                nLit[0] += a > 4;  nLit[1] += b > 4;
                nDark[0] += a < -2; nDark[1] += b < -2;
            }
        const double n = (double)W * H * 3;
        printf("        the flag changes the picture by %.1f (software) %.1f (GPU); they differ by %.2f; the flare lights %lld / %lld channels, darkens %lld / %lld\n",
               dFog[0] / n, dFog[1] / n, dAgree / n, nLit[0], nLit[1], nDark[0], nDark[1]);
        check(dFog[0] / n > 5.0 && dFog[1] / n > 5.0, "an object that asks for no fog gets none, on both");
        check(dAgree / n < 2.0, "and both draw the same sky");
        check(nLit[0] > 1000 && nLit[1] > 1000, "the flare is seen, though its alpha is empty");
        check(nDark[0] == 0 && nDark[1] == 0, "and only ever adds light");
    }

    // ---- A WORLD OBJECT'S OWN COLOUR, AND ADDED LIGHT -------------------- //
    //
    // ⚠️ T01S03's station signs are a brush drawn as ADDED LIGHT whose colour
    // the game's Controller fades: orange, black, green when done. With the
    // colour ignored and the brush blended they were grey boxes that never lit.
    {
        struct ColXform : ILTWorldModelXform
        {
            std::string m_sWho;             // empty = every model
            float m_C[3]; bool m_bOn; bool m_bHide;
            bool GetModelTransform(const std::string&, float*) const override { return false; }
            bool IsModelHidden(const std::string& n) const override { return m_bHide && n == m_sWho; }
            bool GetModelColor(const std::string& n, float* p) const override
            { if (!m_bOn || (!m_sWho.empty() && n != m_sWho)) return false;
              for (int k = 0; k < 3; ++k) p[k] = m_C[k]; return true; }
        };
        printf("        WORLDS\\T01S03.DAT, the station sign:\n");
        CLTWorldScene scene;
        check(scene.Load(&fm, "WORLDS\\T01S03.DAT"), "the world loads");
        const float aP[3] = { -864.0f, -56.0f, -2016.0f };
        const float eP[3] = { -864.0f, -36.0f, -2016.0f + 150.0f };
        // 0 hidden, 1 black, 2 orange, 3 every model half red
        std::vector<unsigned char> sw[4], gp[4];
        for (int c = 0; c < 4; ++c)
        {
            ColXform x; x.m_sWho = "Course1Light"; x.m_bOn = (c != 0); x.m_bHide = (c == 0);
            x.m_C[0] = x.m_C[1] = x.m_C[2] = 0.0f;
            if (c == 2) { x.m_C[0] = 1.0f; x.m_C[1] = 0.5f; }
            if (c == 3) { x.m_sWho.clear(); x.m_C[0] = 0.5f; }
            sw[c].assign((size_t)W*H*4, 0); gp[c].assign((size_t)W*H*4, 0);
            scene.Render(&sw[c][0], &depth[0], W, H, eP, aP, 1.2f, &x);
            scene.RenderMetalOffscreen(&gp[c][0], W, H, eP, aP, 1.2f, &x);
        }
        long long nBlack[2] = { 0, 0 }, nR[2] = { 0, 0 }, nB[2] = { 0, 0 }, nDark[2] = { 0, 0 }, nGB[2] = { 0, 0 };
        double dAgree[2] = { 0, 0 }, dRed = 0;
        for (size_t i = 0; i < sw[0].size(); i += 4)
        {
            for (int r = 0; r < 2; ++r)
            {
                const std::vector<unsigned char>* p = r ? gp : sw;
                for (int k = 0; k < 3; ++k)
                {
                    nBlack[r] += abs((int)p[1][i+k] - (int)p[0][i+k]) > 1;
                    nDark[r]  += (int)p[2][i+k] - (int)p[0][i+k] < -1;
                }
                nR[r]  += (int)p[2][i]   - (int)p[0][i]   > 20;
                nB[r]  += (int)p[2][i+2] - (int)p[0][i+2] > 1;
                nGB[r] += p[3][i+1] > 1 || p[3][i+2] > 1;
            }
            for (int k = 0; k < 3; ++k)
            {
                dAgree[0] += abs((int)gp[2][i+k] - (int)sw[2][i+k]);
                dAgree[1] += abs((int)gp[3][i+k] - (int)sw[3][i+k]);
            }
            dRed += sw[3][i];
        }
        const double n = (double)W * H * 3;
        printf("        black: %lld / %lld channels differ from no sign; orange lights %lld / %lld pixels red, %lld / %lld blue, darkens %lld / %lld; renderers differ by %.2f, all red by %.2f (%lld / %lld pixels not red, mean red %.1f)\n",
               nBlack[0], nBlack[1], nR[0], nR[1], nB[0], nB[1], nDark[0], nDark[1],
               dAgree[0] / n, dAgree[1] / n, nGB[0], nGB[1], dRed * 3.0 / n);
        check(nBlack[0] == 0 && nBlack[1] == 0, "coloured black, the sign adds nothing");
        check(nR[0] > 300 && nR[1] > 300, "coloured orange, it lights up, on both");
        check(nB[0] == 0 && nB[1] == 0 && nDark[0] == 0 && nDark[1] == 0, "in that colour only, and never darkens");
        check(dAgree[0] / n < 2.0, "and both draw the same");
        check(nGB[0] * 50 < (long long)W * H && nGB[1] * 50 < (long long)W * H && dRed * 3.0 / n > 5.0 && dAgree[1] / n < 2.0,
              "an ordinary (lightmapped) object takes its colour too, on both");
    }

    // ⚠️ ...and M11S01's "Pink Space Lounge", added light from an ANIMATED
    // sprite whose alpha is empty: blended by it, the sign was never seen, and
    // copied once per sprite it would stand on one frame.
    {
        printf("        WORLDS\\M11S01.DAT, the neon sign:\n");
        CLTWorldScene scene;
        check(scene.Load(&fm, "WORLDS\\M11S01.DAT"), "the world loads");
        struct HideXform : ILTWorldModelXform
        {
            bool GetModelTransform(const std::string&, float*) const override { return false; }
            bool IsModelHidden(const std::string& n) const override { return n == "neonsign"; }
        } hide;
        const float aP[3] = { 48.0f, 80.0f, 2424.0f }, eP[3] = { 48.0f, 120.0f, 2624.0f };
        // 0 no sign, 1 the sign at 0.3 s, 2 at 1.2 s
        std::vector<unsigned char> sw[3], gp[3];
        for (int c = 0; c < 3; ++c)
        {
            LTWorldSetSpriteClock(c == 2 ? 1.2 : 0.3);
            sw[c].assign((size_t)W*H*4, 0); gp[c].assign((size_t)W*H*4, 0);
            scene.Render(&sw[c][0], &depth[0], W, H, eP, aP, 1.2f, c ? 0 : &hide);
            scene.RenderMetalOffscreen(&gp[c][0], W, H, eP, aP, 1.2f, c ? 0 : &hide);
        }
        LTWorldSetSpriteClock(0.0);
        long long nLit[2] = { 0, 0 }, nMoved[2] = { 0, 0 }; double dAgree = 0;
        for (size_t i = 0; i < sw[0].size(); i += 4)
        {
            nLit[0] += (int)sw[1][i] - (int)sw[0][i] > 40;    nLit[1] += (int)gp[1][i] - (int)gp[0][i] > 40;
            nMoved[0] += abs((int)sw[2][i] - (int)sw[1][i]) > 40; nMoved[1] += abs((int)gp[2][i] - (int)gp[1][i]) > 40;
            for (int k = 0; k < 3; ++k) dAgree += abs((int)gp[2][i+k] - (int)sw[2][i+k]);
        }
        const double n = (double)W * H * 3;
        printf("        the sign lights %lld / %lld pixels, %lld / %lld change with its frame; renderers differ by %.2f\n",
               nLit[0], nLit[1], nMoved[0], nMoved[1], dAgree / n);
        check(nLit[0] > 200 && nLit[1] > 200, "the neon sign is seen, though its alpha is empty");
        check(nMoved[0] > 200 && nMoved[1] > 200 && dAgree / n < 2.0, "and changes frame, on both alike");
    }

    // ---- A ROTATABLE SPRITE LIES IN ITS OWN PLANE (HANDOVER 5em) -------- //
    //
    // ⚠️ GEOMETRY, SO THE TEST IS EDGE-ON. One sprite 120 units down M01S01's
    // corridor: facing the camera it covers a square; FLAG_ROTATEABLESPRITE
    // with its plane along the view direction it is a sliver; turned 90
    // degrees about Y it faces the camera again. The CONTROL is the same
    // sprite without the flag, which ignores its rotation and stays a square.
    {
        float fwd[3] = { at[0] - eye[0], at[1] - eye[1], at[2] - eye[2] };
        const float fl = sqrtf(fwd[0]*fwd[0] + fwd[1]*fwd[1] + fwd[2]*fwd[2]);
        for (int k = 0; k < 3; ++k) fwd[k] /= fl;
        OneSprite one;
        one.m_S.m_Draw.m_sSprite  = "SFX\\Flares\\WarmSoft1.spr";
        one.m_S.m_Draw.m_fScaleX  = one.m_S.m_Draw.m_fScaleY = 0.2f;
        one.m_S.m_Draw.m_nBlendOp = 1;
        for (int k = 0; k < 3; ++k) one.m_S.m_Pos[k] = eye[k] + fwd[k] * 120.0f;
        // A quaternion whose RIGHT axis is the view direction (yaw about Y):
        // right = (cos a, 0, -sin a) for a rotation a about +Y.
        const float yawEdge = atan2f(-fwd[2], fwd[0]);
        const float yawFace = yawEdge + 3.14159265f * 0.5f;
        auto QuatY = [](float a, float* q) { q[0] = 0.0f; q[1] = sinf(a * 0.5f); q[2] = 0.0f; q[3] = cosf(a * 0.5f); };

        std::vector<unsigned char> base((size_t)W*H*4, 0), img((size_t)W*H*4, 0), gimg((size_t)W*H*4, 0);
        one.m_bOn = false;
        scene.Render(&base[0], &depth[0], W, H, eye, at, 1.4f, 0, &one);
        one.m_bOn = true;
        auto Covered = [&](const std::vector<unsigned char>& a) {
            long long n = 0;
            for (size_t i = 0; i < a.size(); i += 4)
                if (abs((int)a[i] - (int)base[i]) + abs((int)a[i+1] - (int)base[i+1]) + abs((int)a[i+2] - (int)base[i+2]) > 6) ++n;
            return n; };
        long long nFlat, nEdge, nFace, nCtl; double gMean = 0.0;
        one.m_S.m_Draw.m_bRotatable = false; QuatY(yawEdge, one.m_S.m_Draw.m_Quat);
        scene.Render(&img[0], &depth[0], W, H, eye, at, 1.4f, 0, &one);  nCtl = Covered(img);
        one.m_S.m_Draw.m_bRotatable = true;
        scene.Render(&img[0], &depth[0], W, H, eye, at, 1.4f, 0, &one);  nEdge = Covered(img);
        QuatY(yawFace, one.m_S.m_Draw.m_Quat);
        scene.Render(&img[0], &depth[0], W, H, eye, at, 1.4f, 0, &one);  nFace = Covered(img);
        nFlat = nFace;
        if (scene.RenderMetalOffscreen(&gimg[0], W, H, eye, at, 1.4f, 0, &one))
            gMean = Compare(img, gimg).m_fMean;
        printf("        sprite pixels: camera-facing %lld, rotatable edge-on %lld, rotatable facing %lld; GPU vs software %.2f\n",
               nCtl, nEdge, nFlat, gMean);
        check(nCtl > 400 && nFace > nCtl / 2, "a rotatable sprite turned to the camera covers about what a facing one does");
        check(nEdge * 20 < nFace, "and edge-on it is a sliver -- it lies in its own plane");
        check(gMean < 4.0, "and the GPU draws it where the software does");
    }

    // ---- MODEL CHROME (HANDOVER 5en) ------------------------------------ //
    //
    // ⚠️ A THIRD COMBINE, ON ITS OWN GPU ROUTE: a chrome model leaves GPU
    // skinning for the CPU path and the batcher's chrome runs (fs_env's lerp).
    // The revolver's first-person model and skin (S&W_pv, alpha 135..255,
    // mean 197 -- ~23% chrome on its metal), 70 units down the corridor,
    // scaled up 25x. Compared over the pixels chrome CHANGES; the control is
    // chrome off, which a missing term in both renderers would also pass.
    {
        float fwd[3] = { at[0] - eye[0], at[1] - eye[1], at[2] - eye[2] };
        const float fl = sqrtf(fwd[0]*fwd[0] + fwd[1]*fwd[1] + fwd[2]*fwd[2]);
        for (int k = 0; k < 3; ++k) fwd[k] /= fl;
        OneModel one;
        one.m_M.sModel = "Guns\\Models_PV\\S&W_pv.abc";
        one.m_M.sSkins = "Guns\\Skins_PV\\S&W_pv.dtx";
        for (int k = 0; k < 3; ++k) { one.m_M.m_Pos[k] = eye[k] + fwd[k] * 50.0f; one.m_M.m_Scale[k] = 30.0f; }
        one.m_M.m_bChrome = true;
        std::vector<unsigned char> sOff((size_t)W*H*4, 0), sOn((size_t)W*H*4, 0),
                                   gOff((size_t)W*H*4, 0), gOn((size_t)W*H*4, 0);
        LTWorldSetChrome(false, "Tex\\Chrome.dtx", 0.0005f, 1.0f);
        scene.Render(&sOff[0], &depth[0], W, H, eye, at, 1.4f, 0, &one);
        scene.RenderMetalOffscreen(&gOff[0], W, H, eye, at, 1.4f, 0, &one);
        LTWorldSetChrome(true, "Tex\\Chrome.dtx", 0.0005f, 1.0f);
        scene.Render(&sOn[0], &depth[0], W, H, eye, at, 1.4f, 0, &one);
        check(scene.RenderMetalOffscreen(&gOn[0], W, H, eye, at, 1.4f, 0, &one),
              "the GPU renders the chrome model");
        LTWorldSetChrome(false, "Tex\\Chrome.dtx", 0.0005f, 1.0f);

        // ⚠️ THE CHROME TERM ITSELF, per renderer: on minus off. Comparing
        // the two terms cancels what both renderers share (the model's own
        // rasterisation and light) and leaves the chrome alone.
        long long nRegion = 0; double dTerm = 0.0, dSize = 0.0;
        for (size_t i = 0; i < sOff.size(); i += 4)
        {
            int ds = 0;
            for (int k = 0; k < 3; ++k) ds += abs((int)sOn[i+k] - (int)sOff[i+k]);
            if (ds <= 3) continue;
            ++nRegion;
            for (int k = 0; k < 3; ++k)
            {
                const int ts = (int)sOn[i+k] - (int)sOff[i+k], tg = (int)gOn[i+k] - (int)gOff[i+k];
                dTerm += abs(tg - ts);
                dSize += abs(ts);
            }
        }
        if (nRegion) { dTerm /= (double)(nRegion * 3); dSize /= (double)(nRegion * 3); }
        printf("        chrome: %lld pixels change with it, by %.2f on average; GPU's change differs from software's by %.2f\n",
               nRegion, dSize, dTerm);
        check(nRegion > 500, "chrome changes the model (software)");
        check(dTerm * 2.0 < dSize, "CONTROL: the GPU adds the same chrome the software does");
    }

    // ---- CANVASES (HANDOVER 5fo) ----------------------------------------- //
    //
    // ⚠️ THE GAME'S OWN GEOMETRY through a path of its own in each renderer
    // (lt3d.cpp DrawCanvasTriangle, ltmetal.mm LTMetal_DrawCanvas). Four quads
    // in front of the corridor view, one per combination the game uses
    // (PolyLineFX.cpp's users): the zipcord's (zipcord.dtx, clamped, source
    // alpha over, texture alpha x vertex alpha), a laser beam's (additive, no
    // texture, alpha fading to 0 at one edge), a vehicle trail's (multiply,
    // its fxtest44.dtx missing = no texture) and an opaque one writing depth.
    // Compared as chrome is: each renderer's CHANGE, with minus without.
    {
        struct CanvasSource : public ILTWorldDynamicObjects
        {
            std::vector<LTCanvasPrim> m_Prims;
            unsigned int Count() const override { return 0; }
            bool Get(unsigned int, LTDynamicModel&) const override { return false; }
            const std::vector<LTCanvasPrim>* CanvasPrims() const override { return &m_Prims; }
        };
        float fwd[3] = { at[0] - eye[0], at[1] - eye[1], at[2] - eye[2] };
        const float fl = sqrtf(fwd[0]*fwd[0] + fwd[1]*fwd[1] + fwd[2]*fwd[2]);
        for (int k = 0; k < 3; ++k) fwd[k] /= fl;
        const float up[3] = { 0.0f, 1.0f, 0.0f };
        const float rt[3] = { fwd[2], 0.0f, -fwd[0] };     // horizontal, across the view
        CanvasSource src;
        auto quad = [&](float fX, const char* pTex, bool bBlend, int nSrc, int nDst, bool bZWrite,
                        bool bClamp, int nAlphaOp, const float* rgbIn, float aIn, const float* rgbOut, float aOut) {
            LTCanvasPrim p;
            p.m_sTexture = pTex; p.m_bBlend = bBlend; p.m_nSrc = nSrc; p.m_nDst = nDst;
            p.m_bZWrite = bZWrite; p.m_bClamp = bClamp; p.m_nColorOp = 3; p.m_nAlphaOp = nAlphaOp;
            // The game's order: lower left (outer), upper left (inner), upper
            // right (inner), lower right (outer) -- a fan 0-1-2, 0-2-3.
            const float cx[4] = { -1, -1, 1, 1 }, cy[4] = { -1, 1, 1, -1 };
            const float uv[4][2] = { { 0, 0 }, { 0, 1 }, { 1, 1 }, { 1, 0 } };
            LTCanvasVert c[4];
            for (int i = 0; i < 4; ++i)
            {
                for (int k = 0; k < 3; ++k)
                    c[i].m_Pos[k] = eye[k] + fwd[k] * 60.0f + rt[k] * (fX + 7.0f * cx[i]) + up[k] * 10.0f * cy[i];
                c[i].m_UV[0] = uv[i][0]; c[i].m_UV[1] = uv[i][1];
                const bool bIn = (i == 1 || i == 2);
                for (int k = 0; k < 3; ++k) c[i].m_RGBA[k] = bIn ? rgbIn[k] : rgbOut[k];
                c[i].m_RGBA[3] = bIn ? aIn : aOut;
            }
            const int fan[6] = { 0, 1, 2, 0, 2, 3 };
            for (int i = 0; i < 6; ++i) p.m_Tris.push_back(c[fan[i]]);
            src.m_Prims.push_back(p);
        };
        const float white[3] = { 1, 1, 1 }, red[3] = { 1, 0, 0 }, black[3] = { 0, 0, 0 };
        const float blue[3] = { 0.5f, 0.8f, 1.0f }, green[3] = { 0.1f, 0.9f, 0.2f };
        quad(-24.0f, "sfx\\test\\zipcord.dtx", true, 5, 6, false, true, 1, white, 1.0f, white, 0.0f);
        quad( -8.0f, "", true, 2, 2, false, false, 2, red, 0.7f, black, 0.0f);
        quad(  8.0f, "sfx\\test\\fxtest44.dtx", true, 1, 3, false, false, 2, blue, 1.0f, blue, 1.0f);
        quad( 24.0f, "", false, 5, 6, true, false, 2, green, 1.0f, green, 1.0f);

        CanvasSource none;
        std::vector<unsigned char> sOff((size_t)W*H*4, 0), sOn((size_t)W*H*4, 0),
                                   gOff((size_t)W*H*4, 0), gOn((size_t)W*H*4, 0);
        scene.Render(&sOff[0], &depth[0], W, H, eye, at, 1.4f, 0, &none);
        scene.Render(&sOn[0], &depth[0], W, H, eye, at, 1.4f, 0, &src);
        scene.RenderMetalOffscreen(&gOff[0], W, H, eye, at, 1.4f, 0, &none);
        check(scene.RenderMetalOffscreen(&gOn[0], W, H, eye, at, 1.4f, 0, &src),
              "the GPU renders the canvases");
        long long nRegion = 0; double dTerm = 0.0, dSize = 0.0;
        for (size_t i = 0; i < sOff.size(); i += 4)
        {
            int ds = 0;
            for (int k = 0; k < 3; ++k) ds += abs((int)sOn[i+k] - (int)sOff[i+k]);
            if (ds <= 3) continue;
            ++nRegion;
            for (int k = 0; k < 3; ++k)
            {
                const int ts = (int)sOn[i+k] - (int)sOff[i+k], tg = (int)gOn[i+k] - (int)gOff[i+k];
                dTerm += abs(tg - ts);
                dSize += abs(ts);
            }
        }
        if (nRegion) { dTerm /= (double)(nRegion * 3); dSize /= (double)(nRegion * 3); }
        printf("        canvases: %lld pixels change with them, by %.2f on average; GPU's change differs from software's by %.2f\n",
               nRegion, dSize, dTerm);
        check(nRegion > 2000, "the four canvas quads change the picture (software)");
        check(dTerm < 4.0 && dTerm * 5.0 < dSize,
              "CONTROL: and the GPU draws them as the software does");
    }

    printf("\n=== %d passed, %d failed ===\n", g_nPass, g_nFail);
    return g_nFail ? 1 : 0;
}
