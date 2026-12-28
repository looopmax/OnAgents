package dev.looopmax.onagents;

// App-private IPC. One command at a time on the client queue. Read the
// bounded reply in pieces so even a 1 MiB snapshot fits Binder's shared
// transaction buffer. A read never executes or replays a command.
interface IHarness {
    long attach();
    void detach(long owner);
    int restart(long owner);
    int exchange(long owner, in byte[] command);
    byte[] read(long owner, int offset);
}
