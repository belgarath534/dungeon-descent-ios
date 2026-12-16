# Builds boss death sounds from CC0 layers: (file, start ms, speed (pitch+tempo), gain dB, reverse)
import subprocess, sys, os
S = sys.argv[1]; OUT = sys.argv[2]
C, R, B, W = S+"/creature/", S+"/rpg/", S+"/bfh/", S+"/water/"
def f(d, n):
    for root, _, files in os.walk(d):
        if n in files: return os.path.join(root, n)
    raise SystemExit("missing " + n)
recipes = {
 # Crypt: the undead king's last cry, his bones and armor crashing down.
 "undead":    [(f(R,"creature_die_01.ogg"),0,0.62,0,0),(f(B,"bfh1_metal_falling_01.ogg"),700,0.8,-3,0),(f(R,"chain_01.ogg"),900,0.85,-6,0),(f(B,"bfh1_rock_falling_01.ogg"),1300,0.7,-4,0)],
 # Ashbound: a burning roar that goes out in a rush of fire and falling ash.
 "fire":      [(f(C,"roar_02.ogg"),0,0.6,0,0),(f(R,"spell_fire_07.ogg"),350,0.75,-2,0),(f(R,"spell_fire_04.ogg"),1000,0.6,-5,0),(f(B,"bfh1_falling_02.ogg"),1500,0.7,-5,0)],
 # Frosthold: a howl that freezes, then the body shatters like ice.
 "ice":       [(f(C,"howl.ogg"),0,0.7,0,0),(f(B,"bfh1_glass_breaking_06.ogg"),850,0.85,-1,0),(f(B,"bfh1_glass_falling_02.ogg"),1300,0.9,-4,0),(f(B,"bfh1_glass_breaking_03.ogg"),1700,0.7,-7,0)],
 # Sunken Archives: a drowning gurgle and a heavy splash into the deep.
 "aquatic":   [(f(C,"burble_01.ogg"),0,0.6,0,0),(f(W,"splash_01.ogg"),900,0.7,-1,0),(f(W,"bubble_01.ogg"),1500,0.7,-5,0),(f(W,"bubble_03.ogg"),1900,0.6,-8,0)],
 # The Hollow: a scream played forward then backward, swallowed by the dark.
 "horror":    [(f(C,"scream_02.ogg"),0,0.7,0,0),(f(C,"scream_02.ogg"),1000,0.55,-6,1),(f(C,"weird_01.ogg"),1700,0.6,-6,0),(f(B,"bfh1_hit_02.ogg"),2100,0.6,-5,0)],
 # Whispering Forest: the great beast's last roar and a tree crashing down.
 "beast":     [(f(C,"monster_04.ogg"),0,0.65,0,0),(f(B,"bfh1_wood_breaking_03.ogg"),1200,0.7,-2,0),(f(B,"bfh1_wood_falling_01.ogg"),1450,0.65,-2,0),(f(B,"bfh1_falling_04.ogg"),1800,0.7,-6,0)],
 # Infernal: a demon's deep death roar, hellfire and chains breaking.
 "demon":     [(f(C,"monster_07.ogg"),0,0.5,0,0),(f(R,"spell_fire_05.ogg"),500,0.6,-3,0),(f(R,"chain_03.ogg"),1100,0.7,-4,0),(f(B,"bfh1_rock_breaking_01.ogg"),1500,0.6,-4,0)],
 # Abyssal Deep: a leviathan's huge, slow groan and the sea closing over it.
 "leviathan": [(f(C,"monster_01.ogg"),0,0.42,0,0),(f(W,"splash_07.ogg"),1300,0.55,-1,0),(f(W,"splash_05.ogg"),1700,0.5,-4,0),(f(W,"bubble_01.ogg"),2300,0.5,-7,0)],
 # Shadow World: a warped cry that pulls back into the void.
 "shadow":    [(f(C,"alien_03.ogg"),0,0.6,0,0),(f(C,"alien_03.ogg"),900,0.5,-4,1),(f(C,"weird_05.ogg"),1500,0.5,-6,1),(f(B,"bfh1_misc_06.ogg"),1900,0.55,-6,0)],
 # Sky Ruins: a winged roar, wings failing, and the long fall onto stone.
 "sky":       [(f(R,"creature_roar_03.ogg"),0,0.75,0,0),(f(S+"/../../../../../home/user/ddswift/www/audio","sfx-wings-glide.mp3") if False else f(B,"bfh1_falling_07.ogg"),800,0.8,-3,0),(f(B,"bfh1_rock_falling_03.ogg"),1700,0.7,-1,0),(f(B,"bfh1_rock_breaking_02.ogg"),1900,0.6,-4,0)],
}
os.makedirs(OUT, exist_ok=True)
for name, layers in recipes.items():
    args, chains = [], []
    for i, (path, ms, sp, db, rev) in enumerate(layers):
        args += ["-i", path]
        chain = f"[{i}:a]aformat=sample_rates=44100:channel_layouts=mono,asetrate={int(44100*sp)},aresample=44100"
        if rev: chain += ",areverse"
        chain += f",volume={db}dB,adelay={ms}|{ms},apad=pad_dur=2[l{i}]"
        chains.append(chain)
    mix = "".join(f"[l{i}]" for i in range(len(layers)))
    graph = ";".join(chains) + f";{mix}amix=inputs={len(layers)}:normalize=0:duration=longest,aecho=0.8:0.6:90|180:0.35|0.2,afade=t=out:st=3.0:d=1.0,atrim=0:4.0,loudnorm=I=-14:TP=-1:LRA=11,aresample=44100,alimiter=limit=0.85:level=disabled"
    out = f"{OUT}/sfx-boss-death-{name}.mp3"
    subprocess.run(["ffmpeg","-y","-v","error",*args,"-filter_complex",graph,"-ac","1","-b:a","128k",out], check=True)
    d = subprocess.run(["ffprobe","-v","error","-show_entries","format=duration","-of","csv=p=0",out],capture_output=True,text=True).stdout.strip()
    print(name, d, os.path.getsize(out)//1024, "KB")
