/**
 * Bidirectional Protobuf/gRPC IPC contract between standalone Font Browser and
 * DevCentr Vibrato over `protorpc` (`pipe://devcentr-vibrato-fonts` on Windows,
 * `unix://` on POSIX, `grpc://127.0.0.1:50091` optional, `mem://` in unit tests).
 *
 * Matches `proto/font_browser.proto` field numbers identically.
 */
module font_browser.rpc;

import protorpc;

enum string fontBrowserServiceName = "devcentr.fontbrowser.v1.FontBrowserBridge";
enum string defaultVibratoPipeName = "devcentr-vibrato-fonts";

version (Windows)
    enum string defaultVibratoEndpoint = "pipe://devcentr-vibrato-fonts";
else
    enum string defaultVibratoEndpoint = "unix:///tmp/devcentr-vibrato-fonts.sock";

enum string methodGetActiveProject = "/devcentr.fontbrowser.v1.FontBrowserBridge/GetActiveProject";
enum string methodNotifyProjectChanged = "/devcentr.fontbrowser.v1.FontBrowserBridge/NotifyProjectChanged";
enum string methodApplyUiFont = "/devcentr.fontbrowser.v1.FontBrowserBridge/ApplyUiFont";
enum string methodRequestProjectInstallGuide = "/devcentr.fontbrowser.v1.FontBrowserBridge/RequestProjectInstallGuide";
enum string methodOpenForCodeFontBlock = "/devcentr.fontbrowser.v1.FontBrowserBridge/OpenForCodeFontBlock";
enum string methodApplyFontToEditorSelection = "/devcentr.fontbrowser.v1.FontBrowserBridge/ApplyFontToEditorSelection";

struct RpcEmpty
{
    mixin AssertValidProtoSchema!RpcEmpty;
}

struct RpcAck
{
    @protoField(1) bool ok;
    @protoField(2) string message;
    mixin AssertValidProtoSchema!RpcAck;
}

struct RpcActiveProjectInfo
{
    @protoField(1) string repoPath;
    @protoField(2) string projectName;
    @protoField(3) string detectedStack;
    @protoField(4) bool isDark;
    @protoField(5) float userZoom = 1.0f;
    mixin AssertValidProtoSchema!RpcActiveProjectInfo;
}

struct RpcApplyFontRequest
{
    @protoField(1) string fontFamily;
    mixin AssertValidProtoSchema!RpcApplyFontRequest;
}

struct RpcProjectFontRequest
{
    @protoField(1) string fontFamily;
    @protoField(2) string projectPath;
    mixin AssertValidProtoSchema!RpcProjectFontRequest;
}

struct RpcProjectInstallGuide
{
    @protoField(1) string stackLabel;
    @protoField(2) string summary;
    @protoField(3) string commands;
    @protoField(4) string snippet;
    mixin AssertValidProtoSchema!RpcProjectInstallGuide;
}

struct RpcCodeFontContext
{
    @protoField(1) string projectPath;
    @protoField(2) string filePath;
    @protoField(3) uint lineNumber;
    @protoField(4) string currentFont;
    mixin AssertValidProtoSchema!RpcCodeFontContext;
}

struct RpcEditorFontPatch
{
    @protoField(1) string filePath;
    @protoField(2) uint lineNumber;
    @protoField(3) string oldFont;
    @protoField(4) string newFont;
    mixin AssertValidProtoSchema!RpcEditorFontPatch;
}

struct RpcActionResult
{
    @protoField(1) bool ok;
    @protoField(2) string message;
    mixin AssertValidProtoSchema!RpcActionResult;
}

/// Thin client talking to Vibrato's `FontBrowserBridge` endpoint.
final class VibratoFontClient
{
    string endpointUri;

    this(string endpointUri = defaultVibratoEndpoint) @safe pure nothrow
    {
        this.endpointUri = endpointUri;
    }

    bool getActiveProject(out RpcActiveProjectInfo info) @trusted
    {
        try
        {
            auto t = connect(endpointUri);
            scope (exit) t.close();
            RpcEmpty req;
            auto res = callProto!(RpcEmpty, RpcActiveProjectInfo)(t, methodGetActiveProject, req, info);
            return res.isOk;
        }
        catch (Exception)
        {
            return false;
        }
    }

    RpcActionResult applyUiFont(string fontFamily) @trusted
    {
        try
        {
            auto t = connect(endpointUri);
            scope (exit) t.close();
            RpcApplyFontRequest req;
            req.fontFamily = fontFamily;
            RpcActionResult resp;
            auto res = callProto!(RpcApplyFontRequest, RpcActionResult)(t, methodApplyUiFont, req, resp);
            if (!res.isOk)
                return RpcActionResult(false, res.message.length ? res.message : "Vibrato unreachable");
            return resp;
        }
        catch (Exception ex)
        {
            return RpcActionResult(false, ex.msg);
        }
    }

    RpcActionResult applyFontToEditorSelection(const RpcEditorFontPatch patch) @trusted
    {
        try
        {
            auto t = connect(endpointUri);
            scope (exit) t.close();
            RpcActionResult resp;
            auto res = callProto!(RpcEditorFontPatch, RpcActionResult)(t, methodApplyFontToEditorSelection, patch, resp);
            if (!res.isOk)
                return RpcActionResult(false, res.message.length ? res.message : "Vibrato unreachable");
            return resp;
        }
        catch (Exception ex)
        {
            return RpcActionResult(false, ex.msg);
        }
    }
}

unittest
{
    auto disp = new RpcDispatcher();
    registerProto!(RpcEmpty, RpcActiveProjectInfo)(disp, methodGetActiveProject,
        (const ref RpcEmpty, out RpcActiveProjectInfo resp) @safe {
            resp.repoPath = `Z:\code\github.com\dev-centr\vibrato`;
            resp.projectName = "vibrato";
            resp.detectedStack = "D / DUB";
            resp.isDark = true;
            resp.userZoom = 1.0f;
            return RpcResult.ok();
        });
    registerProto!(RpcApplyFontRequest, RpcActionResult)(disp, methodApplyUiFont,
        (const ref RpcApplyFontRequest req, out RpcActionResult resp) @safe {
            resp.ok = req.fontFamily.length > 0;
            resp.message = "Applied " ~ req.fontFamily;
            return RpcResult.ok();
        });
    registerProto!(RpcEditorFontPatch, RpcActionResult)(disp, methodApplyFontToEditorSelection,
        (const ref RpcEditorFontPatch req, out RpcActionResult resp) @safe {
            resp.ok = true;
            resp.message = req.oldFont ~ " -> " ~ req.newFont;
            return RpcResult.ok();
        });

    registerMemEndpoint("fb-test-bridge", disp);
    scope (exit) unregisterMemEndpoint("fb-test-bridge");

    auto client = new VibratoFontClient("mem://fb-test-bridge");
    RpcActiveProjectInfo info;
    assert(client.getActiveProject(info));
    assert(info.projectName == "vibrato");
    auto r = client.applyUiFont("Inter");
    assert(r.ok && r.message == "Applied Inter");
    auto ep = client.applyFontToEditorSelection(RpcEditorFontPatch("src/app.d", 12, "Google Sans", "Inter"));
    assert(ep.ok && ep.message == "Google Sans -> Inter");
}

version (Windows)
unittest
{
    auto disp = new RpcDispatcher();
    registerProto!(RpcEmpty, RpcActiveProjectInfo)(disp, methodGetActiveProject,
        (const ref RpcEmpty, out RpcActiveProjectInfo resp) @safe {
            resp.projectName = "pipe-test";
            return RpcResult.ok();
        });
    const pipeName = "devcentr-fb-unittest-pipe";
    auto srv = new PipeServer(pipeName, disp);
    srv.startBackground();
    scope (exit) srv.stop();

    import core.thread : Thread;
    import core.time : msecs;
    Thread.sleep(30.msecs);

    auto client = new VibratoFontClient("pipe://" ~ pipeName);
    RpcActiveProjectInfo info;
    assert(client.getActiveProject(info));
    assert(info.projectName == "pipe-test");
}
