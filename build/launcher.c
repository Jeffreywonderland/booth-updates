/* booth.app's own program. It is a small Python interpreter (the copy of Python inside booth.app):
 *   booth                -> start booth (runs Resources/bootstrap.py)
 *   booth -m module ...  -> acts as Python (used for booth's background engine)
 * Because booth.app's main program is this file, macOS shows booth's name and icon everywhere. */
#include <Python.h>
#include <limits.h>
#include <libgen.h>
#include <mach-o/dyld.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    char exe[PATH_MAX], real[PATH_MAX], contents[PATH_MAX], buf[PATH_MAX];
    uint32_t size = sizeof(exe);
    if (_NSGetExecutablePath(exe, &size) != 0 || !realpath(exe, real)) return 1;
    char tmp[PATH_MAX];
    strlcpy(buf, real, sizeof(buf));
    strlcpy(tmp, dirname(buf), sizeof(tmp));        /* .../Contents/MacOS */
    strlcpy(buf, tmp, sizeof(buf));
    strlcpy(contents, dirname(buf), sizeof(contents));        /* .../Contents */

    char home[PATH_MAX];
    snprintf(home, sizeof(home), "%s/Resources/python", contents);
    setenv("PYTHONHOME", home, 1);
    setenv("BOOTH_CONTENTS", contents, 1);
    setenv("BOOTH_STANDALONE", "1", 1);
    setenv("PYTHONNOUSERSITE", "1", 1);
    setenv("PYTHONDONTWRITEBYTECODE", "1", 1);
    unsetenv("PYTHONSTARTUP");

    /* "booth -m …" / "booth -c …": behave like Python. Finder's old "-psn_…" argument means "just open". */
    if (argc > 1 && argv[1][0] == '-' && strncmp(argv[1], "-psn", 4) != 0) {
        argv[0] = real;
        return Py_BytesMain(argc, argv);
    }
    char boot[PATH_MAX];
    snprintf(boot, sizeof(boot), "%s/Resources/bootstrap.py", contents);
    char *args[] = {real, "-s", boot, NULL};
    return Py_BytesMain(3, args);
}
