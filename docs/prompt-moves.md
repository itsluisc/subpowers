# Prompt moves and recipes (micro skills inside subpowers)

Learned 2026-12-18 from 45 ohneis652 reels and 42 other saved references that Luis kept, read frame by frame.
Each line names the move, gives one prompt, and cites the saved video key (look it up in creator-intelligence.db
`luis_inbox`, source `offramp-saved`, or in `~/.claude/skills/ohneis652-style/references/2026-12-18-45-saved-reels-per-video.json`).
Full playbook: `~/.claude/skills/ohneis652-style/references/2026-12-18-45-saved-reels-playbook.md`.
Models change; these moves are the part that lasts.

## Moves that kill the AI look (ohneis652)

| Move | Prompt shape | Source |
|---|---|---|
| Hook number on a prop | `... a paper tag on the bag that reads "$15k in cash", readable, in focus` | d7c874d53b62 |
| Readable in-world text | `... airport gate sign that reads "GATE 12 LISBON", real signage typeface` | 1fe3b2ea42ed |
| Surreal literal metaphor | `a person in a hazmat suit carefully holding a stack of cash, studio light` | 17a3d124415c, 6844d0170175 |
| Own brand as the fake client | paint the ad for your own name or product, never a real brand you do not work for | d0c897c0526f |
| Absurd detail on purpose | one impossible detail in plain sight (diamonds on a corn cob) so nobody feels tricked | b6439c016378 |
| Clay mascot delivers the stat | `a small clay mascot holding a sign that reads "73%"` | 4caa03590e45, 9006548d6529 |

## Recipes

**Photo as the base layer** (818a5ddd5f45, febbfd67d17b). The real phone photo stays: same place, light and objects.
AI adds only named story elements (HUD labels, energy, motion). Reads as a film pitch, not slop.
```
subpowers image "keep this exact room, light and objects; add only: thin cyan HUD labels naming the camera and the laptop" out.png --ref phone.jpg
subpowers video "slow push-in, HUD labels flicker on" out.mp4 --first out.png
```

**Print looks from a real photo** (f2185f71105a, c30074b98c22, c8c85e94b7b3, 4487e40017b3). Force ONE medium per prompt:
ballpoint pen, permanent marker, spilled ink, charcoal, riso two-colour, rubber stamp, micrographic label.
Then mock it on a real object in a second pass (`--ref` a real can, tee, sticker sheet or box photo). For merch, thumbnails and client identity packs.
```
subpowers image "redraw this photo as a blue ballpoint pen sketch on grid paper, visible pen pressure" sketch.png --ref photo.jpg
subpowers image "print this sketch on the white tee, keep the tee, fold and light" tee.png --ref sketch.png --ref tee.jpg
```

**Vibe first, product second** (922dd8aafb25, 30b20aff001a, d0c897c0526f). Get the world right first, then place the real product or face.
Show it as A + B = C (proof panels in hyperframes-templates).
```
subpowers image "a sunlit marble counter in a quiet morning kitchen" world.png --painter higgsfield
subpowers image "place the real product on the counter, keep the world exactly" ad.png --ref world.png --ref product.jpg
```

**Fake of me** (f46b09066da1, 609862c5250d). Start and end frame of Luis, the model moves between them. Hook: "This video is 100% fake". Put the input under the output.
```
subpowers image "Luis at the desk, looking at the laptop" a.png --refs luis
subpowers image "Luis at the desk, turned to camera, smiling" b.png --refs luis
subpowers video "he turns from the laptop to the camera" fake.mp4 --first a.png --last b.png
```

**Angle pack** (712eab29b723). `subpowers angles "<subject>" OUTDIR --refs luis --shots 12`. Each shot is painted from the shot before, so the outfit and the room hold.

**Named look, any subject** (ff90b26dc289, d3eab022c589). Save up to 10 stills of one look once, then call it by name; only the subject changes.
```
subpowers refs add ryan-gym-grade --kind style still1.jpg still2.jpg still3.jpg
subpowers image "a kettlebell on a rubber floor" kb.png --refs ryan-gym-grade
```

**Client's own site as the brief** (13c3d1f2b43f). Lifestyle shots for a client: `--from-url <their shop URL>` instead of describing the brand.

**Talking quote card** (cd279a432346). One still plus one line of audio, lip-synced: `subpowers intone --character still.png --audio line.mp3`. Always label it as AI on screen.

## Rules
- Real proof is never regenerated: a real screenshot, a real post or a real face stays real.
- A person who is not Luis is never painted from a guess; use their own photo or do not paint them.
- Anything a viewer could mistake for real footage of a real person is labeled AI.
