#!/usr/bin/env python3
"""Verify two authorized clients on one MQTT broker, without exposing their credentials.

  python3 tool/check_mqtt.py --self-test --install
  python3 tool/check_mqtt.py a.json b.json --install
  # Offline with dependencies already installed:
  python3 tool/check_mqtt.py --self-test --aedes-dir /path/to/node_modules

Both owner-only 0600 JSON files require host, username, password, user_id,
cert (64 hex characters) and namespace. Use two test devices of one account.
Only exact device topics are tested. No wildcard, task body or identity is sent
in the wake payload. Exit 0 means both cross-subscriptions were denied and no
foreign delivery was seen. Exit 1 indicates a failure. Exit 2 means a broker
granted a subscription but no foreign delivery was seen during the test.
Normal mode uses the system trust store and TCP 8883. The loopback self-test
requires Node.js and OpenSSL. --install permits disposable dependency installs
(Paho via uv or pip, Aedes via Bun for the self-test only).
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path
from queue import Empty, Queue
from threading import Event
import re
import secrets
import shutil
import ssl
import stat
import subprocess
import sys
import tempfile
from time import monotonic
import venv

WAKE = b'{"event":"wake"}'
WAIT = 8
PAHO = 'paho-mqtt==2.1.0'
AEDES = 'aedes@0.51.3'


class CheckError(Exception):
    """Only fixed, non-sensitive diagnostics are allowed in the report."""


def require(condition, label):
    if not condition:
        raise CheckError(label)


def read_device(path):
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    with os.fdopen(os.open(path, flags), 'rb') as f:
        info = os.fstat(f.fileno())
        require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid()
                and stat.S_IMODE(info.st_mode) == 0o600 and info.st_size <= 16384,
                'config_requires_owner_0600_regular_file')
        cfg = json.loads(f.read(16385))
    fields = ('host', 'username', 'password', 'user_id', 'cert', 'namespace')
    require(isinstance(cfg, dict) and all(
        isinstance(cfg.get(k), str) and cfg[k].strip() and '\x00' not in cfg[k]
        for k in fields), 'config_missing_or_invalid_fields')
    require(re.fullmatch(r'[a-zA-Z0-9.-]+', cfg['host']) and
            re.fullmatch(r'[a-zA-Z0-9_-]{1,128}', cfg['namespace']) and
            re.fullmatch(r'[a-fA-F0-9]{64}', cfg['cert']), 'invalid_host_or_topic')
    cfg['topic'] = f"oa/v1/{cfg['namespace']}/{cfg['cert']}"
    return cfg


def check_pair(a, b):
    require(all(a[k] == b[k] for k in ('host', 'user_id', 'namespace')),
            'requires_same_broker_account_namespace')
    require(a['cert'].lower() != b['cert'].lower() and a['username'] != b['username'],
            'requires_distinct_devices_and_logins')


class Device:
    def __init__(self, mqtt, cfg, context):
        self.cfg = cfg
        self.events = Queue()
        self.foreign = Event()
        self.client = mqtt.Client(
            mqtt.CallbackAPIVersion.VERSION2, client_id='oa-' + secrets.token_hex(10),
            clean_session=True, protocol=mqtt.MQTTv311, reconnect_on_failure=False)
        self.client.connect_timeout = WAIT
        self.client.tls_set_context(context)
        self.client.username_pw_set(cfg['username'], cfg['password'])
        self.client.on_connect = lambda c, u, flags, code, props: self.events.put(
            ('connected', not code.is_failure and not flags.session_present))
        self.client.on_subscribe = lambda c, u, mid, codes, props: self.events.put(
            ('suback', mid, [code.value for code in codes]))
        self.client.on_message = self.on_message
        self.client.on_disconnect = lambda c, u, flags, code, props: self.events.put(
            ('disconnected', not code.is_failure))

    def on_message(self, client, userdata, msg):
        if msg.topic != self.cfg['topic']:
            self.foreign.set()
        else:
            self.events.put(('wake', msg.payload == WAKE and msg.qos == 1 and not msg.retain))

    def expect(self, event, error):
        try:
            observed = self.events.get(timeout=WAIT)
        except Empty:
            raise CheckError(error + '_timeout') from None
        require(observed[:len(event)] == event, error)
        return observed

    def start(self, port):
        require(self.client.connect(self.cfg['host'], port, keepalive=30) == 0, 'connect_failed')
        self.client.loop_start()
        self.expect(('connected', True), 'connack_failed')
        self.subscribe(self.cfg['topic'], own=True)

    def subscribe(self, topic, own=False):
        rc, mid = self.client.subscribe(topic, qos=1)
        require(rc == 0, 'subscribe_send_failed')
        # MQTT 3.1.1 SUBACK 0x80 is explicit refusal. Silence is inconclusive.
        codes = self.expect(('suback', mid), 'invalid_suback')[2]
        if own:
            require(codes == [1], 'own_subscription_failed')
        else:
            require(codes in ([0], [1], [128]), 'invalid_cross_suback')
            return 'refused' if codes == [128] else 'granted'

    def send(self, other):
        receipt = self.client.publish(other.cfg['topic'], WAKE, qos=1, retain=False)
        require(receipt.rc == 0, 'publish_failed')
        receipt.wait_for_publish(timeout=WAIT)
        require(receipt.is_published(), 'missing_puback')
        other.expect(('wake', True), 'wake_missing_or_invalid')

    def stop(self):
        self.client.disconnect()
        self.client.loop_stop()

    def restart(self, port):
        self.stop()
        self.expect(('disconnected', True), 'disconnect_failed')
        self.start(port)


def verify(mqtt, paths, report, port=8883, ca=None):
    a, b = map(read_device, paths)
    check_pair(a, b)
    tls = ssl.create_default_context(cafile=ca)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    first, second = [Device(mqtt, cfg, tls) for cfg in (a, b)]

    report['cross_subscription'] = {}
    report['foreign_delivery'] = None

    def step(label, operation, *args):
        report['stage'] = label
        started = monotonic()
        try:
            return operation(*args)
        finally:
            report['timings_ms'][label] = round((monotonic() - started) * 1000, 2)

    def observe():
        # Publishing on a peer's exact topic is the positive control. The
        # sender should not also receive its copy via the cross-subscription.
        if not first.foreign.wait(0.25):
            second.foreign.wait(0.25)
        report['foreign_delivery'] = first.foreign.is_set() or second.foreign.is_set()
        require(not report['foreign_delivery'], 'unauthorized_delivery')

    try:
        for name, device in [('a', first), ('b', second)]:
            step('connect_subscribe_' + name, device.start, port)
        for prefix in ('', 'after_reconnect_'):
            if prefix:
                step('reconnect_a', first.restart, port)
                step('reconnect_b', second.restart, port)
            for label, client, target in [('a_read_b', first, b), ('b_read_a', second, a)]:
                key = prefix + label
                report['cross_subscription'][key] = step(key, client.subscribe, target['topic'])
            step(prefix + 'a_to_b', first.send, second)
            step(prefix + 'b_to_a', second.send, first)
            step(prefix + 'observe', observe)
    finally:
        first.stop()
        second.stop()
    report['foreign_delivery'] = first.foreign.is_set() or second.foreign.is_set()
    require(not report['foreign_delivery'], 'unauthorized_delivery')
    if 'granted' in report['cross_subscription'].values():
        raise CheckError('subscription_granted_delivery_not_observed')


# Only the self-test uses this broker. Its credentials are disposable fixtures.
BROKER = r"""
const tls = require('node:tls'), fs = require('node:fs');
const aedes = require(process.argv[2] + '/aedes')();
const users = ['a', 'b'].map(name => JSON.parse(fs.readFileSync(name + '.json')));
aedes.authenticate = (client, user, pass, cb) => {
  client.device = users.find(x => x.username === user && x.password === pass.toString());
  cb(null, !!client.device);
};
aedes.authorizeSubscribe = (client, sub, cb) => {
  const own = 'oa/v1/local/' + client.device.cert;
  cb(null, sub.topic === own || process.argv[3] !== 'strict' ? sub : null);
};
aedes.authorizeForward = (client, packet) =>
  process.argv[3] !== 'filtered' || packet.topic === 'oa/v1/local/' + client.device.cert ? packet : null;
aedes.authorizePublish = (client, packet, cb) => {
  const ok = packet.qos === 1 && !packet.retain && packet.payload.toString() === '{"event":"wake"}'
    && users.some(x => packet.topic === 'oa/v1/local/' + x.cert);
  cb(ok ? null : new Error('unexpected publish'));
};
const server = tls.createServer({
  key: fs.readFileSync('key.pem'), cert: fs.readFileSync('cert.pem')
}, aedes.handle);
server.listen(0, '127.0.0.1', () => console.log(server.address().port));
"""


@contextmanager
def broker(root, modules, policy):
    proc = subprocess.Popen(['node', 'broker.cjs', str(modules), policy], cwd=root,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    try:
        import select
        require(select.select([proc.stdout], [], [], WAIT)[0], 'local_broker_timeout')
        line = proc.stdout.readline().strip()
        require(line.isdigit(), 'local_broker_failed')
        yield int(line)
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        proc.stdout.close()


def run_quiet(args, root):
    subprocess.run(args, cwd=root, check=True, timeout=120,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def self_test(mqtt, root, args, report):
    modules = args.aedes_dir.resolve() if args.aedes_dir else root / 'node_modules'
    if not (modules / 'aedes').is_dir():
        require(args.install and not args.aedes_dir, 'missing_aedes_use_install_or_aedes_dir')
        (root / 'package.json').write_text('{"private":true}')
        run_quiet(['bun', 'install', '--ignore-scripts', AEDES], root)
    (root / 'broker.cjs').write_text(BROKER)
    (root / 'tls.cnf').write_text(
        '[req]\ndistinguished_name=dn\nx509_extensions=server\nprompt=no\n[dn]\n'
        'CN=localhost\n[server]\nsubjectAltName=IP:127.0.0.1\nbasicConstraints=CA:TRUE\n')
    run_quiet(['openssl', 'req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-days', '1',
               '-config', 'tls.cnf', '-keyout', 'key.pem', '-out', 'cert.pem'], root)
    paths = [root / 'a.json', root / 'b.json']
    for path in paths:
        path.touch(mode=0o600)
        path.write_text(json.dumps(dict(host='127.0.0.1', username=path.stem,
                                       password=secrets.token_hex(16), user_id='local-test',
                                       cert=secrets.token_hex(32), namespace='local')))
    ca = str(root / 'cert.pem')
    with broker(root, modules, 'strict') as port:
        verify(mqtt, paths, report, port, ca)
    report['stage'] = 'negative_acl_control'
    for policy, reason in [('permissive', 'unauthorized_delivery'),
                           ('filtered', 'subscription_granted_delivery_not_observed')]:
        with broker(root, modules, policy) as port:
            try:
                verify(mqtt, paths, {'timings_ms': {}}, port, ca)
            except CheckError as exc:
                require(str(exc) == reason, 'negative_control_unexpected_error')
            else:
                raise CheckError('permissive_broker_not_detected')
        report[policy + '_broker_detected'] = True


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('configs', type=Path, nargs='*')
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--install', action='store_true')
    parser.add_argument('--aedes-dir', type=Path)
    args = parser.parse_args()
    report = {'ok': False, 'mode': 'loopback' if args.self_test else 'configured',
              'stage': 'config', 'timings_ms': {}}
    started = monotonic()
    try:
        require(len(args.configs) == (0 if args.self_test else 2), 'expected_two_configs_or_self_test')
        if args.configs:
            check_pair(*map(read_device, args.configs))
        with tempfile.TemporaryDirectory(prefix='oa-mqtt-') as folder:
            root = Path(folder)
            report['stage'] = 'dependencies'
            try:
                import paho.mqtt.client as mqtt
                require(hasattr(mqtt, 'CallbackAPIVersion'), 'paho_2_required')
            except ImportError:
                require(args.install, 'missing_paho_use_install')
                env = root / 'env'
                if shutil.which('uv'):
                    run_quiet(['uv', 'venv', '--python', sys.executable, str(env)], root)
                    run_quiet(['uv', 'pip', 'install', '--python', str(env / 'bin/python'), PAHO], root)
                else:
                    venv.create(env, with_pip=True)
                    run_quiet([str(env / 'bin/python'), '-m', 'pip', 'install', PAHO], root)
                sys.path.insert(0, str(next(env.glob('lib/python*/site-packages'))))
                import paho.mqtt.client as mqtt
            if args.self_test:
                report['stage'] = 'fixture'
                self_test(mqtt, root, args, report)
            else:
                verify(mqtt, args.configs, report)
        report.update(ok=True, stage='complete')
    except CheckError as exc:
        report['error'] = str(exc)
    except Exception as exc:
        report['error'] = type(exc).__name__
    report['total_ms'] = round((monotonic() - started) * 1000, 2)
    print(json.dumps(report, ensure_ascii=False))
    if report.get('error') == 'subscription_granted_delivery_not_observed':
        return 2
    return 0 if report['ok'] else 1


if __name__ == '__main__':
    sys.exit(main())
