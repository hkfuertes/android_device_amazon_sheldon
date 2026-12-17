# Diario — CarPlay como display (rama `lineage-20.0-carplay`)

**Rebuilding the physical test bench?** Start with the [Pi 3A+ setup guide](bench/README.md) or the [repository skill](../.agents/skills/sheldon-carplay-bench/SKILL.md). The entries below describe past experiments, not installation instructions.

Objetivo: el Fire TV Stick (sheldon, LOS 20, kernel 4.4.302 arm32) se presenta al coche como
iPhone por USB (g_iphone) y emite la pantalla de Android (H.264), recibe touch y audio en
ambos sentidos vía el lado TX de catplay. Sin MFi local: el coche se autentica, nosotros no.

Referencias:
- catplay upstream: https://github.com/catplay-labs/catplay @ `bc6edae` (mismo pin que catplay-buildroot)
- catplay-buildroot rama `sheldon` (Linux 7.2, NO sirve para Android: solo como referencia de parches)
- Kernel Android: `/mnt/DATA/los20/kernel/amazon/mt8695` (4.4.302, ARM32, GCC 4.9)

## Fases
1. g_iphone como módulo externo para 4.4 + role switch sobre mtu3 → Mac ve `05ac:12a8`
2. Binario catplay TX para armv7 Android con frame fijo → prueba en coche (role switch + sesión)
3. Video: espejo display 0 (helper nativo tipo screenrecord, sin límite 180 s, encoder MTK AVC)
4. Touch: HidSendReport del coche → uinput
5. Audio: 5a salida Android → coche (remote submix); 5b micro coche → Android

## Hechos verificados (no repetir)
- Kernel: `CONFIG_MODULES=y`, `MODULE_UNLOAD=y`, `MODVERSIONS=y` → g_iphone como .ko sin tocar kernel (en principio).
- `CONFIG_USB_MTU3=y`, `MTU3_DUAL_ROLE=y`, `XHCI_MTK=y`; mtu3 tiene `ssusb_mode_manual_switch()` / `ssusb_set_force_mode()` (fuerza por registro, no depende de VBUS).
- NCM: tras role switch el coche presenta NCM y nosotros somos host → basta `CONFIG_USB_NET_CDC_NCM=y` (ya está). `CONFIG_USB_CONFIGFS_NCM` NO hace falta.
- `CONFIG_INPUT_UINPUT=y`, `CONFIG_IPV6=y`. SELinux permissive (cmdline).
- Encoder HW: `OMX.MTK.VIDEO.ENCODER.AVC`. `screenrecord` limita a 180 s.
- `dumpsys SurfaceFlinger --display-id` → `Display 0 (HWC display 0)` (pendiente: ¿con o sin HDMI?).
- Módulos externos: Lineage `TARGET_KERNEL_EXT_MODULES` (vendor/lineage/build/tasks/kernel.mk).

## Log
- 2026-10-31 21:2x — Rama creada desde `lineage-20.0` (post-merge PR #1).
- g_iphone copiado de catplay `bc6edae` a `carplay/g_iphone/` + parches 0001–0003 de
  catplay-buildroot (`buildroot/external/package/g_iphone/`) aplicados con `patch -p4`. Commit "vendor" sin cambios propios.
- 22:2x — **Backport g_iphone a 4.4 COMPILA** (5 .ko, vermagic `4.4.302+ SMP preempt mod_unload modversions ARMv7` = ROM).
  Build manual: `/mnt/DATA/los-build/gi-build.sh` (docker los20-builder) → `/mnt/DATA/los-build/gi-out/*.ko`.
  Cambios (todos marcados `catplay/4.4` o en `compat/`):
  - `compat/compat.h` (force-include solo si `VERSION=4`, ver Makefile) + `compat/include/` (cabeceras stub):
    `__poll_t/EPOLL*`, `struct_size`, `ida_alloc/free`, `class_create(name)`, `file_open_root(path)`,
    `usb_assign_descriptors` 5→4 args, `get_unaligned_le24`, `CLASS_ATTR_WO`, `class_find_device_by_name`,
    `disable_work*`→`cancel_*_sync`, `device_driver_attach`→`device_attach` (ponytail: solo vale si el driver
    deseado hace match por id_table), includes de net/usbnet.
  - **libcomposite**: sustituida la copia moderna (6.x, SSP/LPM/WebUSB) por la `composite.{c,h}` del kernel 4.4 +
    re-aplicadas las modificaciones de catplay (diff por tokens vs v6.15): sin EXPORT_SYMBOL, `c2a_usb_composite_probe`,
    bcdDevice 0x1602, sin selfpowered, `os_desc_req=NULL`, `udc_name` (ignorado en 4.4: 1 UDC).
    + backport de `config_ep_by_speed_and_alt` (FS/HS) + **ruta config0 de `req_match`** (3 args) para que el
    `0x51` llegue a f_iphone antes de SET_CONFIGURATION (crítico para el role switch).
  - gnu89: 4 `for (int i...)` reescritos (NO usar `-std=gnu11`: rompe inicializadores de spinlock/mutex en 4.4).
  - `iphone_dev.c`: `disable_work(&role_switch_work.work)` → `disable_delayed_work(&role_switch_work)`.
  - **Role switch**: `iphone_rs.c` en <4.19 escribe `host`/`device` en `/sys/kernel/debug/usb/<udc>/mode`
    (mtu3 con `enable-manual-drd` en sheldon.dts → `ssusb_mode_manual_switch`, fuerza IDDIG por registro y
    activa el regulador vbus (GPIO, mismo caso que cable Y)). **Requiere debugfs montado.**
- Integración: `BoardConfig.mk` → `TARGET_KERNEL_EXT_MODULES := g_iphone:kbuild` (solo `lineage_sheldon_tab`).
  Ojo: Lineage solo construye módulos externos si la .config tiene algún `=m` (hay 3: ok).

### Pendiente / NO hecho
- No probado en hardware. Comprobar en el stick: `ls /sys/class/udc`, `ls /sys/kernel/debug/usb/` (¿montado?).
- Carga de módulos al arranque: NO (de momento insmod manual; orden: iap2_char, iap2_usb_bulk, iap2_scan, iap2_hid, g_iphone).
- El UDC lo tiene el gadget configfs de Android (adb). Para g_iphone hay que soltarlo → se pierde adb USB (usar adb WiFi).
- 22:3x — Integrado en el build: `m bootimage` construye e instala los 5 .ko en `vendor/lib/modules` con
  `modules.dep` correcto (g_iphone → iap2_hid, iap2_scan, iap2_usb_bulk, iap2_char). Makefile: `GI_DIR` absoluto
  (kbuild 4.4 compila desde O= y `$(src)` es relativo al kernel).
  Símbolos: todos resueltos contra `Module.symvers` (el kernel Amazon ya trae `sysfs_emit`). Script: `/mnt/DATA/los-build/gi-syms.sh`.

### Fase 1 — prueba en banco (sin reflashear: el kernel no cambió)
```
adb tcpip 5555 && adb connect <ip>:5555          # al soltar el UDC se pierde adb USB
adb root && adb push /mnt/DATA/los-build/gi-out/*.ko /data/local/tmp/
adb shell
  mount -t debugfs none /sys/kernel/debug 2>/dev/null; ls /sys/class/udc; ls /sys/kernel/debug/usb
  cd /data/local/tmp && for m in iap2_char iap2_usb_bulk iap2_scan iap2_hid g_iphone; do insmod $m.ko; done
  echo -n "" > /config/usb_gadget/g1/UDC          # suelta el UDC del gadget Android (adb USB)
  echo default > /sys/class/iphone/create
  cat /sys/class/udc/* ; echo <UDC> > /sys/class/iphone/default/udc
  echo 1 > /sys/class/iphone/default/bind; cat /sys/class/iphone/default/status; dmesg | grep -i iphone
```
Éxito = el host (Mac/PC) ve `05ac:12a8` "iPhone" con 4 configuraciones (`lsusb -v` / `ioreg -p IOUSB`).
Role switch: solo lo prueba un coche real (0x51); en banco se puede forzar `echo host > /sys/kernel/debug/usb/<udc>/mode`.

### Notas para fase 2 (userspace catplay)
- `GadgetHelper::change_usb_otg_role/get_usb_otg_role` usan `/sys/class/usb_role` → en 4.4 devolverá "auto-managed"
  (no existe): OK porque el role switch lo hace el kernel (iphone_rs). Revisar `get_usb_otg_role` si algo depende de él.
- `cleanup_once()` = `usb_gadget::unbind_all/remove_all` → desmonta TAMBIÉN el gadget configfs de Android (adb). Asumido en modo coche.

## 2026-10-31 noche — Fase 2-5 (todo de golpe, se prueba con la build final)
Arquitectura final (más simple que el plan original):
- **Daemon `catplay_android`** (Rust, `carplay/catplay_android/src/main.rs`, ~350 líneas): miembro del workspace catplay
  @bc6edae, binario **estático armv7 musl** (no NDK) → `carplay/prebuilt/catplay_android` → `/system/bin`.
  Build: `docker build -t catplay-builder carplay/catplay_android` (musl-cross-make + rustup + libusb) y
  `docker run --rm -v /mnt/DATA:/mnt/DATA -v /mnt/DATA/los-build/cargo:/cargo catplay-builder carplay/build-daemon.sh`.
  Gotchas: catplay_hap necesita OpenSSL → `openssl/vendored`; catplay_audio fuerza opus dinámico y el build.rs de
  libopus_sys mira `cfg!(musl)` del HOST → `LIBOPUS_STATIC=1`.
- **Vídeo + audio Android→coche: scrcpy-server 5.0.1** (Apache-2.0, `prebuilt/scrcpy-server.jar` → `/system/etc/carplay/`),
  lanzado por el daemon como uid shell (setgroups/setgid/setuid en pre_exec) vía app_process: espejo SurfaceFlinger →
  MediaCodec HW H.264 (IDR cada 1 s) + REMOTE_SUBMIX PCM 48k estéreo. Sockets abstractos `scrcpy_0ca7f00d`.
  Antes: `wm size <ancho coche>x<alto coche>`, `svc power stayon true`, WAKEUP. Al terminar: `wm size reset`.
- **Touch/mando/botones del coche → `/dev/uhid`** con el descriptor HID del propio coche (CONFIG_UHID=y, hid-generic).
  VID:PID fijo 1209:ca7a + `/vendor/usr/idc/Vendor_1209_Product_ca7a.idc` (touch.deviceType = touchScreen).
- Protocolo: record → take screen+mainAudio (UserInitiated) → modesChanged → audio SETUP (MainAudio/Media PCM_48000_STEREO,
  abierto toda la sesión) → screen SETUP; ChangeModes del coche → process_request_to_response + modesChanged; si el coche
  quita la pantalla → TEARDOWN; RequestUI → retomar. ForceKeyFrame → descartar hasta el próximo IDR (≤1 s).
- **Arranque**: `carplay.rc` (system/etc/init), off por defecto: `setprop persist.vendor.carplay.enable 1` → insmod de los
  5 .ko, mount debugfs, IPv6 on, `start vendor.catplay` (logwrapper, seclabel su). Daemon libera el UDC de g1 (adb USB fuera).
  `=0` → para, quita g_iphone y devuelve el UDC a g1.
- g_iphone: `iphone_rs` trata `-EINVAL` de mtu3 debugfs ("duplicated setting") como "ya está en ese rol".
- Smoke test: binario arranca en un Android armv7 real (Echo radar, como shell): logger OK, reintenta gadget cada 1 s.
- **Build final OK** (BUILD-EXIT 0): zip `lineage-20.0-20261031-UNOFFICIAL-sheldon_tab.zip` sha256 `0ad8b649bf56294b0f8c918da494f822452d095d58d34b7f267026c0e53b93eb`.
  Verificado en target_files: catplay_android (= prebuilt), carplay.rc, scrcpy jar, idc, 5 .ko en vendor/lib/modules.

### NO hecho / riesgos conocidos
- **Mic coche→Android** (Siri/llamadas): no. Necesita mic virtual en el HAL de audio.
- Multitouch: sin CONFIG_HID_MULTITOUCH, solo 1 dedo fiable.
- Display sin HDMI conectado: no verificado que SurfaceFlinger siga componiendo (dumpsys dio display 0 presente).
- Rol host: mtu3 enciende su regulador VBUS a la vez que el coche da VBUS (igual que el modo cable-Y de Amazon).
- Codec H.264 del encoder MTK (perfil por defecto); si el coche no decodifica, probar `video_codec_options=profile:int=8`.
- mDNS 5353 puede chocar con mdnsd de Android si está activo.
- catplay no tiene LICENSE en el repo: el binario lo incluye; uso personal.

## 2026-10-31/11-01 noche — piezas restantes (solo compilado, SIN probar en hardware)
- **hid-multitouch.ko** (fuente 4.4 sin cambios, `carplay/hid_multitouch/`): las pantallas de coche con Contact ID
  caen en HID_GROUP_MULTITOUCH y hid-generic no las coge; sin este módulo no habría touch. Se carga en carplay.rc.
- **Selftest sin coche**: `adb shell su -c "catplay_android --selftest 800x480"` (o como shell). Crea un touch uhid,
  arranca scrcpy al tamaño dado, comprueba SPS/PPS + IDR + paquetes de audio. No toca USB.
- **Encoder**: espera 5 s al SPS/PPS del encoder por defecto (MTK OMX); si no llega, reintenta con
  `c2.android.avc.encoder` (software). Forzar: `setprop persist.vendor.carplay.encoder <nombre>`.
  Otros knobs: `persist.vendor.carplay.bitrate` (8000000), `persist.vendor.carplay.codec_options`
  (`i-frame-interval:float=1`; añadir `,profile:int=1` = Baseline si el coche no decodifica).
- scrcpy con `cleanup=false` (su helper de cleanup borra /data/local/tmp/scrcpy-server.jar).
- **Comandos del coche**: SetNightMode → `cmd uimode night yes|no` (y al inicio según info del coche);
  Duck/Unduck → ganancia en el PCM (sin rampa); botón de voz (RequestSiri ButtonUp) → KEYCODE_VOICE_ASSIST.
- **Mic coche → Android** (`carplay/mic/`, `CarplayMic.jar` en /system/framework): app_process como shell
  (tiene MODIFY_AUDIO_ROUTING) registra un AudioPolicy loopback (patrón "injection" de CTS, HAL r_submix) que captura
  todo AudioRecord con fuente MIC/DEFAULT/VOICE_*/CAMCORDER y le inyecta el PCM del coche (stdin, s16le 24k mono).
  Avisa por stdout `REC 1/0` cuando una app graba → el daemon cambia MainAudio de Media 48k estéreo a
  **Telephony 24k mono dúplex** (salida Android remuestreada 48k st → 24k mono) y vuelve al soltar.
  Riesgo: no sé si el coche acepta Telephony sin declarar appState phoneCall en modes.

- **Build final OK** (BUILD-EXIT 0): `lineage-20.0-20261031-UNOFFICIAL-sheldon_tab.zip` sha256
  `fcdd2fd09386fcc3f09f24936d8139af4b078f3704bade9b3cc4c32383e6af6d`. En target_files: catplay_android, CarplayMic.jar,
  carplay.rc, scrcpy jar, idc y 6 .ko (5 g_iphone + hid-multitouch). Nota: el Makefile del módulo externo debe llamarse
  `Makefile` (modpost de 4.4 no lee `Kbuild`).

### Prueba sugerida (otro día, en el sheldon)
1. `adb shell catplay_android --selftest 800x480` → debe acabar en `selftest: PASS` (dice qué encoder vale).
2. `adb tcpip 5555; adb connect <ip>; adb shell setprop persist.vendor.carplay.enable 1`, enchufar al coche,
   `adb logcat -s catplay_android`.

## 2026-11-01 — primera prueba en el sheldon (sin coche), ROM sha256 d1cf3834…
Todo OK con `carplay-check.sh` (en /mnt/DATA/los-build, fuera de git por la clave WiFi):
- UDC `11271000.usb`, ruta de cambio de rol `/sys/kernel/debug/usb/11271000.usb/mode` existe (mtu3 manual drd).
- Selftest PASS con el **encoder HW MTK** (`OMX.MTK.VIDEO.ENCODER.AVC`, SPS 67 42 00 29 = Baseline 4.1); audio llega.
- `persist.vendor.carplay.enable=1`: 6 módulos cargados, g_iphone bind con 4 configs, pullup D+, el daemon llega a
  `WaitingForUsbAccessory` → `ReceivedEnable`. El PC (tollan) como host lo enumeró como iPhone (config #1 PTP) y le
  mandó la petición Apple de carga 0x40/0x40 (2900 mA) → **el gadget se ve como iPhone desde un host real**.
- `=0`: g1 recupera el UDC (adb USB vuelve). Los .ko quedan cargados (no hay rmmod; inofensivo).
- SELinux avc module_load denegado pero permissive=1: OK.
Pendiente: coche (cambio de rol a host, NCM, sesión CarPlay, vídeo/touch/audio/mic).

## 2026-11-01 — coche: "compruebe el iPhone", sin logs
- El coche reconoce el gadget como iPhone pero no llega a CarPlay. No hubo logs (logpersist apagado, y el stick
  pierde corriente al desenchufarlo del coche). Tampoco había clave adb guardada → `unauthorized` por WiFi.
- init.carplay.rc: con CarPlay activo se pone `sys.usb.config none` y adbd arranca solo TCP (antes init/adbd
  reintentaban cada segundo enganchar g1 al UDC → EBUSY en bucle, y riesgo de robar el UDC durante el cambio de rol).
- Daemon: nivel de log `debug` por defecto (`persist.vendor.carplay.log` para cambiarlo).
- ROM: `persist.logd.logpersistd=logcatd` de serie → logcat+kernel en /data/misc/logd (quitar cuando funcione).
- Recuperar logs: /mnt/DATA/los-build/carplay-pull-logs.sh (recovery → Enable ADB; sube el tgz a dungeon).

## 2026-11-01 tarde — segunda prueba en coche (LG, vid 1004 pid 771a): llega a NCM
Logs persistentes OK. Secuencia por intento (11 intentos): GadgetStarted → ReceivedEnable → coche pide
cambio de rol (0x51) → ReceivedRoleSwitch → mtu3 pasa a host → coche enumera como accesorio
"LG Electronics / Gadget iAP2" → cdc_ncm registra usb0 → ConfiguringNcm → **falla**: catplay ejecuta
`/sbin/ip` (no existe en Android) → AccessoryFailedNCM(NotFound) → unbind y vuelta a empezar.
Arreglo: build-daemon.sh reescribe `"/sbin/` → `"/system/bin/` en catplay (ip, modprobe, rmmod).
Densidad vuelta a 320 (as-is) a petición del usuario.
Siguiente punto de fallo posible: bonjour/mDNS en usb0 (puerto 5353 vs mdnsd de Android) y la sesión iAP2/AirPlay.

## 2026-11-01 — tercera prueba en coche: sesión iAP2 completa, falla al conectar AirPlay
Coche: LG "Media Display" (ULC…Series, hostname imx6dlsabrebavn). Ahora sí: cambio de rol → usb0 con IP
fe80::…def0 → iAP2 identificación aceptada → autenticación OK → el coche muestra "iPhone SIM" (nombre fijo en
catplay) → Bonjour encuentra `CarPlay._airplay._tcp` del coche en [fe80::…%usb0]:7000 → invitación →
`Connecting` → **ENETUNREACH** al abrir el TCP hacia el coche → coche: "CarPlay no está disponible".
Causa: el policy routing de Android (netd) no tiene regla "lookup main"; la ruta fe80::/64 de usb0 está en
main → todo tráfico saliente por usb0 acaba en la regla 32000 unreachable (el multicast mDNS sí pasaba).
Arreglo: carplay.rc añade `ip -6 rule add oif usb0 lookup main pref 5000` al activar (y la quita al desactivar).

## 2026-11-01 — cuarta prueba: mismo ENETUNREACH
La regla `oif usb0 lookup main` sí se aplicó (después de netd), pero la ruta fe80::/64 de usb0 no está en main:
netd pone `accept_ra_rt_table=-1000` y el kernel Android 4.4 (addrconf_rt_table) mete las rutas de prefijo
de cada iface en la tabla 1000+ifindex (usb0=12 → 1012). Arreglo: patch 0002 en catplay pone
`conf/<iface>/accept_ra_rt_table=0` antes de levantar la NCM → ruta en main. Además el daemon ahora arranca
con `sys.boot_completed=1` (antes a los 9 s, sin system_server para wm/scrcpy).

## 2026-11-01 — ¡FUNCIONA! Quinta prueba: CarPlay con Android en el coche, touch OK
Coche LG ULC4.5.LAN5900WR0: display 800x480@60, 176x99 mm (~115 dpi reales), 3 HID (Touch Screen 0..800/0..480,
Telephony, Button). Sesión limpia ~45 s (hasta cortar corriente): encoder HW MTK, ~10 fps medios (solo envía
cuando cambia la pantalla), 9 keyframes, audio MainAudio con feedback del coche, sin errores/crash.
Los ENETUNREACH del log son de arranques anteriores (antes del patch 0002).
Formatos del coche: MainAudio Default/Telephony entrada/salida PCM 8/16/24/48k mono (+48k estéreo salida),
SpeechRecognition, Media/Alert 48k estéreo, AltAudio 48k estéreo.
Ajuste: el daemon pone `wm density` = persist.vendor.carplay.density (def. 160 → 800x480 dp, UI móvil apaisada)
y lo resetea al desconectar.
Pendiente de verificar: audio audible en el coche, micrófono (REC/Telephony), Siri→VOICE_ASSIST, modo noche.

## 2026-11-01 — nombre, horizontal, interruptor en Ajustes
- Nombre en el coche: build-daemon.sh reemplaza "iPhone SIM" (DeviceInformationUpdate), "iPhone" (AirPlay
  InitialSetup) y "CatPlay" (iPod name) por $CATPLAY_NAME; el daemon lo toma de persist.vendor.carplay.name
  (def. "Fire TV Stick"). Modelo iPhone8.1 e instancias bonjour sin tocar.
- Durante la sesión: `wm user-rotation lock 0` + `wm set-ignore-orientation-request true` (apps verticales con
  bandas), se restauran (free/false) al desconectar.
- carplay/settings → CarPlaySettings (/system/app, cert platform): interruptor inyectado en Ajustes →
  Dispositivos conectados (SwitchesProvider, categoría ia.device, protegido con WRITE_SECURE_SETTINGS) y tile
  de Ajustes rápidos. Ambos cambian persist.vendor.carplay.enable (SELinux permisivo; en enforcing haría falta
  regla set_prop).
Sin probar en dispositivo.

## 2026-11-01 — sexta prueba: vídeo 17-20 fps en movimiento, sin audio
- fps: el daemon seguía en RUST_LOG=debug (~270 líneas/s + hexdumps; logpersist ~100 KB/s a eMMC) y el
  MTK encoder tenía 7-8 buffers de salida pendientes → cuello en el consumo, no en el encoder.
  Ahora por defecto `error,catplay_android=info` (prop persist.vendor.carplay.log sigue mandando).
- audio: el coche nos da resourceID 2 (MainAudio) entity 1, el r_submix "0" de scrcpy se abre y se envían
  48k estéreo sin cortes. El mic del coche entra (Grabadora → swap a Telephony y vuelta). La única
  reproducción fue esa grabación, así que la prueba no distingue salida vs mic.
  Añadido medidor: cada 5 s `audio to car: peak N dBFS` y `audio car mic: peak N dBFS` (-99 = silencio).
- Canción de prueba: carplay/media/jazz_in_paris.mp3 (YouTube Audio Library, de AOSP samples) →
  /system/media/carplay, copiada a /sdcard/Music al arrancar (aparece en Música).

## 2026-11-01 19:35 — composición a 540p + mp3 arreglado
- Navegación solo con "atrás"/sin panel: culpa de carplay-check.sh (user_setup_complete=1 sin pasar el asistente → SetupWizard deja setDisabledForSetup). Arreglo: `pm disable org.lineageos.setupwizard` + reboot.
- fps tope ~20 con encoder sin cola → cuello en composición GPU (1080p HDMI + copia 800x480). HWC solo ofrece 1920x1080.
- ro.surface_flinger.max_graphics_width/height=960x540 (vendor): SF compone el primario a 540p y HWC escala. Global; la salida TV se ve más blanda.
- mp3: exec de init no ve /sdcard (exit 1); ahora copia como media_rw a /data/media/0/Music (aparece en el siguiente escaneo/arranque).
- Zip sha256 f73fa83e...777a. Sin probar.

## 2026-11-01 19:50 — panel HDMI apagado durante la sesión
- CarplayMic.jar gana `com.amazon.sheldon.carplay.Screen off|on` (SurfaceControl.setDisplayPowerMode en los displays físicos, como scrcpy --turn-screen-off). El daemon lo llama al arrancar captura y al cerrarla.
- persist.vendor.carplay.screen_off=0 lo desactiva (por si el HWC de MTK se porta mal). Si el daemon muere en sesión, el panel vuelve con un ciclo sleep/wake.
- Zip sha256 560a357b...1d57. Sin probar.

## 2026-11-01 20:20 — sabor phone en vez de tablet
- lineage_sheldon_tab.mk: common_full.mk + wifionly.mk + LatinIME (common_full_phone sin telephony.mk); fuera window_extensions y ro.build.characteristics=tablet; modelo "Fire TV Stick".
- Se mantienen: sin teléfono (wifionly, sin Dialer/Messaging), sin batería (SettingsOverlaySheldonTab + icon_blacklist), sin cámara (PRODUCT_NO_CAMERA, sin Aperture).
- Nombre de producto sigue lineage_sheldon_tab (lunch/BoardConfig). Zip sha256 3b001553...1904. Sin probar.

## 2026-11-01 20:55 — regla usb0 tras reiniciar
- `carplay-check.sh arm` (ahora reinicia y verifica): tras reboot faltaba la regla `oif usb0 lookup main`. Al arrancar, los triggers de props persist corren antes de netd, y netd vacía las reglas ip al iniciar. Movida al trigger boot_completed && enable=1 (cubre también activar en caliente).
- Ese run mostró además ROM vieja en el stick (tablet, sin 540p): no tenía flasheada la build phone.
- Zip sha256 e09b1045...ee35. Sin probar.

## 2026-11-01 21:10 — producto renombrado a lineage_sheldon_phone
- lineage_sheldon_tab.mk → lineage_sheldon_phone.mk (PRODUCT_NAME, AndroidProducts, ifeq de BoardConfig, HANDOFF). Contenedor los20 recreado con `breakfast lineage_sheldon_phone-userdebug`.
- Zip ahora: lineage-20.0-20261101-UNOFFICIAL-sheldon_phone.zip, sha256 4976b6f9...f889. Sin probar.
- Overlays *SheldonTab y tablet_core_hardware.xml mantienen el nombre (solo nombres internos).

## 2026-11-01 21:50 — regla usb0 desde el daemon; setupwizard disable-user
- La regla en boot_completed tampoco sobrevivió el reboot. Ahora la pone el daemon (patch 0002) en configure_for_carplay, cuando la interfaz NCM del coche ya existe (vale para usb0/usb1). La del rc se queda como respaldo.
- `pm disable` falla desde shell/root (PMS solo permite DISABLED_USER): carplay-check.sh usa `pm disable-user --user 0`. La regla usb0 en el check pasa a INFO (sin coche no hay usb0).
- Zip sheldon_phone sha256 3c801ca6...7682. Sin probar.

## 2026-12-14 — v2: daemon con Bionic
- `lineage-20.0-carplay-v2` parte de `24b0830`. Se mantienen Android 13, `lineage_sheldon_phone`, CatPlay `bc6edae` y scrcpy para aislar el cambio de ABI.
- Compilado con NDK r28c, API 33, `armv7-linux-androideabi`. ELF32 ARM, intérprete `/system/bin/linker`; solo necesita `libc.so`, `libm.so` y `libdl.so`. Instrucciones en `build-daemon.sh`.
- Parche 0003: sockets, mDNS, memoria compartida y detección ARM en Bionic. Solo PCM (48 kHz estéreo y 24 kHz mono); no compilamos códecs opcionales.
- Build completa `lineage-20.0-20261214-UNOFFICIAL-sheldon_phone.zip` (593693996 bytes, 01:57:16). SHA256 `375248ab9cc9b9d63be13feb3b6d190d408aefa44365c2a35fab806c16cdae09`. Verificados daemon y `carplay.rc` en el árbol de salida, `zygote32` y densidad 320.
- Probado en el stick (ver banco de vídeo). Pendiente: entrega por AirPlay y rendimiento en el coche.

## 2026-12-14 — selección por HDMI al arrancar
- G071 con ROM `6e6408f`: tras arrancar con el dummy, `hdmi=0` y `cec_hdmi=1`. Al desenchufarlo, ambos a 0. En MT8695, `HDMI_PLUG_IN_ONLY` genera `HDMI_STATE_NO_DEVICE` y el evento CEC `GET_PA`. El filtro anterior solo leía `hdmi` y habría tomado el USB.
- Al completar el arranque o activar CarPlay manualmente, `init.carplay.rc` solo permite tomar el USB si ambos switches indican 0. Cualquier otro evento CEC o fallo de lectura conserva el USB normal y la preferencia. Sin cambios en DTS ni GPIO ni vigilancia del hotplug durante la sesión.
- Compilación verificada: `/mnt/DATA/los-build/los20-v2/hdmi-dummy/lineage-20.0-20261214-UNOFFICIAL-sheldon_phone.zip`, SHA256 `dcc1e6b3171554d1aab46e1ec78f9d17adb4c790bfe45627e5469fce311d6eea`. El ZIP anterior está en `scrcpy-gpu/` con el mismo nombre.
- El condicional pasó 64 combinaciones simuladas y una consulta en el G071 sin dummy (0/0, permitiría arrancar). Instalado en G071 por sideload TWRP sin wipe, seguido de ADB, ambos RC=0 (`hdmi-dummy/flash.JNAJc8`). Confirmado con el dummy al activar y al reiniciar: `persist.vendor.carplay.enable=1`, switches 0/1, USB ADB, sin `vendor.carplay.active=1` ni daemon. VLC 3.7.1 y los dos vídeos de `/sdcard/Movies/` siguen presentes. Sin dummy, la LG negocia pero se desconecta (ver comparación al final). Para verificar con el dummy conectado antes de encender:

```sh
test "$(cat /sys/class/switch/cec_hdmi/state)" = 1 && test "$(getprop vendor.carplay.active)" != 1 && test "$(getprop init.svc.vendor.catplay)" != running
```

## Banco de vídeo por ADB (sin coche)
Con CatPlay parado, `--stream` usa el perfil LG 800×480 a un máximo de 60 fps. Durante 30 s pasa el H.264 Annex B de la misma cola de captura a stdout. Usar `adb shell -T` para separar stderr (logs y FPS) y mover la interfaz durante la prueba: una pantalla estática genera pocos frames. No prueba USB iAP2, AirPlay, salida de audio del coche ni la pantalla táctil. La versión GPU también lee PCM (ver abajo). Aplica los cambios temporales de pantalla de la sesión real, incluido apagar HDMI; dejar que termine para que los restablezca.

```sh
adb shell -T catplay_android --stream | tee /tmp/sheldon.h264 | ffplay -loglevel error -autoexit -flags low_delay -probesize 32 -f h264 -i -
test "$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height -of csv=p=0 /tmp/sheldon.h264)" = h264,800,480
```

### Resultado en Sheldon (2026-12-14, `aea05b1`)
- Sin HDMI conectado ni sesión CarPlay. Cuatro pasadas de 30 s, 800×480, 8 Mbit/s configurados, animación simple de barras con contador en píxeles a 60 Hz. FFmpeg decodificó cada captura sin errores ni IDs duplicados. Herramientas y vídeos en `/mnt/DATA/los-build/los20-v2/bench/` (fuera de git).
- MTK con panel lógico encendido: 565 frames (18,8 fps); apagado: 579 (19,3). `screenrecord` nativo, panel encendido: 566 (18,9). Medianas MTK en 450 muestras: `EncTime=53 ms`, `RGB_2_YUV=34 ms`.
- `CATPLAY_ENCODER=OMX.google.h264.encoder catplay_android --stream` con panel apagado: 1768 frames (58,9 fps), 2 keyframes; `media.codec` rondó dos núcleos en una muestra. `c2.android.avc.encoder` no existe en esta ROM. No se ha cambiado el encoder por defecto. Pendiente comprobar carga y frecuencia de IDR con contenido real y AirPlay.

### 2026-12-14 — banco independiente de captura por GPU (`carplay/capture/`)

Sin modificar la ROM: SurfaceFlinger → SurfaceTexture → PowerVR GE8300 (`GL_EXT_YUV_target`, BT.601) → buffer YV12 de ImageWriter → superficie del encoder AVC de MTK. Sin leer ni copiar los píxeles desde la CPU en el prototipo. El MTK acepta NV12 por ByteBuffer, pero en la ruta directa el formato flexible 35 daba cromas incorrectos. YV12 sí conserva los colores. Descartado MDP de momento: `imgresz_hal.c` configura la conversión RGB→AYUV, no RGB→NV12.

Mapa sintético en movimiento con contador visible, panel físico apagado, 800×480, 8 Mbit/s configurados, una pasada de 30 s por variante. CPU aproximada de `media.codec` + `app_process` por `/proc/<pid>/stat` en el tramo central (100 % = un núcleo; excluye SF, la app, Rust y ADB). Archivos `map-*` en `/mnt/DATA/los-build/los20-v2/bench/`.

| Ruta | Frames / claves | FPS | CPU |
| --- | ---: | ---: | ---: |
| scrcpy + MTK de serie | 569 / 10 | 19,0 | 93,5 % |
| GPU + MTK de serie | 1640 / 28 | 54,7 | 100,6 % |
| GPU + MTK sin trazas implícitas por consola | 1799 / 31 | 59,96 | 45,9 % |
| scrcpy + Google sin trazas implícitas por consola | 1758 / 2 | 58,6 | 230,2 % |

- FFmpeg decodificó los 1799 frames de la mejor pasada, contadores consecutivos sin duplicados. 7989 kbit/s reales. De 6273 muestras de las bandas de calibración en 150 frames, ninguna se desvió más de 12/255 por canal. No mide la latencia o la entrega al coche.
- `drivers/misc/mediatek/videocodec/mt8695/venc_kernel_driver.c:114` fuerza `MT8695_VCODEC_DEBUG` y usa `printk` por frame. Para aislar la consola serie se cambió **temporalmente** la prioridad de mensajes sin nivel (`7 4 1 7` → `7 7 1 7`), manteniendo `dmesg`, y se restauró. Con YV12 `RGB_2_YUV=0`; la mediana de `EncTime` pasó de 18 a 6 ms. En el banco inicial no se tocó el kernel.
- Este primer banco solo mide vídeo. La integración con audio se describe al final. El stick queda sin APK ni binarios de prueba, con la pantalla y los ajustes restaurados y CarPlay desactivado.

El banco autónomo de `Grab` y su script de compilación solo existen hasta `1e62b8b`. Para probar la captura actual usar `catplay_android --stream` como se indica más abajo.

### 2026-12-14 — reproducción y captura simultáneas

Una pasada por variante con 24 s de *Big Buck Bunny* (Blender Foundation, CC BY 3.0, edición Sunflower, desde 02:55). Transcodificación 1920×1080 AVC nivel 4.2 + AAC estéreo. APK temporal con Android `MediaPlayer`, `SurfaceView` de 800×450 y audio silenciado. Panel apagado, prioridad de mensajes implícitos ajustada temporalmente como en el banco anterior. Captura `Grab` → H.264 800×480 por ADB. No se usaron VLC, MX Player, DRM ni el coche.

Contador binario en cada fotograma antes de codificar el fichero fuente. Se verificaron los IDs de entrada y se contaron IDs **distintos** en el H.264 final durante los 24 s de película, no los 30 s de ventana del capturador. Fuentes, scripts y resultados en `/mnt/DATA/los-build/los20-v2/bench/movie/`.

| FPS origen | Main 4.2 → MTK | High 4.2 → Google por software |
| ---: | ---: | ---: |
| 24 | 572/576 | 574/576 |
| 30 | 714/720 | 693/720 |
| 60 | 1363/1440 | 9/1440 |

- Main 24/30: todas las pérdidas en el primer segundo. Main 60: faltan 77 IDs; el reproductor notificó 14 descartes, no atribuirlos todos al decodificador. High 60 también se congela sin captura (1000 descartes de 1004 frames notificados por el reproductor).
- `dumpsys media.player` anuncia para MTK Main hasta 4.2 pero High solo hasta 1. Al pedir `OMX.MTK.VIDEO.DECODER.AVC` explícitamente con `MediaExtractor` + `MediaCodec`, mismo **High 1080p60 sin audio**, el decodificador entregó 1440/1440 y se recuperaron 1439/1440 IDs (59,96 fps) en el H.264. No prueba sincronía A/V ni que todos los perfiles High funcionen. Investigar enumeración de perfiles antes de cambiar el sistema.
- APK y auxiliares retirados del stick, pantalla, rotación, stayon y printk restaurados; sigue sin activarse CarPlay.

### 2026-12-14 — integración de vídeo y audio

- ROM incremental completada (02:46) en `/mnt/DATA/los-build/los20-v2/gpu-audio/lineage-20.0-20261214-UNOFFICIAL-sheldon_phone.zip`, 593892804 bytes, SHA256 `89c67856050e082acd265adaadee5ad24a5faaa4b01d48b952595ecb81c9e3ee`. ZIP y boot.img verificados; los hashes de daemon, JAR y biblioteca GPU en target_files coinciden con los probados. La anterior del mismo nombre está en `../aea05b1/`.
- El daemon usa `CarplayCapture.jar` y `libcarplay_gpu.so` en el perfil LG 800×480@60, con vídeo H.264 en el formato de paquetes que ya entiende el daemon. El ayudante admite petición de IDR por stdin. scrcpy se mantiene para PCM 48 kHz estéreo y para vídeo en otras resoluciones o si falla el inicio de la GPU. El encoder software de reserva en Sheldon es `OMX.google.h264.encoder`. La interfaz del micro sigue siendo CarplayMic; no probada en el coche tras el cambio. Si falla el SETUP de audio, se reintenta cada 3 s.
- Para reproducir la build, tras sincronizar y antes de compilar el kernel aplicar **una vez** desde la raíz de LOS: `git -C kernel/amazon/mt8695 apply "$PWD/device/amazon/sheldon/carplay/0001-mt8695-quiet-venc.patch"`. Solo desactiva el debug forzado de VENC, no cambia printk global. El script local `/mnt/DATA/los-build/los20-v2/build.sh` ya lo hace. Recompilar Rust con `carplay/build-daemon.sh` si cambia el código.
- Con el HAL Fire OS `audio.r_submix.mt8695.so` se reprodujo el bloqueo dos veces: el mezclador se quedó al escribir tras 4096/5120 frames, el PCM era silencio y la película se paró. Al montar temporalmente `audio.r_submix.default.so` de AOSP en su lugar y reiniciar solo los servicios de audio se resolvió. El producto phone excluye el blob de Amazon, no la salida HDMI primaria. Confirmado que vendor.img contiene solo el submix de AOSP.
- Se corrigió una cola inicial de ~825 ms en el banco GPU conectando el socket de audio después de SPS/PPS. En el stick, con binarios de prueba y HAL AOSP temporal, película de 24 s Main 4.2 + AAC, sonido habilitado, 12 tonos de 2 kHz y destellos de 100 ms: 12/12 pares en ambas pasadas. A 30 fps llegaron 713/720 imágenes (7 descartes iniciales) y el audio quedó 8–24 ms después del vídeo. A 60 fps llegaron 1408/1440, audio 24–35 ms después. Diferencia entre medianas de los primeros y últimos tres eventos: −1 y 0 ms. Es una estimación a partir de la llegada al daemon y el reloj de muestras PCM, no latencia de altavoces ni de AirPlay. Nivel bajo (pico 502/32768 con el volumen actual). Ejemplo local `/mnt/DATA/los-build/los20-v2/gpu-audio/sheldon-av.mp4` recortado a 23 s, tonos y contador incluidos, +24 dB solo en el MP4.
- Tras restaurar el banco, se instaló este ZIP por TWRP sideload en el G071 sin wipe (amonet OK), seguido del ZIP de ADB. Arranque confirmado con `sys.boot_completed=1`, USB ADB, CarPlay desactivado, hash del daemon correcto, JAR y biblioteca GPU presentes y solo submix AOSP instalado. Pendientes: rendimiento con el kernel nuevo, HDMI dummy al arrancar, A/V en coche y telephony/mic.
- Prueba integrada en la ROM nueva: ejecutar como root con CarPlay desactivado, reproducir contenido propio audible mientras corre. El destino PCM debe ser nuevo. stderr incluye `pcm_us` del primer bloque y `video_us` por frame para reconstruir los tiempos variables. Los ficheros sin multiplexar no tienen por sí solos un reloj común.

```bash
set -eu
: "${ANDROID_SERIAL:?indicar el stick}"
pcm=/data/local/tmp/sheldon-$$.pcm
adb shell -T catplay_android --stream "$pcm" >sheldon.h264 2>sheldon.log
adb pull "$pcm" sheldon.pcm
adb shell rm "$pcm"
grep -q 'video="gpu"' sheldon.log
ffmpeg -v error -xerror -i sheldon.h264 -f null -
python3 -c 'import array; p=array.array("h",open("sheldon.pcm","rb").read()); assert len(p)>=29*48000*2 and max(map(abs,p))>0'
```

### 2026-12-14 — scrcpy con captura PowerVR integrada

- Compilación incremental completada en 04:06. ZIP guardado en `/mnt/DATA/los-build/los20-v2/scrcpy-gpu/lineage-20.0-20261214-UNOFFICIAL-sheldon_phone.zip` (592665578 bytes, SHA256 `59c3b58619e8edd784805607a385a831487227be12cc7fb74a691f50a6929dad`). Verificados CRC, boot.img, OTA de bloques y target_files: JAR idéntico al probado (`29059c11…`), JNI, daemon, CarplayMic y submix AOSP; sin CarplayCapture. No flasheada.
- Un solo proceso de captura para vídeo y PCM. Ya no se instala `CarplayCapture.jar`. Para 800×480@60 el daemon pasa `SHELDON_GPU=/system/lib/libcarplay_gpu.so` y pide los IDR por stdin (`K`). La conversión a YV12 y el encoder AVC MTK se mantienen. El audio empieza después de SPS/PPS. Sin esa variable se conserva el comportamiento normal de scrcpy (otros perfiles o fallo de arranque GPU). CarplayMic sigue siendo independiente.
- **Antes de compilar la ROM** ejecutar desde el device tree `./carplay/build-scrcpy.sh` (git, JDK 17, Android SDK 36 con build-tools 36.0.0 y `ANDROID_HOME`). Repetir si cambia el parche. Descarga scrcpy v5.0.1, verifica `a60891aea193d92e7e5c3942700eca63f9d19a5f`, aplica `carplay/capture/0001-scrcpy-sheldon-gpu.patch` en un directorio temporal y usa el build oficial sin Gradle. No se guardan en Git las fuentes ni el JAR. El generado `carplay/prebuilt/scrcpy-sheldon.jar` se instala como `/system/etc/carplay/scrcpy-server.jar`. La licencia se conserva en `carplay/prebuilt/scrcpy-server.LICENSE`. También hay que aplicar el parche de VENC descrito arriba si el árbol de kernel está limpio.
- En dungeon se puede generar con el SDK del contenedor ya disponible:

```sh
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD/carplay:/carplay" -w /carplay \
    --entrypoint bash mesa-android-previous ./build-scrcpy.sh
```

- Pruebas temporales sobre la ROM anterior, sin activar CarPlay: PSS de captura ~78 → 52 MiB. A 30 fps ambas versiones recuperaron 713/720 imágenes. A 60 fps la variante final sin repetición ni segundo limitador recuperó 1400 y 1399/1440, frente a 1405 y 1403 de la anterior. 12/12 tonos en cada una, diferencia audio/vídeo 17–32 ms en la variante final. 9/9 IDR en estático en la prueba sin repetición. Datos del banco en `/mnt/DATA/los-build/los20-v2/scrcpy-probe/`.
- La primera prueba con repetición automática provocó un reinicio de `media.codec` al cerrar. No se repitió tras desactivarla en la ruta GPU; no demuestra que la carrera esté resuelta. Pendientes: probar la ruta de reserva y audio/micrófono en el coche.

### 2026-12-14 — LG: pantalla negra y desconexión USB

- Comparación offline: `los-build/sheldon-logs-20261101-181148.tgz` frente a `los-build/los20-v2/hdmi-dummy/carlogs.f8MkpR/logcat.00{2,3,4}`. Usar tiempo de kernel relativo al arranque; el reloj de Android salta al arrancar. El fallo de `media.codec` de `tombstone_01` figura en el arranque posterior con dummy, no en los dos intentos del coche.
- Antes: el gadget Android estuvo configurado 0,39 s o no llegó a configurarse. Tras asociar `usb0`, la LG pidió `RequestUI` a +4,62/+4,87 s y se envió vídeo a +6,25/+6,02 s. Ahora: Android estuvo configurado 22,48/21,83 s antes de soltar el USB. El cambio de rol a host, la enumeración LG `1004:771a`, NCM y los dispositivos de entrada funcionan en ambos casos. `g_iphone` no cambió respecto a `8f5a9c7`.
- En el primer intento, `capture: video="gpu"` a +6,15 s; desconexión a +6,41 s. En el segundo, desconexión a +3,68 s sin llegar a iniciar scrcpy. Se pierde iAP2 (`ENODEV`) y se desmonta NCM. En ambos se inicia otra enumeración USB ~426 ms después. No hay prueba de quién provocó el corte ni de que el coche recibiera el primer fotograma. `SetupWizard` se recrea en los dos intentos, pero no se ha demostrado causalidad.
- Hipótesis a aislar: el nuevo filtro de HDMI retrasó la liberación del USB hasta `sys.boot_completed`. No está demostrado que cause el corte.

### Prueba de reserva temprana del USB

- Compilación incremental (02:29): `/mnt/DATA/los-build/los20-v2/early-usb/lineage-20.0-20261214-UNOFFICIAL-sheldon_phone.zip`, SHA256 `61c499c7ce61bdcfb5e5a0c7b9089106f5700e9a0363af02df2923fef0a24735`. Verificados CRC, boot y `carplay.rc` extraído de `system.new.dat.br` (idéntico al fuente). Instalación en G071 por sideload TWRP sin wipe, seguida del ZIP de ADB (ambos RC=0, amonet OK, `early-usb/flash.3Py8ly`).
- Con `persist.vendor.carplay.enable=1`, `on boot` pone `sys.usb.config=none` sin desmontar FunctionFS. Con dummy, TV, lectura incierta o cancelación recupera `persist.sys.usb.config`. **ADB por USB no estará disponible hasta que termine el arranque** en el caso del dummy. Sin HDMI, el arranque de `vendor.catplay` y la toma de la UDC siguen esperando a `sys.boot_completed`. No se modifica la preferencia persistente, el kernel, la captura ni SetupWizard.
- Validación local sin dispositivo: `host_init_verifier carplay/init.carplay.rc` y `python3 /mnt/DATA/los-build/los20-v2/check-early-usb.py` desde la raíz del device tree. Simula 240 combinaciones de configuración USB, activación, cancelación y estados HDMI/CEC; no reproduce las carreras de hardware. El condicional HDMI también pasó 64 combinaciones aisladas.
- G071 con dummy: reserva temprana a 8,40 s, decisión HDMI a 31,04 s, restauración a 31,59 s y primera configuración USB a 32,33 s. ADB recuperado, CatPlay parado con preferencia habilitada, VLC y ambos vídeos conservados. SHA256 de `carplay.rc` instalado idéntico al fuente. Comprobación tras el arranque superada:

```sh
adb -s G071CQ1560161WEV shell 'test "$(getprop sys.boot_completed)" = 1 && test "$(getprop persist.vendor.carplay.enable)" = 1 && test "$(getprop vendor.carplay.usb_pending)" = 0 && test "$(getprop vendor.carplay.active)" = 0 && test "$(getprop sys.usb.state)" = adb'
```

- Coche, registros `early-usb/carlogs.aWoZH4/`: cuatro arranques sin dummy; ya no aparece la configuración USB de Android antes de `g_iphone`, pero el problema persiste. Tres llegan a `usb0` y al modo noche; el cuarto log acaba durante la enumeración. En dos hay `USB disconnect` a +5,01 y +0,95 s desde la asociación de `usb0`, `ENODEV` en iAP2 y reenumeración ~0,43 s después. En los otros dos el log se interrumpe sin registrar desconexión.
- `tombstone_02`: `media.codec` abortó en `LWProducerListener::onBufferReleased` a +1,15 s **después** del primer corte, durante la limpieza. En ese intento la captura se preparó a +1,03 s tras perder USB; en el otro corte aún no se había lanzado scrcpy. No atribuir el corte inicial al fallo de cierre. El usuario confirma que lo desenchufó una sola vez. Cuatro arranques en el coche implican al menos dos reinicios no manuales; últimos tiempos de kernel registrados: 45,56 / 37,18 / 37,96 / 35,59 s. `cold,powerkey` no distingue caída de tensión, corte de VBUS por la LG o reset del SoC. Los `SYSTEM_LAST_KMSG` guardados corresponden a reinicios ADB anteriores, no al coche.

### 14 de diciembre — sin asistente de configuración

- G071 en vivo, con dummy: `pm disable-user --user 0 org.lineageos.setupwizard`, `settings put global device_provisioned 1` y `settings --user 0 put secure user_setup_complete 1`. Esperar más de 10 s antes de reiniciar: PackageManager difiere la escritura (`WRITE_SETTINGS_DELAY`); `sync` inmediato no bastó. Con solo los flags, el asistente bloqueó la barra (`0x03a50000`) aunque Quickstep ya respondía como HOME.
- Tras el segundo reinicio: paquete deshabilitado (`enabled=3`), ambos ajustes a 1, sin proceso del asistente. Al deslizar la pantalla de bloqueo, `mDisableRecords.size=0` y Quickstep `Normal → Overview → Normal`. Con dummy CatPlay sigue inactivo y ADB disponible. Pendiente probar en la LG si esto afecta al corte.
- Solo `lineage_sheldon_phone`: `SheldonProvision` reutiliza `Provision` de AOSP en vez de `LineageSetupWizard`. Configura ambas claves una vez y desactiva su actividad. Verificados en target_files el APK, sus permisos y la ausencia del asistente. ZIP verificado, no flasheado: `/mnt/DATA/los-build/los20-v2/no-wizard/lineage-20.0-20261214-UNOFFICIAL-sheldon_phone.zip`, SHA256 `3ad0bd35ccf7eac99ae47d2afb80f68c22c302c932de93e3317e6c350267cced`.

### 15 de diciembre — control de noviembre

- El usuario confirma que el síntoma persiste tras quitar el asistente en vivo. Comparando `181148` con `early-usb/carlogs.aWoZH4/logcat.005`, las 18 peticiones de control registradas por `g_iphone` coinciden en tipo, petición, valor, índice, longitud y orden. Configuración iPod → NCM: 2,270 frente a 2,262 s. La diferencia visible es posterior: en noviembre el primer vídeo salió a +6,02 s desde NCM; en el intento fallido el USB cayó a +5,01 s. Esto no demuestra un timeout de vídeo.
- Rama local `lineage-20.0-carplay-november` anclada en `68432f2`, sin tocar la v2. Control: tablet, musl y scrcpy originales del commit, submix MTK, kernel de LOS20 sin el parche de trazas VENC. Se recompila con el árbol LOS20 actual: no es el ZIP histórico exacto. No hay veto por dummy. Al arrancar con `persist.vendor.carplay.enable=1` se pierde ADB USB incluso con el dummy. Prever recuperación por TWRP antes de probar. No hacer wipe para esta comparación.
- Compilación (29:09) y verificación terminadas, sin flashear. `/mnt/DATA/los-build/los20-v2/november-68432f2/lineage-20.0-20261215-UNOFFICIAL-sheldon_tab.zip`, SHA256 `2bef7de90690244c0177dbfaf3305f09e44bb62f7602e91c0bc0dc21f82bdbff`. `verify.py` en ese directorio reconstruye las particiones del ZIP y compara daemon, rc y scrcpy con Git; también verifica propiedades activas, HAL, módulos y trazas VENC. La v2 sigue en `../no-wizard/`. Si la referencia no conecta, revisar primero en logs `usb0` y la ruta IPv6: esta versión instala la regla antes de `boot_completed` y netd puede borrarla.

### 15 de diciembre — v2 sin asistente en vivo

- `early-usb/dec15.v2MaXy`: un arranque en el coche, sin WelcomeActivity. Se establece NCM dos veces sin reiniciar Android. En la primera sesión, SurfaceFlinger apaga la pantalla a +3,90 s; se pierde USB a +4,58 s y termina de prepararse la captura GPU a +5,24 s. El segundo intento llega al micrófono antes de terminar el registro.
- Siguiente prueba: solo en el G071, `persist.vendor.carplay.screen_off=0` para mantener encendida la pantalla lógica. La ROM conserva el valor predeterminado. No confundir esta prueba con el control de noviembre, todavía sin instalar.

### 15 de diciembre — viabilidad multimedia en LOS20 (sin dispositivo)

- Reproducción: tanto `181148` como `dec15.v2MaXy` registran `[OMX.MTK.VIDEO.DECODER.AVC] stopping checking profiles after 32: 8/1`. `frameworks/av/media/libstagefright/ACodec.cpp:9052` corta en el índice 32 inclusive. `8/1` en `OMX_Video.h` es High nivel 1. `MediaCodecInfo.cpp:128` elimina duplicados, por lo que contar entradas públicas no descarta truncamiento. `MediaCodecList.cpp:516` filtra por perfil/nivel si se solicitan. No basta con editar `media_codecs_mediatek_video.xml`.
- Compilado, no ejecutado: `/mnt/DATA/los-build/los20-v2/omx-investigation/omx-avc-profiles` (fuente al lado). Consulta directamente el OMX no seguro, índices 0–63 o hasta error. Si aparece High 4.2 (`8/2000`) después del 32, ampliar solo la consulta de capacidades de ese componente y comprobar la selección automática con MovieBench. No anunciar perfiles inventados.
- Captura: scrcpy 5.0.1 oficial usa `MediaCodec.createInputSurface()` (`SurfaceEncoder.java:128`). Valorar primero si el HWC admite pantallas virtuales y conversión a YUV: `ro.surface_flinger.force_hwc_copy_for_virtual_displays` no tiene efecto en el camino GPU de `VirtualDisplaySurface.cpp:135`. Alternativa: interponer la conversión en la superficie de entrada de MediaCodec para MTK AVC. La vía Java/JNI cubriría scrcpy, no `screenrecord` nativo; una vía común requeriría manejar buffers y sincronización en Stagefright. Evitar doble conversión de CarPlay y excluir contenido protegido. El prototipo usa recursos globales y `exit(2)` ante fallos: hace falta estado por sesión y retorno seguro a la ruta original. Los 60 fps se midieron solo a 800×480 con nuestro servidor. Sin cambios en framework ni kernel.

### 15 de diciembre — comprobación en G071 con dummy

- `omx-investigation/probe.log`: el decodificador MTK AVC no seguro devuelve High nivel 1 en el índice 32, High 4.2 en el 47 (`8/2000`) y termina en el 48. Confirmado el truncamiento. Pendiente ampliar la enumeración en ACodec y validar la selección automática.
- `omx-investigation/hwc-sf.log`: con pantallas virtuales HAL habilitadas temporalmente, `screenrecord` a 800×480 obtiene `createVirtualDisplay failed ... Unsupported (8)` y vuelve a GPU. La propiedad `force_hwc_copy_for_virtual_displays` no se cambió: no se alcanza esa ruta. Restaurado el estado de SurfaceFlinger; sin reinicio, flasheo ni activación de CarPlay.

### 15 de diciembre — MediaCodec y scrcpy oficial

En un árbol limpio de LOS20, además de preparar el JAR de CarPlay y aplicar el parche de VENC, ejecutar **una vez** desde la raíz de LOS antes de compilar el producto phone:

```sh
git -C frameworks/av apply "$PWD/device/amazon/sheldon/carplay/0002-mt8695-avc-high.patch"
git -C frameworks/base apply "$PWD/device/amazon/sheldon/carplay/0003-sheldon-scrcpy-gpu.patch"
git -C frameworks/av apply "$PWD/device/amazon/sheldon/carplay/0004-mt8695-codec2-ion.patch"
```

- `0002` amplía la consulta de perfiles hasta el índice 48 únicamente para `OMX.MTK.VIDEO.DECODER.AVC` no seguro. Android sigue usando las respuestas reales del componente. Para validar después de instalar: repetir MovieBench High 4.2 a 1080p60 sin forzar decodificador y comprobar el nombre del codec y los descartes.
- `0003` interpone SurfaceTexture → GE8300 → ImageWriter YV12 en `MediaCodec.createInputSurface()` para el servidor de scrcpy en `/data/local/tmp/scrcpy-server.jar` como shell/root, AVC MTK, ancho múltiplo de 32 y alto par. No modifica `screenrecord` nativo, otras apps ni la captura de CarPlay, que tiene su propio control de IDR. El JNI compartido usa estado por hilo y devuelve excepciones en lugar de `exit(2)`. Si la inicialización de GPU falla, se devuelve la superficie original.
- Prueba pendiente con scrcpy oficial: buscar `SheldonGpu: MTK GPU YV12` en logcat y medir FPS y colores con movimiento. Comparar con `adb shell setprop debug.sheldon.scrcpy_gpu 0` y volver a lanzar scrcpy. `1` vuelve a activar la conversión; la propiedad no persiste al reiniciar. No extrapolar los 60 fps de la prueba de CarPlay a otras resoluciones.
- Build `media-accel/lineage-20.0-20261215-UNOFFICIAL-sheldon_phone.zip`, SHA256 `30ce85d1f3244346d2c3d2f1df1338ece7f82830995deeaa5e73bf7cfd35585e`, 589146190 bytes. `media-accel/verify.py` comprobó CRC, kernel sin trazas VENC, bibliotecas y DEX del framework, ambos juegos de símbolos JNI, daemon, JAR, init, SheldonProvision, submix AOSP y módulos dentro de los bloques de la OTA. Comprobación de la imagen antes de instalar.

### 15 de diciembre — media-accel instalada y probada en G071

- `media-accel/flash.BCDVt7`: sideload de la ROM `30ce85d1…585e` y del ZIP de adb, sin wipe. RC=0 y amonet OK. Arranque con dummy, `hdmi=0 cec_hdmi=1`, USB adb, las tres bibliotecas coinciden con la build.
- `media-accel/results`: servidor original de scrcpy 5.0.1 de `24b0830`, sin parche ni selección explícita de encoder, vídeo AVC por ADB. Mapa animado a 800×480 durante 30 s: GPU 1801 fotogramas consecutivos únicos (59,93 fps según PTS), sin GPU 739 únicos (24,96 fps según PTS). Con GPU, 0 de 6314 muestras de color con error >12. Ambos usan el encoder MTK. Sin prueba de audio, cliente gráfico ni AirPlay en este ensayo.
- `high60`: MovieBench/MediaPlayer eligió automáticamente `OMX.MTK.VIDEO.DECODER.AVC` para High 4.2 a 1080p60. Reprodujo los 24 s en 24,16 s, 17 descartes del reproductor. En paralelo, scrcpy capturó 1388 de 1440 contadores únicos, incluidos el primero y el último. La lectura del banco agotó su espera tras el último fotograma al quedarse la pantalla estática, no durante la reproducción.
- Retirados APK de prueba y servidor temporal, restablecida la propiedad de depuración. VLC y vídeos siguen instalados. CarPlay habilitado pero inactivo con dummy, `screen_off=0` para la siguiente prueba en el coche.

### 15 de diciembre — scrcpy con opciones predeterminadas

- `media-accel/results/map_default.log`: el servidor oficial 5.0.1 con audio y control predeterminados falla al crear `audio/opus` (`NAME_NOT_FOUND`). La prueba anterior de 60 fps no incluía audio.
- Cambiando únicamente a `scrcpy --audio-codec=aac`, con ADB reverse, vídeo y control predeterminados, se negocia AVC MTK a 800×480 (resolución lógica actual, no los 1920×1080 físicos). Mapa en movimiento: 1769 fotogramas consecutivos únicos en 30 s, 0 de 6193 muestras de color con error >12. Se abrió AAC y se drenó el canal sin verificar sonido ni reproducción en macOS. No se modificó `wm size` ni se probó una pantalla virtual.

### 15 de diciembre — resolución según CarPlay y audio Opus

- El producto phone usa `debug.stagefright.ccodec=4` (prioridades normales) en lugar de `0`: el APEX `com.android.media.swcodec` ya incluye `c2.android.opus.encoder`. Los demás productos conservan el valor `0`. No se fuerza un encoder de vídeo software.
- Eliminado el límite fijo de composición HDMI de 960×540. Cuando CarPlay está inactivo al terminar el arranque (incluido el veto por dummy o TV) o se desactiva manualmente, init restablece tamaño y densidad nativos (1920×1080 a 320 dpi en G071). Al conectar el coche el daemon sigue aplicando la resolución negociada (800×480 a 160 dpi en LG). No se monitorizan cambios de HDMI en caliente.
- 240 simulaciones de init correctas, incluido apagado manual. ZIP verificado `opus-hdmi/lineage-20.0-20261215-UNOFFICIAL-sheldon_phone.zip`, SHA256 `2e54ae52e6850390681c94374b8b9deebe52d839849a652e83f5940a391293e4`. Instalación sin wipe en G071 con ambos sideloads RC=0, amonet OK (`opus-hdmi/flash.aDxMxa`). Con dummy `enable=1 active=0` y USB adb, sin overrides de tamaño ni densidad: 1920×1080 a 320 dpi.
- `opus-hdmi/results/mapvideo`: servidor oficial 5.0.1 por USB con `--no-audio`, sin limitar vídeo. AVC MTK + PowerVR a 1920×1080, 1193 fotogramas únicos en 30,009 s (39,8 fps), sin contadores ilegibles. No es una prueba del cliente macOS ni del coche.
- Con las opciones predeterminadas encuentra Opus, pero falla al iniciar. `movieraw`: `--audio-codec=raw` recibió 33,56 s de silencio (pico 0); también falla el decodificador AAC de MovieBench. AVC MTK sí reprodujo el clip (5 descartes). Kernel: `ion_sec_heap_map_user do not suppuprt`, `mmap failed`, `cannot allocate memory at all`. Retirados APK, servidor y túnel de prueba.
- El kernel prueba primero el heap de mayor ID (13, protegido). El heap multimedia es el 10, máscara 1024. Configurar `ro.com.android.media.swcodec.ion.heapmask=1024` solo para este arranque y reiniciar `media.swcodec` no bastó: el servicio leyó el valor, pero `libcodec2_vndk.so` de la plataforma, usado también por el APEX aplanado, compilaba la rama sin `__ANDROID_APEX__` que fija `~0`. `0004` lee la propiedad también en esa rama y conserva el valor anterior si no se define. ZIP `opus-ion/lineage-20.0-20261215-UNOFFICIAL-sheldon_phone.zip` verificado (SHA256 `387a445764bd67bded29a3416bb54d84a9dc4ec5c5a7b4480c16beba822704ac`): propiedad y biblioteca presentes. Instalación sin wipe en G071 (`opus-ion/flash.efhNvm`), ambos RC=0, amonet OK. Máscara 1024, biblioteca verificada por SHA256.

### 15 de diciembre — audio y vídeo con el servidor oficial sin opciones multimedia

- `opus-ion/results/movie`: reproducción H.264 MTK + `c2.android.aac.decoder`, captura 1920×1080 con GPU y `c2.android.opus.encoder`. Decodificados 1689 paquetes Opus estéreo con libopus en el host. 12/12 tonos de 2 kHz en ambos canales y 12 destellos; diferencia de PTS tono−destello de +13 a +56 ms. Hay variaciones en los PTS de audio (19 intervalos >30 ms), no una medida de latencia audible de macOS. El vídeo deja de emitir al quedar estático tras el clip.
- `map`: 1201 fotogramas únicos en 30,015 s (40,0 fps) con Opus activo a 1080p. Sin cambios de códec ni tombstones nuevos. Es una prueba por USB, no del coche ni del cliente gráfico de Mac.
- `moviemix`: subir volumen **durante** la captura cambia `remote_submix` y no `speaker`. Pasar de 5/15 a 10/15 subió los tonos de −39,5 a −21,4 dBFS (+18 dB), y volver a 5 recuperó el nivel original. Antes de iniciar la captura solo cambiaba `speaker`. Volumen restaurado a 5 en ambas rutas; APK, servidor y túnel de prueba retirados. Dummy presente, USB adb, CarPlay habilitado pero inactivo.

### 15 de diciembre — volumen inicial de captura

- `CarPlaySettings/.CaptureVolume` usa `AudioDeviceVolumeManager` al arrancar: si la música de `remote_submix` sigue a 5/15 la pone a 10/15, sin tocar las demás salidas. Se deshabilita tras confirmar el cambio o encontrar otro nivel. Si Android ignora la escritura durante una captura, se reintentará en el siguiente arranque. Los cambios manuales posteriores, incluido volver a 5, se conservan.
- 32 casos simulados de volumen y 240 de USB/pantalla. Verificados APK, receptor, permisos y bloques de la OTA `volume10/lineage-20.0-20261215-UNOFFICIAL-sheldon_phone.zip`, SHA256 `6aaf026865a233b838f181ef845c74e855bdb4b08321084345b8f6c46779e031`. Instalada sin wipe en G071. Se verificó `remote_submix` 5 → 10, `speaker` 5 → 5 y la desactivación del receptor.

### 15 de diciembre — primer fotograma antes de reclamar la pantalla

- Tras RECORD, el daemon arranca la captura en paralelo con el ayudante de micrófono. Espera SPS/PPS y un fotograma clave no vacío antes de `assert_modes`, conserva ese fotograma al frente de la cola y lee PCM durante la negociación. Registra tiempos de RECORD, petición de pantalla, SETUP, atención a RequestUI y fotograma encolado (no confirma recepción en el LG).
- `svc power stayon true` tardó 2,15 s en el G071. Sustituido por WAKEUP y `cmd settings put global stay_on_while_plugged_in 7` (0 al salir). En `--stream` desde 1080p/320 hasta observar el primer fotograma por USB: 5,02 s con la ROM y 3,76 s con el prototipo. Dos `--selftest` GPU y uno con OMX explícito pasaron; primer fotograma clave GPU en 3,37–3,89 s desde el inicio de captura.
- `volume10/review.Gw1Pr9/av3`: 800×480 GPU, SPS/PPS/IDR verificados, 12/12 destellos y tonos, PCM 14–32 ms después del vídeo recibido, sin deriva entre medianas inicial y final. Binario temporal retirado y ajustes restaurados.
- OTA `first-idr/lineage-20.0-20261215-UNOFFICIAL-sheldon_phone.zip` verificada (SHA256 `0fe2c3adcdde2c80f5ded1494009709e217b2a7b13cabb8176a4990e88a127ca`). Instalada sin wipe en G071 por TWRP junto con el ZIP de ADB, ambos RC=0 y amonet OK. El binario instalado coincide con el probado. Arranque con dummy: `hdmi=0`, `cec_hdmi=1`, `enable=1`, `active=0`, `screen_off=0`, ADB y logcatd activos, 1080p/320 y `remote_submix=10`. El LG sigue desconectándose: ver las dos trazas de abajo.
- Comprobación tras instalar con dummy y sin iniciar captura (partiendo de 5/15): `adb -s G071CQ1560161WEV shell settings get system volume_music_remote_submix` debe devolver `10`. Con scrcpy abierto, cambiar el nivel y comprobar que se mantiene tras reiniciar. El audio en el coche sigue pendiente de prueba.

### 15 de diciembre — LG 10.2 y banco Raspberry Pi 3A+

- En `catplay-bench/lg-first-idr.tar` (fuera de Git, bajo `/mnt/DATA/los-build/los20-v2/`), dos arranques LG con `first-idr` alcanzan RECORD. En `logcat.004` el USB cae 2,33 s después, antes de arrancar scrcpy. En `.007`, IDR a 5,34 s, se atiende RequestUI y el USB cae 15 ms después de *encolar* vídeo. No demuestra recepción ni identifica quién interrumpió el enlace.
- Pi 3A+ como receptor de laboratorio: DWC2 con overlay `usb-role-switch` y módulo temporal `dwc2_bench` (parche de `catplay-buildroot` 56c966e). Sin el parche sysfs anunciaba device pero el bit físico de GINTSTS seguía en host. Mantener `usb0` fuera de NetworkManager: perfil netplan Ethernet retira la IPv6 de NCM y provoca `Timing(KeepAliveTimeout)` incluso sin RequestUI. Esto sólo se ha visto en el banco; no es una explicación del fallo del LG. Módulo y exclusión en `/run` no sobreviven a un reinicio de la Pi.
- Banco sobre CatPlay RX `bc6edae`, perfil del LG según /info de noviembre (800×480@60, 176×99 mm, ocho formatos y latencias PCM, un táctil). Ensayo `trial.vqTwVh` con Android ya arrancado, dummy y activación temporal: 1392/1440 fotogramas distintos en 24 s de vídeo 1080p60, 12/12 tonos y destellos, PCM recibido 58–89 ms tras el vídeo (+17 ms entre medianas); no es la latencia de altavoz. Toque (350,205) verificado en Android, pulsación y liberación. Al parar el daemon hubo que devolver el MTU3 a device antes de recuperar ADB USB.
- Con la IPv6 estable y RequestUI a +2300/+4185 ms de RECORD, el daemon instalado respondió en 2645/854 ms. Prototipo temporal `early-ack` contestó en 3/3 ms sin adelantar la toma de pantalla; en la segunda ejecución el primer vídeo ya había llegado. Original restaurado y hash verificado, APK de prueba retirado. Falta probar en coche. Ninguna de estas medidas supone que el LG tenga un timeout concreto.
- `hkfuertes/dacia`, release `backups`, 10.2.1154_r6: análisis estático de `iAP2d`, `AppProjection`, `libAirPlay.so` con REA/Ghidra, resultados y límites en `catplay-bench/lg/NOTAS.md`. El `select` de 30 s del hilo de keepalive en reposo y el contador de 20 timeouts de lectura iAP2 no demuestran la causa de los cortes. En el RX original de la Pi se elegía configuración 1 PTP. La variante `rxlg` en `trial.3sT76N` usa configuración 2 iPod, audio 48 kHz, HID, capacidades y cambio de rol. `cd /mnt/DATA/los-build/los20-v2/catplay-bench && python3 check-usb.py lg2.tar`: 18/18 peticiones de control registradas iguales, en el mismo orden que en el LG (`logcat.007`). La Pi recibe H.264 y contesta el Sheldon a RequestUI. Sigue sin reproducirse en el banco la desconexión USB espontánea del coche. Esto aún no replica un arranque en frío ni el resto de la pila LG.
- `libAirPlay.so` 10.2.1154_r6: valor por defecto de inactividad sin audio = 10 s (`AirPlayReceiverServerCreateWithConfigFilePath`, servidor +0x74; `AirPlayReceiverSessionCreate`, sesión +0x238 en ns). No es un plazo de RequestUI. Los temporizadores de `AppProjection` de 16/46 s y 1,5 s corresponden a `onTimeoutConnect` y `onTimeoutShowProject`; no hay vínculo demostrado con el reset del puerto. Evidencia y límites en `catplay-bench/lg/NOTAS.md`.
- Pi `trial.HnGNJy`: se sustituyó el táctil sintético por los tres descriptores HID del LG de noviembre (táctil, botones, telefonía). Con `first-idr`, tras RECORD llegaron `modesChanged` a 3714 ms, audio SETUP a 3717 ms, primer `/feedback` a 3994 ms, primer IDR a 3785 ms. `trial.sakrlv`: sólo se anticipó la negociación de MainAudio, manteniendo la pantalla para después del IDR. Tiempos respectivos: 74/78/997/4086 ms. En ambos, RequestUI a +4185 ms, ACK en 4/6 ms, 18/18 peticiones USB y vídeo recibido hasta parar el ensayo. Sin reproducción multimedia; los XRUN registrados aparecieron al cerrar. `python3 check-usb.py hid1.tar audio-hid.tar` y `python3 timing-rx.py hid1.rx audio-hid.rx` en el directorio del banco. Prototipo temporal, binario original `f205d7b0…5f9c` restaurado y ADB USB comprobado. La vuelta de feedback temprano no explica por sí sola los fallos anteriores a `first-idr`: `c080224` ya negociaba ambos recursos antes de la captura.
- Banco `cold.6V2RK4` sin dummy, tras cortar alimentación: la Pi no enumeró ni el preloader. Android arrancó, pero a +4 s `mtu3 11271000.usb` rechazó `NONSTANDARD_CHARGER (3)` y el probe devolvió -1. El daemon informó 26 veces `MissingUdc`. En `drivers/usb/mtu3/mtu3_plat.c`, con `CONFIG_MTU3_SUPPORT_Y_CABLE` sin cable Y, el probe exige `MT_USB_EXTCONN_STANDARDHOST` (parámetro `usb_extconn` de LK). No es el fallo del LG: allí el driver sí se inicia y hay RECORD. La Pi estaba en autosuspend; se puso `usb1/power/control=on` y el siguiente arranque, **también cambiando a dummy**, enumeró preloader y `usb_extconn=1`. La repetición sin dummy y con la Pi despierta se detalla abajo.
- `trial.kg8D6o` confirmó logcat en vivo desde la Pi por WiFi durante CarPlay (`usb=none`, MTU3 host, RECORD, IDR y RequestUI). El init del vendor (`init.mt8695.rc:501`) vuelve a poner `service.adb.tcp.port=5555` al arrancar aunque antes se ejecutase `adb usb`. Con `ro.adb.secure=0` usar sólo en red aislada: las restricciones de entrada IPv4/IPv6 a la Pi se pierden al reiniciar.
- `cold-on.QPI2N2`, arranque en frío sin dummy con `usb1/power/control=on` en la Pi: preloader enumerado, `usb_extconn=1`, UDC presente, 18/18 controles USB. La Pi volvió a aplicar los filtros ADB por WiFi en cuanto pudo conectar y verificó el serial. Desde RECORD: `modesChanged` +6326 ms, MainAudio +6331 ms, pantalla +6344 ms, primer IDR recibido +6392 ms, primer `/feedback` +6977 ms. RequestUI a +4186 ms, ACK 2166 ms después. Sesión estable durante más de 100 s, 101 peticiones de feedback. MovieBench 1080p60 durante 24 s, MTK AVC (17 descartes del reproductor) y AAC C2; vídeo y PCM no nulo recibidos. 35 avisos de falta de muestras en dos ráfagas (+67,45–67,97 y +106,74–106,90 s); no se midieron fotogramas únicos ni sincronía en este ensayo. APK retirado. No demuestra que el autosuspend causara el primer fallo ni que el LG tolere esas latencias.
- Continuación del arranque en frío: mapa sintético ~59,95 fps recibidos durante 29,24 s; tras 482 POST /feedback la sesión RTSP acabó en `KeepAliveTimeout` (RECORD +498 s), con `usb0` aún configurada y ping IPv6 posterior correcto. En el Sheldon aparecieron `cdc_ncm ... kevent 2` (EVENT_RX_MEMORY) y 1527 descartes TX acumulados. No se desconectó el bus hasta detener intencionalmente el receptor. En los registros del LG sí se pierde el USB, sin ese aviso previo.
- Pruebas posteriores con contador de 16 bits en el mapa y decodificación del H.264 recibido (`python3 map-check.py map.Z8JKlp` en el banco). En microSD se vieron pausas de hasta 1973 ms; reducir los bloques NCM sólo en ejecución eliminó los descartes en dos ensayos pero no todas las pausas. Guardando en tmpfs, `map.atkxuF` (perfil anterior), `map.oVHlVy` (modos LG) y `map.Z8JKlp` (modos LG y NCM normal 16384/16384) dieron cada uno 1786 fotogramas distintos y consecutivos en 30 s, **59,53 fps a 800×480**. Último ensayo: intervalo mediano 16,83 ms, p95 21,03 ms, máximo 29,08 ms en la ventana, sin descartes TX ni XRUN. No mide la pantalla física ni demuestra rendimiento sostenido en el LG. Sin cambios de ROM, APK de mapa retirado.
- `rxmodes` reproduce la petición inicial de recursos de noviembre: pantalla prioridad/takeConstraint 500, audio 100 y borrowConstraint 100 en ambos, sin `initialPermanentEntity`. El receptor completó vídeo y RequestUI. En este punto los bits 8/20/22/30 de `/info` todavía diferían del LG.
- Banco Pi, 15/12, Sheldon ya arrancado (`first-idr` sin modificar): `modes.OGl2fl` → `caps.0wdPrB` → `stats.wldCKA` → `night.2oixQb`, añadiendo por separado la máscara del LG 416679199360, `keepAliveSendStatsAsBody=true` y `nightMode=true`. Las cuatro sesiones dieron AVC, MainAudio y 18–19 POST /feedback en ~25 s, sin caída USB espontánea. Primer IDR recibido a +3700/3659/3389/4924 ms desde RECORD. En la última, ACK de RequestUI en 723 ms; un solo ensayo no atribuye la demora al modo nocturno.
- Cortes **inducidos** por la Pi, no fallos espontáneos. `profile-trial.sh hold 5` y `holdearly 5` desconectaron y reconectaron el gadget del receptor, pausando solo su proceso durante ~800 ms para que no deshiciera el cambio de rol al primer aviso. Con ~11 ms entre las órdenes de la Pi, la nueva enumeración del Sheldon tardó 412/425 ms (`hold.7JuACT`, `holdearly.MarXk1`), frente a 412–442 ms en varios cortes del LG. Volvió el vídeo sin reiniciar el Sheldon; en el segundo ensayo hubo un reintento adicional (`ensure_driver_bound(iap2_char) failed -19`, no observado en el LG).
- `hold.agrTZv/xhci.log`: con `dynamic_debug` temporal en `xhci-ring.c:1550` y `xhci-hub.c:1087,1255`, la pérdida inducida dio PORTSC 0x202a0 (conexión perdida, puerto alimentado), +126 ms 0x202e1 (conexión detectada), +282 ms orden de reset del host, +401 ms `new high-speed`. El intervalo hasta ese mensaje incluye detección, estabilización y reset: **no mide la duración del corte ni identifica quién lo provocó en el LG**. Confirmada la persistencia de la traza en `/data/misc/logd/logcat.001`; los tres puntos quedaron desactivados. Comparador del banco: `python3 usb-restart.py lg-first-idr.tar hold.agrTZv/android.log`. Sin flasheo, cambio persistente ni reinicio del stick.
- 15/12, 23:11 CET: comparativa nocturna en la Pi `~/catplay-bench/night-v1`, sin cambiar la ROM `first-idr` ni reiniciar. Procesos temporales: `current` (GPU), `omx` (sin GPU), `oldjar` (OMX con scrcpy 5.0.1 de noviembre), `november` (daemon `88fdc7ce…` y JAR `764eb6f7…` de `68432f2`), `audio` (prototipo que negocia audio antes del vídeo). No es la ROM de noviembre: siguen el kernel, el USB y el submix de v2. El script local del stick restablece el servicio original al acabar cada prueba o al vencer su plazo, sin depender de WiFi.
- Los primeros ensayos reproduciendo 1080p60 mostraron pausas de tráfico **sin perder el USB** con distintas versiones: `001-current-movie` recibió 1409/1440 fotogramas únicos pero solo 6/12 tonos y un hueco de 14,47 s entre POST /feedback; `004-november-movie` recibió 97/1440 y 2/12 tonos. Contador TX descartados a los 30 s: 1129 y 1551. Una pasada no separa el efecto del software del estado de la memoria. Comparar después bloques NCM normales contra TX, RX o ambos reducidos. Banco en dungeon: `los20-v2/catplay-bench/night/results.sh` y `results/summary.txt`.
- `005-audio-movie` (audio anticipado) recuperó 1409/1440 fotogramas, 12/12 tonos y destellos; desfase frente a la llegada de vídeo 53–76 ms, deriva −3 ms, primer /feedback 995 ms. No atribuir el resultado al orden de arranque sin réplicas: también tuvo menos descartes. Tras las cinco pruebas se verificó la restauración del servicio. Segunda serie `sheldon-series` iniciada a las 23:17 CET: tamaños normales, TX, RX y ambos reducidos, varios tiempos de RequestUI y sesiones largas. Las medidas de la Pi no diagnostican por sí solas el corte del coche.
- 23:33 CET: serie detenida tras 13 ensayos; verificado el servicio original `f205d7b0…`, APK y temporales retirados. En las cinco variantes con TX/RX de 3585/3584 bytes (`101–105`): 0 descartes TX, 0 XRUN, 12/12 tonos y destellos. Con 16384/16384 (`106–110`): 298–4060 descartes TX y 192–2436 XRUN por sesión. Sólo TX reducido (`111–112`): sin descartes ni XRUN pero 20/16 avisos RX `kevent 2`; `113` se interrumpió y no sirve para comparar. El único corte `108` fue un timeout de iAP2 del receptor Pi **antes** de RECORD, seguido de recuperación; no reproduce el LG.
- En el LG `lg-first-idr.tar` se pierde USB 2,33 s y 5,60 s después de RECORD; el primero antes de lanzar scrcpy y el segundo 15 ms después de encolar el IDR. Ningún `kevent 2` antes de los cortes de los seis arranques examinados. El segundo corte de `.007` tras volver a enumerar no cuenta como fallo inicial. Para atribuir el primero faltan trazas del puerto xHCI en el coche, con marcas de tiempo de cambio de rol y errores iAP2/RTSP. No confundir la mejora de continuidad de la Pi con una solución de conexión del LG.
- 23:49 CET: compilada y verificada por bloques `los20-v2/lg-usb/lineage-20.0-20261215-UNOFFICIAL-sheldon_phone.zip`, SHA256 `510e3aa3a99ddbf36e5f47156f851592f2736d21e6b9d03e0e6deff116e2b642`. No flasheada. Daemon `065da1d2…`: audio al terminar RECORD mientras se prepara scrcpy; ACK de RequestUI durante la captura, pantalla sólo al disponer de IDR; `tx_max` y `rx_max` a 3584 en la interfaz NCM detectada, lectura de vuelta y fallo no fatal. En `init.carplay.rc` se activan sólo los tres puntos dynamic_debug de xHCI probados en el kernel Sheldon 4.4 durante CarPlay y se desactivan al salir. Los offsets de línea dependen de esa versión del kernel.
- Diagnóstico para el siguiente viaje: `python3 /mnt/DATA/los-build/los20-v2/lg-usb/timeline.py <logs.tar>` (también `--check` sobre los ejemplos previos del coche y la desconexión provocada). PORTSC con CSC y CCS=0 registra la pérdida de conexión vista por el host, no identifica por sí mismo el origen ni mide la tensión de alimentación del stick.
- 16/12, 00:13 CET: `lg-usb/results/` en dungeon. Probado temporalmente el binario del ZIP `510e3aa3…` sobre el sistema en ejecución, sin instalar la ROM. Dos pruebas LG simulado (RequestUI +2300/+4185 ms), ACK 2/2 ms, primer /feedback 995/994 ms, primera imagen recibida 4130/3981 ms. TX/RX 3585/3584 ajustados por el propio daemon. 1387 y 1406 fotogramas únicos de 1440, 12/12 tonos y destellos en ambas, deriva −1/+1 ms, cero descartes TX, XRUN o cortes. Tras desconexiones provocadas por la Pi antes y después del primer vídeo, PORTSC 0x202a0 y recuperación de RECORD e imagen sin reiniciar en ambos casos. Se restauró `f205d7b0…`, se eliminaron temporales, tres trazas desactivadas, Pi host, G071 a 1080p/320. El banco no demuestra una solución al corte del LG.
- 16/12, 01:44 CET: instalada la OTA `510e3aa3…` en G071CQ1560161WEV desde la Pi por TWRP sideload, sin wipe (RC=0, amonet OK). Conservada la autenticación ADB de la ROM, con la clave pública de la Pi autorizada. Arranque sin dummy: CarPlay automático, `065da1d2…`, TX/RX 3585/3584, audio +64 ms, RequestUI respondida en 12 ms según la Pi, primer IDR encolado +6123 ms. MovieBench 1080p60 → LG simulado 800×480, 14 descartes del reproductor, pico PCM 4025, 1 XRUN en el receptor y cero descartes TX. APK temporal retirado, VLC conservado. El comprobador inicial esperaba root; el usuario shell autenticado basta para leer los registros. Se verificaron `logcatd` (todos los buffers, rotación 2 MiB × 256), trazas xHCI y mensajes de sesión en `/data/misc/logd/logcat.001`. Nivel persistente de CatPlay `info` para el próximo arranque. Receptor detenido, G071 esperando coche (`enable=1`, `screen_off=0`), logs del ensayo en `los20-v2/lg-usb/flash-pi/`. En el LG real se vio la pantalla de bloqueo durante menos de un segundo. El coche volvió a su menú y desapareció el icono de CarPlay sin recuperarse. Pendiente recoger los registros; no se conoce la causa del corte.

### 16/12 — Pantalla siempre encendida (solo `sheldon_phone`)

- El stick ya comunica `battery none`, estado `UNKNOWN`. En Android 13 `BatteryService.isPoweredLocked()` lo trata como alimentado. Se aplica `stay_on_while_plugged_in=7` al completar el arranque, también sin wipe. CatPlay ya no deshace esa política al desconectarse. `persist.vendor.carplay.screen_off` pasa a 0 por defecto; 1 sigue permitiendo apagar expresamente el panel durante la sesión.
- `FrameworksResOverlaySheldonTab` quita el desbloqueo por deslizamiento (respeta PIN, patrón y contraseña), deshabilita el salvapantallas y mantiene el brillo incluso si el sistema entra en política DIM. No se simula una batería ni se cambia el apagado manual.
- OTA verificada por bloques: `los20-v2/always-on/lineage-20.0-20261216-UNOFFICIAL-sheldon_phone.zip`, SHA256 `1bdeebb4153c1453d5d1265c6dc9ddf2c7890ae5c96a78095b10d6d347822ab2`. Sin flashear. Comprobar tras arrancar sin PIN que aparece el escritorio, que `dumpsys power` muestra `mStayOn=true` y que no se atenúa tras dos minutos sin interacción, tanto por HDMI como después de salir de CarPlay. No es una corrección demostrada de la desconexión del LG.

### 16/12 — Comparación con noviembre y registro para TWRP

- La copia del viaje está en `los20-v2/lg-usb/carlogs.Qy0fyj/recent.tar.gz`. Seis respuestas a `/feedback`, la última 223 ms antes de perder USB, y primer IDR encolado. A los 44,499 s de arranque, 1,04 s después del envío, xHCI señala `PORTSC 0x202a0`; nueva enumeración +427 ms, segunda solicitud de cambio de rol a los 47,202 s. El registro termina a los 47,98 s, antes del retardo de 1 s del cambio. Esto no demuestra quién cortó USB ni un cuelgue. Los módulos USB coinciden byte a byte con la reconstrucción `68432f2`.
- Variante `nov-usb`: con `persist.vendor.carplay.enable=1` se reserva el puerto directamente, **incluso con HDMI/dummy**, y se inicia CatPlay al completar el arranque. Tras RECORD, pantalla y audio se reclaman juntos; se abre MainAudio antes de capturar y se procesa RequestUI tras el SETUP de pantalla, como en noviembre. Se mantienen AOSP submix, micrófono, GPU, always-on y tamaños NCM actuales.
- `log-recovery.sh`: copia filtrada de logcat de kernel y sesión con tiempo monotónico; se solicita escritura síncrona (+S) en el archivo, sin sincronizar toda la eMMC. Hasta cuatro activaciones, 2 MiB por archivo. En TWRP montar **Cache**, sin wipe, y ejecutar `adb -s G071CQ1560161WEV pull /cache/carplay ./carplay-logs`. `0.log` es el último; si se arrancó Android otra vez, revisar `1.log` también. No borrar Cache antes de extraerlos. Se conserva `logcatd` en `/data/misc/logd`.
- `los20-v2/nov-usb/lineage-20.0-20261216-UNOFFICIAL-sheldon_phone.zip`, SHA256 `258a8887b33568d52b87ece036caf87d50f79dc8fd950c2f505e1f2f23a5e6e9`. Verificados ZIP, bloques, init, orden de negociación, filtro con logs reales y rotación simulada (`nov-usb/check.py`). Instalada por la Pi sin wipe en G071CQ1560161WEV, TWRP 3.6.1_9-0 RC=0, amonet OK. Registro en `nov-usb/flash-pi/`. WiFi ADB autenticado. Primer arranque: `mStayOn=true`, Pi RX recibió IDR (+8931 ms desde inicio de sesión en el emisor), MainAudio PCM estéreo negociado, 160 feedback antes de detener RX. No es una prueba del LG.
- TWRP pudo extraer `0.log` (9695 bytes, atributo S verificado), pero acababa justo antes de RECORD. Segundo arranque: `logcat -e` consumió 125 s de CPU en ~3 minutos; la copia puede retrasarse. Ensayo de lectura en el stick de 1052 líneas de `boot-android.log`: `grep --line-buffered -F` tardó 0,06 s, conservando RECORD, RequestUI, IDR y PORTSC. Esta primera variante aún llevaba `logcat -e`.
- `nov-logs/lineage-20.0-20261216-UNOFFICIAL-sheldon_phone.zip`, SHA256 `6d032d1f3961a624787d957a32e2190d6d905f9c9a49110fbf33d034d51c47b2`, instalada en G071 por la Pi sin wipe (111 s, amonet OK). Solo cambia el filtro de recuperación: `logcat` en formato threadtime/usec a `grep --line-buffered -F`. En el arranque se observaron 1,2 % y 2,0 % de un núcleo respectivamente. `mStayOn=true`, MainAudio PCM estéreo y primer IDR recibido en la Pi, 0 descartes TX. Receptor detenido intencionadamente; stick esperando la siguiente conexión.
- Confirmada la extracción de `/data/misc/logd` desde Android con ADB WiFi autenticado: trazas de puerto, IDR, RequestUI, desconexión y vuelta a WaitingForUsbAccessory. Faltan algunas líneas tempranas de RECORD en esa copia. El nuevo servicio de `/cache` estaba activo; no se volvió a reiniciar para verificar su contenido. Copia de pruebas en `nov-logs/flash-pi/verification.tgz`.
- LG real (`nov-logs/carlogs.kM1pI4`): tres arranques y un solo reenchufe manual. El LG pidió 0x51 en los tres. Pérdida de USB 258 y 115 ms tras registrar usb0; en el otro arranque xHCI 0x11 al asignar dirección antes de NCM. No prueba de la causa del reinicio.
- Prueba `discth15/` fuera del árbol: backport de `mediatek,discth=15` de sheldon-kernel 00611b5/3226428 a `USBPHYACR6[7:4]` de u2port0. Instalado solo `sheldon-boot-discth15.zip` en G071 por la Pi, RC=0 y amonet OK. El 4.4.302+ registra `PHY0 USB2 DISCTH 8 -> 15`; Android completó el arranque, la Pi vio 05ac:12a8 y CatPlay espera al accesorio. Sin sesión LG todavía. Reversión: `discth15/sheldon-boot-original.zip`; copia de la partición previa `discth15/flash-pi/before-boot.img`. Para reproducir el arranque, aplicar `carplay/0005-mt8695-usb2-discth.patch` en `kernel/amazon/mt8695` junto con `0001-mt8695-quiet-venc.patch` antes de compilar.
- Reinstalación completa `discth15-full/` (`56c15e0`, SHA256 `5aa7ebe33017eb870164bb75e6121611fe09e08a815898799d99cac0b3f282d2`) sin wipe. **El usuario confirma que funciona en el LG con DISCTH=15**. Galería reproduce los dos MP4 con imagen y sonido; VLC no es necesario. CarLink 1.0.18 oficial instalado como app de usuario en G071; sin probar la proyección inalámbrica.

### 16/12 — Perfil ligero `lineage_sheldon_car-userdebug`

- Android 13 táctil: `full_base.mk` + `common_mini_tablet_wifionly.mk` estándar. No es Android TV ni Automotive. Se conserva la telefonía que instala `handheld_system.mk`. Se mantienen Galería, Reloj, Eleven, AudioFX, ThemePicker, Bluetooth, entrada táctil, GPU, submix y micro. Sin autoemparejado del ratón, trazas persistentes por defecto ni restauración de la resolución HDMI. Fondo predeterminado negro; una selección previa del usuario tiene prioridad.
- CarPlay activado por defecto: el USB queda reservado incluso con HDMI conectado. Una preferencia persistente anterior puede sobrescribir el valor de fábrica. No se eliminan registros anteriores de `/data` ni aplicaciones del usuario en la actualización.
- `lineage_sheldon_tab-userdebug` recupera los 240 dpi y su overlay original. `lineage_sheldon_phone-userdebug` sigue como control hasta validar Lite en el coche. La animación de arranque vía CarPlay queda para otra rama, después de esa validación.

### Lite de laboratorio — CarLink, Magisk y ADB

- **Solo para red aislada**: `lineage_sheldon_car-userdebug` pide ADB root sin autenticación (incluido TCP 5555). Mismo objetivo que [enable-adb-lineageos](https://github.com/hkfuertes/enable-adb-lineageos), usando `WITH_ADB_INSECURE` de Lineage y `service.adb.root` en lugar de relajar `ro.secure` para el resto del SO. El USB de datos sigue reservado a CarPlay cuando está activo.
- [CarLink 1.0.18: código fuente completo](https://github.com/F-e-n-y-x/CarLink/tree/v1.0.18), APK oficial AGPL-3.0 sin modificar. Permisos revocables de configuración inicial para Android 13 y superposición si no hay elección previa. No se automatizan consentimiento VPN, emparejamiento, permisos de superusuario ni instalación de terceros.
- [Magisk 31.1: fuentes](https://github.com/topjohnwu/Magisk/tree/v31.1), APK oficial GPL-3.0. El script de upstream se aplica al boot de coche antes de amonet, no a recovery. Guardar `boot.img.stock` de la misma compilación para volver atrás. El gestor se instala como aplicación de usuario al arrancar.
- 17/12: `car-root/lineage-20.0-20261216-UNOFFICIAL-sheldon_car.zip`, SHA256 `a138eb25ed3fa6c05a6f8dbb955cd398a185841f638afd4b2509fa50024e809b`, verificada por bloques. G071CQ1560161WEV, sideload por Pi en TWRP (107 s, RC=0, amonet OK), `twrp wipe data` con caché, conservados `/data/media` y ambos MP4. Tras reiniciar, Pi vio `05ac:12a8` con 4 configuraciones a ~51 s del preloader. Sin Wi‑Fi tras wipe; sin validar sesión LG, CarLink, root ni permisos en ejecución. Copia de boot anterior y registros en `los20-v2/car-root/flash-pi/`.

### 17/12 — fastboot: GPU según el coche

- Rama `lineage-20.0-carplay-fastboot` desde Lite `e4d8adc`. Al iniciar cada sesión se toma el primer display anunciado, con su tamaño y máximo de FPS (30 si falta, techo 60). Densidad por lado corto para conservar ~480 dp, salvo `persist.vendor.carplay.density`. No hay renegociación dentro de una sesión.
- GPU YV12 con ancho múltiplo de 32, altura par y dentro de los límites anunciados de MTK AVC. Si no encaja o no llega el primer IDR, se prueba scrcpy normal y después software. El servidor comprueba las dimensiones antes de codificar: sin reducción silenciosa. Por debajo de 60 Hz se agrupan actualizaciones en el hilo GL, sin perder el último cambio de una pantalla estática.
- Compilados daemon ARMv7 API 33 (`dd8cb58c…`) y scrcpy 5.0.1 (`4d7b11d8…`, regenerar con `carplay/build-scrcpy.sh`). Prueba local de selección: `rustc --edition 2024 --test carplay/catplay_android/src/display.rs -o /tmp/display-test && /tmp/display-test`. Pendiente banco: `catplay_android --selftest 1280x720@30`, 800x480@60, 1920x1080@60 y 1366x768@30 sin GPU, con el servicio parado. Sin pruebas físicas de la nueva selección.

### 17/12 — arranque temprano y transición

- Solo Lite: arrancar CatPlay en cuanto init reserva USB y carga los módulos. `sys.boot_completed` sigue como respaldo y para el perfil phone. Se omite la animación HDMI de Lineage (`debug.sf.nobootanimation=1`). El cargador y el kernel no se retransmiten: el coche debe terminar USB, iAP2 y AirPlay.
- Mientras inicia Android: MainAudio con silencio PCM, comandos del coche y logo de Lineage con tres puntos en bucle a 3 FPS. Sin inyectar toques ni Siri antes de la captura. Perfiles de animación: 800×480, 1024×600, 1280×720 y 1920×1080; en otros se espera a la captura real sin anunciar un tamaño falso. Para regenerar los clips: `python3 carplay/catplay_android/boot/generate.py $ANDROID_BUILD_TOP/vendor/lineage/bootanimation/bootanimation.tar`.
- Con Android listo, abrir micro y scrcpy. Cambiar SPS/PPS e IDR dentro de la misma sesión, sin otro SETUP de pantalla. Se conserva el display lógico principal para escritorio y UHID. Por defecto Lite solicita apagar la salida física mediante SurfaceControl durante la captura, no es un display secundario independiente. `persist.vendor.carplay.screen_off=0` revierte esa opción y los ajustes persistentes existentes tienen prioridad.
- `host_init_verifier`, pruebas Rust de perfiles y bucles y decodificación con ffmpeg OK. Concatenando dos vueltas de 800×480 y `bench/movie/syncscB60.h264`, las 1461 imágenes dan los mismos hashes que por separado (6 + 1455). Esta prueba no valida el cambio de SPS/PPS en el LG ni mide tiempos. Vista previa de seis segundos: `los20-v2/fastboot/lineage-boot-preview.mp4`.
- `fastboot/lineage-20.0-20261217-UNOFFICIAL-sheldon_car.zip` (`7742759d57b4eef132b69b892ffebd8722b64a970e2a881b6ad806fedd3add04`). `FASTBOOT_OTA_OK`: comprobados los bloques de la OTA, daemon, animaciones, scrcpy, propiedades, audio y DISCTH=15. Sin flashear. Lite estable en `car-root/` verificada y preservada.

- 17/12, 10:29: Fastboot `7742759d…` instalada sin wipe por TWRP en G071CQ1560161WEV, RC=0, amonet OK, lista de los dos vídeos intacta. Backup del boot previo y registro en `los20-v2/fastboot/flash-pi/`. La Pi detecta el preloader a +3,98 s del reboot y `05ac:12a8` a +19,88 s (+15,90 s desde el preloader). Es enumeración USB, no tiempo hasta imagen ni hasta escritorio. Sin prueba de sesión CarPlay ni WiFi en este arranque.

- Segundo arranque de Fastboot en frío, Pi 3A+ con perfil LG: desde detección USB del preloader, iPhone +16,38 s, primer AVC +18,69 s y escritorio +38,41 s. El flujo empieza con bytes idénticos al clip de `e985311`; 60 IDR del bucle y cambio de SPS/PPS en el fotograma 61, sin renegociar la sesión. Decodificados 420/420 fotogramas de la muestra; RequestUI contestado en 2 ms. Más de 5 min hasta la parada voluntaria del receptor, 323 feedback. Táctil comprobado abriendo Reloj; con receptor con gestos también se configuró la WiFi desde Ajustes y se recuperó ADB. No guardar en los logs los informes HID al introducir credenciales.
- Galería, Sintel 1080p24 (MTK AVC / C2 AAC), salida 800×480: la Pi recibió 960 fotogramas en 40 s, sin descartar paquetes TX en usb0. Audio PCM estéreo: sin espera inicial de lectura, 4783 lecturas incompletas de 5000 y silencio. Cambiando solo el receptor, con 450 ms extra, 0 huecos en 65 s; con 150 ms, 0 en 60 s y pico 6208 en ambos canales. En caliente el búfer pierde unos 110 ms cerca del inicio del vídeo; investigar la transición silencio→PCM. No se ha modificado el retardo de la ROM ni medido el del LG. Resultados: `los20-v2/fastboot/rx/`.

### 17/12 — `lineage-20.0-carplay-native` (experimental, sin instalar)

- Base Fastboot publicada en `e985311`. Solo en el producto `car`: sustituir el servicio Composer 2.1 de MTK por `sheldon-headless-composer`. SurfaceFlinger exige un primario conectado al registrar el HAL. El adaptador AOSP `HWC2OnFbAdapter` lo declara (1280×720, 240 dpi, VSYNC software a 60 Hz), sin enviar los buffers a HDMI. Se mantiene gralloc MTK. Esto no desactiva el controlador HDMI del kernel. El primario sintético puede seguir componiendo hasta que se solicite `POWER_MODE_OFF`.
- `carplay-video` captura la pila de capas del primario mediante una pantalla virtual no segura de SurfaceFlinger, GLConsumer, PowerVR YV12 y MTK AVC. Reutiliza el código EGL de scrcpy. Se reactiva `bootanimation.zip` original y se retiran los clips pregrabados de esta rama. El daemon pide el vídeo antes de `boot_completed`; después configura la geometría con `wm`, actualiza la proyección (`P`), solicita un IDR y abre scrcpy solo para PCM. Si no recibe SPS/PPS e IDR nativos al inicio, intenta scrcpy normal tras el arranque. No hay recuperación transparente de un fallo posterior del encoder.
- Compilación por módulos `m sheldon-headless-composer carplay-video vendor_file_contexts` y daemon ARMv7 `68a98f46…` OK. Comprobado que el daemon no incluye los clips. Sin OTA nativa ni pruebas físicas del compositor todavía. Validar en el banco arranque sin receptor, compositor/VSYNC, captura de la animación real, paso al escritorio, audio y táctil; no se ha medido el tiempo. ZIP Fastboot previo intacto.
- Audio: en Fastboot el primer IDR podía cortar el silencio antes de que AudioRecord entregase muestras. Mantener el reloj RTP hasta la primera escritura PCM y recuperar ticks perdidos durante SETUP. Prueba en caliente sobre Fastboot con daemon temporal `d22c265d…`, misma Pi sin precarga adicional y Sintel: de 4783 lecturas incompletas en 50 s (pico 0) a 0 en 60 s (pico 6208, 52 s con señal). `fastboot/pcm-test/check.py` y `fastboot-pcm.patch` en `los20-v2/fastboot/pcm-test/` (ejecutar `python3 check.py` allí). Restaurado daemon original `cefbc674…` y retirado el temporal del G071. Mismo cambio compilado en Native (`9dcaa4ff…`); pendiente arranque en frío y prueba LG.

### 2026-12-17 — Native boot and first-frame timeout

- Installed the `c72d219` car OTA (`4193a607…`) without a wipe. Verified the three new binaries on the stick. The headless primary registered at 1280×720 / 240 dpi; Android reached Quickstep at 800×480 / 160 dpi. Both boots used scrcpy for video after Android started. Reconnecting on a warm system produced native video at session +577 ms, screen SETUP at +582 ms and audio-only scrcpy. The Pi received AVC and negotiated PCM; this does not verify audible playback or LG behavior.
- On the second boot, the native encoder process (PID 529) acquired OMX but kept waiting for `package_native` in Android 13 `MediaCodec.cpp::connectFormatShaper`. The socket timed out at 18.880 s. Another process reported `package_native` available at 19.018 s on the same log clock. The fallback queued its first IDR at session +25.148 s. System time changed during boot; use session-relative times across the change.
- Extend only the early native SPS/PPS read timeout from 5 to 12 s. Keep 5 s for warm capture, scrcpy and the first keyframe. Drop the parent copy of the output socket after spawn so an early child exit signals EOF. A socket test injecting config and keyframe after 5.7 s passed in early mode and timed out normally in warm mode.
- Installed `native-wait` (`f068004c…`, daemon `49572ea0…`) via TWRP without a wipe. Pi cold-start test: first 800×480 AVC frame 5.787 s after RX `Receiving`, 60 fps over the first 10 s. Decoded the live Lineage animation and Quickstep on the same stream, with one AVC configuration and no decoder errors. Largest frame arrival gap in the first 23 s was 314 ms. Android reported ready at session +28.673 s; `carplay-video` was still running after resize. PCM had zero incomplete reads over 121 s with no media playing. Audible playback and LG behavior on this build remain untested.

### 2026-12-17 — Capture volume

- `CaptureVolumeMax` migrates the shared CarPlay/scrcpy music submix from 5 or 10 to 15 once. A new component name handles upgrades where the old receiver disabled itself. Try at locked boot before capture, retry at boot completion if needed. Other levels, HDMI and car-controlled ducking are unchanged.
- `volume15` OTA verified (`178c4973…`), not flashed. All 32 host policy cases passed. The Android volume curve predicts +14.45 dB from 10 to 15. Applying that delta to the recorded test signal gives −3.80 dBFS peak vs −3.76 dBFS at source. This is an estimate, not a measurement of the new ROM. Start at low head-unit volume for the first playback test.
- Installed the signed CarPlaySettings APK alone over `native-wait` on G071, without a reboot or wipe. After a targeted boot broadcast, AudioService reported remote submix 15/15, speaker 5/15. The saved setting was 15 and the new receiver disabled itself. No live playback check: this boot had no UDC.
