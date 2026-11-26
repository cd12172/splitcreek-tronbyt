"""
EvCharger: BMW X5 charging status from the Emporia charger, on the Tronbyt.

Shown only while the car is plugged in; otherwise main() returns [] and the
server skips the app in the rotation, so the installation can stay enabled.

  Charging        "Charging", X5, live current in amps, moving bar
  Plugged in      "Plugged in", X5, grey "0A" (no current flowing)
  Charger error   "Charger error", X5, red "!"

The Emporia integration has no current sensor, so amps are derived from the
power sensor: W / 240 V, rounded to a whole amp. The configured charge-rate
limit (number.split_creek_charger_charge_rate) is deliberately not shown.

The Emporia status sensor keeps saying "charging" after the car stops drawing
power (full, or the car's own schedule), so "Charging" also needs real power
on the power sensor. The charger does not know the car's state of charge, so
no battery level is shown.

Data comes from Reactor's HTTP API (same as apps/printer and
apps/spotify-now-playing); nothing is written and no token is needed.

Config (optional, for previews/tests):
  demo=charging|idle|error|unplugged   sample values, no network call
  plugged_entity=<id>                  Reactor entity ids to read instead of
  status_entity=<id>                   the defaults
  power_entity=<id>
"""

load("http.star", "http")
load("render.star", "render")

REACTOR = "http://192.168.1.160:8111/api/v1/entity/hass>"
PLUGGED = "binary_sensor_split_creek_charger_plugged_in"
STATUS = "sensor_split_creek_charger_status"
POWER = "sensor_split_creek_charger_power"

TTL = 30  # seconds; the charger reports once a minute
MIN_CHARGING_W = 100  # below this the car is not really charging
VOLTS = 240.0  # nominal supply; the charger reports power, not current

WHITE = "#ffffff"
GREEN = "#2ee66b"
DIM_GREEN = "#0b3d1c"
GREY = "#9c9c9c"
RED = "#ff4040"

# 26 x 13 side view of an X5-style SUV, nose to the right (own drawing, no
# badge). b = body, w = glass, p = pillar, c = lower cladding, k = tyre,
# h = hub, t = tail light, y = headlight.
SUV = [
    "....bbbbbbbbbbbbbb........",
    "...bwwwwpwwwwpwwwwb.......",
    "..bbwwwwpwwwwpwwwwwb......",
    "..bbwwwwpwwwwpwwwwwwb.....",
    ".bbbbbbbbbbbbbbbbbbbbbbbb.",
    "tbbbbbbbbbbbbbbbbbbbbbbbyy",
    "tbbbbbbbbbbbbbbbbbbbbbbbbb",
    "bbbbbbbbbbbbbbbbbbbbbbbbbb",
    "bbkkkkkkbbbbbbbbbbkkkkkkbb",
    "ckkkkkkkkcccccccckkkkkkkkc",
    ".kkkhhkkk........kkkhhkkk.",
    "..kkkkkk..........kkkkkk..",
    "...kkkk............kkkk...",
]
SUV_COLORS = {
    "b": "#dfe4ea",
    "w": "#16324f",
    "p": "#8a9099",
    "c": "#4a4f57",
    "k": "#6a6a6a",
    "h": "#c8c8c8",
    "t": "#ff3030",
    "y": "#ffe066",
}

def state_of(entity):
    """HA state string of a Reactor hass entity, or None if it can't be read."""
    resp = http.get(REACTOR + entity, ttl_seconds = TTL)
    if resp.status_code != 200:
        return None
    attrs = resp.json().get("attributes") or {}
    state = (attrs.get("x_hass") or {}).get("state")
    if state == None:
        return None
    return str(state)

def watts(s):
    """Sensor state as a number; None for unavailable/unknown/garbage."""
    s = (s or "").strip()
    if s == "" or not s.replace(".", "", 1).isdigit():
        return None
    return float(s)

def amps_text(w):
    return "%dA" % int(w / VOLTS + 0.5)

def pixmap(rows, palette):
    """Pixel art from strings: one Box per run of equal characters."""
    out = []
    for row in rows:
        cells = []
        start = 0
        for i in range(1, len(row) + 1):
            if i == len(row) or row[i] != row[start]:
                color = palette.get(row[start])
                if color:
                    cells.append(render.Box(width = i - start, height = 1, color = color))
                else:
                    cells.append(render.Box(width = i - start, height = 1))
                start = i
        out.append(render.Row(children = cells))
    return render.Column(children = out)

def flow_bar():
    """Pulses running left to right along a dim track: power flowing in."""
    period = 16
    pulse = 6
    frames = []
    for f in range(period):
        layers = [render.Box(width = 64, height = 3, color = DIM_GREEN)]
        for k in range(-1, 4):
            x0 = max(f + k * period, 0)
            x1 = min(f + k * period + pulse, 64)
            if x1 > x0:
                layers.append(render.Padding(
                    pad = (x0, 0, 0, 0),
                    child = render.Box(width = x1 - x0, height = 3, color = GREEN),
                ))
        frames.append(render.Stack(children = layers))
    return render.Animation(children = frames)

def read(config):
    """Returns (mode, watts); mode is charging, idle, error or None (hide)."""
    demo = config.get("demo")
    if demo:
        if demo in ("charging", "1"):
            return "charging", 10940.0
        if demo in ("idle", "error"):
            return demo, 0.0
        return None, None

    plugged = state_of(config.get("plugged_entity") or PLUGGED)
    if plugged != "on":
        return None, None  # off, unavailable, unknown or unreachable

    status = state_of(config.get("status_entity") or STATUS)
    if status == "error":
        return "error", 0.0
    if status not in ("charging", "plugged_in_idle"):
        return None, None  # not_plugged_in, unavailable, unknown, anything new

    w = watts(state_of(config.get("power_entity") or POWER))
    if status == "charging" and w != None and w >= MIN_CHARGING_W:
        return "charging", w
    return "idle", 0.0

def main(config):
    mode, w = read(config)
    if mode == None:
        return []

    if mode == "charging":
        color = GREEN
        title = "Charging"
        figure = render.Text(amps_text(w), font = "10x20", color = WHITE)
        bottom = flow_bar()
    elif mode == "error":
        color = RED
        title = "Charger error"
        figure = render.Text("!", font = "10x20", color = RED)
        bottom = render.Box(width = 64, height = 3, color = "#3d0b0b")
    else:
        color = WHITE
        title = "Plugged in"
        figure = render.Text("0A", font = "10x20", color = GREY)
        bottom = render.Box(width = 64, height = 3, color = "#202020")

    return render.Root(
        delay = 70,
        child = render.Column(
            expanded = True,
            main_align = "space_between",
            cross_align = "center",
            children = [
                render.Text(title, font = "tb-8", color = color),
                render.Row(
                    expanded = True,
                    main_align = "space_evenly",
                    cross_align = "center",
                    children = [
                        pixmap(SUV, SUV_COLORS),
                        figure,
                    ],
                ),
                bottom,
            ],
        ),
    )
