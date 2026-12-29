#!/usr/bin/env bash
# tests/run.sh: every painter and the front door end to end, against stand-in CLIs.
#
# Nothing real is called and no plan is spent: tests/stubs/{codex,agy,grok} replay what the
# real CLIs print and write real image files. Everything runs on a minimal PATH of symlinks
# with no sips and no timeout, like stock Linux (and stock macOS for timeout).
#
#   bash tests/run.sh                              sips hidden
#   SUBPOWERS_TEST_SIPS=1 bash tests/run.sh        the host's sips on that PATH too (macOS)
#   SUBPOWERS_TEST_NO_PILLOW=1 bash tests/run.sh   Pillow hidden from every python3 it starts
#
# Exit 0 when every check passes.
set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bin="$repo/bin"; stubs="$repo/tests/stubs"
# Physical path: install.sh compares HOME against `pwd -P`.
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/subpowers-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$T"' EXIT
export PYTHONDONTWRITEBYTECODE=1

tools="bash sh env python3 perl cat cp mv rm ln mkdir mktemp dirname basename readlink date grep sed awk tr wc head tail ls find sort touch chmod sleep tar uname cut"
mkpath() {  # mkpath DIR [stub...]: symlinks to the basic tools plus the named stand-in CLIs
  local d="$1" t p; shift; mkdir -p "$d"
  for t in $tools; do p="$(type -P "$t" 2>/dev/null)" && ln -sf "$p" "$d/$t"; done
  for t in "$@"; do ln -sf "$stubs/$t" "$d/$t"; done
}
mkpath "$T/path" codex agy grok curl higgsfield
if [[ -n "${SUBPOWERS_TEST_SIPS:-}" ]] && p="$(type -P sips)"; then ln -sf "$p" "$T/path/sips"; fi
mkpath "$T/path-nosips" codex agy grok curl higgsfield
mkpath "$T/path-noclis"
mkdir -p "$T/nopil/PIL"
echo 'raise ImportError("Pillow hidden by tests/run.sh")' >"$T/nopil/PIL/__init__.py"
for d in path path-nosips path-noclis; do
  if [[ -e "$T/$d/sips" && "$d" != path ]] || [[ -e "$T/$d/timeout" ]]; then echo "setup: sips or timeout leaked into $d" >&2; exit 2; fi
done

pass=0; fail=0; failed=""; n=0; cur=""; rc=0; took=0
P="$T/path"; PYP=""
[[ -n "${SUBPOWERS_TEST_NO_PILLOW:-}" ]] && PYP="$T/nopil"

newcase() {  # newcase NAME: a fresh HOME, TMPDIR and stub logs
  cur="$1"; n=$((n+1)); C="$T/case$n"
  mkdir -p "$C/home" "$C/tmp" "$C/out"
  : >"$C/stub.log"; : >"$C/paints"
  echo "$cur"
}
run() {  # run [VAR=value...] CMD...: CMD in the case sandbox, bounded to $BOUND s; sets rc, took, $C/stdout, $C/stderr
  local t0; t0=$(date +%s)
  ( perl -e 'alarm shift; exec @ARGV' "${BOUND:-60}" \
      env -i HOME="$C/home" PATH="$P" TMPDIR="$C/tmp" STUB_LOG="$C/stub.log" STUB_PAINTS="$C/paints" \
        SUBPOWERS_NO_AUTOUPDATE=1 PYTHONDONTWRITEBYTECODE=1 ${PYP:+"PYTHONPATH=$PYP"} "$@" \
      >"$C/stdout" 2>"$C/stderr" </dev/null; exit $? ) 2>/dev/null   # a second command keeps the kill notice in here
  rc=$?; took=$(( $(date +%s) - t0 ))
}
ok()  { pass=$((pass+1)); printf '  ok    %s\n' "$1"; }
bad() { fail=$((fail+1)); failed="${failed}  ${cur}: $1
"; printf '  FAIL  %s\n' "$1"; }
check() { local what="$1"; shift; if "$@"; then ok "$what"; else bad "$what"; fi; }
exits() { [[ "$rc" == "$1" ]] || { echo "        exit $rc; stderr tail:"; tail -n 3 "$C/stderr" | cut -c1-160 | sed 's/^/          /'; return 1; }; }
has() { grep -qsE -- "$2" "$1"; }
hasnt() { [[ -f "$1" ]] && ! grep -qE -- "$2" "$1"; }
paints() {  # paints N [cli]: the stand-in CLIs painted exactly N images (of that CLI)
  local got; got="$(grep -c -- "${2:-.}" "$C/paints")"
  [[ "$got" == "$1" ]] || { echo "        painted $got times"; return 1; }
}
img() {  # img PATH FORMAT WxH
  local got; got="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg
f, w, h = fakeimg.dims(sys.argv[2]); print("%s %dx%d" % (f, w, h))' "$stubs" "$1" 2>/dev/null || echo missing)"
  [[ "$got" == "$2 $3" ]] || { echo "        $(basename "$1") is $got"; return 1; }
}
magic() {  # magic PATH HEX: the file starts with these bytes
  local got; got="$(python3 -c 'import sys; print(open(sys.argv[1], "rb").read(3).hex())' "$1" 2>/dev/null || echo missing)"
  [[ "$got" == "$2" ]] || { echo "        $(basename "$1") starts with $got"; return 1; }
}
printed() { [[ "$(tail -n 1 "$C/stdout")" == "$1" ]] || { echo "        printed: $(tail -n 1 "$C/stdout")"; return 1; }; }
called() { local m; m="$(grep -F -- "$1" "$C/stub.log")"; grep -qF -- "$2" <<<"$m"; }   # called <a stub call matching> <that also has>
pillow() { env -i HOME="$T" PATH="$P" ${PYP:+"PYTHONPATH=$PYP"} python3 -c 'import PIL' 2>/dev/null; }   # as the cases see it: no user site-packages

# Image ops exist when Pillow imports or sips is on the PATH. Without them a painter
# delivers its own file, in its own format and size, and says so.
OPS=""; { [[ -e "$P/sips" ]] || pillow; } && OPS=1
echo "== painters (sips $([[ -e "$P/sips" ]] && echo present || echo hidden), Pillow $(pillow && echo present || echo hidden))"

newcase "chatgpt: text to png at an asked size"
run bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
check "prints the image path" printed "$C/out/mug.png"
if [[ -n "$OPS" ]]; then check "png 1024x1024" img "$C/out/mug.png" png 1024x1024
else check "png at the painter's 1254x1254" img "$C/out/mug.png" png 1254x1254; fi
check "receipt" test -f "$C/out/mug.prompt.txt"
check "one paint" paints 1 codex
check "receipt carries token usage" has "$C/out/mug.prompt.txt" "tokens: input=25000 output=120$"

newcase "chatgpt: a helper that burns 200k input tokens is flagged"
run STUB_CODEX_INPUT_TOKENS=200000 bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "warns on stderr" has "$C/stderr" "the helper did more than paint"

newcase "chatgpt: a .jpg ask delivers JPEG bytes"
run bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.jpg"
check "exit 0" exits 0
if [[ -n "$OPS" ]]; then
  check "prints the jpg" printed "$C/out/mug.jpg"
  check "JPEG magic bytes" magic "$C/out/mug.jpg" ffd8ff
  check "receipt says it was converted" has "$C/out/mug.prompt.txt" "converted png -> jpg"
  check "signed png original kept" img "$C/out/mug.original.png" png 1254x1254
else
  check "prints the delivered png" printed "$C/out/mug.png"
  check "PNG magic bytes" magic "$C/out/mug.png" 89504e
  check "no mislabeled jpg" test ! -e "$C/out/mug.jpg"
fi
check "one paint" paints 1 codex

newcase "antigravity: text to png at an asked size"
run bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
if [[ -n "$OPS" ]]; then
  check "prints the image path" printed "$C/out/mug.png"
  check "png 1024x1024" img "$C/out/mug.png" png 1024x1024
else
  check "prints the delivered jpg" printed "$C/out/mug.jpg"
  check "jpeg 1024x1024" img "$C/out/mug.jpg" jpeg 1024x1024
fi
check "receipt" test -f "$C/out/mug.prompt.txt"
check "one paint" paints 1 agy

newcase "antigravity: 16:9 jpg cropped and resized to 1600x900"
run bash "$bin/antigravity-image" "a harbor at dawn" "$C/out/harbor.jpg" --size 1600x900
check "exit 0" exits 0
check "prints the image path" printed "$C/out/harbor.jpg"
if [[ -n "$OPS" ]]; then check "jpeg 1600x900" img "$C/out/harbor.jpg" jpeg 1600x900
else check "jpeg at the painter's 1376x768" img "$C/out/harbor.jpg" jpeg 1376x768; fi
check "receipt" test -f "$C/out/harbor.prompt.txt"
check "one paint" paints 1 agy

newcase "grok: text only, png at 1920x1080"
run bash "$bin/grok-image" "a fox on a rooftop" "$C/out/fox.png" --size 1920x1080
check "exit 0" exits 0
if [[ -n "$OPS" ]]; then
  check "prints the image path" printed "$C/out/fox.png"
  check "png 1920x1080" img "$C/out/fox.png" png 1920x1080
else
  check "prints the delivered jpg" printed "$C/out/fox.jpg"
  check "jpeg at the painter's 1376x768" img "$C/out/fox.jpg" jpeg 1376x768
fi
check "receipt" test -f "$C/out/fox.prompt.txt"
check "one paint" paints 1 grok
check "receipt labels the Imagine model as requested" has "$C/out/fox.prompt.txt" "^  image model requested: grok-imagine-image-2.0"
check "receipt claims no answering model" hasnt "$C/out/fox.prompt.txt" "^  image model:"

newcase "grok-video: a first frame becomes a clip"
fakepng="$C/first.png"; python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 1080, 1920)' "$stubs" "$fakepng"
run bash "$bin/grok-video" "the fox turns toward the camera" "$C/out/fox.mp4" --first "$fakepng" --aspect 9:16 --duration 6 --resolution 720p
check "exit 0" exits 0
check "prints the video path" printed "$C/out/fox.mp4"
check "an mp4 was delivered" has "$C/out/fox.mp4" "ftyp"
check "receipt" test -f "$C/out/fox.prompt.txt"
check "receipt names the tool" has "$C/out/fox.prompt.txt" "reference_to_video"
check "receipt records the ask" has "$C/out/fox.prompt.txt" "asked: 6s 720p 9:16"
check "one paint" paints 1 grok

newcase "grok-video: needs an image or a voice"
run bash "$bin/grok-video" "a fox" "$C/out/fox.mp4"
check "exit 2" exits 2
check "says why" has "$C/stderr" "video starts from an image"
check "no paint" paints 0 grok

newcase "grok-video: privacy mode names the fix"
run STUB_GROK_ZDR=1 bash "$bin/grok-video" "a fox" "$C/out/fox.mp4" --first "$fakepng"
check "exit 1" exits 1
check "names /privacy" has "$C/stderr" "/privacy and choose Opt in"
check "nothing delivered" test ! -e "$C/out/fox.mp4"

newcase "video: no image, so it paints a first frame, then animates it"
run bash "$bin/subpowers" video "a fox on a snowy rooftop" "$C/out/clip.mp4" --aspect 9:16
check "exit 0" exits 0
check "prints the clip path" printed "$C/out/clip.mp4"
check "a first frame was painted" test -n "$(ls "$C/out"/clip.first.* 2>/dev/null)"
check "says it painted the first frame" has "$C/stderr" "painting the first frame"
check "the clip exists" has "$C/out/clip.mp4" "ftyp"

newcase "grok: --ref edits into a 4:3 png"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 800, 600)' "$stubs" "$C/ref.png"
run bash "$bin/grok-image" "the same product on a beach" "$C/out/beach.png" --size 1024x768 --ref "$C/ref.png"
check "exit 0" exits 0
if [[ -n "$OPS" ]]; then check "png 1024x768" img "$C/out/beach.png" png 1024x768
else check "jpeg at the painter's 1184x864" img "$C/out/beach.jpg" jpeg 1184x864; fi
check "receipt" test -f "$C/out/beach.prompt.txt"
check "one paint" paints 1 grok
check "image_edit got the reference" called '"grok-paint"' '"tool": "image_edit", "aspect": "4:3", "images": 1'

newcase "reference cache: equal basenames retain distinct pixels"
mkdir -p "$C/a" "$C/b"
for folder in a b; do
  python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 64, 64, (255,0,0) if sys.argv[3]=="a" else (0,0,255))' "$stubs" "$C/$folder/ref.png" "$folder"
done
run bash "$bin/subpowers" image "two references" "$C/out/cache.png" --ref "$C/a/ref.png" --ref "$C/b/ref.png"
check "paint succeeds" exits 0
if pillow; then
  check "two cache entries with distinct pixels" python3 -c 'from PIL import Image; from pathlib import Path; import sys
pixels = {Image.open(p).getpixel((0, 0)) for p in Path(sys.argv[1]).rglob("ref.jpg")}
sys.exit(len(pixels) != 2)' "$C/home"
else
  check "no JPEG cache without decoder" test -z "$(find "$C/home" -path '*/refs-small/*' -type f)"
fi

newcase "front door: auto paints once"
run bash "$bin/subpowers" image "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "one paint in total" paints 1

echo "== think: a text answer on the same subscriptions"
newcase "think: chatgpt answers"
run bash "$bin/think" "name one color"
check "exit 0" exits 0
check "prints the answer" printed "stub answer"
check "asked codex for text, read-only, no shell" called '"codex"' '"-o"'
check "the call is read-only" called '"codex"' '"read-only"'
check "no image was painted" paints 0

newcase "think: --json-schema returns one clean JSON object"
echo '{"type":"object","properties":{"a":{"type":"integer"}},"required":["a"]}' >"$C/schema.json"
run STUB_THINK_ANSWER='Sure! ```json
{"a": 1}
```' bash "$bin/think" "give me a" --json-schema "$C/schema.json"
check "exit 0" exits 0
check "prints only the object" printed '{"a": 1}'
check "codex was held to the schema" called '"codex"' '"--output-schema"'

newcase "think: an answer that is not JSON fails loudly"
echo '{"type":"object","properties":{"a":{"type":"integer"}},"required":["a"]}' >"$C/schema.json"
run STUB_THINK_ANSWER='no json here' bash "$bin/think" "give me a" --json-schema "$C/schema.json" --thinker chatgpt
check "exit 1" exits 1
check "says why" has "$C/stderr" "did not answer with valid JSON"

newcase "think: ChatGPT logged out, Google answers"
run STUB_CODEX_LOGGED_OUT=1 bash "$bin/think" "name one color"
check "exit 0" exits 0
check "antigravity answered" called '"agy-think"' 'stub answer'
check "says who answered" has "$C/stderr" "antigravity answered"

newcase "think: nothing connected"
P="$T/path-noclis" run bash "$bin/think" "name one color"
check "exit 3" exits 3
check "points at doctor" has "$C/stderr" "subpowers doctor"

echo "== stopmotion: frames painted from frame 1, then a clip"
mkpath "$T/path-ff" codex agy grok curl ffmpeg
if [[ -n "${SUBPOWERS_TEST_SIPS:-}" ]] && p="$(type -P sips)"; then ln -sf "$p" "$T/path-ff/sips"; fi

newcase "stopmotion: plans 4 frames, paints frame 1, then 3 from it, makes an mp4"
P="$T/path-ff" run bash "$bin/subpowers" stopmotion "a paper boat crosses a wooden desk" "$C/out/boat.mp4" --frames 4 --fps 4
check "exit 0" exits 0
check "prints the clip" printed "$C/out/boat.mp4"
check "the clip exists" has "$C/out/boat.mp4" "ftyp"
check "four frames painted" paints 4 codex
check "four frame files" test "$(ls "$C/out/boat.frames"/frame-0[1-4].png 2>/dev/null | wc -l | tr -d ' ')" = 4
check "the plan was asked for exactly 4 frames" called '"codex"' 'exactly 4 frames'
check "the plan is kept" has "$C/out/boat.frames/plan.txt" "stub frame 4"
check "the planner is told never to draw the path" called '"codex"' 'no dotted lines, paths, arrows or marks'
check "every frame is told to add no marks" has "$C/out/boat.frames/frame-03.prompt.txt" "no lines, paths, arrows or marks"
check "frame 2 was painted from frame 1" has "$C/out/boat.frames/frame-02.prompt.txt" "references: 1 .*frame-01"
check "frame 4 was painted from frame 1" has "$C/out/boat.frames/frame-04.prompt.txt" "references: 1 .*frame-01"
check "encoded for every phone" called '"ffmpeg"' '"yuv420p"'
check "starts playing before it downloads" called '"ffmpeg"' '"+faststart"'
check "encodes an image sequence, never the concat demuxer (the cut guard's line)" called '"ffmpeg"' '"-framerate"'
check "no concat anywhere" hasnt "$C/stub.log" '"concat"'
check "receipt names the door" has "$C/out/boat.prompt.txt" "door: subpowers stopmotion \(chatgpt\)"
check "receipt keeps the concept" has "$C/out/boat.prompt.txt" "a paper boat crosses a wooden desk"
check "indexed in the library" has "$C/home/.subpowers/library.jsonl" "boat.mp4"
if pillow; then check "a looping webp too" magic "$C/out/boat.webp" 524946; fi

newcase "stopmotion --chain: each frame is painted from the one before"
P="$T/path-ff" run bash "$bin/subpowers" stopmotion "a paper boat crosses a wooden desk" "$C/out/boat.mp4" --frames 3 --chain
check "exit 0" exits 0
check "frame 3 was painted from frame 2" has "$C/out/boat.frames/frame-03.prompt.txt" "references: 1 .*frame-02"
check "receipt says chained" has "$C/out/boat.prompt.txt" "mode: chained"

newcase "angles: one photo, 4 camera setups planned, each shot painted from the one before"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 1080, 1920)' "$stubs" "$C/me.png"
run bash "$bin/subpowers" angles "Luis at his desk editing a reel" "$C/out/pack" --ref "$C/me.png" --shots 4
check "exit 0" exits 0
check "four angles painted" paints 4 codex
check "the plan was asked for exactly 4 camera setups" called '"codex"' 'exactly 4 camera setups'
check "the planner is told to change only the camera" called '"codex"' 'Change ONLY the camera'
check "the plan is kept" has "$C/out/pack/plan.txt" "stub shot 4"
check "shot 3 was painted from shot 2" has "$C/out/pack/angle-03.prompt.txt" "references: 2 .*angle-02.*me\."
check "shot 3 keeps the photo of the person" has "$C/out/pack/angle-03.prompt.txt" "references: 2 .*me\."
check "receipt says chained" has "$C/out/pack/angles.prompt.txt" "mode: chained"
check "receipt keeps the subject" has "$C/out/pack/angles.prompt.txt" "Luis at his desk editing a reel"
check "says 4 of 4" has "$C/stderr" "4 of 4 angles painted"

newcase "angles --anchor: every shot painted from shot 1"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 1080, 1920)' "$stubs" "$C/me.png"
run bash "$bin/subpowers" angles "Luis at his desk" "$C/out/pack" --ref "$C/me.png" --shots 3 --anchor
check "exit 0" exits 0
check "shot 3 was painted from shot 1" has "$C/out/pack/angle-03.prompt.txt" "references: 2 .*angle-01"
check "receipt says anchored" has "$C/out/pack/angles.prompt.txt" "mode: anchored"

newcase "angles: needs a photo to start from"
run bash "$bin/subpowers" angles "Luis at his desk" "$C/out/pack"
check "exit 2" exits 2
check "says to add a photo" has "$C/stderr" "starts from a photo"
check "nothing painted" paints 0

newcase "angles --plan: your own camera list, no planner call"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 1080, 1920)' "$stubs" "$C/me.png"
printf 'wide shot from the doorway\nclose-up of hands on the keyboard\n' >"$C/angles.txt"
run bash "$bin/subpowers" angles "Luis at his desk" "$C/out/pack" --ref "$C/me.png" --plan "$C/angles.txt"
check "exit 0" exits 0
check "two shots, one per line" paints 2 codex
check "no planner call" hasnt "$C/stub.log" '"codex-think"'

newcase "storyboard --chain: each shot painted from the one before, in order"
printf 'a fox wakes up\na fox finds a scarf\na fox wears the scarf\n' >"$C/shots.txt"
run bash "$bin/subpowers" storyboard "$C/shots.txt" "$C/out/board" --painter chatgpt --chain
check "exit 0" exits 0
check "3 of 3 shots" has "$C/stderr" "3 of 3 shots painted"
check "shot 3 was painted from shot 2" has "$C/out/board/shot-03.prompt.txt" "references: 1 .*shot-02"
check "shot 1 has no previous shot" hasnt "$C/out/board/shot-01.prompt.txt" "references: 1 .*shot-"

newcase "refs --kind style: a named look, painted as look only"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 800, 800)' "$stubs" "$C/look.png"
run bash "$bin/subpowers" refs add ryan-gym-grade --kind style "$C/look.png"
check "exit 0" exits 0
check "the set is marked style" has "$C/home/.subpowers/refs/ryan-gym-grade/.kind" "^style$"
run bash "$bin/subpowers" image "a kettlebell on a gym floor" "$C/out/kb.png" --refs ryan-gym-grade --painter chatgpt
check "exit 0" exits 0
check "the look is passed as a reference" has "$C/out/kb.prompt.txt" "references: 1"
check "the painter is told to copy the look, never the subject" has "$C/out/kb.prompt.txt" "Never copy their subject"

newcase "refs: a person set adds no style line"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 800, 800)' "$stubs" "$C/face.png"
run bash "$bin/subpowers" refs add pat "$C/face.png"
run bash "$bin/subpowers" image "pat at a desk" "$C/out/pat.png" --refs pat --painter chatgpt
check "exit 0" exits 0
check "no style line" hasnt "$C/out/pat.prompt.txt" "Never copy their subject"

newcase "refs --kind style: at most 10 references"
for i in $(seq 1 11); do python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 64, 64)' "$stubs" "$C/s$i.png"; done
run bash "$bin/subpowers" refs add big --kind style $(for i in $(seq 1 11); do printf '%s ' "$C/s$i.png"; done)
check "exit 2" exits 2

newcase "angles: a failed middle shot; the next one chains from the last real shot and says so"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 1080, 1920)' "$stubs" "$C/me.png"
printf 'FIRSTCAM wide\nSECONDCAM close-up\nTHIRDCAM overhead\n' >"$C/angles.txt"
run STUB_CODEX_FAIL_MATCH=SECONDCAM bash "$bin/subpowers" angles "Luis at his desk" "$C/out/pack" --ref "$C/me.png" --plan "$C/angles.txt"
check "exit 0" exits 0
check "says 2 of 3" has "$C/stderr" "2 of 3 angles painted"
check "shot 3 was painted from shot 1, the last real shot" has "$C/out/pack/angle-03.prompt.txt" "references: 2 .*angle-01"
check "shot 3 is told its reference is shot 1" has "$C/out/pack/angle-03.prompt.txt" "reference image is shot 1 of this pack"
check "shot 3 keeps its own camera setup" has "$C/out/pack/angle-03.prompt.txt" "THIRDCAM"

newcase "angles: a leftover file from an earlier run never counts as this run's shot"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 1080, 1920)' "$stubs" "$C/me.png"
mkdir -p "$C/out/pack"; python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 64, 64)' "$stubs" "$C/out/pack/angle-02.jpg"
printf 'FIRSTCAM wide\nSECONDCAM close-up\nTHIRDCAM overhead\n' >"$C/angles.txt"
run STUB_CODEX_FAIL_MATCH=SECONDCAM bash "$bin/subpowers" angles "Luis at his desk" "$C/out/pack" --ref "$C/me.png" --plan "$C/angles.txt"
check "exit 0" exits 0
check "says 2 of 3, not 3" has "$C/stderr" "2 of 3 angles painted"
check "the old file was set aside, not deleted" test -n "$(ls "$C/out/pack/.previous"/angle-02-* 2>/dev/null)"
check "shot 3 did not chain from the old file" hasnt "$C/out/pack/angle-03.prompt.txt" "references: 2 .*angle-02"

newcase "angles --plan OUTDIR/plan.txt: reusing the saved plan keeps it"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 1080, 1920)' "$stubs" "$C/me.png"
mkdir -p "$C/out/pack"; printf 'wide shot from the doorway\nclose-up of hands\n' >"$C/out/pack/plan.txt"
run bash "$bin/subpowers" angles "Luis at his desk" "$C/out/pack" --ref "$C/me.png" --plan "$C/out/pack/plan.txt"
check "exit 0" exits 0
check "two shots painted" paints 2 codex
check "the plan is still there" has "$C/out/pack/plan.txt" "close-up of hands"

newcase "storyboard --chain: a failed shot; the next one chains from the last real shot and says so"
printf 'a fox wakes up\na FAILME fox finds a scarf\na fox wears the scarf\n' >"$C/shots.txt"
run STUB_CODEX_FAIL_MATCH=FAILME bash "$bin/subpowers" storyboard "$C/shots.txt" "$C/out/board" --painter chatgpt --chain
check "exit 0" exits 0
check "2 of 3 shots" has "$C/stderr" "2 of 3 shots painted"
check "shot 3 was painted from shot 1" has "$C/out/board/shot-03.prompt.txt" "references: 1 .*shot-01"
check "shot 3 is told its reference is shot 1" has "$C/out/board/shot-03.prompt.txt" "reference image is shot 1 of this same story"

newcase "refs add: only missing files leaves the set as it was"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 800, 800)' "$stubs" "$C/face.png"
run bash "$bin/subpowers" refs add pat "$C/face.png"
run bash "$bin/subpowers" refs add pat --kind style "$C/nothere.png"
check "exit 2" exits 2
check "the person set is not turned into a style set" test ! -e "$C/home/.subpowers/refs/pat/.kind"

newcase "refs --kind style: the 10 cap counts stills already in the set"
for i in $(seq 1 11); do python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 64, 64)' "$stubs" "$C/s$i.png"; done
run bash "$bin/subpowers" refs add look --kind style $(for i in $(seq 1 6); do printf '%s ' "$C/s$i.png"; done)
check "first 6 go in" exits 0
run bash "$bin/subpowers" refs add look $(for i in $(seq 7 11); do printf '%s ' "$C/s$i.png"; done)
check "5 more would make 11: refused" exits 2
check "says how many it has" has "$C/stderr" "look has 6"

newcase "video --refs with a style set: copies the look only"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], 800, 800)' "$stubs" "$C/look.png"
run bash "$bin/subpowers" refs add grade --kind style "$C/look.png"
run bash "$bin/subpowers" video "a fox on a snowy rooftop" "$C/out/clip.mp4" --aspect 9:16 --refs grade
check "exit 0" exits 0
check "the clip is told to copy the look, never the subject" has "$C/out/clip.prompt.txt" "Never copy their subject"

newcase "stopmotion --plan: your own frame list, no planner call"
printf 'a boat at the left edge of a desk\nthe boat in the middle\n\nthe boat at the right edge\n' >"$C/plan.txt"
P="$T/path-ff" run bash "$bin/subpowers" stopmotion "boat" "$C/out/boat.mp4" --plan "$C/plan.txt"
check "exit 0" exits 0
check "three frames, one per line" paints 3 codex
check "no planner call" hasnt "$C/stub.log" '"codex-think"'

newcase "stopmotion without ffmpeg: the loop still ships"
run bash "$bin/subpowers" stopmotion "a paper boat" "$C/out/boat.mp4" --frames 3
check "exit 0" exits 0
check "names ffmpeg" has "$C/stderr" "ffmpeg"
check "receipt does not claim an mp4" hasnt "$C/out/boat.prompt.txt" "in the mp4"
if pillow; then check "prints the webp" printed "$C/out/boat.webp"
else check "prints the frames folder" printed "$C/out/boat.frames"; fi

newcase "stopmotion --resume: keeps the plan and the painted frames, paints only what is missing"
P="$T/path-ff" run bash "$bin/subpowers" stopmotion "a paper boat" "$C/out/boat.mp4" --frames 3
rm -f "$C/out/boat.frames/frame-03.png" "$C/out/boat.mp4"; : >"$C/paints"; : >"$C/stub.log"
P="$T/path-ff" run bash "$bin/subpowers" stopmotion "a paper boat" "$C/out/boat.mp4" --frames 3 --resume
check "exit 0" exits 0
check "only the missing frame was painted" paints 1 codex
check "no new plan" hasnt "$C/stub.log" '"codex-think"'
check "the clip is back" has "$C/out/boat.mp4" "ftyp"

newcase "stopmotion: one painter per clip"
P="$T/path-ff" run bash "$bin/subpowers" stopmotion "a paper boat" "$C/out/boat.mp4" --painter council
check "exit 2" exits 2
check "says why" has "$C/stderr" "one painter per clip"
check "nothing painted" paints 0

echo "== a paint that cannot be delivered"
for p in chatgpt antigravity grok; do
  newcase "$p: delivery fails after the paint"
  mkdir -p "$C/out/x.prompt.txt"   # the receipt cannot be written
  run bash "$bin/$p-image" "a red mug" "$C/out/x.png"
  check "exit 5" exits 5
  check "one paint" paints 1
done
newcase "front door: exit 5 is final, no second paint on another plan"
mkdir -p "$C/out/x.prompt.txt"
run bash "$bin/subpowers" image "a red mug" "$C/out/x.png"
check "exit 5" exits 5
check "one paint in total" paints 1

echo "== no image ops (no Pillow, no sips)"
P="$T/path-nosips"; PYP="$T/nopil"

newcase "antigravity: delivers its own jpg when asked for png"
run bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
check "prints the delivered jpg" printed "$C/out/mug.jpg"
check "jpeg 1024x1024" img "$C/out/mug.jpg" jpeg 1024x1024
check "no mislabeled png" test ! -e "$C/out/mug.png"
check "warns on stderr" has "$C/stderr" "WARNING"
check "receipt says why" has "$C/out/mug.prompt.txt" "image ops"
check "one paint" paints 1 agy

newcase "grok: delivers its own jpg when asked for png"
run bash "$bin/grok-image" "a fox on a rooftop" "$C/out/fox.png"
check "exit 0" exits 0
check "prints the delivered jpg" printed "$C/out/fox.jpg"
check "jpeg 1024x1024" img "$C/out/fox.jpg" jpeg 1024x1024
check "receipt says why" has "$C/out/fox.prompt.txt" "image ops"
check "one paint" paints 1 grok

newcase "chatgpt: delivers its own png when asked for jpg"
run bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.jpeg"
check "exit 0" exits 0
check "prints the delivered png" printed "$C/out/mug.png"
check "PNG magic bytes" magic "$C/out/mug.png" 89504e
check "no mislabeled jpeg" test ! -e "$C/out/mug.jpeg"
check "warns on stderr" has "$C/stderr" "WARNING"
check "receipt says why" has "$C/out/mug.prompt.txt" "image ops"

newcase "chatgpt: keeps the painter's size"
run bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
check "png 1254x1254" img "$C/out/mug.png" png 1254x1254
check "receipt says why" has "$C/out/mug.prompt.txt" "NOT resized.*image ops"
check "one paint" paints 1 codex

newcase "front door: indexes the file it delivered"
run bash "$bin/subpowers" image "a red mug" "$C/out/mug.png" --painter antigravity
check "exit 0" exits 0
check "prints the delivered jpg" printed "$C/out/mug.jpg"
run python3 "$bin/library" find --json
check "library holds the jpg" has "$C/stdout" 'mug\.jpg'

newcase "storyboard: counts shots delivered as jpg"
printf 'a fox wakes up\na fox finds a scarf\n' >"$C/shots.txt"
run bash "$bin/subpowers" storyboard "$C/shots.txt" "$C/out/board" --painter grok
check "exit 0" exits 0
check "2 of 2 shots" has "$C/stderr" "2 of 2 shots painted"
check "says the sheet needs Pillow" has "$C/stderr" "no side-by-side sheet.*Pillow"

newcase "council: says why there is no side-by-side sheet"
run bash "$bin/subpowers" image "a red mug" "$C/out/mug.png" --painter council
check "exit 0" exits 0
check "three paints" paints 3
check "says the sheet needs Pillow" has "$C/stderr" "no side-by-side sheet.*Pillow"

newcase "doctor: names what needs Pillow"
run bash "$bin/doctor"
check "exit 0 (painters are ready)" exits 0
check "WARN line names the Pillow features and the install" has "$C/stdout" "WARN .*Pillow.*council.*slideshow.*pip install"

P="$T/path"; PYP=""; [[ -n "${SUBPOWERS_TEST_NO_PILLOW:-}" ]] && PYP="$T/nopil"

echo "== no timeout(1) on PATH"
newcase "grok: GROK_IMAGE_TIMEOUT still ends a call that never answers"
BOUND=20 run STUB_GROK_HANG=25 GROK_IMAGE_TIMEOUT=2 bash "$bin/grok-image" "a fox" "$C/out/fox.jpg"
check "exit 1" exits 1
check "says it timed out" has "$C/stderr" "timed out"
check "within 12 s (took ${took}s)" test "$took" -lt 12

echo "== CLIs that keep talking after the answer (SIGPIPE under pipefail)"
newcase "powers: report installed CLIs without account probes"
run STUB_CHATTY=1 bash "$bin/subpowers" powers
check "chatgpt installed" has "$C/stdout" "chatgpt +installed"
check "antigravity installed" has "$C/stdout" "antigravity +installed"
check "grok installed" has "$C/stdout" "grok +installed"
check "no provider calls" test ! -s "$C/stub.log"
newcase "chatgpt: paints, isolated with --ignore-user-config"
run STUB_CHATTY=1 bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "--ignore-user-config passed" called '"exec"' '"--ignore-user-config"'
newcase "grok: paints"
run STUB_CHATTY=1 bash "$bin/grok-image" "a fox" "$C/out/fox.jpg"
check "exit 0" exits 0
newcase "doctor: sees the ChatGPT login"
run STUB_CHATTY=1 bash "$bin/doctor"
check "login PASS" has "$C/stdout" "PASS +login stored: ChatGPT"

echo "== doctor drives the same car as the painters"
newcase "doctor: live check isolated like chatgpt-image"
run bash "$bin/doctor"
check "exit 0" exits 0
for flag in 'model_provider=\"openai\"' 'openai_base_url=' 'mcp_servers={}' 'project_doc_max_bytes=0' 'features.shell_tool=false' '--ignore-user-config'; do
  check "pong call has $flag" called 'Reply with exactly: pong' "$flag"
done
check "antigravity helper is the painter's default (high)" has "$C/stdout" "helper model: gemini-[0-9.]+-flash-high"
newcase "doctor: reads ~/.subpowers/config"
mkdir -p "$C/home/.subpowers"
printf 'CHATGPT_IMAGE_DRIVERS=gpt-test-sol:default\nAGY_IMAGE_EFFORT=low\n' >"$C/home/.subpowers/config"
run bash "$bin/doctor"
check "pong call pinned to the configured helper" called 'Reply with exactly: pong' '"-m", "gpt-test-sol"'
check "reports the configured ChatGPT helper" has "$C/stdout" "gpt-test-sol"
check "reports the configured antigravity helper" has "$C/stdout" "helper model: gemini-[0-9.]+-flash-low"
newcase "doctor: a dry first helper falls through, like the painter"
mkdir -p "$C/home/.subpowers"
printf 'CHATGPT_IMAGE_DRIVERS=gpt-test-sol:default\n' >"$C/home/.subpowers/config"
run STUB_CODEX_DRY_MODEL=gpt-test-sol bash "$bin/doctor"
check "live check PASS on the next helper" has "$C/stdout" "PASS +live check"
newcase "chatgpt: a dry first helper falls through to the next, one paint"
run STUB_CODEX_DRY_MODEL=gpt-test-sol CHATGPT_IMAGE_DRIVERS=gpt-test-sol:default bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "one paint" paints 1 codex
check "receipt names the helper that painted" has "$C/out/mug.prompt.txt" "driver model: default"
newcase "doctor: a spent quota is not a login problem"
run STUB_CODEX_LIVE_ERROR="You've hit your usage limit. Try again in 3 hours." bash "$bin/doctor"
check "names the quota" has "$C/stdout" "FAIL .*(quota|usage limit)"
check "no logout advice" hasnt "$C/stdout" "codex logout"
newcase "doctor: a network failure is named as one"
run STUB_CODEX_LIVE_ERROR="error sending request for url (https://chatgpt.com/backend-api/codex/responses)" bash "$bin/doctor"
check "names the network" has "$C/stdout" "FAIL .*network"
check "no logout advice" hasnt "$C/stdout" "codex logout"
newcase "doctor: an auth failure keeps the login advice"
run STUB_CODEX_LIVE_ERROR="unexpected status 401 Unauthorized" bash "$bin/doctor"
check "logout and login" has "$C/stdout" "FAIL .*codex logout && codex login"

echo "== codex daily update"
newcase "update-codex: a report does not stamp the daily check"
stamp="$C/home/.cache/subpowers/codex-update-check"
run STUB_NPM_VERSION=0.158.0 bash "$bin/doctor"
check "doctor leaves no stamp" test ! -e "$stamp"
run STUB_NPM_VERSION=0.158.0 bash "$bin/update-codex"
check "report exits 1 (behind)" exits 1
check "report leaves no stamp" test ! -e "$stamp"
run STUB_NPM_VERSION=0.158.0 bash "$bin/update-codex" --daily --apply
check "apply exits 0" exits 0
check "apply ran codex update" called '"codex"' '["update"]'
check "apply stamps" test -e "$stamp"

echo "== canary: the drift radar"
# The canary talks to launchctl and osascript through PATH; stubs stand in so
# no test ever touches the real ~/Library or shows a real notification.
ln -sf "$stubs/launchctl" "$P/launchctl"
ln -sf "$stubs/osascript" "$P/osascript"

newcase "canary: every contract item present"
run python3 "$bin/canary"
check "exit 0" exits 0
check "codex line OK" has "$C/stdout" "codex +0\\.157\\.0 +11/11 +OK"
check "agy line OK" has "$C/stdout" "agy +1\\.2\\.11 +9/9 +OK"
check "grok line OK" has "$C/stdout" "grok +1\\.0\\.41 +13/13 +OK"
check "no drift" has "$C/stdout" "OK: no drift"
check "state saved" test -f "$C/home/.subpowers/canary/state.json"
check "no drift file on a clean run" test -z "$(ls "$C/home/.subpowers/canary"/drift-*.md 2>/dev/null)"

newcase "canary: a grok --help that lost --disallowed-tools is drift"
run STUB_GROK_HELP_DROP=--disallowed-tools python3 "$bin/canary"
check "exit 1" exits 1
check "names the CLI and the exact flag" has "$C/stdout" "DRIFT grok .*--disallowed-tools"
check "codex and agy still OK" has "$C/stdout" "codex .*OK"
driftmd="$(ls "$C/home/.subpowers/canary"/drift-*.md 2>/dev/null | head -n 1)"
check "drift report written" test -s "$driftmd"
check "report path printed" has "$C/stdout" "drift report written"
check "report carries a vendor-drift issue body" has "$driftmd" "vendor-drift"
check "report names the flag" has "$driftmd" "--disallowed-tools"
check "report says it stays local" has "$driftmd" "never posts"

newcase "canary: a model list that fails once is retried, not called drift"
run STUB_AGY_MODELS_FAIL=1 SUBPOWERS_CANARY_RETRY_PAUSE=0 python3 "$bin/canary"
check "exit 0" exits 0
check "agy line OK after the retry" has "$C/stdout" "agy +1\\.2\\.11 +9/9 +OK"
check "no drift" has "$C/stdout" "OK: no drift"

newcase "canary: a model list that keeps failing is drift that quotes the answer"
run STUB_AGY_MODELS_FAIL=9 SUBPOWERS_CANARY_RETRY_PAUSE=0 python3 "$bin/canary"
check "exit 1" exits 1
check "says what agy answered" has "$C/stdout" "answered: Error: failed to fetch models"

newcase "canary: a version change between two runs is reported"
run STUB_GROK_VERSION=1.0.40 python3 "$bin/canary"
check "first run exit 0" exits 0
run STUB_GROK_VERSION=1.0.42 python3 "$bin/canary"
check "second run exit 0 (contract holds)" exits 0
check "reports old -> new" has "$C/stdout" "1\\.0\\.40 -> 1\\.0\\.42"
check "still no drift" has "$C/stdout" "OK: no drift.*version change"

newcase "canary: --json is machine-readable"
run python3 "$bin/canary" --json
check "exit 0" exits 0
check "one JSON object, status ok, versions in it" python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
assert d["status"] == "ok" and d["exit"] == 0 and d["drift_file"] is None
assert d["clis"]["codex"]["version"] == "0.157.0" and d["clis"]["grok"]["items_ok"] == 13' "$C/stdout"

newcase "canary: --live also runs the doctor"
run python3 "$bin/canary" --live
check "exit 0" exits 0
check "doctor verdict in the report" has "$C/stdout" "doctor: READY"

newcase "canary: --notify on drift calls osascript"
if [[ "$(uname -s)" == "Darwin" ]]; then
  run STUB_GROK_HELP_DROP=--prompt-file python3 "$bin/canary" --notify
  check "exit 1" exits 1
  check "osascript showed the notification" called '"osascript"' 'display notification'
else
  ok "skipped on $(uname -s) (notifications are macOS-only)"
fi

newcase "canary: --install-launchagent writes and loads the agent"
plist="$C/home/Library/LaunchAgents/com.subpowers.canary.plist"
run python3 "$bin/canary" --install-launchagent
check "exit 0" exits 0
check "plist written under the (temp) HOME" test -f "$plist"
check "daily StartCalendarInterval" has "$plist" "StartCalendarInterval"
check "at 07:15" has "$plist" "<key>Hour</key>"
check "minute 15" has "$plist" "<integer>15</integer>"
check "runs --live --notify" has "$plist" "--notify"
check "logs under SUBPOWERS_HOME" has "$plist" "\.subpowers/canary/launchd\.log"
check "explicit PATH EnvironmentVariables" has "$plist" "/opt/homebrew/bin"
check "keeps your shell's PATH order first (checks the CLIs you actually use)" has "$plist" "<string>$P:"
check "launchctl bootstrap called" called '"launchctl"' '"bootstrap"'
run python3 "$bin/canary" --install-launchagent
check "second install exit 0 (idempotent)" exits 0
check "reload bootouts the old agent first" called '"launchctl"' '"bootout"'

newcase "doctor: sees the canary LaunchAgent once installed"
run python3 "$bin/canary" --install-launchagent
run bash "$bin/doctor"
check "exit 0" exits 0
check "INFO says installed" has "$C/stdout" "INFO +canary LaunchAgent installed"

newcase "canary: --uninstall-launchagent reverses it"
plist="$C/home/Library/LaunchAgents/com.subpowers.canary.plist"
run python3 "$bin/canary" --install-launchagent
run python3 "$bin/canary" --uninstall-launchagent
check "exit 0" exits 0
check "plist removed" test ! -e "$plist"
check "launchctl bootout called" called '"launchctl"' '"bootout"'
run python3 "$bin/canary" --uninstall-launchagent
check "uninstall is idempotent" exits 0

newcase "doctor: INFO, never a failure, when the canary agent is missing"
run bash "$bin/doctor"
check "exit 0" exits 0
check "INFO names the install command" has "$C/stdout" "INFO +canary LaunchAgent not installed.*--install-launchagent"
check "no WARN or FAIL about it" hasnt "$C/stdout" "(WARN|FAIL) +canary"

newcase "subpowers canary: wired in the front door"
run bash "$bin/subpowers" canary
check "exit 0" exits 0
check "the report" has "$C/stdout" "OK: no drift"

newcase "canary: no CLIs installed is not drift"
P="$T/path-noclis"
run python3 "$bin/canary"
check "exit 0" exits 0
check "says absent, not drift" has "$C/stdout" "absent"
P="$T/path"

newcase "canary: usage errors exit 2"
run python3 "$bin/canary" --nonsense
check "exit 2" exits 2

newcase "update-codex: a post-update contract break warns loudly"
run STUB_NPM_VERSION=0.158.0 bash "$bin/update-codex" --apply
check "exit 0" exits 0
check "no warning when the contract holds" hasnt "$C/stderr" "rollback"
run STUB_NPM_VERSION=0.159.0 STUB_CODEX_HELP_DROP=--json bash "$bin/update-codex" --apply
check "exit 0 still (no automatic rollback)" exits 0
check "loud warning names the break" has "$C/stderr" "WARNING codex .*broke the subpowers contract"
check "warning names the missing flag" has "$C/stderr" "--json"
check "warning names the rollback with the previous version" has "$C/stderr" "npm i -g @openai/codex@0\\.158\\.0"
newcase "update-codex: the painter updates codex daily by default"
run env -u SUBPOWERS_NO_AUTOUPDATE STUB_NPM_VERSION=0.158.0 bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "ran codex update" called '"codex"' '["update"]'
newcase "update-codex: SUBPOWERS_NO_AUTOUPDATE=1 in ~/.subpowers/config turns it off"
mkdir -p "$C/home/.subpowers"; printf 'SUBPOWERS_NO_AUTOUPDATE=1\n' >"$C/home/.subpowers/config"
run env -u SUBPOWERS_NO_AUTOUPDATE STUB_NPM_VERSION=0.158.0 bash "$bin/chatgpt-image" "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "no codex update" bash -c '! grep -F "\"codex\"" "$1" | grep -qF "[\"update\"]"' _ "$C/stub.log"

echo "== install and help"
newcase "install: a fresh machine with no CLIs"
P="$T/path-noclis"
run bash "$repo/install.sh"
check "exit 0" exits 0
check "its next steps name all three logins" has "$C/stdout" "Grok: +grok login"
P="$T/path"
newcase "help: prints the header only"
run bash "$bin/subpowers" help
check "exit 0" exits 0
check "usage text" has "$C/stderr" "Usage:"
check "no code in the help" hasnt "$C/stderr" "set -euo"
newcase "version: --version prints the version"
run bash "$bin/subpowers" --version
check "exit 0" exits 0
check "names the version" has "$C/stdout" "^subpowers [0-9]+\.[0-9]+\.[0-9]+"

echo "== an empty plan says so"
newcase "antigravity: the image tool is out of quota"
run STUB_AGY_IMAGE_QUOTA=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 1" exits 1
check "says dry (quota)" has "$C/stderr" "dry \\(quota\\)"
check "says when it resets" has "$C/stderr" "resets in 3h57m27s"
check "no never-called guess" hasnt "$C/stderr" "may not have been called"
check "dry is not broken: no note" test ! -e "$C/home/.subpowers/broken-antigravity"
newcase "grok: the CLI usage balance is empty"
run STUB_GROK_BALANCE=1 bash "$bin/grok-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 1" exits 1
check "says dry (quota)" has "$C/stderr" "dry \\(quota\\)"
check "quotes grok's reason" has "$C/stderr" "usage balance exhausted"
check "no policy-refusal guess" hasnt "$C/stderr" "policy refusal"
newcase "auto: an empty plan hands off to the next painter"
run STUB_AGY_IMAGE_QUOTA=1 STUB_GROK_BALANCE=1 bash "$bin/subpowers" image "a red mug" "$C/out/mug.png" --painter auto
check "exit 0" exits 0

echo "== Google's painter on agy 1.6: busy, broken, Linux logins"
newcase "antigravity: agy 1.6 lists no flash helpers; painter, doctor and canary agree on hydrogen"
run STUB_AGY_HYDROGEN=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
check "receipt names the hydrogen helper" has "$C/out/mug.prompt.txt" "driver model: gemini-4-hydrogen-high"
run STUB_AGY_HYDROGEN=1 bash "$bin/doctor"
check "doctor names the helper the painter picks" has "$C/stdout" "helper model: gemini-4-hydrogen-high"
check "doctor no longer dates the painter to 2026-09" hasnt "$C/stdout" "Nano Banana 2"
run STUB_AGY_HYDROGEN=1 python3 "$bin/canary"
check "canary: the 1.6 model list is not drift" has "$C/stdout" "agy +1\\.2\\.11 +9/9 +OK"

newcase "antigravity: a Linux file login reaches the isolated profile"
mkdir -p "$C/home/.gemini/antigravity-cli"; printf 'token\n' >"$C/home/.gemini/antigravity-cli/antigravity-oauth-token"
run STUB_AGY_FILE_TOKEN=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
check "one paint" paints 1 agy
check "the login file is untouched" has "$C/home/.gemini/antigravity-cli/antigravity-oauth-token" "token"
newcase "antigravity: a kept workdir never keeps the copied login"
mkdir -p "$C/home/.gemini/antigravity-cli"; printf 'token\n' >"$C/home/.gemini/antigravity-cli/antigravity-oauth-token"
run STUB_AGY_FILE_TOKEN=1 AGY_IMAGE_KEEP_WORKDIR=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
check "workdir kept" has "$C/stderr" "workdir kept"
check "no login copy in it" test -z "$(find "$C/tmp" -name antigravity-oauth-token 2>/dev/null)"
newcase "antigravity: no login file on Linux names the fix"
run STUB_AGY_FILE_TOKEN=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 3" exits 3
check "tells you to sign in" has "$C/stderr" "not logged in"

newcase "antigravity: a full image model is busy, not broken"
run STUB_AGY_IMAGE_BUSY=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 1" exits 1
check "says busy (capacity)" has "$C/stderr" "busy \\(capacity\\)"
check "no never-called guess" hasnt "$C/stderr" "may not have been called"
check "no note" test ! -e "$C/home/.subpowers/broken-antigravity"

newcase "antigravity: a helper that never reaches the image tool is noted; doctor and powers say so"
run STUB_AGY_NO_TOOL=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 1" exits 1
check "note written" has "$C/home/.subpowers/broken-antigravity" "never reached the image tool"
run bash "$bin/subpowers" powers
check "powers names the failed paint" has "$C/stdout" "antigravity +installed .*last paint failed"
run bash "$bin/doctor"
check "doctor FAIL" has "$C/stdout" "FAIL +last paint failed"
check "antigravity left out of READY" hasnt "$C/stdout" "READY: .*antigravity"
check "the other painters stay ready" has "$C/stdout" "READY: .*chatgpt"
run bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "a good paint" exits 0
check "clears the note" test ! -e "$C/home/.subpowers/broken-antigravity"
newcase "antigravity: a helper that only declines the prompt is not noted as broken"
run STUB_AGY_NO_TOOL="I can't help with creating that image." bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 1" exits 1
check "no note" test ! -e "$C/home/.subpowers/broken-antigravity"
newcase "doctor: --smoke rechecks a painter with a failed-paint note"
mkdir -p "$C/home/.subpowers"
echo "2026-12-28, agy 1.6.5: the helper answered but never reached the image tool" >"$C/home/.subpowers/broken-antigravity"
run bash "$bin/doctor" --smoke
check "smoke image PASS" has "$C/stdout" "PASS +antigravity smoke image"
check "back in READY" has "$C/stdout" "READY: .*antigravity"
check "note cleared" test ! -e "$C/home/.subpowers/broken-antigravity"
newcase "auto: a helper that never paints hands off to the next painter"
run STUB_CODEX_LOGGED_OUT=1 STUB_AGY_NO_TOOL=1 bash "$bin/subpowers" image "a red mug" "$C/out/mug.png" --painter auto
check "exit 0" exits 0
check "grok painted" paints 1 grok
check "says it moved on" has "$C/stderr" "antigravity failed \\(exit 1\\); trying the next painter"

newcase "antigravity: two tool calls and one image are both counted"
run STUB_AGY_RETRIED_CALL=1 bash "$bin/antigravity-image" "a red mug" "$C/out/mug.png" --size 1024x1024
check "exit 0" exits 0
check "the warning counts calls and saved images" has "$C/stderr" "called generate_image 2 times and saved 1 image"
check "so does the receipt" has "$C/out/mug.prompt.txt" "generate_image calls: 2; images saved: 1"

echo "== bad input gets a plain answer"
printf 'a wide shot\n' >"$T/shots.txt"
newcase "storyboard: --painter with no value"
run bash "$bin/subpowers" storyboard "$T/shots.txt" "$C/out/board" --painter
check "exit 2" exits 2
check "prints usage" has "$C/stderr" "Usage:"
check "no bash internals" hasnt "$C/stderr" "unbound variable"
newcase "storyboard: --style with no value"
run bash "$bin/subpowers" storyboard "$T/shots.txt" "$C/out/board" --style
check "exit 2" exits 2
check "no bash internals" hasnt "$C/stderr" "unbound variable"
newcase "storyboard: --size with no value"
run bash "$bin/subpowers" storyboard "$T/shots.txt" "$C/out/board" --size
check "exit 2" exits 2
check "no bash internals" hasnt "$C/stderr" "unbound variable"
newcase "storyboard: --refs with no value"
run bash "$bin/subpowers" storyboard "$T/shots.txt" "$C/out/board" --refs
check "exit 2" exits 2
check "no bash internals" hasnt "$C/stderr" "unbound variable"
newcase "image: an unknown painter lists the painter id"
run bash "$bin/subpowers" image "a red mug" "$C/out/mug.png" --painter dalle
check "exit 2" exits 2
check "offers antigravity and council" has "$C/stderr" "chatgpt, antigravity, grok, council"
check "names the opt-in painter" has "$C/stderr" "higgsfield: opt-in"
newcase "image: google is an alias for antigravity"
run bash "$bin/subpowers" image "a red mug" "$C/out/mug.png" --painter google
check "exit 0" exits 0
check "paints with agy" paints 1 agy

echo "== higgsfield (opt-in, spends plan credits)"
newcase "higgsfield: text to png, receipt names requested and observed model and credits"
run bash "$bin/higgsfield-image" "a red mug" "$C/out/mug.png" --size 1600x900
check "exit 0" exits 0
check "prints the image path" printed "$C/out/mug.png"
if [[ -n "$OPS" ]]; then check "png 1600x900" img "$C/out/mug.png" png 1600x900
else check "png at the painter's 1376x768" img "$C/out/mug.png" png 1376x768; fi
check "one paint" paints 1 higgsfield
check "asked 16:9" has "$C/stub.log" '"--aspect_ratio", "16:9"'
check "receipt: requested and observed model" has "$C/out/mug.prompt.txt" "image model requested: nano_banana_3 \\| job reports: nano_banana_3"
check "receipt: credits estimate and balance" has "$C/out/mug.prompt.txt" "credits: estimated 1.5; balance 100.0 -> 98.5"
newcase "higgsfield: a job that reports another model is flagged in the receipt"
run STUB_HF_OBSERVED=nano_banana_2 bash "$bin/higgsfield-image" "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "flags the difference" has "$C/out/mug.prompt.txt" "DIFFERENT from the request"
newcase "higgsfield: over the credit cap refuses before painting"
run STUB_HF_COST=9 bash "$bin/higgsfield-image" "a red mug" "$C/out/mug.png"
check "exit 1" exits 1
check "says the cap" has "$C/stderr" "over the cap"
check "painted nothing" paints 0 higgsfield
newcase "higgsfield: signed out is not connected"
run STUB_HF_LOGGED_OUT=1 bash "$bin/higgsfield-image" "a red mug" "$C/out/mug.png"
check "exit 3" exits 3
check "says how to sign in" has "$C/stderr" "higgsfield auth login"
newcase "auto never spends Higgsfield credits"
run bash "$bin/subpowers" image "a red mug" "$C/out/mug.png"
check "exit 0" exits 0
check "higgsfield painted nothing" paints 0 higgsfield
newcase "image --painter higgsfield paints on Higgsfield"
run bash "$bin/subpowers" image "a red mug" "$C/out/mug.png" --painter higgsfield
check "exit 0" exits 0
check "one higgsfield paint" paints 1 higgsfield
newcase "powers lists higgsfield as opt-in"
run bash "$bin/subpowers" powers
check "exit 0" exits 0
check "opt-in line" has "$C/stdout" "higgsfield +installed +\\(opt-in"

echo "== palette, model grids, restyle, layers, video-to-music (upgrades from Luis's saved references)"
mkpath "$T/path-media" codex agy grok curl higgsfield ffmpeg elevenlabs
if [[ -n "${SUBPOWERS_TEST_SIPS:-}" ]] && p="$(type -P sips)"; then ln -sf "$p" "$T/path-media/sips"; fi
mkimg() { python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import fakeimg; fakeimg.png(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), tuple(int(x) for x in sys.argv[5].split(",")))' "$stubs" "$@"; }
mkdesign() {  # mkdesign PATH: a white card with a red block and a blue disc (needs the Pillow the cases see)
  env -i HOME="$T" PATH="$P" ${PYP:+"PYTHONPATH=$PYP"} python3 -c 'import sys
from PIL import Image, ImageDraw
im = Image.new("RGB", (160, 160), (255, 255, 255)); d = ImageDraw.Draw(im)
d.rectangle([10, 10, 90, 90], fill=(220, 30, 30)); d.ellipse([70, 70, 150, 150], fill=(20, 40, 200)); im.save(sys.argv[1])' "$1"
}

newcase "palette: hex codes measured from stills, biggest first, saved by name with a swatch"
mkimg "$C/a.png" 64 64 200,90,40; mkimg "$C/b.png" 64 64 20,40,160
run bash "$bin/subpowers" palette "$C/a.png" "$C/b.png" --colors 4 --save client-a
if pillow; then
  check "exit 0" exits 0
  check "prints both colours as hex" has "$C/stdout" "^#C85A28 #1428A0$"
  check "saved by name" has "$C/home/.subpowers/palettes/client-a.txt" "^#C85A28 "
  check "names the stills it came from" has "$C/home/.subpowers/palettes/client-a.txt" "from: .*a\.png"
  check "a swatch to look at" magic "$C/home/.subpowers/palettes/client-a.png" 89504e
  check "says how to paint with it" has "$C/stderr" "--palette client-a"
  run bash "$bin/subpowers" palette list
  check "list names it" has "$C/stdout" "^client-a +#C85A28 #1428A0"
else
  check "exit 3 without Pillow" exits 3
  check "says it needs Pillow" has "$C/stderr" "needs Pillow"
fi

newcase "image --palette NAME: the exact hex list is appended, no colour words"
mkdir -p "$C/home/.subpowers/palettes"; printf '# a palette\n#C85A28 60.0%%\n#1428A0 40.0%%\n' >"$C/home/.subpowers/palettes/client-a.txt"
run bash "$bin/subpowers" image "a mug on a desk" "$C/out/mug.png" --painter chatgpt --palette client-a
check "exit 0" exits 0
check "the hex list is in the prompt" has "$C/out/mug.prompt.txt" "exact hex values only.*#C85A28 #1428A0"
check "no colour words added" hasnt "$C/out/mug.prompt.txt" "(orange|blue|rust|navy|teal)"
check "one paint" paints 1 codex

newcase "image --palette \"#hex,#hex\": codes given inline"
run bash "$bin/subpowers" image "a mug" "$C/out/mug.png" --painter chatgpt --palette "#112233,#aabbcc"
check "exit 0" exits 0
check "both codes, upper case" has "$C/out/mug.prompt.txt" "#112233 #AABBCC"

newcase "image --palette: an unknown palette refuses before painting"
run bash "$bin/subpowers" image "a mug" "$C/out/mug.png" --painter chatgpt --palette nobody
check "exit 3" exits 3
check "says how to make one" has "$C/stderr" "subpowers palette IMG"
check "nothing painted" paints 0

newcase "image --models: council plus one labeled tile per Higgsfield model"
run bash "$bin/subpowers" image "a mug" "$C/out/m.png" --painter council --with-higgsfield --models soul_2,nano_banana_3
check "exit 0" exits 0
check "says which models and that it spends credits" has "$C/stderr" "2 Higgsfield model\\(s\\): soul_2,nano_banana_3 \\(plan credits"
check "two Higgsfield paints" paints 2 higgsfield
check "the subscription painters paint too" paints 1 codex
check "soul_2 is Higgsfield's text2image_soul_v2" called '"generate", "create"' '"text2image_soul_v2"'
check "nano_banana_3 asked by name" called '"generate", "create", "nano_banana_3"' 'nano_banana_3'
check "each model has its own file" test -f "$C/out/m-hf-soul_2.png" -a -f "$C/out/m-hf-nano_banana_3.png"
if pillow; then check "a labeled grid of them all" printed "$C/out/m-all.jpg"; fi

newcase "image --painter higgsfield --models: a grid of Higgsfield models only"
run bash "$bin/subpowers" image "a mug" "$C/out/m.png" --painter higgsfield --models nano_banana_3,gpt_image_2_6
check "exit 0" exits 0
check "two Higgsfield paints" paints 2 higgsfield
check "no subscription paint" paints 0 codex

newcase "image: --model and --models together refuses"
run bash "$bin/subpowers" image "a mug" "$C/out/m.png" --painter council --models soul_2 --model nano_banana_3
check "exit 2" exits 2
check "says pick one" has "$C/stderr" "pick one"
check "nothing painted" paints 0

newcase "voice music --from-video: a bed scored to the cut, written beside it"
printf 'not really a video' >"$C/out/cut.mp4"
P="$T/path-media" run bash "$bin/subpowers" voice music --from-video "$C/out/cut.mp4" --prompt "tense build" --tags "cinematic,drums"
check "exit 0" exits 0
check "prints the bed beside the cut" printed "$C/out/cut.music.mp3"
check "the bed exists" test -s "$C/out/cut.music.mp3"
check "ElevenLabs video-to-music was called" called '"elevenlabs"' '"video_to_music"'
check "the cut was sent" called '"video_to_music"' "\"--videos\", \"$C/out/cut.mp4\""
check "each tag passed" called '"video_to_music"' '"--tags", "drums"'
check "says it is the paid tool" has "$C/stderr" "paid, your plan credits"
check "receipt names the cut" has "$C/out/cut.music.prompt.txt" "cut: $C/out/cut.mp4"
check "indexed in the library" has "$C/home/.subpowers/library.jsonl" "cut.music.mp3"

newcase "voice music --from-video: a missing cut refuses before any call"
P="$T/path-media" run bash "$bin/subpowers" voice music --from-video "$C/out/none.mp4"
check "exit 2" exits 2
check "says not found" has "$C/stderr" "cut not found"
check "ElevenLabs never called" hasnt "$C/stub.log" '"video_to_music"'

newcase "restyle: stills at 5 fps, each painted from its own frame, rebuilt under the original sound"
printf 'source video' >"$C/clip.mp4"
P="$T/path-media" run STUB_FFMPEG_FRAMES=4 bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4" --fps 5 --prompt "pencil scribble on paper" --painter chatgpt
check "exit 0" exits 0
check "prints the clip" printed "$C/out/r.mp4"
check "the clip exists" has "$C/out/r.mp4" "ftyp"
check "four stills, four paints" paints 4 codex
check "stills pulled at 5 fps" called '"ffmpeg"' 'fps=5,scale='
check "still 3 painted from its own frame" has "$C/out/r.frames/frame-0003.prompt.txt" "references: 1 .*src-0003"
check "the look is in every frame's prompt" has "$C/out/r.frames/frame-0002.prompt.txt" "pencil scribble on paper"
check "rebuilt at 5 fps from an image sequence" called '"-framerate", "5"' '"-movflags"'
check "under the source's own sound" called '"-framerate", "5"' '"1:a:0?"'
check "receipt: 4 stills, 4 painted" has "$C/out/r.prompt.txt" "stills: 4 at 5 fps, 4 painted, 0 held"

newcase "restyle --steady: every later frame also matches restyled frame 1"
printf 'source video' >"$C/clip.mp4"
P="$T/path-media" run STUB_FFMPEG_FRAMES=3 bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4" --prompt "clay" --painter chatgpt --steady
check "exit 0" exits 0
check "frame 3: own frame, then restyled frame 1" has "$C/out/r.frames/frame-0003.prompt.txt" "references: 2 .*src-0003.*frame-0001"
check "frame 1 has only its own frame" has "$C/out/r.frames/frame-0001.prompt.txt" "references: 1 "

newcase "restyle: a still that does not paint holds the one before, so the sound stays in sync"
printf 'source video' >"$C/clip.mp4"
P="$T/path-media" run STUB_FFMPEG_FRAMES=4 STUB_CODEX_FAIL_MATCH="Frame 3 of 4" bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4" --prompt "ink" --painter chatgpt
check "exit 0" exits 0
check "says one held" has "$C/stderr" "1 of 4 stills did not paint"
check "receipt: 3 painted, 1 held" has "$C/out/r.prompt.txt" "4 at 5 fps, 3 painted, 1 held"
check "the clip still has 4 frames (frame 2 twice)" test "$(ls "$C/out/r.frames/seq" | wc -l | tr -d ' ')" = 4

newcase "restyle rerun: a frame that fails now never reuses the last run's frame"
printf 'source video' >"$C/clip.mp4"
P="$T/path-media" run STUB_FFMPEG_FRAMES=3 bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4" --prompt "ink" --painter chatgpt
P="$T/path-media" run STUB_FFMPEG_FRAMES=3 STUB_CODEX_FAIL_MATCH="Frame 2 of 3" bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4" --prompt "clay" --painter chatgpt
check "exit 0" exits 0
check "receipt: 2 painted, 1 held" has "$C/out/r.prompt.txt" "3 at 5 fps, 2 painted, 1 held"
check "the old frame 2 was set aside, not reused" test -n "$(ls "$C/out/r.frames/.previous" 2>/dev/null | grep '^frame-0002-')"
check "no frame 2 from the old run in place" test ! -e "$C/out/r.frames/frame-0002.png"

newcase "restyle: more stills than --max-frames refuses before painting"
printf 'source video' >"$C/clip.mp4"
P="$T/path-media" run STUB_FFMPEG_FRAMES=10 bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4" --prompt "ink" --max-frames 5
check "exit 2" exits 2
check "says how to trim" has "$C/stderr" "more than 5 stills"
check "nothing painted" paints 0

newcase "restyle: needs a look"
printf 'source video' >"$C/clip.mp4"
P="$T/path-media" run bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4"
check "exit 2" exits 2
check "asks for --prompt" has "$C/stderr" "needs --prompt"

newcase "restyle: never trims (a trim is a cut; cuts go through the editing door)"
printf 'source video' >"$C/clip.mp4"
P="$T/path-media" run bash "$bin/subpowers" restyle "$C/clip.mp4" "$C/out/r.mp4" --prompt "ink" --start 2
check "exit 2" exits 2
check "says why" has "$C/stderr" "never trims"
check "ffmpeg never ran" hasnt "$C/stub.log" '"ffmpeg"'

newcase "layers --local: one transparent layer per ink, split by colour, no painting"
if pillow; then
  mkdesign "$C/design.png"
  run bash "$bin/subpowers" layers "$C/design.png" "$C/out/lay" --inks 3 --local
  check "exit 0" exits 0
  check "prints the layer sheet" printed "$C/out/lay/layers.jpg"
  check "three ink layers" test "$(ls "$C/out/lay"/ink-0[1-3].png 2>/dev/null | wc -l | tr -d ' ')" = 3
  check "the layers are transparent PNGs" env -i HOME="$T" PATH="$P" python3 -c 'import sys
from PIL import Image
for f in sys.argv[1:]:
    im = Image.open(f); assert im.mode == "RGBA" and im.getextrema()[3][0] == 0, f' "$C/out/lay/ink-01.png" "$C/out/lay/ink-02.png" "$C/out/lay/ink-03.png"
  check "stacked again matches the design" env -i HOME="$T" PATH="$P" python3 -c 'import sys
from PIL import Image
a = Image.open(sys.argv[1]).convert("RGB"); b = Image.open(sys.argv[2]).convert("RGB")
assert a.getpixel((40, 40)) == b.getpixel((40, 40)) and a.getpixel((130, 130)) == b.getpixel((130, 130))' "$C/design.png" "$C/out/lay/stack.png"
  check "receipt names the inks" has "$C/out/lay/layers.prompt.txt" "inks \\(bottom to top, biggest first\\): #FFFFFF"
  check "nothing painted" paints 0
  env -i HOME="$T" PATH="$P" python3 -c 'import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA"); px = im.load()
for y in range(im.height):
    for x in range(im.width // 2):
        r, g, b, a = px[x, y]; px[x, y] = (r, g, b, 0)
im.save(sys.argv[2])' "$C/design.png" "$C/clear.png"
  run bash "$bin/subpowers" layers "$C/clear.png" "$C/out/clear" --inks 3 --local
  check "transparent source: exit 0" exits 0
  check "a clear pixel stays clear in every layer" env -i HOME="$T" PATH="$P" python3 -c 'import sys
from PIL import Image
for f in sys.argv[1:]:
    assert Image.open(f).convert("RGBA").getpixel((5, 5))[3] == 0, f' "$C"/out/clear/ink-0*.png
  env -i HOME="$T" PATH="$P" python3 -c 'import sys
from PIL import Image, ImageDraw
im = Image.new("RGBA", (180, 180), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.rectangle([10, 10, 60, 60], fill=(120, 20, 20, 255)); d.rectangle([70, 70, 120, 120], fill=(20, 40, 120, 255))
d.rectangle([130, 130, 170, 170], fill=(20, 100, 40, 255)); im.save(sys.argv[1])' "$C/inks.png"
  run bash "$bin/subpowers" layers "$C/inks.png" "$C/out/inks" --inks 3 --local
  check "clear ground is not an ink: exit 0" exits 0
  check "the three inks are the three real colours, no white" has "$C/out/inks/layers.prompt.txt" "inks \\(bottom to top, biggest first\\): #781414 #142878 #146428"
  check "each real colour has its own layer" env -i HOME="$T" PATH="$P" python3 -c 'import sys
from PIL import Image
hits = [sum(1 for (x, y) in ((35, 35), (95, 95), (150, 150)) if Image.open(f).convert("RGBA").getpixel((x, y))[3]) for f in sys.argv[1:]]
assert sorted(hits) == [1, 1, 1], hits' "$C"/out/inks/ink-0*.png
else
  printf 'x' >"$C/design.png"
  run bash "$bin/subpowers" layers "$C/design.png" "$C/out/lay" --local
  check "exit 3 without Pillow" exits 3
fi

newcase "layers: one paint per ink, each on a flat key ground, keyed out"
if pillow; then
  mkdesign "$C/design.png"
  run bash "$bin/subpowers" layers "$C/design.png" "$C/out/lay" --inks 3 --painter chatgpt
  check "exit 0" exits 0
  check "one paint per ink" paints 3 codex
  check "ink 2 painted from the design" has "$C/out/lay/ink-02.painted.prompt.txt" "references: 1 .*design\\."
  check "ink 2 is told its own hex and a flat ground" has "$C/out/lay/ink-02.painted.prompt.txt" "ink layer 2 of 3.*printed in ink #[0-9A-F]{6}.*flat solid #[0-9A-F]{6} ground"
  check "three keyed layers" test "$(ls "$C/out/lay"/ink-0[1-3].png 2>/dev/null | wc -l | tr -d ' ')" = 3
  check "receipt says painted and keyed" has "$C/out/lay/layers.prompt.txt" "one paint per ink on chatgpt"
fi

newcase "layers --into: every ink mounted as its own HyperFrames layer"
if pillow; then
  mkdesign "$C/design.png"; mkdir -p "$C/proj"
  printf '<!doctype html><html><body><div id="root" data-duration="5" data-width="1080" data-height="1920"></div></body></html>\n' >"$C/proj/index.html"
  run SUBPOWERS_HYPERFRAMES="$stubs/hyperframes" bash "$bin/subpowers" layers "$C/design.png" "$C/out/lay" --inks 2 --local --into "$C/proj"
  check "exit 0" exits 0
  check "two layers in the project" test "$(ls "$C/proj/compositions" 2>/dev/null | grep -c '^gen-ink')" = 2
  check "linted around each mount" called '"hyperframes"' '"lint"'
fi

newcase "layers --into --place full: bottom ink first in the page, so the stack matches stack.png"
if pillow; then
  mkdesign "$C/design.png"; mkdir -p "$C/proj"
  printf '<!doctype html><html><body><div id="root" data-duration="5" data-width="1080" data-height="1920"></div></body></html>\n' >"$C/proj/index.html"
  run SUBPOWERS_HYPERFRAMES="$stubs/hyperframes" bash "$bin/subpowers" layers "$C/design.png" "$C/out/lay" --inks 3 --local --into "$C/proj" --place full
  check "exit 0" exits 0
  check "ink 1, 2, 3 in page order" env -i HOME="$T" PATH="$P" python3 -c 'import re,sys
ids = re.findall(r"gen-ink-(\d+)", open(sys.argv[1]).read())
seen = [i for n, i in enumerate(ids) if i not in ids[:n]]
sys.exit(0 if seen == ["1", "2", "3"] else 1)' "$C/proj/index.html"
fi

newcase "layers key ground: never one of the inks, even when the inks use every plain ground"
check "six plain inks get a seventh colour far from all of them" env -i HOME="$T" PATH="$P" python3 -c 'import subprocess,sys
inks = ["#FFFFFF", "#000000", "#00FF00", "#FF00FF", "#00FFFF", "#0000FF"]
k = subprocess.run([sys.executable, sys.argv[1], "layer-keycolor", *inks], capture_output=True, text=True).stdout.strip()
rgb = lambda h: tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))
gap = min(sum((a - b) ** 2 for a, b in zip(rgb(k), rgb(h))) ** 0.5 for h in inks)
sys.exit(0 if k not in inks and gap >= 110 else 1)' "$bin/palette"
check "plain designs still get a plain ground" env -i HOME="$T" PATH="$P" python3 -c 'import subprocess,sys
k = subprocess.run([sys.executable, sys.argv[1], "layer-keycolor", "#781414", "#142878"], capture_output=True, text=True).stdout.strip()
sys.exit(0 if k in ("#FFFFFF", "#00FF00", "#00FFFF") else 1)' "$bin/palette"

echo
echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]] && exit 0
printf 'failed:\n%s' "$failed"
exit 1
