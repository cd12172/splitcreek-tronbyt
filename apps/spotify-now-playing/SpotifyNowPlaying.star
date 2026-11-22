"""
SpotifyNowPlaying: what Spotify is playing, on the Tronbyt.

Shows album art, track title, artist and album from Home Assistant's Spotify
entity (media_player.spotify_christopher). Renders nothing (the server skips the
app) unless that entity's state is "playing". Reactor adds/removes this app from
the rotation via the installation's HA enable switch; this app only draws.

Data comes from Reactor's HTTP API (same as apps/printer/PrintStatus.star); the
album art comes from HA's media_player proxy using the entity_picture path, which
carries the entity's own access token, so no HA token is stored here.

Config (optional, for previews/tests):
  demo=1        render sample values without any network call
  entity=<id>   Reactor entity id to read instead of the default
"""

load("http.star", "http")
load("render.star", "render")

REACTOR = "http://192.168.1.160:8111/api/v1/entity/hass>"
HA = "http://192.168.1.112:8123"
ENTITY = "media_player_spotify_christopher"

STATE_TTL = 10  # seconds; keeps track changes prompt without hammering Reactor
ART_TTL = 3600  # the art URL changes with the track (cache=...), so bytes are stable

# tom-thumb is 4 px per character and a marquee cycle is text_width + width - 1
# frames; 60 characters still completes one pass inside pixlet's 300-frame cap.
MAX_LINE = 60
ART = 32
TEXT_W = 64 - ART - 2

WHITE = "#ffffff"
GREEN = "#1db954"
GREY = "#9c9c9c"

def now_playing(entity):
    """Returns the HA attribute dict plus "state", or None if unavailable."""
    resp = http.get(REACTOR + entity, ttl_seconds = STATE_TTL)
    if resp.status_code != 200:
        return None
    attrs = resp.json().get("attributes", {})
    d = dict(attrs.get("x_hass_attr") or {})
    d["state"] = (attrs.get("x_hass") or {}).get("state", "")
    return d

def looks_like_image(body):
    """JPEG or PNG magic bytes; anything else would abort render.Image."""
    if len(body) < 50:
        return False
    head = list(body[0:4].elem_ords())
    return head[0:3] == [255, 216, 255] or head == [137, 80, 78, 71]

def album_art(picture):
    if not picture:
        return None
    url = picture if picture.startswith("http") else HA + picture
    resp = http.get(url, ttl_seconds = ART_TTL)
    if resp.status_code != 200:
        return None
    body = resp.body()
    return body if looks_like_image(body) else None

def line(s, color):
    s = str(s or "")
    if len(s) > MAX_LINE:
        s = s[:MAX_LINE]
    return render.Marquee(
        width = TEXT_W,
        child = render.Text(s, font = "tom-thumb", color = color),
    )

def main(config):
    if config.get("demo") == "1":
        d = {
            "state": "playing",
            "media_title": "Wagon Wheel",
            "media_artist": "Darius Rucker",
            "media_album_name": "True Believers",
        }
        img = None
    else:
        d = now_playing(config.get("entity") or ENTITY)
        if d == None or d["state"] != "playing":
            return []
        img = album_art(d.get("entity_picture"))

    if img:
        left = render.Image(src = img, width = ART, height = ART)
    else:
        left = render.Box(
            width = ART,
            height = ART,
            color = "#202020",
            child = render.Circle(color = GREEN, diameter = 14),
        )

    return render.Root(
        child = render.Row(
            children = [
                left,
                render.Box(width = 2, height = 32),
                render.Column(
                    expanded = True,
                    main_align = "space_evenly",
                    children = [
                        line(d.get("media_title") or "Spotify", WHITE),
                        line(d.get("media_artist"), GREEN),
                        line(d.get("media_album_name"), GREY),
                    ],
                ),
            ],
        ),
    )
