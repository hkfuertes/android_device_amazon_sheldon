// MTK AVC advertises 128x128..1920x1080 (axes swappable). YV12 chroma
// rows must be 16-byte aligned without padding in the PowerVR path.
pub fn gpu_compatible(w: u32, h: u32) -> bool {
    (128..=1080).contains(&w.min(h)) && w.max(h) <= 1920 && w % 32 == 0 && h % 2 == 0
}

// Aim for a 12 mm Android 48 dp target. Use the denser axis for panels
// with non-square pixels, keeping at least 384 dp on the shorter side.
pub fn physical_density(w: u32, h: u32, mm_w: u32, mm_h: u32) -> Option<u32> {
    let x = w as f64 * 25.4 / mm_w as f64;
    let y = h as f64 * 25.4 / mm_h as f64;
    let ppi = match (mm_w, mm_h) {
        (0, 0) => return None,
        (_, 0) => x,
        (0, _) => y,
        _ if x.max(y) > 1.15 * x.min(y) => return None,
        _ => x.max(y),
    };
    if !(60.0..=300.0).contains(&ppi) { return None; }
    let dpi = (ppi * 12.0 / 25.4 * 160.0 / 48.0 / 8.0).ceil() as u32 * 8;
    let limit = (w.min(h).saturating_mul(160) / 384).clamp(120, 480);
    Some(dpi.clamp(120, limit))
}

pub fn density(w: u32, h: u32, physical: Option<u32>, uuid: &str, get: impl Fn(&str) -> String) -> u32 {
    // Use only canonical hex in property names, never arbitrary receiver text.
    let id = uuid.replace('-', "").to_ascii_lowercase();
    let read = |key: &str| get(key).parse::<u32>().ok().filter(|v| (72..=640).contains(v));
    if id.len() == 32 && id.bytes().all(|b| b.is_ascii_hexdigit()) {
        if let Some(dpi) = read(&format!("persist.vendor.carplay.dpi.{id}")) { return dpi; }
    }
    read("persist.vendor.carplay.density").or(physical).unwrap_or_else(|| (w.min(h) / 3).clamp(120, 480))
}

pub fn fps(max: Option<u32>) -> u32 {
    max.filter(|&n| n != 0).unwrap_or(30).min(60)
}

#[test]
fn car_profiles() {
    for (w, h, dpi) in [(800, 480, 160), (1024, 600, 200), (1280, 720, 240), (1920, 1080, 360)] {
        assert!(gpu_compatible(w, h));
        assert_eq!(density(w, h, None, "", |_| String::new()), dpi);
    }
    for (w, h) in [(1366, 768), (800, 481), (2560, 1080), (0, 0)] {
        assert!(!gpu_compatible(w, h));
    }
    assert_eq!([None, Some(0), Some(24), Some(60), Some(90)].map(fps), [30, 30, 24, 60, 60]);
}

#[test]
fn physical_profiles() {
    assert_eq!(physical_density(800, 480, 176, 99), Some(200));
    assert_eq!(physical_density(480, 800, 99, 176), Some(200));
    assert_eq!(physical_density(800, 480, 176, 0), Some(184));
    assert_eq!(physical_density(800, 480, 0, 99), Some(200));
    assert_eq!(physical_density(1280, 720, 180, 101), Some(288));
    assert_eq!(physical_density(1280, 720, 220, 124), Some(240));
    assert_eq!(physical_density(800, 480, 120, 72), Some(200));
    for (x, y) in [(0, 0), (1, 1), (99, 176), (800, 480), (u32::MAX, 0)] {
        assert_eq!(physical_density(800, 480, x, y), None);
    }
}

#[test]
fn per_car_override() {
    let uuid = "3785F012-AC40-493D-AB52-F2417E822693";
    let get = |key: &str| match key {
        "persist.vendor.carplay.dpi.3785f012ac40493dab52f2417e822693" => "180".into(),
        "persist.vendor.carplay.density" => "160".into(),
        _ => panic!("unexpected key {key}"),
    };
    assert_eq!(density(800, 480, Some(200), uuid, get), 180);
    assert_eq!(density(800, 480, Some(200), "bad id", get), 160);
    assert_eq!(density(800, 480, Some(200), uuid, |_| "0".into()), 200);
}
