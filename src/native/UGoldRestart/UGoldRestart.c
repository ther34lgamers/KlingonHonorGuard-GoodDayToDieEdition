/* UGoldRestart: 227's RELAUNCH on Linux (Preferences > Video > Restart, the switch between the classic and the UT style menus).
 *
 * USystem::appRelaunch forks and the engine then replaces itself with a new engine: execl(<engine>, <arguments>), where the arguments
 * take the place of the program's name. So it gets none, neither the ones it was started with nor the ones RELAUNCH names: without -NoForceSDLDrv 227 swaps the software renderer for OpenGL and saves that, and a map or -nosound is lost. The forked copy
 * never ends: it sleeps on, one per restart, after the game has quit.
 *
 * The launcher (UnrealGold.sh) preloads this library. When the engine is about to exec itself it ends instead, with exit code
 * UGOLD_RESTART_CODE, and the forked copy is killed; the launcher starts the game again. Arguments the restart was given (RELAUNCH <arguments>) go
 * into the file UGOLD_RESTART_ARGS names. Without the launcher's variables everything is as 227 does it. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))

static pid_t g_child;                                    /* the last process the engine forked */

EXPORT pid_t fork(void)
{
	static pid_t (*real)(void);
	if (!real) real = (pid_t (*)(void))dlsym(RTLD_NEXT, "fork");
	const pid_t p = real();
	if (p > 0) g_child = p;
	else if (p == 0) g_child = 0;
	return p;
}

/* path is this engine (by name or by file) */
static int is_self(const char* path)
{
	char self[PATH_MAX], target[PATH_MAX]; const ssize_t n = readlink("/proc/self/exe", self, sizeof self - 1);
	if (!path || n <= 0) return 0;
	self[n] = 0;
	if (realpath(path, target) && !strcmp(self, target)) return 1;
	const char *a = strrchr(self, '/'), *b = strrchr(path, '/');
	return !strcmp(a ? a + 1 : self, b ? b + 1 : path);
}

EXPORT int execl(const char* path, const char* arg, ...)
{
	const char* argv[64]; int n = 0; va_list v;
	argv[n++] = arg;
	va_start(v, arg);
	while (n < 63 && (argv[n++] = va_arg(v, const char*))) { }
	va_end(v);
	argv[n < 63 ? n : 63] = NULL;
	const char *code = getenv("UGOLD_RESTART_CODE"), *file = getenv("UGOLD_RESTART_ARGS");
	if (code && *code && is_self(path))
	{
		if (getenv("UGOLD_RESTART_DEBUG")) { dprintf(2, "UGoldRestart: execl(%s", path); for (int i = 0; i < n && argv[i]; i++) dprintf(2, ", \"%s\"", argv[i]); dprintf(2, ") pid %d, forked %d\n", (int)getpid(), (int)g_child); }
		if (file && *file)
		{
			const int fd = open(file, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
			if (fd >= 0)
			{
				for (int i = 0; i < n && argv[i]; i++) { const size_t l = strlen(argv[i]); if (l && write(fd, argv[i], l) < 0) break; if (write(fd, "\n", 1) < 0) break; }
				close(fd);
			}
		}
		if (g_child > 0) { kill(g_child, SIGKILL); waitpid(g_child, NULL, 0); }
		_exit(atoi(code));
	}
	return execv(path, (char* const*)argv);
}
