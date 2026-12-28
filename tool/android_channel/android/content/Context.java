package android.content;

import java.io.File;

public class Context {
    public volatile File directory;
    public volatile int opens;

    public File getNoBackupFilesDir() {
        assert Thread.currentThread().getName().equals("OnAgents-Harness");
        opens++;
        return directory;
    }
}
