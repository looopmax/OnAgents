import android.content.Context;
import android.os.Handler;
import dev.looopmax.onagents.HarnessChannel;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.FlutterException;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.StandardMethodCodec;
import java.io.File;
import java.nio.ByteBuffer;
import java.util.Arrays;

// One real MethodChannel per engine. Only the Android event loop and the app
// directory are controlled here. The payloads are raw local.proto v3 messages.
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
        if (outcome == null) Handler.deliver();
        assert expected.equals(outcome) : "Expected " + expected + ", got " + outcome;
    }

    private void expect(byte[] command, String status) throws InterruptedException {
        submit(command);
        receive(status);
    }

    private static void run(File workspace) throws InterruptedException {
        var app = new Context();
        app.directory = new File(workspace, "missing");
        var old = new OwnershipTest();
        var current = new OwnershipTest();
        var next = new OwnershipTest();
        var first = new HarnessChannel(app, old);
        var second = new HarnessChannel(app, current);
        var third = new HarnessChannel(app, next);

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
        // Do not wait for the idle timeout of the Android process worker.
        System.exit(0);
    }
}
