//! Files for the readers' tests, made here to the formats' specifications:
//! a zip archive, and later the smallest Excel workbook and Word document
//! that are still what they say they are.
//!
//! Everything in them is invented. None is copied from a real file.

use heracles_core::formats::zip::crc32;

/// How one archive is to be written.
#[derive(Clone, Copy, Default)]
pub struct ZipOptions {
    /// Deflate every part. Otherwise parts are stored as they are.
    pub deflate: bool,
    /// Write the 64-bit form: sizes and offsets in an extra field of each
    /// directory entry, and the 64-bit end record with its locator.
    pub zip64: bool,
    /// The general purpose flags of every part. Bit 0 says "encrypted".
    pub flags: u16,
    /// Say every part is packed this way, whatever was done to it.
    pub claimed_method: Option<u16>,
}

fn put16(out: &mut Vec<u8>, value: u16) {
    out.extend_from_slice(&value.to_le_bytes());
}

fn put32(out: &mut Vec<u8>, value: u32) {
    out.extend_from_slice(&value.to_le_bytes());
}

fn put64(out: &mut Vec<u8>, value: u64) {
    out.extend_from_slice(&value.to_le_bytes());
}

pub fn zip_with(parts: &[(&str, &[u8])], options: ZipOptions) -> Vec<u8> {
    let mut out = Vec::new();
    let mut directory = Vec::new();
    for (name, content) in parts {
        let packed = if options.deflate {
            miniz_oxide::deflate::compress_to_vec(content, 6)
        } else {
            content.to_vec()
        };
        let method = options.claimed_method.unwrap_or(if options.deflate { 8 } else { 0 });
        let offset = out.len() as u64;
        let crc = crc32(content);

        put32(&mut out, 0x0403_4b50);
        put16(&mut out, 20);
        put16(&mut out, options.flags);
        put16(&mut out, method);
        put32(&mut out, 0); // time and date
        put32(&mut out, crc);
        put32(&mut out, packed.len() as u32);
        put32(&mut out, content.len() as u32);
        put16(&mut out, name.len() as u16);
        put16(&mut out, 0);
        out.extend_from_slice(name.as_bytes());
        out.extend_from_slice(&packed);

        let mut extra = Vec::new();
        if options.zip64 {
            put16(&mut extra, 0x0001);
            put16(&mut extra, 24);
            put64(&mut extra, content.len() as u64);
            put64(&mut extra, packed.len() as u64);
            put64(&mut extra, offset);
        }
        put32(&mut directory, 0x0201_4b50);
        put16(&mut directory, 45);
        put16(&mut directory, if options.zip64 { 45 } else { 20 });
        put16(&mut directory, options.flags);
        put16(&mut directory, method);
        put32(&mut directory, 0);
        put32(&mut directory, crc);
        put32(&mut directory, if options.zip64 { u32::MAX } else { packed.len() as u32 });
        put32(&mut directory, if options.zip64 { u32::MAX } else { content.len() as u32 });
        put16(&mut directory, name.len() as u16);
        put16(&mut directory, extra.len() as u16);
        put16(&mut directory, 0); // comment
        put16(&mut directory, 0); // disk
        put16(&mut directory, 0); // internal attributes
        put32(&mut directory, 0); // external attributes
        put32(&mut directory, if options.zip64 { u32::MAX } else { offset as u32 });
        directory.extend_from_slice(name.as_bytes());
        directory.extend_from_slice(&extra);
    }

    let directory_offset = out.len() as u64;
    out.extend_from_slice(&directory);
    if options.zip64 {
        let record = out.len() as u64;
        put32(&mut out, 0x0606_4b50);
        put64(&mut out, 44);
        put16(&mut out, 45);
        put16(&mut out, 45);
        put32(&mut out, 0);
        put32(&mut out, 0);
        put64(&mut out, parts.len() as u64);
        put64(&mut out, parts.len() as u64);
        put64(&mut out, directory.len() as u64);
        put64(&mut out, directory_offset);
        put32(&mut out, 0x0706_4b50);
        put32(&mut out, 0);
        put64(&mut out, record);
        put32(&mut out, 1);
    }
    put32(&mut out, 0x0605_4b50);
    put16(&mut out, 0);
    put16(&mut out, 0);
    put16(&mut out, if options.zip64 { u16::MAX } else { parts.len() as u16 });
    put16(&mut out, if options.zip64 { u16::MAX } else { parts.len() as u16 });
    put32(&mut out, if options.zip64 { u32::MAX } else { directory.len() as u32 });
    put32(&mut out, if options.zip64 { u32::MAX } else { directory_offset as u32 });
    put16(&mut out, 0);
    out
}

/// An archive whose parts are stored as they are.
pub fn zip(parts: &[(&str, &[u8])]) -> Vec<u8> {
    zip_with(parts, ZipOptions::default())
}

/// An archive whose parts are deflated, as Word and Excel write them.
pub fn zip_deflated(parts: &[(&str, &[u8])]) -> Vec<u8> {
    zip_with(parts, ZipOptions { deflate: true, ..ZipOptions::default() })
}
