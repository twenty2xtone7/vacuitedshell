//! Framed JSON IPC. 8 hex digits, newline, then that many UTF-8 bytes.
//! Logs never share this stream.

use serde_json::{json, Value};
use std::io::{self, Read, Write};

pub const MAX_FRAME: usize = 8 * 1024 * 1024;

pub fn write_frame(out: &mut impl Write, value: &Value) -> io::Result<()> {
    let body = serde_json::to_vec(value).map_err(io::Error::other)?;
    if body.len() > MAX_FRAME {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "frame too large"));
    }
    write!(out, "{:08x}\n", body.len())?;
    out.write_all(&body)?;
    out.flush()
}

pub fn read_frame(input: &mut impl Read) -> io::Result<Option<Value>> {
    let mut header = [0u8; 9];
    match read_exact_eof(input, &mut header)? {
        None => return Ok(None),
        Some(()) => {}
    }
    if header[8] != b'\n' || !header[..8].iter().all(|b| b.is_ascii_hexdigit()) {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "bad frame header"));
    }
    let hex = std::str::from_utf8(&header[..8]).map_err(|_| {
        io::Error::new(io::ErrorKind::InvalidData, "bad frame length")
    })?;
    let length = usize::from_str_radix(hex, 16).map_err(|_| {
        io::Error::new(io::ErrorKind::InvalidData, "bad frame length")
    })?;
    if length < 2 || length > MAX_FRAME {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "frame length out of range",
        ));
    }
    let mut body = vec![0u8; length];
    input.read_exact(&mut body)?;
    let value = serde_json::from_slice(&body).map_err(|e| {
        io::Error::new(io::ErrorKind::InvalidData, format!("bad json: {e}"))
    })?;
    Ok(Some(value))
}

fn read_exact_eof(input: &mut impl Read, buf: &mut [u8]) -> io::Result<Option<()>> {
    let mut filled = 0;
    while filled < buf.len() {
        match input.read(&mut buf[filled..])? {
            0 if filled == 0 => return Ok(None),
            0 => {
                return Err(io::Error::new(
                    io::ErrorKind::UnexpectedEof,
                    "truncated frame",
                ))
            }
            n => filled += n,
        }
    }
    Ok(Some(()))
}

pub fn request(kind: &str, id: &str, extra: Value) -> Value {
    let mut msg = json!({"v": 1, "type": kind, "id": id});
    if let (Some(obj), Some(more)) = (msg.as_object_mut(), extra.as_object()) {
        for (k, v) in more {
            obj.insert(k.clone(), v.clone());
        }
    }
    msg
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn round_trip() {
        let msg = json!({"v": 1, "type": "ping", "id": "1"});
        let mut buf = Vec::new();
        write_frame(&mut buf, &msg).unwrap();
        let got = read_frame(&mut Cursor::new(buf)).unwrap().unwrap();
        assert_eq!(got["type"], "ping");
        assert_eq!(got["id"], "1");
    }

    #[test]
    fn two_frames_back_to_back() {
        let mut buf = Vec::new();
        write_frame(&mut buf, &json!({"type": "a", "id": "1"})).unwrap();
        write_frame(&mut buf, &json!({"type": "b", "id": "2"})).unwrap();
        let mut cur = Cursor::new(buf);
        assert_eq!(read_frame(&mut cur).unwrap().unwrap()["id"], "1");
        assert_eq!(read_frame(&mut cur).unwrap().unwrap()["id"], "2");
        assert!(read_frame(&mut cur).unwrap().is_none());
    }

    #[test]
    fn rejects_bad_header() {
        let err = read_frame(&mut Cursor::new(b"zzzzzzzz\n{}".to_vec())).unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::InvalidData);
    }
}
