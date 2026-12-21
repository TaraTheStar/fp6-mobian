# Sensors and cameras

## Sensors

**Kernel:** IIO drivers for all sensors, on I²C/SPI buses owned by the
application processor. Several chip variants come from `catcrafts/`:
ICM-42631 fallback, SPL07-003 in `dps310`, STK36C61 in `stk3310`, the proximity
near level, the magnetometer bus.

**Userspace** (`fp6-mobian-support`, files from Catcrafts' fp6-device-tweaks, GPL-3.0-only):

| File | Why |
|---|---|
| `modules-load.d/fp6-imu.conf` | `inv-icm42600-spi` isn't autoloaded |
| `81-fp6-accel-poll.rules` | `inv_icm42600` registers no IIO trigger but exposes `scan_elements/`. iio-sensor-proxy 3.9 then tags the accelerometer for both buffer and poll mode, tries buffer first, fails, and doesn't fall back. The result: `HasAccelerometer` true, orientation stuck at "undefined". The rule forces poll mode |
| `91-fp6-no-ssc-sensors.rules` | nothing serves Qualcomm's sensor core (SSC) here, but iio-sensor-proxy still tags `fastrpc-adsp` for its libssc drivers. The libssc compass probe then blocks for about 100 s inside sensor discovery. A proximity claim in that window leaves proximity dead, and a second claim crashes the daemon. The rule drops the tags |
| `iio-sensor-proxy.service.d/fp6-restart.conf` | restart on failure (safety net) |

**Upstream:** the two iio-sensor-proxy bugs (no fallback from buffer to poll
mode; the claim race during libssc discovery) are generic and belong in
iio-sensor-proxy. The rules are the workaround until then.

**Tested:** all four sensor chips probe and appear in IIO (ICM-42631,
QMC6308, SPL07-003, STK36C61). Not yet checked one by one: auto-rotate, light
and proximity through `monitor-sensor`, proximity blanking during calls,
compass and barometer readings.

## Cameras

| Camera | Sensor | State |
|---|---|---|
| Main | Sony IMX896 (LYT-700C), C-PHY, DW9784 OIS/AF | streams via libcamera and PipeWire, 720p and 1080p |
| Ultra-wide | OmniVision OV13B10 | streams, same |
| Front | Samsung S5KKD1 (CCI1, address 0x3d) | streams, 1080p, with the kernel since 7.3.10-1 |

Kernel support: CAMSS for milos and the S5KKD1 and OV13B10 drivers from
`milos/`; C-PHY, IMX896, DW9784 and fixes to the rest from `catcrafts/`.

**Limits:**
- **One sensor at a time:** the sensors share one CAMSS media device, and
  switching cameras in GNOME Snapshot sometimes shows a black screen.
  Switching again or reopening Snapshot works. Confirmed outside Snapshot:
  while one rear camera streams, opening the other fails, because
  libcamera can't link its CSIPHY to the CSID in use ("Device or resource
  busy"). Closing the first camera before opening the next works. Inferred, not
  confirmed: Snapshot opens the new camera before closing the old one. If
  that's the cause, the fix belongs in Snapshot or the PipeWire libcamera
  plugin.
- **Main camera without frames:** in 2 of 22 starts the main camera delivered
  no frames and logged no error, both times right after another camera had
  closed. Not reproduced since; the cause is unknown.
- **Image quality:** Debian's libcamera (0.8.0) has no sensor helper, static
  properties or tuning file for any of the three sensors and falls back to
  `uncalibrated.yaml`. Exposure and colours can be well off, and the ultra-wide
  is soft. Catcrafts carries 16 patches on libcamera 0.7.2: helpers and
  properties for IMX896 and OV13B10, softISP autofocus, an AWB clamp. Some of
  them are already upstream merge requests by others.
- **All or none:** CAMSS registers no camera before all three sensors have
  bound, so one that fails to probe takes the others with it.

**Upstream:** libcamera (sensor helpers, softISP AF); Snapshot (close
before open, once the cause is confirmed); Linux (posting the `milos/` and `catcrafts/` camera patches).
