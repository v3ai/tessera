// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-app-browser: the command the desktop entry runs. It links nothing but libc, so it is
// running a few milliseconds after exec.
//
// The browser itself (tessera-app-browser-engine: Qt, Kit and QtWebEngine, a second or more of
// start-up on a phone) stays alive in the background once started: at idle after boot
// (`--background`) or by the first launch, and after its window is closed. While it lives, this
// launcher only tells it what to do over $XDG_RUNTIME_DIR/tessera-browser.sock and exits:
//
//     show\n            map the window (again)
//     close\n           close the window, keep the engine      (tessera-app-browser --close)
//     quit\n            end the engine                         (tessera-app-browser --quit)
//     open <address>\n  open the address in a new tab (one line per argument), then map
//
// The engine answers "ok\n". When nobody answers (first launch, the engine was killed, mock
// mode and screenshots, TESSERA_BROWSER_KEEPALIVE=0) the launcher becomes the engine with
// execv(), same arguments and environment.
#include <cerrno>
#include <csignal>
#include <climits>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include <poll.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

namespace {

bool envIs(const char *name, const char *value)
{
    const char *v = getenv(name);
    return v && strcmp(v, value) == 0;
}

std::string socketPath()
{
    if (const char *p = getenv("TESSERA_BROWSER_SOCKET"))
        return p;
    const char *run = getenv("XDG_RUNTIME_DIR");
    if (!run || !*run)
        return {};
    return std::string(run) + "/tessera-browser.sock";
}

// Sends `message` and waits for the engine's answer. False: nobody (alive) listens.
bool tell(const std::string &path, const std::string &message)
{
    sockaddr_un addr{};
    if (path.empty() || path.size() >= sizeof(addr.sun_path))
        return false;
    const int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return false;
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path, path.c_str(), path.size() + 1);
    bool ok = connect(fd, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) == 0;
    if (ok) {
        // An engine somebody stopped (SIGSTOP: a shell that freezes background apps, a
        // debugger) still accepts connections but would never answer: let it run.
        ucred peer{};
        socklen_t len = sizeof(peer);
        if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &peer, &len) == 0 && peer.pid > 1)
            kill(peer.pid, SIGCONT);
    }
    size_t sent = 0;
    while (ok && sent < message.size()) {
        const ssize_t n = send(fd, message.data() + sent, message.size() - sent, MSG_NOSIGNAL);
        if (n > 0)
            sent += size_t(n);
        else if (errno != EINTR)
            ok = false;
    }
    if (ok) {
        shutdown(fd, SHUT_WR);
        // A healthy engine answers within a frame; one that does not answer in 3 s is replaced.
        pollfd p{fd, POLLIN, 0};
        char buf[8] = {};
        ok = poll(&p, 1, 3000) == 1 && recv(fd, buf, sizeof(buf) - 1, 0) >= 2 && strncmp(buf, "ok", 2) == 0;
    }
    close(fd);
    return ok;
}

std::string enginePath(const char *argv0)
{
    if (const char *p = getenv("TESSERA_BROWSER_ENGINE"))
        return p;
    char self[PATH_MAX];
    const ssize_t n = readlink("/proc/self/exe", self, sizeof(self) - 1);
    std::string s = n > 0 ? std::string(self, size_t(n)) : std::string(argv0 ? argv0 : "tessera-app-browser");
    return s + "-engine";
}

} // namespace

int main(int argc, char **argv)
{
    // Tests, screenshots and mock runs are their own short-lived processes.
    const bool direct = envIs("TESSERA_MOCK", "1") || getenv("TESSERA_APP_SHOT") || envIs("TESSERA_BROWSER_KEEPALIVE", "0");
    for (int i = 1; i < argc; ++i) {
        const std::string a = argv[i];
        if (a == "--close" || a == "--quit") {
            // Only ever a message: with no engine there is nothing to close.
            tell(socketPath(), a.substr(2) + "\n");
            return 0;
        }
    }
    bool background = false;
    for (int i = 1; i < argc; ++i)
        background = background || strcmp(argv[i], "--background") == 0;
    // Nothing to keep warm in a mock run or when staying alive is turned off.
    if (direct && background)
        return 0;
    if (!direct) {
        std::string message;
        for (int i = 1; i < argc; ++i) {
            const std::string a = argv[i];
            if (!a.empty() && a[0] != '-' && a.find('\n') == std::string::npos) {
                // A relative file name means something only here: send the absolute path.
                char abs[PATH_MAX];
                if (a.find(':') == std::string::npos && access(a.c_str(), R_OK) == 0 && realpath(a.c_str(), abs))
                    message += std::string("open ") + abs + "\n";
                else
                    message += "open " + a + "\n";
            }
        }
        // A second `--background` start has nothing to do when the engine is there already.
        if (message.empty())
            message = background ? "ping\n" : "show\n";
        if (tell(socketPath(), message))
            return 0;
    }
    const std::string engine = enginePath(argc > 0 ? argv[0] : nullptr);
    std::vector<char *> args(argv, argv + argc);
    args.push_back(nullptr);
    execv(engine.c_str(), args.data());
    fprintf(stderr, "tessera-app-browser: cannot start %s: %s\n", engine.c_str(), strerror(errno));
    return 127;
}
