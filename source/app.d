/**
 * DevCentr Font Browser — Standalone multi-warehouse font previewer, installer,
 * and bidirectional Protobuf/gRPC companion for DevCentr Vibrato.
 */
module app;

import dew;
import dui;
import dui.theme : ThemeMode;
import font_browser.rpc;
import font_browser.ui;
import font_browser.warehouses;
import std.conv : to;
import std.file : mkdirRecurse;
import std.json : JSONValue;
import std.path : baseName, buildPath;
import std.stdio : stdout, writeln;
import std.string : startsWith, strip;
import dui.cli_launch : CliLaunchSpec;
import dui.window.cli_launch_window : cliLaunchNoticeFlag, runCliWithLaunchWindow;

enum string appVersion = import("VERSION").strip;

private int runCli(string[] args)
{
    version (Windows)
    {
        import font_browser.cli_console : attachParentConsoleForCli;
        attachParentConsoleForCli();
    }

    const wantJson = hasFlag(args, "--json");
    if (hasFlag(args, "--version") || hasFlag(args, "-V"))
    {
        writeln(wantJson ? JSONValue(["version": JSONValue(appVersion)]).toString() : appVersion);
        return 0;
    }

    const cmd = args.length > 1 ? args[1] : "";
    if (cmd == "warehouses")
    {
        string[] list = ["Installed", "Google Fonts", "Nerd Fonts", "Fontshare"];
        if (wantJson)
            writeln(JSONValue(["warehouses": JSONValue(list)]).toString());
        else
            foreach (w; list) writeln(w);
        return 0;
    }
    if (cmd == "installed")
    {
        auto f = listLocalSystemFonts();
        if (wantJson)
            writeln(JSONValue(["count": JSONValue(f.length), "fonts": JSONValue(f)]).toString());
        else
            foreach (name; f) writeln(name);
        return 0;
    }
    if (cmd == "search")
    {
        const q = args.length > 2 && !args[2].startsWith("-") ? args[2] : "";
        auto items = filterCatalog(loadMergedCatalog(), FontWarehouse.all, "All", q);
        if (wantJson)
        {
            JSONValue[] arr;
            foreach (it; items)
            {
                JSONValue o;
                o["family"] = it.family;
                o["category"] = it.category;
                o["warehouse"] = warehouseLabel(it.warehouse);
                o["installed"] = it.installed;
                o["url"] = it.url;
                arr ~= o;
            }
            writeln(JSONValue(["count": JSONValue(arr.length), "results": JSONValue(arr)]).toString());
        }
        else
        {
            foreach (it; items)
                writeln(it.family, " [", it.category, " · ", warehouseLabel(it.warehouse),
                    it.installed ? " · installed" : "", "]");
        }
        return 0;
    }
    if (cmd == "guide")
    {
        const face = args.length > 2 ? args[2] : "Inter";
        const proj = args.length > 3 ? args[3] : "";
        const g = buildProjectFontGuide(face, proj);
        if (wantJson)
        {
            JSONValue o;
            o["stack"] = g.stackLabel;
            o["summary"] = g.summary;
            o["commands"] = g.commands;
            o["snippet"] = g.snippet;
            writeln(o.toString());
        }
        else
        {
            writeln("Stack: ", g.stackLabel);
            writeln(g.summary);
            writeln("\n", g.commands, "\n\n", g.snippet);
        }
        return 0;
    }
    if (cmd == "--help" || cmd == "-h")
    {
        writeln("DevCentr Font Browser ", appVersion);
        writeln("Usage:");
        writeln("  FontBrowser [--project=<path>] [--file=<path> --line=<n> --font=<name>]");
        writeln("  FontBrowser warehouses [--json]");
        writeln("  FontBrowser installed [--json]");
        writeln("  FontBrowser search <query> [--json]");
        writeln("  FontBrowser guide <font-family> [project-path] [--json]");
        writeln("  FontBrowser --self-test | --dump-shots=<dir> | --version");
        return 0;
    }
    return -1; // launch GUI
}

private bool hasFlag(string[] args, string flag) @safe pure nothrow
{
    foreach (a; args[1 .. $])
        if (a == flag)
            return true;
    return false;
}

private string flagValue(string[] args, string prefix) @safe pure nothrow
{
    foreach (a; args[1 .. $])
        if (a.startsWith(prefix))
            return a[prefix.length .. $];
    return "";
}

int main(string[] args)
{
    // The notice relaunches this same binary. Handle that before the GUI path.
    if (args.length > 1 && args[1] == cliLaunchNoticeFlag)
    {
        CliLaunchSpec spec;
        spec.toolName = "Font Browser";
        spec.designatedGuiTitle = "DevCentr Font Browser";
        return runCliWithLaunchWindow(spec, () => 0);
    }

    const isSelfTest = hasFlag(args, "--self-test");
    const dumpDir = flagValue(args, "--dump-shots=");

    if (!isSelfTest && !dumpDir.length)
    {
        const cmd = args.length > 1 ? args[1] : "";
        const cliCommand = cmd == "warehouses" || cmd == "installed" || cmd == "search"
            || cmd == "guide" || cmd == "--help" || cmd == "-h"
            || cmd == "--version" || cmd == "-V" || hasFlag(args, "--version") || hasFlag(args, "-V");
        if (cliCommand)
        {
            CliLaunchSpec spec;
            spec.toolName = "Font Browser";
            spec.designatedGuiTitle = "DevCentr Font Browser";
            return runCliWithLaunchWindow(spec, () {
                const cliRc = runCli(args);
                return cliRc >= 0 ? cliRc : 0;
            });
        }
        const cliRc = runCli(args);
        if (cliRc >= 0)
            return cliRc;
    }

    auto session = new FontBrowserSession(defaultVibratoEndpoint);
    if (const p = flagValue(args, "--project="))
    {
        session.activeProjectPath = p;
        session.activeProjectName = baseName(p);
    }
    if (const f = flagValue(args, "--file="))
        session.codeFilePath = f;
    if (const l = flagValue(args, "--line="))
    {
        try session.codeLineNumber = to!uint(l);
        catch (Exception) {}
    }
    if (const fn = flagValue(args, "--font="))
    {
        session.codeOldFont = fn;
        session.selectedFamily = fn;
    }

    DuiApp duiApp;
    duiApp.theme.reset(ThemeMode.dark);
    bindFontBrowserStates(duiApp, session);
    session.app = &duiApp;

    if (isSelfTest)
    {
        version (Windows)
        {
            import font_browser.cli_console : attachParentConsoleForCli;
            attachParentConsoleForCli();
        }
        duiApp.init((ref UiBuilder ui) @trusted => buildFontBrowserRoot(session, duiApp, null),
            new SoftwareBackend(1120, 720));
        duiApp.dew.resize(1120, 720);
        duiApp.requestRebuild();
        duiApp.frame(0);
        session.showInstallGuide = true;
        session.isDark = false;
        duiApp.theme.reset(ThemeMode.light);
        duiApp.requestRebuild();
        duiApp.frame(0);
        writeln("self-test OK (", session.catalog.length, " fonts)");
        stdout.flush();
        return 0;
    }

    if (dumpDir.length)
    {
        version (FontBrowserHasHost)
        {
            import font_browser.cli_console : attachParentConsoleForCli;
            import font_browser.win32_host : renderOffscreenPng;
            attachParentConsoleForCli();
            mkdirRecurse(dumpDir);

            duiApp.init((ref UiBuilder ui) @trusted => buildFontBrowserRoot(session, duiApp, null));
            session.isDark = true;
            session.showInstallGuide = false;
            duiApp.theme.reset(ThemeMode.dark);
            renderOffscreenPng(duiApp, 1160, 740, buildPath(dumpDir, "font_browser_dark.png"));

            session.isDark = false;
            session.showInstallGuide = true;
            session.selectedFamily = "JetBrains Mono";
            session.activeProjectPath = `Z:\code\github.com\dev-centr\vibrato\app`;
            session.activeProjectName = "vibrato";
            duiApp.theme.reset(ThemeMode.light);
            renderOffscreenPng(duiApp, 1160, 740, buildPath(dumpDir, "font_browser_light_guide.png"));
            writeln("screenshots saved to ", dumpDir);
            stdout.flush();
            return 0;
        }
        else
        {
            writeln("--dump-shots needs the windowed Font Browser build.");
            return 1;
        }
    }

    version (FontBrowserHasHost)
    {
        import font_browser.win32_host : Win32FontHost;
        auto host = new Win32FontHost(&duiApp);
        session.onRequestRedraw = () @trusted { host.invalidate(); };
        auto onToggleTheme = (bool dark) @trusted {
            session.isDark = dark;
            duiApp.theme.setMode(dark ? ThemeMode.dark : ThemeMode.light, 150f);
            host.syncBg(duiApp.theme.current.colors.windowBackground);
            duiApp.requestRebuild();
            host.invalidate();
        };
        duiApp.init((ref UiBuilder ui) @trusted => buildFontBrowserRoot(session, duiApp, onToggleTheme));
        if (!host.create("DevCentr Font Browser", 1160, 740, true))
            return 1;
        return host.runMessageLoop();
    }
    else
    {
        writeln("This build has no window. Use warehouses, search, installed, or guide.");
        return 0;
    }
}
