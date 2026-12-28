package android.content;

import java.io.File;

public class Context {
    public volatile File directory;
    public volatile int opens;

    public File getNoBackupFilesDir() {
        // JVM tests dispatch Binder inline on the client IPC worker.
        assert Thread.currentThread().getName().equals("OnAgents-IPC");
        opens++;
        return directory;
    }
}
