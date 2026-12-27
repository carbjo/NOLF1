// ----------------------------------------------------------------------- //
//
// auditlevels.cpp -- WHAT DO THE SHIPPED LEVELS AND TEXTURES ASK FOR?
//
// The data half of audit.py, which builds and runs this. It knows nothing of
// what the port supports: it only lists, as tab-separated lines, every feature
// the game's data uses. audit.py compares that with the port's source.
//
//   kind  key  world  count  example
//
//     surfflag   a SURF_* bit set on polygons that are drawn     (0x8000)
//     effect     a surface effect's name                         (pan)
//     texcmd     a word in a DTX command string                  (alpharef)
//     texiflag   a DTX internal-flag bit
//     texformat  a DTX pixel format
//     badtex     a DTX the port's own loader refuses
//     class      an object class the level places
//     missing    a file an object or a surface names that is not in the data
//     world      one line per level read (count = its drawn polygons)
//     badworld   a level the port's own loader refuses
//
// ⚠️ The texture kinds are counted per level by the textures its surfaces and
// objects name. Textures no level names (the interface, weapons, effects) are
// reported under the world "-".
//
// USAGE   auditlevels <game data dir> [<dir>...]
//
// ----------------------------------------------------------------------- //

#include "windows.h"
#include "lithtech.h"
#include "mfcstub.h"

#include "ltworld.h"
#include "ltdtx.h"
#include "ltrezfile.h"
#include "ltfilemgr.h"

#include <dirent.h>
#include <stdio.h>
#include <string.h>
#include <algorithm>
#include <map>
#include <set>
#include <string>
#include <vector>

static std::string Upper(const std::string& s)
{ std::string o(s); std::transform(o.begin(), o.end(), o.begin(), ::toupper); return o; }

static bool Ends(const std::string& s, const char* e)
{ size_t n = strlen(e); return s.size() >= n && Upper(s).compare(s.size() - n, n, e) == 0; }

static std::vector<std::string> Split(const std::string& s, const char* pSeps)
{
    std::vector<std::string> out;
    size_t a = 0;
    while (a < s.size())
    {
        size_t b = s.find_first_of(pSeps, a);
        if (b == std::string::npos) b = s.size();
        std::string one = s.substr(a, b - a);
        size_t f = one.find_first_not_of(" \t"), l = one.find_last_not_of(" \t");
        if (f != std::string::npos) out.push_back(one.substr(f, l - f + 1));
        a = b + 1;
    }
    return out;
}

struct Use { long long n = 0; std::string sExample; };
typedef std::map<std::pair<std::string, std::string>, Use> Uses;   // (kind, key)

static void Add(Uses& u, const char* pKind, const std::string& sKey, long long n, const std::string& sExample)
{
    Use& e = u[std::make_pair(std::string(pKind), sKey)];
    if (!e.n) e.sExample = sExample;
    e.n += n;
}

static std::string Clean(std::string s)
{ for (char& c : s) if (c == '\t' || c == '\n' || c == '\r') c = ' '; return s; }

static void Print(const Uses& u, const std::string& sWorld)
{
    for (const auto& k : u)
        printf("%s\t%s\t%s\t%lld\t%s\n", k.first.first.c_str(), Clean(k.first.second).c_str(),
               sWorld.c_str(), k.second.n, Clean(k.second.sExample).c_str());
}

// ⚠️ A MODEL OR TEXTURE NAME, not any string with a dot: only these kinds are
// looked for, because the port opens them by exactly the name written.
static bool IsAssetName(const std::string& s)
{
    return Ends(s, ".ABC") || Ends(s, ".DTX") || Ends(s, ".SPR") || Ends(s, ".WAV") || Ends(s, ".PCX");
}

static CLTFileMgr g_fm;

struct TexInfo { bool bTried = false, bThere = false; Uses uses; };
static std::map<std::string, TexInfo> g_Tex;

static const TexInfo& Texture(const std::string& sName)
{
    TexInfo& t = g_Tex[Upper(sName)];
    if (t.bTried) return t;
    t.bTried = true;
    t.bThere = g_fm.FileExists(sName.c_str()) != 0;
    if (!t.bThere) return t;

    CLTDtx d;
    if (!d.LoadThroughFileMgr(&g_fm, sName.c_str()))
    { Add(t.uses, "badtex", sName, 1, d.GetError()); return t; }

    char buf[32];
    snprintf(buf, sizeof buf, "%s", d.GetFormatName());
    Add(t.uses, "texformat", buf, 1, sName);
    for (int b = 0; b < 32; ++b)
        if (((unsigned)d.GetIFlags() >> b) & 1u)
        { snprintf(buf, sizeof buf, "0x%x", 1u << b); Add(t.uses, "texiflag", buf, 1, sName); }

    // "alpharef 96", "DetailTex Tex\X.dtx;FULLBRITE": commands are separated
    // by ';', and a command is its first word.
    for (const std::string& c : Split(d.GetCommandString(), ";,"))
    {
        std::string w = c.substr(0, c.find_first_of(" \t"));
        std::transform(w.begin(), w.end(), w.begin(), ::tolower);
        Add(t.uses, "texcmd", w, 1, sName + " \"" + d.GetCommandString() + "\"");
    }
    return t;
}

static void AddTexture(Uses& u, const std::string& sName, std::set<std::string>& seen)
{
    if (!Ends(sName, ".DTX") || !seen.insert(Upper(sName)).second) return;
    const TexInfo& t = Texture(sName);
    for (const auto& k : t.uses) Add(u, k.first.first.c_str(), k.first.second, k.second.n, k.second.sExample);
}

int main(int argc, char** argv)
{
    std::vector<const char*> dirs(argv + 1, argv + argc);
    if (dirs.empty()) { fprintf(stderr, "usage: auditlevels <game data dir> [<dir>...]\n"); return 2; }
    if (!g_fm.InitFromGameDirs(&dirs[0], (int)dirs.size())) { fprintf(stderr, "auditlevels: no game data\n"); return 2; }

    std::set<std::string> worlds, textures;
    for (const char* pDir : dirs)
    {
        DIR* pD = opendir(pDir); if (!pD) continue;
        while (struct dirent* e = readdir(pD))
        {
            if (!Ends(e->d_name, ".REZ")) continue;
            CLTRezArchive r;
            if (!r.Open((std::string(pDir) + "/" + e->d_name).c_str())) continue;
            for (unsigned i = 0; i < r.GetNumEntries(); ++i)
            {
                std::string n = Upper(r.GetEntryName(i));
                if (Ends(n, ".DAT")) worlds.insert(n);
                if (Ends(n, ".DTX")) textures.insert(n);
            }
        }
        closedir(pD);
    }
    if (worlds.empty()) { fprintf(stderr, "auditlevels: no levels in the archives\n"); return 2; }

    for (const std::string& sWorld : worlds)
    {
        CLTWorld W;
        if (!W.LoadThroughFileMgr(&g_fm, sWorld.c_str()))
        { printf("badworld\t%s\t%s\t1\t%s\n", sWorld.c_str(), sWorld.c_str(), W.GetError()); continue; }

        Uses u;
        std::set<std::string> seen, missing;
        long long nDrawn = 0;

        for (const LTWorldModelHeader& M : W.GetModels())
        {
            if (M.m_sName == "VisBSP") continue;            // not drawn: the visibility tree
            // ⚠️ DRAWN polygons only. An invisible brush carries flags and
            // effects too, and nobody could ever see the difference.
            for (const LTWorldPoly& p : M.m_Polys)
            {
                if (p.m_nSurface >= M.m_Surfaces.size()) continue;
                const LTWorldSurface& sf = M.m_Surfaces[p.m_nSurface];
                if (sf.m_nFlags & ((1u << 2) | (1u << 4))) continue;    // INVISIBLE, SKY
                ++nDrawn;
                const std::string sTex = sf.m_nTexture < M.m_Textures.size() ? M.m_Textures[sf.m_nTexture] : std::string();
                for (int b = 0; b < 32; ++b)
                    if ((sf.m_nFlags >> b) & 1u)
                    {
                        char buf[32]; snprintf(buf, sizeof buf, "0x%x", 1u << b);
                        Add(u, "surfflag", buf, 1, M.m_sName + " " + sTex);
                    }
                for (const LTWorldSurfaceEffect& e : sf.m_Effects)
                {
                    std::string n(e.m_sName);
                    std::transform(n.begin(), n.end(), n.begin(), ::tolower);
                    Add(u, "effect", n, 1, M.m_sName + " \"" + e.m_sName + " " + e.m_sValue + "\"");
                }
                if (sTex.empty()) continue;
                AddTexture(u, sTex, seen);
                if (!g_fm.FileExists(sTex.c_str()) && missing.insert(Upper(sTex)).second)
                    Add(u, "missing", Upper(sTex), 1, "surface of " + M.m_sName);
            }
        }

        for (const LTWorldObject& o : W.GetObjects())
        {
            const char* pName = o.GetName();
            const std::string sWho = o.m_sType + " " + (pName ? pName : "?");
            Add(u, "class", o.m_sType, 1, sWho);
            for (const LTWorldProperty& p : o.m_Props)
            {
                if (p.m_nType != kLTWP_String) continue;
                for (const std::string& s : Split(p.m_sString, ";"))
                {
                    if (!IsAssetName(s)) continue;
                    AddTexture(u, s, seen);
                    if (!g_fm.FileExists(s.c_str()) && missing.insert(Upper(s)).second)
                        Add(u, "missing", Upper(s), 1, sWho + " " + p.m_sName);
                }
            }
        }

        Add(u, "world", sWorld, nDrawn, "");
        Print(u, sWorld);
    }

    Uses rest;
    std::set<std::string> seen;
    for (const std::string& t : textures)
        if (!g_Tex.count(t)) AddTexture(rest, t, seen);
    Print(rest, "-");
    return 0;
}
