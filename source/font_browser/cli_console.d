/// Console attach for Font Browser CLI commands.
/// Kept separate from the Win32 GUI host so the console build can print
/// without linking the window host.
module font_browser.cli_console;

version (Windows):

import core.sys.windows.windows;

private extern (Windows) BOOL AttachConsole(DWORD) nothrow @nogc;

/// Attach to the parent console when a CLI command is started from a terminal.
/// Does not allocate a new console.
void attachParentConsoleForCli() @trusted nothrow
{
    enum DWORD ATTACH_PARENT_PROCESS_ = 0xFFFFFFFF;
    AttachConsole(ATTACH_PARENT_PROCESS_);
}
