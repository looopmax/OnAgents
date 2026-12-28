package android.os;

import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;

// Hold replies until the test explicitly pumps the next main-thread callback.
public class Handler {
    private static final BlockingQueue<Runnable> callbacks = new LinkedBlockingQueue<>();

    public Handler(Looper looper) {}

    public boolean post(Runnable callback) {
        return callbacks.offer(callback);
    }

    public static void deliver() throws InterruptedException {
        var callback = callbacks.poll(10, TimeUnit.SECONDS);
        if (callback == null) throw new AssertionError("Missing channel reply");
        callback.run();
    }
}
