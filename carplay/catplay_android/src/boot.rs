// Pre-encoded, independently decodable frames. Never stretch a splash to a different display.
pub struct Boot {
    pub config: &'static [u8],
    frames: [&'static [u8]; 3],
    next: usize,
}

impl Boot {
    pub fn new(w: u32, h: u32) -> Option<Self> {
        let data: &[u8] = match (w, h) {
            (800, 480) => include_bytes!("../boot/800x480.h264"),
            (1024, 600) => include_bytes!("../boot/1024x600.h264"),
            (1280, 720) => include_bytes!("../boot/1280x720.h264"),
            (1920, 1080) => include_bytes!("../boot/1920x1080.h264"),
            _ => return None,
        };
        let mut keys = data.windows(5).enumerate()
            .filter(|(_, s)| s[..4] == [0, 0, 0, 1] && s[4] & 31 == 5)
            .map(|(i, _)| i);
        let (a, b, c) = (keys.next()?, keys.next()?, keys.next()?);
        Some(Self { config: &data[..a], frames: [&data[a..b], &data[b..c], &data[c..]], next: 0 })
    }

    pub fn frame(&mut self) -> Vec<u8> {
        let frame = self.frames[self.next];
        self.next = (self.next + 1) % self.frames.len();
        frame.to_vec()
    }
}

#[test]
fn splash_loop() {
    for (w, h) in [(800, 480), (1024, 600), (1280, 720), (1920, 1080)] {
        let mut boot = Boot::new(w, h).unwrap();
        assert_eq!(boot.config[4] & 31, 7);
        let first = boot.frame();
        assert_ne!(first, boot.frame());
        assert_ne!(first, boot.frame());
        assert_eq!(first, boot.frame());
    }
    assert!(Boot::new(1366, 768).is_none());
}
