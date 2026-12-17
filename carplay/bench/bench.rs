use async_trait::async_trait;
use catplay_carplay::{
    audio::{AudioPlayer, AudioPlayerBox, AudioSourceBox, AudioStreamBasicDescription},
    carplay_rx::{AirPlayReceiverHandleRef, AirPlayReceiverSink, sink::AirPlayServerShared},
    msg::{
        AudioFormat, AudioFormatStruct, AudioLatency, AudioType, Display, DisplayFeature, HidDevice,
        InfoMessageResponse, PrimaryInputDevice, StreamType,
    },
    rtsp_frame::{RtspError, RtspResult},
    screen::rx::{ScreenReceiverSink, ScreenReceiverSinkBox},
    video::{AvccConfigExtended, EncodedVideoFrame},
};
use catplay_carplay_rx_gadget::CarPlayUsbGadget;
use catplay_hap::HomekitStorageFile;
use catplay_hid::TouchScreenSingleReport;
use catplay_util::{AsyncShutdown, EventReconciler, EventSleeper};
use std::{
    io::BufRead,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tokio::task::JoinHandle;

const DISPLAY: &str = "d1100f50-3f21-4171-92d4-d7e83dfe7d2a";
fn lg_hid(uuid: &str, name: &str, descriptor: &[u8]) -> HidDevice {
    HidDevice {
        display_uuid: DISPLAY.into(),
        hid_country_code: 13,
        hid_descriptor: descriptor.to_vec().into(),
        hid_product_id: 30490,
        hid_vendor_id: 4100,
        name: name.into(),
        uuid: uuid.into(),
    }
}
fn touch() -> HidDevice {
    if std::env::var_os("LG_HID").is_some() {
        return lg_hid("0", "Touch Screen", include_bytes!("lg-hid0.bin"));
    }
    HidDevice {
        display_uuid: DISPLAY.into(),
        hid_country_code: 0,
        hid_descriptor: TouchScreenSingleReport::descriptor(799, 479).to_vec().into(),
        hid_product_id: 30490,
        hid_vendor_id: 4100,
        name: "Touch".into(),
        uuid: "3a95a788-46cd-4d2a-9b91-9493480429de".into(),
    }
}
fn lg(info: &mut InfoMessageResponse) {
    use AudioType::*;
    use StreamType::{AltAudio as A, MainAudio as M};
    info.displays = vec![Display {
        width_pixels: 800,
        height_pixels: 480,
        width_physical: 176,
        height_physical: 99,
        max_fps: Some(60),
        uuid: DISPLAY.into(),
        primary_input_device: Some(PrimaryInputDevice::TouchScreen),
        features: DisplayFeature::LOWFI_TOUCH,
        ..Display::default()
    }];
    if std::env::var_os("LG_STATS").is_some() {
        info.keep_alive_send_stats_as_body = true;
    }
    if std::env::var_os("LG_NIGHT").is_some() {
        info.night_mode = Some(true.into());
    }
    if std::env::var_os("LG_MODES").is_some() {
        use catplay_carplay::modes::{ResourceConstraint, ResourceID, ResourceTransferPriority};
        for r in &mut info.modes.resources {
            if r.resource_id == ResourceID::MainScreen {
                r.transfer_priority = Some(ResourceTransferPriority::UserInitiated);
                r.take_constraint = Some(ResourceConstraint::UserInitiated);
            }
        }
        info.modes.reason_str.clear();
        info.modes.initial_permanent_entity.clear();
        eprintln!("LG modes: {:?}", info.modes.resources);
    }
    info.hid_devices = vec![touch()];
    if std::env::var_os("LG_HID").is_some() {
        info.hid_devices
            .push(lg_hid("1", "Button Device", include_bytes!("lg-hid1.bin")));
        info.hid_devices
            .push(lg_hid("2", "Telephony Device", include_bytes!("lg-hid2.bin")));
        eprintln!("LG HID touch, buttons, telephony");
    }
    info.audio_formats.clear();
    info.audio_latencies.clear();
    // LG /info (November): PCM masks, input and output latencies in us.
    for (s, t, i, o, il, ol) in [
        (M, Compatibility, 16468, 49236, 10125, 30729),
        (A, Compatibility, 0, 32768, 0, 30729),
        (M, Alert, 0, 32768, 0, 30729),
        (M, Default, 16464, 16464, 10125, 30729),
        (M, Media, 0, 32768, 0, 30729),
        (M, Telephony, 84, 84, 30125, 33729),
        (M, SpeechRecognition, 64, 64, 21125, 30729),
        (A, Default, 0, 32768, 0, 30729),
    ] {
        info.audio_formats.push(AudioFormatStruct {
            stream_type: s,
            audio_type: Some(t),
            audio_input_formats: (i != 0).then(|| AudioFormat::from_bits(i).unwrap()),
            audio_output_formats: AudioFormat::from_bits(o),
        });
        info.audio_latencies.push(AudioLatency {
            stream_type: Some(s),
            audio_type: Some(t),
            input_latency_micros: (il != 0).then_some(il),
            output_latency_micros: Some(ol),
            ..AudioLatency::default()
        });
    }
}
use std::{fs::File, io::Write, sync::OnceLock};
static START: OnceLock<Instant> = OnceLock::new();
fn us() -> u128 {
    START.get().unwrap().elapsed().as_micros()
}
struct Video {
    start: Instant,
    last: Instant,
    count: u64,
    bytes: usize,
    keys: u64,
    file: Option<File>,
    pts: Option<File>,
}
impl AsyncShutdown for Video {}
#[async_trait]
impl ScreenReceiverSink for Video {
    async fn init(&mut self) -> RtspResult<()> {
        Ok(())
    }
    async fn set_avcc_config(&mut self, c: AvccConfigExtended) -> RtspResult<()> {
        eprintln!(
            "AVCC {}x{} sps_pps={} hevc={}",
            c.width,
            c.height,
            c.avcc.sps_pps.len(),
            c.hevc
        );
        if let Some(file) = &mut self.file {
            file.write_all(&c.avcc.sps_pps)?;
        }
        Ok(())
    }
    async fn process_frame(&mut self, f: EncodedVideoFrame) -> RtspResult<()> {
        self.count += 1;
        self.bytes += f.data.len();
        self.keys += u64::from(f.is_keyframe == Some(true));
        if std::path::Path::new("private").exists() {
            return Ok(());
        }
        if self.bytes < 64 * 1024 * 1024
            && let (Some(file), Some(pts)) = (&mut self.file, &mut self.pts)
        {
            writeln!(pts, "{} {} {}", us(), self.count, f.data.len())?;
            file.write_all(&f.data)?;
        }
        if self.count == 1 || self.last.elapsed() >= Duration::from_secs(1) {
            eprintln!(
                "VIDEO +{}ms frames={} bytes={} keys={}",
                self.start.elapsed().as_millis(),
                self.count,
                self.bytes,
                self.keys
            );
            self.last = Instant::now();
        }
        Ok(())
    }
}
struct Player {
    samples: usize,
    source: Option<Arc<Mutex<AudioSourceBox<i16>>>>,
    task: Option<JoinHandle<()>>,
}
impl Drop for Player {
    fn drop(&mut self) {
        self.stop(false);
    }
}
impl AudioPlayer for Player {
    type Sample = i16;
    fn init(&mut self, src: AudioSourceBox<i16>) -> RtspResult<()> {
        self.source = Some(Arc::new(Mutex::new(src)));
        Ok(())
    }
    fn start(&mut self) {
        self.stop(false);
        let source = self.source.clone().unwrap();
        let mut buf = vec![0i16; self.samples];
        self.task = Some(tokio::spawn(async move {
            let delay = std::env::var("PREBUFFER_MS")
                .ok()
                .and_then(|v| v.parse::<u64>().ok())
                .unwrap_or(0);
            tokio::time::sleep(Duration::from_millis(delay)).await;
            let mut tick = tokio::time::interval(Duration::from_millis(10));
            let mut peak = 0;
            let mut gaps = 0;
            let mut file = std::env::var_os("BENCH_AV").and_then(|_| File::create_new("test.pcm").ok());
            let mut bytes = Vec::with_capacity(buf.len() * 2);
            for i in 1u64.. {
                tick.tick().await;
                if !source.lock().unwrap().read(&mut buf) {
                    gaps += 1;
                }
                if i <= 5000
                    && let Some(file) = &mut file
                {
                    if i == 1 {
                        eprintln!("PCM start_us={}", us());
                    }
                    bytes.clear();
                    for v in &buf {
                        bytes.extend_from_slice(&v.to_le_bytes());
                    }
                    if let Err(e) = file.write_all(&bytes) {
                        eprintln!("PCM write: {e}");
                        return;
                    }
                }
                peak = peak.max(buf.iter().map(|x| x.unsigned_abs()).max().unwrap_or(0));
                if i % 100 == 0 {
                    eprintln!(
                        "AUDIO samples={} peak={peak} gaps={gaps} {}",
                        i * buf.len() as u64,
                        source.lock().unwrap().stat()
                    );
                    peak = 0;
                    gaps = 0;
                }
            }
        }));
    }
    fn stop(&mut self, _: bool) {
        if let Some(task) = self.task.take() {
            task.abort();
        }
    }
}
type Handle = Arc<Mutex<Option<std::sync::Weak<dyn catplay_carplay::carplay_rx::AirPlayReceiverHandle>>>>;
struct Bench(Handle);
impl EventSleeper for Bench {}
impl EventReconciler for Bench {
    type Error = RtspError;
}
impl AsyncShutdown for Bench {}
#[async_trait]
impl AirPlayReceiverSink for Bench {
    fn init(&mut self, s: AirPlayReceiverHandleRef) -> RtspResult<()> {
        *self.0.lock().unwrap() = Some(Arc::downgrade(&s));
        Ok(())
    }
    async fn on_info(&mut self, info: &mut InfoMessageResponse) {
        lg(info);
        eprintln!("INFO 800x480@60 PCM Touch");
    }
    async fn on_record(&mut self) -> RtspResult<()> {
        use catplay_carplay::msg::{Command, CommandRequestUI};
        eprintln!("RECORD us={}", us());
        if let Some(ms) = std::env::var("REQUEST_UI_MS").ok().and_then(|v| v.parse::<u64>().ok()) {
            let handle = self.0.clone();
            tokio::spawn(async move {
                tokio::time::sleep(Duration::from_millis(ms)).await;
                let Some(session) = handle.lock().unwrap().as_ref().and_then(|w| w.upgrade()) else {
                    return;
                };
                let t = Instant::now();
                eprintln!("UI send us={}", us());
                let reply = match session.send_command(Command::RequestUI(CommandRequestUI { url: None })) {
                    Ok(f) => f.await.map(|r| r.status),
                    Err(e) => Err(e),
                };
                eprintln!(
                    "UI reply us={} delay_ms={} result={reply:?}",
                    us(),
                    t.elapsed().as_millis()
                );
            });
        }
        Ok(())
    }
    async fn open_screen(&mut self, latency: Duration) -> RtspResult<ScreenReceiverSinkBox> {
        eprintln!("SCREEN {latency:?}");
        let save = std::env::var_os("BENCH_AV").is_some();
        Ok(Box::new(Video {
            start: Instant::now(),
            last: Instant::now(),
            count: 0,
            bytes: 0,
            keys: 0,
            file: save.then(|| File::create_new("test.h264").ok()).flatten(),
            pts: save.then(|| File::create_new("test.pts").ok()).flatten(),
        }))
    }
    async fn open_audio(
        &mut self,
        latency: Duration,
        stream: StreamType,
        kind: AudioType,
        format: AudioFormat,
        pcm: AudioStreamBasicDescription,
        duplex: bool,
    ) -> RtspResult<AudioPlayerBox<i16>> {
        eprintln!("AUDIO {stream:?} {kind:?} {format:?} duplex={duplex} {latency:?}");
        Ok(Box::new(Player {
            samples: (pcm.sample_rate * pcm.channels_per_frame / 100) as usize,
            source: None,
            task: None,
        }))
    }
}
#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    catplay_tracing::logger::setup_prod_logger();
    let mut profile = InfoMessageResponse::default();
    lg(&mut profile);
    assert_eq!(profile.audio_formats.len(), 8);
    assert_eq!(
        profile.audio_formats[4].audio_output_formats,
        Some(AudioFormat::PCM_48000_STEREO)
    );
    if std::env::args().nth(1).as_deref() == Some("--check") {
        eprintln!("LG_PROFILE_OK");
        return Ok(());
    }
    START.set(Instant::now()).unwrap();
    let handle: Handle = Arc::default();
    let control = handle.clone();
    std::thread::spawn(move || {
        for line in std::io::stdin().lock().lines().map_while(Result::ok) {
            let Some(s) = control.lock().unwrap().as_ref().and_then(|w| w.upgrade()) else {
                continue;
            };
            if line == "ui" {
                s.request_ui("");
                continue;
            }
            let Ok(a) = line
                .split_whitespace()
                .map(str::parse::<u16>)
                .collect::<Result<Vec<_>, _>>()
            else {
                continue;
            };
            if !matches!(a.len(), 2 | 4) || a.chunks(2).any(|p| p[0] >= 800 || p[1] >= 480) {
                continue;
            }
            let pos = |down, x, y| {
                s.send_hid_report(
                    Instant::now(),
                    &touch(),
                    &TouchScreenSingleReport::new(down, x, y).to_bytes(),
                )
            };
            let (mut x, mut y) = (a[0], a[1]);
            pos(true, x, y);
            if a.len() == 4 {
                for i in 1..=16 {
                    std::thread::sleep(Duration::from_millis(16));
                    x = (a[0] * (16 - i) + a[2] * i) / 16;
                    y = (a[1] * (16 - i) + a[3] * i) / 16;
                    pos(true, x, y);
                }
            } else {
                std::thread::sleep(Duration::from_millis(70));
            }
            pos(false, x, y);
            std::thread::sleep(Duration::from_millis(125));
        }
    });
    let mut rx = CarPlayUsbGadget::new(
        HomekitStorageFile::memory(),
        None,
        AirPlayServerShared::new(),
        Some("3f980000.usb"),
        false,
        "Sheldon Bench",
        move || Bench(handle.clone()),
    );
    let mut last = String::new();
    let start = Instant::now();
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    loop {
        let _ = rx.reconcile().await;
        let state = format!("{:?}", rx.state());
        if state != last {
            eprintln!("RX +{}ms {state}", start.elapsed().as_millis());
            last = state;
        }
        tokio::select! {_=rx.sleep()=>{},_=term.recv()=>break,_=tokio::signal::ctrl_c()=>break}
    }
    rx.shutdown().await;
    Ok(())
}
