#ifndef MODULR_DSP_H
#define MODULR_DSP_H

typedef struct ModulrBeatFX ModulrBeatFX;

ModulrBeatFX *modulr_beatfx_create(int sampleRate);
void modulr_beatfx_destroy(ModulrBeatFX *fx);
void modulr_beatfx_reset(ModulrBeatFX *fx);
// `effect` counts through beatfx.dsp's list; `period` is the beat length chosen, in seconds. Writes what the effect adds
// to the dry signal.
void modulr_beatfx_process(ModulrBeatFX *fx, int effect, float period, int frames,
                           const float *inLeft, const float *inRight, float *outLeft, float *outRight);

#endif
