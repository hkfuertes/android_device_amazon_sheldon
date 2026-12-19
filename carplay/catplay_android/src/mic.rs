//! One connection per active AudioFlinger input. No app or network listener.
use std::{io, os::fd::AsRawFd, os::unix::net, sync::Arc};
#[cfg(target_os = "android")]
use std::os::android::net::SocketAddrExt;
#[cfg(target_os = "linux")]
use std::os::linux::net::SocketAddrExt;
use tokio::net::{UnixListener, UnixStream};

pub type Client = Arc<UnixStream>;

pub fn listen() -> io::Result<UnixListener> {
    let addr = net::SocketAddr::from_abstract_name(b"sheldon.carplay.mic")?;
    let listener = net::UnixListener::bind_addr(&addr)?;
    listener.set_nonblocking(true)?;
    UnixListener::from_std(listener)
}

pub fn disconnect(client: &Client) {
    // Wake the session loop even if the PCM thread still holds an Arc.
    unsafe { libc::shutdown(client.as_raw_fd(), libc::SHUT_RDWR) };
}

pub async fn change(listener: &Option<UnixListener>, client: &Option<Client>) -> io::Result<Option<Client>> {
    let Some(listener) = listener else { return std::future::pending().await };
    if let Some(stream) = client {
        loop {
            stream.readable().await?;
            // The input HAL never writes. EOF, data or a reset all end capture.
            match stream.try_read(&mut [0]) {
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => continue,
                _ => return Ok(None),
            }
        }
    }
    loop {
        let (stream, _) = listener.accept().await?;
        // fireos.hardware.audio.service runs as AID_AUDIOSERVER.
        if !matches!(stream.peer_cred(), Ok(cred) if cred.uid() == 1041) {
            continue;
        }
        stream.writable().await?;
        return Ok(Some(Arc::new(stream)));
    }
}
