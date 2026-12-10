"""Build test for Smart reframe's person detection, run on GitHub's Macs with the app's own Python.

1. Apple's person detection (Vision) must load: from the app itself, and from the copy that ships
   with updates (for Macs that installed booth before it was added).
2. A real club photo (CC BY 2.0, Wikimedia Commons) becomes a 16 s video that pans across the room,
   so the DJ's position in every frame is known. booth's tracker must keep the DJ in the 9:16 crop.
Only a missing Vision fails the build; the tracking score is reported (it's a sanity check, not a gate).
"""
import json
import os
import subprocess
import sys
import tempfile
import urllib.request

PHOTO = "https://commons.wikimedia.org/wiki/Special:FilePath/Bob_Beaman_Nightclub_Munich_1.jpg?width=2400"
out = []


def say(*a):
    line = " ".join(str(x) for x in a)
    print(line, flush=True)
    out.append(line)


def main():
    import automulticam.smart as sm
    ok = sm.vision_available()
    import Vision
    say("vision: available =", ok, "from", os.path.dirname(Vision.__file__))
    if not ok:
        raise SystemExit("Vision person detection isn't available in the app")
    vend = os.path.join(os.path.dirname(sm.__file__), "_vendor_mac")
    r = subprocess.run([sys.executable, "-c", f"import sys; sys.path.insert(0, {vend!r}); import Vision; "
                        "print(Vision.__file__, hasattr(Vision, 'VNDetectHumanRectanglesRequest'))"],
                       capture_output=True, text=True)
    say("vision (copy shipped with updates):", (r.stdout or r.stderr).strip()[-200:])
    if "True" not in r.stdout:
        raise SystemExit("the Vision copy shipped with updates doesn't load")

    d = tempfile.mkdtemp(prefix="people-")
    img = os.path.join(d, "club.jpg")
    try:
        req = urllib.request.Request(PHOTO, headers={"User-Agent": "booth-build-test/1.0 (github actions)"})
        with urllib.request.urlopen(req, timeout=60) as resp, open(img, "wb") as f:
            f.write(resp.read())
    except Exception as e:  # noqa: BLE001
        say("tracking test skipped: couldn't download the test photo:", e)
        return
    pr = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=width,height,codec_name", "-of", "csv=p=0", img],
                        capture_output=True, text=True)
    say("test photo:", os.path.getsize(img), "bytes,", (pr.stdout or pr.stderr).strip())
    people = sm.detect_people([img])[0]
    say("people in the photo:", len(people), [tuple(round(v, 2) for v in p) for p in people[:8]],
        "| error:", sm.LAST.get("vision_error"), "| processor only:", sm.CPU_ONLY[0])
    try:                                    # a second opinion: faces
        import Vision
        from Foundation import NSURL
        fr = Vision.VNDetectFaceRectanglesRequest.alloc().init()
        h = Vision.VNImageRequestHandler.alloc().initWithURL_options_(NSURL.fileURLWithPath_(img), {})
        r = h.performRequests_error_([fr], None)
        say("faces in the photo:", len(fr.results() or []), "| ok:", r)
    except Exception as e:  # noqa: BLE001
        say("face check failed:", e)
    if not people:
        say("tracking test skipped: nobody found in the photo")
        return
    dj = max(people, key=lambda p: p[3] * p[4])          # the biggest, surest person: the DJ in front
    probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
                            "-of", "json", img], capture_output=True, text=True)
    st = json.loads(probe.stdout)["streams"][0]
    S = 2880 / st["width"]                                 # scale the photo to 2880 wide
    ih = int(round(st["height"] * S / 2)) * 2
    if ih < 1080:
        say("tracking test skipped: photo too short")
        return
    px = dj[0] * 2880
    lo, hi = max(0.0, px - 1920 * 0.85), min(2880 - 1920.0, px - 1920 * 0.15)
    if hi <= lo:
        lo = hi = min(max(0.0, px - 960), 960.0)
    y0 = int(min(max(0, dj[1] * ih - 540), ih - 1080))
    mid, amp = (lo + hi) / 2, (hi - lo) / 2
    vid = os.path.join(d, "pan.mp4")
    vf = (f"scale=2880:{ih},crop=1920:1080:x='{mid:.1f}+{amp:.1f}*sin(2*PI*t/8)':y={y0},format=yuv420p")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-i", img, "-vf", vf, "-t", "16", "-r", "25",
                    "-c:v", "libx264", "-preset", "veryfast", vid], check=True)
    import math
    from automulticam.media import probe as mprobe
    from automulticam.project import Clip
    info = mprobe(vid)
    clip = Clip(info=info, tl_start=0.0, src_in=0.0, duration=info.duration)
    cw = 1080 * 9 / 16 / 1920

    def score(use_people):
        sm.OPTS["people"] = use_people
        keys = sm.track_subject(clip, 0.0, info.duration - 0.05, 9 / 16)
        inside = n = 0
        for i in range(int(info.duration * 25) - 2):
            t = i / 25
            truth = (px - (mid + amp * math.sin(2 * math.pi * t / 8))) / 1920
            k = next((j for j in range(1, len(keys)) if keys[j][0] >= t), len(keys) - 1)
            (ta, xa), (tb, xb) = keys[k - 1], keys[k]
            x = xa + (xb - xa) * ((t - ta) / (tb - ta) if tb > ta else 0)
            centre = x * (1 - cw) + cw / 2
            inside += abs(truth - centre) < cw / 2 * 0.8
            n += 1
        return inside / max(1, n), sm.LAST.get("people")

    m, _ = score(False)
    p, used = score(True)
    say(f"tracking: DJ in the 9:16 frame {p * 100:.0f}% with person detection (used: {used}), "
        f"{m * 100:.0f}% with motion only")


if __name__ == "__main__":
    try:
        main()
    finally:
        with open(os.environ.get("PEOPLE_LOG", "/dev/null"), "w") as f:
            f.write("\n".join(out) + "\n")
