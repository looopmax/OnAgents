//! Windows desktop process for the portable account controller. One local
//! named pipe owns the singleton, one authenticated connection owns a lease.
//! No session tokens, browser URLs or arbitrary paths are accepted here.
mod identity;

use identity::Endpoint;
use onagents_bridge::MAX_COMMAND;
use onagents_mobile::{Error, ForegroundSession};
use std::{io, path::Path, time::Duration};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::windows::named_pipe::NamedPipeServer,
    time::timeout,
};

const HELLO: i32 = i32::from_le_bytes(*b"OAH1");
const IO_LIMIT: Duration = Duration::from_secs(7);
const DETACHED_GRACE: Duration = Duration::from_secs(90);

pub(super) fn run() -> io::Result<()> {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?
        .block_on(serve())
}

async fn serve() -> io::Result<()> {
    let mut server = Endpoint::bind()?;
    let workspace = identity::workspace()?;
    loop {
        // Keep the listener available across a client crash or update. A
        // controller with no remaining owner has no background model jobs.
        let Ok(connected) = timeout(DETACHED_GRACE, server.pipe.connect()).await else {
            return Ok(());
        };
        connected?;
        if server.authenticate().is_ok() {
            // Disconnects after a write have an uncertain outcome. The next
            // connection must use its own SYNC, never replay here.
            let _ = session(&mut server.pipe, &workspace).await;
        }
        let _ = server.pipe.disconnect();
    }
}

async fn session(pipe: &mut NamedPipeServer, path: &Path) -> io::Result<()> {
    let active = match ForegroundSession::enter(path) {
        Ok(active) => active,
        Err(status) => {
            // Let the client consume the failure before disconnecting.
            timeout(IO_LIMIT, pipe.write_i32_le(status as i32)).await??;
            let _ = timeout(IO_LIMIT, pipe.read_u8()).await;
            return Ok(());
        }
    };
    timeout(IO_LIMIT, pipe.write_i32_le(HELLO)).await??;
    loop {
        // While the client is alive, waiting for its first byte is free.
        // Bound the remainder of a partial frame and all writes.
        let mut header = [0; 4];
        header[0] = pipe.read_u8().await?;
        timeout(IO_LIMIT, pipe.read_exact(&mut header[1..])).await??;
        let size = u32::from_le_bytes(header) as usize;
        if size > MAX_COMMAND {
            return Err(io::ErrorKind::InvalidData.into());
        }
        let output: Result<Vec<u8>, Error> = if size == 0 {
            active.restart().map(|()| Vec::new())
        } else {
            let mut bytes = vec![0u8; size];
            timeout(IO_LIMIT, pipe.read_exact(&mut bytes)).await??;
            active.exchange(&bytes)
        };
        timeout(IO_LIMIT, async {
            match output {
                Ok(reply) => {
                    pipe.write_i32_le(reply.len() as i32).await?;
                    pipe.write_all(&reply).await
                }
                Err(status) => pipe.write_i32_le(status as i32).await,
            }
        })
        .await??;
    }
}
