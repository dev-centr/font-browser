/**
 * DevCentr Font Browser DUI interface:
 * - Warehouse tabs (All, Installed, Google Fonts, Nerd Fonts, Fontshare)
 * - Category chips (All, UI Sans, Monospace, Serif, Display) + inline SearchField
 * - Live specimen previewer (size, bold toggle, pangram + `0O 1lI 8B` clarity line)
 * - "Install to Machine" action + "Install to Project" stack-tailored guide panel
 * - "Apply to Vibrato UI" and surgical "Apply to Code Block" over `protorpc`
 */
module font_browser.ui;

import dew;
import dui;
import dui.controls.button : StyledButton;
import dui.controls.text : SearchField;
import dui.display.badge : Badge, BadgeVariant;
import dui.display.text : Label;
import dui.layout.stack : Card, Separator;
import dui.icons_lucide;
import dui.theme : ButtonVariant, LabelStyle, ThemeMode;
import dui.theme_paint : hintSurface, SurfaceRole;
import font_browser.rpc;
import font_browser.warehouses;
import std.conv : to;
import std.path : baseName;
import std.string : splitLines, strip;

final class FontBrowserSession
{
    FontCatalogItem[] catalog;
    FontWarehouse activeWarehouse = FontWarehouse.all;
    string activeCategory = "All";
    State!string searchQuery;
    string selectedFamily = "Google Sans";
    float previewSize = 22.0f;
    bool previewBold;
    bool isDark = true;
    bool showInstallGuide;
    State!string statusMessage;

    // Vibrato live IPC context
    VibratoFontClient rpcClient;
    bool vibratoConnected;
    string activeProjectPath;
    string activeProjectName;
    string activeProjectStack;
    // Optional code-block context passed from Vibrato's "Change font…"
    string codeFilePath;
    uint codeLineNumber;
    string codeOldFont;

    DuiApp* app;
    void delegate() @trusted onRequestRedraw;

    this(string endpointUri = defaultVibratoEndpoint) @trusted
    {
        catalog = loadMergedCatalog();
        rpcClient = new VibratoFontClient(endpointUri);
        searchQuery = State!string("");
        statusMessage = State!string("Ready");
        syncVibratoContext();
    }

    void syncVibratoContext() @trusted
    {
        RpcActiveProjectInfo info;
        if (rpcClient !is null && rpcClient.getActiveProject(info))
        {
            vibratoConnected = true;
            if (info.repoPath.length)
                activeProjectPath = info.repoPath;
            activeProjectName = info.projectName.length
                ? info.projectName
                : (info.repoPath.length ? baseName(info.repoPath) : "");
            activeProjectStack = info.detectedStack;
            statusMessage = activeProjectName.length
                ? "Connected to Vibrato · Project: " ~ activeProjectName
                : "Connected to Vibrato";
        }
    }

    FontCatalogItem[] visibleItems() const @safe pure
    {
        return filterCatalog(catalog, activeWarehouse, activeCategory, searchQuery.value);
    }

    FontCatalogItem selectedItem() const @safe pure
    {
        foreach (item; catalog)
            if (item.family == selectedFamily)
                return item;
        return catalog.length ? catalog[0] : FontCatalogItem("Google Sans", "UI Sans", FontWarehouse.googleFonts, "");
    }

    void triggerRedraw() @trusted
    {
        if (app !is null)
            app.requestRebuild();
        if (onRequestRedraw !is null)
            onRequestRedraw();
    }

    void installSelectedToMachine() @trusted
    {
        const item = selectedItem();
        if (item.installed)
        {
            statusMessage = item.family ~ " is already installed on this machine.";
            triggerRedraw();
            return;
        }
        version (Windows)
        {
            if (item.url.length)
            {
                import core.sys.windows.shellapi : ShellExecuteW;
                import core.sys.windows.windows : SW_SHOWNORMAL;
                import std.utf : toUTF16z;
                ShellExecuteW(null, "open"w.ptr, item.url.toUTF16z, null, null, SW_SHOWNORMAL);
                statusMessage = "Opened " ~ warehouseLabel(item.warehouse) ~ " download page for " ~ item.family ~ ".";
            }
            else
            {
                statusMessage = "No warehouse URL configured for " ~ item.family ~ ".";
            }
        }
        else
        {
            statusMessage = "Download " ~ item.family ~ " from " ~ item.url;
        }
        triggerRedraw();
    }

    void applySelectedToVibrato() @trusted
    {
        if (rpcClient is null)
            return;
        auto res = rpcClient.applyUiFont(selectedFamily);
        statusMessage = res.ok
            ? "Applied " ~ selectedFamily ~ " to Vibrato UI"
            : "Vibrato not reachable — " ~ res.message;
        triggerRedraw();
    }

    void applySelectedToCodeBlock() @trusted
    {
        if (rpcClient is null || !codeFilePath.length)
            return;
        RpcEditorFontPatch patch;
        patch.filePath = codeFilePath;
        patch.lineNumber = codeLineNumber;
        patch.oldFont = codeOldFont;
        patch.newFont = selectedFamily;
        auto res = rpcClient.applyFontToEditorSelection(patch);
        statusMessage = res.ok
            ? "Updated font block at line " ~ to!string(codeLineNumber) ~ " -> " ~ selectedFamily
            : "Could not apply code patch: " ~ res.message;
        triggerRedraw();
    }
}

/// Bind FontBrowserSession reactive states to a `DuiApp`.
void bindFontBrowserStates(ref DuiApp app, FontBrowserSession s) @trusted
{
    app.bind(s.searchQuery);
    app.bind(s.statusMessage);
}

/// Build the root DUI widget tree for the standalone Font Browser window.
Widget buildFontBrowserRoot(FontBrowserSession s, ref DuiApp app,
    void delegate(bool dark) @trusted onToggleTheme = null) @trusted
{
    auto items = s.visibleItems();
    const sel = s.selectedItem();

    // --- Header Bar ---
    Widget[] whTabs;
    foreach (wh; [
        FontWarehouse.all,
        FontWarehouse.localSystem,
        FontWarehouse.googleFonts,
        FontWarehouse.nerdFonts,
        FontWarehouse.fontshare,
    ])
    {
        const active = s.activeWarehouse == wh;
        const wCopy = wh;
        whTabs ~= StyledButton(
            warehouseLabel(wh),
            active ? ButtonVariant.accent : ButtonVariant.plain,
            () @trusted {
                s.activeWarehouse = wCopy;
                s.triggerRedraw();
            },
            false,
            active
        );
    }

    Widget[] rightKids;
    if (s.activeProjectName.length)
        rightKids ~= Badge("Project: " ~ s.activeProjectName, BadgeVariant.accent);
    rightKids ~= StyledButton(s.isDark ? "Light" : "Dark", ButtonVariant.secondary, () @trusted {
        s.isDark = !s.isDark;
        if (onToggleTheme !is null)
            onToggleTheme(s.isDark);
        else
            app.theme.setMode(s.isDark ? ThemeMode.dark : ThemeMode.light, 150f);
        s.triggerRedraw();
    });

    auto topBar = hintSurface(
        HStack(
            [
                VectorIcon(lucideType(), 18),
                Label("Font Browser", LabelStyle.title3),
                HStack(whTabs).spacing(4).alignItems(AlignItems.Center),
                Spacer(),
                HStack(rightKids).spacing(8).alignItems(AlignItems.Center),
            ]
        ).spacing(10).paddingXY(16, 10).height(52).alignItems(AlignItems.Center).width(Length.percent(100)),
        SurfaceRole.toolbar
    );

    // --- Left Catalog Column ---
    Widget[] catChips;
    foreach (cat; ["All", "UI Sans", "Monospace", "Serif", "Display"])
    {
        const active = s.activeCategory == cat;
        const cCopy = cat;
        const chipLabel = cat == "Monospace" ? "Mono" : cat;
        catChips ~= StyledButton(
            chipLabel,
            active ? ButtonVariant.secondary : ButtonVariant.plain,
            () @trusted {
                s.activeCategory = cCopy;
                s.triggerRedraw();
            },
            false,
            active
        );
    }

    auto searchBox = SearchField(s.searchQuery, "Find fonts across warehouses…");

    Widget[] listRows;
    foreach (item; items)
    {
        const isSel = item.family == sel.family;
        const fam = item.family;
        auto nameLbl = Text(item.family).fontFamily(item.family).fontSize(14).bold(isSel);
        const metaText = item.category ~ " · " ~ warehouseLabel(item.warehouse)
            ~ (item.installed ? " · Installed" : "");
        auto metaLbl = Label(metaText, LabelStyle.caption);

        auto row = VStack(nameLbl, metaLbl)
            .spacing(2)
            .paddingXY(12, 8)
            .width(Length.percent(100))
            .alignItems(AlignItems.Start)
            .cursor(CursorShape.Pointer)
            .onClick(() @trusted {
                s.selectedFamily = fam;
                s.triggerRedraw();
            });
        listRows ~= hintSurface(row, isSel ? SurfaceRole.listRowSelected : SurfaceRole.listRow, isSel, 6);
    }
    if (!listRows.length)
        listRows ~= Label("No matching fonts found.", LabelStyle.secondary);

    auto catalogList = ScrollView(
        VStack(listRows).spacing(4).paddingXY(2, 2).width(Length.percent(100)).alignItems(AlignItems.Stretch)
    ).flexGrow(1).width(Length.percent(100));

    auto leftCol = hintSurface(
        VStack(
            searchBox,
            HStack(catChips).spacing(2).alignItems(AlignItems.Center),
            Label(to!string(items.length) ~ " fonts", LabelStyle.caption),
            catalogList
        ).spacing(8).padding(14).width(396).height(Length.percent(100)).clipContent(true).alignItems(AlignItems.Stretch),
        SurfaceRole.sidebar
    );

    // --- Right Specimen & Actions Pane ---
    auto famHeader = Text(sel.family).fontFamily(sel.family).fontSize(32).bold(s.previewBold);
    auto famMeta = Label(
        sel.category ~ "  ·  " ~ warehouseLabel(sel.warehouse) ~ "  ·  " ~ sel.license
        ~ (sel.installed ? "  ·  Installed on machine" : "  ·  Available from warehouse"),
        LabelStyle.caption
    );

    Widget[] controls;
    foreach (sz; [14.0f, 18.0f, 22.0f, 30.0f, 40.0f])
    {
        const szCopy = sz;
        controls ~= StyledButton(
            to!string(cast(int) sz) ~ "px",
            s.previewSize == sz ? ButtonVariant.secondary : ButtonVariant.plain,
            () @trusted {
                s.previewSize = szCopy;
                s.triggerRedraw();
            },
            false,
            s.previewSize == sz
        );
    }
    controls ~= StyledButton(
        s.previewBold ? "Bold: On" : "Bold: Off",
        s.previewBold ? ButtonVariant.secondary : ButtonVariant.bordered,
        () @trusted {
            s.previewBold = !s.previewBold;
            s.triggerRedraw();
        },
        false,
        s.previewBold
    );

    auto specimenCard = Card(
        Text("Sphinx of black quartz, judge my vow.").fontFamily(sel.family).fontSize(s.previewSize).bold(s.previewBold),
        Text("ABCDEFGHIJKLMNOPQRSTUVWXYZ  abcdefghijklmnopqrstuvwxyz  0123456789").fontFamily(sel.family).fontSize(15),
        Text("Clarity check:  0O 1lI 8B  {} [] () => !==  -> ::").fontFamily(sel.family).fontSize(15)
    );

    Widget[] actionBtns = [
        StyledButton(
            sel.installed ? "Installed on Machine" : "Install to Machine",
            sel.installed ? ButtonVariant.secondary : ButtonVariant.accent,
            () @trusted { s.installSelectedToMachine(); }
        ),
        StyledButton(
            s.activeProjectName.length ? "Install to Project (" ~ s.activeProjectName ~ ")" : "Install to Project",
            ButtonVariant.bordered,
            () @trusted {
                s.showInstallGuide = !s.showInstallGuide;
                s.triggerRedraw();
            }
        ),
        StyledButton("Apply to Vibrato UI", ButtonVariant.secondary, () @trusted {
            s.applySelectedToVibrato();
        }),
    ];
    if (s.codeFilePath.length)
    {
        actionBtns ~= StyledButton(
            "Apply to Code Block (" ~ baseName(s.codeFilePath) ~ ":" ~ to!string(s.codeLineNumber) ~ ")",
            ButtonVariant.accent,
            () @trusted { s.applySelectedToCodeBlock(); }
        );
    }

    Widget[] rightItems = [
        famHeader,
        famMeta,
        HStack(controls).spacing(6).alignItems(AlignItems.Center),
        specimenCard,
        HStack(actionBtns).spacing(8).alignItems(AlignItems.Center),
    ];

    if (s.showInstallGuide || s.codeFilePath.length)
    {
        const guide = buildProjectFontGuide(sel.family, s.activeProjectPath);
        Widget[] cmdLines;
        foreach (ln; guide.commands.splitLines())
            cmdLines ~= Text(ln).fontFamily("Consolas").fontSize(12);
        Widget[] snipLines;
        foreach (ln; guide.snippet.splitLines())
            snipLines ~= Text(ln.length ? ln : " ").fontFamily("Consolas").fontSize(12);
        rightItems ~= Card(
            Label("Project Install Guide · " ~ guide.stackLabel, LabelStyle.title3),
            Label(guide.summary, LabelStyle.secondary),
            VStack(cmdLines).spacing(3).width(Length.percent(100)).alignItems(AlignItems.Start),
            VStack(snipLines).spacing(3).width(Length.percent(100)).alignItems(AlignItems.Start)
        );
    }

    auto rightPane = ScrollView(
        VStack(rightItems).spacing(12).padding(22).width(Length.percent(100)).alignItems(AlignItems.Stretch)
    ).flexGrow(1).height(Length.percent(100));

    auto statusBar = hintSurface(
        HStack(
            Label(s.statusMessage.value, LabelStyle.caption),
            Spacer(),
            Badge(s.vibratoConnected ? "Vibrato IPC Live" : "Standalone", s.vibratoConnected ? BadgeVariant.accent : BadgeVariant.outline)
        ).paddingXY(14, 5).height(26).alignItems(AlignItems.Center).width(Length.percent(100)),
        SurfaceRole.toolbar
    );

    auto bodyRow = HStack(leftCol, Separator(true), rightPane)
        .spacing(0).flexGrow(1).clipContent(true).width(Length.percent(100)).alignItems(AlignItems.Stretch);

    return VStack(topBar, Separator(), bodyRow, Separator(), statusBar)
        .spacing(0).width(Length.percent(100)).height(Length.percent(100)).alignItems(AlignItems.Stretch);
}
