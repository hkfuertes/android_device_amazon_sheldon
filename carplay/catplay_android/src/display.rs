// MTK AVC advertises 128x128..1920x1080 (axes swappable). YV12 chroma
// rows must be 16-byte aligned without padding in the PowerVR path.
pub fn gpu_compatible(w: u32, h: u32) -> bool {
    (128..=1080).contains(&w.min(h)) && w.max(h) <= 1920 && w % 32 == 0 && h % 2 == 0
}

// Keep roughly 480 dp on the shorter side, like the LG at 800x480/160.
pub fn density(w: u32, h: u32) -> u32 {
    (w.min(h) / 3).clamp(120, 480)
}

pub fn fps(max: Option<u32>) -> u32 {
    max.filter(|&n| n != 0).unwrap_or(30).min(60)
}

#[test]
fn car_profiles() {
    for (w, h, dpi) in [(800, 480, 160), (1024, 600, 200), (1280, 720, 240), (1920, 1080, 360)] {
        assert!(gpu_compatible(w, h));
        assert_eq!(density(w, h), dpi);
    }
    for (w, h) in [(1366, 768), (800, 481), (2560, 1080), (0, 0)] {
        assert!(!gpu_compatible(w, h));
    }
    assert_eq!([None, Some(0), Some(24), Some(60), Some(90)].map(fps), [30, 30, 24, 60, 60]);
}
