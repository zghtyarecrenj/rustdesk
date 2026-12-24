//! Bridge to the optional `rustdesk-vdisplay` session daemon, which owns a virtual display that
//! can take any size. On Wayland there is no `xrandr` equivalent RustDesk could call, so while the
//! daemon is running, resolution requests that carry a scale are handed to it instead.
//!
//! A client may send such requests only if the host advertised [`PLATFORM_ADDITION`]. They travel
//! in the ordinary resolution message, with the scale in percent in the upper half of `height`.

use std::{
    env,
    io::{self, BufRead, BufReader, Read, Write},
    os::unix::net::UnixStream,
    path::PathBuf,
    time::Duration,
};

/// Key in `PeerInfo.platform_additions`.
pub const PLATFORM_ADDITION: &str = "dynamic_resolution";

const TIMEOUT: Duration = Duration::from_secs(1);

fn socket_path() -> Option<PathBuf> {
    let dir = env::var_os("XDG_RUNTIME_DIR").filter(|d| !d.is_empty())?;
    Some(PathBuf::from(dir).join("rustdesk-vdisplay/ctl.sock"))
}

fn connect() -> io::Result<UnixStream> {
    let stream = UnixStream::connect(socket_path().ok_or(io::ErrorKind::NotFound)?)?;
    stream.set_read_timeout(Some(TIMEOUT))?;
    stream.set_write_timeout(Some(TIMEOUT))?;
    Ok(stream)
}

/// Whether the daemon is running in this session.
pub fn is_available() -> bool {
    connect().is_ok()
}

/// Splits a request into (width, height, scale percent). `None` for an ordinary resolution.
pub fn decode(width: i32, height: i32) -> Option<(i32, i32, i32)> {
    let (h, percent) = (height & 0xffff, height >> 16);
    (width > 0 && h > 0 && (50..=500).contains(&percent)).then_some((width, h, percent))
}

/// Asks the daemon for a display of this size. It debounces and applies it on its own time.
pub fn request(width: i32, height: i32, percent: i32) -> io::Result<()> {
    let mut stream = connect()?;
    let scale = percent as f64 / 100.0;
    writeln!(
        stream,
        r#"{{"width": {width}, "height": {height}, "scale": {scale}}}"#
    )?;
    let mut reply = String::new();
    BufReader::new(stream.take(4096)).read_line(&mut reply)?;
    if reply.contains(r#""ok": true"#) {
        Ok(())
    } else {
        Err(io::Error::new(io::ErrorKind::Other, reply))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ordinary_resolutions_are_not_ours() {
        assert_eq!(decode(1920, 1080), None);
        assert_eq!(decode(0, 0), None);
        assert_eq!(decode(-1, -1), None);
        assert_eq!(decode(1920, 150 << 16), None);
        assert_eq!(decode(1920, 1080 | 501 << 16), None);
    }

    #[test]
    fn scaled_requests_round_trip() {
        for percent in [50, 100, 125, 200, 500] {
            assert_eq!(
                decode(2560, 1572 | percent << 16),
                Some((2560, 1572, percent))
            );
        }
    }
}
