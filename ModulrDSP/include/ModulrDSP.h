/**
 * ModulrDSP
 * Exposes the beat effect processor to Swift.
 */

#ifndef MODULR_DSP_H
#define MODULR_DSP_H

typedef struct ModulrBeatFX ModulrBeatFX;

ModulrBeatFX *modulr_beatfx_create(int sampleRate);
void modulr_beatfx_destroy(ModulrBeatFX *fx);
void modulr_beatfx_reset(ModulrBeatFX *fx);
// Effect indices match beatfx.dsp. The period is in seconds and the output excludes the dry signal.
void modulr_beatfx_process(ModulrBeatFX *fx, int effect, float period, int frames,
                           const float *inLeft, const float *inRight, float *outLeft, float *outRight);

#endif
