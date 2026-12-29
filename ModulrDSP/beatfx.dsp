import("stdfaust.lib");

// The order BeatFXProcessor.Effect counts in.
effect = nentry("effect", 0, 0, 7, 1);
period = hslider("period", 2, 0.05, 120, 0.0001);

rate = 1 / period;
ramp = os.phasor(1, rate);
wave(phase) = 0.5 + 0.5 * os.oscp(rate, phase);
quarter = ma.PI / 2;
swept(low, high, position) = low * pow(high / low, position);
// What an effect that replaces the signal adds to the dry line.
over(fx) = (_ <: (fx, _)) : -;

flangerVoice(phase) = (+ : de.fdelay(4096, (0.001 + 0.008 * wave(phase)) * ma.SR)) ~ *(0.5) : *(0.35);
flanger = flangerVoice(0), flangerVoice(quarter);

echoLongest = 2;
echoRepeat = 0.7;
tap = de.fdelay(131072, min(period, echoLongest) * ma.SR : si.smoo);
pingPong = + : *(0.5) : ((+ : tap) ~ (tap : *(echoRepeat * echoRepeat))) <: (_, (tap : *(echoRepeat)));

gate = (ramp < 0.5) : si.smooth(ba.tau2pole(0.003));
trans = par(i, 2, *(gate - 1));

place = wave(0);
pan = *(min(1, 2 * (1 - place)) - 1), *(min(1, 2 * place) - 1);

sweepQ = 2;
sweepVoice = over(fi.svf.bp(swept(250, 8000, wave(0)), sweepQ) : /(sweepQ));
sweep = sweepVoice, sweepVoice;

stage(f) = fi.tf1(a, 1, a) with { t = tan(ma.PI * f / ma.SR); a = (t - 1) / (t + 1); };
phaserVoice(phase) = over((_ <: (_, seq(i, 4, stage(swept(300, 3000, wave(phase)))))) : + : *(0.5));
phaser = phaserVoice(0), phaserVoice(quarter);

hiss = fi.svf.lp(swept(300, 14000, ramp), 1) : *(0.2);
noise = (!, !), (no.multinoise(2) : hiss, hiss);

slices = 4;
edge = 96;
table = 131072;
wanted = max(2 * edge, min(table - 2, int(period * ma.SR)));
// The slice length is only taken up as a round of slices starts, so a drifting tempo cannot move the cuts.
cycle = advance ~ (_, _)
with {
    advance(c, l) = ba.if(ended, 0, c + 1), ba.if(ended, wanted, l) with { ended = (c + 1) >= (slices * l); };
};
count = cycle : _, !;
slice = cycle : !, _;
spot = count % max(1, slice);
live = count < slice;
shape = min(1, min(spot, slice - spot) / edge);
held(x) = rwtable(table, 0.0, int(ba.if(live, spot, table - 1)), x, int(spot));
glitchVoice = over((_ <: (_, held)) : ba.if(live) : *(shape));
glitch = glitchVoice, glitchVoice;

pick(i) = par(c, 2, *(effect == i));
process = _, _ <: (flanger : pick(0)), (pingPong : pick(1)), (trans : pick(2)), (pan : pick(3)),
    (sweep : pick(4)), (phaser : pick(5)), (noise : pick(6)), (glitch : pick(7)) :> _, _;
