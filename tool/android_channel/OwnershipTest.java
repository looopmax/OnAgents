import android.content.Context;
import android.os.Handler;
import dev.looopmax.onagents.HarnessChannel;
import dev.looopmax.onagents.HarnessConnection;
import dev.looopmax.onagents.HarnessEndpoint;
import dev.looopmax.onagents.IHarness;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.FlutterException;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.StandardMethodCodec;
import java.io.File;
import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.concurrent.CompletableFuture;

// Use the generated Binder interface locally. The emulator exercises process
// death and serialization with the same APK. Messages are local.proto v3.
public final class OwnershipTest implements BinaryMessenger {
    private static final StandardMethodCodec CODEC = StandardMethodCodec.INSTANCE;
    private static final byte[] SYNC = {8, 3};
    private static final byte[] STOP = {8, 3, 18, 1, 's', 24, 12};
    private BinaryMessageHandler handler;
    private String outcome;
    private byte[] reply;

    @Override public void send(String channel, ByteBuffer message) {
        throw new AssertionError(channel);
    }

    @Override public void send(String channel, ByteBuffer message, BinaryReply callback) {
        throw new AssertionError(channel);
    }

    @Override public void setMessageHandler(String channel, BinaryMessageHandler next) {
        assert channel.equals("dev.looopmax.onagents/harness.v1");
        handler = next;
    }

    private void submit(byte[] command) {
        outcome = null;
        reply = null;
        var method = command == null ? "start" : "exchange";
        var message = CODEC.encodeMethodCall(new MethodCall(method, command));
        handler.onMessage(message.flip(), bytes -> {
            assert outcome == null : "Duplicate reply";
            try {
                reply = (byte[]) CODEC.decodeEnvelope(bytes.flip());
                outcome = "ok";
            } catch (FlutterException error) {
                outcome = error.code;
            }
        });
    }

    private void receive(String expected) throws InterruptedException {
        while (outcome == null) Handler.deliver();
        assert expected.equals(outcome) : "Expected " + expected + ", got " + outcome;
    }

    private void expect(byte[] command, String status) throws InterruptedException {
        submit(command);
        receive(status);
    }

    private static final class Connection implements HarnessConnection {
        CompletableFuture<IHarness> future;
        boolean closed;
        Connection(IHarness endpoint) { future = CompletableFuture.completedFuture(endpoint); }
        @Override public CompletableFuture<IHarness> service() {
            assert !closed;
            return future;
        }
        @Override public void close() { closed = true; }
    }

    private static final class LargeReply extends IHarness.Default {
        final byte[] reply = new byte[1024 * 1024];
        int calls, opens, reads;
        boolean broken;
        LargeReply() {
            for (int i = 0; i < reply.length; i++) reply[i] = (byte) (i % 251);
        }
        @Override public long attach() { opens++; return 1L; }
        @Override public int exchange(long token, byte[] bytes) {
            assert token == 1L;
            calls++;
            return reply.length;
        }
        @Override public byte[] read(long token, int offset) {
            reads++;
            if (broken && offset > 0) return new byte[0];
            return Arrays.copyOfRange(reply, offset, Math.min(offset + 48 * 1024, reply.length));
        }
    }

    private static void replies() throws InterruptedException {
        var engine = new OwnershipTest();
        var first = new LargeReply();
        var connection = new Connection(first);
        var channel = new HarnessChannel(engine, () -> connection);
        channel.enter();
        engine.expect(SYNC, "ok");
        assert Arrays.equals(engine.reply, first.reply) && first.reads == 22;
        first.broken = true;
        engine.expect(SYNC, "internal");
        assert first.calls == 2 : "A lost chunk replayed a command";
        connection.future = new CompletableFuture<>() {
            @Override public IHarness get(long timeout, java.util.concurrent.TimeUnit unit)
                    throws java.util.concurrent.TimeoutException {
                throw new java.util.concurrent.TimeoutException("Slow cold start");
            }
        };
        engine.expect(SYNC, "binding_timeout");
        engine.expect(STOP, "binding_timeout");
        assert first.calls == 2 : "A timeout must not deliver to the previous service";
        var pending = new CompletableFuture<IHarness>();
        connection.future = pending;
        engine.submit(STOP);
        var replacement = new LargeReply();
        connection.future = CompletableFuture.completedFuture(replacement);
        pending.completeExceptionally(new IllegalStateException("Binder died"));
        engine.receive("internal");
        assert replacement.calls == 0 : "Queued STOP migrated to a new service";
        engine.expect(SYNC, "ok");
        assert first.opens == 1 && replacement.opens == 1 && replacement.calls == 1;
        channel.detach();
        while (!connection.closed) Handler.deliver();
        System.out.println("PASS  1 MiB replies, truncated transfer, fresh binding, no replay");
    }

    private static void run(File workspace) throws InterruptedException {
        var app = new Context();
        app.directory = new File(workspace, "missing");
        var old = new OwnershipTest();
        var current = new OwnershipTest();
        var next = new OwnershipTest();
        var service = new HarnessEndpoint(app);
        var first = new HarnessChannel(old, () -> new Connection(service));
        var second = new HarnessChannel(current, () -> new Connection(service));
        var third = new HarnessChannel(next, () -> new Connection(service));

        first.enter();
        old.expect(SYNC, "storage");
        app.directory = workspace;
        int beforeEnter = app.opens;
        second.enter();
        second.enter();
        current.expect(SYNC, "ok");
        assert app.opens == beforeEnter + 1 : "Duplicate enter opened the workspace twice";
        var initial = current.reply;
        assert initial.length > 4 && initial[1] == 3;
        int opens = app.opens;
        old.expect(SYNC, "inactive");
        old.expect(null, "inactive");
        old.expect(STOP, "inactive");
        assert app.opens == opens : "Stale engine tried to open storage";
        first.detach();
        current.expect(SYNC, "ok");
        assert Arrays.equals(current.reply, initial);
        System.out.println("PASS  Failed engine cannot acquire or stop its successor");

        current.submit(SYNC);
        third.enter();
        current.receive("inactive");
        second.leave();
        second.detach();
        next.expect(SYNC, "ok");
        assert Arrays.equals(next.reply, initial);
        System.out.println("PASS  Queued reply expires at ownership handoff");

        next.expect(new byte[0], "invalid");
        next.expect(new byte[65537], "invalid");
        next.expect(STOP, "ok");
        assert Arrays.equals(next.reply, new byte[] {8, 3, 32, 1});
        third.leave();
        third.leave();
        next.expect(null, "inactive");
        third.enter();
        next.expect(SYNC, "stopped");
        next.expect(null, "ok");
        next.expect(SYNC, "ok");
        assert Arrays.equals(next.reply, initial);
        System.out.println("PASS  Explicit user stop survives a visibility change");

        next.submit(SYNC);
        third.detach();
        third.enter();
        Handler.deliver();
        assert next.handler == null && next.outcome == null;
        System.out.println("PASS  Detach unregisters the handler and drops late replies");
    }

    public static void main(String[] args) throws InterruptedException {
        if (!OwnershipTest.class.desiredAssertionStatus()) throw new AssertionError("Use -ea");
        Thread.setDefaultUncaughtExceptionHandler((thread, error) -> {
            error.printStackTrace();
            System.exit(1);
        });
        run(new File(args[0]));
        replies();
        // Do not wait for the idle timeout of the Android process worker.
        System.exit(0);
    }
}
