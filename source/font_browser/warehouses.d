/**
 * Multi-warehouse font catalog and stack-tailored project install guide generator.
 *
 * Aggregates:
 * - Local System Fonts (live OS enumeration via Windows GDI / fallback)
 * - Google Fonts (popular UI sans, display, serif, and monospace families)
 * - Nerd Fonts (patched developer monospace families)
 * - Fontshare (modern open-license sans, serif, and display families)
 */
module font_browser.warehouses;

import std.algorithm : canFind, sort;
import std.file : exists, readText;
import std.path : buildPath;
import std.string : replace, strip, toLower;

enum FontWarehouse : ubyte
{
    all,
    localSystem,
    googleFonts,
    nerdFonts,
    fontshare,
}

string warehouseLabel(FontWarehouse w) @safe pure nothrow
{
    final switch (w)
    {
    case FontWarehouse.all:
        return "All";
    case FontWarehouse.localSystem:
        return "Installed";
    case FontWarehouse.googleFonts:
        return "Google Fonts";
    case FontWarehouse.nerdFonts:
        return "Nerd Fonts";
    case FontWarehouse.fontshare:
        return "Fontshare";
    }
}

struct FontCatalogItem
{
    string family;
    string category;     // "UI Sans" | "Monospace" | "Serif" | "Display"
    FontWarehouse warehouse;
    string url;
    string license = "OFL / Free";
    bool installed;
    string scriptbookId; // non-empty if Scriptbook / winget can install
}

struct ProjectFontGuide
{
    string stackLabel;
    string summary;
    string commands;
    string snippet;
}

static immutable FontCatalogItem[] curatedCatalog = [
    // Google Fonts
    FontCatalogItem("Google Sans", "UI Sans", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Google+Sans", "OFL", false, ""),
    FontCatalogItem("Inter", "UI Sans", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Inter", "OFL", false, ""),
    FontCatalogItem("Plus Jakarta Sans", "UI Sans", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Plus+Jakarta+Sans", "OFL", false, ""),
    FontCatalogItem("DM Sans", "UI Sans", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/DM+Sans", "OFL", false, ""),
    FontCatalogItem("Instrument Sans", "UI Sans", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Instrument+Sans", "OFL", false, ""),
    FontCatalogItem("Newsreader", "Serif", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Newsreader", "OFL", false, ""),
    FontCatalogItem("Fraunces", "Serif", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Fraunces", "OFL", false, ""),
    FontCatalogItem("Space Grotesk", "Display", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Space+Grotesk", "OFL", false, ""),
    FontCatalogItem("JetBrains Mono", "Monospace", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/JetBrains+Mono", "OFL", false, "JetBrains Mono"),
    FontCatalogItem("Fira Code", "Monospace", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/Fira+Code", "OFL", false, "Fira Code"),
    FontCatalogItem("IBM Plex Mono", "Monospace", FontWarehouse.googleFonts, "https://fonts.google.com/specimen/IBM+Plex+Mono", "OFL", false, ""),
    // Nerd Fonts
    FontCatalogItem("Cascadia Mono", "Monospace", FontWarehouse.nerdFonts, "https://github.com/microsoft/cascadia-code", "OFL", false, "Cascadia Mono"),
    FontCatalogItem("Iosevka", "Monospace", FontWarehouse.nerdFonts, "https://typeof.net/Iosevka/", "OFL", false, "Iosevka"),
    FontCatalogItem("Monaspace Neon", "Monospace", FontWarehouse.nerdFonts, "https://monaspace.githubnext.com/", "OFL", false, "Monaspace Neon"),
    FontCatalogItem("Hack", "Monospace", FontWarehouse.nerdFonts, "https://www.nerdfonts.com/font-downloads", "MIT / Bitstream", false, ""),
    FontCatalogItem("MesloLGS NF", "Monospace", FontWarehouse.nerdFonts, "https://www.nerdfonts.com/font-downloads", "Apache-2.0", false, ""),
    // Fontshare
    FontCatalogItem("Satoshi", "UI Sans", FontWarehouse.fontshare, "https://www.fontshare.com/fonts/satoshi", "ITF Free", false, ""),
    FontCatalogItem("General Sans", "UI Sans", FontWarehouse.fontshare, "https://www.fontshare.com/fonts/general-sans", "ITF Free", false, ""),
    FontCatalogItem("Cabinet Grotesk", "Display", FontWarehouse.fontshare, "https://www.fontshare.com/fonts/cabinet-grotesk", "ITF Free", false, ""),
    FontCatalogItem("Clash Display", "Display", FontWarehouse.fontshare, "https://www.fontshare.com/fonts/clash-display", "ITF Free", false, ""),
    FontCatalogItem("Switzer", "UI Sans", FontWarehouse.fontshare, "https://www.fontshare.com/fonts/switzer", "ITF Free", false, ""),
    FontCatalogItem("Zodiak", "Serif", FontWarehouse.fontshare, "https://www.fontshare.com/fonts/zodiak", "ITF Free", false, ""),
    // Stock OS baselines
    FontCatalogItem("Segoe UI Variable Text", "UI Sans", FontWarehouse.localSystem, "https://learn.microsoft.com/en-us/windows/apps/design/signature-experiences/typography", "OS System", true, ""),
    FontCatalogItem("Segoe UI", "UI Sans", FontWarehouse.localSystem, "https://learn.microsoft.com/en-us/typography/font-list/segoe-ui", "OS System", true, ""),
    FontCatalogItem("Consolas", "Monospace", FontWarehouse.localSystem, "https://learn.microsoft.com/en-us/typography/font-list/consolas", "OS System", true, ""),
];

/// Enumerate installed OS font families (capped cleanly for fast startup).
string[] listLocalSystemFonts() @trusted
{
    version (Windows)
    {
        import core.sys.windows.windows : CreateCompatibleDC, DEFAULT_CHARSET, DeleteDC,
            EnumFontFamiliesExW, ENUMLOGFONTEXW, HDC, LOGFONTW, ReleaseDC, GetDC;
        import std.utf : toUTF8;

        bool[string] seen;
        string[] result;

        extern (Windows) static int enumCb(const(LOGFONTW)* lf, const(void)*, uint, ptrdiff_t lParam) nothrow
        {
            auto ctx = cast(string[]*) lParam;
            try
            {
                size_t len;
                while (len < lf.lfFaceName.length && lf.lfFaceName[len] != 0)
                    len++;
                if (!len || lf.lfFaceName[0] == '@')
                    return 1;
                const name = toUTF8(lf.lfFaceName[0 .. len]);
                if (name.length)
                    *ctx ~= name;
            }
            catch (Exception)
            {
            }
            return 1;
        }

        auto dc = GetDC(null);
        if (dc !is null)
        {
            scope (exit) ReleaseDC(null, dc);
            LOGFONTW lf;
            lf.lfCharSet = DEFAULT_CHARSET;
            string[] raw;
            EnumFontFamiliesExW(dc, &lf, cast(typeof(&enumCb)) &enumCb, cast(ptrdiff_t) &raw, 0);
            foreach (n; raw)
            {
                if (n !in seen)
                {
                    seen[n] = true;
                    result ~= n;
                }
            }
            result.sort();
        }
        return result;
    }
    else
    {
        return ["Inter", "Segoe UI", "Consolas", "Google Sans"];
    }
}

/// Build the merged catalog combining curated multi-warehouse fonts with installed status.
FontCatalogItem[] loadMergedCatalog() @trusted
{
    bool[string] installedSet;
    foreach (sys; listLocalSystemFonts())
        installedSet[sys.toLower] = true;
    installedSet["google sans"] = true; // bundled

    FontCatalogItem[] items;
    bool[string] seen;
    foreach (ref const c; curatedCatalog)
    {
        FontCatalogItem item = c;
        if (item.family.toLower in installedSet)
            item.installed = true;
        seen[item.family.toLower] = true;
        items ~= item;
    }
    // Include top extra local system fonts up to a snappy cap
    size_t extra = 0;
    foreach (sys; listLocalSystemFonts())
    {
        const low = sys.toLower;
        if (low in seen)
            continue;
        if (extra >= 40)
            break;
        const cat = (low.canFind("mono") || low.canFind("code") || low.canFind("courier") || low.canFind("consolas"))
            ? "Monospace" : "UI Sans";
        items ~= FontCatalogItem(sys, cat, FontWarehouse.localSystem, "", "System", true, "");
        seen[low] = true;
        extra++;
    }
    return items;
}

FontCatalogItem[] filterCatalog(const FontCatalogItem[] items, FontWarehouse wh,
    string category, string query) @safe pure
{
    const q = query.strip.toLower;
    const cat = category.strip.toLower;
    FontCatalogItem[] outList;
    foreach (item; items)
    {
        if (wh == FontWarehouse.localSystem && !item.installed)
            continue;
        if (wh != FontWarehouse.all && wh != FontWarehouse.localSystem && item.warehouse != wh)
            continue;
        if (cat.length && cat != "all" && item.category.toLower != cat)
            continue;
        if (q.length && !item.family.toLower.canFind(q)
            && !item.category.toLower.canFind(q)
            && !warehouseLabel(item.warehouse).toLower.canFind(q))
            continue;
        outList ~= item;
    }
    return outList;
}

/// Detect project tech stack and build self-hosted font installation instructions.
ProjectFontGuide buildProjectFontGuide(string face, string projectPath) @trusted
{
    ProjectFontGuide g;
    const slug = face.toLower.replace(" ", "-");
    const pkgSlug = "@fontsource/" ~ slug;

    const hasPkgJson = projectPath.length && exists(buildPath(projectPath, "package.json"));
    const hasDub = projectPath.length
        && (exists(buildPath(projectPath, "dub.json")) || exists(buildPath(projectPath, "dub.sdl")));
    const hasCargo = projectPath.length && exists(buildPath(projectPath, "Cargo.toml"));

    if (hasDub)
    {
        g.stackLabel = "D / DUB (dew/dui)";
        g.summary = "Bundle the font under assets/fonts/ and register it with dew.backend.font.registerUiFontFamily.";
        g.commands = "# Copy " ~ face ~ ".ttf into:\n" ~ buildPath(projectPath, "assets", "fonts");
        g.snippet = "import dew.backend.font : registerUiFontFamily;\nimport std.file : read;\n\nauto raw = cast(const(ubyte)[]) read(\"assets/fonts/" ~ face.replace(" ", "") ~ ".ttf\");\nregisterUiFontFamily(\"" ~ face ~ "\", raw);";
        return g;
    }
    if (hasPkgJson)
    {
        string pkgText;
        try pkgText = readText(buildPath(projectPath, "package.json")).toLower;
        catch (Exception) {}
        if (pkgText.canFind("astro"))
            g.stackLabel = "Node / Astro";
        else if (pkgText.canFind("next"))
            g.stackLabel = "Node / Next.js";
        else if (pkgText.canFind("solid"))
            g.stackLabel = "Node / Solid";
        else if (pkgText.canFind("react"))
            g.stackLabel = "Node / React";
        else
            g.stackLabel = "Node / Web";
        g.summary = "Self-host with Fontsource or local .woff2 + preload so first paint never blocks on Google Fonts CDN.";
        g.commands = "pnpm add " ~ pkgSlug ~ "\n# or copy .woff2 files into public/fonts/";
        g.snippet = "import \"" ~ pkgSlug ~ "/400.css\";\nimport \"" ~ pkgSlug ~ "/700.css\";\n\nbody {\n  font-family: \"" ~ face ~ "\", system-ui, sans-serif;\n}";
        return g;
    }
    if (hasCargo)
    {
        g.stackLabel = "Rust / Cargo";
        g.summary = "Embed the .ttf/.otf font in assets/fonts/ and register with parley / fontdb / skrifa.";
        g.commands = "# Place " ~ face ~ ".ttf into:\n" ~ buildPath(projectPath, "assets", "fonts");
        g.snippet = "const FONT_BYTES: &[u8] = include_bytes!(\"../assets/fonts/" ~ face.replace(" ", "") ~ ".ttf\");";
        return g;
    }

    g.stackLabel = "Generic Web / Project";
    g.summary = "Copy licensed .woff2 / .ttf font files into assets/fonts/ and reference them locally.";
    g.commands = "# Download and place in:\n" ~ (projectPath.length ? buildPath(projectPath, "assets", "fonts") : "assets/fonts/");
    g.snippet = "@font-face {\n  font-family: \"" ~ face ~ "\";\n  src: url(\"/fonts/" ~ slug ~ ".woff2\") format(\"woff2\");\n  font-display: swap;\n}";
    return g;
}

unittest
{
    auto items = loadMergedCatalog();
    assert(items.length >= curatedCatalog.length);
    auto mono = filterCatalog(items, FontWarehouse.all, "Monospace", "jetbrains");
    assert(mono.length >= 1 && mono[0].family == "JetBrains Mono");
    auto g = buildProjectFontGuide("JetBrains Mono", `Z:\code\github.com\dev-centr\vibrato\app`);
    assert(g.stackLabel == "D / DUB (dew/dui)" || g.stackLabel == "Generic Web / Project");
}
