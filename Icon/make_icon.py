"""Draws the three app icon layers (back, middle, front) as SVG and renders
them into Assets.xcassets with headless Chrome.  Run: python3 Icon/make_icon.py"""
import json, math, pathlib, random, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
STACK = ROOT / "SpaceStation/Assets.xcassets/AppIcon.solidimagestack"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

DEFS = """<defs>
<radialGradient id="sky" cx=".5" cy=".72" r=".8"><stop offset="0" stop-color="#3b2a9c"/><stop offset=".45" stop-color="#191552"/><stop offset="1" stop-color="#060618"/></radialGradient>
<radialGradient id="neb"><stop offset="0" stop-color="#ff5fa8" stop-opacity=".5"/><stop offset="1" stop-color="#ff5fa8" stop-opacity="0"/></radialGradient>
<radialGradient id="neb2"><stop offset="0" stop-color="#23c8ff" stop-opacity=".42"/><stop offset="1" stop-color="#23c8ff" stop-opacity="0"/></radialGradient>
<radialGradient id="earth" cx=".5" cy=".5" r=".5"><stop offset=".6" stop-color="#0a2a7a"/><stop offset=".9" stop-color="#1465d8"/><stop offset=".985" stop-color="#46c3ff"/><stop offset="1" stop-color="#c9f6ff"/></radialGradient>
<radialGradient id="sun"><stop offset="0" stop-color="#fff"/><stop offset=".14" stop-color="#fff3cf"/><stop offset=".4" stop-color="#ffb35c" stop-opacity=".55"/><stop offset="1" stop-color="#ff7a4a" stop-opacity="0"/></radialGradient>
<radialGradient id="hull" cx=".36" cy=".26" r=".85"><stop offset="0" stop-color="#fff"/><stop offset=".5" stop-color="#e6e9f6"/><stop offset=".82" stop-color="#a5abd2"/><stop offset="1" stop-color="#6d70ab"/></radialGradient>
<radialGradient id="glass" cx=".5" cy=".85" r=".95"><stop offset="0" stop-color="#1f6fae"/><stop offset=".5" stop-color="#0d2660"/><stop offset="1" stop-color="#070c2c"/></radialGradient>
<linearGradient id="ring" x1="0" x2="1"><stop offset="0" stop-color="#ff9d6e"/><stop offset=".45" stop-color="#ff6b5b"/><stop offset="1" stop-color="#d93a6c"/></linearGradient>
<linearGradient id="ringback" x1="0" x2="1"><stop offset="0" stop-color="#a8405a"/><stop offset="1" stop-color="#7a2458"/></linearGradient>
<linearGradient id="cell" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6db4ff"/><stop offset=".5" stop-color="#2f62e6"/><stop offset="1" stop-color="#2436a8"/></linearGradient>
<radialGradient id="dome" cx=".4" cy=".2" r=".9"><stop offset="0" stop-color="#d8ffff"/><stop offset="1" stop-color="#27bfe8"/></radialGradient>
<filter id="glow" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="9" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter>
<filter id="soft" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="22"/></filter>
<clipPath id="planet"><circle cx="512" cy="1420" r="680"/></clipPath>
</defs>"""

def back():
    rng = random.Random(7)
    stars = "".join(
        f'<circle cx="{rng.uniform(0,1024):.0f}" cy="{rng.uniform(0,760):.0f}" r="{rng.choice([1.6,2,2.4,3.4])}" '
        f'fill="{rng.choice(["#fff","#cfe6ff","#ffe3c4"])}" opacity="{rng.uniform(.45,1):.2f}"/>' for _ in range(95))
    def sparkle(x, y, r):
        k = r * .12
        return (f'<path filter="url(#glow)" fill="#fff" d="M{x} {y-r}Q{x+k} {y-k} {x+r} {y}Q{x+k} {y+k} {x} {y+r}'
                f'Q{x-k} {y+k} {x-r} {y}Q{x-k} {y-k} {x} {y-r}Z"/>')
    return f"""<rect width="1024" height="1024" fill="url(#sky)"/>
<ellipse cx="250" cy="330" rx="380" ry="260" fill="url(#neb2)"/><ellipse cx="800" cy="300" rx="360" ry="300" fill="url(#neb)"/>
{stars}{sparkle(212,250,30)}{sparkle(800,212,24)}{sparkle(640,96,16)}
<circle cx="512" cy="1420" r="694" fill="#4fd0ff" opacity=".75" filter="url(#soft)"/>
<circle cx="512" cy="1420" r="680" fill="url(#earth)"/>
<g clip-path="url(#planet)" fill="#45d694" opacity=".55">
<path d="M250 812q60-34 128-20q40 14 10 44q-50 14-40 52q-60 40-120 8q-40-50 22-84z"/>
<path d="M560 790q70-22 128 6q56 34 6 62q-34 52-92 34q-20-34-56-46q-26-36 14-56z"/></g>
<g clip-path="url(#planet)" stroke="#fff" stroke-linecap="round" fill="none" opacity=".5" stroke-width="13">
<path d="M330 868q90-34 190-14"/><path d="M620 912q80-22 150 0"/><path d="M420 940q50-12 110 0"/></g>
<circle cx="806" cy="800" r="210" fill="url(#sun)"/>"""

TILT = 'transform="translate(512 474) rotate(-10)"'
RX, RY, RING_TILT = 336, 92, -14

def ring_half(front):
    sweep = 0 if front else 1
    arc = f"M{-RX} 0A{RX} {RY} 0 0 {sweep} {RX} 0"
    body = "url(#ring)" if front else "url(#ringback)"
    out = f'<g transform="rotate({RING_TILT}) translate(0 26)" fill="none" stroke-linecap="round">'
    if front:
        out += f'<path d="{arc}" stroke="#3a1250" stroke-opacity=".35" stroke-width="52" transform="translate(0 9)"/>'
    out += f'<path d="{arc}" stroke="{body}" stroke-width="46"/>'
    if front:
        out += f'<path d="{arc}" stroke="#ffd9bd" stroke-opacity=".8" stroke-width="7" transform="translate(0 -12)"/>'
        for deg, colour in [(158, "#7dfcff"), (124, "#ffe27a"), (90, "#7dfcff"), (56, "#ffe27a"), (22, "#7dfcff")]:
            a = math.radians(deg)
            out += f'<circle cx="{RX*math.cos(a):.1f}" cy="{RY*math.sin(a)+2:.1f}" r="11" fill="{colour}" filter="url(#glow)"/>'
    return out + "</g>"

def middle():
    wings = ""
    for s in (-1, 1):
        x = 226 if s > 0 else -396
        wings += f'<rect x="{min(s*150, s*240)}" y="-52" width="90" height="20" rx="8" fill="#9aa0cc"/>'
        wings += f'<rect x="{x}" y="-124" width="170" height="164" rx="20" fill="#e9ecfb"/>'
        for c in range(3):
            for r in range(3):
                wings += f'<rect x="{x+13+c*49.5:.1f}" y="{-111+r*47.5:.1f}" width="45" height="43" rx="6" fill="url(#cell)"/>'
        wings += f'<path d="M{x+20} -20L{x+104} -111h34L{x+20} 16z" fill="#fff" opacity=".2"/>'
    return f"<g {TILT}>{wings}{ring_half(False)}</g>"

def front():
    return f"""<g {TILT}>
<path d="M0 -190V-262" stroke="#b9bfe2" stroke-width="13" stroke-linecap="round"/>
<circle cy="-276" r="22" fill="#ff4f6d" filter="url(#glow)"/><circle cx="-6" cy="-283" r="6" fill="#fff" opacity=".9"/>
<path d="M-84 -166a84 66 0 0 1 168 0z" fill="url(#dome)"/>
<circle r="196" fill="url(#hull)"/>
<path d="M-128 -122q38 -38 88 -48" stroke="#fff" stroke-width="13" stroke-linecap="round" fill="none"/>
<rect x="-146" y="-104" width="292" height="164" rx="82" fill="#8a90c4"/>
<rect x="-134" y="-93" width="268" height="142" rx="71" fill="url(#glass)"/>
<g fill="#7dfcff" filter="url(#glow)"><rect x="-74" y="-62" width="36" height="58" rx="18"/><rect x="38" y="-62" width="36" height="58" rx="18"/></g>
<g stroke="#7dfcff" stroke-linecap="round" fill="none"><path d="M-24 4q24 24 48 0" stroke-width="24" opacity=".18"/><path d="M-24 4q24 24 48 0" stroke-width="10"/></g>
<ellipse cx="-92" cy="8" rx="19" ry="11" fill="#ff7fa8" opacity=".85"/><ellipse cx="92" cy="8" rx="19" ry="11" fill="#ff7fa8" opacity=".85"/>
<path d="M-104 -56q14 -24 44 -28" stroke="#fff" stroke-width="10" stroke-linecap="round" fill="none" opacity=".65"/>
{ring_half(True)}</g>"""

def render(body, png):
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{DEFS}{body}</svg>'
    with tempfile.TemporaryDirectory() as tmp:
        page = pathlib.Path(tmp) / "layer.html"
        page.write_text(f"<style>*{{margin:0}}svg{{display:block}}</style>{svg}")
        subprocess.run([CHROME, "--headless", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={tmp}/p",
                        "--default-background-color=00000000", "--force-device-scale-factor=1",
                        "--window-size=1024,1024", f"--screenshot={png}", page.as_uri()],
                       check=True, capture_output=True, timeout=40)

def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data | {"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")

if __name__ == "__main__":
    if len(sys.argv) > 1:   # preview: all layers together, cropped to a circle
        both = back() + middle() + front()
        render('<clipPath id="c"><circle cx="512" cy="512" r="512"/></clipPath>'
               f'<g clip-path="url(#c)">{both}</g>', sys.argv[1])
        sys.exit()
    layers = {"Front": front, "Middle": middle, "Back": back}
    write_json(STACK / "Contents.json", {"layers": [{"filename": f"{n}.solidimagestacklayer"} for n in layers]})
    for name, draw in layers.items():
        layer = STACK / f"{name}.solidimagestacklayer"
        write_json(layer / "Contents.json", {})
        write_json(layer / "Content.imageset/Contents.json",
                   {"images": [{"filename": f"{name.lower()}.png", "idiom": "vision", "scale": "2x"}]})
        render(draw(), layer / f"Content.imageset/{name.lower()}.png")
