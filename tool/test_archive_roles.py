"""Exercise account archive authorization inside the shared disposable PostgreSQL."""
import uuid

def check_archive_roles(c, owner, other):
    certs = ["5"*64, "6"*64]
    devices = [str(uuid.uuid4()),str(uuid.uuid4())]
    sessions = [str(uuid.uuid4()),str(uuid.uuid4())]
    archive, checksum, proof, fresh, wrapped = "a"*32,"b"*64,"c"*64,"d"*64,"e"*120
    def call(actor, sid, sql, ok=True):
        r=c.as_role("authenticated",actor,sql,expect_ok=False,claims={"session_id":sid})
        assert (r.returncode==0)==ok, "unexpected PostgreSQL archive authorization result"
        return r.stdout.strip()
    def grant(which,action,code,wrap="",new="",retire=False,aid=archive):
        return ("select public.onagents_backup_access('%s','%s','%s','%s','%s','%s','%s',%s);" %
                (devices[which],aid,action,checksum,code,wrap,new,str(retire).lower()))
    def enroll(i, sid, dev=None, ok=True):
        return call(owner,sid,"insert into public.devices(id,name,platform,cert_sha256) values('%s','archive','macOS','%s');" %
                    (dev or devices[i],certs[i]),ok)
    for i in range(2): enroll(i,sessions[i])
    call(owner,sessions[0],grant(0,"create",proof,wrapped))
    call(other,str(uuid.uuid4()),grant(1,"read",proof),ok=False)
    call(owner,sessions[1],grant(1,"read",fresh),ok=False)
    call(owner,sessions[1],"select wrapped from onagents_backup_private.grants;",ok=False)
    assert wrapped in call(owner,sessions[1],grant(1,"read",proof))
    # Claiming another enrolled device UUID cannot authorize retiring its login.
    fake_archive = "f"*32
    call(owner,sessions[1],grant(0,"create",proof,wrapped,aid=fake_archive))
    call(owner,str(uuid.uuid4()),grant(1,"rotate",proof,wrapped,fresh,True,fake_archive),ok=False)
    call(owner,sessions[1],grant(1,"rotate",proof,wrapped,fresh,True))
    call(owner,sessions[1],grant(1,"read",proof),ok=False)
    assert wrapped in call(owner,sessions[1],grant(1,"read",fresh))
    # Refreshing a JWT with the same session ID, or claiming an active device,
    # cannot revive the original login's account data or backup operations.
    assert call(owner,sessions[0],"select public.onagents_backup_session_active();")=="f"
    assert call(owner,sessions[0],"select count(*) from public.devices;")=="0"
    call(owner,sessions[0],grant(1,"read",fresh),ok=False)
    call(owner,sessions[0],grant(1,"create",proof,wrapped,aid="1"*32),ok=False)
    call(owner,sessions[0],"select public.onagents_task_copies('%s',null);"%devices[1],ok=False)
    c.psql("delete from public.devices where id='%s';"%devices[0])
    enroll(0,str(uuid.uuid4()),dev=str(uuid.uuid4()),ok=False)
    print("PASS: archive RLS denies wrong account, old code, retired login, mismatched enrollment, direct key reads and retired certificate re-registration")
