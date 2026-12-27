// ----------------------------------------------------------------------- //
//
// enginetest_walk.cpp -- the world scene and the walk camera.
//
// ⚠️ THIS EXISTS BECAUSE WALK MODE CANNOT BE TESTED BY RUNNING IT. The host's
// scripted-key path (LT_TEST_KEYS) pushes a key DOWN and UP in the same tick,
// on purpose, so that a game tracking key state does not believe a key is held
// for the rest of the run. Movement needs the opposite -- a key that stays
// down across frames -- so no scripted run can demonstrate walking, and
// "I looked at the window and it moved" is not a check anyone else can repeat.
//
// So the camera is driven through its own public API instead, and the thing
// asserted is that the PICTURE CHANGES when a movement key is held and does
// not when it is released.
//
// ----------------------------------------------------------------------- //

#include "windows.h"
#include "lithtech.h"
#include "mfcstub.h"

#include "ltworldrender.h"
#include "ltworldwalk.h"
#include "ltworldcollide.h"
#include "ltworlddoors.h"
#include "ltfilemgr.h"
#include "lt2d.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <vector>

static int g_nPass = 0;
static int g_nFail = 0;
static void ok(const char* w)            { printf("  ok    %s\n", w); ++g_nPass; }
static void bad(const char* w)           { printf("  FAIL  %s\n", w); ++g_nFail; }
static void check(bool b, const char* w) { b ? ok(w) : bad(w); }


// ⚠️ WHICH WAY DID THE PICTURE MOVE? Returns the horizontal shift, in pixels,
// that best maps image `a` onto image `b`: negative means the content slid
// LEFT. Compared as per-column brightness profiles, which is what a horizontal
// pan actually translates -- and cheap enough to run on every frame pair.
static int BestShift(const unsigned char* a, const unsigned char* b, int W, int H)
{
    std::vector<double> pa(W, 0.0), pb(W, 0.0);
    for (int y = 0; y < H; ++y)
        for (int x = 0; x < W; ++x)
        {
            const unsigned char* qa = a + ((size_t)y * W + x) * 4;
            const unsigned char* qb = b + ((size_t)y * W + x) * 4;
            pa[x] += qa[0] + qa[1] + qa[2];
            pb[x] += qb[0] + qb[1] + qb[2];
        }

    double ma = 0, mb = 0;
    for (int x = 0; x < W; ++x) { ma += pa[x]; mb += pb[x]; }
    ma /= W; mb /= W;
    for (int x = 0; x < W; ++x) { pa[x] -= ma; pb[x] -= mb; }

    // ⚠️ A DELIBERATELY NARROW SEARCH. A corridor of evenly spaced doors is
    // periodic, so a wide window lets the correlation find a confident peak one
    // whole period out -- in the wrong direction. Keeping the window well under
    // the feature spacing means a wrong answer shows up as a weak or zero shift
    // rather than a plausible backwards one.
    const int kMax = W / 8;
    int nBest = 0; double fBest = -1e300;
    for (int d = -kMax; d <= kMax; ++d)
    {
        double num = 0; int n = 0;
        for (int x = 0; x < W; ++x)
        {
            int xb = x + d;
            if (xb < 0 || xb >= W) continue;
            num += pa[x] * pb[xb];
            ++n;
        }
        if (n < W / 2) continue;
        num /= n;
        if (num > fBest) { fBest = num; nBest = d; }
    }
    return nBest;
}

int main(int argc, char** argv)
{
    std::vector<const char*> dirs;
    for (int i = 1; i < argc; ++i) dirs.push_back(argv[i]);
    if (dirs.empty()) { fprintf(stderr, "usage: enginetest_walk <dirs...>\n"); return 2; }

    CLTFileMgr fm;
    if (fm.InitFromGameDirs(&dirs[0], (int)dirs.size()) == 0)
    { fprintf(stderr, "no game data\n"); return 2; }

    printf("\n--- the world scene ---\n");

    CLTWorldScene scene;
    check(scene.Load(&fm, "WORLDS\\M01S01.DAT"), "M01S01 loads as a scene");
    if (!scene.IsLoaded()) { printf("\n=== %d passed, %d failed ===\n", g_nPass, g_nFail); return 1; }

    // ⚠️ The spawn is the world's, not ours. enginetest_world independently
    // asserts M01S01's GameStartPoint is at (1248, 320, 0); if these two ever
    // disagree, one of them is reading the object list wrongly.
    float pos[3] = { 0, 0, 0 }, yaw = 0.0f;
    check(scene.GetSpawn(pos, &yaw), "it has a spawn point");
    check(fabsf(pos[0] - 1248.0f) < 0.5f &&
          fabsf(pos[1] -  320.0f) < 0.5f &&
          fabsf(pos[2] -    0.0f) < 0.5f,
          "and it is exactly where the world says Cate starts");

    const int W = 160, H = 120;
    std::vector<unsigned char> rgbaA((size_t)W * H * 4, 0);
    std::vector<unsigned char> rgbaB((size_t)W * H * 4, 0);
    std::vector<float>         depth((size_t)W * H, 0.0f);

    float eye[3] = { pos[0], pos[1] + CLTWorldScene::EyeHeight(), pos[2] };
    float at[3]  = { eye[0] + sinf(yaw), eye[1], eye[2] + cosf(yaw) };

    CLTWorldScene::Stats st = scene.Render(&rgbaA[0], &depth[0], W, H, eye, at, 1.4f);
    printf("        %d world tris, %d object tris, %d objects, %d pixels\n",
           st.m_nWorldTris, st.m_nObjTris, st.m_nObjects, st.m_nPixels);

    // ⚠️ "It rendered" and "it drew nothing" must not look the same -- the
    // whole point of counting pixels rather than trusting the call returned.
    check(st.m_nWorldTris > 1000, "rendering it produces thousands of world triangles");
    check(st.m_nPixels > (W * H) / 4, "and covers a real part of the frame");
    check(st.m_nObjects > 0, "and places the level's prop models");

    printf("\n--- collision ---\n");
    {
        CLTWorldCollide col;
        col.Build(scene.GetWorld());
        printf("        %u triangles in %u cells\n", col.Triangles(), col.Cells());
        check(col.Triangles() > 1000, "the level yields thousands of solid triangles");

        const float R = 24.0f;

        // ⚠️ FALLING IS THE TEST THAT MATTERS. Drop a sphere from well above the
        // spawn with a delta far longer than the level is tall: if the resolver
        // works it lands, and if it does not it ends up at the bottom of the
        // requested move having sailed through the floor.
        float p[3] = { pos[0], pos[1] + 200.0f, pos[2] };
        float d[3] = { 0.0f, -4000.0f, 0.0f };
        bool bGround = false;
        col.MoveSphere(p, d, R, &bGround);

        check(bGround, "a sphere dropped at the spawn lands on something");
        check(p[1] > pos[1] - 200.0f,
              "and stops near the floor instead of falling through it");

        // ⚠️ The substep guarantee, stated as a test: the same move made in one
        // enormous delta must land in the same place as many small ones. Without
        // substepping the long move tunnels and these disagree wildly.
        float a[3] = { pos[0], pos[1] + 200.0f, pos[2] };
        float one[3] = { 0.0f, -4000.0f, 0.0f };
        col.MoveSphere(a, one, R, &bGround);

        float b[3] = { pos[0], pos[1] + 200.0f, pos[2] };
        for (int i = 0; i < 400; ++i)
        { float sm[3] = { 0.0f, -10.0f, 0.0f }; col.MoveSphere(b, sm, R, &bGround); }

        check(fabsf(a[1] - b[1]) < 2.0f,
              "one long fall and four hundred short ones agree -- no tunnelling");

        // A sphere resting on the floor must report itself overlapping nothing.
        check(!col.Overlaps(a, R * 0.9f),
              "and the landed sphere is not embedded in the floor");
    }

    // ================= MoveToFloor =================================== //
    printf("\n--- MoveToFloor ---\n");
    {
        const std::vector<LTWorldObject>& ob = scene.GetWorld().GetObjects();

        int nFlagged = 0, nAdjusted = 0, nLifted = 0, nUnflaggedMoved = 0, nSunk = 0;
        float fWorst = 0.0f;

        for (size_t i = 0; i < ob.size(); ++i)
        {
            // ⚠️ THE SCENE'S OWN RULE, not the world file's property (HANDOVER
            // 5bt): a PropType takes MoveToFloor from its type and its model
            // from Attributes\PropTypes.txt -- it has no Filename at all, so
            // reading the file here would call every PropType "unflagged".
            std::string sModel, sSkin;
            const bool bDrawable = scene.ResolveObjectModel(i, sModel, sSkin);
            const bool bFlagged = bDrawable && scene.ObjectMoveToFloor(i);
            const float d = scene.GetFloorDrop(i);

            if (!bFlagged) { if (d != 0.0f) ++nUnflaggedMoved; continue; }

            ++nFlagged;
            if (d == 0.0f) continue;
            ++nAdjusted;
            if (d > 0.0f) ++nLifted;
            if (-d > fWorst) fWorst = -d;

            // ⚠️ THE ANTI-SINK CHECK. The failure mode of dropping an object is
            // not that it stays up, it is that it ends up INSIDE the floor --
            // which looks like a fix from one angle and a bug from another. The
            // surface is re-found independently here rather than reusing the
            // number that placed it.
            float pos[3];
            if (!ob[i].GetPos(pos)) continue;
            const float fNewY = pos[1] + d;
            float fFloor = 0.0f;
            if (scene.FloorUnder(pos[0], pos[2], pos[1], 10000.0f, &fFloor))
                if (fNewY < fFloor - 0.5f) ++nSunk;
        }

        printf("        %d objects flagged, %d adjusted, worst drop %.1f units\n",
               nFlagged, nAdjusted, fWorst);

        check(nFlagged > 0, "M01S01 has objects that ask to be moved to the floor");
        check(nAdjusted > 0, "and some of them are actually moved");

        // ⚠️ The game only ever moves DOWN (`if (fDist > vDims.y)` in
        // ServerUtilities.cpp). An implementation that also lifted would look
        // plausible and would push objects up through tables.
        check(nLifted == 0, "nothing is ever lifted -- the game only moves down");

        check(nSunk == 0, "and nothing ends up below the surface it landed on");

        // NEGATIVE CONTROL: the flag has to be what selects them.
        check(nUnflaggedMoved == 0,
              "NEGATIVE CONTROL: objects without the flag are not moved at all");
    }

    // ================= props that ride on doors ====================== //
    // ================= front-to-back ordering ======================== //
    printf("\n--- the sun on models ---\n");
    {
        float d[3], c[3];
        LTWorldGetSun(d, c);
        check(fabsf(d[0]) < 1e-6f && fabsf(d[1] + 0.894427f) < 1e-5f && fabsf(d[2] + 0.447214f) < 1e-5f
              && c[0] == 0.0f && c[1] == 0.0f && c[2] == 0.0f,
              "before anyone sets one: the original's direction (0,-2,-1), and no colour");
        const float z[3] = { 0, 0, 0 }, two[3] = { 0, 0, 2 };
        LTWorldSetSunDir(two); LTWorldGetSun(d, 0);
        check(d[0] == 0.0f && d[1] == 0.0f && d[2] == 1.0f, "a direction is made unit length");
        LTWorldSetSunDir(z); LTWorldGetSun(d, 0);
        check(d[0] == 1.0f && d[1] == 0.0f && d[2] == 0.0f,
              "a zero direction (time of day off) becomes (1,0,0), as in the original");

        // M01S01's own sun, from its StaticSunLight's forward.
        const float sun[3] = { -0.4774f, -0.7193f, -0.5049f };

        // ⚠️ AGAINST A SECOND WAY OF ASKING: every triangle of every polygon,
        // crossed one by one, instead of SeesSky's plane and edges.
        const LTWorldModelHeader* pMain = 0;
        for (size_t m = 0; m < scene.GetWorld().GetModels().size(); ++m)
            if (LTIsMainWorldBSP(scene.GetWorld().GetModels()[m])) pMain = &scene.GetWorld().GetModels()[m];
        int nSky = 0, nNot = 0, nWrong = 0;
        const std::vector<LTWorldObject>& ob = scene.GetWorld().GetObjects();
        for (size_t i = 0; pMain && i < ob.size() && nSky + nNot < 300; i += 7)
        {
            float p[3];
            if (!ob[i].GetPos(p)) continue;
            p[1] += 13.0f;
            const float ray[3] = { -sun[0] * 60000.0f, -sun[1] * 60000.0f, -sun[2] * 60000.0f };
            float best = 1.0f; bool bSky = false;
            for (size_t q = 0; q < pMain->m_Polys.size(); ++q)
            {
                const LTWorldPoly& po = pMain->m_Polys[q];
                const unsigned nF = pMain->m_Surfaces[po.m_nSurface].m_nFlags;
                if (!(nF & 1u)) continue;
                for (size_t v = 2; v < po.m_Verts.size(); ++v)
                {
                    const float* A = pMain->m_Points[po.m_Verts[0].m_nPoint].m_Pos;
                    const float* B = pMain->m_Points[po.m_Verts[v-1].m_nPoint].m_Pos;
                    const float* C = pMain->m_Points[po.m_Verts[v].m_nPoint].m_Pos;
                    double e1[3], e2[3], h[3], s0[3], qq[3];
                    for (int k = 0; k < 3; ++k) { e1[k] = B[k]-A[k]; e2[k] = C[k]-A[k]; s0[k] = p[k]-A[k]; }
                    h[0] = ray[1]*e2[2]-ray[2]*e2[1]; h[1] = ray[2]*e2[0]-ray[0]*e2[2]; h[2] = ray[0]*e2[1]-ray[1]*e2[0];
                    const double a = e1[0]*h[0]+e1[1]*h[1]+e1[2]*h[2];
                    if (!(a > 1e-9)) continue;                  // from behind, or along it
                    const double u = (s0[0]*h[0]+s0[1]*h[1]+s0[2]*h[2]) / a;
                    qq[0] = s0[1]*e1[2]-s0[2]*e1[1]; qq[1] = s0[2]*e1[0]-s0[0]*e1[2]; qq[2] = s0[0]*e1[1]-s0[1]*e1[0];
                    const double w = (ray[0]*qq[0]+ray[1]*qq[1]+ray[2]*qq[2]) / a;
                    const double t = (e2[0]*qq[0]+e2[1]*qq[1]+e2[2]*qq[2]) / a;
                    if (u < 0 || w < 0 || u + w > 1 || t <= 0 || t >= best) continue;
                    best = (float)t; bSky = (nF & 16u) != 0;
                }
            }
            const bool bGot = scene.SeesSky(p, ray);
            (bSky ? nSky : nNot)++;
            if (bGot != bSky) ++nWrong;
        }
        printf("        %d places: %d see the sky towards the sun, %d do not, %d disagree\n", nSky + nNot, nSky, nNot, nWrong);
        check(nSky > 10 && nNot > 10, "M01S01 has places in the sun and places in the shade");
        check(nWrong <= 1, "the sky test agrees with a second way of asking");

        // The partly shaded bystander: his amount is the share of the line
        // across him that sees the sky.
        const float at2[3] = { -544.0f, 181.0f, -1040.0f }, right[3] = { 1, 0, 0 };
        const float r = 63.0f, amt = scene.SunAmount(at2, right, r, sun, 0.05f);
        const float perp[3] = { 0.0f, -sun[2] * r, sun[1] * r };        // right x sun
        const float up[3] = { -sun[0] * 60000.0f, -sun[1] * 60000.0f, -sun[2] * 60000.0f };
        int nLit = 0;
        for (int k = 0; k < 200; ++k)
        {
            const float f = (k + 0.5f) / 100.0f - 1.0f;
            const float q[3] = { at2[0] + perp[0]*f, at2[1] + perp[1]*f, at2[2] + perp[2]*f };
            if (scene.SeesSky(q, up)) ++nLit;
        }
        printf("        the bystander at the corner: amount %.3f, sampled %.3f\n", amt, nLit / 200.0f);
        check(amt > 0.0f && amt < 1.0f && fabsf(amt - nLit / 200.0f) < 0.06f,
              "a model at the edge of a shadow is lit by the share of it that sees the sky");
        const float one = scene.SunAmount(at2, right, r, sun, 0.0f);
        check(one == 0.0f || one == 1.0f, "with ModelSunVariance 0 it is one test: all or nothing");

        // Drawn: the same man, in the sun.
        struct One : public ILTWorldDynamicObjects
        {
            float m_Sun[4]; float m_Pos[3]; bool m_bNoLight, m_bFollows;
            One() : m_bNoLight(false), m_bFollows(false) { m_Sun[0] = m_Sun[1] = m_Sun[2] = 0.0f; m_Sun[3] = -1.0f;
                                        m_Pos[0] = -608.0f; m_Pos[1] = 181.0f; m_Pos[2] = -1056.0f; }
            unsigned int Count() const override { return 1; }
            bool Get(unsigned int, LTDynamicModel& o) const override
            {
                o.sModel = "chars\\models\\MaleBystander_Casual.abc";
                o.sSkins = "chars\\skins\\MaleBystander_Casual1.dtx";
                for (int k = 0; k < 3; ++k) o.m_Pos[k] = m_Pos[k];
                o.m_pSun4 = const_cast<float*>(m_Sun); o.m_fRadius = 63.0f; o.m_bNoLight = m_bNoLight;
                o.m_bSunFollows = m_bFollows;
                return true;
            }
        } man;
        const int SW = 160, SH = 120;
        std::vector<unsigned char> pA(SW*SH*4), pB(SW*SH*4);
        std::vector<float> zb(SW*SH);
        // ⚠️ From the side the sun comes from: his back is lit as brightly as a
        // model can be (grid 131 x 2 + ModelAdd 50) and shows no difference.
        const float e2[3] = { -560.0f, 220.0f, -960.0f }, a2[3] = { -608.0f, 190.0f, -1056.0f };
        const float rgb[3] = { 200.0f, 100.0f, 50.0f };
        auto draw = [&](std::vector<unsigned char>& o) {
            man.m_Sun[3] = -1.0f;
            scene.Render(&o[0], &zb[0], SW, SH, e2, a2, 1.4f, 0, &man); };
        LTWorldSetSunDir(sun);
        LTWorldSetSunColor(z);  draw(pA);
        check(man.m_Sun[3] == -1.0f, "a black sun is no sun: nothing is even worked out");
        LTWorldSetSunColor(rgb); draw(pB);
        check(man.m_Sun[3] == 1.0f && pA != pB, "a man in the open is all in the sun, and drawn differently");
        {
            // This sun has less blue than the place he stands in: it takes blue
            // away from the side it shines on, and adds none anywhere.
            int nLess = 0, nMore = 0;
            for (size_t i = 2; i < pA.size(); i += 4) { if (pB[i] < pA[i]) ++nLess; if (pB[i] > pA[i]) ++nMore; }
            printf("        blue: less in %d pixels, more in %d\n", nLess, nMore);
            check(nLess > 200 && nMore == 0, "a dim sun darkens a model that stands in a bright spot");
        }
        man.m_Pos[1] += 1000000.0f;
        scene.Render(&pB[0], &zb[0], SW, SH, e2, a2, 1.4f, 0, &man);
        check(man.m_Sun[3] == 1.0f, "...worked out once: moving does not change it");
        man.m_bFollows = true;
        scene.Render(&pB[0], &zb[0], SW, SH, e2, a2, 1.4f, 0, &man);
        check(man.m_Sun[3] == 0.0f, "...except FLAG2_DYNAMICDIRLIGHT (the view weapon): far outside the level, no sky");
        man.m_bFollows = false;
        man.m_Pos[1] -= 1000000.0f;
        LTWorldSetSunRule(false, 0.05f); draw(pB);
        check(pA == pB, "ModelApplySun 0: no sun");
        LTWorldSetSunRule(true, 0.05f);
        man.m_bNoLight = true;
        LTWorldSetSunColor(z);   draw(pA);
        LTWorldSetSunColor(rgb); draw(pB);
        check(pA == pB, "FLAG_NOLIGHT: no sun");
        LTWorldSetSunColor(z);
    }

    printf("\n--- the level's light grid ---\n");
    {
        // ⚠️ WORKED OUT AGAIN, point by point, from the level's own objects: the
        // engine goes light by light over a box of points, this goes point by
        // point over every light.
        const LTWorldInfo& wi = scene.GetWorld().GetWorldInfo();
        const std::vector<LTWorldObject>& ob = scene.GetWorld().GetObjects();
        const float cell = 250.0f;          // M01S01 has no LightTableRes
        auto point = [&](const float* p, int* out) {
            out[0] = out[1] = out[2] = 48;  // its AmbientLight
            for (size_t i = 0; i < ob.size(); ++i)
            {
                const std::string& t = ob[i].m_sType;
                if (t != "Light" && t != "DirLight" && t != "ObjectLight") continue;
                const LTWorldProperty* pLO = ob[i].Find("LightObjects");
                const LTWorldProperty* pF = ob[i].Find("FastLightObjects");
                if ((pLO && !pLO->m_bBool) || !pF || !pF->m_bBool) continue;
                float q[3];
                if (!ob[i].GetPos(q)) continue;
                const float r = ob[i].Find("LightRadius")->m_fReal;
                const float* c = ob[i].Find(t == "DirLight" ? "InnerColor" : "LightColor")->m_Vec;
                const double d = sqrt((double)(p[0]-q[0])*(p[0]-q[0]) + (double)(p[1]-q[1])*(p[1]-q[1])
                                    + (double)(p[2]-q[2])*(p[2]-q[2]));
                if (d >= r) continue;
                for (int k = 0; k < 3; ++k)
                { const int v = (int)(out[k] + c[k] * (1.0 - d/r) * (1.0 - d/r)); out[k] = v > 255 ? 255 : v; }
            }
        };
        int nDim[3], nWrong = 0, nPoints = 0, nLit = 0;
        for (int k = 0; k < 3; ++k) nDim[k] = (int)((wi.m_ExtentsMax[k] - wi.m_ExtentsMin[k]) / cell) + 1;
        for (int z = 0; z < nDim[2]; z += 2) for (int y = 0; y < nDim[1]; ++y) for (int x = 0; x < nDim[0]; x += 2)
        {
            const float p[3] = { wi.m_ExtentsMin[0] + x*cell, wi.m_ExtentsMin[1] + y*cell, wi.m_ExtentsMin[2] + z*cell };
            int want[3]; float got[3];
            point(p, want); scene.SampleLightGrid(p, got);
            ++nPoints;
            if (want[0] > 60) ++nLit;
            // Two, because a whole number is cut off after every light.
            for (int k = 0; k < 3; ++k) if (fabsf(got[k] - want[k]) > 2.0f) { ++nWrong; break; }
        }
        printf("        %d x %d x %d; %d points asked, %d brighter than the level's own light, %d wrong\n",
               nDim[0], nDim[1], nDim[2], nPoints, nLit, nWrong);
        check(nPoints > 500 && nLit > 20, "M01S01's grid has lit points to compare");
        check(nWrong == 0, "every point is AmbientLight plus colour x (1 - d/r)^2 of each fast light");

        // Between points: the middle of a cell is the mean of its corners.
        float mean[3] = { 0, 0, 0 }, mid[3], got[3];
        for (int c = 0; c < 8; ++c)
        {
            float p[3];
            for (int k = 0; k < 3; ++k) p[k] = wi.m_ExtentsMin[k] + ((k == 1 ? 3 : 9) + ((c >> k) & 1)) * cell;
            scene.SampleLightGrid(p, got);
            for (int k = 0; k < 3; ++k) mean[k] += got[k] / 8.0f;
        }
        for (int k = 0; k < 3; ++k) mid[k] = wi.m_ExtentsMin[k] + ((k == 1 ? 3 : 9) + 0.5f) * cell;
        scene.SampleLightGrid(mid, got);
        check(fabsf(got[0]-mean[0]) < 0.01f && fabsf(got[1]-mean[1]) < 0.01f && fabsf(got[2]-mean[2]) < 0.01f,
              "between points the eight around are mixed");

        // Outside the level, far beyond memory the original owns: an answer.
        const float far1[3] = { 1e7f, 1e7f, 1e7f }, far2[3] = { -1e7f, -1e7f, -1e7f };
        float g1[3], g2[3];
        scene.SampleLightGrid(far1, g1); scene.SampleLightGrid(far2, g2);
        check(g1[0] >= 48.0f && g1[0] <= 255.0f && g2[0] >= 48.0f && g2[0] <= 255.0f, "far outside the level it still answers");
        CLTWorldScene none; none.SampleLightGrid(mid, got);
        check(got[0] == 0.0f && got[1] == 0.0f && got[2] == 0.0f, "no level: black");
    }

    printf("\n--- the light on the level's own props ---\n");
    {
        // A light 100 up from a model turned a quarter round, and a sun from
        // above: at 2x the light is 200 away and the sun counts double.
        float w[16] = { 0,0,1,0, 0,1,0,0, -1,0,0,0, 0,0,0,1 };
        LTModelDraw::LTModelLighting L; memset(&L, 0, sizeof L);
        L.m_nLights = 2; L.m_InvR2[0] = 1.0f / 90000.0f; L.m_Pos[0][1] = 100.0f; L.m_Dir[0][1] = -1.0f;
        L.m_Dir[1][1] = -1.0f;
        const float s1[3] = { 1, 1, 1 }, s2[3] = { 2, 2, 2 }, sx[3] = { 3, 1, 1 };
        LTModelDraw::LTModelLighting A = L, B = L, C = L;
        LTWorldLightsThroughScale(w, s1, A); LTWorldLightsThroughScale(w, s2, B);
        check(!memcmp(&A, &L, sizeof L), "a model at its own size: the lights stay where they are");
        check(fabsf(B.m_Pos[0][1] - 200.0f) < 1e-3f && fabsf(B.m_Dir[0][1] + 1.0f) < 1e-5f
              && B.m_InvR2[0] == L.m_InvR2[0] && fabsf(B.m_Dir[1][1] + 2.0f) < 1e-5f,
              "at 2x: the light twice as far, its reach the same, the sun double (the original's transpose)");
        // 3x along the model's own x, which this turn points along the world's z.
        C.m_Pos[0][0] = 10.0f; C.m_Pos[0][1] = 0.0f; C.m_Pos[0][2] = 10.0f;
        LTWorldLightsThroughScale(w, sx, C);
        check(fabsf(C.m_Pos[0][0] - 10.0f) < 1e-3f && fabsf(fabsf(C.m_Pos[0][2]) - 30.0f) < 1e-3f,
              "a scale along one side works along the MODEL's side, not the world's");

        // Drawn: a prop of this level, as the running game describes it.
        static LTDynamicModel s_Say; static float s_Sun[4]; static int s_nAsked;
        const LTWorldLiveLookFn fn = [](unsigned int, LTDynamicModel& o) -> bool {
            ++s_nAsked;
            for (int k = 0; k < 3; ++k) o.m_Colour[k] = s_Say.m_Colour[k];
            o.m_bNoLight = s_Say.m_bNoLight; o.m_pSun4 = s_Sun; o.m_fRadius = 40.0f;
            return true; };
        const std::vector<LTWorldObject>& ob = scene.GetWorld().GetObjects();
        const int SW = 160, SH = 120;
        std::vector<unsigned char> pFile(SW*SH*4), pBlack(SW*SH*4), pWhite(SW*SH*4), pRed(SW*SH*4), pAgain(SW*SH*4);
        std::vector<float> zb(SW*SH);
        const float at3[3] = { -608.0f, 190.0f, -1056.0f };
        float best = 3.4e38f, e2[3] = { 0, 0, 0 }, a2[3] = { 0, 0, 0 };
        for (size_t i = 0; i < ob.size(); ++i)
        {
            std::string m, k;
            if (ob[i].m_sType != "PropType" || !scene.ResolveObjectModel(i, m, k)) continue;
            const LTWorldProperty* pP = ob[i].Find("Pos");
            if (!pP) continue;
            float d2 = 0.0f; for (int c = 0; c < 3; ++c) d2 += (pP->m_Vec[c]-at3[c])*(pP->m_Vec[c]-at3[c]);
            if (d2 < best) { best = d2; for (int c = 0; c < 3; ++c) { a2[c] = pP->m_Vec[c]; e2[c] = a2[c]; } e2[0] += 70.0f; e2[1] += 50.0f; e2[2] += 70.0f; }
        }
        auto draw = [&](std::vector<unsigned char>& o) { scene.Render(&o[0], &zb[0], SW, SH, e2, a2, 1.4f); };
        auto sum = [&](const std::vector<unsigned char>& o, int c) { long long n = 0; for (size_t i = c; i < o.size(); i += 4) n += o[i]; return n; };
        draw(pFile);
        LTWorldScene_SetLiveLookQuery(fn);
        for (int k = 0; k < 3; ++k) s_Say.m_Colour[k] = 0.0f;
        s_Say.m_bNoLight = false; s_Sun[3] = -1.0f; draw(pBlack);
        for (int k = 0; k < 3; ++k) s_Say.m_Colour[k] = 1.0f;
        draw(pWhite);
        s_Say.m_Colour[1] = s_Say.m_Colour[2] = 0.0f; draw(pRed);
        printf("        asked %d times; red channel %lld black, %lld white, %lld red; green %lld black, %lld red\n",
               s_nAsked, sum(pBlack,0), sum(pWhite,0), sum(pRed,0), sum(pBlack,1), sum(pRed,1));
        check(s_nAsked > 0 && sum(pWhite,0) > sum(pBlack,0) && sum(pWhite,1) > sum(pBlack,1),
              "a prop is drawn in the colour the game gave it");
        check(sum(pRed,0) == sum(pWhite,0) && sum(pRed,1) == sum(pBlack,1), "...each channel by its own");
        check(s_Sun[3] == -1.0f, "no sun in the level: none worked out for a prop");
        const float sun[3] = { -0.4774f, -0.7193f, -0.5049f }, rgb[3] = { 200.0f, 100.0f, 50.0f }, z[3] = { 0, 0, 0 };
        for (int k = 0; k < 3; ++k) s_Say.m_Colour[k] = 1.0f;
        LTWorldSetSunDir(sun); LTWorldSetSunColor(rgb); draw(pAgain);
        check(s_Sun[3] >= 0.0f, "with one: worked out, and kept on the object");
        s_Say.m_bNoLight = true; draw(pRed);
        LTWorldSetSunColor(z); draw(pAgain);
        check(pRed == pAgain && pAgain != pWhite, "FLAG_NOLIGHT: its own colour, whatever the level's light");
        LTWorldScene_SetLiveLookQuery(0);
        draw(pAgain);
        check(pAgain == pFile, "no running game: the world file's answer again");
    }

    printf("\n--- front-to-back ordering ---\n");
    {
        const int SW = 256, SH = 192;
        std::vector<unsigned char> uA((size_t)SW*SH*4), uB((size_t)SW*SH*4);
        std::vector<float>         uD((size_t)SW*SH);

        float e2[3] = { pos[0], pos[1] + CLTWorldScene::EyeHeight(), pos[2] };
        float a2[3] = { e2[0] + sinf(yaw), e2[1], e2[2] + cosf(yaw) };

        scene.SetFrontToBack(false);
        CLTWorldScene::Stats s0 = scene.Render(&uA[0], &uD[0], SW, SH, e2, a2, 1.4f);

        scene.SetFrontToBack(true);
        CLTWorldScene::Stats s1 = scene.Render(&uB[0], &uD[0], SW, SH, e2, a2, 1.4f);

        printf("        pixels shaded: unsorted %d, front-to-back %d (%.0f%% fewer)\n",
               s0.m_nPixels, s1.m_nPixels,
               100.0 * (s0.m_nPixels - s1.m_nPixels) / (double)s0.m_nPixels);

        // ⚠️ THE TWO HALVES ARE BOTH NECESSARY, and either alone is worthless.
        //
        // Identical output alone would pass a "sort" that did nothing at all.
        // Fewer shaded pixels alone would pass one that dropped geometry --
        // which is exactly what the abandoned frustum culling did, and it
        // announced itself by changing 13 of 24 views.
        //
        // Together they say: the same picture, reached with less work. That is
        // what makes reordering an optimisation rather than a trade.
        check(uA == uB,
              "reordering does not change ONE pixel of the result");
        check(s1.m_nPixels < s0.m_nPixels,
              "and it shades measurably fewer pixels to get there");

        scene.SetFrontToBack(true);
    }


    printf("\n--- door handles ---\n");
    {
        CLTWorldDoors doors;
        doors.Build(scene.GetWorld());

        const std::vector<LTWorldObject>& obj = scene.GetWorld().GetObjects();

        int nKnob = 0, nAttached = 0, nMovedBefore = 0;
        for (size_t i = 0; i < obj.size(); ++i)
        {
            if (obj[i].m_sType != "DoorKnob") continue;
            ++nKnob;
            const char* pName = obj[i].GetName();
            float M[16];
            if (!pName || !doors.GetTransform(pName, M)) continue;
            ++nAttached;

            // Identity while everything is shut.
            float p[3];
            if (!obj[i].GetPos(p)) continue;
            float o[3];
            for (int r = 0; r < 3; ++r)
                o[r] = M[r*4+0]*p[0] + M[r*4+1]*p[1] + M[r*4+2]*p[2] + M[r*4+3];
            float d = sqrtf((o[0]-p[0])*(o[0]-p[0]) + (o[1]-p[1])*(o[1]-p[1])
                          + (o[2]-p[2])*(o[2]-p[2]));
            if (d > 0.5f) ++nMovedBefore;
        }

        printf("        %d DoorKnob objects, %d attached to a door\n", nKnob, nAttached);
        check(nKnob > 0, "M01S01 has DoorKnob objects at all");
        check(nAttached > 0, "and some of them are attached to a door");

        // ⚠️ NEGATIVE CONTROL FOR THE BOUND. The knobs in this level fall into
        // two groups with nothing between them: ten sit 0-2 units from a door
        // brush, the other fifteen are 154 units away or more, on frames and
        // fixed panels. If EVERY knob attached, the search would be grabbing
        // whatever is nearest rather than what it is touching, and opening a
        // door would drag handles across the room.
        check(nAttached < nKnob,
              "NEGATIVE CONTROL: knobs not touching a door are NOT attached");

        check(nMovedBefore == 0,
              "and while every door is shut, no handle is displaced");

        // ---- now open them ---------------------------------------------- //
        for (unsigned int d = 0; d < doors.Count(); ++d)
        {
            float c[3] = { 0, 0, 0 };
            const std::vector<LTWorldModelHeader>& mdl = scene.GetWorld().GetModels();
            for (size_t k = 0; k < mdl.size(); ++k)
            {
                if (mdl[k].m_sName != doors.Name(d) || !mdl[k].m_bBodyParsed) continue;
                float mn[3] = { 1e30f, 1e30f, 1e30f }, mx[3] = { -1e30f, -1e30f, -1e30f };
                for (size_t q = 0; q < mdl[k].m_Points.size(); ++q)
                    for (int a = 0; a < 3; ++a)
                    {
                        float v = mdl[k].m_Points[q].m_Pos[a];
                        if (v < mn[a]) mn[a] = v;
                        if (v > mx[a]) mx[a] = v;
                    }
                for (int a = 0; a < 3; ++a) c[a] = (mn[a] + mx[a]) * 0.5f;
                break;
            }
            bool bLocked = false;
            doors.Activate(c, 400.0f, &bLocked);
        }
        for (int i = 0; i < 400; ++i) doors.Update(0.05f);

        int nCarried = 0; float fFurthest = 0.0f;
        for (size_t i = 0; i < obj.size(); ++i)
        {
            if (obj[i].m_sType != "DoorKnob") continue;
            const char* pName = obj[i].GetName();
            float M[16], p[3];
            if (!pName || !doors.GetTransform(pName, M)) continue;
            if (!obj[i].GetPos(p)) continue;
            float o[3];
            for (int r = 0; r < 3; ++r)
                o[r] = M[r*4+0]*p[0] + M[r*4+1]*p[1] + M[r*4+2]*p[2] + M[r*4+3];
            float d = sqrtf((o[0]-p[0])*(o[0]-p[0]) + (o[1]-p[1])*(o[1]-p[1])
                          + (o[2]-p[2])*(o[2]-p[2]));
            if (d > 1.0f) { ++nCarried; if (d > fFurthest) fFurthest = d; }
        }
        printf("        with the doors open, %d handles are carried, furthest %.1f units\n",
               nCarried, fFurthest);
        check(nCarried > 0 && fFurthest > 10.0f,
              "opening a door CARRIES its handle instead of leaving it in mid-air");
    }

    printf("\n--- the walk camera ---\n");

    // ⚠️ Init reads LT_WORLD, so the test sets it rather than reaching into
    // private state. That is the same door the host uses.
    setenv("LT_WORLD", "WORLDS\\M01S01.DAT", 1);
    check(LTWorldWalk_Init(&fm), "walk mode initialises from LT_WORLD");
    check(LTWorldWalk_Active(), "and reports itself active");

    LT2DSurf surf;
    surf.m_pRGBA = &rgbaA[0]; surf.m_Width = W; surf.m_Height = H;

    // ⚠️ LET IT FALL FIRST. With collision the body is under gravity, so the
    // frames after Init are NOT stationary -- it is settling onto the floor.
    // An earlier version of this test asserted stillness immediately and
    // failed the moment gravity was added, which was the test being wrong
    // rather than the code.
    for (int i = 0; i < 120; ++i) LTWorldWalk_Frame(surf, 1.0f / 60.0f);
    memcpy(&rgbaB[0], &rgbaA[0], rgbaA.size());

    // ---- a key that is NOT held must not move the camera ----------------- //
    LTWorldWalk_Frame(surf, 1.0f / 60.0f);
    check(memcmp(&rgbaA[0], &rgbaB[0], rgbaA.size()) == 0,
          "once landed, with no key held, the view is identical frame to frame");

    // ---- holding W must move it ------------------------------------------ //
    LTWorldWalk_OnKey('W', true);
    for (int i = 0; i < 20; ++i) LTWorldWalk_Frame(surf, 1.0f / 60.0f);
    check(memcmp(&rgbaA[0], &rgbaB[0], rgbaA.size()) != 0,
          "holding W changes the view -- the camera moved");

    // ---- releasing it must stop --------------------------------------- //
    LTWorldWalk_OnKey('W', false);
    for (int i = 0; i < 300; ++i) LTWorldWalk_Frame(surf, 1.0f / 60.0f);

    // ⚠️ Measure how many of the last frames differ, not just one pair. A body
    // that JITTERS -- pushed out of one surface into another and back -- would
    // pass a single comparison by luck and fail the next run.
    int nMoving = 0;
    for (int i = 0; i < 20; ++i)
    {
        memcpy(&rgbaB[0], &rgbaA[0], rgbaA.size());
        LTWorldWalk_Frame(surf, 1.0f / 60.0f);
        if (memcmp(&rgbaA[0], &rgbaB[0], rgbaA.size()) != 0) ++nMoving;
    }
    printf("        %d of 20 settled frames still changed\n", nMoving);
    check(nMoving == 0, "releasing it stops the camera dead -- and it stays stopped");

    // ---- turning must change the view too ------------------------------- //
    LTWorldWalk_OnKey(VK_LEFT, true);
    for (int i = 0; i < 10; ++i) LTWorldWalk_Frame(surf, 1.0f / 60.0f);
    LTWorldWalk_OnKey(VK_LEFT, false);
    check(memcmp(&rgbaA[0], &rgbaB[0], rgbaA.size()) != 0,
          "and holding Left turns it");

    // ---- ...AND IT MUST TURN THE WAY THE KEY SAYS ----------------------- //
    //
    // ⚠️ EVERY CHECK ABOVE PASSES A CAMERA THAT MOVES BACKWARDS. They assert
    // that the picture CHANGED, which a sign error changes just as thoroughly
    // as correct code. Both the turn keys and the strafe keys were inverted for
    // a whole phase underneath a green suite, and a player found it in seconds.
    //
    // The property is end-to-end and needs no knowledge of the maths: turning
    // or strafing RIGHT must slide the picture LEFT. `right` is `f x up`, which
    // is the vector screen +X maps to (lt3d.cpp, LookAt row 0), so moving along
    // it moves the world the other way.
    //
    // ⚠️ Noclip for the strafe half, deliberately: in a corridor a correct
    // strafe can be stopped dead by a wall, and "did not move" would then be
    // indistinguishable from "moved the wrong way".
    {
        LTWorldWalk_OnKey('F', true);
        LTWorldWalk_Frame(surf, 1.0f / 60.0f);
        LTWorldWalk_OnKey('F', false);

        struct Case { int nKey; const char* pWhat; int nSign; };
        const Case kCases[4] = {
            { VK_RIGHT, "turning Right",   -1 },
            { VK_LEFT,  "turning Left",    +1 },
            { 'D',      "strafing Right",  -1 },
            { 'A',      "strafing Left",   +1 },
        };

        for (int c = 0; c < 4; ++c)
        {
            LTWorldWalk_Frame(surf, 1.0f / 60.0f);
            memcpy(&rgbaB[0], &rgbaA[0], rgbaA.size());          // before

            // ⚠️ TWO FRAMES, ~10 UNITS, AND THE SMALLNESS IS THE POINT. At
            // eight frames this test FAILED on a camera that is provably
            // correct: 40 units of strafe in a corridor barely wider than that
            // puts the eye against the far wall, so the picture is not a
            // translation of the one before it, and the correlation locks onto
            // the NEXT repeated door panel instead -- reporting a confident
            // shift the wrong way.
            //
            // ⚠️ This was nearly recorded as a bug in the camera. What settled
            // it was refusing to trust one instrument: the same +s displacement
            // in a standalone probe at a different spot moved the picture LEFT,
            // the view matrix says row 0 is `s`, and the logged position delta
            // was exactly +40 along `s`. Three agreeing answers against one
            // disagreeing measurement means the MEASUREMENT is what is wrong.
            LTWorldWalk_OnKey(kCases[c].nKey, true);
            for (int i = 0; i < 2; ++i) LTWorldWalk_Frame(surf, 1.0f / 60.0f);
            LTWorldWalk_OnKey(kCases[c].nKey, false);
            LTWorldWalk_Frame(surf, 1.0f / 60.0f);               // after, in rgbaA

            int nShift = BestShift(&rgbaB[0], &rgbaA[0], W, H);
            printf("        %-16s picture moved %+d px\n", kCases[c].pWhat, nShift);

            char szWhat[128];
            snprintf(szWhat, sizeof szWhat, "%s slides the picture %s",
                     kCases[c].pWhat, kCases[c].nSign < 0 ? "LEFT" : "RIGHT");
            check(nShift * kCases[c].nSign > 0, szWhat);
        }

        LTWorldWalk_OnKey('F', true);       // back out of noclip
        LTWorldWalk_Frame(surf, 1.0f / 60.0f);
        LTWorldWalk_OnKey('F', false);
    }

    // ================= mouse look ==================================== //
    printf("\n--- mouse look ---\n");
    {
        LTWorldWalk_SetMouseLook(true);

        // ⚠️ Same property as the keys, and it has to be checked separately:
        // mouse look applies its own sign to g_Yaw, so it can be inverted while
        // the arrow keys are correct. Moving the mouse RIGHT must slide the
        // picture LEFT, exactly as turning right does.
        struct MCase { int nDX; int nDY; const char* pWhat; int nSign; };
        const MCase kM[2] = {
            { +40, 0, "mouse right", -1 },
            { -40, 0, "mouse left",  +1 },
        };

        for (int c = 0; c < 2; ++c)
        {
            LTWorldWalk_Frame(surf, 1.0f / 60.0f);
            memcpy(&rgbaB[0], &rgbaA[0], rgbaA.size());

            LTWorldWalk_OnMouse(kM[c].nDX, kM[c].nDY);
            LTWorldWalk_Frame(surf, 1.0f / 60.0f);

            int nShift = BestShift(&rgbaB[0], &rgbaA[0], W, H);
            printf("        %-14s picture moved %+d px\n", kM[c].pWhat, nShift);

            char szW[128];
            snprintf(szW, sizeof szW, "%s slides the picture %s",
                     kM[c].pWhat, kM[c].nSign < 0 ? "LEFT" : "RIGHT");
            check(nShift * kM[c].nSign > 0, szW);
        }

        // ⚠️ NEGATIVE CONTROL: with mouse look released, motion must be IGNORED.
        // Otherwise Tab would hide the cursor without actually letting go, and
        // the camera would keep spinning while you tried to reach the close box.
        LTWorldWalk_SetMouseLook(false);
        LTWorldWalk_Frame(surf, 1.0f / 60.0f);
        memcpy(&rgbaB[0], &rgbaA[0], rgbaA.size());
        LTWorldWalk_OnMouse(200, 0);
        LTWorldWalk_Frame(surf, 1.0f / 60.0f);
        check(rgbaA == rgbaB,
              "NEGATIVE CONTROL: with mouse look released the camera ignores it");

        LTWorldWalk_SetMouseLook(true);
    }

    printf("\n=== %d passed, %d failed ===\n", g_nPass, g_nFail);
    return g_nFail ? 1 : 0;
}
