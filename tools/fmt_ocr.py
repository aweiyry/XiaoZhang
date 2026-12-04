import json, sys

d = json.load(open(sys.argv[1]))
for key, lines in d.items():
    print("=" * 60)
    print(f"{key}  {len(lines)} 行")
    for l in lines:
        bar = "#" * max(0, int(l["conf"] * 5))
        print(f'y={l["y"]:.3f} x={l["x"]:.3f} w={l["w"]:.3f} c={l["conf"]:.2f} | {l["text"]}')
