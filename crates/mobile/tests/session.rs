use onagents_mobile::{Error, ForegroundSession};

#[test]
fn an_old_connection_cannot_stop_the_new_foreground_owner() {
    let dir = tempfile::tempdir().unwrap();
    let first = ForegroundSession::enter(dir.path()).unwrap();
    let initial = first.exchange(&[8, 3]).unwrap();
    let second = ForegroundSession::enter(dir.path()).unwrap();
    assert_eq!(first.exchange(&[8, 3]), Err(Error::Inactive));
    assert_eq!(first.restart(), Err(Error::Inactive));
    drop(first);
    assert_eq!(second.exchange(&[8, 3]).unwrap(), initial);
    assert_eq!(second.exchange(&[]), Err(Error::Invalid));
    assert_eq!(second.exchange(&vec![0; 65537]), Err(Error::Invalid));
    assert_eq!(
        second.exchange(&[8, 3, 18, 1, 115, 24, 12]).unwrap(),
        [8, 3, 32, 1]
    );
    drop(second);
    let reopened = ForegroundSession::enter(dir.path()).unwrap();
    assert_eq!(reopened.exchange(&[8, 3]), Err(Error::Stopped));
    reopened.restart().unwrap();
    assert_eq!(reopened.exchange(&[8, 3]).unwrap(), initial);
}
